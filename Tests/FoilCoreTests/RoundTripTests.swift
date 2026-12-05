import Foundation
import Testing
@testable import FoilCore

// MARK: Fixtures

/// One example of a CommonMark or GFM spec, the test data of `Fixtures/*.json`.
private struct Example: Sendable {
    var number: Int
    var markdown: String
}

private let fixtureNames = ["commonmark-0.31.2", "gfm-0.29"]

private func examples(_ name: String) throws -> [Example] {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    let list = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]])
    return list.compactMap { entry in
        guard let markdown = entry["markdown"] as? String, let number = entry["example"] as? Int else { return nil }
        return Example(number: number, markdown: markdown)
    }
}

private func bytes(_ string: String) -> [UInt8] { Array(string.utf8) }

private func page(_ markdown: String) -> Page { Page(markdown: markdown) }

private func crlf(_ string: String) -> String { string.replacingOccurrences(of: "\n", with: "\r\n") }

/// The text without its final line terminator, when it has one.
private func withoutFinalTerminator(_ string: String) -> String {
    if string.hasSuffix("\r\n") { return String(string.dropLast(2)) }
    if string.hasSuffix("\n") { return String(string.dropLast()) }
    return string
}

// MARK: The untouched round trip

@Test(arguments: fixtureNames)
func anUntouchedPageIsByteIdentical(_ name: String) throws {
    let all = try examples(name)
    var failures: [String] = []
    for example in all {
        let lf = example.markdown
        for (label, input) in [("lf", lf), ("crlf", crlf(lf)), ("lf, no final terminator", withoutFinalTerminator(lf)),
                               ("crlf, no final terminator", withoutFinalTerminator(crlf(lf)))] {
            let read = page(input)
            if Array(read.data()) != bytes(input) { failures.append("\(name) #\(example.number) \(label): \(input.debugDescription)") }
            if bytes(read.markdown()) != bytes(input) { failures.append("\(name) #\(example.number) \(label) as text") }
        }
    }
    #expect(all.count > 600)
    #expect(failures.isEmpty, "\(failures.count) failures: \(failures.prefix(20))")
}

@Test(arguments: fixtureNames)
func theFixturesTileTheBody(_ name: String) throws {
    var failures: [Int] = []
    for example in try examples(name) {
        let read = page(example.markdown)
        if tiled(read) != bytes(example.markdown) { failures.append(example.number) }
    }
    #expect(failures.isEmpty, "examples \(failures)")
}

@Test func theEmptyFileAndBlankFilesRoundTrip() {
    for source in ["", "\n", "\n\n\n", "  \n", "\r\n", "\r\n\r\n", " ", "\t\n  \n", "\u{FEFF}", "\u{FEFF}\n"] {
        #expect(Array(page(source).data()) == bytes(source), "\(source.debugDescription)")
    }
    #expect(Array(Page().data()).isEmpty)
}

@Test func frontMatterAndBodyRoundTripTogether() {
    let sources = [
        "---\ntitle: One\ntags: [a, b]\n---\n\n# Body\n\ntext\n",
        "---\r\ntitle: One\r\nunknown: [x:\r\n---\r\n# Body\r\n\r\n- a\r\n  - b\r\n",
        "\u{FEFF}---\ntitle: One\n---\nbody",
        "\u{FEFF}no front matter\n",
        "---\ntitle: One\n---\n",
        "---\ntitle: One\n---",
        "---\nopen but never closed\n\ntext\n",
        "---\n\ntext\n",
        "---\nid: 6B2F7E7A-0000-4000-8000-000000000001\ncustom: \"quoted: value\"\n# a comment\n---\n\n\n\ntext\n\n\n"
    ]
    for source in sources {
        #expect(Array(page(source).data()) == bytes(source), "\(source.debugDescription)")
    }
    // The body keeps its blocks and the header its keys.
    let read = page(sources[0])
    #expect(read.frontMatter["title"] == .string("One"))
    #expect(read.blocks.map(\.kind) == [.heading(level: 1), .paragraph])
}

// MARK: The canonical write

private func hasRaw(_ page: Page) -> Bool {
    page.flattened.contains { $0.block.kind == .raw }
}

/// Whether the page read from `markdown`, written fully canonically and read again, has the same blocks.
private func canonicalWriteReadsBack(_ markdown: String) -> (readsBack: Bool, written: String) {
    var read = page(markdown)
    read.forgetSource()
    let written = read.markdown()
    return (page(written).blocks == read.blocks, written)
}

/// Examples whose canonical write is not read back as the same blocks, by cause, as `(fixture, example number)`.
/// Each is a known issue: its check runs under `withKnownIssue`, so the test fails when one starts to work and the
/// list stays true. Nothing else may fail.
private let knownCanonicalIssues: [(cause: String, examples: [(fixture: String, number: Int)])] = [
    // A link with no text (`[](x.md)`) is a paragraph with an empty text: decision 2 writes an empty paragraph as
    // nothing, so it does not survive a reload.
    ("an empty paragraph is not written (a link with no text)",
     [("commonmark-0.31.2", 484), ("commonmark-0.31.2", 487)])
]

@Test(arguments: fixtureNames)
func aFullyCanonicalWriteReadsBackAsTheSameBlocks(_ name: String) throws {
    let known = Set(knownCanonicalIssues.flatMap { entry in entry.examples.filter { $0.fixture == name }.map(\.number) })
    var checked = 0
    var unexpected: [String] = []
    for example in try examples(name) {
        guard !hasRaw(page(example.markdown)) else { continue }
        checked += 1
        let result = canonicalWriteReadsBack(example.markdown)
        if !result.readsBack, !known.contains(example.number) {
            unexpected.append("#\(example.number) \(example.markdown.debugDescription) -> \(result.written.debugDescription)")
        }
    }
    #expect(checked > 400)
    #expect(unexpected.isEmpty, "\(checked) checked, unexpected failures: \(unexpected.prefix(40))")
    try expectKnownIssuesStillFail(in: name)
}

/// Each listed example of `name` still fails, under `withKnownIssue`.
private func expectKnownIssuesStillFail(in name: String) throws {
    let all = Dictionary(uniqueKeysWithValues: try examples(name).map { ($0.number, $0.markdown) })
    for entry in knownCanonicalIssues {
        for known in entry.examples where known.fixture == name {
            let markdown = try #require(all[known.number])
            withKnownIssue("\(entry.cause): example \(known.number) \(markdown.debugDescription)") {
                #expect(canonicalWriteReadsBack(markdown).readsBack)
            }
        }
    }
}

private let canonicalExpected = """
    # Title

    plain **bold** and italic

    ### Three

    - one
      - nested
        - [ ] deep
      - [x] sub
    - two

    1. first
    2. second
       - [x] done
    3. third

    - [ ] open
    - [x] closed

    > quoted
    > over two lines

    ```swift
    let a = 1
    let b = 2
    ```

    ---

    ![a pic](images/p.png)

    <div>
    hi
    </div>

    """

@Test func canonicalFormIsWhatTheSpecSays() {
    func inline(_ string: String, _ style: InlineStyle, _ range: Range<Int>) -> InlineText {
        InlineText(string, runs: [InlineRun(range: range, style: style)])
    }
    var built = Page()
    built.blocks = [
        Block(kind: .heading(level: 1), text: InlineText("Title")),
        Block(kind: .paragraph, text: inline("plain bold and italic", .bold, 6..<10)),
        Block(kind: .heading(level: 3), text: InlineText("Three")),
        Block(kind: .bullet, text: InlineText("one"), children: [
            Block(kind: .bullet, text: InlineText("nested"), children: [
                Block(kind: .todo(checked: false), text: InlineText("deep"))
            ]),
            Block(kind: .todo(checked: true), text: InlineText("sub"))
        ]),
        Block(kind: .bullet, text: InlineText("two")),
        Block(kind: .numbered, text: InlineText("first")),
        Block(kind: .numbered, text: InlineText("second"), children: [Block(kind: .todo(checked: true), text: InlineText("done"))]),
        Block(kind: .numbered, text: InlineText("third")),
        Block(kind: .todo(checked: false), text: InlineText("open")),
        Block(kind: .todo(checked: true), text: InlineText("closed")),
        Block(kind: .quote, text: InlineText("quoted\nover two lines")),
        Block(kind: .code(language: "swift"), text: InlineText("let a = 1\nlet b = 2")),
        Block(kind: .divider),
        Block(kind: .image(alt: "a pic", path: "images/p.png")),
        Block(kind: .raw, text: InlineText("<div>\nhi\n</div>"))
    ]
    #expect(built.markdown() == canonicalExpected)
    // Read again, it is the same blocks.
    #expect(page(built.markdown()).blocks == built.blocks)
}

// MARK: Rewritten blocks, one rule at a time

/// A page read from `source` with the blocks at `paths` (indexes into `blocks`, then `children`) marked changed.
private func changing(_ source: String, _ paths: [[Int]]) -> Page {
    var read = page(source)
    func forget(_ blocks: inout [Block], _ path: ArraySlice<Int>) {
        guard let head = path.first else { return }
        if path.count == 1 { blocks[head].source = nil } else { forget(&blocks[head].children, path.dropFirst()) }
    }
    for path in paths { forget(&read.blocks, path[...]) }
    return read
}

@Test func aRewrittenBlockWithAnEmptyTextAndNoKindsIsWrittenAsCanonicalEmptyItems() {
    var built = Page()
    built.blocks = [
        Block(kind: .bullet), Block(kind: .numbered), Block(kind: .todo(checked: false)), Block(kind: .todo(checked: true)),
        Block(kind: .heading(level: 1)), Block(kind: .heading(level: 3))
    ]
    #expect(built.markdown() == "-\n\n1.\n\n- [ ]\n- [x]\n\n#\n\n###\n")
    // Each reads back as an empty block of its kind.
    let back = page(built.markdown())
    #expect(back.blocks == built.blocks)
}

@Test func anEmptyParagraphIsNotWritten() {
    var built = Page(markdown: "a\n\nb\n")
    built.blocks.insert(Block(kind: .paragraph), at: 1)
    #expect(built.markdown() == "a\n\nb\n")
    built.forgetSource()
    #expect(built.markdown() == "a\n\nb\n")
    var alone = Page()
    alone.blocks = [Block(kind: .paragraph)]
    #expect(alone.markdown() == "")
    // It does not survive a reload.
    #expect(page(built.markdown()).blocks.count == 2)
}

@Test func multiLineTextIsWrittenWithTheBlocksPrefix() {
    var built = Page()
    built.blocks = [
        Block(kind: .paragraph, text: InlineText("one\ntwo")),
        Block(kind: .quote, text: InlineText("q1\nq2")),
        Block(kind: .bullet, text: InlineText("b1\nb2"), children: [Block(kind: .bullet, text: InlineText("c1\nc2"))]),
        Block(kind: .numbered, text: InlineText("n1\nn2")),
        Block(kind: .todo(checked: true), text: InlineText("t1\nt2"))
    ]
    #expect(built.markdown() == "one\ntwo\n\n> q1\n> q2\n\n- b1\n  b2\n  - c1\n    c2\n\n1. n1\n   n2\n\n- [x] t1\n  t2\n")
    #expect(page(built.markdown()).blocks == built.blocks)
}

@Test func aCodeFenceIsLongerThanAnyBacktickRunInTheCode() {
    var built = Page()
    built.blocks = [
        Block(kind: .code(language: nil), text: InlineText("plain")),
        Block(kind: .code(language: "md"), text: InlineText("```\ninner\n```")),
        Block(kind: .code(language: nil), text: InlineText("a `````` b")),
        Block(kind: .code(language: nil), text: InlineText(""))
    ]
    #expect(built.markdown() == "```\nplain\n```\n\n````md\n```\ninner\n```\n````\n\n`````````\na `````` b\n`````````\n\n```\n```\n"
        .replacingOccurrences(of: "`````````", with: "```````"))
    #expect(page(built.markdown()).blocks == built.blocks)
}

@Test func anImageEscapesItsAltAndWrapsAPathWithSpacesOrParentheses() {
    var built = Page()
    built.blocks = [
        Block(kind: .image(alt: "a]b\\c", path: "p.png")),
        Block(kind: .image(alt: "x", path: "my pics/a (1).png")),
        Block(kind: .image(alt: "", path: "p.png"))
    ]
    #expect(built.markdown() == "![a\\]b\\\\c](p.png)\n\n![x](<my pics/a (1).png>)\n\n![](p.png)\n")
}

@Test func rawBlocksAreWrittenVerbatim() {
    var built = Page(markdown: "<div>\nhi\n</div>\n\ntext\n")
    built.forgetSource()
    #expect(built.markdown() == "<div>\nhi\n</div>\n\ntext\n")
    var table = Page(markdown: "| a | b |\r\n|---|---|\r\n| 1 | 2 |\r\n")
    table.forgetSource()
    #expect(table.markdown() == "| a | b |\r\n|---|---|\r\n| 1 | 2 |\r\n")
}

@Test func aRewrittenListItemCopiesItsListsBulletAndNumbering() {
    // `*` bullets stay `*`.
    #expect(changing("* a\n* b\n* c\n", [[1]]).markdown() == "* a\n* b\n* c\n")
    var star = page("* a\n* b\n* c\n")
    star.blocks[1].source = nil
    star.blocks[1].text = InlineText("B")
    #expect(star.markdown() == "* a\n* B\n* c\n")
    // `+` and a to-do in a `*` list.
    var todo = page("+ a\n+ b\n")
    todo.blocks[1].source = nil
    todo.blocks[1].kind = .todo(checked: true)
    #expect(todo.markdown() == "+ a\n+ [x] b\n")
    // A `1.`-throughout list stays so.
    var ones = page("1. a\n1. b\n1. c\n")
    ones.blocks[1].source = nil
    ones.blocks[1].text = InlineText("B")
    #expect(ones.markdown() == "1. a\n1. B\n1. c\n")
    // A `1)` list keeps `)` and counts up.
    var paren = page("1) a\n2) b\n3) c\n")
    paren.blocks[1].source = nil
    paren.blocks[1].text = InlineText("B")
    #expect(paren.markdown() == "1) a\n2) B\n3) c\n")
    // A list counting up from 5; the new item follows the previous one.
    var five = page("5. a\n6. b\n")
    five.blocks.append(Block(kind: .numbered, text: InlineText("c")))
    five.blocks[2].gapBefore = 0..<0
    #expect(five.markdown() == "5. a\n6. b\n7. c\n")
    // Nothing to copy: canonical.
    var lone = page("- a\n")
    lone.blocks[0].source = nil
    lone.blocks[0].kind = .numbered
    #expect(lone.markdown() == "1. a\n")
}

@Test func aRewrittenNestedItemIsIndentedUnderItsParentsText() {
    // The sibling's own indentation, a tab included, is copied.
    var tabbed = page("- a\n\t- b\n\t- c\n")
    tabbed.blocks[0].children[0].source = nil
    #expect(tabbed.markdown() == "- a\n\t- b\n\t- c\n")
    // With no sibling to copy, the parent's text column: `1. ` is three wide.
    var numbered = page("1. a\n   - b\n")
    numbered.blocks[0].source = nil
    numbered.blocks[0].children[0].source = nil
    numbered.blocks[0].children.append(Block(kind: .bullet, text: InlineText("c")))
    #expect(numbered.markdown() == "1. a\n   - b\n   - c\n")
    var only = page("- a\n")
    only.blocks[0].children = [Block(kind: .todo(checked: false), text: InlineText("new"))]
    #expect(only.markdown() == "- a\n  - [ ] new\n")
}

@Test func aChangedBlocksGapIsItsOwnThenItsNextSiblingsThenItsPreviousSiblingsThenABlankLine() {
    // Own gap, three blank lines, kept.
    let own = changing("a\n\n\n\nb\n", [[1]])
    #expect(own.markdown() == "a\n\n\n\nb\n")
    // New block: takes the next sibling's gap, here two blank lines.
    var next = page("a\n\n\nb\n")
    next.blocks.insert(Block(kind: .paragraph, text: InlineText("new")), at: 1)
    #expect(next.markdown() == "a\n\n\nnew\n\n\nb\n")
    // A new last block takes the previous sibling's.
    var previous = page("a\n\n\nb\n")
    previous.blocks.append(Block(kind: .paragraph, text: InlineText("new")))
    #expect(previous.markdown() == "a\n\n\nb\n\n\nnew\n")
    // No sibling has a gap: one blank line, and none before the first block.
    var lone = Page()
    lone.blocks = [Block(kind: .paragraph, text: InlineText("x")), Block(kind: .paragraph, text: InlineText("y"))]
    #expect(lone.markdown() == "x\n\ny\n")
    // A tight list stays tight: the new item has no blank line before it.
    var tight = page("- a\n- b\n")
    tight.blocks.insert(Block(kind: .bullet, text: InlineText("new")), at: 1)
    #expect(tight.markdown() == "- a\n- new\n- b\n")
    // A loose list stays loose.
    var loose = page("- a\n\n- b\n")
    loose.blocks.insert(Block(kind: .bullet, text: InlineText("new")), at: 1)
    #expect(loose.markdown() == "- a\n\n- new\n\n- b\n")
}

@Test func aGapThatWouldMergeTwoBlocksBecomesABlankLine() {
    // A paragraph retyped from a heading would run into the paragraph under it.
    var retyped = page("# H\npara\n")
    retyped.blocks[0].source = nil
    retyped.blocks[0].kind = .paragraph
    #expect(retyped.markdown() == "H\n\npara\n")
    // A divider after a paragraph would make it a setext heading.
    var divider = page("para\n\n# H\n")
    divider.blocks.insert(Block(kind: .divider), at: 1)
    divider.blocks[1].gapBefore = 0..<0
    #expect(divider.markdown() == "para\n\n---\n\n# H\n")
    // A heading may follow a paragraph straight away, and a list item its parent.
    var heading = page("para\n# H\n")
    heading.blocks[1].source = nil
    #expect(heading.markdown() == "para\n# H\n")
}

@Test func aChangedBlockUsesThePagesLineEnding() {
    var read = page("# T\r\n\r\npara\r\n\r\n- a\r\n- b\r\n")
    read.blocks[1].source = nil
    read.blocks[1].text = InlineText("one\ntwo")
    read.blocks.append(Block(kind: .code(language: "x"), text: InlineText("c1\nc2")))
    #expect(Array(read.data()) == bytes("# T\r\n\r\none\r\ntwo\r\n\r\n- a\r\n- b\r\n\r\n```x\r\nc1\r\nc2\r\n```\r\n"))
    // A page with no line terminator at all is LF.
    var lone = page("x")
    lone.blocks.append(Block(kind: .paragraph, text: InlineText("y")))
    #expect(lone.markdown() == "x\n\ny\n")
}

@Test func theFinalTerminatorIsKeptAsFound() {
    // An untouched last block gets none.
    var read = page("a\n\nb")
    read.blocks[0].source = nil
    #expect(read.markdown() == "a\n\nb")
    // A changed last block gets one.
    var last = page("a\n\nb")
    last.blocks[1].source = nil
    #expect(last.markdown() == "a\n\nb\n")
    // A block added after an untouched last block that had none: a terminator first.
    var added = page("a\n\nb")
    added.blocks.append(Block(kind: .paragraph, text: InlineText("c")))
    #expect(added.markdown() == "a\n\nb\n\nc\n")
    var crlfAdded = page("a\r\n\r\nb")
    crlfAdded.blocks.append(Block(kind: .paragraph, text: InlineText("c")))
    #expect(crlfAdded.markdown() == "a\r\n\r\nb\r\n\r\nc\r\n")
}

@Test func theByteOrderMarkSurvivesAChangedFirstBlock() {
    var bare = page("\u{FEFF}a\n\nb\n")
    bare.blocks[0].source = nil
    #expect(Array(bare.data()) == bytes("\u{FEFF}a\n\nb\n"))
    var headed = page("\u{FEFF}---\ntitle: T\n---\na\n")
    headed.blocks[0].source = nil
    headed.blocks[0].text = InlineText("b")
    #expect(Array(headed.data()) == bytes("\u{FEFF}---\ntitle: T\n---\nb\n"))
    // A bare mark is also in the gap a sibling lends, so it is never copied.
    var copied = page("\u{FEFF}a\n\nb\n")
    copied.blocks.insert(Block(kind: .paragraph, text: InlineText("n")), at: 1)
    #expect(Array(copied.data()) == bytes("\u{FEFF}a\n\nn\n\nb\n"))
}

@Test func editedFrontMatterIsWrittenBeforeTheBody() {
    var read = page("---\ntitle: One\n---\n\nbody\n")
    read.frontMatter["title"] = .string("Two")
    #expect(read.markdown() == "---\ntitle: Two\n---\n\nbody\n")
}

@Test func aFullyForgottenPageKeepsItsGapsAndItsStructure() {
    var read = page("# T\n\n\n* a\n    * b\n* c\n\n\n```\ncode\n```\n")
    read.forgetSource()
    #expect(read.markdown() == "# T\n\n\n- a\n  - b\n- c\n\n\n```\ncode\n```\n")
}

// MARK: Linearity

/// A unit of eight blocks, repeated: the shapes a note holds.
private func repeated(_ blocks: Int) -> String {
    let unit = """
        # Heading with *style*

        A paragraph with **bold** and a [link](x.md)
        over two lines.

        - one
          - two
            - [ ] three
        - four

        > quote

        ```swift
        let a = 1
        ```


        """
    return String(repeating: unit, count: (blocks + 7) / 8)
}

@Test func readingAndWritingAreLinear() {
    func measure(_ blocks: Int) -> (blocks: Int, read: Int, written: Int, rewritten: Int) {
        let source = bytes(repeated(blocks))
        var touched = 0
        var read = Page(bytes: source, touched: &touched)
        let count = read.flattened.count
        let untouched = read.written()
        #expect(untouched.bytes == source)
        read.forgetSource()
        return (count, touched, untouched.appended, read.written().appended)
    }
    let small = measure(500)
    let large = measure(5000)
    #expect(small.blocks >= 500 && large.blocks >= 5000)
    // Ten times the blocks, at most eleven times the work: linear, not quadratic.
    #expect(small.read > 0 && large.read <= 11 * small.read, "read touched \(small.read) then \(large.read)")
    #expect(small.written > 0 && large.written <= 11 * small.written, "write appended \(small.written) then \(large.written)")
    #expect(small.rewritten > 0 && large.rewritten <= 11 * small.rewritten, "canonical write \(small.rewritten) then \(large.rewritten)")
}

// MARK: Shapes found by the fixtures

@Test func aDividerOpeningAPageIsNotTakenForFrontMatter() {
    // Written `---` it would pair with the next `---` line as an empty front matter (CommonMark 43, 77).
    var read = page("***\n---\n___\n")
    read.forgetSource()
    #expect(read.markdown() == "***\n---\n---\n")
    #expect(page(read.markdown()).blocks.map(\.kind) == [.divider, .divider, .divider])
    #expect(page(read.markdown()).frontMatter.isEmpty)
    // Under front matter, and anywhere but first, it is `---`.
    var headed = page("---\ntitle: T\n---\n***\n")
    headed.forgetSource()
    #expect(headed.markdown() == "---\ntitle: T\n---\n---\n")
}

@Test func aSetextHeadingOfSeveralLinesKeepsItsLines() {
    var one = page("Foo *bar\nbaz*\n====\n")
    one.forgetSource()
    #expect(one.markdown() == "Foo *bar\nbaz*\n===\n")
    #expect(page(one.markdown()).blocks == one.blocks)
    var two = page("Foo\nBar\n---\n")
    two.forgetSource()
    #expect(two.markdown() == "Foo\nBar\n---\n")
    // A level 3 heading has no such form: its lines are joined.
    var three = Page()
    three.blocks = [Block(kind: .heading(level: 3), text: InlineText("a\nb"))]
    #expect(three.markdown() == "### a b\n")
    // A closing run of `#` in the text is escaped so it stays text.
    var hashes = Page()
    hashes.blocks = [Block(kind: .heading(level: 2), text: InlineText("C #"))]
    #expect(hashes.markdown() == "## C \\#\n")
    #expect(page(hashes.markdown()).blocks == hashes.blocks)
}

@Test func aNewBlockDoesNotBorrowAListItemsGap() {
    // The gap between two items is none; a code block after the list still gets its blank line.
    var read = page("- a\n- b\n")
    read.blocks.append(Block(kind: .code(language: nil), text: InlineText("x")))
    #expect(read.markdown() == "- a\n- b\n\n```\nx\n```\n")
    var paragraph = page("- a\n- b\n")
    paragraph.blocks.append(Block(kind: .paragraph, text: InlineText("p")))
    #expect(paragraph.markdown() == "- a\n- b\n\np\n")
}

@Test func mixedNestedListsReadAsChildrenAndRoundTrip() {
    let sources = [
        // Depth 1: a numbered list after bullets under one item, then more.
        "- a\n  - b\n  - c\n  1. d\n  2. e\n- f\n",
        // Depth 1 with a to-do list and a blank line between the lists.
        "1. a\n   - [ ] b\n\n   1. c\n   2. d\n2. e\n",
        // Depth 2.
        "- a\n  - b\n    - c\n    1. d\n  2. e\n",
        // The top level: a bullet list directly followed by a numbered list.
        "- a\n- b\n1. c\n2. d\n",
        "- a\n- b\n\n3. c\n4. d\n\n* e\n"
    ]
    for source in sources {
        var read = Page(markdown: source)
        #expect(!hasRaw(read), "\(source.debugDescription)")
        #expect(Array(read.data()) == bytes(source))
        #expect(tiled(read) == bytes(source))
        read.forgetSource()
        let back = Page(markdown: read.markdown())
        #expect(back.blocks == read.blocks, "\(source.debugDescription) -> \(read.markdown().debugDescription)")
    }
    let first = Page(markdown: sources[0]).blocks[0]
    #expect(first.children.map(\.kind) == [.bullet, .bullet, .numbered, .numbered])
    #expect(first.children.map(\.text.string) == ["b", "c", "d", "e"])
    #expect(Page(markdown: sources[3]).blocks.map(\.kind) == [.bullet, .bullet, .numbered, .numbered])
    // A numbered item after a numbered item of another original list counts on from it, and a changed item of the
    // second list copies that list's own numbering.
    var numbered = Page(markdown: sources[4])
    numbered.blocks[3].source = nil
    #expect(numbered.markdown() == "- a\n- b\n\n3. c\n4. d\n\n* e\n")
    var added = Page(markdown: sources[0])
    added.blocks[0].children.append(Block(kind: .numbered, text: InlineText("g")))
    #expect(added.markdown() == "- a\n  - b\n  - c\n  1. d\n  2. e\n  3. g\n- f\n")
    // Rewritten, a bullet then a numbered item are two lists, and the numbered ones count up.
    var kinds = Page()
    kinds.blocks = [Block(kind: .bullet, text: InlineText("a"), children: [
        Block(kind: .bullet, text: InlineText("b")), Block(kind: .numbered, text: InlineText("c")),
        Block(kind: .numbered, text: InlineText("d"))])]
    #expect(kinds.markdown() == "- a\n  - b\n\n  1. c\n  2. d\n")
    #expect(Page(markdown: kinds.markdown()).blocks == kinds.blocks)
}

@Test func anEmptyQuoteIsAnEmptyQuote() {
    for source in [">\n", ">", "> \n", "a\n\n>\n\nb\n"] {
        let read = Page(markdown: source)
        #expect(read.blocks.contains { $0.kind == .quote && $0.text.string.isEmpty }, "\(source.debugDescription)")
        #expect(Array(read.data()) == bytes(source))
        #expect(tiled(read) == bytes(source))
    }
    var built = Page()
    built.blocks = [Block(kind: .quote)]
    #expect(built.markdown() == ">\n")
    #expect(Page(markdown: built.markdown()).blocks == built.blocks)
    #expect(Page(markdown: "> a\n>\n> b\n").blocks.map(\.kind) == [.raw])
}
