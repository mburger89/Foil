import Foundation
import FoilVault
import Observation

/// A vault the user opened before, for the welcome window.
public struct RecentVault: Codable, Hashable, Identifiable {
    public let path: String
    public var id: String { path }
    public var name: String { URL(fileURLWithPath: path).lastPathComponent }
}

/// What survives a quit: the recent vaults, newest first, and the ones that were open.
struct SessionState: Codable, Equatable {
    var recents: [String] = []
    var open: [String] = []
}

/// The application: the open vaults and the recent ones.
///
/// The windows themselves are made by the three closures `FoilApp.run()` installs, so this type is tested without one.
@MainActor @Observable
public final class AppModel {
    /// The most recent vaults kept.
    public static let recentLimit = 10
    static let stateFileName = "state.json"

    public private(set) var recents: [RecentVault] = []
    public private(set) var vaults: [VaultModel] = []

    @ObservationIgnored let dataDirectory: URL
    @ObservationIgnored let clock: any FoilClock
    @ObservationIgnored let makeIndex: (Vault) -> VaultIndex?
    /// Shows a window for a vault that was just opened.
    @ObservationIgnored public var openVaultWindow: ((VaultModel) -> Void)?
    @ObservationIgnored public var openWelcomeWindow: (() -> Void)?
    @ObservationIgnored public var closeWelcomeWindow: (() -> Void)?
    /// Asks the user for a folder and opens it (Open Vault…); needs a window, so `FoilApp.install` provides it.
    @ObservationIgnored public var chooseVault: (() -> Void)?
    /// Set while the app is quitting: the windows that close then are not "closed by the user", so the list of vaults
    /// open at quit is kept as it was.
    @ObservationIgnored private var isTerminating = false

    /// - Parameter makeIndex: makes a vault's index; the default opens the one in the app's data folder, `nil` on failure.
    public init(
        dataDirectory: URL = FoilPaths.dataDirectory(), clock: any FoilClock = SystemClock(),
        makeIndex: @escaping (Vault) -> VaultIndex? = { try? VaultIndex(vault: $0) }
    ) {
        self.dataDirectory = dataDirectory
        self.clock = clock
        self.makeIndex = makeIndex
        recents = readState().recents.map(RecentVault.init(path:))
    }

    // MARK: Vaults

    /// Opens the folder at `url` as a vault in a window of its own, or returns the one already open. The welcome window
    /// goes away once a vault is open.
    @discardableResult
    public func openVault(at url: URL) throws -> VaultModel {
        let root = url.standardizedFileURL
        if let open = vaults.first(where: { $0.vault.root.standardizedFileURL.path == root.path }) { return open }
        let vault = try Vault(root: root)
        let model = VaultModel(
            vault: vault, clock: clock, index: makeIndex(vault), scan: .background, dataDirectory: vaultStateDirectory(for: vault))
        model.start()
        vaults.append(model)
        remember(root.path)
        persist()
        openVaultWindow?(model)
        closeWelcomeWindow?()
        return model
    }

    /// The vault's window closed: saves its page, stops its watcher and forgets it as open.
    public func vaultClosed(_ model: VaultModel) {
        model.close()
        vaults.removeAll { $0 === model }
        guard !isTerminating else { return }
        persist()
        // MetalUI ends the app when its last window closes, but asks after this runs: a window opened now keeps it alive.
        if vaults.isEmpty { openWelcomeWindow?() }
    }

    /// The app is about to quit: every open page is saved and the vaults now open are the ones to reopen next time.
    public func willTerminate() {
        persist()
        isTerminating = true
        for model in vaults { model.saveCurrent() }
    }

    /// Reopens the vaults that were open at the last quit. `false` when there were none left to open.
    @discardableResult
    public func restoreSession() -> Bool {
        var opened = false
        for path in readState().open where (try? openVault(at: URL(fileURLWithPath: path))) != nil {
            opened = true
        }
        return opened
    }

    /// Forgets a recent vault (the folder is not touched).
    public func forget(_ recent: RecentVault) {
        recents.removeAll { $0 == recent }
        persist()
    }

    private func remember(_ path: String) {
        recents.removeAll { $0.path == path }
        recents.insert(RecentVault(path: path), at: 0)
        if recents.count > Self.recentLimit { recents.removeLast(recents.count - Self.recentLimit) }
    }

    /// Where one vault's favourites, recents and last open page live: its folder name under `Vaults/` in the data folder,
    /// the one `FoilPaths.vaultDataDirectory` names, so the index and the state sit together.
    func vaultStateDirectory(for vault: Vault) -> URL {
        dataDirectory.appendingPathComponent("Vaults", isDirectory: true)
            .appendingPathComponent(FoilPaths.vaultDataDirectory(for: vault).lastPathComponent, isDirectory: true)
    }

    // MARK: The state file

    private var stateURL: URL { dataDirectory.appendingPathComponent(Self.stateFileName) }

    func readState() -> SessionState {
        guard let data = try? Data(contentsOf: stateURL) else { return SessionState() }
        return (try? JSONDecoder().decode(SessionState.self, from: data)) ?? SessionState()
    }

    private func persist() {
        let state = SessionState(recents: recents.map(\.path), open: vaults.map { $0.vault.root.standardizedFileURL.path })
        do {
            try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(state).write(to: stateURL, options: .atomic)
        } catch {
            // Losing the list of recent vaults costs a click; it is never worth stopping for.
        }
    }
}
