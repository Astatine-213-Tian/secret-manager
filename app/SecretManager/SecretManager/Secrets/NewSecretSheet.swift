import SecretManagerCore
import SwiftUI

struct NewSecretSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    @Environment(\.dismiss) private var dismiss
    let scope: Scope

    @State private var name = ""
    @State private var value = ""
    @State private var draft = DeliveryDraft()
    @State private var problem: String?
    @State private var isWorking = false

    private var canAdd: Bool {
        Secret.isName(name) && !value.isEmpty && draft.isComplete && !isWorking
    }

    var body: some View {
        SheetFrame(title: "New Secret", detail: "in \(scope.title)") {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                    Card {
                        CardRow("name") {
                            InputField("Name", text: $name, prompt: "API_KEY", isMonospaced: true)
                                .autocorrectionDisabled()
                                .onChange(of: name, spellName)
                        }
                        Divider()
                        CardRow("value") {
                            SecretField(text: $value, prompt: "One line", isRevealed: false, submit: add)
                        }
                    }
                    DeliveryCard(draft: $draft)
                    if draft.delivery == .forwarded {
                        ForwardingCard(draft: $draft)
                    }
                }
                // Room for the glow of a field that has the keyboard.
                .padding(Layout.focusWidth * 2)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: Layout.sheetFormHeight)
            // The scroller runs in the sheet's margin, clear of the cards.
            .contentMargins(.trailing, Layout.panePadding, for: .scrollContent)
            .padding(.trailing, -Layout.panePadding)
            .padding(.leading, -Layout.focusWidth * 2)
            if let problem {
                ProblemLabel(text: problem)
            }
        } actions: {
            Button("Cancel", role: .cancel, action: close)
                .buttonStyle(.secondary)
                .keyboardShortcut(.cancelAction)
                .disabled(isWorking)
            Button("Add Secret", action: add)
                .buttonStyle(.primary)
                .keyboardShortcut(.defaultAction)
                .disabled(!canAdd)
        }
        .interactiveDismissDisabled(isWorking)
    }

    private func spellName() {
        let spelled = Secret.name(typed: name)
        if spelled != name { name = spelled }
    }

    private func close() {
        dismiss()
    }

    private func add() {
        guard canAdd else { return }
        isWorking = true
        let name = name
        Task {
            defer { isWorking = false }
            do {
                try await model.add(name, value: SecretValue(value), delivery: draft.delivery, rule: draft.rule, to: scope)
                window.reveal(Secret.ID(scope: scope, name: name))
                dismiss()
            } catch {
                problem = AppModel.message(for: error)
            }
        }
    }
}
