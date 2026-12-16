import SecretManagerCore
import SwiftUI

/// The question asked before a Project is deleted with its Secrets.
struct DeleteProjectSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    let project: String

    private var message: String {
        let count = model.secrets(in: .project(project)).count
        return count == 0
            ? "It holds no Secret."
            : "The Project and \(count) \(count == 1 ? "Secret" : "Secrets") in it are removed from the Secret Manager. This cannot be undone."
    }

    var body: some View {
        ConfirmSheet(title: "Delete \(project)?", message: message, confirm: "Delete Project", action: delete)
    }

    private func delete() {
        Task {
            await model.attempt { try await model.deleteProject(project) }
            if window.sidebar == .scope(.project(project)), !model.projects.contains(project) {
                window.sidebar = .scope(.global)
            }
        }
    }
}
