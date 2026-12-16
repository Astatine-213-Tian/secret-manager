import Foundation

/// An Enrolled Device as the service lists it.
public struct Device: Identifiable, Hashable, Sendable {
    public enum Approver: Hashable, Sendable {
        case root
        case device(Fingerprint)
    }

    public let fingerprint: Fingerprint
    public let name: String
    public let role: Role
    public let approvedBy: Approver
    public let enrolledAt: Date
    /// Whether this is the device asking.
    public let isCurrent: Bool

    public var id: Fingerprint { fingerprint }
}

extension Device: Decodable {
    private enum CodingKeys: String, CodingKey {
        case fingerprint, name, role, approvedBy, enrolledAt, current
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        fingerprint = try container.decode(Fingerprint.self, forKey: .fingerprint)
        name = try container.decode(String.self, forKey: .name)
        role = try container.decode(Role.self, forKey: .role)
        enrolledAt = try container.decode(Date.self, forKey: .enrolledAt)
        isCurrent = try container.decode(Bool.self, forKey: .current)
        approvedBy = if try container.decode(String.self, forKey: .approvedBy) == "root" {
            .root
        } else {
            .device(try container.decode(Fingerprint.self, forKey: .approvedBy))
        }
    }
}
