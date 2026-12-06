import Foundation
import Testing
import FoilVault
import MetalUI
import MetalUITesting
@testable import FoilApp

/// The app's own state: the vaults open, the recent ones, and what survives a quit.
@MainActor struct AppModelTests {
    private func app(_ state: TempVault, windows: Windows = Windows()) -> AppModel {
        let model = AppModel(dataDirectory: state.root, clock: ManualClock(), makeIndex: { _ in nil })
        model.openVaultWindow = { windows.opened.append($0.name) }
        model.openWelcomeWindow = { windows.welcomes += 1 }
        model.closeWelcomeWindow = { windows.welcomesClosed += 1 }
        return model
    }

    final class Windows {
        var opened: [String] = []
        var welcomes = 0
        var welcomesClosed = 0
    }

    @Test func openingAVaultOpensItsWindowOnceAndClosesTheWelcome() throws {
        let state = try TempVault()
        let vault = try TempVault()
        let windows = Windows()
        let model = app(state, windows: windows)

        let first = try model.openVault(at: vault.root)
        let again = try model.openVault(at: vault.root)
        #expect(first === again, "the same folder is the same vault")
        #expect(windows.opened.count == 1 && model.vaults.count == 1)
        #expect(windows.welcomesClosed == 1)
        #expect(model.recents.map(\.path) == [vault.root.standardizedFileURL.path])
        first.close()
    }

    @Test func aFolderThatIsNotThereIsRefused() throws {
        let state = try TempVault()
        let model = app(state)
        #expect(throws: VaultError.self) { try model.openVault(at: state.root.appendingPathComponent("missing")) }
        #expect(model.vaults.isEmpty && model.recents.isEmpty)
    }

    @Test func theVaultsOpenAtQuitAreReopenedAtTheNextLaunch() throws {
        let state = try TempVault()
        let one = try TempVault()
        let two = try TempVault()
        let first = app(state)
        let a = try first.openVault(at: one.root)
        let b = try first.openVault(at: two.root)

        // Quitting closes every window, one after another; the list kept is the one at the quit.
        first.willTerminate()
        first.vaultClosed(a)
        first.vaultClosed(b)

        let windows = Windows()
        let second = app(state, windows: windows)
        #expect(second.recents.map(\.path) == [two.root.standardizedFileURL.path, one.root.standardizedFileURL.path])
        #expect(second.restoreSession())
        #expect(Set(second.vaults.map(\.name)) == Set([one.root.lastPathComponent, two.root.lastPathComponent]))
        #expect(windows.opened.count == 2)
        second.vaults.forEach { $0.close() }
    }

    @Test func aVaultWhoseWindowWasClosedIsNotReopened() throws {
        let state = try TempVault()
        let one = try TempVault()
        let two = try TempVault()
        let first = app(state)
        _ = try first.openVault(at: one.root)
        let b = try first.openVault(at: two.root)
        first.vaultClosed(b)   // the user closed one window while the other stayed

        let second = app(state)
        #expect(second.restoreSession())
        #expect(second.vaults.map(\.name) == [one.root.lastPathComponent])
        #expect(second.recents.count == 2, "it is still a recent vault")
        second.vaults.forEach { $0.close() }
        first.vaults.forEach { $0.close() }
    }

    @Test func nothingToRestoreLeavesTheWelcomeWindow() throws {
        let state = try TempVault()
        let model = app(state)
        #expect(!model.restoreSession())
        #expect(model.vaults.isEmpty)

        // A vault that has gone since is skipped, not an error.
        let gone = try TempVault()
        let first = app(state)
        _ = try first.openVault(at: gone.root)
        first.willTerminate()
        first.vaults.forEach { $0.close() }
        let path = gone.root
        try FileManager.default.removeItem(at: path)
        #expect(!app(state).restoreSession())
    }

    @Test func recentVaultsKeepTheNewestTenAndForgetOnRequest() throws {
        let state = try TempVault()
        let model = app(state)
        var kept: [TempVault] = []
        for _ in 0..<12 {
            let vault = try TempVault()
            kept.append(vault)
            try model.openVault(at: vault.root).close()
        }
        #expect(model.recents.count == AppModel.recentLimit)
        #expect(model.recents.first?.path == kept[11].root.standardizedFileURL.path)
        let oldest = try #require(model.recents.last)
        model.forget(oldest)
        #expect(model.recents.count == AppModel.recentLimit - 1)
        #expect(app(state).recents.count == AppModel.recentLimit - 1, "forgotten for good")
    }

    @Test func closingTheWindowSavesThePage() async throws {
        let state = try TempVault()
        let vault = try TempVault()
        try vault.file("Alpha.md", "")
        let model = app(state)
        let opened = try model.openVault(at: vault.root)
        await opened.waitForTree()
        let window = try shellWindow(opened, app: model)
        try window.click(text: "Alpha")
        try window.click(identifier: "editor")
        window.typeText("unsaved")
        settle(window)
        #expect(try vault.text("Alpha.md") == "", "the autosave has not fired")

        window.close()
        #expect(try vault.text("Alpha.md") == "unsaved", "closing the window saved the page")
        #expect(model.vaults.isEmpty, "and the vault is no longer open")
    }

    @Test func quittingSavesTheOpenPage() async throws {
        let state = try TempVault()
        let vault = try TempVault()
        try vault.file("Alpha.md", "")
        let model = app(state)
        let opened = try model.openVault(at: vault.root)
        await opened.waitForTree()
        let window = try shellWindow(opened, app: model)
        try window.click(text: "Alpha")
        try window.click(identifier: "editor")
        window.typeText("last words")
        settle(window)

        model.willTerminate()
        #expect(try vault.text("Alpha.md") == "last words")
        opened.close()
    }

    @Test func closingTheLastVaultWindowOpensTheWelcomeWindow() throws {
        let state = try TempVault()
        let one = try TempVault()
        let two = try TempVault()
        let windows = Windows()
        let model = app(state, windows: windows)
        let a = try model.openVault(at: one.root)
        let b = try model.openVault(at: two.root)

        model.vaultClosed(a)
        #expect(windows.welcomes == 0, "one vault is still open")
        model.vaultClosed(b)
        #expect(windows.welcomes == 1, "the last window closed: the welcome window keeps the app open")
    }

    @Test func quittingDoesNotOpenTheWelcomeWindow() throws {
        let state = try TempVault()
        let one = try TempVault()
        let windows = Windows()
        let model = app(state, windows: windows)
        let a = try model.openVault(at: one.root)

        model.willTerminate()
        model.vaultClosed(a)
        #expect(windows.welcomes == 0)
    }
}
