import SwiftUI

/// A sheet's layout: what it is for, its fields, and its buttons at the
/// bottom right.
struct SheetFrame<Content: View, Actions: View>: View {
    let title: String
    var detail: String?
    var width = Layout.sheetWidth
    @ViewBuilder let content: Content
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
            VStack(alignment: .leading, spacing: Layout.labelSpacing) {
                Text(title)
                    .font(.title2)
                    .bold()
                if let detail {
                    Text(detail)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            content
            HStack(spacing: Layout.spacing) {
                Spacer()
                actions
            }
        }
        .padding(Layout.panePadding)
        .frame(width: width)
        .fixedSize(horizontal: false, vertical: true)
    }
}
