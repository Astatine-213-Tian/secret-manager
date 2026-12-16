import AppKit
import SecretManagerCore

/// The app on made-up data: its credential and its service come from
/// `scripts/fixture`, and what it copies goes to a pasteboard of its own.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model: AppModel
    let window = WindowState()
    let checkForUpdates: (() -> Void)? = nil

    override init() {
        let environment = ProcessInfo.processInfo.environment
        // Loopback only: the fixture is never pointed at a real store.
        guard let address = environment["SECRET_MANAGER_TEST_URL"].flatMap(ServiceAddress.init),
              address.host == "127.0.0.1",
              let credential = environment["SECRET_MANAGER_TEST_CREDENTIAL"].flatMap(Self.credential)
        else {
            FileHandle.standardError.write(Data("Open the fixture with `make app-fixture`.\n".utf8))
            exit(2)
        }
        model = AppModel(
            store: FixtureCredentialStore(credential: credential),
            pasteboard: SystemPasteboard(NSPasteboard(name: NSPasteboard.Name("com.astatine.secret-manager.fixture"))),
            address: address
        )
    }

    private var driver: Driver?

    func applicationDidFinishLaunching(_: Notification) {
        driver = Driver(state: window, model: model)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_: Notification) {
        model.clearCopiedValue()
    }

    private static func credential(_ hex: String) -> DeviceCredential? {
        var bytes = Data()
        var rest = Substring(hex)
        while let byte = UInt8(rest.prefix(2), radix: 16) {
            bytes.append(byte)
            rest = rest.dropFirst(2)
        }
        return DeviceCredential(bytes: bytes)
    }
}
