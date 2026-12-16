import SecretManagerCore
import SwiftUI

struct NewProjectSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        SheetFrame(
            title: "New Project",
            detail: "The name in the Project's secrets.json: lower-case letters, digits and single hyphens. The Secret Manager keeps a Project only while it has a Secret."
        ) {
            InputField("Name", text: $name, prompt: "my-project", isMonospaced: true)
                .autocorrectionDisabled()
                .onSubmit(create)
        } actions: {
            Button("Cancel", role: .cancel, action: close)
                .buttonStyle(.secondary)
                .keyboardShortcut(.cancelAction)
            Button("Create", action: create)
                .buttonStyle(.primary)
                .keyboardShortcut(.defaultAction)
                .disabled(!Scope.isProjectName(name))
        }
    }

    private func close() {
        dismiss()
    }

    private func create() {
        guard model.addProject(name) else { return }
        window.sidebar = .scope(.project(name))
        dismiss()
    }
}
