import XCTest
import BigInt
@testable import StoryDockCore

/// Golden vector produced by `node Scripts/srp-vector.js` with the reference
/// library amazon-cognito-identity-js 6.3.22. Dummy username and passwords only.
enum SRPVector {
    static let userPoolId = "eu-west-3_55n00IVB6"
    static let poolName = "55n00IVB6"
    static let username = "test.user@example.com"
    static let smallA = "1f2e3d4c5b6a79881f2e3d4c5b6a79881f2e3d4c5b6a79881f2e3d4c5b6a7988a0b1c2d3e4f5061728394a5b6c7d8e9fa0b1c2d3e4f5061728394a5b6c7d8e9f0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdeffedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"
    static let serverB = "13b4ca2510e8a9ba801e651c6c5c9fa1429b83e2d7c96088e850b17099ca0e65550f2a909b886af7847d9aeca61b30711bddec50b56f6a16da55b0fb67cd169d17736947a9ef0a07af68d37872380cad7b616fac565384768b09ed5c1cd0fe8c82b0dad9221884963d93fdaf7af5453f864c154889400faa02500f562774965850f28d753fd827e137ee8648f0eeb9267bdbe59664faff34a48f8ef3386d555364f5cb2f6e8853b22ae66f851929b8c46cb16babebc977b5e06bdf0f445c85a6bdd3eb9027d9ddc476140a7a60695e7a8185bff2fe3843707f4a8f4c3c1e627a4ccd0388961834565ba296fd636e2ad5b353fd838d096f2dcc740f54ae073ab85354022272529db83f7db06bb5f4b21d85d74d928faf967ea43d4fbcc071e35d83881a45fd6b001b745727d11b8a5f4db21eea83553e85ee599f4bba1d6b0e996fe90f391885ae65cca8021d578d0809f0f950db89261ab249864cc0c7d28f5811290c45f1ca6ff303ee1ab8c4b0d3051560d3eea0c4278c70f2ee09b397a248"
    static let salt = "a1b2c3d4e5f60718293a4b5c6d7e8f90"
    static let secretBlock = "ZHVtbXktc2VjcmV0LWJsb2NrLWZvci10ZXN0cy0wMTIzNDU2Nzg5"
    static let date = Date(timeIntervalSince1970: 1_772_694_489)
    static let timestamp = "Thu Mar 5 07:08:09 UTC 2026"
    static let largeA = "6e48a04ed21ec1713c801156eca6262208d5c8b9c7833b2989d55e3c7abc9b998d92cc672e872cf17d052e40ab64ae63185ce5ac749b1485ff59509411512d19ca785e318d082b49f1efd11732d5301cb5983ab786479ab313cfc7eaa1959fd6598dd8b7bbdaa031c8e14adf7c160a9200e7d4a9b8df511447d1499763244acc37ef920d4070d9597ddfea52cc609c2da4a4515118c769da763e001829fd2210a1e4e55d09d735633d7ad0366e11ec402c3cd1ae78324598c30302a5e46ad6d132fa4e807bc6869b1d9eb180cd9f5a744650b239085a46680de6f08d8f7d51365bf4373c2eb765c74428acbedce7321c4f2b214525a14c8dd64c931b8069316e2970b088df93b026bb7d7eb0e9f3bcf1e8fcc4dd7e32fb303fa49e082c06ecc601e68555947fce32cce7afb5254634267ae7d80af94bbf17772d5e258806bd7e34545ba610308e81cb01d7433bf2ebd86682a3cb66630c1887d5726e6ccb7bc0dc86fb10423227a7d58a28d622b29028127dc063bc3092c9ef8789115134e163"

    static let plainPassword = "DummyPassw0rd!"
    static let plainKey = "8d516f8bc2a7a4c204490beefc3ec1f4"
    static let plainSignature = "2Itpp5FKLl+xEgjiGSedyqPgsdrzavML60H1WEpYG7I="

    static let specialPassword = "P@ss wörd€ 1"
    static let specialKey = "b4b8c46aa7ece9cc1d8ac6db8953e834"
    static let specialSignature = "jHQ15j1ra3BC3YTvB3saFLFsEAbg0XAxv+Y24Hf2wiU="

    static var smallAValue: BigUInt { BigUInt(smallA, radix: 16)! }
}

final class SRPTests: XCTestCase {
    func testPoolNameIsPartAfterUnderscore() {
        XCTAssertEqual(SRP.poolName(fromUserPoolId: SRPVector.userPoolId), SRPVector.poolName)
    }

    func testLargeAMatchesNode() {
        let largeA = SRP.largeA(smallA: SRPVector.smallAValue)
        XCTAssertEqual(String(largeA, radix: 16), SRPVector.largeA)
    }

    func testPadHexMatchesJavaScriptRules() {
        XCTAssertEqual(SRP.padHex(BigUInt(0x0f)), "0f")
        XCTAssertEqual(SRP.padHex(BigUInt(0x7f)), "7f")
        XCTAssertEqual(SRP.padHex(BigUInt(0x80)), "0080")
        XCTAssertEqual(SRP.padHex(BigUInt(0xabc)), "0abc")
    }

    func testTimestampMatchesNodeFormat() {
        XCTAssertEqual(SRP.timestamp(SRPVector.date), SRPVector.timestamp)
        XCTAssertEqual(SRP.timestamp(Date(timeIntervalSince1970: 1_797_120_000)), "Sun Dec 13 00:00:00 UTC 2026")
        XCTAssertEqual(SRP.timestamp(Date(timeIntervalSince1970: 1_761_955_199)), "Fri Oct 31 23:59:59 UTC 2025")
    }

    func testPasswordAuthenticationKeyMatchesNode() throws {
        let key = try SRP.passwordAuthenticationKey(
            poolName: SRPVector.poolName,
            username: SRPVector.username,
            password: SRPVector.plainPassword,
            smallA: SRPVector.smallAValue,
            serverB: SRPVector.serverB,
            salt: SRPVector.salt
        )
        XCTAssertEqual(key.map { String(format: "%02x", $0) }.joined(), SRPVector.plainKey)
    }

    func testClaimSignatureMatchesNode() throws {
        let claim = try SRP.passwordClaim(
            userPoolId: SRPVector.userPoolId,
            username: SRPVector.username,
            password: SRPVector.plainPassword,
            serverB: SRPVector.serverB,
            salt: SRPVector.salt,
            secretBlock: SRPVector.secretBlock,
            date: SRPVector.date,
            smallA: SRPVector.smallAValue
        )
        XCTAssertEqual(claim.timestamp, SRPVector.timestamp)
        XCTAssertEqual(claim.signature, SRPVector.plainSignature)
    }

    func testClaimSignatureWithSpecialCharactersPasswordMatchesNode() throws {
        let claim = try SRP.passwordClaim(
            userPoolId: SRPVector.userPoolId,
            username: SRPVector.username,
            password: SRPVector.specialPassword,
            serverB: SRPVector.serverB,
            salt: SRPVector.salt,
            secretBlock: SRPVector.secretBlock,
            date: SRPVector.date,
            smallA: SRPVector.smallAValue
        )
        XCTAssertEqual(claim.signature, SRPVector.specialSignature)
        XCTAssertNotEqual(claim.signature, SRPVector.plainSignature)
    }

    func testRejectsServerBMultipleOfN() {
        XCTAssertThrowsError(try SRP.passwordClaim(
            userPoolId: SRPVector.userPoolId,
            username: SRPVector.username,
            password: SRPVector.plainPassword,
            serverB: "0",
            salt: SRPVector.salt,
            secretBlock: SRPVector.secretBlock,
            date: SRPVector.date,
            smallA: SRPVector.smallAValue
        ))
    }

    func testRandomSmallAIs1024BitsAndDiffers() {
        let first = SRP.generateSmallA()
        let second = SRP.generateSmallA()
        XCTAssertNotEqual(first, second)
        XCTAssertLessThanOrEqual(first.bitWidth, 1024)
        XCTAssertGreaterThan(first, BigUInt(0))
    }
}
