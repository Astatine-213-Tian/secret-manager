import SwiftUI

struct SegmentStyle: ButtonStyle {
    let isSelected: Bool
    let namespace: Namespace.ID

    func makeBody(configuration: Configuration) -> some View {
        SegmentFace(isSelected: isSelected, isPressed: configuration.isPressed, namespace: namespace) {
            configuration.label
        }
    }
}
