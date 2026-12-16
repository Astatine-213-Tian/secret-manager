import AppKit
import SecretManagerCore
import SwiftUI

/// Works the fixture's window from inside the app, so an agent needs neither
/// Accessibility access nor the user at the Mac: `scripts/fixture-drive`
/// sends one command a line, and each is carried out as the click or key it
/// names. Positions are points from the window's top-left corner, as a
/// capture of the window shows them at half its pixel size.
@MainActor
final class Driver {
    static let commands = Notification.Name("com.astatine.secret-manager.fixture.drive")

    private let state: WindowState
    private let model: AppModel
    private var observer: (any NSObjectProtocol)?

    init(state: WindowState, model: AppModel) {
        self.state = state
        self.model = model
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Self.commands, object: nil, queue: .main
        ) { [weak self] notification in
            guard let line = notification.object as? String else { return }
            MainActor.assumeIsolated { self?.perform(line) }
        }
    }

    private var window: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true } ?? NSApp.windows.first
    }

    /// The sheet or question over the window takes the clicks and keys.
    private var target: NSWindow? {
        var front = window
        while let sheet = front?.attachedSheet { front = sheet }
        return front
    }

    private func perform(_ line: String) {
        let words = line.split(separator: " ").map(String.init)
        guard let command = words.first else { return }
        let arguments = Array(words.dropFirst())
        switch command {
        case "front":
            NSApp.activate()
            window?.makeKeyAndOrderFront(nil)
        case "size":
            guard arguments.count == 2, let width = Double(arguments[0]), let height = Double(arguments[1]), let window else { return }
            window.setFrame(NSRect(x: window.frame.minX, y: window.frame.maxY - height, width: width, height: height), display: true)
        case "appearance":
            NSApp.appearance = NSAppearance(named: arguments.first == "light" ? .aqua : .darkAqua)
        case "click":
            click(arguments)
        case "rclick":
            rightClick(arguments)
        case "key":
            arguments.forEach(press)
        case "type":
            let text = line.dropFirst("type ".count).replacing("\\n", with: "\n")
            (target?.firstResponder as? NSTextView)?.insertText(String(text), replacementRange: NSRange(location: NSNotFound, length: 0))
        case "import":
            offerImport(pasted: arguments.first == "pasted")
        case "responder":
            say(target?.firstResponder.map { String(describing: type(of: $0)) } ?? "none")
        case "notice":
            model.notice = line.dropFirst("notice ".count).description
        case "gate":
            showGate(arguments.first ?? "")
        case "menu":
            choose(line.dropFirst("menu ".count).split(separator: ">").map { $0.trimmingCharacters(in: .whitespaces) })
        default:
            say("unknown command: \(line)")
        }
    }

    private func say(_ text: String) {
        FileHandle.standardError.write(Data("\(text)\n".utf8))
    }

    // MARK: Menu bar

    /// `menu File > New Secret…` chooses the item; `menu File` lists the
    /// menu's items and whether each can be chosen.
    private func choose(_ path: [String]) {
        var menu = NSApp.mainMenu
        var item: NSMenuItem?
        for title in path {
            refresh(menu)
            item = menu?.items.first { $0.title == title }
            menu = item?.submenu
        }
        guard let item else { return say("no menu item \(path.joined(separator: " > "))") }
        if let submenu = item.submenu {
            refresh(submenu)
            for item in submenu.items where !item.isSeparatorItem {
                say("\(item.isEnabled ? "on " : "off") \(item.title)")
            }
        } else if let menu = item.menu, item.isEnabled {
            menu.performActionForItem(at: menu.index(of: item))
        } else {
            say("off \(item.title)")
        }
    }

    /// A menu brings its items up to date as it is about to open.
    private func refresh(_ menu: NSMenu?) {
        guard let menu else { return }
        menu.delegate?.menuNeedsUpdate?(menu)
        menu.update()
    }

    // MARK: Mouse

    /// `click X Y [shift] [cmd] [twice]`
    private func click(_ arguments: [String]) {
        var flags: NSEvent.ModifierFlags = []
        if arguments.contains("shift") { flags.insert(.shift) }
        if arguments.contains("cmd") { flags.insert(.command) }
        for count in 1...(arguments.contains("twice") ? 2 : 1) {
            post([.leftMouseDown, .leftMouseUp], at: arguments, flags: flags, clickCount: count)
        }
    }

    /// `rclick X Y [KEY...]` opens the menu there and, once it is up, presses
    /// the keys: `down return` chooses its first item. With no key, or if
    /// the keys leave it open, the menu closes again after two seconds, long
    /// enough for `--popup` to capture it. While a menu is up the app hears
    /// no further command.
    private func rightClick(_ arguments: [String]) {
        let keys = Array(arguments.dropFirst(2))
        schedule(after: 0.7) { keys.forEach(self.press) }
        // Only a menu that is still open is closed: the key would land on
        // whatever else is up by then.
        schedule(after: 2) { if RunLoop.main.currentMode == .eventTracking { self.press("escape") } }
        post([.rightMouseDown, .rightMouseUp], at: arguments, flags: [], clickCount: 1)
    }

    /// Runs `action` later even while a menu is being tracked.
    private func schedule(after seconds: TimeInterval, _ action: @escaping @MainActor () -> Void) {
        let timer = Timer(timeInterval: seconds, repeats: false) { _ in
            MainActor.assumeIsolated(action)
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    private func post(_ types: [NSEvent.EventType], at arguments: [String], flags: NSEvent.ModifierFlags, clickCount: Int) {
        guard arguments.count >= 2, let x = Double(arguments[0]), let y = Double(arguments[1]), let window, let target else { return }
        let onScreen = NSPoint(x: window.frame.minX + x, y: window.frame.maxY - y)
        let location = target.convertPoint(fromScreen: onScreen)
        for type in types {
            let isDown = type == .leftMouseDown || type == .rightMouseDown
            let event = NSEvent.mouseEvent(
                with: type, location: location, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: target.windowNumber, context: nil, eventNumber: 0, clickCount: clickCount, pressure: isDown ? 1 : 0
            )
            if let event { NSApp.postEvent(event, atStart: false) }
        }
    }

    // MARK: Keys

    private static let keys: [String: CGKeyCode] = [
        "return": 36, "tab": 48, "space": 49, "delete": 51, "escape": 53,
        "left": 123, "right": 124, "down": 125, "up": 126,
        "a": 0, "s": 1, "f": 3, "e": 14, "r": 15, "i": 34, "l": 37, "n": 45, ",": 43,
        "-": 27, "'": 39,
    ]

    /// `key delete`, `key cmd+s`, `key shift+down`, several separated by
    /// spaces. The event is made the way the system makes one, so the menu
    /// bar treats it as a key the user pressed.
    private func press(_ combo: String) {
        var parts = combo.split(separator: "+").map(String.init)
        guard let name = parts.popLast(), let code = Self.keys[name], let target else {
            return say("unknown key: \(combo)")
        }
        var flags: CGEventFlags = []
        if parts.contains("shift") { flags.insert(.maskShift) }
        if parts.contains("cmd") { flags.insert(.maskCommand) }
        for isDown in [true, false] {
            guard let made = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: isDown) else { continue }
            made.flags = flags
            guard let event = NSEvent(cgEvent: made), let placed = NSEvent.keyEvent(
                with: event.type, location: .zero, modifierFlags: event.modifierFlags, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: target.windowNumber, context: nil, characters: event.characters ?? "",
                charactersIgnoringModifiers: event.charactersIgnoringModifiers ?? "", isARepeat: false, keyCode: code
            ) else { continue }
            NSApp.postEvent(addressed(placed, from: event), atStart: false)
        }
    }

    /// The system's own event when it already names a window, the copy that
    /// names the window to act on otherwise.
    private func addressed(_ placed: NSEvent, from event: NSEvent) -> NSEvent {
        event.windowNumber == placed.windowNumber ? event : placed
    }

    // MARK: Screens the fixture never reaches

    private var gate: NSWindow?

    /// `gate connect|enrol|awaiting|unavailable` opens that screen of a Mac that is
    /// not let in, in a window larger than the main one so that `--shot`
    /// captures it; `gate close` closes it. Its buttons act on the fixture.
    private func showGate(_ name: String) {
        gate?.close()
        gate = nil
        let screen: AnyView
        switch name {
        case "connect": screen = AnyView(ConnectView())
        case "enrol": screen = AnyView(EnrolView())
        case "awaiting": screen = AnyView(AwaitingApprovalView())
        case "unavailable": screen = AnyView(UnavailableView(reason: "The request timed out."))
        default: return
        }
        let size = NSSize(width: Layout.windowWidth + 40, height: Layout.windowHeight + 40)
        let shown = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        shown.isReleasedWhenClosed = false
        shown.contentView = NSHostingView(
            rootView: screen
                .frame(width: size.width, height: size.height)
                .safeAreaInset(edge: .bottom) { if name != "connect", let address = model.address { AddressBar(address: address) } }
                .environment(model)
                .environment(state)
        )
        shown.center()
        shown.makeKeyAndOrderFront(nil)
        gate = shown
    }

    // MARK: What only a file dialog or the pasteboard could bring

    /// Offers made-up lines for import, as a picked file or a paste would.
    private func offerImport(pasted: Bool) {
        guard let scope = state.scope else { return }
        let lines = "OPENROUTER_API_KEY=made-up-1\nGMAIL_CLIENT_ID=made-up-2\nSENTRY_DSN=\"made-up-3\"\nRESEND_API_KEY=made-up-4, POSTHOG_KEY=made-up-5\n"
        do {
            if pasted {
                state.offerImport(try PendingImport(pasted: lines, mark: model.pasteboardMark), into: scope)
            } else {
                let file = FileManager.default.temporaryDirectory.appending(path: "made-up.env")
                try Data(lines.utf8).write(to: file)
                state.offerImport(try PendingImport(fileAt: file), into: scope)
            }
        } catch {
            say("import: \(error.localizedDescription)")
        }
    }
}
