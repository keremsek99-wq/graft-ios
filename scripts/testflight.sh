#!/bin/bash
# Signed archive and TestFlight upload. Never enables xtrace. Never prints secret values.
set -eo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

BUNDLE_ID="com.keremsekerci.graft"
KEYCHAIN_PATH="${RUNNER_TEMP}/graft.keychain-db"
KEYCHAIN_PASSWORD="$(openssl rand -base64 32)"
READY=1
REASONS=()

cleanup() {
  security delete-keychain "$KEYCHAIN_PATH" >/dev/null 2>&1 || true
  rm -f "${RUNNER_TEMP}/dist.p12"
  rm -rf "${HOME}/.private_keys" "${HOME}/private_keys" "${HOME}/.appstoreconnect"
  find "${RUNNER_TEMP}" -name '*.mobileprovision' -delete 2>/dev/null || true
  find "${RUNNER_TEMP}" -name 'AuthKey_*.p8' -delete 2>/dev/null || true
  rm -f "${RUNNER_TEMP}"/profile-*.plist "${RUNNER_TEMP}/ExportOptions.plist"
}
trap cleanup EXIT

mask() {
  if [ -n "${1:-}" ]; then
    printf '%s\n' "::add-mask::${1}"
  fi
}

mask "${IOS_DIST_P12_PASSWORD:-}"
mask "$KEYCHAIN_PASSWORD"
mask "${ASC_KEY_P8_BASE64:-}"
mask "${IOS_DIST_P12_BASE64:-}"

note_missing() {
  READY=0
  REASONS+=("$1")
  echo "$1"
}

for secret in \
  IOS_DIST_P12_BASE64 IOS_DIST_P12_PASSWORD PROFILE_APP_BASE64 \
  ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_P8_BASE64 APPLE_TEAM_ID
do
  if [ -z "${!secret:-}" ]; then
    note_missing "Missing GitHub Actions secret: ${secret}"
  fi
done

NAME_APP=""

decode_profile() {
  local prov="${RUNNER_TEMP}/app.mobileprovision"
  local plist="${RUNNER_TEMP}/profile-app.plist"
  if ! printf '%s' "$PROFILE_APP_BASE64" | base64 --decode > "$prov"; then
    note_missing "Could not decode PROFILE_APP_BASE64."
    return
  fi
  if ! security cms -D -i "$prov" > "$plist" 2>/dev/null; then
    note_missing "The profile could not be read as a signed plist."
    return
  fi
  local name bundle uuid dest
  name="$(/usr/libexec/PlistBuddy -c 'Print Name' "$plist" 2>/dev/null || true)"
  bundle="$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:application-identifier' "$plist" 2>/dev/null || true)"
  bundle="${bundle#*.}"
  echo "Profile: name='${name}' bundle='${bundle}'"
  if [ "$bundle" != "$BUNDLE_ID" ]; then
    note_missing "Profile bundle id is '${bundle}', expected ${BUNDLE_ID}."
  fi
  case "$name" in
    ""|*[!A-Za-z0-9\ ._-]*)
      note_missing "Profile name is empty or has characters this workflow will not embed."
      ;;
    *)
      NAME_APP="$name"
      uuid="$(/usr/libexec/PlistBuddy -c 'Print UUID' "$plist" 2>/dev/null || true)"
      if [ -n "$uuid" ]; then
        dest="${HOME}/Library/MobileDevice/Provisioning Profiles"
        mkdir -p "$dest"
        cp "$prov" "${dest}/${uuid}.mobileprovision"
      fi
      ;;
  esac
}

if [ "$READY" -eq 1 ]; then
  decode_profile
fi

# Run number times 100 plus the attempt, so a re-run never produces a number that a later
# first attempt would fall below (run 16 attempt 2 was 162; run 17 would then have been 17).
BUILD_NUMBER="$(( ${GITHUB_RUN_NUMBER:-1} * 100 + ${GITHUB_RUN_ATTEMPT:-1} ))"
echo "Build number ${BUILD_NUMBER}"

if [ "$READY" -ne 1 ]; then
  echo "Compiling an unsigned archive so the project is proven to build."
  xcodebuild archive \
    -project Graft.xcodeproj \
    -scheme Graft \
    -configuration Release \
    -destination 'generic/platform=iOS' \
    -archivePath "${RUNNER_TEMP}/Graft-unsigned.xcarchive" \
    -derivedDataPath "${RUNNER_TEMP}/DerivedDataUnsigned" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" \
    DEVELOPMENT_TEAM=""
  echo "========================================"
  echo "ARCHIVE SUCCEEDED (unsigned)."
  echo "UPLOAD WAS NOT ATTEMPTED."
  echo "========================================"
  echo "Preflight failed:"
  for reason in "${REASONS[@]}"; do
    echo " - ${reason}"
  done
  echo "See README.md, section 'Secrets', then re-run this workflow."
  exit 1
fi

printf '%s' "$IOS_DIST_P12_BASE64" | base64 --decode > "${RUNNER_TEMP}/dist.p12"
security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH"
security set-keychain-settings -lut 21600 "$KEYCHAIN_PATH"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH"
security import "${RUNNER_TEMP}/dist.p12" \
  -k "$KEYCHAIN_PATH" \
  -P "$IOS_DIST_P12_PASSWORD" \
  -f pkcs12 \
  -T /usr/bin/codesign \
  -T /usr/bin/security
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH" >/dev/null
security list-keychains -d user -s "$KEYCHAIN_PATH"
security default-keychain -s "$KEYCHAIN_PATH"

cat > Config/Signing.xcconfig <<XCCONFIG
GRAFT_PROFILE_APP = ${NAME_APP}
XCCONFIG

cat > "${RUNNER_TEMP}/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>app-store-connect</string>
	<key>signingStyle</key>
	<string>manual</string>
	<key>teamID</key>
	<string>${APPLE_TEAM_ID}</string>
	<key>uploadSymbols</key>
	<true/>
	<key>destination</key>
	<string>export</string>
	<key>provisioningProfiles</key>
	<dict>
		<key>${BUNDLE_ID}</key>
		<string>${NAME_APP}</string>
	</dict>
</dict>
</plist>
PLIST

echo "Archiving with manual signing."
xcodebuild archive \
  -project Graft.xcodeproj \
  -scheme Graft \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "${RUNNER_TEMP}/Graft.xcarchive" \
  -derivedDataPath "${RUNNER_TEMP}/DerivedData" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  GRAFT_SUPABASE_KEY="${SUPABASE_PUBLISHABLE_KEY:-}" \
  DEVELOPMENT_TEAM="$APPLE_TEAM_ID" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="Apple Distribution"

echo "Exporting the App Store package."
rm -rf "${RUNNER_TEMP}/export"
xcodebuild -exportArchive \
  -archivePath "${RUNNER_TEMP}/Graft.xcarchive" \
  -exportPath "${RUNNER_TEMP}/export" \
  -exportOptionsPlist "${RUNNER_TEMP}/ExportOptions.plist"

IPA="$(find "${RUNNER_TEMP}/export" -name '*.ipa' -print -quit)"
if [ -z "$IPA" ]; then
  echo "Export did not produce an ipa."
  exit 1
fi

if [ -z "${ASC_APP_ID:-}" ]; then
  echo "The signed archive is built, but ASC_APP_ID is not set."
  echo "Create the app record for ${BUNDLE_ID} in App Store Connect, add its Apple ID as the ASC_APP_ID secret, then re-run."
  exit 1
fi
echo "ASC_APP_ID is set. Uploading build ${BUILD_NUMBER}."

mkdir -p "${HOME}/.private_keys"
printf '%s' "$ASC_KEY_P8_BASE64" | base64 --decode > "${HOME}/.private_keys/AuthKey_${ASC_KEY_ID}.p8"
chmod 600 "${HOME}/.private_keys/AuthKey_${ASC_KEY_ID}.p8"

if ! xcrun altool --upload-app -f "$IPA" -t ios --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"; then
  echo "Upload failed."
  echo "If Apple reports that no application record was found, confirm the app record exists for ${BUNDLE_ID}."
  exit 1
fi

echo "Upload accepted for build ${BUILD_NUMBER}. App Store Connect still has to finish processing before the build appears in TestFlight."
