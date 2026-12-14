import XCTest
@testable import StoryDockCore

/// URLProtocol stub for the downloader: no request leaves the process.
final class DownloadStubProtocol: URLProtocol, @unchecked Sendable {
    enum Step: Sendable {
        case ok(status: Int, contentLength: Int?, chunks: [Data])
        case stall(sendFirst: [Data])
        case failure(URLError.Code)
        case trickle(count: Int, interval: TimeInterval)
        case redirect(String)
    }

    private let stopLock = NSLock()
    private var stopped = false

    private static let lock = NSLock()
    nonisolated(unsafe) private static var steps: [Step] = []
    nonisolated(unsafe) private static var attempts = 0

    static func reset(_ newSteps: [Step]) {
        lock.withLock {
            steps = newSteps
            attempts = 0
        }
    }

    static var attemptCount: Int { lock.withLock { attempts } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let step: Step = Self.lock.withLock {
            let index = min(Self.attempts, Self.steps.count - 1)
            Self.attempts += 1
            return Self.steps[index]
        }
        switch step {
        case .ok(let status, let contentLength, let chunks):
            var headers: [String: String] = [:]
            if let contentLength { headers["Content-Length"] = String(contentLength) }
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            for chunk in chunks { client?.urlProtocol(self, didLoad: chunk) }
            client?.urlProtocolDidFinishLoading(self)
        case .stall(let first):
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [:])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            for chunk in first { client?.urlProtocol(self, didLoad: chunk) }
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .redirect(let target):
            let response = HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": target])!
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: URL(string: target)!), redirectResponse: response)
            // A refused redirect makes URLSession deliver the 3xx answer itself; the stub mimics that body-less answer.
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        case .trickle(let count, let interval):
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Length": String(count), "Content-Type": "application/octet-stream"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            DispatchQueue.global().async { [self] in
                for _ in 0..<count {
                    Thread.sleep(forTimeInterval: interval)
                    if isStopped { return }
                    client?.urlProtocol(self, didLoad: Data([1]))
                }
                if !isStopped { client?.urlProtocolDidFinishLoading(self) }
            }
        }
    }

    private var isStopped: Bool { stopLock.withLock { stopped } }

    override func stopLoading() { stopLock.withLock { stopped = true } }
}

final class DownloaderTests: XCTestCase {
    private var session: URLSession!
    private var dir: URL!
    private let source = URL(string: "https://audio.example.invalid/a.mp3")!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DownloadStubProtocol.self]
        session = URLSession(configuration: configuration)
        dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("storydock-dl-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        DownloadStubProtocol.reset([.failure(.notConnectedToInternet)])
    }

    override func tearDownWithError() throws {
        session.invalidateAndCancel()
        session = nil
        try? FileManager.default.removeItem(at: dir)
        try super.tearDownWithError()
    }

    private var destination: URL { dir.appendingPathComponent("CP01.MKI") }

    private func makeDownloader(stall: TimeInterval = 0.2, attempts: Int = 3) -> Downloader {
        Downloader(session: session, stallTimeout: stall, maxAttempts: attempts, backoff: { _ in 0 })
    }

    private func assertNothingLeft(file: StaticString = #filePath, line: UInt = #line) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? ["?"]
        XCTAssertEqual(names, [], file: file, line: line)
    }

    private func assertDownloadThrows(_ expected: DownloadError, _ downloader: Downloader, file: StaticString = #filePath, line: UInt = #line) async {
        do {
            _ = try await downloader.download(from: source, to: destination, progress: { _, _ in })
            XCTFail("expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? DownloadError, expected, file: file, line: line)
        }
    }

    func testDownloadsAndReturnsByteCount() async throws {
        let body = Data(repeating: 7, count: 1000)
        DownloadStubProtocol.reset([.ok(status: 200, contentLength: 1000, chunks: [body.prefix(400), body.suffix(600)])])
        let n = try await makeDownloader().download(from: source, to: destination, progress: { _, _ in })
        XCTAssertEqual(n, 1000)
        XCTAssertEqual(try Data(contentsOf: destination), body)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["CP01.MKI"])
        XCTAssertEqual(DownloadStubProtocol.attemptCount, 1)
    }

    func testIsHTTPS() {
        XCTAssertTrue(Downloader.isHTTPS(URL(string: "https://a.example.invalid/x")))
        XCTAssertTrue(Downloader.isHTTPS(URL(string: "HTTPS://a.example.invalid/x")))
        XCTAssertFalse(Downloader.isHTTPS(URL(string: "http://a.example.invalid/x")))
        XCTAssertFalse(Downloader.isHTTPS(URL(string: "file:///tmp/x")))
        XCTAssertFalse(Downloader.isHTTPS(nil))
    }

    func testNonHTTPSRequestIsRejectedBeforeAnyRequest() async {
        DownloadStubProtocol.reset([.ok(status: 200, contentLength: 1, chunks: [Data(count: 1)])])
        for bad in ["http://audio.example.invalid/a.mp3", "file:///etc/passwd"] {
            do {
                _ = try await makeDownloader().download(from: URL(string: bad)!, to: destination, progress: { _, _ in })
                XCTFail("expected insecureURL")
            } catch {
                XCTAssertEqual(error as? DownloadError, .insecureURL)
            }
        }
        XCTAssertEqual(DownloadStubProtocol.attemptCount, 0)
        assertNothingLeft()
    }

    func testRedirectToHTTPIsCancelled() async {
        DownloadStubProtocol.reset([.redirect("http://evil.example.invalid/a.mp3")])
        await assertDownloadThrows(.http(302), makeDownloader(attempts: 3))
        XCTAssertEqual(DownloadStubProtocol.attemptCount, 1)
        assertNothingLeft()
    }

    func testProgressReportsReceivedAndTotal() async throws {
        DownloadStubProtocol.reset([.ok(status: 200, contentLength: 10, chunks: [Data(count: 4), Data(count: 6)])])
        let box = ProgressBox()
        _ = try await makeDownloader().download(from: source, to: destination, progress: { box.add($0, $1) })
        let events = box.events
        XCTAssertFalse(events.isEmpty)
        XCTAssertEqual(events.last?.0, 10)
        XCTAssertEqual(events.last?.1, 10)
    }

    func testContentLengthMismatchThrowsAndLeavesNothing() async {
        DownloadStubProtocol.reset([.ok(status: 200, contentLength: 100, chunks: [Data(count: 60)])])
        await assertDownloadThrows(.sizeMismatch(expected: 100, got: 60), makeDownloader(attempts: 2))
        XCTAssertEqual(DownloadStubProtocol.attemptCount, 2)
        assertNothingLeft()
    }

    func testStalledStreamThrowsStalledAfterMaxAttempts() async {
        DownloadStubProtocol.reset([.stall(sendFirst: [Data(count: 5)])])
        await assertDownloadThrows(.stalled, makeDownloader(stall: 0.2, attempts: 3))
        XCTAssertEqual(DownloadStubProtocol.attemptCount, 3)
        assertNothingLeft()
    }

    func testConnectedButNoBytesIsStalled() async {
        DownloadStubProtocol.reset([.stall(sendFirst: [])])
        await assertDownloadThrows(.stalled, makeDownloader(stall: 0.2, attempts: 2))
        XCTAssertEqual(DownloadStubProtocol.attemptCount, 2)
        assertNothingLeft()
    }

    func testFirstAttemptFailsSecondSucceeds() async throws {
        DownloadStubProtocol.reset([
            .failure(.networkConnectionLost),
            .ok(status: 200, contentLength: 3, chunks: [Data([1, 2, 3])])
        ])
        let n = try await makeDownloader().download(from: source, to: destination, progress: { _, _ in })
        XCTAssertEqual(n, 3)
        XCTAssertEqual(DownloadStubProtocol.attemptCount, 2)
        XCTAssertEqual(try Data(contentsOf: destination), Data([1, 2, 3]))
    }

    func testServerErrorIsRetried() async throws {
        DownloadStubProtocol.reset([
            .ok(status: 503, contentLength: nil, chunks: [Data(count: 2)]),
            .ok(status: 200, contentLength: nil, chunks: [Data([9])])
        ])
        let n = try await makeDownloader().download(from: source, to: destination, progress: { _, _ in })
        XCTAssertEqual(n, 1)
        XCTAssertEqual(DownloadStubProtocol.attemptCount, 2)
    }

    func testNotFoundIsNotRetried() async {
        DownloadStubProtocol.reset([.ok(status: 404, contentLength: nil, chunks: [])])
        await assertDownloadThrows(.http(404), makeDownloader(attempts: 5))
        XCTAssertEqual(DownloadStubProtocol.attemptCount, 1)
        assertNothingLeft()
    }

    func testEmptyBodyThrowsEmpty() async {
        DownloadStubProtocol.reset([.ok(status: 200, contentLength: 0, chunks: [])])
        await assertDownloadThrows(.empty, makeDownloader(attempts: 2))
        XCTAssertEqual(DownloadStubProtocol.attemptCount, 2)
        assertNothingLeft()
    }

    func testNoContentLengthWithBytesIsAccepted() async throws {
        DownloadStubProtocol.reset([.ok(status: 200, contentLength: nil, chunks: [Data(count: 42)])])
        let n = try await makeDownloader().download(from: source, to: destination, progress: { _, _ in })
        XCTAssertEqual(n, 42)
    }

    func testSlowButAliveConnectionIsNotStalled() async throws {
        // 6 bytes, one every 0.1 s: total 0.6 s > stallTimeout 0.3 s, but bytes keep arriving.
        DownloadStubProtocol.reset([.trickle(count: 6, interval: 0.1)])
        let box = ProgressBox()
        let n = try await makeDownloader(stall: 0.3, attempts: 1).download(from: source, to: destination, progress: { box.add($0, $1) })
        XCTAssertEqual(n, 6)
        XCTAssertEqual(DownloadStubProtocol.attemptCount, 1)
        XCTAssertGreaterThan(box.events.count, 1)
    }

    func testCancellationThrowsCancelledAndLeavesNothing() async {
        DownloadStubProtocol.reset([.stall(sendFirst: [Data(count: 5)])])
        let downloader = makeDownloader(stall: 30, attempts: 5)
        let to = destination
        let from = source
        let task = Task {
            try await downloader.download(from: from, to: to, progress: { _, _ in })
        }
        while DownloadStubProtocol.attemptCount == 0 { await Task.yield() }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("expected cancelled")
        } catch {
            XCTAssertEqual(error as? DownloadError, .cancelled)
        }
        XCTAssertEqual(DownloadStubProtocol.attemptCount, 1)
        assertNothingLeft()
    }
}

final class ProgressBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [(Int64, Int64?)] = []
    func add(_ received: Int64, _ total: Int64?) { lock.withLock { storage.append((received, total)) } }
    var events: [(Int64, Int64?)] { lock.withLock { storage } }
}
