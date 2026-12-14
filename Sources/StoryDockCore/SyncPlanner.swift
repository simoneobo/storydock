import Foundation

public enum TrackStatus: Equatable, Sendable {
    case upToDate, presentUnverified, missing, needsUpdate, sectionChanged
}

public struct TrackPlan: Equatable, Sendable {
    public let directory: String
    public let name: String
    public let chapter: Chapter
    public let status: TrackStatus
}

public struct SectionPlan: Equatable, Sendable {
    public let title: String
    public let directory: String
    /// Only chapters with an `audioUrl`. Chapters without one are omitted, but still consume their track number.
    public let tracks: [TrackPlan]
    /// True when no chapter of this section has an `audioUrl`.
    public let noContentMessage: Bool
}

extension Array where Element == SectionPlan {
    /// True when there are no sections, or no section has any downloadable chapter.
    public var noContentMessage: Bool { allSatisfy { $0.tracks.isEmpty } }
}

/// Status precedence: sectionChanged > needsUpdate > upToDate / presentUnverified; absent file = missing.
public func makePlan(sections: [Section], state: SyncState, localSize: (String, String) -> Int64?) -> [SectionPlan] {
    sections.compactMap { section -> SectionPlan? in
        guard let directory = section.directory else { return nil }
        var tracks: [TrackPlan] = []
        for (index, chapter) in section.chapters.enumerated() {
            guard let url = chapter.audioUrl else { continue }
            let name = section.trackName(at: index)
            let status: TrackStatus
            if let size = localSize(directory, name) {
                if let record = state.tracks[SyncState.key(directory: directory, name: name)] {
                    if !sameResource(record.audioUrl, url) {
                        status = .sectionChanged
                    } else if record.lastUpdate != chapter.lastUpdate || record.size != size {
                        status = .needsUpdate
                    } else {
                        status = .upToDate
                    }
                } else {
                    status = .presentUnverified
                }
            } else {
                status = .missing
            }
            tracks.append(TrackPlan(directory: directory, name: name, chapter: chapter, status: status))
        }
        return SectionPlan(title: section.title, directory: directory, tracks: tracks, noContentMessage: tracks.isEmpty)
    }
}

/// True when `stored` and `fresh` point to the same resource: same scheme, host, port and path.
/// Query and fragment are ignored (signed audio links change them at every call).
/// If `stored` cannot be parsed, falls back to comparing the full strings.
func sameResource(_ stored: String, _ fresh: URL) -> Bool {
    guard let a = URLComponents(string: stored),
          let b = URLComponents(url: fresh, resolvingAgainstBaseURL: false) else {
        return stored == fresh.absoluteString
    }
    return a.scheme == b.scheme && a.host == b.host && a.port == b.port && a.path == b.path
}
