import Foundation

public enum CredentialStoreError: Error, Equatable {
    /// No credential is stored for the address.
    case missing
    /// The unlock prompt was dismissed.
    case cancelled
    /// A gated item cannot be made or read; the text says why.
    case unavailable(String)
}

extension CredentialStoreError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .missing: "This Mac holds no Device Credential for this address."
        case .cancelled: "Unlocking was cancelled."
        case .unavailable(let reason): reason
        }
    }
}
