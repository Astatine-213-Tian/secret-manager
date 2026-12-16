import Testing
@testable import SecretManagerCore

/// internal/client's TestAnAddressIsHTTPSOrThisMachine holds the same cases:
/// the two clients must not differ in where they send a credential.
struct ServiceAddressTests {
    @Test(arguments: [
        ("https://secrets.example.com", "https://secrets.example.com"),
        ("HTTPS://Secrets.Example.com:9443/", "https://secrets.example.com:9443"),
        (" https://100.64.0.1:9443 ", "https://100.64.0.1:9443"),
        ("https://secrets.example.com:443", "https://secrets.example.com"),
        ("https://[2001:DB8::1]:9443", "https://[2001:db8::1]:9443"),
        ("http://127.0.0.1:800", "http://127.0.0.1:800"),
        ("http://127.0.0.1:80/", "http://127.0.0.1"),
        ("http://localhost:800", "http://localhost:800"),
        ("http://[::1]:800", "http://[::1]:800"),
    ])
    func readsAnAddress(typed: String, shown: String) throws {
        let address = try #require(ServiceAddress(typed))
        #expect(address.text == shown)
        #expect(ServiceAddress(shown) == address)
        #expect(address.url(["health"])?.absoluteString == shown + "/health")
        #expect(ServiceAddress.problem(with: typed) == nil)
    }

    @Test(arguments: [
        "",
        "secrets.example.com",
        "secrets.example.com:800",
        "ftp://secrets.example.com",
        "https://",
        "https://user@secrets.example.com",
        "http://127.0.0.1@secrets.example.com",
        "https://secrets.example.com/path",
        "https://secrets.example.com?a=b",
        "https://secrets.example.com?",
        "https://secrets.example.com#",
        "https://evil.example%2f.secrets.example.com",
        "http://[::1%25lo0]:800",
        "https://[fe80::1%25en0]",
        "https://secrets.example.com:port",
    ])
    func refusesWhatIsNotAnAddress(typed: String) {
        #expect(ServiceAddress(typed) == nil)
    }

    @Test(arguments: [
        "http://secrets.example.com",
        "http://100.64.0.1:800",
        "http://192.168.1.2:800",
        "http://localhost.example.com",
        "http://127.0.0.1.example.com",
        "http://127.1:800",
        "http://2130706433:800",
        "http://0x7f000001:800",
        "http://127.0.0.01:800",
        "http://127.0.0.2:800",
        "http://localhost.:800",
        "http://[::ffff:127.0.0.1]:800",
    ])
    func refusesPlainHTTPToAnotherMachineAndSaysWhy(typed: String) {
        #expect(ServiceAddress(typed) == nil)
        #expect(ServiceAddress.problem(with: typed)?.contains("https://") == true)
    }

    @Test func escapesAPathComponent() throws {
        let url = try #require(ServiceAddress("https://secrets.example:9443")?.url(["admin", "projects", "a/b c"]))
        #expect(url.absoluteString == "https://secrets.example:9443/admin/projects/a%2Fb%20c")
    }
}
