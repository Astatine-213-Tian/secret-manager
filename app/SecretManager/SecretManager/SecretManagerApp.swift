import SecretManagerCore
import SwiftUI

struct SecretManagerApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        // One window, and nothing of it is saved for the next launch: what
        // it shows are values.
        Window("Secret Manager", id: "main") {
            RootView()
                .environment(delegate.model)
                .environment(delegate.window)
        }
        .restorationBehavior(.disabled)
        .defaultSize(width: Layout.windowWidth, height: Layout.windowHeight)
        .commands {
            AppCommands(model: delegate.model, window: delegate.window, checkForUpdates: delegate.checkForUpdates)
        }
    }
}
