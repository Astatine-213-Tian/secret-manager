import SwiftUI

struct CurrentDeviceBadge: View {
    var body: some View {
        Text("This Mac")
            .font(.subheadline)
            .fixedSize()
            .padding(.horizontal, Layout.badgePadding * 3)
            .padding(.vertical, Layout.badgePadding)
            .background(.quaternary, in: .capsule)
    }
}
