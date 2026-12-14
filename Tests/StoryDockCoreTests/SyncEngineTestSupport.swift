import Foundation
@testable import StoryDockCore

/// URLProtocol stub for SyncEngine tests: no request leaves the process.
/// Routes are keyed by URL host, so each test owns its own host and tests can run in parallel.
final class EngineStubProtocol: URLProtocol, @unchecked Sendable {
    enum Reply: Sendable {
        case json(String)
        case bytes(Data)
        case fail(URLError.Code)
        /// Sends the response and `first`, calls `started`, then never finishes (until cancelled).
        case hang(first: Data, started: @Sendable () -> Void)
    }

    typealias Handler = @Sendable (_ path: String) -> Reply

    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: Handler] = [:]

    static func register(host: String, handler: @escaping Handler) {
        lock.withLock { handlers[host] = handler }
    }

    static func unregister(host: String) {
        _ = lock.withLock { handlers.removeValue(forKey: host) }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let handler = Self.lock.withLock { Self.handlers[url.host ?? ""] }
        let reply = handler?(url.path) ?? .fail(.cannotFindHost)
        switch reply {
        case .json(let body):
            respond(url: url, status: 200, length: nil)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        case .bytes(let data):
            respond(url: url, status: 200, length: data.count)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        case .fail(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .hang(let first, let started):
            respond(url: url, status: 200, length: first.count * 100)
            client?.urlProtocol(self, didLoad: first)
            started()
        }
    }

    private func respond(url: URL, status: Int, length: Int?) {
        var headers: [String: String] = [:]
        if let length { headers["Content-Length"] = String(length) }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    }

    override func stopLoading() {}
}

final class EngineClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date(timeIntervalSince1970: 1_000_000)
    var now: Date { lock.withLock { current } }
    func advance(_ seconds: TimeInterval) { lock.withLock { current = current.addingTimeInterval(seconds) } }
}

actor EngineFakeAuth: CognitoAuthenticating {
    private(set) var refreshCalls = 0
    private var refreshError: Error?
    let clock: EngineClock

    init(clock: EngineClock) { self.clock = clock }

    func setRefreshError(_ error: Error?) { refreshError = error }

    func signIn(email: String, password: String) async throws -> AuthTokens {
        AuthTokens(idToken: "id-signin", refreshToken: "refresh-1", expiresAt: clock.now.addingTimeInterval(3600))
    }

    func refresh(refreshToken: String) async throws -> AuthTokens {
        refreshCalls += 1
        if let refreshError { throw refreshError }
        return AuthTokens(idToken: "id-refresh-\(refreshCalls)", refreshToken: nil, expiresAt: clock.now.addingTimeInterval(3600))
    }
}

/// Collects events from the engine callback.
final class EventLog: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [SyncEvent] = []
    func add(_ e: SyncEvent) { lock.withLock { items.append(e) } }
    var all: [SyncEvent] { lock.withLock { items } }
    var done: [String] { all.compactMap { if case .trackDone(let d, let n) = $0 { "\(d)/\(n)" } else { nil } } }
    var failed: [(String, AppError)] {
        all.compactMap { if case .trackFailed(let d, let n, let e) = $0 { ("\(d)/\(n)", e) } else { nil } }
    }
    var progressCount: Int { all.filter { if case .progress = $0 { true } else { false } }.count }
}

/// One-shot signal usable from a URLProtocol thread.
final class Signal: @unchecked Sendable {
    private let lock = NSLock()
    private var fired = false
    private var waiter: CheckedContinuation<Void, Never>?
    func fire() {
        let w: CheckedContinuation<Void, Never>? = lock.withLock {
            fired = true
            defer { waiter = nil }
            return waiter
        }
        w?.resume()
    }
    func wait() async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let now: Bool = lock.withLock {
                if fired { return true }
                waiter = c
                return false
            }
            if now { c.resume() }
        }
    }
}

struct ChapterSpec {
    var dir: String
    var title: String = "Personaggio"
    /// nil = chapter without audioUrl.
    var file: String?
    var lastUpdate: String? = "2024-01-01"
}

/// Temp sandbox (NSTemporaryDirectory only, never /Volumes) with stubbed network and fake auth.
struct Harness {
    let root: URL
    let host: String
    let volume: Volume
    let cache: URL
    let statePath: URL
    let clock: EngineClock
    let auth: EngineFakeAuth
    let session: Session
    let engine: SyncEngine

    static func make(free: Int64? = 10_000_000_000) async throws -> Harness {
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("SyncEngineTests-\(UUID().uuidString)", isDirectory: true)
        let mount = root.appendingPathComponent("FABA-BOX", isDirectory: true)
        try FileManager.default.createDirectory(at: mount.appendingPathComponent("MKI01"), withIntermediateDirectories: true)
        let volume = Volume(mountPoint: mount, freeSpace: { _ in free }, ejectOperation: { _ in })
        let cache = root.appendingPathComponent("cache", isDirectory: true)
        let statePath = root.appendingPathComponent("support/state.json")
        let host = "t\(UUID().uuidString.lowercased().prefix(12)).invalid"

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [EngineStubProtocol.self]
        let urlSession = URLSession(configuration: configuration)
        let api = ServiceAPI(session: urlSession, baseURL: URL(string: "https://\(host)")!, timeout: 5)
        let downloader = Downloader(session: urlSession, stallTimeout: 30, maxAttempts: 2, backoff: { _ in 0 })

        let clock = EngineClock()
        let auth = EngineFakeAuth(clock: clock)
        let session = Session(auth: auth, store: MemoryTokenStore(), now: { clock.now })
        try await session.signIn(email: "a@b.it", password: "pw", remember: false)

        let engine = SyncEngine(session: session, api: api, downloader: downloader, cacheDirectory: cache, statePath: statePath)
        return Harness(root: root, host: host, volume: volume, cache: cache, statePath: statePath,
                       clock: clock, auth: auth, session: session, engine: engine)
    }

    func cleanup() {
        EngineStubProtocol.unregister(host: host)
        try? FileManager.default.removeItem(at: root)
    }

    func audioURL(_ file: String) -> String { "https://\(host)/audio/\(file)" }

    /// JSON for `/api/v1/user/audio`: one section per group of chapters.
    func audioJSON(_ sections: [[ChapterSpec]]) -> String {
        let secs = sections.map { chapters in
            let chs = chapters.map { c -> String in
                let url = c.file.map { "\"\(audioURL($0))\"" } ?? "null"
                let lu = c.lastUpdate.map { "\"\($0)\"" } ?? "null"
                return "{\"character\":\"\(c.title)\",\"characterDir\":\"\(c.dir)\",\"audioUrl\":\(url),\"lastUpdate\":\(lu)}"
            }
            return "{\"chapters\":[\(chs.joined(separator: ","))]}"
        }
        return "{\"data\":[\(secs.joined(separator: ","))]}"
    }

    /// Registers the API reply and audio files (`/audio/<file>`); `special` overrides single files.
    func serve(_ sections: [[ChapterSpec]], files: [String: Data], special: [String: EngineStubProtocol.Reply] = [:]) {
        let json = audioJSON(sections)
        EngineStubProtocol.register(host: host) { path in
            if path == "/api/v1/user/audio" { return .json(json) }
            let name = (path as NSString).lastPathComponent
            if let s = special[name] { return s }
            if let d = files[name] { return .bytes(d) }
            return .fail(.cannotFindHost)
        }
    }

    func fileOnVolume(_ dir: String, _ name: String) -> Data? {
        try? Data(contentsOf: volume.mkiRoot.appendingPathComponent(dir).appendingPathComponent(name))
    }

    func loadState() throws -> SyncState { try SyncState.load(from: statePath) }

    /// Every regular file under MKI01 whose name ends in ".part".
    func partFiles() -> [String] {
        guard let e = FileManager.default.enumerator(atPath: volume.mkiRoot.path) else { return [] }
        return e.compactMap { $0 as? String }.filter { $0.hasSuffix(".part") }
    }

    func cacheContents() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: cache.path)) ?? []
    }
}
