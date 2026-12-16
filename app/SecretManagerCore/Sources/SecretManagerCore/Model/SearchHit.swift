/// What a search of the store's names finds: a Scope or a Secret. A search
/// reads names and nothing else; no value is fetched for it.
public enum SearchHit: Identifiable, Hashable, Sendable {
    case scope(Scope)
    case secret(Secret)

    public enum ID: Hashable, Sendable {
        case scope(Scope)
        case secret(Secret.ID)
    }

    public var id: ID {
        switch self {
        case .scope(let scope): .scope(scope)
        case .secret(let secret): .secret(secret.id)
        }
    }

    /// The Scopes, then the Secrets, that hold every word of `text`, each
    /// kind with its closest names first. Case, `_`, `-` and spaces make no
    /// difference: `apikey`, `api key` and `API-KEY` all find `API_KEY`.
    ///
    /// A word may be found in a Secret's Scope when another is found in its
    /// name, so `gallery api` finds the `API_KEY` of `gallery` alone. With
    /// no word typed, the Scopes are listed and no Secret is.
    public static func matching(_ text: String, projects: [String], secrets: [Secret]) -> [SearchHit] {
        let scopes = [Scope.global] + projects.map(Scope.project)
        let words = SearchName.words(of: text)
        guard !words.isEmpty else { return scopes.map(SearchHit.scope) }

        let foundScopes = scopes.compactMap { scope -> (hit: SearchHit, distance: Int)? in
            let name = SearchName(scope.title)
            let distances = words.compactMap(name.distance)
            guard distances.count == words.count, let farthest = distances.max() else { return nil }
            return (.scope(scope), farthest)
        }
        let foundSecrets = secrets.compactMap { secret -> (hit: SearchHit, distance: Int)? in
            let name = SearchName(secret.name)
            let scope = SearchName(secret.scope.title)
            var isNamed = false
            var farthest = 0
            for word in words {
                if let distance = name.distance(to: word) {
                    isNamed = true
                    farthest = max(farthest, distance)
                } else if scope.distance(to: word) != nil {
                    farthest = max(farthest, SearchName.elsewhere)
                } else {
                    return nil
                }
            }
            return isNamed ? (.secret(secret), farthest) : nil
        }
        return (closestFirst(foundScopes) + closestFirst(foundSecrets)).map(\.hit)
    }

    /// Names equally close keep the order they are listed in.
    private static func closestFirst(_ found: [(hit: SearchHit, distance: Int)]) -> [(hit: SearchHit, distance: Int)] {
        found.enumerated()
            .sorted { ($0.element.distance, $0.offset) < ($1.element.distance, $1.offset) }
            .map(\.element)
    }
}
