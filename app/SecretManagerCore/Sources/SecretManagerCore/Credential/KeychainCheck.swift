/// Proves, without showing a prompt, that this build can keep a Device
/// Credential behind Touch ID or the login password. It works on its own made-up item and never
/// touches a real credential.
public enum KeychainCheck {
    public struct Step: Sendable {
        public let passed: Bool
        public let text: String
    }

    public static func run() -> [Step] {
        let store = KeychainCredentialStore(service: "com.astatine.secret-manager.keychain-check")
        let address = ServiceAddress(scheme: "https", host: "keychain-check.invalid", port: nil)
        try? store.remove(for: address)

        var steps: [Step] = []
        func step(_ text: String, _ body: () throws -> Bool) {
            do {
                steps.append(Step(passed: try body(), text: text))
            } catch {
                steps.append(Step(passed: false, text: "\(text): \(error.localizedDescription)"))
            }
        }
        step("Touch ID or the login password can be asked for right now") {
            if let problem = KeychainCredentialStore.promptProblem() { throw CredentialStoreError.unavailable(problem) }
            return true
        }
        step("an item gated by Touch ID or the login password is stored") {
            guard let credential = DeviceCredential.generate() else { return false }
            try store.store(credential, for: address)
            return true
        }
        step("the item's value is not released without one of them") { try store.isGated(for: address) }
        step("the item is found without a prompt") { try store.hasCredential(for: address) }
        step("the item is removed") {
            try store.remove(for: address)
            return try store.hasCredential(for: address) == false
        }
        return steps
    }
}
