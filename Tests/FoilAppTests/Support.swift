import Foundation
import FoilVault
import MetalUI
import MetalUITesting
@testable import FoilApp
#if os(Linux) || os(Windows)
import MetalUIPortableText
import MetalUISystemFonts
#endif

/// A clock that moves only when told: `advance(by:)` fires the timers that fall due, in order.
@MainActor final class ManualClock: FoilClock {
    private final class Entry: FoilTimer {
        let due: Date
        let work: @MainActor () -> Void
        var cancelled = false
        init(due: Date, work: @escaping @MainActor () -> Void) { self.due = due; self.work = work }
        func cancel() { cancelled = true }
    }

    private var current: Date
    private var entries: [Entry] = []

    init(_ start: Date = Date()) { current = start }

    func now() -> Date { current }

    func after(_ delay: Duration, _ work: @escaping @MainActor () -> Void) -> FoilTimer {
        let entry = Entry(due: current.addingTimeInterval(Self.seconds(delay)), work: work)
        entries.append(entry)
        return entry
    }

    func advance(by delay: Duration) {
        let target = current.addingTimeInterval(Self.seconds(delay))
        while let next = entries.filter({ !$0.cancelled && $0.due <= target }).min(by: { $0.due < $1.due }) {
            entries.removeAll { $0 === next }
            current = max(current, next.due)
            next.work()
        }
        current = target
        entries.removeAll { $0.cancelled }
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }
}

/// A throwaway vault on disk, removed when the value goes away.
final class TempVault {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("foil-app-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    func file(_ path: String, _ text: String = "") throws { try bytes(path, Array(text.utf8)) }

    func bytes(_ path: String, _ bytes: [UInt8]) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(bytes).write(to: url)
    }

    func vault() throws -> Vault { try Vault(root: root) }

    func text(_ path: String) throws -> String {
        String(bytes: try Data(contentsOf: root.appendingPathComponent(path)), encoding: .utf8) ?? "<not UTF-8>"
    }

    func data(_ path: String) throws -> Data { try Data(contentsOf: root.appendingPathComponent(path)) }

    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path) }

    func names(_ path: String = "") throws -> [String] {
        let url = path.isEmpty ? root : root.appendingPathComponent(path)
        return try FileManager.default.contentsOfDirectory(atPath: url.path).sorted()
    }
}

/// A vault model over `temp` with a manual clock and no watcher: a test delivers the watcher's events itself.
/// `dataDirectory` is where the favourites and recents are kept; `nil` keeps none. A delete never reaches the user's real
/// Trash: it removes the page and its folder, which `FoilVaultTests` covers for the real thing.
@MainActor func model(
    _ temp: TempVault, clock: ManualClock = ManualClock(), index: VaultIndex? = nil, dataDirectory: URL? = nil
) throws -> VaultModel {
    VaultModel(vault: try temp.vault(), clock: clock, index: index, dataDirectory: dataDirectory, trash: removeForTest)
}

/// A stand-in for the Trash in tests.
func removeForTest(_ vault: Vault, _ path: String) throws {
    try FileManager.default.removeItem(at: vault.url(of: path))
    if path.lowercased().hasSuffix(".md") {
        let folder = vault.url(of: String(path.dropLast(3)))
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
    }
}

/// The vault window in a headless window, settled so the list has built its rows.
///
/// Text goes through CoreText on macOS. On Linux and Windows it is the portable text system over MetalUI's own
/// `Tests/Fonts` (the CI container has none installed), found next to this checkout as the CI job lays it out,
/// falling back to the installed fonts.
@MainActor func shellWindow(
    _ model: VaultModel, app: AppModel? = nil, size: Size<Pixels> = Size(width: Pixels(1000), height: Pixels(700)),
    recordsLayout: Bool = true, settling: Bool = true
) throws -> TestWindow {
    #if os(Linux) || os(Windows)
    let resolver = try testFontResolver()
    let window = try TestWindow(
        size: size, recordsLayout: recordsLayout, textSystem: { PortableTextSystem(resolver: resolver) },
        content: { vaultWindowContent(model: model, app: app) })
    #else
    let window = try TestWindow(size: size, recordsLayout: recordsLayout) { vaultWindowContent(model: model, app: app) }
    #endif
    // A `List` measures its own origin in its first frame and builds its rows in the next.
    if settling { settle(window) }
    return window
}

/// The vault window opened as the app opens it, with a hidden title bar: the band is `top` high and the window buttons end
/// `left` from the left edge (AppKit's traffic lights: 32 and 69). `hidden: false` is the standard title bar.
@MainActor func titleBarWindow(_ model: VaultModel, hidden: Bool = true) throws -> TestWindow {
    let options = HeadlessPlatformWindow.Options(
        hiddenTitleBarInsets: Edges(top: Pixels(32), right: Pixels(0), bottom: Pixels(0), left: Pixels(69)))
    let testApp = try makeTestApp()
    let window = try testApp.openWindow(
        size: Size(width: Pixels(1000), height: Pixels(700)), windowStyle: hidden ? .hiddenTitleBar : .automatic, options: options
    ) { vaultWindowContent(model: model, app: nil) }
    settle(window)
    return window
}

/// A headless app, over the portable text system with MetalUI's test fonts on Linux and Windows.
@MainActor func makeTestApp() throws -> TestApp {
    #if os(Linux) || os(Windows)
    let resolver = try testFontResolver()
    return try TestApp(textSystem: { PortableTextSystem(resolver: resolver) })
    #else
    return try TestApp()
    #endif
}

@MainActor func settle(_ window: TestWindow, frames: Int = 4) {
    for _ in 0..<frames { window.tick() }
}

#if os(Linux) || os(Windows)
private func testFontResolver() throws -> PortableFontResolver {
    let here = URL(fileURLWithPath: #filePath)
    // Tests/FoilAppTests/Support.swift -> the package root's sibling MetalUI checkout.
    let fonts = here.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("MetalUI/Tests/Fonts").path
    if FileManager.default.fileExists(atPath: fonts), let resolver = try? SystemFonts.resolver(directories: [fonts]) {
        return resolver
    }
    return try SystemFonts.resolver()
}
#endif

extension TestWindow {
    /// The values of every static text in the window.
    @MainActor var texts: [String] {
        ((try? elements(role: .staticText)) ?? []).compactMap(\.value)
    }

    @MainActor func shows(_ text: String) -> Bool { texts.contains { $0.contains(text) } }

    /// A click in the middle of the static text that reads `text`.
    @MainActor func click(text: String) throws {
        let found = try elements(where: { $0.role == .staticText && $0.value == text })
        guard let frame = found.first?.frame else { throw TestHarnessError.noElement(text) }
        click(at: Point(x: frame.origin.x + frame.size.width / 2, y: frame.origin.y + frame.size.height / 2))
        settle(self)
    }

    /// A click in the middle of the first element with this accessibility identifier.
    @MainActor func click(identifier: String) throws {
        let found = try elements(where: { $0.identifier == identifier })
        guard let frame = found.first?.frame else { throw TestHarnessError.noElement(identifier) }
        click(at: Point(x: frame.origin.x + frame.size.width / 2, y: frame.origin.y + frame.size.height / 2))
        settle(self)
    }

    /// A click in the middle of the element with this accessibility label (a button).
    @MainActor func click(label: String) throws {
        let frame = try element(label: label).frame
        click(at: Point(x: frame.origin.x + frame.size.width / 2, y: frame.origin.y + frame.size.height / 2))
        settle(self)
    }
}
