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
    /// Known limits, each a decision and not an accident:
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

    init(_ blocks: [Block], original: [UInt8]) {
        func nearest(_ matches: (Block) -> Bool) -> [Int?] {
            var before = [Int?](repeating: nil, count: blocks.count)
            var last: Int?
            for index in blocks.indices {
                before[index] = last
                if blocks[index].source != nil, matches(blocks[index]) { last = index }
            }
            var result = before
            last = nil
            for index in blocks.indices.reversed() {
                if let after = last, before[index] == nil || after - index < index - before[index]! { result[index] = after }
                if blocks[index].source != nil, matches(blocks[index]) { last = index }
            }
            return result
        }
        bullet = nearest { $0.kind == .bullet || $0.kind == .todo(checked: false) || $0.kind == .todo(checked: true) }
        numbered = nearest { $0.kind == .numbered }
        list = nearest { $0.kind.holdsChildren }
        var counts: [Int: Int] = [:]
        for block in blocks where block.kind == .numbered {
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

    private mutating func write(_ blocks: [Block], indent: [UInt8]) {
        let styles = SiblingStyles(blocks, original: page.original)
        var lastNumber: Int?
        for (index, block) in blocks.enumerated() {
            let childIndent: [UInt8]
            if let source = block.source {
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
            }
            previous = block
            if !block.children.isEmpty { write(block.children, indent: childIndent) }
        }
    }

    // MARK: Untouched blocks

    private mutating func emit(_ block: Block, index: Int, in siblings: [Block]) {
        terminateLine()
        var gap = block.gapBefore.map { Array(page.original[$0]) } ?? []
        gap = fixedGap(gap, before: block)
        append(gap)
        if let source = block.source { append(page.original[source]) }
    }

    // MARK: Changed blocks

    private mutating func emitChanged(_ block: Block, index: Int, in siblings: [Block], indent: [UInt8], marker: [UInt8]) {
        terminateLine()
        var gap: [UInt8]
        if let own = block.gapBefore {
            gap = Array(page.original[own])
        } else if index == 0 {
            gap = []
        } else if let lent = lentGap(to: block, at: index, in: siblings) {
            gap = lent
        } else {
            // Nothing to copy: the items of one list stay together, anything else is one blank line apart.
            gap = Self.sameList(siblings[index - 1].kind, block.kind) ? [] : newline
        }
        gap = fixedGap(gap, before: block)
        append(gap)
        for line in lines(of: block, indent: indent, marker: marker) {
            append(line)
            append(newline)
        }
    }

    /// The gap of the next sibling, else the previous one, when it is the same sort of block: a list item takes a list
    /// item's gap (tight or loose), anything else takes the gap between two non-list blocks.
    private func lentGap(to block: Block, at index: Int, in siblings: [Block]) -> [UInt8]? {
        for neighbour in [index + 1, index - 1] where siblings.indices.contains(neighbour) {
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

    /// `gap`, or one blank line when `gap` has none and a changed block next to the previous one would otherwise be
    /// read as part of it.
    private func fixedGap(_ gap: [UInt8], before block: Block) -> [UInt8] {
        guard let previous, previous.source == nil || block.source == nil, !gap.contains(10), !gap.contains(13) else { return gap }
        return Self.mayTouch(previous.kind, block.kind) ? gap : newline
    }

    /// Whether two list items can sit in one list: bullets and to-dos, or numbered items.
    private static func sameList(_ first: BlockKind, _ second: BlockKind) -> Bool {
        switch (first, second) {
        case (.numbered, .numbered), (.bullet, .bullet), (.bullet, .todo), (.todo, .bullet), (.todo, .todo): true
        default: false
        }
    }

    /// Whether two blocks can follow each other with no blank line and still be two blocks.
    private static func mayTouch(_ first: BlockKind, _ second: BlockKind) -> Bool {
        switch first {
        case .heading, .divider, .code: return true
        case .raw: return false
        default: break
        }
        switch second {
        case .heading, .code: return true
        default: return first.holdsChildren && second.holdsChildren
        }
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
