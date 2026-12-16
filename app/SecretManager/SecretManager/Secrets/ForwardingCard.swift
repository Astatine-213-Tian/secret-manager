import SecretManagerCore
import SwiftUI

/// A Forwarded Secret's Forwarding Rule: where requests go, and how the
/// Secret rides on them. It offers the shapes the service accepts and says
/// what it would refuse.
struct ForwardingCard: View {
    @Binding var draft: DeliveryDraft

    private static let standIn = String(repeating: "•", count: 8)

    private var explanation: String {
        switch draft.attachment {
        case .bearer: "What most APIs take."
        case .header: "For an API that wants the key alone, in a header it names."
        case .custom: "For anything else: one header, with any text around the Secret."
        }
    }

    var body: some View {
        Card {
            CardRow("upstream") {
                InputField("Upstream", text: $draft.upstream, prompt: "https://api.example.com", isMonospaced: true)
                FieldNote(problem: draft.upstreamProblem, caution: draft.upstreamCaution)
            }
            Divider()
            CardRow("sent as") {
                SegmentedControl("Sent as", selection: $draft.attachment, options: DeliveryDraft.Attachment.allCases, label: \.title)
                Text(explanation)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if draft.attachment != .bearer {
                    LabeledField("Header") {
                        InputField("Header", text: $draft.header, prompt: DeliveryDraft.keyHeader, isMonospaced: true)
                    }
                    FieldNote(problem: draft.headerProblem)
                }
                if draft.attachment == .custom {
                    LabeledField("Template") {
                        InputField("Template", text: $draft.template, prompt: "Token \(ForwardingRule.placeholder)", isMonospaced: true)
                    }
                    FieldNote(problem: draft.templateProblem)
                }
            }
            Divider()
            CardRow("the upstream receives") {
                Text(draft.rule?.headerLine(with: Self.standIn) ?? "")
                    .monospaced()
                    .lineLimit(2)
                    .accessibilityLabel(draft.rule?.headerLine(with: "the Secret") ?? "")
                Text("The request keeps its method, path, query, body and other headers. A Secret rides in this one header, never in the address or the body.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .autocorrectionDisabled()
    }
}
