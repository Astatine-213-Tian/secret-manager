import Foundation

/// A Secret as the service lists it: everything but its value.
public struct Secret: Identifiable, Hashable, Sendable {
    public struct ID: Hashable, Sendable {
        public let scope: Scope
        public let name: String

        public init(scope: Scope, name: String) {
            self.scope = scope
            self.name = name
        }
    }

    public let scope: Scope
    public let name: String
    public let delivery: Delivery
    public let forwardingRule: ForwardingRule?
    public let updatedAt: Date

    public var id: ID { ID(scope: scope, name: name) }

    /// An upper-case letter, then upper-case letters, digits and underscores.
    /// What typing a name gives: upper-case, with a space or hyphen as the
    /// underscore it stands for.
    public static func name(typed text: String) -> String {
        text.uppercased().replacing(" ", with: "_").replacing("-", with: "_")
    }

    public static func isName(_ name: String) -> Bool {
        EnvFile.isName(name)
    }
}

extension Secret: Decodable {
    private enum CodingKeys: String, CodingKey {
        case project, name, delivery, forwardingRule, updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        scope = try container.decodeIfPresent(String.self, forKey: .project).map(Scope.project) ?? .global
        name = try container.decode(String.self, forKey: .name)
        delivery = try container.decode(Delivery.self, forKey: .delivery)
        forwardingRule = try container.decodeIfPresent(ForwardingRule.self, forKey: .forwardingRule)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
    }
}
