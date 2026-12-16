import SecretManagerCore
import SwiftUI

extension Role {
    var systemImage: String {
        switch self {
        case .manage: "laptopcomputer"
        case .read: "server.rack"
        case .run: "terminal.fill"
        }
    }

    /// Orange marks the one role that can change Secrets and let others in.
    var tint: Color {
        switch self {
        case .manage: .orange
        case .read: .indigo
        case .run: .blue
        }
    }
}
