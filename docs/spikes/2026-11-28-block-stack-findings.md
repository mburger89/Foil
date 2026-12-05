# Block-stack spike: findings

Throwaway spike (branch `spike/block-stack`, never pushed, deleted): a `ProposalScrollView` over a
`LazyVStack` of rows, each a `TextField(_:text:selectedOffsets:axis: .vertical)` bound to one entry of
an in-memory `[Row]`, `@FocusState<Int?>` keyed by row id, `onKeyPress` for Return, Delete, Up, Down
and Tab. Driven headlessly through `MetalUITesting` (`TestWindow`, 600 x 400 pt, debug build, MetalUI
master as of 2026-12-05). MetalUI file:line citations are to `~/Developer/MetalUI`.

Two things limit what this document can claim:

- Nobody saw a screen. Everything below is read from the focused element, the model, the selection
  bindings, `FrameWork`, an allocation counter, and `HeadlessPlatformWindow.textInputAreas` (the caret
  rectangle handed to the input method, one entry per change, `nil` when no field has the caret,
  `Sources/MetalUITesting/HeadlessPlatformWindow.swift:214`). Items marked **needs a human look** say
  what was measured and what a person must still check.
- The harness delivers events the way the platforms do but cannot stand in for a real input method
  (see item 6) or for frame pacing (item 8).

## Summary table

| # | Behaviour | Result | MetalUI item |
|---|---|---|---|
| 1 | Return splits; new row focused, caret at 0 | Works only if focus is requested from the new row's `onAppear`; a direct `@FocusState` write is silently dropped. No caretless frame measured | 4 |
| 2 | Delete at offset 0 joins into the row above | Works (existing row, caret at the join) | 4 |
| 3 | Up/Down cross rows by visual line | Not possible: no line query; the field eats Up/Down at the first/last line | 2 |
| 4 | Keystroke cost, row 25/50 vs 2,500/5,000 | Element requests equal (23 vs 23). Allocations flat (+10%) only if the model finds a row in O(1) | 4 |
| 5 | Focused row scrolls out of the lazy window | Focus and caret are dropped, keys go nowhere; focus returns when the row returns | 4 |
| 6 | Split during IME composition | **Needs a human look**; harness numbers below | 1, 3 |
| 7 | Drag from one row into the next | Stays in the first field; nothing reaches the next | 3 |
| 8 | Wheel through 5,000 rows, dropped frames | **Needs a human look**; debug-build request and allocation counts below | 4 |

## MetalUI item 1: styled text in an editable field

The spike used plain fields, so it measured only what bears on item 1 from the outside.

- **Plain text only, by ruling.** `TextField` and `TextEditor` lower styled text to plain text
  (`docs/superpowers/2026-11-01-text-view-modifiers-decisions.md:84`, `TM-H`, repeated at
  `Sources/MetalUI/TextField.swift:151`). There is no attributed-text binding.
- **Selection is addressed in `Character` offsets** into the bound string
  (`Sources/MetalUI/TextField.swift:222`, ruling `SL-Q`). With styled runs the editor needs offsets into
  the visible characters, not the Markdown source; the field must agree with `InlineText` on what a
  `Character` is (emoji, combining marks), which `Range<Int>` over a `String` already does.
- **Growth works.** `axis: .vertical` wraps at the proposed width and hugs its content
  (`TextField.swift:144`); a 384-character row at 600 pt was 88 pt tall (4 visual lines), one-line rows
  24 pt, in a lazy stack with 4 pt spacing. Row heights change as text is typed; the stack re-measures.
- **Composition (item 6) bears on item 1**: marked text is drawn inside the field and the binding is
  not written until commit (`Sources/MetalUITesting/TestWindowInputMethod.swift:11`). A styled field
  must keep that, with the composed run carrying the style at the caret.
- **What the editor needs:** per-range bold, italic, strike, monospace, colour and link in an editing
  field, with the same wrap and growth, offset-addressed selection that still means characters, and
  composition drawn with the style of its insertion point.

## MetalUI item 2: caret geometry

- **Confirmed: no public caret rectangle, visual-line query or offset-at-point on a field.** The only
  public geometry is `CodeViewGeometry` (`Sources/MetalUI/Code/CodeViewGeometry.swift:45`; `hit(at:)`
  line 57, `caretRect()` line 73). The field computes its caret rectangle internally
  (`TextField.swift:503`, `caretRect:`) and `Window.updateTextInputArea` hands it to the platform for the
  input method (`Sources/MetalUI/Window.swift:4020-4029`). So the data exists; only the harness and the
  platform see it.
- **The field consumes Up and Down at the edges.** At the first visual line, Up moves the caret to
  offset 0; at the last, Down moves it to the end; otherwise the caret moves one visual line and keeps
  a goal x (`Sources/MetalUI/TextEditing.swift:207-217`, `vertical(_:)`). Measured on a 4-line row,
  Up from the last line, caret x kept within 3 pt (`x=39 -> 42 -> 39 -> 42 -> 43`), then the 5th Up
  went to offset 0 (`x=6`); from there Down kept x=6 line by line until the end, then Down went to the
  end (`x=39`) and further Downs changed nothing.
- **`onKeyPress` runs before the field and sees no line.** A handler for `.upArrow` is called with the
  selection from before the key (`doc.sel`, written after input, `TextField.swift:222`) and can only
  return `.handled` or `.ignored`. It cannot tell whether the caret is on the first line. The only
  workaround is a two-step "did the selection change?" test, which is wrong: the first Up on the first
  line moves the caret to 0 (a change), so the neighbour is reached on the second press, not the first.
  Not acceptable for a Notion-style editor.
- **Crossing rows needs the goal x as well as the line:** moving into the neighbour must place the
  caret at the same x. The field keeps `goalX` internally and does not publish it.
- **Placing a caret by offset works**, and is how focus enters a neighbour: focusing a row whose
  `selectedOffsets` binding holds `3..<3` put the caret at x=31 (offset 3); a row holding `nil` put it
  at x=6 (offset 0) on the row's first line. Entering a row from below at the last line's x needs
  offset-at-x, which does not exist.
- **Reveal.** After a split at the last visible row the new row's caret rectangle was at y=396 in a
  400 pt viewport (8 pt of the row visible) and the scroller did not move (row 0 stayed at y=0).
  Nothing scrolls an enclosing scroll view to the caret.
- **The slash menu overlay** (anchored at the caret) is not testable from the app: no public caret
  rectangle to anchor on, and no way to convert it to window coordinates.
- **What the editor needs:** per field, readable after a frame: caret rectangle (field and window
  coordinates), `isOnFirstLine` / `isOnLastLine`, `offset(nearest x:, onLine:)` and
  `offset(at point:)`, the goal x, and a way to place the caret at an x on the first or last line when
  focus arrives; a scroll-to-reveal for the caret; a caret-anchored overlay. Same shape as
  `CodeViewGeometry`, but obtained from `TextField`.

## MetalUI item 3: selection across fields

- **A drag starts and stays in the first field.** Pressing in row 2 and dragging into row 4
  (`TestWindow.drag`) left row 2 with `sel = 2..<5` (the end x mapped onto row 2's own line, y ignored),
  rows 1, 3, 4, 5 untouched (`nil`), focus still row 2. A second drag from row 2 to empty space below
  the rows gave row 2 `2..<10` (to the end of its text). The field captures the pointer for the whole
  gesture; no neighbour hears it. (Selection is `Range<Int>`; `TextField.swift:222`.)
- **No selection exists across views.** `selectedOffsets` is per field; nothing models "from row 2
  offset 5 to row 4 offset 3". The editor has to own that range and draw highlights in each field,
  which needs a way to tell a field to draw a selection it was given while not being focused
  (today the selection is the focused field's own).
- **Composition while a range spans blocks** is the open question in the spec: the platform input
  method talks to one focused field's text input area (`Window.swift:4020`). With a cross-block
  selection no field owns the caret, so a container needs to be able to hold input focus and forward
  committed text and marked text.
- **Return and Delete with a range across blocks** are the editor's to implement (replace the range,
  merge the end block); these only need item 3's offsets to be reported per field.
- **What the editor needs:** (a) pointer events that continue over neighbouring fields once the drag
  leaves the first (or a container that owns the drag and asks each field for offset-at-point);
  (b) a field that draws a given selection without having focus; (c) a container that receives text
  and marked text while a cross-field range is active.

## MetalUI item 4: focus between rows

### Return and the new row (behaviours 1 and 2)

- **A direct `@FocusState` write for a row created in the same update is dropped, silently.** The
  documented rule: a write moves focus at the next frame, "to the element that registered the written
  value on the last frame, if that element was focusable there; otherwise focus stays where it is"
  (`Sources/MetalUI/FocusState.swift:20-27`). Measured: split row 2 at offset 6, the handler wrote
  `focus = newID`; focus stayed on row 2 for 5 frames, the caret stayed at the split point of row 2
  (x=46), and the next typed character went into row 2's text, not the new row. Nothing signals the
  loss.
- **Writing focus from the new row's `onAppear` works**, in the same frame the row is built
  (`FrameWork` history grew by 1 entry; `framesDrawn` by 1): focus moved to the new row, caret at its
  offset 0 (x=6) per the model's `sel = 0..<0`, and the next typed character landed at the start of the new row.
  The old row's text was already shortened in that frame.
- **No frame without a caret was seen.** `textInputAreas` after the Return held exactly one new entry
  (a rectangle), never a `nil`; in the failing direct-write mode it held none (caret never moved).
  Caveat: this is the platform's text-input area, not a pixel check. The draw of the caret (blink phase,
  the old row's caret disappearing in the same frame) **needs a human look**: type Return in the middle
  of a long line and watch for a flicker or a frame with two carets or none.
- **Reliability of the `onAppear` route.** The new row is realized by the lazy stack in the same
  frame in the cases tried (a row split at the last visible row, y=392..416 in a 400 pt viewport, got
  focus at once). A row inserted outside the stack's realized window would never appear and so never
  take focus. Insert-then-focus is a two-hop dance (model flag, `onAppear`, focus write) that the
  editor should not need; the asked-for contract is "focus this row id, even if created this update".
- **Delete at offset 0 joins** and works with today's API, because the target row (the one above)
  already existed: handler returned `.handled`, wrote the joined text and `sel = join..<join`,
  wrote `focus = previousID`; one frame later focus was on the previous row, caret at the join (x=69
  for offset 10), `textInputAreas` gained one rectangle and no `nil`. The caret offset came from the
  model's selection binding; MetalUI applied it on the next frame (`TextField.swift:222`).
- **Focus into an existing neighbour via `@FocusState` works** (same mechanism; caret placed per the
  neighbour's `selectedOffsets`, see item 2).
- **Tab** reaches an `onKeyPress(.tab)` handler on a focused field and can be `.handled`.
- **Cost detail:** `selectedOffsets` writes go through the model on every caret move. A model that is
  one array makes every realized row rebuild on every keystroke (23 element requests = the 19 realized
  rows plus the stack and scroller). That is the spike's model, not a MetalUI defect, but the editor
  needs per-block observable objects.

### Cost of a keystroke (behaviour 4)

Row 25 of 50 and row 2,500 of 5,000, scrolled to via `scrollPosition(id:)`, focused by a click, two
warm-up characters, then the mean of five single-character keystrokes (`typeText("x")` = one frame
each). Allocations counted on the main thread by the `malloc_logger` counter copied from
`MetalUITestSupport`. Debug build.

| Row lookup in the model | Rows | Element requests / frame | Allocations / keystroke | Bytes / keystroke |
|---|---|---|---|---|
| O(1) (index equals id) | 50, row 25 | 23 | 10,350 to 10,511 | 0.83 to 0.87 MB |
| O(1) | 5,000, row 2,500 | 23 | 11,342 to 11,497 | 0.89 to 0.90 MB |
| `ForEach(rows.map(\.id), id: \.self)` | 50 / 5,000 | 23 / 23 | 10,475 / 21,329 | 0.83 / 1.34 MB |
| `ForEach(0..<count)` | 50 / 5,000 | 23 / 23 | 10,318 / 11,276 | 0.82 / 0.89 MB |
| `firstIndex(where:)` per binding read | 50, row 25 | 23 | 12,948 to 13,089 | 0.93 to 0.97 MB |
| `firstIndex(where:)` | 5,000, row 2,500 | 23 | 211,946 to 212,091 | 9.0 MB |

Reading: MetalUI's lazy stack keeps the element count for the keystroke frame equal for any row
count (23, `lazyUnitsRealized` 19 at both sizes; the idle redraw is 23 requests, 10,084 vs 11,016
allocations). The 16x allocation gap in the last two rows is the spike's linear row lookup, not the
stack. What MetalUI itself costs per extra 4,950 rows: about +1,000 allocations with a plain
`ForEach(rows, id: \.id)`, +11,000 when the app builds an array of ids every frame. The editor must
avoid per-frame O(N) work in its own `content` (no `map` over all blocks, no lookup by search).
A keystroke is one frame. Not measured: a release build (counts above are build-independent, times
are not).

### Scrolling the focused row out (behaviour 5)

Focused row 2,500 (scrolled into view), typed `ab`, then scrolled to the top so row 2,500 left the
lazy window:

- the row is no longer realized (`element(identifier:)` finds no `row-2500`);
- **focus is dropped** (`focusedElement == nil`) and the platform's text input area went to `nil`
  (no caret) in that frame; this follows the "focus leaves with its identity" rule
  (`Sources/MetalUI/Frame.swift:4878-4886`, `IX-I`), applied here because the lazy stack unrealizes the
  row (the `List` row exception it names, `TB-J`, does not cover `LazyVStack`);
- keys typed while it is out go nowhere: `Q`, Left and Return changed no text, no row, and did not
  reach any handler (`log` empty, row count unchanged, no `textInputAreas` entry);
- **on scrolling back, focus returned to row 2,500** with its caret (the model's `sel = 15..<15`
  applied, rectangle at the same place), and `Z` went into it. The mechanism was not traced; it
  works here because the `@FocusState` value (2,500) is still bound to that id when the row is built
  again. How long a lazy row's state survives is bounded by `TB-AH`
  (`Sources/MetalUI/LazyStack.swift:434`).
- **The editor needs** a defined rule (this is what the spec asks for, a thing "defined and tested"):
  today the state is "focus lost while out, restored on return, keys discarded in between", which is
  acceptable if the editor never lets the caret row leave the window (reveal-on-caret, item 2) and
  keeps the caret row's text in the model. It does not define what happens when the row is *unrealized
  while the user types* by another route (a find-and-replace or a drag-scroll with the caret row out).

## Behaviour 6: input method composition (needs a human look)

Measured with `TestWindow.setMarkedText` / `commitMarkedText` (`TestWindowInputMethod.swift:18`):

- marked text is shown, the binding is not written until commit; commit puts the committed text at the
  caret.
- **Return during composition reached `onKeyPress(.return)` in the harness** and split the row; the
  marked text was discarded (`markedText == ""`) and a later `commitMarkedText("你")` landed in the
  *new* row (the focused one). On a real platform the input method consumes Return to confirm a
  candidate before the app sees it (`Sources/MetalUI/KeyPress.swift:255` states that an input method's
  composition is never offered to `onKeyPress`), so this order of events cannot be reproduced headless.
- Delete at offset 0 during composition joined the rows and discarded the composition.
- Rewriting the row's text under live composition (what a split does to the old row) kept the marked
  text and the commit appended at the end; moving focus away (a split moving focus) discarded it.
- **A person must:** with the Japanese (Kana) and Pinyin input sources, type `ni` / `ka` in the middle
  of a row without confirming, press Return, and check (a) whether the candidate is confirmed first and
  the row not split until a second Return, (b) that no composed text lands in the wrong row, (c) the
  same for Delete at offset 0 and for Up/Down while the candidate window is open.

## Behaviour 7: drag across rows

See item 3. Measured result: drag stays in the first field; selection of the other fields is untouched.
A person adds nothing here except to confirm there is no visible highlight in the second row.

## Behaviour 8: wheel through 5,000 rows (needs a human look)

Not judged. Measured instead, debug build, 8 wheel steps (`deltaY -120`) over 5,000 rows after
scrolling to row 2,500: element requests per frame `23, 23, 24, 23, 23, 24, 23, 23`; allocations
`11,738` to `12,589`. Per frame cost does not grow with the row count, so no O(N) stall is expected,
but dropped frames depend on frame time, which the harness does not model. **A person:** run
`swift run -c release FoilSpike 5000` (the spike branch; delete after), scroll with the trackpad and
a wheel from top to bottom, watch for hitches, and `METALUI_TRACE_RETAINED=1` for the frame-time
readout. The spike executable is not kept; the findings PR carries the test numbers only.

## Surprises

1. **A focus write for a not-yet-registered row is dropped with no signal** (item 4). The documented
   rule, but easy to hit, and the symptom (typing goes to the old row) looks like an editor bug. The
   `onAppear` workaround works but is lifecycle-timing code the editor should not have.
2. **The field already computes the caret rectangle and publishes it to the platform**
   (`Window.swift:4020`); item 2 is exposing it, not building it. The same for the goal x
   (`TextEditing.swift:207`).
3. **No scroll-to-caret.** A split at the bottom of the viewport leaves the new row's caret at
   y=396 of 400, with the scroller untouched.
4. **Up/Down are not decidable by the app** and the field's own behaviour at the edges (jump to start
   or end) makes the obvious workaround wrong.
5. **A realized-row model must be per-block.** One observable array rebuilds every realized row per
   keystroke; per-block objects, or `Equatable` rows, keep it to the typed row.
6. **A focused row that leaves the lazy window loses focus and the caret, and swallows keys**, then
   regains both on return (item 4). Tested only with the row still in the model.
7. **An unconfirmed IME composition is discarded by anything that moves focus** (split, join), and
   the later commit lands in the newly focused row.
8. **Lookup cost can hide in the model:** the 16x gap in the cost table came from `firstIndex`, not
   from MetalUI. The Foil cost pins (idle frame and keystroke on a long page equal to a short page)
   must be written against a model that finds a block in O(1).
