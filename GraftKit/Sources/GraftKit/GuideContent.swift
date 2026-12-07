import Foundation

/// A text in several languages. Missing languages fall back to English, then to the first language in alphabetical order.
public struct Localized: Hashable, Sendable, Codable {
    public private(set) var values: [String: String]

    public init(_ values: [String: String]) {
        self.values = values
    }

    public init(from decoder: Decoder) throws {
        values = try decoder.singleValueContainer().decode([String: String].self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(values)
    }

    /// `language` may be a full identifier such as "de-AT"; only its language code is used.
    public func text(_ language: String) -> String {
        let code = String(language.prefix(while: { $0 != "-" && $0 != "_" })).lowercased()
        return values[code] ?? values["en"] ?? values.keys.sorted().first.flatMap { values[$0] } ?? ""
    }

    public func replacing(_ language: String, with text: String) -> Localized {
        var copy = self
        copy.values[language] = text
        return copy
    }
}

public struct Phase: Hashable, Sendable, Codable, Identifiable {
    public struct Cards: Hashable, Sendable, Codable {
        public var doThis: Localized
        public var avoid: Localized
        public var normal: Localized

        enum CodingKeys: String, CodingKey {
            case doThis = "do"
            case avoid = "dont"
            case normal
        }
    }

    public let key: String
    public let fromDay: Int
    public let toDay: Int
    public var name: Localized
    public var cards: Cards

    public var id: String { key }
}

public struct Symptom: Hashable, Sendable, Codable, Identifiable {
    public enum Kind: String, Hashable, Sendable, Codable {
        /// Expected at this stage: a short explanation, no action.
        case normal
        /// "Write to your clinic": one tap opens the clinic's WhatsApp.
        case flag
    }

    public let key: String
    public let type: Kind
    public let fromDay: Int
    public let toDay: Int
    public var label: Localized
    public var explanation: Localized

    public var id: String { key }
}

/// A clinic's own wording for one text, from the panel's content editor.
/// `contentKey` examples: "phase.shedding.do", "phase.shedding.name", "symptom.fever.text".
public struct ContentOverride: Hashable, Sendable, Codable {
    public let contentKey: String
    public let language: String
    public let body: String

    public init(contentKey: String, language: String, body: String) {
        self.contentKey = contentKey
        self.language = language
        self.body = body
    }
}

/// The guide: phase cards and the "Is this normal?" list.
/// Every text is a draft until the clinic reviews it (KLİNİK ONAYI GEREKLİ).
public struct GuideContent: Sendable, Codable {
    public let review: String
    public let version: String
    public private(set) var phases: [Phase]
    public private(set) var symptoms: [Symptom]

    public enum LoadError: Error {
        case missingResource
    }

    public static func bundled() throws -> GuideContent {
        guard let url = Bundle.module.url(forResource: "content", withExtension: "json") else {
            throw LoadError.missingResource
        }
        return try JSONDecoder().decode(GuideContent.self, from: Data(contentsOf: url))
    }

    /// Applies the clinic's edits. Unknown keys are ignored, so an old app never breaks on new content.
    ///
    /// A clinic's wording replaces the draft in every language, not only in the languages it wrote:
    /// a patient whose language the clinic left out sees the clinic's English (or another language it
    /// wrote), never the GRAFT draft, so a draft can't contradict the clinic's own instructions.
    public func applying(_ overrides: [ContentOverride]) -> GuideContent {
        var copy = self
        let byKey = Dictionary(grouping: overrides, by: \.contentKey)
        for key in byKey.keys.sorted() {
            let rows = byKey[key] ?? []
            let clinic = Localized(Dictionary(rows.map { ($0.language, $0.body) }, uniquingKeysWith: { _, last in last }))
            let parts = key.split(separator: ".").map(String.init)
            guard parts.count == 3 else { continue }
            switch parts[0] {
            case "phase":
                guard let i = copy.phases.firstIndex(where: { $0.key == parts[1] }) else { continue }
                switch parts[2] {
                case "name": copy.phases[i].name = clinic
                case "do": copy.phases[i].cards.doThis = clinic
                case "dont": copy.phases[i].cards.avoid = clinic
                case "normal": copy.phases[i].cards.normal = clinic
                default: continue
                }
            case "symptom":
                guard let i = copy.symptoms.firstIndex(where: { $0.key == parts[1] }) else { continue }
                switch parts[2] {
                case "label": copy.symptoms[i].label = clinic
                case "text": copy.symptoms[i].explanation = clinic
                default: continue
                }
            default:
                continue
            }
        }
        return copy
    }
}
