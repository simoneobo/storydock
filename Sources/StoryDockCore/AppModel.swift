import Foundation
import Observation

// MARK: Dependencies (protocols so the model can be tested without network or USB)

public protocol SessionServicing: Sendable {
    func signIn(email: String, password: String, remember: Bool) async throws
    func resumeFromStore() async -> Bool
    func signOut() async
    var isSignedOut: Bool { get async }
}

public protocol SyncServicing: Sendable {
    func loadPlan(volume: Volume) async throws -> [SectionPlan]
    func pair(code: String) async throws -> Bool
    func run(
        plan: [SectionPlan],
        volume: Volume,
        confirmedChangedSections: Set<String>,
        onEvent: @escaping @Sendable (SyncEvent) -> Void
    ) async throws -> SyncSummary
}

/// Reading of the "si" answer that confirms a pairing from the command line.
public enum PairConfirmation {
    /// Only exactly "si" (any case, surrounding whitespace ignored) confirms.
    public static func isConfirmed(_ line: String?) -> Bool {
        guard let line else { return false }
        return line.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "si"
    }
}

public protocol VolumeProviding: Sendable {
    func locate() -> [Volume]
}

extension Session: SessionServicing {}
extension SyncEngine: SyncServicing {}

/// Production volume lookup under `/Volumes`.
public struct SystemVolumeProvider: VolumeProviding {
    public init() {}
    public func locate() -> [Volume] { Volume.locate() }
}

/// A track that failed during the last run, with the Italian message to show.
public struct FailedTrack: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let error: AppError

    public init(id: String, title: String, error: AppError) {
        self.id = id
        self.title = title
        self.error = error
    }
}

// MARK: Model

/// Screen state of the app. Every error shown comes from `AppError.messaggio`;
/// `CancellationError` and a sign-out are never shown as errors.
@MainActor
@Observable
public final class AppModel {
    public enum Phase: Equatable {
        case loggedOut
        case loading
        case library([SectionPlan])
        case syncing
        case finished(SyncSummary)
        /// With `isAuthenticated == false` the view shows the login screen with the message.
        case failed(AppError)
    }

    public private(set) var phase: Phase = .loggedOut
    public private(set) var isAuthenticated = false

    // Volume
    public private(set) var volumes: [Volume] = []
    public private(set) var selectedVolume: Volume?
    /// True when no FABA-BOX was found and no folder was chosen by hand.
    public private(set) var volumeMissing = false
    /// Set when a folder chosen by hand does not contain `MKI01`.
    public private(set) var manualFolderRejected = false
    private var manualVolume: Volume?

    // Library
    public private(set) var confirmedSections: Set<String> = []
    public private(set) var isPairing = false
    public private(set) var pairError: AppError?

    // Sync progress
    public private(set) var currentTrack = ""
    public private(set) var trackBytes: Int64 = 0
    public private(set) var trackTotal: Int64?
    public private(set) var completedTracks = 0
    public private(set) var totalTracks = 0
    public private(set) var failures: [FailedTrack] = []

    // End screen
    public private(set) var ejected = false
    public private(set) var ejectError: AppError?

    private let session: SessionServicing
    private let sync: SyncServicing
    private let volumeProvider: VolumeProviding
    private let store: TokenStore
    private let now: @Sendable () -> Date
    /// When the loaded plan was fetched; the signed audio links in it expire.
    private var planLoadedAt: Date?
    static let planMaxAge: TimeInterval = 300

    /// Bumped by every action that changes the screen: results of older operations are dropped.
    private var operation = 0
    private var loadTask: Task<[SectionPlan], Error>?
    private var syncTask: Task<SyncSummary, Error>?

    public init(session: SessionServicing, sync: SyncServicing, volumes: VolumeProviding, store: TokenStore,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.now = now
        self.session = session
        self.sync = sync
        self.volumeProvider = volumes
        self.store = store
    }

    /// Production wiring: Keychain, Cognito, FABA API, `~/Library/Caches/StoryDock`,
    /// `~/Library/Application Support/StoryDock/state.json`, volumes under `/Volumes`.
    /// Data stored under the pre-rename names is migrated first (`LegacyDataMigration`).
    public convenience init() {
        let store = KeychainTokenStore()
        let fm = FileManager.default
        let supportBase = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        LegacyDataMigration.standard(
            applicationSupport: supportBase,
            oldTokens: KeychainTokenStore(service: LegacyDataMigration.legacyKeychainService),
            newTokens: store
        ).run()
        let session = Session(auth: CognitoClient(), store: store)
        let caches = StoragePaths.cacheDirectory(caches: fm.urls(for: .cachesDirectory, in: .userDomainMask)[0])
        let engine = SyncEngine(
            session: session, api: ServiceAPI(), downloader: Downloader(),
            cacheDirectory: caches, statePath: StoragePaths.statePath(applicationSupport: supportBase))
        self.init(session: session, sync: engine, volumes: SystemVolumeProvider(), store: store)
    }

    // MARK: Derived state

    public var plan: [SectionPlan] {
        if case .library(let plan) = phase { return plan }
        return []
    }

    /// Connected volume, but no downloadable content in the account.
    public var noContent: Bool {
        guard case .library(let plan) = phase else { return false }
        return !volumeMissing && plan.noContentMessage
    }

    public var canSync: Bool {
        guard selectedVolume != nil else { return false }
        return tracksToDownload(in: plan, confirmed: confirmedSections) > 0
    }

    public var totalFraction: Double {
        guard totalTracks > 0 else { return 0 }
        return min(1, (Double(completedTracks) + trackFraction) / Double(totalTracks))
    }

    public var trackFraction: Double {
        guard let total = trackTotal, total > 0 else { return 0 }
        return min(1, Double(trackBytes) / Double(total))
    }

    // MARK: Actions

    /// At launch: resume the remembered session, or show the login screen.
    public func start() async {
        let op = begin(.loading)
        let resumed = await session.resumeFromStore()
        guard op == operation else { return }
        if resumed {
            isAuthenticated = true
            await refreshPlan()
        } else {
            phase = .loggedOut
        }
    }

    /// The password is only passed through to the session; it is never stored.
    public func signIn(email: String, password: String, remember: Bool) async {
        let op = begin(.loading)
        do {
            try await session.signIn(email: email, password: password, remember: remember)
        } catch {
            guard op == operation else { return }
            phase = error is CancellationError ? .loggedOut : .failed(AppError(error))
            return
        }
        guard op == operation else { return }
        // A token remembered by an earlier session must not survive a sign-in without "Ricordami".
        if !remember { store.clear() }
        isAuthenticated = true
        await refreshPlan()
    }

    public func signOut() async {
        _ = begin(.loggedOut)
        isAuthenticated = false
        confirmedSections = []
        manualVolume = nil
        await session.signOut()
    }

    /// "Riprova" after an error.
    public func retry() async {
        if isAuthenticated { await refreshPlan() } else { phase = .loggedOut }
    }

    public func refreshPlan() async {
        guard isAuthenticated else { return }
        locateVolumes()
        guard let volume = selectedVolume else {
            _ = begin(.library([]))
            return
        }
        let op = begin(.loading)
        await loadPlan(volume: volume, op: op)
    }

    /// Pairs `code` with the account, then reloads the plan. The caller must have asked the user
    /// to confirm. Never runs during a sync or when signed out; the code is never put in errors.
    /// Returns true only when pairing succeeded. "Codice vuoto" and "Codice non riconosciuto" go to
    /// `pairError` and the library stays on screen; other errors use the normal error screen.
    /// Runs only from the library, one request at a time (never during loading or sync).
    @discardableResult
    public func pair(code: String) async -> Bool {
        guard isAuthenticated, !isPairing, case .library = phase else { return false }
        pairError = nil
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            pairError = .codiceVuoto
            return false
        }
        isPairing = true
        defer { isPairing = false }
        let op = operation
        let paired: Bool
        do {
            paired = try await sync.pair(code: trimmed)
        } catch {
            guard op == operation else { return false }
            await handle(error, plan: [])
            return false
        }
        guard op == operation else { return false }
        if paired {
            await refreshPlan()
            return true
        }
        pairError = .codiceNonRiconosciuto
        return false
    }

    public func clearPairError() { pairError = nil }

    public func selectVolume(_ volume: Volume) async {
        selectedVolume = volume
        let op = begin(.loading)
        await loadPlan(volume: volume, op: op)
    }

    /// Folder chosen by hand: accepted only if it is `MKI01` or contains it.
    public func chooseFolder(_ url: URL) async {
        guard let volume = Volume.manual(folder: url) else {
            manualFolderRejected = true
            return
        }
        manualFolderRejected = false
        manualVolume = volume
        selectedVolume = volume
        await refreshPlan()
    }

    public func confirmSectionChange(_ dir: String) {
        confirmedSections.insert(dir)
    }

    public func startSync() async {
        guard canSync else { return }
        await refreshPlanIfStale()
        guard canSync else { return }
        await run(plan: plan, confirmed: confirmedSections)
    }

    /// "Riscarica questa sezione": every track of the section is downloaded again.
    public func redownloadSection(_ dir: String) async {
        guard selectedVolume != nil, plan.contains(where: { $0.directory == dir }) else { return }
        await refreshPlanIfStale()
        guard selectedVolume != nil, let section = plan.first(where: { $0.directory == dir }) else { return }
        let forced = SectionPlan(
            title: section.title, directory: section.directory,
            tracks: section.tracks.map {
                TrackPlan(directory: $0.directory, name: $0.name, chapter: $0.chapter, status: .needsUpdate)
            },
            noContentMessage: section.noContentMessage)
        await run(plan: [forced], confirmed: [dir])
    }

    /// Stops the running sync; the model returns to the library without an error.
    public func cancel() {
        syncTask?.cancel()
        loadTask?.cancel()
    }

    public func eject() async {
        guard let volume = selectedVolume else { return }
        ejectError = nil
        do {
            try await Task.detached { try volume.eject() }.value
            ejected = true
        } catch {
            ejectError = AppError(error)
        }
    }

    // MARK: Private

    /// Starts a new operation: cancels the previous ones and shows `phase`.
    private func begin(_ phase: Phase) -> Int {
        operation += 1
        loadTask?.cancel()
        syncTask?.cancel()
        loadTask = nil
        syncTask = nil
        self.phase = phase
        return operation
    }

    /// Signed audio links expire: a plan older than `planMaxAge` is reloaded before downloading.
    private func refreshPlanIfStale() async {
        guard case .library = phase, let loaded = planLoadedAt,
              now().timeIntervalSince(loaded) > Self.planMaxAge else { return }
        await refreshPlan()
    }

    private func locateVolumes() {
        var found = volumeProvider.locate()
        if let manualVolume, !found.contains(manualVolume) { found.append(manualVolume) }
        volumes = found
        if let selected = selectedVolume, found.contains(selected) {
            selectedVolume = selected
        } else {
            selectedVolume = found.first
        }
        volumeMissing = selectedVolume == nil
    }

    private func loadPlan(volume: Volume, op: Int) async {
        let sync = self.sync
        let task = Task { try await sync.loadPlan(volume: volume) }
        loadTask = task
        do {
            let plan = try await task.value
            guard op == operation else { return }
            loadTask = nil
            planLoadedAt = now()
            phase = .library(plan)
        } catch {
            guard op == operation else { return }
            loadTask = nil
            await handle(error, plan: [])
        }
    }

    private func run(plan: [SectionPlan], confirmed: Set<String>) async {
        guard let volume = selectedVolume else { return }
        let op = begin(.syncing)
        resetProgress(total: tracksToDownload(in: plan, confirmed: confirmed))
        let titles = Dictionary(plan.map { ($0.directory, $0.title) }, uniquingKeysWith: { first, _ in first })

        let (events, continuation) = AsyncStream.makeStream(of: SyncEvent.self)
        let consumer = Task {
            for await event in events where op == operation { apply(event, titles: titles) }
        }
        let sync = self.sync
        let task = Task {
            try await sync.run(plan: plan, volume: volume, confirmedChangedSections: confirmed) {
                continuation.yield($0)
            }
        }
        syncTask = task
        let result: Result<SyncSummary, Error>
        do { result = .success(try await task.value) } catch { result = .failure(error) }
        continuation.finish()
        await consumer.value

        guard op == operation else { return }
        syncTask = nil
        switch result {
        case .success(let summary):
            confirmedSections = []
            phase = .finished(summary)
        case .failure(let error):
            await handle(error, plan: self.plan)
        }
    }

    /// Cancellation and sign-out are quiet; credential errors go back to the login screen.
    private func handle(_ error: Error, plan: [SectionPlan]) async {
        let op = operation
        if await session.isSignedOut {
            guard op == operation else { return }
            isAuthenticated = false
            phase = .loggedOut
            return
        }
        guard op == operation else { return }
        if error is CancellationError {
            await refreshPlan()
            return
        }
        let app = AppError(error)
        if app == .passwordErrata || app == .accessoNonSupportato { isAuthenticated = false }
        phase = .failed(app)
    }

    private func resetProgress(total: Int) {
        currentTrack = ""
        trackBytes = 0
        trackTotal = nil
        completedTracks = 0
        totalTracks = total
        failures = []
        ejected = false
        ejectError = nil
    }

    private func apply(_ event: SyncEvent, titles: [String: String]) {
        switch event {
        case .trackStarted(let dir, let name):
            currentTrack = "\(titles[dir] ?? dir), \(name)"
            trackBytes = 0
            trackTotal = nil
        case .progress(let bytes, let total):
            trackBytes = bytes
            trackTotal = total
        case .trackDone:
            completedTracks += 1
            trackBytes = 0
            trackTotal = nil
        case .trackFailed(let dir, let name, let error):
            completedTracks += 1
            failures.append(FailedTrack(id: "\(dir)/\(name)", title: "\(titles[dir] ?? dir), \(name)", error: error))
        }
    }

    private func tracksToDownload(in plan: [SectionPlan], confirmed: Set<String>) -> Int {
        plan.reduce(0) { count, section in
            count + section.tracks.filter { track in
                switch track.status {
                case .missing, .needsUpdate: true
                case .sectionChanged: confirmed.contains(section.directory)
                case .upToDate, .presentUnverified: false
                }
            }.count
        }
    }
}
