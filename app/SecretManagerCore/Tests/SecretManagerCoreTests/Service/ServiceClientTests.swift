import Foundation
import Network
import Testing
@testable import SecretManagerCore

@Suite(.enabled(if: TestService.isRunning, "run through scripts/test-service"), .tags(.networking), .timeLimit(.minutes(1)))
struct ServiceClientTests {
    let client: ServiceClient
    let project = TestService.project()

    init() throws {
        client = try TestService.client()
    }

    @Test func storesAndReturnsASecret() async throws {
        try await client.add("API_KEY", value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: project)

        let listed = try #require(try await client.secrets().first { $0.scope == project })
        #expect(listed.name == "API_KEY")
        #expect(listed.delivery == .hostOnly)
        #expect(listed.forwardingRule == nil)
        #expect(abs(listed.updatedAt.timeIntervalSinceNow) < 60)
        #expect(try await client.value(of: "API_KEY", in: project).text == "made-up-1")
    }

    @Test func storesAGlobalSecret() async throws {
        let name = TestService.name("GLOBAL")
        try await client.add(name, value: SecretValue("made-up-1"), delivery: .injected, rule: nil, to: .global)

        let listed = try #require(try await client.secrets().first { $0.name == name })
        #expect(listed.scope == .global)
        #expect(listed.delivery == .injected)
        #expect(try await client.value(of: name, in: .global).text == "made-up-1")

        try await client.delete(name, in: .global)
        #expect(try await client.secrets().contains { $0.name == name } == false)
    }

    @Test func editsDeliveryRuleAndValue() async throws {
        try await client.add("API_KEY", value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: project)
        let rule = ForwardingRule(upstream: "https://api.example.test", header: "Authorization", template: "Bearer {value}")

        try await client.edit("API_KEY", in: project, delivery: .forwarded, rule: rule, value: nil)
        var listed = try #require(try await client.secrets().first { $0.scope == project })
        #expect(listed.delivery == .forwarded)
        #expect(listed.forwardingRule == rule)
        #expect(try await client.value(of: "API_KEY", in: project).text == "made-up-1")

        try await client.edit("API_KEY", in: project, delivery: .injected, rule: nil, value: SecretValue("made-up-2"))
        listed = try #require(try await client.secrets().first { $0.scope == project })
        #expect(listed.delivery == .injected)
        #expect(listed.forwardingRule == nil)
        #expect(try await client.value(of: "API_KEY", in: project).text == "made-up-2")
    }

    @Test func renamesASecretAndKeepsItsValue() async throws {
        try await client.add("OLD_KEY", value: SecretValue("made-up-1"), delivery: .injected, rule: nil, to: project)
        try await client.add("TAKEN", value: SecretValue("made-up-2"), delivery: .hostOnly, rule: nil, to: project)

        try await client.edit("OLD_KEY", in: project, newName: "NEW_KEY", delivery: .injected, rule: nil, value: nil)
        #expect(try await client.value(of: "NEW_KEY", in: project).text == "made-up-1")
        let listed = try await client.secrets().filter { $0.scope == project }
        #expect(listed.map(\.name).sorted() == ["NEW_KEY", "TAKEN"])

        let error = await #expect(throws: ServiceError.self) {
            try await client.edit("NEW_KEY", in: project, newName: "TAKEN", delivery: .injected, rule: nil, value: nil)
        }
        #expect(error?.refusal == Refused(status: 409, code: "already_exists"))
    }

    @Test func deletesASecret() async throws {
        try await client.add("API_KEY", value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: project)
        try await client.delete("API_KEY", in: project)
        #expect(try await client.secrets().contains { $0.scope == project } == false)
    }

    @Test func importsAFileAllOrNothing() async throws {
        try await client.add("OLD", value: SecretValue("made-up-1"), delivery: .injected, rule: nil, to: project)

        let result = try await client.importContent("OLD=made-up-2\nNEW=made-up-3\n", into: project)
        #expect(result == ImportResult(added: ["NEW"], updated: ["OLD"]))
        #expect(try await client.value(of: "OLD", in: project).text == "made-up-2")
        let listed = try await client.secrets().filter { $0.scope == project }
        #expect(listed.map(\.name).sorted() == ["NEW", "OLD"])
        #expect(listed.first { $0.name == "OLD" }?.delivery == .injected)
        #expect(listed.first { $0.name == "NEW" }?.delivery == .hostOnly)

        let error = await #expect(throws: ServiceError.self) {
            try await client.importContent("THIRD=made-up-4\nnot an entry\n", into: project)
        }
        #expect(error?.localizedDescription.contains("made-up") == false)
        #expect(try await client.secrets().filter { $0.scope == project }.count == 2)
    }

    @Test func renamesAndDeletesAProject() async throws {
        guard case .project(let name) = project, case .project(let newName) = TestService.project() else { return }
        let renamed = Scope.project(newName)
        try await client.add("API_KEY", value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: project)

        try await client.renameProject(name, to: newName)
        #expect(try await client.secrets().contains { $0.scope == project } == false)
        #expect(try await client.value(of: "API_KEY", in: renamed).text == "made-up-1")

        var error = await #expect(throws: ServiceError.self) { try await client.renameProject(name, to: "unused-" + newName) }
        #expect(error?.refusal == Refused(status: 404, code: "not_found"))
        try await client.add("API_KEY", value: SecretValue("made-up-2"), delivery: .hostOnly, rule: nil, to: project)
        error = await #expect(throws: ServiceError.self) { try await client.renameProject(name, to: newName) }
        #expect(error?.refusal == Refused(status: 409, code: "already_exists"))

        try await client.deleteProject(newName)
        #expect(try await client.secrets().contains { $0.scope == renamed } == false)
        #expect(try await client.value(of: "API_KEY", in: project).text == "made-up-2")
    }

    @Test func reportsWhatTheServiceRefuses() async throws {
        try await client.add("API_KEY", value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: project)

        var error = await #expect(throws: ServiceError.self) {
            try await client.add("API_KEY", value: SecretValue("made-up-2"), delivery: .hostOnly, rule: nil, to: project)
        }
        #expect(error?.refusal == Refused(status: 409, code: "already_exists"))

        error = await #expect(throws: ServiceError.self) { try await client.value(of: "ABSENT", in: project) }
        #expect(error?.refusal == Refused(status: 404, code: "not_found"))

        error = await #expect(throws: ServiceError.self) {
            try await client.add("lower", value: SecretValue("made-up-1"), delivery: .hostOnly, rule: nil, to: project)
        }
        #expect(error?.refusal == Refused(status: 400, code: "invalid_request"))

        error = await #expect(throws: ServiceError.self) {
            try await client.add("FORWARDED", value: SecretValue("made-up-1"), delivery: .forwarded, rule: nil, to: project)
        }
        #expect(error?.refusal == Refused(status: 400, code: "invalid_request"))
        #expect(error?.localizedDescription.isEmpty == false)
    }

    @Test func isRefusedWithoutAnEnrolledCredential() async throws {
        let credential = try #require(DeviceCredential.generate())
        let stranger = try TestService.client(as: credential)
        let error = await #expect(throws: ServiceError.self) { try await stranger.secrets() }
        #expect(error?.refusal == Refused(status: 401, code: "device_not_enrolled"))
        #expect(error?.isNotEnrolled == true)
    }

    @Test func approvesAndRemovesADevice() async throws {
        let credential = try #require(DeviceCredential.generate())
        let newcomer = try TestService.client(as: credential)

        try await client.approveDevice(named: "Second Mac", role: .manage, fingerprint: credential.fingerprint)
        let listed = try #require(try await client.devices().first { $0.fingerprint == credential.fingerprint })
        #expect(listed.name == "Second Mac")
        #expect(listed.approvedBy == .device(client.fingerprint))
        #expect(listed.isCurrent == false)
        #expect(try await newcomer.devices().first { $0.isCurrent }?.fingerprint == credential.fingerprint)

        try await client.removeDevice(credential.fingerprint)
        let error = await #expect(throws: ServiceError.self) { try await newcomer.devices() }
        #expect(error?.isNotEnrolled == true)
    }

    @Test func renamesADeviceAndLeavesTheRestOfIt() async throws {
        let credential = try #require(DeviceCredential.generate())
        try await client.approveDevice(named: "Second Mac", role: .run, fingerprint: credential.fingerprint)
        let before = try #require(try await client.devices().first { $0.fingerprint == credential.fingerprint })

        try await client.renameDevice(credential.fingerprint, to: "Kitchen Mac")
        let after = try #require(try await client.devices().first { $0.fingerprint == credential.fingerprint })
        #expect(after.name == "Kitchen Mac")
        #expect(after.role == .run)
        #expect(after.enrolledAt == before.enrolledAt)

        try await client.removeDevice(credential.fingerprint)
        let error = await #expect(throws: ServiceError.self) {
            try await client.renameDevice(credential.fingerprint, to: "Nobody")
        }
        #expect(error?.refusal == Refused(status: 404, code: "not_found"))
    }

    @Test func listsTheDeviceRootEnrolled() async throws {
        let current = try #require(try await client.devices().first { $0.isCurrent })
        #expect(current.fingerprint == client.fingerprint)
        #expect(current.approvedBy == .root)
        #expect(current.role == .manage)
        #expect(current.name == "Test Mac")
    }

    @Test func reportsAServiceThatDoesNotAnswer() async throws {
        let nowhere = try #require(ServiceAddress("http://127.0.0.1:1"))
        let credential = try #require(DeviceCredential.generate())
        let client = ServiceClient(address: nowhere, credential: credential, session: ServiceClient.makeSession())
        let error = await #expect(throws: ServiceError.self) { try await client.secrets() }
        guard case .unreachable = error else {
            Issue.record("expected an unreachable service, got \(String(describing: error))")
            return
        }
    }

    /// The redirect leads to the real service, whose answer would be taken.
    @Test func followsNoRedirect() async throws {
        let target = try #require(TestService.address).text + "/admin/secrets"
        let listener = try NWListener(using: .tcp, on: .any)
        defer { listener.cancel() }
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { _, _, _, _ in
                let answer = "HTTP/1.1 307 Temporary Redirect\r\nLocation: \(target)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                connection.send(content: Data(answer.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        let port = await withCheckedContinuation { continuation in
            listener.stateUpdateHandler = { state in
                if state == .ready { continuation.resume(returning: listener.port?.rawValue) }
            }
            listener.start(queue: .global())
        }
        let opened = try #require(port)
        let address = try #require(ServiceAddress("http://127.0.0.1:\(opened)"))
        let redirected = ServiceClient(
            address: address, credential: try #require(TestService.credential), session: ServiceClient.makeSession()
        )
        let error = await #expect(throws: ServiceError.self) { try await redirected.secrets() }
        #expect(error?.localizedDescription.contains("307") == true)
    }

    @Test func keepsNoAnswerOnDisk() {
        let configuration = ServiceClient.makeSession().configuration
        #expect(configuration.urlCache == nil)
        #expect(configuration.httpCookieStorage == nil)
        #expect(configuration.urlCredentialStorage == nil)
    }
}
