import SwiftUI

/// A field with its name beside it, for a field that shares a card row with
/// others.
struct LabeledField<Field: View>: View {
    let label: String
    @ViewBuilder let field: Field

    init(_ label: String, @ViewBuilder field: () -> Field) {
        self.label = label
        self.field = field()
    }

    var body: some View {
        HStack(spacing: Layout.spacing) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: Layout.fieldLabelWidth, alignment: .leading)
                .accessibilityHidden(true)
            field
        }
    }
}
