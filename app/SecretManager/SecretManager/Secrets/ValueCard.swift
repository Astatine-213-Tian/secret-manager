import SecretManagerCore
import SwiftUI

/// A Secret's value. It is fetched only when asked for and is gone again
/// when another Secret takes the pane.
struct ValueCard: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    let secret: Secret
    @Binding var problem: String?

    @State private var shown: SecretValue?
    @State private var copiedAt: Date?
    /// Counts what was asked about showing the value, so an answer that
    /// arrives after a later ask, or after the value was hidden, is dropped.
    @State private var asks = 0

    private static let hidden = String(repeating: "•", count: 16)
    private static let copiedNoteLifetime = Duration.seconds(2)

    private static let copyHelp = "Copy Value: for one paste, and concealed from clipboard managers"

    var body: some View {
        Card {
            CardRow("value") {
                HStack(alignment: .center, spacing: Layout.labelSpacing) {
                    // Not selectable: the value leaves only through Copy,
                    // which conceals and clears it.
                    Text(shown?.text ?? Self.hidden)
                        .monospaced()
                        .foregroundStyle(shown == nil ? .secondary : .primary)
                        .lineLimit(Layout.valueLines)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityLabel(shown?.text ?? "Hidden")
                    IconButton(shown == nil ? "Show Value" : "Hide Value", systemImage: shown == nil ? "eye" : "eye.slash", action: toggleShown)
                    IconButton(copiedAt == nil ? Self.copyHelp : "Copied", systemImage: copiedAt == nil ? "doc.on.doc" : "checkmark", isOn: copiedAt != nil, action: copy)
                        .accessibilityLabel(copiedAt == nil ? "Copy Value" : "Copied")
                }
            }
        }
        .task(id: copiedAt, forgetCopied)
        .onChange(of: secret.updatedAt, hide)
    }

    private func hide() {
        asks += 1
        shown = nil
    }

    private func toggleShown() {
        asks += 1
        guard shown == nil else {
            shown = nil
            return
        }
        let ask = asks
        Task {
            do {
                let value = try await model.value(of: secret)
                if ask == asks { shown = value }
            } catch {
                // An edit that started since has taken the card's place.
                if ask == asks, !window.isEditing { problem = AppModel.message(for: error) }
            }
        }
    }

    private func copy() {
        Task {
            do {
                if try await model.copyValue(of: secret) { copiedAt = .now }
            } catch {
                problem = AppModel.message(for: error)
            }
        }
    }

    private func forgetCopied() async {
        guard copiedAt != nil, (try? await Task.sleep(for: Self.copiedNoteLifetime)) != nil else { return }
        copiedAt = nil
    }
}
