import AppKit

/// The cell of a `ValueControl`, there to say which text view edits the
/// value. It holds nothing of its own: AppKit copies a cell bit for bit.
final class ValueCell: NSTextFieldCell {
    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        (controlView as? ValueControl)?.editor
    }
}
