import SwiftUI

/// The keys the search answers to.
struct SearchHints: View {
    var body: some View {
        HStack(spacing: Layout.sectionSpacing) {
            HStack(spacing: Layout.labelSpacing * 2) {
                Keycap(keys: "↑")
                Keycap(keys: "↓")
                Text("Move")
            }
            HStack(spacing: Layout.labelSpacing * 2) {
                Keycap(keys: "↩")
                Text("Open")
            }
            Spacer()
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .padding(.horizontal, Layout.searchPadding)
        .frame(height: Layout.searchHintsHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Up and Down Arrow to move, Return to open")
    }
}
