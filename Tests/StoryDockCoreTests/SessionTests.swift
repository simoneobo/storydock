import Testing
import Foundation
import Security
@testable import StoryDockCore

fileprivate final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    init(_ date: Date) { current = date }
    var now: Date { lock.withLock { current } }
    func advance(_ seconds: TimeInterval) { lock.withLock { current = current.addingTimeInterval(seconds) } }
}

fileprivate actor FakeAuth: CognitoAuthenticating {
    var signInCalls = 0
    var refreshCalls = 0
    var refreshError: AuthError?
    var refreshDelayNanos: UInt64 = 0
    var signInDelayNanos: UInt64 = 0
    var lifetime: TimeInterval = 3600
    let clock: TestClock

    init(clock: TestClock) { self.clock = clock }

    func setRefreshError(_ e: AuthError?) { refreshError = e }
    func setRefreshDelay(_ n: UInt64) { refreshDelayNanos = n }
    func setSignInDelay(_ n: UInt64) { signInDelayNanos = n }

    func signIn(email: String, password: String) async throws -> AuthTokens {
        signInCalls += 1
        if signInDelayNanos > 0 { try? await Task.sleep(nanoseconds: signInDelayNanos) }
        return AuthTokens(idToken: "id-signin", refreshToken: "refresh-1", expiresAt: clock.now.addingTimeInterval(lifetime))
    }

    func refresh(refreshToken: String) async throws -> AuthTokens {
        refreshCalls += 1
        let n = refreshCalls
        if refreshDelayNanos > 0 { try? await Task.sleep(nanoseconds: refreshDelayNanos) }
        if let refreshError { throw refreshError }
        return AuthTokens(idToken: "id-refresh-\(n)", refreshToken: nil, expiresAt: clock.now.addingTimeInterval(lifetime))
    }
}

@Suite struct SessionTests {
    fileprivate let clock = TestClock(Date(timeIntervalSince1970: 1_000_000))

    @Test func signInWithoutRememberSavesNothing() async throws {
        let auth = FakeAuth(clock: clock)
        let store = MemoryTokenStore()
        let session = Session(auth: auth, store: store, now: { clock.now })
        try await session.signIn(email: "a@b.it", password: "pw", remember: false)
        #expect(store.loadRefreshToken() == nil)
        #expect(try await session.validIdToken() == "id-signin")
    }

    @Test func signInWithRememberSavesRefreshToken() async throws {
        let auth = FakeAuth(clock: clock)
        let store = MemoryTokenStore()
        let session = Session(auth: auth, store: store, now: { clock.now })
        try await session.signIn(email: "a@b.it", password: "pw", remember: true)
        #expect(store.loadRefreshToken() == "refresh-1")
    }

    @Test func validIdTokenDoesNotRefreshWhenFarFromExpiry() async throws {
        let auth = FakeAuth(clock: clock)
        let session = Session(auth: auth, store: MemoryTokenStore(), now: { clock.now })
        try await session.signIn(email: "a@b.it", password: "pw", remember: false)
        clock.advance(3600 - 121)
        #expect(try await session.validIdToken() == "id-signin")
        #expect(await auth.refreshCalls == 0)
    }

    @Test func validIdTokenRefreshesWithin120Seconds() async throws {
        let auth = FakeAuth(clock: clock)
        let session = Session(auth: auth, store: MemoryTokenStore(), now: { clock.now })
        try await session.signIn(email: "a@b.it", password: "pw", remember: false)
        clock.advance(3600 - 119)
        #expect(try await session.validIdToken() == "id-refresh-1")
        // Refresh token kept: a second renewal still works.
        clock.advance(3600)
        #expect(try await session.validIdToken() == "id-refresh-2")
    }

    @Test func badCredentialsOnRefreshThrowsAndClearsStore() async throws {
        let auth = FakeAuth(clock: clock)
        let store = MemoryTokenStore()
        let session = Session(auth: auth, store: store, now: { clock.now })
        try await session.signIn(email: "a@b.it", password: "pw", remember: true)
        await auth.setRefreshError(.badCredentials)
        clock.advance(3600)
        await #expect(throws: AuthError.badCredentials) { try await session.validIdToken() }
        #expect(store.loadRefreshToken() == nil)
    }

    @Test func networkErrorOnRefreshKeepsStore() async throws {
        let auth = FakeAuth(clock: clock)
        let store = MemoryTokenStore()
        let session = Session(auth: auth, store: store, now: { clock.now })
        try await session.signIn(email: "a@b.it", password: "pw", remember: true)
        await auth.setRefreshError(.network)
        clock.advance(3600)
        await #expect(throws: AuthError.network) { try await session.validIdToken() }
        #expect(store.loadRefreshToken() == "refresh-1")
    }

    @Test func validIdTokenWithoutSessionThrows() async {
        let session = Session(auth: FakeAuth(clock: clock), store: MemoryTokenStore(), now: { clock.now })
        await #expect(throws: AuthError.badCredentials) { try await session.validIdToken() }
    }

    @Test func resumeWithoutTokenIsFalse() async {
        let session = Session(auth: FakeAuth(clock: clock), store: MemoryTokenStore(), now: { clock.now })
        #expect(await session.resumeFromStore() == false)
    }

    @Test func resumeWithValidTokenIsTrue() async throws {
        let auth = FakeAuth(clock: clock)
        let store = MemoryTokenStore()
        store.save(refreshToken: "stored")
        let session = Session(auth: auth, store: store, now: { clock.now })
        #expect(await session.resumeFromStore() == true)
        #expect(try await session.validIdToken() == "id-refresh-1")
        #expect(await auth.refreshCalls == 1)
    }

    @Test func resumeWithRejectedTokenIsFalseAndClears() async {
        let auth = FakeAuth(clock: clock)
        await auth.setRefreshError(.badCredentials)
        let store = MemoryTokenStore()
        store.save(refreshToken: "stored")
        let session = Session(auth: auth, store: store, now: { clock.now })
        #expect(await session.resumeFromStore() == false)
        #expect(store.loadRefreshToken() == nil)
    }

    @Test func signOutClearsStoreAndSession() async throws {
        let store = MemoryTokenStore()
        let session = Session(auth: FakeAuth(clock: clock), store: store, now: { clock.now })
        try await session.signIn(email: "a@b.it", password: "pw", remember: true)
        await session.signOut()
        #expect(store.loadRefreshToken() == nil)
        await #expect(throws: AuthError.badCredentials) { try await session.validIdToken() }
    }

    @Test func signedOutIsDistinctFromNeverSignedInAndFromRejectedToken() async throws {
        let auth = FakeAuth(clock: clock)
        let session = Session(auth: auth, store: MemoryTokenStore(), now: { clock.now })
        #expect(await session.isSignedOut == false)            // never signed in
        try await session.signIn(email: "a@b.it", password: "pw", remember: false)
        await auth.setRefreshError(.badCredentials)
        clock.advance(3600)
        await #expect(throws: AuthError.badCredentials) { try await session.validIdToken() }
        #expect(await session.isSignedOut == false)            // server rejected the token: not a sign-out
        await session.signOut()
        #expect(await session.isSignedOut == true)
        await #expect(throws: AuthError.badCredentials) { try await session.validIdToken() }
        try await session.signIn(email: "a@b.it", password: "pw", remember: false)
        #expect(await session.isSignedOut == false)
    }

    @Test func concurrentCallersShareOneRefresh() async throws {
        let auth = FakeAuth(clock: clock)
        await auth.setRefreshDelay(200_000_000)
        let session = Session(auth: auth, store: MemoryTokenStore(), now: { clock.now })
        try await session.signIn(email: "a@b.it", password: "pw", remember: false)
        clock.advance(3600)
        let tokens = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<8 { group.addTask { try await session.validIdToken() } }
            var out: [String] = []
            for try await t in group { out.append(t) }
            return out
        }
        #expect(await auth.refreshCalls == 1)
        #expect(Set(tokens) == ["id-refresh-1"])
    }

    @Test func signOutDuringRefreshKeepsSessionClosed() async throws {
        let auth = FakeAuth(clock: clock)
        let store = MemoryTokenStore()
        let session = Session(auth: auth, store: store, now: { clock.now })
        try await session.signIn(email: "a@b.it", password: "pw", remember: true)
        await auth.setRefreshDelay(300_000_000)
        clock.advance(3600)
        let pending = Task { try await session.validIdToken() }
        try await Task.sleep(nanoseconds: 80_000_000)
        await session.signOut()
        _ = await pending.result
        #expect(store.loadRefreshToken() == nil)
        await auth.setRefreshDelay(0)
        await #expect(throws: AuthError.badCredentials) { try await session.validIdToken() }
        #expect(store.loadRefreshToken() == nil)
    }

    @Test(arguments: [false, true])
    func staleRefreshDoesNotTouchNewUser(oldRefreshFails: Bool) async throws {
        let auth = FakeAuth(clock: clock)
        let store = MemoryTokenStore()
        let session = Session(auth: auth, store: store, now: { clock.now })
        try await session.signIn(email: "a@b.it", password: "pw", remember: true)
        await auth.setRefreshDelay(300_000_000)
        if oldRefreshFails { await auth.setRefreshError(.badCredentials) }
        clock.advance(3600)
        let pending = Task { try await session.validIdToken() }
        try await Task.sleep(nanoseconds: 80_000_000)
        await session.signOut()
        try await session.signIn(email: "c@d.it", password: "pw", remember: true)
        _ = await pending.result
        #expect(store.loadRefreshToken() == "refresh-1")
        #expect(try await session.validIdToken() == "id-signin")
        #expect(await auth.refreshCalls == 1)
    }

    @Test func signOutDuringSignInAppliesNothing() async throws {
        let auth = FakeAuth(clock: clock)
        await auth.setSignInDelay(300_000_000)
        let store = MemoryTokenStore()
        let session = Session(auth: auth, store: store, now: { clock.now })
        let pending = Task { try await session.signIn(email: "a@b.it", password: "pw", remember: true) }
        try await Task.sleep(nanoseconds: 80_000_000)
        await session.signOut()
        _ = await pending.result
        #expect(store.loadRefreshToken() == nil)
        await #expect(throws: AuthError.badCredentials) { try await session.validIdToken() }
    }

    @Test func signOutDuringResumeAppliesNothing() async throws {
        let auth = FakeAuth(clock: clock)
        await auth.setRefreshDelay(300_000_000)
        let store = MemoryTokenStore()
        store.save(refreshToken: "stored")
        let session = Session(auth: auth, store: store, now: { clock.now })
        let pending = Task { await session.resumeFromStore() }
        try await Task.sleep(nanoseconds: 80_000_000)
        await session.signOut()
        #expect(await pending.value == false)
        #expect(store.loadRefreshToken() == nil)
        await auth.setRefreshDelay(0)
        await #expect(throws: AuthError.badCredentials) { try await session.validIdToken() }
    }

    @Test func authTokensDescriptionIsRedacted() {
        let t = AuthTokens(idToken: "SECRETID", refreshToken: "SECRETREFRESH", expiresAt: Date())
        #expect(!"\(t)".contains("SECRET"))
        #expect(!String(reflecting: t).contains("SECRET"))
    }
}

@Suite struct KeychainTokenStoreTests {
    @Test func roundTrip() {
        let service = "io.github.simoneobo.storydock.test.\(UUID().uuidString)"
        let store = KeychainTokenStore(service: service)
        defer { store.clear() }
        #expect(store.loadRefreshToken() == nil)
        store.save(refreshToken: "tok-1")
        #expect(store.loadRefreshToken() == "tok-1")
        store.save(refreshToken: "tok-2")
        #expect(store.loadRefreshToken() == "tok-2")
        store.clear()
        #expect(store.loadRefreshToken() == nil)
    }
}
