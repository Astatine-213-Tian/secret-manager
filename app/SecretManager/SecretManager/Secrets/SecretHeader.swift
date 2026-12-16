import SecretManagerCore
import SwiftUI

struct SecretHeader: View {
    let secret: Secret
    /// How the Secret relates to its namesake in the other Scope.
    let note: String?

    var body: some View {
        PaneHeader(systemImage: secret.delivery.systemImage, tint: secret.delivery.tint, title: Text(secret.name)) {
            Text(note.map { "\(secret.scope.title) · \($0)" } ?? secret.scope.title)
        }
        .textSelection(.enabled)
        .accessibilityElement(children: .combine)
    }
}
