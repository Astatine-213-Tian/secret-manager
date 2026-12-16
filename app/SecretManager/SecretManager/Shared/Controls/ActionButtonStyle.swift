import SwiftUI

/// The app's own button: a rounded rectangle whose colour says what pressing
/// it does.
struct ActionButtonStyle: ButtonStyle {
    enum Kind {
        /// What the pane or sheet is there to do.
        case primary
        case secondary
        /// Leads to a question about removing something.
        case destructive
        /// The answer to that question: removes it now.
        case danger
        /// Text alone, for an action beside a line of text.
        case quiet
    }

    let kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        ActionButtonFace(kind: kind, isPressed: configuration.isPressed) {
            configuration.label
        }
    }
}

extension ButtonStyle where Self == ActionButtonStyle {
    static var primary: ActionButtonStyle { ActionButtonStyle(kind: .primary) }
    static var secondary: ActionButtonStyle { ActionButtonStyle(kind: .secondary) }
    static var destructive: ActionButtonStyle { ActionButtonStyle(kind: .destructive) }
    static var danger: ActionButtonStyle { ActionButtonStyle(kind: .danger) }
    static var quiet: ActionButtonStyle { ActionButtonStyle(kind: .quiet) }
}
