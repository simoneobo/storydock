import Testing
import Foundation
@testable import StoryDockCore

/// A store that silently drops writes, like a Keychain that refuses `SecItemAdd`.
private final class ReadOnlyTokenStore: TokenStore, @unchecked Sendable {
    private let token: String?
    init(_ token: String? = nil) { self.token = token }
    func loadRefreshToken() -> String? { token }
    func save(refreshToken: String) {}
    func clear() {}
}

private func makeTempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("storydock-migration-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private func write(_ text: String, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
}

private func read(_ url: URL) throws -> String {
    String(decoding: try Data(contentsOf: url), as: UTF8.self)
}

@Suite struct LegacyDataMigrationTests {
    private func migration(old: TokenStore = MemoryTokenStore(), new: TokenStore = MemoryTokenStore(),
                           base: URL) -> LegacyDataMigration {
        LegacyDataMigration.standard(applicationSupport: base, oldTokens: old, newTokens: new)
    }

    // MARK: Names

    @Test func namesMatchTheOldAndNewIdentifiers() throws {
        #expect(LegacyDataMigration.legacyKeychainService == "it.faba.sync.refresh")
        #expect(KeychainTokenStore.defaultService == "io.github.simoneobo.storydock.refresh")
        #expect(StoragePaths.folderName == "StoryDock")
        #expect(StoragePaths.legacyFolderName == "FabaSync")
        let base = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: base) }
        let m = migration(base: base)
        #expect(m.oldStatePath == base.appendingPathComponent("FabaSync/state.json"))
        #expect(m.newStatePath == base.appendingPathComponent("StoryDock/state.json"))
        #expect(StoragePaths.statePath(applicationSupport: base) == m.newStatePath)
    }

    // MARK: Keychain

    @Test func copiesOldTokenToNewServiceAndDeletesOld() throws {
        let base = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: base) }
        let old = MemoryTokenStore(), new = MemoryTokenStore()
        old.save(refreshToken: "tok-old")
        let outcome = migration(old: old, new: new, base: base).run()
        #expect(outcome.keychain == .migrated)
        #expect(new.loadRefreshToken() == "tok-old")
        #expect(old.loadRefreshToken() == nil)
    }

    @Test func existingNewTokenIsNeverReplaced() throws {
        let base = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: base) }
        let old = MemoryTokenStore(), new = MemoryTokenStore()
        old.save(refreshToken: "tok-old")
        new.save(refreshToken: "tok-new")
        let outcome = migration(old: old, new: new, base: base).run()
        #expect(outcome.keychain == .notNeeded)
        #expect(new.loadRefreshToken() == "tok-new")
        #expect(old.loadRefreshToken() == "tok-old")
    }

    @Test func noOldTokenMeansNothingToDo() throws {
        let base = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: base) }
        let new = MemoryTokenStore()
        let outcome = migration(new: new, base: base).run()
        #expect(outcome == .init(keychain: .notNeeded, state: .notNeeded))
        #expect(new.loadRefreshToken() == nil)
    }

    @Test func failedWriteKeepsOldToken() throws {
        let base = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: base) }
        let old = MemoryTokenStore()
        old.save(refreshToken: "tok-old")
        let outcome = migration(old: old, new: ReadOnlyTokenStore(), base: base).run()
        #expect(outcome.keychain == .failed)
        #expect(old.loadRefreshToken() == "tok-old")
    }

    @Test func realKeychainWithThrowawayServices() throws {
        let base = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: base) }
        let id = UUID().uuidString
        let old = KeychainTokenStore(service: "io.github.simoneobo.storydock.test.old.\(id)")
        let new = KeychainTokenStore(service: "io.github.simoneobo.storydock.test.new.\(id)")
        defer { old.clear(); new.clear() }
        old.save(refreshToken: "tok-kc")
        let outcome = migration(old: old, new: new, base: base).run()
        #expect(outcome.keychain == .migrated)
        #expect(new.loadRefreshToken() == "tok-kc")
        #expect(old.loadRefreshToken() == nil)
    }

    // MARK: state.json

    @Test func movesOldStateFile() throws {
        let base = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: base) }
        let m = migration(base: base)
        try write(#"{"tracks":{}}"#, to: m.oldStatePath)
        let outcome = m.run()
        #expect(outcome.state == .migrated)
        #expect(try read(m.newStatePath) == #"{"tracks":{}}"#)
        #expect(!FileManager.default.fileExists(atPath: m.oldStatePath.path))
    }

    @Test func corruptOldStateIsMovedByteForByte() throws {
        let base = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: base) }
        let m = migration(base: base)
        try write("not json {", to: m.oldStatePath)
        #expect(m.run().state == .migrated)
        #expect(try read(m.newStatePath) == "not json {")
    }

    @Test func existingNewStateIsNeverOverwritten() throws {
        let base = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: base) }
        let m = migration(base: base)
        try write("old", to: m.oldStatePath)
        try write("new, even if corrupt {", to: m.newStatePath)
        #expect(m.run().state == .notNeeded)
        #expect(try read(m.newStatePath) == "new, even if corrupt {")
        #expect(try read(m.oldStatePath) == "old")
    }

    @Test func moveFailureKeepsOldState() throws {
        let base = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: base) }
        let m = migration(base: base)
        try write("old", to: m.oldStatePath)
        // A regular file where the new folder should be: the folder cannot be created.
        try write("blocker", to: m.newStatePath.deletingLastPathComponent())
        #expect(m.run().state == .failed)
        #expect(try read(m.oldStatePath) == "old")
    }

    @Test func runningTwiceIsIdempotent() throws {
        let base = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: base) }
        let old = MemoryTokenStore(), new = MemoryTokenStore()
        old.save(refreshToken: "tok-old")
        let m = migration(old: old, new: new, base: base)
        try write("state", to: m.oldStatePath)
        #expect(m.run() == .init(keychain: .migrated, state: .migrated))
        #expect(m.run() == .init(keychain: .notNeeded, state: .notNeeded))
        #expect(new.loadRefreshToken() == "tok-old")
        #expect(try read(m.newStatePath) == "state")
    }
}
