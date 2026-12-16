import SecretManagerCore
import SwiftUI

/// The menu bar's own items. None is disabled by what the window shows: the
/// menu bar learns of such a change only as a menu opens, so a shortcut
/// pressed before then would be refused. Each action checks instead.
struct AppCommands: Commands {
    let model: AppModel
    let window: WindowState
    let checkForUpdates: (() -> Void)?

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            if let checkForUpdates {
                Button("Check for Updates…", action: checkForUpdates)
            }
        }
        CommandGroup(replacing: .appSettings) {
            Button("Service Address…", action: editAddress)
                .keyboardShortcut(",")
        }
        CommandGroup(replacing: .newItem) {
            Button("New Secret…", action: addSecret)
                .keyboardShortcut("n")
            Button("New Project…", action: addProject)
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Import Secrets…", action: importSecrets)
                .keyboardShortcut("i")
            Divider()
            Button("Edit Selection", action: edit)
                .keyboardShortcut("e")
            Divider()
            Button("Lock", action: model.lock)
                .keyboardShortcut("l")
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Search…", action: search)
                .keyboardShortcut("f")
        }
        SidebarCommands()
        CommandGroup(after: .toolbar) {
            Button("Refresh", action: refresh)
                .keyboardShortcut("r")
        }
    }

    private var isUnlocked: Bool { model.phase == .unlocked }

    private func editAddress() {
        window.editAddress()
    }

    private func addSecret() {
        if isUnlocked { window.addSecret() }
    }

    private func addProject() {
        if isUnlocked { window.addProject() }
    }

    private func importSecrets() {
        if isUnlocked { window.importSecrets() }
    }

    private func edit() {
        if isUnlocked { window.edit() }
    }

    private func search() {
        if isUnlocked { window.search() }
    }

    private func refresh() {
        Task { await model.refresh() }
    }
}
