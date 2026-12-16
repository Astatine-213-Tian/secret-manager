import SwiftUI

/// A key, or keys pressed together, named inside a line of text.
struct Keycap: View {
    let keys: String

    var body: some View {
        Text(keys)
            .fontWeight(.semibold)
            .padding(.horizontal, Layout.badgePadding * 3)
            .padding(.vertical, Layout.badgePadding)
            .background(Palette.controlHover, in: .rect(cornerRadius: Layout.keycapRadius))
            .accessibilityLabel(keys.replacing("⌘", with: "Command "))
    }
}
