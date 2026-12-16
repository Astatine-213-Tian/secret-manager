import SecretManagerCore
import SwiftUI

struct DeviceRow: View {
    let device: Device
    /// Who approved the device.
    let approver: String

    var body: some View {
        HStack(spacing: Layout.spacing) {
            IconTile(systemImage: device.role.systemImage, tint: device.role.tint)
            VStack(alignment: .leading, spacing: Layout.labelSpacing) {
                HStack {
                    Text(device.name)
                        .font(.headline)
                        .lineLimit(1)
                    if device.isCurrent {
                        CurrentDeviceBadge()
                    }
                }
                Text("\(device.role.title) · approved by \(approver)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, Layout.rowPadding)
        .accessibilityElement(children: .combine)
    }
}
