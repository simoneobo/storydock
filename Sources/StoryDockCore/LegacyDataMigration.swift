import Foundation

/// Folder names under `~/Library/Application Support` and `~/Library/Caches`.
public enum StoragePaths {
    public static let folderName = "StoryDock"
    /// Folder used before the rename; only read by `LegacyDataMigration`.
    public static let legacyFolderName = "FabaSync"

    public static func statePath(applicationSupport: URL) -> URL {
        applicationSupport
            .appendingPathComponent(folderName, isDirectory: true)
            .appendingPathComponent("state.json")
    }

    public static func cacheDirectory(caches: URL) -> URL {
        caches.appendingPathComponent(folderName, isDirectory: true)
    }
}

/// One-shot move of the user's data from the names used before the rename (Keychain service
/// `it.faba.sync.refresh`, `~/Library/Application Support/FabaSync/state.json`) to the current ones.
///
/// Rules: idempotent (a second run finds nothing to do); never overwrites data that already exists
/// under the new names; on any failure the old data stays where it was and the app starts as if
/// nothing had been migrated. Nothing is logged. The old cache folder is left alone (it only holds
/// re-downloadable files).
public struct LegacyDataMigration: Sendable {
    public static let legacyKeychainService = "it.faba.sync.refresh"

    public enum Step: Equatable, Sendable {
        case migrated
        case notNeeded
        case failed
    }

    public struct Outcome: Equatable, Sendable {
        public var keychain: Step
        public var state: Step

        public init(keychain: Step, state: Step) {
            self.keychain = keychain
            self.state = state
        }
    }

    let oldTokens: TokenStore
    let newTokens: TokenStore
    let oldStatePath: URL
    let newStatePath: URL

    public init(oldTokens: TokenStore, newTokens: TokenStore, oldStatePath: URL, newStatePath: URL) {
        self.oldTokens = oldTokens
        self.newTokens = newTokens
        self.oldStatePath = oldStatePath
        self.newStatePath = newStatePath
    }

    /// Old and new `state.json` under the given Application Support folder.
    public static func standard(applicationSupport: URL, oldTokens: TokenStore, newTokens: TokenStore)
        -> LegacyDataMigration {
        LegacyDataMigration(
            oldTokens: oldTokens,
            newTokens: newTokens,
            oldStatePath: applicationSupport
                .appendingPathComponent(StoragePaths.legacyFolderName, isDirectory: true)
                .appendingPathComponent("state.json"),
            newStatePath: StoragePaths.statePath(applicationSupport: applicationSupport))
    }

    @discardableResult
    public func run() -> Outcome {
        Outcome(keychain: migrateToken(), state: migrateState())
    }

    private func migrateToken() -> Step {
        guard let token = oldTokens.loadRefreshToken(), !token.isEmpty else { return .notNeeded }
        guard newTokens.loadRefreshToken() == nil else { return .notNeeded }
        newTokens.save(refreshToken: token)
        // Delete the old item only once the copy reads back identical.
        guard newTokens.loadRefreshToken() == token else { return .failed }
        oldTokens.clear()
        return .migrated
    }

    private func migrateState() -> Step {
        let fm = FileManager.default
        guard fm.fileExists(atPath: oldStatePath.path) else { return .notNeeded }
        guard !fm.fileExists(atPath: newStatePath.path) else { return .notNeeded }
        do {
            try fm.createDirectory(at: newStatePath.deletingLastPathComponent(), withIntermediateDirectories: true)
            // moveItem fails if the destination appeared meanwhile: an existing file is never overwritten.
            try fm.moveItem(at: oldStatePath, to: newStatePath)
        } catch {
            return .failed
        }
        // Remove the old folder only if the move left it empty.
        let oldFolder = oldStatePath.deletingLastPathComponent()
        if let contents = try? fm.contentsOfDirectory(atPath: oldFolder.path), contents.isEmpty {
            try? fm.removeItem(at: oldFolder)
        }
        return .migrated
    }
}
