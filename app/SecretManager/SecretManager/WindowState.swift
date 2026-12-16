import Observation
import SecretManagerCore

/// What the unlocked window shows: which list, which rows of it, whether the
/// Secret or device picked is being changed, and the sheet that is up. It lives beside
/// the model so that the menu bar can reach it.
@MainActor
@Observable
final class WindowState {
    /// The sidebar's row. Another row starts with nothing picked.
    var sidebar: SidebarItem? = .scope(.global) {
        didSet {
            guard sidebar != oldValue else { return }
            secrets = []
            device = nil
        }
    }

    /// The rows picked in the list. Picking others ends an edit, and drops
    /// what was typed into it.
    var secrets: Set<Secret.ID> = [] {
        didSet {
            if secrets != oldValue { isEditing = false }
        }
    }

    /// A Secret the window picked by itself, for the list to scroll to. One
    /// the user clicked is in sight already.
    var revealed: Secret.ID?
    /// The row picked under Devices. Picking another ends an edit, as it does
    /// for Secrets.
    var device: Device.ID? {
        didSet {
            if device != oldValue { isEditing = false }
        }
    }

    /// Whether the one Secret or the device picked is being changed.
    var isEditing = false
    /// Counts the edits started, so that an answer which comes late can tell
    /// whether its edit is still the one in the window.
    @ObservationIgnored private(set) var edits = 0
    var sheet: WindowSheet?
    var isEditingAddress = false

    /// Whether nothing is up over the window. The menu bar's shortcuts work
    /// while a sheet is up, so what they start asks first: a second sheet
    /// would take the place of the first, with what was typed into it.
    var isIdle: Bool {
        sheet == nil && !isEditingAddress
    }

    /// The Scope whose Secrets are listed.
    var scope: Scope? {
        if case .scope(let scope) = sidebar { scope } else { nil }
    }

    func addSecret() {
        if isIdle, let scope { sheet = .newSecret(scope) }
    }

    func addProject() {
        if isIdle { sheet = .newProject }
    }

    /// Asks for a file or pasted lines to import.
    func importSecrets() {
        if isIdle, let scope { sheet = .importing(nil, into: scope) }
    }

    /// Asks before storing lines that were dropped or pasted on the list.
    func offerImport(_ pending: PendingImport, into scope: Scope) {
        if isIdle { sheet = .importing(pending, into: scope) }
    }

    func edit() {
        guard isIdle, !isEditing, secrets.count == 1 || device != nil else { return }
        edits += 1
        isEditing = true
    }

    /// Whether the edit that was the `edit`th is still in the window.
    func shows(edit: Int) -> Bool {
        isEditing && edits == edit
    }

    func search() {
        if isIdle { sheet = .search }
    }

    /// Goes to what a search found: a Scope's list, or a Secret in its list.
    func open(_ hit: SearchHit) {
        sheet = nil
        switch hit {
        case .scope(let scope):
            sidebar = .scope(scope)
        case .secret(let secret):
            sidebar = .scope(secret.scope)
            reveal(secret.id)
        }
    }

    /// Picks a Secret of the list that is up, and has the list scroll to it.
    func reveal(_ id: Secret.ID) {
        secrets = [id]
        revealed = id
    }

    func editAddress() {
        if isIdle { isEditingAddress = true }
    }

    func confirmDelete(_ secrets: [Secret]) {
        if isIdle, !secrets.isEmpty { sheet = .deleteSecrets(secrets) }
    }

    func confirmDelete(project: String) {
        if isIdle { sheet = .deleteProject(project) }
    }

    func confirmRemoval(of device: Device) {
        if isIdle { sheet = .removeDevice(device) }
    }

    /// Back to how the window opens. Nothing of a locked app stays up.
    func close() {
        sheet = nil
        sidebar = .scope(.global)
        secrets = []
        revealed = nil
        isEditing = false
    }
}
