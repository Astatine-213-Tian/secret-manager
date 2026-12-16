import SecretManagerCore
import SwiftUI

struct ApproveDeviceSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var fingerprintText = ""
    @State private var role = Role.run
    @State private var problem: String?
    @State private var isWorking = false

    private var fingerprint: Fingerprint? { Fingerprint(fingerprintText) }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        SheetFrame(
            title: "Approve a Device",
            detail: "Enter the Fingerprint the device shows after enrolling, and compare it with that device's own screen."
        ) {
            Card {
                CardRow("device name") {
                    InputField("Device name", text: $name, prompt: "Studio Mac")
                }
                Divider()
                CardRow("fingerprint") {
                    InputField("Fingerprint", text: $fingerprintText, prompt: "64 hexadecimal characters", isMonospaced: true)
                        .autocorrectionDisabled()
                }
                Divider()
                CardRow("access") {
                    SegmentedControl("Access", selection: $role, options: Role.allCases, label: \.title)
                    Text(role.explanation)
                        .font(.callout)
                        .foregroundStyle(role == .manage ? AnyShapeStyle(role.tint) : AnyShapeStyle(.secondary))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let problem {
                ProblemLabel(text: problem)
            }
        } actions: {
            Button("Cancel", role: .cancel, action: close)
                .buttonStyle(.secondary)
                .keyboardShortcut(.cancelAction)
            Button("Approve", action: approve)
                .buttonStyle(.primary)
                .keyboardShortcut(.defaultAction)
                .disabled(fingerprint == nil || trimmedName.isEmpty || isWorking)
        }
    }

    private func close() {
        dismiss()
    }

    private func approve() {
        guard let fingerprint, !trimmedName.isEmpty, !isWorking else { return }
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await model.approveDevice(named: trimmedName, role: role, fingerprint: fingerprint)
                dismiss()
            } catch {
                problem = AppModel.message(for: error)
            }
        }
    }
}
