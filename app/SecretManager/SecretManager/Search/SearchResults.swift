import SecretManagerCore
import SwiftUI

/// What a search found, Projects above Secrets, with one row chosen.
struct SearchResults: View {
    let hits: [SearchHit]
    let chosen: SearchHit.ID?
    let open: (SearchHit) -> Void

    private var scopes: [SearchHit] {
        hits.filter { if case .scope = $0 { true } else { false } }
    }

    private var secrets: [SearchHit] {
        hits.filter { if case .secret = $0 { true } else { false } }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Layout.segmentInset) {
                    group("Projects", scopes)
                    group("Secrets", secrets)
                }
            }
            // Margins, not padding: a row scrolled to keeps clear of the edge.
            .contentMargins(Layout.cornerRadius, for: .scrollContent)
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: chosen) {
                if let chosen { proxy.scrollTo(chosen) }
            }
        }
    }

    @ViewBuilder
    private func group(_ title: String, _ hits: [SearchHit]) -> some View {
        if !hits.isEmpty {
            Text(title)
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundStyle(.secondary)
                .padding(.horizontal, Layout.fieldPadding)
                .padding(.top, Layout.cornerRadius)
                .padding(.bottom, Layout.labelSpacing)
                .accessibilityAddTraits(.isHeader)
            ForEach(hits) { hit in
                SearchRow(hit: hit, isChosen: hit.id == chosen) { open(hit) }
            }
        }
    }
}
