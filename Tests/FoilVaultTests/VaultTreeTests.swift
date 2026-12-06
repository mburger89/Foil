import Foundation
import Testing
@testable import FoilVault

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

/// The sort key replaced `String.compare(options: [.caseInsensitive, .numeric])`, which costs over a second to sort 10,000
/// names. It must order every pair as `compare` does.
@Suite struct VaultSortKeyTests {
    private static let names = [
        "Note 2", "note 10", "Note 10", "Note 02", "Note 1", "note", "Note", "NOTE", "Note 2b", "Note 2a", "Note 100",
        "Éclair", "eclair", "Eclair", "E\u{0301}clair", "\u{00C9}clair", "Fig", "fig", "Zebra", "zebra",
        "Ångström", "Angstrom", "Zoë", "Zoe", "Zoe\u{0308}", "Zo\u{00EB}", "Cafe\u{0301}", "Caf\u{00E9}", "Cafe", "Café 2",
        "a-b", "a_b", "a b", "a.b", "a1", "a01", "a001", "a10", "a2", "a1b", "a01b", "10", "9", "007", "7", "0", "00",
        "日本", "ß", "ss", "Straße", "ae", "æ", "Ö", "o", "p", "~x", "!x", "[x", "_x", "x", "x "
    ]

    @Test(arguments: names) func theKeyOrdersEveryPairAsCompareDoes(_ left: String) {
        let leftKey = VaultScanner.sortKey(left)
        for right in Self.names {
            let expected = left.compare(right, options: [.caseInsensitive, .numeric])
            let order = VaultScanner.compare(leftKey, VaultScanner.sortKey(right))
            let got: ComparisonResult = order < 0 ? .orderedAscending : order == 0 ? .orderedSame : .orderedDescending
            #expect(got == expected,
                    "\(left.debugDescription) against \(right.debugDescription): key \(got.rawValue), compare \(expected.rawValue)")
        }
    }

    @Test func theTreeOrderIsTheNaturalOrder() throws {
        let temp = try TempVault()
        for name in ["Note 10", "note 2", "Note 1", "Note 02", "Éclair", "Zebra", "apple"] { try temp.file("\(name).md") }
        let titles = try VaultScanner.scan(temp.vault()).map(\.title)
        #expect(titles == ["apple", "Note 1", "Note 02", "note 2", "Note 10", "Zebra", "Éclair"], "\(titles)")
    }
}
