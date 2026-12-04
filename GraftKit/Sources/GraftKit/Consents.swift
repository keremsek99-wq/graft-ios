import CryptoKit
import Foundation

/// a: photos to the clinic for follow-up · b_blur / b_face: timelapse in the clinic's marketing,
/// blurred or face visible, each its own consent · c: marketing messages.
public enum ConsentKind: String, CaseIterable, Codable, Sendable {
    case a
    case b_blur
    case b_face
    case c
}

public struct ConsentText: Codable, Sendable {
    public let kind: ConsentKind
    public let title: Localized
    public let body: Localized
}

/// The consent wording the patient reads. Every text is a draft: HUKUK ONAYI GEREKİR.
/// The version and a SHA-256 of the exact text shown are stored with each consent.
public struct ConsentCatalog: Codable, Sendable {
    public let review: String
    public let version: String
    public let texts: [ConsentText]

    public static func bundled() throws -> ConsentCatalog {
        guard let url = Bundle.module.url(forResource: "consents", withExtension: "json") else {
            throw GuideContent.LoadError.missingResource
        }
        return try JSONDecoder().decode(ConsentCatalog.self, from: Data(contentsOf: url))
    }

    /// The text as shown, with the clinic's name filled in.
    public func rendered(_ kind: ConsentKind, language: String, clinic: String) -> (title: String, body: String)? {
        guard let text = texts.first(where: { $0.kind == kind }) else { return nil }
        return (
            text.title.text(language).replacingOccurrences(of: "{clinic}", with: clinic),
            text.body.text(language).replacingOccurrences(of: "{clinic}", with: clinic)
        )
    }

    /// Lower-case hex SHA-256 of what the patient saw (title, blank line, body).
    public static func fingerprint(title: String, body: String) -> String {
        sha256(title + "\n\n" + body)
    }

    public static func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
