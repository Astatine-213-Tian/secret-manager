import SwiftUI

extension View {
    /// Keeps the list's toolbar buttons over the list. A detail pane with
    /// nothing of its own in the toolbar would let them slide to the
    /// window's far edge; what the pane does add lands at that edge.
    func paneToolbar() -> some View {
        toolbar {
            ToolbarSpacer(.flexible)
        }
    }
}
