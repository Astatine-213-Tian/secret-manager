@testable import SecretManagerCore

@MainActor
final class RecordingPasteboard: ValuePasteboard {
    private(set) var text: String?
    private(set) var isConcealed = false
    private var changeCount = 0

    var mark: Int { changeCount }

    func offerOnce(_ text: String) -> Int {
        self.text = text
        isConcealed = true
        changeCount += 1
        return changeCount
    }

    func write(_ text: String) {
        copyElsewhere(text)
    }

    func clear(ifUnchangedSince mark: Int) -> Bool {
        guard mark == changeCount else { return false }
        text = nil
        isConcealed = false
        changeCount += 1
        return true
    }

    /// Something else being copied, by the user or another app.
    func copyElsewhere(_ text: String) {
        self.text = text
        isConcealed = false
        changeCount += 1
    }
}
