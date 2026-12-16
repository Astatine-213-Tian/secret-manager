import SwiftUI

/// One field of a card: a small label, and under it what the field holds.
struct CardRow<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.spacing / 2) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.accentInk)
            content
        }
        .padding(Layout.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
