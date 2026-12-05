import MetalUIMarkdown

extension InlineText {
    /// The text as inline Markdown that reads back to the same text and styles: `**` bold, `*` italic, `~~`
    /// strikethrough, backticks for code, `[text](destination)` for a link.
    ///
    /// Bold, italic and strikethrough nest, the longest stretch outermost, so adjacent runs that share a style share
    /// one delimiter pair; a link or a code span sits inside them. A delimiter cannot open before whitespace or close
    /// after it, so whitespace at a styled stretch's edge is written outside the delimiters (and so loses the style).
    public func markdown() -> String {
        var writer = InlineWriter(text: self)
        return writer.write()
    }
}

/// A stretch of the text between two attribute changes: `chars[range]` with one style and link.
private struct Piece {
    var range: Range<Int>
    var style: InlineStyle
    var link: String?
}

private struct InlineWriter {
    let chars: [Character]
    /// `needsEscape[i]`: `chars[i]` is written with a backslash before it (unstyled and styled text, not code).
    private(set) var needsEscape: [Bool]
    /// `leadsLine[i]`: `chars[i]` is a space or tab with only spaces and tabs before it on its line.
    let leadsLine: [Bool]
    let pieces: [Piece]
    var out = ""

    private static let alwaysEscaped: Set<Unicode.Scalar> = ["\\", "*", "_", "~", "[", "]", "<", "`"]
    private static let lineStartEscaped: Set<Unicode.Scalar> = ["#", ">", "-", "+", "="]

    init(text: InlineText) {
        let chars = Array(text.string)
        self.chars = chars
        needsEscape = InlineWriter.escapes(chars)
        var leads = [Bool](repeating: false, count: chars.count)
        var atLineStart = true
        for (index, character) in chars.enumerated() {
            if atLineStart, character == " " || character == "\t" {
                leads[index] = true
            } else {
                atLineStart = character == "\n"
            }
        }
        leadsLine = leads
        var pieces: [Piece] = []
        var cursor = 0
        for run in text.runs {
            if cursor < run.range.lowerBound { pieces.append(Piece(range: cursor..<run.range.lowerBound, style: [], link: nil)) }
            pieces.append(Piece(range: run.range, style: run.style, link: run.link))
            cursor = run.range.upperBound
        }
        if cursor < chars.count { pieces.append(Piece(range: cursor..<chars.count, style: [], link: nil)) }
        self.pieces = pieces
        // `![` starts an image: a `!` before a link is escaped.
        for piece in pieces where piece.link != nil && piece.range.lowerBound > 0 && chars[piece.range.lowerBound - 1] == "!" {
            needsEscape[piece.range.lowerBound - 1] = true
        }
    }

    mutating func write() -> String {
        emit(pieces)
        return out
    }

    // MARK: Escaping

    private static func escapes(_ chars: [Character]) -> [Bool] {
        var flags = [Bool](repeating: false, count: chars.count)
        var lineStart = true
        var index = 0
        while index < chars.count {
            let scalar = chars[index].unicodeScalars.first
            if let scalar, alwaysEscaped.contains(scalar) { flags[index] = true }
            if lineStart, let scalar {
                if lineStartEscaped.contains(scalar) {
                    flags[index] = true
                } else if scalar.properties.numericType != nil, chars[index].isASCII, chars[index].isNumber {
                    var end = index
                    while end < chars.count, chars[end].isASCII, chars[end].isNumber { end += 1 }
                    if end < chars.count, chars[end] == "." || chars[end] == ")" { flags[end] = true }
                }
            }
            if scalar == "&", entityFollows(chars, after: index) { flags[index] = true }
            lineStart = chars[index] == "\n"
            index += 1
        }
        return flags
    }

    /// `&name;`, `&#12;` or `&#x1F;` follows the ampersand at `index`.
    private static func entityFollows(_ chars: [Character], after index: Int) -> Bool {
        var end = index + 1
        while end < chars.count, end - index <= 32, chars[end].isASCII, chars[end].isLetter || chars[end].isNumber || chars[end] == "#" {
            end += 1
        }
        return end > index + 1 && end < chars.count && chars[end] == ";"
    }

    // MARK: Emission

    /// The delimiters of the three nesting styles, in the order that breaks a tie between equally long stretches.
    private static let nesting: [(style: InlineStyle, delimiter: String)] = [
        (.bold, "**"), (.italic, "*"), (.strikethrough, "~~")
    ]

    /// Writes `pieces`. The style with the longest unbroken stretch is the outermost, so a stretch that another
    /// style's boundary falls inside is cut as little as possible; what is left is written inside it. A link and a
    /// code span are leaves: the reader keeps no style or code inside a link, so a styled link is wrapped by its style.
    private mutating func emit(_ pieces: [Piece]) {
        guard let (style, delimiter) = outermost(pieces) else { return emitLeaves(pieces) }
        var index = 0
        while index < pieces.count {
            let inside = pieces[index].style.contains(style)
            var end = index
            while end < pieces.count, pieces[end].style.contains(style) == inside { end += 1 }
            var group = Array(pieces[index..<end])
            index = end
            guard inside else { emit(group); continue }
            for slot in group.indices { group[slot].style.remove(style) }
            // A delimiter cannot open before whitespace or close after it: the whitespace goes outside.
            let (lead, core, trail) = splitWhitespace(group)
            emit(lead)
            if core.isEmpty {
                // Only whitespace carried the style: no delimiter can hold it.
                emit(trail)
            } else {
                out += delimiter
                emit(core)
                out += delimiter
                emit(trail)
            }
        }
    }

    private func outermost(_ pieces: [Piece]) -> (style: InlineStyle, delimiter: String)? {
        var best: (style: InlineStyle, delimiter: String)?
        var bestLength = 0
        for candidate in InlineWriter.nesting {
            var length = 0
            for piece in pieces {
                if piece.style.contains(candidate.style) {
                    length += piece.range.count
                    if length > bestLength {
                        bestLength = length
                        best = candidate
                    }
                } else {
                    length = 0
                }
            }
        }
        return best
    }

    private mutating func emitLeaves(_ pieces: [Piece]) {
        var index = 0
        while index < pieces.count {
            let link = pieces[index].link
            let isCode = link == nil && pieces[index].style.contains(.code)
            var end = index
            while end < pieces.count, pieces[end].link == link,
                  link != nil || pieces[end].style.contains(.code) == isCode { end += 1 }
            let group = pieces[index..<end]
            index = end
            if let link {
                let text = String(group.flatMap { chars[$0.range] })
                if readsAsAutolink(text, link, followedBy: group.last!.range.upperBound) {
                    out += text
                } else {
                    out += "["
                    for piece in group { writeText(piece.range) }
                    out += "](" + InlineWriter.destination(link) + ")"
                }
            } else if isCode {
                writeCode(String(group.flatMap { chars[$0.range] }))
            } else {
                for piece in group { writeText(piece.range) }
            }
        }
    }

    /// Whether `text`, written bare where it stands, reads back as one link to `link` and nothing else is linked or
    /// styled. The reader links a bare `https://x`, `www.x` or `a@b.co`; trimming of trailing punctuation, or a
    /// letter right before or after, can change what it links, so the check reads the text with its neighbours.
    private func readsAsAutolink(_ text: String, _ link: String, followedBy next: Int) -> Bool {
        var after = ""
        if next < chars.count { after = (needsEscape[next] ? "\\" : "") + String(chars[next]) }
        let runs = markdownInlineRuns(String(out.suffix(3)) + text + after)
        let linked = runs.filter { $0.link != nil }
        return linked.count == 1 && linked[0].text == text && linked[0].link == link
            && !runs.contains { $0.bold || $0.italic || $0.strikethrough || $0.code }
    }

    private mutating func writeText(_ range: Range<Int>) {
        for offset in range {
            let character = chars[offset]
            if character == "\n" {
                // A line break is written only between two lines that have content; a blank line would end the block.
                let between = offset > 0 && offset + 1 < chars.count && chars[offset + 1] != "\n"
                out += between ? "\n" : "&#10;"
            } else if leadsLine[offset] {
                // Whitespace opening a line would be dropped, or make an indented code block.
                out += character == " " ? "&#32;" : "&#9;"
            } else {
                if needsEscape[offset] { out += "\\" }
                out.append(character)
            }
        }
    }

    /// Splits `pieces` into leading whitespace, the rest, and trailing whitespace. All whitespace: the rest is empty
    /// and the whitespace is the trailing part.
    private func splitWhitespace(_ pieces: [Piece]) -> (lead: [Piece], core: [Piece], trail: [Piece]) {
        var first = 0
        var piece = 0
        var from = 0
        search: while piece < pieces.count {
            for offset in pieces[piece].range where !chars[offset].isWhitespace {
                first = offset
                from = piece
                break search
            }
            piece += 1
        }
        guard piece < pieces.count else { return ([], [], pieces) }
        var last = first
        var until = from
        for (slot, candidate) in pieces.enumerated().reversed() {
            if let found = candidate.range.last(where: { !chars[$0].isWhitespace }) {
                last = found
                until = slot
                break
            }
        }
        var lead = Array(pieces[..<from])
        var trail = Array(pieces[(until + 1)...])
        var core = Array(pieces[from...until])
        // Trim the last piece first: with one piece both trims land on it.
        let tail = core.count - 1
        if last + 1 < core[tail].range.upperBound {
            let cut = core[tail]
            trail.insert(Piece(range: (last + 1)..<cut.range.upperBound, style: cut.style, link: cut.link), at: 0)
            core[tail].range = cut.range.lowerBound..<(last + 1)
        }
        if core[0].range.lowerBound < first {
            let cut = core[0]
            lead.append(Piece(range: cut.range.lowerBound..<first, style: cut.style, link: cut.link))
            core[0].range = first..<core[0].range.upperBound
        }
        return (lead, core, trail)
    }

    /// A code span: a backtick fence of a length the text holds no run of, padded with a space where the text starts
    /// or ends with a backtick, or starts and ends with a space (the reader strips one from each side then).
    private mutating func writeCode(_ text: String) {
        var runs: Set<Int> = []
        var current = 0
        for character in text {
            if character == "`" {
                current += 1
            } else if current > 0 {
                runs.insert(current)
                current = 0
            }
        }
        if current > 0 { runs.insert(current) }
        var length = 1
        while runs.contains(length) { length += 1 }
        let fence = String(repeating: "`", count: length)
        let allSpaces = text.allSatisfy { $0 == " " }
        let pad = text.hasPrefix("`") || text.hasSuffix("`") || (!allSpaces && text.hasPrefix(" ") && text.hasSuffix(" "))
        out += fence + (pad ? " " : "") + text + (pad ? " " : "") + fence
    }

    private static func destination(_ link: String) -> String {
        let needsBrackets = link.isEmpty || link.contains { " ()<>\n".contains($0) }
        var escaped = ""
        for character in link {
            if character == "\\" || (needsBrackets && (character == "<" || character == ">")) { escaped += "\\" }
            escaped.append(character)
        }
        return needsBrackets ? "<" + escaped + ">" : escaped
    }
}
