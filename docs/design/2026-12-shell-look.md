# Foil shell: the look

Approved by the user on 2026-12-05: direction C, "Workspace" (Notion-like), and the round 2 screens. Tasks 9 to 12 of the phase 2 plan build to this list. The mockups are `foil-shell.sketch` (page "Round 1: directions", row C, and page "Round 2: Workspace screens"), with PNG exports in `png/`. `gen.py` regenerates the Sketch file from `spec.md` and `spec-round2.md`, which hold every measurement.

Sizes are points. Where a value has a light and a dark form, light comes first.

## Colours

| Token | Light | Dark |
|---|---|---|
| Sidebar | `#F7F6F3` | `#202020` |
| Editor background | `#FFFFFF` | `#191919` |
| Text | `#37352F` | `#E6E6E5` |
| Secondary text | `#91918E` | `#9B9B9B` |
| Accent | `#2383E2` | `#529CCA` |
| Hover and selection fill | `#00000008` | `#FFFFFF0E` |
| Hairline | `#0000000F` | `#FFFFFF14` |
| Search highlight | `#FFD86A66` | `#8A6D1A99` |

Light or dark follows the system appearance.

## Vault window

- **Sidebar**, 252 wide, full height, no separator line:
  - a vault switcher row: a 22 pt rounded square in the accent with the vault's initial in white, the vault name at 14 semibold, then ▾;
  - three quick actions, each with a glyph: Search, Quick open (⌘P shown on the right in secondary text), New page;
  - sections Favourites, Recents and Pages, headers 12 semibold secondary;
  - rows 28 tall, 14 pt text, 16 pt indent per level, a chevron slot on every row (▾ open, ▸ closed, empty for a leaf), folder and page glyphs;
  - the selected row: a radius 4 rounded rectangle in the selection fill, text semibold.
- **Top bar**, 44 tall over the editor area, no separator: back ‹ and forward ›, the breadcrumb at 14 pt (last segment in the text colour, the rest secondary), and on the right "Edited 2m ago" at 13 pt secondary and a favourite star (filled with the accent when the page is a favourite).
- **Page column**, centred, 708 wide, starting 96 below the window top. Title 40 bold, H2 24 semibold, body 16 on a 24 line, 6 between blocks. Checked to-dos are struck through in secondary; checkboxes are 16 pt radius 4 squares, filled with the accent when checked.

## Quick open (⌘P)

- A dim layer over the whole window: `#0000004D` / `#00000080`.
- A panel 600 wide, centred, its top 96 below the window top, radius 10, fill `#FFFFFF` / `#252525`, 1 pt hairline border, shadow y 12 blur 40.
- A 52 tall field (magnifier, 17 pt text), a hairline, rows 36 tall (page glyph, title at 14 with matched letters semibold, path right-aligned at 13 secondary), the selected row a radius 6 accent fill at 14 %, 6 in from the panel edges.
- A 34 tall footer: "↑↓ to move   ↵ to open   esc to close", 12 pt secondary.
- Matching is accent-insensitive and by subsequence ("lau" finds "Pasta à la puttanesca").

## Search pane (⌘⇧F)

- Replaces the quick actions and the tree in the sidebar; the vault switcher stays.
- A 228 × 32 field, radius 6, in the selection fill, with a 2 pt accent ring while focused and a round ✕ clear button.
- "N results" at 12 secondary, then result rows: the title at 14 semibold, the matching line at 13 secondary with the match word in the text colour, semibold, on the search highlight.
- The open page highlights the same word.

## Conflict notice

- Under the top bar, 12 below it, 24 side margins, radius 8; 44 tall when the text fits on one line, 60 when it wraps to two (line height 20). Fill `#FFF6E0` / `#3A3015`, border `#F2C94C80` / `#F2C94C55`, a warning triangle `#D99A00` / `#F2C94C`.
- Text at 14: "This page changed on disk while you were editing. Your version was saved as “<page> (conflict <stamp>)”."
- Buttons on the right: "Open your version" (bordered, 28 tall, radius 6, 13 pt) and "Dismiss" (text only, secondary).
- The page column moves down by the notice; the page shows the version on disk.

## Welcome window

- 760 × 480, no sidebar, the editor background.
- Left column: a 64 pt app mark (accent square, radius 14, white "F"), "Foil" at 32 bold, "Notes you own, as plain Markdown files." at 15 secondary, then an "Open Vault…" button (36 tall, radius 8, accent fill, white 14 semibold) and under it, at 12 secondary: "Pick any folder of Markdown files, or an empty folder to start fresh."
- Right column, in the sidebar colour, radius 10: "Recent vaults" at 12 semibold secondary, rows 48 tall with a folder glyph, the name at 14 and the path at 12 secondary, truncated with an ellipsis.

## Fonts

The system font (SF Pro). The mockups were drawn in Helvetica Neue because the generator could not embed SF Pro; build with the system font.
