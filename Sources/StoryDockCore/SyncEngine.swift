import Foundation

public enum SyncEvent: Sendable {
    case trackStarted(dir: String, name: String)
    case progress(bytes: Int64, total: Int64?)
    case trackDone(dir: String, name: String)
    case trackFailed(dir: String, name: String, AppError)
}

public struct SyncSummary: Sendable, Equatable {
    public var done: Int
    public var failed: Int
    /// `sectionChanged` tracks not confirmed by the user.
    public var skipped: Int

    public init(done: Int, failed: Int, skipped: Int) {
        self.done = done
        self.failed = failed
        self.skipped = skipped
    }
}

/// Downloads the planned tracks to a local cache, installs them on the volume and records them in `SyncState`.
///
/// Error contract:
/// - every error thrown is an `AppError`, except `CancellationError`;
/// - `CancellationError` is thrown when the task running `run` is cancelled or the session was signed out
///   meanwhile: the state reached so far is already saved, no cached file and no `.part` are left;
/// - a failing track emits `.trackFailed` and the run continues, except for fatal causes that stop it:
///   `.chiavettaRimossa`, `.passwordErrata`, `.accessoNonSupportato`, `.statoIlleggibile`.
public actor SyncEngine {
    private let session: Session
    private let api: ServiceAPI
    private let downloader: Downloader
    private let cacheDirectory: URL
    private let statePath: URL

    public init(session: Session, api: ServiceAPI, downloader: Downloader, cacheDirectory: URL, statePath: URL) {
        self.session = session
        self.api = api
        self.downloader = downloader
        self.cacheDirectory = cacheDirectory
        self.statePath = statePath
    }

    /// Empty server data or chapters without audio give an empty plan (see `noContentMessage`), not an error.
    public func loadPlan(volume: Volume) async throws -> [SectionPlan] {
        do {
            let state = try SyncState.load(from: statePath)
            let token = try await session.validIdToken()
            let sections = try await api.audio(idToken: token)
            return makePlan(sections: sections, state: state) { volume.localSize(directory: $0, name: $1) }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw AppError(error)
        }
    }

    /// Pairs a code with the account. The code is only sent to the server, never logged.
    public func pair(code: String) async throws -> Bool {
        do {
            let token = try await session.validIdToken()
            return try await api.pair(code: code, idToken: token)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw AppError(error)
        }
    }

    public func run(
        plan: [SectionPlan],
        volume: Volume,
        confirmedChangedSections: Set<String>,
        onEvent: @escaping @Sendable (SyncEvent) -> Void
    ) async throws -> SyncSummary {
        // A corrupt state file is reported and never overwritten: nothing is touched before this succeeds.
        var state: SyncState
        do { state = try SyncState.load(from: statePath) } catch { throw AppError(error) }

        _ = volume.removeOwnPartFiles()
        defer { _ = volume.removeOwnPartFiles() }

        var summary = SyncSummary(done: 0, failed: 0, skipped: 0)
        for section in plan {
            for track in section.tracks {
                switch track.status {
                case .upToDate, .presentUnverified:
                    continue
                case .sectionChanged where !confirmedChangedSections.contains(section.directory):
                    summary.skipped += 1
                    continue
                case .missing, .needsUpdate, .sectionChanged:
                    break
                }
                try Task.checkCancellation()
                guard FileManager.default.fileExists(atPath: volume.mkiRoot.path) else {
                    throw AppError.chiavettaRimossa
                }
                do {
                    _ = try await session.validIdToken()
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    // The user signed out meanwhile: stop quietly, as for Task.cancel().
                    if await session.isSignedOut { throw CancellationError() }
                    let app = AppError(error)
                    if app == .passwordErrata || app == .accessoNonSupportato { throw app }
                    onEvent(.trackFailed(dir: track.directory, name: track.name, app))
                    summary.failed += 1
                    continue
                }

                onEvent(.trackStarted(dir: track.directory, name: track.name))
                do {
                    let record = try await transfer(track, to: volume, onEvent: onEvent)
                    state.tracks[SyncState.key(directory: track.directory, name: track.name)] = record
                    try state.save(to: statePath)
                    summary.done += 1
                    onEvent(.trackDone(dir: track.directory, name: track.name))
                } catch {
                    if Task.isCancelled || error is CancellationError || error as? DownloadError == .cancelled {
                        throw CancellationError()
                    }
                    let app = AppError(error)
                    onEvent(.trackFailed(dir: track.directory, name: track.name, app))
                    summary.failed += 1
                    if app == .chiavettaRimossa { throw app }
                }
            }
        }
        return summary
    }

    /// `scheme://host[:port]/path`: the signed query and fragment are not stored.
    static func stripped(_ url: URL) -> String {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url.absoluteString }
        parts.query = nil
        parts.fragment = nil
        return parts.string ?? url.absoluteString
    }

    /// Downloads into the cache (never straight to the volume), installs, and always removes the cached file.
    private func transfer(
        _ track: TrackPlan,
        to volume: Volume,
        onEvent: @escaping @Sendable (SyncEvent) -> Void
    ) async throws -> TrackRecord {
        guard let url = track.chapter.audioUrl else { throw AppError.sconosciuto }
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        let cached = cacheDirectory.appendingPathComponent("\(UUID().uuidString).download")
        defer { try? FileManager.default.removeItem(at: cached) }
        let size = try await downloader.download(from: url, to: cached) { bytes, total in
            onEvent(.progress(bytes: bytes, total: total))
        }
        try Task.checkCancellation()
        try volume.install(local: cached, directory: track.directory, name: track.name)
        return TrackRecord(audioUrl: Self.stripped(url), lastUpdate: track.chapter.lastUpdate, size: size)
    }
}
