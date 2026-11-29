# Foil: design

A local-first notes and productivity app built on MetalUI. 2026-11-28. Approved by the user 2026-11-28. The name Foil is the user's choice (a web search on 2026-11-28 found no notes app of that name). Decisions the user made are marked **(user)**; the coordinator's are marked **(call)** and are open to correction.

## Intent

Two reasons, equal weight.

1. **The user's need.** The user wrote in Dropbox Paper until Dropbox ended it, and now uses Apple Notes. They want Paper's clean writing surface back, with the building blocks they have seen in Notion, and a kanban board, which they used heavily at work. Because Paper was taken away from them, the notes must be plain files they own.
2. **Testing MetalUI for real.** Foil is a peer app, like Alloy, MetalFlow, MetalCreator and Sift. Its job is also to find MetalUI's gaps and fix them in MetalUI. It pushes: styled text that can be edited, selection across several fields, focus moving between rows of a lazy list, drag to reorder, and daily use on Linux and Windows.

## The whole shape, and the order

Four projects, built in this order **(user agreed the order of 1 to 3; 4 is a call)**. This document designs part 1 in detail and fixes only what parts 2 to 4 need from it. Each later part gets its own design.

1. **Editor and pages.** A block editor, a sidebar of nested pages, search, links between pages.
2. **Kanban boards.** A board is a folder of card pages.
3. **Databases.** The same folder of pages shown as a table, with custom properties, sort and filter.
4. **Sync polish.** Conflict handling and cloud-folder edge cases.

Dropped from the original idea: Wrike's Gantt and timeline views **(user)**.

## Goals for part 1

### The editor

- **Paper/Notion-style live Markdown (user).** Typing `# `, `- `, `1. `, `[] `, `> `, three backticks or `---` at the start of a block turns it into a heading, bullet, numbered item, to-do, quote, code block or divider. Typing `**bold**`, `*italic*`, `~~strike~~` or `` `code` `` styles the text. The symbols disappear for good; they are typing shortcuts, not visible syntax.
- **A page is a stack of blocks (user: approach A).** Each text block is its own editable field in a lazy vertical list; other blocks (image, divider, later a board or table) are ordinary views in the same list.
- **Block types in part 1:** paragraph, heading (levels 1 to 6), bulleted item, numbered item, to-do item with a checkbox, quote, code block with a language label, divider, image. Lists nest with Tab and Shift-Tab. **(call)** Code blocks are plain monospaced text in part 1; syntax highlighting comes later.
- **Inline styles in part 1:** bold, italic, strikethrough, inline code, link, link to another page. Also by ⌘B, ⌘I, ⌘K (Ctrl off Apple platforms).
- **It must feel like one document, not a form:**
  - Return splits a block. In a list it continues the list; on an empty list item it ends the list.
  - Backspace at the start of a block removes its type first, then joins it to the block above.
  - Up and Down move between blocks and keep the caret's horizontal position.
  - Text can be selected across blocks by dragging or with Shift and the arrow keys. Typing replaces the selection, Delete removes it and joins the ends, and Copy puts Markdown and plain text on the clipboard.
  - Paste of Markdown or plain text becomes blocks.
  - One undo history for the page covers typing and structural changes (split, join, move, change type) **(call)**.
- **Block handle.** Hovering a block shows a handle beside it. Dragging it moves the block (and its nested children) with an insertion line; clicking it opens a menu: turn into, duplicate, delete.
- **Slash menu.** Typing `/` opens a menu at the caret to insert a block or change the current one, filtered as the user types, driven by the arrow keys and Return.
- **Images.** Dropped or pasted images are copied into the vault and shown in the page, decoded off the main thread.
- **Constructs the editor does not understand** (HTML blocks, footnotes, link reference definitions, math, and in part 1 tables) are kept exactly and shown as a "raw Markdown" block: the source in a monospaced field the user can edit as text. A table is also drawn rendered above its source, read-only, until part 3 makes it editable **(call)**.

### Pages and the vault

- **A vault is a folder the user picks (user: plain files).** Every page is a UTF-8 `.md` file in it. Foil can open several vaults, one per window.
- **The file name is the page title (call).** The editor shows the title as a large field at the top of the page; editing it renames the file. The file body does not repeat the title as a heading.
- **Nested pages (call).** The sidebar tree mirrors the folder tree. A page with child pages is `Name.md` beside a folder `Name/` holding the children. A plain folder with no same-named file is shown as a folder.
- **A small header for what Markdown cannot say (user agreed the idea; the format is a call).** YAML front matter between `---` lines at the top of the file. Part 1 writes only `id` (a UUID, so links can be repaired after a rename made outside Foil) and reads and preserves every other key exactly. Foil writes front matter only when a page needs it; a page with no links to it and no properties has none.
- **Links between pages (call)** are ordinary relative Markdown links, `[Title](../Other.md)`, so they work in any Markdown app. Foil rewrites them when it renames or moves a page, and repairs them by `id` when the move happened outside Foil. Each page lists its backlinks at the bottom.
- **Images and attachments (call)** go in an `assets/` folder beside the page and are referenced with relative `![](assets/…)` links.
- **Autosave.** A page saves about one second after the last edit, when focus leaves it and at quit, by writing a temporary file and renaming it over the original.
- **Changes made outside Foil** (another editor, a sync client) are noticed by watching the vault. An open page with no unsaved edits reloads in place and keeps the caret where it can. If both sides changed, Foil keeps both: the user's version is saved as `Name (conflict YYYY-MM-DD HHMM).md` and the user is told. Nothing is ever overwritten silently.
- **Delete** moves the file to the system Trash where there is one, otherwise to `.trash/` in the vault **(call)**.
- **Search.** Quick open by title (⌘P) and full-text search across the vault (⌘⇧F) with the matching line shown; results in under 50 ms on a 10,000-page vault **(call)**.
- **The index is disposable (user agreed SQLite as an index only).** A SQLite database (titles, links, front matter, full text with FTS5) that can be deleted and rebuilt from the files at any time. **(call)** It lives outside the vault, in the app's local data folder keyed by the vault's path, because a SQLite file inside a synced folder can be corrupted by the sync client. The vault holds only the user's files.

### The app shell

- One window per vault: sidebar (page tree, favourites, recents), the editor, back and forward. New page, rename, move by dragging in the tree, delete.
- Standard menus and keyboard shortcuts on each platform; light and dark.
- **(call)** Tabs, split panes and a command palette are not in part 1.

### Platforms and sync

- **macOS, Linux and Windows (call)**, macOS first; the other two build and run tests in CI from the first commit, as Sift does.
- **Sync is whatever syncs the folder (user: iCloud on macOS).** Put the vault in iCloud Drive, Dropbox or Syncthing. Part 1 only promises not to lose data when files change underneath it; part 4 handles cloud-specific cases such as iCloud files that are not downloaded yet.

### Budgets (call)

- Typing cost does not depend on the length of the page: a keystroke in a 5,000-block page costs what it costs in a 50-block page, pinned by a test on element requests and allocations.
- Scrolling a 5,000-block page drops no frames at 120 Hz in a release build.
- A 10,000-page vault with a warm index shows its first frame within 300 ms of launch; a cold index is built in the background and the app is usable while it builds.
- The time budgets (search, first frame, frame rate) are for a warm index in a release build on the user's Mac. CI on all three platforms pins counts (element requests, allocations), not times.

## Non-goals

- Collaboration, accounts, comments from other people, a server.
- **A phone app.** MetalUI does not run on iOS (a product boundary of the framework). On a phone the notes are readable and editable as plain Markdown in the Files app or any Markdown app, but there is no Foil for iPhone. This is a real change from Apple Notes.
- Gantt, timeline and calendar views.
- Encryption, plugins, a web clipper, AI features.
- Toggles, callouts, columns and other Notion blocks that have no plain Markdown form. They can come later, each with a decision on how it is written in the file.
- Daily notes and templates (likely early follow-ups, not part 1).

## Anti-goals

Foil has failed, even if it works, if any of these is true:

- **Notes only Foil can read.** A page opened in another Markdown app must read cleanly.
- **Foil changes bytes the user did not edit.** Opening and saving an untouched page writes the identical file. Editing one block changes only that block's lines. See "Round trip" below.
- **Data is lost** to a conflict, a crash during save, or a construct Foil does not understand.
- **Typing gets slower as a page grows.**
- **A MetalUI gap is worked around in Foil** instead of fixed in MetalUI.

## Constraints

- Built on MetalUI, in its own repository at `~/Developer/Foil`, with lane worktrees under `~/Developer/worktrees/Foil/`, as for Sift. Scaffolded with `metalui new --cross-platform`. Swift 6 language mode.
- SwiftUI is MetalUI's design authority, so new MetalUI API follows SwiftUI's where SwiftUI has one.
- SQLite is vendored as a C target, as Sift does, with FTS5 enabled.
- No other third-party dependency without the user's agreement.
- Opus plans and reviews; Sonnet agents implement. Each MetalUI gap is designed, ruled and recorded in MetalUI under MetalUI's own rules, not here.

## Approaches considered

For the editor, the part that decides everything else:

- **A. One editable field per block, stacked in a lazy list (chosen by the user).** Matches the block model and Notion's behaviour. Embedding any view as a block is trivial, drag to reorder is natural, and long pages stay cheap because only visible blocks exist. The cost is making many fields feel like one document: keys that cross blocks and selection that spans them.
- **B. One rich-text editor for the whole page.** Typing and selection are right from the start, but it needs a large new MetalUI text view, and live views (a board, a table) inside a run of text are awkward.
- **C. MetalUI's code editor with the Markdown symbols hidden.** Fastest to a demo, but it is the Typora style the user did not choose, the code editor is monospaced and does not wrap, and embedded blocks fight it.

For what "live Markdown" means, the user chose **Paper/Notion style** (symbols vanish, the page is blocks) over **Typora/Obsidian style** (the file's syntax hides and reappears under the caret), and asked that pages still be plain Markdown files.

## How it works

### Modules (call)

| Module | Holds | Depends on |
|---|---|---|
| `FoilCore` | Block model, inline runs, Markdown reading and writing, front matter | `MetalUIMarkdown` only |
| `FoilVault` | Files, watching, autosave, conflicts, the SQLite index and search | `FoilCore`, SQLite |
| `FoilEditor` | The block editor view and its document controller | `FoilCore`, `MetalUI` |
| `FoilApp` + executable | Shell: windows, sidebar, menus, search UI | all of the above |

`FoilCore` and `FoilVault` have no UI and are tested without a window.

### The model

- A page is a tree of blocks. A block has a stable id (for the life of the open document), a kind, for text kinds a string with style runs, and children (nested list items, the contents of a quote).
- The editor shows the tree flattened to rows with a depth.
- The document controller is the single owner of the page's text, selection and undo history. Fields are controlled: they display what the controller gives them and report edits to it. A field's own private undo is not used.
- The selection is one value for the page: an anchor and a head, each a block id and an offset. When both are in one block, that block's field has the keyboard focus. When they are in different blocks, the editor itself holds the focus and handles typing, deletion and copy.

### Round trip

- Each block remembers the exact source lines it was parsed from.
- Saving writes the remembered lines for every block the user did not change, and freshly written canonical Markdown for the ones they did. Canonical form: `-` bullets, `1.` numbering that counts up, `**` bold, `*` italic, fenced code with backticks, one blank line between blocks.
- Line endings and the trailing newline are kept as found.
- Front matter keys Foil does not know are kept as text, in order.
- **What counts as changed (call).** A block is rewritten when its text, styles, kind, depth or list marker changes, which includes a block that was split, joined, moved to another depth or retyped. Children of a block whose depth changed are rewritten too, because their indentation changes. Moving a block without changing its depth moves its remembered lines unchanged.
- **A rewritten block copies its neighbours (call).** A rewritten list item takes the bullet character, and the numbering habit (counting up, or `1.` throughout), of the list it sits in; canonical form applies only where there is nothing to copy.
- **Blank lines between blocks are kept as found (call).** The canonical single blank line is used only for a gap that did not exist before.

### Undo (call)

- One history per open page. Typing is grouped into steps by word and by pause; a paste, a block move, a split, a join and a change of type are one step each.
- The history survives saving. It is cleared when the page is reloaded because the file changed outside Foil.
- Renaming, moving and deleting pages are not in a page's history.
- When the user leaves a page, its caret and scroll position are kept for the session, and its undo history is kept for the ten most recently visited pages.

### Names, links and ids (call)

- A title may not contain `/ \ : * ? " < > |`, a leading or trailing space or dot, or a name Windows reserves, on any platform, so a vault works everywhere. A new or renamed page whose name is taken gets a number added ("Notes 2").
- A link is resolved by its path. The `id` is used only to repair a link whose path no longer exists.
- If two files carry the same `id` (a file copied outside Foil), the one the index saw first keeps it; the other is given a new `id` the next time Foil saves it, and links are not repaired to it by `id` until then.

### What part 1 needs from MetalUI

These are requirements, not API. Each becomes a MetalUI spec with its own rulings, most blocking first.

1. **Styled text in an editable field.** A field that grows with its text, wraps, and shows per-range bold, italic, strikethrough, monospace, colour and link styles while being edited. Today `TextField` and `TextEditor` are plain (`TM-H`). SwiftUI's own rich `TextEditor` over an `AttributedString` (macOS 26) is the shape to check first.
2. **Caret geometry.** The caret's rectangle, whether it is on the field's first or last visual line, and the text offset nearest a point or an x position; and an overlay anchored at the caret (the slash menu). Today this is public only on `CodeView`.
3. **Selection across fields.** A field draws a selection range the app gives it; a drag that starts in one field continues over its neighbours and reports offsets in each; and a container can receive text input, including input-method composition, while the selection spans blocks.
4. **Focus between rows.** Focus can be given to a row created in the same update, with the caret placed, with no frame in which the caret is missing; and what happens to focus when the focused row scrolls out of a lazy list is defined and tested.
5. **Markdown model.** `MetalUIMarkdown` reports each block's source range, reads to-do items, and exposes its inline parse as values. Writing Markdown stays in Foil.

Not MetalUI's job: file watching (Foil's own, per platform, with polling as the fallback), the page-level undo history, and the insertion line while dragging (drawn by Foil from the existing drop API).

### What parts 2 to 4 need part 1 to get right

- **A card is a page (user's description of a card: the task, an optional description, a priority, comments).** Its status and priority are front-matter keys; its comments are dated entries in the body. So part 1's front matter must preserve unknown keys and the index must store front matter.
- **A board or database is a folder page** whose front matter names the view and its columns. So part 1's nested-page layout (`Name.md` beside `Name/`) is the layout boards will use.
- **A board or table shown inside a page** will be a block. So part 1's block list must accept blocks that are arbitrary views.

## Order of work in part 1 (call)

1. **A throwaway spike:** a stack of today's plain growing `TextField`s with Return, Backspace and arrow keys crossing blocks. It gets no tests and is not kept. Its purpose is to learn exactly where focus, caret and key handling fall short before the MetalUI specs are written.
2. **`FoilCore`:** the model and the Markdown round trip, tested against the CommonMark and GFM example sets. Needs MetalUI item 5.
3. **`FoilVault` and the shell:** open a vault, tree, autosave, watching, conflicts, index, search, with a plain-text editor as a stand-in.
4. **MetalUI items 1, 2 and 4, then the block editor** on them: block types, shortcuts, splitting and joining, the handle, the slash menu, images, page undo.
5. **MetalUI item 3, then selection across blocks,** copy and paste.
6. **Links, backlinks, packaging** for the three platforms.

Steps 2 and 3 do not wait on the MetalUI editor work and run beside it.

**The risk this order accepts (call).** The block editor waits on four MetalUI features, the first of them (styled editable text) large. Until step 4 lands, Foil is usable only as a plain-text Markdown editor over the vault, with the tree, autosave and search working. There is no fallback editor design: MetalUI is ours to change, its parser included, and the gaps are fixed there by the MetalUI session under its rules. The spike in step 1 exists to find out early if any of the four is harder than it looks.

## Testing

- **Round trip:** every CommonMark and GFM example, parsed and saved untouched, is byte-identical; editing one block changes only its lines.
- **Editor behaviour:** headless, through `MetalUITesting`, by sending keys and reading the model and the saved file.
- **Cost pins:** element requests and allocations for an idle frame and a keystroke on a long page; the same keystroke on a short page costs the same.
- **Vault:** conflict and crash-during-save cases against a temporary folder; the index rebuilt from files equals the index kept up to date.
- Every test is shown to fail when its cause is reverted, as MetalUI's practice requires.

## Left to the builder

- The index's schema, and how the watcher is implemented on each platform.
- The exact subset of YAML read in front matter (scalars and lists are enough; anything else is kept as text).
- How the selection across blocks is drawn and how the editor's key handling is organised, within the MetalUI specs.
- The visual design (type sizes, spacing, sidebar, handle). The user decides the look; mockups come before the shell is built.
