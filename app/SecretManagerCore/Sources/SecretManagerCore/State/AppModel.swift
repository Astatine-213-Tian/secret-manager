import Foundation
import Observation

/// The app's state: which step of getting in it is at, and, once unlocked,
/// what the service holds. The Device Credential and every value it fetches
/// live here in memory and nowhere else.
@MainActor
@Observable
public final class AppModel {
    public enum Phase: Equatable, Sendable {
        case starting
        /// Nobody has said yet where the service is.
        case noAddress
        /// This Mac holds no Device Credential for the address.
        case notEnrolled
        /// A Device Credential is in the Keychain, behind its gate.
        case locked
        /// The unlock prompt is up.
        case unlocking
        /// The credential is in memory and the service has been asked.
        case connecting
        /// The credential is in memory, but the service does not know it.
        case awaitingApproval
        /// The credential is in memory, but the service did not answer.
        case unavailable(String)
        case unlocked
    }

    public private(set) var phase = Phase.starting
    public private(set) var address: ServiceAddress?
    /// The Fingerprint of the Device Credential in memory.
    public private(set) var fingerprint: Fingerprint?
    /// Why enrolling or unlocking last failed.
    public private(set) var gateProblem: String?
    public private(set) var secrets: [Secret] = []
    public private(set) var devices: [Device] = []
    /// Every Project seen since unlocking, including ones with no Secret yet.
    public private(set) var projects: [String] = []
    /// A problem to show over the window.
    public var notice: String?

    /// Whether there is a notice; set false to dismiss it.
    public var hasNotice: Bool {
        get { notice != nil }
        set {
            if !newValue { notice = nil }
        }
    }

    private let store: any CredentialStore
    private let pasteboard: any ValuePasteboard
    private let remember: (ServiceAddress) -> Void
    private let session: URLSession

    private var client: ServiceClient?
    /// Bumped whenever the credential in memory is dropped, so an answer that
    /// arrives afterwards is ignored.
    private var generation = 0
    private var copyRequests = 0
    private var copiedMark: Int?

    /// - Parameter remember: Called with each address the user switches to.
    public init(
        store: any CredentialStore,
        pasteboard: any ValuePasteboard,
        address: ServiceAddress?,
        remember: @escaping (ServiceAddress) -> Void = { _ in },
        session: URLSession = ServiceClient.makeSession()
    ) {
        self.store = store
        self.pasteboard = pasteboard
        self.address = address
        self.remember = remember
        self.session = session
    }

    // MARK: Getting in

    /// Unlocks with one prompt if this Mac holds a Device Credential
    /// for the address, offers to enrol if it does not, and asks for the
    /// address when there is none. It acts once per
    /// address: a second call must not bring up a second prompt.
    public func start() async {
        guard phase == .starting else { return }
        gateProblem = nil
        guard let address else {
            phase = .noAddress
            return
        }
        do {
            guard try store.hasCredential(for: address) else {
                phase = .notEnrolled
                return
            }
        } catch {
            gateProblem = error.localizedDescription
            phase = .notEnrolled
            return
        }
        await unlock()
    }

    /// Creates this Mac's Device Credential. Nothing is kept if the Keychain
    /// cannot gate it.
    public func enrol() async {
        guard phase == .notEnrolled, let address else { return }
        do {
            let credential = try store.create(for: address)
            gateProblem = nil
            await connect(to: address, with: credential)
        } catch {
            gateProblem = error.localizedDescription
        }
    }

    public func unlock() async {
        guard phase == .starting || phase == .locked, let address else { return }
        let generation = generation
        phase = .unlocking
        gateProblem = nil
        do {
            let credential = try await store.unlock(for: address)
            guard generation == self.generation else { return }
            await connect(to: address, with: credential)
        } catch {
            guard generation == self.generation else { return }
            switch error {
            case .missing:
                // What the Keychain will not return may still occupy the
                // item's place, and would block enrolling again.
                try? store.remove(for: address)
                phase = .notEnrolled
            case .cancelled:
                phase = .locked
            case .unavailable(let reason):
                gateProblem = reason
                phase = .locked
            }
        }
    }

    /// Asks the service again for everything shown.
    public func refresh() async {
        guard let client else { return }
        let generation = generation
        do {
            async let devices = client.devices()
            async let secrets = client.secrets()
            let answer = try await (devices: devices, secrets: secrets)
            guard generation == self.generation else { return }
            self.devices = answer.devices
            show(answer.secrets)
            phase = .unlocked
        } catch {
            guard generation == self.generation else { return }
            switch error {
            case let error as ServiceError where error.isNotEnrolled:
                forgetAnswers()
                phase = .awaitingApproval
            case is CancellationError:
                if phase != .unlocked { lock() }
            default:
                if phase == .unlocked {
                    notice = error.localizedDescription
                } else {
                    phase = .unavailable(error.localizedDescription)
                }
            }
        }
    }

    /// Drops the credential and everything fetched with it from memory.
    /// While the unlock prompt is up it does nothing: the prompt cannot be
    /// taken down, and unlocking again would put a second one over it.
    public func lock() {
        guard phase != .unlocking, let address else { return }
        clearCopiedValue()
        forgetCredential()
        do {
            phase = try store.hasCredential(for: address) ? .locked : .notEnrolled
        } catch {
            gateProblem = error.localizedDescription
            phase = .notEnrolled
        }
    }

    /// Deletes this Mac's Device Credential for the address. The service
    /// keeps listing the device until an Enrolled Device removes it.
    public func discardCredential() {
        guard let address else { return }
        do {
            try store.remove(for: address)
            forgetCredential()
            gateProblem = nil
            phase = .notEnrolled
        } catch {
            gateProblem = error.localizedDescription
        }
    }

    /// Points the app at another address. A Device Credential belongs to one
    /// address and is never sent to another. Like `lock`, it waits for the
    /// unlock prompt to be answered.
    public func use(_ address: ServiceAddress) async {
        guard address != self.address, phase != .unlocking else { return }
        forgetCredential()
        self.address = address
        remember(address)
        phase = .starting
        await start()
    }

    // MARK: Secrets

    public func secrets(in scope: Scope) -> [Secret] {
        secrets.filter { $0.scope == scope }
    }

    /// The Secrets a selection names, in the order they are listed. A Secret
    /// that is gone since it was selected is left out.
    public func secrets(_ ids: Set<Secret.ID>) -> [Secret] {
        secrets.filter { ids.contains($0.id) }
    }

    /// The Scopes and Secrets whose names hold what was typed.
    public func search(_ text: String) -> [SearchHit] {
        SearchHit.matching(text, projects: projects, secrets: secrets)
    }

    /// How a Secret relates to the one of the same name in the other Scope.
    public func overrideNote(for secret: Secret) -> String? {
        switch secret.scope {
        case .global:
            let count = secrets.count { $0.name == secret.name && $0.scope != .global }
            return count == 0 ? nil : "Overridden in \(count) \(count == 1 ? "Project" : "Projects")"
        case .project:
            let isOverride = secrets.contains { $0.name == secret.name && $0.scope == .global }
            return isOverride ? "Overrides the global Secret" : nil
        }
    }

    /// Lists a Project that has no Secret yet. Returns false for a name the
    /// service would refuse.
    public func addProject(_ name: String) -> Bool {
        guard Scope.isProjectName(name) else { return false }
        if !projects.contains(name) { projects = (projects + [name]).sorted() }
        return true
    }

    public func value(of secret: Secret) async throws -> SecretValue {
        try await ask { try await $0.value(of: secret.name, in: secret.scope) }
    }

    public func add(
        _ name: String, value: SecretValue, delivery: Delivery, rule: ForwardingRule?, to scope: Scope
    ) async throws {
        show(try await ask { client in
            try await client.add(name, value: value, delivery: delivery, rule: rule, to: scope)
            return try await client.secrets()
        })
    }

    /// Replaces a Secret's Delivery and Forwarding Rule, and its name and its
    /// value when those are given.
    public func edit(
        _ secret: Secret, name: String? = nil, delivery: Delivery, rule: ForwardingRule?, value: SecretValue?
    ) async throws {
        show(try await ask { client in
            try await client.edit(secret.name, in: secret.scope, newName: name, delivery: delivery, rule: rule, value: value)
            return try await client.secrets()
        })
    }

    /// Gives several Secrets a Delivery that needs no Forwarding Rule.
    public func setDelivery(_ delivery: Delivery, of secrets: [Secret]) async throws {
        try await each(of: secrets.filter { $0.delivery != delivery }) { client, secret in
            try await client.edit(secret.name, in: secret.scope, delivery: delivery, rule: nil, value: nil)
        }
    }

    /// Deletes Secrets. One that is already gone is what was asked for and
    /// no failure, so a deletion that stopped half-way can be repeated.
    public func delete(_ secrets: [Secret]) async throws {
        try await each(of: secrets) { client, secret in
            do {
                try await client.delete(secret.name, in: secret.scope)
            } catch ServiceError.refused(status: 404, _, _) {}
        }
    }

    /// Stores every entry of a file as a Secret in one Scope.
    public func importSecrets(from file: EnvFile, into scope: Scope) async throws -> ImportResult {
        let content = file.content
        let (result, secrets) = try await ask { client in
            let result = try await client.importContent(content, into: scope)
            return (result, try await client.secrets())
        }
        show(secrets)
        return result
    }

    // MARK: Projects

    /// Renames a Project and moves every Secret it holds. One that has no
    /// Secret yet is known to this window alone, and is renamed here.
    public func renameProject(_ name: String, to newName: String) async throws {
        guard newName != name else { return }
        if secrets(in: .project(name)).isEmpty {
            guard addProject(newName) else { return }
            projects.removeAll { $0 == name }
        } else {
            let secrets = try await ask { client in
                try await client.renameProject(name, to: newName)
                return try await client.secrets()
            }
            projects.removeAll { $0 == name }
            show(secrets)
        }
    }

    /// Deletes a Project and every Secret it holds.
    public func deleteProject(_ name: String) async throws {
        if !secrets(in: .project(name)).isEmpty {
            show(try await ask { client in
                try await client.deleteProject(name)
                return try await client.secrets()
            })
        }
        projects.removeAll { $0 == name }
    }

    // MARK: Devices

    public func approveDevice(named name: String, role: Role, fingerprint: Fingerprint) async throws {
        devices = try await ask { client in
            try await client.approveDevice(named: name, role: role, fingerprint: fingerprint)
            return try await client.devices()
        }
    }

    /// Changes what a device is called. Its Role stays as it was approved.
    public func rename(_ device: Device, to name: String) async throws {
        devices = try await ask { client in
            try await client.renameDevice(device.fingerprint, to: name)
            return try await client.devices()
        }
    }

    /// Who approved a device: the command on the Service Host, or another
    /// device by its name while that device is still enrolled.
    public func approver(of device: Device) -> String {
        switch device.approvedBy {
        case .root: "the Service Host"
        case .device(let fingerprint):
            devices.first { $0.fingerprint == fingerprint }?.name ?? "a removed device (\(fingerprint.hex.prefix(8))…)"
        }
    }

    /// Whether no other device could approve the next one.
    public func isLastToManage(_ device: Device) -> Bool {
        device.role == .manage && devices.count { $0.role == .manage } == 1
    }

    /// Removes an Enrolled Device. Removing this Mac also deletes its Device
    /// Credential, which the service would no longer accept.
    public func remove(_ device: Device) async throws {
        if device.isCurrent {
            try await ask { try await $0.removeDevice(device.fingerprint) }
            discardCredential()
        } else {
            devices = try await ask { client in
                try await client.removeDevice(device.fingerprint)
                return try await client.devices()
            }
        }
    }

    // MARK: Showing problems

    /// Runs an action whose failure belongs over the window, not in a sheet.
    public func attempt(_ action: () async throws -> Void) async {
        do {
            try await action()
        } catch {
            notice = Self.message(for: error)
        }
    }

    /// What to tell the user about a failed action, or nil when it was only
    /// cancelled.
    public static func message(for error: any Error) -> String? {
        error is CancellationError ? nil : error.localizedDescription
    }

    // MARK: Copying a value out

    /// Copies a value to the pasteboard, concealed and for one paste.
    public func copy(_ value: SecretValue) {
        copiedMark = pasteboard.offerOnce(value.text)
    }

    /// Fetches a Secret's value and copies it, and tells whether it did: a
    /// copy asked for later wins, and the answer to an earlier one is dropped
    /// when it arrives after.
    @discardableResult
    public func copyValue(of secret: Secret) async throws -> Bool {
        copyRequests += 1
        let request = copyRequests
        let value = try await value(of: secret)
        guard request == copyRequests else { return false }
        copy(value)
        return true
    }

    /// Copies text that is not secret, such as a Fingerprint. It stays until
    /// something else is copied.
    public func copy(plain text: String) {
        copiedMark = nil
        pasteboard.write(text)
    }

    /// The mark of the pasteboard's latest change: taken when text is pasted
    /// in, it tells later whether the pasteboard still holds that text.
    public var pasteboardMark: Int { pasteboard.mark }

    /// Empties the pasteboard of text that was pasted in and stored, unless
    /// something else was copied since. Tells whether it did.
    @discardableResult
    public func clearPasted(since mark: Int) -> Bool {
        pasteboard.clear(ifUnchangedSince: mark)
    }

    /// Clears a copied value nobody pasted, when the user locks or quits the
    /// app.
    public func clearCopiedValue() {
        if let copiedMark { pasteboard.clear(ifUnchangedSince: copiedMark) }
        copiedMark = nil
    }

    // MARK: Internals

    private func connect(to address: ServiceAddress, with credential: DeviceCredential) async {
        phase = .connecting
        client = ServiceClient(address: address, credential: credential, session: session)
        fingerprint = credential.fingerprint
        await refresh()
    }

    /// Runs one exchange with the service as the Enrolled Device. An answer
    /// that arrives after the credential was dropped is discarded as a
    /// cancellation.
    private func ask<Answer>(_ exchange: (ServiceClient) async throws -> Answer) async throws -> Answer {
        guard let client else { throw CancellationError() }
        let generation = generation
        do {
            let answer = try await exchange(client)
            guard generation == self.generation else { throw CancellationError() }
            return answer
        } catch let error as ServiceError where error.isNotEnrolled {
            if generation == self.generation {
                forgetAnswers()
                phase = .awaitingApproval
            }
            throw error
        }
    }

    /// Changes Secrets one at a time and stops at the first the service
    /// refuses, or once the credential is dropped: nothing more is sent with
    /// a credential the user locked away. What the service holds is shown
    /// either way, so a change that stopped half-way is seen as it is.
    private func each(
        of secrets: [Secret], _ change: (ServiceClient, Secret) async throws -> Void
    ) async throws {
        let generation = generation
        let (listed, failure) = try await ask { client -> ([Secret], (any Error)?) in
            var failure: (any Error)?
            for secret in secrets {
                guard generation == self.generation else { throw CancellationError() }
                do {
                    try await change(client, secret)
                } catch {
                    failure = error
                    break
                }
            }
            do {
                return (try await client.secrets(), failure)
            } catch {
                // Why the change stopped says more than why the list failed.
                throw failure ?? error
            }
        }
        show(listed)
        if let failure { throw failure }
    }

    private func show(_ secrets: [Secret]) {
        self.secrets = secrets
        let listed = secrets.compactMap { secret in
            if case .project(let name) = secret.scope { name } else { nil }
        }
        projects = Set(projects).union(listed).sorted()
    }

    private func forgetAnswers() {
        secrets = []
        devices = []
        projects = []
    }

    private func forgetCredential() {
        generation += 1
        client = nil
        fingerprint = nil
        forgetAnswers()
    }
}
