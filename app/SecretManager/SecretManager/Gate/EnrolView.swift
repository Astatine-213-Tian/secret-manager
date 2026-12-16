import SecretManagerCore
import SwiftUI

struct EnrolView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ContentUnavailableView {
            Label("This Mac Is Not Enrolled", systemImage: "lock.shield")
        } description: {
            Text("Enrolling creates this Mac's Device Credential in a Keychain item that only Touch ID or your Mac password releases, then shows its Fingerprint for approval.")
            if let problem = model.gateProblem {
                GateProblem(text: problem)
            }
        } actions: {
            Button("Enrol This Mac", action: enrol)
                .buttonStyle(.primary)
        }
    }

    private func enrol() {
        Task { await model.enrol() }
    }
}
