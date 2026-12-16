import SecretManagerCore
import SwiftUI

/// Several Secrets picked at once: which they are, and the two things that
/// can be done to all of them.
struct SelectionDetail: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    let secrets: [Secret]

    @State private var delivery: Delivery?
    @State private var isWorking = false

    private var changesSomething: Bool {
        delivery.map { delivery in secrets.contains { $0.delivery != delivery } } ?? false
    }

    var body: some View {
        Pane {
            PaneHeader(
                systemImage: "square.stack.3d.up.fill", tint: .accentColor,
                title: Text("^[\(secrets.count) Secret](inflect: true) Selected")
            ) {
                Text(secrets.first?.scope.title ?? "")
            }
            Card {
                ForEach(secrets) { secret in
                    SecretRow(secret: secret)
                        .padding(.horizontal, Layout.cardPadding)
                        .padding(.vertical, Layout.rowPadding)
                    if secret.id != secrets.last?.id {
                        Divider()
                    }
                }
            }
            Card {
                CardRow("delivery") {
                    SegmentedControl("Delivery", selection: $delivery, options: Delivery.withoutRule.map(Optional.some)) { $0?.title ?? "" }
                    Text(delivery?.explanation ?? "Forwarded needs an upstream of its own, so it is set one Secret at a time.")
                        .font(.callout)
                        .foregroundStyle(delivery == .injected ? AnyShapeStyle(Delivery.injected.tint) : AnyShapeStyle(.secondary))
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Apply to ^[\(secrets.count) Secret](inflect: true)", action: apply)
                        .buttonStyle(.secondary)
                        .disabled(!changesSomething || isWorking)
                }
            }
            Button("Delete ^[\(secrets.count) Secret](inflect: true)…", systemImage: "trash", role: .destructive, action: confirmDelete)
                .buttonStyle(.destructive)
        }
        .toolbar {
            ToolbarItem {
                IconButton("Delete the Selected Secrets", systemImage: "trash", action: confirmDelete)
                    .padding(.trailing, Layout.toolbarInset)
            }
            .sharedBackgroundVisibility(.hidden)
        }
    }

    private func apply() {
        guard let delivery, !isWorking else { return }
        isWorking = true
        Task {
            defer { isWorking = false }
            await model.attempt { try await model.setDelivery(delivery, of: secrets) }
        }
    }

    private func confirmDelete() {
        window.confirmDelete(secrets)
    }
}
