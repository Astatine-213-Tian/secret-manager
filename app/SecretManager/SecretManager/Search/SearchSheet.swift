import SecretManagerCore
import SwiftUI

/// Finds a Project or a Secret by name and goes to it: a field, what it
/// finds as it is typed in, and the arrow keys to pick among them.
struct SearchSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    /// The row Return opens; the first one when none was picked.
    @State private var picked: SearchHit.ID?
    @FocusState private var hasKeyboard: Bool

    private var hits: [SearchHit] { model.search(text) }

    var body: some View {
        let hits = hits
        VStack(spacing: 0) {
            HStack(spacing: Layout.spacing) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search", text: $text, prompt: Text("Search Projects and Secrets"))
                    .textFieldStyle(.plain)
                    .labelsHidden()
                    .autocorrectionDisabled()
                    .focused($hasKeyboard)
                    .onSubmit(openChosen)
                    .onKeyPress(.downArrow) { move(by: 1) }
                    .onKeyPress(.upArrow) { move(by: -1) }
                Button(action: close) {
                    Keycap(keys: "esc")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .help("Close")
                .accessibilityLabel("Close")
            }
            .font(.title3)
            .padding(.horizontal, Layout.searchPadding)
            .frame(height: Layout.searchFieldHeight)
            Divider()
            SearchResults(hits: hits, chosen: picked ?? hits.first?.id, open: open)
                .frame(height: Layout.searchResultsHeight)
                .overlay {
                    if hits.isEmpty { SearchEmpty(text: text) }
                }
            Divider()
            SearchHints()
        }
        .frame(width: Layout.searchWidth)
        .onAppear { hasKeyboard = true }
        .onChange(of: text, startOver)
    }

    /// What was picked may not be among what the new text finds.
    private func startOver() {
        picked = nil
    }

    private func move(by step: Int) -> KeyPress.Result {
        let hits = hits
        guard !hits.isEmpty else { return .handled }
        let chosen = hits.firstIndex { $0.id == picked } ?? 0
        let hit = hits[min(max(chosen + step, 0), hits.count - 1)]
        picked = hit.id
        announce(hit)
        return .handled
    }

    /// VoiceOver stays in the field and would not hear which row is chosen.
    private func announce(_ hit: SearchHit) {
        let spoken = switch hit {
        case .scope(let scope): scope.title
        case .secret(let secret): "\(secret.name), \(secret.scope.title)"
        }
        AccessibilityNotification.Announcement(spoken).post()
    }

    private func openChosen() {
        let hits = hits
        if let hit = hits.first(where: { $0.id == picked }) ?? hits.first { open(hit) }
    }

    private func open(_ hit: SearchHit) {
        window.open(hit)
    }

    private func close() {
        dismiss()
    }
}
