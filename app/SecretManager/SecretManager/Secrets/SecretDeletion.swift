import SecretManagerCore

/// The words of the question asked before Secrets are deleted.
enum SecretDeletion {
    /// How many names the question lists before it counts the rest.
    private static let namesShown = 6

    static func title(for secrets: [Secret]) -> String {
        if let secret = secrets.first, secrets.count == 1 {
            "Delete \(secret.name)?"
        } else {
            "Delete \(secrets.count) Secrets?"
        }
    }

    static func action(for secrets: [Secret]) -> String {
        secrets.count == 1 ? "Delete" : "Delete \(secrets.count) Secrets"
    }

    static func message(for secrets: [Secret]) -> String {
        let scope = secrets.first?.scope.title ?? ""
        guard secrets.count > 1 else {
            return "Its value is removed from \(scope) in the Secret Manager. This cannot be undone."
        }
        var names = secrets.prefix(namesShown).map(\.name)
        if secrets.count > namesShown { names.append("\(secrets.count - namesShown) more") }
        return "\(names.formatted(.list(type: .and))) are removed from \(scope) in the Secret Manager, with their values. This cannot be undone."
    }
}
