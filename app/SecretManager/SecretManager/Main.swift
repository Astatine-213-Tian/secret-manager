import Foundation
import SecretManagerCore

@main
enum Main {
    static func main() {
        if CommandLine.arguments.contains("--check-keychain") {
            exit(checkKeychain())
        }
        SecretManagerApp.main()
    }

    /// Prints one line per step and answers the process's exit status.
    private static func checkKeychain() -> Int32 {
        let steps = KeychainCheck.run()
        for step in steps {
            print(step.passed ? "ok    \(step.text)" : "FAIL  \(step.text)")
        }
        return steps.allSatisfy(\.passed) ? 0 : 1
    }
}
