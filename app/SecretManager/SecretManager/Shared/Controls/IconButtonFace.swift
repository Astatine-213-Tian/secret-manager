import SwiftUI

/// How an `IconButtonStyle` button is drawn: nothing behind the symbol until
/// the pointer is on it.
struct IconButtonFace<Label: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false
    let isOn: Bool
    let isPressed: Bool
    @ViewBuilder let label: Label

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Layout.controlRadius)
    }

    private var ink: AnyShapeStyle {
        if isOn { return AnyShapeStyle(.accentInk) }
        return isHovered && isEnabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary)
    }

    private var fill: Color {
        guard isEnabled else { return .clear }
        if isPressed { return Palette.controlPressed }
        return isHovered ? Palette.controlHover : .clear
    }

    var body: some View {
        label
            .fontWeight(.medium)
            .imageScale(.large)
            .foregroundStyle(ink)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: Layout.iconButton, height: Layout.iconButton)
            .background(fill, in: shape)
            .opacity(isEnabled ? 1 : Palette.disabledOpacity)
            .contentShape(shape)
            .onHover { isHovered = $0 }
    }
}
