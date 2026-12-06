import Foundation

/// Where `Vault.delete` puts what it removes.
enum VaultTrash {
    case system
    case vaultFolder

    /// The system Trash on macOS, `.trash/` in the vault elsewhere (until packaging).
    static var native: VaultTrash {
        #if os(macOS)
        .system
        #else
        .vaultFolder
        #endif
    }

    /// `yyyy-MM-dd HHmmss` unless `format` says otherwise, in a fixed POSIX format: no locale, calendar or 12-hour
    /// clock changes it.
    static func stamp(_ date: Date, timeZone: TimeZone = .current, format: String = "yyyy-MM-dd HHmmss") -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}

extension Vault {
    public func url(of path: String) -> URL {
        path.split(separator: "/").reduce(root) { $0.appendingPathComponent(String($1)) }
    }

    /// Creates an empty page. `parent` is a page path (the child goes in its folder, created if missing), a folder path,
    /// or `nil` for the root. Returns the new page's path; a taken title gets a number.
    public func createPage(title: String, under parent: String?) throws -> String {
        try checkName(title)
        let directory = try directory(under: parent)
        let name = PageName.available(title, among: try takenKeys(in: directory, excluding: []))
        try FileManager.default.createDirectory(at: url(of: directory), withIntermediateDirectories: true)
        let path = join(directory, name + ".md")
        try PageFile.write(Data(), to: url(of: path))
        return path
    }

    /// Renames a page (with its folder) or a plain folder; a taken title gets a number. Returns the new path.
    public func rename(_ path: String, to title: String) throws -> String {
        try checkName(title)
        let item = try existingItem(path)
        let directory = parentPath(of: path)
        let taken = try takenKeys(in: directory, excluding: item.ownKeys())
        let name = PageName.available(title, among: taken)
        if name == item.title { return path }
        // Same name apart from case or normalisation: through a temporary name, because a case-insensitive volume
        // would take the direct move for a move onto itself.
        let throughTemporary = PageName.key(name) == PageName.key(item.title)
        try relocate(item, directory: directory, toDirectory: directory, as: name, throughTemporary: throughTemporary)
        return join(directory, name + (item.isPage ? ".md" : ""))
    }

    /// Moves a page (with its folder) or a plain folder under `parent` (see `createPage`). Returns the new path.
    public func move(_ path: String, under parent: String?) throws -> String {
        let item = try existingItem(path)
        let source = parentPath(of: path)
        let destination = try directory(under: parent)
        let ownFolder = item.isPage ? join(source, item.pairedFolder ?? item.title) : path
        if inside(destination, of: ownFolder) { throw VaultError.intoOwnSubtree }
        if inside(source, of: destination), inside(destination, of: source) { return path }
        let taken = try takenKeys(in: destination, excluding: [])
        let name = PageName.available(item.title, among: taken)
        try FileManager.default.createDirectory(at: url(of: destination), withIntermediateDirectories: true)
        try relocate(item, directory: source, toDirectory: destination, as: name, throughTemporary: false)
        return join(destination, name + (item.isPage ? ".md" : ""))
    }

    /// Removes a page together with its folder, to the system Trash on macOS and to `.trash/` in the vault elsewhere.
    public func delete(_ path: String) throws {
        _ = try delete(path, using: .native)
    }

    /// Returns where the pieces went.
    @discardableResult
    func delete(_ path: String, using trash: VaultTrash, at date: Date = Date()) throws -> [URL] {
        let item = try existingItem(path)
        let directory = parentPath(of: path)
        var pieces: [(url: URL, isFile: Bool)] = []
        if item.isPage { pieces.append((url(of: join(directory, item.fileName)), true)) }
        if let folder = item.pairedFolder ?? (item.isPage ? nil : item.title) {
            pieces.append((url(of: join(directory, folder)), false))
        }
        switch trash {
        case .system:
            #if os(macOS)
            var trashed: [URL] = []
            for piece in pieces {
                var resulting: NSURL?
                try FileManager.default.trashItem(at: piece.url, resultingItemURL: &resulting)
                if let resulting { trashed.append(resulting as URL) }
            }
            return trashed
            #else
            // `trashItem` exists on Apple platforms only; the native choice off macOS is `.vaultFolder`.
            return try delete(path, using: .vaultFolder, at: date)
            #endif
        case .vaultFolder:
            let trashFolder = root.appendingPathComponent(".trash")
            try FileManager.default.createDirectory(at: trashFolder, withIntermediateDirectories: true)
            // One name for the pair; a number when either half is taken, so nothing in the trash is overwritten.
            let stamp = VaultTrash.stamp(date)
            var number = 1
            var base: String
            repeat {
                base = "\(stamp) \(item.title)" + (number == 1 ? "" : " \(number)")
                number += 1
            } while pieces.contains { piece in
                FileManager.default.fileExists(atPath: trashFolder.appendingPathComponent(base + (piece.isFile ? ".md" : "")).path)
            }
            var trashed: [URL] = []
            for piece in pieces {
                let target = trashFolder.appendingPathComponent(base + (piece.isFile ? ".md" : ""))
                try FileManager.default.moveItem(at: piece.url, to: target)
                trashed.append(target)
            }
            return trashed
        }
    }

    // MARK: - Helpers

    /// A page or a folder found on disk.
    private struct Item {
        /// The file name without `.md` (a page) or the folder's name.
        let title: String
        let isPage: Bool
        /// The folder of a page's own children, in the spelling on disk.
        let pairedFolder: String?

        var fileName: String { isPage ? title + ".md" : title }

        func ownKeys() -> Set<String> {
            var keys: Set<String> = [PageName.key(title)]
            if let pairedFolder { keys.insert(PageName.key(pairedFolder)) }
            return keys
        }
    }

    private func checkName(_ title: String) throws {
        if let problem = PageName.problem(with: title) { throw VaultError.invalidName(problem) }
    }

    private func join(_ directory: String, _ name: String) -> String {
        directory.isEmpty ? name : directory + "/" + name
    }

    private func parentPath(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[..<slash])
    }

    /// `path` is `ancestor` or below it, compared by `PageName.key` per component.
    private func inside(_ path: String, of ancestor: String) -> Bool {
        let lhs = path.split(separator: "/").map { PageName.key(String($0)) }
        let rhs = ancestor.split(separator: "/").map { PageName.key(String($0)) }
        return lhs.count >= rhs.count && Array(lhs.prefix(rhs.count)) == rhs
    }

    private func isDirectory(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url(of: path).path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// The names of a directory's entries, sorted so the first of two spellings is the same on every platform.
    private func entries(in directory: String) throws -> [(name: String, isDirectory: Bool)] {
        // A child's folder may not exist yet.
        guard isDirectory(directory) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: url(of: directory).path).sorted().map { name in
            (name, isDirectory(join(directory, name)))
        }
    }

    /// The comparison keys of every page and folder in `directory`, less `excluding`.
    private func takenKeys(in directory: String, excluding: Set<String>) throws -> Set<String> {
        var keys: Set<String> = []
        for entry in try entries(in: directory) where !VaultScanner.isHidden(entry.name) {
            if entry.isDirectory {
                keys.insert(PageName.key(entry.name))
            } else if entry.name.lowercased().hasSuffix(".md") {
                keys.insert(PageName.key(String(entry.name.dropLast(3))))
            }
        }
        return keys.subtracting(excluding)
    }

    private func existingItem(_ path: String) throws -> Item {
        let directory = parentPath(of: path)
        let name = String(path.split(separator: "/").last ?? "")
        guard !name.isEmpty, isDirectory(directory), FileManager.default.fileExists(atPath: url(of: path).path) else {
            throw VaultError.notFound(path)
        }
        if isDirectory(path) { return Item(title: name, isPage: false, pairedFolder: nil) }
        guard name.lowercased().hasSuffix(".md") else { throw VaultError.notFound(path) }
        let title = String(name.dropLast(3))
        return Item(title: title, isPage: true, pairedFolder: try folder(pairedWith: title, in: directory))
    }

    /// The folder beside a page of this title, found by key so `Café` and `cafe\u{301}` pair.
    private func folder(pairedWith title: String, in directory: String) throws -> String? {
        try entries(in: directory).first { $0.isDirectory && PageName.key($0.name) == PageName.key(title) }?.name
    }

    /// The directory a child goes in. Nothing is created here.
    private func directory(under parent: String?) throws -> String {
        guard let parent, !parent.isEmpty else { return "" }
        let container = parentPath(of: parent)
        if isDirectory(parent) { return parent }
        guard parent.lowercased().hasSuffix(".md"), FileManager.default.fileExists(atPath: url(of: parent).path) else {
            throw VaultError.notFound(parent)
        }
        let title = String(parent.split(separator: "/").last!.dropLast(3))
        return join(container, try folder(pairedWith: title, in: container) ?? title)
    }

    /// Moves the page and its folder, the folder named after the page's new name.
    private func relocate(
        _ item: Item, directory: String, toDirectory destination: String, as name: String, throughTemporary: Bool
    ) throws {
        var steps: [(from: String, to: String)] = []
        if item.isPage { steps.append((join(directory, item.fileName), join(destination, name + ".md"))) }
        if let folder = item.pairedFolder ?? (item.isPage ? nil : item.title) {
            steps.append((join(directory, folder), join(destination, name)))
        }
        var done: [(from: URL, to: URL)] = []
        do {
            for step in steps {
                let from = url(of: step.from)
                let to = url(of: step.to)
                if throughTemporary {
                    let temporary = url(of: join(destination, ".foil-rename-\(UUID().uuidString)"))
                    try FileManager.default.moveItem(at: from, to: temporary)
                    done.append((from, temporary))
                    try FileManager.default.moveItem(at: temporary, to: to)
                    done[done.count - 1] = (from, to)
                } else {
                    try FileManager.default.moveItem(at: from, to: to)
                    done.append((from, to))
                }
            }
        } catch {
            // Put back what already moved, so a failure does not split a page from its folder.
            for move in done.reversed() { try? FileManager.default.moveItem(at: move.to, to: move.from) }
            throw error
        }
    }
}
