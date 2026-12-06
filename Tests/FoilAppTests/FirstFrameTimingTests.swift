import Foundation
import Testing
import FoilVault
import MetalUI
import MetalUITesting
@testable import FoilApp
#if os(Linux) || os(Windows)
import MetalUIPortableText
#endif

/// Timing tests run only on the Mac, in a release build, with `FOIL_RUN_TIMING=1`:
/// `FOIL_RUN_TIMING=1 swift test -c release -Xswiftc -enable-testing --filter FirstFrameTimingTests`.
/// CI pins counts, never times.
#if DEBUG
private let isReleaseBuild = false
#else
private let isReleaseBuild = true
#endif

@MainActor struct FirstFrameTimingTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FOIL_RUN_TIMING"] == "1" && isReleaseBuild))
    func theFirstFrameIsFastWithAWarmIndex() async throws {
        let temp = try TempVault()
        for number in 1...10_000 { try temp.file(String(format: "Page %05d.md", number), "body \(number) with some words in it") }
        let vault = try temp.vault()
        let indexURL = temp.root.deletingLastPathComponent().appendingPathComponent("foil-timing-\(UUID().uuidString).sqlite")
        defer { for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: indexURL.path + suffix) } }

        // Warm: the index was built by an earlier run and is only opened now.
        do {
            let index = try VaultIndex(vault: vault, url: indexURL)
            try await index.rebuild()
            #expect(await index.pageCount() == 10_000)
        }

        let state = try TempVault()
        let app = try AppModel(dataDirectory: state.root, makeIndex: { try? VaultIndex(vault: $0, url: indexURL) })
        var window: TestWindow?
        var opened: Date?
        app.openVaultWindow = { vaultModel in
            window = try? shellWindow(vaultModel, app: app, size: Size(width: Pixels(1200), height: Pixels(780)), settling: false)
            opened = Date()
        }

        let start = Date()
        let model = try app.openVault(at: temp.root)
        let firstFrame = try #require(opened).timeIntervalSince(start)
        let shown = try #require(window)
        #expect(model.tree.isEmpty, "the first frame does not wait for the scan")
        await model.waitForTree()
        let scanned = Date().timeIntervalSince(start)
        shown.tick()
        shown.tick()
        let rowsBuilt = Date().timeIntervalSince(start)
        print("FIRSTFRAME 10,000 pages, warm index: first frame \(Int(firstFrame * 1000)) ms, "
              + "tree scanned \(Int(scanned * 1000)) ms, rows built \(Int(rowsBuilt * 1000)) ms")

        #expect(model.tree.count >= 10_000, "the whole tree was scanned")
        #expect(shown.texts.filter { $0.hasPrefix("Page ") }.count > 5, "the rows are on screen")
        #expect(firstFrame < 0.3, "opening a vault to its first frame took \(firstFrame) s, over the 300 ms budget")
        model.close()
    }
}
