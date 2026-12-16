/// Where a value the user copies out goes.
@MainActor
public protocol ValuePasteboard {
    /// The mark of the pasteboard's latest change.
    var mark: Int { get }

    /// Replaces the pasteboard's content with `text` for one paste: it is
    /// gone right after a program first reads it. Marked concealed, so
    /// clipboard managers skip it. Returns the mark of this change.
    func offerOnce(_ text: String) -> Int

    /// Replaces the pasteboard's content with text that is not secret, such
    /// as a Fingerprint.
    func write(_ text: String)

    /// Empties the pasteboard unless something else was copied after `mark`,
    /// and tells whether it did.
    @discardableResult
    func clear(ifUnchangedSince mark: Int) -> Bool
}
