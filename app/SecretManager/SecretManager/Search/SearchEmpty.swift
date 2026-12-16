import SwiftUI

/// Says that nothing is called what was typed, and what a search reads.
struct SearchEmpty: View {
    let text: String

    var body: some View {
        VStack(spacing: Layout.labelSpacing * 2) {
            Image(systemName: "magnifyingglass")
                .font(.title)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text("Nothing named “\(text.trimmingCharacters(in: .whitespaces))”")
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.middle)
            Text("Search reads the names of Projects and Secrets, never a value.")
                .foregroundStyle(.secondary)
        }
        .padding(Layout.panePadding)
    }
}
