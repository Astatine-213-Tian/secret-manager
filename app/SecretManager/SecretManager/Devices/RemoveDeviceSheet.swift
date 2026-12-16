import SecretManagerCore
import SwiftUI

/// The question asked before an Enrolled Device is removed.
struct RemoveDeviceSheet: View {
    @Environment(AppModel.self) private var model
    let device: Device

    private var warning: String {
        var text = device.isCurrent
            ? "This Mac stops being an Enrolled Device, and its Device Credential is deleted from the Keychain."
            : "It can no longer use the Secret Manager."
        if model.isLastToManage(device) {
            text += " It is the last device with Full access: the next one has to be enrolled with a command on the Service Host."
        }
        return text
    }

    var body: some View {
        ConfirmSheet(title: "Remove \(device.name)?", message: warning, confirm: "Remove", action: remove)
    }

    private func remove() {
        Task {
            await model.attempt { try await model.remove(device) }
        }
    }
}
