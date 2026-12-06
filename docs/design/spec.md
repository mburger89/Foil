# Foil shell mockups: round 1 (three directions)

This round lets the user choose a direction. It has six artboards: three directions, each drawn in light and dark. The detail screens come in round 2, after the user picks: quick open, search pane, conflict notice and welcome window.

## Canvas layout
- One Sketch page named "Round 1: directions".
- At the top of the canvas, a 32 pt bold title: "Foil: pick a direction". Under it, a 15 pt grey line: "Each window shows the same vault and page. Light on the left, dark on the right."
- Three rows, one per direction, with light on the left and dark on the right.
  - Gaps are 160 pt between artboards and 200 pt between rows.
  - Above each row, on the canvas: a 24 pt bold direction name, then its one-line description at 14 pt.
- Every artboard is 1280 × 800 and named, for example, "A Paper: light".

## The window (all six)
- A 1280 × 800 window with 10 pt rounded corners and a hairline border (light: #00000026, dark: #FFFFFF26).
- Traffic lights sit at the top left: 12 pt circles at x = 20, 40, 60 and y = 20, filled #FF5F57, #FEBC2E and #28C840.
- Fonts: SF Pro (Display for 20 pt and up, Text below) if installed, otherwise Helvetica Neue. Sizes are in points.

## Shared content (identical in every artboard)

### The sidebar tree
The vault is named "Notes".
- **Favourites**: Launch plan; Reading list
- **Recents**: Launch plan; Weekly review; Groceries
- **Pages**: indent 16 pt per level; ▾ means expanded, ▸ collapsed; a leaf page has no chevron but keeps its slot.
  - Inbox
  - ▾ Projects (a folder)
    - ▾ Foil
      - **Launch plan**, the selected row
      - Design notes
    - Garden
  - ▾ Recipes
    - Sourdough
    - Weeknight pasta
  - ▸ Work
  - Reading list
  - ▸ Archive (a folder)

Folders show a small folder glyph and pages a small page glyph. Glyphs are 14 pt, drawn as simple shapes or characters.

### The page
- Breadcrumb: Projects / Foil / Launch plan
- Title: **Launch plan**
- Body, in order:
  1. A paragraph: "Ship the vault and the shell by the end of the month, then start on the block editor."
  2. A heading (H2): "This week"
  3. To-dos:
     - ☑ "Vendor SQLite with full-text search", checked and struck through grey
     - ☑ "Page names and the page tree", checked and struck through grey
     - ☐ "Autosave and conflict handling"
     - ☐ "Quick open (⌘P)"
  4. A heading (H2): "Notes"
  5. Bullets:
     - "Pages are plain .md files, so any Markdown app can open them."
     - "The search index lives outside the vault and can be rebuilt at any time."
  6. A quote, with a 3 pt bar on the left in the accent colour at 60 %: "Nothing is ever overwritten silently."

The checkboxes are 16 pt rounded squares (radius 4). Checked ones are filled with the accent and carry a white check. Unchecked ones have a 1.5 pt grey border.

## Direction A: Paper
One-line description: "Dropbox Paper's calm page: a quiet sidebar, a wide-margined centred column, almost no chrome."

- **Light colours:**
  - window background #FFFFFF
  - sidebar #FAFAF9, separated by a hairline #0000000F
  - text #1F1F1F, secondary text #8A8A8A
  - accent #2F6FEB
- **Dark colours:**
  - window background #1A1A1A
  - sidebar #202020, separated by a hairline #FFFFFF0F
  - text #E8E8E8, secondary text #8C8C8C
  - accent #5B8CFF
- **Sidebar:** 248 pt wide.
  - On the traffic-light line, at the right of the sidebar: back ‹ and forward › glyphs, and a search magnifier, all 16 pt and secondary-coloured.
  - Below that, the vault name "Notes" at 13 pt semibold, then the sections.
  - Section headers are 11 pt secondary text, sentence case.
  - Rows are 28 pt high with 13 pt text.
  - The selected row has a rounded rectangle (radius 6) filled with the accent at 12 %, with its text in the accent colour.
- **Editor:** no toolbar.
  - The breadcrumb sits at the top left of the editor area, at y = 16, in 12 pt secondary text.
  - The page column is centred at 660 pt wide and starts 120 pt from the top.
  - Title 40 pt bold. H2 22 pt semibold. Body 16 pt with 26 pt line height. 14 pt between blocks.

## Direction B: Notes
One-line description: "A native Mac notes app: a full-height sidebar with sections, a toolbar with search, the page aligned left."

- **Light colours:**
  - sidebar #ECEAE7, with no separator line (its colour is the edge)
  - editor background #FFFFFF
  - text #1D1D1F, secondary text #86868B
  - accent #D99A00, warm amber
- **Dark colours:**
  - sidebar #2A2928
  - editor background #1E1E1E
  - text #F2F2F2, secondary text #98989D
  - accent #FFB938
- **Sidebar:** 268 pt wide.
  - Sections start 52 pt from the top.
  - Section headers are 11 pt semibold uppercase in secondary text, with 0.5 pt letter spacing.
  - Rows are 30 pt high with 13 pt text.
  - The selected row has a rounded rectangle (radius 6) filled solid with the accent at 85 %, with white text.
- **Toolbar:** 52 pt high, across the editor area only, in the editor's background colour, with a hairline (#0000001A in light, #FFFFFF1A in dark) below it.
  - At its left: back ‹ and forward › as 28 pt square borderless buttons.
  - Then the breadcrumb at 13 pt.
  - At its right: a search field, 220 × 28, radius 7, filled #0000000D in light and #FFFFFF14 in dark, holding a magnifier and the placeholder "Search" at 13 pt.
- **Editor:** the page is aligned left with 56 pt padding and is at most 720 pt wide.
  - Title 28 pt bold. H2 19 pt semibold. Body 15 pt with 22 pt line height. 10 pt between blocks.
  - A 12 pt secondary line under the title: "Edited 2 minutes ago".

## Direction C: Workspace
One-line description: "Notion's workspace: a vault switcher and quick actions in the sidebar, a top bar with the breadcrumb, a centred page."

- **Light colours:**
  - sidebar #F7F6F3
  - editor background #FFFFFF
  - text #37352F, secondary text #91918E
  - accent #2383E2
  - hover and selection fill #00000008, selected text in the full text colour
- **Dark colours:**
  - sidebar #202020
  - editor background #191919
  - text #E6E6E5, secondary text #9B9B9B
  - accent #529CCA
  - selection fill #FFFFFF0E
- **Sidebar:** 252 pt wide.
  - At the top, below the traffic lights, a vault switcher row: a 22 pt rounded square in the accent colour holding a white "N", then "Notes" at 14 pt semibold, then ▾.
  - Next, three quick-action rows, each with a glyph: "Search", "Quick open" (with ⌘P on the right in secondary text) and "New page".
  - Then the sections. Headers are 12 pt semibold in secondary text.
  - Rows are 28 pt high with 14 pt text. The selected row has a rounded rectangle (radius 4) in the selection fill, with semibold text.
- **Top bar:** 44 pt high, across the editor area, with no separator.
  - At its left: back ‹ and forward ›, then the breadcrumb at 14 pt, with the last segment in the text colour.
  - At its right: "Edited 2m ago" at 13 pt in secondary text, then a ☆ favourite star (filled with the accent, because Launch plan is a favourite).
- **Editor:** the page column is centred at 708 pt wide and starts 96 pt from the top.
  - Title 40 pt bold. H2 24 pt semibold. Body 16 pt with 24 pt line height. 6 pt between blocks.
