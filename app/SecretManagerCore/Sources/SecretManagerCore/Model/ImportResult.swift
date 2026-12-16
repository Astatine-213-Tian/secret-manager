/// The names an import created, and those whose value it replaced.
public struct ImportResult: Decodable, Equatable, Sendable {
    public let added: [String]
    public let updated: [String]
}
