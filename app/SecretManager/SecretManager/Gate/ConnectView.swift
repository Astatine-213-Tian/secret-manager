import SecretManagerCore
import SwiftUI

/// Asks where the Secret Manager is, the first time the app opens.
struct ConnectView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""

    private var address: ServiceAddress? { ServiceAddress(text) }

    var body: some View {
        ContentUnavailableView {
            Label("Connect to a Secret Manager", systemImage: "network")
        } description: {
            Text("Enter the address your Secret Manager answers at.")
        } actions: {
            VStack(spacing: Layout.spacing) {
                AddressField(text: $text, submit: connect)
                    .frame(width: Layout.confirmWidth)
                Button("Continue", action: connect)
                    .buttonStyle(.primary)
                    .keyboardShortcut(.defaultAction)
                    .disabled(address == nil)
            }
        }
    }

    private func connect() {
        guard let address else { return }
        Task { await model.use(address) }
    }
}
