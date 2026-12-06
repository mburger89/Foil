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
                NewPageRow { model.newPage(under: nil) }
                SectionHeader(title: "Favourites")
                ShortcutRows(model: model, paths: Array(model.favourites.prefix(Self.favouriteRows)), kind: "favourite")
                SectionHeader(title: "Recents")
                ShortcutRows(model: model, paths: Array(model.recents.prefix(Self.recentRows)), kind: "recent")
                SectionHeader(title: "Pages")
                PageTree(model: model)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.sidebar)
        .fileImporter(isPresented: $choosingVault, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { _ = try? app?.openVault(at: url) }
        }
        .alert(deleteTitle, isPresented: Binding(
            get: { model.pendingDelete != nil },
            set: { if !$0 { model.pendingDelete = nil } }
        )) {
            let target = model.pendingDelete
            Button("Move to Trash", role: .destructive) { if let target { model.delete(target) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The page and the pages inside it go to the Trash.")
        }
        .accessibilityIdentifier("sidebar")
    }

    /// The most rows each section shows, so the tree keeps the room.
    static let favouriteRows = 8
    static let recentRows = 5

    private var deleteTitle: String {
        "Delete \u{201C}\(model.pendingDelete.map { VaultModel.title(of: $0) } ?? "")\u{201D}?"
    }
}

/// The New page row: creates a page at the top level and opens it.
private struct NewPageRow: Component {
    let action: @MainActor () -> Void

    var content: some ElementGroup {
        Button(action: action) {
            HStack(spacing: Pixels(8)) {
                Image(systemName: "plus").font(.system(size: 13)).foregroundColor(Palette.secondary).frame(width: Pixels(18))
                Text("New page").font(.system(size: 14)).foregroundColor(Palette.text)
                Spacer()
            }
            .padding(.horizontal, Pixels(14))
            .frame(height: Pixels(28))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("New page")
        .accessibilityIdentifier("new-page")
    }
}

/// The rows of Favourites or Recents: a page glyph and the title; a click opens the page.
private struct ShortcutRows: Component {
    let model: VaultModel
    let paths: [String]
    let kind: String

    var content: some ElementGroup {
        if paths.isEmpty {
            Placeholder(text: "None yet")
        } else {
            ForEach(paths, id: \.self) { path in
                Button { model.select(path) } label: {
                    HStack(spacing: Pixels(6)) {
                        Image(systemName: "doc").font(.system(size: 13)).foregroundColor(Palette.secondary).frame(width: Pixels(16))
                        Text(VaultModel.title(of: path))
                            .font(.system(size: 14, weight: model.selection == path ? .semibold : .regular))
                            .foregroundColor(Palette.text)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, Pixels(14))
                    .frame(height: Pixels(28))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(model.selection == path ? Palette.selection : Color.clear)
                    .cornerRadius(Pixels(4))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(VaultModel.title(of: path))
                .accessibilityIdentifier("\(kind):\(path)")
            }
        }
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
                PageRow(item: item, isFavourite: model.isFavourite(item.path), model: model).equatable()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // A row dropped on the empty part of the tree goes to the top level; a row's own destination takes the rest.
        .dropDestination(for: String.self) { items, _ in
            guard let path = PageRow.draggedPath(items) else { return false }
            model.move(path, under: nil)
            return true
        }
        .accessibilityIdentifier("page-tree")
    }
}

/// One tree row: a glyph and the title. A selected row is semibold. It is a drag source for a move, a drop target for
/// moving a row inside it, and has a context menu.
struct PageRow: Component, Equatable {
    let item: VaultItem
    let isFavourite: Bool
    let model: VaultModel
    @Environment(\.backgroundProminence) private var prominence

    /// A dragged row is text that no other source offers by accident.
    static let dragPrefix = "foil-page:"

    /// The path of the row in a drop, or `nil` for a drop that is not one.
    static func draggedPath(_ items: [String]) -> String? {
        guard let text = items.first, text.hasPrefix(dragPrefix) else { return nil }
        return String(text.dropFirst(dragPrefix.count))
    }

    nonisolated static func == (lhs: PageRow, rhs: PageRow) -> Bool { lhs.item == rhs.item && lhs.isFavourite == rhs.isFavourite }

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
        .contextMenu {
            Button("New Page Inside") { model.newPage(under: item.path) }
            if item.kind == .page {
                Button("Rename") { model.beginRename(item.path) }
                Button(isFavourite ? "Remove from Favourites" : "Add to Favourites") { model.toggleFavourite(item.path) }
            }
            Button("Delete\u{2026}", role: .destructive) { model.requestDelete(item.path) }
        }
        .draggable(Self.dragPrefix + item.path)
        .dropDestination(for: String.self) { items, _ in
            guard let path = Self.draggedPath(items) else { return false }
            model.move(path, under: item.path)
            return true
        }
        .accessibilityIdentifier("page:\(item.path)")
    }
}
