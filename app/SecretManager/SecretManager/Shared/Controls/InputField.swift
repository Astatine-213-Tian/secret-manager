import SwiftUI

/// The app's own one-line text input.
struct InputField: View {
    let title: String
    @Binding var text: String
    var prompt = ""
    var isMonospaced = false
    /// Whether the field has the keyboard as soon as it appears.
    var takesFocus = false
    @FocusState private var isFocused: Bool

    init(_ title: String, text: Binding<String>, prompt: String = "", isMonospaced: Bool = false, takesFocus: Bool = false) {
        self.title = title
        _text = text
        self.prompt = prompt
        self.isMonospaced = isMonospaced
        self.takesFocus = takesFocus
    }

    var body: some View {
        TextField(title, text: $text, prompt: Text(prompt))
            .textFieldStyle(.plain)
            .labelsHidden()
            .monospaced(isMonospaced)
            .focused($isFocused)
            .fieldChrome(isFocused: isFocused)
            .onAppear {
                if takesFocus { isFocused = true }
            }
    }
}
