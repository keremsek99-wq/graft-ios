import Foundation

/// Build-time settings from Info.plist. The publishable key is injected by CI from the
/// repository variable SUPABASE_PUBLISHABLE_KEY; without it the app runs the sample day only.
enum AppConfig {
    private static func string(_ key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.hasPrefix("$(") ? nil : trimmed
    }

    static let supabaseURL: URL? = string("GraftSupabaseURL").flatMap(URL.init(string:))
    static let supabaseKey: String? = string("GraftSupabaseKey")
    static let webOrigin: URL? = string("GraftWebOrigin").flatMap(URL.init(string:))

    /// Where the sign-in email's link brings the user back into the app.
    static let authCallback = URL(string: "graft://auth-callback")!

    static var isConfigured: Bool { supabaseURL != nil && supabaseKey != nil }

    /// Languages the clinic content and the database support.
    static let languages = ["en", "de", "es", "fr", "ar", "tr"]

    static var deviceLanguage: String {
        let code = Locale.current.language.languageCode?.identifier ?? "en"
        return languages.contains(code) ? code : "en"
    }
}
