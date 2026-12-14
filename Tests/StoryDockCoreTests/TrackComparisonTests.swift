import XCTest
@testable import StoryDockCore

final class TrackComparisonTests: XCTestCase {
    private func tempDir() throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("storydock-cmp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testClassifyTable() {
        XCTAssertEqual(classifyTrack(localSize: nil, remoteSize: 10, hashesEqual: nil), .missing)
        XCTAssertEqual(classifyTrack(localSize: nil, remoteSize: 10, hashesEqual: true), .missing)
        XCTAssertEqual(classifyTrack(localSize: 9, remoteSize: 10, hashesEqual: nil), .diffSize)
        XCTAssertEqual(classifyTrack(localSize: 9, remoteSize: 10, hashesEqual: true), .diffSize)
        XCTAssertEqual(classifyTrack(localSize: 10, remoteSize: 10, hashesEqual: true), .ok)
        XCTAssertEqual(classifyTrack(localSize: 10, remoteSize: 10, hashesEqual: false), .diffContent)
        XCTAssertEqual(classifyTrack(localSize: 10, remoteSize: 10, hashesEqual: nil), .diffContent)
    }

    func testVerdictLabels() {
        XCTAssertEqual(TrackVerdict.ok.label, "OK")
        XCTAssertEqual(TrackVerdict.diffSize.label, "DIFF")
        XCTAssertEqual(TrackVerdict.diffContent.label, "DIFF(content)")
        XCTAssertEqual(TrackVerdict.missing.label, "MISSING")
    }

    func testParseOnlyBasic() throws {
        XCTAssertEqual(try parseOnlyDirectories("T0002"), ["T0002"])
        XCTAssertEqual(try parseOnlyDirectories(" K1 , K2,,K1 "), ["K1", "K2"])
    }

    func testParseOnlyRejectsEmptyAndUnsafe() {
        XCTAssertThrowsError(try parseOnlyDirectories("")) { XCTAssertEqual($0 as? OnlyListError, .empty) }
        XCTAssertThrowsError(try parseOnlyDirectories(" , ,")) { XCTAssertEqual($0 as? OnlyListError, .empty) }
        XCTAssertThrowsError(try parseOnlyDirectories("K1,../x")) { XCTAssertEqual($0 as? OnlyListError, .unsafe("../x")) }
        XCTAssertThrowsError(try parseOnlyDirectories("..")) { XCTAssertEqual($0 as? OnlyListError, .unsafe("..")) }
    }

    func testSha256KnownValues() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let abc = dir.appendingPathComponent("abc")
        try Data("abc".utf8).write(to: abc)
        XCTAssertEqual(try sha256Hex(of: abc), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let empty = dir.appendingPathComponent("empty")
        try Data().write(to: empty)
        XCTAssertEqual(try sha256Hex(of: empty), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }

    func testSha256LargeFileStreamsAndDiffers() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = dir.appendingPathComponent("a")
        let b = dir.appendingPathComponent("b")
        var data = Data(repeating: 3, count: 3_000_000)
        try data.write(to: a)
        data[2_999_999] = 4
        try data.write(to: b)
        XCTAssertNotEqual(try sha256Hex(of: a), try sha256Hex(of: b))
        XCTAssertEqual(try sha256Hex(of: a), try sha256Hex(of: a))
    }

    func testSha256MissingFileThrows() {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("nope-\(UUID().uuidString)")
        XCTAssertThrowsError(try sha256Hex(of: url))
    }
}
