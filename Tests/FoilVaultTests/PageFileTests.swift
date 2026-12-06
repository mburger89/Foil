import Foundation
import Testing
@testable import FoilVault

struct PageFileTests {
    private struct Crash: Error {}

    @Test func aWriteReplacesTheFileWhole() throws {
        let temp = try TempVault()
        try temp.file("A.md", String(repeating: "long old text ", count: 100))
        let url = temp.root.appendingPathComponent("A.md")
        let fingerprint = try PageFile.write(Data("new".utf8), to: url)
        #expect(try temp.text("A.md") == "new")
        #expect(fingerprint.size == 3)
        #expect(try temp.names() == ["A.md"])
        // A page that does not exist yet is created.
        try PageFile.write(Data("fresh".utf8), to: temp.root.appendingPathComponent("B.md"))
        #expect(try temp.text("B.md") == "fresh")
    }

    @Test func aCrashBeforeTheRenameLeavesTheOldFile() throws {
        let temp = try TempVault()
        try temp.file("A.md", "old")
        #expect(throws: Crash.self) {
            let crash: @Sendable (URL) throws -> Void = { _ in throw Crash() }
            try PageFile.$beforeRename.withValue(crash) {
                try PageFile.write(Data("new".utf8), to: temp.root.appendingPathComponent("A.md"))
            }
        }
        #expect(try temp.text("A.md") == "old")
        let leftovers = try temp.names().filter { $0 != "A.md" }
        #expect(leftovers.count == 1)
        #expect(leftovers[0].hasPrefix(".A.md.foil-"))
        #expect(try VaultScanner.scan(temp.vault()).map(\.path) == ["A.md"])
    }

    @Test func aFingerprintChangesWithTheBytes() throws {
        let temp = try TempVault()
        try temp.file("A.md", "one")
        let url = temp.root.appendingPathComponent("A.md")
        let first = try #require(try PageFile.fingerprint(url))
        #expect(try PageFile.fingerprint(url) == first)
        // Same size, different bytes: the hash tells them apart even when the clock does not.
        try temp.file("A.md", "two")
        let second = try #require(try PageFile.fingerprint(url))
        #expect(second.size == first.size)
        #expect(second.contentHash != first.contentHash)
        #expect(second != first)
        let read = try PageFile.read(url)
        #expect(read.data == Data("two".utf8))
        #expect(read.fingerprint == second)
    }

    @Test func aMissingFileHasNoFingerprint() throws {
        let temp = try TempVault()
        #expect(try PageFile.fingerprint(temp.root.appendingPathComponent("Gone.md")) == nil)
    }

    @Test func theHashIsFNV1a64() {
        #expect(FNV1a.hash(Data()) == 0xcbf2_9ce4_8422_2325)
        #expect(FNV1a.hash(Data("a".utf8)) == 0xaf63_dc4c_8601_ec8c)
    }
}
