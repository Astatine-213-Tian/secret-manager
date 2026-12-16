import SwiftUI

/// How an `ActionButtonStyle` button is drawn, with the pointer on it or
/// not.
struct ActionButtonFace<Label: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false
    let kind: ActionButtonStyle.Kind
    let isPressed: Bool
    @ViewBuilder let label: Label

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Layout.controlRadius)
    }

    private var ink: AnyShapeStyle {
        switch kind {
        case .primary, .danger: AnyShapeStyle(.white)
        case .secondary: AnyShapeStyle(.primary)
        case .destructive: AnyShapeStyle(.red)
        case .quiet: AnyShapeStyle(.accentInk)
        }
    }

    private var fill: AnyShapeStyle {
        switch kind {
        case .primary: AnyShapeStyle(Color.accentColor)
        case .danger: AnyShapeStyle(.red)
        case .secondary: AnyShapeStyle(Palette.controlFill)
        case .destructive: AnyShapeStyle(Color.red.opacity(0.12))
        case .quiet: AnyShapeStyle(.clear)
        }
    }

    /// A filled button lightens and darkens; the others take the text
    /// colour, thinned.
    private var wash: Color {
        guard isEnabled, isPressed || isHovered else { return .clear }
        switch kind {
        case .primary, .danger: return isPressed ? Palette.pressedWash : Palette.hoverWash
        case .secondary, .destructive, .quiet: return isPressed ? Palette.controlHover : Palette.controlFill
        }
    }

    var body: some View {
        label
            .fontWeight(.medium)
            .lineLimit(1)
            .foregroundStyle(ink)
            .padding(.horizontal, Layout.controlPadding)
            .frame(minHeight: Layout.controlHeight)
            .background(fill, in: shape)
            .overlay { shape.fill(wash) }
            .opacity(isEnabled ? 1 : Palette.disabledOpacity)
            .contentShape(shape)
            .onHover { isHovered = $0 }
    }
}
