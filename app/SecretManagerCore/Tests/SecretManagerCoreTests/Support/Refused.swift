@testable import SecretManagerCore

/// The parts of a refusal a test compares.
struct Refused: Equatable {
    let status: Int
    let code: String
}

extension ServiceError {
    var refusal: Refused? {
        if case .refused(let status, let code, _) = self { Refused(status: status, code: code) } else { nil }
    }
}
