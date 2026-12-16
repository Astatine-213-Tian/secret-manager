import Foundation

public enum ServiceError: Error, Equatable, Sendable {
    /// The service refused the request; `message` names the rule it broke and
    /// never repeats a value.
    case refused(status: Int, code: String, message: String)
    /// The service could not be reached.
    case unreachable(String)
    /// The service answered something this app does not understand.
    case unexpected(String)

    /// Whether the service does not know this Mac's Device Credential.
    public var isNotEnrolled: Bool {
        if case .refused(_, let code, _) = self {
            code == "device_not_enrolled" || code == "device_credential_required"
        } else {
            false
        }
    }
}

extension ServiceError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .refused(_, _, let message), .unreachable(let message), .unexpected(let message): message
        }
    }
}
