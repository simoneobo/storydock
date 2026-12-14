import Testing
import Foundation
@testable import StoryDockCore

/// Temp dirs under NSTemporaryDirectory only. Never touches /Volumes.
private func tempRoot() throws -> URL {
    let u = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("VolumeSafety-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

private func stick(_ root: URL) throws -> Volume {
    let mp = root.appendingPathComponent("FABA-BOX", isDirectory: true)
    try FileManager.default.createDirectory(at: mp.appendingPathComponent("MKI01"), withIntermediateDirectories: true)
    return Volume(mountPoint: mp, freeSpace: { _ in 10_000_000_000 }, ejectOperation: { _ in })
}

@Suite struct VolumeSafetyTests {
    @Test func existingPartDirectoryIsNeverDeleted() throws {
        let root = try tempRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let vol = try stick(root)
        let fm = FileManager.default
        let dir = vol.mkiRoot.appendingPathComponent("K1")
        let partDir = dir.appendingPathComponent("CP01.MKI.part")
        try fm.createDirectory(at: partDir, withIntermediateDirectories: true)
        let inner = partDir.appendingPathComponent("precious.txt")
        try Data("keep".utf8).write(to: inner)
        let local = root.appendingPathComponent("local.mp3")
        try Data(repeating: 7, count: 100).write(to: local)
        do {
            try vol.install(local: local, directory: "K1", name: "CP01.MKI")
            Issue.record("should throw")
        } catch let e as VolumeError {
            if case .writeFailed = e {} else { Issue.record("wrong error \(e)") }
        }
        #expect(fm.fileExists(atPath: inner.path))
        #expect(!fm.fileExists(atPath: dir.appendingPathComponent("CP01.MKI").path))
    }

    @Test func installCopiesDataOnlyNoXattrs() throws {
        let root = try tempRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let vol = try stick(root)
        let local = root.appendingPathComponent("local.mp3")
        try Data(repeating: 7, count: 100).write(to: local)
        let value = Array("x".utf8)
        #expect(setxattr(local.path, "com.apple.quarantine", value, value.count, 0, 0) == 0)
        #expect(listxattr(local.path, nil, 0, 0) > 0)
        try vol.install(local: local, directory: "K1", name: "CP01.MKI")
        let dest = vol.mkiRoot.appendingPathComponent("K1/CP01.MKI")
        #expect(listxattr(dest.path, nil, 0, 0) == 0)
        let names = try FileManager.default.contentsOfDirectory(atPath: dest.deletingLastPathComponent().path)
        #expect(names == ["CP01.MKI"])
        #expect(names.allSatisfy { !$0.hasPrefix("._") })
        #expect(try Data(contentsOf: dest) == Data(contentsOf: local))
    }
}
