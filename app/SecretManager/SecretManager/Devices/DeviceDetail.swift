import SecretManagerCore
import SwiftUI

/// One Enrolled Device. Edit changes its name alone: what it may do was
/// chosen when it was approved. An edit is dropped when another device takes
/// the pane.
struct DeviceDetail: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    let device: Device

    @State private var name: String
    @State private var problem: String?
    @State private var isWorking = false

    init(device: Device) {
        self.device = device
        _name = State(initialValue: device.name)
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    private var canSave: Bool {
        !trimmedName.isEmpty && trimmedName != device.name && !isWorking
    }

    var body: some View {
        Pane {
            if window.isEditing {
                NameHeader(
                    systemImage: device.role.systemImage, tint: device.role.tint,
                    label: "Device name", name: $name, prompt: "Studio Mac", takesFocus: true
                )
                if let problem {
                    ProblemLabel(text: problem)
                }
            } else {
                PaneHeader(systemImage: device.role.systemImage, tint: device.role.tint, title: Text(device.name)) {
                    if device.isCurrent {
                        CurrentDeviceBadge()
                    }
                }
            }
            Card {
                CardRow("access") {
                    Text(device.role.title)
                    Text(window.isEditing ? "To change it, remove the device and approve it again." : device.role.explanation)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                CardRow("fingerprint") {
                    HStack(alignment: .top, spacing: Layout.spacing) {
                        Text(device.fingerprint.hex)
                            .monospaced()
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        IconButton("Copy Fingerprint", systemImage: "doc.on.doc", action: copyFingerprint)
                    }
                }
                Divider()
                CardRow("approved by") {
                    Text(model.approver(of: device))
                }
                Divider()
                CardRow("enrolled") {
                    Text(device.enrolledAt, format: .dateTime.day().month(.wide).year().hour().minute())
                }
            }
            if !window.isEditing {
                Button("Remove…", systemImage: "trash", role: .destructive, action: confirmRemoval)
                    .buttonStyle(.destructive)
            }
        }
        .onSubmit(save)
        // Each edit starts from the name as the service holds it.
        .onChange(of: window.isEditing) {
            name = device.name
            problem = nil
        }
        .toolbar {
            ToolbarItem {
                HStack(spacing: Layout.spacing / 2) {
                    if window.isEditing {
                        Button("Cancel", role: .cancel, action: cancel)
                            .buttonStyle(.secondary)
                            .keyboardShortcut(.cancelAction)
                            .disabled(isWorking)
                        Button("Save", action: save)
                            .buttonStyle(.primary)
                            .keyboardShortcut("s")
                            .disabled(!canSave)
                    } else {
                        Button("Edit", action: window.edit)
                            .buttonStyle(.secondary)
                            .help("Change the name")
                    }
                }
                .padding(.trailing, Layout.toolbarInset)
            }
            .sharedBackgroundVisibility(.hidden)
        }
    }

    private func cancel() {
        window.isEditing = false
    }

    private func save() {
        guard window.isEditing, canSave else { return }
        isWorking = true
        problem = nil
        let newName = trimmedName
        let edit = window.edits
        // The list stays open while the answer is on its way. By then the
        // pane may show another device, or a later edit of this one, which
        // this answer must leave alone.
        Task {
            defer { isWorking = false }
            do {
                try await model.rename(device, to: newName)
                if window.shows(edit: edit) { window.isEditing = false }
            } catch {
                let message = AppModel.message(for: error)
                if window.shows(edit: edit) {
                    problem = message
                } else if let message {
                    model.notice = "\(device.name) was not renamed. \(message)"
                }
            }
        }
    }

    private func copyFingerprint() {
        model.copy(plain: device.fingerprint.hex)
    }

    private func confirmRemoval() {
        window.confirmRemoval(of: device)
    }
}
