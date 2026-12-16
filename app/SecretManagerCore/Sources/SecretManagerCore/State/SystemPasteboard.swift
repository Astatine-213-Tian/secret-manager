import AppKit

/// The Mac's pasteboard as the place copied values go.
@MainActor
public final class SystemPasteboard: ValuePasteboard {
    /// The marker clipboard managers honour by not recording an item
    /// (nspasteboard.org). AppKit has no constant for it.
    static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

    /// How long a value stays after its first read: one paste may read it
    /// more than once.
    private static let pasteDuration = Duration.milliseconds(500)

    private let pasteboard: NSPasteboard
    /// AppKit does not keep the provider of a value that waits to be read.
    private var offer: OneTimeValue?

    public init(_ pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    public var mark: Int { pasteboard.changeCount }

    public func offerOnce(_ text: String) -> Int {
        let mark = pasteboard.clearContents()
        let offer = OneTimeValue(text) { [weak self] in
            Task { @MainActor in
                try? await Task.sleep(for: Self.pasteDuration)
                self?.clear(ifUnchangedSince: mark)
            }
        }
        let item = NSPasteboardItem()
        item.setDataProvider(offer, forTypes: [.string])
        item.setString("", forType: Self.concealedType)
        pasteboard.writeObjects([item])
        self.offer = offer
        return mark
    }

    @discardableResult
    public func clear(ifUnchangedSince mark: Int) -> Bool {
        guard pasteboard.changeCount == mark else { return false }
        pasteboard.clearContents()
        offer = nil
        return true
    }

    public func write(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        offer = nil
    }
}

/// A value that reaches the pasteboard only when a program reads it. AppKit
/// may ask for it on any thread.
private final class OneTimeValue: NSObject, NSPasteboardItemDataProvider, Sendable {
    private let text: String
    private let wasRead: @Sendable () -> Void

    init(_ text: String, wasRead: @escaping @Sendable () -> Void) {
        self.text = text
        self.wasRead = wasRead
    }

    func pasteboard(_: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        item.setString(text, forType: type)
        wasRead()
    }
}
