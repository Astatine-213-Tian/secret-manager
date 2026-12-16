import SecretManagerCore

enum WindowSheet: Identifiable {
    case newSecret(Scope)
    /// With no lines read yet, the sheet first asks for them.
    case importing(PendingImport?, into: Scope)
    case newProject
    case renameProject(String)
    case approveDevice
    case deleteSecrets([Secret])
    case deleteProject(String)
    case removeDevice(Device)
    case search

    var id: String {
        switch self {
        case .newSecret(let scope): "new-secret/\(scope.title)"
        case .importing(let pending, let scope): "import/\(scope.title)/\(pending?.id.uuidString ?? "")"
        case .newProject: "new-project"
        case .renameProject(let project): "rename-project/\(project)"
        case .approveDevice: "approve-device"
        case .deleteSecrets(let secrets): "delete-secrets/\(secrets.map(\.name).joined(separator: ","))"
        case .deleteProject(let project): "delete-project/\(project)"
        case .removeDevice(let device): "remove-device/\(device.id)"
        case .search: "search"
        }
    }
}
