import Foundation
import StoryDockCore

func printErr(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

let usageText = """
Uso:
  storydock-probe login
  storydock-probe compare --volume <percorso> [--only <dir,dir>]
  storydock-probe sync --volume <percorso> --only <dir,dir> [--write]
  storydock-probe pair <codice>   (chiede conferma: scrivi 'si')
Richiede STORYDOCK_EMAIL e STORYDOCK_PASSWORD nell'ambiente. Senza --write, sync non scrive nulla.
"""

struct ProbeOptions {
    var values: [String: String] = [:]
    var flags: Set<String> = []
}

/// Glue only: `--name value` options and bare flags. Returns nil on unknown or malformed arguments.
func parseProbeOptions(_ args: [String], valueOptions: Set<String>, flagOptions: Set<String>) -> ProbeOptions? {
    var result = ProbeOptions()
    var i = 0
    while i < args.count {
        let arg = args[i]
        if flagOptions.contains(arg) {
            result.flags.insert(arg)
            i += 1
        } else if valueOptions.contains(arg), i + 1 < args.count, result.values[arg] == nil {
            result.values[arg] = args[i + 1]
            i += 2
        } else {
            return nil
        }
    }
    return result
}

struct Credentials {
    let email: String
    let password: String

    static func fromEnvironment() -> Credentials? {
        let env = ProcessInfo.processInfo.environment
        guard let email = env["STORYDOCK_EMAIL"], !email.isEmpty,
              let password = env["STORYDOCK_PASSWORD"], !password.isEmpty else { return nil }
        return Credentials(email: email, password: password)
    }
}

func makeSession(_ credentials: Credentials) async throws -> Session {
    let session = Session(auth: CognitoClient(), store: MemoryTokenStore())
    try await session.signIn(email: credentials.email, password: credentials.password, remember: false)
    return session
}

func resolveVolume(_ path: String) -> Volume? {
    Volume.manual(folder: URL(fileURLWithPath: path, isDirectory: true))
}

func makeProbeTempDirectory(_ label: String) throws -> URL {
    let dir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("storydock-probe-\(label)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}
