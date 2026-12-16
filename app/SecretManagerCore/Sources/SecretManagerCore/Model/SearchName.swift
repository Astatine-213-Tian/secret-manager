/// A name as a search reads it: lower-case, in the words that `_`, `-` and
/// spaces part.
struct SearchName {
    /// A word found in a Secret's Scope, not in its name: farther than any
    /// place in the name.
    static let elsewhere = 3

    private let words: [String]
    private let joined: String

    init(_ name: String) {
        words = Self.words(of: name)
        joined = words.joined()
    }

    static func words(of text: String) -> [String] {
        text.lowercased()
            .split { $0 == "_" || $0 == "-" || $0.isWhitespace }
            .map(String.init)
    }

    /// How far into the name a typed word is found: 0 where the name begins,
    /// 1 where one of its words begins, 2 inside one. Nil when it is not in
    /// the name. The name is read with its words run together, so `apikey`
    /// is in `API_KEY`.
    func distance(to word: String) -> Int? {
        if joined.hasPrefix(word) { return 0 }
        if words.indices.contains(where: { words[$0...].joined().hasPrefix(word) }) { return 1 }
        return joined.contains(word) ? 2 : nil
    }
}
