import SwiftUI

/// A problem shown over the window.
struct NoticeSheet: View {
    @Environment(\.dismiss) private var dismiss
    let notice: String?
    /// The latest notice, kept: the model's is cleared as the sheet leaves.
    @State private var text: String

    init(notice: String?) {
        self.notice = notice
        _text = State(initialValue: notice ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
            HStack(alignment: .top, spacing: Layout.spacing) {
                IconTile(systemImage: "exclamationmark.triangle.fill", tint: .orange, size: Layout.confirmTile)
                Text(text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: Layout.confirmTile)
            }
            HStack {
                Spacer()
                Button("OK", action: close)
                    .buttonStyle(.primary)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Layout.panePadding)
        .frame(width: Layout.confirmWidth)
        .onChange(of: notice, show)
    }

    /// A second problem while the first is up takes its place.
    private func show() {
        if let notice { text = notice }
    }

    private func close() {
        dismiss()
    }
}
