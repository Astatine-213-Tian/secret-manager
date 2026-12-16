import Testing
@testable import SecretManagerCore

struct FingerprintTests {
    static let hex = "66687aadf862bd776c8fc18b8e9f8e20089714856ee233b3902a591d0d5f2925"

    @Test(arguments: [
        hex,
        hex.uppercased(),
        "6668 7aad f862 bd77 6c8f c18b 8e9f 8e20 0897 1485 6ee2 33b3 902a 591d 0d5f 2925",
        "66:68:7a:ad:f8:62:bd:77:6c:8f:c1:8b:8e:9f:8e:20:08:97:14:85:6e:e2:33:b3:90:2a:59:1d:0d:5f:29:25",
        "  66687aad-f862bd77-6c8fc18b-8e9f8e20-08971485-6ee233b3-902a591d-0d5f2925\n",
    ])
    func readsAFingerprintHoweverItWasCopied(text: String) throws {
        let fingerprint = try #require(Fingerprint(text))
        #expect(fingerprint.hex == Self.hex)
    }

    @Test(arguments: ["", "6668", String(hex.dropLast()), hex + "0", String(hex.dropLast()) + "g"])
    func refusesWhatIsNotAFingerprint(text: String) {
        #expect(Fingerprint(text) == nil)
    }
}
