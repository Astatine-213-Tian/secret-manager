import SwiftUI

/// Why enrolling or unlocking did not work.
struct GateProblem: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .foregroundStyle(.orange)
            .textSelection(.enabled)
            .padding(.top, Layout.spacing)
    }
}
