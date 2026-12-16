/// What an Enrolled Device may do, chosen by whoever approves it.
public enum Role: String, Codable, CaseIterable, Identifiable, Sendable {
    case manage, read, run

    public var id: Self { self }

    public var title: String {
        switch self {
        case .manage: "Full access"
        case .read: "Read only"
        case .run: "Run only"
        }
    }

    public var explanation: String {
        switch self {
        case .manage: "For this app on another Mac: it sees and changes every Secret, and approves devices."
        case .read: "For a server: it fetches real values by name, from any Project, and changes nothing."
        case .run: "For the secrets command: it runs programs with what each Project delivers, and never gets a Host-only value."
        }
    }
}
