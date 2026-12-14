import Testing
import Foundation
@testable import StoryDockCore

private func bytes(_ n: Int, _ v: UInt8 = 7) -> Data { Data(repeating: v, count: n) }

@Suite struct SyncEngineTests {

    // MARK: Stored URL

    @Test func strippedRemovesQueryAndFragment() {
        let url = URL(string: "https://h.example.invalid:8443/audio/a.mp3?Signature=abc&Expires=1#frag")!
        #expect(SyncEngine.stripped(url) == "https://h.example.invalid:8443/audio/a.mp3")
        #expect(SyncEngine.stripped(URL(string: "https://h.example.invalid/x")!) == "https://h.example.invalid/x")
    }

    @Test func savedRecordHasNoQueryString() async throws {
        let h = try await Harness.make(); defer { h.cleanup() }
        h.serve([[ChapterSpec(dir: "K1", file: "a1?Signature=secret&Expires=9")]], files: ["a1": bytes(100, 1)])
        let plan = try await h.engine.loadPlan(volume: h.volume)
        let summary = try await h.engine.run(plan: plan, volume: h.volume, confirmedChangedSections: [], onEvent: { _ in })
        #expect(summary.done == 1)
        let record = try #require(try h.loadState().tracks["K1/CP01.MKI"])
        #expect(!record.audioUrl.contains("?"))
        #expect(record.audioUrl == h.audioURL("a1"))
    }

    // MARK: Complete sync

    @Test func completeSyncOfTwoSectionsWritesFilesAndState() async throws {
        let h = try await Harness.make(); defer { h.cleanup() }
        // Second chapter of T0001 has no audio: it consumes CP02.
        h.serve([[ChapterSpec(dir: "T0001", file: "a1"), ChapterSpec(dir: "T0001", file: nil), ChapterSpec(dir: "T0001", file: "a3")],
                 [ChapterSpec(dir: "T0004", file: "b1")]],
                files: ["a1": bytes(1000, 1), "a3": bytes(2000, 3), "b1": bytes(500, 5)])
        // Stale own .part from a previous crash and a foreign file.
        let k = h.volume.mkiRoot.appendingPathComponent("T0001")
        try FileManager.default.createDirectory(at: k, withIntermediateDirectories: true)
        try Data([1]).write(to: k.appendingPathComponent("CP09.MKI.part"))
        try Data([9]).write(to: k.appendingPathComponent("notes.txt"))

        let plan = try await h.engine.loadPlan(volume: h.volume)
        #expect(plan.count == 2)
        let log = EventLog()
        let summary = try await h.engine.run(plan: plan, volume: h.volume, confirmedChangedSections: [], onEvent: log.add)

        #expect(summary == SyncSummary(done: 3, failed: 0, skipped: 0))
        #expect(h.fileOnVolume("T0001", "CP01.MKI") == bytes(1000, 1))
        #expect(h.fileOnVolume("T0001", "CP02.MKI") == nil)
        #expect(h.fileOnVolume("T0001", "CP03.MKI") == bytes(2000, 3))
        #expect(h.fileOnVolume("T0004", "CP01.MKI") == bytes(500, 5))
        #expect(h.fileOnVolume("T0001", "notes.txt") == Data([9]))
        #expect(h.partFiles().isEmpty)
        #expect(h.cacheContents().isEmpty)
        #expect(log.done == ["T0001/CP01.MKI", "T0001/CP03.MKI", "T0004/CP01.MKI"])
        #expect(log.progressCount >= 3)

        let state = try h.loadState()
        #expect(state.tracks["T0001/CP01.MKI"] == TrackRecord(audioUrl: h.audioURL("a1"), lastUpdate: "2024-01-01", size: 1000))
        #expect(state.tracks["T0001/CP03.MKI"]?.size == 2000)
        #expect(state.tracks["T0004/CP01.MKI"]?.size == 500)

        // Second pass: everything up to date, nothing to do.
        let again = try await h.engine.loadPlan(volume: h.volume)
        #expect(again.flatMap(\.tracks).allSatisfy { $0.status == .upToDate })
        let s2 = try await h.engine.run(plan: again, volume: h.volume, confirmedChangedSections: [], onEvent: { _ in })
        #expect(s2 == SyncSummary(done: 0, failed: 0, skipped: 0))
    }

    // MARK: Per-track failures

    @Test func failingTrackDoesNotStopOthersAndHasItalianMessage() async throws {
        let h = try await Harness.make(); defer { h.cleanup() }
        h.serve([[ChapterSpec(dir: "T0001", file: "a1"), ChapterSpec(dir: "T0001", file: "a2"), ChapterSpec(dir: "T0001", file: "a3")]],
                files: ["a1": bytes(100), "a3": bytes(300)],
                special: ["a2": .fail(.notConnectedToInternet)])
        let plan = try await h.engine.loadPlan(volume: h.volume)
        let log = EventLog()
        let summary = try await h.engine.run(plan: plan, volume: h.volume, confirmedChangedSections: [], onEvent: log.add)

        #expect(summary == SyncSummary(done: 2, failed: 1, skipped: 0))
        #expect(log.failed.count == 1)
        #expect(log.failed.first?.0 == "T0001/CP02.MKI")
        #expect(log.failed.first?.1 == .reteAssente)
        #expect(log.failed.first?.1.messaggio.contains("connessione") == true)
        #expect(h.fileOnVolume("T0001", "CP02.MKI") == nil)
        #expect(h.fileOnVolume("T0001", "CP03.MKI") == bytes(300))
        let state = try h.loadState()
        #expect(state.tracks["T0001/CP02.MKI"] == nil)
        #expect(state.tracks.count == 2)
        #expect(h.cacheContents().isEmpty)
    }

    @Test func notEnoughSpaceIsPerTrack() async throws {
        // Free space fits 1000-byte tracks but not the 5000-byte one.
        let h = try await Harness.make(free: Volume.safetyMargin + 2000); defer { h.cleanup() }
        h.serve([[ChapterSpec(dir: "T0001", file: "a1"), ChapterSpec(dir: "T0001", file: "a2"), ChapterSpec(dir: "T0001", file: "a3")]],
                files: ["a1": bytes(1000), "a2": bytes(5000), "a3": bytes(1000)])
        let plan = try await h.engine.loadPlan(volume: h.volume)
        let log = EventLog()
        let summary = try await h.engine.run(plan: plan, volume: h.volume, confirmedChangedSections: [], onEvent: log.add)
        #expect(summary == SyncSummary(done: 2, failed: 1, skipped: 0))
        #expect(log.failed.first?.1 == .spazioEsaurito)
        #expect(h.fileOnVolume("T0001", "CP02.MKI") == nil)
        #expect(h.partFiles().isEmpty)
        #expect(h.cacheContents().isEmpty)
    }

    // MARK: Session

    @Test func tokenExpiringMidRunIsRenewedAndRunResumes() async throws {
        let h = try await Harness.make(); defer { h.cleanup() }
        h.serve([[ChapterSpec(dir: "T0001", file: "a1"), ChapterSpec(dir: "T0001", file: "a2")]],
                files: ["a1": bytes(100), "a2": bytes(200)])
        let plan = try await h.engine.loadPlan(volume: h.volume)
        let clock = h.clock
        let log = EventLog()
        let summary = try await h.engine.run(plan: plan, volume: h.volume, confirmedChangedSections: []) { e in
            log.add(e)
            if case .trackDone = e { clock.advance(3600) }   // the idToken expires after every track
        }
        #expect(summary == SyncSummary(done: 2, failed: 0, skipped: 0))
        #expect(await h.auth.refreshCalls == 1)
    }

    @Test func badCredentialsDuringRunStopsWithPasswordError() async throws {
        let h = try await Harness.make(); defer { h.cleanup() }
        h.serve([[ChapterSpec(dir: "T0001", file: "a1"), ChapterSpec(dir: "T0001", file: "a2")]],
                files: ["a1": bytes(100), "a2": bytes(200)])
        await h.auth.setRefreshError(AuthError.badCredentials)
        let plan = try await h.engine.loadPlan(volume: h.volume)
        let clock = h.clock
        await #expect(throws: AppError.passwordErrata) {
            _ = try await h.engine.run(plan: plan, volume: h.volume, confirmedChangedSections: []) { e in
                if case .trackDone = e { clock.advance(3600) }
            }
        }
        #expect(try h.loadState().tracks.keys.sorted() == ["T0001/CP01.MKI"])
        #expect(h.fileOnVolume("T0001", "CP02.MKI") == nil)
    }

    @Test func staleSessionStopsQuietlyWithCancellation() async throws {
        let h = try await Harness.make(); defer { h.cleanup() }
        h.serve([[ChapterSpec(dir: "T0001", file: "a1"), ChapterSpec(dir: "T0001", file: "a2")]],
                files: ["a1": bytes(100), "a2": bytes(200)])
        await h.auth.setRefreshError(CancellationError())   // what Session throws after a sign-out
        let plan = try await h.engine.loadPlan(volume: h.volume)
        let clock = h.clock
        await #expect(throws: CancellationError.self) {
            _ = try await h.engine.run(plan: plan, volume: h.volume, confirmedChangedSections: []) { e in
                if case .trackDone = e { clock.advance(3600) }
            }
        }
        #expect(try h.loadState().tracks.keys.sorted() == ["T0001/CP01.MKI"])
    }

    @Test func realSignOutMidRunStopsQuietlyWithCancellation() async throws {
        let h = try await Harness.make(); defer { h.cleanup() }
        h.serve([[ChapterSpec(dir: "T0001", file: "a1"), ChapterSpec(dir: "T0001", file: "a2"), ChapterSpec(dir: "T0001", file: "a3")]],
                files: ["a1": bytes(100), "a2": bytes(200), "a3": bytes(300)])
        let plan = try await h.engine.loadPlan(volume: h.volume)
        let session = h.session
        let log = EventLog()
        await #expect(throws: CancellationError.self) {
            _ = try await h.engine.run(plan: plan, volume: h.volume, confirmedChangedSections: []) { e in
                log.add(e)
                if case .trackDone = e {
                    // onEvent is synchronous: sign out from a task and block until it is done.
                    let done = DispatchSemaphore(value: 0)
                    Task.detached { await session.signOut(); done.signal() }
                    done.wait()
                }
            }
        }
        #expect(log.done == ["T0001/CP01.MKI"])
        #expect(log.failed.isEmpty)   // no .passwordErrata anywhere
        #expect(try h.loadState().tracks.keys.sorted() == ["T0001/CP01.MKI"])
        #expect(h.fileOnVolume("T0001", "CP02.MKI") == nil)
        #expect(h.partFiles().isEmpty)
        #expect(h.cacheContents().isEmpty)
    }

    // MARK: Cancellation

    @Test func cancelMidRunLeavesCoherentStateAndNoPart() async throws {
        let h = try await Harness.make(); defer { h.cleanup() }
        let started = Signal()
        h.serve([[ChapterSpec(dir: "T0001", file: "a1"), ChapterSpec(dir: "T0001", file: "a2"), ChapterSpec(dir: "T0001", file: "a3")]],
                files: ["a1": bytes(100), "a3": bytes(300)],
                special: ["a2": .hang(first: bytes(10), started: { started.fire() })])
        let plan = try await h.engine.loadPlan(volume: h.volume)
        let engine = h.engine, volume = h.volume
        let log = EventLog()
        let task = Task {
            try await engine.run(plan: plan, volume: volume, confirmedChangedSections: [], onEvent: log.add)
        }
        await started.wait()      // track 2 is downloading
        task.cancel()
        await #expect(throws: CancellationError.self) { _ = try await task.value }

        #expect(log.done == ["T0001/CP01.MKI"])
        #expect(try h.loadState().tracks.keys.sorted() == ["T0001/CP01.MKI"])
        #expect(h.fileOnVolume("T0001", "CP01.MKI") == bytes(100))
        #expect(h.fileOnVolume("T0001", "CP02.MKI") == nil)
        #expect(h.fileOnVolume("T0001", "CP03.MKI") == nil)
        #expect(h.partFiles().isEmpty)
        #expect(h.cacheContents().isEmpty)
    }

    @Test func cancelBeforeFirstTrackWritesNothing() async throws {
        let h = try await Harness.make(); defer { h.cleanup() }
        h.serve([[ChapterSpec(dir: "T0001", file: "a1")]], files: ["a1": bytes(100)])
        let plan = try await h.engine.loadPlan(volume: h.volume)
        let engine = h.engine, volume = h.volume
        let gate = Signal()
        let task = Task {
            await gate.wait()
            return try await engine.run(plan: plan, volume: volume, confirmedChangedSections: [], onEvent: { _ in })
        }
        task.cancel()
        gate.fire()
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        #expect(h.fileOnVolume("T0001", "CP01.MKI") == nil)
        #expect(!FileManager.default.fileExists(atPath: h.statePath.path))
    }

    // MARK: sectionChanged

    @Test func sectionChangedWritesNothingWithoutConfirmationAndWritesWithIt() async throws {
        let h = try await Harness.make(); defer { h.cleanup() }
        // The volume already has CP01 recorded with an old URL: the section was replaced on the server.
        let k = h.volume.mkiRoot.appendingPathComponent("T0001")
        try FileManager.default.createDirectory(at: k, withIntermediateDirectories: true)
        try bytes(50, 2).write(to: k.appendingPathComponent("CP01.MKI"))
        try SyncState(tracks: ["T0001/CP01.MKI": TrackRecord(audioUrl: "https://old.invalid/x", lastUpdate: "2023", size: 50)])
            .save(to: h.statePath)
        h.serve([[ChapterSpec(dir: "T0001", file: "a1")]], files: ["a1": bytes(100, 1)])

        let plan = try await h.engine.loadPlan(volume: h.volume)
        #expect(plan.first?.tracks.first?.status == .sectionChanged)
        let s1 = try await h.engine.run(plan: plan, volume: h.volume, confirmedChangedSections: [], onEvent: { _ in })
        #expect(s1 == SyncSummary(done: 0, failed: 0, skipped: 1))
        #expect(h.fileOnVolume("T0001", "CP01.MKI") == bytes(50, 2))
        #expect(try h.loadState().tracks["T0001/CP01.MKI"]?.audioUrl == "https://old.invalid/x")

        let s2 = try await h.engine.run(plan: plan, volume: h.volume, confirmedChangedSections: ["T0001"], onEvent: { _ in })
        #expect(s2 == SyncSummary(done: 1, failed: 0, skipped: 0))
        #expect(h.fileOnVolume("T0001", "CP01.MKI") == bytes(100, 1))
        #expect(try h.loadState().tracks["T0001/CP01.MKI"] == TrackRecord(audioUrl: h.audioURL("a1"), lastUpdate: "2024-01-01", size: 100))
    }

    // MARK: Volume removed

    @Test func volumeRemovedMidRunStopsWithChiavettaRimossa() async throws {
        let h = try await Harness.make(); defer { h.cleanup() }
        h.serve([[ChapterSpec(dir: "T0001", file: "a1"), ChapterSpec(dir: "T0001", file: "a2")]],
                files: ["a1": bytes(100), "a2": bytes(200)])
        let plan = try await h.engine.loadPlan(volume: h.volume)
        let mki = h.volume.mkiRoot
        await #expect(throws: AppError.chiavettaRimossa) {
            _ = try await h.engine.run(plan: plan, volume: h.volume, confirmedChangedSections: []) { e in
                if case .trackDone = e { try? FileManager.default.removeItem(at: mki) }   // stick pulled out
            }
        }
        #expect(try h.loadState().tracks.keys.sorted() == ["T0001/CP01.MKI"])
        #expect(!FileManager.default.fileExists(atPath: mki.path))
        #expect(h.cacheContents().isEmpty)
        #expect(AppError.chiavettaRimossa.messaggio.contains("chiavetta"))
    }

    // MARK: Corrupt state

    @Test func corruptStateIsReportedAndNeverOverwritten() async throws {
        let h = try await Harness.make(); defer { h.cleanup() }
        h.serve([[ChapterSpec(dir: "T0001", file: "a1")]], files: ["a1": bytes(100)])
        try FileManager.default.createDirectory(at: h.statePath.deletingLastPathComponent(), withIntermediateDirectories: true)
        let garbage = Data("{not json".utf8)
        try garbage.write(to: h.statePath)

        await #expect(throws: AppError.statoIlleggibile) { _ = try await h.engine.loadPlan(volume: h.volume) }

        // Even with a plan built elsewhere, run refuses and keeps the file as it is.
        let plan = makePlan(sections: [Section(chapters: [Chapter(character: "X", characterDir: "T0001",
                                                                    audioUrl: URL(string: h.audioURL("a1")), lastUpdate: "1")])],
                            state: SyncState(), localSize: { _, _ in nil })
        await #expect(throws: AppError.statoIlleggibile) {
            _ = try await h.engine.run(plan: plan, volume: h.volume, confirmedChangedSections: [], onEvent: { _ in })
        }
        #expect(try Data(contentsOf: h.statePath) == garbage)
        #expect(h.fileOnVolume("T0001", "CP01.MKI") == nil)
    }

    // MARK: Empty responses

    @Test func emptyResponseGivesFriendlyEmptyResult() async throws {
        let h = try await Harness.make(); defer { h.cleanup() }
        h.serve([], files: [:])
        let plan = try await h.engine.loadPlan(volume: h.volume)
        #expect(plan.isEmpty)
        #expect(plan.noContentMessage)
        let s = try await h.engine.run(plan: plan, volume: h.volume, confirmedChangedSections: [], onEvent: { _ in })
        #expect(s == SyncSummary(done: 0, failed: 0, skipped: 0))
    }

    @Test func allNilAudioGivesFriendlyEmptyResult() async throws {
        let h = try await Harness.make(); defer { h.cleanup() }
        h.serve([[ChapterSpec(dir: "T0001", file: nil), ChapterSpec(dir: "T0001", file: nil)]], files: [:])
        let plan = try await h.engine.loadPlan(volume: h.volume)
        #expect(plan.count == 1)
        #expect(plan.noContentMessage)
        let s = try await h.engine.run(plan: plan, volume: h.volume, confirmedChangedSections: [], onEvent: { _ in })
        #expect(s == SyncSummary(done: 0, failed: 0, skipped: 0))
        #expect(!FileManager.default.fileExists(atPath: h.volume.mkiRoot.appendingPathComponent("T0001").path))
    }

    @Test func loadPlanNetworkFailureIsMapped() async throws {
        let h = try await Harness.make(); defer { h.cleanup() }
        EngineStubProtocol.register(host: h.host) { _ in .fail(.notConnectedToInternet) }
        await #expect(throws: AppError.reteAssente) { _ = try await h.engine.loadPlan(volume: h.volume) }
    }
}

// MARK: AppError mapping

@Suite struct AppErrorTests {
    static let table: [(any Error, AppError, String)] = [
        (VolumeError.notMounted, .chiavettaNonMontata, "chiavetta"),
        (AuthError.badCredentials, .passwordErrata, "password"),
        (APIError.http(401), .passwordErrata, "password"),
        (AuthError.challengeNotSupported("SMS_MFA"), .accessoNonSupportato, "accesso"),
        (AuthError.network, .reteAssente, "connessione"),
        (URLError(.notConnectedToInternet), .reteAssente, "connessione"),
        (URLError(.networkConnectionLost), .reteAssente, "connessione"),
        (URLError(.cannotFindHost), .reteAssente, "connessione"),
        (URLError(.cannotConnectToHost), .reteAssente, "connessione"),
        (URLError(.dnsLookupFailed), .reteAssente, "connessione"),
        (DownloadError.stalled, .reteAssente, "connessione"),
        (URLError(.timedOut), .serverNonRisponde, "server"),
        (APIError.timeout, .serverNonRisponde, "server"),
        (APIError.http(503), .serverNonRisponde, "server"),
        (DownloadError.http(500), .serverNonRisponde, "server"),
        (VolumeError.notEnoughSpace(needed: 10, free: 1), .spazioEsaurito, "spazio"),
        (VolumeError.writeFailed("x"), .fileNonScrivibile, "scrivere"),
        (VolumeError.gone, .chiavettaRimossa, "rimossa"),
        (SyncStateError.corrupt, .statoIlleggibile, "stato"),
        (APIError.badResponse, .sconosciuto, "riprova"),
        (DownloadError.sizeMismatch(expected: 2, got: 1), .linkScaduto, "link"),
        (DownloadError.empty, .linkScaduto, "link"),
        (DownloadError.http(401), .linkScaduto, "link"),
        (DownloadError.http(403), .linkScaduto, "link"),
        (DownloadError.http(404), .sconosciuto, "riprova"),
        (DownloadError.insecureURL, .sconosciuto, "riprova"),
        (AuthError.unexpected("boom secret-token"), .sconosciuto, "riprova"),
        (NSError(domain: "x", code: 1), .sconosciuto, "riprova"),
    ]

    @Test func everyKnownErrorMapsToAnItalianMessage() {
        for (error, expected, keyword) in Self.table {
            let app = AppError(error)
            #expect(app == expected, "\(error)")
            #expect(!app.messaggio.isEmpty)
            #expect(app.messaggio.lowercased().contains(keyword), "\(app): \(app.messaggio)")
        }
    }

    @Test func messagesNeverLeakRawDetails() {
        let all: [AppError] = [.chiavettaNonMontata, .passwordErrata, .accessoNonSupportato, .reteAssente, .serverNonRisponde,
                               .spazioEsaurito, .fileNonScrivibile, .chiavettaRimossa, .statoIlleggibile, .linkScaduto, .sconosciuto]
        #expect(Set(all.map(\.messaggio)).count == all.count)   // one message per cause
        for e in all {
            #expect(!e.messaggio.contains("http"))
            #expect(!e.messaggio.contains("Error"))
        }
        #expect(!AppError(AuthError.unexpected("secret-token")).messaggio.contains("secret"))
    }
}
