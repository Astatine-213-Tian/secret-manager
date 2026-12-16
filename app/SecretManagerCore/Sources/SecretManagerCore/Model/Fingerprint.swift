import CryptoKit
import Foundation

/// The public name of a Device Credential: the SHA-256 of its bytes, as 64
/// lower-case hexadecimal characters.
public struct Fingerprint: Hashable, Sendable, CustomStringConvertible {
    public let hex: String

    init(of credentialBytes: Data) {
        hex = SHA256.hash(data: credentialBytes).hex
    }

    /// Reads a fingerprint as a person copies it: either case, with spaces,
    /// colons or hyphens between groups.
    public init?(_ text: String) {
        let compact = text.lowercased().filter { !$0.isWhitespace && $0 != ":" && $0 != "-" }
        guard compact.count == 64, compact.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        hex = compact
    }

    public var description: String { hex }
}

extension Fingerprint: Decodable {
    public init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let fingerprint = Fingerprint(text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not a fingerprint"))
        }
        self = fingerprint
    }
}
