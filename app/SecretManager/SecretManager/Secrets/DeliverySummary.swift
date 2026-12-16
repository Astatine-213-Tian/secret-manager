import SecretManagerCore
import SwiftUI

/// What a development machine is handed for a Secret, as it is stored.
struct DeliverySummary: View {
    let secret: Secret

    private static let standIn = String(repeating: "•", count: 8)

    var body: some View {
        Card {
            CardRow("delivery") {
                Text(secret.delivery.title)
                    .fontWeight(.medium)
                Text(secret.delivery.explanation)
                    .font(.callout)
                    .foregroundStyle(secret.delivery == .injected ? AnyShapeStyle(secret.delivery.tint) : AnyShapeStyle(.secondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let rule = secret.forwardingRule {
                Divider()
                CardRow("upstream") {
                    Text(rule.upstream)
                        .monospaced()
                        .textSelection(.enabled)
                }
                Divider()
                CardRow("the upstream receives") {
                    Text(rule.headerLine(with: Self.standIn))
                        .monospaced()
                        .lineLimit(2)
                        .accessibilityLabel(rule.headerLine(with: "the Secret"))
                }
            }
        }
    }
}
