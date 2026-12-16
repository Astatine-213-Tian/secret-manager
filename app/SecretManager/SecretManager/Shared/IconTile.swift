import SwiftUI

/// A symbol on a rounded square of colour: what a row or a pane is about.
struct IconTile: View {
    let systemImage: String
    let tint: Color
    var size = Layout.rowTile

    var body: some View {
        Image(systemName: systemImage)
            .resizable()
            .scaledToFit()
            .bold()
            .foregroundStyle(.white)
            .frame(width: size * Layout.tileGlyph, height: size * Layout.tileGlyph)
            .frame(width: size, height: size)
            .background(tint.gradient, in: .rect(cornerRadius: size * Layout.tileRounding))
            .accessibilityHidden(true)
    }
}
