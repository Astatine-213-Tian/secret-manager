import Foundation
import Testing
@testable import SecretManagerCore

@MainActor
@Suite(.enabled(if: TestService.isRunning, "run through scripts/test-service"), .tags(.networking), .timeLimit(.minutes(1)))
struct AppModelTests {
    let address: ServiceAddress
    let enrolled: DeviceCredential
    let pasteboard = RecordingPasteboard()
    let project = TestService.project()

    init() throws {
        address = try #require(TestService.address)
        enrolled = try #require(TestService.credential)
    }

    private func model(_ store: MemoryCredentialStore, remember: @escaping (ServiceAddress) -> Void = { _ in }) -> AppModel {
        AppModel(store: store, pasteboard: pasteboard, address: address, remember: remember)
    }

    private func unlockedModel() async -> AppModel {
        let model = model(MemoryCredentialStore([address: enrolled]))
        await model.start()
        return model
    }

    // MARK: Getting in

    @Test func unlocksOnceAndStaysUnlocked() async throws {
        let store = MemoryCredentialStore([address: enrolled])
        let model = model(store)
        #expect(model.phase == .starting)

        await model.start()
        #expect(model.phase == .unlocked)
        #expect(model.fingerprint == enrolled.fingerprint)
        #expect(model.devices.contains { $0.isCurrent })

        try await model.add("API_KEY", value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: project)
        let secret = try #require(model.secrets(in: project).first)
        #expect(try await model.value(of: secret).text == "made-up-1")
        try await model.delete([secret])
        await model.refresh()
        await model.start()
        #expect(model.phase == .unlocked)
        #expect(store.unlockCount == 1)
    }

    @Test func showsOnePromptWhateverIsAskedWhileItIsUp() async throws {
        let nowhere = try #require(ServiceAddress("http://127.0.0.1:1"))
        let store = MemoryCredentialStore([address: enrolled], holdsPrompt: true)
        let model = model(store)
        let starting = Task { await model.start() }
        await store.waitForPrompt()
        #expect(model.phase == .unlocking)

        await model.start()
        await model.unlock()
        model.lock()
        await model.use(nowhere)
        #expect(model.phase == .unlocking)
        #expect(model.address == address)

        store.answerPrompt()
        await starting.value
        #expect(model.phase == .unlocked)
        #expect(store.unlockCount == 1)
    }

    @Test func asksForAnAddressBeforeAnythingElse() async {
        var remembered: [ServiceAddress] = []
        let store = MemoryCredentialStore([address: enrolled])
        let model = AppModel(store: store, pasteboard: pasteboard, address: nil, remember: { remembered.append($0) })
        await model.start()
        #expect(model.phase == .noAddress)
        await model.enrol()
        model.lock()
        #expect(model.phase == .noAddress)

        await model.use(address)
        #expect(model.phase == .unlocked)
        #expect(remembered == [address])
    }

    @Test(arguments: [Role.read, .run])
    func saysWhyADeviceWithAnotherRoleCannotOpenTheApp(role: Role) async throws {
        let own = try #require(DeviceCredential.generate())
        try await TestService.client().approveDevice(named: "Limited Mac", role: role, fingerprint: own.fingerprint)
        let model = model(MemoryCredentialStore([address: own]))
        await model.start()
        guard case .unavailable(let reason) = model.phase else {
            Issue.record("expected the service's refusal, got \(model.phase)")
            return
        }
        #expect(reason.contains(role.title))
    }

    @Test func offersToEnrolAMacWithoutACredential() async {
        let store = MemoryCredentialStore()
        let model = model(store)
        await model.start()
        #expect(model.phase == .notEnrolled)
        #expect(store.unlockCount == 0)
    }

    @Test func enrolsThenWaitsUntilTheDeviceIsApproved() async throws {
        let store = MemoryCredentialStore()
        let model = model(store)
        await model.start()

        await model.enrol()
        #expect(model.phase == .awaitingApproval)
        let fingerprint = try #require(model.fingerprint)
        #expect(store.addresses == [address])
        #expect(store.unlockCount == 0)

        await model.refresh()
        await model.enrol()
        #expect(model.phase == .awaitingApproval)
        #expect(model.fingerprint == fingerprint)

        try await TestService.client().approveDevice(named: "New Mac", role: .manage, fingerprint: fingerprint)
        await model.refresh()
        #expect(model.phase == .unlocked)
        #expect(model.devices.first { $0.isCurrent }?.name == "New Mac")
    }

    @Test func keepsNothingWhenTheKeychainCannotGateACredential() async {
        let store = MemoryCredentialStore(createFailure: .unavailable("No login password is set."))
        let model = model(store)
        await model.start()

        await model.enrol()
        #expect(model.phase == .notEnrolled)
        #expect(model.gateProblem == "No login password is set.")
        #expect(model.fingerprint == nil)
        #expect(store.addresses.isEmpty)
    }

    @Test func staysLockedWhenThePromptIsCancelled() async {
        let store = MemoryCredentialStore([address: enrolled], unlockFailure: .cancelled)
        let model = model(store)
        await model.start()
        #expect(model.phase == .locked)
        #expect(model.gateProblem == nil)
        #expect(model.secrets.isEmpty)

        store.allowUnlock()
        await model.unlock()
        #expect(model.phase == .unlocked)
    }

    @Test func clearsACredentialTheKeychainNoLongerReturns() async {
        let store = MemoryCredentialStore([address: enrolled], unlockFailure: .missing)
        let model = model(store)
        await model.start()
        #expect(model.phase == .notEnrolled)
        #expect(store.addresses.isEmpty)
    }

    @Test func saysWhyUnlockingFailed() async {
        let model = model(MemoryCredentialStore([address: enrolled], unlockFailure: .unavailable("The Keychain is unavailable.")))
        await model.start()
        #expect(model.phase == .locked)
        #expect(model.gateProblem == "The Keychain is unavailable.")
    }

    @Test func locksAndForgetsWhatItFetched() async throws {
        let model = await unlockedModel()
        try await model.add("API_KEY", value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: project)

        model.lock()
        #expect(model.phase == .locked)
        #expect(model.fingerprint == nil)
        #expect(model.secrets.isEmpty)
        #expect(model.devices.isEmpty)
        #expect(model.projects.isEmpty)
        await #expect(throws: CancellationError.self) {
            try await model.add("OTHER", value: SecretValue("made-up-2"), delivery: .hostOnly, rule: nil, to: project)
        }
    }

    @Test func reportsAServiceThatDoesNotAnswer() async throws {
        let nowhere = try #require(ServiceAddress("http://127.0.0.1:1"))
        let model = AppModel(store: MemoryCredentialStore([nowhere: enrolled]), pasteboard: pasteboard, address: nowhere)
        await model.start()
        guard case .unavailable(let reason) = model.phase else {
            Issue.record("expected an unavailable service, got \(model.phase)")
            return
        }
        #expect(reason.contains("http://127.0.0.1:1"))
    }

    @Test func usesEachAddressWithItsOwnCredential() async throws {
        let nowhere = try #require(ServiceAddress("http://127.0.0.1:1"))
        let store = MemoryCredentialStore([address: enrolled])
        var remembered: [ServiceAddress] = []
        let model = model(store) { remembered.append($0) }
        await model.start()
        #expect(model.phase == .unlocked)

        await model.use(nowhere)
        #expect(model.address == nowhere)
        #expect(model.phase == .notEnrolled)
        #expect(model.fingerprint == nil)
        #expect(model.devices.isEmpty)
        #expect(remembered == [nowhere])

        await model.use(address)
        #expect(model.phase == .unlocked)
        #expect(store.unlockCount == 2)
    }

    @Test func discardsACredentialOnRequest() async {
        let store = MemoryCredentialStore([address: enrolled])
        let model = model(store)
        await model.start()

        model.discardCredential()
        #expect(model.phase == .notEnrolled)
        #expect(model.fingerprint == nil)
        #expect(store.addresses.isEmpty)
    }

    // MARK: Secrets

    @Test func showsWhatASecretOverrides() async throws {
        let model = await unlockedModel()
        let name = TestService.name("SHARED")
        try await model.add(name, value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: .global)
        try await model.add(name, value: SecretValue("made-up-2"), delivery: .hostOnly, rule: nil, to: project)
        try await model.add("ALONE", value: SecretValue("made-up-3"), delivery: .hostOnly, rule: nil, to: project)

        let global = try #require(model.secrets(in: .global).first { $0.name == name })
        let own = try #require(model.secrets(in: project).first { $0.name == name })
        let alone = try #require(model.secrets(in: project).first { $0.name == "ALONE" })
        #expect(model.overrideNote(for: global) == "Overridden in 1 Project")
        #expect(model.overrideNote(for: own) == "Overrides the global Secret")
        #expect(model.overrideNote(for: alone) == nil)

        try await model.delete([global])
    }

    @Test func editsASecret() async throws {
        let model = await unlockedModel()
        try await model.add("API_KEY", value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: project)
        let rule = ForwardingRule(upstream: "https://api.example.test", header: "X-Api-Key", template: "{value}")

        try await model.edit(try #require(model.secrets(in: project).first), delivery: .forwarded, rule: rule, value: SecretValue("made-up-2"))
        let edited = try #require(model.secrets(in: project).first)
        #expect(edited.delivery == .forwarded)
        #expect(edited.forwardingRule == rule)
        #expect(try await model.value(of: edited).text == "made-up-2")
    }

    @Test func aRenamedSecretIsListedByItsNewNameAlone() async throws {
        let model = await unlockedModel()
        try await model.add("OLD_KEY", value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: project)
        let old = try #require(model.secrets(in: project).first)

        try await model.edit(old, name: "NEW_KEY", delivery: .injected, rule: nil, value: SecretValue("made-up-2"))
        #expect(model.secrets(in: project).map(\.name) == ["NEW_KEY"])
        let renamed = try #require(model.secrets([Secret.ID(scope: project, name: "NEW_KEY")]).first)
        #expect(renamed.delivery == .injected)
        #expect(try await model.value(of: renamed).text == "made-up-2")
    }

    @Test func namesTheSecretsOfASelectionThatAreStillThere() async throws {
        let model = await unlockedModel()
        try await model.add("B_KEY", value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: project)
        try await model.add("A_KEY", value: SecretValue("made-up-2"), delivery: .hostOnly, rule: nil, to: project)
        try await model.add("C_KEY", value: SecretValue("made-up-3"), delivery: .hostOnly, rule: nil, to: project)
        let selection = Set(["C_KEY", "A_KEY", "GONE"].map { Secret.ID(scope: project, name: $0) })

        #expect(model.secrets(selection).map(\.name) == ["A_KEY", "C_KEY"])
        #expect(model.secrets([]).isEmpty)
    }

    @Test func deletesSeveralSecretsAtOnce() async throws {
        let model = await unlockedModel()
        for name in ["A_KEY", "B_KEY", "C_KEY"] {
            try await model.add(name, value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: project)
        }
        let selection = Set(["A_KEY", "C_KEY"].map { Secret.ID(scope: project, name: $0) })

        try await model.delete(model.secrets(selection))
        #expect(model.secrets(in: project).map(\.name) == ["B_KEY"])
        #expect(try await TestService.client().secrets().filter { $0.scope == project }.map(\.name) == ["B_KEY"])
    }

    @Test func stopsAtTheFirstSecretTheServiceRefusesAndShowsWhatIsLeft() async throws {
        let model = await unlockedModel()
        for name in ["A_KEY", "B_KEY"] {
            try await model.add(name, value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: project)
        }
        let listed = model.secrets(in: project)
        let gone = Secret(scope: project, name: "GONE", delivery: .hostOnly, forwardingRule: nil, updatedAt: .now)

        let error = await #expect(throws: ServiceError.self) {
            try await model.setDelivery(.injected, of: [listed[0], gone, listed[1]])
        }
        #expect(error?.refusal?.status == 404)
        #expect(model.secrets(in: project).map(\.delivery) == [.injected, .hostOnly])
    }

    @Test func deletingASecretThatIsAlreadyGoneIsNoFailure() async throws {
        let model = await unlockedModel()
        for name in ["A_KEY", "B_KEY"] {
            try await model.add(name, value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: project)
        }
        let listed = model.secrets(in: project)
        let gone = Secret(scope: project, name: "GONE", delivery: .hostOnly, forwardingRule: nil, updatedAt: .now)

        try await model.delete([listed[0], gone, listed[1]])
        #expect(model.secrets(in: project).isEmpty)
    }

    @Test func givesSeveralSecretsADeliveryThatNeedsNoRule() async throws {
        let model = await unlockedModel()
        let rule = ForwardingRule(upstream: "https://api.example.test", header: "Authorization", template: "Bearer {value}")
        try await model.add("A_KEY", value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: project)
        try await model.add("B_KEY", value: SecretValue("made-up-2"), delivery: .forwarded, rule: rule, to: project)
        // Already Injected and no longer stored: sending it would be refused,
        // so the call passes only if it is left alone.
        let settled = Secret(scope: project, name: "GONE", delivery: .injected, forwardingRule: nil, updatedAt: .now)

        try await model.setDelivery(.injected, of: model.secrets(in: project) + [settled])
        let secrets = model.secrets(in: project)
        #expect(secrets.map(\.delivery) == [.injected, .injected])
        #expect(secrets.map(\.forwardingRule) == [nil, nil])
        #expect(try await model.value(of: secrets[1]).text == "made-up-2")
        #expect(Delivery.withoutRule == [.hostOnly, .injected])
    }

    @Test func keepsAProjectListedAfterItsLastSecretIsDeleted() async throws {
        let model = await unlockedModel()
        guard case .project(let name) = project else { return }
        #expect(model.addProject("Not A Project") == false)
        #expect(model.addProject(name))
        #expect(model.projects.contains(name))

        try await model.add("API_KEY", value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: project)
        try await model.delete(model.secrets(in: project))
        #expect(model.secrets(in: project).isEmpty)
        #expect(model.projects.contains(name))
    }

    @Test func storesEveryEntryOfAnImportedFile() async throws {
        let model = await unlockedModel()
        let file = try EnvFile(parsing: "API_KEY=made-up-1\nTOKEN=made-up-2\n")

        let result = try await model.importSecrets(from: file, into: project)
        #expect(result == ImportResult(added: ["API_KEY", "TOKEN"], updated: []))
        #expect(model.secrets(in: project).map(\.name).sorted() == ["API_KEY", "TOKEN"])
    }

    @Test func renamesAProjectWithItsSecrets() async throws {
        let model = await unlockedModel()
        guard case .project(let name) = project, case .project(let newName) = TestService.project() else { return }
        try await model.add("API_KEY", value: SecretValue("made-up-1"), delivery: .injected, rule: nil, to: project)

        try await model.renameProject(name, to: newName)
        #expect(model.projects.contains(name) == false)
        #expect(model.projects.contains(newName))
        #expect(model.secrets(in: project).isEmpty)
        let moved = try #require(model.secrets(in: .project(newName)).first)
        #expect(moved.delivery == .injected)
        #expect(try await model.value(of: moved).text == "made-up-1")
    }

    @Test func deletesAProjectWithItsSecrets() async throws {
        let model = await unlockedModel()
        guard case .project(let name) = project else { return }
        try await model.add("API_KEY", value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: project)
        try await model.add("TOKEN", value: SecretValue("made-up-2"), delivery: .hostOnly, rule: nil, to: project)

        try await model.deleteProject(name)
        #expect(model.projects.contains(name) == false)
        #expect(model.secrets(in: project).isEmpty)
        #expect(try await TestService.client().secrets().contains { $0.scope == project } == false)
    }

    @Test func renamesAndDeletesAProjectThatHasNoSecretYet() async throws {
        let model = await unlockedModel()
        guard case .project(let name) = project, case .project(let newName) = TestService.project() else { return }
        #expect(model.addProject(name))

        try await model.renameProject(name, to: newName)
        #expect(model.projects.contains(name) == false)
        #expect(model.projects.contains(newName))
        try await model.deleteProject(newName)
        #expect(model.projects.contains(newName) == false)
    }

    @Test func showsAFailureOverTheWindowUnlessItWasCancelled() async {
        let model = await unlockedModel()
        await model.attempt { throw CancellationError() }
        #expect(model.notice == nil)

        await model.attempt {
            try await model.add("lower", value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: project)
        }
        #expect(model.notice?.isEmpty == false)
        #expect(model.notice?.contains("made-up") == false)
        #expect(model.phase == .unlocked)
    }

    // MARK: Devices

    @Test func approvesAnotherDevice() async throws {
        let model = await unlockedModel()
        let other = try #require(DeviceCredential.generate())

        try await model.approveDevice(named: "Other Mac", role: .read, fingerprint: other.fingerprint)
        let listed = try #require(model.devices.first { $0.fingerprint == other.fingerprint })
        #expect(listed.approvedBy == .device(enrolled.fingerprint))
        #expect(listed.role == .read)
        #expect(model.isLastToManage(listed) == false)
        #expect(model.approver(of: listed) == "Test Mac")
        #expect(model.approver(of: try #require(model.devices.first { $0.isCurrent })) == "the Service Host")

        try await model.remove(listed)
        #expect(model.devices.contains { $0.fingerprint == other.fingerprint } == false)
        #expect(model.phase == .unlocked)
    }

    @Test func aRenamedDeviceIsListedAndNamedAsApproverByItsNewName() async throws {
        let own = try #require(DeviceCredential.generate())
        let other = try #require(DeviceCredential.generate())
        try await TestService.client().approveDevice(named: "Old Name", role: .manage, fingerprint: own.fingerprint)
        let model = model(MemoryCredentialStore([address: own]))
        await model.start()
        try await model.approveDevice(named: "Approved Mac", role: .run, fingerprint: other.fingerprint)

        try await model.rename(try #require(model.devices.first { $0.isCurrent }), to: "New Name")
        #expect(model.devices.first { $0.isCurrent }?.name == "New Name")
        let approved = try #require(model.devices.first { $0.fingerprint == other.fingerprint })
        #expect(model.approver(of: approved) == "New Name")

        await #expect(throws: ServiceError.self) { try await model.rename(approved, to: String(repeating: "a", count: 65)) }
        #expect(model.devices.first { $0.fingerprint == other.fingerprint }?.name == "Approved Mac")

        try await model.remove(approved)
        try await model.remove(try #require(model.devices.first { $0.isCurrent }))
    }

    @Test func removingThisMacDiscardsItsCredential() async throws {
        let own = try #require(DeviceCredential.generate())
        try await TestService.client().approveDevice(named: "Leaving Mac", role: .manage, fingerprint: own.fingerprint)
        let store = MemoryCredentialStore([address: own])
        let model = model(store)
        await model.start()

        try await model.remove(try #require(model.devices.first { $0.isCurrent }))
        #expect(model.phase == .notEnrolled)
        #expect(store.addresses.isEmpty)
        #expect(try await TestService.client().devices().contains { $0.fingerprint == own.fingerprint } == false)
    }

    @Test func noticesWhenAnotherDeviceRemovedThisMac() async throws {
        let own = try #require(DeviceCredential.generate())
        let other = try TestService.client()
        try await other.approveDevice(named: "Removed Mac", role: .manage, fingerprint: own.fingerprint)
        let store = MemoryCredentialStore([address: own])
        let model = model(store)
        await model.start()
        #expect(model.phase == .unlocked)

        try await other.removeDevice(own.fingerprint)
        let error = await #expect(throws: ServiceError.self) {
            try await model.add("API_KEY", value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: project)
        }
        #expect(error?.isNotEnrolled == true)
        #expect(model.phase == .awaitingApproval)
        #expect(model.secrets.isEmpty)
        #expect(store.addresses == [address])
    }

    // MARK: Copying a value out

    @Test func clearsACopiedValueWhenLocked() async {
        let model = await unlockedModel()
        model.copy(SecretValue("made-up-1"))
        #expect(pasteboard.text == "made-up-1")
        #expect(pasteboard.isConcealed)

        model.lock()
        #expect(pasteboard.text == nil)
    }

    @Test func leavesAloneWhatWasCopiedAfterwards() async {
        let model = await unlockedModel()
        model.copy(SecretValue("made-up-1"))
        pasteboard.copyElsewhere("something else")

        model.clearCopiedValue()
        #expect(pasteboard.text == "something else")
    }

    @Test func clearsPastedTextOnceItIsStoredUnlessSomethingElseWasCopied() async {
        let model = await unlockedModel()
        pasteboard.copyElsewhere("API_KEY=made-up-1")
        let pasted = model.pasteboardMark
        #expect(model.clearPasted(since: pasted))
        #expect(pasteboard.text == nil)

        pasteboard.copyElsewhere("API_KEY=made-up-1")
        let earlier = model.pasteboardMark
        pasteboard.copyElsewhere("something else")
        #expect(model.clearPasted(since: earlier) == false)
        #expect(pasteboard.text == "something else")
    }

    @Test func copiesTextThatIsNotSecretToStay() async throws {
        let model = await unlockedModel()
        try await model.add("A_KEY", value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: project)
        #expect(try await model.copyValue(of: #require(model.secrets(in: project).first)))
        #expect(pasteboard.isConcealed)

        model.copy(plain: "a fingerprint")
        model.clearCopiedValue()
        #expect(pasteboard.text == "a fingerprint")
        #expect(pasteboard.isConcealed == false)
    }

    @Test func spellsATypedNameTheWayNamesAre() {
        #expect(Secret.name(typed: "resend api-key") == "RESEND_API_KEY")
        #expect(Secret.isName(Secret.name(typed: "resend api-key")))
    }
}
