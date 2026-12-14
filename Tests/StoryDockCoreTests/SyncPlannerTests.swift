import XCTest
@testable import StoryDockCore

final class SyncPlannerTests: XCTestCase {
    private func chapter(_ dir: String, _ url: String?, _ update: String? = "u1") -> Chapter {
        Chapter(character: "Title", characterDir: dir, audioUrl: url.flatMap { URL(string: $0) }, lastUpdate: update)
    }

    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("storydock-state-\(UUID().uuidString)")
            .appendingPathComponent("state.json")
    }

    func testStatusTable() {
        struct Case {
            let name: String
            let chapterUrl: String
            let chapterUpdate: String?
            let record: TrackRecord?
            let size: Int64?
            let expected: TrackStatus
        }
        let cases: [Case] = [
            Case(name: "missing", chapterUrl: "https://x.invalid/a", chapterUpdate: "u1", record: nil, size: nil, expected: .missing),
            Case(name: "missing with record", chapterUrl: "https://x.invalid/a", chapterUpdate: "u1", record: TrackRecord(audioUrl: "https://x.invalid/a", lastUpdate: "u1", size: 10), size: nil, expected: .missing),
            Case(name: "presentUnverified", chapterUrl: "https://x.invalid/a", chapterUpdate: "u1", record: nil, size: 10, expected: .presentUnverified),
            Case(name: "upToDate", chapterUrl: "https://x.invalid/a", chapterUpdate: "u1", record: TrackRecord(audioUrl: "https://x.invalid/a", lastUpdate: "u1", size: 10), size: 10, expected: .upToDate),
            Case(name: "needsUpdate lastUpdate", chapterUrl: "https://x.invalid/a", chapterUpdate: "u2", record: TrackRecord(audioUrl: "https://x.invalid/a", lastUpdate: "u1", size: 10), size: 10, expected: .needsUpdate),
            Case(name: "needsUpdate size", chapterUrl: "https://x.invalid/a", chapterUpdate: "u1", record: TrackRecord(audioUrl: "https://x.invalid/a", lastUpdate: "u1", size: 10), size: 7, expected: .needsUpdate),
            Case(name: "sectionChanged", chapterUrl: "https://x.invalid/b", chapterUpdate: "u1", record: TrackRecord(audioUrl: "https://x.invalid/a", lastUpdate: "u1", size: 10), size: 10, expected: .sectionChanged),
            Case(name: "sectionChanged beats needsUpdate", chapterUrl: "https://x.invalid/b", chapterUpdate: "u2", record: TrackRecord(audioUrl: "https://x.invalid/a", lastUpdate: "u1", size: 10), size: 10, expected: .sectionChanged)
        ]
        for c in cases {
            var state = SyncState()
            if let r = c.record { state.tracks["K1/CP01.MKI"] = r }
            let section = Section(chapters: [chapter("K1", c.chapterUrl, c.chapterUpdate)])
            let plan = makePlan(sections: [section], state: state, localSize: { _, _ in c.size })
            XCTAssertEqual(plan.count, 1, c.name)
            XCTAssertEqual(plan[0].tracks.count, 1, c.name)
            XCTAssertEqual(plan[0].tracks.first?.status, c.expected, c.name)
            XCTAssertEqual(plan[0].tracks.first?.name, "CP01.MKI", c.name)
            XCTAssertFalse(plan[0].noContentMessage, c.name)
        }
    }

    func testChapterWithoutAudioUrlIsOmittedButConsumesNumber() {
        let section = Section(chapters: [
            chapter("K1", nil),
            chapter("K1", "https://x.invalid/2"),
            chapter("K1", "https://x.invalid/3")
        ])
        let plan = makePlan(sections: [section], state: SyncState(), localSize: { _, _ in nil })
        XCTAssertEqual(plan[0].tracks.map { $0.name }, ["CP02.MKI", "CP03.MKI"])
        XCTAssertEqual(plan[0].tracks.map { $0.status }, [.missing, .missing])
        XCTAssertFalse(plan[0].noContentMessage)
    }

    func testLocalSizeIsAskedWithDirectoryAndName() {
        let section = Section(chapters: [chapter("K9", "https://x.invalid/1")])
        var asked: [String] = []
        _ = makePlan(sections: [section], state: SyncState(), localSize: { d, n in asked.append("\(d)/\(n)"); return nil })
        XCTAssertEqual(asked, ["K9/CP01.MKI"])
    }

    func testEmptySectionsGiveNoContentMessage() {
        let plan = makePlan(sections: [], state: SyncState(), localSize: { _, _ in nil })
        XCTAssertTrue(plan.isEmpty)
        XCTAssertTrue(plan.noContentMessage)
    }

    func testAllNullAudioUrlGiveNoContentMessageAndNoActions() {
        let sections = [Section(chapters: [chapter("K1", nil), chapter("K1", nil)]), Section(chapters: [chapter("K2", nil)])]
        let plan = makePlan(sections: sections, state: SyncState(), localSize: { _, _ in nil })
        XCTAssertEqual(plan.count, 2)
        XCTAssertTrue(plan.allSatisfy { $0.tracks.isEmpty && $0.noContentMessage })
        XCTAssertTrue(plan.noContentMessage)
    }

    func testSaveThenLoadRoundTrips() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        var state = SyncState()
        state.tracks["T0001/CP01.MKI"] = TrackRecord(audioUrl: "https://x.invalid/a", lastUpdate: nil, size: 123)
        try state.save(to: url)
        XCTAssertEqual(try SyncState.load(from: url), state)
        state.tracks["T0001/CP02.MKI"] = TrackRecord(audioUrl: "https://x.invalid/b", lastUpdate: "u", size: 5)
        try state.save(to: url)
        XCTAssertEqual(try SyncState.load(from: url), state)
    }

    func testLoadMissingFileGivesEmptyState() throws {
        XCTAssertEqual(try SyncState.load(from: tempURL()), SyncState())
    }

    func testLoadCorruptFileThrowsAndLeavesFileUntouched() throws {
        let url = tempURL()
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let junk = Data("not json{".utf8)
        try junk.write(to: url)
        XCTAssertThrowsError(try SyncState.load(from: url)) { error in
            XCTAssertEqual(error as? SyncStateError, .corrupt)
        }
        XCTAssertEqual(try Data(contentsOf: url), junk)
    }
}
