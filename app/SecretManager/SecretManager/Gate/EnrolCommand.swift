import Foundation

/// The command that enrols the first Mac, as the service's own CLI takes it.
enum EnrolCommand {
    /// This Mac's name, reduced to characters that need no escaping inside
    /// double quotes in any shell the command passes through.
    static var suggestedDeviceName: String {
        let name = clean(Host.current().localizedName ?? "")
        return name.isEmpty ? "Mac" : name
    }

    static func text(fingerprint: String, deviceName: String) -> String {
        "secret-manager enrol \(fingerprint) \"\(clean(deviceName))\""
    }

    private static func clean(_ name: String) -> String {
        name.filter { $0.isASCII && ($0.isLetter || $0.isNumber || " -_.".contains($0)) }
            .trimmingCharacters(in: .whitespaces)
    }
}
