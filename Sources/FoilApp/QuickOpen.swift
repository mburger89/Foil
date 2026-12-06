import FoilVault
import MetalUI

/// The quick open overlay: a dim layer over the window and a 600 wide panel, its top 96 below the window's.
struct QuickOpenOverlay: Component {
    let model: VaultModel

    var content: some ElementGroup {
        VStack(spacing: Pixels(0)) {
            Spacer().frame(height: Pixels(96))
            QuickOpenPanel(finder: model.finder)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.scrim)
        .onTapGesture { model.finder.closeQuickOpen() }
        .accessibilityIdentifier("quick-open")
    }
}

private struct QuickOpenPanel: Component {
    let finder: VaultFinder
    @FocusState private var focused: Bool

    var content: some ElementGroup {
        let query = Binding(get: { finder.quickQuery }, set: { finder.setQuickQuery($0) })
        VStack(alignment: .leading, spacing: Pixels(0)) {
            HStack(spacing: Pixels(10)) {
                Image(systemName: "magnifyingglass").font(.system(size: 16)).foregroundColor(Palette.secondary)
                TextField("Search pages", text: query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 17))
                    .focused($focused)
                    .onKeyPress(.upArrow) { finder.moveQuickSelection(by: -1); return .handled }
                    .onKeyPress(.downArrow) { finder.moveQuickSelection(by: 1); return .handled }
                    .onKeyPress(.return) { finder.openQuickSelection(); return .handled }
                    .onKeyPress(.escape) { finder.closeQuickOpen(); return .handled }
                    .onAppear { focused = true }
                    .accessibilityIdentifier("quick-open-field")
            }
            .padding(.horizontal, Pixels(18))
            .frame(height: Pixels(52))
            Rectangle().fill(Palette.hairline).frame(height: Pixels(1))
            if !finder.quickResults.isEmpty {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Pixels(0)) {
                        ForEach(Array(finder.quickResults.enumerated()), id: \.element.path) { entry in
                            QuickOpenRow(
                                hit: entry.element, query: finder.quickQuery, isSelected: entry.offset == finder.quickSelection
                            ) { finder.openQuickResult(at: entry.offset) }
                        }
                    }
                    .padding(.horizontal, Pixels(6))
                    .padding(.vertical, Pixels(6))
                }
                .frame(maxHeight: Pixels(36 * 12))
                Rectangle().fill(Palette.hairline).frame(height: Pixels(1))
            }
            Text("\u{2191}\u{2193} to move    \u{21B5} to open    esc to close")
                .font(.system(size: 12)).foregroundColor(Palette.secondary)
                .padding(.horizontal, Pixels(18))
                .frame(height: Pixels(34), alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: Pixels(600))
        .background(Palette.panel)
        .cornerRadius(Pixels(10))
        .overlay {
            RoundedRectangle(cornerRadius: Pixels(10)).strokeBorder(Palette.hairline, lineWidth: Pixels(1))
                .allowsHitTesting(false)
        }
        .shadow(radius: Pixels(40), y: Pixels(12))
        .onTapGesture {}   // a press on the panel is not a press on the dim layer
    }
}

private struct QuickOpenRow: Component {
    let hit: TitleHit
    let query: String
    let isSelected: Bool
    let action: @MainActor () -> Void

    var content: some ElementGroup {
        Button(action: action) {
            HStack(spacing: Pixels(10)) {
                Image(systemName: "doc").font(.system(size: 13)).foregroundColor(Palette.secondary).frame(width: Pixels(16))
                Highlight.text(
                    hit.title, marking: Highlight.positions(of: query, in: hit.title), size: 14, color: Palette.text)
                    .lineLimit(1)
                Spacer()
                Text(directory(of: hit.path)).font(.system(size: 13)).foregroundColor(Palette.secondary).lineLimit(1)
            }
            .padding(.horizontal, Pixels(12))
            .frame(height: Pixels(36))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? Palette.accentWash : .clear)
            .cornerRadius(Pixels(6))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("quick-open-row:\(hit.path)")
    }
}

/// `Projects/Foil.md` is `Projects`; a page at the top has no path to show.
private func directory(of path: String) -> String {
    let parts = path.split(separator: "/").dropLast()
    return parts.joined(separator: " / ")
}
