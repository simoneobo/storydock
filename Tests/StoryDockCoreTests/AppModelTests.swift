import Testing
import Foundation
@testable import StoryDockCore

// MARK: Fakes (no network, no USB, never /Volumes)

actor FakeSession: SessionServicing {
    private let signInError: Error?
    private let resumeResult: Bool
    private(set) var isSignedOut = false
    private(set) var signInCalls = 0

    init(signInError: Error? = nil, resumeResult: Bool = false) {
        self.signInError = signInError
        self.resumeResult = resumeResult
    }

    func signIn(email: String, password: String, remember: Bool) async throws {
        signInCalls += 1
        if let signInError { throw signInError }
        isSignedOut = false
    }
    func resumeFromStore() async -> Bool { resumeResult }
    func signOut() async { isSignedOut = true }
}

actor FakeSync: SyncServicing {
    private let plans: [SectionPlan]
    private var loadError: Error?
    private let hangLoad: Bool
    private let hangRun: Bool
    private let events: [SyncEvent]
    private let summary: SyncSummary
    private(set) var loadCalls = 0
    private let pairResult: Result<Bool, Error>
    private(set) var pairedCodes: [String] = []
    private(set) var confirmed: Set<String>?
    private(set) var lastPlan: [SectionPlan] = []
    let loadStarted = Signal()
    let runStarted = Signal()

    init(plans: [SectionPlan] = [], loadError: Error? = nil, hangLoad: Bool = false, hangRun: Bool = false,
         events: [SyncEvent] = [], summary: SyncSummary = SyncSummary(done: 0, failed: 0, skipped: 0),
         pairResult: Result<Bool, Error> = .success(true)) {
        self.pairResult = pairResult
        self.plans = plans
        self.loadError = loadError
        self.hangLoad = hangLoad
        self.hangRun = hangRun
        self.events = events
        self.summary = summary
    }

    func pair(code: String) async throws -> Bool {
        pairedCodes.append(code)
        return try pairResult.get()
    }

    func setLoadError(_ error: Error?) { loadError = error }

    func loadPlan(volume: Volume) async throws -> [SectionPlan] {
        loadCalls += 1
        if hangLoad {
            loadStarted.fire()
            // Hang until cancelled: cancellation ends it at once, it is not a synchronization sleep.
            try await Task.sleep(for: .seconds(30))
        }
        if let loadError { throw loadError }
        return plans
    }

    func run(plan: [SectionPlan], volume: Volume, confirmedChangedSections: Set<String>,
             onEvent: @escaping @Sendable (SyncEvent) -> Void) async throws -> SyncSummary {
        confirmed = confirmedChangedSections
        lastPlan = plan
        for e in events { onEvent(e) }
        if hangRun {
            runStarted.fire()
            try await Task.sleep(for: .seconds(30))
        }
        return summary
    }
}

struct FakeVolumes: VolumeProviding {
    let volumes: [Volume]
    func locate() -> [Volume] { volumes }
}

let fakeVolume = Volume(
    mountPoint: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppModelTests-fake-box"),
    freeSpace: { _ in 1_000_000 }, ejectOperation: { _ in })

func track(_ dir: String, _ n: Int, _ status: TrackStatus) -> TrackPlan {
    let name = String(format: "CP%02d.MKI", n)
    let chapter = Chapter(character: "T", characterDir: dir,
                          audioUrl: URL(string: "https://example.invalid/\(dir)/\(n)"), lastUpdate: "2024-01-01")
    return TrackPlan(directory: dir, name: name, chapter: chapter, status: status)
}

func section(_ dir: String, _ tracks: [TrackPlan]) -> SectionPlan {
    SectionPlan(title: "T", directory: dir, tracks: tracks, noContentMessage: tracks.isEmpty)
}

@MainActor
func makeModel(session: FakeSession = FakeSession(), sync: FakeSync = FakeSync(),
               volumes: [Volume] = [fakeVolume], store: TokenStore = MemoryTokenStore()) -> AppModel {
    AppModel(session: session, sync: sync, volumes: FakeVolumes(volumes: volumes), store: store)
}

final class PlanTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date(timeIntervalSince1970: 1_000_000)
    var now: Date { lock.withLock { date } }
    func advance(_ seconds: TimeInterval) { lock.withLock { date = date.addingTimeInterval(seconds) } }
}

// MARK: Tests

@MainActor
@Suite struct AppModelTests {
    let plan = [section("K1", [track("K1", 1, .missing), track("K1", 2, .upToDate)])]

    private func staleModel(_ clock: PlanTestClock, _ sync: FakeSync) -> AppModel {
        AppModel(session: FakeSession(), sync: sync, volumes: FakeVolumes(volumes: [fakeVolume]),
                 store: MemoryTokenStore(), now: { clock.now })
    }

    @Test func staleSyncReloadsPlanFirst() async {
        let clock = PlanTestClock()
        let sync = FakeSync(plans: plan)
        let model = staleModel(clock, sync)
        await model.signIn(email: "a@b.it", password: "pw", remember: false)
        #expect(await sync.loadCalls == 1)
        clock.advance(301)
        await model.startSync()
        #expect(await sync.loadCalls == 2)
        #expect(await sync.lastPlan == plan)
        #expect(model.phase == .finished(SyncSummary(done: 0, failed: 0, skipped: 0)))
    }

    @Test func freshSyncDoesNotReload() async {
        let clock = PlanTestClock()
        let sync = FakeSync(plans: plan)
        let model = staleModel(clock, sync)
        await model.signIn(email: "a@b.it", password: "pw", remember: false)
        clock.advance(299)
        await model.startSync()
        #expect(await sync.loadCalls == 1)
        #expect(await sync.lastPlan == plan)
    }

    @Test func staleRedownloadReloadsPlanFirst() async {
        let clock = PlanTestClock()
        let sync = FakeSync(plans: plan)
        let model = staleModel(clock, sync)
        await model.signIn(email: "a@b.it", password: "pw", remember: false)
        clock.advance(400)
        await model.redownloadSection("K1")
        #expect(await sync.loadCalls == 2)
        #expect(await sync.lastPlan.count == 1)
    }

    @Test func freshRedownloadDoesNotReload() async {
        let clock = PlanTestClock()
        let sync = FakeSync(plans: plan)
        let model = staleModel(clock, sync)
        await model.signIn(email: "a@b.it", password: "pw", remember: false)
        await model.redownloadSection("K1")
        #expect(await sync.loadCalls == 1)
    }

    @Test func signInGoesToLibrary() async {
        let model = makeModel(sync: FakeSync(plans: plan))
        #expect(model.phase == .loggedOut)
        await model.signIn(email: "a@b.it", password: "pw", remember: true)
        #expect(model.phase == .library(plan))
        #expect(model.isAuthenticated)
        #expect(model.selectedVolume == fakeVolume)
        #expect(model.canSync)
    }

    @Test func wrongPasswordFailsWithItalianMessage() async {
        let model = makeModel(session: FakeSession(signInError: AuthError.badCredentials))
        await model.signIn(email: "a@b.it", password: "bad", remember: false)
        #expect(model.phase == .failed(.passwordErrata))
        #expect(!model.isAuthenticated)
        #expect(!AppError.passwordErrata.messaggio.isEmpty)
    }

    @Test func resumeFromStoreSkipsLogin() async {
        let session = FakeSession(resumeResult: true)
        let model = makeModel(session: session, sync: FakeSync(plans: plan))
        await model.start()
        #expect(model.phase == .library(plan))
        #expect(await session.signInCalls == 0)
    }

    @Test func failedResumeShowsLogin() async {
        let model = makeModel(session: FakeSession(resumeResult: false))
        await model.start()
        #expect(model.phase == .loggedOut)
    }

    @Test func cancelDuringSyncReturnsToLibraryQuickly() async {
        let sync = FakeSync(plans: plan, hangRun: true)
        let model = makeModel(sync: sync)
        await model.signIn(email: "a@b.it", password: "pw", remember: false)
        let task = Task { await model.startSync() }
        await sync.runStarted.wait()
        #expect(model.phase == .syncing)
        let clock = ContinuousClock()
        let start = clock.now
        model.cancel()
        await task.value
        #expect(clock.now - start < .seconds(1))
        #expect(model.phase == .library(plan))
        #expect(model.failures.isEmpty)
    }

    @Test func signOutMidSyncReturnsToLogin() async {
        let session = FakeSession()
        let sync = FakeSync(plans: plan, hangRun: true)
        let model = makeModel(session: session, sync: sync)
        await model.signIn(email: "a@b.it", password: "pw", remember: false)
        let task = Task { await model.startSync() }
        await sync.runStarted.wait()
        await model.signOut()
        await task.value
        #expect(model.phase == .loggedOut)
        #expect(!model.isAuthenticated)
        #expect(await session.isSignedOut)
    }

    @Test func signOutMidLoadPlanReturnsToLogin() async {
        let sync = FakeSync(plans: plan, hangLoad: true)
        let model = makeModel(sync: sync)
        let task = Task { await model.signIn(email: "a@b.it", password: "pw", remember: false) }
        await sync.loadStarted.wait()
        await model.signOut()
        await task.value
        #expect(model.phase == .loggedOut)
    }

    @Test func emptyPlanShowsNoContent() async {
        let model = makeModel(sync: FakeSync(plans: []))
        await model.signIn(email: "a@b.it", password: "pw", remember: false)
        #expect(model.phase == .library([]))
        #expect(model.noContent)
        #expect(!model.volumeMissing)
        #expect(!model.canSync)
    }

    @Test func rememberOffClearsStoredToken() async {
        let store = MemoryTokenStore()
        store.save(refreshToken: "old")
        let model = makeModel(store: store)
        await model.signIn(email: "a@b.it", password: "pw", remember: false)
        #expect(store.loadRefreshToken() == nil)
    }

    @Test func rememberOnKeepsStore() async {
        let store = MemoryTokenStore()
        store.save(refreshToken: "old")
        let model = makeModel(store: store)
        await model.signIn(email: "a@b.it", password: "pw", remember: true)
        #expect(store.loadRefreshToken() == "old")
    }

    @Test func noVolumeFlagsMissingStick() async {
        let sync = FakeSync(plans: plan)
        let model = makeModel(sync: sync, volumes: [])
        await model.signIn(email: "a@b.it", password: "pw", remember: false)
        #expect(model.phase == .library([]))
        #expect(model.volumeMissing)
        #expect(!model.noContent)
        #expect(!model.canSync)
        #expect(await sync.loadCalls == 0)
    }

    @Test func confirmedSectionsArePassedToEngine() async {
        let changed = [section("K1", [track("K1", 1, .sectionChanged)])]
        let sync = FakeSync(plans: changed)
        let model = makeModel(sync: sync)
        await model.signIn(email: "a@b.it", password: "pw", remember: false)
        #expect(!model.canSync)
        model.confirmSectionChange("K1")
        #expect(model.canSync)
        await model.startSync()
        #expect(await sync.confirmed == ["K1"])
    }

    @Test func failedLoadPlanShowsMessageAndRetryWorks() async {
        let sync = FakeSync(plans: plan, loadError: AppError.reteAssente)
        let model = makeModel(sync: sync)
        await model.signIn(email: "a@b.it", password: "pw", remember: false)
        #expect(model.phase == .failed(.reteAssente))
        #expect(model.isAuthenticated)
        await sync.setLoadError(nil)
        await model.retry()
        #expect(model.phase == .library(plan))
    }

    @Test func finishedRunShowsSummaryAndFailures() async {
        let summary = SyncSummary(done: 1, failed: 1, skipped: 0)
        let sync = FakeSync(plans: plan, events: [
            .trackStarted(dir: "K1", name: "CP01.MKI"),
            .progress(bytes: 5, total: 10),
            .trackDone(dir: "K1", name: "CP01.MKI"),
            .trackFailed(dir: "K1", name: "CP02.MKI", .spazioEsaurito),
        ], summary: summary)
        let model = makeModel(sync: sync)
        await model.signIn(email: "a@b.it", password: "pw", remember: false)
        await model.startSync()
        #expect(model.phase == .finished(summary))
        #expect(model.failures == [FailedTrack(id: "K1/CP02.MKI", title: "T, CP02.MKI", error: .spazioEsaurito)])
        #expect(model.completedTracks == 2)
    }

    @Test func redownloadSectionForcesOnlyThatSection() async {
        let two = plan + [section("K2", [track("K2", 1, .presentUnverified)])]
        let sync = FakeSync(plans: two)
        let model = makeModel(sync: sync)
        await model.signIn(email: "a@b.it", password: "pw", remember: false)
        await model.redownloadSection("K2")
        let sent = await sync.lastPlan
        #expect(sent.map(\.directory) == ["K2"])
        #expect(sent.flatMap(\.tracks).allSatisfy { $0.status == .needsUpdate })
        #expect(await sync.confirmed == ["K2"])
    }

    @Test func ejectOfMissingFolderShowsItalianError() async {
        let model = makeModel(sync: FakeSync(plans: plan))
        await model.signIn(email: "a@b.it", password: "pw", remember: false)
        await model.eject()
        #expect(model.ejectError == .chiavettaNonMontata)
        #expect(!model.ejected)
    }

    @Test func ejectCallsVolumeAndReportsSuccess() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("AppModelTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("MKI01"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let ejected = Signal()
        let volume = Volume(mountPoint: dir, freeSpace: { _ in 1 }, ejectOperation: { _ in ejected.fire() })
        let model = makeModel(sync: FakeSync(plans: plan), volumes: [volume])
        await model.signIn(email: "a@b.it", password: "pw", remember: false)
        await model.eject()
        await ejected.wait()
        #expect(model.ejected)
        #expect(model.ejectError == nil)
    }

    // MARK: Pairing

    @Test func pairTrueReloadsPlan() async {
        let sync = FakeSync(plans: plan, pairResult: .success(true))
        let model = makeModel(sync: sync)
        await model.signIn(email: "a@b.it", password: "pw", remember: false)
        let before = await sync.loadCalls
        let ok = await model.pair(code: "  ABC123 \n")
        #expect(ok)
        #expect(model.pairError == nil)
        #expect(await sync.pairedCodes == ["ABC123"])
        #expect(await sync.loadCalls == before + 1)
        #expect(model.phase == .library(plan))
    }

    @Test func pairFalseShowsCodeNotRecognized() async {
        let sync = FakeSync(plans: plan, pairResult: .success(false))
        let model = makeModel(sync: sync)
        await model.signIn(email: "a@b.it", password: "pw", remember: false)
        let before = await sync.loadCalls
        let ok = await model.pair(code: "ABC123")
        #expect(!ok)
        #expect(model.pairError == .codiceNonRiconosciuto)
        #expect(model.phase == .library(plan))
        #expect(!model.isPairing)
        #expect(AppError.codiceNonRiconosciuto.messaggio == "Codice non riconosciuto")
        #expect(await sync.loadCalls == before)
        #expect(model.isAuthenticated)
    }

    @Test func pairThrownErrorIsMapped() async {
        let sync = FakeSync(plans: plan, pairResult: .failure(APIError.timeout))
        let model = makeModel(sync: sync)
        await model.signIn(email: "a@b.it", password: "pw", remember: false)
        await model.pair(code: "ABC123")
        #expect(model.phase == .failed(.serverNonRisponde))
    }

    @Test func pairEmptyCodeNeverCallsAPI() async {
        let sync = FakeSync(plans: plan)
        let model = makeModel(sync: sync)
        await model.signIn(email: "a@b.it", password: "pw", remember: false)
        await model.pair(code: "")
        await model.pair(code: "  \t\n ")
        #expect(await sync.pairedCodes.isEmpty)
        #expect(model.pairError == .codiceVuoto)
        #expect(model.phase == .library(plan))
        model.clearPairError()
        #expect(model.pairError == nil)
    }

    @Test func pairDuringSyncIsIgnored() async {
        let sync = FakeSync(plans: plan, hangRun: true)
        let model = makeModel(sync: sync)
        await model.signIn(email: "a@b.it", password: "pw", remember: false)
        let task = Task { await model.startSync() }
        await sync.runStarted.wait()
        await model.pair(code: "ABC123")
        #expect(await sync.pairedCodes.isEmpty)
        #expect(model.phase == .syncing)
        model.cancel()
        await task.value
    }

    @Test func pairDuringLoadingIsIgnored() async {
        let sync = FakeSync(plans: plan, hangLoad: true)
        let model = makeModel(sync: sync)
        let task = Task { await model.signIn(email: "a@b.it", password: "pw", remember: false) }
        await sync.loadStarted.wait()
        #expect(model.phase == .loading)
        await model.pair(code: "ABC123")
        #expect(await sync.pairedCodes.isEmpty)
        #expect(model.phase == .loading)
        await model.signOut()
        await task.value
    }

    @Test func pairWhenSignedOutIsIgnored() async {
        let sync = FakeSync(plans: plan)
        let model = makeModel(sync: sync)
        await model.pair(code: "ABC123")
        #expect(await sync.pairedCodes.isEmpty)
    }
}
