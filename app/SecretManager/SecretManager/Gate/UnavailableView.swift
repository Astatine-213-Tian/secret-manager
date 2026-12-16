import SecretManagerCore
import SwiftUI

struct UnavailableView: View {
    @Environment(AppModel.self) private var model
    let reason: String

    var body: some View {
        ContentUnavailableView {
            Label("Your Secrets Could Not Be Loaded", systemImage: "network.slash")
        } description: {
            Text(reason)
                .textSelection(.enabled)
        } actions: {
            Button("Try Again", action: retry)
                .buttonStyle(.primary)
            Button("Lock", action: model.lock)
                .buttonStyle(.secondary)
        }
    }

    private func retry() {
        Task { await model.refresh() }
    }
}
