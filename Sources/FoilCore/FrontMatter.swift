import Foundation

/// A front matter value: a scalar string or a list of strings.
public enum FrontMatterValue: Hashable, Sendable {
    case string(String)
    case list([String])
}

/// The line ending a newly written line uses.
public enum LineEnding: Sendable {
    case lf
    case crlf

    fileprivate var bytes: [UInt8] { self == .lf ? [10] : [13, 10] }
}

/// A page's YAML-style header, read without losing anything it does not understand.
///
/// The header is kept as its original lines. A line that belongs to a recognised key (`key: value`, `key: [a, b]`, or
/// `key:` followed by `- a` lines) is edited as a unit; every other line (comments, nested maps, multi-line scalars,
/// blank lines) belongs to no key and is written back byte for byte. Only a key that was set or removed is rewritten, and
/// only its own lines.
///
/// A key that appears twice is the first one: later duplicates are kept as unrecognised text, so they are neither
/// readable through the subscript nor changed by setting that key, and one of them becomes the key's value again
/// only if it is read from the file anew.
public struct FrontMatter: Hashable, Sendable {
    private struct Entry: Hashable, Sendable {
        /// The key, or nil for a line (or lines) that belongs to no key.
        var key: String?
        var value: FrontMatterValue?
        /// The entry's bytes as found, line terminators included; unused once `dirty`.
        var original: [UInt8]
        var dirty: Bool
        /// A list that was written as `- a` lines is written that way again.
        var blockList: Bool
    }

    private var entries: [Entry] = []
    /// The opening and closing fence lines as found; nil when the header was not read from a file.
    private var fences: (open: [UInt8], close: [UInt8])?
    /// Set when a key was removed, so that a header read from a file may become empty.
    private var edited = false

    /// An empty header.
    public init() {}

    public static func == (lhs: FrontMatter, rhs: FrontMatter) -> Bool {
        lhs.entries == rhs.entries && lhs.fences?.open == rhs.fences?.open && lhs.fences?.close == rhs.fences?.close
            && lhs.edited == rhs.edited
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(entries)
        hasher.combine(fences?.open)
        hasher.combine(fences?.close)
        hasher.combine(edited)
    }

    /// Splits `bytes` into front matter and body. Returns nil front matter when the bytes do not open with a
    /// `---` line that a later `---` or `...` line closes; `bodyStart` is then 0.
    public static func split(_ bytes: [UInt8]) -> (frontMatter: FrontMatter?, bodyStart: Int) {
        let lines = scanLines(bytes)
        guard let first = lines.first, isFence(first.text, closing: false) else { return (nil, 0) }
        guard let closeIndex = lines.indices.dropFirst().first(where: { isFence(lines[$0].text, closing: true) }) else {
            return (nil, 0)
        }
        // Pandoc's rule: a blank line right after the opening fence makes it a divider, and every line inside must be
        // header-shaped, so a page that opens with a divider keeps its text as body.
        if closeIndex > 2, isBlank(lines[1].text) { return (nil, 0) }
        var header = FrontMatter()
        header.fences = (Array(bytes[first.range]), Array(bytes[lines[closeIndex].range]))
        header.entries = parse(lines[1..<closeIndex], in: bytes)
        guard headerShaped(lines[1..<closeIndex].map(\.text)) else { return (nil, 0) }
        return (header, lines[closeIndex].range.upperBound)
    }

    /// The keys, in file order.
    public var keys: [String] { entries.compactMap(\.key) }

    /// The value of `key`; setting it replaces that key's lines, setting nil removes them, and a key not yet present is
    /// appended before the closing fence. Setting the value a key already has changes nothing.
    public subscript(key: String) -> FrontMatterValue? {
        get { entries.first { $0.key == key }?.value }
        set {
            let found = entries.firstIndex { $0.key == key }
            switch (found, newValue) {
            case (let index?, let value?):
                guard entries[index].value != value else { return }
                entries[index].value = value
                entries[index].dirty = true
            case (let index?, nil):
                entries.remove(at: index)
                edited = true
            case (nil, let value?):
                entries.append(Entry(key: key, value: value, original: [], dirty: true, blockList: false))
            case (nil, nil):
                break
            }
        }
    }

    /// The `id` key as a UUID; nil when absent or not a UUID. Setting nil removes the key.
    public var id: UUID? {
        get {
            guard case .string(let text)? = self["id"] else { return nil }
            return UUID(uuidString: text)
        }
        set { self["id"] = newValue.map { .string($0.uuidString) } }
    }

    /// True when `bytes(lineEnding:)` writes nothing: no fences were read from a file (or the last key was removed from
    /// them) and there is no key.
    public var isEmpty: Bool { entries.isEmpty && (fences == nil || edited) }

    /// The exact text, fences included; empty when `isEmpty`. Lines that were read are written as found; lines of a set key
    /// and the fences of a new header use `lineEnding`.
    public func bytes(lineEnding: LineEnding) -> [UInt8] {
        guard !isEmpty else { return [] }
        var out = fences?.open ?? [45, 45, 45] + lineEnding.bytes
        for entry in entries {
            if entry.dirty, let key = entry.key, let value = entry.value {
                out += Self.render(key: key, value: value, block: entry.blockList, lineEnding: lineEnding)
            } else {
                out += entry.original
            }
        }
        out += fences?.close ?? [45, 45, 45] + lineEnding.bytes
        return out
    }
}

// MARK: Reading

private struct Line {
    var range: Range<Int>
    /// The line without its terminator.
    var text: ArraySlice<UInt8>
}

extension FrontMatter {
    private static func scanLines(_ bytes: [UInt8]) -> [Line] {
        var lines: [Line] = []
        var start = 0
        while start < bytes.count {
            let end = bytes[start...].firstIndex(of: 10).map { $0 + 1 } ?? bytes.count
            var contentEnd = bytes[end - 1] == 10 ? end - 1 : end
            if contentEnd > start, bytes[contentEnd - 1] == 13, contentEnd < end { contentEnd -= 1 }
            lines.append(Line(range: start..<end, text: bytes[start..<contentEnd]))
            start = end
        }
        return lines
    }

    private static func isBlank(_ text: ArraySlice<UInt8>) -> Bool { text.allSatisfy { $0 == 32 || $0 == 9 } }

    /// Whether the lines between the fences can all be header: blank, a comment, indented, a `key:` line (including ones the
    /// parser declines: nested map, block scalar, anchor), or a `- ` item line that follows a `key:` with no value or another
    /// such item, blank lines and comments not breaking the chain. Anything else is body text between two dividers.
    private static func headerShaped(_ lines: [ArraySlice<UInt8>]) -> Bool {
        var itemsAllowed = false
        for line in lines {
            guard let text = String(bytes: line, encoding: .utf8) else { return false }
            guard let first = text.first else { continue }
            if first == " " || first == "\t" || first == "#" || first == "\r" { continue }
            if text == "-" || text.hasPrefix("- ") || text.hasPrefix("-\r") {
                guard itemsAllowed else { return false }
                continue
            }
            guard first != "[", let rest = valueAfterColon(text) else { return false }
            itemsAllowed = rest.isEmpty || rest.hasPrefix("#")
        }
        return true
    }

    /// The trimmed text after the first colon that ends a key, or nil when the line has none.
    private static func valueAfterColon(_ text: String) -> String? {
        var index = text.startIndex
        while index < text.endIndex {
            if text[index] == ":" {
                let after = text.index(after: index)
                if after == text.endIndex || text[after] == " " || text[after] == "\t" {
                    return String(text[after...]).trimmingCharacters(in: .whitespaces)
                }
            }
            index = text.index(after: index)
        }
        return nil
    }

    private static func isFence(_ text: ArraySlice<UInt8>, closing: Bool) -> Bool {
        var trimmed = text
        while let last = trimmed.last, last == 32 || last == 9 { trimmed.removeLast() }
        return trimmed.elementsEqual("---".utf8) || (closing && trimmed.elementsEqual("...".utf8))
    }

    private static func parse(_ lines: ArraySlice<Line>, in bytes: [UInt8]) -> [Entry] {
        var entries: [Entry] = []
        var seen: Set<String> = []
        var index = lines.startIndex
        while index < lines.endIndex {
            let line = lines[index]
            var consumed = 1
            if let parsed = parseKey(at: index, in: lines), !seen.contains(parsed.key) {
                seen.insert(parsed.key)
                consumed = parsed.lineCount
                let range = line.range.lowerBound..<lines[index + consumed - 1].range.upperBound
                entries.append(Entry(
                    key: parsed.key, value: parsed.value, original: Array(bytes[range]), dirty: false, blockList: parsed.block))
            } else {
                entries.append(Entry(key: nil, value: nil, original: Array(bytes[line.range]), dirty: false, blockList: false))
            }
            index += consumed
        }
        return entries
    }

    private static func parseKey(
        at index: Int, in lines: ArraySlice<Line>
    ) -> (key: String, value: FrontMatterValue, lineCount: Int, block: Bool)? {
        guard let text = String(bytes: lines[index].text, encoding: .utf8), let colon = keyColon(in: text) else { return nil }
        let key = String(text[..<colon]).trimmingCharacters(in: .whitespaces)
        let rest = String(text[text.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        if rest.isEmpty || rest.hasPrefix("#") {
            var items: [String] = []
            var next = index + 1
            while next < lines.endIndex, let item = blockItem(lines[next].text) {
                guard let scalar = scalar(item) else { return nil }
                items.append(scalar)
                next += 1
            }
            if !items.isEmpty { return (key, .list(items), next - index, true) }
            if next < lines.endIndex, let first = lines[next].text.first, first == 32 || first == 9 { return nil }
            return (key, .string(""), 1, false)
        }
        if rest.hasPrefix("[") {
            guard let items = flowList(rest) else { return nil }
            return (key, .list(items), 1, false)
        }
        guard let value = scalar(rest) else { return nil }
        return (key, .string(value), 1, false)
    }

    /// The index of the colon that ends a top-level key, or nil when the line is not a `key: value` line.
    private static func keyColon(in text: String) -> String.Index? {
        guard let first = text.first, !" \t#-[]{}&*!|>'\"%@?".contains(first) else { return nil }
        var index = text.startIndex
        while index < text.endIndex {
            if text[index] == ":" {
                let after = text.index(after: index)
                if after == text.endIndex || text[after] == " " || text[after] == "\t" { return index }
            }
            index = text.index(after: index)
        }
        return nil
    }

    private static func blockItem(_ line: ArraySlice<UInt8>) -> String? {
        guard let text = String(bytes: line, encoding: .utf8) else { return nil }
        let trimmed = text.drop { $0 == " " || $0 == "\t" }
        if trimmed == "-" { return "" }
        guard trimmed.hasPrefix("- ") else { return nil }
        return String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
    }

    /// A plain, single-quoted or double-quoted scalar, optionally followed by a ` # comment`; nil when it is none of those
    /// (an unclosed quote, a block scalar, an anchor) so that the line stays text.
    private static func scalar(_ raw: String) -> String? {
        guard let first = raw.first else { return "" }
        if first == "\"" || first == "'" {
            guard let (value, end) = quoted(raw[...]) else { return nil }
            let tail = raw[end...].trimmingCharacters(in: .whitespaces)
            return tail.isEmpty || tail.hasPrefix("#") ? value : nil
        }
        if "|>&*!%@`{".contains(first) { return nil }
        if let hash = raw.range(of: " #") { return String(raw[..<hash.lowerBound]).trimmingCharacters(in: .whitespaces) }
        return raw
    }

    /// The text of the quoted scalar at the start of `raw` and the index after its closing quote.
    private static func quoted(_ raw: Substring) -> (String, String.Index)? {
        guard let quote = raw.first else { return nil }
        var value = ""
        var index = raw.index(after: raw.startIndex)
        while index < raw.endIndex {
            let char = raw[index]
            let next = raw.index(after: index)
            if quote == "'", char == "'" {
                if next < raw.endIndex, raw[next] == "'" {
                    value.append("'")
                    index = raw.index(after: next)
                    continue
                }
                return (value, next)
            }
            if quote == "\"", char == "\"" { return (value, next) }
            if quote == "\"", char == "\\", next < raw.endIndex {
                let escaped = raw[next]
                switch escaped {
                case "n": value.append("\n")
                case "t": value.append("\t")
                case "r": value.append("\r")
                default: value.append(escaped)
                }
                index = raw.index(after: next)
                continue
            }
            value.append(char)
            index = next
        }
        return nil
    }

    private static func flowList(_ raw: String) -> [String]? {
        guard raw.hasPrefix("[") else { return nil }
        var items: [String] = []
        var index = raw.index(after: raw.startIndex)
        while true {
            while index < raw.endIndex, raw[index] == " " { index = raw.index(after: index) }
            guard index < raw.endIndex else { return nil }
            if raw[index] == "]" {
                let tail = raw[raw.index(after: index)...].trimmingCharacters(in: .whitespaces)
                return tail.isEmpty || tail.hasPrefix("#") ? items : nil
            }
            let item: String
            if raw[index] == "\"" || raw[index] == "'" {
                guard let (value, end) = quoted(raw[index...]) else { return nil }
                item = value
                index = end
            } else {
                let stop = raw[index...].firstIndex { $0 == "," || $0 == "]" } ?? raw.endIndex
                item = String(raw[index..<stop]).trimmingCharacters(in: .whitespaces)
                index = stop
            }
            items.append(item)
            while index < raw.endIndex, raw[index] == " " { index = raw.index(after: index) }
            guard index < raw.endIndex else { return nil }
            if raw[index] == "," { index = raw.index(after: index) }
        }
    }
}

// MARK: Writing

extension FrontMatter {
    private static func render(key: String, value: FrontMatterValue, block: Bool, lineEnding: LineEnding) -> [UInt8] {
        let end = lineEnding.bytes
        switch value {
        case .string(let text):
            return Array("\(key): \(scalarText(text))".utf8) + end
        case .list(let items) where block && !items.isEmpty:
            return items.reduce(Array("\(key):".utf8) + end) { $0 + Array("- \(scalarText($1))".utf8) + end }
        case .list(let items):
            return Array("\(key): [\(items.map(scalarText).joined(separator: ", "))]".utf8) + end
        }
    }

    private static func scalarText(_ text: String) -> String {
        let special = ": # [ ] { } , & * ! | > ' \" % @".split(separator: " ").joined()
        let needsQuotes = text.isEmpty || text.first == " " || text.last == " " || text.first == "-"
            || text.contains { special.contains($0) || $0 == "\n" || $0 == "\r" || $0 == "\t" || $0 == "\\" }
        guard needsQuotes else { return text }
        var out = "\""
        for char in text {
            switch char {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default: out.append(char)
            }
        }
        return out + "\""
    }
}
