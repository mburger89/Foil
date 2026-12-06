# Foil shell mockups: round 2 (direction C, Workspace)

The user chose direction C. Round 2 draws the remaining screens in C's style: its colours, fonts, sidebar, top bar and page column, all exactly as in round 1. It has four screens, each in light and dark, so eight artboards.

## Canvas
- Add a second Sketch page to the same document, named "Round 2: Workspace screens". Keep round 1's page unchanged.
- Put a 32 pt bold title at the top: "Foil: Workspace screens". Under it, in 15 pt grey: "Quick open, search, a conflict, and the welcome window. Light on the left, dark on the right."
- Lay out one row per screen, light on the left and dark on the right, with round 1's gaps. Put the screen's name above each row in 24 pt bold, with a 14 pt line describing it.
- Name the artboards like "Quick open: light".

## 1. Quick open (⌘P), 1280 × 800
- Draw the round-1 C main window underneath, unchanged, and cover the whole window with a dim layer: #0000004D in light, #00000080 in dark.
- Centre a panel horizontally, 600 wide, its top 96 pt below the window top.
  - Corner radius 10. Fill #FFFFFF in light and #252525 in dark.
  - Shadow: y 12, blur 40, #0000002E in light and #00000080 in dark.
  - Border: 1 pt, #0000000F in light and #FFFFFF14 in dark.
- Field row, 52 pt tall:
  - a magnifier glyph in secondary colour, 16 pt from the left;
  - the typed text "lau" at 17 pt in the text colour, followed by a 2 × 20 accent caret;
  - a hairline below it, #0000000F in light and #FFFFFF14 in dark.
- Results, 36 pt rows with 8 pt padding at the top and bottom. Each row has a page glyph, then the title at 14 pt with the matched letters in semibold and the rest regular, then the path right-aligned at 13 pt in secondary colour:
  1. **Lau**nch plan, path "Projects / Foil". This row is selected: a rounded rect with radius 6, 6 pt in from the panel edges, filled with the accent at 14 %.
  2. **Lau**ndry routine, path "Home".
  3. **Lau**ren 1:1, path "Work".
  4. Pasta à **l**a p**u**ttanesca, path "Recipes". Bold the "l" of "la", the "a" of "la" and the "u" of "puttanesca". This row shows accent-insensitive subsequence matching.
- Footer, 34 pt tall, with a hairline above it: centred 12 pt secondary text, "↑↓ to move   ↵ to open   esc to close".

## 2. Search pane (⌘⇧F), 1280 × 800
- The sidebar keeps the traffic lights and the vault switcher row. Below them, the quick actions and tree are replaced by a search pane:
  - **Field.** 228 × 32, 12 pt from the sidebar's left edge, radius 6. Fill #00000008 in light and #FFFFFF0E in dark, with a 2 pt accent ring because it is focused. It holds a magnifier, the query "conflict" at 14 pt, and a small circular ✕ clear button on the right.
  - **Count.** "4 results" at 12 pt in secondary colour.
  - **Result rows**, 8 pt vertical padding each. Line 1 is the title at 14 pt semibold. Line 2 is the matching line at 13 pt in secondary colour. The match word is in the text colour, semibold, on a highlight: #FFD86A66 in light, #8A6D1A99 in dark.
    1. **Launch plan**: "Autosave and *conflict* handling". This row is selected, with C's selection fill.
    2. **Design notes**: "Two edits at once make a *conflict* copy beside the page."
    3. **Weekly review**: "Sorted out the calendar *conflict* with Sam."
    4. **Inbox**: "Check the *conflict* copy from Tuesday."
- **Editor.** C's Launch plan page as in round 1. In the to-do "Autosave and conflict handling", "conflict" carries the same highlight.

## 3. A conflict, 1280 × 800
- The C main window as in round 1.
- A notice sits under the top bar, inside the editor area, with 24 pt side margins and a 12 pt gap below the top bar.
  - Height 44, radius 8. Fill #FFF6E0 in light and #3A3015 in dark, with a 1 pt border #F2C94C80 in light and #F2C94C55 in dark.
  - On the left, a 16 pt warning triangle in amber #D99A00 (dark #F2C94C).
  - Then 14 pt text in the text colour: "This page changed on disk while you were editing. Your version was saved as “Launch plan (conflict 2026-12-05 1430)”."
  - On the right, two buttons:
    - "Open your version": a bordered button, 28 tall, radius 6, a 1 pt border in the text colour at 20 %, 13 pt text.
    - "Dismiss": text only, 13 pt, secondary colour.
- The page column moves down by the notice's height plus 12.
- The page shows the disk version. It is the same as round 1, except the paragraph reads: "Ship the vault and the shell by the end of the month, then start on the block editor and the board view."

## 4. Welcome window, 760 × 480
- A smaller window with no sidebar. It has the same traffic lights and the 10 pt rounded window frame.
- **Background:** C's editor background.
- **Left column**, x 56 to 360, vertically centred:
  - a 64 pt app mark: a rounded square, radius 14, filled with the accent, with a white "F" at 36 pt bold, centred;
  - "Foil" at 32 pt bold;
  - "Notes you own, as plain Markdown files." at 15 pt in secondary colour, wrapping;
  - a 16 pt gap;
  - a primary button "Open Vault…", 36 tall, radius 8, filled with the accent, white 14 pt semibold text, auto width with 16 pt padding;
  - under it, 12 pt secondary text, wrapping at 300: "Pick any folder of Markdown files, or an empty folder to start fresh."
- **Right column**, x 400 to 724, in C's sidebar colour, radius 10, with 16 pt inner padding:
  - header "Recent vaults" at 12 pt semibold in secondary colour;
  - rows 48 pt tall, each with a folder glyph, the name at 14 pt, and the path at 12 pt secondary under it, truncated with an ellipsis at the column width:
    1. Notes: "~/Library/Mobile Documents/com~apple~CloudDocs/Notes". This row is selected, with C's selection fill.
    2. Work: "~/Documents/Work notes"
    3. Recipes: "~/Dropbox/Recipes"
