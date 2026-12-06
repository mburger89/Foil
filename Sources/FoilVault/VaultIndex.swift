import FoilCore
import Foundation

public struct TitleHit: Hashable, Sendable {
    public let path: String
    public let title: String

    public init(path: String, title: String) {
        self.path = path
        self.title = title
    }
}

public struct SearchHit: Hashable, Sendable {
    public let path: String
    public let title: String
    /// The first line of the page's plain text that contains the first typed word; empty when only the title matched.
    public let line: String
    /// One-based; 0 when `line` is empty.
    public let lineNumber: Int

    public init(path: String, title: String, line: String, lineNumber: Int) {
        self.path = path
        self.title = title
        self.line = line
        self.lineNumber = lineNumber
    }
}

/// Every row of an index, sorted by path, for the test that compares an updated index with a rebuilt one.
struct IndexSnapshot: Equatable {
    struct Row: Equatable {
        var path: String
        var title: String
        var size: Int64
        var modified: Double
        var readable: Bool
        var frontMatter: String
        var links: [String]
        var body: String
    }

    var rows: [Row]
}

/// The disposable SQLite index of one vault: titles for quick open, full text, front matter and link targets. It is
/// made from the files and may be deleted at any time.
public actor VaultIndex {
    /// Pages committed together by `rebuild`; a search made meanwhile waits for one batch, not for the whole rebuild.
    static let batchSize = 500

    private let vault: Vault
    private let database: SQLiteDatabase
    /// path -> (title, folded title), for quick open.
    private var titleList: [String: (title: String, folded: String)] = [:]
    private var isRebuilding = false
    /// Paths `update` handled while a rebuild ran, so the rebuild's final sweep does not remove them.
    private var updatedDuringRebuild: Set<String> = []

    /// `url` nil: `index.sqlite` in the vault's data folder (`FoilPaths.vaultDataDirectory`).
    public init(vault: Vault, url: URL? = nil) throws {
        self.vault = vault
        let location = url ?? FoilPaths.vaultDataDirectory(for: vault).appendingPathComponent("index.sqlite")
        database = try IndexSchema.open(at: location)
        let statement = try database.prepare("SELECT path, title FROM pages")
        while try statement.step() {
            if case .text(let path) = statement.column(0), case .text(let title) = statement.column(1) {
                titleList[path] = (title, TitleMatch.fold(title))
            }
        }
    }

    /// How many pages the index holds; 0 for a new or reset index, which the shell fills with `rebuild`.
    public func pageCount() -> Int { titleList.count }

    // MARK: Building

    /// Indexes every page from the files and removes what no longer exists. Commits every `batchSize` pages and yields
    /// between batches, so the actor answers other calls while it runs.
    public func rebuild() async throws {
        guard !isRebuilding else { return }
        isRebuilding = true
        updatedDuringRebuild = []
        defer { isRebuilding = false }

        let paths = Self.pages(in: try VaultScanner.scan(vault), prefix: "")
        var start = 0
        while start < paths.count {
            let batch = paths[start..<min(start + Self.batchSize, paths.count)]
            try database.transaction {
                for path in batch where !updatedDuringRebuild.contains(path) { try store(path) }
            }
            start += Self.batchSize
            await Task.yield()
        }
        let keep = Set(paths).union(updatedDuringRebuild)
        let stale = titleList.keys.filter { !keep.contains($0) }
        try database.transaction {
            for path in stale { try remove(path) }
        }
    }

    /// Brings the index up to date for `paths` (a page, or a folder with pages below it), as the watcher reports them.
    /// A path that no longer exists, and everything below it, is removed.
    public func update(_ paths: Set<String>) throws {
        if isRebuilding { updatedDuringRebuild.formUnion(paths) }
        try database.transaction {
            for path in paths.sorted() {
                try remove(path, includingBelow: true)
                for page in pagesFound(at: path) { try store(page) }
            }
        }
    }

    private func pagesFound(at path: String) -> [String] {
        let components = path.split(separator: "/").map(String.init)
        guard let name = components.last else { return [] }
        let parentPath = components.dropLast().joined(separator: "/")
        let parent = vault.url(of: parentPath)
        // The name as the directory lists it: on a case-insensitive volume the old spelling of a case-only rename
        // also "exists", and must not be indexed again.
        let composed = name.precomposedStringWithCanonicalMapping
        guard let listing = try? FileManager.default.contentsOfDirectory(atPath: parent.path),
              listing.contains(where: { $0 == name || $0.precomposedStringWithCanonicalMapping == composed })
        else { return [] }
        let ancestorsListed = components.dropLast().allSatisfy { VaultScanner.isListed(name: $0, isDirectory: true) }
        guard ancestorsListed else { return [] }
        let url = vault.url(of: path)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return [] }
        let isLink = (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
        if isLink, VaultScanner.isLinkToFolderOrNothing(url) { return [] }
        if isDirectory.boolValue {
            guard VaultScanner.isListed(name: name, isDirectory: true),
                  let root = try? Vault(root: url), let tree = try? VaultScanner.scan(root) else { return [] }
            return Self.pages(in: tree, prefix: path + "/")
        }
        return VaultScanner.isListed(name: name, isDirectory: false) ? [path] : []
    }

    private static func pages(in items: [VaultItem], prefix: String) -> [String] {
        var out: [String] = []
        for item in items {
            if item.kind == .page { out.append(prefix + item.path) }
            out += pages(in: item.children ?? [], prefix: prefix)
        }
        return out
    }

    /// Reads `path` and replaces its rows. A page that cannot be read at all is removed.
    private func store(_ path: String) throws {
        guard let record = PageRecord(path: path, url: vault.url(of: path)) else { return try remove(path) }
        try remove(path)
        let insert = try database.prepare(
            "INSERT INTO pages(path, title, size, modified, readable, front_matter) VALUES (?, ?, ?, ?, ?, ?)")
        try insert.bind([
            .text(path), .text(record.title), .integer(Int64(record.size)), .real(record.modified),
            .integer(record.readable ? 1 : 0), .text(record.frontMatter)
        ])
        _ = try insert.step()
        let rowStatement = try database.prepare("SELECT last_insert_rowid()")
        guard try rowStatement.step(), case .integer(let id) = rowStatement.column(0) else { return }
        let text = try database.prepare("INSERT INTO body(rowid, title, text) VALUES (?, ?, ?)")
        try text.bind([.integer(id), .text(record.title), .text(record.body)])
        _ = try text.step()
        let link = try database.prepare("INSERT INTO links(page, ord, target) VALUES (?, ?, ?)")
        for (order, target) in record.links.enumerated() {
            try link.bind([.integer(id), .integer(Int64(order)), .text(target)])
            _ = try link.step()
        }
        titleList[path] = (record.title, TitleMatch.fold(record.title))
    }

    private func remove(_ path: String, includingBelow: Bool = false) throws {
        var doomed = [path]
        if includingBelow { doomed += titleList.keys.filter { $0.hasPrefix(path + "/") } }
        for item in doomed {
            let find = try database.prepare("SELECT id FROM pages WHERE path = ?")
            try find.bind([.text(item)])
            if try find.step(), case .integer(let id) = find.column(0) {
                let dropText = try database.prepare("DELETE FROM body WHERE rowid = ?")
                try dropText.bind([.integer(id)])
                _ = try dropText.step()
                let dropPage = try database.prepare("DELETE FROM pages WHERE id = ?")  // links go with it
                try dropPage.bind([.integer(id)])
                _ = try dropPage.step()
            }
            titleList[item] = nil
        }
    }

    // MARK: Queries

    /// Quick open: titles ranked whole, prefix, word start, substring, subsequence; shorter titles first in a rank.
    /// An empty query matches nothing.
    public func titles(matching query: String, limit: Int) -> [TitleHit] {
        let folded = TitleMatch.fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        var ranked: [(rank: TitleMatch.Rank, length: Int, path: String, title: String)] = []
        for (path, entry) in titleList {
            if let rank = TitleMatch.rank(query: folded, title: entry.folded) {
                ranked.append((rank, entry.folded.count, path, entry.title))
            }
        }
        ranked.sort { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            if lhs.length != rhs.length { return lhs.length < rhs.length }
            return lhs.path < rhs.path
        }
        return ranked.prefix(max(limit, 0)).map { TitleHit(path: $0.path, title: $0.title) }
    }

    /// Full text over titles and plain text. Every typed word is a quoted prefix term and all must match; a word with
    /// no letter or digit (`**`) is ignored, and a query of nothing else finds nothing.
    public func search(_ text: String, limit: Int) throws -> [SearchHit] {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
            .filter { $0.contains { $0.isLetter || $0.isNumber } }
        guard !words.isEmpty, limit > 0 else { return [] }
        let match = words.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"*" }.joined(separator: " ")
        let statement = try database.prepare("""
            SELECT pages.path, pages.title, body.text FROM body JOIN pages ON pages.id = body.rowid
            WHERE body MATCH ? ORDER BY body.rank, pages.path LIMIT ?
            """)
        try statement.bind([.text(match), .integer(Int64(limit))])
        let first = TitleMatch.fold(words[0])
        var hits: [SearchHit] = []
        while try statement.step() {
            guard case .text(let path) = statement.column(0), case .text(let title) = statement.column(1),
                  case .text(let body) = statement.column(2) else { continue }
            var line = "", number = 0
            for (offset, candidate) in body.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
            where TitleMatch.fold(String(candidate)).contains(first) {
                line = String(candidate)
                number = offset + 1
                break
            }
            hits.append(SearchHit(path: path, title: title, line: line, lineNumber: number))
        }
        return hits
    }

    public func frontMatter(of path: String) throws -> [String: FrontMatterValue] {
        let statement = try database.prepare("SELECT front_matter FROM pages WHERE path = ?")
        try statement.bind([.text(path)])
        guard try statement.step(), case .text(let json) = statement.column(0) else { return [:] }
        return StoredFrontMatter.decode(json)
    }

    /// Vault-relative paths of the relative `.md` links of `path`, in document order, each once.
    public func linkTargets(from path: String) throws -> [String] {
        let statement = try database.prepare(
            "SELECT target FROM links JOIN pages ON pages.id = links.page WHERE pages.path = ? ORDER BY ord")
        try statement.bind([.text(path)])
        var out: [String] = []
        while try statement.step() {
            if case .text(let target) = statement.column(0) { out.append(target) }
        }
        return out
    }

    func snapshot() throws -> IndexSnapshot {
        let statement = try database.prepare("""
            SELECT pages.id, path, pages.title, size, modified, readable, front_matter, body.text
            FROM pages LEFT JOIN body ON body.rowid = pages.id ORDER BY path
            """)
        var rows: [IndexSnapshot.Row] = []
        while try statement.step() {
            guard case .integer(let id) = statement.column(0), case .text(let path) = statement.column(1),
                  case .text(let title) = statement.column(2), case .integer(let size) = statement.column(3),
                  case .real(let modified) = statement.column(4), case .integer(let readable) = statement.column(5),
                  case .text(let json) = statement.column(6) else { continue }
            var body = ""
            if case .text(let text) = statement.column(7) { body = text }
            let links = try database.prepare("SELECT target FROM links WHERE page = ? ORDER BY ord")
            try links.bind([.integer(id)])
            var targets: [String] = []
            while try links.step() { if case .text(let target) = links.column(0) { targets.append(target) } }
            rows.append(IndexSnapshot.Row(
                path: path, title: title, size: size, modified: modified, readable: readable == 1, frontMatter: json,
                links: targets, body: body))
        }
        return IndexSnapshot(rows: rows)
    }
}
