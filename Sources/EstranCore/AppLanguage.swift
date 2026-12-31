import Foundation

/// The language of the app, kept in the same per-app setting that System Settings edits.
public enum AppLanguage {
    /// Each language under its own name, so that anyone can find theirs.
    public static let all: [(code: String, name: String)] = [
        ("en", "English"), ("fr", "Français"), ("de", "Deutsch"), ("es", "Español"), ("it", "Italiano"),
        ("pt-BR", "Português (Brasil)"), ("ja", "日本語"), ("zh-Hans", "简体中文"),
    ]

    private static var key: CFString { "AppleLanguages" as CFString }

    /// nil follows the Mac.
    public static var current: String? {
        let value = CFPreferencesCopyValue(key, Paths.studioID as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard let chosen = (value as? [String])?.first else { return nil }
        return Bundle.preferredLocalizations(from: all.map(\.code), forPreferences: [chosen]).first
    }

    /// Read by each process when it starts, so both have to be opened again.
    public static func set(_ code: String?) {
        for app in [Paths.engineID, Paths.studioID] {
            CFPreferencesSetAppValue(key, code.map { [$0] as CFArray }, app as CFString)
            CFPreferencesAppSynchronize(app as CFString)
        }
    }
}
