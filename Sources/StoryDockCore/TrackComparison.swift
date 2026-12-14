import Foundation
import CryptoKit

public enum TrackVerdict: Equatable, Sendable {
    case ok, diffSize, diffContent, missing

    public var label: String {
        switch self {
        case .ok: "OK"
        case .diffSize: "DIFF"
        case .diffContent: "DIFF(content)"
        case .missing: "MISSING"
        }
    }
}

/// Classifies a remote track against the local copy on the volume.
/// `hashesEqual` is only meaningful when sizes are equal; nil there means "not verified" and counts as a content difference.
public func classifyTrack(localSize: Int64?, remoteSize: Int64, hashesEqual: Bool?) -> TrackVerdict {
    guard let localSize else { return .missing }
    if localSize != remoteSize { return .diffSize }
    return hashesEqual == true ? .ok : .diffContent
}

public enum OnlyListError: Error, Equatable, Sendable {
    case empty
    case unsafe(String)
}

/// Parses a comma-separated list of directory names. Trims, drops empty items and duplicates, keeps order.
public func parseOnlyDirectories(_ raw: String) throws -> [String] {
    var result: [String] = []
    for part in raw.split(separator: ",", omittingEmptySubsequences: true) {
        let item = part.trimmingCharacters(in: .whitespaces)
        if item.isEmpty { continue }
        do { _ = try safeDirectory(item) } catch { throw OnlyListError.unsafe(item) }
        if !result.contains(item) { result.append(item) }
    }
    if result.isEmpty { throw OnlyListError.empty }
    return result
}

/// Streaming SHA-256 (1 MiB chunks), lowercase hex.
public func sha256Hex(of url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hasher = SHA256()
    while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
        hasher.update(data: chunk)
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
}
