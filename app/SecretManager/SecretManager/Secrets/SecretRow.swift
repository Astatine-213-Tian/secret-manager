import SecretManagerCore
import SwiftUI

/// A Secret in the list: its Delivery as a tile, its name, and what a
/// development machine is handed for it.
struct SecretRow: View {
    let secret: Secret
    /// How the Secret relates to its namesake in the other Scope.
    var note: String?
    /// Whether the row is drawn on the list's selection colour.
    var isSelected = false

    /// Injected stands out, except on the selection colour, where it would
    /// be hard to read.
    private var summaryStyle: AnyShapeStyle {
        secret.delivery == .injected && !isSelected ? AnyShapeStyle(secret.delivery.tint) : AnyShapeStyle(.secondary)
    }

    var body: some View {
        HStack(spacing: Layout.spacing) {
            IconTile(systemImage: secret.delivery.systemImage, tint: secret.delivery.tint)
            VStack(alignment: .leading, spacing: Layout.labelSpacing) {
                Text(secret.name)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(secret.summary)
                    .font(.subheadline)
                    .foregroundStyle(summaryStyle)
                    .lineLimit(1)
                if let note {
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, Layout.rowPadding)
        .accessibilityElement(children: .combine)
    }
}
