import SecretManagerCore
import SwiftUI

/// Names the service the window is on, and locks the app.
struct SidebarFooter: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window

    var body: some View {
        HStack(spacing: Layout.labelSpacing) {
            Button(action: window.editAddress) {
                Label(model.address?.text ?? "", systemImage: "externaldrive.connected.to.line.below")
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .buttonStyle(.plain)
            .font(.callout)
            .foregroundStyle(.secondary)
            .help("The Secret Manager this window is on. Click to use another address.")
            Spacer()
            IconButton("Lock: forget the Secrets until this Mac unlocks again", systemImage: "lock", action: model.lock)
                .accessibilityLabel("Lock")
        }
        .padding(.leading)
        .padding([.trailing, .vertical], Layout.spacing)
    }
}
