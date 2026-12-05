import Foundation

/// Why a page could not be read.
public enum PageError: Error, Equatable {
    /// The bytes are not valid UTF-8. A page is never read lossily.
    case notUTF8
}

/// A Markdown page: its front matter and a block model, over the file's original bytes.
///
/// The page keeps the bytes it was read from. Every block read from them remembers its byte range, so a block no
/// one has touched is written back as exactly the bytes it came from.
public struct Page: Sendable {
    public var frontMatter: FrontMatter
    public internal(set) var blocks: [Block]
    /// The first line terminator found; LF when there is none.
    public let lineEnding: LineEnding

    /// The bytes the page was read from, byte order mark and front matter included. Block ranges index into them.
    let original: [UInt8]
    /// True when a UTF-8 byte order mark precedes front matter, which is then kept apart from it. With no front
    /// matter the mark is part of the first block's gap instead, until an edit moves it here (`claimByteOrderMark`).
    var byteOrderMark: Bool
    /// The front matter's bytes in `original`; empty when the page has none.
    let headerRange: Range<Int>
    /// The bytes after the last block: blank lines, or everything of a page with no blocks.
    var tail: Range<Int>

    /// An empty page, LF.
    public init() {
        self.init(bytes: [])
    }

    /// Reads a page from a file's bytes. Throws `PageError.notUTF8` when they are not UTF-8.
    public init(data: Data) throws {
        let bytes = [UInt8](data)
        guard String(bytes: bytes, encoding: .utf8) != nil else { throw PageError.notUTF8 }
        self.init(bytes: bytes)
    }

    /// Reads a page from text.
    public init(markdown: String) {
        self.init(bytes: Array(markdown.utf8))
    }

    /// The block with `id`, at any depth.
    public func block(_ id: BlockID) -> Block? {
        flattened.first { $0.block.id == id }?.block
    }

    /// Every block in document order with its depth: a block, then its children.
    public var flattened: [(block: Block, depth: Int)] {
        var out: [(block: Block, depth: Int)] = []
        func walk(_ blocks: [Block], _ depth: Int) {
            for block in blocks {
                out.append((block, depth))
                walk(block.children, depth + 1)
            }
        }
        walk(blocks, 0)
        return out
    }
}
