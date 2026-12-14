import Foundation
import Security

public protocol TokenStore: Sendable {
    func loadRefreshToken() -> String?
    func save(refreshToken: String)
    func clear()
}

/// Stores only the refresh token as a generic password in the regular (login) keychain.
public struct KeychainTokenStore: TokenStore {
    private let service: String
    private let account = "refresh-token"

    /// Keychain service of the app's refresh token.
    public static let defaultService = "io.github.simoneobo.storydock.refresh"

    public init(service: String = KeychainTokenStore.defaultService) {
        self.service = service
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    public func loadRefreshToken() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func save(refreshToken: String) {
        let data = Data(refreshToken.utf8)
        let update = SecItemUpdate(baseQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecItemNotFound {
            var add = baseQuery
            add[kSecValueData as String] = data
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    public func clear() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}

public final class MemoryTokenStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var token: String?

    public init() {}

    public func loadRefreshToken() -> String? { lock.withLock { token } }
    public func save(refreshToken: String) { lock.withLock { token = refreshToken } }
    public func clear() { lock.withLock { token = nil } }
}
