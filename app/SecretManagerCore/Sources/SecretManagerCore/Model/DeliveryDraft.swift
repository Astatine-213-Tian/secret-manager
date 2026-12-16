/// A Delivery and its Forwarding Rule while they are being edited. It holds
/// what the service accepts of a rule, so the app offers nothing the service
/// would refuse.
public struct DeliveryDraft: Equatable, Sendable {
    /// How a Forwarded Secret is attached to a request. A rule replaces one
    /// header and nothing else, so these are all the shapes there are.
    public enum Attachment: String, CaseIterable, Identifiable, Sendable {
        /// `Authorization: Bearer {value}`.
        case bearer
        /// The Secret alone, in a header of the upstream's choosing.
        case header
        /// Any header, with text around the Secret.
        case custom

        public var id: Self { self }

        public var title: String {
            switch self {
            case .bearer: "Bearer token"
            case .header: "API key header"
            case .custom: "Custom"
            }
        }
    }

    public static let bearerHeader = "Authorization"
    public static let bearerTemplate = "Bearer \(ForwardingRule.placeholder)"
    public static let keyHeader = "X-API-Key"

    public var delivery = Delivery.hostOnly
    public var upstream = ""
    public var header = Self.bearerHeader
    public var template = Self.bearerTemplate

    /// Choosing a shape fills in what it fixes. Custom starts from what the
    /// last shape sent.
    public var attachment = Attachment.bearer {
        didSet {
            switch attachment {
            case .bearer:
                header = Self.bearerHeader
                template = Self.bearerTemplate
            case .header:
                if oldValue == .bearer { header = Self.keyHeader }
                template = ForwardingRule.placeholder
            case .custom:
                break
            }
        }
    }

    /// A new Secret: Host-only, and a Bearer token once it is Forwarded.
    public init() {}

    public init(_ secret: Secret) {
        delivery = secret.delivery
        guard let rule = secret.forwardingRule else { return }
        upstream = rule.upstream
        header = rule.header
        template = rule.template
        if rule.header == Self.bearerHeader, rule.template == Self.bearerTemplate {
            attachment = .bearer
        } else if rule.template == ForwardingRule.placeholder {
            attachment = .header
        } else {
            attachment = .custom
        }
    }

    /// The rule to send: only a Forwarded Secret has one.
    public var rule: ForwardingRule? {
        guard delivery == .forwarded else { return nil }
        return ForwardingRule(upstream: trimmedUpstream, header: header.trimmingCharacters(in: .whitespaces), template: template)
    }

    /// Whether the service would accept the draft.
    public var isComplete: Bool {
        guard let rule else { return true }
        return upstreamCheck == .accepted && ForwardingRule.isHeaderName(rule.header)
            && !ForwardingRule.isSentByBrowsers(rule.header) && Self.isTemplate(rule.template)
    }

    /// Whether saving the draft would change the Secret.
    public func differs(from secret: Secret) -> Bool {
        delivery != secret.delivery || rule != secret.forwardingRule
    }

    // MARK: What is wrong with a field

    /// Why the upstream would be refused, or nil while it is empty or fine.
    public var upstreamProblem: String? {
        switch upstreamCheck {
        case .empty, .accepted: nil
        case .noScheme: "Start with https://, or http:// for a service beside the Secret Manager."
        case .hasPath:
            "Only the scheme, host and port go here, such as https://api.example.com. A path belongs in the Project's secrets.json."
        case .malformed: "An upstream is a scheme, host and optional port, such as https://api.example.com."
        }
    }

    /// What to know about an upstream the service accepts but may not send to.
    public var upstreamCaution: String? {
        upstreamCheck == .accepted && trimmedUpstream.hasPrefix("http://")
            ? "Plain HTTP is forwarded only to a host the Secret Manager was started with as a local upstream."
            : nil
    }

    public var headerProblem: String? {
        let header = header.trimmingCharacters(in: .whitespaces)
        if header.isEmpty { return nil }
        if !ForwardingRule.isHeaderName(header) { return "A header name is letters, digits and hyphens, with no space or colon." }
        if ForwardingRule.isSentByBrowsers(header) {
            return "Browsers send \(header) with any web page, so the Secret Manager forwards nothing on it. Use a header only an API client sets."
        }
        return nil
    }

    public var templateProblem: String? {
        template.isEmpty || Self.isTemplate(template)
            ? nil
            : "A template is one line holding \(ForwardingRule.placeholder) exactly once, where the Secret goes."
    }

    // MARK: Internals

    private enum UpstreamCheck {
        case empty, accepted, noScheme, hasPath, malformed
    }

    /// A slash after the host is what a pasted address usually ends in, and
    /// the service refuses it.
    private var trimmedUpstream: String {
        var text = upstream.trimmingCharacters(in: .whitespaces)
        while text.hasSuffix("/"), !text.hasSuffix("://") { text.removeLast() }
        return text
    }

    private var upstreamCheck: UpstreamCheck {
        let text = trimmedUpstream
        if text.isEmpty { return .empty }
        guard let scheme = ["https://", "http://"].first(where: text.hasPrefix) else { return .noScheme }
        let rest = text.dropFirst(scheme.count)
        if rest.contains(where: { "/?#".contains($0) }) { return .hasPath }

        let host: Substring
        let port: Substring?
        if rest.hasPrefix("[") {
            guard let close = rest.firstIndex(of: "]") else { return .malformed }
            host = rest[rest.index(after: rest.startIndex)..<close]
            let after = rest[rest.index(after: close)...]
            guard after.isEmpty || after.hasPrefix(":") else { return .malformed }
            port = after.isEmpty ? nil : after.dropFirst()
            guard host.contains(":"), host.allSatisfy({ $0.isHexDigit || $0 == ":" || $0 == "." }) else { return .malformed }
        } else {
            let parts = rest.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            host = parts[0]
            port = parts.count == 2 ? parts[1] : nil
            guard host.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-._".contains($0)) }) else { return .malformed }
        }
        guard !host.isEmpty else { return .malformed }
        if let port {
            guard port.count <= 5, port.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(port), (1...65535).contains(number)
            else { return .malformed }
        }
        return .accepted
    }

    private static func isTemplate(_ template: String) -> Bool {
        template.ranges(of: ForwardingRule.placeholder).count == 1
            && !template.unicodeScalars.contains { $0 == "\r" || $0 == "\n" || $0 == "\0" }
    }
}
