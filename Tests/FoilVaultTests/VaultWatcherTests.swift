import Foundation
import Testing
@testable import FoilVault

/// Collects the paths a watcher reports and lets a test wait, up to a timeout, for a condition on them.
private final class Collector: Sendable {
    private struct Waiter {
        let id: Int
        let predicate: @Sendable (Set<String>) -> Bool
        let continuation: CheckedContinuation<Bool, Never>
    }

    private struct State {
        var seen: Set<String> = []
        var waiter: Waiter?
        var nextID = 0
    }

    private let state = Guarded(State())

    var seen: Set<String> { state.withLock { $0.seen } }

    func receive(_ batch: Set<String>) {
        let ready = state.withLock { state -> Waiter? in
            state.seen.formUnion(batch)
            guard let waiter = state.waiter, waiter.predicate(state.seen) else { return nil }
            state.waiter = nil
            return waiter
        }
        ready?.continuation.resume(returning: true)
    }

    /// `true` when `predicate` held over everything seen so far before `timeout` passed.
    func wait(timeout: Duration = .seconds(5), until predicate: @escaping @Sendable (Set<String>) -> Bool) async -> Bool {
        await withCheckedContinuation { continuation in
            let id = state.withLock { state -> Int in
                state.nextID += 1
                return state.nextID
            }
            let satisfied = state.withLock { state -> Bool in
                if predicate(state.seen) { return true }
                state.waiter = Waiter(id: id, predicate: predicate, continuation: continuation)
                return false
            }
            if satisfied {
                continuation.resume(returning: true)
                return
            }
            Task {
                try? await Task.sleep(for: timeout)
                let expired = state.withLock { state -> Waiter? in
                    guard state.waiter?.id == id else { return nil }
                    defer { state.waiter = nil }
                    return state.waiter
                }
                expired?.continuation.resume(returning: false)
            }
        }
    }
}

enum WatcherKind: CaseIterable, CustomTestStringConvertible {
    case polling
    #if os(macOS)
    case fsEvents
    #endif

    var testDescription: String {
        switch self {
        case .polling: "polling"
        #if os(macOS)
        case .fsEvents: "FSEvents"
        #endif
        }
    }

    func make(_ vault: Vault) -> any VaultWatcher {
        switch self {
        case .polling: PollingWatcher(vault: vault, interval: .milliseconds(200))
        #if os(macOS)
        case .fsEvents: FSEventsWatcher(vault: vault)
        #endif
        }
    }
}

private final class WatchedVault {
    let root: URL
    let vault: Vault
    let watcher: any VaultWatcher
    let collector = Collector()

    init(_ kind: WatcherKind, before: (URL) throws -> Void = { _ in }) throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("foil-watch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try before(root)
        vault = try Vault(root: root)
        watcher = kind.make(vault)
        let collector = collector
        watcher.start { collector.receive($0) }
    }

    deinit {
        watcher.stop()
        try? FileManager.default.removeItem(at: root)
    }

    func write(_ path: String, _ text: String = "x", modified: Date? = nil) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        if let modified { try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path) }
    }
}

private func write(_ root: URL, _ path: String, _ text: String = "x", modified: Date? = nil) throws {
    let url = root.appendingPathComponent(path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
    if let modified { try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path) }
}

struct VaultWatcherTests {
    @Test(arguments: WatcherKind.allCases)
    func aNewPageIsReported(kind: WatcherKind) async throws {
        let watched = try WatchedVault(kind)
        try watched.write("Projects/New.md")
        #expect(await watched.collector.wait { $0.contains("Projects/New.md") })
    }

    @Test(arguments: WatcherKind.allCases)
    func anEditIsReported(kind: WatcherKind) async throws {
        let watched = try WatchedVault(kind) { root in
            try write(root, "Page.md", "aaaa", modified: Date(timeIntervalSince1970: 1_700_000_000))
        }
        // The same length, so only the modification date tells the files apart.
        try watched.write("Page.md", "bbbb", modified: Date(timeIntervalSince1970: 1_700_000_100))
        #expect(await watched.collector.wait { $0.contains("Page.md") })
    }

    @Test(arguments: WatcherKind.allCases)
    func aRemovalIsReported(kind: WatcherKind) async throws {
        let watched = try WatchedVault(kind) { root in try write(root, "Gone.md") }
        try FileManager.default.removeItem(at: watched.root.appendingPathComponent("Gone.md"))
        #expect(await watched.collector.wait { $0.contains("Gone.md") })
    }

    @Test(arguments: WatcherKind.allCases)
    func aRenameReportsBothPaths(kind: WatcherKind) async throws {
        let watched = try WatchedVault(kind) { root in try write(root, "Old.md") }
        try FileManager.default.moveItem(
            at: watched.root.appendingPathComponent("Old.md"), to: watched.root.appendingPathComponent("New.md"))
        // FSEvents may deliver the two paths in separate callbacks, so wait until both have appeared.
        #expect(await watched.collector.wait { $0.contains("Old.md") && $0.contains("New.md") })
    }

    @Test(arguments: WatcherKind.allCases)
    func hiddenFilesAndOtherTypesAreNotReported(kind: WatcherKind) async throws {
        let watched = try WatchedVault(kind)
        try watched.write(".hidden.md")
        try watched.write(".git/Inside.md")
        try watched.write("assets/Picture.md")
        try watched.write("Notes.txt")
        try watched.write(".Page.md.icloud")
        try watched.write("Sentinel.md")
        // Events arrive in order, so once the sentinel is reported the earlier files would have been.
        #expect(await watched.collector.wait { $0.contains("Sentinel.md") })
        #expect(watched.collector.seen == ["Sentinel.md"])
    }

    @Test(arguments: WatcherKind.allCases)
    func aLinkedFolderIsNotFollowed(kind: WatcherKind) async throws {
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent("foil-outside-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outside) }
        let watched = try WatchedVault(kind) { root in
            try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("Linked"), withDestinationURL: outside)
        }
        try write(outside, "Elsewhere.md")
        try watched.write("Sentinel.md")
        #expect(await watched.collector.wait { $0.contains("Sentinel.md") })
        #expect(!watched.collector.seen.contains { $0.hasPrefix("Linked") })
    }

    @Test(arguments: WatcherKind.allCases)
    func stopEndsTheEvents(kind: WatcherKind) async throws {
        let watched = try WatchedVault(kind)
        try watched.write("Before.md")
        #expect(await watched.collector.wait { $0.contains("Before.md") })
        watched.watcher.stop()
        try watched.write("After.md")
        // There is nothing to wait for: give a late event more than a latency and a poll to arrive.
        try await Task.sleep(for: .seconds(1))
        #expect(!watched.collector.seen.contains("After.md"))
    }

    @Test
    func theDefaultWatcherIsFSEventsOnMacOSAndPollingElsewhere() throws {
        let root = FileManager.default.temporaryDirectory
        let watcher = makeVaultWatcher(for: try Vault(root: root))
        #if os(macOS)
        #expect(watcher is FSEventsWatcher)
        #else
        #expect(watcher is PollingWatcher)
        #endif
    }
}
