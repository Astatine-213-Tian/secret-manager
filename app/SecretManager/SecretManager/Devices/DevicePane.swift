import SecretManagerCore
import SwiftUI

struct DevicePane: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window

    var body: some View {
        Group {
            if let device = model.devices.first(where: { $0.id == window.device }) {
                // A pane of its own for each device: a name typed for one
                // never stays up under another.
                DeviceDetail(device: device)
                    .id(device.id)
            } else {
                ContentUnavailableView(
                    "No Device Selected", systemImage: "laptopcomputer",
                    description: Text("Each Enrolled Device can do only what it was approved for.")
                )
            }
        }
        .paneToolbar()
    }
}
