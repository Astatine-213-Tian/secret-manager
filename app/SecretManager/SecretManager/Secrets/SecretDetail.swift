import SecretManagerCore
import SwiftUI

/// One Secret. It is shown until Edit is pressed; then its value is fetched
/// into a field that has the keyboard, and what is typed is sent only by
/// Save. An edit is dropped when another Secret takes the pane.
struct SecretDetail: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    let secret: Secret

    @State private var draft: DeliveryDraft
    /// The value as the service holds it, once an edit has fetched it.
    @State private var stored: SecretValue?
    @State private var typed = ""
    @State private var problem: String?
    @State private var isWorking = false

    init(secret: Secret) {
        self.secret = secret
        _draft = State(initialValue: DeliveryDraft(secret))
    }

    /// The value to send: nil while it is as the service holds it.
    private var newValue: SecretValue? {
        guard let stored, typed != stored.text else { return nil }
        return SecretValue(typed)
    }

    private var canSave: Bool {
        stored != nil && !typed.isEmpty && draft.isComplete && !isWorking
            && (newValue != nil || draft.differs(from: secret))
    }

    var body: some View {
        Pane {
            SecretHeader(secret: secret, note: model.overrideNote(for: secret))
            if window.isEditing {
                ValueEditor(text: $typed, isLoading: stored == nil, submit: save)
                DeliveryCard(draft: $draft)
                if draft.delivery == .forwarded {
                    ForwardingCard(draft: $draft)
                }
            } else {
                ValueCard(secret: secret, problem: $problem)
                DeliverySummary(secret: secret)
            }
            if let problem {
                ProblemLabel(text: problem)
            }
            Text("Changed \(secret.updatedAt, format: .dateTime.day().month(.wide).year().hour().minute())")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
        .onSubmit(save)
        .task(id: window.isEditing, follow)
        .toolbar {
            ToolbarItem {
                HStack(spacing: Layout.spacing / 2) {
                    if window.isEditing {
                        Button("Cancel", role: .cancel, action: cancel)
                            .buttonStyle(.secondary)
                            .keyboardShortcut(.cancelAction)
                            .disabled(isWorking)
                        Button("Save", action: save)
                            .buttonStyle(.primary)
                            .keyboardShortcut("s")
                            .disabled(!canSave)
                    } else {
                        Button("Edit", action: window.edit)
                            .buttonStyle(.secondary)
                            .help("Change the value or the Delivery")
                        IconButton("Delete", systemImage: "trash", action: confirmDelete)
                    }
                }
                .padding(.trailing, Layout.toolbarInset)
            }
            .sharedBackgroundVisibility(.hidden)
        }
    }

    /// Starts an edit from what the service holds, and forgets the value
    /// again when the edit ends.
    private func follow() async {
        stored = nil
        typed = ""
        guard window.isEditing else { return }
        let edit = window.edits
        draft = DeliveryDraft(secret)
        problem = nil
        do {
            let value = try await model.value(of: secret)
            // The edit may have ended while the value was on its way.
            guard !Task.isCancelled, window.shows(edit: edit) else { return }
            typed = value.text
            stored = value
        } catch {
            guard !Task.isCancelled, window.shows(edit: edit) else { return }
            problem = AppModel.message(for: error)
            window.isEditing = false
        }
    }

    private func cancel() {
        window.isEditing = false
        problem = nil
    }

    private func save() {
        guard window.isEditing, canSave else { return }
        isWorking = true
        problem = nil
        let value = newValue
        let draft = draft
        let edit = window.edits
        // The list stays open while the answer is on its way. By then the
        // pane may show another Secret, or a later edit of this one, which
        // this answer must leave alone.
        Task {
            defer { isWorking = false }
            do {
                try await model.edit(secret, delivery: draft.delivery, rule: draft.rule, value: value)
                if window.shows(edit: edit) { window.isEditing = false }
            } catch {
                let message = AppModel.message(for: error)
                if window.shows(edit: edit) {
                    problem = message
                } else if let message {
                    model.notice = "\(secret.name) was not saved. \(message)"
                }
            }
        }
    }

    private func confirmDelete() {
        window.confirmDelete([secret])
    }
}
