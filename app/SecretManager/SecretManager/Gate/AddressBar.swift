import SecretManagerCore
import SwiftUI

/// Names the service the app is talking to wherever the app is not unlocked.
struct AddressBar: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    let address: ServiceAddress

    var body: some View {
        HStack(spacing: 0) {
            Text("Secret Manager at \(address.text)")
                .foregroundStyle(.secondary)
            Button("Change…", action: window.editAddress)
                .buttonStyle(.quiet)
                .disabled(model.phase == .unlocking)
        }
        .font(.callout)
        .padding(Layout.spacing / 2)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }
}
