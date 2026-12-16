import SecretManagerCore
import SwiftUI

/// The Enrolled Devices, as the window's middle column.
struct DeviceList: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window

    var body: some View {
        @Bindable var window = window
        List(model.devices, selection: $window.device) { device in
            DeviceRow(device: device, approver: model.approver(of: device))
        }
        .contextMenu(forSelectionType: Device.ID.self) { ids in
            DeviceMenu(device: model.devices.first { ids.contains($0.id) }, perform: perform)
        }
        .onDeleteCommand(perform: confirmRemoveSelected)
        .navigationTitle("Devices")
        .navigationSubtitle("^[\(model.devices.count) Enrolled Device](inflect: true)")
        .toolbar {
            ToolbarItem {
                IconButton("Approve another device by its Fingerprint", systemImage: "plus", action: approve)
                    .accessibilityLabel("Approve Device")
            }
            .sharedBackgroundVisibility(.hidden)
        }
    }

    private func perform(_ action: DeviceMenu.Action) {
        switch action {
        case .approve: approve()
        case .copyFingerprint(let device): model.copy(plain: device.fingerprint.hex)
        case .remove(let device): window.confirmRemoval(of: device)
        }
    }

    private func approve() {
        if window.isIdle { window.sheet = .approveDevice }
    }

    private func confirmRemoveSelected() {
        if let device = model.devices.first(where: { $0.id == window.device }) {
            window.confirmRemoval(of: device)
        }
    }
}
