import SecretManagerCore
import SwiftUI

/// The input for a value: readable or as dots, at the press of its own
/// button. Readable, it is the app's own field, whose Copy goes the way
/// every copied value goes; as dots it is the system's, which gives nothing
/// away.
struct SecretField: View {
    @Environment(AppModel.self) private var model
    @Binding var text: String
    var prompt = ""
    /// What Return does in the readable field, which does not reach
    /// `onSubmit` by itself.
    var submit: () -> Void = {}
    @State private var isRevealed: Bool
    /// How the readable field takes the keyboard as it appears, if it does.
    @State private var entry: ValueFieldEntry?
    @State private var readableHasKeyboard = false
    @FocusState private var dotsHaveKeyboard: Bool

    /// - Parameter takesFocus: Whether a field that opens readable takes the
    ///   keyboard, with the whole value selected for a paste to replace.
    init(
        text: Binding<String>, prompt: String = "", isRevealed: Bool, takesFocus: Bool = false,
        submit: @escaping () -> Void = {}
    ) {
        _text = text
        self.prompt = prompt
        self.submit = submit
        _isRevealed = State(initialValue: isRevealed)
        _entry = State(initialValue: isRevealed && takesFocus ? .selectingAll : nil)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Group {
                if isRevealed {
                    ValueTextField(
                        text: $text, prompt: prompt, entry: entry, hasKeyboard: $readableHasKeyboard,
                        copy: copy, submit: submit
                    )
                    .accessibilityLabel("Value")
                } else {
                    SecureField("Value", text: $text, prompt: Text(prompt))
                        .textFieldStyle(.plain)
                        .labelsHidden()
                        .monospaced()
                        .focused($dotsHaveKeyboard)
                }
            }
            .padding(.vertical, Layout.fieldLinePadding)
            IconButton(isRevealed ? "Hide Value" : "Show Value", systemImage: isRevealed ? "eye.slash" : "eye", action: toggle)
                .padding(.vertical, Layout.fieldButtonInset)
        }
        .fieldChrome(isFocused: readableHasKeyboard || dotsHaveKeyboard, trailingPadding: Layout.fieldButtonInset)
        .onChange(of: text, keepToOneLine)
    }

    /// Shown, the value takes the keyboard with the caret at its end, to go
    /// on typing. Hidden, it waits for a click: a field that takes the
    /// keyboard by itself selects all of it, and the next key would replace
    /// a value the user cannot see.
    private func toggle() {
        isRevealed.toggle()
        readableHasKeyboard = false
        entry = isRevealed ? .atEnd : nil
    }

    private func copy(_ selected: String) {
        model.copy(SecretValue(selected))
    }

    /// A value is one line; a paste may bring more.
    private func keepToOneLine() {
        if text.contains(where: \.isNewline) {
            text.removeAll(where: \.isNewline)
        }
    }
}
