import Foundation
import Observation
import Supabase
import GraftKit

/// Where the patient is in getting started.
enum AppPhase: Equatable {
    case loading
    /// Not signed in (or the app was built without a Supabase key: sample day only).
    case signedOut
    /// Signed in but not yet linked to a clinic: redeem the invite or enter the clinic code.
    case needsClinic
    /// Linked to a clinic, procedure details not entered yet.
    case needsSetup
    case ready
}

enum BackendError: LocalizedError {
    case notConfigured
    case deleteFailed
    case server(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return String(localized: "This build can't connect yet.")
        case .deleteFailed: return String(localized: "We couldn't delete your account. Try again later.")
        case .server(let message): return message
        }
    }
}

/// The app's single connection to GRAFT's backend. Row level security on the server decides
/// what this patient can read and write; nothing here is trusted for that.
@MainActor
@Observable
final class Backend {
    static let shared = Backend()

    let client: SupabaseClient?
    private(set) var phase: AppPhase = .loading
    private(set) var patient: PatientRow?
    private(set) var clinic: ClinicRow?
    private(set) var procedure: ProcedureRow?
    private(set) var overrides: [ContentOverride] = []
    private(set) var sessions: [SessionRow] = []
    /// Active (not revoked) consents, by kind.
    private(set) var consents: [String: ConsentRow] = [:]
    /// Milestone months (3, 6, 9, 12) the patient has already rated.
    private(set) var ratedMonths: Set<Int> = []
    /// An invite token from a link, kept until it is redeemed.
    private(set) var pendingInvite: String?

    private static let inviteKey = "graft.pendingInvite"

    init() {
        if let url = AppConfig.supabaseURL, let key = AppConfig.supabaseKey {
            client = SupabaseClient(
                supabaseURL: url,
                supabaseKey: key,
                options: SupabaseClientOptions(auth: .init(redirectToURL: AppConfig.authCallback, emitLocalSessionAsInitialSession: true))
            )
        } else {
            client = nil
        }
        pendingInvite = UserDefaults.standard.string(forKey: Self.inviteKey)
    }

    // MARK: - State

    func refresh() async {
        guard let client, let session = client.auth.currentSession else {
            clear()
            phase = .signedOut
            return
        }
        do {
            let userId = session.user.id.uuidString.lowercased()
            let patients: [PatientRow] = try await client.from("patients")
                .select("id, clinic_id, first_name, language")
                .eq("user_id", value: userId)
                .limit(1)
                .execute()
                .value
            guard let p = patients.first else {
                clear()
                phase = .needsClinic
                return
            }
            patient = p
            let clinics: [ClinicRow] = try await client.from("clinics")
                .select("id, name, primary_color, whatsapp, review_google_url, review_trustpilot_url")
                .eq("id", value: p.clinicId)
                .limit(1)
                .execute()
                .value
            clinic = clinics.first
            let procedures: [ProcedureRow] = try await client.from("procedures")
                .select("id, op_date, technique, grafts, zones")
                .eq("patient_id", value: p.id)
                .order("op_date", ascending: false)
                .limit(1)
                .execute()
                .value
            procedure = procedures.first
            let rows: [OverrideRow] = (try? await client.from("content_overrides")
                .select("content_key, language, body")
                .eq("clinic_id", value: p.clinicId)
                .execute()
                .value) ?? []
            overrides = rows.map { ContentOverride(contentKey: $0.contentKey, language: $0.language, body: $0.body) }
            let consentRows: [ConsentRow] = (try? await client.from("consents")
                .select("id, kind, version, granted_at, revoked_at")
                .eq("patient_id", value: p.id)
                .execute()
                .value) ?? []
            consents = Dictionary(consentRows.filter { $0.revokedAt == nil }.map { ($0.kind, $0) }, uniquingKeysWith: { a, _ in a })
            let ratingRows: [RatingRow] = (try? await client.from("ratings")
                .select("month")
                .eq("patient_id", value: p.id)
                .execute()
                .value) ?? []
            ratedMonths = Set(ratingRows.map(\.month))
            if let procedure {
                sessions = (try? await client.from("photo_sessions")
                    .select("id, planned_day, due_date, taken_at")
                    .eq("procedure_id", value: procedure.id)
                    .order("planned_day")
                    .execute()
                    .value) ?? []
                Reminders.schedule(sessions)
            }
            await uploadPendingPhotos()
            phase = procedure == nil ? .needsSetup : .ready
        } catch {
            // Keep whatever we had; a later refresh retries. A signed-out session lands here too.
            if patient == nil { phase = .needsClinic }
        }
    }

    private func clear() {
        patient = nil
        clinic = nil
        procedure = nil
        overrides = []
        sessions = []
        consents = [:]
        ratedMonths = []
    }

    // MARK: - Satisfaction, reviews, referrals

    /// The score and note go to the clinic as given. The review links are shown to every patient
    /// from month 9 whatever the score: asking only happy patients (review gating) is not allowed.
    func submitRating(month: Int, score: Int, note: String) async throws {
        guard let client, let patient else { throw BackendError.notConfigured }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        try await client.from("ratings")
            .insert(NewRating(patient_id: patient.id, month: month, score: score, note: trimmed.isEmpty ? nil : String(trimmed.prefix(500))))
            .execute()
        ratedMonths.insert(month)
    }

    /// The patient's personal link to the clinic's page. Tracking only: no reward or payment.
    func referralLink() async throws -> URL {
        guard let client, let origin = AppConfig.webOrigin else { throw BackendError.notConfigured }
        let code: String = try await client.rpc("my_referral_code").execute().value
        return origin.appendingPathComponent("r").appendingPathComponent(code)
    }

    // MARK: - Consents (versioned, timestamped by the server, revocable)

    func hasConsent(_ kind: ConsentKind) -> Bool {
        consents[kind.rawValue] != nil
    }

    /// Records a consent with the version and a fingerprint of the exact text the patient read.
    func grant(_ kind: ConsentKind, version: String, language: String, fingerprint: String) async throws {
        guard let client, let patient else { throw BackendError.notConfigured }
        try await client.from("consents")
            .insert(NewConsent(patient_id: patient.id, kind: kind.rawValue, version: version, language: language, text_sha256: fingerprint))
            .execute()
        await refresh()
    }

    /// Withdraws a consent. Withdrawing (a) also deletes the photos already on the server.
    func revoke(_ kind: ConsentKind) async throws {
        guard let client, let row = consents[kind.rawValue] else { return }
        let now = ISO8601DateFormatter().string(from: Date())
        try await client.from("consents").update(RevokeUpdate(revoked_at: now)).eq("id", value: row.id).execute()
        if kind == .a { await deleteServerPhotos() }
        await refresh()
    }

    // MARK: - Photo uploads (only with consent a)

    /// Sends photos that are on this iPhone but not yet with the clinic. Does nothing without consent (a).
    func uploadPendingPhotos() async {
        guard let client, let patient, hasConsent(.a) else { return }
        let bucket = client.storage.from("patient-photos")
        let formatter = ISO8601DateFormatter()
        for photo in PhotoStore.shared.photos where !photo.uploaded {
            guard let session = sessions.first(where: { $0.plannedDay == photo.day }), let data = PhotoStore.shared.data(photo) else { continue }
            let path = "\(patient.clinicId)/\(patient.id)/\(photo.id.uuidString.lowercased()).jpg"
            do {
                _ = try await bucket.upload(path, data: data, options: FileOptions(contentType: "image/jpeg", upsert: false))
                try await client.from("photos").insert(NewPhoto(
                    patient_id: patient.id,
                    session_id: session.id,
                    angle: photo.angle.rawValue,
                    storage_path: path,
                    taken_at: formatter.string(from: photo.takenAt),
                    aligned: photo.shift != nil
                )).execute()
                PhotoStore.shared.markUploaded(photo.id)
            } catch {
                // Try again on the next refresh; nothing is lost, the photo stays on the iPhone.
                continue
            }
        }
    }

    private func deleteServerPhotos() async {
        guard let client, let patient else { return }
        let bucket = client.storage.from("patient-photos")
        let folder = "\(patient.clinicId)/\(patient.id)"
        if let files = try? await bucket.list(path: folder), !files.isEmpty {
            _ = try? await bucket.remove(paths: files.map { "\(folder)/\($0.name)" })
        }
        _ = try? await client.from("photos").delete().eq("patient_id", value: patient.id).execute()
        PhotoStore.shared.markAllNotUploaded()
    }

    // MARK: - Photo sessions

    /// The session to photograph now: the earliest untaken one that is due, or missed by up to two days.
    var sessionDueNow: SessionRow? {
        let today = LocalDate.today()
        return sessions.first { s in
            guard s.takenAt == nil, let due = LocalDate(iso: s.dueDate) else { return false }
            let late = today.days(since: due)
            return late >= 0 && late <= ShotSchedule.missedGraceDays
        }
    }

    var nextSession: SessionRow? {
        let today = LocalDate.today()
        return sessions.first { s in
            guard s.takenAt == nil, let due = LocalDate(iso: s.dueDate) else { return false }
            return due >= today
        }
    }

    /// Counts a product event for the clinic's reports (no health data, cleared from the patient on deletion).
    func track(_ kind: EngagementKind) async {
        guard let client, let patient else { return }
        _ = try? await client.from("engagement_events").insert(NewEvent(patient_id: patient.id, kind: kind.rawValue)).execute()
    }

    /// A red-flag symptom the patient tapped: the clinic sees it in its "needs attention" list.
    /// It records the symptom only, never a diagnosis.
    func reportFlag(_ symptomKey: String) async {
        guard let client, let patient else { return }
        _ = try? await client.from("alerts").insert(NewAlert(patient_id: patient.id, symptom: symptomKey)).execute()
    }

    /// Records that the photos were taken. The date goes to the clinic; the photos do not.
    func markTaken(sessionId: String) async {
        guard let client else { return }
        let now = ISO8601DateFormatter().string(from: Date())
        _ = try? await client.from("photo_sessions").update(TakenUpdate(taken_at: now)).eq("id", value: sessionId).execute()
        await refresh()
    }

    // MARK: - Sign-in

    /// Emails a sign-in link (and, with a custom template, a 6-digit code). Creates the account if new.
    func sendSignInEmail(to email: String) async throws {
        guard let client else { throw BackendError.notConfigured }
        try await client.auth.signInWithOTP(email: email, redirectTo: AppConfig.authCallback, shouldCreateUser: true)
    }

    func verify(email: String, code: String) async throws {
        guard let client else { throw BackendError.notConfigured }
        _ = try await client.auth.verifyOTP(email: email, token: code, type: .email)
        await refresh()
    }

    /// graft://auth-callback?... from the sign-in email, or graft://invite/<token> from an invite page.
    func handle(url: URL) async {
        if url.host == "invite" {
            let token = url.lastPathComponent
            if token.count == 64, token.allSatisfy({ $0.isHexDigit }) {
                pendingInvite = token
                UserDefaults.standard.set(token, forKey: Self.inviteKey)
            }
            await refresh()
            return
        }
        guard let client, url.host == "auth-callback" else { return }
        _ = try? await client.auth.session(from: url)
        await refresh()
    }

    func signOut() async {
        try? await client?.auth.signOut()
        clear()
        phase = .signedOut
    }

    // MARK: - Joining a clinic and setup

    /// Redeems the pending invite, or joins with the clinic's six-character code.
    func join(clinicCode: String, firstName: String, language: String) async throws {
        guard let client else { throw BackendError.notConfigured }
        let name = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let token = pendingInvite {
            try await client.rpc("redeem_invite", params: RedeemInviteParams(p_token: token, p_first_name: name.isEmpty ? nil : name, p_language: language)).execute()
            pendingInvite = nil
            UserDefaults.standard.removeObject(forKey: Self.inviteKey)
        } else {
            try await client.rpc("join_clinic", params: JoinClinicParams(p_code: clinicCode, p_first_name: name, p_language: language)).execute()
        }
        await refresh()
    }

    func forgetInvite() {
        pendingInvite = nil
        UserDefaults.standard.removeObject(forKey: Self.inviteKey)
    }

    /// Saves the procedure and plans the 25 photo sessions from it.
    func saveSetup(opDate: LocalDate, technique: String, grafts: Int?, zones: [String]) async throws {
        guard let client, let patient else { throw BackendError.notConfigured }
        let created: IdRow = try await client.from("procedures")
            .insert(NewProcedure(patient_id: patient.id, op_date: opDate.iso, technique: technique, grafts: grafts, zones: zones), returning: .representation)
            .select("id")
            .single()
            .execute()
            .value
        let sessions = ShotSchedule.shots(opDate: opDate).map {
            NewSession(patient_id: patient.id, procedure_id: created.id, planned_day: $0.day, due_date: $0.due.iso)
        }
        try await client.from("photo_sessions").insert(sessions).execute()
        await Reminders.requestPermission()
        await refresh()
    }

    // MARK: - Account deletion (guideline 5.1.1(v))

    /// Deletes the account on the server: photos, records and sign-in. Only anonymous counts remain.
    func deleteAccount() async throws {
        guard let client, let origin = AppConfig.webOrigin else { throw BackendError.notConfigured }
        let session = try await client.auth.session
        var request = URLRequest(url: origin.appendingPathComponent("api/account/delete"))
        request.httpMethod = "POST"
        request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        let (_, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 204 else { throw BackendError.deleteFailed }
        try? await client.auth.signOut()
        forgetInvite()
        PhotoStore.shared.deleteAll()
        Reminders.clear()
        clear()
        phase = .signedOut
    }
}
