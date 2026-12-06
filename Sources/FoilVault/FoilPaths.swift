import Foundation

/// Where Foil keeps its own files: the disposable index and per-vault state, never inside a vault.
public enum FoilPaths {
    enum Platform: Sendable { case macOS, linux, windows }

    static var currentPlatform: Platform {
        #if os(macOS)
        .macOS
        #elseif os(Windows)
        .windows
        #else
        .linux
        #endif
    }

    /// `~/Library/Application Support/Foil` on macOS; `$XDG_DATA_HOME/foil` or `~/.local/share/foil` on Linux;
    /// `%LOCALAPPDATA%\Foil` on Windows (local, not roaming: an index is not worth syncing).
    public static func dataDirectory(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return URL(fileURLWithPath: dataDirectoryPath(platform: currentPlatform, environment: environment, home: home))
    }

    /// The data folder for one vault: `Vaults/<last component>-<hash of its path>` under `dataDirectory`.
    public static func vaultDataDirectory(
        for vault: Vault, environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        let path = vault.root.standardizedFileURL.path
        let name = sanitised(vault.root.standardizedFileURL.lastPathComponent)
        return dataDirectory(environment: environment)
            .appendingPathComponent("Vaults", isDirectory: true)
            .appendingPathComponent("\(name)-\(fnv1a64Hex(path))", isDirectory: true)
    }

    /// The pure part of `dataDirectory`, so every platform's answer is testable on any host.
    static func dataDirectoryPath(platform: Platform, environment: [String: String], home: String) -> String {
        switch platform {
        case .macOS:
            return "\(home)/Library/Application Support/Foil"
        case .linux:
            if let xdg = environment["XDG_DATA_HOME"], !xdg.isEmpty { return "\(xdg)/foil" }
            return "\(home)/.local/share/foil"
        case .windows:
            if let local = environment["LOCALAPPDATA"], !local.isEmpty { return "\(local)\\Foil" }
            return "\(home)\\AppData\\Local\\Foil"
        }
    }

    /// `name` with anything outside letters, digits, space and `._-` replaced by `_`, at most 40 characters.
    static func sanitised(_ name: String) -> String {
        let kept = name.unicodeScalars.map { scalar -> Character in
            let plain = scalar.properties.isAlphabetic || ("0"..."9").contains(Character(scalar))
                || scalar == " " || scalar == "." || scalar == "_" || scalar == "-"
            return plain ? Character(scalar) : "_"
        }
        let text = String(kept.prefix(40))
        return text.isEmpty ? "vault" : text
    }

    /// FNV-1a, 64 bits, over the UTF-8 bytes, as 16 lower-case hex digits.
    static func fnv1a64Hex(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }
}
