import XCTest
import BigInt
@testable import StoryDockCore

/// URLProtocol stub: no request leaves the process.
final class CognitoStubProtocol: URLProtocol, @unchecked Sendable {
    struct Recorded: Sendable {
        let url: URL?
        let method: String?
        let headers: [String: String]
        let bodyData: Data
        var target: String? { headers["X-Amz-Target"] }
        var body: [String: Any] {
            (try? JSONSerialization.jsonObject(with: bodyData)) as? [String: Any] ?? [:]
        }
    }

    enum Reply: Sendable {
        case json(status: Int, body: String)
        case failure(URLError.Code)
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var replies: [Reply] = []
    nonisolated(unsafe) private static var recorded: [Recorded] = []

    static func reset(_ newReplies: [Reply]) {
        lock.withLock {
            replies = newReplies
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
        let reply: Reply? = Self.lock.withLock {
            Self.recorded.append(entry)
            return Self.replies.isEmpty ? nil : Self.replies.removeFirst()
        }
        switch reply {
        case .json(let status, let body)?:
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/x-amz-json-1.1"]
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let code)?:
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case nil:
            client?.urlProtocol(self, didFailWithError: URLError(.resourceUnavailable))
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

final class CognitoClientTests: XCTestCase {
    private var session: URLSession!

    override func setUp() {
        super.setUp()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CognitoStubProtocol.self]
        session = URLSession(configuration: configuration)
        CognitoStubProtocol.reset([])
    }

    override func tearDown() {
        session.invalidateAndCancel()
        session = nil
        CognitoStubProtocol.reset([])
        super.tearDown()
    }

    // MARK: Helpers

    private static func base64URL(_ text: String) -> String {
        Data(text.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Unsigned fake JWT with the given `exp` claim.
    private static func fakeJWT(exp: Int) -> String {
        let header = base64URL(#"{"alg":"none","typ":"JWT"}"#)
        let payload = base64URL(#"{"sub":"dummy","email":"test.user@example.com","exp":\#(exp)}"#)
        return "\(header).\(payload).c2ln"
    }

    private static let challengeBody = """
    {"ChallengeName":"PASSWORD_VERIFIER","ChallengeParameters":{\
    "SALT":"\(SRPVector.salt)","SECRET_BLOCK":"\(SRPVector.secretBlock)",\
    "SRP_B":"\(SRPVector.serverB)","USERNAME":"\(SRPVector.username)",\
    "USER_ID_FOR_SRP":"\(SRPVector.username)"},"Session":"dummy-srp-session"}
    """

    private static func authResultBody(idToken: String, refreshToken: String?) -> String {
        let refresh = refreshToken.map { #","RefreshToken":"\#($0)""# } ?? ""
        return """
        {"AuthenticationResult":{"AccessToken":"access","ExpiresIn":3600,\
        "IdToken":"\(idToken)","TokenType":"Bearer"\(refresh)},"ChallengeParameters":{}}
        """
    }

    private static func challengeOnlyBody(_ name: String) -> String {
        #"{"ChallengeName":"\#(name)","ChallengeParameters":{},"Session":"dummy-session"}"#
    }

    private func makeClient() -> CognitoClient {
        CognitoClient(
            session: session,
            now: { SRPVector.date },
            smallA: { SRPVector.smallAValue }
        )
    }

    // MARK: Sign in

    func testSignInRunsSRPFlowAndReturnsTokens() async throws {
        let idToken = Self.fakeJWT(exp: 1_800_000_000)
        CognitoStubProtocol.reset([
            .json(status: 200, body: Self.challengeBody),
            .json(status: 200, body: Self.authResultBody(idToken: idToken, refreshToken: "refresh-1"))
        ])

        let tokens = try await makeClient().signIn(email: SRPVector.username, password: SRPVector.plainPassword)

        XCTAssertEqual(tokens, AuthTokens(
            idToken: idToken,
            refreshToken: "refresh-1",
            expiresAt: Date(timeIntervalSince1970: 1_800_000_000)
        ))

        let requests = CognitoStubProtocol.requests
        XCTAssertEqual(requests.count, 2)
        for request in requests {
            XCTAssertEqual(request.url?.absoluteString, "https://cognito-idp.eu-west-3.amazonaws.com/")
            XCTAssertEqual(request.method, "POST")
            XCTAssertEqual(request.headers["Content-Type"], "application/x-amz-json-1.1")
        }

        let initiate = requests[0]
        XCTAssertEqual(initiate.target, "AWSCognitoIdentityProviderService.InitiateAuth")
        XCTAssertEqual(initiate.body["AuthFlow"] as? String, "USER_SRP_AUTH")
        XCTAssertEqual(initiate.body["ClientId"] as? String, "578g34gv9hski7agkj66ecrcup")
        let authParameters = try XCTUnwrap(initiate.body["AuthParameters"] as? [String: String])
        XCTAssertEqual(authParameters["USERNAME"], SRPVector.username)
        XCTAssertEqual(authParameters["SRP_A"], SRPVector.largeA)

        let respond = requests[1]
        XCTAssertEqual(respond.target, "AWSCognitoIdentityProviderService.RespondToAuthChallenge")
        XCTAssertEqual(respond.body["ChallengeName"] as? String, "PASSWORD_VERIFIER")
        XCTAssertEqual(respond.body["ClientId"] as? String, "578g34gv9hski7agkj66ecrcup")
        XCTAssertEqual(respond.body["Session"] as? String, "dummy-srp-session")
        let responses = try XCTUnwrap(respond.body["ChallengeResponses"] as? [String: String])
        XCTAssertEqual(responses["USERNAME"], SRPVector.username)
        XCTAssertEqual(responses["PASSWORD_CLAIM_SECRET_BLOCK"], SRPVector.secretBlock)
        XCTAssertEqual(responses["TIMESTAMP"], SRPVector.timestamp)
        XCTAssertEqual(responses["PASSWORD_CLAIM_SIGNATURE"], SRPVector.plainSignature)
    }

    func testSignInNotAuthorizedMapsToBadCredentials() async {
        CognitoStubProtocol.reset([
            .json(status: 200, body: Self.challengeBody),
            .json(status: 400, body: #"{"__type":"NotAuthorizedException","message":"Incorrect username or password."}"#)
        ])
        await assertSignInThrows(.badCredentials)
    }

    func testSignInNotAuthorizedOnInitiateMapsToBadCredentials() async {
        CognitoStubProtocol.reset([
            .json(status: 400, body: #"{"__type":"com.amazonaws.cognito#NotAuthorizedException","message":"x"}"#)
        ])
        await assertSignInThrows(.badCredentials)
    }

    func testSignInUnsupportedChallengesAfterPasswordVerifier() async {
        for name in ["SMS_MFA", "SOFTWARE_TOKEN_MFA", "NEW_PASSWORD_REQUIRED"] {
            CognitoStubProtocol.reset([
                .json(status: 200, body: Self.challengeBody),
                .json(status: 200, body: Self.challengeOnlyBody(name))
            ])
            await assertSignInThrows(.challengeNotSupported(name))
        }
    }

    func testSignInUnexpectedFirstChallengeIsNotSupported() async {
        CognitoStubProtocol.reset([.json(status: 200, body: Self.challengeOnlyBody("CUSTOM_CHALLENGE"))])
        await assertSignInThrows(.challengeNotSupported("CUSTOM_CHALLENGE"))
    }

    func testSignInTransportFailureMapsToNetwork() async {
        CognitoStubProtocol.reset([.failure(.notConnectedToInternet)])
        await assertSignInThrows(.network)
    }

    func testSignInOtherServiceErrorMapsToUnexpected() async {
        CognitoStubProtocol.reset([
            .json(status: 400, body: #"{"__type":"TooManyRequestsException","message":"slow down"}"#)
        ])
        await assertSignInThrows(.unexpected("TooManyRequestsException"))
    }

    // MARK: Refresh

    func testRefreshUsesRefreshTokenAuthAndKeepsOldRefreshToken() async throws {
        let idToken = Self.fakeJWT(exp: 1_900_000_000)
        CognitoStubProtocol.reset([
            .json(status: 200, body: Self.authResultBody(idToken: idToken, refreshToken: nil))
        ])

        let tokens = try await makeClient().refresh(refreshToken: "old-refresh")

        XCTAssertEqual(tokens, AuthTokens(
            idToken: idToken,
            refreshToken: "old-refresh",
            expiresAt: Date(timeIntervalSince1970: 1_900_000_000)
        ))
        let request = try XCTUnwrap(CognitoStubProtocol.requests.first)
        XCTAssertEqual(CognitoStubProtocol.requests.count, 1)
        XCTAssertEqual(request.target, "AWSCognitoIdentityProviderService.InitiateAuth")
        XCTAssertEqual(request.headers["Content-Type"], "application/x-amz-json-1.1")
        XCTAssertEqual(request.body["AuthFlow"] as? String, "REFRESH_TOKEN_AUTH")
        XCTAssertEqual(request.body["ClientId"] as? String, "578g34gv9hski7agkj66ecrcup")
        let authParameters = try XCTUnwrap(request.body["AuthParameters"] as? [String: String])
        XCTAssertEqual(authParameters, ["REFRESH_TOKEN": "old-refresh"])
    }

    func testRefreshUsesNewRefreshTokenWhenReturned() async throws {
        let idToken = Self.fakeJWT(exp: 1_900_000_000)
        CognitoStubProtocol.reset([
            .json(status: 200, body: Self.authResultBody(idToken: idToken, refreshToken: "new-refresh"))
        ])
        let tokens = try await makeClient().refresh(refreshToken: "old-refresh")
        XCTAssertEqual(tokens.refreshToken, "new-refresh")
    }

    func testRefreshRejectedMapsToBadCredentials() async {
        CognitoStubProtocol.reset([
            .json(status: 400, body: #"{"__type":"NotAuthorizedException","message":"Refresh Token has expired"}"#)
        ])
        do {
            _ = try await makeClient().refresh(refreshToken: "old-refresh")
            XCTFail("expected error")
        } catch {
            XCTAssertEqual(error as? AuthError, .badCredentials)
        }
    }

    func testIdTokenWithoutExpIsUnexpected() async {
        let header = Self.base64URL(#"{"alg":"none"}"#)
        let payload = Self.base64URL(#"{"sub":"dummy"}"#)
        CognitoStubProtocol.reset([
            .json(status: 200, body: Self.authResultBody(idToken: "\(header).\(payload).c2ln", refreshToken: nil))
        ])
        do {
            _ = try await makeClient().refresh(refreshToken: "old-refresh")
            XCTFail("expected error")
        } catch {
            guard case .unexpected? = error as? AuthError else {
                return XCTFail("unexpected error \(error)")
            }
        }
    }

    private func assertSignInThrows(_ expected: AuthError, file: StaticString = #filePath, line: UInt = #line) async {
        do {
            _ = try await makeClient().signIn(email: SRPVector.username, password: SRPVector.plainPassword)
            XCTFail("expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? AuthError, expected, file: file, line: line)
        }
    }
}
