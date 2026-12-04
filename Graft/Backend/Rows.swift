import Foundation

/// Rows as the database returns them (snake_case columns, mapped explicitly).

struct PatientRow: Decodable, Equatable {
    let id: String
    let clinicId: String
    let firstName: String
    let language: String

    enum CodingKeys: String, CodingKey {
        case id
        case clinicId = "clinic_id"
        case firstName = "first_name"
        case language
    }
}

struct ClinicRow: Decodable, Equatable {
    let id: String
    let name: String
    let primaryColor: String
    let whatsapp: String?
    let reviewGoogleUrl: String?
    let reviewTrustpilotUrl: String?

    enum CodingKeys: String, CodingKey {
        case id, name, whatsapp
        case primaryColor = "primary_color"
        case reviewGoogleUrl = "review_google_url"
        case reviewTrustpilotUrl = "review_trustpilot_url"
    }
}

struct ProcedureRow: Decodable, Equatable {
    let id: String
    let opDate: String
    let technique: String
    let grafts: Int?
    let zones: [String]

    enum CodingKeys: String, CodingKey {
        case id, technique, grafts, zones
        case opDate = "op_date"
    }
}

struct OverrideRow: Decodable {
    let contentKey: String
    let language: String
    let body: String

    enum CodingKeys: String, CodingKey {
        case contentKey = "content_key"
        case language, body
    }
}

struct SessionRow: Decodable, Hashable, Identifiable {
    let id: String
    let plannedDay: Int
    let dueDate: String
    let takenAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case plannedDay = "planned_day"
        case dueDate = "due_date"
        case takenAt = "taken_at"
    }
}

struct ConsentRow: Decodable, Equatable {
    let id: String
    let kind: String
    let version: String
    let grantedAt: String
    let revokedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, kind, version
        case grantedAt = "granted_at"
        case revokedAt = "revoked_at"
    }
}

struct NewConsent: Encodable {
    let patient_id: String
    let kind: String
    let version: String
    let language: String
    let text_sha256: String
}

struct RevokeUpdate: Encodable {
    let revoked_at: String
}

struct NewPhoto: Encodable {
    let patient_id: String
    let session_id: String
    let angle: String
    let storage_path: String
    let taken_at: String
    let aligned: Bool
}

/// Product metrics for the clinic's reports. Never health data.
enum EngagementKind: String {
    case reviewLinkClick = "review_link_click"
    case whatsappOpen = "whatsapp_open"
    case normalCheck = "normal_check"
    case timelapseExport = "timelapse_export"
}

struct NewEvent: Encodable {
    let patient_id: String
    let kind: String
}

struct NewAlert: Encodable {
    let patient_id: String
    let symptom: String
}

struct RatingRow: Decodable {
    let month: Int
}

struct NewRating: Encodable {
    let patient_id: String
    let month: Int
    let score: Int
    let note: String?
}

struct TakenUpdate: Encodable {
    let taken_at: String
}

struct IdRow: Decodable {
    let id: String
}

struct NewProcedure: Encodable {
    let patient_id: String
    let op_date: String
    let technique: String
    let grafts: Int?
    let zones: [String]
}

struct NewSession: Encodable {
    let patient_id: String
    let procedure_id: String
    let planned_day: Int
    let due_date: String
}

struct RedeemInviteParams: Encodable {
    let p_token: String
    let p_first_name: String?
    let p_language: String?
}

struct JoinClinicParams: Encodable {
    let p_code: String
    let p_first_name: String
    let p_language: String?
}
