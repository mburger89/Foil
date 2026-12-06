import Foundation
import Testing
@testable import FoilVault

/// A throwaway vault on disk, removed when the test ends.
private final class TempVault {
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
}

/// The tree as text, one item per line, indented by depth: `A.md`, `  B.md`, `Folder/`.
private func outline(_ items: [VaultItem], depth: Int = 0, limit: Int = 8) -> [String] {
    var lines: [String] = []
    for item in items {
        lines.append(String(repeating: "  ", count: depth) + item.title + (item.kind == .folder ? "/" : ""))
        if let children = item.children, depth < limit {
            lines += outline(children, depth: depth + 1, limit: limit)
        }
    }
    return lines
}

private func paths(_ items: [VaultItem]) -> [String] {
    items.flatMap { [$0.path] + paths($0.children ?? []) }
}

@Suite struct VaultTreeTests {
    @Test func aVaultMustBeADirectory() throws {
        let temp = try TempVault()
        try temp.file("a.md")
        #expect(throws: (any Error).self) { try Vault(root: temp.root.appendingPathComponent("a.md")) }
        #expect(throws: (any Error).self) { try Vault(root: temp.root.appendingPathComponent("missing")) }
    }

    @Test func theTreeMirrorsTheFolders() throws {
        let temp = try TempVault()
        try temp.file("A.md")
        try temp.file("A/B.md")
        try temp.file("Folder/C.md")
        try temp.folder("Folder/Deep")
        // None of these is a page.
        try temp.file(".git/x.md")
        try temp.folder(".obsidian")
        try temp.file(".Name.md.icloud")
        try temp.file("assets/pic.png")
        try temp.file("A/assets/pic.md")
        try temp.file("notes.txt")
        #if os(Windows)
        // Creating a symbolic link needs a privilege (or developer mode) that a CI runner may lack.
        #else
        try FileManager.default.createSymbolicLink(at: temp.root.appendingPathComponent("loop"), withDestinationURL: temp.root)
        try FileManager.default.createSymbolicLink(at: temp.root.appendingPathComponent("A/up"), withDestinationURL: temp.root)
        #endif
        let items = try VaultScanner.scan(temp.vault())
        #expect(outline(items) == ["A", "  B", "Folder/", "  C", "  Deep/"])
        #expect(paths(items) == ["A.md", "A/B.md", "Folder", "Folder/C.md", "Folder/Deep"])
        #expect(items[0].kind == .page)
        #expect(items[0].children?.count == 1)
        #expect(items[1].kind == .folder)
        #expect(items[1].children?[1].children == [])
    }

    @Test func aPageWithNoFolderHasNilChildren() throws {
        let temp = try TempVault()
        try temp.file("Lone.md")
        let items = try VaultScanner.scan(temp.vault())
        #expect(items.count == 1)
        #expect(items[0].children == nil)
    }

    @Test func theExtensionIsComparedWithoutCase() throws {
        let temp = try TempVault()
        try temp.file("Big.MD")
        let items = try VaultScanner.scan(temp.vault())
        #expect(items.map(\.title) == ["Big"])
    }

    @Test func aPageAndItsFolderPairAcrossNormalisation() throws {
        let temp = try TempVault()
        let decomposed = "Cafe\u{301}"
        let composed = "Caf\u{E9}"
        try temp.file("\(decomposed).md")
        try temp.file("\(composed)/Menu.md")
        let items = try VaultScanner.scan(temp.vault())
        #expect(items.count == 1)
        #expect(items[0].kind == .page)
        #expect(items[0].title == composed)
        #expect(items[0].children?.map(\.title) == ["Menu"])
    }

    @Test func aPageAndItsFolderPairAcrossCase() throws {
        let temp = try TempVault()
        try temp.file("Notes.md")
        try temp.file("notes/One.md")
        let items = try VaultScanner.scan(temp.vault())
        #expect(items.count == 1)
        #expect(items[0].children?.map(\.title) == ["One"])
    }

    @Test func siblingsSortNumerically() throws {
        let temp = try TempVault()
        for name in ["Note 10", "Note 2", "note 1", "Zed", "alpha"] { try temp.file("\(name).md") }
        let items = try VaultScanner.scan(temp.vault())
        #expect(items.map(\.title) == ["alpha", "note 1", "Note 2", "Note 10", "Zed"])
    }

    @Test func aSymbolicLinkToAFolderIsNeverFollowed() throws {
        #if os(Windows)
        // Creating a symbolic link needs a privilege (or developer mode) that a CI runner may lack.
        #else
        let temp = try TempVault()
        try temp.file("Real/Inside.md")
        try FileManager.default.createSymbolicLink(
            at: temp.root.appendingPathComponent("Link"), withDestinationURL: temp.root.appendingPathComponent("Real"))
        try FileManager.default.createSymbolicLink(at: temp.root.appendingPathComponent("Self"), withDestinationURL: temp.root)
        let items = try VaultScanner.scan(temp.vault())
        #expect(outline(items) == ["Real/", "  Inside"])
        #endif
    }
}
