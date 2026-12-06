import Foundation
import Testing
import FoilVault
import MetalUI
import MetalUITesting
@testable import FoilApp

/// Task 12 of the phase 2 plan: the menu bar acts on the key window's vault through `@FocusedValue`. Each test is an app
/// over a headless platform, two vault windows (or the welcome window) and the real menu bar `installFoilCommands` makes.
@MainActor struct CommandsTests {
    /// Two vault windows, `a` and `b`, and the app's commands; `a` is key.
    @MainActor private struct Rig {
        let testApp: TestApp, appModel: AppModel
        let a: TestWindow, b: TestWindow
        let modelA: VaultModel, modelB: VaultModel
        let vaultA: TempVault, vaultB: TempVault
        let state: TempVault

        init() throws {
            vaultA = try TempVault()
            vaultB = try TempVault()
            state = try TempVault()
            try vaultA.file("One.md", "one")
            try vaultB.file("Two.md", "two")
            let appModel = AppModel(dataDirectory: state.root, clock: ManualClock(), makeIndex: { _ in nil })
            let testApp = try makeTestApp()
            self.testApp = testApp
            modelA = try appModel.openVault(at: vaultA.root)
            modelB = try appModel.openVault(at: vaultB.root)
            func open(_ model: VaultModel) throws -> TestWindow {
                let window = try testApp.openWindow(title: model.name) { vaultWindowContent(model: model, app: appModel) }
                model.onClose = { [weak window] in window?.close() }
                return window
            }
            a = try open(modelA)
            b = try open(modelB)
            testApp.app.installFoilCommands(model: appModel)
            self.appModel = appModel
            makeKey(a)
            for window in [a, b] { settle(window) }
        }

        func makeKey(_ window: TestWindow) {
            for other in [a, b] { other.setControlActiveState(other === window ? .key : .inactive) }
        }

        func item(_ menu: String, _ title: String) -> PlatformMenuItem? {
            testApp.menuBar.first { $0.title == menu }?.items.first { $0.title == title }
        }
    }

    @Test func commandsActOnTheKeyWindowsVault() throws {
        let rig = try Rig()
        rig.makeKey(rig.b)
        try rig.testApp.performMenuBarItem("File", "New Page")
        #expect(rig.vaultB.exists("Untitled.md"), "the key window's vault got the page")
        #expect(!rig.vaultA.exists("Untitled.md"), "the other vault did not")
        #expect(rig.modelB.selection == "Untitled.md")
        #expect(rig.modelA.selection == nil)

        rig.makeKey(rig.a)
        try rig.testApp.performMenuBarItem("File", "New Page")
        #expect(rig.vaultA.exists("Untitled.md"), "switching the key window switches the target")
        #expect(rig.modelA.selection == "Untitled.md")
    }

    @Test func commandsAreDisabledWithNoVault() throws {
        let testApp = try makeTestApp()
        let state = try TempVault()
        let appModel = AppModel(dataDirectory: state.root, clock: ManualClock(), makeIndex: { _ in nil })
        var chosen = 0
        appModel.chooseVault = { chosen += 1 }
        let welcome = try testApp.openWindow(title: "Foil") { welcomeWindowContent(model: appModel) }
        testApp.app.installFoilCommands(model: appModel)
        settle(welcome)

        func enabled(_ menu: String, _ title: String) -> Bool? {
            testApp.menuBar.first { $0.title == menu }?.items.first { $0.title == title }?.isEnabled
        }
        let vaultItems = [("File", "New Page"), ("File", "Quick Open"), ("File", "Close Window"),
                          ("Edit", "Search Vault"), ("Go", "Back"), ("Go", "Forward")]
        for (menu, title) in vaultItems {
            #expect(enabled(menu, title) == false, "\(menu) > \(title) is disabled in the welcome window")
            #expect(throws: TestHarnessError.self) { try testApp.performMenuBarItem(menu, title) }
        }
        #expect(enabled("File", "Open Vault\u{2026}") == true, "Open Vault works with no vault")
        try testApp.performMenuBarItem("File", "Open Vault\u{2026}")
        #expect(chosen == 1)

        welcome.setControlActiveState(.inactive)
        #expect(enabled("File", "New Page") == false, "no key window")
    }

    @Test func backAndForwardFollowTheHistory() throws {
        let rig = try Rig()
        func enabled(_ title: String) -> Bool? { rig.item("Go", title)?.isEnabled }
        #expect(enabled("Back") == false && enabled("Forward") == false, "nothing visited")
        rig.modelA.select("One.md")
        #expect(enabled("Back") == false, "one page: nowhere to go back to")
        try rig.vaultA.file("Three.md", "three")
        rig.modelA.reloadTree()
        rig.modelA.select("Three.md")
        #expect(enabled("Back") == true && enabled("Forward") == false)
        try rig.testApp.performMenuBarItem("Go", "Back")
        #expect(rig.modelA.selection == "One.md")
        #expect(enabled("Back") == false && enabled("Forward") == true)
    }

    // MARK: Shortcuts

    private let primary = EventModifiers.primary

    @Test func commandNMakesAPageInTheKeyWindow() throws {
        let rig = try Rig()
        rig.makeKey(rig.b)
        rig.b.typeKey("n", modifierFlags: primary)
        #expect(rig.vaultB.exists("Untitled.md") && !rig.vaultA.exists("Untitled.md"))
    }

    @Test func commandPShowsQuickOpen() throws {
        let rig = try Rig()
        rig.a.typeKey("p", modifierFlags: primary)
        #expect(rig.modelA.finder.isQuickOpenShown)
        #expect(!rig.modelB.finder.isQuickOpenShown)
    }

    @Test func commandShiftFShowsTheSearchPane() throws {
        let rig = try Rig()
        rig.a.typeKey("f", modifierFlags: [primary, .shift])
        #expect(rig.modelA.finder.isSearchShown)
        #expect(!rig.modelB.finder.isSearchShown)
    }

    @Test func commandShiftOAsksForAVault() throws {
        let rig = try Rig()
        var chosen = 0
        rig.appModel.chooseVault = { chosen += 1 }
        rig.a.typeKey("o", modifierFlags: [primary, .shift])
        #expect(chosen == 1)
    }

    @Test func bracketsMoveTheHistory() throws {
        let rig = try Rig()
        try rig.vaultA.file("Three.md", "three")
        rig.modelA.reloadTree()
        rig.modelA.select("One.md")
        rig.modelA.select("Three.md")
        rig.a.typeKey("[", modifierFlags: primary)
        #expect(rig.modelA.selection == "One.md")
        rig.a.typeKey("]", modifierFlags: primary)
        #expect(rig.modelA.selection == "Three.md")
    }

    @Test func commandWSavesAndClosesTheWindow() throws {
        let rig = try Rig()
        rig.modelA.select("One.md")
        rig.modelA.edit("edited")
        #expect(try rig.vaultA.text("One.md") == "one", "not written yet")
        rig.a.typeKey("w", modifierFlags: primary)
        #expect(try rig.vaultA.text("One.md") == "edited", "closing saved the page")
        #expect(!rig.appModel.vaults.contains { $0 === rig.modelA }, "the vault is closed")
        #expect(rig.appModel.vaults.contains { $0 === rig.modelB })
    }

    @Test func theMenuHoldsOneCloseAndItIsFoils() throws {
        let rig = try Rig()
        let file = try #require(rig.testApp.menuBar.first { $0.title == "File" })
        let closes = file.items.filter { $0.title.hasPrefix("Close") }
        #expect(closes.map(\.title) == ["Close Window"], "MetalUI's standard Close is replaced, not doubled")
        #expect(closes.first?.standardAction == nil)
    }
}
