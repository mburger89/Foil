import Foundation
import Testing
@testable import FoilCore

private func read(_ markdown: String) -> Page { Page(markdown: markdown) }

/// The input rebuilt from what the page kept: the byte order mark, the front matter, then each gap and source in
/// document order, then the tail.
private func tiled(_ page: Page) -> [UInt8] {
    var out: [UInt8] = page.byteOrderMark ? [0xEF, 0xBB, 0xBF] : []
    out += page.original[page.headerRange]
    for (block, _) in page.flattened {
        if let gap = block.gapBefore { out += page.original[gap] }
        if let source = block.source { out += page.original[source] }
    }
    out += page.original[page.tail]
    return out
}

private let tileDocuments: [String] = [
    "", "\n", "\n\n\n", "# T\n\npara\n",
    "# T\r\n\r\npara one\r\nline two\r\n\r\n- a\r\n- b\r\n",
    "no final newline", "para\n\n- a\n- b",
    "- a\n  - b\n    - [ ] c\n    - [x] d\n  - e\n- f\n\n\n1. x\n   1. y\n2. z\n\ntail\n\n\n",
    "---\ntitle: x\n---\n\nbody\n\n- a\n  - b\n",
    "---\r\ntitle: x\r\n---\r\n# H\r\n\r\n> q\r\n\r\n```swift\r\nlet a = 1\r\n```\r\n",
    "| a | b |\n|---|---|\n| 1 | 2 |\n\n<div>\nhi\n</div>\n\n---\n\n![alt](p.png)\n",
    "- a\n\n  para in item\n- b\n\n\ttext\n"
]

@Test func eachKindIsRead() {
    #expect(read("hello\n").blocks.map(\.kind) == [.paragraph])
    #expect(read("hello\n").blocks[0].text.string == "hello")
    #expect(read("# One\n\n### Three\n").blocks.map(\.kind) == [.heading(level: 1), .heading(level: 3)])
    #expect(read("Setext\n======\n").blocks.map(\.kind) == [.heading(level: 1)])
    let code = read("```swift\nlet a = 1\n```\n").blocks[0]
    #expect(code.kind == .code(language: "swift"))
    #expect(code.text.string == "let a = 1")
    #expect(code.text.runs.isEmpty)
    #expect(read("---\n").blocks.map(\.kind) == [.divider])
    #expect(read("***\n").blocks.map(\.kind) == [.divider])
    let table = read("| a | b |\n|---|---|\n| 1 | 2 |\n").blocks[0]
    #expect(table.kind == .raw)
    #expect(table.text.string == "| a | b |\n|---|---|\n| 1 | 2 |")
    let quote = read("> some *words*\n").blocks[0]
    #expect(quote.kind == .quote)
    #expect(quote.text.string == "some words")
    #expect(read("> a\n>\n> b\n").blocks.map(\.kind) == [.raw])
    #expect(read("> # h\n").blocks.map(\.kind) == [.raw])
    #expect(read("![a pic](images/p.png)\n").blocks.map(\.kind) == [.image(alt: "a pic", path: "images/p.png")])
    #expect(read("![a pic](images/p.png) and text\n").blocks.map(\.kind) == [.paragraph])
    let list = read("- a\n- b\n").blocks
    #expect(list.map(\.kind) == [.bullet, .bullet])
    #expect(list.map(\.text.string) == ["a", "b"])
    #expect(read("1. a\n2. b\n").blocks.map(\.kind) == [.numbered, .numbered])
    let todos = read("- [ ] a\n- [x] b\n- [X] c\n").blocks.map(\.kind)
    #expect(todos == [.todo(checked: false), .todo(checked: true), .todo(checked: true)])
    #expect(read("1. [x] a\n").blocks.map(\.kind) == [.todo(checked: true)])
    #expect(read("- [x] a\n").blocks[0].text.string == "a")
}

@Test func rawParagraphsAreKeptAsFound() {
    let sources = ["<div>\nhi\n</div>\n", "<!-- c -->\n", "<?php ?>\n", "</div>\n",
        "[ref]: http://x.com\n", "[^1]: A note.\n", "$$\nx = 1\n$$\n"]
    for source in sources {
        let blocks = read(source).blocks
        #expect(blocks.map(\.kind) == [.raw], "\(source.debugDescription)")
        #expect(blocks.first?.text.string == String(source.dropLast()), "\(source.debugDescription)")
    }
    #expect(read("a < b\n").blocks.map(\.kind) == [.paragraph])
    #expect(read("[link](x.md) text\n").blocks.map(\.kind) == [.paragraph])
}

@Test func anEmptyToDoIsATodoWithEmptyText() {
    for (source, checked) in [("- [ ]\n", false), ("- [x]\n", true), ("- [ ]", false), ("- a\n- [ ]\n- b\n", false)] {
        let todos = read(source).blocks.filter { $0.kind == .todo(checked: checked) }
        #expect(todos.count == 1, "\(source.debugDescription)")
        #expect(todos.first?.text.string == "", "\(source.debugDescription)")
        #expect(todos.first?.text.runs.isEmpty == true)
    }
    #expect(read("- a\n- [ ]\n- b\n").blocks.map(\.kind) == [.bullet, .todo(checked: false), .bullet])
}

@Test func inlineStylesBecomeRuns() throws {
    let text = read("a **b** *c* ~~d~~ `e` [f](g.md)\n").blocks[0].text
    #expect(text.string == "a b c d e f")
    #expect(text.runs == [
        InlineRun(range: 2..<3, style: .bold),
        InlineRun(range: 4..<5, style: .italic),
        InlineRun(range: 6..<7, style: .strikethrough),
        InlineRun(range: 8..<9, style: .code),
        InlineRun(range: 10..<11, link: "g.md")
    ])
    // A link destination is used as the inline runs give it.
    let spaced = read("[x](<a b.md>)\n").blocks[0].text
    #expect(spaced.runs.first?.link == "a%20b.md")
    // Runs count Characters, not UTF-8 bytes or scalars.
    let emoji = read("é👨‍👩‍👧 **b**\n").blocks[0].text
    #expect(emoji.string == "é👨‍👩‍👧 b")
    #expect(emoji.runs == [InlineRun(range: 3..<4, style: .bold)])
}

@Test func nestedListsBecomeChildren() {
    let source = "- a\n  1. b\n     - [ ] c\n     - [x] d\n  2. e\n- f\n"
    let page = read(source)
    let blocks = page.blocks
    #expect(blocks.map(\.kind) == [.bullet, .bullet])
    let a = blocks[0]
    #expect(a.text.string == "a")
    #expect(a.children.map(\.kind) == [.numbered, .numbered])
    #expect(a.children[0].text.string == "b")
    #expect(a.children[0].children.map(\.kind) == [.todo(checked: false), .todo(checked: true)])
    #expect(a.children[0].children.map(\.text.string) == ["c", "d"])
    #expect(a.children[1].children.isEmpty)
    #expect(blocks[1].children.isEmpty)
    let flat = page.flattened
    #expect(flat.map(\.depth) == [0, 1, 2, 2, 1, 0])
    #expect(flat.map(\.block.text.string) == ["a", "b", "c", "d", "e", "f"])
    #expect(page.block(a.children[0].children[1].id)?.text.string == "d")
    #expect(page.block(BlockID()) == nil)
}

@Test func aListItemHoldingCodeMakesTheWholeListRaw() {
    let source = "- a\n- b\n\n  ```\n  code\n  ```\n- c\n"
    let blocks = read(source).blocks
    #expect(blocks.map(\.kind) == [.raw])
    #expect(blocks[0].text.string == "- a\n- b\n\n  ```\n  code\n  ```\n- c")
    // A deep unqualified item makes the whole top-level list raw.
    #expect(read("- a\n  - b\n    > q\n    > r\n\n    para\n").blocks.map(\.kind) == [.raw])
    // An item with two paragraphs, or a list not followed by exactly one paragraph, is raw.
    #expect(read("- a\n\n  b\n").blocks.map(\.kind) == [.raw])
}

@Test func tabIndentedAndStarBulletListsAreRead() {
    #expect(read("* a\n* b\n").blocks.map(\.kind) == [.bullet, .bullet])
    #expect(read("+ a\n+ b\n").blocks.map(\.kind) == [.bullet, .bullet])
    #expect(read("1) a\n2) b\n").blocks.map(\.kind) == [.numbered, .numbered])
    let nested = read("- a\n\t- b\n\t\t- c\n").blocks
    #expect(nested.count == 1)
    #expect(nested[0].children.count == 1)
    #expect(nested[0].children[0].children.map(\.text.string) == ["c"])
    #expect(read("* a\n\t* b\n").flattened.map(\.depth) == [0, 1])
}

@Test(arguments: tileDocuments) func rangesAndGapsTileTheBody(_ source: String) {
    #expect(tiled(read(source)) == Array(source.utf8))
}

@Test func rangesAndGapsTileTheBodyWithAByteOrderMark() throws {
    let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
    // Without front matter the mark is part of the first gap.
    let plain = Array("# T\n\ntext\n".utf8)
    let page = try Page(data: Data(bom + plain))
    #expect(!page.byteOrderMark)
    #expect(page.blocks.map(\.kind) == [.heading(level: 1), .paragraph])
    #expect(page.blocks[0].text.string == "T")
    #expect(page.blocks[0].gapBefore.map { Array(page.original[$0]) } == bom)
    #expect(tiled(page) == bom + plain)
    // With front matter it comes before it.
    let withHeader = Array("---\ntitle: x\n---\n\nbody\n".utf8)
    let headed = try Page(data: Data(bom + withHeader))
    #expect(headed.byteOrderMark)
    #expect(headed.frontMatter.keys == ["title"])
    #expect(headed.blocks.map(\.kind) == [.paragraph])
    #expect(tiled(headed) == bom + withHeader)
    // A page of only a mark.
    #expect(tiled(try Page(data: Data(bom))) == bom)
}

@Test func theLineEndingIsTheFirstTerminatorFound() {
    #expect(read("a\r\nb\n").lineEnding == .crlf)
    #expect(read("a\nb\r\n").lineEnding == .lf)
    #expect(read("no terminator").lineEnding == .lf)
    #expect(read("---\r\nid: 1\r\n---\nbody\n").lineEnding == .crlf)
    #expect(Page().lineEnding == .lf)
}

@Test func invalidUTF8Throws() {
    #expect(throws: PageError.notUTF8) { try Page(data: Data([0x61, 0xFF])) }
    #expect(throws: PageError.notUTF8) { try Page(data: Data([0xEF, 0xBB, 0xBF, 0xFF])) }
    #expect((try? Page(data: Data("héllo\n".utf8)))?.blocks.count == 1)
}

@Test func aByteOrderMarkIsKept() throws {
    let page = try Page(data: Data([0xEF, 0xBB, 0xBF] + Array("hello\n".utf8)))
    #expect(page.blocks.count == 1)
    #expect(page.blocks[0].text.string == "hello")
    #expect(page.blocks[0].source == 3..<9)
    #expect(page.blocks[0].gapBefore == 0..<3)
}

@Test func frontMatterIsReadAndTheBodyFollowsIt() {
    let page = read("---\ntitle: x\n---\n\n# T\n")
    #expect(page.frontMatter.keys == ["title"])
    #expect(page.blocks.map(\.kind) == [.heading(level: 1)])
    #expect(page.blocks[0].gapBefore.map { Array(page.original[$0]) } == [10])
    #expect(Page().blocks.isEmpty)
    #expect(Page().frontMatter.isEmpty)
}

@Test func anEmptyListItemIsAnEmptyBlock() {
    func check(_ source: String, kinds: [BlockKind], texts: [String], childKinds: [[BlockKind]]) {
        let page = read(source)
        #expect(page.blocks.map(\.kind) == kinds, "\(source.debugDescription)")
        #expect(page.blocks.map(\.text.string) == texts, "\(source.debugDescription)")
        #expect(page.blocks.map { $0.children.map(\.kind) } == childKinds, "\(source.debugDescription)")
        #expect(tiled(page) == Array(source.utf8), "\(source.debugDescription)")
    }
    check("-\n", kinds: [.bullet], texts: [""], childKinds: [[]])
    check("- a\n-\n- b\n", kinds: [.bullet, .bullet, .bullet], texts: ["a", "", "b"], childKinds: [[], [], []])
    check("1.\n", kinds: [.numbered], texts: [""], childKinds: [[]])
    check("-\n  - child\n", kinds: [.bullet], texts: [""], childKinds: [[.bullet]])
    let parent = read("-\n  - child\n").blocks[0]
    #expect(parent.source == 0..<2)
    #expect(parent.children[0].text.string == "child")
    #expect(read("-").blocks.map(\.kind) == [.bullet])
}

@Test func anAutolinkAtTheStartIsAParagraph() {
    let site = read("<https://example.com> is a site\n").blocks
    #expect(site.map(\.kind) == [.paragraph])
    #expect(site[0].text.runs.first?.link != nil)
    let mail = read("<me@example.com> wrote\n").blocks
    #expect(mail.map(\.kind) == [.paragraph])
    #expect(mail[0].text.runs.first?.link != nil)
    #expect(read("<div>x</div>\n").blocks.map(\.kind) == [.raw])
    #expect(read("<span class=\"a\">\n").blocks.map(\.kind) == [.raw])
}
