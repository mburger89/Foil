# Foil Phase 2 (vault and shell) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Foil opens a folder of `.md` files as a vault in its own window. The window has a sidebar tree of pages, a plain-text stand-in editor, autosave, outside changes picked up without losing anything, and quick open and full-text search backed by a disposable SQLite index. It runs on macOS, Linux and Windows.

**Architecture:**
- `FoilVault` is a UI-free library over `FoilCore` and a vendored SQLite (`CSQLite`). It holds names, the tree scan, atomic file writes, page operations, the open-page document with autosave and conflicts, the watcher and the index.
- `FoilApp` is the shell, a MetalUI library. The `Foil` executable only launches it.
- The stand-in editor edits a page's Markdown body as plain text. Its front matter and byte order mark are kept as found, so the phase 1 round-trip promise holds trivially until phase 3 brings the block editor.

**Tech Stack:** Swift 6 language mode, SwiftPM (tools 6.1), Swift Testing, MetalUI by path (`../MetalUI`) and `MetalUITesting`, the SQLite amalgamation (public domain) with FTS5, SwiftLint 0.65.1.

**Spec:** `docs/superpowers/specs/2026-11-28-foil-design.md`, sections "Pages and the vault", "The app shell", "Budgets", "Names, links and ids", "Testing". The phase 1 plan's "Where this sits" table places this phase. Spike findings: `docs/spikes/2026-11-28-block-stack-findings.md`.

## Where this sits

| Phase | Contents | State |
|---|---|---|
| 1 | Scaffold, spike, MetalUI source tree, `FoilCore` | merged (Foil `6db8730`, MetalUI #488) |
| **2 (this plan)** | `FoilVault`, the shell, a plain-text stand-in editor; MetalUI focused values for menus | — |
| 3 | MetalUI: styled editable text, caret geometry, focus between rows; then the block editor | planned separately, from the spike's findings |
| 4 | MetalUI: selection across fields; cross-block selection, copy, paste | after 3 |
| 5 | Links (rewrite on rename and move, repair by `id`), backlinks, packaging | after 2 and 3 |

**Not in this phase:**
- Rewriting links on rename or move, repairing them by `id`, and the duplicate-`id` rule (all phase 5). Phase 2 never writes `id`, so it never writes front matter.
- Images and the `assets/` folder (phase 3).
- iCloud placeholder downloads (part 4). Phase 2 only ignores them.

## Global Constraints

- Repository `~/Developer/Foil`, branch `main`. Every task is built in a worktree under `~/Developer/worktrees/Foil/<lane>` on its own branch, merged by PR after CI is green on lint, macOS, Linux and Windows. MetalUI work follows `~/Developer/MetalUI/CLAUDE.md` in its own worktree under `~/Developer/worktrees/MetalUI/`.
- Modules, from the spec: `FoilVault` holds "Files, watching, autosave, conflicts, the SQLite index and search" and depends on `FoilCore` and SQLite. `FoilApp` holds the "Shell: windows, sidebar, menus, search UI". `FoilCore` and `FoilVault` have no UI and are tested without a window.
- "SQLite is vendored as a C target … with FTS5 enabled." No other third-party code.
- Every page is a UTF-8 `.md` file. "The file name is the page title." A page with child pages is `Name.md` beside a folder `Name/`. "A plain folder with no same-named file is shown as a folder."
- Names, from the spec: "A title may not contain `/ \ : * ? " < > |`, a leading or trailing space or dot, or a name Windows reserves, on any platform … A new or renamed page whose name is taken gets a number added ("Notes 2")."
- Autosave, from the spec: "about one second after the last edit, when focus leaves it and at quit, by writing a temporary file and renaming it over the original."
- Conflicts, from the spec: "An open page with no unsaved edits reloads in place … If both sides changed, Foil keeps both: the user's version is saved as `Name (conflict YYYY-MM-DD HHMM).md` and the user is told. Nothing is ever overwritten silently."
- Delete: "moves the file to the system Trash where there is one, otherwise to `.trash/` in the vault." **(call)** In phase 2 the system Trash is used on macOS only (`FileManager.trashItem`). Linux and Windows use `.trash/` until packaging.
- The index: "can be deleted and rebuilt from the files at any time … lives outside the vault, in the app's local data folder keyed by the vault's path." Foil's own per-vault state (favourites, recents, last open page) lives beside the index, never in the vault.
- Budgets, from the spec: search "under 50 ms on a 10,000-page vault"; first frame "within 300 ms of launch" with a warm index; "a cold index is built in the background and the app is usable while it builds." "CI on all three platforms pins counts (element requests, allocations), not times." Timing tests run only with `FOIL_RUN_TIMING=1`, on the Mac, and report numbers.
- The look of the shell is the user's: "mockups come before the shell is built." Tasks 9 to 12 do not start until the user has approved a mockup (Task 8).
- Each test is shown to fail when its cause is reverted, and the report names the mutation. `swiftlint lint --strict` prints nothing.
- A MetalUI gap is fixed in MetalUI, never worked around in Foil.

## Review Focus

Inputs the spec implies but does not spell out, most likely first. Each has a test in the task named.

1. **A rename that only changes case** (`notes` → `Notes`) on a case-insensitive file system (macOS's default, Windows): it works, and moves `Name/` with it. Uniqueness checks are case- and normalisation-insensitive. (Tasks 2, 3)
2. **Unicode normalisation.** macOS may hand back a decomposed (NFD) file name for a title typed composed (NFC). Same-name detection, tree lookup and the index treat the two as one name. (Tasks 2, 6)
3. **A file deleted or renamed outside Foil while it is open with unsaved edits.** Foil recreates it at its path with the user's text and tells the user, so nothing is lost. If there are no edits, the page closes. (Task 4)
4. **A `.md` file that is not UTF-8.** It is listed, opens read-only with a notice, is never written, and the index records its title only. (Tasks 4, 6)
5. **Things in a vault that are not pages:** hidden files and folders (`.git`, `.obsidian`, `.trash`, iCloud's `.Name.md.icloud` placeholders), `assets/` folders, other file types, and a symbolic link to a folder (never followed, so no loop). None of these appear in the tree or the index. (Task 2)

---

### Task 1: Vendored SQLite

**Files:**
- Create: `Sources/CSQLite/sqlite3.c`, `Sources/CSQLite/include/sqlite3.h`, `Sources/FoilVault/SQLite.swift`
- Modify: `Package.swift`, `THIRD-PARTY-NOTICES.md`, `.swiftlint.yml` (exclude `Sources/CSQLite`)
- Test: `Tests/FoilVaultTests/SQLiteTests.swift`

**Interfaces:**
- Produces:

```swift
final class SQLiteDatabase {                          // internal to FoilVault; not Sendable, used inside one actor
    init(url: URL) throws                              // opens or creates; WAL journal; foreign keys on
    static func inMemory() throws -> SQLiteDatabase
    func execute(_ sql: String) throws                 // one or more statements, no results
    func prepare(_ sql: String) throws -> SQLiteStatement
    func transaction<T>(_ body: () throws -> T) throws -> T
    var userVersion: Int { get throws }; func setUserVersion(_ v: Int) throws
}
final class SQLiteStatement {
    func bind(_ values: [SQLiteValue]) throws          // replaces earlier bindings, resets
    func step() throws -> Bool                         // true while a row is available
    func column(_ i: Int) -> SQLiteValue
    func reset()
}
enum SQLiteValue: Equatable { case null, integer(Int64), real(Double), text(String), blob([UInt8]) }
struct SQLiteError: Error { let code: Int32; let message: String }
```

- The `CSQLite` C target compiles with these flags:
  - `SQLITE_ENABLE_FTS5`
  - `SQLITE_THREADSAFE=2`
  - `SQLITE_DQS=0`
  - `SQLITE_DEFAULT_MEMSTATUS=0`
  - `SQLITE_OMIT_LOAD_EXTENSION`
  - `SQLITE_OMIT_DEPRECATED`
  - `SQLITE_DEFAULT_FOREIGN_KEYS=1`

  It links `m` on Linux, and builds warning-free with `unsafeFlags` avoided.
- The amalgamation is the newest 3.x release on sqlite.org at the time of the task. Its version and SHA3-256 go in the notice entry.
- `FoilVault` is a new library target depending on `FoilCore` and `CSQLite`.

- [ ] **Step 1:** Write the failing tests.
  - `anFTS5TableFindsAWordAndItsPrefix`: create `fts5(title, body, tokenize = "unicode61 remove_diacritics 2")`, insert two rows, and check that `MATCH 'cafe*'` finds the row holding "Café au lait".
  - `aStatementBindsAndReadsEveryType`.
  - `aFailedTransactionRollsBack`.
  - `userVersionRoundTrips`.
  - `anErrorCarriesSQLitesMessage`: bad SQL gives a `SQLiteError` whose message contains `syntax error`.
- [ ] **Step 2:** Run `swift test --filter SQLiteTests`. Expected: compile failure.
- [ ] **Step 3:** Vendor the amalgamation, declare the targets, and implement the wrapper.
- [ ] **Step 4:** Run the tests. Expected: pass on the Mac and in all four CI jobs. Mutation: drop `SQLITE_ENABLE_FTS5`, and `anFTS5TableFindsAWordAndItsPrefix` fails with "no such module: fts5".
- [ ] **Step 5:** Commit: `FoilVault: vendor SQLite with FTS5`.

---

### Task 2: Names, the tree and the data folder

**Files:**
- Create: `Sources/FoilVault/PageName.swift`, `Sources/FoilVault/VaultTree.swift`, `Sources/FoilVault/FoilPaths.swift`
- Test: `Tests/FoilVaultTests/PageNameTests.swift`, `VaultTreeTests.swift`, `FoilPathsTests.swift`

**Interfaces:**
- Produces:

```swift
public enum PageNameProblem: Error, Equatable { case empty, forbiddenCharacter(Character), leadingOrTrailingSpaceOrDot, reservedOnWindows }
public enum PageName {
    public static func problem(with title: String) -> PageNameProblem?
    public static func key(_ name: String) -> String           // NFC, then case-folded: the comparison key everywhere
    public static func available(_ title: String, among taken: Set<String>) -> String   // taken holds keys; "Notes", "Notes 2", "Notes 3"
}
public struct VaultItem: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable { case page, folder }
    public var id: String { path }
    public let path: String       // vault-relative, "/"-separated: "Projects/Foil.md"; a plain folder: "Archive"
    public let title: String      // file name without ".md", as NFC
    public let kind: Kind
    public var children: [VaultItem]?   // nil: a page with no child folder; [] or more: a folder, or a page with `Name/`
}
public struct Vault: Sendable, Hashable { public let root: URL; public init(root: URL) throws }   // throws when not a directory
public enum VaultScanner { public static func scan(_ vault: Vault) throws -> [VaultItem] }
public enum FoilPaths {
    public static func dataDirectory(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL
    public static func vaultDataDirectory(for vault: Vault, environment: [String: String] = ...) -> URL
}
```

- `dataDirectory` returns:
  - macOS: `~/Library/Application Support/Foil`
  - Linux: `$XDG_DATA_HOME/foil`, or `~/.local/share/foil`
  - Windows: `%LOCALAPPDATA%\Foil`

  This follows `~/Developer/Sift/Sources/SiftCore/Persistence/AppPaths.swift`, but Windows uses local, not roaming. `vaultDataDirectory` is `dataDirectory/Vaults/<sanitised last component>-<FNV-1a 64 hex of the standardised root path's UTF-8>`.
- The scan:
  - Lists `*.md` files (the extension compared case-insensitively) and folders.
  - Skips anything whose name starts with `.`, folders named `assets`, and other file types.
  - Never follows a symbolic link to a folder.
  - Pairs `Name.md` with a sibling folder `Name/` by `PageName.key`.
  - Sorts siblings by title, case-insensitive and numeric ("Note 2" before "Note 10").
- Windows reserved names are `CON PRN AUX NUL COM1`–`COM9` `LPT1`–`LPT9`, case-insensitive, with or without an extension.

- [ ] **Step 1:** Write the failing tests.
  - `forbiddenNamesAreRefused`: each of `/ \ : * ? " < > |`, `" a"`, `"a."`, `"."`, `""`, `"con"`, `"Com1.txt"`.
  - `availableAddsTheNextNumber`: `"Notes"` among `{key("notes"), key("Notes 2")}` gives `"Notes 3"`.
  - `keysIgnoreCaseAndNormalisation`: `key("Cafe\u{301}") == key("CAFÉ")`.
  - `theTreeMirrorsTheFolders`: a temporary vault holding `A.md`, `A/B.md`, `Folder/C.md` and `Folder/Deep/`, plus every case from Review Focus 5 (`.git/x.md`, `.obsidian/`, `.Name.md.icloud`, `assets/pic.png`, `notes.txt`, a symlink to the root). The tree is exactly `A` (with child `B`), then `Folder` (with children `C` and the empty folder `Deep`).
  - `aPageAndItsFolderPairAcrossNormalisation`: an NFD `Café.md` with an NFC `Café/` folder.
  - `siblingsSortNumerically`.
  - `theDataDirectoryFollowsEachPlatform`: the three environments, with the expected paths.
- [ ] **Step 2:** Run. Expected: compile failure.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run. Expected: pass. Mutation: follow folder symlinks, so `theTreeMirrorsTheFolders` fails or hangs, bounded by a depth guard in the test. Mutation: compare names without NFC, so `keysIgnoreCaseAndNormalisation` fails.
- [ ] **Step 5:** Commit: `FoilVault: page names, the vault tree, the data folder`.

---

### Task 3: Files and page operations

**Files:**
- Create: `Sources/FoilVault/PageFile.swift`, `Sources/FoilVault/VaultOperations.swift`
- Test: `Tests/FoilVaultTests/PageFileTests.swift`, `VaultOperationsTests.swift`

**Interfaces:**
- Consumes: `Vault`, `PageName`, `VaultScanner` (Task 2).
- Produces:

```swift
public struct FileFingerprint: Hashable, Sendable { public let size: Int; public let modified: Date; public let contentHash: UInt64 }   // FNV-1a 64
public enum PageFile {
    public static func read(_ url: URL) throws -> (data: Data, fingerprint: FileFingerprint)
    public static func fingerprint(_ url: URL) throws -> FileFingerprint?        // nil when the file is gone
    @discardableResult public static func write(_ data: Data, to url: URL) throws -> FileFingerprint
}
public enum VaultError: Error, Equatable { case invalidName(PageNameProblem), notFound(String), intoOwnSubtree }
extension Vault {
    public func url(of path: String) -> URL
    public func createPage(title: String, under parent: String?) throws -> String   // returns the new path; empty file
    public func rename(_ path: String, to title: String) throws -> String
    public func move(_ path: String, under parent: String?) throws -> String
    public func delete(_ path: String) throws
}
```

- `write` writes `.<name>.foil-<UUID>` in the same folder, syncs it, and renames it over the target. On Windows the rename is `MoveFileExW(MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)`, and the builder chooses how to reach it from Swift. A test hook between the write and the rename lets tests simulate a crash. Any leftover `.foil-` temporary files are hidden from the tree because their names start with `.`.
- `parent` is a page path (`A.md`, so the child goes in `A/`, created if missing) or a folder path, or nil for the root. Names are made available with `PageName.available`.
- `rename` and `move` carry `Name/` along with `Name.md`. A case-only rename goes through a temporary name. `move` refuses a target inside the page's own subtree.
- `delete` removes `Name.md` and `Name/` together. On macOS they go to the Trash. Elsewhere they go to `.trash/<yyyy-MM-dd HHmmss> Name.md` (and its folder), keeping both.

- [ ] **Step 1:** Write the failing tests:
  - `aWriteReplacesTheFileWhole`.
  - `aCrashBeforeTheRenameLeavesTheOldFile`: the hook throws, the old bytes are intact, and the temporary file is hidden from the scan.
  - `aFingerprintChangesWithTheBytes`.
  - `createPicksAFreeName`.
  - `aChildPageCreatesItsParentsFolder`.
  - `renameMovesThePageAndItsFolder`.
  - `aCaseOnlyRenameWorks` (Review Focus 1, run on the real temporary folder).
  - `renameRefusesABadName`.
  - `moveRefusesItsOwnSubtree`.
  - `deleteKeepsEverythingSomewhere`: on macOS the file is gone from the vault (Trash). On other platforms it is under `.trash/` with its folder.
- [ ] **Step 2:** Run. Expected: compile failure.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run. Expected: pass. Mutation: write in place instead of through a temporary file, and `aCrashBeforeTheRenameLeavesTheOldFile` fails. Mutation: rename `Name.md` only, and `renameMovesThePageAndItsFolder` fails.
- [ ] **Step 5:** Commit: `FoilVault: atomic writes and page operations`.

---

### Task 4: The open page: autosave, reload and conflicts

**Files:**
- Create: `Sources/FoilVault/PageDocument.swift`, `Sources/FoilVault/FoilClock.swift`
- Test: `Tests/FoilVaultTests/PageDocumentTests.swift`

**Interfaces:**
- Consumes: `PageFile`, `Vault` (Tasks 2 and 3), and `Page(data:)`/`PageError` (FoilCore), used to find where the body starts.
- Produces:

```swift
public protocol FoilClock: Sendable {
    func now() -> Date
    @MainActor func after(_ delay: Duration, _ work: @escaping @MainActor () -> Void) -> FoilTimer
}
public protocol FoilTimer { func cancel() }
public struct SystemClock: FoilClock { public init() }

@MainActor public final class PageDocument {
    public init(vault: Vault, path: String, clock: any FoilClock = SystemClock()) throws
    public private(set) var path: String
    public private(set) var body: String             // the Markdown after the BOM and front matter
    public let isReadOnly: Bool                      // the file is not UTF-8: shown, never written
    public private(set) var hasUnsavedChanges: Bool
    public var onEvent: ((PageEvent) -> Void)?
    public func edit(body: String)                   // saves 1 s after the last edit
    public func save() throws                        // focus left, page switched, quit
    public func fileChanged() throws                 // the watcher saw this path change
    public func pageMoved(to path: String)           // after a rename or move made in Foil
}
public enum PageEvent: Equatable { case saved, reloaded, conflict(copy: String), recreated, deleted }
```

- The document keeps the prefix bytes as found (BOM plus front matter) and writes the prefix followed by the body's UTF-8. Saving with no edit writes nothing.
- On save, if the file's fingerprint no longer matches the one last read or written:
  - with no local edits, it reloads;
  - with local edits, it writes the user's version to `Name (conflict YYYY-MM-DD HHMM).md` beside the page (the local time; a taken name is made available), reloads the disk version, and reports `.conflict`;
  - if the file is gone and there are local edits, it writes the user's version at the page's path and reports `.recreated`;
  - if the file is gone and there are no local edits, it reports `.deleted`.
- `fileChanged()` applies the same rule. A watcher event caused by Foil's own write has a matching fingerprint and does nothing.

- [ ] **Step 1:** Write the failing tests. Each uses a manual clock and a temporary vault.
  - `anEditSavesOneSecondAfterTheLastKeystroke`: three edits 0.4 s apart give exactly one write, 1 s after the third.
  - `anUntouchedPageIsNeverWritten`: the modification date and bytes are unchanged after `save()`.
  - `frontMatterAndAByteOrderMarkSurviveAnEdit`.
  - `anOutsideChangeReloadsACleanPage`.
  - `bothSidesChangedKeepsBoth`: the disk text is in `Name.md` and the user's text is in `Name (conflict 2026-12-05 1430).md`, with the clock fixed.
  - `aDeletedFileWithEditsIsRecreated` and `aDeletedFileWithoutEditsCloses` (Review Focus 3).
  - `anOwnWriteIsNotAnOutsideChange`.
  - `aNonUTF8PageIsReadOnly`: `isReadOnly`, `edit` is ignored, and the file is never written (Review Focus 4).
- [ ] **Step 2:** Run. Expected: compile failure.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run. Expected: pass. Mutation: skip the fingerprint check on save, and `bothSidesChangedKeepsBoth` fails because the outside edit is overwritten. Mutation: do not restart the timer on each edit, and `anEditSavesOneSecondAfterTheLastKeystroke` fails.
- [ ] **Step 5:** Commit: `FoilVault: the open page, autosave and conflicts`.

---

### Task 5: Watching the vault

**Files:**
- Create: `Sources/FoilVault/VaultWatcher.swift`, `Sources/FoilVault/PollingWatcher.swift`, `Sources/FoilVault/FSEventsWatcher.swift` (`#if os(macOS)`)
- Test: `Tests/FoilVaultTests/VaultWatcherTests.swift`

**Interfaces:**
- Consumes: `Vault`, `VaultScanner`'s skip rules (Task 2), `PageFile.fingerprint` (Task 3).
- Produces:

```swift
public protocol VaultWatcher: AnyObject, Sendable {
    func start(_ onChange: @escaping @Sendable (Set<String>) -> Void)   // vault-relative paths of added, changed or removed pages and folders, coalesced
    func stop()
}
public func makeVaultWatcher(for vault: Vault) -> any VaultWatcher   // FSEvents on macOS, polling elsewhere
public final class PollingWatcher: VaultWatcher { public init(vault: Vault, interval: Duration = .seconds(2)) }
```

- **(call)** FSEvents on macOS, with a latency of 0.3 s. Polling everywhere else in phase 2, as the spec allows ("polling as the fallback"). Each poll compares size and modification date per path, using the scanner's skip rules. Native inotify and `ReadDirectoryChangesW` come with packaging.
- Events are delivered off the main thread. The shell hops to the main actor.

- [ ] **Step 1:** Write the failing tests. Both watchers run the same tests (FSEvents only on macOS), each waiting for at most 5 s:
  - `aNewPageIsReported`.
  - `anEditIsReported`.
  - `aRemovalIsReported`.
  - `aRenameReportsBothPaths`.
  - `hiddenFilesAndOtherTypesAreNotReported`.
  - `stopEndsTheEvents`.
- [ ] **Step 2:** Run. Expected: compile failure.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run. Expected: pass. Mutation: compare only the size in the polling watcher, and `anEditIsReported` fails for a same-length edit, which the test uses.
- [ ] **Step 5:** Commit: `FoilVault: watch the vault`.

---

### Task 6: The index and search

**Files:**
- Create: `Sources/FoilVault/VaultIndex.swift`, `Sources/FoilVault/IndexSchema.swift`, `Sources/FoilVault/TitleMatch.swift`
- Test: `Tests/FoilVaultTests/VaultIndexTests.swift`, `TitleMatchTests.swift`

**Interfaces:**
- Consumes: `SQLiteDatabase` (Task 1); `Vault`, `VaultScanner`, `FoilPaths` (Task 2); `PageFile` (Task 3); `Page`, `FrontMatter`, `InlineText` (FoilCore).
- Produces:

```swift
public struct TitleHit: Hashable, Sendable { public let path: String; public let title: String }
public struct SearchHit: Hashable, Sendable { public let path: String; public let title: String; public let line: String; public let lineNumber: Int }
public actor VaultIndex {
    public init(vault: Vault, url: URL? = nil) throws        // nil: FoilPaths.vaultDataDirectory/index.sqlite
    public func rebuild() throws                              // from the files; replaces everything
    public func update(_ paths: Set<String>) throws           // the watcher's paths; a vanished path is removed
    public func titles(matching query: String, limit: Int) -> [TitleHit]
    public func search(_ text: String, limit: Int) throws -> [SearchHit]
    public func frontMatter(of path: String) throws -> [String: FrontMatterValue]
    public func linkTargets(from path: String) throws -> [String]   // vault-relative paths of relative `.md` links
    func snapshot() throws -> IndexSnapshot                   // internal: every row, sorted, for equality tests
}
```

- The schema is the builder's to design, as the spec leaves it. It must:
  - store each page's path, title, size, modification date, front matter and link targets;
  - hold an FTS5 table over title and body, tokenised `unicode61 remove_diacritics 2`, where the body is the page's plain text (block strings and raw text, not Markdown syntax);
  - keep the schema version in `user_version`. On a mismatch the database is deleted and rebuilt.
- **Quick open (call):** titles are held in memory by the actor and matched in Swift. A match ranks in this order: whole title, prefix, word start, substring, subsequence; within a rank, shorter titles first. Comparison uses `PageName.key` with diacritics folded.
- **Full-text search:** each typed word becomes a quoted prefix term, combined with AND. A result line is the first line of the page's plain text that contains the first term.
- A non-UTF-8 page is indexed by title only (Review Focus 4).

- [ ] **Step 1:** Write the failing tests:
  - `theRebuiltIndexEqualsTheUpdatedIndex`, the spec's vault test. Apply a scripted series of creates, edits, renames, moves and deletes to a temporary vault. One index is kept with `update`; a second is built with `rebuild`. Their snapshots are equal.
  - `searchFindsWordsNotSyntax`: `**bold** idea` is found by `bold idea`, and `**` finds nothing.
  - `searchIgnoresCaseAndAccents`.
  - `searchShowsTheMatchingLine`.
  - `titleMatchRanksAsSpecified`: one case per rank, plus ties.
  - `aComposedQueryFindsADecomposedTitle` (Review Focus 2).
  - `aSchemaChangeRebuilds`.
  - `theIndexLivesOutsideTheVault`: after `rebuild`, the vault's files are exactly the ones written by the test.
  - `searchIsFastOnTenThousandPages`: guarded by `FOIL_RUN_TIMING=1`. It generates 10,000 pages and reports the median of 20 searches and 20 quick-open queries, asserting under 50 ms.
- [ ] **Step 2:** Run. Expected: compile failure.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run. Expected: pass. Mutations:
  - Index the Markdown source instead of the plain text: `searchFindsWordsNotSyntax` fails.
  - Make `update` skip removals: `theRebuiltIndexEqualsTheUpdatedIndex` fails.
  - Report the timing test's numbers.
- [ ] **Step 5:** Commit: `FoilVault: the index and search`.

---

### Task 7: MetalUI: focused values for menus

A window per vault needs app-level menu commands (New Page, Quick Open, Search) to act on the key window's vault. MetalUI has app-level `Commands` but no `FocusedValue` (recon, 2026-12-05). This is a MetalUI gap and is fixed there.

**Files:** decided under MetalUI's rules in `~/Developer/MetalUI`. That means a SwiftUI probe in `docs/probes/`, rulings under a prefix from `docs/rules/decision-prefixes.md`, a record, an inventory-map row, the counts line, and `cp CLAUDE.md AGENTS.md`.

**Interfaces:**
- Produces, to match SwiftUI after the probe confirms its behaviour:
  - `FocusedValueKey`
  - `FocusedValues`
  - `View.focusedValue(_:_:)`
  - `View.focusedSceneValue(_:_:)`
  - `@FocusedValue`, readable inside a `Commands` body, so that a menu item's action and its `disabled` state follow the key window

- [ ] **Step 1:** Probe SwiftUI on macOS. Check what `@FocusedValue` reads in `Commands` with two windows, when focus moves inside a window, and when no window is key.
- [ ] **Step 2:** Write the failing tests in MetalUI. A menu item's action reaches the key window's value, switching the key window switches it, and an item is disabled with no value. Add a steady-frame cost test showing that a window without the modifier costs master's element requests and allocations.
- [ ] **Step 3:** Implement, write the rulings and the record, and open the PR. CI must be green on MetalUI's 11 jobs.
- [ ] **Step 4:** After the merge, set Foil's `METALUI_REF` to the merge commit, in the first Foil PR that uses the feature.

---

### Task 8: The look (the user's decision, no code)

The coordinator shows the user mockups of the vault window before any shell code is written:
- the sidebar (page tree, favourites, recents, vault switcher);
- the editor pane with its large title field;
- back and forward;
- quick open;
- the search pane;
- the conflict notice;
- the welcome window shown with no vault open.

Each comes in light and dark. The user picks a direction or changes it. The approved mockup is saved as `docs/design/foil-shell.sketch` (with PNG exports) and its decisions as a short list in `docs/design/2026-12-shell-look.md`. Tasks 9 to 12 build to that list.

---

### Task 9: The shell: open a vault, the tree, the stand-in editor

**Files:**
- Create: `Sources/FoilApp/` (`FoilApp.swift`, `AppModel.swift`, `VaultModel.swift`, `VaultWindow.swift`, `SidebarView.swift`, `EditorPane.swift`, `WelcomeWindow.swift`)
- Modify: `Sources/Foil/main.swift` (only calls `FoilApp.run()`), `Package.swift` (adds the `FoilApp` library and `FoilAppTests` with `MetalUITesting`)
- Test: `Tests/FoilAppTests/VaultWindowTests.swift`

**Interfaces:**
- Consumes: everything in `FoilVault`.
- Produces:
  - `@MainActor @Observable final class AppModel`, which holds open vaults and recent vaults.
  - `@MainActor @Observable final class VaultModel`, which holds `vault`, `tree`, `selection: String?`, `document: PageDocument?`, `index`, `watcher`, `notice: VaultNotice?`, and `history` (back and forward).

  Later shell tasks extend both.
- Windows:
  - one MetalUI window per vault, opened with `App.openWindow`;
  - a welcome window when none is open;
  - "Open Vault…" uses `fileImporter` with `[.folder]`;
  - recent vaults are a JSON file in `FoilPaths.dataDirectory`;
  - at launch, the vaults open at the last quit are reopened.
- Layout: `HSplitView`, sidebar left, editor right, styled as in Task 8. The sidebar tree is a `List(_:children:selection:)` inside a `ScrollView`. The editor pane shows the title, then a `TextEditor` bound to `document.body` through `edit(body:)`.
- Selecting another page, closing the window and quitting call `save()`. Watcher events hop to the main actor, call `fileChanged()` on the open document, `index.update`, and rescan the tree.
- At open, the index rebuild runs in the background. The tree comes from the scanner, so it does not wait on the index.

- [ ] **Step 1:** Write the failing tests. They are headless, through `MetalUITesting`, on a temporary vault, with a manual clock injected through `VaultModel`.
  - `openingAVaultShowsItsTree`.
  - `selectingAPageShowsItsBody`.
  - `typingSavesAfterASecond`: send keys, advance the clock, and read the file's bytes.
  - `switchingPagesSavesTheFirst`.
  - `anOutsideEditShowsInTheOpenPage`: edit the file, deliver the watcher event, and the editor text changes.
  - `aConflictShowsANotice`.
  - `aReadOnlyPageCannotBeEdited`.
  - `theTreeCostsTheSameForTenThousandPages`: element requests for an idle frame with 100 pages and with 10,000 pages are equal, because the list is lazy, and allocations are within 10 %. This is the spec's count-pin budget.
  - `theFirstFrameIsFastWithAWarmIndex`: guarded by `FOIL_RUN_TIMING=1`, in a release build. With 10,000 pages and the index already built, the time from opening the vault to its first frame is under 300 ms. Reports the number.
- [ ] **Step 2:** Run. Expected: compile failure.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run. Expected: pass. Mutation: do not call `save()` on selection change, and `switchingPagesSavesTheFirst` fails.
- [ ] **Step 5:** Commit: `FoilApp: vault windows, the tree and the stand-in editor`.

---

### Task 10: Page operations in the shell

**Files:**
- Modify: `SidebarView.swift`, `EditorPane.swift`, `VaultModel.swift`
- Create: `Sources/FoilApp/VaultState.swift`, which persists favourites, recents and the last open page as JSON in `FoilPaths.vaultDataDirectory`
- Test: `Tests/FoilAppTests/PageOperationsTests.swift`

**Interfaces:**
- Adds to `VaultModel`:

```swift
func newPage(under parent: String?)
func rename(_ path: String, to title: String)
func move(_ path: String, under parent: String?)
func delete(_ path: String)
func toggleFavourite(_ path: String)
func goBack()
func goForward()
```

  It also adds `favourites` and `recents` (the last 20 pages opened, newest first).
- Behaviour:
  - Editing the title field renames the file when the field loses focus or Return is pressed. A bad title shows the problem inline and keeps the old name.
  - The context menu on a tree row offers New Page Inside, Rename, Add to Favourites, and Delete with a confirmation.
  - Dragging a row onto another row moves it inside that row, and dragging to the root area moves it to the top level. This uses `draggable` and `dropDestination`, as MetalUI has no `onMove`.
  - The open document follows a rename or move through `pageMoved(to:)`.

- [ ] **Step 1:** Write the failing tests:
  - `newPageIsCreatedAndOpenedWithItsTitleSelected`;
  - `renamingTheTitleRenamesTheFile`;
  - `aBadTitleIsRefusedInline`;
  - `aCaseOnlyRenameFromTheTitleWorks`;
  - `deleteAsksThenRemoves`;
  - `dragMovesAPageInsideAnother`;
  - `favouritesAndRecentsSurviveARelaunch`;
  - `backAndForwardRetraceTheOpenedPages`.
- [ ] **Step 2:** Run. Expected: compile failure.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run. Expected: pass. Mutation: do not call `pageMoved(to:)` after a rename. `renamingTheTitleRenamesTheFile` fails, because the next save recreates the old file.
- [ ] **Step 5:** Commit: `FoilApp: new, rename, move, delete, favourites, history`.

---

### Task 11: Quick open and search

**Files:**
- Create: `Sources/FoilApp/QuickOpen.swift`, `Sources/FoilApp/SearchPane.swift`
- Test: `Tests/FoilAppTests/SearchUITests.swift`

**Interfaces:**
- Consumes: `VaultIndex.titles(matching:limit:)` and `search(_:limit:)`.
- Quick open is an overlay over the window, since MetalUI has no `.sheet` and none is needed here. It holds a field and up to 20 results. Up and Down move through the results, Return opens one, and Escape closes the overlay.
- The search pane replaces the sidebar's tree while it is open. It shows up to 200 results as the title plus the matching line. Selecting a result opens the page.
- Each query runs on the index actor. A newer query cancels an older one, and only the latest result is shown.

- [ ] **Step 1:** Write the failing tests:
  - `quickOpenFindsAndOpens`: open the overlay, type `fo`, press Return, and the top hit is open;
  - `escapeClosesQuickOpen`;
  - `searchShowsLinesAndOpensTheHit`;
  - `aStaleResultNeverReplacesANewerOne`: a slow first query and a fast second query; the second result stays on screen;
  - `searchingWhileTheIndexBuildsShowsWhatIsIndexedSoFar`: the spec's "usable while it builds".
- [ ] **Step 2:** Run. Expected: compile failure.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run. Expected: pass. Mutation: show results in arrival order, and `aStaleResultNeverReplacesANewerOne` fails.
- [ ] **Step 5:** Commit: `FoilApp: quick open and full-text search`.

---

### Task 12: Menus and shortcuts

**Files:**
- Create: `Sources/FoilApp/FoilCommands.swift`
- Modify: `VaultWindow.swift` (adds `focusedSceneValue`)
- Test: `Tests/FoilAppTests/CommandsTests.swift`

**Interfaces:**
- Consumes: Task 7's focused values and the `VaultModel` operations.
- Each command goes to the key window's vault through `@FocusedValue`, using ⌘ on macOS and Ctrl elsewhere (`.primary`):

| Menu | Command | Shortcut |
|---|---|---|
| File | New Page | ⌘N |
| File | Open Vault… | ⌘⇧O |
| File | Quick Open | ⌘P |
| File | Close Window | ⌘W (saves first) |
| Edit | Search Vault | ⌘⇧F |
| Go | Back | ⌘[ |
| Go | Forward | ⌘] |

  Light and dark follow the system.

- [ ] **Step 1:** Write the failing tests:
  - `commandsActOnTheKeyWindowsVault`: two vault windows; switch the key window, and ⌘N creates the page in that window's vault.
  - `commandsAreDisabledWithNoVault`: in the welcome window.
- [ ] **Step 2:** Run. Expected: compile failure.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run. Expected: pass. Mutation: read the first window's model instead of the focused value, and `commandsActOnTheKeyWindowsVault` fails.
- [ ] **Step 5:** Commit: `FoilApp: menus and shortcuts`.

---

## Order and parallel lanes

- **Start at once:** Task 1, Task 2, Task 7 (MetalUI) and Task 8 (mockups with the user).
- **After Task 2:** Tasks 3 and 5. **After Tasks 1, 2 and 3:** Task 6. **After Task 3:** Task 4.
- **After Tasks 4, 5, 6 and 8:** Task 9, then Tasks 10 and 11 in parallel. **After Task 7 is merged and Task 9 is done:** Task 12.

## Done when

- `swift build && swift test && swiftlint lint --strict` is clean on `main`, and CI is green on all four jobs.
- On the Mac, the user can:
  - open their own folder of notes;
  - browse, create, rename, move and delete pages;
  - edit Markdown as plain text with autosave;
  - edit a file in another app and see the change;
  - find pages by title and by content.
- The timing numbers for Task 6 are reported.
- The MetalUI focused-values PR is merged with its record and rulings.
- The coordinator has reviewed each task's diff and its named mutations.
