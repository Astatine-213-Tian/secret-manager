import SwiftUI

/// How a `SearchRowStyle` button is drawn: the accent behind the row Return
/// opens, a lighter fill under the pointer.
struct SearchRowFace<Label: View>: View {
    @State private var isHovered = false
    let isChosen: Bool
    let isFilled: Bool
    let isPressed: Bool
    @ViewBuilder let label: Label

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Layout.controlRadius)
    }

    private var fill: AnyShapeStyle {
        if isChosen { return AnyShapeStyle(.tint.opacity(Palette.chosenWash)) }
        if isPressed { return AnyShapeStyle(Palette.controlPressed) }
        if isHovered { return AnyShapeStyle(Palette.controlHover) }
        return AnyShapeStyle(isFilled ? Palette.controlFill : .clear)
    }

    var body: some View {
        label
            .padding(.horizontal, Layout.fieldPadding)
            .frame(maxWidth: .infinity, minHeight: isFilled ? Layout.controlHeight : Layout.searchRow, alignment: .leading)
            .background(fill, in: shape)
            .contentShape(shape)
            .onHover { isHovered = $0 }
    }
}
