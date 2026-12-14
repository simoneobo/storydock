import Foundation

public struct TrackRecord: Codable, Equatable, Sendable {
    public var audioUrl: String
    public var lastUpdate: String?
    public var size: Int64

    public init(audioUrl: String, lastUpdate: String?, size: Int64) {
        self.audioUrl = audioUrl
        self.lastUpdate = lastUpdate
        self.size = size
    }
}

public enum SyncStateError: Error, Equatable, Sendable {
    /// The state file exists but cannot be decoded. It is never overwritten automatically.
    case corrupt
}

public struct SyncState: Codable, Equatable, Sendable {
    /// Key: "<directory>/<track name>", e.g. "T0001/CP01.MKI".
    public var tracks: [String: TrackRecord]

    public init(tracks: [String: TrackRecord] = [:]) {
        self.tracks = tracks
    }

    public static func key(directory: String, name: String) -> String {
        "\(directory)/\(name)"
    }

    /// Missing file = empty state. Unreadable/undecodable content throws `SyncStateError.corrupt`.
    public static func load(from url: URL) throws -> SyncState {
        guard FileManager.default.fileExists(atPath: url.path) else { return SyncState() }
        let data = try Data(contentsOf: url)
        do {
            return try JSONDecoder().decode(SyncState.self, from: data)
        } catch {
            throw SyncStateError.corrupt
        }
    }

    /// Atomic write: temp file in the same directory, then replace.
    public func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}
