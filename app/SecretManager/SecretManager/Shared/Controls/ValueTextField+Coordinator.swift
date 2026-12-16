import AppKit

extension ValueTextField {
    /// Carries what is typed back to the view, and Return to `submit`.
    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var field: ValueTextField

        init(field: ValueTextField) {
            self.field = field
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let control = notification.object as? NSTextField else { return }
            field.text = control.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            switch commandSelector {
            case #selector(NSResponder.insertNewline(_:)):
                field.submit()
                return true
            case #selector(NSResponder.insertLineBreak(_:)), #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
                // A value is one line.
                return true
            case #selector(NSResponder.complete(_:)):
                // Completion asks the spelling service about the word typed.
                return true
            default:
                return false
            }
        }
    }
}
