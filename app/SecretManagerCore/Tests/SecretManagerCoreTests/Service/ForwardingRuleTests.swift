import Foundation
import Testing
@testable import SecretManagerCore

/// What the app offers and refuses of a Forwarding Rule, held against the
/// service: its store checks a rule's form, and only `/forward` refuses a
/// header a browser sends. Both answers below come before any upstream is
/// contacted.
@Suite(.enabled(if: TestService.isRunning, "run through scripts/test-service"), .tags(.networking), .timeLimit(.minutes(1)))
struct ForwardingRuleTests {
    let client: ServiceClient
    let project = TestService.project()

    init() throws {
        client = try TestService.client()
    }

    /// The refusal of a request through a Forwarded Secret from a device
    /// enrolled to run, whose Placeholder is in a header no rule here names.
    private func refusalOfForwarding(_ name: String) async throws -> Refused {
        struct Delivered: Decodable {
            struct Secret: Decodable { let name: String, placeholder: String?, path: String? }
            let secrets: [Secret]
        }
        guard case .project(let project) = project else { preconditionFailure("the suite works in a Project") }
        let runner = try #require(DeviceCredential.generate())
        try await client.approveDevice(named: "Test runner", role: .run, fingerprint: runner.fingerprint)
        let session = ServiceClient.makeSession()

        var ask = URLRequest(url: try #require(client.address.url(["run", project])))
        ask.setValue(runner.authorization, forHTTPHeaderField: "Authorization")
        let delivered = try JSONDecoder().decode(Delivered.self, from: try await session.data(for: ask).0)
        let secret = try #require(delivered.secrets.first { $0.name == name })
        #expect(secret.path == "/forward/\(project)/\(name)")

        var request = URLRequest(url: try #require(client.address.url(["forward", project, name, "v1"])))
        request.setValue(secret.placeholder, forHTTPHeaderField: "X-Elsewhere")
        let (data, response) = try await session.data(for: request)
        try await client.removeDevice(runner.fingerprint)
        let refusal = try JSONDecoder().decode(Refusal.self, from: data)
        return Refused(status: try #require(response as? HTTPURLResponse).statusCode, code: refusal.error.code)
    }

    @Test(arguments: DeliveryDraft.Attachment.allCases)
    func theServiceTakesEveryShapeTheAppOffers(attachment: DeliveryDraft.Attachment) async throws {
        var draft = DeliveryDraft()
        draft.delivery = .forwarded
        draft.upstream = "https://api.example.test"
        draft.attachment = attachment
        #expect(draft.isComplete)
        let name = TestService.name("SHAPE")

        try await client.add(name, value: SecretValue("made-up-1"), delivery: draft.delivery, rule: draft.rule, to: project)
        #expect(try await refusalOfForwarding(name) == Refused(status: 400, code: "header_missing"))
    }

    @Test(arguments: [
        "https://api.example.test", "https://api.example.test:8443", "http://task-tracker-api:3000",
        "https://127.0.0.1", "https://[2001:db8::1]:8443", "https://API.example.test", "https://api.example.test/",
    ])
    func theServiceStoresEveryUpstreamTheAppAccepts(upstream: String) async throws {
        var draft = DeliveryDraft()
        draft.delivery = .forwarded
        draft.upstream = upstream
        #expect(draft.isComplete)
        let name = TestService.name("UPSTREAM")

        try await client.add(name, value: SecretValue("made-up-1"), delivery: draft.delivery, rule: draft.rule, to: project)
        let stored = try #require(try await client.secrets().first { $0.scope == project && $0.name == name })
        #expect(stored.forwardingRule == draft.rule)
    }

    @Test(arguments: ForwardingRule.browserHeaders.sorted() + ["Sec-Fetch-Site", "If-None-Match"])
    func theServiceForwardsNothingOnAHeaderTheAppRefuses(header: String) async throws {
        #expect(ForwardingRule.isSentByBrowsers(header))
        let name = TestService.name("BROWSER")
        let rule = ForwardingRule(upstream: "https://api.example.test", header: header, template: "{value}")

        try await client.add(name, value: SecretValue("made-up-1"), delivery: .forwarded, rule: rule, to: project)
        #expect(try await refusalOfForwarding(name) == Refused(status: 403, code: "header_refused"))
    }
}
