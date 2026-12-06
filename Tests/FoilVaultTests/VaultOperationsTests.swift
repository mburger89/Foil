import Foundation
import Testing
@testable import FoilVault

struct VaultOperationsTests {
    @Test func createPicksAFreeName() throws {
        let temp = try TempVault()
        let vault = try temp.vault()
        #expect(try vault.createPage(title: "Notes", under: nil) == "Notes.md")
        #expect(try vault.createPage(title: "Notes", under: nil) == "Notes 2.md")
        // Case and normalisation count as the same name.
        #expect(try vault.createPage(title: "NOTES", under: nil) == "NOTES 3.md")
        #expect(try temp.text("Notes.md") == "")
        #expect(try vault.createPage(title: "Cafe\u{301}", under: nil) == "Cafe\u{301}.md")
        #expect(try vault.createPage(title: "Caf\u{E9}", under: nil) == "Caf\u{E9} 2.md")
    }

    @Test func aChildPageCreatesItsParentsFolder() throws {
        let temp = try TempVault()
        try temp.file("A.md")
        let vault = try temp.vault()
        #expect(try vault.createPage(title: "B", under: "A.md") == "A/B.md")
        #expect(temp.exists("A/B.md"))
        #expect(try vault.createPage(title: "B", under: "A.md") == "A/B 2.md")
        // Under a plain folder, and under a child of a child.
        try temp.folder("Folder")
        #expect(try vault.createPage(title: "C", under: "Folder") == "Folder/C.md")
        #expect(try vault.createPage(title: "D", under: "A/B.md") == "A/B/D.md")
        #expect(throws: VaultError.notFound("Nowhere")) { try vault.createPage(title: "E", under: "Nowhere") }
    }

    @Test func aChildJoinsAnExistingFolderOfAnotherSpelling() throws {
        let temp = try TempVault()
        try temp.file("Notes.md")
        try temp.folder("notes")
        let vault = try temp.vault()
        #expect(try vault.createPage(title: "B", under: "Notes.md") == "notes/B.md")
        #expect(try temp.names() == ["Notes.md", "notes"])
    }

    @Test func renameMovesThePageAndItsFolder() throws {
        let temp = try TempVault()
        try temp.file("A.md", "body")
        try temp.file("A/B.md")
        try temp.file("Other.md")
        let vault = try temp.vault()
        #expect(try vault.rename("A.md", to: "Z") == "Z.md")
        #expect(try temp.names() == ["Other.md", "Z", "Z.md"])
        #expect(try temp.text("Z.md") == "body")
        #expect(temp.exists("Z/B.md"))
        // A taken name gets a number.
        #expect(try vault.rename("Z.md", to: "Other") == "Other 2.md")
        #expect(temp.exists("Other 2/B.md"))
        // The same name again changes nothing.
        #expect(try vault.rename("Other 2.md", to: "Other 2") == "Other 2.md")
        #expect(throws: VaultError.notFound("Gone.md")) { try vault.rename("Gone.md", to: "X") }
    }

    @Test func aCaseOnlyRenameWorks() throws {
        let temp = try TempVault()
        try temp.file("notes.md", "body")
        try temp.file("notes/Child.md")
        let vault = try temp.vault()
        #expect(try vault.rename("notes.md", to: "Notes") == "Notes.md")
        // On a case-insensitive volume the names must have changed spelling, not merely resolve.
        #expect(try temp.names() == ["Notes", "Notes.md"])
        #expect(try temp.text("Notes.md") == "body")
        #expect(temp.exists("Notes/Child.md"))
        #expect(try VaultScanner.scan(vault).map(\.path) == ["Notes.md"])
    }

    @Test func renameRefusesABadName() throws {
        let temp = try TempVault()
        try temp.file("A.md")
        let vault = try temp.vault()
        #expect(throws: VaultError.invalidName(.forbiddenCharacter("/"))) { try vault.rename("A.md", to: "a/b") }
        #expect(throws: VaultError.invalidName(.empty)) { try vault.rename("A.md", to: "") }
        #expect(throws: VaultError.invalidName(.reservedOnWindows)) { try vault.createPage(title: "con", under: nil) }
        #expect(try temp.names() == ["A.md"])
    }

    @Test func moveCarriesThePageAndItsFolder() throws {
        let temp = try TempVault()
        try temp.file("A.md", "a")
        try temp.file("A/Child.md")
        try temp.file("Target.md")
        try temp.file("Folder/Target.md")
        let vault = try temp.vault()
        #expect(try vault.move("A.md", under: "Folder") == "Folder/A.md")
        #expect(temp.exists("Folder/A/Child.md"))
        #expect(!temp.exists("A.md") && !temp.exists("A"))
        // Under a page, with a number where the name is taken there.
        #expect(try vault.move("Folder/Target.md", under: nil) == "Target 2.md")
        #expect(try vault.move("Folder/A.md", under: "Target.md") == "Target/A.md")
        #expect(temp.exists("Target/A/Child.md"))
        #expect(try vault.move("Target/A.md", under: nil) == "A.md")
    }

    @Test func moveRefusesItsOwnSubtree() throws {
        let temp = try TempVault()
        try temp.file("A.md")
        try temp.file("A/B.md")
        try temp.file("A/B/C.md")
        let vault = try temp.vault()
        #expect(throws: VaultError.intoOwnSubtree) { try vault.move("A.md", under: "A.md") }
        #expect(throws: VaultError.intoOwnSubtree) { try vault.move("A.md", under: "A/B.md") }
        #expect(throws: VaultError.intoOwnSubtree) { try vault.move("A.md", under: "A") }
        #expect(try temp.names() == ["A", "A.md"])
        #expect(try temp.names("A") == ["B", "B.md"])
    }

    @Test func deleteKeepsEverythingSomewhere() throws {
        let temp = try TempVault()
        try temp.file("A.md", "body")
        try temp.file("A/B.md")
        let vault = try temp.vault()
        #if os(macOS)
        let trashed = try vault.delete("A.md", using: .system)
        defer { for url in trashed { try? FileManager.default.removeItem(at: url) } }
        #expect(trashed.count == 2)
        #else
        try vault.delete("A.md")
        #endif
        #expect(!temp.exists("A.md") && !temp.exists("A"))
        #if !os(macOS)
        let kept = try temp.names(".trash")
        #expect(kept.count == 2)
        #expect(try temp.text(".trash/\(kept.first { $0.hasSuffix(".md") }!)") == "body")
        #endif
    }

    @Test func theVaultTrashKeepsBothAndNumbersATakenName() throws {
        let temp = try TempVault()
        let vault = try temp.vault()
        let when = Date(timeIntervalSince1970: 1_764_900_000)
        for round in 1...2 {
            try temp.file("A.md", "round \(round)")
            try temp.file("A/B.md")
            _ = try vault.delete("A.md", using: .vaultFolder, at: when)
        }
        let stamp = VaultTrash.stamp(when)
        #expect(stamp.count == 17)
        #expect(try temp.names(".trash") == ["\(stamp) A", "\(stamp) A 2", "\(stamp) A 2.md", "\(stamp) A.md"])
        #expect(try temp.text(".trash/\(stamp) A.md") == "round 1")
        #expect(try temp.text(".trash/\(stamp) A 2.md") == "round 2")
        #expect(temp.exists(".trash/\(stamp) A 2/B.md"))
        // The trash is hidden from the tree.
        #expect(try VaultScanner.scan(vault).isEmpty)
    }

    @Test func theTrashStampIsFixed() {
        let utc = TimeZone(identifier: "UTC")!
        #expect(VaultTrash.stamp(Date(timeIntervalSince1970: 0), timeZone: utc) == "1970-01-01 000000")
        #expect(VaultTrash.stamp(Date(timeIntervalSince1970: 1_764_934_245), timeZone: utc) == "2025-12-05 113045")
    }

    @Test func aPlainFolderRenamesAndDeletes() throws {
        let temp = try TempVault()
        try temp.file("Folder/C.md")
        let vault = try temp.vault()
        #expect(try vault.rename("Folder", to: "Stuff") == "Stuff")
        #expect(temp.exists("Stuff/C.md"))
        _ = try vault.delete("Stuff", using: .vaultFolder)
        #expect(!temp.exists("Stuff"))
        #expect(try temp.names(".trash").count == 1)
    }
}
