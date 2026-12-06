import Foundation

/// A cancellable pending call made by `FoilClock.after`.
public protocol FoilTimer {
    func cancel()
}

/// Time as the open page sees it, so tests drive autosave and conflict names without waiting.
public protocol FoilClock: Sendable {
    /// On the main actor, where every clock user lives, so a test clock can hold its time without a lock.
    @MainActor func now() -> Date
    /// Runs `work` on the main actor after `delay`, unless the returned timer is cancelled first.
    @MainActor func after(_ delay: Duration, _ work: @escaping @MainActor () -> Void) -> FoilTimer
}

public struct SystemClock: FoilClock {
    public init() {}

    @MainActor public func now() -> Date { Date() }

    @MainActor public func after(_ delay: Duration, _ work: @escaping @MainActor () -> Void) -> FoilTimer {
        let task = Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            work()
        }
        return SystemTimer(task: task)
    }
}

private struct SystemTimer: FoilTimer {
    let task: Task<Void, Never>
    func cancel() { task.cancel() }
}
