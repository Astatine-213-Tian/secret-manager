import SecretManagerCore
import SwiftUI

/// The one question asked before Secrets are deleted, however many.
struct DeleteSecretsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    let secrets: [Secret]

    var body: some View {
        ConfirmSheet(
            title: SecretDeletion.title(for: secrets), message: SecretDeletion.message(for: secrets),
            confirm: SecretDeletion.action(for: secrets), action: delete
        )
    }

    private func delete() {
        Task {
            await model.attempt { try await model.delete(secrets) }
            window.secrets.formIntersection(model.secrets.map(\.id))
        }
    }
}
