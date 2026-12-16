import SwiftUI

/// A row to press in the search, and the sidebar's way into it.
struct SearchRowStyle: ButtonStyle {
    /// Whether Return opens this row.
    var isChosen = false
    /// Whether the row shows as a control before the pointer is on it.
    var isFilled = false

    func makeBody(configuration: Configuration) -> some View {
        SearchRowFace(isChosen: isChosen, isFilled: isFilled, isPressed: configuration.isPressed) {
            configuration.label
        }
    }
}
