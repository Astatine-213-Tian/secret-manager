import SecretManagerCore
import SwiftUI

struct LockedView: View {
    @Environment(AppModel.self) private var model
    @State private var isConfirmingDiscard = false

    var body: some View {
        ContentUnavailableView {
            Label("Locked", systemImage: "lock")
        } description: {
            Text("This Mac's Device Credential is in the Keychain, behind Touch ID or your Mac password.")
            if let problem = model.gateProblem {
                GateProblem(text: problem)
            }
        } actions: {
            Button("Unlock", action: unlock)
                .buttonStyle(.primary)
                .keyboardShortcut(.defaultAction)
            Button("Discard Credential…", action: confirmDiscard)
                .buttonStyle(.quiet)
        }
        .sheet(isPresented: $isConfirmingDiscard) {
            ConfirmSheet(
                title: "Discard this Mac's Device Credential?",
                message: "This Mac must be enrolled and approved again. If the Secret Manager still lists it, remove it under Devices on an enrolled Mac.",
                confirm: "Discard", action: model.discardCredential
            )
        }
    }

    private func unlock() {
        Task { await model.unlock() }
    }

    private func confirmDiscard() {
        isConfirmingDiscard = true
    }
}
