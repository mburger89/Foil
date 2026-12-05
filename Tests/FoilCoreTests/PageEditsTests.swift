import Foundation
import Testing
@testable import FoilCore

// MARK: Helpers

private func page(_ markdown: String) -> Page { Page(markdown: markdown) }

/// `#expect` cannot hold a call that mutates the page, so the call is made here.
private func check(_ condition: Bool, sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(condition, sourceLocation: sourceLocation)
}

private func bytes(_ string: String) -> [UInt8] { Array(string.utf8) }

/// The block at `path` (indexes into `blocks`, then `children`).
private func block(_ page: Page, _ path: Int...) -> Block {
    var blocks = page.blocks
    var found: Block?
    for index in path {
        found = blocks[index]
        blocks = blocks[index].children
    }
    return found!
}

private func blockID(_ page: Page, _ path: Int...) -> BlockID {
    var blocks = page.blocks
    var found: Block?
    for index in path {
        found = blocks[index]
        blocks = blocks[index].children
    }
    return found!.id
}

private func paragraph(_ text: String) -> Block { Block(kind: .paragraph, text: InlineText(text)) }

private func bullet(_ text: String, _ children: [Block] = []) -> Block {
    Block(kind: .bullet, text: InlineText(text), children: children)
}

/// Every block with its kind and text, depth first: what a test compares after a reload.
private func outline(_ blocks: [Block], _ depth: Int = 0) -> [String] {
    blocks.flatMap { block in
        [String(repeating: " ", count: depth) + "\(block.kind) \(block.text.string.debugDescription)"] + outline(block.children, depth + 1)
    }
}

// MARK: One block's lines

@Test func editingOneBlockChangesOnlyItsLines() {
    let source = "* one\n* two\n* three\n\n\nSetext heading\n==============\n\nFirst paragraph\n\n    indented code\n\n"
        + "Second paragraph\nspans two lines\n\n\n\nThird paragraph\n"
    var read = page(source)
    let target = read.blocks.first { $0.text.string.hasPrefix("Second") }!.id
    read.setText(InlineText("Changed text", runs: [InlineRun(range: 8..<12, style: .bold)]), of: target)
    #expect(read.markdown() == "* one\n* two\n* three\n\n\nSetext heading\n==============\n\nFirst paragraph\n\n    indented code\n\n"
        + "Changed **text**\n\n\n\nThird paragraph\n")
    // The blocks beside it keep their bytes and their source.
    for index in read.blocks.indices where read.blocks[index].id != target {
        #expect(read.blocks[index].source != nil, "block \(index)")
    }
}

@Test func aRewrittenListItemCopiesItsList() {
    var star = page("* a\n* b\n* c\n")
    star.setText(InlineText("B"), of: blockID(star, 1))
    #expect(star.markdown() == "* a\n* B\n* c\n")
    var ones = page("1. a\n1. b\n1. c\n")
    ones.setText(InlineText("B"), of: blockID(ones, 1))
    #expect(ones.markdown() == "1. a\n1. B\n1. c\n")
    var paren = page("1) a\n2) b\n3) c\n")
    paren.setText(InlineText("B"), of: blockID(paren, 1))
    #expect(paren.markdown() == "1) a\n2) B\n3) c\n")
    var plus = page("+ a\n+ b\n")
    plus.setKind(.todo(checked: true), of: blockID(plus, 1))
    #expect(plus.markdown() == "+ a\n+ [x] b\n")
}

@Test func aNewItemInATightListStaysTightAndInALooseListStaysLoose() {
    var tight = page("- a\n- b\n")
    tight.insert(bullet("new"), toParent: nil, after: blockID(tight, 0))
    #expect(tight.markdown() == "- a\n- new\n- b\n")
    var loose = page("- a\n\n- b\n")
    loose.insert(bullet("new"), toParent: nil, after: blockID(loose, 0))
    #expect(loose.markdown() == "- a\n\n- new\n\n- b\n")
    // A split makes its new item the same way.
    var tightSplit = page("- a\n- b\n")
    tightSplit.split(blockID(tightSplit, 1), at: 1)
    #expect(tightSplit.markdown() == "- a\n- b\n-\n")
    var looseSplit = page("- a\n\n- b\n")
    looseSplit.split(blockID(looseSplit, 1), at: 1)
    #expect(looseSplit.markdown() == "- a\n\n- b\n\n-\n")
    // The first item of a page has no gap of its own to lend.
    var heading = page("# Title\n")
    heading.insert(paragraph("text"), toParent: nil, after: blockID(heading, 0))
    #expect(heading.markdown() == "# Title\n\ntext\n")
}

// MARK: split

@Test func splitFollowsTheKindRules() {
    var list = page("- ab\n")
    let newBullet = list.split(blockID(list, 0), at: 1)
    #expect(list.markdown() == "- a\n- b\n")
    #expect(list.blocks[1].id == newBullet)
    #expect(list.blocks[0].id != newBullet)

    var numbered = page("1. ab\n2. cd\n")
    numbered.split(blockID(numbered, 1), at: 1)
    #expect(numbered.markdown() == "1. ab\n2. c\n3. d\n")
    #expect(numbered.blocks.map(\.kind) == [.numbered, .numbered, .numbered])

    var todo = page("- [x] ab\n")
    todo.split(blockID(todo, 0), at: 1)
    #expect(todo.markdown() == "- [x] a\n- [ ] b\n")
    #expect(todo.blocks.map(\.kind) == [.todo(checked: true), .todo(checked: false)])

    // Every other kind gives a paragraph.
    var heading = page("# Title\n")
    heading.split(blockID(heading, 0), at: 2)
    #expect(heading.blocks.map(\.kind) == [.heading(level: 1), .paragraph])
    #expect(heading.blocks.map(\.text.string) == ["Ti", "tle"])
    #expect(heading.markdown() == "# Ti\n\ntle\n")
    var quote = page("> ab\n")
    quote.split(blockID(quote, 0), at: 1)
    #expect(quote.markdown() == "> a\n\nb\n")
    var para = page("ab\n")
    para.split(blockID(para, 0), at: 1)
    #expect(para.markdown() == "a\n\nb\n")

    // At offset 0 the first block is an empty one of the original kind.
    var front = page("- ab\n")
    front.split(blockID(front, 0), at: 0)
    #expect(front.markdown() == "-\n- ab\n")
    #expect(front.blocks.map(\.kind) == [.bullet, .bullet])
    // Past the text clamps to the end.
    var past = page("- ab\n")
    past.split(blockID(past, 0), at: 99)
    #expect(past.blocks.map(\.text.string) == ["ab", ""])
}

@Test func splitMovesTheChildrenToTheSecondHalfUnlessItSplitsAtTheEnd() {
    var end = page("- a\n  - x\n")
    end.split(blockID(end, 0), at: 1)
    #expect(end.markdown() == "- a\n  - x\n-\n")
    #expect(end.blocks[0].children.count == 1)
    #expect(end.blocks[1].children.isEmpty)

    var middle = page("- ab\n  - x\n")
    middle.split(blockID(middle, 0), at: 1)
    #expect(middle.markdown() == "- a\n- b\n  - x\n")
    #expect(middle.blocks[0].children.isEmpty)
    #expect(middle.blocks[1].children.map(\.text.string) == ["x"])
    // The child's lines are untouched.
    #expect(middle.blocks[1].children[0].source != nil)
}

@Test func aSplitInsideAStyledRunLeavesBothHalvesStyledAndOffsetsCountCharacters() {
    var read = page("a👨‍👩‍👧**bc**\n")
    #expect(read.blocks[0].text.runs == [InlineRun(range: 2..<4, style: .bold)])
    read.split(blockID(read, 0), at: 3)
    #expect(read.blocks.map(\.text.string) == ["a👨‍👩‍👧b", "c"])
    #expect(read.blocks[0].text.runs == [InlineRun(range: 2..<3, style: .bold)])
    #expect(read.blocks[1].text.runs == [InlineRun(range: 0..<1, style: .bold)])
    #expect(page(read.markdown()).blocks == read.blocks)
}

@Test func aSplitAtTheEndKeepsTheFirstHalfsBytesAndAnEmptyJoinKeepsTheSurvivors() {
    var split = page("Title\n=====\n\n* a\n* b\n")
    split.split(blockID(split, 0), at: 5)
    split.split(blockID(split, 3), at: 1)
    #expect(split.markdown() == "Title\n=====\n\n* a\n* b\n*\n")
    #expect(split.blocks[0].source != nil)
    // Joining an empty block leaves the block it joins as it was.
    var join = page("Title\n=====\n\npara\n")
    join.insert(Block(kind: .paragraph), toParent: nil, after: blockID(join, 1))
    let empty = join.blocks[2].id
    check(join.join(empty)?.offset == 4)
    #expect(join.blocks[1].source != nil)
    #expect(join.markdown() == "Title\n=====\n\npara\n")
}

// MARK: join

@Test func joinPutsTheSeamWhereTheTextsMeet() {
    var plain = page("ab\n\n**cd**\n")
    let joined = plain.join(blockID(plain, 1))
    #expect(joined?.into == plain.blocks[0].id)
    #expect(joined?.offset == 2)
    #expect(plain.blocks.count == 1)
    #expect(plain.blocks[0].text.string == "abcd")
    #expect(plain.blocks[0].text.runs == [InlineRun(range: 2..<4, style: .bold)])
    #expect(plain.markdown() == "ab**cd**\n")

    var heading = page("p\n\n# H\n")
    check(heading.join(blockID(heading, 1))?.offset == 1)
    #expect(heading.markdown() == "pH\n")

    // The block before it in document order, which may be a child.
    var nested = page("- a\n  - x\n- b\n")
    check(nested.join(blockID(nested, 1))?.into == block(nested, 0, 0).id)
    #expect(nested.markdown() == "- a\n  - xb\n")
}

@Test func joinRefusesWhereThereIsNoTextToJoin() {
    var first = page("a\n\nb\n")
    check(first.join(blockID(first, 0)) == nil)
    var divider = page("a\n\n---\n\ncd\n")
    check(divider.join(blockID(divider, 2)) == nil)
    check(divider.join(blockID(divider, 1)) == nil)
    #expect(divider.markdown() == "a\n\n---\n\ncd\n")
    #expect(divider.blocks.count == 3)
}

@Test func joinMovesChildren() {
    // The survivor holds children: they follow its own.
    var held = page("- a\n- b\n  - y\n  - z\n")
    check(held.join(blockID(held, 1))?.offset == 1)
    #expect(held.markdown() == "- ab\n  - y\n  - z\n")
    var both = page("- a\n  - x\n- b\n  - y\n")
    // The block before `b` is `x`, a leaf: it takes `y`.
    check(both.join(blockID(both, 1))?.into == block(both, 0, 0).id)
    #expect(both.markdown() == "- a\n  - xb\n    - y\n")
    // The survivor holds none: they follow it as siblings at its depth.
    var lifted = page("p\n\n- b\n  - y\n  - z\n")
    check(lifted.join(blockID(lifted, 1))?.offset == 1)
    #expect(lifted.markdown() == "pb\n\n- y\n- z\n")
    #expect(lifted.blocks.map(\.kind) == [.paragraph, .bullet, .bullet])
}

// MARK: indent, outdent

@Test func indentAndOutdentRewriteTheSubtreeOnly() {
    var read = page("- a\n- b\n  - b1\n  - b2\n- c\n")
    check(read.indent(blockID(read, 1)))
    #expect(read.markdown() == "- a\n  - b\n    - b1\n    - b2\n- c\n")
    // The item and its two descendants are rewritten; the others keep their source.
    #expect(block(read, 0).source != nil)
    #expect(block(read, 0, 0).source == nil)
    #expect(block(read, 0, 0, 0).source == nil)
    #expect(block(read, 0, 0, 1).source == nil)
    #expect(block(read, 1).source != nil)

    var back = read
    check(back.outdent(blockID(back, 0, 0)))
    #expect(back.markdown() == "- a\n- b\n  - b1\n  - b2\n- c\n")
    // `b1` and `b2` come back as they were written.
    #expect(page(back.markdown()).blocks == back.blocks)
}

@Test func outdentMakesTheLaterSiblingsChildren() {
    var read = page("- a\n  - b\n  - c\n  - d\n- e\n")
    check(read.outdent(blockID(read, 0, 1)))
    #expect(read.markdown() == "- a\n  - b\n- c\n  - d\n- e\n")
    #expect(read.blocks.map(\.text.string) == ["a", "c", "e"])
    #expect(read.blocks[1].children.map(\.text.string) == ["d"])
    // `d` is still at the same depth, and its lines are untouched.
    #expect(block(read, 1, 0).source != nil)
    #expect(block(read, 0, 0).source != nil)
    #expect(block(read, 1).source == nil)
}

@Test func indentAndOutdentRefuseWhatTheyCannotDo() {
    var read = page("para\n\n- a\n- b\n\n1. n\n")
    check(!read.indent(blockID(read, 0)))   // not a list item
    check(!read.indent(blockID(read, 1)))   // the block before it is a paragraph
    check(!read.outdent(blockID(read, 2)))  // not a child
    check(!read.outdent(blockID(read, 0)))
    #expect(read.markdown() == "para\n\n- a\n- b\n\n1. n\n")
    #expect(read.flattened.allSatisfy { $0.block.source != nil })
    // A numbered item can go under a bullet: any list item is a list item.
    check(read.indent(blockID(read, 3)))
    #expect(read.markdown() == "para\n\n- a\n- b\n  1. n\n")
}

// MARK: move, insert, remove

@Test func aMoveAtTheSameDepthKeepsTheBlocksBytes() {
    var read = page("# H\n\nfirst\n\n\n\nsecond\n")
    check(read.move(blockID(read, 2), toParent: nil, after: nil))
    #expect(read.markdown() == "second\n\n# H\n\nfirst\n")
    #expect(read.blocks.allSatisfy { $0.source != nil })

    // List items keep their own bullets.
    var items = page("* a\n- b\n+ c\n")
    check(items.move(blockID(items, 0), toParent: nil, after: blockID(items, 2)))
    #expect(items.markdown() == "- b\n+ c\n* a\n")
    #expect(items.blocks.allSatisfy { $0.source != nil })

    // A block's children move with it.
    var tree = page("- a\n  - a1\n- b\n")
    check(tree.move(blockID(tree, 0), toParent: nil, after: blockID(tree, 1)))
    #expect(tree.markdown() == "- b\n- a\n  - a1\n")
    #expect(block(tree, 1, 0).source != nil)

    // Moving a block to where it already is changes nothing.
    var same = page("a\n\n\nb\n")
    check(same.move(blockID(same, 1), toParent: nil, after: blockID(same, 0)))
    #expect(same.markdown() == "a\n\n\nb\n")
}

@Test func aMoveToAnotherDepthRewritesTheBlockAndItsChildren() {
    var read = page("- a\n- b\n- c\n  - c1\n")
    check(read.move(blockID(read, 2), toParent: blockID(read, 0), after: nil))
    #expect(read.markdown() == "- a\n  - c\n    - c1\n- b\n")
    #expect(block(read, 0, 0).source == nil)
    #expect(block(read, 0, 0, 0).source == nil)
    #expect(block(read, 1).source != nil)
}

@Test func aMoveRefusesWhatCannotBeDone() {
    var read = page("para\n\n- a\n  - a1\n- b\n")
    let before = read.markdown()
    check(!read.move(blockID(read, 1), toParent: blockID(read, 1), after: nil))              // into itself
    check(!read.move(blockID(read, 1), toParent: blockID(read, 1, 0), after: nil))           // into its own subtree
    check(!read.move(blockID(read, 2), toParent: blockID(read, 0), after: nil))              // a paragraph holds no children
    check(!read.move(blockID(read, 0), toParent: blockID(read, 1), after: nil))              // a paragraph under an item
    check(!read.move(blockID(read, 2), toParent: blockID(read, 1), after: blockID(read, 2))) // after a block that is no child
    check(!read.move(blockID(read, 2), toParent: nil, after: blockID(read, 1, 0)))           // after a child, at top level
    check(!read.move(blockID(read, 2), toParent: nil, after: blockID(read, 2)))              // after itself
    check(!read.move(BlockID(), toParent: nil, after: nil))
    check(!read.move(blockID(read, 2), toParent: BlockID(), after: nil))
    check(!read.move(blockID(read, 2), toParent: nil, after: BlockID()))
    #expect(read.markdown() == before)
}

@Test func insertPlacesTheBlockAndRefusesWhatCannotHoldIt() {
    var read = page("a\n\nb\n")
    read.insert(paragraph("new"), toParent: nil, after: nil)
    #expect(read.markdown() == "new\n\na\n\nb\n")
    var list = page("- a\n")
    list.insert(bullet("b"), toParent: blockID(list, 0), after: nil)
    #expect(list.markdown() == "- a\n  - b\n")
    // A paragraph holds no children, and no child of an item is a paragraph; an unknown id is ignored.
    var refused = page("p\n\n- a\n")
    refused.insert(bullet("x"), toParent: blockID(refused, 0), after: nil)
    refused.insert(paragraph("x"), toParent: blockID(refused, 1), after: nil)
    refused.insert(bullet("x"), toParent: BlockID(), after: nil)
    refused.insert(bullet("x"), toParent: nil, after: BlockID())
    #expect(refused.markdown() == "p\n\n- a\n")
    // A block already in the page cannot be inserted twice.
    refused.insert(refused.blocks[0], toParent: nil, after: nil)
    #expect(refused.blocks.count == 2)
}

@Test func removeLeavesNoStrayBlankLine() {
    var middle = page("a\n\nb\n\nc\n")
    middle.remove(blockID(middle, 1))
    #expect(middle.markdown() == "a\n\nc\n")
    var first = page("a\n\nb\n\nc\n")
    first.remove(blockID(first, 0))
    #expect(first.markdown() == "b\n\nc\n")
    var last = page("a\n\nb\n\nc\n")
    last.remove(blockID(last, 2))
    #expect(last.markdown() == "a\n\nb\n")
    var items = page("- a\n- b\n- c\n")
    items.remove(blockID(items, 1))
    #expect(items.markdown() == "- a\n- c\n")
    var nested = page("- a\n  - x\n  - y\n- b\n")
    nested.remove(blockID(nested, 0, 0))
    #expect(nested.markdown() == "- a\n  - y\n- b\n")
    var withChildren = page("- a\n  - x\n- b\n")
    withChildren.remove(blockID(withChildren, 0))
    #expect(withChildren.markdown() == "- b\n")
    var only = page("a\n")
    only.remove(blockID(only, 0))
    #expect(only.markdown() == "")
    // Leading blank lines stay where they were, not between the survivors.
    var leading = page("\n\na\n\nb\n")
    leading.remove(blockID(leading, 0))
    #expect(leading.markdown() == "\n\nb\n")
    var front = page("---\ntitle: T\n---\n\na\n\nb\n")
    front.remove(blockID(front, 0))
    #expect(front.markdown() == "---\ntitle: T\n---\n\nb\n")
}

@Test func theMarkOfAPageWithAByteOrderMarkStaysFirst() {
    var read = page("\u{FEFF}a\n\nb\n")
    read.remove(blockID(read, 0))
    #expect(Array(read.data()) == bytes("\u{FEFF}b\n"))
    var inserted = page("\u{FEFF}a\n\nb\n")
    inserted.insert(paragraph("n"), toParent: nil, after: nil)
    #expect(Array(inserted.data()) == bytes("\u{FEFF}n\n\na\n\nb\n"))
    var moved = page("\u{FEFF}a\n\nb\n")
    moved.move(blockID(moved, 1), toParent: nil, after: nil)
    #expect(Array(moved.data()) == bytes("\u{FEFF}b\n\na\n"))
    var empty = page("\u{FEFF}\n")
    empty.insert(paragraph("n"), toParent: nil, after: nil)
    #expect(Array(empty.data()) == bytes("\u{FEFF}n\n\n"))
}

// MARK: setKind, setText

@Test func setKindToAKindWithoutChildrenLiftsTheChildren() {
    var read = page("- a\n  - x\n    - x1\n  - y\n- z\n")
    read.setKind(.paragraph, of: blockID(read, 0))
    #expect(outline(read.blocks) == ["paragraph \"a\"", "bullet \"x\"", " bullet \"x1\"", "bullet \"y\"", "bullet \"z\""])
    #expect(read.markdown() == "a\n\n- x\n  - x1\n- y\n- z\n")
    // The lifted children changed depth, and so did their descendants.
    #expect(block(read, 1).source == nil)
    #expect(block(read, 1, 0).source == nil)
    #expect(block(read, 2).source == nil)
    #expect(block(read, 3).source != nil)
    #expect(page(read.markdown()).blocks == read.blocks)
}

@Test func setKindKeepsChildrenWhereTheNewKindHoldsThem() {
    var read = page("- a\n  - x\n")
    read.setKind(.numbered, of: blockID(read, 0))
    // The child is moved under the wider marker.
    #expect(read.markdown() == "1. a\n   - x\n")
    #expect(page(read.markdown()).blocks == read.blocks)
    var todo = page("- a\n  - x\n")
    todo.setKind(.todo(checked: true), of: blockID(todo, 0))
    #expect(todo.markdown() == "- [x] a\n  - x\n")
    #expect(block(todo, 0, 0).source != nil)
}

@Test func setKindRefusesANestedBlockBecomingAKindThatCannotBeNested() {
    var read = page("- a\n  - b\n")
    read.setKind(.paragraph, of: blockID(read, 0, 0))
    read.setKind(.heading(level: 2), of: blockID(read, 0, 0))
    #expect(read.markdown() == "- a\n  - b\n")
    // To a kind that holds children it is allowed.
    read.setKind(.numbered, of: blockID(read, 0, 0))
    #expect(read.markdown() == "- a\n  1. b\n")
}

@Test func setKindKeepsTheBlockReadable() {
    var read = page("**bold** text\n\n- [ ] item\n\n![pic](a.png)\n")
    // A heading level is clamped, a code block holds plain text, a divider and an image hold none.
    read.setKind(.heading(level: 9), of: blockID(read, 0))
    #expect(read.blocks[0].kind == .heading(level: 6))
    read.setKind(.code(language: "swift"), of: blockID(read, 1))
    #expect(read.blocks[1].text.runs.isEmpty)
    read.setKind(.divider, of: blockID(read, 2))
    #expect(read.blocks[2].text.string.isEmpty)
    #expect(page(read.markdown()).blocks == read.blocks)
}

@Test func aNoOpEditKeepsTheBytes() {
    let source = "# H\n\n* a\n* b\n  * c\n\n\npara\n"
    var read = page(source)
    let heading = blockID(read, 0)
    let item = blockID(read, 1)
    read.setText(InlineText("H"), of: heading)
    read.setKind(.heading(level: 1), of: heading)
    read.setKind(.bullet, of: item)
    read.setText(InlineText("a"), of: item)
    check(read.move(blockID(read, 2), toParent: nil, after: blockID(read, 1)))
    // A text kind that cannot hold text, an empty move, and refusals change nothing.
    check(!read.indent(blockID(read, 0)))
    check(!read.outdent(blockID(read, 3)))
    #expect(Array(read.data()) == bytes(source))
    #expect(read.flattened.allSatisfy { $0.block.source != nil })
    // A clamped heading level that equals the kind it has.
    var six = page("###### six\n")
    six.setKind(.heading(level: 7), of: blockID(six, 0))
    #expect(Array(six.data()) == bytes("###### six\n"))
    #expect(six.blocks[0].source != nil)
}

@Test func aChangedTextIsNotKeptAsItWas() {
    var read = page("# H\n\npara\n")
    read.setText(InlineText("Para"), of: blockID(read, 1))
    #expect(read.markdown() == "# H\n\nPara\n")
    #expect(read.blocks[1].source == nil)
    // A divider and an image carry no text.
    var divider = page("a\n\n---\n")
    divider.setText(InlineText("x"), of: blockID(divider, 1))
    #expect(divider.markdown() == "a\n\n---\n")
    // A code block keeps its text plain.
    var code = page("```\nx\n```\n")
    code.setText(InlineText("y", runs: [InlineRun(range: 0..<1, style: .bold)]), of: blockID(code, 0))
    #expect(code.blocks[0].text.runs.isEmpty)
    #expect(code.markdown() == "```\ny\n```\n")
}

// MARK: Writer rules the edits exposed

@Test func anEmptyItemUnderTextIsNotTakenForTheTextOrAnUnderline() {
    // `-` under a line of text is a setext underline and `1.` or `*` is more text, so the child starts after a blank line.
    for (kind, text) in [(BlockKind.bullet, "- p\n\n  -\n- q\n"), (.numbered, "- p\n\n  1.\n- q\n")] {
        var read = page("- p\n  - x\n- q\n")
        read.setKind(kind, of: blockID(read, 0, 0))
        read.setText(InlineText(), of: blockID(read, 0, 0))
        #expect(read.markdown() == text)
        #expect(page(read.markdown()).blocks == read.blocks)
    }
    // A sibling of an empty item is still next to it, and an empty item after a different list gets a blank line.
    var siblings = page("- a\n- b\n")
    siblings.insert(bullet(""), toParent: nil, after: blockID(siblings, 1))
    siblings.insert(Block(kind: .numbered), toParent: nil, after: blockID(siblings, 2))
    #expect(siblings.markdown() == "- a\n- b\n-\n\n1.\n")
    #expect(page(siblings.markdown()).blocks == siblings.blocks)
}

@Test func anEmptyItemsChildrenFollowItOnTheNextLine() {
    var read = page("- a\n\n  - x\n")
    read.setText(InlineText(), of: blockID(read, 0))
    #expect(read.markdown() == "-\n  - x\n")
    #expect(page(read.markdown()).blocks == read.blocks)
    var nested = Page()
    nested.blocks = [bullet("", [Block(kind: .numbered, children: [])])]
    #expect(nested.markdown() == "-\n  1.\n")
    #expect(page(nested.markdown()).blocks == nested.blocks)
}

@Test func anIndentedCodeBlockAfterAListItemIsWrittenAsAFence() {
    var read = page("# H\n\n    code\n\npara\n")
    read.setKind(.bullet, of: blockID(read, 0))
    #expect(read.markdown() == "- H\n\n```\ncode\n```\n\npara\n")
    #expect(page(read.markdown()).blocks == read.blocks)
    // As found in the file, after an item that does not hold it, it is kept.
    let found = "1. a\n\n  2. b\n\n    3. c\n"
    #expect(page(found).markdown() == found)
}

@Test func aDividerThatOpensAPageIsNotTakenForFrontMatter() {
    var read = page("a\n\n---\n\nb\n\n---\n\nc\n")
    read.remove(blockID(read, 0))
    #expect(read.markdown() == "***\n\nb\n\n---\n\nc\n")
    #expect(page(read.markdown()).blocks == read.blocks)
    // A page that opens with a divider that is no front matter keeps it as it was.
    var opening = page("---\ntext\n")
    opening.setText(InlineText("new"), of: blockID(opening, 1))
    #expect(opening.markdown() == "---\nnew\n")
    // With front matter the divider is written as it was.
    var framed = page("---\ntitle: T\n---\n\na\n\n---\n\nb\n")
    framed.remove(blockID(framed, 0))
    #expect(framed.markdown() == "---\ntitle: T\n---\n\n---\n\nb\n")
}

@Test func aBlockThatMeetsADifferentNeighbourKeepsABlankLineBetween() {
    var read = page("para\n# H\nmore\n")
    read.remove(blockID(read, 1))
    #expect(read.markdown() == "para\n\nmore\n")
    var setext = page("para\n\n# H\nSetext\n===\n")
    setext.remove(blockID(setext, 1))
    #expect(setext.markdown() == "para\n\nSetext\n===\n")
    #expect(page(setext.markdown()).blocks == setext.blocks)
}

@Test func childrenOfARewrittenItemKeepTheirLinesWhileTheyStillSitUnderItsText() {
    // A tab is four columns, under the text of `- `.
    var tabbed = page("- a\n\t- b\n")
    tabbed.setText(InlineText("A"), of: blockID(tabbed, 0))
    #expect(tabbed.markdown() == "- A\n\t- b\n")
    #expect(block(tabbed, 0, 0).source != nil)
    // Six columns is under the text of `1. ` but beyond that of `- `, where the child would turn into code.
    var deep = page("1. a\n      - b\n")
    #expect(deep.blocks[0].children.map(\.text.string) == ["b"])
    deep.setKind(.bullet, of: blockID(deep, 0))
    #expect(deep.markdown() == "- a\n  - b\n")
    #expect(page(deep.markdown()).blocks == deep.blocks)
}

// MARK: Line endings, unknown ids

@Test func aRewrittenBlockUsesThePagesLineEnding() {
    var read = page("# T\r\n\r\npara\r\n\r\n- a\r\n- b\r\n")
    read.setText(InlineText("one\ntwo"), of: blockID(read, 1))
    read.split(blockID(read, 2), at: 1)
    read.insert(Block(kind: .code(language: "x"), text: InlineText("c1\nc2")), toParent: nil, after: nil)
    let written = Array(read.data())
    #expect(written == bytes("```x\r\nc1\r\nc2\r\n```\r\n\r\n# T\r\n\r\none\r\ntwo\r\n\r\n- a\r\n-\r\n- b\r\n"))
    // Every LF is part of a CRLF.
    #expect(written.filter { $0 == 10 }.count == written.filter { $0 == 13 }.count)
}

@Test func operationsOnUnknownIdsDoNothing() {
    let source = "# H\n\n- a\n  - b\n\npara\n"
    var read = page(source)
    let blocks = read.blocks
    let known = blockID(read, 1)
    let unknown = BlockID()
    read.setText(InlineText("x"), of: unknown)
    read.setKind(.quote, of: unknown)
    let made = read.split(unknown, at: 0)
    #expect(read.block(made) == nil)
    check(read.join(unknown) == nil)
    check(!read.indent(unknown))
    check(!read.outdent(unknown))
    check(!read.move(unknown, toParent: nil, after: nil))
    check(!read.move(known, toParent: unknown, after: nil))
    check(!read.move(known, toParent: nil, after: unknown))
    read.insert(paragraph("x"), toParent: unknown, after: nil)
    read.insert(paragraph("x"), toParent: nil, after: unknown)
    read.remove(unknown)
    #expect(Array(read.data()) == bytes(source))
    #expect(read.blocks == blocks)
    #expect(read.flattened.allSatisfy { $0.block.source != nil })
}

// MARK: Random edit sequences

/// A text the inline writer can write and the reader read back as the same value: words of ASCII letters with single
/// spaces, and bold, italic, strikethrough, code or a link over whole words (`isReadable`, the predicate of
/// `InlineWriterTests`, decides).
private func readableText(_ generator: inout SeededGenerator, styled: Bool = true) -> InlineText {
    let words = ["ab", "cd", "efg", "h", "ijk", "lmno", "pq", "r"]
    let links = ["g.md", "a/b.md"]
    for _ in 0..<30 {
        let chosen = (0..<Int.random(in: 1...4, using: &generator)).map { _ in words.randomElement(using: &generator)! }
        var starts: [Int] = []
        var ends: [Int] = []
        var offset = 0
        for word in chosen {
            starts.append(offset)
            offset += word.count
            ends.append(offset)
            offset += 1
        }
        var runs: [InlineRun] = []
        if styled {
            for _ in 0..<Int.random(in: 0...2, using: &generator) {
                let first = Int.random(in: 0..<chosen.count, using: &generator)
                let last = Int.random(in: first..<chosen.count, using: &generator)
                let styles: [InlineStyle] = [.bold, .italic, .strikethrough, .code, [.bold, .italic], []]
                let link = Int.random(in: 0..<5, using: &generator) == 0 ? links.randomElement(using: &generator) : nil
                runs.append(InlineRun(range: starts[first]..<ends[last], style: styles.randomElement(using: &generator)!, link: link))
            }
        }
        let text = InlineText(chosen.joined(separator: " "), runs: runs)
        if isReadable(text) { return text }
    }
    return InlineText("ab")
}

private func randomKind(_ generator: inout SeededGenerator) -> BlockKind {
    let kinds: [BlockKind] = [
        .paragraph, .heading(level: 1), .heading(level: 2), .heading(level: 3), .heading(level: 6), .bullet, .bullet, .numbered,
        .numbered, .todo(checked: false), .todo(checked: true), .quote, .code(language: nil), .code(language: "swift"), .divider,
        .image(alt: "pic", path: "p/a.png")
    ]
    return kinds.randomElement(using: &generator)!
}

private func randomBlock(_ generator: inout SeededGenerator, depth: Int = 0) -> Block {
    let kind = randomKind(&generator)
    var text = InlineText()
    switch kind {
    case .divider, .image, .raw:
        break
    case .code:
        text = readableText(&generator, styled: false)
    default:
        if Int.random(in: 0..<8, using: &generator) != 0 { text = readableText(&generator) }
    }
    var children: [Block] = []
    if kind.holdsChildren, depth == 0 {
        for _ in 0..<Int.random(in: 0...2, using: &generator) {
            var child = randomBlock(&generator, depth: 1)
            while !child.kind.holdsChildren { child = randomBlock(&generator, depth: 1) }
            children.append(child)
        }
    }
    return Block(kind: kind, text: text, children: children)
}

/// The blocks a reload of a written page gives: empty paragraphs are not written (`anEmptyParagraphIsNotWritten`),
/// so they are not expected. Empty list items, headings and quotes are written and read back.
private func withoutEmptyParagraphs(_ blocks: [Block]) -> [Block] {
    blocks.compactMap { block in
        if block.kind == .paragraph, block.text.string.isEmpty { return nil }
        var kept = block
        kept.children = withoutEmptyParagraphs(block.children)
        return kept
    }
}

/// One random operation, the way an editor would call it. Returns a description.
private func randomEdit(_ page: inout Page, _ generator: inout SeededGenerator) -> String {
    let flat = page.flattened.map(\.block)
    guard let target = flat.randomElement(using: &generator) else {
        let block = randomBlock(&generator)
        page.insert(block, toParent: nil, after: nil)
        return "insert \(block.kind) into an empty page"
    }
    let isCode: Bool = if case .code = target.kind { true } else { false }
    let isText = target.kind != .raw && target.kind.hasText
    switch Int.random(in: 0..<13, using: &generator) {
    case 0, 1:
        guard isText else { return "skip setText" }
        let text = isCode ? readableText(&generator, styled: false) : readableText(&generator)
        page.setText(text, of: target.id)
        return "setText \(text.string.debugDescription) of \(target.kind) \(target.text.string.debugDescription)"
    case 2, 3:
        guard target.kind != .raw else { return "skip setKind" }
        let kind = randomKind(&generator)
        page.setKind(kind, of: target.id)
        return "setKind \(kind) of \(target.kind) \(target.text.string.debugDescription)"
    case 4, 5:
        guard isText else { return "skip split" }
        let offset = splitOffset(target.text, &generator)
        page.split(target.id, at: offset)
        return "split \(target.kind) \(target.text.string.debugDescription) at \(offset)"
    case 6:
        guard target.kind != .raw, let before = flat.firstIndex(where: { $0.id == target.id }), before > 0 else { return "skip join" }
        let into = flat[before - 1]
        guard into.kind != .raw, target.kind.hasText, into.kind.hasText, isWordAligned(into.text + target.text) else { return "skip join" }
        _ = page.join(target.id)
        return "join \(target.kind) \(target.text.string.debugDescription) into \(into.kind) \(into.text.string.debugDescription)"
    case 7:
        let moved = page.indent(target.id)
        return "indent \(target.kind) \(target.text.string.debugDescription) -> \(moved)"
    case 8:
        let moved = page.outdent(target.id)
        return "outdent \(target.kind) \(target.text.string.debugDescription) -> \(moved)"
    case 9, 10:
        let parent: Block? = Bool.random(using: &generator) ? nil : flat.randomElement(using: &generator)
        let siblings = parent?.children ?? page.blocks
        let sibling: Block? = Int.random(in: 0..<5, using: &generator) == 0 ? flat.randomElement(using: &generator)
            : (Bool.random(using: &generator) ? nil : siblings.randomElement(using: &generator))
        let moved = page.move(target.id, toParent: parent?.id, after: sibling?.id)
        return "move \(target.kind) \(target.text.string.debugDescription) under \(parent?.text.string.debugDescription ?? "top") after "
            + "\(sibling?.text.string.debugDescription ?? "nothing") -> \(moved)"
    case 11:
        let block = randomBlock(&generator)
        let parent: Block? = Bool.random(using: &generator) ? nil : flat.randomElement(using: &generator)
        let siblings = parent?.children ?? page.blocks
        let sibling: Block? = Bool.random(using: &generator) ? nil : siblings.randomElement(using: &generator)
        page.insert(block, toParent: parent?.id, after: sibling?.id)
        return "insert \(block.kind) \(block.text.string.debugDescription) (\(block.children.count) children) under "
            + "\(parent?.text.string.debugDescription ?? "top") after \(sibling?.text.string.debugDescription ?? "nothing")"
    default:
        page.remove(target.id)
        return "remove \(target.kind) \(target.text.string.debugDescription)"
    }
}

/// Readable, and every styled or linked stretch starts and ends at a word boundary: a delimiter that touches a letter
/// on its outer side and a nested delimiter on its inner side is not read as one (`knownUnreadableShapes`), and
/// joining a word's end to a styled word makes such a stretch.
private func isWordAligned(_ text: InlineText) -> Bool {
    guard isReadable(text) else { return false }
    let characters = Array(text.string)
    for run in text.runs {
        if run.range.lowerBound > 0, characters[run.range.lowerBound - 1] != " " { return false }
        if run.range.upperBound < characters.count, characters[run.range.upperBound] != " " { return false }
    }
    return true
}

/// An offset where both halves are texts the writer can write: readable, and with no space at either end (CommonMark
/// drops the trailing space of a block's text, so it does not survive a reload). Else an end of the text.
private func splitOffset(_ text: InlineText, _ generator: inout SeededGenerator) -> Int {
    func sound(_ half: InlineText) -> Bool { isReadable(half) && !half.string.hasPrefix(" ") && !half.string.hasSuffix(" ") }
    for _ in 0..<8 {
        let offset = Int.random(in: 0...text.count, using: &generator)
        if sound(text.slice(0..<offset)), sound(text.slice(offset..<text.count)) { return offset }
    }
    return Bool.random(using: &generator) ? 0 : text.count
}

private let randomStartPages = [
    "# Title\n\nIntro with **bold** and a [link](g.md).\n\n* one\n* two\n\t* nested two\n* three\n\n\n1. first\n2. second\n3. third\n\n"
        + "- [ ] todo a\n- [x] todo b\n\n> a quote\n\n```swift\nlet x = 1\n```\n\n---\n\n![pic](a.png)\n\nSetext\n======\n\n"
        + "    indented code\n\n<div>html</div>\n\nLast paragraph\n",
    "# Title\r\n\r\nIntro paragraph\r\n\r\n- a\r\n  - a1\r\n  - a2\r\n- b\r\n\r\n1) x\r\n2) y\r\n\r\nclosing\r\n",
    "\u{FEFF}---\ntitle: T\n---\n\n## Two\n\n+ p\n+ q\n    + q1\n\n- [ ] t\n\nend",
    "\u{FEFF}plain first\n\n\n* one\n* two\n\nsecond"
]

@Test func anyEditSequenceWritesAPageThatReadsBackEqual() {
    // `FOIL_FUZZ_SEED` and `FOIL_FUZZ_SEQUENCES` widen the search by hand; the committed run is fixed.
    let environment = ProcessInfo.processInfo.environment
    var generator = SeededGenerator(state: environment["FOIL_FUZZ_SEED"].flatMap { UInt64($0) } ?? 0xED17)
    let sequences = environment["FOIL_FUZZ_SEQUENCES"].flatMap { Int($0) } ?? 500
    var failures: [String] = []
    var steps = 0
    var changed = 0
    for sequence in 0..<sequences {
        var edited = page(randomStartPages[sequence % randomStartPages.count])
        var log: [String] = []
        for _ in 0..<Int.random(in: 1...12, using: &generator) {
            let before = edited.markdown()
            log.append(randomEdit(&edited, &generator))
            steps += 1
            let written = edited.markdown()
            if written != before { changed += 1 }
            let expected = withoutEmptyParagraphs(edited.blocks)
            let read = page(written).blocks
            if read != expected {
                let trace = log.joined(separator: "\n  ")
                failures.append("\(log.count) steps, sequence \(sequence): \(trace)\nwrote \(written.debugDescription)\n"
                    + "expected \(outline(expected))\nread \(outline(read))")
                break
            }
        }
    }
    let shortest = failures.sorted { $0.count < $1.count }.prefix(4).joined(separator: "\n\n")
    #expect(failures.isEmpty, "\(failures.count) of \(sequences) sequences failed:\n\(shortest)")
    #expect(steps > 2000)
    #expect(changed > 1000, "most steps change the page")
}
