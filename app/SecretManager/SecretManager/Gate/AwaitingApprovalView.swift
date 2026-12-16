import SecretManagerCore
import SwiftUI

/// Shows the Fingerprint of a Device Credential the service does not know
/// yet, and the two ways to have it approved.
struct AwaitingApprovalView: View {
    @Environment(AppModel.self) private var model
    @State private var deviceName = ""
    @State private var isConfirmingDiscard = false

    private var fingerprint: String { model.fingerprint?.hex ?? "" }

    private var command: String {
        EnrolCommand.text(fingerprint: fingerprint, deviceName: deviceName)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                PaneHeader(systemImage: "hourglass", tint: .orange, title: Text("This Mac Is Waiting for Approval")) {
                    Text("A device with Full access, or a command on the Service Host, has to let it in.")
                }
                Card {
                    CardRow("fingerprint") {
                        HStack(alignment: .top, spacing: Layout.spacing) {
                            Text(fingerprint)
                                .monospaced()
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            IconButton("Copy Fingerprint", systemImage: "doc.on.doc", action: copyFingerprint)
                        }
                        Text("The public name of this Mac's Device Credential. The credential itself stays in the Keychain, behind Touch ID or your Mac password.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Divider()
                    CardRow("from an enrolled Mac") {
                        Text("Open Devices, choose Approve Device, enter this Fingerprint, and give it Full access.")
                    }
                }
                Card {
                    CardRow("for the first Mac") {
                        LabeledField("Name") {
                            InputField("Device name", text: $deviceName)
                        }
                        HStack(alignment: .top, spacing: Layout.spacing) {
                            Text(command)
                                .font(.callout)
                                .monospaced()
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            IconButton("Copy Command", systemImage: "doc.on.doc", action: copyCommand)
                        }
                        Text("Run this on the Service Host as the account that owns the service's data, inside its container if it has one. It prints nothing secret.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack {
                    Button("Discard Credential…", action: confirmDiscard)
                        .buttonStyle(.destructive)
                    Spacer()
                    Button("Check Again", action: check)
                        .buttonStyle(.primary)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(Layout.panePadding)
            .frame(maxWidth: Layout.gateWidth)
            .frame(maxWidth: .infinity)
        }
        .task { deviceName = EnrolCommand.suggestedDeviceName }
        .sheet(isPresented: $isConfirmingDiscard) {
            ConfirmSheet(
                title: "Discard this Mac's Device Credential?",
                message: "Its Fingerprint will never be valid again. Enrolling creates a new credential.",
                confirm: "Discard", action: model.discardCredential
            )
        }
    }

    private func copyFingerprint() {
        model.copy(plain: fingerprint)
    }

    private func copyCommand() {
        model.copy(plain: command)
    }

    private func confirmDiscard() {
        isConfirmingDiscard = true
    }

    private func check() {
        Task { await model.refresh() }
    }
}
