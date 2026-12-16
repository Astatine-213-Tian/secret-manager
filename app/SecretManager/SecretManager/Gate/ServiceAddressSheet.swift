import SecretManagerCore
import SwiftUI

struct ServiceAddressSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    private var address: ServiceAddress? { ServiceAddress(text) }

    var body: some View {
        SheetFrame(
            title: "Service Address",
            detail: "A Device Credential belongs to one address and is never sent to another. Changing the address locks the app, and this Mac is enrolled with each address separately."
        ) {
            AddressField(text: $text, submit: use)
        } actions: {
            Button("Cancel", role: .cancel, action: close)
                .buttonStyle(.secondary)
                .keyboardShortcut(.cancelAction)
            Button("Use", action: use)
                .buttonStyle(.primary)
                .keyboardShortcut(.defaultAction)
                .disabled(address == nil || model.phase == .unlocking)
        }
        .task { text = model.address?.text ?? "" }
    }

    private func close() {
        dismiss()
    }

    private func use() {
        guard let address, model.phase != .unlocking else { return }
        dismiss()
        Task { await model.use(address) }
    }
}
