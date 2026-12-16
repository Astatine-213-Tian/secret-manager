import Foundation
import Testing
@testable import SecretManagerCore

struct DeliveryDraftTests {
    private func secret(_ delivery: Delivery, _ rule: ForwardingRule? = nil) -> Secret {
        Secret(scope: .project("demo"), name: "API_KEY", delivery: delivery, forwardingRule: rule, updatedAt: .now)
    }

    private func forwarded(to upstream: String = "https://api.example.test") -> DeliveryDraft {
        var draft = DeliveryDraft()
        draft.delivery = .forwarded
        draft.upstream = upstream
        return draft
    }

    @Test func aNewForwardedSecretIsABearerTokenWithoutTyping() {
        let draft = forwarded()
        #expect(draft.attachment == .bearer)
        #expect(draft.rule == ForwardingRule(upstream: "https://api.example.test", header: "Authorization", template: "Bearer {value}"))
        #expect(draft.isComplete)
    }

    @Test func onlyAForwardedSecretHasARule() {
        var draft = forwarded()
        draft.delivery = .injected
        #expect(draft.rule == nil)
        #expect(draft.isComplete)
        #expect(DeliveryDraft().rule == nil)
    }

    @Test(arguments: [
        (ForwardingRule(upstream: "https://a.test", header: "Authorization", template: "Bearer {value}"), DeliveryDraft.Attachment.bearer),
        (ForwardingRule(upstream: "https://a.test", header: "X-Gallery-Token", template: "{value}"), .header),
        (ForwardingRule(upstream: "https://a.test", header: "Authorization", template: "Token {value}"), .custom),
        (ForwardingRule(upstream: "https://a.test", header: "authorization", template: "Bearer {value}"), .custom),
    ])
    func readsTheShapeOfAStoredRuleAndKeepsItAsStored(rule: ForwardingRule, attachment: DeliveryDraft.Attachment) {
        let stored = secret(.forwarded, rule)
        let draft = DeliveryDraft(stored)
        #expect(draft.attachment == attachment)
        #expect(draft.rule == rule)
        #expect(draft.differs(from: stored) == false)
    }

    @Test func choosingAShapeFillsInWhatItFixes() {
        var draft = forwarded()
        draft.attachment = .header
        #expect(draft.rule?.header == "X-API-Key")
        #expect(draft.rule?.template == "{value}")

        draft.header = "X-Gallery-Token"
        draft.attachment = .custom
        #expect(draft.rule?.header == "X-Gallery-Token")
        #expect(draft.rule?.template == "{value}")

        draft.template = "Token {value}"
        draft.attachment = .header
        #expect(draft.rule?.header == "X-Gallery-Token")
        #expect(draft.rule?.template == "{value}")

        draft.attachment = .bearer
        #expect(draft.rule?.header == "Authorization")
        #expect(draft.rule?.template == "Bearer {value}")
    }

    @Test(arguments: [
        "https://api.example.test", "https://api.example.test:8443", "http://task-tracker-api:3000",
        "https://127.0.0.1", "https://[2001:db8::1]:8443", "https://API.example.test",
    ])
    func acceptsASchemeHostAndPort(upstream: String) {
        let draft = forwarded(to: upstream)
        #expect(draft.upstreamProblem == nil)
        #expect(draft.isComplete)
        #expect(draft.rule?.upstream == upstream)
    }

    @Test func dropsTheSlashAPastedAddressEndsIn() {
        let draft = forwarded(to: " https://api.example.test/ ")
        #expect(draft.isComplete)
        #expect(draft.rule?.upstream == "https://api.example.test")
    }

    @Test(arguments: [
        "api.example.test", "HTTPS://api.example.test", "ftp://api.example.test",
        "https://api.example.test/v1", "https://api.example.test?key=1", "https://api.example.test/#top",
        "https://", "https://user@api.example.test", "https://api.example.test:", "https://api.example.test:99999",
        "https://api example.test", "https://[::1", "https://exämple.test",
    ])
    func saysWhyAnUpstreamWouldBeRefused(upstream: String) {
        let draft = forwarded(to: upstream)
        #expect(draft.upstreamProblem != nil)
        #expect(draft.isComplete == false)
    }

    @Test func anEmptyFieldIsIncompleteWithoutAComplaint() {
        var draft = forwarded(to: "")
        #expect(draft.upstreamProblem == nil)
        #expect(draft.isComplete == false)

        draft = forwarded()
        draft.attachment = .custom
        draft.header = ""
        draft.template = ""
        #expect(draft.headerProblem == nil)
        #expect(draft.templateProblem == nil)
        #expect(draft.isComplete == false)
    }

    @Test func warnsThatPlainHTTPReachesOnlyALocalUpstream() {
        #expect(forwarded(to: "http://task-tracker-api:3000").upstreamCaution != nil)
        #expect(forwarded(to: "https://api.example.test").upstreamCaution == nil)
        #expect(forwarded(to: "http://").upstreamCaution == nil)
    }

    @Test(arguments: ["Cookie", "user-agent", "Accept", "Content-Type", "Sec-Fetch-Site", "If-None-Match", "Host"])
    func refusesAHeaderABrowserSends(header: String) {
        var draft = forwarded()
        draft.attachment = .header
        draft.header = header
        #expect(draft.headerProblem?.contains(header) == true)
        #expect(draft.isComplete == false)
    }

    @Test(arguments: ["X API Key", "X-Api-Key:", "Clé"])
    func refusesWhatIsNotAHeaderName(header: String) {
        var draft = forwarded()
        draft.attachment = .header
        draft.header = header
        #expect(draft.headerProblem != nil)
        #expect(draft.isComplete == false)
    }

    @Test(arguments: ["Bearer", "{value} {value}", "Bearer {value}\nX-Other: 1", "{VALUE}"])
    func refusesATemplateWithoutExactlyOnePlaceholderOnOneLine(template: String) {
        var draft = forwarded()
        draft.attachment = .custom
        draft.template = template
        #expect(draft.templateProblem != nil)
        #expect(draft.isComplete == false)
    }

    @Test func tellsAnEditFromWhatIsStored() {
        let stored = secret(.hostOnly)
        var draft = DeliveryDraft(stored)
        #expect(draft.differs(from: stored) == false)

        // A rule typed and then abandoned is no edit.
        draft.delivery = .forwarded
        draft.upstream = "https://api.example.test"
        #expect(draft.differs(from: stored))
        draft.delivery = .hostOnly
        #expect(draft.differs(from: stored) == false)

        draft.delivery = .injected
        #expect(draft.differs(from: stored))
    }

    @Test func showsTheHeaderTheUpstreamReceives() {
        #expect(forwarded().rule?.headerLine(with: "•••") == "Authorization: Bearer •••")
    }
}
