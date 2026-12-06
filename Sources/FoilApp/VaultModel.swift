import Foundation
import FoilVault
import Observation

/// One open vault: its tree, the page being edited, the notice about it and the history of pages visited.
///
/// Everything here runs on the main actor. The tree comes from the scanner and never waits on the index; the index is
/// rebuilt in the background and kept current from the watcher's events.
@MainActor @Observable
public final class VaultModel {
    public let vault: Vault
    /// The sidebar tree, as `VaultScanner` lists it.
    public private(set) var tree: [VaultItem] = []
    /// The vault-relative path of the selected page or folder.
    public private(set) var selection: String?
    /// The open page; `nil` for none or for a selected plain folder.
    @ObservationIgnored public private(set) var document: PageDocument?
    /// The open page's body as the editor shows it: a mirror of `document.body` the views can observe.
    public private(set) var editorText = ""
    /// The open page is not UTF-8 and cannot be edited.
    public private(set) var isReadOnly = false
    /// When the open page's file was last written, for "Edited 2m ago".
    public private(set) var editedAt: Date?
    public var notice: VaultNotice?
    public private(set) var history = PageHistory()
    /// Bumped when the tree is replaced, so a view can tell a rescan from nothing.
    public private(set) var treeVersion = 0

    @ObservationIgnored public let clock: any FoilClock
    @ObservationIgnored public let index: VaultIndex?
    /// Quick open and the search pane.
    @ObservationIgnored public let finder: VaultFinder
    @ObservationIgnored private var watcher: (any VaultWatcher)?
    @ObservationIgnored private var scanGeneration = 0
    @ObservationIgnored private var rebuildTask: Task<Void, Never>?
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    /// Called when this vault's window should go away (the vault was closed from the model).
    @ObservationIgnored public var onClose: (() -> Void)?

    /// How the first tree is made.
    public enum InitialScan {
        /// On the caller's thread, so the tree is there when the model is.
        case immediate
        /// Off the main thread, so the first frame does not wait on it; `waitForTree()` says when it is in.
        case background
    }

    /// - Parameters:
    ///   - index: the disposable SQLite index of this vault, or `nil` for none (tests that do not search).
    ///   - clock: the autosave clock; a test passes a manual one.
    ///   - scan: the app opens a vault with `.background`: scanning 10,000 pages takes well over a first frame's budget.
    public init(vault: Vault, clock: any FoilClock = SystemClock(), index: VaultIndex? = nil, scan: InitialScan = .immediate) {
        self.vault = vault
        self.clock = clock
        self.index = index
        finder = VaultFinder(index: index)
        finder.onOpen = { [weak self] path in self?.select(path) }
        switch scan {
        case .immediate: reloadTree()
        case .background: reloadTreeInBackground()
        }
    }

    /// The vault's folder name, for the window title and the switcher.
    public var name: String { vault.root.lastPathComponent }

    // MARK: Starting and stopping

    /// Starts watching the folder and, when there is an index, rebuilds it in the background.
    public func start() {
        if watcher == nil {
            let watcher = makeVaultWatcher(for: vault)
            watcher.start { [weak self] paths in
                Task { @MainActor in self?.handleChanges(paths) }
            }
            self.watcher = watcher
        }
        if let index {
            rebuildTask = Task { try? await index.rebuild() }
        }
    }

    /// Saves the open page and stops watching: the window closed, or the app is quitting.
    public func close() {
        saveCurrent()
        watcher?.stop()
        watcher = nil
        rebuildTask?.cancel()
        rebuildTask = nil
        document = nil
    }

    // MARK: The tree

    /// Scans the vault now, on this thread.
    public func reloadTree() {
        scanGeneration += 1
        if let scanned = try? VaultScanner.scan(vault), scanned != tree {
            tree = scanned
            treeVersion += 1
        }
    }

    /// Scans the vault off the main thread and applies the result unless a newer scan began meanwhile.
    public func reloadTreeInBackground() {
        scanGeneration += 1
        let generation = scanGeneration
        let vault = vault
        scanTask = Task {
            let scanned = await Task.detached { try? VaultScanner.scan(vault) }.value
            guard generation == scanGeneration, let scanned, scanned != tree else { return }
            tree = scanned
            treeVersion += 1
        }
    }

    /// Returns once the scan in flight (if any) has been applied.
    public func waitForTree() async {
        while true {
            let generation = scanGeneration
            await scanTask?.value
            if generation == scanGeneration { return }   // a newer scan began meanwhile: wait for it too
        }
    }

    // MARK: Opening pages

    /// Opens the page or folder at `path`. A page saves the one before it first. `recording: false` is for back and forward.
    public func select(_ path: String?, recording: Bool = true) {
        guard path != selection || (path != nil && document == nil && Self.isPage(path ?? "")) else { return }
        // A conflict or a failure that this very save raises is kept: the user must still be told.
        let before = notice
        saveCurrent()
        let raised = notice != before ? notice : nil
        document = nil
        editorText = ""
        isReadOnly = false
        editedAt = nil
        notice = raised
        selection = path
        guard let path, Self.isPage(path) else { return }
        open(path)
        if recording { history.visit(path) }
    }

    public func goBack() {
        if let path = history.back() { select(path, recording: false) }
    }

    public func goForward() {
        if let path = history.forward() { select(path, recording: false) }
    }

    private static func isPage(_ path: String) -> Bool { path.lowercased().hasSuffix(".md") }

    private func open(_ path: String) {
        do {
            let document = try PageDocument(vault: vault, path: path, clock: clock)
            document.onEvent = { [weak self] event in self?.handle(event) }
            document.onSaveFailure = { [weak self] error in self?.notice = .saveFailed(Self.describe(error)) }
            self.document = document
            editorText = document.body
            isReadOnly = document.isReadOnly
            editedAt = modified(path)
            if document.isReadOnly { notice = .readOnly }
        } catch {
            notice = .saveFailed(Self.describe(error))
        }
    }

    // MARK: Editing

    /// The editor changed the text: the document autosaves one second after the last call.
    public func edit(_ text: String) {
        guard let document, !document.isReadOnly else { return }
        document.edit(body: text)
        editorText = document.body
    }

    /// Writes the open page's edits now (page switch, window close, quit).
    public func saveCurrent() {
        guard let document else { return }
        do {
            try document.save()
        } catch {
            notice = .saveFailed(Self.describe(error))
        }
    }

    // MARK: Events

    private func handle(_ event: PageEvent) {
        guard let document else { return }
        switch event {
        case .saved:
            editedAt = clock.now()
        case .reloaded:
            editorText = document.body
            editedAt = modified(document.path)
        case .conflict(let copy):
            editorText = document.body
            editedAt = modified(document.path)
            notice = .conflict(copy: copy)
            reloadTreeInBackground()
        case .recreated:
            editedAt = clock.now()
            notice = .recreated
            reloadTreeInBackground()
        case .deleted:
            let path = document.path
            history.forget(path)
            self.document = nil
            editorText = ""
            selection = nil
            reloadTreeInBackground()
        }
    }

    /// The watcher reported changes at these vault-relative paths.
    public func handleChanges(_ paths: Set<String>) {
        if let document {
            do {
                try document.fileChanged()
            } catch {
                notice = .saveFailed(Self.describe(error))
            }
        }
        reloadTreeInBackground()
        if let index {
            Task { try? await index.update(paths) }
        }
    }

    private func modified(_ path: String) -> Date? {
        (try? PageFile.fingerprint(vault.url(of: path)))??.modified
    }

    private static func describe(_ error: any Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? String(describing: error)
    }
}
