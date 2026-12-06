import Foundation
import Testing
import FoilVault
import MetalUI
import MetalUITesting
@testable import FoilApp

/// Task 9 of the phase 2 plan: the vault window, driven headlessly through `MetalUITesting` over a temporary vault, with a
/// manual clock so autosave is advanced and never waited for.
@MainActor struct VaultWindowTests {
    @Test func openingAVaultShowsItsTree() throws {
        let temp = try TempVault()
        try temp.file("Alpha.md", "one")
        try temp.file("Beta.md", "two")
        try temp.file("Projects.md", "")
        try temp.file("Projects/Foil.md", "inner")
        try temp.file(".hidden.md", "x")
        let window = try shellWindow(try model(temp))

        for title in ["Alpha", "Beta", "Projects"] { #expect(window.shows(title), "\(title) is a row: \(window.texts)") }
        // A page with child pages is one row, collapsed; a hidden file is not a row at all.
        #expect(!window.texts.contains("Foil"), "the child page waits behind its parent: \(window.texts)")
        #expect(!window.texts.contains { $0.contains("hidden") })
        #expect(window.shows("Select a page"), "no page is open yet")
        #expect(window.shows("Pages"), "the sidebar's chrome is drawn")
        #expect((try? window.element(label: "Quick open")) != nil, "the quick action is a button")
    }

    @Test func selectingAPageShowsItsBody() throws {
        let temp = try TempVault()
        try temp.file("Alpha.md", "Hello world")
        try temp.file("Beta.md", "Second page")
        let m = try model(temp)
        let window = try shellWindow(m)

        try window.click(text: "Alpha")
        #expect(m.selection == "Alpha.md")
        #expect(try window.element(identifier: "editor").value == "Hello world")
        #expect(try window.element(identifier: "page-title").value == "Alpha", "the file name is the title")
        let bar = try window.elements(where: { $0.identifier == "top-bar" && $0.role == .staticText }).compactMap(\.value)
        #expect(bar.first == "Alpha", "the breadcrumb is in the top bar: \(bar)")

        try window.click(text: "Beta")
        #expect(try window.element(identifier: "editor").value == "Second page")
        #expect(m.history.entries == ["Alpha.md", "Beta.md"])
    }

    @Test func typingSavesAfterASecond() throws {
        let temp = try TempVault()
        try temp.file("Alpha.md", "")
        let clock = ManualClock()
        let m = try model(temp, clock: clock)
        let window = try shellWindow(m)
        try window.click(text: "Alpha")
        try window.click(identifier: "editor")

        window.typeText("abc")
        settle(window)
        #expect(m.editorText == "abc", "the keys reached the editor")
        #expect(try temp.text("Alpha.md") == "", "nothing is written while typing")
        clock.advance(by: .milliseconds(900))
        #expect(try temp.text("Alpha.md") == "", "not yet, 0.9 s after the last key")
        clock.advance(by: .milliseconds(200))
        #expect(try temp.text("Alpha.md") == "abc", "a second after the last key the file has the text")
    }

    @Test func switchingPagesSavesTheFirst() throws {
        let temp = try TempVault()
        try temp.file("Alpha.md", "")
        try temp.file("Beta.md", "beta")
        let m = try model(temp)
        let window = try shellWindow(m)
        try window.click(text: "Alpha")
        try window.click(identifier: "editor")
        window.typeText("typed")
        settle(window)
        #expect(try temp.text("Alpha.md") == "", "still unsaved: the clock has not moved")

        try window.click(text: "Beta")
        #expect(try temp.text("Alpha.md") == "typed", "leaving the page saved it")
        #expect(try temp.text("Beta.md") == "beta")
        #expect(try window.element(identifier: "editor").value == "beta")
    }

    @Test func anOutsideEditShowsInTheOpenPage() async throws {
        let temp = try TempVault()
        try temp.file("Alpha.md", "before")
        let m = try model(temp)
        let window = try shellWindow(m)
        try window.click(text: "Alpha")
        #expect(try window.element(identifier: "editor").value == "before")

        try temp.file("Alpha.md", "changed elsewhere")
        m.handleChanges(["Alpha.md"])
        // The watcher's event is not input: a model write outside input is drawn by `runUntilIdle` on every platform.
        try await window.runUntilIdle()
        settle(window)
        #expect(try window.element(identifier: "editor").value == "changed elsewhere")
        #expect(m.notice == nil, "a page with no edits reloads in place, silently")
    }

    @Test func aConflictShowsANotice() async throws {
        let temp = try TempVault()
        try temp.file("Alpha.md", "start")
        let m = try model(temp)
        let window = try shellWindow(m)
        try window.click(text: "Alpha")
        try window.click(identifier: "editor")
        window.typeText("mine")
        settle(window)
        #expect(m.document?.hasUnsavedChanges == true)

        try temp.file("Alpha.md", "theirs")
        m.handleChanges(["Alpha.md"])
        // The watcher's event is not input: a model write outside input is drawn by `runUntilIdle` on every platform.
        try await window.runUntilIdle()
        settle(window)

        guard case .conflict(let copy) = m.notice else {
            Issue.record("expected a conflict notice, got \(String(describing: m.notice))")
            return
        }
        #expect(try temp.text(copy).contains("mine"), "the user's version is kept in the copy")
        #expect(try temp.text("Alpha.md") == "theirs", "the disk version stays, nothing is overwritten")
        #expect(try window.element(identifier: "editor").value == "theirs", "the page shows the disk version")
        #expect(window.shows("changed on disk"), "the user is told: \(window.texts)")
        #expect(window.shows("conflict"), "and told where the copy went")

        try window.click(label: "Dismiss")
        #expect(m.notice == nil)
        #expect(!window.shows("changed on disk"))
    }

    @Test func aReadOnlyPageCannotBeEdited() throws {
        let temp = try TempVault()
        let latin1: [UInt8] = [0x63, 0x61, 0x66, 0xE9, 0x20, 0xFF, 0xFE]   // not UTF-8
        try temp.bytes("Legacy.md", latin1)
        let clock = ManualClock()
        let m = try model(temp, clock: clock)
        let window = try shellWindow(m)
        try window.click(text: "Legacy")

        #expect(m.isReadOnly)
        #expect(m.notice == .readOnly)
        #expect(window.shows("not UTF-8"), "the user is told why: \(window.texts)")
        try window.click(identifier: "editor")
        window.typeText("zzz")
        settle(window)
        clock.advance(by: .seconds(5))
        #expect(m.editorText.isEmpty, "the editor shows and takes nothing")
        #expect(try temp.data("Legacy.md") == Data(latin1), "the file's bytes are never written")
    }

    /// The y of the highest element in the sidebar and in the top bar.
    private func topOf(_ window: TestWindow, _ identifier: String) throws -> Float {
        let found = try window.elements(where: { $0.identifier == identifier })
        return try #require(found.map { $0.frame.origin.y.value }.min(), "nothing in \(identifier)")
    }

    @Test func theSidebarsFirstRowSitsBelowTheTitleBarInsets() throws {
        let temp = try TempVault()
        try temp.file("Alpha.md", "x")
        let hidden = try titleBarWindow(try model(temp))
        let hiddenTop = try topOf(hidden, "sidebar")
        #expect(hiddenTop >= 32, "the vault switcher starts below the band: \(hiddenTop)")
        #expect(try hidden.element(label: "Back").frame.size.height.value > 0)
        // The control: under the standard title bar the insets are zero and the sidebar starts at the top.
        let standard = try titleBarWindow(try model(temp), hidden: false)
        let standardTop = try topOf(standard, "sidebar")
        #expect(standardTop == 0, "no band, no gap: \(standardTop)")
    }
}
