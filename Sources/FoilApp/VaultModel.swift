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
    /// Pages the user starred, in the order added.
    public private(set) var favourites: [String] = []
    /// The last 20 pages opened, newest first.
    public private(set) var recents: [String] = []
    /// What the title field shows: the open page's title, or what the user has typed over it.
    public var titleDraft = ""
    /// The title field's selection as character offsets; a new page has its whole title selected.
    public var titleSelection: Range<Int>?
    /// Why `titleDraft` was refused, shown under the field; `nil` when it was not.
    public private(set) var titleProblem: String?
    /// Set to ask the title field for focus (a new page, Rename); the field clears it once it has the caret.
    public var titleFocusRequested = false
    /// The page or folder the user asked to delete and has not yet confirmed.
    public var pendingDelete: String?

    @ObservationIgnored public let clock: any FoilClock
    @ObservationIgnored public let index: VaultIndex?
    /// Quick open and the search pane.
    @ObservationIgnored public let finder: VaultFinder
    @ObservationIgnored private var watcher: (any VaultWatcher)?
    @ObservationIgnored private var scanGeneration = 0
    @ObservationIgnored private var rebuildTask: Task<Void, Never>?
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private let stateStore: VaultStateStore?
    @ObservationIgnored private let trash: (Vault, String) throws -> Void
    @ObservationIgnored private var lastOpen: String?
    @ObservationIgnored private var restoredState = false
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
    ///   - dataDirectory: where the favourites, recents and last open page are kept (`FoilPaths.vaultDataDirectory`);
    ///     `nil` keeps nothing, for tests that do not relaunch.
    ///   - trash: how a deleted page leaves the vault; the default is `Vault.delete`, the system Trash on macOS. A test
    ///     passes its own, so running the suite never fills the user's Trash.
    public init(
        vault: Vault, clock: any FoilClock = SystemClock(), index: VaultIndex? = nil, scan: InitialScan = .immediate,
        dataDirectory: URL? = nil, trash: @escaping (Vault, String) throws -> Void = { try $0.delete($1) }
    ) {
        self.trash = trash
        self.vault = vault
        self.clock = clock
        self.index = index
        stateStore = dataDirectory.map { VaultStateStore(directory: $0) }
        if let state = stateStore?.read() {
            favourites = state.favourites
            recents = state.recents
            lastOpen = state.lastOpen
        }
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
        commitTitle()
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
        restoreState()
    }

    /// Scans the vault off the main thread and applies the result unless a newer scan began meanwhile.
    public func reloadTreeInBackground() {
        scanGeneration += 1
        let generation = scanGeneration
        let vault = vault
        scanTask = Task {
            let scanned = await Task.detached { try? VaultScanner.scan(vault) }.value
            guard generation == scanGeneration, let scanned else { return }
            if scanned != tree {
                tree = scanned
                treeVersion += 1
            }
            restoreState()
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

    /// The first time a tree is in: forgets favourites and recents whose files are gone (deleted while Foil was closed)
    /// and reopens the page that was open.
    private func restoreState() {
        guard !restoredState else { return }
        restoredState = true
        let exists = { (path: String) in FileManager.default.fileExists(atPath: self.vault.url(of: path).path) }
        let before = (favourites, recents)
        favourites.removeAll { !exists($0) }
        recents.removeAll { !exists($0) }
        if (favourites, recents) != before { persist() }
        if selection == nil, let lastOpen, exists(lastOpen) { select(lastOpen) }
    }

    private func persist() {
        stateStore?.write(VaultState(favourites: favourites, recents: recents, lastOpen: lastOpen))
    }

    // MARK: Opening pages

    /// Opens the page or folder at `path`. A page saves the one before it first. `recording: false` is for back and forward.
    public func select(_ path: String?, recording: Bool = true) {
        guard path != selection || (path != nil && document == nil && Self.isPage(path ?? "")) else { return }
        // A conflict or a failure that this very save raises is kept: the user must still be told.
        let before = notice
        commitTitle()
        saveCurrent()
        let raised = notice != before ? notice : nil
        document = nil
        editorText = ""
        isReadOnly = false
        editedAt = nil
        notice = raised
        selection = path
        titleDraft = path.map { Self.title(of: $0) } ?? ""
        titleSelection = nil
        titleProblem = nil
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

    /// The last path segment without `.md`.
    static func title(of path: String) -> String { crumbs(path).last ?? "" }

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
            var state = VaultState(favourites: favourites, recents: recents, lastOpen: path)
            state.visit(path)
            recents = state.recents
            lastOpen = path
            persist()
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

    // MARK: Page operations

    /// Creates an empty page `Untitled` under `parent` (a page, a folder, or `nil` for the top level), opens it and selects
    /// its title in the title field, so typing names it.
    public func newPage(under parent: String?) {
        commitTitle()
        saveCurrent()
        do {
            let path = try vault.createPage(title: "Untitled", under: parent)
            reloadTreeInBackground()
            select(path)
            titleSelection = 0..<titleDraft.count
            titleFocusRequested = true
        } catch {
            notice = .operationFailed(Self.describe(error))
        }
    }

    /// Renames the page or folder at `path` (a taken title gets a number). A title that cannot be a name is refused with
    /// `titleProblem` when it is the open page's, and a notice otherwise; the name stays.
    public func rename(_ path: String, to title: String) {
        if let problem = PageName.problem(with: title) {
            if path == selection { titleProblem = problem.message } else { notice = .operationFailed(problem.message) }
            return
        }
        saveCurrent()
        do {
            let renamed = try vault.rename(path, to: title)
            applyMove(from: path, to: renamed)
        } catch {
            notice = .operationFailed(Self.describe(error))
        }
    }

    /// Moves the page or folder at `path` under `parent` (a page, a folder, or `nil` for the top level).
    public func move(_ path: String, under parent: String?) {
        saveCurrent()
        do {
            let moved = try vault.move(path, under: parent)
            applyMove(from: path, to: moved)
        } catch VaultError.intoOwnSubtree {
            return   // a drop onto itself or its own child: nothing to do
        } catch {
            notice = .operationFailed(Self.describe(error))
        }
    }

    /// Asks to delete `path`: the window shows the confirmation, and `delete(_:)` does it.
    public func requestDelete(_ path: String) { pendingDelete = path }

    /// Removes the page (with its folder) or folder at `path` to the Trash, and forgets it everywhere.
    public func delete(_ path: String) {
        pendingDelete = nil
        saveCurrent()
        do {
            try trash(vault, path)
        } catch {
            notice = .operationFailed(Self.describe(error))
            return
        }
        let prefixes = Self.affected(path)
        let removed = { (candidate: String) in candidate == path || prefixes.contains { candidate.hasPrefix($0) } }
        favourites.removeAll(where: removed)
        recents.removeAll(where: removed)
        history.remap { removed($0) ? nil : $0 }
        if let selected = selection, removed(selected) {
            document = nil
            editorText = ""
            isReadOnly = false
            editedAt = nil
            selection = nil
            titleDraft = ""
            titleProblem = nil
        }
        if let open = lastOpen, removed(open) { lastOpen = nil }
        persist()
        reloadTreeInBackground()
    }

    /// Opens the page the conflict notice names: the user's own version, saved beside the page.
    public func openConflictCopy() {
        guard case .conflict(let copy) = notice else { return }
        notice = nil
        select(copy)
    }

    /// Adds the page to the favourites, or removes it.
    public func toggleFavourite(_ path: String) {
        guard Self.isPage(path) else { return }
        if let found = favourites.firstIndex(of: path) {
            favourites.remove(at: found)
        } else {
            favourites.append(path)
        }
        persist()
    }

    public func isFavourite(_ path: String?) -> Bool { path.map { favourites.contains($0) } ?? false }

    /// Selects `path` and puts the caret in its title field with the title selected (Rename in the context menu).
    public func beginRename(_ path: String) {
        guard Self.isPage(path) else { return }
        select(path)
        titleSelection = 0..<titleDraft.count
        titleFocusRequested = true
    }

    /// Renames the open page to what the title field holds, when it differs: the field lost focus or Return was pressed.
    public func commitTitle() {
        guard let path = selection, document != nil else { return }
        guard titleDraft != Self.title(of: path) else {
            titleProblem = nil
            return
        }
        rename(path, to: titleDraft)
    }

    /// `path` moved to `new`, with everything under it: every place the model remembers a path follows it, and the open
    /// document is told, so its next save writes the new file and not a copy of the old one.
    private func applyMove(from old: String, to new: String) {
        let prefixes = Self.affected(old)
        let newPrefixes = Self.affected(new)
        let remap = { (path: String) -> String in
            if path == old { return new }
            for (from, to) in zip(prefixes, newPrefixes) where path.hasPrefix(from) { return to + path.dropFirst(from.count) }
            return path
        }
        favourites = favourites.map(remap)
        recents = recents.map(remap)
        history.remap(remap)
        if let open = lastOpen { lastOpen = remap(open) }
        if let selected = selection {
            let moved = remap(selected)
            if moved != selected { selection = moved }
        }
        if let document, remap(document.path) != document.path { document.pageMoved(to: remap(document.path)) }
        if let selected = selection { titleDraft = Self.title(of: selected) }
        titleProblem = nil
        titleSelection = nil
        persist()
        reloadTreeInBackground()
    }

    /// The path prefixes of everything below `path`: a page's paired folder (`A.md` -> `A/`) or a folder (`A` -> `A/`).
    private static func affected(_ path: String) -> [String] {
        isPage(path) ? [String(path.dropLast(3)) + "/"] : [path + "/"]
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
