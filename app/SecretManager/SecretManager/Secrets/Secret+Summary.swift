import SecretManagerCore

extension Secret {
    /// What a development machine is handed, in a line under the name.
    var summary: String {
        switch delivery {
        case .hostOnly: "Host-only"
        case .injected: "Injected · commands can read it"
        case .forwarded: "Forwarded to \(forwardingRule?.upstream.replacing("https://", with: "") ?? "an upstream")"
        }
    }
}
