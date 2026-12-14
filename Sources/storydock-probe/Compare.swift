import Foundation
import StoryDockCore

func runCompare(_ args: [String]) async -> Int32 {
    guard let options = parseProbeOptions(args, valueOptions: ["--volume", "--only"], flagOptions: []),
          let volumePath = options.values["--volume"] else {
        printErr(usageText)
        return 2
    }
    var only: [String]?
    if let raw = options.values["--only"] {
        do { only = try parseOnlyDirectories(raw) } catch {
            printErr("Errore: --only deve essere un elenco di cartelle valide separate da virgola.")
            return 2
        }
    }
    guard let credentials = Credentials.fromEnvironment() else {
        printErr("Errore: imposta STORYDOCK_EMAIL e STORYDOCK_PASSWORD nell'ambiente.")
        return 2
    }
    guard let volume = resolveVolume(volumePath) else {
        printErr("Errore: la cartella indicata non contiene MKI01.")
        return 2
    }

    let sections: [Section]
    do {
        let session = try await makeSession(credentials)
        let token = try await session.validIdToken()
        sections = try await ServiceAPI().audio(idToken: token)
    } catch {
        printErr("Errore: \(AppError(error).messaggio)")
        return 1
    }

    let temp: URL
    do { temp = try makeProbeTempDirectory("compare") } catch {
        printErr("Errore: cartella temporanea non creata.")
        return 1
    }
    defer { try? FileManager.default.removeItem(at: temp) }

    let downloader = Downloader()
    var counts: [String: Int] = [:]
    var allOk = true
    for section in sections {
        guard let dir = section.directory else { continue }
        if let only, !only.contains(dir) { continue }
        for (index, chapter) in section.chapters.enumerated() {
            guard let url = chapter.audioUrl else { continue }
            let name = section.trackName(at: index)
            let local = volume.localSize(directory: dir, name: name)
            let localText = local.map { String($0) } ?? "-"
            let cached = temp.appendingPathComponent("\(UUID().uuidString).download")
            var label: String
            var remoteText: String
            do {
                let remote = try await downloader.download(from: url, to: cached) { _, _ in }
                remoteText = String(remote)
                var hashesEqual: Bool?
                if let local, local == remote {
                    let localURL = volume.mkiRoot.appendingPathComponent(dir, isDirectory: true).appendingPathComponent(name)
                    hashesEqual = (try? sha256Hex(of: localURL)) == (try? sha256Hex(of: cached))
                }
                label = classifyTrack(localSize: local, remoteSize: remote, hashesEqual: hashesEqual).label
            } catch DownloadError.sizeMismatch(let expected, let got) {
                label = "ERROR(size/encoding)"
                remoteText = "expected=\(expected) got=\(got)"
            } catch {
                label = "ERROR"
                remoteText = "-"
                printErr("Errore su \(dir)/\(name): \(AppError(error).messaggio)")
            }
            try? FileManager.default.removeItem(at: cached)
            if label != "OK" { allOk = false }
            let key = label.hasPrefix("ERROR") ? "ERROR" : label
            counts[key, default: 0] += 1
            print("\(label)  \(dir)/\(name)  local=\(localText) remote=\(remoteText)")
        }
    }
    let total = counts.values.reduce(0, +)
    print("totale: \(total)  OK: \(counts["OK", default: 0])  DIFF: \(counts["DIFF", default: 0])  DIFF(content): \(counts["DIFF(content)", default: 0])  MISSING: \(counts["MISSING", default: 0])  ERROR: \(counts["ERROR", default: 0])")
    return allOk ? 0 : 1
}
