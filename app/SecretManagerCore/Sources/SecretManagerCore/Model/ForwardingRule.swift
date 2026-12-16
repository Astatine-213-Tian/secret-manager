/// For a Forwarded Secret: the upstream, and the header and value template
/// that attach the Secret to a request.
public struct ForwardingRule: Codable, Hashable, Sendable {
    /// Where the Secret goes in a template.
    public static let placeholder = "{value}"

    public var upstream: String
    public var header: String
    public var template: String

    public init(upstream: String, header: String, template: String) {
        self.upstream = upstream
        self.header = header
        self.template = template
    }

    /// The header line the upstream receives, with `value` standing for the
    /// Secret.
    public func headerLine(with value: String) -> String {
        "\(header): \(template.replacing(Self.placeholder, with: value))"
    }

    /// Whether `header` is an HTTP header name, by the service's rule.
    public static func isHeaderName(_ header: String) -> Bool {
        !header.isEmpty && header.unicodeScalars.allSatisfy { scalar in
            scalar.isASCII && (scalar.properties.isAlphabetic || ("0"..."9").contains(scalar) || "!#$%&'*+.^_`|~-".unicodeScalars.contains(scalar))
        }
    }

    /// Whether a browser sends `header` for a web page by itself. The service
    /// forwards nothing on such a header, so a page cannot spend the Secret;
    /// this is its list.
    public static func isSentByBrowsers(_ header: String) -> Bool {
        let name = header.lowercased()
        return browserHeaders.contains(name) || name.hasPrefix("sec-") || name.hasPrefix("if-")
    }

    static let browserHeaders: Set<String> = [
        "accept", "accept-encoding", "accept-language", "cache-control", "connection", "content-language",
        "content-length", "content-type", "cookie", "dnt", "host", "pragma", "priority", "range", "referer",
        "upgrade-insecure-requests", "user-agent",
    ]
}
