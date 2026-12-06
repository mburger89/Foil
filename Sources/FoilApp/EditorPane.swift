import Foundation
import FoilVault
import MetalUI

/// The right half: the top bar, a notice when there is one, and the page column.
struct EditorPane: Component {
    let model: VaultModel

    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: Pixels(0)) {
            TopBar(model: model)
            if let notice = model.notice {
                NoticeBar(notice: notice, dismiss: { model.notice = nil }, openCopy: { model.openConflictCopy() })
            }
            PageColumn(model: model)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.editor)
    }
}

/// 44 tall: back and forward, the breadcrumb, and on the right when the page was last edited and the favourite star.
private struct TopBar: Component {
    let model: VaultModel
    /// Where the window buttons sit on the right (SDL), and the band's height: the bar is at least as tall as the band.
    @Environment(\.titleBarInsets) private var titleBarInsets

    var content: some ElementGroup {
        HStack(spacing: Pixels(4)) {
            NavButton(glyph: "\u{2039}", label: "Back", enabled: model.history.canGoBack) { model.goBack() }
            NavButton(glyph: "\u{203A}", label: "Forward", enabled: model.history.canGoForward) { model.goForward() }
            Breadcrumb(path: model.selection)
            Spacer()
            if let edited = model.editedAt {
                Text(editedText(edited, now: model.clock.now()))
                    .font(.system(size: 13)).foregroundColor(Palette.secondary)
                    .accessibilityIdentifier("edited")
            }
            FavouriteStar(model: model)
        }
        .padding(Edges(top: Pixels(0), right: Pixels(16) + titleBarInsets.right, bottom: Pixels(0), left: Pixels(16)))
        .frame(height: Pixels(max(44, titleBarInsets.top.value)))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("top-bar")
    }
}

/// The star at the top right: filled with the accent when the open page is a favourite.
private struct FavouriteStar: Component {
    let model: VaultModel

    var content: some ElementGroup {
        let isFavourite = model.isFavourite(model.selection)
        Button {
            if let path = model.selection { model.toggleFavourite(path) }
        } label: {
            Image(systemName: isFavourite ? "star.fill" : "star")
                .font(.system(size: 14))
                .foregroundColor(isFavourite ? Palette.accent : Palette.secondary)
                .frame(width: Pixels(28), height: Pixels(28))
        }
        .buttonStyle(.plain)
        .disabled(model.document == nil)
        .padding(.leading, Pixels(8))
        .accessibilityLabel(isFavourite ? "Remove from favourites" : "Add to favourites")
        .accessibilityIdentifier("favourite-star")
    }
}

private struct NavButton: Component {
    let glyph: String
    let label: String
    let enabled: Bool
    let action: @MainActor () -> Void

    var content: some ElementGroup {
        Button(action: action) {
            Text(glyph).font(.system(size: 22))
                .foregroundColor(enabled ? Palette.text : Palette.secondary)
                .frame(width: Pixels(28), height: Pixels(28))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

/// `Projects / Foil`: the last segment in the text colour, the rest secondary.
private struct Breadcrumb: Component {
    let path: String?

    var content: some ElementGroup {
        let parts = crumbs(path)
        HStack(spacing: Pixels(6)) {
            ForEach(Array(parts.enumerated()), id: \.offset) { entry in
                if entry.offset > 0 { Text("/").font(.system(size: 14)).foregroundColor(Palette.secondary) }
                Text(entry.element)
                    .font(.system(size: 14))
                    .foregroundColor(entry.offset == parts.count - 1 ? Palette.text : Palette.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.leading, Pixels(8))
        .accessibilityIdentifier("breadcrumb")
    }
}

/// The path's segments without the `.md`: `Projects/Foil.md` is `["Projects", "Foil"]`.
func crumbs(_ path: String?) -> [String] {
    guard let path else { return [] }
    var parts = path.split(separator: "/").map(String.init)
    if let last = parts.last, last.lowercased().hasSuffix(".md") { parts[parts.count - 1] = String(last.dropLast(3)) }
    return parts
}

/// "Edited just now", "Edited 2m ago", "Edited 3h ago", "Edited 5d ago".
func editedText(_ date: Date, now: Date) -> String {
    let seconds = Int(now.timeIntervalSince(date))
    if seconds < 60 { return "Edited just now" }
    if seconds < 3600 { return "Edited \(seconds / 60)m ago" }
    if seconds < 86_400 { return "Edited \(seconds / 3600)h ago" }
    return "Edited \(seconds / 86_400)d ago"
}

/// The amber notice under the top bar.
private struct NoticeBar: Component {
    let notice: VaultNotice
    let dismiss: @MainActor () -> Void
    let openCopy: @MainActor () -> Void

    var content: some ElementGroup {
        HStack(spacing: Pixels(10)) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 15)).foregroundColor(Palette.noticeIcon)
            Text(notice.message).font(.system(size: 14)).foregroundColor(Palette.text)
            Spacer()
            if case .conflict = notice {
                Button(action: openCopy) {
                    Text("Open your version").font(.system(size: 13)).foregroundColor(Palette.text)
                        .padding(.horizontal, Pixels(12)).frame(height: Pixels(28))
                        .overlay {
                            RoundedRectangle(cornerRadius: Pixels(6))
                                .strokeBorder(Palette.noticeBorder, lineWidth: Pixels(1))
                                .allowsHitTesting(false)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open your version")
            }
            Button(action: dismiss) {
                Text("Dismiss").font(.system(size: 13)).foregroundColor(Palette.secondary)
                    .padding(.horizontal, Pixels(10)).frame(height: Pixels(28))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, Pixels(14))
        .frame(minHeight: Pixels(44))
        .background(Palette.noticeFill)
        .cornerRadius(Pixels(8))
        .overlay {
            RoundedRectangle(cornerRadius: Pixels(8))
                .strokeBorder(Palette.noticeBorder, lineWidth: Pixels(1))
                .allowsHitTesting(false)
        }
        .padding(.horizontal, Pixels(24))
        .padding(.top, Pixels(12))
        .accessibilityIdentifier("notice")
    }
}

/// The page's title at 40 bold: editing it renames the file when the field loses focus or Return is pressed.
private struct TitleField: Component {
    let model: VaultModel
    @FocusState private var focused: Bool

    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: Pixels(2)) {
            TextField(
                "Untitled", text: Binding(get: { model.titleDraft }, set: { model.titleDraft = $0 }),
                selectedOffsets: Binding(get: { model.titleSelection }, set: { model.titleSelection = $0 })
            )
            .font(.system(size: 40, weight: .bold))
            .foregroundColor(Palette.text)
            .textFieldStyle(.plain)
            .focused($focused)
            .onSubmit { model.commitTitle() }
            .accessibilityIdentifier("page-title")
            if let problem = model.titleProblem {
                Text(problem).font(.system(size: 13)).foregroundColor(Palette.problem)
                    .accessibilityIdentifier("title-problem")
            }
        }
        .onChange(of: focused) { wasFocused, isFocused in
            if wasFocused && !isFocused { model.commitTitle() }
        }
        // A new page's field is made after the request, so it also asks when it first appears.
        .onChange(of: model.titleFocusRequested, initial: true) {
            guard model.titleFocusRequested else { return }
            focused = true
            model.titleFocusRequested = false
        }
    }
}

/// The page: its title at 40 bold and the plain-text stand-in editor, in a 708 wide column.
private struct PageColumn: Component {
    let model: VaultModel

    var content: some ElementGroup {
        if let path = model.selection, model.document != nil {
            HStack(spacing: Pixels(0)) {
                Spacer()
                VStack(alignment: .leading, spacing: Pixels(12)) {
                    TitleField(model: model)
                    TextEditor(text: Binding(get: { model.editorText }, set: { model.edit($0) }))
                        .textEditorStyle(.plain)
                        .font(.system(size: 16))
                        .foregroundColor(Palette.text)
                        .frame(maxHeight: .infinity)
                        .accessibilityIdentifier("editor")
                }
                .frame(maxWidth: Pixels(708), maxHeight: .infinity, alignment: .topLeading)
                .padding(.top, Pixels(52))
                Spacer()
            }
            .padding(.horizontal, Pixels(24))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Text("Select a page")
                .font(.system(size: 14)).foregroundColor(Palette.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
