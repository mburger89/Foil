# Foil Phase 1 (scaffold, spike, FoilCore) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A building, tested Foil repository whose `FoilCore` library reads a Markdown page into a block model, edits it, and writes it back without changing any byte the edit did not touch; plus a written list of what a stack of editable fields cannot do in MetalUI today.

**Architecture:** `FoilCore` is a UI-free library over `MetalUIMarkdown`. A `Page` keeps the file's original bytes; every block parsed from them remembers its byte range, and saving emits those bytes for untouched blocks and canonical Markdown for touched ones. The spike is a separate throwaway branch that is never merged; only its findings document lands.

**Tech Stack:** Swift 6 language mode, SwiftPM (tools 6.1), Swift Testing, MetalUI by path (`../MetalUI`), SwiftLint 0.65.1.

**Spec:** `docs/superpowers/specs/2026-11-28-foil-design.md`

## Where this sits

Part 1 of the design is planned in phases, as Sift was. This is phase 1. Later phases get their own plans once this one's findings exist:

| Phase | Contents | Waits on |
|---|---|---|
| **1 (this plan)** | Scaffold, spike, MetalUI Markdown source tree, `FoilCore` | nothing |
| 2 | `FoilVault` (files, watching, autosave, conflicts, SQLite index, search) and the shell with a plain-text stand-in editor | phase 1 |
| 3 | MetalUI: styled editable text, caret geometry, focus between rows; then the block editor | the spike's findings |
| 4 | MetalUI: selection across fields; then cross-block selection, copy, paste | phase 3 |
| 5 | Links, backlinks, packaging | phase 2, 3 |

## Global Constraints

- Repository `~/Developer/Foil`, default branch `main`. Every task after Task 1 is done in a worktree under `~/Developer/worktrees/Foil/<lane>` on its own branch, never in the main checkout.
- Swift language mode 6; `platforms: [.macOS(.v14)]`; MetalUI is `.package(name: "MetalUI", path: "../MetalUI", traits: metalUITraits)` exactly as in `~/Developer/Sift/Package.swift`.
- `FoilCore` imports `MetalUIMarkdown` only. No Foundation type appears in its public API except `UUID` and `Data`.
- No third-party dependency is added. Test fixtures copied from the CommonMark and GFM specs are data, and are listed in `THIRD-PARTY-NOTICES.md` with their licence (CC BY-SA 4.0).
- A MetalUI gap is fixed in MetalUI under MetalUI's rules (`~/Developer/MetalUI/CLAUDE.md`), never worked around in Foil.
- Anti-goal, copied from the spec: "Opening and saving an untouched page writes the identical file. Editing one block changes only that block's lines."
- Canonical Markdown, copied from the spec: "`-` bullets, `1.` numbering that counts up, `**` bold, `*` italic, fenced code with backticks, one blank line between blocks." A rewritten block copies its list's bullet character and numbering habit where there is one to copy. Blank lines between blocks are kept as found.
- Every test is shown to fail when its cause is reverted (`~/Developer/MetalUI/docs/practices/verifying-tests-can-fail.md`), and the task's report names the mutation.
- `swiftlint lint --strict` prints nothing before each commit.
- Commits end with the session's attribution lines.

## Review Focus

Inputs the spec implies but does not spell out, most likely first. Each has a test in the task named.

1. **CRLF, mixed line endings, and a file with no final newline.** Untouched: identical bytes. A rewritten block uses the page's first line ending. (Task 8)
2. **Something that looks like front matter but is not:** a page that opens with a `---` divider, or an opening `---` with no closing line. It is body text, and nothing is lost. (Task 5)
3. **A file that is not valid UTF-8, or starts with a byte-order mark.** `Page(data:)` throws `PageError.notUTF8` and never returns a lossy page; a BOM is kept as found. (Task 6)
4. **Lists written unusually:** tab indentation, `*` and `+` bullets, `1)` numbering, a list numbered `1.` throughout, a list item holding a code block. Untouched: identical bytes. Rewritten: the list's own style is copied. (Tasks 6 and 8)
5. **Offsets in text with emoji and combining marks.** Run ranges and `split(_:at:)` count `Character`s; a split inside a styled run leaves both halves styled. (Tasks 4 and 9)

Also pinned: the empty file and a file of only blank lines round-trip (Task 8); reading and writing a 5,000-block page takes time linear in its size (Task 8).

## File structure

```
Package.swift
.gitignore  .swiftlint.yml  README.md  THIRD-PARTY-NOTICES.md
.github/workflows/ci.yml
Sources/
  Foil/main.swift                    executable: one window that says "Foil"
  FoilCore/
    Inline.swift                     InlineStyle, InlineRun, InlineText
    Block.swift                      BlockID, BlockKind, Block
    FrontMatter.swift                FrontMatter, FrontMatterValue
    Page.swift                       Page, PageError, LineEnding
    PageReader.swift                 bytes -> Page (uses MetalUIMarkdown's source tree)
    InlineWriter.swift               InlineText -> inline Markdown
    PageWriter.swift                 Page -> bytes (verbatim or canonical per block)
    PageEdits.swift                  the mutating operations on Page
Tests/
  FoilCoreTests/
    InlineTests.swift  FrontMatterTests.swift  PageReaderTests.swift
    InlineWriterTests.swift  RoundTripTests.swift  PageEditsTests.swift
    Fixtures/commonmark-0.31.2.json  Fixtures/gfm-0.29.json
docs/spikes/2026-11-28-block-stack-findings.md
```

---

### Task 1: Scaffold the repository

**Files:**
- Create: `Package.swift`, `.gitignore`, `.swiftlint.yml`, `README.md`, `THIRD-PARTY-NOTICES.md`, `.github/workflows/ci.yml`, `Sources/Foil/main.swift`, `Sources/FoilCore/Block.swift` (a placeholder `public enum FoilCoreVersion { public static let phase = 1 }` until Task 4), `Tests/FoilCoreTests/ScaffoldTests.swift`

**Interfaces:**
- Produces: products `Foil` (executable) and `FoilCore` (library); test target `FoilCoreTests` with `resources: [.copy("Fixtures")]`.

- [ ] **Step 1:** Write `Package.swift` modelled on `~/Developer/Sift/Package.swift`: the same `metalUITraits` block, tools 6.1, `swiftLanguageModes: [.v6]`. Targets: `FoilCore` (depends on `.product(name: "MetalUIMarkdown", package: "MetalUI")`), `Foil` (depends on `FoilCore`, `MetalUI`, `MetalUISDL` under `.when(platforms: [.linux, .windows])`, `MetalUIPortableText`, `MetalUISystemFonts`), `FoilCoreTests`.
- [ ] **Step 2:** Copy `.gitignore` and `.swiftlint.yml` from Sift unchanged.
- [ ] **Step 3:** `Sources/Foil/main.swift`: `try App()`, one window titled "Foil" showing `Text("Foil")`, `app.run()`, in the shape `~/Developer/MetalUI/Examples/Jotter/Sources/Jotter/main.swift` uses.
- [ ] **Step 4:** `ScaffoldTests.swift`: one test, `theCoreLibraryLinks`, expecting `FoilCoreVersion.phase == 1`.
- [ ] **Step 5:** `.github/workflows/ci.yml` from Sift's: keep the `lint`, `macos`, `linux` and `windows` jobs, replace `Sift` with `Foil`, delete every Postgres and libpq step and `siftpg-probe`, and set `METALUI_REF` to the output of `git -C ~/Developer/MetalUI rev-parse origin/master`.
- [ ] **Step 6:** `README.md`: three lines (what Foil is, `swift run Foil`, a link to the design). `THIRD-PARTY-NOTICES.md`: a heading and "None yet."
- [ ] **Step 7:** Run `swift build && swift test && swiftlint lint --strict`. Expected: build succeeds, 1 test passes, lint prints nothing.
- [ ] **Step 8:** Run `swift run Foil`, confirm a window opens, quit it.
- [ ] **Step 9:** Commit on `main`: `Scaffold: package, CI, empty window`.

The repository has no GitHub remote. Creating one is the user's decision (see the hand-off); until then CI does not run and every task verifies locally on macOS.

---

### Task 2: The block-stack spike (throwaway)

**Files:**
- Create on branch `spike/block-stack` (never merged, deleted after Task 2): anything under `Sources/FoilSpike/`
- Create on `main`: `docs/spikes/2026-11-28-block-stack-findings.md`

**Interfaces:**
- Produces: the findings document. Phase 3's MetalUI specs are written from it. No code survives.

The spike has no tests and no review of its code. Its deliverable is the document.

- [ ] **Step 1:** In a worktree on `spike/block-stack`, add an executable target `FoilSpike`: a `ScrollView` over a `LazyVStack` of rows, each a `TextField(_:text:selectedOffsets:axis: .vertical)` bound to one string of an in-memory `[String]`, with `@FocusState` keyed by row id and `onKeyPress` handlers for Return, Delete, Up, Down and Tab. A launch argument sets the row count (50 or 5,000).
- [ ] **Step 2:** Try each behaviour below and record, for each: what happened, whether it is acceptable, and the smallest code that shows it.
  1. Return in the middle of a row splits it; the new row has focus with the caret at offset 0. Is there a frame with no caret, or a frame where the caret is in the old row?
  2. Delete at offset 0 joins the row into the one above with the caret at the join.
  3. Up on a row's first visual line and Down on its last move to the neighbour. Can the app tell which visual line the caret is on, and keep its x position? (The recon says no public query exists; confirm and record what would be needed.)
  4. Type in row 2,500 of 5,000: read `FrameWork.elementRequests` and allocations for the keystroke frame through `MetalUITesting`, and compare with row 25 of 50.
  5. Focus row 2,500, scroll it out of the lazy window and back. Does focus survive? Does the caret position? Does typing while it is scrolled out go anywhere?
  6. Split a row while an input method composition is in progress (use the Japanese or Pinyin input source).
  7. Drag from the text of one row into the next. What does each field do?
  8. Wheel through 5,000 rows in a release build: any dropped frames (`METALUI_TRACE_RETAINED=1` and the frame-time readout)?
- [ ] **Step 3:** Write `docs/spikes/2026-11-28-block-stack-findings.md`: one section per item of "What part 1 needs from MetalUI" in the spec (items 1 to 4), each listing the behaviours above that bear on it, what MetalUI does today with `file:line` citations, and what the editor needs instead. End with anything found that the spec did not predict.
- [ ] **Step 4:** Commit the document on a branch `docs/spike-findings` off `main`; delete the spike branch and its worktree.

---

### Task 3: MetalUI: the Markdown source tree and public inline runs

This task is a MetalUI change, done in a MetalUI worktree (`~/Developer/worktrees/MetalUI/markdown-source-tree`, branch `feat/markdown-source-tree`) under MetalUI's rules: rulings appended from `BM-N` in `docs/superpowers/2026-11-07-block-markdown-decisions.md`, a record in `docs/record/`, the rule in the `docs/rules/` shard, inventory rows and doc comments for every new public declaration, `docs/api-overview.md`, the counts line, `cp CLAUDE.md AGENTS.md`. It must not change `MarkdownBlock`, `MarkdownDocument.blocks` or any existing pin: the streaming path Alloy uses costs what it did.

**Files (MetalUI):**
- Create: `Sources/MetalUIMarkdown/MarkdownSourceTree.swift`
- Move: the inline parser from `Sources/MetalUI/MarkdownInline.swift` into `Sources/MetalUIMarkdown/` (it imports nothing); `MetalUI` keeps using it through the re-export
- Modify: `Sources/MetalUIMarkdown/BlockParser.swift` (report each node's end and each list item's task box)
- Test: `Tests/MetalUITests/MarkdownSourceTreeTests.swift`

**Interfaces:**
- Produces, for Tasks 6 and 7:

```swift
public struct MarkdownSourceNode: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case paragraph(String)
        case heading(level: Int, text: String)
        case codeBlock(language: String?, code: String, isClosed: Bool)
        case blockQuote
        case list(ordered: Bool, start: Int, tight: Bool)
        /// `task` is nil for an ordinary item, false for `[ ]`, true for `[x]` or `[X]` (GFM task list item).
        case listItem(task: Bool?)
        case thematicBreak
        case table(alignments: [MarkdownTableAlignment], header: [String], rows: [[String]])
    }
    public var kind: Kind
    /// UTF-8 byte offsets into the parsed text: whole lines, line terminators included.
    public var range: Range<Int>
    public var children: [MarkdownSourceNode]
}
extension MarkdownDocument {
    public static func sourceTree(parsing text: String) -> [MarkdownSourceNode]
}

public struct MarkdownInlineRun: Hashable, Sendable {
    public var text: String
    public var bold: Bool, italic: Bool, strikethrough: Bool, code: Bool
    public var link: String?
}
public func markdownInlineRuns(_ source: String) -> [MarkdownInlineRun]
```

- A list's children are its `listItem`s; an item's and a quote's children are their blocks. For a task item, the first paragraph's text does not include the box.
- Sibling ranges ascend and never overlap; a child's range lies inside its parent's; blank lines between siblings belong to neither.

- [ ] **Step 1:** Write the failing tests in `MarkdownSourceTreeTests`:
  - `theTreeEqualsTheBlocks`: for each fixture string of the existing block-parser tests, the tree with ranges and item nodes dropped equals `MarkdownDocument(parsing:).blocks`.
  - `rangesAreWholeLinesAscendingAndNested`: over the same fixtures, with LF and with CRLF.
  - `everyByteOutsideARangeIsBlankLineWhitespace`: the bytes not covered by top-level ranges contain only spaces, tabs, CR and LF.
  - `taskItemsAreRead`: `"- [ ] a\n- [x] b\n- [X] c\n- d\n- [] e\n"` gives `task` values `false, true, true, nil, nil`, and paragraph texts `a, b, c, d, [] e`.
  - `theStreamingPathCostsWhatItDid`: `MarkdownParseStats` for an append sequence equals the values the existing `BM-C` pins hold.
  - `inlineRunsEqualWhatTextParses`: `markdownInlineRuns` returns, field for field, what the internal parser returned for the existing inline fixtures.
- [ ] **Step 2:** Run them; expected: they fail to compile (`sourceTree` and `markdownInlineRuns` are undefined).
- [ ] **Step 3:** Implement. The block parser's nodes already carry `startOffset`; add the end offset when a node is closed, and the task box where a list item's first paragraph is finalised.
- [ ] **Step 4:** Run MetalUI's full suite as its `CLAUDE.md` states (`swift build --build-system native --build-tests && swift test --build-system native --no-parallel`). Expected: green, no existing pin moved.
- [ ] **Step 5:** Run the inventory and undocumented checks (`zsh docs/probes/closeout-inventory-check.sh`, `zsh docs/probes/closeout-undocumented.sh`); both print nothing.
- [ ] **Step 6:** Write the rulings, the record and the docs; open the MetalUI PR; merge when CI is green.
- [ ] **Step 7:** In Foil, set `METALUI_REF` in `ci.yml` to the merged commit and commit that.

---

### Task 4: The block model and inline text

**Files:**
- Create: `Sources/FoilCore/Inline.swift`, `Sources/FoilCore/Block.swift` (replacing the placeholder)
- Test: `Tests/FoilCoreTests/InlineTests.swift` (delete `ScaffoldTests.swift`)

**Interfaces:**
- Produces:

```swift
public struct InlineStyle: OptionSet, Hashable, Sendable {   // rawValue: UInt8
    public static let bold, italic, strikethrough, code: InlineStyle
}
public struct InlineRun: Hashable, Sendable {
    public var range: Range<Int>        // Character offsets into InlineText.string
    public var style: InlineStyle
    public var link: String?            // destination; nil for no link
}
public struct InlineText: Hashable, Sendable {
    public var string: String
    public private(set) var runs: [InlineRun]   // ascending, non-overlapping, never empty-ranged, never unstyled, neighbours with equal attributes merged
    public init(_ string: String = "", runs: [InlineRun] = [])
    public var count: Int                         // Characters
    public mutating func replace(_ range: Range<Int>, with text: InlineText)
    public func slice(_ range: Range<Int>) -> InlineText
    public mutating func setStyle(_ style: InlineStyle, on: Bool, in range: Range<Int>)
    public mutating func setLink(_ destination: String?, in range: Range<Int>)
    public func attributes(at offset: Int) -> (style: InlineStyle, link: String?)
    public static func + (a: InlineText, b: InlineText) -> InlineText
}

public struct BlockID: Hashable, Sendable { public init() }   // unique within the process; never written to a file
public enum BlockKind: Hashable, Sendable {
    case paragraph
    case heading(level: Int)            // 1...6
    case bullet
    case numbered
    case todo(checked: Bool)
    case quote
    case code(language: String?)
    case divider
    case image(alt: String, path: String)
    case raw                            // kept exactly; text.string is the source
}
public struct Block: Identifiable, Hashable, Sendable {
    public let id: BlockID
    public internal(set) var kind: BlockKind
    public internal(set) var text: InlineText
    public internal(set) var children: [Block]   // non-empty only under bullet, numbered, todo
    public init(kind: BlockKind, text: InlineText = InlineText(), children: [Block] = [])
}
extension BlockKind { public var holdsChildren: Bool; public var hasText: Bool }  // hasText is false for divider and image
```

- `Block` also holds, internally, `var source: Range<Int>?` and `var gapBefore: Range<Int>?` (byte ranges into the page's original bytes; nil for a new or rewritten block). Hashing and equality ignore both and `id`.
- Typing inside a run extends it; typing at a run's end extends it; typing at its start does not (`replace` with unstyled text at a run's lower bound inserts unstyled text).

- [ ] **Step 1:** Write the failing tests in `InlineTests`: `runsAreNormalised` (overlapping, adjacent-equal, empty and unstyled runs given to `init` come out merged and dropped); `replaceShiftsAndClipsRuns` (delete across a run boundary; insert inside, at the end and at the start of a bold run); `sliceAndPlusAreInverse` (`t.slice(0..<k) + t.slice(k..<t.count) == t` for every `k`, on `"a👨‍👩‍👧e\u{301}b"` with a bold run over the family emoji); `setStyleTogglesOnlyTheRange`; `equalityIgnoresIdsAndSource`.
- [ ] **Step 2:** Run `swift test --filter InlineTests`; expected: compile failure.
- [ ] **Step 3:** Implement both files.
- [ ] **Step 4:** Run `swift test --filter InlineTests`; expected: pass. Mutation: make `replace` extend a run on an insert at its lower bound; `replaceShiftsAndClipsRuns` fails.
- [ ] **Step 5:** Commit: `FoilCore: inline text and the block model`.

---

### Task 5: Front matter

**Files:**
- Create: `Sources/FoilCore/FrontMatter.swift`
- Test: `Tests/FoilCoreTests/FrontMatterTests.swift`

**Interfaces:**
- Produces:

```swift
public enum FrontMatterValue: Hashable, Sendable { case string(String), list([String]) }
public struct FrontMatter: Hashable, Sendable {
    /// Splits `bytes` into front matter and body. Returns nil front matter when the bytes do not open with a
    /// `---` line that a later `---` or `...` line closes.
    public static func split(_ bytes: [UInt8]) -> (frontMatter: FrontMatter?, bodyStart: Int)
    public init()
    public var keys: [String]                                  // in file order
    public subscript(key: String) -> FrontMatterValue? { get set }
    public var id: UUID? { get set }                           // the `id` key
    public var isEmpty: Bool
    /// The exact text, fences included; empty when `isEmpty`.
    public func bytes(lineEnding: LineEnding) -> [UInt8]
}
public enum LineEnding: Sendable { case lf, crlf }
```

- Read: `key: value` (plain, single-quoted or double-quoted scalar), `key: [a, b]`, and `key:` followed by `- a` lines. Any other line (nested maps, comments, multi-line scalars) belongs to no key and is kept as text.
- Write: setting a key that exists replaces only that key's lines; a new key is appended before the closing fence; setting nil removes the key's lines; every other byte is unchanged. A string is written plain unless it needs quoting (leading or trailing space, or any of `: # [ ] { } , & * ! | > ' " % @` or a leading `-`), then double-quoted.

- [ ] **Step 1:** Write the failing tests: `anUntouchedHeaderIsByteIdentical` (a header with comments, a nested map, CRLF and odd spacing); `settingOneKeyChangesOnlyItsLines`; `aNewKeyIsAppendedAndARemovedKeyLeavesNoGap`; `listsAreReadInBothForms`; `aDividerAtTheTopIsNotFrontMatter` (`"---\n\ntext\n"` and `"---\ntitle: x\n"` with no closing line both give nil and `bodyStart == 0`); `idRoundTripsAsAUUID`; `stringsThatNeedQuotesAreQuoted`; `anEmptyFrontMatterWritesNothing`.
- [ ] **Step 2:** Run `swift test --filter FrontMatterTests`; expected: compile failure.
- [ ] **Step 3:** Implement. Keep the header as its original lines plus, per recognised key, the line range it occupies.
- [ ] **Step 4:** Run; expected: pass. Mutation: accept an unterminated header; `aDividerAtTheTopIsNotFrontMatter` fails.
- [ ] **Step 5:** Commit: `FoilCore: front matter that keeps what it does not know`.

---

### Task 6: Reading a page

**Files:**
- Create: `Sources/FoilCore/Page.swift`, `Sources/FoilCore/PageReader.swift`
- Test: `Tests/FoilCoreTests/PageReaderTests.swift`

**Interfaces:**
- Consumes: `MarkdownDocument.sourceTree(parsing:)`, `markdownInlineRuns(_:)` (Task 3); `FrontMatter.split` (Task 5); `Block`, `InlineText` (Task 4).
- Produces:

```swift
public enum PageError: Error, Equatable { case notUTF8 }
public struct Page: Sendable {
    public init()                                   // empty page, LF
    public init(data: Data) throws                  // PageError.notUTF8
    public init(markdown: String)
    public var frontMatter: FrontMatter
    public internal(set) var blocks: [Block]
    public let lineEnding: LineEnding               // the first line terminator found; LF when none
    public func block(_ id: BlockID) -> Block?
    public var flattened: [(block: Block, depth: Int)]   // document order
}
```

- Mapping from the source tree:

| Source | Becomes |
|---|---|
| paragraph | `.paragraph`; but `.image` when the whole paragraph is one `![alt](path)`; but `.raw` when its first line opens an HTML block (`<` then a letter, `/`, `!` or `?`), a link reference or footnote definition (`[label]:`, `[^label]:`), or math (`$$`) |
| heading | `.heading(level:)` |
| code block | `.code(language:)`, text is the code |
| thematic break | `.divider` |
| table | `.raw` |
| block quote holding exactly one paragraph | `.quote` |
| any other block quote | `.raw` |
| list whose every item is one paragraph, optionally followed by one list that itself qualifies | one block per item: `.todo(checked:)` when the item has a task box, else `.numbered` or `.bullet`; the nested list's items are its `children` |
| any other list | one `.raw` block for the whole top-level list |

- A text block's `text` is built from `markdownInlineRuns` of the node's text: `string` is the runs' text joined, `runs` carry the styles. A `.raw` and a `.code` block have no runs.
- Each block's `source` is its own lines (for a list item: from the item's start to its nested list's start, or to the item's end); `gapBefore` is the bytes between the previous node's end and this one's start. The page keeps the body's original bytes. A leading byte-order mark is part of the first gap.

- [ ] **Step 1:** Write the failing tests: `eachKindIsRead` (one small document per row of the table above, asserting kinds, texts and children); `inlineStylesBecomeRuns` (`"a **b** *c* ~~d~~ `e` [f](g.md)"` gives string `a b c d e f` and five runs with the right ranges, styles and link); `nestedListsBecomeChildren` (three levels, mixed bullet, numbered and to-do); `aListItemHoldingCodeMakesTheWholeListRaw`; `rangesAndGapsTileTheBody` (for the documents above and for both fixture files once Task 8 adds them: front matter, gaps and sources concatenated in document order equal the input bytes); `invalidUTF8Throws` (`Data([0x61, 0xFF])`); `aByteOrderMarkIsKept`; `tabIndentedAndStarBulletListsAreRead`.
- [ ] **Step 2:** Run `swift test --filter PageReaderTests`; expected: compile failure.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run; expected: pass. Mutation: attribute a list item's nested list to the item's own `source`; `rangesAndGapsTileTheBody` fails.
- [ ] **Step 5:** Commit: `FoilCore: read a Markdown page into blocks`.

---

### Task 7: Writing inline Markdown

**Files:**
- Create: `Sources/FoilCore/InlineWriter.swift`
- Test: `Tests/FoilCoreTests/InlineWriterTests.swift`

**Interfaces:**
- Consumes: `InlineText` (Task 4), `markdownInlineRuns` (Task 3, in tests).
- Produces: `extension InlineText { public func markdown() -> String }`

- `**` for bold, `*` for italic, `~~` for strikethrough, backticks for code (a longer backtick fence when the text holds backticks, padded with a space when it starts or ends with one), `[text](destination)` for a link (the destination in `<…>` when it holds a space or a parenthesis).
- Characters that would start Markdown where none is meant are backslash-escaped: `\ * _ ~ [ ] <` and a backtick anywhere in unstyled text; and at the start of a line, `#`, `>`, `-`, `+`, a digit run followed by `.` or `)`, and `=`.
- Delimiters open and close in a fixed nesting order, link outermost, then bold, italic, strikethrough, with code innermost, so adjacent runs that share a style share one delimiter pair.

- [ ] **Step 1:** Write the failing tests: `eachStyleIsWritten`; `nestedAndAdjacentStylesShareDelimiters` (bold over `0..<5` and italic over `2..<5` writes `**ab*cde***`); `specialCharactersAreEscaped` (`"1. not a list"`, `"# not a heading"`, `"a*b_c"`, `` "tick ` tick" ``); `codeWithBackticksGetsALongerFence`; `writingThenParsingGivesTheSameText`: for 2,000 `InlineText` values generated from a fixed seed (strings over the alphabet `a b space * _ ~ [ ] ( ) \ # 1 . -` and backtick, random runs), `InlineText(runs: markdownInlineRuns(t.markdown()))` equals `t`.
- [ ] **Step 2:** Run `swift test --filter InlineWriterTests`; expected: compile failure.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run; expected: pass. Mutation: drop the escaping of `_`; `writingThenParsingGivesTheSameText` fails.
- [ ] **Step 5:** Commit: `FoilCore: write inline Markdown`.

If `writingThenParsingGivesTheSameText` finds a text the inline parser cannot be made to read back (whitespace at a delimiter's edge is the known hard case: `** b**` is not bold), move the offending whitespace outside the delimiters in the writer; if a case remains, report it rather than weakening the test.

---

### Task 8: Writing a page, and the round trip

**Files:**
- Create: `Sources/FoilCore/PageWriter.swift`, `Tests/FoilCoreTests/Fixtures/commonmark-0.31.2.json`, `Tests/FoilCoreTests/Fixtures/gfm-0.29.json`
- Modify: `THIRD-PARTY-NOTICES.md`
- Test: `Tests/FoilCoreTests/RoundTripTests.swift`

**Interfaces:**
- Consumes: everything above.
- Produces:

```swift
extension Page {
    public func data() -> Data
    public func markdown() -> String
    /// Marks every block as changed, so the next write is fully canonical. For tests and for "Normalise page".
    public mutating func forgetSource()
}
```

- Writing, per block in document order: an untouched block (`source != nil`) emits its `gapBefore` bytes then its `source` bytes. A changed block emits its gap, then its canonical lines indented for its depth.
- The gap of a changed or new block: its own `gapBefore` if it has one; otherwise the gap of the next sibling of the same list if any, else of the previous sibling of the same list, else one blank line (none before the first block of the page).
- A changed list item's marker: the bullet character, or the delimiter (`.` or `)`) and numbering habit, of the nearest untouched sibling; with none, `-`, and `1.` counting up. A numbering habit is "all the same number" when at least two untouched siblings carry the same number, else counting up from the previous sibling.
- A changed block's line terminator is the page's `lineEnding`. If the original body did not end with a terminator and the last block is untouched, none is added.
- Fixtures: `commonmark-0.31.2.json` is `https://spec.commonmark.org/0.31.2/spec.json`; `gfm-0.29.json` is the examples of `https://github.github.com/gfm/` (extract them from `spec.txt` in `github/cmark-gfm` at tag `0.29.0.gfm.13` with its `test/spec_tests.py --dump-tests`). Both go in `THIRD-PARTY-NOTICES.md` as CC BY-SA 4.0 test data.

- [ ] **Step 1:** Add the two fixture files and the notices entry.
- [ ] **Step 2:** Write the failing tests:
  - `anUntouchedPageIsByteIdentical`: for every example's `markdown` in both fixtures, `Page(markdown: s).markdown() == s`; and the same with every LF replaced by CRLF, and with the final terminator removed.
  - `theEmptyFileAndBlankFilesRoundTrip`: `""`, `"\n"`, `"\n\n\n"`, `"  \n"`.
  - `frontMatterAndBodyRoundTripTogether`.
  - `aFullyCanonicalWriteReadsBackAsTheSameBlocks`: for every example whose page has no `.raw` block, `forgetSource()`, write, read: the blocks are equal (kinds, texts, children).
  - `canonicalFormIsWhatTheSpecSays`: a hand-built page with one block of each kind writes exactly an expected literal string (headings as `#`, `-` bullets, `1.` `2.` `3.`, `- [ ]` and `- [x]`, `> ` quote, backtick fence with its language, `---` divider, `![alt](path)`, one blank line between blocks, nested items indented under their parent's text).
  - `readingAndWritingAreLinear`: a 5,000-block page and a 500-block page; `MarkdownParseStats.bytesScanned` for the read is at most 11 times larger, and the write appends to its output at most 11 times as many bytes.
- [ ] **Step 3:** Run `swift test --filter RoundTripTests`; expected: compile failure.
- [ ] **Step 4:** Implement `PageWriter.swift`.
- [ ] **Step 5:** Run; expected: pass. Mutations: write a blank line before every block regardless of `gapBefore` (`anUntouchedPageIsByteIdentical` fails); always write LF (`anUntouchedPageIsByteIdentical`'s CRLF arm stays green because untouched bytes are verbatim, so the mutation must be caught by Task 9's `aRewrittenBlockUsesThePagesLineEnding`; note that in the report).
- [ ] **Step 6:** Commit: `FoilCore: write a page; untouched blocks byte for byte`.

Any fixture example that cannot round-trip is a bug in the tiling (Task 6) or in Task 3's ranges, not a reason to skip the example. No example is excluded without the coordinator's agreement.

---

### Task 9: Editing a page

**Files:**
- Create: `Sources/FoilCore/PageEdits.swift`
- Test: `Tests/FoilCoreTests/PageEditsTests.swift`

**Interfaces:**
- Consumes: `Page`, `Block`, `InlineText`, the writer.
- Produces:

```swift
extension Page {
    public mutating func setText(_ text: InlineText, of id: BlockID)
    public mutating func setKind(_ kind: BlockKind, of id: BlockID)
    /// Splits at a Character offset. The first half keeps `id`; returns the new block, placed after it.
    @discardableResult public mutating func split(_ id: BlockID, at offset: Int) -> BlockID
    /// Joins the block into the one before it in document order. Returns that block and the offset of the seam,
    /// or nil when there is no block before it or that block has no text.
    @discardableResult public mutating func join(_ id: BlockID) -> (into: BlockID, offset: Int)?
    @discardableResult public mutating func indent(_ id: BlockID) -> Bool    // false when not possible
    @discardableResult public mutating func outdent(_ id: BlockID) -> Bool
    /// Moves the block and its children to follow `sibling` under `parent` (nil sibling: first; nil parent: top level).
    @discardableResult public mutating func move(_ id: BlockID, toParent parent: BlockID?, after sibling: BlockID?) -> Bool
    public mutating func insert(_ block: Block, toParent parent: BlockID?, after sibling: BlockID?)
    public mutating func remove(_ id: BlockID)
}
```

- `split`: a `.bullet`, `.numbered` or `.todo` gives a new block of the same kind (`.todo(checked: false)`); the first half keeps the children when the split is at the end of the text, otherwise the new block takes them. Every other kind gives a `.paragraph`. A split at offset 0 leaves an empty first block of the original kind.
- `join`: the joined block's children become the surviving block's last children when it holds children, otherwise they follow it as siblings at its depth.
- `indent`: only a list-kind block whose previous sibling is a list-kind block; it becomes that sibling's last child. `outdent`: only a child; it follows its parent, and its later siblings become its children.
- `move` and `insert` refuse (return false, or precondition for `insert`) a parent that does not hold children, and a move into the block's own subtree.
- What forgets its source, from the spec: a block whose text, styles, kind, depth or list marker changes, including one that was split or joined; and every descendant of a block whose depth changed. A `move` that keeps the depth keeps `source` and takes the gap rule of Task 8 for its new place. `remove` deletes the block's lines and its gap.

- [ ] **Step 1:** Write the failing tests. Each builds a page from a literal string, applies one operation, and compares `markdown()` with a literal string:
  - `editingOneBlockChangesOnlyItsLines`: a page of a `*`-bullet list, a setext heading, an indented code block and odd blank-line spacing; `setText` on the second paragraph; every other line is identical and in place.
  - `aRewrittenListItemCopiesItsList` (`*` bullets stay `*`; a `1.`-throughout list stays so; a `1)` list keeps `)`).
  - `aNewItemInATightListStaysTightAndInALooseListStaysLoose`.
  - `splitFollowsTheKindRules` (one arm per rule above, including the split inside a bold run on `"a👨‍👩‍👧**bc**"` leaving both halves bold).
  - `joinPutsTheSeamWhereTheTextsMeet` and `joinMovesChildren`.
  - `indentAndOutdentRewriteTheSubtreeOnly`: indenting an item with two children rewrites those three items' lines and no others.
  - `aMoveAtTheSameDepthKeepsTheBlocksBytes`.
  - `removeLeavesNoStrayBlankLine`.
  - `aRewrittenBlockUsesThePagesLineEnding` (a CRLF page).
  - `operationsOnUnknownIdsDoNothing`.
  - `anyEditSequenceWritesAPageThatReadsBackEqual`: 500 random operation sequences from a fixed seed over a mixed page; after each sequence, `Page(markdown: page.markdown()).blocks == page.blocks`.
- [ ] **Step 2:** Run `swift test --filter PageEditsTests`; expected: compile failure.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the whole suite, `swift test`; expected: pass. Mutations: keep `source` on `setText` (`editingOneBlockChangesOnlyItsLines` fails, the old text is written); do not forget descendants' source on `indent` (`indentAndOutdentRewriteTheSubtreeOnly` fails).
- [ ] **Step 5:** `swiftlint lint --strict`; commit: `FoilCore: the page editing operations`.

---

## Order and parallel lanes

Task 1 first. Then three lanes at once: Task 2 (spike); Task 3 (MetalUI); Tasks 4 and 5 (which need neither). Tasks 6 to 9 follow in order once Task 3 has merged into MetalUI and Tasks 4 and 5 into Foil.

## Done when

- `swift build && swift test && swiftlint lint --strict` is clean in `~/Developer/Foil` on `main`.
- `docs/spikes/2026-11-28-block-stack-findings.md` is on `main`.
- MetalUI's `feat/markdown-source-tree` is merged with its record and rulings.
- The coordinator has reviewed each task's diff and its named mutation.
