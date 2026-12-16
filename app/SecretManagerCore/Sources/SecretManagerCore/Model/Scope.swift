/// Where a Secret applies: global, or one Project.
public enum Scope: Hashable, Sendable {
    case global
    case project(String)

    public var title: String {
        switch self {
        case .global: "Global"
        case .project(let name): name
        }
    }

    var path: [String] {
        switch self {
        case .global: ["admin", "global"]
        case .project(let name): ["admin", "projects", name]
        }
    }

    /// Lower-case letters, digits and single hyphens, up to 64 characters.
    public static func isProjectName(_ name: String) -> Bool {
        let parts = name.split(separator: "-", omittingEmptySubsequences: false)
        return name.count <= 64 && parts.allSatisfy { part in
            !part.isEmpty && part.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber) }
        }
    }
}
