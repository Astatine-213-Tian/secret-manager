import SwiftUI

/// The frame of the app's own input: a filled rounded rectangle whose edge
/// takes the accent while the field has the keyboard.
struct FieldChrome: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast
    let isFocused: Bool
    /// Less on the side that holds a button of the field's own.
    var trailingPadding = Layout.fieldPadding
    var height = Layout.controlHeight

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Layout.controlRadius)
    }

    private var edge: AnyShapeStyle {
        if isFocused { return AnyShapeStyle(.tint) }
        return contrast == .increased ? AnyShapeStyle(.secondary) : AnyShapeStyle(Palette.hairline)
    }

    func body(content: Content) -> some View {
        content
            .padding(.leading, Layout.fieldPadding)
            .padding(.trailing, trailingPadding)
            .frame(minHeight: height)
            .background(Palette.fieldFill, in: shape)
            .overlay {
                shape.strokeBorder(edge, lineWidth: isFocused ? Layout.focusWidth : 1)
            }
            .background {
                shape
                    .stroke(.tint.opacity(isFocused ? Layout.focusGlow : 0), lineWidth: Layout.focusWidth * 4)
            }
    }
}

extension View {
    func fieldChrome(
        isFocused: Bool, trailingPadding: Double = Layout.fieldPadding, height: Double = Layout.controlHeight
    ) -> some View {
        modifier(FieldChrome(isFocused: isFocused, trailingPadding: trailingPadding, height: height))
    }
}
