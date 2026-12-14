import Foundation

/// Holds the current Cognito session. Renews the idToken with the refresh token
/// when fewer than 120 s remain; concurrent callers share a single refresh request.
public actor Session {
    private static let renewalMargin: TimeInterval = 120

    private let auth: CognitoAuthenticating
    private let store: TokenStore
    private let now: @Sendable () -> Date

    private var idToken: String?
    private var expiresAt: Date = .distantPast
    private var refreshToken: String?
    private var inFlight: Task<AuthTokens, Error>?
    /// Bumped by signIn and signOut: results of operations started under an older value are discarded.
    private var generation = 0
    /// True only after an explicit `signOut()`, until the next successful sign-in or resume.
    /// Distinguishes a user sign-out from a refresh token rejected by the server (both make
    /// `validIdToken()` throw `AuthError.badCredentials`).
    public private(set) var isSignedOut = false

    public init(auth: CognitoAuthenticating, store: TokenStore, now: @escaping @Sendable () -> Date = Date.init) {
        self.auth = auth
        self.store = store
        self.now = now
    }

    public func signIn(email: String, password: String, remember: Bool) async throws {
        generation += 1
        let started = generation
        inFlight?.cancel()
        inFlight = nil
        let tokens = try await auth.signIn(email: email, password: password)
        guard generation == started else { throw CancellationError() }
        apply(tokens)
        isSignedOut = false
        if remember, let refresh = tokens.refreshToken {
            store.save(refreshToken: refresh)
        }
    }

    public func validIdToken() async throws -> String {
        if let idToken, expiresAt.timeIntervalSince(now()) >= Self.renewalMargin {
            return idToken
        }
        guard refreshToken != nil else { throw AuthError.badCredentials }
        let tokens = try await refreshShared()
        return tokens.idToken
    }

    public func resumeFromStore() async -> Bool {
        guard let stored = store.loadRefreshToken() else { return false }
        refreshToken = stored
        do {
            _ = try await refreshShared()
            isSignedOut = false
            return true
        } catch {
            return false
        }
    }

    public func signOut() {
        generation += 1
        isSignedOut = true
        inFlight?.cancel()
        inFlight = nil
        idToken = nil
        expiresAt = .distantPast
        refreshToken = nil
        store.clear()
    }

    // MARK: Private

    private func refreshShared() async throws -> AuthTokens {
        if let inFlight { return try await inFlight.value }
        guard let current = refreshToken else { throw AuthError.badCredentials }
        let auth = self.auth
        let started = generation
        let task = Task { try await auth.refresh(refreshToken: current) }
        inFlight = task
        do {
            let tokens = try await task.value
            guard generation == started else { throw CancellationError() }
            inFlight = nil
            apply(tokens)
            if store.loadRefreshToken() != nil, let rotated = tokens.refreshToken {
                store.save(refreshToken: rotated)
            }
            return tokens
        } catch {
            // Stale result (signOut/signIn happened meanwhile): do not touch state or store.
            guard generation == started else { throw CancellationError() }
            inFlight = nil
            if let authError = error as? AuthError, authError == .badCredentials {
                idToken = nil
                refreshToken = nil
                store.clear()
            }
            throw error
        }
    }

    private func apply(_ tokens: AuthTokens) {
        idToken = tokens.idToken
        expiresAt = tokens.expiresAt
        if let refresh = tokens.refreshToken { refreshToken = refresh }
    }
}
