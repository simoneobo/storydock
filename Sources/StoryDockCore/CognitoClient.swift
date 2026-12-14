import Foundation
import BigInt

public struct AuthTokens: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    public let idToken: String
    public let refreshToken: String?
    public let expiresAt: Date

    public var description: String { "AuthTokens(<redacted>, expiresAt: \(expiresAt))" }
    public var debugDescription: String { description }

    public init(idToken: String, refreshToken: String?, expiresAt: Date) {
        self.idToken = idToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
    }
}

public enum AuthError: Error, Equatable {
    case badCredentials
    case challengeNotSupported(String)
    case network
    case unexpected(String)
}

public protocol CognitoAuthenticating: Sendable {
    func signIn(email: String, password: String) async throws -> AuthTokens
    func refresh(refreshToken: String) async throws -> AuthTokens
}

/// Cognito user pool client: USER_SRP_AUTH sign-in and REFRESH_TOKEN_AUTH refresh.
/// The password is used only in memory to compute the SRP claim; it is never sent or logged.
public struct CognitoClient: CognitoAuthenticating {
    static let region = "eu-west-3"
    static let userPoolId = "eu-west-3_55n00IVB6"
    static let clientId = "578g34gv9hski7agkj66ecrcup"
    static let endpoint = URL(string: "https://cognito-idp.eu-west-3.amazonaws.com/")!

    private let session: URLSession
    private let now: @Sendable () -> Date
    private let makeSmallA: @Sendable () -> BigUInt

    public init(session: URLSession = URLSession(configuration: .storyDock(timeout: 30))) {
        self.init(session: session, now: { Date() }, smallA: { SRP.generateSmallA() })
    }

    /// Test seam: fixed clock and fixed SRP private value.
    init(session: URLSession, now: @escaping @Sendable () -> Date, smallA: @escaping @Sendable () -> BigUInt) {
        self.session = session
        self.now = now
        self.makeSmallA = smallA
    }

    // MARK: Public API

    public func signIn(email: String, password: String) async throws -> AuthTokens {
        let smallA = makeSmallA()
        let largeA = SRP.largeA(smallA: smallA)

        let initiate = try await call("InitiateAuth", body: [
            "AuthFlow": "USER_SRP_AUTH",
            "ClientId": Self.clientId,
            "AuthParameters": [
                "USERNAME": email,
                "SRP_A": String(largeA, radix: 16)
            ]
        ])
        guard initiate.ChallengeName == "PASSWORD_VERIFIER" else {
            throw AuthError.challengeNotSupported(initiate.ChallengeName ?? "none")
        }
        let parameters = initiate.ChallengeParameters ?? [:]
        guard let serverB = parameters["SRP_B"],
              let salt = parameters["SALT"],
              let secretBlock = parameters["SECRET_BLOCK"] else {
            throw AuthError.unexpected("PASSWORD_VERIFIER senza parametri SRP")
        }
        let userId = parameters["USER_ID_FOR_SRP"] ?? parameters["USERNAME"] ?? email

        let claim: SRP.PasswordClaim
        do {
            claim = try SRP.passwordClaim(
                userPoolId: Self.userPoolId,
                username: userId,
                password: password,
                serverB: serverB,
                salt: salt,
                secretBlock: secretBlock,
                date: now(),
                smallA: smallA
            )
        } catch {
            throw AuthError.unexpected("SRP: \(error)")
        }

        var respondBody: [String: Any] = [
            "ChallengeName": "PASSWORD_VERIFIER",
            "ClientId": Self.clientId,
            "ChallengeResponses": [
                "USERNAME": userId,
                "PASSWORD_CLAIM_SECRET_BLOCK": secretBlock,
                "TIMESTAMP": claim.timestamp,
                "PASSWORD_CLAIM_SIGNATURE": claim.signature
            ]
        ]
        // Same as the reference (CognitoUser.js): echo the Session when Cognito returns one.
        if let session = initiate.Session { respondBody["Session"] = session }
        let respond = try await call("RespondToAuthChallenge", body: respondBody)
        return try tokens(from: respond, previousRefreshToken: nil)
    }

    public func refresh(refreshToken: String) async throws -> AuthTokens {
        let response = try await call("InitiateAuth", body: [
            "AuthFlow": "REFRESH_TOKEN_AUTH",
            "ClientId": Self.clientId,
            "AuthParameters": ["REFRESH_TOKEN": refreshToken]
        ])
        return try tokens(from: response, previousRefreshToken: refreshToken)
    }

    // MARK: Transport

    private struct AuthResponse: Decodable {
        struct Result: Decodable {
            let IdToken: String?
            let RefreshToken: String?
        }
        let ChallengeName: String?
        let ChallengeParameters: [String: String]?
        let Session: String?
        let AuthenticationResult: Result?
    }

    private struct ServiceError: Decodable {
        let __type: String?
    }

    private func call(_ operation: String, body: [String: Any]) async throws -> AuthResponse {
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/x-amz-json-1.1", forHTTPHeaderField: "Content-Type")
        request.setValue("AWSCognitoIdentityProviderService.\(operation)", forHTTPHeaderField: "X-Amz-Target")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is URLError {
            throw AuthError.network
        }
        guard let http = response as? HTTPURLResponse else {
            throw AuthError.unexpected("risposta non HTTP")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw Self.mapServiceError(status: http.statusCode, data: data, headers: http)
        }
        do {
            return try JSONDecoder().decode(AuthResponse.self, from: data)
        } catch {
            throw AuthError.unexpected("risposta \(operation) non valida")
        }
    }

    private static func mapServiceError(status: Int, data: Data, headers: HTTPURLResponse) -> AuthError {
        let raw = (try? JSONDecoder().decode(ServiceError.self, from: data))?.__type
            ?? headers.value(forHTTPHeaderField: "x-amzn-ErrorType")
            ?? "HTTP \(status)"
        // "com.amazonaws...#NotAuthorizedException" or "NotAuthorizedException:..."
        var type = raw.split(separator: "#").last.map(String.init) ?? raw
        type = type.split(separator: ":").first.map(String.init) ?? type
        switch type {
        case "NotAuthorizedException", "UserNotFoundException":
            return .badCredentials
        default:
            return .unexpected(type)
        }
    }

    private func tokens(from response: AuthResponse, previousRefreshToken: String?) throws -> AuthTokens {
        guard let result = response.AuthenticationResult else {
            throw AuthError.challengeNotSupported(response.ChallengeName ?? "none")
        }
        guard let idToken = result.IdToken else {
            throw AuthError.unexpected("IdToken mancante")
        }
        return AuthTokens(
            idToken: idToken,
            refreshToken: result.RefreshToken ?? previousRefreshToken,
            expiresAt: try Self.expiry(ofJWT: idToken)
        )
    }

    /// Reads the `exp` claim (seconds since 1970) from the JWT payload, without verifying it.
    static func expiry(ofJWT jwt: String) throws -> Date {
        let parts = jwt.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2 else { throw AuthError.unexpected("idToken non è un JWT") }
        var base64 = parts[1]
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let payload = Data(base64Encoded: base64),
              let object = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
              let exp = (object["exp"] as? NSNumber)?.doubleValue else {
            throw AuthError.unexpected("claim exp mancante nell'idToken")
        }
        return Date(timeIntervalSince1970: exp)
    }
}
