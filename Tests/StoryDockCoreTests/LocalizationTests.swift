import Testing
import Foundation
@testable import StoryDockCore

/// Localization files live in `Resources/<lang>.lproj` (package root) and are copied into
/// `StoryDock.app/Contents/Resources` by `Scripts/build-app.sh`. These tests read them from the
/// source tree and pin the language by loading one `.lproj` directly, so they never depend on the
/// language of the machine running `swift test`.
enum LocalizationFixture {
    static let languages = ["en", "it"]

    static let resources: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // StoryDockCoreTests
        .deletingLastPathComponent()  // Tests
        .deletingLastPathComponent()  // package root
        .appendingPathComponent("Resources", isDirectory: true)

    static let sources: URL = resources.deletingLastPathComponent().appendingPathComponent("Sources", isDirectory: true)

    static func lproj(_ lang: String) -> URL {
        resources.appendingPathComponent("\(lang).lproj", isDirectory: true)
    }

    /// Loads one language only: the `.lproj` folder itself is used as the bundle.
    static func l10n(_ lang: String) -> L10n {
        L10n(bundle: Bundle(url: lproj(lang))!, locale: Locale(identifier: lang))
    }

    static func strings(_ lang: String) -> [String: String] {
        let url = lproj(lang).appendingPathComponent("Localizable.strings")
        return (NSDictionary(contentsOf: url) as? [String: String]) ?? [:]
    }

    static func stringsdict(_ lang: String) -> [String: [String: Any]] {
        let url = lproj(lang).appendingPathComponent("Localizable.stringsdict")
        return (NSDictionary(contentsOf: url) as? [String: [String: Any]]) ?? [:]
    }

    /// Every text a key can produce: the `.strings` value, or every variant of a `.stringsdict` entry.
    static func texts(_ lang: String) -> [String: [String]] {
        var result = strings(lang).mapValues { [$0] }
        for (key, entry) in stringsdict(lang) {
            var values: [String] = []
            for (name, value) in entry {
                if let s = value as? String, name == "NSStringLocalizedFormatKey" { values.append(s) }
                if let rule = value as? [String: Any] {
                    for (k, v) in rule where !k.hasPrefix("NSString") { if let s = v as? String { values.append(s) } }
                }
            }
            result[key, default: []].append(contentsOf: values)
        }
        return result
    }

    /// Format specifiers of a text, sorted: `%@`, `%lld`, `%ld`, `%d`, `%#@name@`.
    static func specifiers(_ text: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: #"%(#@[A-Za-z]+@|@|lld|ld|d)"#)
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).map { (text as NSString).substring(with: $0.range) }.sorted()
    }
}

@Suite struct LocalizationTests {
    @Test func resourceFilesExistForBothLanguages() {
        for lang in LocalizationFixture.languages {
            let dir = LocalizationFixture.lproj(lang)
            #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Localizable.strings").path), "\(lang)")
            #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Localizable.stringsdict").path), "\(lang)")
            #expect(!LocalizationFixture.strings(lang).isEmpty, "\(lang) Localizable.strings unreadable or empty")
            #expect(!LocalizationFixture.stringsdict(lang).isEmpty, "\(lang) Localizable.stringsdict unreadable or empty")
        }
    }

    @Test func englishAndItalianHaveTheSameKeys() {
        let en = LocalizationFixture.texts("en"), it = LocalizationFixture.texts("it")
        #expect(Set(en.keys).subtracting(it.keys).sorted() == [], "keys only in en")
        #expect(Set(it.keys).subtracting(en.keys).sorted() == [], "keys only in it")
        #expect(Set(LocalizationFixture.stringsdict("en").keys) == Set(LocalizationFixture.stringsdict("it").keys))
    }

    @Test func noValueIsEmpty() {
        for lang in LocalizationFixture.languages {
            for (key, values) in LocalizationFixture.texts(lang) {
                #expect(!values.isEmpty, "\(lang): \(key) has no value")
                for value in values {
                    #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(lang): \(key) is empty")
                }
            }
        }
    }

    @Test func placeholdersMatchBetweenLanguages() {
        let en = LocalizationFixture.strings("en"), it = LocalizationFixture.strings("it")
        for (key, enValue) in en {
            guard let itValue = it[key] else { continue }
            #expect(LocalizationFixture.specifiers(enValue) == LocalizationFixture.specifiers(itValue), "\(key)")
            #expect(LocalizationFixture.specifiers(enValue) == LocalizationFixture.specifiers(key)
                    || key.hasPrefix("error.") || key.hasPrefix("summary."), "\(key): placeholders differ from key")
        }
    }

    /// SwiftUI keys are the Italian source text, so in it.lproj each value equals its key.
    @Test func italianSwiftUIValuesEqualTheirKeys() {
        for (key, value) in LocalizationFixture.strings("it") where !key.hasPrefix("error.") && !key.hasPrefix("summary.") {
            #expect(value == key, "it.lproj: \(key)")
        }
    }

    /// Every literal passed to a localizing SwiftUI API (or `String(localized:)`) in the app target
    /// must exist in both languages.
    @Test func everySwiftUIKeyUsedInCodeExistsInBothLanguages() throws {
        let dir = LocalizationFixture.sources.appendingPathComponent("StoryDock", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        #expect(!files.isEmpty)
        let call = try NSRegularExpression(pattern:
            #"(?:\b(?:Text|Button|Label|Toggle|TextField|SecureField|Picker|ProgressView|Window|WindowGroup|LocalizedStringKey|accessibilityLabel|help)\(\s*|String\(localized:\s*)"((?:[^"\\]|\\.)*)""#)
        var literals: [String] = []
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            let range = NSRange(source.startIndex..., in: source)
            for match in call.matches(in: source, range: range) {
                literals.append((source as NSString).substring(with: match.range(at: 1)))
            }
        }
        #expect(literals.count > 40, "scanner found too few literals: \(literals.count)")
        for lang in LocalizationFixture.languages {
            let keys = Array(LocalizationFixture.strings(lang).keys)
            for literal in literals {
                let pattern = Self.keyPattern(forSwiftLiteral: literal)
                let regex = try NSRegularExpression(pattern: pattern)
                let found = keys.contains { regex.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil }
                #expect(found, "\(lang): missing key for literal \"\(literal)\"")
            }
        }
    }

    /// `"Totale: \(a) di \(b)"` -> `^Totale: %(@|lld|ld|d) di %(@|lld|ld|d)$`, with `\"` unescaped.
    static func keyPattern(forSwiftLiteral literal: String) -> String {
        var pattern = "^"
        var rest = Substring(literal)
        while let start = rest.range(of: "\\(") {
            pattern += NSRegularExpression.escapedPattern(for: unescape(rest[..<start.lowerBound]))
            var depth = 1
            var index = start.upperBound
            while index < rest.endIndex, depth > 0 {
                if rest[index] == "(" { depth += 1 } else if rest[index] == ")" { depth -= 1 }
                index = rest.index(after: index)
            }
            pattern += "%(@|lld|ld|d)"
            rest = rest[index...]
        }
        pattern += NSRegularExpression.escapedPattern(for: unescape(rest)) + "$"
        return pattern
    }

    private static func unescape(_ s: Substring) -> String {
        s.replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
    }

    /// Every StoryDockCore key exists in both languages, and the Italian in-code fallback equals it.lproj.
    @Test func everyCoreKeyExistsInBothLanguages() {
        let en = LocalizationFixture.l10n("en"), it = LocalizationFixture.l10n("it")
        let itStrings = LocalizationFixture.strings("it")
        for error in AppError.allCases {
            let entry = error.localization
            #expect(en.lookup(entry.key) != nil, "en: \(entry.key)")
            #expect(it.lookup(entry.key) != nil, "it: \(entry.key)")
            #expect(itStrings[entry.key] == entry.italian, "it.lproj differs from code fallback: \(entry.key)")
        }
        for entry in SectionSummary.localizations {
            #expect(en.lookup(entry.key) != nil, "en: \(entry.key)")
            #expect(it.lookup(entry.key) != nil, "it: \(entry.key)")
            #expect(itStrings[entry.key] == entry.italian, "it.lproj differs from code fallback: \(entry.key)")
        }
        #expect(en.lookup(SectionSummary.toDownloadKey) != nil)
        #expect(it.lookup(SectionSummary.toDownloadKey) != nil)
    }

    @Test func pluralsInItalian() {
        let it = LocalizationFixture.l10n("it")
        #expect(SectionSummary.toDownloadText(1, l10n: it) == "1 traccia da scaricare")
        #expect(SectionSummary.toDownloadText(2, l10n: it) == "2 tracce da scaricare")
        #expect(SectionSummary.toDownloadText(11, l10n: it) == "11 tracce da scaricare")
    }

    @Test func pluralsInEnglish() {
        let en = LocalizationFixture.l10n("en")
        #expect(SectionSummary.toDownloadText(1, l10n: en) == "1 track to download")
        #expect(SectionSummary.toDownloadText(2, l10n: en) == "2 tracks to download")
        #expect(SectionSummary.toDownloadText(11, l10n: en) == "11 tracks to download")
    }

    /// Without any bundle (e.g. `storydock-probe`, `swift run`) the Italian source text is used, plurals included.
    @Test func sourceFallbackIsItalian() {
        #expect(SectionSummary.toDownloadText(1, l10n: .source) == "1 traccia da scaricare")
        #expect(SectionSummary.toDownloadText(3, l10n: .source) == "3 tracce da scaricare")
        #expect(AppError.codiceVuoto.message(in: .source) == "Scrivi il codice da collegare.")
        let empty = L10n(bundle: Bundle(url: FileManager.default.temporaryDirectory)!, locale: Locale(identifier: "en"))
        #expect(AppError.reteAssente.message(in: empty) == "Manca la connessione a Internet. Controlla il Wi-Fi e riprova.")
        #expect(SectionSummary.toDownloadText(2, l10n: empty) == "2 tracce da scaricare")
    }

    @Test func errorMessagesInBothLanguages() {
        let en = LocalizationFixture.l10n("en"), it = LocalizationFixture.l10n("it")
        #expect(AppError.linkScaduto.message(in: en)
                == "The download link has expired or the download is incomplete. Go back to the library and try again.")
        #expect(AppError.linkScaduto.message(in: it)
                == "Il link di download è scaduto o lo scaricamento è incompleto. Torna alla libreria e riprova.")
        for error in AppError.allCases {
            let english = error.message(in: en), italian = error.message(in: it)
            #expect(english != italian, "\(error) not translated")
            #expect(!english.contains("error."), "\(error) shows its key")
            for text in [english, italian] {
                #expect(text.range(of: #"\bK\d"#, options: .regularExpression) == nil)
                #expect(!text.contains("MKI"))
            }
        }
    }
}
