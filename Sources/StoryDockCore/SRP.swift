import Foundation
import CryptoKit
import BigInt

/// Cognito SRP-6a (USER_SRP_AUTH / PASSWORD_VERIFIER), ported from
/// amazon-cognito-identity-js `AuthenticationHelper.js` and `CognitoUser.js`.
/// Verified byte-for-byte against `Scripts/srp-vector.js`.
///
/// This file is derived from `amazon-cognito-identity-js`
/// (Copyright Amazon.com, Inc. or its affiliates), licensed under the
/// Apache License, Version 2.0. It was translated to Swift and modified.
/// The license text is in `LICENSES/Apache-2.0.txt` and the attribution
/// is in `THIRD_PARTY_NOTICES.md`.
enum SRP {
    struct PasswordClaim: Sendable, Equatable {
        let signature: String
        let timestamp: String
    }

    enum Failure: Error, Equatable {
        case invalidHex(String)
        case invalidServerB
        case invalidU
        case invalidSecretBlock
    }

    /// 3072-bit group from RFC 5054.
    static let N = BigUInt(
        "FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD1" +
        "29024E088A67CC74020BBEA63B139B22514A08798E3404DD" +
        "EF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245" +
        "E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7ED" +
        "EE386BFB5A899FA5AE9F24117C4B1FE649286651ECE45B3D" +
        "C2007CB8A163BF0598DA48361C55D39A69163FA8FD24CF5F" +
        "83655D23DCA3AD961C62F356208552BB9ED529077096966D" +
        "670C354E4ABC9804F1746C08CA18217C32905E462E36CE3B" +
        "E39E772C180E86039B2783A2EC07A28FB5C55DF06F4C52C9" +
        "DE2BCBF6955817183995497CEA956AE515D2261898FA0510" +
        "15728E5A8AAAC42DAD33170D04507A33A85521ABDF1CBA64" +
        "ECFB850458DBEF0A8AEA71575D060C7DB3970F85A6E1E4C7" +
        "ABF5AE8CDB0933D71E8C94E04A25619DCEE3D2261AD2EE6B" +
        "F12FFA06D98A0864D87602733EC86A64521F2B18177B200C" +
        "BBE117577A615D6C770988C0BAD946E208E24FA074E5AB31" +
        "43DB5BFCE0FD108E4B82D120A93AD2CAFFFFFFFFFFFFFFFF",
        radix: 16
    )!
    static let g = BigUInt(2)
    /// k = H(pad(N) | pad(g))
    static let k = BigUInt(hexHash(padHex(N) + padHex(g)), radix: 16)!

    private static let infoBits = Data("Caldera Derived Key".utf8)

    // MARK: Helpers

    /// User pool name: the part of the user pool id after the underscore.
    static func poolName(fromUserPoolId userPoolId: String) -> String {
        guard let index = userPoolId.firstIndex(of: "_") else { return userPoolId }
        return String(userPoolId[userPoolId.index(after: index)...])
    }

    /// Even-length lowercase hex, with "00" prepended when the most significant bit is set
    /// (same rules as `padHex` in the JS library for non-negative values).
    static func padHex(_ value: BigUInt) -> String {
        var hex = String(value, radix: 16)
        if hex.count % 2 != 0 { hex = "0" + hex }
        if let first = hex.first, "89abcdef".contains(first) { hex = "00" + hex }
        return hex
    }

    static func bytes(fromHex hex: String) -> Data {
        var data = Data(capacity: hex.count / 2)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            data.append(UInt8(hex[index..<next], radix: 16)!)
            index = next
        }
        return data
    }

    private static func hexString(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func hash(_ data: Data) -> String {
        hexString(SHA256.hash(data: data))
    }

    /// SHA-256 of the bytes encoded by `hex` (which must have even length).
    static func hexHash(_ hex: String) -> String {
        hash(bytes(fromHex: hex))
    }

    private static func parseHex(_ hex: String) throws -> BigUInt {
        guard !hex.isEmpty, let value = BigUInt(hex, radix: 16) else { throw Failure.invalidHex(hex) }
        return value
    }

    // MARK: Algorithm

    /// 128 random bytes, as in the JS library.
    static func generateSmallA() -> BigUInt {
        var generator = SystemRandomNumberGenerator()
        while true {
            let bytes = (0..<128).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
            let value = BigUInt(Data(bytes))
            if value != 0 { return value }
        }
    }

    /// A = g^a mod N
    static func largeA(smallA: BigUInt) -> BigUInt {
        g.power(smallA, modulus: N)
    }

    /// HKDF-derived 16-byte key, as `getPasswordAuthenticationKey` in the JS library.
    static func passwordAuthenticationKey(
        poolName: String,
        username: String,
        password: String,
        smallA: BigUInt,
        serverB serverBHex: String,
        salt saltHex: String
    ) throws -> Data {
        let serverB = try parseHex(serverBHex)
        let salt = try parseHex(saltHex)
        guard serverB % N != 0 else { throw Failure.invalidServerB }

        let largeA = largeA(smallA: smallA)
        let u = BigUInt(hexHash(padHex(largeA) + padHex(serverB)), radix: 16)!
        guard u != 0 else { throw Failure.invalidU }

        let usernamePasswordHash = hash(Data("\(poolName)\(username):\(password)".utf8))
        let x = BigUInt(hexHash(padHex(salt) + usernamePasswordHash), radix: 16)!

        // S = (B - k * g^x) ^ (a + u * x) mod N. The base can be negative in the JS
        // library; reducing it mod N first gives the same result.
        let kgx = (k * g.power(x, modulus: N)) % N
        let base = (serverB % N + N - kgx) % N
        let s = base.power(smallA + u * x, modulus: N)

        return hkdf(ikm: bytes(fromHex: padHex(s)), salt: bytes(fromHex: padHex(u)))
    }

    /// Single-block HKDF-SHA256 truncated to 16 bytes, info "Caldera Derived Key".
    private static func hkdf(ikm: Data, salt: Data) -> Data {
        let prk = HMAC<SHA256>.authenticationCode(for: ikm, using: SymmetricKey(data: salt))
        var info = infoBits
        info.append(0x01)
        let okm = HMAC<SHA256>.authenticationCode(for: info, using: SymmetricKey(data: Data(prk)))
        return Data(okm).prefix(16)
    }

    /// "EEE MMM d HH:mm:ss UTC yyyy" in UTC, en_US_POSIX (e.g. "Thu Mar 5 07:08:09 UTC 2026").
    static func timestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "EEE MMM d HH:mm:ss 'UTC' yyyy"
        return formatter.string(from: date)
    }

    /// PASSWORD_CLAIM_SIGNATURE and TIMESTAMP for the PASSWORD_VERIFIER challenge.
    /// `smallA` must be the same value used to compute the SRP_A sent in InitiateAuth.
    static func passwordClaim(
        userPoolId: String,
        username: String,
        password: String,
        serverB: String,
        salt: String,
        secretBlock: String,
        date: Date,
        smallA: BigUInt
    ) throws -> PasswordClaim {
        let poolName = poolName(fromUserPoolId: userPoolId)
        let key = try passwordAuthenticationKey(
            poolName: poolName,
            username: username,
            password: password,
            smallA: smallA,
            serverB: serverB,
            salt: salt
        )
        guard let secretBlockData = Data(base64Encoded: secretBlock) else { throw Failure.invalidSecretBlock }
        let timestamp = timestamp(date)

        var message = Data(poolName.utf8)
        message.append(Data(username.utf8))
        message.append(secretBlockData)
        message.append(Data(timestamp.utf8))

        let mac = HMAC<SHA256>.authenticationCode(for: message, using: SymmetricKey(data: key))
        return PasswordClaim(signature: Data(mac).base64EncodedString(), timestamp: timestamp)
    }
}
