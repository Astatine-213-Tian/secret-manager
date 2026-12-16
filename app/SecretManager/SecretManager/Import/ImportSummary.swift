import SecretManagerCore
import SwiftUI

/// What an import did, or why it did nothing.
struct ImportSummary: View {
    let result: ImportResult?
    /// Whether the pasted lines were taken off the pasteboard again.
    let clearedPasteboard: Bool
    let problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.labelSpacing) {
            if let result {
                Label(
                    "Added ^[\(result.added.count) Secret](inflect: true), replaced the value of \(result.updated.count).",
                    systemImage: "checkmark.circle"
                )
                .foregroundStyle(.green)
                if clearedPasteboard {
                    Text("The pasted lines were cleared from the clipboard.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("New Secrets are stored as Host-only. A Secret that already exists keeps its Delivery and gets the new value.")
                    .foregroundStyle(.secondary)
            }
            if let problem {
                ProblemLabel(text: problem)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
