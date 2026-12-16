import AppKit
import SwiftUI

/// The readable input for a value. It is AppKit's field, not SwiftUI's,
/// because only its own editor can keep the system from taking the selection
/// in plain: see `ValueFieldEditor`. Return does not reach `onSubmit` from
/// here; it calls `submit`.
struct ValueTextField: NSViewRepresentable {
    @Binding var text: String
    let prompt: String
    /// How the field takes the keyboard as it appears, if it does.
    let entry: ValueFieldEntry?
    @Binding var hasKeyboard: Bool
    /// Takes what Copy or Cut selects.
    let copy: (String) -> Void
    let submit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(field: self)
    }

    func makeNSView(context: Context) -> ValueControl {
        let control = ValueControl(frame: .zero)
        control.delegate = context.coordinator
        control.entry = entry
        control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return control
    }

    func updateNSView(_ control: ValueControl, context: Context) {
        context.coordinator.field = self
        control.placeholderString = prompt
        control.editor.copyValue = copy
        control.editor.keyboardChanged = { hasKeyboard = $0 }
        // Only a change from outside. Through the editor while there is one:
        // setting the field's own text would end the edit.
        guard control.stringValue != text else { return }
        if let editor = control.currentEditor() {
            editor.string = text
        } else {
            control.stringValue = text
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView control: ValueControl, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, let cell = control.cell else { return nil }
        let fitted = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)).height
        let tallest = ValueControl.lineHeight * Double(Layout.valueLines)
        return CGSize(width: width, height: min(max(fitted, ValueControl.lineHeight), tallest))
    }
}
