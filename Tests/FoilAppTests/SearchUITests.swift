import Foundation
import Testing
import FoilVault
import MetalUI
import MetalUITesting
@testable import FoilApp

/// Task 11 of the phase 2 plan: quick open and the search pane, driven through the headless window over a real index.
@MainActor struct SearchUITests {
    /// A model over `temp` whose index is built, so a query finds what is on disk.
    private func indexed(_ temp: TempVault) async throws -> VaultModel {
        let index = try VaultIndex(vault: try temp.vault(), url: temp.root.appendingPathComponent(".foil-test-index.sqlite"))
        try await index.rebuild()
        return try model(temp, index: index)
    }

    /// Lets the result of the last query reach the window.
    private func drain(_ window: TestWindow, _ finder: VaultFinder) async throws {
        await finder.settled()
        try await window.runUntilIdle()
        settle(window)
    }

    @Test func quickOpenFindsAndOpens() async throws {
        let temp = try TempVault()
        try temp.file("Zebra.md", "stripes")
        try temp.file("Foil Plan.md", "plan")
        try temp.file("Foo.md", "bar")
        let m = try await indexed(temp)
        let window = try shellWindow(m)

        try window.click(label: "Quick open")
        #expect(m.finder.isQuickOpenShown)
        window.typeText("fo")
        try await drain(window, m.finder)
        #expect(m.finder.quickQuery == "fo", "the keys reached the overlay's field")
        #expect(m.finder.quickResults.map(\.path) == ["Foo.md", "Foil Plan.md"], "a prefix of the shorter title first")
        #expect(window.shows("Foil Plan"), "the hits are drawn: \(window.texts)")

        window.typeKey(.return)
        settle(window)
        #expect(m.selection == "Foo.md", "Return opens the top hit")
        #expect(!m.finder.isQuickOpenShown, "and closes the overlay")
        #expect(try window.element(identifier: "editor").value == "bar")
    }

    @Test func arrowKeysMoveTheSelection() async throws {
        let temp = try TempVault()
        try temp.file("Foo.md", "a")
        try temp.file("Foil.md", "b")
        let m = try await indexed(temp)
        let window = try shellWindow(m)
        try window.click(label: "Quick open")
        window.typeText("fo")
        try await drain(window, m.finder)
        #expect(m.finder.quickResults.map(\.path) == ["Foo.md", "Foil.md"])

        window.typeKey(.downArrow)
        #expect(m.finder.quickSelection == 1)
        window.typeKey(.downArrow)
        #expect(m.finder.quickSelection == 1, "stops at the last hit")
        window.typeKey(.upArrow)
        #expect(m.finder.quickSelection == 0)
        window.typeKey(.downArrow)
        window.typeKey(.return)
        settle(window)
        #expect(m.selection == "Foil.md")
    }

    @Test func escapeClosesQuickOpen() throws {
        let temp = try TempVault()
        try temp.file("Foo.md", "a")
        let m = try model(temp)
        let window = try shellWindow(m)

        try window.click(label: "Quick open")
        #expect(m.finder.isQuickOpenShown)
        #expect(window.shows("to open"), "the footer's hints are drawn: \(window.texts)")
        window.typeKey(.escape)
        settle(window)
        #expect(!m.finder.isQuickOpenShown)
        #expect(!window.shows("to open"), "the overlay is gone")
        #expect(m.selection == nil, "nothing was opened")
    }

    @Test func searchShowsLinesAndOpensTheHit() async throws {
        let temp = try TempVault()
        try temp.file("Pasta.md", "# Pasta\nBoil water first.\nThen add the penne to the water.")
        try temp.file("Other.md", "nothing here")
        let m = try await indexed(temp)
        let window = try shellWindow(m)

        try window.click(label: "Search")
        #expect(m.finder.isSearchShown)
        #expect(!window.shows("Pages"), "the pane replaces the tree and the sections")
        window.typeText("penne")
        try await drain(window, m.finder)
        #expect(m.finder.searchResults.map(\.path) == ["Pasta.md"])
        #expect(window.shows("1 result"), "the count: \(window.texts)")
        let label = "Pasta, Then add the penne to the water."   // a hit is one button: the title, then the line
        #expect(try window.element(label: label).role == .button, "the title and the matching line")

        try window.click(label: label)
        #expect(m.selection == "Pasta.md", "a hit opens its page")
        #expect(m.finder.isSearchShown, "and the pane stays")
    }

    @Test func aStaleResultNeverReplacesANewerOne() async throws {
        let temp = try TempVault()
        try temp.file("Foo.md", "a")
        let m = try model(temp)
        let finder = m.finder
        let gate = Gate()
        finder.titleQuery = { query, _ in
            if query == "f" { await gate.wait() }   // the first query answers last
            return [TitleHit(path: "\(query).md", title: query)]
        }
        finder.showQuickOpen()

        finder.setQuickQuery("f")
        let slow = finder.quickTask
        finder.setQuickQuery("fo")
        await finder.quickTask?.value
        #expect(finder.quickResults.map(\.path) == ["fo.md"])

        await gate.open()
        await slow?.value
        #expect(finder.quickResults.map(\.path) == ["fo.md"], "the late answer to the first query is dropped")
    }

    @Test func aStaleSearchNeverReplacesANewerOne() async throws {
        let m = try model(try TempVault())
        let finder = m.finder
        let gate = Gate()
        finder.textQuery = { query, _ in
            if query == "a" { await gate.wait() }
            return [SearchHit(path: "\(query).md", title: query, line: "", lineNumber: 0)]
        }
        finder.setSearchQuery("a")
        let slow = finder.searchTask
        finder.setSearchQuery("ab")
        await finder.searchTask?.value
        await gate.open()
        await slow?.value
        #expect(finder.searchResults.map(\.path) == ["ab.md"])
    }

    @Test func searchingWhileTheIndexBuildsShowsWhatIsIndexedSoFar() async throws {
        let temp = try TempVault()
        let total = 2000   // four of the index's 500-page batches
        for number in 1...total { try temp.file(String(format: "P%05d.md", number), String(format: "needle%05d", number)) }
        let index = try VaultIndex(vault: try temp.vault(), url: temp.root.appendingPathComponent(".foil-test-index.sqlite"))
        let m = try model(temp, index: index)
        let build = Task { try await index.rebuild() }

        // The first batch holds P00001: ask for it until it shows, while later batches are still being written.
        var found = false
        var indexedWhenFound = 0
        for _ in 0..<2000 where !found {
            m.finder.setSearchQuery("needle00001")
            m.finder.setSearchQuery("needle0000")   // a different text each time, so the query really runs
            m.finder.setSearchQuery("needle00001")
            await m.finder.settled()
            if m.finder.searchResults.map(\.path) == ["P00001.md"] {
                found = true
                indexedWhenFound = await index.pageCount()
            }
            await Task.yield()
        }
        #expect(found, "a page in the first batch is found before the build ends")
        #expect(indexedWhenFound < total, "while the index was still filling: \(indexedWhenFound) of \(total)")
        try await build.value
        #expect(await index.pageCount() == total)
    }

    @Test func theMatchWordInAHitsLineCarriesTheHighlightFill() {
        let line = "Then add the penne to the water."
        let positions = Highlight.positions(of: "penne", in: line, subsequence: false)
        let text = Highlight.attributed(
            line, marking: positions, size: 13, color: Palette.secondary, markColor: Palette.text, fill: Palette.searchHighlight)
        var filled = ""
        var plain = ""
        for run in text.runs {
            let piece = String(text[run.range].characters)
            if run.backgroundColor == Palette.searchHighlight {
                filled += piece
                #expect(run.foregroundColor == Palette.text, "the match is in the text colour")
            } else {
                plain += piece
                #expect(run.backgroundColor == nil, "nothing else is filled")
            }
        }
        #expect(filled == "penne", "the fill is the match word and nothing more: \(filled)")
        #expect(plain == "Then add the  to the water.")
    }

    @Test func theMatchedLettersAreTheOnesTheQueryNamed() {
        #expect(Highlight.positions(of: "lau", in: "Pasta \u{E0} la puttanesca") == [8, 9, 12], "the spec's own example")
        #expect(Highlight.positions(of: "cafe", in: "Caf\u{E9} Noir") == [0, 1, 2, 3], "accent-insensitive")
        #expect(Highlight.positions(of: "fo", in: "Foil Plan") == [0, 1], "a prefix is the leading letters")
        #expect(Highlight.positions(of: "fp", in: "Foil Plan") == [0, 5], "a subsequence takes the first letters in order")
        #expect(Highlight.positions(of: "plan", in: "Foil Plan") == [5, 6, 7, 8], "a substring is contiguous")
        #expect(Highlight.positions(of: "zz", in: "Foil Plan").isEmpty)
        #expect(Highlight.positions(of: "", in: "Foil Plan").isEmpty)
    }
}

/// A door a test holds shut: `wait` returns once `open` has been called.
actor Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        isOpen = true
        for continuation in waiting { continuation.resume() }
        waiting = []
    }
}
