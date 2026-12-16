import SwiftUI

/// The question asked before something is removed for good. Return does not
/// answer it: going ahead takes a click.
struct ConfirmSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let message: String
    /// What the button that goes ahead says.
    let confirm: String
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
            HStack(alignment: .top, spacing: Layout.spacing) {
                IconTile(systemImage: "trash.fill", tint: .red, size: Layout.confirmTile)
                VStack(alignment: .leading, spacing: Layout.labelSpacing * 2) {
                    Text(title)
                        .font(.headline)
                    Text(message)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: Layout.spacing) {
                Spacer()
                Button("Cancel", role: .cancel, action: close)
                    .buttonStyle(.secondary)
                    .keyboardShortcut(.cancelAction)
                Button(confirm, role: .destructive, action: goAhead)
                    .buttonStyle(.danger)
            }
        }
        .padding(Layout.panePadding)
        .frame(width: Layout.confirmWidth)
    }

    private func close() {
        dismiss()
    }

    private func goAhead() {
        dismiss()
        action()
    }
}
