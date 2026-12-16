import SecretManagerCore
import SwiftUI

/// The Secrets of one Scope, as the window's middle column.
struct SecretList: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    let scope: Scope

    @State private var isDropTargeted = false
    @FocusState private var hasKeyboard: Bool

    private var secrets: [Secret] { model.secrets(in: scope) }

    var body: some View {
        @Bindable var window = window
        ScrollViewReader { proxy in
            List(secrets, selection: $window.secrets) { secret in
                SecretRow(secret: secret, note: model.overrideNote(for: secret), isSelected: window.secrets.contains(secret.id))
            }
            .contextMenu(forSelectionType: Secret.ID.self) { ids in
                SecretMenu(secrets: model.secrets(ids), perform: perform)
            } primaryAction: { ids in
                edit(ids)
            }
            .onDeleteCommand(perform: confirmDeleteSelected)
            .onPasteCommand(of: PendingImport.pastedTypes, perform: paste)
            .focused($hasKeyboard)
            // The field of an edit, or of the search, had the keyboard and
            // is gone: the arrow keys and Delete are the list's again.
            .onChange(of: window.isEditing) {
                if !window.isEditing { hasKeyboard = true }
            }
            .onChange(of: window.sheet?.id) { closed, _ in
                if closed == WindowSheet.search.id, !window.isEditing { hasKeyboard = true }
            }
            // A Secret that a search found, or a new one, may be out of
            // sight. After the list has its rows.
            .task(id: window.revealed) {
                guard let id = window.revealed else { return }
                proxy.scrollTo(id)
                window.revealed = nil
            }
        }
        .overlay {
            if secrets.isEmpty {
                ContentUnavailableView {
                    Label("No Secrets in \(scope.title)", systemImage: "key")
                } description: {
                    Text("Add one, or bring the lines of a .env file.")
                } actions: {
                    Button("New Secret", action: window.addSecret)
                        .buttonStyle(.primary)
                    Button("Import…", action: window.importSecrets)
                        .buttonStyle(.secondary)
                }
            }
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: Layout.cornerRadius)
                    .strokeBorder(.tint, lineWidth: Layout.dropBorderWidth)
            }
        }
        .dropDestination(for: URL.self, action: drop, isTargeted: setDropTargeted)
        .navigationTitle(scope.title)
        .navigationSubtitle("^[\(secrets.count) Secret](inflect: true)")
        .toolbar {
            ToolbarItem {
                IconButton("Import Secrets from a file or from copied lines", systemImage: "square.and.arrow.down", action: window.importSecrets)
                    .accessibilityLabel("Import Secrets")
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarItem {
                IconButton("New Secret", systemImage: "plus", action: window.addSecret)
            }
            .sharedBackgroundVisibility(.hidden)
        }
    }

    private func perform(_ action: SecretMenu.Action) {
        switch action {
        case .add: window.addSecret()
        case .importSecrets: window.importSecrets()
        case .edit(let secret): edit([secret.id])
        case .copyValue(let secret): copyValue(of: secret)
        case .delete(let secrets): window.confirmDelete(secrets)
        }
    }

    private func edit(_ ids: Set<Secret.ID>) {
        guard ids.count == 1 else { return }
        window.secrets = ids
        window.edit()
    }

    private func copyValue(of secret: Secret) {
        Task {
            await model.attempt { try await model.copyValue(of: secret) }
        }
    }

    private func confirmDeleteSelected() {
        window.confirmDelete(model.secrets(window.secrets))
    }

    private func setDropTargeted(_ targeted: Bool) {
        isDropTargeted = targeted
    }

    private func drop(_ urls: [URL], at _: CGPoint) -> Bool {
        guard let url = urls.first, url.isFileURL else { return false }
        do {
            window.offerImport(try PendingImport(fileAt: url), into: scope)
        } catch {
            model.notice = error.localizedDescription
        }
        return true
    }

    private func paste(_ providers: [NSItemProvider]) {
        let mark = model.pasteboardMark
        Task {
            do {
                // The app may have locked while the text was on its way.
                guard let pending = try await PendingImport.pasted(providers, mark: mark), model.phase == .unlocked else { return }
                window.offerImport(pending, into: scope)
            } catch {
                model.notice = error.localizedDescription
            }
        }
    }
}
