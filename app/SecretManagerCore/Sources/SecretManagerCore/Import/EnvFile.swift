import Foundation

/// `NAME=value` entries being imported, from a file or pasted: unquoted,
/// blank lines and lines starting with # skipped, and no name twice. A line
/// may hold several, parted by commas; the service, which reads one entry
/// per line, is sent them that way.
public struct EnvFile: Sendable {
    public struct Entry: Identifiable, Sendable {
        public let name: String
        let value: SecretValue
        /// The entry before this one on its line, where a comma parted them.
        /// Values are not shown, so this is how a review shows the split.
        public let follows: String?

        public var id: String { name }

        /// Whether the value starts and ends with the same quote. The quotes
        /// are stored as part of the value.
        public var isQuoted: Bool {
            guard value.text.count >= 2, let first = value.text.first else { return false }
            return (first == "\"" || first == "'") && value.text.last == first
        }
    }

    public static let maxBytes = 1 << 20
    static let maxNameBytes = 128
    static let maxValueBytes = 64 << 10

    public let entries: [Entry]

    public init(parsing text: String) throws(EnvFileError) {
        guard text.utf8.count <= Self.maxBytes else { throw .tooLarge }
        var entries: [Entry] = []
        var seen: Set<String> = []
        // Scalars, not characters: a character can hold "\r\n" together, or
        // an "=" with a combining mark, and the service splits on bytes.
        for (index, rawLine) in text.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let line = rawLine.last == "\r" ? rawLine.dropLast() : rawLine
            guard let first = line.first(where: { !Self.isBlank($0) }), first != "#" else { continue }
            let number = index + 1
            var before: String?
            for piece in Self.pieces(of: line) {
                guard let equals = piece.firstIndex(of: "=") else { throw .notAnEntry(line: number) }
                let name = String(piece[..<equals])
                let value = String(piece[piece.index(after: equals)...])
                guard Self.isName(name) else { throw .notAnEntry(line: number) }
                guard seen.insert(name).inserted else { throw .repeated(line: number, name: name) }
                if let problem = Self.problem(withValue: value) {
                    throw .badValue(line: number, name: name, problem: problem)
                }
                entries.append(Entry(name: name, value: SecretValue(value), follows: before))
                before = name
            }
        }
        guard !entries.isEmpty else { throw .empty }
        self.entries = entries
    }

    /// Reads a file the user picked or dropped.
    public init(contentsOf url: URL) throws(EnvFileError) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        let data: Data
        do {
            if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > Self.maxBytes {
                throw EnvFileError.tooLarge
            }
            data = try Data(contentsOf: url)
        } catch let error as EnvFileError {
            throw error
        } catch {
            throw .unreadable(error.localizedDescription)
        }
        guard data.count <= Self.maxBytes else { throw .tooLarge }
        guard let text = String(data: data, encoding: .utf8) else { throw .notText }
        try self.init(parsing: text)
    }

    /// The entries as `NAME=value` lines.
    var content: String {
        entries.map { "\($0.name)=\($0.value.text)\n" }.joined()
    }

    /// An upper-case letter, then upper-case letters, digits and underscores.
    static func isName(_ name: String) -> Bool {
        guard let first = name.utf8.first, name.utf8.count <= maxNameBytes else { return false }
        return (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(first)
            && name.utf8.allSatisfy { byte in
                (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
                    || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
                    || byte == UInt8(ascii: "_")
            }
    }

    /// The entries of a line. A comma parts two only where a name and "="
    /// follow it, so a value keeps its own commas; the spaces around that
    /// comma belong to neither entry.
    private static func pieces(of line: Substring.UnicodeScalarView) -> [Substring.UnicodeScalarView] {
        var pieces: [Substring.UnicodeScalarView] = []
        var rest = line
        while let comma = rest.indices.first(where: { rest[$0] == "," && startsEntry(rest[rest.index(after: $0)...]) }) {
            var piece = rest[..<comma]
            while let last = piece.last, isBlank(last) {
                piece = piece.dropLast()
            }
            pieces.append(piece)
            rest = rest[rest.index(after: comma)...].drop(while: isBlank)
        }
        pieces.append(rest)
        return pieces
    }

    /// Whether the text opens, after any spaces, with a name and "=".
    private static func startsEntry(_ text: Substring.UnicodeScalarView) -> Bool {
        let text = text.drop(while: isBlank)
        guard let end = text.firstIndex(where: { $0 == "=" || $0 == "," }), text[end] == "=" else { return false }
        return isName(String(text[..<end]))
    }

    private static func isBlank(_ scalar: Unicode.Scalar) -> Bool {
        scalar == " " || scalar == "\t"
    }

    private static func problem(withValue value: String) -> String? {
        if value.isEmpty { return "the value is empty" }
        if value.utf8.count > maxValueBytes { return "the value is longer than \(maxValueBytes) bytes" }
        if value.unicodeScalars.contains(where: { $0 == "\r" || $0 == "\0" }) { return "the value spans more than one line" }
        return nil
    }
}
