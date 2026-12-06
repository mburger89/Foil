import FoilCore
import Foundation
import Testing
@testable import FoilVault

@Suite struct VaultIndexTests {
    /// An index file in its own folder, outside the vault.
    private final class Scratch {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("foil-index-\(UUID().uuidString)")
        init() throws { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
        deinit { try? FileManager.default.removeItem(at: root) }
        func url(_ name: String = "index.sqlite") -> URL { root.appendingPathComponent(name) }
    }

    private func built(_ files: [String: String], scratch: Scratch) async throws -> (VaultIndex, TempVault) {
        let temp = try TempVault()
        for (path, text) in files { try temp.file(path, text) }
        let index = try VaultIndex(vault: try temp.vault(), url: scratch.url())
        try await index.rebuild()
        return (index, temp)
    }

    @Test func theRebuiltIndexEqualsTheUpdatedIndex() async throws {
        let scratch = try Scratch()
        let temp = try TempVault()
        let vault = try temp.vault()
        try temp.file("A.md", "---\ntitle: Alpha\ntags: [x, y]\n---\n\n# Heading\n\nSee [b](B.md#top) and [web](https://x.org/a.md).\n")
        try temp.file("B.md", "Plain *text* about cafés.\n")
        try temp.file("Folder/C.md", "[up](../A.md) and [gone](../../out.md)\n")
        try temp.folder("Folder/Deep")
        let updated = try VaultIndex(vault: vault, url: scratch.url("updated.sqlite"))
        try await updated.rebuild()

        // Each step, then the paths the watcher would report for it.
        var changed: Set<String> = []
        let create = try vault.createPage(title: "New", under: nil)
        try temp.file(create, "# New\n\nlink to [a](A.md)\n")
        changed.insert(create)
        try temp.file("A.md", "# Alpha edited\n\nnow with [c](Folder/C.md)\n")
        changed.insert("A.md")
        try await updated.update(changed)

        let renamed = try vault.rename("A.md", to: "Alpha")
        try await updated.update(["A.md", renamed])
        let cased = try vault.rename(renamed, to: "alpha")
        try await updated.update([renamed, cased])
        let moved = try vault.move("B.md", under: "Folder")
        try await updated.update(["B.md", moved])
        try FileManager.default.removeItem(at: temp.root.appendingPathComponent("Folder/C.md"))
        try await updated.update(["Folder/C.md"])
        let parent = try vault.createPage(title: "Parent", under: nil)
        let kid = try vault.createPage(title: "Kid", under: parent)
        try temp.file(kid, "kid text\n")
        try await updated.update([parent, kid])
        let mother = try vault.rename(parent, to: "Mother")
        try await updated.update([parent, "Parent", mother, "Mother"])
        try Data([0xFF, 0xFE, 0x41]).write(to: temp.root.appendingPathComponent("Binary.md"))
        try await updated.update(["Binary.md"])

        let rebuilt = try VaultIndex(vault: vault, url: scratch.url("rebuilt.sqlite"))
        try await rebuilt.rebuild()
        let left = try await updated.snapshot()
        let right = try await rebuilt.snapshot()
        #expect(left == right)
        #expect(left.rows.map(\.path) == ["Binary.md", "Folder/B.md", "Mother.md", "Mother/Kid.md", "New.md", "alpha.md"])
        #expect(await updated.titles(matching: "kid", limit: 5) == [TitleHit(path: "Mother/Kid.md", title: "Kid")])
    }

    @Test func updateRemovesWhatIsGone() async throws {
        let scratch = try Scratch()
        let (index, temp) = try await built(["Gone.md": "words\n", "Gone/Kid.md": "kid\n", "Stay.md": "stay\n"], scratch: scratch)
        try FileManager.default.removeItem(at: temp.root.appendingPathComponent("Gone"))
        try FileManager.default.removeItem(at: temp.root.appendingPathComponent("Gone.md"))
        try await index.update(["Gone.md", "Gone"])
        #expect(try await index.snapshot().rows.map(\.path) == ["Stay.md"])
        #expect(try await index.search("kid", limit: 5).isEmpty)
        #expect(await index.titles(matching: "gone", limit: 5).isEmpty)
    }

    @Test func searchFindsWordsNotSyntax() async throws {
        let (index, _) = try await built(["Idea.md": "A **bold** idea.\n", "Other.md": "nothing\n"], scratch: try Scratch())
        let hits = try await index.search("bold idea", limit: 10)
        #expect(hits.map(\.path) == ["Idea.md"])
        #expect(hits.first?.line == "A bold idea.")
        #expect(try await index.search("**", limit: 10).isEmpty)
        #expect(try await index.search("   ", limit: 10).isEmpty)
        #expect(try await index.search("", limit: 10).isEmpty)
    }

    @Test func aQueryIsQuotedNotInterpreted() async throws {
        let (index, _) = try await built(["Idea.md": "plain words\n"], scratch: try Scratch())
        for hostile in ["\"", "plain\"", "NOT", "a OR b", "title:plain", "(plain", "plain*", "-plain", "^plain", "NEAR(a b)"] {
            _ = try await index.search(hostile, limit: 5)
        }
        #expect(try await index.search("plain*", limit: 5).map(\.path) == ["Idea.md"])
    }

    @Test func searchIgnoresCaseAndAccents() async throws {
        let (index, _) = try await built(["Café.md": "Crème brûlée\n", "Tea.md": "leaves\n"], scratch: try Scratch())
        #expect(try await index.search("CREME brulee", limit: 5).map(\.path) == ["Café.md"])
        #expect(try await index.search("café", limit: 5).map(\.path) == ["Café.md"])
        #expect(try await index.search("cre", limit: 5).map(\.path) == ["Café.md"])
    }

    @Test func searchShowsTheMatchingLine() async throws {
        let (index, _) = try await built(
            ["P.md": "# First\n\nnothing here\n\n- needle in a list\n\n```\ncode needle\n```\n"], scratch: try Scratch())
        let hit = try #require(try await index.search("needle", limit: 5).first)
        #expect(hit.line == "needle in a list")
        #expect(hit.lineNumber == 3)  // lines of the plain text: one per block
        // A title-only match has no line.
        let (other, _) = try await built(["Zebra.md": "stripes\n"], scratch: try Scratch())
        let titleOnly = try #require(try await other.search("zebra", limit: 5).first)
        #expect(titleOnly.line.isEmpty && titleOnly.lineNumber == 0)
    }

    @Test func aNonUTF8PageIsIndexedByItsTitleOnly() async throws {
        let scratch = try Scratch()
        let temp = try TempVault()
        try Data([0x66, 0xFF, 0xFE, 0x20, 0x77, 0x6F, 0x72, 0x64]).write(to: temp.root.appendingPathComponent("Latin.md"))
        let index = try VaultIndex(vault: try temp.vault(), url: scratch.url())
        try await index.rebuild()
        let row = try #require(try await index.snapshot().rows.first)
        #expect(row.title == "Latin" && row.body.isEmpty && !row.readable && row.links.isEmpty)
        #expect(try await index.search("latin", limit: 5).map(\.path) == ["Latin.md"])
        #expect(try await index.search("word", limit: 5).isEmpty)
    }

    @Test func titleMatchRanksAsSpecifiedInTheIndex() async throws {
        let files = ["Plan.md": "", "Project Plan.md": "", "Planet.md": "", "Explain.md": "", "P l a n.md": "", "Pl.md": ""]
        let (index, _) = try await built(files, scratch: try Scratch())
        let paths = await index.titles(matching: "plan", limit: 10).map(\.path)
        // Whole, prefix, word start, substring, subsequence; within a rank the shorter title, then the path.
        #expect(paths == ["Plan.md", "Planet.md", "Project Plan.md", "Explain.md", "P l a n.md"])
        #expect(await index.titles(matching: "plan", limit: 2).count == 2)
        #expect(await index.titles(matching: "", limit: 5).isEmpty)
    }

    @Test func aComposedQueryFindsADecomposedTitle() async throws {
        let (index, _) = try await built(["Cafe\u{301}.md": "x\n"], scratch: try Scratch())
        let hits = await index.titles(matching: "Caf\u{E9}", limit: 5)
        #expect(hits.map(\.title) == ["Caf\u{E9}"])
        #expect(await index.titles(matching: "CAFE", limit: 5).count == 1)
        #expect(try await index.search("caf\u{E9}", limit: 5).count == 1)
    }

    @Test func frontMatterAndLinksAreStored() async throws {
        let text = """
            ---
            title: Hello
            tags: [a, b]
            ---

            [one](One.md) [two](sub/Two.MD#frag) [dup](One.md) [enc](My%20Page.md) [up](../x.md)
            [web](https://a.b/c.md) [mail](mailto:a@b.md) [abs](/Root.md) [anchor](#top) [txt](notes.txt)
            """
        let (index, _) = try await built(["Dir/P.md": text], scratch: try Scratch())
        #expect(try await index.frontMatter(of: "Dir/P.md") == ["title": .string("Hello"), "tags": .list(["a", "b"])])
        #expect(try await index.linkTargets(from: "Dir/P.md") == ["Dir/One.md", "Dir/sub/Two.MD", "Dir/My Page.md", "x.md"])
        #expect(try await index.linkTargets(from: "Nope.md").isEmpty)
        #expect(try await index.frontMatter(of: "Nope.md").isEmpty)
    }

    @Test func aLinkThatLeavesTheVaultIsDropped() {
        #expect(PageRecord.target(of: "../../a.md", from: ["X"]) == nil)
        #expect(PageRecord.target(of: "../a.md", from: ["X"]) == "a.md")
        #expect(PageRecord.target(of: "./a.md", from: []) == "a.md")
        #expect(PageRecord.target(of: "x/../a.md", from: []) == "a.md")
        #expect(PageRecord.target(of: "../a.md", from: []) == nil)
    }

    @Test func aSchemaChangeRebuilds() async throws {
        let scratch = try Scratch()
        let temp = try TempVault()
        try temp.file("A.md", "alpha\n")
        let vault = try temp.vault()
        do {
            let index = try VaultIndex(vault: vault, url: scratch.url())
            try await index.rebuild()
            #expect(await index.pageCount() == 1)
        }
        do {
            let raw = try SQLiteDatabase(url: scratch.url())
            try raw.execute("CREATE TABLE marker(x)")
            try raw.setUserVersion(IndexSchema.version + 1)
        }
        let index = try VaultIndex(vault: vault, url: scratch.url())
        #expect(await index.pageCount() == 0)
        try await index.rebuild()
        #expect(try await index.search("alpha", limit: 5).count == 1)
        let raw = try SQLiteDatabase(url: scratch.url())
        #expect(try raw.userVersion == IndexSchema.version)
        let marker = try raw.prepare("SELECT name FROM sqlite_master WHERE name = 'marker'")
        #expect(try !marker.step())
    }

    @Test func aWarmIndexIsKeptWhenTheVersionMatches() async throws {
        let scratch = try Scratch()
        let temp = try TempVault()
        try temp.file("A.md", "alpha\n")
        do {
            let index = try VaultIndex(vault: try temp.vault(), url: scratch.url())
            try await index.rebuild()
        }
        let again = try VaultIndex(vault: try temp.vault(), url: scratch.url())
        #expect(await again.pageCount() == 1)
        #expect(await again.titles(matching: "a", limit: 5).count == 1)
    }

    @Test func theIndexLivesOutsideTheVault() async throws {
        let scratch = try Scratch()
        let (index, temp) = try await built(["A.md": "x\n", "Dir/B.md": "y\n"], scratch: scratch)
        try await index.update(["A.md"])
        #expect(try temp.names() == ["A.md", "Dir"])
        #expect(try temp.names("Dir") == ["B.md"])
        #expect(FileManager.default.fileExists(atPath: scratch.url().path))
    }

    @Test func aRebuildCommitsInBatchesAndAnswersBetweenThem() async throws {
        let scratch = try Scratch()
        let temp = try TempVault()
        let count = VaultIndex.batchSize * 3 + 7
        for number in 0..<count { try temp.file(String(format: "Page %05d.md", number), "word\(number % 10) shared\n") }
        let index = try VaultIndex(vault: try temp.vault(), url: scratch.url())
        let build = Task { try await index.rebuild() }
        var seen: Set<Int> = []
        while !(build.isCancelled) {
            let found = await index.pageCount()
            seen.insert(found)
            if found == count { break }
            await Task.yield()
        }
        try await build.value
        #expect(await index.pageCount() == count)
        // Counts observed along the way are whole batches: it was usable, and never half a batch.
        #expect(seen.allSatisfy { $0 % VaultIndex.batchSize == 0 || $0 == count })
        #expect(seen.contains { $0 > 0 && $0 < count })
        #expect(try await index.search("shared", limit: 3).count == 3)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["FOIL_RUN_TIMING"] == "1"))
    func searchIsFastOnTenThousandPages() async throws {
        let scratch = try Scratch()
        let temp = try TempVault()
        let words = ["alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf", "hotel", "india", "juliet", "kilo", "lima"]
        for number in 0..<10_000 {
            let body = (0..<40).map { words[(number * 7 + $0 * 3) % words.count] + String($0 % 5) }.joined(separator: " ")
            try temp.file("Folder \(number % 50)/Page \(number).md", "# Page \(number)\n\n\(body)\n\nneedle\(number)\n")
        }
        let index = try VaultIndex(vault: try temp.vault(), url: scratch.url())
        let started = Date()
        try await index.rebuild()
        print("TIMING rebuild of 10000 pages: \(Int(Date().timeIntervalSince(started) * 1000)) ms")

        func median(_ body: () async throws -> Void) async rethrows -> Double {
            var samples: [Double] = []
            for _ in 0..<20 {
                let start = DispatchTime.now().uptimeNanoseconds
                try await body()
                samples.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
            }
            return samples.sorted()[10]
        }
        let queries = ["alpha1 bravo", "needle42", "charlie0 delta3 echo", "kilo"]
        var turn = 0
        let search = try await median {
            _ = try await index.search(queries[turn % queries.count], limit: 50)
            turn += 1
        }
        let quick = await median {
            _ = await index.titles(matching: "page 99", limit: 50)
        }
        print("TIMING median of 20 searches: \(search) ms; median of 20 quick-open queries: \(quick) ms")
        #expect(search < 50)
        #expect(quick < 50)
    }
}
