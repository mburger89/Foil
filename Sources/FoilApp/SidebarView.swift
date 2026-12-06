import FoilVault
import MetalUI

/// The sidebar: the vault switcher, the quick actions, Favourites, Recents and the tree of pages.
struct SidebarView: Component {
    let model: VaultModel
    let app: AppModel?
    @State private var choosingVault = false
    /// The hidden title bar's band: the window buttons sit over its left end, and the switcher starts below it.
    @Environment(\.titleBarInsets) private var titleBarInsets

    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: Pixels(0)) {
            Spacer().frame(height: titleBarInsets.top)
            VaultSwitcher(name: model.name) { choosingVault = true }
            if model.finder.isSearchShown {
                SearchPane(finder: model.finder)
            } else {
                Button { model.finder.showSearch() } label: {
                    QuickAction(symbol: "magnifyingglass", title: "Search", shortcut: nil)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Search")
                Button { model.finder.showQuickOpen() } label: {
                    QuickAction(symbol: "doc.text", title: "Quick open", shortcut: "\u{2318}P")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Quick open")
                // New page arrives with Task 10; it is drawn and does nothing yet.
                QuickAction(symbol: "plus", title: "New page", shortcut: nil)
                SectionHeader(title: "Favourites")
                Placeholder(text: "None yet")
                SectionHeader(title: "Recents")
                Placeholder(text: "None yet")
                SectionHeader(title: "Pages")
                PageTree(model: model)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.sidebar)
        .fileImporter(isPresented: $choosingVault, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { _ = try? app?.openVault(at: url) }
        }
        .accessibilityIdentifier("sidebar")
    }
}

/// A 22 pt accent square with the vault's initial, its name and a chevron.
private struct VaultSwitcher: Component {
    let name: String
    let action: @MainActor () -> Void

    var content: some ElementGroup {
        Button(action: action) {
            HStack(spacing: Pixels(8)) {
                Text(String(name.prefix(1)).uppercased())
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: Pixels(22), height: Pixels(22))
                    .background(Palette.accent)
                    .cornerRadius(Pixels(5))
                Text(name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Palette.text)
                    .lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 10)).foregroundColor(Palette.secondary)
                Spacer()
            }
            .padding(.horizontal, Pixels(14))
            .frame(height: Pixels(40))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("vault-switcher")
    }
}

private struct QuickAction: Component {
    let symbol: String
    let title: String
    let shortcut: String?

    var content: some ElementGroup {
        HStack(spacing: Pixels(8)) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundColor(Palette.secondary)
                .frame(width: Pixels(18))
            Text(title).font(.system(size: 14)).foregroundColor(Palette.text)
            Spacer()
            if let shortcut {
                Text(shortcut).font(.system(size: 12)).foregroundColor(Palette.secondary)
            }
        }
        .padding(.horizontal, Pixels(14))
        .frame(height: Pixels(28))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SectionHeader: Component {
    let title: String

    var content: some ElementGroup {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(Palette.secondary)
            .padding(.horizontal, Pixels(14))
            .frame(height: Pixels(28), alignment: .bottomLeading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Placeholder: Component {
    let text: String

    var content: some ElementGroup {
        Text(text)
            .font(.system(size: 13))
            .foregroundColor(Palette.secondary)
            .padding(.horizontal, Pixels(14))
            .frame(height: Pixels(24))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The tree of pages: an outline `List` in a `ScrollView`, so only the rows in view are built.
struct PageTree: Component {
    let model: VaultModel

    var content: some ElementGroup {
        let selection = Binding<String?>(get: { model.selection }, set: { model.select($0) })
        return ScrollView {
            List(model.tree, children: \.children, selection: selection) { item in
                PageRow(item: item).equatable()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("page-tree")
    }
}

/// One tree row: a glyph and the title. A selected row is semibold.
struct PageRow: Component, Equatable {
    let item: VaultItem
    @Environment(\.backgroundProminence) private var prominence

    nonisolated static func == (lhs: PageRow, rhs: PageRow) -> Bool { lhs.item == rhs.item }

    var content: some ElementGroup {
        HStack(spacing: Pixels(6)) {
            Image(systemName: item.kind == .folder ? "folder" : "doc")
                .font(.system(size: 13))
                .foregroundColor(Palette.secondary)
                .frame(width: Pixels(16))
            Text(item.title)
                .font(.system(size: 14, weight: prominence == .increased ? .semibold : .regular))
                .foregroundColor(Palette.text)
                .lineLimit(1)
            Spacer()
        }
        .frame(height: Pixels(28))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("page:\(item.path)")
    }
}
