/// Where this Mac keeps its Device Credentials: one per service address, so a
/// credential is only ever sent to the address it was enrolled with.
public protocol CredentialStore: Sendable {
    /// Whether a credential is stored for the address. Never prompts.
    func hasCredential(for address: ServiceAddress) throws(CredentialStoreError) -> Bool

    /// Makes a new credential and stores it gated by Touch ID or the Mac's
    /// login password. Never prompts.
    /// It refuses when a gated item cannot be made: there is no ungated
    /// fallback.
    func create(for address: ServiceAddress) throws(CredentialStoreError) -> DeviceCredential

    /// Releases the stored credential after one prompt: Touch ID, or the
    /// login password where Touch ID cannot be used.
    func unlock(for address: ServiceAddress) async throws(CredentialStoreError) -> DeviceCredential

    /// Removes the credential stored for the address, if any.
    func remove(for address: ServiceAddress) throws(CredentialStoreError)
}
