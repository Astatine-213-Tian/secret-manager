import Foundation
import Testing
@testable import SecretManagerCore

struct SearchHitTests {
    private static let projects = ["gallery", "task-tracker"]

    private static let secrets = [
        secret("NTFY_TOPIC", in: .global),
        secret("TASK_TOKEN", in: .global),
        secret("API_KEY", in: .project("gallery")),
        secret("OPENROUTER_API_KEY", in: .project("task-tracker")),
        secret("KEYCHAIN_PROFILE", in: .project("task-tracker")),
        secret("MONKEY_PATCH", in: .project("task-tracker")),
        secret("NTFY_TOPIC", in: .project("task-tracker")),
    ]

    private static func secret(_ name: String, in scope: Scope) -> Secret {
        Secret(scope: scope, name: name, delivery: .hostOnly, forwardingRule: nil, updatedAt: .now)
    }

    /// What a search finds, as `scope` or `scope/NAME`.
    private func found(_ text: String) -> [String] {
        SearchHit.matching(text, projects: Self.projects, secrets: Self.secrets).map { hit in
            switch hit {
            case .scope(let scope): scope.title
            case .secret(let secret): "\(secret.scope.title)/\(secret.name)"
            }
        }
    }

    @Test func withNothingTypedTheScopesAreListedAndNoSecret() {
        #expect(found("") == ["Global", "gallery", "task-tracker"])
        #expect(found("  ") == ["Global", "gallery", "task-tracker"])
    }

    @Test(arguments: ["apikey", "api key", "API-KEY", "api_key", "key api"])
    func caseAndSeparatorsMakeNoDifference(text: String) {
        #expect(found(text) == ["gallery/API_KEY", "task-tracker/OPENROUTER_API_KEY"])
    }

    @Test func findsProjectsAndSecretsTogetherWithProjectsFirst() {
        #expect(found("task") == ["task-tracker", "Global/TASK_TOKEN"])
    }

    @Test func theClosestNameComesFirst() {
        // Where the name begins, then where a word of it begins, then inside.
        #expect(found("key") == ["task-tracker/KEYCHAIN_PROFILE", "gallery/API_KEY", "task-tracker/OPENROUTER_API_KEY", "task-tracker/MONKEY_PATCH"])
    }

    @Test func aProjectsNameNarrowsItsSecretsButDoesNotListThem() {
        #expect(found("gallery") == ["gallery"])
        #expect(found("gall api") == ["gallery/API_KEY"])
        #expect(found("global ntfy") == ["Global/NTFY_TOPIC"])
    }

    @Test func everyWordMustBeFound() {
        #expect(found("api nothing").isEmpty)
        #expect(found("gallery openrouter").isEmpty)
    }

    @Test func aNameInTwoScopesIsFoundInEach() {
        let hits = SearchHit.matching("ntfy", projects: Self.projects, secrets: Self.secrets)
        #expect(hits.count == 2)
        #expect(Set(hits.map(\.id)).count == 2)
    }
}
