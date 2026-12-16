import Foundation
import Testing
@testable import SecretManagerCore

/// The throwaway service `scripts/test-service` runs the tests against.
/// Tests share it and run in parallel, so each works under names of its own.
enum TestService {
    static let address = ProcessInfo.processInfo.environment["SECRET_MANAGER_TEST_URL"].flatMap(ServiceAddress.init)

    /// The made-up credential the script enrolled.
    static let credential: DeviceCredential? = {
        guard let hex = ProcessInfo.processInfo.environment["SECRET_MANAGER_TEST_CREDENTIAL"] else { return nil }
        var bytes = Data()
        var rest = Substring(hex)
        while let byte = UInt8(rest.prefix(2), radix: 16) {
            bytes.append(byte)
            rest = rest.dropFirst(2)
        }
        return DeviceCredential(bytes: bytes)
    }()

    static var isRunning: Bool { address != nil && credential != nil }

    static func client(as credential: DeviceCredential? = credential) throws -> ServiceClient {
        let address = try #require(address)
        let credential = try #require(credential)
        return ServiceClient(address: address, credential: credential, session: ServiceClient.makeSession())
    }

    /// A Project no other test uses.
    static func project() -> Scope {
        .project("test-" + UUID().uuidString.lowercased())
    }

    /// A Secret name no other test uses.
    static func name(_ stem: String) -> String {
        stem + "_" + UUID().uuidString.replacing("-", with: "").uppercased()
    }
}
