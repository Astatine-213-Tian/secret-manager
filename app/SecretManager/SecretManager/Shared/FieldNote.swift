import SwiftUI

/// Under a field: why the service would refuse what it holds, or what to
/// know about it.
struct FieldNote: View {
    var problem: String?
    var caution: String?

    var body: some View {
        if let text = problem ?? caution {
            Label(text, systemImage: problem == nil ? "info.circle" : "exclamationmark.triangle")
                .font(.callout)
                .foregroundStyle(problem == nil ? .orange : .red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
