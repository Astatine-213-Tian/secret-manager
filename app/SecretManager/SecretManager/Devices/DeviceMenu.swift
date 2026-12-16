import SecretManagerCore
import SwiftUI

/// The context menu of the Devices list: of one device, or of the space
/// below the rows.
struct DeviceMenu: View {
    enum Action {
        case approve
        case edit(Device)
        case copyFingerprint(Device)
        case remove(Device)
    }

    let device: Device?
    let perform: (Action) -> Void

    var body: some View {
        if let device {
            Button("Edit") { perform(.edit(device)) }
            Button("Copy Fingerprint") { perform(.copyFingerprint(device)) }
            Divider()
            Button("Remove…", role: .destructive) { perform(.remove(device)) }
        } else {
            Button("Approve Device…") { perform(.approve) }
        }
    }
}
