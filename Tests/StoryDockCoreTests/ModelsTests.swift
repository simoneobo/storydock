import XCTest
@testable import StoryDockCore

final class ModelsTests: XCTestCase {
    private func loadFixture() throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "audio", withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    func testDecodesAudioFixture() throws {
        let response = try JSONDecoder().decode(AudioResponse.self, from: try loadFixture())
        XCTAssertEqual(response.data.count, 3)
        XCTAssertEqual(response.data.map { $0.chapters.count }, [3, 4, 5])
        XCTAssertEqual(response.data.map { $0.directory }, ["T0001", "T0002", "T0003"])
        XCTAssertEqual(response.data[0].title, "Example Story One")
        let all = response.data.flatMap { $0.chapters }
        XCTAssertEqual(all.filter { $0.audioUrl == nil }.count, 1)
        XCTAssertEqual(all.first?.audioUrl, URL(string: "https://example.invalid/a.mp3"))
        XCTAssertEqual(all.first?.lastUpdate, "2000-01-01T00:00:00.000000Z")
    }

    func testTrackName() {
        let section = Section(chapters: [])
        XCTAssertEqual(section.trackName(at: 0), "CP01.MKI")
        XCTAssertEqual(section.trackName(at: 27), "CP28.MKI")
    }

    func testSafeDirectoryRejectsUnsafe() {
        for raw in ["", "..", "../x", "a/b", "a\\b"] {
            XCTAssertThrowsError(try safeDirectory(raw), raw)
        }
    }

    func testSafeDirectoryRejectsDotsSeparatorsAndControlCharacters() {
        for raw in [".", "..", "/", "\\", "a/../b", "a\u{0}b", "a\nb", "\u{7F}", "a/\u{301}b", "a\\\u{301}b"] {
            do {
                _ = try safeDirectory(raw)
                XCTFail("expected rejection of \(raw.debugDescription)")
            } catch let error as DirectoryError {
                guard case .unsafe(let offending) = error else { return XCTFail("wrong case") }
                XCTAssertEqual(offending, raw)
            } catch {
                XCTFail("unexpected error \(error)")
            }
        }
    }

    func testSafeDirectoryAcceptsValid() throws {
        XCTAssertEqual(try safeDirectory("T0001"), "T0001")
    }
}
