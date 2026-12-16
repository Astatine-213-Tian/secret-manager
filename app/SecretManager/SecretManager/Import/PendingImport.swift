import Foundation
import SecretManagerCore
import UniformTypeIdentifiers

/// `NAME=value` lines that were read and wait for the user to confirm their
/// import.
struct PendingImport: Identifiable {
    enum Source {
        case file(name: String)
        /// Pasted, when the pasteboard's mark was this.
        case pasteboard(mark: Int)
    }

    /// What the Paste command is asked for.
    static let pastedTypes: [UTType] = [.utf8PlainText, .plainText]

    let id = UUID()
    let source: Source
    let file: EnvFile

    /// Reads a file straight from disk, so its values never pass through
    /// the pasteboard.
    init(fileAt url: URL) throws {
        source = .file(name: url.lastPathComponent)
        file = try EnvFile(contentsOf: url)
    }

    /// `mark` is the pasteboard's when the text was taken from it.
    init(pasted text: String, mark: Int) throws(EnvFileError) {
        source = .pasteboard(mark: mark)
        file = try EnvFile(parsing: text)
    }

    /// Takes what the Paste command brought, or nil if it brought no text.
    /// Only that command reads the pasteboard: the app never looks at it by
    /// itself.
    @MainActor
    static func pasted(_ providers: [NSItemProvider], mark: Int) async throws -> PendingImport? {
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: String.self) }) else { return nil }
        let text: String = try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadObject(ofClass: String.self) { text, failure in
                continuation.resume(with: text.map(Result.success) ?? .failure(failure ?? CocoaError(.fileReadUnknown)))
            }
        }
        return try PendingImport(pasted: text, mark: mark)
    }
}
