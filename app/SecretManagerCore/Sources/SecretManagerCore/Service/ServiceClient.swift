import Foundation

/// The app's side of the Secret Manager's admin surface, as one Enrolled
/// Device at one address. Every call throws `ServiceError`, or
/// `CancellationError` when its task is cancelled.
public struct ServiceClient: Sendable {
    public let address: ServiceAddress
    private let credential: DeviceCredential
    private let session: URLSession

    public init(address: ServiceAddress, credential: DeviceCredential, session: URLSession) {
        self.address = address
        self.credential = credential
        self.session = session
    }

    /// A session that keeps nothing: no response cache, no cookies and no
    /// stored credentials, in memory or on disk.
    public static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 15
        // The Mac's proxy settings do not apply: a proxy would be handed a
        // plain HTTP request to this Mac, credential included.
        configuration.connectionProxyDictionary = [
            kCFNetworkProxiesHTTPEnable: false, kCFNetworkProxiesHTTPSEnable: false, kCFNetworkProxiesSOCKSEnable: false,
            kCFNetworkProxiesProxyAutoConfigEnable: false, kCFNetworkProxiesProxyAutoDiscoveryEnable: false,
        ]
        return URLSession(configuration: configuration, delegate: RedirectRefusal(), delegateQueue: nil)
    }

    /// A redirect would carry the request, and what it holds, to an address
    /// this Mac never enrolled with.
    private final class RedirectRefusal: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    public var fingerprint: Fingerprint { credential.fingerprint }

    // MARK: Secrets

    public func secrets() async throws -> [Secret] {
        struct Answer: Decodable { let secrets: [Secret] }
        return try await decode(Answer.self, from: send("GET", ["admin", "secrets"])).secrets
    }

    public func value(of name: String, in scope: Scope) async throws -> SecretValue {
        struct Answer: Decodable { let value: String }
        return SecretValue(try await decode(Answer.self, from: send("GET", scope.path + ["secrets", name])).value)
    }

    public func add(
        _ name: String, value: SecretValue, delivery: Delivery, rule: ForwardingRule?, to scope: Scope
    ) async throws {
        struct Body: Encodable {
            let name: String
            let value: String
            let delivery: Delivery
            let forwardingRule: ForwardingRule?
        }
        let body = Body(name: name, value: value.text, delivery: delivery, forwardingRule: rule)
        try await send("POST", scope.path + ["secrets"], body: body, expecting: 201)
    }

    /// Replaces the Delivery and the Forwarding Rule together, and the name
    /// and the value when those are given.
    public func edit(
        _ name: String, in scope: Scope, newName: String? = nil, delivery: Delivery, rule: ForwardingRule?, value: SecretValue?
    ) async throws {
        struct Body: Encodable {
            let name: String?
            let value: String?
            let delivery: Delivery
            let forwardingRule: ForwardingRule?
        }
        let body = Body(name: newName, value: value?.text, delivery: delivery, forwardingRule: rule)
        try await send("PUT", scope.path + ["secrets", name], body: body)
    }

    public func delete(_ name: String, in scope: Scope) async throws {
        try await send("DELETE", scope.path + ["secrets", name], expecting: 204)
    }

    /// Stores every `NAME=value` line of `content` in one scope, all or none.
    public func importContent(_ content: String, into scope: Scope) async throws -> ImportResult {
        struct Body: Encodable { let content: String }
        return try await decode(ImportResult.self, from: send("POST", scope.path + ["import"], body: Body(content: content)))
    }

    // MARK: Projects

    /// Moves every Secret of a Project to a name that holds none.
    public func renameProject(_ name: String, to newName: String) async throws {
        struct Body: Encodable { let name: String }
        try await send("POST", Scope.project(name).path + ["rename"], body: Body(name: newName), expecting: 204)
    }

    /// Deletes every Secret of a Project, and with them the Project.
    public func deleteProject(_ name: String) async throws {
        try await send("DELETE", Scope.project(name).path, expecting: 204)
    }

    // MARK: Devices

    public func devices() async throws -> [Device] {
        struct Answer: Decodable { let devices: [Device] }
        return try await decode(Answer.self, from: send("GET", ["admin", "devices"])).devices
    }

    public func approveDevice(named name: String, role: Role, fingerprint: Fingerprint) async throws {
        struct Body: Encodable {
            let name: String
            let role: Role
            let fingerprint: String
        }
        try await send("POST", ["admin", "devices"], body: Body(name: name, role: role, fingerprint: fingerprint.hex), expecting: 201)
    }

    public func renameDevice(_ fingerprint: Fingerprint, to name: String) async throws {
        struct Body: Encodable { let name: String }
        try await send("PUT", ["admin", "devices", fingerprint.hex], body: Body(name: name))
    }

    public func removeDevice(_ fingerprint: Fingerprint) async throws {
        try await send("DELETE", ["admin", "devices", fingerprint.hex], expecting: 204)
    }

    // MARK: Requests

    @discardableResult
    private func send(_ method: String, _ path: [String], expecting status: Int = 200) async throws -> Data {
        try await send(method, path, body: Data?.none, expecting: status)
    }

    @discardableResult
    private func send(
        _ method: String, _ path: [String], body: (some Encodable)?, expecting status: Int = 200
    ) async throws -> Data {
        guard let url = address.url(path) else {
            throw ServiceError.unexpected("\(address.text) is not an address a request can be sent to.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(credential.authorization, forHTTPHeaderField: "Authorization")
        if let body {
            let encoder = JSONEncoder()
            encoder.keyEncodingStrategy = .convertToSnakeCase
            // Encoding these bodies cannot fail: they hold strings only.
            request.httpBody = try? encoder.encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw ServiceError.unreachable("The Secret Manager at \(address.text) could not be reached: \(error.localizedDescription)")
        }
        guard let answered = (response as? HTTPURLResponse)?.statusCode else {
            throw ServiceError.unexpected("The Secret Manager's answer was not an HTTP response.")
        }
        guard answered == status else {
            guard let refusal = try? JSONDecoder().decode(Refusal.self, from: data) else {
                throw ServiceError.unexpected("The Secret Manager answered \(answered) without saying why.")
            }
            throw ServiceError.refused(status: answered, code: refusal.error.code, message: refusal.error.message)
        }
        return data
    }

    /// A failure to read an answer is reported without the decoder's own
    /// error, which could quote what it was reading.
    private func decode<Answer: Decodable>(_ type: Answer.Type, from data: Data) throws -> Answer {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw ServiceError.unexpected("The Secret Manager's answer could not be read.")
        }
    }
}
