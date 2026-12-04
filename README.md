# graft-ios

GRAFT patient app: the 12-month recovery companion a hair-transplant clinic gives its patients. A day-by-day guide, a standard-angle "ghost camera" photo diary, an on-device timelapse, and consented sharing with the clinic.

SwiftUI, iOS 17+, iPhone only. The clinic panel and the database live in [graft-web](https://github.com/keremsek99-wq/graft-web).

## Status: phase B, scaffold

- `GraftKit` (Swift package, no UI): dates, phase engine, shot schedule, rating and review milestones, clinic-colour guard. Same rules as the panel's `src/lib/domain`, with unit tests.
- `GraftKit/Sources/GraftKit/Resources/content.json`: phase cards and the "Is this normal?" list, exported from graft-web `src/content/phases.ts`. Every text is a draft: **KLİNİK ONAYI GEREKLİ**. The app always shows "Your clinic's instructions come first."
- The app shows the welcome promise and a sample day. Next pull requests: sign-in (invite link / QR / clinic code + email code), setup, Today, "Is this normal?", ghost camera, timelapse, consents, ratings, referrals, languages.

## Layout

```
project.yml                 XcodeGen spec (CI runs `xcodegen generate`; the .xcodeproj is not committed)
Graft/                      app target: SwiftUI views, Info.plist, privacy manifest, assets, string catalog
GraftKit/                   logic package + tests (`swift test --package-path GraftKit`)
scripts/testflight.sh       signed archive + TestFlight upload (never prints secrets)
scripts/make_icon.py        draws the app icon (Pillow)
.github/workflows/          CI (unsigned build + tests), TestFlight, Retry
```

## CI

**CI** runs on pull requests and on pushes to `main`: unit tests, then a Release build with signing off. It reads no secrets.

**TestFlight** runs on pushes to `main` and on manual dispatch. With a secret missing it still compiles an unsigned archive, lists what is missing and stops before upload.

**Retry** starts a CI or TestFlight run again (three attempts at most) when GitHub cancels it before any step ran for lack of a macOS runner.

## Secrets

| Secret | Use |
|---|---|
| `IOS_DIST_P12_BASE64`, `IOS_DIST_P12_PASSWORD` | Apple Distribution certificate (the same one the other apps use) |
| `PROFILE_APP_BASE64` | App Store provisioning profile for `com.keremsekerci.graft` |
| `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8_BASE64` | App Store Connect API key |
| `ASC_APP_ID` | Apple ID of the GRAFT app record |
| `APPLE_TEAM_ID` | `Y2QMC43SDB` |

Repository **variable** (not a secret, the key is public by design): `SUPABASE_PUBLISHABLE_KEY` = the Supabase project's publishable key. Without it the build shows only the sample day.

## Still manual (App Store Connect)

1. Certificates, Identifiers & Profiles → Identifiers → **+** → App IDs → App → Bundle ID (explicit) `com.keremsekerci.graft`, description `GRAFT`. No extra capabilities yet; Associated Domains is added with the invite-link pull request.
2. Profiles → **+** → App Store Connect → App ID `com.keremsekerci.graft` → the existing Apple Distribution certificate → name it `GRAFT App Store` (letters, digits, spaces, `._-` only) → download.
3. App Store Connect → Apps → **+** → New App: iOS, name `GRAFT` (or a free variant if taken), primary language English (U.K.), bundle ID `com.keremsekerci.graft`, SKU `graft-ios`, full access. Note the Apple ID under App Information.
4. GitHub → graft-ios → Settings → Secrets and variables → Actions: add the secrets above (`PROFILE_APP_BASE64` = `base64 -i "GRAFT_App_Store.mobileprovision"`).
5. Merge to `main` or run **TestFlight** by hand, wait for processing, add yourself under TestFlight → Internal Testing.

Before an App Store release (not needed for TestFlight): guideline 5.1.1(ix) expects apps in health-adjacent regulated fields to be published by an organisation account, not an individual. Plan the company Apple Developer account (D-U-N-S number) before phase C.
