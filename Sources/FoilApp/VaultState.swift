import Foundation

/// What Foil remembers about one vault between launches: the favourites, the pages opened most recently and the page that
/// was open. It lives in the vault's data folder (`FoilPaths.vaultDataDirectory`), never in the vault.
struct VaultState: Codable, Equatable {
    /// The most recent pages kept.
    static let recentLimit = 20

    /// Vault-relative page paths, in the order the user added them.
    var favourites: [String] = []
    /// Vault-relative page paths, newest first.
    var recents: [String] = []
    /// The page that was open when the vault closed.
    var lastOpen: String?

    /// `path` as the newest recent page.
    mutating func visit(_ path: String) {
        recents.removeAll { $0 == path }
        recents.insert(path, at: 0)
        if recents.count > Self.recentLimit { recents.removeLast(recents.count - Self.recentLimit) }
    }
}

/// Reads and writes one vault's `VaultState` as `shell-state.json` in `directory`.
struct VaultStateStore {
    static let fileName = "shell-state.json"
    let directory: URL

    private var url: URL { directory.appendingPathComponent(Self.fileName) }

    /// The saved state, or an empty one when there is none or it cannot be read.
    func read() -> VaultState {
        guard let data = try? Data(contentsOf: url) else { return VaultState() }
        return (try? JSONDecoder().decode(VaultState.self, from: data)) ?? VaultState()
    }

    func write(_ state: VaultState) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(state).write(to: url, options: .atomic)
        } catch {
            // Losing the favourites costs a few clicks; it is never worth stopping for.
        }
    }
}
