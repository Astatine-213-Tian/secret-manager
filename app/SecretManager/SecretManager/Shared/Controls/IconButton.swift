import SwiftUI

/// A button that is its symbol alone. Its title is what a pointer resting on
/// it shows and what VoiceOver reads.
struct IconButton: View {
    let title: String
    let systemImage: String
    /// Whether what the button switches is on.
    var isOn = false
    let action: () -> Void

    init(_ title: String, systemImage: String, isOn: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.isOn = isOn
        self.action = action
    }

    var body: some View {
        Button(title, systemImage: systemImage, action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(IconButtonStyle(isOn: isOn))
            .help(title)
    }
}
