import AppKit

/// The readable field for a value: wrapping, monospaced, and edited in a
/// `ValueFieldEditor`.
final class ValueControl: NSTextField {
    static let valueFont = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
    static let lineHeight = Double(NSLayoutManager().defaultLineHeight(for: valueFont))

    let editor = ValueFieldEditor.forValue()
    /// How the field takes the keyboard when it enters a window, if it does.
    var entry: ValueFieldEntry?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let cell = ValueCell(textCell: "")
        cell.isEditable = true
        cell.isBordered = false
        cell.drawsBackground = false
        cell.font = Self.valueFont
        cell.wraps = true
        cell.isScrollable = false
        // A value has no words to break between.
        cell.lineBreakMode = .byCharWrapping
        cell.usesSingleLineMode = false
        self.cell = cell
        focusRingType = .none
        maximumNumberOfLines = Layout.valueLines
        // The field hands both to its editor each time an edit starts.
        allowsWritingTools = false
        isAutomaticTextCompletionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("ValueControl is built in code")
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        // Leaving ends the edit in the middle of a view update, when the
        // view that owns the field must not be written to.
        if newWindow == nil { editor.keyboardChanged = { _ in } }
        super.viewWillMove(toWindow: newWindow)
    }

    // At rest the field has no editor to refuse these. A right-click needs
    // nothing here: the field starts an edit and shows its editor's menu.

    override func quickLook(with event: NSEvent) {}

    override func quickLookPreviewItems(_ sender: Any?) {}

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, let entry else { return }
        self.entry = nil
        // After the window has placed the field: the editor takes the
        // field's frame as it starts.
        Task { takeKeyboard(entry) }
    }

    private func takeKeyboard(_ entry: ValueFieldEntry) {
        guard let window, window.makeFirstResponder(self) else { return }
        if entry == .atEnd, let editor = currentEditor() {
            editor.selectedRange = NSRange(location: editor.string.utf16.count, length: 0)
        }
    }
}
