import Foundation
import Testing
@testable import SecretManagerCore

struct DeviceCredentialTests {
    @Test func generatesThirtyTwoFreshBytes() throws {
        let first = try #require(DeviceCredential.generate())
        let second = try #require(DeviceCredential.generate())
        #expect(first.bytes.count == 32)
        #expect(first != second)
    }

    @Test(arguments: [0, 31, 33])
    func refusesAnotherLength(count: Int) {
        #expect(DeviceCredential(bytes: Data(count: count)) == nil)
    }

    @Test func fingerprintIsTheSHA256OfTheBytes() throws {
        let credential = try #require(DeviceCredential(bytes: Data(count: 32)))
        #expect(credential.fingerprint.hex == "66687aadf862bd776c8fc18b8e9f8e20089714856ee233b3902a591d0d5f2925")
    }

    @Test func authorizesAsLowerCaseHex() throws {
        let credential = try #require(DeviceCredential(bytes: Data(repeating: 0xAB, count: 32)))
        #expect(credential.authorization == "Bearer " + String(repeating: "ab", count: 32))
    }

    @Test func neverDescribesItsBytes() throws {
        let credential = try #require(DeviceCredential(bytes: Data(repeating: 0xAB, count: 32)))
        var dumped = ""
        dump(credential, to: &dumped)
        for text in [String(describing: credential), String(reflecting: credential), dumped] {
            #expect(text.localizedCaseInsensitiveContains("abab") == false)
            #expect(text.contains("171") == false)
        }
    }
}
