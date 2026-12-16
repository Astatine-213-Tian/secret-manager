import AppKit

/// The text view a readable value is edited in. The system's own would give
/// the selection away in plain: to Copy and Cut, a drag, the Services and
/// Share menus and Look Up. This one hands it to `copyValue` and to nothing
/// else.
final class ValueFieldEditor: NSTextView {
    /// Takes what Copy or Cut selects.
    var copyValue: (String) -> Void = { _ in }
    /// Told when the editor takes the keyboard and when it gives it up. The
    /// field cannot tell: a right-click starts an edit without asking it.
    var keyboardChanged: (Bool) -> Void = { _ in }

    /// An editor for a value: plain text that nothing rewords, completes or
    /// learns from.
    static func forValue() -> ValueFieldEditor {
        let editor = ValueFieldEditor(frame: .zero)
        editor.isFieldEditor = true
        editor.isRichText = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticTextCompletionEnabled = false
        editor.isAutomaticDataDetectionEnabled = false
        editor.isAutomaticLinkDetectionEnabled = false
        editor.isContinuousSpellCheckingEnabled = false
        editor.isGrammarCheckingEnabled = false
        editor.smartInsertDeleteEnabled = false
        editor.writingToolsBehavior = .none
        editor.inlinePredictionType = .no
        editor.mathExpressionCompletionType = .no
        return editor
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { keyboardChanged(true) }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { keyboardChanged(false) }
        return resigned
    }

    // MARK: Nothing leaves in plain

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        []
    }

    override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        false
    }

    override func dragSelection(with event: NSEvent, offset mouseOffset: NSSize, slideBack: Bool) -> Bool {
        false
    }

    /// A Service may still put text in; none is sent the selection.
    override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?) -> Any? {
        sendType == nil ? super.validRequestor(forSendType: nil, returnType: returnType) : nil
    }

    override func quickLook(with event: NSEvent) {}

    override func quickLookPreviewItems(_ sender: Any?) {}

    /// The system's menu for text adds Share, Look Up, Translate and a web
    /// search of the selection.
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: "Cut", action: #selector(cut(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Copy", action: #selector(copy(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Paste", action: #selector(paste(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Select All", action: #selector(selectAll(_:)), keyEquivalent: "")
        return menu
    }

    // MARK: Nothing stays behind

    // The system's own keep what they delete for Control-Y, which would
    // bring a value back into another field after its edit, or after a lock.

    override func deleteToBeginningOfLine(_ sender: Any?) {
        moveToBeginningOfLineAndModifySelection(sender)
        delete(sender)
    }

    override func deleteToEndOfLine(_ sender: Any?) {
        moveToEndOfLineAndModifySelection(sender)
        delete(sender)
    }

    override func deleteToBeginningOfParagraph(_ sender: Any?) {
        moveToBeginningOfParagraphAndModifySelection(sender)
        delete(sender)
    }

    override func deleteToEndOfParagraph(_ sender: Any?) {
        moveToEndOfParagraphAndModifySelection(sender)
        delete(sender)
    }

    // MARK: One line

    /// A value is one line; a paste, a drop or dictation may bring more.
    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        guard let replacementString, replacementString.contains(where: \.isNewline) else {
            return super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
        }
        insertText(replacementString.filter { !$0.isNewline }, replacementRange: affectedCharRange)
        return false
    }

    // MARK: Copy and Cut

    override func copy(_ sender: Any?) {
        copySelection()
    }

    override func cut(_ sender: Any?) {
        if copySelection() {
            insertText("", replacementRange: selectedRange())
        }
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(copy(_:)), #selector(cut(_:)): selectedRange().length > 0
        default: super.validateUserInterfaceItem(item)
        }
    }

    @discardableResult
    private func copySelection() -> Bool {
        let range = selectedRange()
        guard range.length > 0 else { return false }
        copyValue((string as NSString).substring(with: range))
        return true
    }
}
