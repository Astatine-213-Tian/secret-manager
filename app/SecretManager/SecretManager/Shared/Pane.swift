import SwiftUI

/// The detail column's layout: cards down a scrolling column that stops
/// growing at `Layout.detailWidth`.
struct Pane<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                content
            }
            .padding(Layout.panePadding)
            .frame(maxWidth: Layout.detailWidth)
            .frame(maxWidth: .infinity)
        }
    }
}
