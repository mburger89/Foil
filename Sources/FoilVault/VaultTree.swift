import Foundation

/// One entry of the sidebar tree: a page, or a folder that has no page of its name.
public struct VaultItem: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable { case page, folder }

    public var id: String { path }
    /// Vault-relative and `/`-separated on every platform: `Projects/Foil.md`; a plain folder: `Archive`.
    public let path: String
    /// The file name without `.md`, as NFC.
    public let title: String
    public let kind: Kind
    /// `nil`: a page with no child folder. `[]` or more: a folder, or a page with a `Name/` beside it.
    public var children: [VaultItem]?

    public init(path: String, title: String, kind: Kind, children: [VaultItem]? = nil) {
        self.path = path
        self.title = title
        self.kind = kind
        self.children = children
    }
}

public enum VaultError: Error, Equatable {
    case notADirectory(URL)
    /// The title cannot be a file name (see `PageName.problem(with:)`).
    case invalidName(PageNameProblem)
    /// No page or folder at this vault-relative path.
    case notFound(String)
    /// A move would put a page inside its own folder, or inside a descendant of it.
    case intoOwnSubtree
}

/// A folder of pages.
public struct Vault: Sendable, Hashable {
    public let root: URL

    /// Throws `VaultError.notADirectory` when `root` is not a directory (a symbolic link to one counts).
    public init(root: URL) throws {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw VaultError.notADirectory(root)
        }
        self.root = root
    }
}

public enum VaultScanner {
    /// The vault's tree. Pages are `*.md` files (extension compared without case); a folder is paired with the page of
    /// its name by `PageName.key`. Hidden entries (a leading `.`, which covers `.git`, `.trash` and iCloud's
    /// `.Name.md.icloud` placeholders), `assets` folders, other file types and symbolic links to folders are not listed.
    public static func scan(_ vault: Vault) throws -> [VaultItem] {
        try scan(directory: vault.root, prefix: "")
    }

    private struct Entry {
        let name: String
        let key: String
        let sortKey: [UInt32]
    }

    private static func scan(directory: URL, prefix: String) throws -> [VaultItem] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        let urls = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys, options: [])
        var pages: [Entry] = []
        var folders: [Entry] = []
        for url in urls {
            let name = url.lastPathComponent
            if isHidden(name) { continue }
            let values = try url.resourceValues(forKeys: Set(keys))
            if values.isSymbolicLink == true {
                // Never follow a link to a folder: it could point back up the tree. A link to a file is a page.
                if isLinkToFolderOrNothing(url) { continue }
            } else if values.isDirectory == true {
                if isListed(name: name, isDirectory: true) {
                    folders.append(Entry(name: name, key: PageName.key(name), sortKey: sortKey(name)))
                }
                continue
            }
            if isListed(name: name, isDirectory: false) {
                let title = String(name.dropLast(3))
                pages.append(Entry(name: name, key: PageName.key(title), sortKey: sortKey(name)))
            }
        }
        pages.sort(by: ordered)
        folders.sort(by: ordered)

        var items: [VaultItem] = []
        var pairedKeys: Set<String> = []
        var pairedFolders: Set<String> = []
        for page in pages {
            let title = String(page.name.dropLast(3)).precomposedStringWithCanonicalMapping
            var children: [VaultItem]?
            if !pairedKeys.contains(page.key), let folder = folders.first(where: { $0.key == page.key }) {
                pairedKeys.insert(page.key)
                pairedFolders.insert(folder.name)
                children = try scan(directory: directory.appendingPathComponent(folder.name), prefix: prefix + folder.name + "/")
            }
            items.append(VaultItem(path: prefix + page.name, title: title, kind: .page, children: children))
        }
        // Only the first folder of a key pairs with a page; a second (on a case-sensitive disk) stands alone.
        for folder in folders where !pairedFolders.contains(folder.name) {
            let children = try scan(directory: directory.appendingPathComponent(folder.name), prefix: prefix + folder.name + "/")
            items.append(VaultItem(
                path: prefix + folder.name, title: folder.name.precomposedStringWithCanonicalMapping,
                kind: .folder, children: children))
        }
        // One key per item, made once: a `compare` per comparison costs over a second at 10,000 names.
        let keyed = items.map { (item: $0, key: sortKey($0.title)) }
        return keyed.sorted { lhs, rhs in
            let order = compare(lhs.key, rhs.key)
            return order == 0 ? lhs.item.path < rhs.item.path : order < 0
        }.map(\.item)
    }

    /// A leading `.` covers `.git`, `.trash` and iCloud's `.Name.md.icloud` placeholders.
    static func isHidden(_ name: String) -> Bool { name.hasPrefix(".") }

    /// Whether an entry named `name` is part of the tree: a folder unless it is hidden or `assets`, a file only when
    /// it is a visible `*.md`. The watcher applies the same rule, so it reports exactly what the scanner would list.
    static func isListed(name: String, isDirectory: Bool) -> Bool {
        if isHidden(name) { return false }
        if isDirectory { return PageName.key(name) != "assets" }
        return name.lowercased().hasSuffix(".md")
    }

    /// A symbolic link that points at a folder, or at nothing (dangling), is never followed or listed.
    static func isLinkToFolderOrNothing(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        let resolved = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        return !resolved || isDirectory.boolValue
    }

    private static func ordered(_ lhs: Entry, _ rhs: Entry) -> Bool {
        let order = compare(lhs.sortKey, rhs.sortKey)
        return order == 0 ? lhs.name < rhs.name : order < 0
    }

    /// The sort key of a name: its case-folded scalars, precomposed (NFC) on Apple platforms and decomposed (NFD) elsewhere.
    /// Compared with `compare(_:_:)` it gives the order of `String.compare(_:options: [.caseInsensitive, .numeric])` on the
    /// same platform (Apple's Foundation orders an accented letter after "z", swift-corelibs-foundation beside its base
    /// letter) without paying for Foundation's comparison at every step of a sort.
    static func sortKey(_ name: String) -> [UInt32] {
        let folded = name.folding(options: .caseInsensitive, locale: nil)
        #if canImport(Darwin)
        return folded.precomposedStringWithCanonicalMapping.unicodeScalars.map(\.value)
        #else
        return folded.decomposedStringWithCanonicalMapping.unicodeScalars.map(\.value)
        #endif
    }

    /// Scalar by scalar, except that a run of digits meets a run of digits as a number (leading zeros dropped, then the
    /// shorter run is the smaller, then the digits): "Note 2" sorts before "Note 10". Negative, zero or positive.
    static func compare(_ lhs: [UInt32], _ rhs: [UInt32]) -> Int {
        func isDigit(_ scalar: UInt32) -> Bool { scalar >= 48 && scalar <= 57 }
        var i = 0
        var j = 0
        while i < lhs.count, j < rhs.count {
            if isDigit(lhs[i]), isDigit(rhs[j]) {
                var iEnd = i
                while iEnd < lhs.count, isDigit(lhs[iEnd]) { iEnd += 1 }
                var jEnd = j
                while jEnd < rhs.count, isDigit(rhs[jEnd]) { jEnd += 1 }
                var iStart = i
                while iStart < iEnd - 1, lhs[iStart] == 48 { iStart += 1 }
                var jStart = j
                while jStart < jEnd - 1, rhs[jStart] == 48 { jStart += 1 }
                if iEnd - iStart != jEnd - jStart { return iEnd - iStart < jEnd - jStart ? -1 : 1 }
                for offset in 0..<(iEnd - iStart) where lhs[iStart + offset] != rhs[jStart + offset] {
                    return lhs[iStart + offset] < rhs[jStart + offset] ? -1 : 1
                }
                i = iEnd
                j = jEnd
            } else {
                if lhs[i] != rhs[j] { return lhs[i] < rhs[j] ? -1 : 1 }
                i += 1
                j += 1
            }
        }
        if i < lhs.count { return 1 }
        return j < rhs.count ? -1 : 0
    }
}
