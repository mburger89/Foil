import Foundation
@testable import FoilVault

/// A throwaway vault on disk, removed when the value goes away.
final class TempVault {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("foil-vault-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    func file(_ path: String, _ text: String = "x") throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    func folder(_ path: String) throws {
        try FileManager.default.createDirectory(at: root.appendingPathComponent(path), withIntermediateDirectories: true)
    }

    func vault() throws -> Vault { try Vault(root: root) }

    func text(_ path: String) throws -> String {
        let data = try Data(contentsOf: root.appendingPathComponent(path))
        return String(bytes: data, encoding: .utf8) ?? "<not UTF-8>"
    }

    /// The names directly inside `path` ("" for the root), sorted.
    func names(_ path: String = "") throws -> [String] {
        let url = path.isEmpty ? root : root.appendingPathComponent(path)
        return try FileManager.default.contentsOfDirectory(atPath: url.path).sorted()
    }

    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path) }
}
