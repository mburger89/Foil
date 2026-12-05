import Foundation

/// A block's identity within one process. Never written to a file: reading a page again gives its blocks new ids.
public struct BlockID: Hashable, Sendable {
    private let rawValue: UInt64

    /// A new id, unique within the process and across threads.
    public init() {
        rawValue = BlockIDCounter.shared.next()
    }
}

private final class BlockIDCounter: @unchecked Sendable {
    static let shared = BlockIDCounter()
    private let lock = NSLock()
    private var last: UInt64 = 0

    func next() -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        last += 1
        return last
    }
}

/// What a block is. `.raw` keeps Markdown Foil does not model, exactly as found: its text's string is the source.
public enum BlockKind: Hashable, Sendable {
    case paragraph
    /// `level` is 1...6.
    case heading(level: Int)
    case bullet
    case numbered
    case todo(checked: Bool)
    case quote
    case code(language: String?)
    case divider
    case image(alt: String, path: String)
    case raw
}

extension BlockKind {
    /// True for the list kinds, the only blocks that may have children.
    public var holdsChildren: Bool {
        switch self {
        case .bullet, .numbered, .todo: true
        default: false
        }
    }

    /// False for `.divider` and `.image`, which carry no text.
    public var hasText: Bool {
        switch self {
        case .divider, .image: false
        default: true
        }
    }
}

/// One block of a page. Equality and hashing look at `kind`, `text` and `children`, never at `id`, `source` or
/// `gapBefore`: two blocks that would write the same Markdown are equal.
public struct Block: Identifiable, Hashable, Sendable {
    public let id: BlockID
    public internal(set) var kind: BlockKind
    public internal(set) var text: InlineText
    /// Non-empty only under `.bullet`, `.numbered` and `.todo`.
    public internal(set) var children: [Block]
    /// Byte range of this block's own lines in the page's original bytes; nil for a new or rewritten block.
    var source: Range<Int>?
    /// Byte range of the bytes between the previous block and this one in the original; nil for a new block.
    var gapBefore: Range<Int>?

    public init(kind: BlockKind, text: InlineText = InlineText(), children: [Block] = []) {
        id = BlockID()
        self.kind = kind
        self.text = text
        self.children = children
    }

    public static func == (lhs: Block, rhs: Block) -> Bool {
        lhs.kind == rhs.kind && lhs.text == rhs.text && lhs.children == rhs.children
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(kind)
        hasher.combine(text)
        hasher.combine(children)
    }
}
