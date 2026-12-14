import XCTest
@testable import StoryDockCore

/// URLProtocol stub: no request leaves the process.
final class ServiceStubProtocol: URLProtocol, @unchecked Sendable {
    struct Recorded: Sendable {
        let url: URL?
        let method: String?
        let headers: [String: String]
        let bodyData: Data
    }

    enum Reply: Sendable {
        case json(status: Int, body: String)
        case failure(URLError.Code)
        case never
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var reply: Reply = .never
    nonisolated(unsafe) private static var recorded: [Recorded] = []

    static func reset(_ newReply: Reply) {
        lock.withLock {
            reply = newReply
            recorded = []
        }
    }

    static var requests: [Recorded] { lock.withLock { recorded } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let entry = Recorded(
            url: request.url,
            method: request.httpMethod,
            headers: request.allHTTPHeaderFields ?? [:],
            bodyData: Self.readBody(request)
        )
        let reply: Reply = Self.lock.withLock {
            Self.recorded.append(entry)
            return Self.reply
        }
        switch reply {
        case .json(let status, let body):
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .never:
            break
        }
    }

    override func stopLoading() {}

    private static func readBody(_ request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}

final class ServiceAPITests: XCTestCase {
    private var session: URLSession!
    private let base = URL(string: "https://service.example.invalid")!

    override func setUp() {
        super.setUp()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ServiceStubProtocol.self]
        session = URLSession(configuration: configuration)
        ServiceStubProtocol.reset(.never)
    }

    override func tearDown() {
        session.invalidateAndCancel()
        session = nil
        ServiceStubProtocol.reset(.never)
        super.tearDown()
    }

    private func makeAPI(timeout: TimeInterval = 30) -> ServiceAPI {
        ServiceAPI(session: session, baseURL: base, timeout: timeout)
    }

    private static func audioBody(dirs: [String]) -> String {
        let chapters = dirs.map {
            #"{"character":"C","characterDir":"\#($0)","audioUrl":"https://example.invalid/a.mp3","lastUpdate":null}"#
        }.joined(separator: ",")
        return #"{"data":[{"chapters":[\#(chapters)]}]}"#
    }

    private func assertAudioThrows(_ expected: APIError, file: StaticString = #filePath, line: UInt = #line) async {
        do {
            _ = try await makeAPI(timeout: 0.5).audio(idToken: "tok")
            XCTFail("expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? APIError, expected, file: file, line: line)
        }
    }

    func testAudioSendsHeadersAndReturnsSections() async throws {
        ServiceStubProtocol.reset(.json(status: 200, body: Self.audioBody(dirs: ["K1", "K1"])))
        let sections = try await makeAPI().audio(idToken: "tok-123")
        XCTAssertEqual(sections.count, 1)
        XCTAssertEqual(sections[0].directory, "K1")
        let request = try XCTUnwrap(ServiceStubProtocol.requests.first)
        XCTAssertEqual(request.method, "GET")
        XCTAssertEqual(request.url?.absoluteString, "https://service.example.invalid/api/v1/user/audio")
        XCTAssertEqual(request.headers["Authorization"], "Bearer tok-123")
        XCTAssertEqual(request.headers["X-Faba-Auth"], "tok-123")
    }

    private static func audioBody(url: String?) -> String {
        let value = url.map { "\"\($0)\"" } ?? "null"
        return #"{"data":[{"chapters":[{"character":"C","characterDir":"K1","audioUrl":\#(value),"lastUpdate":null}]}]}"#
    }

    func testNonHTTPSAudioUrlIsRejected() async {
        for url in ["file:///etc/passwd", "http://example.invalid/a.mp3", "ftp://example.invalid/a.mp3"] {
            ServiceStubProtocol.reset(.json(status: 200, body: Self.audioBody(url: url)))
            await assertAudioThrows(.badResponse)
        }
    }

    func testHTTPSAndMissingAudioUrlAreAccepted() async throws {
        ServiceStubProtocol.reset(.json(status: 200, body: Self.audioBody(url: "https://example.invalid/a.mp3?X=1")))
        let sections = try await makeAPI().audio(idToken: "tok")
        XCTAssertEqual(sections.count, 1)
        ServiceStubProtocol.reset(.json(status: 200, body: Self.audioBody(url: nil)))
        let nilSections = try await makeAPI().audio(idToken: "tok")
        XCTAssertNil(nilSections[0].chapters[0].audioUrl)
    }

    func testUnsafeDirectoryInFirstChapter() async {
        ServiceStubProtocol.reset(.json(status: 200, body: Self.audioBody(dirs: ["../x"])))
        await assertAudioThrows(.unsafeDirectory("../x"))
    }

    func testUnsafeDirectoryInLaterChapter() async {
        ServiceStubProtocol.reset(.json(status: 200, body: Self.audioBody(dirs: ["K1", "a/b"])))
        await assertAudioThrows(.unsafeDirectory("a/b"))
    }

    func testHTTP500() async {
        ServiceStubProtocol.reset(.json(status: 500, body: "{}"))
        await assertAudioThrows(.http(500))
    }

    func testUnparsableBodyIsBadResponse() async {
        ServiceStubProtocol.reset(.json(status: 200, body: "not json"))
        await assertAudioThrows(.badResponse)
    }

    func testNoAnswerMapsToTimeout() async {
        ServiceStubProtocol.reset(.never)
        await assertAudioThrows(.timeout)
    }

    func testPairSendsMultipartWithSingleCodeField() async throws {
        ServiceStubProtocol.reset(.json(status: 200, body: #"{"result":1}"#))
        let ok = try await makeAPI().pair(code: "ABC123", idToken: "tok-123")
        XCTAssertTrue(ok)
        let request = try XCTUnwrap(ServiceStubProtocol.requests.first)
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://service.example.invalid/api/v1/miniature/pair")
        XCTAssertEqual(request.headers["Authorization"], "Bearer tok-123")
        XCTAssertEqual(request.headers["X-Faba-Auth"], "tok-123")
        let contentType = try XCTUnwrap(request.headers["Content-Type"])
        XCTAssertTrue(contentType.hasPrefix("multipart/form-data; boundary="))
        let boundary = String(contentType.dropFirst("multipart/form-data; boundary=".count))
        let body = String(decoding: request.bodyData, as: UTF8.self)
        XCTAssertEqual(body.components(separatedBy: "Content-Disposition: form-data").count - 1, 1)
        XCTAssertTrue(body.contains(#"Content-Disposition: form-data; name="code""#))
        XCTAssertTrue(body.contains("\r\n\r\nABC123\r\n"))
        XCTAssertTrue(body.hasSuffix("--\(boundary)--\r\n"))
    }

    func testPairResultZeroIsFalse() async throws {
        ServiceStubProtocol.reset(.json(status: 200, body: #"{"result":0}"#))
        let ok = try await makeAPI().pair(code: "BAD", idToken: "tok")
        XCTAssertFalse(ok)
    }

    func testPairHTTPError() async {
        ServiceStubProtocol.reset(.json(status: 401, body: "{}"))
        do {
            _ = try await makeAPI().pair(code: "X", idToken: "tok")
            XCTFail("expected error")
        } catch {
            XCTAssertEqual(error as? APIError, .http(401))
        }
    }

    private func pairResult(_ body: String) async throws -> Bool {
        ServiceStubProtocol.reset(.json(status: 200, body: body))
        return try await makeAPI().pair(code: "X", idToken: "tok")
    }

    func testPairResultSuccessForms() async throws {
        for body in [#"{"result":true}"#, #"{"result":"1"}"#, #"{"result":0.5}"#, #"{"result":2}"#] {
            let ok = try await pairResult(body)
            XCTAssertTrue(ok, body)
        }
    }

    func testPairResultInvalidForms() async throws {
        for body in [#"{"result":false}"#, #"{"result":"0"}"#, #"{"result":""}"#, #"{"result":0}"#, #"{"result":0.0}"#] {
            let ok = try await pairResult(body)
            XCTAssertFalse(ok, body)
        }
    }

    func testPairResultMissingNullOrNonObjectIsBadResponse() async {
        for body in ["{}", #"{"result":null}"#, "[1]", "nope"] {
            do {
                _ = try await pairResult(body)
                XCTFail("expected badResponse for \(body)")
            } catch {
                XCTAssertEqual(error as? APIError, .badResponse, body)
            }
        }
    }
}
