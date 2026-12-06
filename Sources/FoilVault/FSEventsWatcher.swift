#if os(macOS)
import CoreServices
import Foundation

/// Watches a vault with an FSEvents stream: file-level events, 0.3 s latency, delivered on a private queue.
public final class FSEventsWatcher: VaultWatcher {
    private struct State {
        var stream: FSEventStreamRef?
        var retained: Unmanaged<FSEventsWatcher>?
        var handler: (@Sendable (Set<String>) -> Void)?
    }

    /// The vault root with links resolved by `realpath`: FSEvents reports real paths, and a temporary folder's `/var`
    /// is `/private/var`. (`URL.resolvingSymlinksInPath` maps `/private/var` back to `/var`, so it cannot be used.)
    private let root: String
    private let queue = DispatchQueue(label: "foil.vault.fsevents", qos: .utility)
    private let state = Guarded(State())

    public init(vault: Vault) {
        root = realpath(vault.root.path, nil).map { pointer in
            defer { free(pointer) }
            return String(cString: pointer)
        } ?? vault.root.standardizedFileURL.path
    }

    deinit { stop() }

    public func start(_ onChange: @escaping @Sendable (Set<String>) -> Void) {
        stop()
        // The stream keeps this object alive until `stop` has let every queued callback run.
        let retained = Unmanaged.passRetained(self)
        var context = FSEventStreamContext(
            version: 0, info: retained.toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            let watcher = Unmanaged<FSEventsWatcher>.fromOpaque(info).takeUnretainedValue()
            let names = unsafeBitCast(paths, to: CFArray.self) as? [String] ?? []
            watcher.handle(paths: names, flags: Array(UnsafeBufferPointer(start: flags, count: count)))
        }
        let streamFlags = UInt32(
            kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagUseCFTypes)
        guard let stream = FSEventStreamCreate(
            nil, callback, &context, [root] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.3, streamFlags
        ) else {
            retained.release()
            return
        }
        state.withLock { state in
            state.stream = stream
            state.retained = retained
            state.handler = onChange
        }
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    public func stop() {
        let (stream, retained) = state.withLock { state -> (FSEventStreamRef?, Unmanaged<FSEventsWatcher>?) in
            defer { state = State() }
            return (state.stream, state.retained)
        }
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        // Callbacks already queued still hold the pointer: release behind them. They find no handler.
        queue.async { retained?.release() }
    }

    private func handle(paths: [String], flags: [FSEventStreamEventFlags]) {
        var changed = Set<String>()
        for (path, flag) in zip(paths, flags) {
            let isDirectory = flag & FSEventStreamEventFlags(kFSEventStreamEventFlagItemIsDir) != 0
            if let relative = VaultWatching.relativePath(of: path, root: root, isDirectory: isDirectory) {
                changed.insert(relative)
            }
        }
        guard !changed.isEmpty, let handler = state.withLock({ $0.handler }) else { return }
        handler(changed)
    }
}
#endif
