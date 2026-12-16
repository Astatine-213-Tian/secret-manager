import SecretManagerCore
import SwiftUI

/// The context menu of the Secrets list: of the rows clicked, or of the
/// space below them.
struct SecretMenu: View {
    enum Action {
        case add
        case importSecrets
        case edit(Secret)
        case copyValue(Secret)
        case delete([Secret])
    }

    let secrets: [Secret]
    let perform: (Action) -> Void

    var body: some View {
        if secrets.isEmpty {
            Button("New Secret…") { perform(.add) }
            Button("Import…") { perform(.importSecrets) }
        } else {
            if let secret = secrets.first, secrets.count == 1 {
                Button("Edit") { perform(.edit(secret)) }
                Button("Copy Value") { perform(.copyValue(secret)) }
                Divider()
            }
            Button(secrets.count == 1 ? "Delete…" : "Delete ^[\(secrets.count) Secret](inflect: true)…", role: .destructive) {
                perform(.delete(secrets))
            }
        }
    }
}
