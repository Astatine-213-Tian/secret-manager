import SwiftUI

/// A pane's header while what it names is being changed: the title is the
/// field its new name is typed into, where the title was.
struct NameHeader: View {
    let systemImage: String
    let tint: Color
    /// What the field is called where it cannot be seen.
    let label: String
    @Binding var name: String
    var prompt = ""
    var takesFocus = false
    var spelling: ((String) -> String)?

    var body: some View {
        HStack(spacing: Layout.spacing) {
            IconTile(systemImage: systemImage, tint: tint, size: Layout.headerTile)
            InputField(
                label, text: $name, prompt: prompt, takesFocus: takesFocus,
                height: Layout.titleFieldHeight, spelling: spelling
            )
                .font(.title2)
                .bold()
        }
    }
}
