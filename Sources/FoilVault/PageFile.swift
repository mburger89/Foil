import Foundation
#if os(Windows)
import WinSDK
#endif

/// What a file looked like when it was read or written: enough to tell whether it changed since.
public struct FileFingerprint: Hashable, Sendable {
    public let size: Int
    public let modified: Date
    /// FNV-1a 64 over the bytes, so a rewrite of the same size within one clock tick still differs.
    public let contentHash: UInt64
}

public enum PageFileError: Error, Equatable {
    /// The operating system refused to replace the target; the code is `errno` or `GetLastError`.
    case replaceFailed(code: Int32)
}

public enum PageFile {
    /// Runs after the temporary file is complete and synced, and before it replaces the target. Tests bind it to
    /// throw, which leaves the temporary file behind exactly as a crash at that point would. A task-local, so it
    /// reaches only the test that binds it and needs no reset while other suites run in parallel.
    @TaskLocal static var beforeRename: (@Sendable (URL) throws -> Void)?

    public static func read(_ url: URL) throws -> (data: Data, fingerprint: FileFingerprint) {
        let data = try Data(contentsOf: url)
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (data, makeFingerprint(data, attributes))
    }

    /// `nil` when the file is gone.
    public static func fingerprint(_ url: URL) throws -> FileFingerprint? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            return try read(url).fingerprint
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        }
    }

    /// Writes `data` to a temporary file beside `url`, syncs it and renames it over `url`, so `url` holds the old
    /// bytes or the new ones and never a mixture.
    @discardableResult
    public static func write(_ data: Data, to url: URL) throws -> FileFingerprint {
        let directory = url.deletingLastPathComponent()
        let temporary = directory.appendingPathComponent(".\(url.lastPathComponent).foil-\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: temporary.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        do {
            let handle = try FileHandle(forWritingTo: temporary)
            defer { try? handle.close() }
            try handle.write(contentsOf: data)
            try handle.synchronize()
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
        // Not inside the `do` above: a hook that throws is a simulated crash, which cleans up nothing.
        try beforeRename?(temporary)
        do {
            try replace(url, with: temporary)
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
        return try read(url).fingerprint
    }

    private static func makeFingerprint(_ data: Data, _ attributes: [FileAttributeKey: Any]) -> FileFingerprint {
        FileFingerprint(
            size: data.count,
            modified: attributes[.modificationDate] as? Date ?? Date(timeIntervalSince1970: 0),
            contentHash: FNV1a.hash(data))
    }

    private static func replace(_ target: URL, with temporary: URL) throws {
        #if os(Windows)
        // `rename(2)` of the C runtime refuses an existing target. MoveFileExW replaces it, and WRITE_THROUGH returns
        // only once the move is on disk.
        let flags = DWORD(MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)
        let moved = windowsPath(temporary).withCString(encodedAs: UTF16.self) { from in
            windowsPath(target).withCString(encodedAs: UTF16.self) { to in
                MoveFileExW(from, to, flags)
            }
        }
        if !moved { throw PageFileError.replaceFailed(code: Int32(bitPattern: GetLastError())) }
        #else
        if rename(temporary.path, target.path) != 0 { throw PageFileError.replaceFailed(code: errno) }
        #endif
    }

    #if os(Windows)
    /// `URL.path` may read `/C:/x/y`; Win32 wants `C:\x\y`.
    private static func windowsPath(_ url: URL) -> String {
        var path = url.path
        if path.hasPrefix("/"), path.dropFirst().dropFirst().first == ":" { path.removeFirst() }
        return path.replacingOccurrences(of: "/", with: "\\")
    }
    #endif
}
