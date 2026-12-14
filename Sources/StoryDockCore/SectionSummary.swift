import Foundation

/// Plain-words status of one section card. Never contains the section code or file names.
public struct SectionSummary: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case upToDate, unverified, toDownload, changed, confirmed, empty
    }

    public let kind: Kind
    public let toDownload: Int
    public let hasChangedSection: Bool
    /// Localized with `l10n` (default: the app bundle's language).
    public let text: String

    /// `confirmed`: the user already confirmed re-download of a changed section.
    public init(tracks: [TrackPlan], confirmed: Bool = false, l10n: L10n = .main) {
        var download = 0
        var changed = false
        var unverified = false
        for track in tracks {
            switch track.status {
            case .missing, .needsUpdate: download += 1
            case .sectionChanged: changed = true
            case .presentUnverified: unverified = true
            case .upToDate: break
            }
        }
        toDownload = download
        hasChangedSection = changed
        if tracks.isEmpty {
            kind = .empty
        } else if changed && confirmed {
            kind = .confirmed
        } else if changed {
            kind = .changed
        } else if download > 0 {
            kind = .toDownload
        } else if unverified {
            kind = .unverified
        } else {
            kind = .upToDate
        }
        if kind == .toDownload {
            text = Self.toDownloadText(download, l10n: l10n)
        } else {
            let entry = Self.localization(kind)
            text = l10n.tr(entry.key, italian: entry.italian)
        }
    }

    // MARK: Localization

    static let toDownloadKey = "summary.toDownload"

    /// "1 traccia da scaricare" / "N tracce da scaricare", with the plural rules of `l10n`.
    static func toDownloadText(_ count: Int, l10n: L10n) -> String {
        l10n.plural(toDownloadKey, count: count, one: "%ld traccia da scaricare", other: "%ld tracce da scaricare")
    }

    /// Key and Italian source text of every non-plural kind.
    static func localization(_ kind: Kind) -> (key: String, italian: String) {
        switch kind {
        case .empty: ("summary.empty", "Nessuna traccia disponibile")
        case .confirmed: ("summary.confirmed", "Confermata: verrà riscaricata")
        case .changed: ("summary.changed", "Sezione cambiata")
        case .unverified: ("summary.unverified", "Già sulla chiavetta")
        case .upToDate: ("summary.upToDate", "Aggiornata")
        case .toDownload: (toDownloadKey, "%ld tracce da scaricare")
        }
    }

    static var localizations: [(key: String, italian: String)] {
        [Kind.empty, .confirmed, .changed, .unverified, .upToDate].map(localization)
    }
}
