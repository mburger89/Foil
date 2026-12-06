#if canImport(Darwin)
import Darwin

// A thread-filtered count of heap allocations, after MetalUI's own `AllocationCounter` (a test-support target there, not
// a product). libmalloc's `malloc_logger` is process-wide, so the logger counts only allocations made on the thread that
// asked. Pins built on it compare one size against another in the same process; they never carry an absolute number.

private typealias MallocLogger = @convention(c) (UInt32, UInt, UInt, UInt, UInt, UInt32) -> Void

/// `MALLOC_LOG_TYPE_ALLOCATE` from libmalloc.
private let mallocLogTypeAllocate: UInt32 = 2

nonisolated(unsafe) private var allocationsSeen = 0
nonisolated(unsafe) private var countedThread: pthread_t?
nonisolated(unsafe) private var chainedLogger: MallocLogger?

/// Runs inside malloc on every thread; must not allocate.
nonisolated(unsafe) private let countingLogger: MallocLogger = { type, a1, a2, a3, result, skip in
    if type & mallocLogTypeAllocate != 0, let thread = countedThread, pthread_equal(thread, pthread_self()) != 0 {
        allocationsSeen += 1
    }
    chainedLogger?(type, a1, a2, a3, result, skip)
}

/// The heap allocations `body` makes on the calling thread, or `nil` when libmalloc no longer exports its logger (a caller
/// `#require`s a value: replace the instrument, do not skip it). Not re-entrant; run with `--no-parallel`.
func countAllocations(_ body: () -> Void) -> Int? {
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "malloc_logger") else { return nil }
    let slot = symbol.assumingMemoryBound(to: MallocLogger?.self)
    chainedLogger = slot.pointee
    allocationsSeen = 0
    countedThread = pthread_self()
    slot.pointee = countingLogger
    body()
    slot.pointee = chainedLogger
    countedThread = nil
    return allocationsSeen
}
#endif
