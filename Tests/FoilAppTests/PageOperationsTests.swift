import Foundation
import Testing
import FoilVault
import MetalUI
import MetalUITesting
@testable import FoilApp

/// Task 10 of the phase 2 plan: new, rename, move, delete, favourites, recents and history, driven through the window
/// over temporary vaults with a manual clock.
@MainActor struct PageOperationsTests {
    /// The middle of the first element with this identifier.
    private func centre(_ window: TestWindow, _ identifier: String) throws -> Point<Pixels> {
        let frame = try #require(try window.elements(where: { $0.identifier == identifier }).first?.frame, "no \(identifier)")
        return Point(x: frame.origin.x + frame.size.width / 2, y: frame.origin.y + frame.size.height / 2)
    }

    /// Replaces the title field's text: a click in it, select all, type.
    private func retitle(_ window: TestWindow, to title: String) throws {
        try window.click(identifier: "page-title")
        #if os(macOS)
        window.typeKey("a", modifierFlags: .command)
        #else
        window.typeKey("a", modifierFlags: .control)   // select all is Ctrl+A off macOS
        #endif
        window.typeText(title)
        settle(window)
    }

    @Test func newPageIsCreatedAndOpenedWithItsTitleSelected() async throws {
        let temp = try TempVault()
        try temp.file("Alpha.md", "one")
        let m = try model(temp)
        let window = try shellWindow(m)

        try window.click(label: "New page")
        #expect(temp.exists("Untitled.md"), "the page is a file at once")
        #expect(m.selection == "Untitled.md")
        #expect(m.document != nil, "and open")
        #expect(m.titleSelection == 0..<8, "the whole title is selected: \(String(describing: m.titleSelection))")
        #expect(try window.focusedElement?.identifier == "page-title", "the caret is in the title field")

        // Typing replaces the selected title; Return names the page.
        window.typeText("Plans")
        settle(window)
        #expect(m.titleDraft == "Plans")
        window.typeKey(.return)
        settle(window)
        await m.waitForTree()
        settle(window)
        #expect(m.selection == "Plans.md")
        #expect(try temp.names() == ["Alpha.md", "Plans.md"], "the file was renamed, not copied")
        #expect(window.shows("Plans"), "the tree shows the new name: \(window.texts)")
    }

    @Test func renamingTheTitleRenamesTheFile() async throws {
        let temp = try TempVault()
        try temp.file("Alpha.md", "")
        try temp.file("Alpha/Child.md", "kid")
        let clock = ManualClock()
        let m = try model(temp, clock: clock)
        let window = try shellWindow(m)
        try window.click(text: "Alpha")

        try retitle(window, to: "Renamed")
        window.typeKey(.return)
        settle(window)
        await m.waitForTree()
        #expect(m.selection == "Renamed.md")
        #expect(try temp.names() == ["Renamed", "Renamed.md"], "the page and its folder moved together")
        #expect(temp.exists("Renamed/Child.md"))
        #expect(m.history.entries == ["Renamed.md"], "back and forward follow the rename")

        // The open document follows: its next save writes the renamed file, not a new copy of the old one.
        try window.click(identifier: "editor")
        window.typeText("after")
        settle(window)
        clock.advance(by: .seconds(2))
        #expect(try temp.text("Renamed.md") == "after", "the text went to the renamed page")
        #expect(!temp.exists("Alpha.md"), "the old file was not written again")
    }

    @Test func aBadTitleIsRefusedInline() throws {
        let temp = try TempVault()
        try temp.file("Alpha.md", "body")
        let m = try model(temp)
        let window = try shellWindow(m)
        try window.click(text: "Alpha")

        try retitle(window, to: "a/b")
        window.typeKey(.return)
        settle(window)
        #expect(window.shows("cannot contain"), "the problem shows under the field: \(window.texts)")
        #expect(m.selection == "Alpha.md")
        #expect(try temp.names() == ["Alpha.md"], "the old name stays")
        #expect(try window.element(identifier: "page-title").value == "a/b", "the user's text is kept to be fixed")

        try retitle(window, to: "Fixed")
        window.typeKey(.return)
        settle(window)
        #expect(!window.shows("cannot contain"), "a good title clears it")
        #expect(try temp.names() == ["Fixed.md"])
    }

    @Test func aCaseOnlyRenameFromTheTitleWorks() async throws {
        let temp = try TempVault()
        try temp.file("notes.md", "")
        try temp.file("notes/Child.md", "kid")
        let clock = ManualClock()
        let m = try model(temp, clock: clock)
        let window = try shellWindow(m)
        try window.click(text: "notes")

        try retitle(window, to: "Notes")
        window.typeKey(.return)
        settle(window)
        await m.waitForTree()
        #expect(m.selection == "Notes.md")
        #expect(try temp.names() == ["Notes", "Notes.md"], "one page and one folder, both in the new case")
        #expect(temp.exists("Notes/Child.md"))
        try window.click(identifier: "editor")
        window.typeText("x")
        settle(window)
        clock.advance(by: .seconds(2))
        #expect(try temp.text("Notes.md") == "x")
        #expect(try temp.names() == ["Notes", "Notes.md"], "saving left no second file")
    }

    @Test func deleteAsksThenRemoves() async throws {
        let temp = try TempVault()
        try temp.file("Alpha.md", "one")
        try temp.file("Beta.md", "two")
        let m = try model(temp)
        let window = try shellWindow(m)
        try window.click(text: "Alpha")
        m.toggleFavourite("Alpha.md")

        window.rightClick(at: try centre(window, "page:Alpha.md"))
        try window.chooseMenuItem("Delete\u{2026}")
        let alert = try #require(window.presentedAlert, "the user is asked")
        #expect(alert.title == "Delete \u{201C}Alpha\u{201D}?")
        #expect(alert.buttons.map(\.title) == ["Move to Trash", "Cancel"])
        #expect(temp.exists("Alpha.md"), "nothing is removed before the answer")

        try window.respondToAlert(button: "Cancel")
        #expect(temp.exists("Alpha.md"), "Cancel keeps it")
        #expect(m.pendingDelete == nil)

        window.rightClick(at: try centre(window, "page:Alpha.md"))
        try window.chooseMenuItem("Delete\u{2026}")
        try window.respondToAlert(button: "Move to Trash")
        await m.waitForTree()
        settle(window)
        #expect(!temp.exists("Alpha.md"), "the page is gone")
        #expect(temp.exists("Beta.md"))
        #expect(m.selection == nil && m.document == nil, "the open page closed")
        #expect(m.favourites.isEmpty && m.recents.isEmpty, "and is forgotten: \(m.favourites) \(m.recents)")
        #expect(m.history.entries.isEmpty)
        #expect(window.shows("Select a page"))
    }

    @Test func dragMovesAPageInsideAnother() async throws {
        let temp = try TempVault()
        try temp.file("Alpha.md", "one")
        try temp.file("Beta.md", "two")
        try temp.file("Beta/Gamma.md", "three")
        let m = try model(temp)
        let window = try shellWindow(m)
        try window.click(text: "Alpha")

        window.drag(from: try centre(window, "page:Alpha.md"), to: try centre(window, "page:Beta.md"))
        await m.waitForTree()
        settle(window)
        #expect(try temp.names() == ["Beta", "Beta.md"], "Alpha went inside Beta")
        #expect(temp.exists("Beta/Alpha.md"))
        #expect(m.selection == "Beta/Alpha.md", "the open page followed it")
        #expect(m.document?.path == "Beta/Alpha.md")

        // Dragging it to the empty part of the tree takes it back to the top level.
        m.select("Beta/Gamma.md")
        let tree = try #require(try window.elements(where: { $0.identifier == "sidebar" }).first?.frame)
        window.drag(
            from: try centre(window, "page:Beta.md"),
            to: Point(x: tree.origin.x + tree.size.width / 2, y: tree.origin.y + tree.size.height - 20))
        await m.waitForTree()
        #expect(temp.exists("Beta.md"), "dropping a top-level page on the root changes nothing")
        m.move("Beta/Gamma.md", under: nil)
        await m.waitForTree()
        #expect(temp.exists("Gamma.md") && !temp.exists("Beta/Gamma.md"))
    }

    @Test func favouritesAndRecentsSurviveARelaunch() async throws {
        let temp = try TempVault()
        for name in ["A", "B", "C"] { try temp.file("\(name).md", name.lowercased()) }
        let state = try TempVault()
        let first = try model(temp, dataDirectory: state.root)
        first.select("A.md")
        first.select("B.md")
        first.select("C.md")
        first.toggleFavourite("B.md")
        first.close()
        #expect(first.recents == ["C.md", "B.md", "A.md"], "newest first")
        #expect(try temp.names() == ["A.md", "B.md", "C.md"], "nothing was written into the vault")
        #expect(!(try state.names()).isEmpty, "the state went to the data folder")

        let second = try model(temp, dataDirectory: state.root)
        #expect(second.favourites == ["B.md"])
        #expect(second.recents == ["C.md", "B.md", "A.md"])
        #expect(second.selection == "C.md", "the last open page is open again")
        #expect(second.editorText == "c")

        // A page deleted while Foil was closed is forgotten, and a 21st page pushes the oldest out.
        second.close()
        try FileManager.default.removeItem(at: temp.root.appendingPathComponent("A.md"))
        let third = try model(temp, dataDirectory: state.root)
        #expect(third.recents == ["C.md", "B.md"])
        for number in 1...22 { try temp.file("P\(number).md") }
        for number in 1...22 { third.select("P\(number).md") }
        #expect(third.recents.count == 20)
        #expect(third.recents.first == "P22.md")
    }

    @Test func backAndForwardRetraceTheOpenedPages() throws {
        let temp = try TempVault()
        for name in ["A", "B", "C"] { try temp.file("\(name).md", "page \(name)") }
        let m = try model(temp)
        let window = try shellWindow(m)
        for name in ["A", "B", "C"] { try window.click(text: name) }
        #expect(m.history.entries == ["A.md", "B.md", "C.md"])

        try window.click(label: "Back")
        #expect(m.selection == "B.md")
        #expect(try window.element(identifier: "editor").value == "page B")
        try window.click(label: "Back")
        #expect(m.selection == "A.md")
        try window.click(label: "Forward")
        #expect(m.selection == "B.md")
        #expect(m.history.entries == ["A.md", "B.md", "C.md"], "going back and forward records nothing")

        // Opening a page from the middle drops what was ahead.
        try window.click(text: "A")
        #expect(m.history.entries == ["A.md", "B.md", "A.md"])
        #expect(!m.history.canGoForward)
    }

    @Test func theStarMakesTheOpenPageAFavourite() throws {
        let temp = try TempVault()
        try temp.file("Alpha.md", "")
        let m = try model(temp)
        let window = try shellWindow(m)
        try window.click(text: "Alpha")
        #expect(!m.isFavourite("Alpha.md"))
        // A page's row in Favourites or Recents is a button named for it.
        func rows() throws -> Int { try window.elements(where: { $0.role == .button && $0.label == "Alpha" }).count }
        let shown = try rows()
        try window.click(label: "Add to favourites")
        #expect(m.favourites == ["Alpha.md"])
        let after = try rows()
        #expect(after == shown + 1, "the Favourites section lists it beside Recents")
        try window.click(label: "Remove from favourites")
        #expect(m.favourites.isEmpty)
    }

    @Test func aRenameOrMoveCarriesFavouritesAndRecentsWithIt() async throws {
        let temp = try TempVault()
        try temp.file("Alpha.md", "")
        try temp.file("Alpha/Child.md", "")
        try temp.file("Dest.md", "")
        let m = try model(temp)
        m.select("Alpha/Child.md")
        m.toggleFavourite("Alpha/Child.md")
        m.rename("Alpha.md", to: "Beta")
        #expect(m.favourites == ["Beta/Child.md"] && m.recents == ["Beta/Child.md"])
        #expect(m.selection == "Beta/Child.md" && m.document?.path == "Beta/Child.md")
        m.move("Beta.md", under: "Dest.md")
        #expect(m.favourites == ["Dest/Beta/Child.md"])
        #expect(m.history.entries == ["Dest/Beta/Child.md"])
        await m.waitForTree()
    }

    @Test func openYourVersionOpensTheConflictCopy() async throws {
        let temp = try TempVault()
        try temp.file("Alpha.md", "start")
        let m = try model(temp)
        let window = try shellWindow(m)
        try window.click(text: "Alpha")
        try window.click(identifier: "editor")
        window.typeText("mine")
        settle(window)
        try temp.file("Alpha.md", "theirs")
        m.handleChanges(["Alpha.md"])
        try await window.runUntilIdle()
        settle(window)
        guard case .conflict(let copy) = m.notice else {
            Issue.record("expected a conflict, got \(String(describing: m.notice))")
            return
        }

        try window.click(label: "Open your version")
        #expect(m.selection == copy)
        #expect(try window.element(identifier: "editor").value?.contains("mine") == true, "the user's text is open")
        #expect(m.notice == nil)
    }
}
