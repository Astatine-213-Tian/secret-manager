import Foundation
import SecretManagerCore

/// The service address the user last chose, or nil before the first. `-serviceAddress URL` on the
/// command line overrides it for one launch.
enum AddressPreference {
    private static let key = "serviceAddress"

    static func load() -> ServiceAddress? {
        UserDefaults.standard.string(forKey: key).flatMap(ServiceAddress.init)
    }

    static func save(_ address: ServiceAddress) {
        UserDefaults.standard.set(address.text, forKey: key)
    }
}
