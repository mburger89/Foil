import Foundation

extension Page {
    /// The page as file bytes: its byte order mark and front matter, then each block, then the trailing blank lines.
    ///
    /// A block no one has changed (`source != nil`) is written as the bytes it was read from, with the gap before it.
    /// A changed or new block is written as canonical Markdown with the page's line ending: `-` bullets, `1.` numbers,
    /// `#` headings, `> ` quotes, backtick fences, `---` dividers and `![alt](path)` images, its text through
    /// `InlineText.markdown()`. A changed list item copies the bullet character, the numbering and the indentation of
    /// its nearest untouched sibling. Its gap is its own, else its next or previous sibling's, else one blank line;
    /// a gap that would run two blocks into one (a paragraph straight after a paragraph) becomes one blank line.
    ///
    /// Rules the edits rely on: a block that was displaced (moved, or left next to a new neighbour) is written with a
    /// blank line where it would otherwise join its neighbour (an indented code block after a list item becomes a
    /// fence, a `---` divider opening a page with no front matter becomes `***`); an untouched child of a rewritten
    /// item is written as found only while its indentation still puts it under the item's text; an empty item under
    /// text starts after a blank line, and an empty item's own children follow it on the next line.
    ///
    /// Known limits, each a decision and not an accident:
    /// - Trailing whitespace of a block's text is not written back: CommonMark drops it, so it does not survive a reload.
    /// - An empty `.paragraph` writes nothing, neither lines nor its own gap, so it does not survive a reload.
    /// - An empty `.quote` writes `>`; text holding a blank line or a line that starts with whitespace is written with
    ///   character references (`InlineText.markdown()`), so the block stays one block.
    public func data() -> Data {
        Data(written().bytes)
    }

    /// The page as text; see `data()`. Compare it to another string through `utf8`: Swift's `==` treats canonically
    /// equivalent text as equal.
    public func markdown() -> String {
        String(bytes: written().bytes, encoding: .utf8) ?? ""
    }

    /// Marks every block as changed, so the next write is fully canonical. For tests and for "Normalise page". The
    /// gaps between blocks are kept as found.
    public mutating func forgetSource() {
        func forgotten(_ block: Block) -> Block {
            var block = block
            block.source = nil
            block.children = block.children.map(forgotten)
            return block
        }
        blocks = blocks.map(forgotten)
    }

    /// The written bytes and how many bytes the writer appended to build them (its work, which stays linear).
    func written() -> (bytes: [UInt8], appended: Int) {
        var writer = PageWriter(page: self)
        writer.write()
        return (writer.out, writer.appended)
    }
}

private let utf8ByteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]

/// A list item's first line, taken apart.
private struct MarkerLine {
    var indent: ArraySlice<UInt8>
    /// `-`, `*` or `+`; nil for a number.
    var bullet: UInt8?
    var number: Int?
    /// `.` or `)` after a number.
    var delimiter: UInt8?
    var markerLength: Int
    /// Spaces between the marker and the text; 0 for an empty item.
    var spaces: Int

    init?(_ bytes: ArraySlice<UInt8>) {
        var index = bytes.startIndex
        while index < bytes.endIndex, bytes[index] == 32 || bytes[index] == 9 { index += 1 }
        indent = bytes[bytes.startIndex..<index]
        let markerStart = index
        if index < bytes.endIndex, [45, 42, 43].contains(bytes[index]) {
            bullet = bytes[index]
            index += 1
        } else {
            var value = 0
            while index < bytes.endIndex, bytes[index] >= 48, bytes[index] <= 57, index - markerStart < 9 {
                value = value * 10 + Int(bytes[index] - 48)
                index += 1
            }
            guard index > markerStart, index < bytes.endIndex, bytes[index] == 46 || bytes[index] == 41 else { return nil }
            number = value
            delimiter = bytes[index]
            index += 1
        }
        markerLength = index - markerStart
        var spaces = 0
        while index < bytes.endIndex, bytes[index] == 32 || bytes[index] == 9 {
            spaces += 1
            index += 1
        }
        self.spaces = index < bytes.endIndex && bytes[index] != 10 && bytes[index] != 13 ? spaces : 0
    }

    /// The indentation of text and nested items under this item.
    var contentIndent: [UInt8] {
        Array(indent) + [UInt8](repeating: 32, count: markerLength + max(spaces, 1))
    }
}

/// For each block of one sibling array, the nearest untouched sibling a rewritten list item copies from.
private struct SiblingStyles {
    /// Nearest untouched `.bullet` or `.todo`.
    var bullet: [Int?]
    /// Nearest untouched `.numbered`.
    var numbered: [Int?]
    /// Nearest untouched list item of any kind: the indentation to copy.
    var list: [Int?]
    /// A number at least two untouched numbered siblings carry, so a list numbered `1.` throughout stays so.
    var repeatedNumber: Int?

    /// `kept[index]` is whether the block is written as found; only those blocks' markers and indentation are copied.
    init(_ blocks: [Block], kept: [Bool], original: [UInt8]) {
        func nearest(_ matches: (Block) -> Bool) -> [Int?] {
            var before = [Int?](repeating: nil, count: blocks.count)
            var last: Int?
            for index in blocks.indices {
                before[index] = last
                if kept[index], matches(blocks[index]) { last = index }
            }
            var result = before
            last = nil
            for index in blocks.indices.reversed() {
                if let after = last, before[index] == nil || after - index < index - before[index]! { result[index] = after }
                if kept[index], matches(blocks[index]) { last = index }
            }
            return result
        }
        bullet = nearest { $0.kind == .bullet || $0.kind == .todo(checked: false) || $0.kind == .todo(checked: true) }
        numbered = nearest { $0.kind == .numbered }
        list = nearest { $0.kind.holdsChildren }
        var counts: [Int: Int] = [:]
        for (index, block) in blocks.enumerated() where block.kind == .numbered && kept[index] {
            if let source = block.source, let number = MarkerLine(original[source])?.number { counts[number, default: 0] += 1 }
        }
        repeatedNumber = counts.filter { $0.value >= 2 }.max { ($0.value, -$0.key) < ($1.value, -$1.key) }?.key
    }
}

private struct PageWriter {
    let page: Page
    private(set) var out: [UInt8] = []
    /// Bytes appended to `out`, counted at the one place that appends.
    private(set) var appended = 0
    private let newline: [UInt8]
    private var bodyStart = 0
    private var previous: Block?

    init(page: Page) {
        self.page = page
        newline = page.lineEnding == .lf ? [10] : [13, 10]
    }

    mutating func write() {
        if page.byteOrderMark { append(utf8ByteOrderMark) }
        append(page.frontMatter.bytes(lineEnding: page.lineEnding))
        bodyStart = out.count
        write(page.blocks, indent: [])
        append(page.original[page.tail])
    }

    private mutating func append<S: Sequence>(_ bytes: S) where S.Element == UInt8 {
        let before = out.count
        out.append(contentsOf: bytes)
        appended += out.count - before
    }

    /// A line terminator when the body so far does not end with one.
    private mutating func terminateLine() {
        guard out.count > bodyStart, let last = out.last, last != 10, last != 13 else { return }
        append(newline)
    }

    /// `guardColumns` is the column a rewritten parent's text starts at, when the blocks are the children of a block
    /// that is being rewritten: an untouched child is written as found only while its indentation still puts it under
    /// that text (at the text's column or at most three beyond it), else it is rewritten too.
    private mutating func write(_ blocks: [Block], indent: [UInt8], guardColumns: Int? = nil) {
        let kept = blocks.indices.map { index in blocks[index].source.map { keepsPlace($0, guardColumns: guardColumns) } ?? false }
        let styles = SiblingStyles(blocks, kept: kept, original: page.original)
        var lastNumber: Int?
        for (index, block) in blocks.enumerated() {
            let childIndent: [UInt8]
            var rewrittenChildren = false
            if kept[index], let source = block.source, !isCodeAfterListItem(block), !isDividerMovedToTheTop(block) {
                emit(block, index: index, in: blocks)
                let marker = block.kind.holdsChildren ? MarkerLine(page.original[source]) : nil
                childIndent = marker?.contentIndent ?? indent + [32, 32]
                lastNumber = block.kind == .numbered ? marker?.number ?? lastNumber : nil
            } else {
                if block.kind == .paragraph, block.text.string.isEmpty { continue }
                let marker = marker(for: block, index: index, in: blocks, styles: styles, after: lastNumber)
                let blockIndent = styles.list[index].flatMap { sibling in
                    blocks[sibling].source.flatMap { MarkerLine(page.original[$0]) }.map { Array($0.indent) }
                } ?? indent
                emitChanged(block, index: index, in: blocks, indent: blockIndent, marker: marker.bytes)
                childIndent = blockIndent + [UInt8](repeating: 32, count: marker.bytes.count + 1)
                lastNumber = marker.number
                rewrittenChildren = true
            }
            previous = block
            if !block.children.isEmpty {
                write(block.children, indent: childIndent, guardColumns: rewrittenChildren ? Self.columns(of: childIndent) : nil)
            }
        }
    }

    /// Whether the block comes straight after the previous written block as it did in the file, so its bytes mean what they did.
    private func followsInTheFile(_ block: Block) -> Bool {
        guard let last = previous?.source, let own = block.gapBefore, block.source != nil else { return false }
        return last.upperBound == own.lowerBound
    }

    /// An indented code block straight after a list item would be read as part of the item, so it is written as a fence.
    private func isCodeAfterListItem(_ block: Block) -> Bool {
        guard case .code = block.kind, let source = block.source, let previous, previous.kind.holdsChildren,
              !followsInTheFile(block) else { return false }
        let first = page.original[source].first
        return first != 96 && first != 126
    }

    /// A `---` divider that came to open a page with no front matter would be read as the fence of one. A page's own first
    /// divider is as found (the page opened with it and was not read as front matter, as it has no closing line).
    private func isDividerMovedToTheTop(_ block: Block) -> Bool {
        guard block.kind == .divider, previous == nil, page.frontMatter.isEmpty, let source = block.source,
              page.original[source].starts(with: [45, 45, 45]), let gap = block.gapBefore else { return false }
        let bodyStart = page.headerRange.isEmpty ? (page.byteOrderMark ? utf8ByteOrderMark.count : 0) : page.headerRange.upperBound
        return gap.lowerBound != bodyStart || gap.upperBound != source.lowerBound
    }

    /// Whether an untouched block's own lines may be written as found under a parent whose text starts at `guardColumns`.
    private func keepsPlace(_ source: Range<Int>, guardColumns: Int?) -> Bool {
        guard let guardColumns else { return true }
        let columns = Self.columns(of: page.original[source].prefix { $0 == 32 || $0 == 9 })
        return columns >= guardColumns && columns <= guardColumns + 3
    }

    /// The width of leading whitespace, a tab reaching the next multiple of four.
    private static func columns<S: Sequence>(of whitespace: S) -> Int where S.Element == UInt8 {
        var width = 0
        for byte in whitespace { width = byte == 9 ? (width / 4 + 1) * 4 : width + 1 }
        return width
    }

    // MARK: Untouched blocks

    private mutating func emit(_ block: Block, index: Int, in siblings: [Block]) {
        terminateLine()
        let gap = block.gapBefore.map { Array(page.original[$0]) } ?? ruleGap(for: block, at: index, in: siblings)
        append(fixedGap(gap, before: block, index: index))
        if let source = block.source { append(page.original[source]) }
    }

    // MARK: Changed blocks

    private mutating func emitChanged(_ block: Block, index: Int, in siblings: [Block], indent: [UInt8], marker: [UInt8]) {
        terminateLine()
        let gap = block.gapBefore.map { Array(page.original[$0]) } ?? ruleGap(for: block, at: index, in: siblings)
        append(fixedGap(gap, before: block, index: index))
        for line in lines(of: block, indent: indent, marker: marker) {
            append(line)
            append(newline)
        }
    }

    /// The gap of a block with none of its own: none before a first block, else a sibling's (`lentGap`), else the items of
    /// one list stay together and anything else is one blank line apart.
    private func ruleGap(for block: Block, at index: Int, in siblings: [Block]) -> [UInt8] {
        if index == 0 { return [] }
        if let lent = lentGap(to: block, at: index, in: siblings) { return lent }
        return Self.sameList(siblings[index - 1].kind, block.kind) ? [] : newline
    }

    /// The gap of the next sibling, else the previous one, when it is the same sort of block: a list item takes a list
    /// item's gap (tight or loose), anything else takes the gap between two non-list blocks. A first sibling's gap lies
    /// before the first block and is between nothing, so it is never lent.
    private func lentGap(to block: Block, at index: Int, in siblings: [Block]) -> [UInt8]? {
        for neighbour in [index + 1, index - 1] where siblings.indices.contains(neighbour) && neighbour > 0 {
            let sibling = siblings[neighbour]
            if let gap = sibling.gapBefore, sibling.kind.holdsChildren == block.kind.holdsChildren {
                return withoutByteOrderMark(page.original[gap])
            }
        }
        return nil
    }

    private func withoutByteOrderMark(_ bytes: ArraySlice<UInt8>) -> [UInt8] {
        bytes.starts(with: utf8ByteOrderMark) ? Array(bytes.dropFirst(utf8ByteOrderMark.count)) : Array(bytes)
    }

    /// `gap`, or one blank line when `gap` has none and the block next to the previous one would otherwise be read as
    /// part of it. Two untouched blocks that were neighbours in the file keep the gap they had.
    private func fixedGap(_ gap: [UInt8], before block: Block, index: Int) -> [UInt8] {
        guard let previous else { return gap }
        if followsInTheFile(block) { return gap }
        // An empty item holds its content only from the very next line.
        if index == 0, previous.text.string.isEmpty, previous.kind == .bullet || previous.kind == .numbered { return [] }
        guard !gap.contains(10), !gap.contains(13) else { return gap }
        // A first child follows its parent's text, which a sibling does not.
        return mayTouch(previous, block, firstChild: index == 0) ? gap : newline
    }

    /// Whether two list items can sit in one list: bullets and to-dos, or numbered items.
    private static func sameList(_ first: BlockKind, _ second: BlockKind) -> Bool {
        switch (first, second) {
        case (.numbered, .numbered), (.bullet, .bullet), (.bullet, .todo), (.todo, .bullet), (.todo, .todo): true
        default: false
        }
    }

    /// Whether two blocks can follow each other with no blank line and still be two blocks.
    private func mayTouch(_ first: Block, _ second: Block, firstChild: Bool) -> Bool {
        // An empty item cannot interrupt a paragraph: `-` under text is a setext underline and `1.` or `*` is text.
        // Only the next item of the same list can follow a list item's text.
        if second.text.string.isEmpty, second.kind == .bullet || second.kind == .numbered {
            switch first.kind {
            case .heading, .divider, .code: return true
            case .raw: return false
            default: return !firstChild && Self.sameList(first.kind, second.kind)
            }
        }
        switch first.kind {
        case .heading, .divider, .code: break
        case .raw: return false
        default:
            // Only an ATX heading or a fence interrupts a paragraph; a setext heading's text or indented code would join it.
            switch second.kind {
            case .heading: return startsWith(second, 35)
            case .code: return startsWith(second, 96) || startsWith(second, 126)
            default: return first.kind.holdsChildren && second.kind.holdsChildren
            }
        }
        return true
    }

    /// Whether `block` as written starts with `mark`: a changed block is written canonically (a fence is backticks, a
    /// one-line heading is ATX), an untouched one as found.
    private func startsWith(_ block: Block, _ mark: UInt8) -> Bool {
        guard let source = block.source else {
            if case .heading = block.kind { return !block.text.string.contains("\n") }
            return mark == 96
        }
        return page.original[source].first == mark
    }

    // MARK: Canonical lines

    private func marker(for block: Block, index: Int, in siblings: [Block], styles: SiblingStyles, after lastNumber: Int?)
        -> (bytes: [UInt8], number: Int?) {
        switch block.kind {
        case .bullet, .todo:
            let found = styles.bullet[index].flatMap { sibling in siblings[sibling].source.flatMap { MarkerLine(page.original[$0]) } }
            return ([found?.bullet ?? 45], nil)
        case .numbered:
            let found = styles.numbered[index].flatMap { sibling in siblings[sibling].source.flatMap { MarkerLine(page.original[$0]) } }
            let number = styles.repeatedNumber ?? lastNumber.map { $0 + 1 } ?? 1
            return (Array("\(number)".utf8) + [found?.delimiter ?? 46], number)
        default:
            return ([], nil)
        }
    }

    private func lines(of block: Block, indent: [UInt8], marker: [UInt8]) -> [[UInt8]] {
        switch block.kind {
        case .paragraph:
            return Self.split(block.text.markdown())
        case .heading(let level):
            return headingLines(level: level, text: Self.split(block.text.markdown()))
        case .bullet, .numbered, .todo:
            return listLines(of: block, indent: indent, marker: marker)
        case .quote:
            return Self.split(block.text.markdown()).map { $0.isEmpty ? [62] : [62, 32] + $0 }
        case .code(let language):
            return Self.codeLines(block.text.string, language: language)
        case .divider:
            // `---` opening a page with no front matter would read as the fence of an empty one.
            return [previous == nil && page.frontMatter.isEmpty ? [42, 42, 42] : [45, 45, 45]]
        case .image(let alt, let path):
            return [Array("![\(Self.escapedAlt(alt))](\(Self.destination(path)))".utf8)]
        case .raw:
            return [Array(block.text.string.utf8)]
        }
    }

    /// An ATX heading; a level 1 or 2 heading of several lines (a setext heading read from the file) keeps them, under
    /// `===` or `---`. A deeper level has no such form and its lines are joined with spaces.
    private func headingLines(level: Int, text: [[UInt8]]) -> [[UInt8]] {
        let level = min(max(level, 1), 6)
        if text.count > 1, level <= 2 { return text + [[UInt8](repeating: level == 1 ? 61 : 45, count: 3)] }
        let joined = text.map { String(bytes: $0, encoding: .utf8) ?? "" }.joined(separator: " ")
        return [Array((String(repeating: "#", count: level) + Self.headingText(joined)).utf8)]
    }

    private func listLines(of block: Block, indent: [UInt8], marker: [UInt8]) -> [[UInt8]] {
        var lead = marker
        if case .todo(let checked) = block.kind { lead += Array((checked ? " [x]" : " [ ]").utf8) }
        let text = Self.split(block.text.markdown())
        let continuation = indent + [UInt8](repeating: 32, count: marker.count + 1)
        var lines = [indent + lead + (text[0].isEmpty ? [] : [32] + text[0])]
        lines += text.dropFirst().map { continuation + $0 }
        return lines
    }

    /// The text as lines, at least one, with no terminators.
    private static func split(_ string: String) -> [[UInt8]] {
        var lines: [[UInt8]] = [[]]
        for byte in string.utf8 {
            if byte == 10 { lines.append([]) } else { lines[lines.count - 1].append(byte) }
        }
        for index in lines.indices where lines[index].last == 13 { lines[index].removeLast() }
        return lines
    }

    /// ` text` for a heading, with a closing `#` run escaped so it is not read as a closing sequence.
    private static func headingText(_ text: String) -> String {
        guard !text.isEmpty else { return "" }
        if text.hasSuffix("#"), !text.hasSuffix("\\#") { return " " + text.dropLast() + "\\#" }
        return " " + text
    }

    private static func codeLines(_ code: String, language: String?) -> [[UInt8]] {
        var longest = 0
        var run = 0
        for byte in code.utf8 {
            run = byte == 96 ? run + 1 : 0
            longest = max(longest, run)
        }
        let fence = [UInt8](repeating: 96, count: max(3, longest + 1))
        let body: [[UInt8]] = code.isEmpty ? [] : split(code)
        return [fence + Array((language ?? "").utf8)] + body + [fence]
    }

    private static func escapedAlt(_ alt: String) -> String {
        alt.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "]", with: "\\]")
    }

    private static func destination(_ path: String) -> String {
        guard path.contains(where: { " \t()".contains($0) }) else { return path }
        let escaped = path.replacingOccurrences(of: "<", with: "\\<").replacingOccurrences(of: ">", with: "\\>")
        return "<\(escaped)>"
    }
}
