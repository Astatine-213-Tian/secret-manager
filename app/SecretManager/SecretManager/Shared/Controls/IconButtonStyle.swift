import SwiftUI

struct IconButtonStyle: ButtonStyle {
    var isOn = false

    func makeBody(configuration: Configuration) -> some View {
        IconButtonFace(isOn: isOn, isPressed: configuration.isPressed) {
            configuration.label
        }
    }
}
