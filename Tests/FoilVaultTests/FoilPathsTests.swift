import Foundation
import Testing
@testable import FoilVault

@Suite struct FoilPathsTests {
    @Test func theDataDirectoryFollowsEachPlatform() {
        #expect(FoilPaths.dataDirectoryPath(platform: .macOS, environment: [:], home: "/Users/a")
            == "/Users/a/Library/Application Support/Foil")
        #expect(FoilPaths.dataDirectoryPath(platform: .linux, environment: ["XDG_DATA_HOME": "/x/data"], home: "/home/a")
            == "/x/data/foil")
        #expect(FoilPaths.dataDirectoryPath(platform: .linux, environment: ["XDG_DATA_HOME": ""], home: "/home/a")
            == "/home/a/.local/share/foil")
        #expect(FoilPaths.dataDirectoryPath(platform: .linux, environment: [:], home: "/home/a")
            == "/home/a/.local/share/foil")
        #expect(FoilPaths.dataDirectoryPath(platform: .windows, environment: ["LOCALAPPDATA": "C:\\U\\a\\AppData\\Local"],
                                            home: "C:\\U\\a") == "C:\\U\\a\\AppData\\Local\\Foil")
        #expect(FoilPaths.dataDirectoryPath(platform: .windows, environment: ["APPDATA": "C:\\Roaming"], home: "C:\\U\\a")
            == "C:\\U\\a\\AppData\\Local\\Foil")
    }

    @Test func theHashIsFNV1a64() {
        #expect(FoilPaths.fnv1a64Hex("") == "cbf29ce484222325")
        #expect(FoilPaths.fnv1a64Hex("a") == "af63dc4c8601ec8c")
    }

    @Test func aVaultsDataFolderIsKeyedByItsPath() throws {
        let env = ["XDG_DATA_HOME": "/d", "LOCALAPPDATA": "C:\\d"]
        let one = try makeVault("one/My Vault")
        let two = try makeVault("two/My Vault")
        let a = FoilPaths.vaultDataDirectory(for: one, environment: env)
        let b = FoilPaths.vaultDataDirectory(for: two, environment: env)
        let again = FoilPaths.vaultDataDirectory(for: one, environment: env)
        #expect(a == again)
        #expect(a != b)
        #expect(a.deletingLastPathComponent().lastPathComponent == "Vaults")
        let name = a.lastPathComponent
        #expect(name.hasPrefix("My Vault-"))
        #expect(name.dropFirst("My Vault-".count).count == 16)
    }

    @Test func theLastComponentIsSanitised() {
        #expect(FoilPaths.sanitised("a:b*c") == "a_b_c")
        #expect(FoilPaths.sanitised("") == "vault")
        #expect(FoilPaths.sanitised("ok-name_1.x") == "ok-name_1.x")
    }

    private func makeVault(_ relative: String) throws -> Vault {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("foil-paths-\(UUID().uuidString)")
            .appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return try Vault(root: root)
    }
}
