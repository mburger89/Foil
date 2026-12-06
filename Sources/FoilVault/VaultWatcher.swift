import Foundation

/// Reports changes to a vault's pages and folders from outside the process's own writes.
public protocol VaultWatcher: AnyObject, Sendable {
    /// `onChange` receives the vault-relative paths of added, changed or removed pages and folders, coalesced.
    /// It is called off the main thread. Calling `start` again replaces the handler.
    func start(_ onChange: @escaping @Sendable (Set<String>) -> Void)
    /// No call to the handler begins after `stop` returns.
    func stop()
}

/// FSEvents on macOS, polling elsewhere.
public func makeVaultWatcher(for vault: Vault) -> any VaultWatcher {
    #if os(macOS)
    FSEventsWatcher(vault: vault)
    #else
    PollingWatcher(vault: vault)
    #endif
}

/// A value behind a lock.
///
/// `@unchecked Sendable` because Swift cannot see that `NSLock` guards `value`: every access goes through
/// `withLock`, and the value never escapes it by reference. (`Synchronization.Mutex` would need macOS 15.)
final class Guarded<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) { self.value = value }

    func withLock<Result>(_ body: (inout Value) throws -> Result) rethrows -> Result {
        lock.lock()
        defer { lock.unlock() }
        return try body(&value)
    }
}

enum VaultWatching {
    /// The vault-relative path for an absolute `path` under `root` (both with links resolved), or `nil` when the path
    /// is the root itself, outside it, or not something the scanner lists: a hidden or `assets` ancestor, an ancestor
    /// that is a symbolic link, or a leaf that is not a visible `.md` file or visible folder.
    static func relativePath(of path: String, root: String, isDirectory: Bool) -> String? {
        let prefix = root.hasSuffix("/") ? root : root + "/"
        guard path.hasPrefix(prefix) else { return nil }
        let relative = String(path.dropFirst(prefix.count))
        let parts = relative.split(separator: "/").map(String.init)
        guard let leaf = parts.last else { return nil }
        var url = URL(fileURLWithPath: root)
        for ancestor in parts.dropLast() {
            guard VaultScanner.isListed(name: ancestor, isDirectory: true) else { return nil }
            url.appendPathComponent(ancestor)
            if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true { return nil }
        }
        guard VaultScanner.isListed(name: leaf, isDirectory: isDirectory) else { return nil }
        return parts.joined(separator: "/")
    }
}
