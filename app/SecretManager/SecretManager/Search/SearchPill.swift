import SwiftUI

/// The sidebar's way into the search. It looks like a field and opens one.
struct SearchPill: View {
    @Environment(WindowState.self) private var window

    var body: some View {
        Button(action: window.search) {
            HStack(spacing: Layout.labelSpacing * 2) {
                Image(systemName: "magnifyingglass")
                Text("Search")
                Spacer()
                Keycap(keys: "⌘F")
                    .font(.caption)
            }
            .foregroundStyle(.secondary)
        }
        .buttonStyle(SearchRowStyle(isFilled: true))
        .help("Search Projects and Secrets")
        .accessibilityLabel("Search Projects and Secrets")
    }
}
