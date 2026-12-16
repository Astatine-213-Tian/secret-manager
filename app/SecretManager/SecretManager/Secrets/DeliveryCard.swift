import SecretManagerCore
import SwiftUI

/// Chooses what a development machine is handed for a Secret.
struct DeliveryCard: View {
    @Binding var draft: DeliveryDraft

    var body: some View {
        Card {
            CardRow("delivery") {
                SegmentedControl("Delivery", selection: $draft.delivery, options: Delivery.allCases, label: \.title)
                Text(draft.delivery.explanation)
                    .font(.callout)
                    .foregroundStyle(draft.delivery == .injected ? AnyShapeStyle(draft.delivery.tint) : AnyShapeStyle(.secondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
