import SwiftUI

/// A Secret's value while it is being changed: in view, with the keyboard
/// on it, as soon as it has been fetched.
struct ValueEditor: View {
    @Binding var text: String
    let isLoading: Bool
    let submit: () -> Void

    var body: some View {
        Card {
            CardRow("value") {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .frame(height: Layout.controlHeight)
                } else {
                    SecretField(text: $text, prompt: "One line", isRevealed: true, takesFocus: true, submit: submit)
                    if text.isEmpty {
                        FieldNote(problem: "A Secret has a value. To be rid of it, delete the Secret.")
                    }
                }
            }
        }
    }
}
