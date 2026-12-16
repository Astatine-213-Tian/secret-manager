import SecretManagerCore
import SwiftUI

/// The unlocked window: where the Secrets are, which there are, and the one
/// being looked at.
struct MainView: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window

    var body: some View {
        @Bindable var window = window
        NavigationSplitView {
            SidebarView()
                // Before the width: set after it, the toggle's removal has
                // a first launch open the sidebar narrower than its least.
                .toolbar(removing: .sidebarToggle)
                .navigationSplitViewColumnWidth(min: Layout.sidebarWidth, ideal: Layout.sidebarWidth)
        } content: {
            Group {
                switch window.sidebar {
                case .scope(let scope): SecretList(scope: scope)
                case .devices: DeviceList()
                case nil: ContentUnavailableView("Nothing Selected", systemImage: "sidebar.left")
                }
            }
            .navigationSplitViewColumnWidth(min: Layout.listMinWidth, ideal: Layout.listWidth, max: Layout.listMaxWidth)
        } detail: {
            Group {
                switch window.sidebar {
                case .scope: SecretPane()
                case .devices: DevicePane()
                case nil: Color.clear
                }
            }
            .navigationSplitViewColumnWidth(min: Layout.detailMinWidth, ideal: Layout.detailColumnWidth)
        }
        .sheet(item: $window.sheet, content: WindowSheetView.init)
        .task { openFirstProject() }
    }

    /// Global holds few Secrets or none; the window opens where they are.
    private func openFirstProject() {
        if model.secrets(in: .global).isEmpty, let project = model.projects.first {
            window.sidebar = .scope(.project(project))
        }
    }
}
