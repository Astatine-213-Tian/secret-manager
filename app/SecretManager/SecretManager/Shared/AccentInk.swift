import SwiftUI

/// The accent as text or a glyph. The accent itself is dark enough to carry
/// white text, which leaves it dim on a dark window, so there it is
/// lightened.
struct AccentInk: ShapeStyle {
    private static let lightening = 0.42

    func resolve(in environment: EnvironmentValues) -> Color {
        environment.colorScheme == .dark ? Color.accentColor.mix(with: .white, by: Self.lightening) : .accentColor
    }
}

extension ShapeStyle where Self == AccentInk {
    static var accentInk: AccentInk { AccentInk() }
}
