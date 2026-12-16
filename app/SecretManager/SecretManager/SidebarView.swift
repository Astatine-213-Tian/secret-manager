import SecretManagerCore
import SwiftUI

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window

    var body: some View {
        @Bindable var window = window
        List(selection: $window.sidebar) {
            Section("Secrets") {
                Label("Global", systemImage: "globe")
                    .badge(model.secrets(in: .global).count)
                    .tag(SidebarItem.scope(.global))
            }
            Section("Projects") {
                ForEach(model.projects, id: \.self) { project in
                    Label(project, systemImage: "folder")
                        .badge(model.secrets(in: .project(project)).count)
                        .tag(SidebarItem.scope(.project(project)))
                        .contextMenu {
                            Button("Rename…") { rename(project) }
                            Divider()
                            Button("Delete…", role: .destructive) { window.confirmDelete(project: project) }
                        }
                }
                Button("New Project…", systemImage: "plus", action: window.addProject)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
            Section("Access") {
                Label("Devices", systemImage: "laptopcomputer")
                    .badge(model.devices.count)
                    .tag(SidebarItem.devices)
            }
        }
        .safeAreaInset(edge: .top) {
            SearchPill()
                .padding(.horizontal, Layout.spacing)
                .padding(.bottom, Layout.rowPadding)
        }
        .safeAreaInset(edge: .bottom) {
            SidebarFooter()
        }
    }

    private func rename(_ project: String) {
        if window.isIdle { window.sheet = .renameProject(project) }
    }
}
