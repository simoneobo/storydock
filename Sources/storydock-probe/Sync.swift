import Foundation
import StoryDockCore

func runSync(_ args: [String]) async -> Int32 {
    guard let options = parseProbeOptions(args, valueOptions: ["--volume", "--only"], flagOptions: ["--write"]),
          let volumePath = options.values["--volume"],
          let rawOnly = options.values["--only"] else {
        printErr(usageText)
        return 2
    }
    let only: [String]
    do { only = try parseOnlyDirectories(rawOnly) } catch {
        printErr("Errore: --only deve essere un elenco di cartelle valide separate da virgola.")
        return 2
    }
    guard let credentials = Credentials.fromEnvironment() else {
        printErr("Errore: imposta STORYDOCK_EMAIL e STORYDOCK_PASSWORD nell'ambiente.")
        return 2
    }
    guard let volume = resolveVolume(volumePath) else {
        printErr("Errore: la cartella indicata non contiene MKI01.")
        return 2
    }
    let write = options.flags.contains("--write")

    let work: URL
    do { work = try makeProbeTempDirectory("sync") } catch {
        printErr("Errore: cartella temporanea non creata.")
        return 1
    }
    defer { try? FileManager.default.removeItem(at: work) }

    let engine: SyncEngine
    let plan: [SectionPlan]
    do {
        let session = try await makeSession(credentials)
        engine = SyncEngine(
            session: session,
            api: ServiceAPI(),
            downloader: Downloader(),
            cacheDirectory: work.appendingPathComponent("cache", isDirectory: true),
            statePath: work.appendingPathComponent("state.json")
        )
        plan = try await engine.loadPlan(volume: volume).filter { only.contains($0.directory) }
    } catch {
        printErr("Errore: \(AppError(error).messaggio)")
        return 1
    }

    for section in plan {
        for track in section.tracks {
            print("\(track.directory)/\(track.name) \(track.status)")
        }
    }
    print("sezioni nel piano: \(plan.count)")
    guard write else {
        print("dry-run: nessuna scrittura (usa --write per scrivere)")
        return 0
    }

    print("scrittura sulla chiavetta: \(volume.mountPoint.path)")
    signal(SIGINT, SIG_IGN)
    let task = Task {
        try await engine.run(plan: plan, volume: volume, confirmedChangedSections: []) { event in
            switch event {
            case .trackStarted(let dir, let name): print("inizio \(dir)/\(name)")
            case .progress: break
            case .trackDone(let dir, let name): print("ok \(dir)/\(name)")
            case .trackFailed(let dir, let name, let error): print("errore \(dir)/\(name): \(error.messaggio)")
            }
        }
    }
    let source = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
    source.setEventHandler { task.cancel() }
    source.resume()
    defer { source.cancel() }

    do {
        let summary = try await task.value
        print("riepilogo: fatte \(summary.done), fallite \(summary.failed), saltate \(summary.skipped)")
        return summary.failed == 0 ? 0 : 1
    } catch is CancellationError {
        print("interrotto")
        return 1
    } catch {
        printErr("Errore: \(AppError(error).messaggio)")
        return 1
    }
}
