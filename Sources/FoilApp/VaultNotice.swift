import Foundation

/// Something the user must be told about the open page, shown under the top bar until dismissed.
public enum VaultNotice: Equatable {
    /// Both sides changed: the user's version was saved as the vault-relative `copy`, the page shows the disk version.
    case conflict(copy: String)
    /// The page's file was deleted or moved outside Foil while it had unsaved edits; Foil wrote it again at its path.
    case recreated
    /// The page is not UTF-8: shown, never written.
    case readOnly
    /// An autosave or a save failed; the edits are kept in the editor and the next save tries again.
    case saveFailed(String)

    /// The sentence the notice shows.
    public var message: String {
        switch self {
        case .conflict(let copy):
            let name = copy.split(separator: "/").last.map(String.init) ?? copy
            let title = name.lowercased().hasSuffix(".md") ? String(name.dropLast(3)) : name
            return "This page changed on disk while you were editing. Your version was saved as \u{201C}\(title)\u{201D}."
        case .recreated:
            return "This page was deleted or moved outside Foil while you were editing. Your text was saved again at its place."
        case .readOnly:
            return "This file is not UTF-8 text, so Foil shows it but does not change it."
        case .saveFailed(let reason):
            return "The page could not be saved: \(reason). Your edits are kept and Foil will try again."
        }
    }
}

/// The pages visited in one window, for the back and forward buttons.
public struct PageHistory: Equatable {
    public private(set) var entries: [String] = []
    public private(set) var position = -1

    public init() {}

    public var canGoBack: Bool { position > 0 }
    public var canGoForward: Bool { position >= 0 && position < entries.count - 1 }
    public var current: String? { entries.indices.contains(position) ? entries[position] : nil }

    /// A page opened by the user: forward history is dropped, a repeat of the current page is not recorded.
    public mutating func visit(_ path: String) {
        guard path != current else { return }
        entries.removeSubrange((position + 1)...)
        entries.append(path)
        position = entries.count - 1
    }

    /// Steps back and returns the page now current, or `nil` at the start.
    public mutating func back() -> String? {
        guard canGoBack else { return nil }
        position -= 1
        return current
    }

    /// Steps forward and returns the page now current, or `nil` at the end.
    public mutating func forward() -> String? {
        guard canGoForward else { return nil }
        position += 1
        return current
    }

    /// Forgets `path` (a page that no longer exists), keeping the position on the same page where it can.
    public mutating func forget(_ path: String) {
        let currentPath = current
        entries.removeAll { $0 == path }
        // Neighbouring duplicates left by the removal collapse.
        var collapsed: [String] = []
        for entry in entries where entry != collapsed.last { collapsed.append(entry) }
        entries = collapsed
        if let currentPath, let found = entries.firstIndex(of: currentPath) {
            position = found
        } else {
            position = min(position, entries.count - 1)
        }
    }
}
