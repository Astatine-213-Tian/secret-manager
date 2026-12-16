import Foundation

/// Why a file or pasted text cannot be imported. No case carries the content
/// of a line.
public enum EnvFileError: Error, Equatable, Sendable {
    case unreadable(String)
    case tooLarge
    case notText
    case empty
    case notAnEntry(line: Int)
    case repeated(line: Int, name: String)
    case badValue(line: Int, name: String, problem: String)
}

extension EnvFileError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unreadable(let reason): "The file could not be read: \(reason)"
        case .tooLarge: "That is more than 1 MiB, the most the Secret Manager accepts in one import."
        case .notText: "The file is not UTF-8 text."
        case .empty: "There is no NAME=value entry to import."
        case .notAnEntry(let line):
            "Line \(line) is not a NAME=value entry. Names are upper-case letters, digits and underscores; quotes and “export” are not understood."
        case .repeated(let line, let name): "Line \(line) repeats \(name)."
        case .badValue(let line, let name, let problem): "Line \(line): \(name): \(problem)."
        }
    }
}
