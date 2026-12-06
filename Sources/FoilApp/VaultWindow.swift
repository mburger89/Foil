import FoilVault
import MetalUI

/// One vault's window: the sidebar left, the page right, split by a divider the user can drag.
struct VaultWindowRoot: Component {
    let model: VaultModel
    let app: AppModel?

    var content: some ElementGroup {
        HSplitView {
            SidebarView(model: model, app: app)
                .frame(minWidth: Pixels(200), idealWidth: Pixels(252), maxWidth: Pixels(420))
            EditorPane(model: model)
                .frame(minWidth: Pixels(420), maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.editor)
        .focusedSceneValue(\.vault, model)
        .overlay {
            if model.finder.isQuickOpenShown { QuickOpenOverlay(model: model) }
        }
        .onDisappear { app?.vaultClosed(model) ?? model.close() }
    }
}

/// The window's one root element (a window has exactly one; `Component` is not an `Element`).
@MainActor
func vaultWindowContent(model: VaultModel, app: AppModel?) -> some Element {
    VStack(spacing: Pixels(0)) { VaultWindowRoot(model: model, app: app) }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
}
