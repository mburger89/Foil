import MetalUI
#if canImport(MetalUISDL)
import MetalUIPortableText
import MetalUISDL
import MetalUISystemFonts
#endif

/// The application's entry point; the `Foil` executable only calls `FoilApp.run()`.
public enum FoilApp {
    /// The window a vault opens at, and the smallest it may be resized to.
    static let vaultWindowSize = Size(width: Pixels(1200), height: Pixels(780))
    static let vaultMinimumSize = Size(width: Pixels(720), height: Pixels(440))
    static let welcomeSize = Size(width: Pixels(760), height: Pixels(480))

    /// AppKit and Metal on macOS; SDL3 with MetalUI's portable text, over the platform's installed fonts, on Linux and Windows.
    @MainActor
    static func makeApp() throws -> App {
        #if canImport(MetalUISDL)
        let resolver = try SystemFonts.resolver()
        return App(platform: try SDLPlatform(options: .headlessIfRequested()), textSystem: { PortableTextSystem(resolver: resolver) })
        #else
        return try App()
        #endif
    }

    /// Opens the vaults that were open at the last quit, or the welcome window, and runs until the last window closes.
    /// Call it from synchronous top-level code (`main.swift`): MetalUI's event loop cannot drain the main queue from an `async` main.
    @MainActor
    public static func run() throws {
        let app = try makeApp()
        let model = AppModel()
        install(model, on: app)
        if !model.restoreSession() { model.openWelcomeWindow?() }
        app.run()
    }

    /// Wires the model's window closures to `app` and makes quitting save every open page.
    @MainActor
    static func install(_ model: AppModel, on app: App) {
        var welcome: Window?
        model.openVaultWindow = { vault in
            _ = try? app.openWindow(title: vault.name, size: vaultWindowSize, minSize: vaultMinimumSize, windowStyle: .hiddenTitleBar) {
                vaultWindowContent(model: vault, app: model)
            }
        }
        model.openWelcomeWindow = {
            guard welcome == nil else { return }
            welcome = try? app.openWindow(title: "Foil", size: welcomeSize, windowStyle: .hiddenTitleBar) {
                welcomeWindowContent(model: model)
            }
        }
        model.closeWelcomeWindow = {
            welcome?.close()
            welcome = nil
        }
        app.onTerminateRequest = {
            model.willTerminate()
            return .now
        }
    }
}
