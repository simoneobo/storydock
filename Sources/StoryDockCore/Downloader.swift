import Foundation

public enum DownloadError: Error, Equatable {
    case stalled
    case sizeMismatch(expected: Int64, got: Int64)
    case empty
    case http(Int)
    case cancelled
    /// Request address is not https.
    case insecureURL
}

/// Tracks the time of the last byte (or response) seen by one attempt.
private final class ActivityClock: @unchecked Sendable {
    private let lock = NSLock()
    private var last = Date()
    func touch() { lock.withLock { last = Date() } }
    var idle: TimeInterval { lock.withLock { Date().timeIntervalSince(last) } }
}

/// Receives every chunk as it arrives: refreshes the clock, writes to the temp file, reports progress.
private final class ChunkSink: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let temp: URL
    private let clock: ActivityClock
    private let progress: @Sendable (Int64, Int64?) -> Void
    private var handle: FileHandle?
    private var continuation: CheckedContinuation<Void, Error>?
    private var failure: Error?
    private(set) var received: Int64 = 0
    private(set) var expected: Int64?

    init(temp: URL, clock: ActivityClock, progress: @escaping @Sendable (Int64, Int64?) -> Void) {
        self.temp = temp
        self.clock = clock
        self.progress = progress
    }

    func start(_ continuation: CheckedContinuation<Void, Error>) {
        lock.withLock { self.continuation = continuation }
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        clock.touch()
        if let http = response as? HTTPURLResponse {
            guard (200..<300).contains(http.statusCode) else {
                lock.withLock { failure = DownloadError.http(http.statusCode) }
                completionHandler(.cancel)
                return
            }
            if http.expectedContentLength >= 0 { lock.withLock { expected = http.expectedContentLength } }
        }
        do {
            guard FileManager.default.createFile(atPath: temp.path, contents: nil) else {
                throw CocoaError(.fileWriteUnknown)
            }
            let h = try FileHandle(forWritingTo: temp)
            lock.withLock { handle = h }
            completionHandler(.allow)
        } catch {
            lock.withLock { failure = error }
            completionHandler(.cancel)
        }
    }

    /// Redirects to anything but https are cancelled (completing with nil); the response is then
    /// delivered as-is and fails the attempt.
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(Downloader.isHTTPS(request.url) ? request : nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        clock.touch()
        let (h, total, hasFailure): (FileHandle?, Int64?, Bool) = lock.withLock { (handle, expected, failure != nil) }
        guard let h, !hasFailure else { return }
        do {
            try h.write(contentsOf: data)
            let now: Int64 = lock.withLock { received += Int64(data.count); return received }
            progress(now, total)
        } catch {
            lock.withLock { failure = error }
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let (h, cont, fail): (FileHandle?, CheckedContinuation<Void, Error>?, Error?) = lock.withLock {
            let r = (handle, continuation, failure ?? error)
            handle = nil
            continuation = nil
            return r
        }
        try? h?.close()
        if let fail { cont?.resume(throwing: fail) } else { cont?.resume() }
    }
}

public struct Downloader: Sendable {
    private let session: URLSession
    private let stallTimeout: TimeInterval
    private let maxAttempts: Int
    private let backoff: @Sendable (Int) -> TimeInterval

    public init(
        session: URLSession = URLSession(configuration: .storyDock()),
        stallTimeout: TimeInterval = 60,
        maxAttempts: Int = 5,
        backoff: @escaping @Sendable (Int) -> TimeInterval = { Double($0) * 2 }
    ) {
        self.session = session
        self.stallTimeout = stallTimeout
        self.maxAttempts = max(1, maxAttempts)
        self.backoff = backoff
    }

    public func download(
        from: URL,
        to: URL,
        progress: @escaping @Sendable (Int64, Int64?) -> Void
    ) async throws -> Int64 {
        guard Self.isHTTPS(from) else { throw DownloadError.insecureURL }
        var lastError: Error = DownloadError.stalled
        for attempt in 1...maxAttempts {
            if Task.isCancelled { throw DownloadError.cancelled }
            let temp = to.deletingLastPathComponent()
                .appendingPathComponent("\(to.lastPathComponent).\(UUID().uuidString).part")
            defer { try? FileManager.default.removeItem(at: temp) }
            do {
                return try await runAttempt(from: from, temp: temp, to: to, progress: progress)
            } catch {
                if Task.isCancelled || error is CancellationError { throw DownloadError.cancelled }
                if let urlError = error as? URLError, urlError.code == .cancelled { throw DownloadError.cancelled }
                guard Self.isRetryable(error) else { throw error }
                lastError = error
            }
            if attempt < maxAttempts {
                let wait = backoff(attempt)
                if wait > 0 {
                    do { try await Task.sleep(for: .seconds(wait)) } catch { throw DownloadError.cancelled }
                }
            }
        }
        throw lastError
    }

    static func isHTTPS(_ url: URL?) -> Bool { url?.scheme?.lowercased() == "https" }

    private static func isRetryable(_ error: Error) -> Bool {
        if error is URLError { return true }
        guard let e = error as? DownloadError else { return false }
        switch e {
        case .stalled, .sizeMismatch, .empty: return true
        case .http(let code): return code >= 500
        case .cancelled, .insecureURL: return false
        }
    }

    private func runAttempt(
        from: URL,
        temp: URL,
        to: URL,
        progress: @escaping @Sendable (Int64, Int64?) -> Void
    ) async throws -> Int64 {
        let clock = ActivityClock()
        let configuration = session.configuration
        let stall = stallTimeout
        let poll = max(0.01, min(stall / 4, 1))
        return try await withThrowingTaskGroup(of: Int64.self) { group in
            group.addTask {
                try await Self.transfer(configuration: configuration, from: from, temp: temp, to: to, clock: clock, progress: progress)
            }
            group.addTask {
                while true {
                    try await Task.sleep(for: .seconds(poll))
                    if clock.idle > stall { throw DownloadError.stalled }
                }
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw DownloadError.stalled }
            return first
        }
    }

    private static func transfer(
        configuration: URLSessionConfiguration,
        from: URL,
        temp: URL,
        to: URL,
        clock: ActivityClock,
        progress: @escaping @Sendable (Int64, Int64?) -> Void
    ) async throws -> Int64 {
        let sink = ChunkSink(temp: temp, clock: clock, progress: progress)
        let attemptSession = URLSession(configuration: configuration, delegate: sink, delegateQueue: nil)
        defer { attemptSession.invalidateAndCancel() }
        let task = attemptSession.dataTask(with: URLRequest(url: from))
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                sink.start(cont)
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
        let received = sink.received
        if received == 0 { throw DownloadError.empty }
        if let expected = sink.expected, expected != received {
            throw DownloadError.sizeMismatch(expected: expected, got: received)
        }
        if FileManager.default.fileExists(atPath: to.path) {
            _ = try FileManager.default.replaceItemAt(to, withItemAt: temp)
        } else {
            try FileManager.default.moveItem(at: temp, to: to)
        }
        return received
    }
}
