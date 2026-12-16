import SecretManagerCore
import SwiftUI

struct RenameProjectSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    @Environment(\.dismiss) private var dismiss
    let project: String

    @State private var name: String
    @State private var problem: String?
    @State private var isWorking = false

    init(project: String) {
        self.project = project
        _name = State(initialValue: project)
    }

    private var canRename: Bool {
        Scope.isProjectName(name) && name != project && !isWorking
    }

    var body: some View {
        SheetFrame(
            title: "Rename \(project)",
            detail: "Every Secret of the Project moves with it. A secrets.json that names the Project has to name the new one."
        ) {
            InputField("Name", text: $name, prompt: "my-project", isMonospaced: true)
                .autocorrectionDisabled()
                .onSubmit(rename)
            if let problem {
                ProblemLabel(text: problem)
            }
        } actions: {
            Button("Cancel", role: .cancel, action: close)
                .buttonStyle(.secondary)
                .keyboardShortcut(.cancelAction)
                .disabled(isWorking)
            Button("Rename", action: rename)
                .buttonStyle(.primary)
                .keyboardShortcut(.defaultAction)
                .disabled(!canRename)
        }
        .interactiveDismissDisabled(isWorking)
    }

    private func close() {
        dismiss()
    }

    private func rename() {
        guard canRename else { return }
        isWorking = true
        let name = name
        Task {
            defer { isWorking = false }
            do {
                try await model.renameProject(project, to: name)
                window.sidebar = .scope(.project(name))
                dismiss()
            } catch {
                problem = AppModel.message(for: error)
            }
        }
    }
}
