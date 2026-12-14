import Foundation
import AppKit

public enum VolumeError: Error, Equatable {
    case notMounted
    case notEnoughSpace(needed: Int64, free: Int64)
    case writeFailed(String)
    case gone
}

/// A FABA-BOX volume (or a folder chosen by hand) that contains `MKI01`.
/// Deletes only files ending in `.MKI.part`. Never deletes directories.
public struct Volume: Equatable, Sendable {
    public let mountPoint: URL
    public var mkiRoot: URL { mountPoint.appendingPathComponent("MKI01", isDirectory: true) }

    /// Safety margin kept free on the volume on top of the file size.
    static let safetyMargin: Int64 = 1_048_576

    private let freeSpace: @Sendable (URL) -> Int64?
    private let ejectOperation: @Sendable (URL) throws -> Void
    /// Test hook, called with the `.part` URL after the copy and before the final rename.
    private let afterCopy: (@Sendable (URL) -> Void)?

    public init(
        mountPoint: URL,
        freeSpace: @escaping @Sendable (URL) -> Int64? = Volume.systemFreeSpace,
        ejectOperation: @escaping @Sendable (URL) throws -> Void = Volume.systemEject,
        afterCopy: (@Sendable (URL) -> Void)? = nil
    ) {
        self.mountPoint = mountPoint
        self.freeSpace = freeSpace
        self.ejectOperation = ejectOperation
        self.afterCopy = afterCopy
    }

    public static func == (lhs: Volume, rhs: Volume) -> Bool { lhs.mountPoint == rhs.mountPoint }

    public static let systemFreeSpace: @Sendable (URL) -> Int64? = { url in
        guard let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]),
              let free = values.volumeAvailableCapacity else { return nil }
        return Int64(free)
    }

    public static let systemEject: @Sendable (URL) throws -> Void = { url in
        try NSWorkspace.shared.unmountAndEjectDevice(at: url)
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    /// Folders named `FABA-BOX` or `FABA-BOX <n>` that contain `MKI01`.
    public static func locate(in volumesRoot: URL = URL(fileURLWithPath: "/Volumes")) -> [Volume] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: volumesRoot.path) else { return [] }
        return names.sorted().compactMap { name in
            guard name.wholeMatch(of: /FABA-BOX( [0-9]+)?/) != nil else { return nil }
            let mp = volumesRoot.appendingPathComponent(name, isDirectory: true)
            guard isDirectory(mp.appendingPathComponent("MKI01", isDirectory: true)) else { return nil }
            return Volume(mountPoint: mp)
        }
    }

    /// Chosen folder: accepted if it is `MKI01` itself (mount point = its parent) or contains `MKI01`.
    public static func manual(folder: URL) -> Volume? {
        if folder.lastPathComponent == "MKI01", isDirectory(folder) {
            return Volume(mountPoint: folder.deletingLastPathComponent())
        }
        if isDirectory(folder.appendingPathComponent("MKI01", isDirectory: true)) {
            return Volume(mountPoint: folder)
        }
        return nil
    }

    public func localSize(directory: String, name: String) -> Int64? {
        let url = mkiRoot.appendingPathComponent(directory, isDirectory: true).appendingPathComponent(name)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber else { return nil }
        return size.int64Value
    }

    public func freeBytes() -> Int64? { freeSpace(mountPoint) }

    /// Copies `local` to `<mki>/<directory>/<name>.part`, then renames it to `<name>`.
    /// An existing target is replaced only by that final atomic rename (update case).
    /// Nothing else is touched. No `.part` is left behind on success or failure.
    public func install(local: URL, directory: String, name: String) throws {
        do { _ = try safeDirectory(directory) } catch {
            throw VolumeError.writeFailed("invalid directory")
        }
        guard name.wholeMatch(of: /CP[0-9]{2,}\.MKI/) != nil else {
            throw VolumeError.writeFailed("invalid track name")
        }
        guard Self.isDirectory(mkiRoot) else { throw VolumeError.gone }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: local.path),
              let needed = (attrs[.size] as? NSNumber)?.int64Value else {
            throw VolumeError.writeFailed("local file unreadable")
        }
        if let free = freeBytes(), needed + Self.safetyMargin > free {
            throw VolumeError.notEnoughSpace(needed: needed, free: free)
        }
        let folder = mkiRoot.appendingPathComponent(directory, isDirectory: true)
        let target = folder.appendingPathComponent(name)
        let part = folder.appendingPathComponent(name + ".part")
        let fm = FileManager.default
        func fail(_ error: Error) -> VolumeError {
            if !Self.isDirectory(mkiRoot) { return .gone }
            return .writeFailed("\((error as NSError).domain) \((error as NSError).code)")
        }
        var ownPart = false
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            // Only a regular file may be removed or reused as our own .part. Never a directory or symlink.
            var st = stat()
            if lstat(part.path, &st) == 0 {
                guard (st.st_mode & S_IFMT) == S_IFREG else {
                    throw VolumeError.writeFailed("part path is not a regular file")
                }
                try fm.removeItem(at: part)
            }
            guard fm.createFile(atPath: part.path, contents: nil) else {
                throw CocoaError(.fileWriteUnknown)
            }
            ownPart = true
            // Data only: no xattrs, so no AppleDouble sidecars on FAT/exFAT.
            let input = try FileHandle(forReadingFrom: local)
            defer { try? input.close() }
            let output = try FileHandle(forWritingTo: part)
            do {
                while let chunk = try input.read(upToCount: 1_048_576), !chunk.isEmpty {
                    try output.write(contentsOf: chunk)
                }
                try output.synchronize()
                try output.close()
            } catch {
                try? output.close()
                throw error
            }
            afterCopy?(part)
            if rename(part.path, target.path) != 0 {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
        } catch {
            if ownPart, part.lastPathComponent.hasSuffix(".MKI.part") { try? fm.removeItem(at: part) }
            if let v = error as? VolumeError, case .writeFailed = v { throw v }
            throw fail(error)
        }
    }

    /// Removes only regular files named `*.MKI.part` under `MKI01`. Returns their relative names.
    public func removeOwnPartFiles() -> [String] {
        let fm = FileManager.default
        guard let walker = fm.enumerator(
            at: mkiRoot,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: []
        ) else { return [] }
        var found: [URL] = []
        for case let url as URL in walker {
            guard url.lastPathComponent.hasSuffix(".MKI.part"),
                  (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            found.append(url)
        }
        let base = mkiRoot.standardizedFileURL.resolvingSymlinksInPath().path + "/"
        var removed: [String] = []
        for url in found {
            let full = url.standardizedFileURL.resolvingSymlinksInPath().path
            guard (try? fm.removeItem(at: url)) != nil else { continue }
            removed.append(full.hasPrefix(base) ? String(full.dropFirst(base.count)) : url.lastPathComponent)
        }
        return removed
    }

    public func eject() throws {
        guard Self.isDirectory(mountPoint) else { throw VolumeError.notMounted }
        do { try ejectOperation(mountPoint) } catch {
            throw VolumeError.writeFailed("eject failed")
        }
    }
}
