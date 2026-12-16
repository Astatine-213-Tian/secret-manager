import SecretManagerCore
import SwiftUI

struct DeviceDetail: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    let device: Device

    var body: some View {
        Pane {
            PaneHeader(systemImage: device.role.systemImage, tint: device.role.tint, title: Text(device.name)) {
                if device.isCurrent {
                    CurrentDeviceBadge()
                }
            }
            Card {
                CardRow("access") {
                    Text(device.role.title)
                    Text(device.role.explanation)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                CardRow("fingerprint") {
                    HStack(alignment: .top, spacing: Layout.spacing) {
                        Text(device.fingerprint.hex)
                            .monospaced()
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        IconButton("Copy Fingerprint", systemImage: "doc.on.doc", action: copyFingerprint)
                    }
                }
                Divider()
                CardRow("approved by") {
                    Text(model.approver(of: device))
                }
                Divider()
                CardRow("enrolled") {
                    Text(device.enrolledAt, format: .dateTime.day().month(.wide).year().hour().minute())
                }
            }
            Button("Remove…", systemImage: "trash", role: .destructive, action: confirmRemoval)
                .buttonStyle(.destructive)
        }
    }

    private func copyFingerprint() {
        model.copy(plain: device.fingerprint.hex)
    }

    private func confirmRemoval() {
        window.confirmRemoval(of: device)
    }
}
