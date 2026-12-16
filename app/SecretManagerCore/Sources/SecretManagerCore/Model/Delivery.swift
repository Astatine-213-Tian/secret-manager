/// What a development machine is handed for a Secret.
public enum Delivery: String, Codable, CaseIterable, Identifiable, Sendable {
    case hostOnly = "host-only"
    case injected
    case forwarded

    public var id: Self { self }

    /// The Deliveries that need no Forwarding Rule, so several Secrets can be
    /// given one at once.
    public static let withoutRule: [Delivery] = [.hostOnly, .injected]

    public var title: String {
        switch self {
        case .hostOnly: "Host-only"
        case .injected: "Injected"
        case .forwarded: "Forwarded"
        }
    }

    public var explanation: String {
        switch self {
        case .hostOnly: "A development machine gets nothing."
        case .injected: "Readable by the commands that use it: they are handed the real value."
        case .forwarded: "A command gets a placeholder. The Secret Manager attaches the value to requests it passes on to one upstream."
        }
    }
}
