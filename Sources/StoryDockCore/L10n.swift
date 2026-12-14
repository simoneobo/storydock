import Foundation

/// Source of the user-facing text produced by StoryDockCore (error messages, card summaries).
///
/// The translations live in the app bundle: `StoryDock.app/Contents/Resources/<lang>.lproj/`
/// (`Localizable.strings` and `Localizable.stringsdict`, copied from `Resources/` by `Scripts/build-app.sh`).
/// The system picks the language from the Mac's preferred languages: Italian, otherwise English
/// (`CFBundleDevelopmentRegion` is `en`). Every key also has its Italian text in code: it is used when
/// the bundle has no translations (`storydock-probe`, `swift run`), so those stay Italian.
public struct L10n: Sendable {
    /// nil: no lookup, Italian source text only.
    let bundle: Bundle?
    /// Locale used for plural rules and number formatting.
    public let locale: Locale

    public init(bundle: Bundle?, locale: Locale) {
        self.bundle = bundle
        self.locale = locale
    }

    /// The app's main bundle in the language the system chose for it.
    public static var main: L10n {
        L10n(bundle: .main, locale: Locale(identifier: Bundle.main.preferredLocalizations.first ?? "it"))
    }

    /// Italian source text, no bundle lookup.
    public static let source = L10n(bundle: nil, locale: Locale(identifier: "it"))

    private static let missing = "\u{1}__missing__"

    /// Translation of `key`, or nil when the bundle does not have it.
    func lookup(_ key: String) -> String? {
        guard let bundle else { return nil }
        let value = bundle.localizedString(forKey: key, value: Self.missing, table: nil)
        return value == Self.missing ? nil : value
    }

    /// Text for `key`; `italian` when there is no translation.
    func tr(_ key: String, italian: String) -> String {
        lookup(key) ?? italian
    }

    /// Plural text for `count` (`Localizable.stringsdict` entry with one `%ld` argument).
    /// Without a translation: `one`/`other` Italian formats, each with one `%ld`.
    func plural(_ key: String, count: Int, one: String, other: String) -> String {
        let format = lookup(key) ?? (count == 1 ? one : other)
        return String(format: format, locale: locale, count)
    }
}
