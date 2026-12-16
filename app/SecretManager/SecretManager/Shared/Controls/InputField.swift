import SwiftUI

/// The app's own one-line text input.
struct InputField: View {
    let title: String
    @Binding var text: String
    var prompt: String
    var isMonospaced: Bool
    /// Whether the field has the keyboard as soon as it appears.
    var takesFocus: Bool
    var height: Double
    /// How what is typed is written, such as in capitals.
    var spelling: ((String) -> String)?

    @State private var selection: TextSelection?
    @FocusState private var isFocused: Bool

    init(
        _ title: String, text: Binding<String>, prompt: String = "", isMonospaced: Bool = false,
        takesFocus: Bool = false, height: Double = Layout.controlHeight, spelling: ((String) -> String)? = nil
    ) {
        self.title = title
        _text = text
        self.prompt = prompt
        self.isMonospaced = isMonospaced
        self.takesFocus = takesFocus
        self.height = height
        self.spelling = spelling
    }

    var body: some View {
        TextField(title, text: $text, selection: $selection, prompt: Text(prompt))
            .textFieldStyle(.plain)
            .labelsHidden()
            .monospaced(isMonospaced)
            .focused($isFocused)
            .fieldChrome(isFocused: isFocused, height: height)
            .onChange(of: text, respell)
            .onAppear {
                if takesFocus { isFocused = true }
            }
    }

    /// Writes what was typed in the field's spelling. That replaces the whole
    /// text, after which the system has the insertion point at its end, so it
    /// is put back: what comes after it is what typing left alone.
    private func respell(from old: String, to new: String) {
        guard let spelling else { return }
        let spelled = spelling(new)
        guard spelled != new else { return }
        let untouched = zip(old.reversed(), new.reversed()).prefix { $0 == $1 }.count
        text = spelled
        selection = TextSelection(insertionPoint: spelled.index(spelled.endIndex, offsetBy: -min(untouched, spelled.count)))
    }
}
