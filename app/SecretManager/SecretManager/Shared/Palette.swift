import SwiftUI

/// The fills the app's own controls are drawn in. Each is the text colour
/// thinned out, so it sits on a card, a sheet or the window alike, light or
/// dark.
enum Palette {
    static let controlFill = Color.primary.opacity(0.07)
    static let controlHover = Color.primary.opacity(0.12)
    static let controlPressed = Color.primary.opacity(0.18)
    static let fieldFill = Color.primary.opacity(0.045)
    static let hairline = Color.primary.opacity(0.12)
    /// Laid over a filled button while the pointer is on it, and while it is
    /// held down.
    static let hoverWash = Color.white.opacity(0.12)
    static let pressedWash = Color.black.opacity(0.16)
    static let disabledOpacity = 0.4
    /// How much of the accent lies behind the row a key will open.
    static let chosenWash = 0.16
}
