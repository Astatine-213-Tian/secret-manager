import SecretManagerCore
import SwiftUI
import UniformTypeIdentifiers

/// Asks for the lines to import: pasted, dropped as a file, or picked as
/// one. The sheet has the keyboard as it opens, so Paste lands here.
struct ImportSource: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let scope: Scope
    @Binding var pending: PendingImport?

    @State private var isPickingFile = false
    @State private var isDropTargeted = false
    @State private var problem: String?
    @FocusState private var hasKeyboard: Bool

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Layout.cardRadius)
    }

    var body: some View {
        SheetFrame(
            title: "Import Secrets into \(scope.title)",
            detail: "Every NAME=value becomes a Secret. Values are not shown.",
            width: Layout.importSheetWidth
        ) {
            VStack(spacing: Layout.spacing) {
                Image(systemName: "doc.on.clipboard")
                    .font(.largeTitle)
                    .foregroundStyle(.accentInk)
                    .accessibilityHidden(true)
                HStack(spacing: Layout.spacing / 2) {
                    Text("Copy the lines of a .env file, then press")
                    Keycap(keys: "⌘V")
                }
                .font(.headline)
                Text("or drop the file here")
                    .foregroundStyle(.secondary)
                Button("Choose File…", action: pickFile)
                    .buttonStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Layout.dropZonePadding)
            .background(Palette.fieldFill, in: shape)
            .overlay {
                // In the accent while Paste lands here, so that a zone the
                // keyboard has left shows it.
                shape.strokeBorder(
                    isDropTargeted || hasKeyboard ? AnyShapeStyle(.tint) : AnyShapeStyle(Palette.hairline),
                    style: StrokeStyle(lineWidth: Layout.focusWidth, dash: isDropTargeted ? [] : [6, 4])
                )
            }
            .contentShape(shape)
            .focusable(interactions: .edit)
            .focused($hasKeyboard)
            .focusEffectDisabled()
            .onPasteCommand(of: PendingImport.pastedTypes, perform: paste)
            .dropDestination(for: URL.self, action: drop, isTargeted: setDropTargeted)
            .accessibilityElement(children: .contain)
            if let problem {
                ProblemLabel(text: problem)
            }
        } actions: {
            Button("Cancel", role: .cancel, action: close)
                .buttonStyle(.secondary)
                .keyboardShortcut(.cancelAction)
        }
        .onAppear { hasKeyboard = true }
        .fileImporter(isPresented: $isPickingFile, allowedContentTypes: [.item], onCompletion: picked)
        .fileDialogBrowserOptions(.includeHiddenFiles)
    }

    private func close() {
        dismiss()
    }

    private func pickFile() {
        isPickingFile = true
    }

    private func setDropTargeted(_ targeted: Bool) {
        isDropTargeted = targeted
    }

    private func picked(_ result: Result<URL, any Error>) {
        switch result {
        case .success(let url): read(url)
        case .failure(let error): problem = AppModel.message(for: error)
        }
    }

    private func drop(_ urls: [URL], at _: CGPoint) -> Bool {
        guard let url = urls.first, url.isFileURL else { return false }
        read(url)
        return true
    }

    private func read(_ url: URL) {
        do {
            pending = try PendingImport(fileAt: url)
        } catch {
            problem = error.localizedDescription
        }
    }

    private func paste(_ providers: [NSItemProvider]) {
        let mark = model.pasteboardMark
        Task {
            do {
                pending = try await PendingImport.pasted(providers, mark: mark)
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}
