import Testing
import Foundation
@testable import StoryDockCore

private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var _urls: [URL] = []
    func add(_ u: URL) { lock.lock(); _urls.append(u); lock.unlock() }
    var urls: [URL] { lock.lock(); defer { lock.unlock() }; return _urls }
}

/// Temp sandbox under NSTemporaryDirectory only. Never touches /Volumes.
private func makeTemp() throws -> URL {
    let u = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("VolumeTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

private func mkdir(_ u: URL) throws {
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
}

private func makeVolume(_ root: URL, name: String = "FABA-BOX",
                        free: Int64? = 10_000_000_000,
                        eject: @escaping @Sendable (URL) throws -> Void = { _ in },
                        afterCopy: (@Sendable (URL) -> Void)? = nil) throws -> Volume {
    let mp = root.appendingPathComponent(name, isDirectory: true)
    try mkdir(mp.appendingPathComponent("MKI01", isDirectory: true))
    return Volume(mountPoint: mp, freeSpace: { _ in free }, ejectOperation: eject, afterCopy: afterCopy)
}

private func makeLocal(_ root: URL, bytes: Int = 1000) throws -> URL {
    let f = root.appendingPathComponent("local-\(UUID().uuidString).mp3")
    try Data(repeating: 7, count: bytes).write(to: f)
    return f
}

@Suite struct VolumeTests {
    @Test func locateFindsFabaBoxAndNumbered() throws {
        let root = try makeTemp(); defer { try? FileManager.default.removeItem(at: root) }
        try mkdir(root.appendingPathComponent("FABA-BOX/MKI01"))
        try mkdir(root.appendingPathComponent("FABA-BOX 1/MKI01"))
        try mkdir(root.appendingPathComponent("Macintosh HD/MKI01"))
        try mkdir(root.appendingPathComponent("FABA-BOX 2"))          // no MKI01
        try mkdir(root.appendingPathComponent("FABA-BOXX/MKI01"))
        let vols = Volume.locate(in: root)
        #expect(Set(vols.map { $0.mountPoint.lastPathComponent }) == ["FABA-BOX", "FABA-BOX 1"])
    }

    @Test func manualAcceptsMkiItselfOrParent() throws {
        let root = try makeTemp(); defer { try? FileManager.default.removeItem(at: root) }
        let parent = root.appendingPathComponent("stick")
        try mkdir(parent.appendingPathComponent("MKI01"))
        let viaParent = try #require(Volume.manual(folder: parent))
        #expect(viaParent.mkiRoot.lastPathComponent == "MKI01")
        #expect(viaParent.mountPoint.lastPathComponent == "stick")
        let viaMki = try #require(Volume.manual(folder: parent.appendingPathComponent("MKI01")))
        #expect(viaMki.mkiRoot.lastPathComponent == "MKI01")
        #expect(viaMki.mountPoint.lastPathComponent == "stick")
        let empty = root.appendingPathComponent("empty"); try mkdir(empty)
        #expect(Volume.manual(folder: empty) == nil)
    }

    @Test func installCreatesFolderAndCopies() throws {
        let root = try makeTemp(); defer { try? FileManager.default.removeItem(at: root) }
        let vol = try makeVolume(root)
        let local = try makeLocal(root)
        try vol.install(local: local, directory: "T0001", name: "CP01.MKI")
        let target = vol.mkiRoot.appendingPathComponent("T0001/CP01.MKI")
        #expect(try Data(contentsOf: target) == Data(contentsOf: local))
        #expect(vol.localSize(directory: "T0001", name: "CP01.MKI") == 1000)
        #expect(vol.localSize(directory: "T0001", name: "CP09.MKI") == nil)
        let names = try FileManager.default.contentsOfDirectory(atPath: target.deletingLastPathComponent().path)
        #expect(names == ["CP01.MKI"])
    }

    @Test func installReplacesExistingOnlyViaAtomicRename() throws {
        let root = try makeTemp(); defer { try? FileManager.default.removeItem(at: root) }
        let vol = try makeVolume(root)
        let dir = vol.mkiRoot.appendingPathComponent("K1")
        try mkdir(dir)
        try Data("old".utf8).write(to: dir.appendingPathComponent("CP01.MKI"))
        try Data("keep".utf8).write(to: dir.appendingPathComponent("CP02.MKI"))
        let local = try makeLocal(root, bytes: 50)
        try vol.install(local: local, directory: "K1", name: "CP01.MKI")
        #expect(vol.localSize(directory: "K1", name: "CP01.MKI") == 50)
        #expect(try String(contentsOf: dir.appendingPathComponent("CP02.MKI"), encoding: .utf8) == "keep")
    }

    @Test func installFailureKeepsOldTarget() throws {
        let root = try makeTemp(); defer { try? FileManager.default.removeItem(at: root) }
        let vol = try makeVolume(root)
        let dir = vol.mkiRoot.appendingPathComponent("K1"); try mkdir(dir)
        try Data("old".utf8).write(to: dir.appendingPathComponent("CP01.MKI"))
        let missing = root.appendingPathComponent("nope.mp3")
        #expect(throws: VolumeError.self) { try vol.install(local: missing, directory: "K1", name: "CP01.MKI") }
        #expect(try String(contentsOf: dir.appendingPathComponent("CP01.MKI"), encoding: .utf8) == "old")
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted() == ["CP01.MKI"])
    }

    @Test func notEnoughSpaceWritesNothing() throws {
        let root = try makeTemp(); defer { try? FileManager.default.removeItem(at: root) }
        let vol = try makeVolume(root, free: 500)
        let local = try makeLocal(root, bytes: 1000)
        #expect(throws: VolumeError.notEnoughSpace(needed: 1000, free: 500)) {
            try vol.install(local: local, directory: "T0001", name: "CP01.MKI")
        }
        #expect(!FileManager.default.fileExists(atPath: vol.mkiRoot.appendingPathComponent("T0001").path))
    }

    @Test func rejectsHostileNames() throws {
        let root = try makeTemp(); defer { try? FileManager.default.removeItem(at: root) }
        let vol = try makeVolume(root)
        let local = try makeLocal(root)
        let bad: [(String, String)] = [("..", "CP01.MKI"), ("a/b", "CP01.MKI"), ("", "CP01.MKI"),
                                       ("K1", "../CP01.MKI"), ("K1", "CP1.MKI"), ("K1", "CP01.MKI.part"),
                                       ("K1", "note.txt"), ("K1", "CP01.MKI/x"), ("K1", "CP01.MKI\n")]
        for (d, n) in bad {
            do { try vol.install(local: local, directory: d, name: n); Issue.record("accepted \(d) \(n)") }
            catch let e as VolumeError { if case .writeFailed = e {} else { Issue.record("wrong error \(e)") } }
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: vol.mkiRoot.path).isEmpty)
        let outside = try FileManager.default.contentsOfDirectory(atPath: vol.mountPoint.path)
        #expect(outside == ["MKI01"])
    }

    @Test func folderVanishesMidwayNoCrashNoPart() throws {
        let root = try makeTemp(); defer { try? FileManager.default.removeItem(at: root) }
        let mkiBox = Recorder()
        let vol = try makeVolume(root, afterCopy: { part in
            mkiBox.add(part)
            try? FileManager.default.removeItem(at: part.deletingLastPathComponent())
        })
        let local = try makeLocal(root)
        do {
            try vol.install(local: local, directory: "T0001", name: "CP01.MKI")
            Issue.record("should throw")
        } catch let e as VolumeError {
            #expect(e == .gone || { if case .writeFailed = e { return true }; return false }())
        }
        #expect(mkiBox.urls.count == 1)
        #expect(!FileManager.default.fileExists(atPath: vol.mkiRoot.appendingPathComponent("T0001").path))
    }

    @Test func volumeVanishesMidwayIsGone() throws {
        let root = try makeTemp(); defer { try? FileManager.default.removeItem(at: root) }
        let vol = try makeVolume(root, afterCopy: { part in
            // remove the whole MKI01 (simulates unplug)
            try? FileManager.default.removeItem(at: part.deletingLastPathComponent().deletingLastPathComponent())
        })
        let local = try makeLocal(root)
        #expect(throws: VolumeError.gone) { try vol.install(local: local, directory: "T0001", name: "CP01.MKI") }
    }

    @Test func removeOwnPartFilesOnlyRemovesParts() throws {
        let root = try makeTemp(); defer { try? FileManager.default.removeItem(at: root) }
        let vol = try makeVolume(root)
        let d = vol.mkiRoot.appendingPathComponent("K1"); try mkdir(d)
        try Data("x".utf8).write(to: d.appendingPathComponent("CP01.MKI.part"))
        try Data("x".utf8).write(to: d.appendingPathComponent("CP02.MKI"))
        try Data("x".utf8).write(to: d.appendingPathComponent("note.txt"))
        try Data("x".utf8).write(to: d.appendingPathComponent("other.part"))
        try Data("x".utf8).write(to: vol.mkiRoot.appendingPathComponent("top.MKI.part"))
        try mkdir(d.appendingPathComponent("sub.MKI.part"))   // a directory: must stay
        let removed = vol.removeOwnPartFiles()
        #expect(Set(removed) == ["K1/CP01.MKI.part", "top.MKI.part"])
        let fm = FileManager.default
        #expect(!fm.fileExists(atPath: d.appendingPathComponent("CP01.MKI.part").path))
        #expect(fm.fileExists(atPath: d.appendingPathComponent("CP02.MKI").path))
        #expect(fm.fileExists(atPath: d.appendingPathComponent("note.txt").path))
        #expect(fm.fileExists(atPath: d.appendingPathComponent("other.part").path))
        #expect(fm.fileExists(atPath: d.appendingPathComponent("sub.MKI.part").path))
    }

    @Test func ejectUsesInjectedOperation() throws {
        let root = try makeTemp(); defer { try? FileManager.default.removeItem(at: root) }
        let rec = Recorder()
        let vol = try makeVolume(root, eject: { rec.add($0) })
        try vol.eject()
        #expect(rec.urls == [vol.mountPoint])
    }

    @Test func freeBytesUsesInjectedProvider() throws {
        let root = try makeTemp(); defer { try? FileManager.default.removeItem(at: root) }
        let vol = try makeVolume(root, free: 1234)
        #expect(vol.freeBytes() == 1234)
    }
}
