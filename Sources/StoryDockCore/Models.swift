import Foundation

public struct Chapter: Decodable, Sendable, Equatable {
    public let character: String
    public let characterDir: String
    public let audioUrl: URL?
    /// Raw string as returned by the API.
    public let lastUpdate: String?
}

public struct Section: Decodable, Sendable, Equatable {
    public let chapters: [Chapter]

    /// Directory name taken from the first chapter's `characterDir`.
    public var directory: String? { chapters.first?.characterDir }

    /// Display title taken from the first chapter's `character`.
    public var title: String { chapters.first?.character ?? "" }

    /// Track file name for a zero-based index: 0 -> "CP01.MKI".
    public func trackName(at index: Int) -> String {
        String(format: "CP%02d.MKI", index + 1)
    }
}

public struct AudioResponse: Decodable, Sendable {
    public let data: [Section]
}

public enum DirectoryError: Error {
    case unsafe(String)
}

/// Validates a directory name coming from the API: no empty, no `.`/`..`, no path separators, no control characters.
public func safeDirectory(_ raw: String) throws -> String {
    if raw.isEmpty || raw == "." || raw == ".."
        || raw.unicodeScalars.contains(where: { $0 == "/" || $0 == "\\" || $0.properties.generalCategory == .control }) {
        throw DirectoryError.unsafe(raw)
    }
    return raw
}
