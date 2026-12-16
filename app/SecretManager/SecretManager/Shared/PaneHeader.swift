import SwiftUI

/// What a pane or sheet is about: a tile, a title, and a line under it.
struct PaneHeader<Detail: View>: View {
    let systemImage: String
    let tint: Color
    let title: Text
    @ViewBuilder let detail: Detail

    var body: some View {
        HStack(spacing: Layout.spacing) {
            IconTile(systemImage: systemImage, tint: tint, size: Layout.headerTile)
            VStack(alignment: .leading, spacing: Layout.labelSpacing) {
                title
                    .font(.title2)
                    .bold()
                detail
                    .foregroundStyle(.secondary)
            }
        }
    }
}
