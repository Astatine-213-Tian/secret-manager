import Foundation
import LocalAuthentication
import Security

/// Device Credentials in the data protection keychain, each in an item that
/// releases its value only after Touch ID, or after the Mac's login password
/// where Touch ID cannot be used (lid closed, no enrolled finger).
///
/// Only the data protection keychain can gate an item this way, and it
/// admits only an app whose signature carries a keychain access group that a
/// provisioning profile authorises. An ad-hoc or unsigned build is refused
/// here with `errSecMissingEntitlement`.
public struct KeychainCredentialStore: CredentialStore {
    public static let deviceCredentials = KeychainCredentialStore(service: "com.astatine.secret-manager.device-credential")

    private let service: String

    public init(service: String) {
        self.service = service
    }

    public func hasCredential(for address: ServiceAddress) throws(CredentialStoreError) -> Bool {
        switch copy(address, returning: kSecReturnAttributes, context: Self.silentContext()).status {
        case errSecSuccess, errSecInteractionNotAllowed, errSecAuthFailed: true
        case errSecItemNotFound: false
        case let status: throw Self.unavailable(status)
        }
    }

    public func create(for address: ServiceAddress) throws(CredentialStoreError) -> DeviceCredential {
        if let problem = Self.promptProblem() { throw .unavailable(problem) }
        guard let credential = DeviceCredential.generate() else {
            throw .unavailable("The system could not produce random bytes for a credential.")
        }
        try store(credential, for: address)

        // The gate is proven, not assumed: an item that hands its value to a
        // caller who cannot show a prompt is removed again.
        guard try isGated(for: address) else {
            try remove(for: address)
            throw .unavailable("The Keychain stored the credential without a gate, so it was removed.")
        }
        return credential
    }

    /// Why macOS cannot ask for Touch ID or the login password at this
    /// moment, or nil when it can.
    static func promptProblem() -> String? {
        var error: NSError?
        guard LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // The debug text says what the localized one hides.
            let detail = error?.userInfo[NSDebugDescriptionErrorKey] as? String ?? error?.localizedDescription
            let reason = detail?.trimmingSuffix(".") ?? "no reason given"
            return "This Mac cannot ask for Touch ID or its login password right now (\(reason)). The account needs a login password."
        }
        return nil
    }

    func store(_ credential: DeviceCredential, for address: ServiceAddress) throws(CredentialStoreError) {
        var accessError: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .userPresence, &accessError
        ) else {
            let reason = accessError?.takeRetainedValue().localizedDescription ?? "no reason given"
            throw .unavailable("The Keychain could not describe the gate: \(reason).")
        }
        var attributes = item(address)
        attributes[kSecAttrLabel] = "Secret Manager Device Credential"
        attributes[kSecAttrAccessControl] = access
        attributes[kSecValueData] = credential.bytes
        attributes[kSecUseAuthenticationContext] = Self.silentContext()
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else { throw Self.unavailable(status) }
    }

    /// Whether the stored item withholds its value from a caller that cannot
    /// show a prompt.
    func isGated(for address: ServiceAddress) throws(CredentialStoreError) -> Bool {
        switch copy(address, returning: kSecReturnData, context: Self.silentContext()).status {
        case errSecInteractionNotAllowed, errSecAuthFailed: true
        case errSecSuccess: false
        case let status: throw Self.unavailable(status)
        }
    }

    /// Off the caller's actor: the query blocks until the prompt is answered.
    @concurrent
    public func unlock(for address: ServiceAddress) async throws(CredentialStoreError) -> DeviceCredential {
        let context = LAContext()
        context.localizedReason = "unlock your Secrets"
        let (status, result) = copy(address, returning: kSecReturnData, context: context)
        switch status {
        case errSecSuccess:
            guard let bytes = result as? Data, let credential = DeviceCredential(bytes: bytes) else {
                throw .unavailable("The stored Device Credential is not \(DeviceCredential.byteCount) bytes.")
            }
            return credential
        case errSecItemNotFound: throw .missing
        case errSecUserCanceled: throw .cancelled
        default: throw .unavailable(Self.promptProblem() ?? Self.describe(status))
        }
    }

    public func remove(for address: ServiceAddress) throws(CredentialStoreError) {
        let status = SecItemDelete(item(address) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Self.unavailable(status) }
    }

    private func item(_ address: ServiceAddress) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecUseDataProtectionKeychain: true,
            kSecAttrService: service,
            kSecAttrAccount: address.text,
        ]
    }

    private func copy(
        _ address: ServiceAddress, returning what: CFString, context: LAContext
    ) -> (status: OSStatus, result: CFTypeRef?) {
        var query = item(address)
        query[kSecMatchLimit] = kSecMatchLimitOne
        query[what] = true
        query[kSecUseAuthenticationContext] = context
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return (status, result)
    }

    /// A context that makes a query fail where a prompt would appear: with
    /// `errSecInteractionNotAllowed`, or with `errSecAuthFailed` while the
    /// gate cannot be satisfied at all.
    private static func silentContext() -> LAContext {
        let context = LAContext()
        context.interactionNotAllowed = true
        return context
    }

    private static func unavailable(_ status: OSStatus) -> CredentialStoreError {
        .unavailable(describe(status))
    }

    private static func describe(_ status: OSStatus) -> String {
        let message = (SecCopyErrorMessageString(status, nil) as String?)?.trimmingSuffix(".") ?? "no description"
        return "Keychain status \(status): \(message)."
    }
}

extension String {
    fileprivate func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) ? String(dropLast(suffix.count)) : self
    }
}
