import Foundation

/// Offline demo wiring with synthetic stories, used to take screenshots.
///
/// It is enabled only by launching the app with the environment variable `STORYDOCK_DEMO=1`.
/// In demo mode the app makes no network request, never touches the Keychain, never reads or
/// writes `state.json`, and never touches `/Volumes`: the volume is a placeholder path that is
/// never read or written, and ejecting it does nothing. The stories are invented.
public enum DemoMode {
    public static var isEnabled: Bool {
        ProcessInfo.processInfo.environment["STORYDOCK_DEMO"] == "1"
    }

    @MainActor
    public static func makeModel() -> AppModel {
        AppModel(session: DemoSession(), sync: DemoSync(), volumes: DemoVolumes(), store: DemoTokenStore())
    }
}

struct DemoSession: SessionServicing {
    func signIn(email: String, password: String, remember: Bool) async throws {}
    func resumeFromStore() async -> Bool { true }
    func signOut() async {}
    var isSignedOut: Bool { get async { false } }
}

struct DemoTokenStore: TokenStore {
    func loadRefreshToken() -> String? { nil }
    func save(refreshToken: String) {}
    func clear() {}
}

struct DemoVolumes: VolumeProviding {
    /// Placeholder path: never created, read or written. Ejecting does nothing.
    func locate() -> [Volume] {
        [Volume(
            mountPoint: URL(fileURLWithPath: "/tmp/storydock-demo/FABA-BOX", isDirectory: true),
            freeSpace: { _ in Int64.max },
            ejectOperation: { _ in })]
    }
}

struct DemoSync: SyncServicing {
    private struct Story {
        let directory: String
        let title: String
        let tracks: Int
        /// Statuses of the tracks, in order; missing entries mean `.upToDate`.
        let statuses: [TrackStatus]
    }

    private static let stories: [Story] = [
        Story(directory: "D0001", title: "The Moonlight Garden", tracks: 4, statuses: []),
        Story(directory: "D0002", title: "Captain Pebble's Voyage", tracks: 5,
              statuses: [.upToDate, .upToDate, .missing, .missing, .missing]),
        Story(directory: "D0003", title: "The Little Clockmaker", tracks: 3,
              statuses: [.presentUnverified, .presentUnverified, .presentUnverified]),
        Story(directory: "D0004", title: "The Fox and the Lantern", tracks: 4, statuses: [])
    ]

    func loadPlan(volume: Volume) async throws -> [SectionPlan] {
        let sections = Self.sections()
        let base = makePlan(sections: sections, state: SyncState()) { _, _ in nil }
        return base.map { section in
            guard let story = Self.stories.first(where: { $0.directory == section.directory }) else { return section }
            let tracks = section.tracks.enumerated().map { index, track in
                TrackPlan(directory: track.directory, name: track.name, chapter: track.chapter,
                          status: index < story.statuses.count ? story.statuses[index] : .upToDate)
            }
            return SectionPlan(title: section.title, directory: section.directory, tracks: tracks,
                               noContentMessage: tracks.isEmpty)
        }
    }

    func pair(code: String) async throws -> Bool { false }

    func run(
        plan: [SectionPlan],
        volume: Volume,
        confirmedChangedSections: Set<String>,
        onEvent: @escaping @Sendable (SyncEvent) -> Void
    ) async throws -> SyncSummary {
        var done = 0
        for section in plan {
            for track in section.tracks {
                switch track.status {
                case .missing, .needsUpdate: break
                case .sectionChanged where confirmedChangedSections.contains(section.directory): break
                default: continue
                }
                onEvent(.trackStarted(dir: section.directory, name: track.name))
                let total: Int64 = 6_000_000
                for step in 1...10 {
                    try await Task.sleep(for: .milliseconds(120))
                    onEvent(.progress(bytes: total * Int64(step) / 10, total: total))
                }
                onEvent(.trackDone(dir: section.directory, name: track.name))
                done += 1
            }
        }
        return SyncSummary(done: done, failed: 0, skipped: 0)
    }

    /// Synthetic sections in the same JSON shape as the service answer. Links use the reserved
    /// `example.invalid` domain and are never requested.
    private static func sections() -> [Section] {
        let data: [[String: Any]] = stories.map { story in
            let chapters: [[String: Any]] = (1...story.tracks).map { number in
                [
                    "id": "\(story.directory)-\(number)",
                    "character": story.title,
                    "characterDir": story.directory,
                    "audioUrl": "https://example.invalid/\(story.directory)/\(number).mp3",
                    "lastUpdate": "2000-01-01T00:00:00.000000Z"
                ]
            }
            return ["sectionId": story.directory, "chapters": chapters]
        }
        guard let json = try? JSONSerialization.data(withJSONObject: ["data": data]),
              let response = try? JSONDecoder().decode(AudioResponse.self, from: json) else { return [] }
        return response.data
    }
}
