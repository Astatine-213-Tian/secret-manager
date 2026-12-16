import AppKit
import SecretManagerCore

/// Owns the app's state, so that the end of the app can reach it: by then
/// the views are gone.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel(
        store: KeychainCredentialStore.deviceCredentials,
        pasteboard: SystemPasteboard(),
        address: AddressPreference.load(),
        remember: AddressPreference.save
    )
    let window = WindowState()

    /// Values live only in the running app, so closing the window ends it.
    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        true
    }

    /// A copied value does not outlive the app.
    func applicationWillTerminate(_: Notification) {
        model.clearCopiedValue()
    }
}
