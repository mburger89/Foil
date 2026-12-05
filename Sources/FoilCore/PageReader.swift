import Foundation
import MetalUIMarkdown

private let utf8ByteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]

extension Page {
    /// Reads `bytes`, which are valid UTF-8.
    init(bytes: [UInt8]) {
        var touched = 0
        self.init(bytes: bytes, touched: &touched)
    }

    /// Reads `bytes`, adding to `touched` the bytes each of Foil's own passes over them or over the parser's text
    /// handles: the copy handed to the front matter, the body's UTF-8 decoding, each node's text, each gap and source
    /// range, a raw block's slice and the line-ending scan. A test pins that the sum grows linearly with the input.
    init(bytes: [UInt8], touched: inout Int) {
        var start = 0
        let hasMark = bytes.starts(with: utf8ByteOrderMark)
        if hasMark { start = utf8ByteOrderMark.count }
        // `FrontMatter.split` refuses a leading mark, so it sees the bytes after it.
        touched += bytes.count - start
        let split = FrontMatter.split(Array(bytes[start...]))
        let header = split.frontMatter
        let bodyStart = start + (header == nil ? 0 : split.bodyStart)

        var reader = PageBlockReader(bytes: bytes, base: bodyStart, cursor: header == nil ? 0 : bodyStart)
        touched += bytes.count - bodyStart
        let blocks = reader.blocks(from: MarkdownDocument.sourceTree(parsing: String(bytes: bytes[bodyStart...], encoding: .utf8) ?? ""))
        touched += reader.touched

        self.frontMatter = header ?? FrontMatter()
        self.blocks = blocks
        self.original = bytes
        self.byteOrderMark = hasMark && header != nil
        self.headerRange = header == nil ? 0..<0 : start..<bodyStart
        self.tail = reader.cursor..<bytes.count
        self.lineEnding = Page.firstLineEnding(in: bytes)
        touched += (bytes.firstIndex(of: 10) ?? bytes.count) + 1
    }

    private static func firstLineEnding(in bytes: [UInt8]) -> LineEnding {
        guard let lf = bytes.firstIndex(of: 10) else { return .lf }
        return lf > 0 && bytes[lf - 1] == 13 ? .crlf : .lf
    }
}

/// Turns the source tree into blocks, tracking where the last block ended so each gap is the bytes between.
private struct PageBlockReader {
    let bytes: [UInt8]
    /// Where the parsed text starts in `bytes`; the tree's offsets are relative to it.
    let base: Int
    /// The end of the previous node in `bytes`.
    var cursor: Int
    /// Bytes this reader's passes handled, for `Page.init(bytes:touched:)`.
    var touched = 0

    mutating func blocks(from nodes: [MarkdownSourceNode]) -> [Block] {
        nodes.flatMap { block(from: $0) }
    }

    private mutating func block(from node: MarkdownSourceNode) -> [Block] {
        let range = base + node.range.lowerBound..<base + node.range.upperBound
        switch node.kind {
        case .paragraph(let text):
            return [place(classifyParagraph(text, source: range), range)]
        case .heading(let level, let text):
            return [place(Block(kind: .heading(level: level), text: InlineText(markdownRuns: markdownInlineRuns(text))), range)]
        case .codeBlock(let language, let code, _):
            let language = language.flatMap { $0.isEmpty ? nil : $0 }
            return [place(Block(kind: .code(language: language), text: InlineText(code)), range)]
        case .thematicBreak:
            return [place(Block(kind: .divider), range)]
        case .table:
            return [place(raw(range), range)]
        case .blockQuote:
            if node.children.count == 1, case .paragraph(let text) = node.children[0].kind {
                return [place(Block(kind: .quote, text: InlineText(markdownRuns: markdownInlineRuns(text))), range)]
            }
            return [place(raw(range), range)]
        case .list:
            return Self.qualifies(node) ? items(of: node) : [place(raw(range), range)]
        case .listItem:
            return [place(raw(range), range)]  // not reachable: items are read through their list
        }
    }

    private mutating func place(_ block: Block, _ range: Range<Int>) -> Block {
        var block = block
        touched += range.count + block.text.string.utf8.count + range.lowerBound - cursor
        block.gapBefore = cursor..<range.lowerBound
        block.source = range
        cursor = range.upperBound
        return block
    }

    private mutating func raw(_ range: Range<Int>) -> Block {
        touched += range.count
        var end = range.upperBound
        if end > range.lowerBound, bytes[end - 1] == 10 { end -= 1 }
        if end > range.lowerBound, bytes[end - 1] == 13 { end -= 1 }
        return Block(kind: .raw, text: InlineText(String(bytes: bytes[range.lowerBound..<end], encoding: .utf8) ?? ""))
    }

    /// A list whose every item is one paragraph, or empty, optionally followed by one list that itself qualifies
    /// (an empty item may hold just that nested list).
    private static func qualifies(_ list: MarkdownSourceNode) -> Bool {
        list.children.allSatisfy { item in
            guard case .listItem = item.kind else { return false }
            var rest = item.children[...]
            if let first = rest.first, case .paragraph = first.kind { rest = rest.dropFirst() }
            switch rest.count {
            case 0: return true
            case 1:
                guard case .list = rest[rest.startIndex].kind else { return false }
                return qualifies(rest[rest.startIndex])
            default: return false
            }
        }
    }

    private mutating func items(of list: MarkdownSourceNode) -> [Block] {
        guard case .list(let ordered, _, _) = list.kind else { return [] }
        var blocks: [Block] = []
        for item in list.children {
            guard case .listItem(let task) = item.kind else { continue }
            var text = ""
            var rest = item.children[...]
            if let first = rest.first, case .paragraph(let paragraph) = first.kind {
                text = paragraph
                rest = rest.dropFirst()
            }
            let kind: BlockKind = task.map { .todo(checked: $0) } ?? (ordered ? .numbered : .bullet)
            let nested = rest.first
            // The item's own lines end where its nested list starts.
            let end = base + (nested?.range.lowerBound ?? item.range.upperBound)
            let range = base + item.range.lowerBound..<max(end, base + item.range.lowerBound)
            var block = place(Block(kind: kind, text: InlineText(markdownRuns: markdownInlineRuns(text))), range)
            if let nested { block.children = items(of: nested) }
            blocks.append(block)
        }
        return blocks
    }

    private mutating func classifyParagraph(_ text: String, source range: Range<Int>) -> Block {
        touched += text.utf8.count
        if Self.isRawParagraph(text) { return raw(range) }
        if let image = Self.image(in: text) { return Block(kind: .image(alt: image.alt, path: image.path)) }
        return Block(kind: .paragraph, text: InlineText(markdownRuns: markdownInlineRuns(text)))
    }

    /// An HTML block, a link reference or footnote definition, or math, which Foil does not model.
    private static func isRawParagraph(_ text: String) -> Bool {
        let line = text.prefix { $0 != "\n" && $0 != "\r" }
        if line.hasPrefix("$$") { return true }
        if line.first == "<" {
            guard let next = line.dropFirst().first else { return false }
            if next == "/" || next == "!" || next == "?" { return true }
            return next.isASCII && next.isLetter && !startsWithAutolink(line)
        }
        if line.first == "[", let close = line.firstIndex(of: "]"), line[line.index(after: close)...].first == ":" {
            return line.index(after: line.startIndex) < close
        }
        return false
    }

    /// `<scheme:...>` or `<user@host>`: an autolink, which is inline text, not an HTML block.
    private static func startsWithAutolink(_ line: Substring) -> Bool {
        guard let close = line.firstIndex(of: ">") else { return false }
        let inside = line[line.index(after: line.startIndex)..<close]
        if inside.contains(where: { $0 == " " || $0 == "\t" || $0 == "<" }) { return false }
        if inside.contains("@") { return true }
        guard let colon = inside.firstIndex(of: ":") else { return false }
        let scheme = inside[..<colon]
        guard (2...32).contains(scheme.count), let head = scheme.first, head.isASCII, head.isLetter else { return false }
        return scheme.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "+" || $0 == "." || $0 == "-") }
    }

    /// `![alt](path)` and nothing else.
    private static func image(in text: String) -> (alt: String, path: String)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("!["), trimmed.hasSuffix(")"), let split = trimmed.range(of: "](") else { return nil }
        let alt = String(trimmed[trimmed.index(trimmed.startIndex, offsetBy: 2)..<split.lowerBound])
        let path = String(trimmed[split.upperBound..<trimmed.index(before: trimmed.endIndex)])
        let forbidden: Set<Character> = ["[", "]", "\n", "\r"]
        guard !alt.contains(where: forbidden.contains), !path.isEmpty,
              !path.contains(where: { $0 == "(" || $0 == ")" || $0 == "\n" || $0 == " " || $0 == "\t" || $0 == "<" }) else { return nil }
        return (alt, path)
    }
}

extension InlineText {
    /// The text of `runs` joined, each run's attributes over its own stretch. Offsets count Characters.
    init(markdownRuns runs: [MarkdownInlineRun]) {
        var string = ""
        var bounds: [(start: Int, end: Int)] = []
        for run in runs {
            let start = string.utf8.count
            string += run.text
            bounds.append((start, string.utf8.count))
        }
        // One walk over the joined text turns each UTF-8 boundary into a Character offset.
        var inline: [InlineRun] = []
        var index = string.startIndex
        var offset = 0
        func advance(toUTF8 target: Int) -> Int {
            let to = string.utf8.index(string.utf8.startIndex, offsetBy: target)
            offset += string.distance(from: index, to: to)
            index = to
            return offset
        }
        for (run, bound) in zip(runs, bounds) {
            let lower = advance(toUTF8: bound.start)
            let upper = advance(toUTF8: bound.end)
            var style: InlineStyle = []
            if run.bold { style.insert(.bold) }
            if run.italic { style.insert(.italic) }
            if run.strikethrough { style.insert(.strikethrough) }
            if run.code { style.insert(.code) }
            inline.append(InlineRun(range: lower..<upper, style: style, link: run.link))
        }
        self.init(string, runs: inline)
    }
}
