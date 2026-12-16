import SecretManagerCore
import SwiftUI

/// One thing a search found: a Project with how many Secrets it holds, or a
/// Secret with where it is.
struct SearchRow: View {
    @Environment(AppModel.self) private var model
    let hit: SearchHit
    let isChosen: Bool
    let open: () -> Void

    private var title: String {
        switch hit {
        case .scope(let scope): scope.title
        case .secret(let secret): secret.name
        }
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: Layout.spacing) {
                switch hit {
                case .scope(let scope):
                    Image(systemName: scope == .global ? "globe" : "folder")
                        .foregroundStyle(.accentInk)
                        .frame(width: Layout.searchTile, height: Layout.searchTile)
                        .accessibilityHidden(true)
                case .secret(let secret):
                    IconTile(systemImage: secret.delivery.systemImage, tint: secret.delivery.tint, size: Layout.searchTile)
                }
                Text(title)
                    .fontWeight(.medium)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: Layout.spacing)
                Group {
                    switch hit {
                    case .scope(let scope): Text("^[\(model.secrets(in: scope).count) Secret](inflect: true)")
                    case .secret(let secret): Text(secret.scope.title)
                    }
                }
                .foregroundStyle(.secondary)
                .lineLimit(1)
                if isChosen {
                    Image(systemName: "return")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(SearchRowStyle(isChosen: isChosen))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
