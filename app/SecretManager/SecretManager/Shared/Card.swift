import SwiftUI

/// A bordered group of rows, as a pane or a sheet shows its fields.
struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: .rect(cornerRadius: Layout.cardRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Layout.cardRadius)
                .strokeBorder(.separator)
        }
    }
}
