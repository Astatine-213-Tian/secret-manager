import SecretManagerCore

/// Holds the one made-up credential `scripts/fixture` enrolled with its
/// throwaway service: no Keychain item and no prompt.
struct FixtureCredentialStore: CredentialStore {
    let credential: DeviceCredential

    // Loopback only, whatever address the window is given: the fixture
    // never offers its credential to a real service.
    func hasCredential(for address: ServiceAddress) -> Bool { address.host == "127.0.0.1" }
    func create(for address: ServiceAddress) throws(CredentialStoreError) -> DeviceCredential { try held(for: address) }
    func unlock(for address: ServiceAddress) async throws(CredentialStoreError) -> DeviceCredential { try held(for: address) }
    func remove(for _: ServiceAddress) {}

    private func held(for address: ServiceAddress) throws(CredentialStoreError) -> DeviceCredential {
        guard hasCredential(for: address) else { throw .unavailable("The fixture talks to 127.0.0.1 only.") }
        return credential
    }
}
