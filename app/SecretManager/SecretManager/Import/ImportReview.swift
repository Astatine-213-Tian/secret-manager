import SecretManagerCore
import SwiftUI

/// Shows the names of a file or of pasted lines before every one of them is
/// stored as a Secret.
struct ImportReview: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    @Environment(\.dismiss) private var dismiss
    let pending: PendingImport
    let scope: Scope

    @State private var existing: Set<String> = []
    @State private var result: ImportResult?
    @State private var clearedPasteboard = false
    @State private var problem: String?
    @State private var isWorking = false

    private var file: EnvFile { pending.file }

    private var origin: String {
        switch pending.source {
        case .file(let name): "From \(name). Values are not shown."
        case .pasteboard: "From the lines you pasted. Values are not shown."
        }
    }

    var body: some View {
        SheetFrame(
            title: "Import \(file.entries.count) \(file.entries.count == 1 ? "Secret" : "Secrets") into \(scope.title)",
            detail: origin, width: Layout.importSheetWidth
        ) {
            ScrollView {
                Card {
                    // A file may hold thousands of lines.
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(file.entries) { entry in
                            // One view an entry, so the stack counts them
                            // without building them.
                            VStack(spacing: 0) {
                                ImportEntryRow(entry: entry, replaces: existing.contains(entry.name))
                                if entry.id != file.entries.last?.id {
                                    Divider()
                                }
                            }
                        }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: Layout.importListHeight)
            ImportSummary(result: result, clearedPasteboard: clearedPasteboard, problem: problem)
        } actions: {
            if result == nil {
                Button("Cancel", role: .cancel, action: close)
                    .buttonStyle(.secondary)
                    .keyboardShortcut(.cancelAction)
                    .disabled(isWorking)
                Button("Import ^[\(file.entries.count) Secret](inflect: true)", action: importSecrets)
                    .buttonStyle(.primary)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isWorking)
            } else {
                Button("Done", action: close)
                    .buttonStyle(.primary)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .interactiveDismissDisabled(isWorking)
        .task { existing = Set(model.secrets(in: scope).map(\.name)) }
    }

    private func close() {
        dismiss()
    }

    private func importSecrets() {
        guard !isWorking else { return }
        isWorking = true
        problem = nil
        Task {
            defer { isWorking = false }
            do {
                let result = try await model.importSecrets(from: file, into: scope)
                // Pasted lines are stored now; they should not stay behind
                // on the pasteboard for the next paste.
                if case .pasteboard(let mark) = pending.source {
                    clearedPasteboard = model.clearPasted(since: mark)
                }
                window.secrets = Set((result.added + result.updated).map { Secret.ID(scope: scope, name: $0) })
                self.result = result
            } catch {
                problem = AppModel.message(for: error)
            }
        }
    }
}
