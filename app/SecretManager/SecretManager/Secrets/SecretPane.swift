import SecretManagerCore
import SwiftUI

/// The window's right column: the Secret picked in the list, or what can be
/// done with several.
struct SecretPane: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window

    private var selected: [Secret] { model.secrets(window.secrets) }

    var body: some View {
        Group {
            if selected.count > 1 {
                SelectionDetail(secrets: selected)
                    .id(window.secrets)
            } else if let secret = selected.first {
                // A pane of its own for each Secret: a value shown for one,
                // or typed for it, never stays up under another's name.
                SecretDetail(secret: secret)
                    .id(secret.id)
            } else {
                ContentUnavailableView(
                    "No Secret Selected", systemImage: "key",
                    description: Text("Select a Secret to see it. Shift-click or Command-click selects several.")
                )
            }
        }
        .paneToolbar()
    }
}
