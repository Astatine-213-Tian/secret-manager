import SecretManagerCore
import SwiftUI

/// Brings `NAME=value` lines into a Scope: first where they come from,
/// unless they were dropped or pasted on the list, then their names, before
/// every one of them is stored as a Secret.
struct ImportSheet: View {
    let scope: Scope
    @State private var pending: PendingImport?

    init(pending: PendingImport?, scope: Scope) {
        self.scope = scope
        _pending = State(initialValue: pending)
    }

    var body: some View {
        if let pending {
            ImportReview(pending: pending, scope: scope)
        } else {
            ImportSource(scope: scope, pending: $pending)
        }
    }
}
