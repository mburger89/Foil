import Foundation
import MetalUI

/// The key window's vault, published by every vault window with `focusedSceneValue` (and absent from the welcome window).
struct VaultFocusKey: FocusedValueKey { typealias Value = VaultModel }

extension FocusedValues {
    var vault: VaultModel? {
        get { self[VaultFocusKey.self] }
        set { self[VaultFocusKey.self] = newValue }
    }
}

extension App {
    /// The menu bar: File, Edit and Go items that act on the key window's vault through `@FocusedValue`, each disabled
    /// when no vault window is key. Shortcuts use the platform's primary modifier (⌘, Ctrl elsewhere).
    ///
    /// New Page, Open Vault, Quick Open and Close Window go into MetalUI's File groups (`.newItem`, and `.saveItem` in
    /// place of the standard Close, which has no vault to save and so would be a second ⌘W); Search Vault follows the
    /// pasteboard items in Edit; Go is a menu of its own.
    @MainActor
    func installFoilCommands(model: AppModel) {
        commands {
            CommandGroup(replacing: .newItem) {
                @FocusedValue(\.vault) var vault
                Button("New Page") { vault?.newPage(under: nil) }
                    .keyboardShortcut("n")
                    .disabled(vault == nil)
                // Works with no vault open: the welcome window has none.
                Button("Open Vault\u{2026}") { model.chooseVault?() }
                    .keyboardShortcut("o", modifiers: [.primary, .shift])
                Button("Quick Open") { vault?.finder.showQuickOpen() }
                    .keyboardShortcut("p")
                    .disabled(vault == nil)
            }
            CommandGroup(replacing: .saveItem) {
                @FocusedValue(\.vault) var vault
                // The window's close path saves the page (`vaultClosed`).
                Button("Close Window") { vault?.onClose?() }
                    .keyboardShortcut("w")
                    .disabled(vault == nil)
            }
            CommandGroup(after: .pasteboard) {
                @FocusedValue(\.vault) var vault
                Divider()
                Button("Search Vault") { vault?.finder.showSearch() }
                    .keyboardShortcut("f", modifiers: [.primary, .shift])
                    .disabled(vault == nil)
            }
            CommandMenu("Go") {
                @FocusedValue(\.vault) var vault
                Button("Back") { vault?.goBack() }
                    .keyboardShortcut("[")
                    .disabled(!(vault?.history.canGoBack ?? false))
                Button("Forward") { vault?.goForward() }
                    .keyboardShortcut("]")
                    .disabled(!(vault?.history.canGoForward ?? false))
            }
        }
    }
}
