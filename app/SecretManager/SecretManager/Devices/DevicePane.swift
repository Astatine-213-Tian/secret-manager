import SecretManagerCore
import SwiftUI

struct DevicePane: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window

    var body: some View {
        Group {
            if let device = model.devices.first(where: { $0.id == window.device }) {
                DeviceDetail(device: device)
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
