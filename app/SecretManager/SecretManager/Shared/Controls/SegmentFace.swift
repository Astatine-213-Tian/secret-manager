import SwiftUI

/// One option of a `SegmentedControl`. The chosen one sits on a raised tile
/// that slides to the next choice.
struct SegmentFace<Label: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false
    let isSelected: Bool
    let isPressed: Bool
    let namespace: Namespace.ID
    @ViewBuilder let label: Label

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Layout.controlRadius - Layout.segmentInset)
    }

    /// White on a light window; on a dark one, where white would glare, the
    /// text colour thinned.
    private var tile: Color {
        colorScheme == .dark ? Palette.controlPressed : .white
    }

    /// The space beside the label gives way before the label is cut short,
    /// so a narrow pane still names every option.
    private var margin: some View {
        Spacer(minLength: Layout.segmentMinPadding)
            .frame(maxWidth: Layout.controlPadding)
    }

    var body: some View {
        HStack(spacing: 0) {
            margin
            label
                .fontWeight(isSelected ? .semibold : .regular)
                .foregroundStyle(isSelected || isHovered ? .primary : .secondary)
                .lineLimit(1)
                .layoutPriority(1)
            margin
        }
        .frame(minHeight: Layout.controlHeight - Layout.segmentInset * 2)
        .background {
            if isSelected {
                shape
                    .fill(tile)
                    .shadow(color: .black.opacity(0.16), radius: 1.5, y: 0.5)
                    .matchedGeometryEffect(id: "choice", in: namespace)
            } else if isHovered || isPressed {
                shape.fill(isPressed ? Palette.controlHover : Palette.controlFill)
            }
        }
        .contentShape(shape)
        .onHover { isHovered = $0 }
    }
}
