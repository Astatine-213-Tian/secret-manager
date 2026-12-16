import Foundation
import Security

/// The secret an Enrolled Device proves itself with: 32 random bytes. It
/// describes itself as redacted, so it cannot be printed or logged by
/// accident.
public struct DeviceCredential: Sendable, Equatable {
    public static let byteCount = 32

    let bytes: Data

    public init?(bytes: Data) {
        guard bytes.count == Self.byteCount else { return nil }
        self.bytes = bytes
    }

    /// A new credential from the system's random generator, or nil when the
    /// generator fails.
    public static func generate() -> DeviceCredential? {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return nil }
        return DeviceCredential(bytes: Data(bytes))
    }

    public var fingerprint: Fingerprint { Fingerprint(of: bytes) }

    var authorization: String { "Bearer " + bytes.hex }
}

extension DeviceCredential: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "DeviceCredential(redacted)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
}
