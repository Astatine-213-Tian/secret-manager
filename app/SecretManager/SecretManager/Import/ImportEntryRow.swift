import SecretManagerCore
import SwiftUI

/// One name of an import. The value is never shown.
struct ImportEntryRow: View {
    let entry: EnvFile.Entry
    /// Whether the Scope already holds a Secret of this name.
    let replaces: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: Layout.labelSpacing) {
                Text(entry.name)
                    .font(.headline)
                if let follows = entry.follows {
                    Text("Split from \(follows)’s line at a comma.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if entry.isQuoted {
                    Text("The value is in quotes. They are kept as part of the value.")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                }
            }
            Spacer()
            Text(replaces ? "Replaces the value" : "New")
                .font(.subheadline)
                .foregroundStyle(replaces ? .orange : .secondary)
        }
        .padding(.horizontal, Layout.cardPadding)
        .padding(.vertical, Layout.rowPadding * 2)
    }
}
