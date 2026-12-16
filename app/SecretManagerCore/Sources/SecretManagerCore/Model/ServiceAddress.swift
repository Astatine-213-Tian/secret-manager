import Foundation

/// Where the Secret Manager answers: a scheme, a host and an optional port.
/// It is HTTPS, whose certificate proves which service answers, or plain HTTP
/// to this Mac itself. One service has one spelling, because a credential
/// belongs to the address. The CLI's client.ParseAddress holds the same rule,
/// and both are tested with the same cases.
public struct ServiceAddress: Hashable, Sendable {
    public let scheme: String
    public let host: String
    public let port: Int?

    init(scheme: String, host: String, port: Int?) {
        self.scheme = scheme
        self.host = host
        self.port = port
    }

    /// Reads an address as a person types it. A path, a query or a user name
    /// is refused instead of dropped, so the text shown is the address used.
    public init?(_ text: String) {
        guard let address = Self.parse(text), address.scheme == "https" || address.isThisMac else { return nil }
        self = address
    }

    /// Why an address that is otherwise well formed cannot be used, or nil.
    public static func problem(with text: String) -> String? {
        guard let address = parse(text), address.scheme == "http", !address.isThisMac else { return nil }
        return "Use an https:// address. Over plain HTTP, anyone on the way could read your Secrets."
    }

    private var isThisMac: Bool {
        ["localhost", "127.0.0.1", "[::1]"].contains(host)
    }

    private static func parse(_ text: String) -> ServiceAddress? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              // A name, an IPv4 address or a bracketed IPv6 address, and
              // nothing two parsers could read as different hosts.
              let host = components.encodedHost?.lowercased(),
              host.wholeMatch(of: /[a-z0-9.\-]+|\[[0-9a-f:.]+\]/) != nil,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              components.path.isEmpty || components.path == "/"
        else { return nil }
        let usual = scheme == "https" ? 443 : 80
        return ServiceAddress(scheme: scheme, host: host, port: components.port == usual ? nil : components.port)
    }

    public var text: String {
        if let port { "\(scheme)://\(host):\(port)" } else { "\(scheme)://\(host)" }
    }

    func url(_ path: [String]) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.port = port
        return components.url?.appending(components: path)
    }
}

extension URL {
    fileprivate func appending(components: [String]) -> URL {
        components.reduce(self) { $0.appending(component: $1) }
    }
}
