import XCTest
@testable import StoryDockCore

final class SameResourceTests: XCTestCase {
    private func plan(record: String, fresh: String, update: String = "u1", recordSize: Int64 = 10, size: Int64 = 10) -> TrackStatus? {
        var state = SyncState()
        state.tracks["K1/CP01.MKI"] = TrackRecord(audioUrl: record, lastUpdate: "u1", size: recordSize)
        let ch = Chapter(character: "T", characterDir: "K1", audioUrl: URL(string: fresh), lastUpdate: update)
        let p = makePlan(sections: [Section(chapters: [ch])], state: state, localSize: { _, _ in size })
        return p.first?.tracks.first?.status
    }

    func testSameHostPathDifferentQueryIsUpToDate() {
        XCTAssertEqual(plan(record: "https://x.invalid/a/b.mp3?sig=1&exp=2", fresh: "https://x.invalid/a/b.mp3?sig=9&exp=8"), .upToDate)
    }

    func testDifferentPathIsSectionChanged() {
        XCTAssertEqual(plan(record: "https://x.invalid/a/b.mp3?sig=1", fresh: "https://x.invalid/a/c.mp3?sig=1"), .sectionChanged)
    }

    func testDifferentHostIsSectionChanged() {
        XCTAssertEqual(plan(record: "https://x.invalid/a.mp3?s=1", fresh: "https://y.invalid/a.mp3?s=1"), .sectionChanged)
    }

    func testRecordWithQueryVsFreshWithout() {
        XCTAssertEqual(plan(record: "https://x.invalid/a.mp3?s=1#frag", fresh: "https://x.invalid/a.mp3"), .upToDate)
    }

    func testUnparsableStoredStringFallsBackToFullComparison() {
        let bad = "ht tp://not valid ?? \u{0}"
        XCTAssertEqual(plan(record: bad, fresh: "https://x.invalid/a.mp3"), .sectionChanged)
        XCTAssertTrue(sameResource("not a url %%", URL(string: "https://x.invalid/a")!) == false)
    }

    func testNeedsUpdateWhenSizeDiffersAndResourceSame() {
        XCTAssertEqual(plan(record: "https://x.invalid/a.mp3?s=1", fresh: "https://x.invalid/a.mp3?s=2", recordSize: 10, size: 7), .needsUpdate)
        XCTAssertEqual(plan(record: "https://x.invalid/a.mp3?s=1", fresh: "https://x.invalid/a.mp3?s=2", update: "u2"), .needsUpdate)
    }

    func testPortAndSchemeMatter() {
        XCTAssertFalse(sameResource("https://x.invalid:8443/a", URL(string: "https://x.invalid/a")!))
        XCTAssertFalse(sameResource("http://x.invalid/a", URL(string: "https://x.invalid/a")!))
    }
}
