import SecretManagerCore
import SwiftUI

extension Delivery {
    var systemImage: String {
        switch self {
        case .hostOnly: "lock.fill"
        case .injected: "terminal.fill"
        case .forwarded: "arrowshape.turn.up.right.fill"
        }
    }

    /// Orange marks Injected wherever it shows: the one Delivery that hands a
    /// command the real value.
    var tint: Color {
        switch self {
        case .hostOnly: .indigo
        case .injected: .orange
        case .forwarded: .blue
        }
    }
}
