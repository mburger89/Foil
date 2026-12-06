import Foundation

/// Watches a vault by scanning it on a timer and comparing each path's size and modification date with the last
/// scan. Works on every platform; the fallback where there is no native change feed.
public final class PollingWatcher: VaultWatcher {
    private struct Stamp: Equatable {
        let isDirectory: Bool
        let size: Int
        let modified: Date
    }

    private struct State {
        var snapshot: [String: Stamp] = [:]
        var handler: (@Sendable (Set<String>) -> Void)?
        var timer: DispatchSourceTimer?
        var generation = 0
    }

    private let root: URL
    private let interval: Double
    private let queue = DispatchQueue(label: "foil.vault.polling", qos: .utility)
    private let state = Guarded(State())

    public init(vault: Vault, interval: Duration = .seconds(2)) {
        root = vault.root
        let parts = interval.components
        self.interval = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }

    public func start(_ onChange: @escaping @Sendable (Set<String>) -> Void) {
        stop()
        // The first snapshot is taken here, so a change made right after `start` returns is seen.
        let initial = Self.scan(root)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        let generation = state.withLock { state -> Int in
            state.generation += 1
            state.snapshot = initial
            state.handler = onChange
            state.timer = timer
            return state.generation
        }
        timer.schedule(deadline: .now() + interval, repeating: interval)
        timer.setEventHandler { [weak self] in self?.poll(generation: generation) }
        timer.resume()
    }

    public func stop() {
        let timer = state.withLock { state -> DispatchSourceTimer? in
            state.generation += 1
            state.handler = nil
            defer { state.timer = nil }
            return state.timer
        }
        timer?.cancel()
    }

    private func poll(generation: Int) {
        let current = Self.scan(root)
        let delivery = state.withLock { state -> (@Sendable (Set<String>) -> Void, Set<String>)? in
            guard state.generation == generation, let handler = state.handler else { return nil }
            var changed = Set<String>()
            for (path, stamp) in current where state.snapshot[path] != stamp { changed.insert(path) }
            for path in state.snapshot.keys where current[path] == nil { changed.insert(path) }
            state.snapshot = current
            return changed.isEmpty ? nil : (handler, changed)
        }
        delivery?.0(delivery?.1 ?? [])
    }

    /// Every listed page and folder under `root`, by vault-relative path. A folder is stamped by existence only: its
    /// own modification date moves whenever a child does, and the child is reported by itself.
    private static func scan(_ root: URL) -> [String: Stamp] {
        var result: [String: Stamp] = [:]
        scan(directory: root, prefix: "", into: &result)
        return result
    }

    private static func scan(directory: URL, prefix: String, into result: inout [String: Stamp]) {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys, options: []) else { return }
        for url in urls {
            let name = url.lastPathComponent
            if VaultScanner.isHidden(name) { continue }
            guard var values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            if values.isSymbolicLink == true {
                if VaultScanner.isLinkToFolderOrNothing(url) { continue }
                // A link to a file is a page: stamp the file it points at.
                guard let target = try? url.resolvingSymlinksInPath().resourceValues(forKeys: Set(keys)) else { continue }
                values = target
            }
            let isDirectory = values.isDirectory == true
            guard VaultScanner.isListed(name: name, isDirectory: isDirectory) else { continue }
            let path = prefix + name
            if isDirectory {
                result[path] = Stamp(isDirectory: true, size: 0, modified: .distantPast)
                scan(directory: url, prefix: path + "/", into: &result)
            } else {
                result[path] = Stamp(
                    isDirectory: false, size: values.fileSize ?? 0, modified: values.contentModificationDate ?? .distantPast)
            }
        }
    }
}
