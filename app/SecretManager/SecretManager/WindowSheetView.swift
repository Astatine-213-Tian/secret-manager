import SwiftUI

struct WindowSheetView: View {
    let sheet: WindowSheet

    var body: some View {
        switch sheet {
        case .newSecret(let scope): NewSecretSheet(scope: scope)
        case .importing(let pending, let scope): ImportSheet(pending: pending, scope: scope)
        case .newProject: NewProjectSheet()
        case .renameProject(let project): RenameProjectSheet(project: project)
        case .approveDevice: ApproveDeviceSheet()
        case .deleteSecrets(let secrets): DeleteSecretsSheet(secrets: secrets)
        case .deleteProject(let project): DeleteProjectSheet(project: project)
        case .removeDevice(let device): RemoveDeviceSheet(device: device)
        case .search: SearchSheet()
        }
    }
}
