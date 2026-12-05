@testable import FoilCore
import Testing

private let bold = InlineStyle.bold
private let italic = InlineStyle.italic

private func run(_ lower: Int, _ upper: Int, _ style: InlineStyle, link: String? = nil) -> InlineRun {
    InlineRun(range: lower..<upper, style: style, link: link)
}

@Test func runsAreNormalised() {
    // Overlapping runs flatten: styles union, the later link wins.
    let overlapping = InlineText("abcdefgh", runs: [run(0, 5, bold), run(3, 8, italic)])
    #expect(overlapping.runs == [run(0, 3, bold), run(3, 5, [bold, italic]), run(5, 8, italic)])
    let links = InlineText("abcdef", runs: [run(0, 4, [], link: "a"), run(2, 6, [], link: "b")])
    #expect(links.runs == [run(0, 2, [], link: "a"), run(2, 6, [], link: "b")])
    // Neighbours with equal attributes merge, including a gap-free pair given out of order.
    #expect(InlineText("abcd", runs: [run(2, 4, bold), run(0, 2, bold)]).runs == [run(0, 4, bold)])
    // Different neighbours do not merge.
    #expect(InlineText("abcd", runs: [run(0, 2, bold), run(2, 4, italic)]).runs.count == 2)
    #expect(InlineText("abcd", runs: [run(0, 2, bold, link: "x"), run(2, 4, bold, link: "y")]).runs.count == 2)
    // Empty, unstyled and out-of-range runs are dropped or clipped.
    #expect(InlineText("abcd", runs: [run(1, 1, bold), run(0, 2, []), run(3, 9, bold), run(-4, 0, italic)]).runs == [run(3, 4, bold)])
    #expect(InlineText("abcd", runs: [run(5, 7, bold)]).runs.isEmpty)
    // A link alone is not unstyled.
    #expect(InlineText("ab", runs: [run(0, 2, [], link: "u")]).runs == [run(0, 2, [], link: "u")])
    #expect(InlineText().runs.isEmpty)
    #expect(InlineText("abc").count == 3)
}

@Test func replaceShiftsAndClipsRuns() {
    let base = InlineText("abcdefgh", runs: [run(2, 4, bold), run(6, 8, italic)])
    // Delete across a run boundary: 3..<7 clips bold to 2..<3 and italic to what is left.
    var deleted = base
    deleted.replace(3..<7, with: InlineText())
    #expect(deleted.string == "abch")
    #expect(deleted.runs == [run(2, 3, bold), run(3, 4, italic)])
    // Delete a whole run: its neighbours stay put and the later run shifts.
    var gone = base
    gone.replace(2..<4, with: InlineText())
    #expect(gone.string == "abefgh")
    #expect(gone.runs == [run(4, 6, italic)])
    // Insert inside a bold run extends it.
    var inside = base
    inside.replace(3..<3, with: InlineText("XY"))
    #expect(inside.string == "abcXYdefgh")
    #expect(inside.runs == [run(2, 6, bold), run(8, 10, italic)])
    // Insert at the end of a bold run extends it.
    var atEnd = base
    atEnd.replace(4..<4, with: InlineText("X"))
    #expect(atEnd.runs == [run(2, 5, bold), run(7, 9, italic)])
    // Insert at the start of a bold run does not.
    var atStart = base
    atStart.replace(2..<2, with: InlineText("X"))
    #expect(atStart.string == "abXcdefgh")
    #expect(atStart.runs == [run(3, 5, bold), run(7, 9, italic)])
    // Insert at the very start of the text, and at the very end of the text.
    var front = base
    front.replace(0..<0, with: InlineText("X"))
    #expect(front.runs == [run(3, 5, bold), run(7, 9, italic)])
    var back = base
    back.replace(8..<8, with: InlineText("X"))
    #expect(back.runs == [run(2, 4, bold), run(6, 9, italic)])
    // Replacing inside a run keeps it styled; the inserted text's own runs are kept and offset.
    var swapped = base
    swapped.replace(2..<4, with: InlineText("PQ", runs: [run(1, 2, italic)]))
    #expect(swapped.string == "abPQefgh")
    #expect(swapped.runs == [run(3, 4, italic), run(6, 8, italic)])
    // Text that brings its own runs does not inherit.
    var plain = InlineText("abcd", runs: [run(0, 2, bold)])
    plain.replace(2..<2, with: InlineText("XY", runs: [run(1, 2, italic)]))
    #expect(plain.runs == [run(0, 2, bold), run(3, 4, italic)])
    // A range that reaches past the end is clamped.
    var clamped = base
    clamped.replace(6..<99, with: InlineText("Z"))
    #expect(clamped.string == "abcdefZ")
    #expect(clamped.runs == [run(2, 4, bold)])
}

@Test func typingAtALinksEndDoesNotExtendTheLink() {
    // At the end of a link: no link.
    var atEnd = InlineText("abcd", runs: [run(0, 2, [], link: "u")])
    atEnd.replace(2..<2, with: InlineText("X"))
    #expect(atEnd.runs == [run(0, 2, [], link: "u")])
    // Inside a link: linked.
    var inside = InlineText("abcd", runs: [run(0, 3, [], link: "u")])
    inside.replace(2..<2, with: InlineText("X"))
    #expect(inside.runs == [run(0, 4, [], link: "u")])
    // At the end of a bold link: bold, not linked.
    var boldLink = InlineText("abcd", runs: [run(0, 2, bold, link: "u")])
    boldLink.replace(2..<2, with: InlineText("X"))
    #expect(boldLink.runs == [run(0, 2, bold, link: "u"), run(2, 3, bold)])
    // A selection inside a link, replaced, stays linked; one ending at the link's end does not.
    var selected = InlineText("abcde", runs: [run(0, 4, [], link: "u")])
    selected.replace(1..<3, with: InlineText("X"))
    #expect(selected.runs == [run(0, 3, [], link: "u")])
    var tail = InlineText("abcde", runs: [run(0, 4, [], link: "u")])
    tail.replace(2..<4, with: InlineText("X"))
    #expect(tail.runs == [run(0, 2, [], link: "u")])
    // Two different links meeting at the point: neither is extended.
    var meeting = InlineText("abcd", runs: [run(0, 2, [], link: "u"), run(2, 4, [], link: "v")])
    meeting.replace(2..<2, with: InlineText("X"))
    #expect(meeting.runs == [run(0, 2, [], link: "u"), run(3, 5, [], link: "v")])
    // The string is read-only: the only way in is replace.
    #expect(atEnd.string == "abXcd")
}

@Test func sliceAndPlusAreInverse() {
    let string = "a👨‍👩‍👧e\u{301}b"
    #expect(string.count == 4)
    let text = InlineText(string, runs: [run(1, 2, bold), run(2, 3, italic, link: "u")])
    for k in 0...text.count {
        let rebuilt = text.slice(0..<k) + text.slice(k..<text.count)
        #expect(rebuilt == text, "split at \(k)")
        #expect(rebuilt.runs == text.runs, "split at \(k)")
    }
    #expect(text.slice(1..<2).string == "👨‍👩‍👧")
    #expect(text.slice(1..<2).runs == [run(0, 1, bold)])
    #expect(text.slice(2..<2) == InlineText())
    #expect(text.slice(0..<99) == text)
    // The seam merges equal neighbours and shifts the second operand.
    let joined = InlineText("ab", runs: [run(1, 2, bold)]) + InlineText("cd", runs: [run(0, 1, bold)])
    #expect(joined.string == "abcd")
    #expect(joined.runs == [run(1, 3, bold)])
}

@Test func setStyleTogglesOnlyTheRange() {
    var text = InlineText("abcdefgh", runs: [run(0, 3, italic), run(5, 8, bold)])
    text.setStyle(bold, on: true, in: 2..<6)
    #expect(text.runs == [run(0, 2, italic), run(2, 3, [italic, bold]), run(3, 8, bold)])
    text.setStyle(bold, on: false, in: 4..<7)
    #expect(text.runs == [run(0, 2, italic), run(2, 3, [italic, bold]), run(3, 4, bold), run(7, 8, bold)])
    text.setStyle(.code, on: true, in: 0..<8)
    #expect(text.attributes(at: 0).style == [italic, .code])
    #expect(text.attributes(at: 5).style == .code)
    text.setStyle(.code, on: false, in: 0..<8)
    #expect(text.runs == [run(0, 2, italic), run(2, 3, [italic, bold]), run(3, 4, bold), run(7, 8, bold)])
    // An empty or out-of-range selection changes nothing.
    let before = text
    text.setStyle(bold, on: true, in: 4..<4)
    text.setStyle(bold, on: true, in: 20..<30)
    #expect(text == before)
    // Clipped to the text.
    var short = InlineText("abc")
    short.setStyle(bold, on: true, in: 1..<50)
    #expect(short.runs == [run(1, 3, bold)])
}

@Test func linksAreSetAndRemovedOnlyInTheRange() {
    var text = InlineText("abcdef", runs: [run(0, 6, bold)])
    text.setLink("x.md", in: 2..<4)
    #expect(text.runs == [run(0, 2, bold), run(2, 4, bold, link: "x.md"), run(4, 6, bold)])
    text.setLink(nil, in: 3..<6)
    #expect(text.runs == [run(0, 2, bold), run(2, 3, bold, link: "x.md"), run(3, 6, bold)])
    text.setLink(nil, in: 0..<6)
    #expect(text.runs == [run(0, 6, bold)])
    var bare = InlineText("abc")
    bare.setLink("y", in: 0..<3)
    #expect(bare.runs == [run(0, 3, [], link: "y")])
    bare.setLink(nil, in: 0..<3)
    #expect(bare.runs.isEmpty)
}

@Test func attributesAtAnOffset() {
    let text = InlineText("abcd", runs: [run(1, 3, bold, link: "u")])
    #expect(text.attributes(at: 0).style == [])
    #expect(text.attributes(at: 1).style == bold)
    #expect(text.attributes(at: 1).link == "u")
    #expect(text.attributes(at: 2).link == "u")
    #expect(text.attributes(at: 3).style == [])
    #expect(text.attributes(at: 3).link == nil)
    #expect(text.attributes(at: 99).style == [])
    #expect(text.attributes(at: -1).link == nil)
}

@Test func equalityIgnoresIdsAndSource() {
    var a = Block(kind: .paragraph, text: InlineText("x"))
    var b = Block(kind: .paragraph, text: InlineText("x"))
    #expect(a.id != b.id)
    #expect(a == b)
    #expect(a.hashValue == b.hashValue)
    a.source = 0..<2
    a.gapBefore = 0..<1
    b.source = 5..<9
    #expect(a == b)
    #expect(a.hashValue == b.hashValue)
    #expect(Set([a, b]).count == 1)
    // Everything else counts, children included.
    #expect(Block(kind: .paragraph, text: InlineText("x")) != Block(kind: .paragraph, text: InlineText("y")))
    #expect(Block(kind: .bullet) != Block(kind: .numbered))
    let child = Block(kind: .bullet, text: InlineText("c"))
    #expect(Block(kind: .bullet, children: [child]) == Block(kind: .bullet, children: [Block(kind: .bullet, text: InlineText("c"))]))
    #expect(Block(kind: .bullet, children: [child]) != Block(kind: .bullet))
    #expect(Block(kind: .bullet, text: InlineText("x", runs: [run(0, 1, bold)])) != Block(kind: .bullet, text: InlineText("x")))
}

@Test func blockIDsAreUniqueAcrossThreads() async {
    let batches = await withTaskGroup(of: [BlockID].self) { group in
        for _ in 0..<8 {
            group.addTask { (0..<500).map { _ in BlockID() } }
        }
        var all: [BlockID] = []
        for await batch in group { all += batch }
        return all
    }
    #expect(Set(batches).count == 4000)
}

@Test func kindsKnowWhatTheyHold() {
    let holding: [BlockKind] = [.bullet, .numbered, .todo(checked: true), .todo(checked: false)]
    let leaf: [BlockKind] = [.paragraph, .heading(level: 2), .quote, .code(language: nil), .divider, .image(alt: "a", path: "p"), .raw]
    #expect(holding.allSatisfy { $0.holdsChildren })
    #expect(leaf.allSatisfy { !$0.holdsChildren })
    let textless: [BlockKind] = [.divider, .image(alt: "a", path: "p")]
    #expect(textless.allSatisfy { !$0.hasText })
    #expect((holding + leaf).filter { !textless.contains($0) }.allSatisfy { $0.hasText })
}

/// A model with one attribute cell per Character, to check `replace`, `setStyle` and `slice` against.
private struct Model {
    var chars: [Character]
    var cells: [(InlineStyle, String?)]

    init(_ text: InlineText) {
        chars = Array(text.string)
        cells = chars.indices.map { text.attributes(at: $0) }
    }

    func matches(_ text: InlineText) -> Bool {
        text.string == String(chars) && chars.indices.allSatisfy { text.attributes(at: $0) == cells[$0] }
    }
}

private struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Test func randomEditsAgreeWithAPerCharacterModel() {
    var rng = SplitMix(state: 42)
    var text = InlineText("The quick brown fox jumps over the lazy dog")
    var model = Model(text)
    let styles: [InlineStyle] = [.bold, .italic, .strikethrough, .code]
    for step in 0..<600 {
        let count = text.count
        let lo = Int.random(in: 0...count, using: &rng)
        let hi = Int.random(in: lo...count, using: &rng)
        switch Int.random(in: 0..<4, using: &rng) {
        case 0:
            let letters = (0..<Int.random(in: 0...4, using: &rng)).map { _ in UInt8.random(in: 97...122, using: &rng) }
            let word = String(letters.map { Character(UnicodeScalar($0)) })
            var inherited: (InlineStyle, String?) = lo > 0 ? model.cells[lo - 1] : (InlineStyle(), nil)
            if let link = inherited.1, !(hi < model.cells.count && model.cells[hi].1 == link) { inherited.1 = nil }
            text.replace(lo..<hi, with: InlineText(word))
            model.chars.replaceSubrange(lo..<hi, with: Array(word))
            model.cells.replaceSubrange(lo..<hi, with: Array(repeating: inherited, count: word.count))
        case 1:
            let style = styles[Int.random(in: 0..<styles.count, using: &rng)]
            let on = Bool.random(using: &rng)
            text.setStyle(style, on: on, in: lo..<hi)
            for i in lo..<hi {
                if on { model.cells[i].0.insert(style) } else { model.cells[i].0.remove(style) }
            }
        case 2:
            let link: String? = Bool.random(using: &rng) ? "l\(step % 3)" : nil
            text.setLink(link, in: lo..<hi)
            for i in lo..<hi { model.cells[i].1 = link }
        default:
            let slice = text.slice(lo..<hi)
            var sub = model
            sub.chars = Array(model.chars[lo..<hi])
            sub.cells = Array(model.cells[lo..<hi])
            #expect(sub.matches(slice), "slice at step \(step)")
        }
        #expect(model.matches(text), "step \(step)")
        // Invariants of `runs`.
        for (a, b) in zip(text.runs, text.runs.dropFirst()) {
            #expect(a.range.upperBound <= b.range.lowerBound)
            if a.range.upperBound == b.range.lowerBound { #expect(a.style != b.style || a.link != b.link) }
        }
        #expect(text.runs.allSatisfy { !$0.range.isEmpty && ($0.style != [] || $0.link != nil) && $0.range.upperBound <= text.count })
        if text.count > 150 { text.replace(0..<100, with: InlineText()); model = Model(text) }
    }
}

@Test func aLargeTextEditsInTimeLinearInItsSize() {
    // 5,000 Characters in 500 runs; 500 edits. Work quadratic in the text per edit (rebuilding every run's string
    // index, say) would make this minutes, not a second, even in a debug build.
    var runs: [InlineRun] = []
    for i in 0..<500 { runs.append(run(i * 10, i * 10 + 5, bold)) }
    var text = InlineText(String(repeating: "abcdefghij", count: 500), runs: runs)
    for i in 0..<500 {
        let at = (i * 7919) % text.count
        text.replace(at..<at, with: InlineText("x"))
        text.setStyle(.italic, on: true, in: at..<(at + 1))
    }
    #expect(text.count == 5500)
}
