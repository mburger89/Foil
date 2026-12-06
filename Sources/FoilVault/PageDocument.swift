import Foundation
import FoilCore

public enum PageEvent: Equatable {
    case saved
    case reloaded
    /// The user's version went to the vault-relative `copy`; the page now shows the disk version.
    case conflict(copy: String)
    case recreated
    case deleted
}

/// One open page: its Markdown body for the editor, autosave, and what to do when the file changes underneath it.
///
/// The bytes before the body (a byte order mark and the front matter) are kept as found and written back unchanged.
/// A file that is not UTF-8 is shown read-only and never written. Nothing is ever overwritten silently: a file that
/// changed on disk is reloaded when the page has no edits, and when it has, the user's version is saved beside it.
@MainActor public final class PageDocument {
    public private(set) var path: String
    /// The Markdown after the byte order mark and the front matter; empty for a page that is not UTF-8.
    public private(set) var body: String
    /// The file is not UTF-8: shown, never written.
    public private(set) var isReadOnly: Bool
    public var hasUnsavedChanges: Bool { !isReadOnly && body != diskBody }
    public var onEvent: ((PageEvent) -> Void)?
    /// A save the timer made failed. The edits are kept and the next `save()` tries again.
    public var onSaveFailure: ((any Error) -> Void)?

    private let vault: Vault
    private let clock: any FoilClock
    private let timeZone: TimeZone
    private var prefix: [UInt8]
    private var diskBody: String
    private var fingerprint: FileFingerprint
    private var timer: FoilTimer?

    private static let autosaveDelay = Duration.seconds(1)
    private static let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]

    public init(vault: Vault, path: String, clock: any FoilClock = SystemClock(), timeZone: TimeZone = .current) throws {
        self.vault = vault
        self.path = path
        self.clock = clock
        self.timeZone = timeZone
        let file = try PageFile.read(vault.url(of: path))
        let loaded = Self.load(file.data)
        prefix = loaded.prefix
        body = loaded.body
        diskBody = loaded.body
        isReadOnly = loaded.isReadOnly
        fingerprint = file.fingerprint
    }

    /// Replaces the body and saves it one second after the last call. Ignored for a read-only page.
    public func edit(body newBody: String) {
        guard !isReadOnly, newBody != body else { return }
        body = newBody
        timer?.cancel()
        timer = nil
        guard hasUnsavedChanges else { return }
        timer = clock.after(Self.autosaveDelay) { [weak self] in
            guard let self else { return }
            self.timer = nil
            do { try self.save() } catch { self.onSaveFailure?(error) }
        }
    }

    /// Writes the edits now (focus left, page switched, quit), after checking the file did not change underneath.
    public func save() throws {
        timer?.cancel()
        timer = nil
        try reconcile(writing: true)
    }

    /// The watcher saw this path change. Foil's own writes match the fingerprint and do nothing.
    public func fileChanged() throws {
        try reconcile(writing: false)
    }

    /// After a rename or move made through the vault: the file moved with its bytes, so only the path changes.
    public func pageMoved(to path: String) {
        self.path = path
    }

    // MARK: Reconciling with the disk

    private func reconcile(writing: Bool) throws {
        let url = vault.url(of: path)
        guard let current = try PageFile.fingerprint(url) else {
            try fileIsGone(at: url)
            return
        }
        if isReadOnly { return }
        if current != fingerprint {
            if hasUnsavedChanges {
                let copy = try saveCopy()
                try reload(from: url)
                onEvent?(.conflict(copy: copy))
            } else {
                try reload(from: url)
                onEvent?(.reloaded)
            }
        } else if writing, hasUnsavedChanges {
            fingerprint = try PageFile.write(Data(prefix + Array(body.utf8)), to: url)
            diskBody = body
            onEvent?(.saved)
        }
    }

    private func fileIsGone(at url: URL) throws {
        guard hasUnsavedChanges else {
            onEvent?(.deleted)
            return
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        fingerprint = try PageFile.write(Data(prefix + Array(body.utf8)), to: url)
        diskBody = body
        onEvent?(.recreated)
    }

    /// Writes the user's version beside the page as `Name (conflict yyyy-MM-dd HHmm).md` and returns its path.
    private func saveCopy() throws -> String {
        let components = path.split(separator: "/").map(String.init)
        let fileName = components.last ?? path
        let title = fileName.lowercased().hasSuffix(".md") ? String(fileName.dropLast(3)) : fileName
        let directory = components.dropLast().joined(separator: "/")
        let directoryURL = directory.isEmpty ? vault.root : vault.url(of: directory)
        let taken = Set(try FileManager.default.contentsOfDirectory(atPath: directoryURL.path).map { name in
            PageName.key(name.lowercased().hasSuffix(".md") ? String(name.dropLast(3)) : name)
        })
        let stamp = VaultTrash.stamp(clock.now(), timeZone: timeZone, format: "yyyy-MM-dd HHmm")
        let name = PageName.available("\(title) (conflict \(stamp))", among: taken) + ".md"
        let copy = directory.isEmpty ? name : directory + "/" + name
        try PageFile.write(Data(prefix + Array(body.utf8)), to: vault.url(of: copy))
        return copy
    }

    private func reload(from url: URL) throws {
        let file = try PageFile.read(url)
        let loaded = Self.load(file.data)
        prefix = loaded.prefix
        body = loaded.body
        diskBody = loaded.body
        isReadOnly = loaded.isReadOnly
        fingerprint = file.fingerprint
    }

    /// The bytes before the body, the body, and whether the bytes are not UTF-8 (then nothing is shown or written).
    private static func load(_ data: Data) -> (prefix: [UInt8], body: String, isReadOnly: Bool) {
        guard (try? Page(data: data)) != nil else { return ([], "", true) }
        let bytes = [UInt8](data)
        let markLength = bytes.starts(with: byteOrderMark) ? byteOrderMark.count : 0
        // `FrontMatter.split` refuses a leading mark, so it sees the bytes after it.
        let bodyStart = markLength + FrontMatter.split(Array(bytes[markLength...])).bodyStart
        return (Array(bytes[..<bodyStart]), String(bytes: bytes[bodyStart...], encoding: .utf8) ?? "", false)
    }
}
