import FoilVault
import MetalUI

/// The sidebar's search pane: the field, the count and the hits. It takes the place of the quick actions and the tree.
struct SearchPane: Component {
    let finder: VaultFinder
    @FocusState private var focused: Bool

    var content: some ElementGroup {
        let query = Binding(get: { finder.searchQuery }, set: { finder.setSearchQuery($0) })
        VStack(alignment: .leading, spacing: Pixels(0)) {
            HStack(spacing: Pixels(6)) {
                Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundColor(Palette.secondary)
                TextField("Search", text: query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .focused($focused)
                    .onKeyPress(.escape) { finder.closeSearch(); return .handled }
                    .onAppear { focused = true }
                    .accessibilityIdentifier("search-field")
                if !finder.searchQuery.isEmpty {
                    Button { finder.setSearchQuery("") } label: {
                        Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundColor(.white)
                            .frame(width: Pixels(16), height: Pixels(16))
                            .background(Palette.secondary)
                            .cornerRadius(Pixels(8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, Pixels(8))
            .frame(width: Pixels(228), height: Pixels(32))
            .background(Palette.selection)
            .cornerRadius(Pixels(6))
            .overlay {
                RoundedRectangle(cornerRadius: Pixels(6))
                    .strokeBorder(focused ? Palette.accent : .clear, lineWidth: Pixels(2))
                    .allowsHitTesting(false)
            }
            .padding(.horizontal, Pixels(12))
            .padding(.vertical, Pixels(8))
            if !finder.searchQuery.isEmpty {
                Text(finder.searchResults.count == 1 ? "1 result" : "\(finder.searchResults.count) results")
                    .font(.system(size: 12)).foregroundColor(Palette.secondary)
                    .padding(.horizontal, Pixels(14))
                    .frame(height: Pixels(24), alignment: .leading)
                    .accessibilityIdentifier("search-count")
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Pixels(0)) {
                    ForEach(finder.searchResults, id: \.path) { hit in
                        SearchRow(hit: hit, query: finder.searchQuery) { finder.openSearchResult(hit.path) }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("search-results")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("search-pane")
    }
}

/// A hit: the title at 14 semibold and the line that matched at 13 secondary, the typed word in the text colour.
private struct SearchRow: Component {
    let hit: SearchHit
    let query: String
    let action: @MainActor () -> Void

    var content: some ElementGroup {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Pixels(2)) {
                Text(hit.title).font(.system(size: 14, weight: .semibold)).foregroundColor(Palette.text).lineLimit(1)
                if !hit.line.isEmpty {
                    Highlight.text(
                        hit.line, marking: Highlight.positions(of: firstWord(query), in: hit.line, subsequence: false),
                        size: 13, color: Palette.secondary, markColor: Palette.text, fill: Palette.searchHighlight)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, Pixels(14))
            .padding(.vertical, Pixels(6))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("search-row:\(hit.path)")
    }
}

private func firstWord(_ query: String) -> String {
    query.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
}
