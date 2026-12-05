import Foundation

private let utf8ByteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]

extension Page {
    /// Sets the text of a block. A block with no text (a divider, an image), an unknown id, and a text the block
    /// already has change nothing. A code or raw block keeps plain text: the runs are dropped.
    public mutating func setText(_ text: InlineText, of id: BlockID) {
        guard let path = path(of: id) else { return }
        let current = block(at: path)
        guard current.kind.hasText else { return }
        let text = current.kind.keepsRuns ? text : InlineText(text.string)
        guard text != current.text else { return }
        claimByteOrderMark()
        withBlock(at: path) {
            $0.text = text
            $0.source = nil
        }
    }

    /// Changes a block's kind; the kind it already has changes nothing. A heading level is clamped to 1...6, a kind with
    /// no text (a divider, an image) empties the text, and a code or raw block keeps plain text.
    ///
    /// A kind that holds no children lifts the block's children out: they follow it as siblings at its depth, and they
    /// and their descendants are rewritten, as their depth changed. A nested block (an item is the only thing a list item
    /// holds) cannot become a kind that holds no children, so that is refused and changes nothing.
    public mutating func setKind(_ kind: BlockKind, of id: BlockID) {
        guard let path = path(of: id) else { return }
        var kind = kind
        if case .heading(let level) = kind { kind = .heading(level: min(max(level, 1), 6)) }
        guard kind != block(at: path).kind else { return }
        if path.count > 1, !kind.holdsChildren { return }
        claimByteOrderMark()
        withSiblings(parent: path.dropLast()) { siblings in
            let index = path[path.count - 1]
            var changed = siblings[index]
            changed.kind = kind
            changed.source = nil
            if !kind.hasText { changed.text = InlineText() } else if !kind.keepsRuns { changed.text = InlineText(changed.text.string) }
            var lifted: [Block] = []
            if !kind.holdsChildren {
                lifted = changed.children.map { child in
                    var child = child
                    child.forgetSubtree()
                    return child
                }
                changed.children = []
            }
            siblings[index] = changed
            siblings.insert(contentsOf: lifted, at: index + 1)
        }
    }

    /// Splits at a Character offset (clamped to the text). The first half keeps `id`; returns the new block, placed
    /// after it. A bullet, numbered or to-do block gives a new block of its kind (an unchecked to-do), any other a
    /// paragraph. The first half keeps the children when the split is at the end of the text, otherwise the new block
    /// takes them. A first half whose text did not change (a split at the end) keeps its source. An unknown id gives an
    /// id that is in no page.
    @discardableResult public mutating func split(_ id: BlockID, at offset: Int) -> BlockID {
        guard let path = path(of: id) else { return BlockID() }
        claimByteOrderMark()
        let current = block(at: path)
        let count = current.kind.hasText ? current.text.count : 0
        let offset = min(max(offset, 0), count)
        let newKind: BlockKind
        switch current.kind {
        case .bullet: newKind = .bullet
        case .numbered: newKind = .numbered
        case .todo: newKind = .todo(checked: false)
        default: newKind = .paragraph
        }
        var second = Block(kind: newKind, text: current.kind.hasText ? current.text.slice(offset..<count) : InlineText())
        withSiblings(parent: path.dropLast()) { siblings in
            let index = path[path.count - 1]
            if offset < count {
                second.children = siblings[index].children
                siblings[index].children = []
                let head = current.text.slice(0..<offset)
                if head != current.text {
                    siblings[index].text = head
                    siblings[index].source = nil
                }
            }
            siblings.insert(second, at: index + 1)
        }
        return second.id
    }

    /// Joins the block into the one before it in document order, which may be its parent or a child of a previous block.
    /// Returns that block and the offset of the seam, or nil when there is no block before it, or that block or this
    /// one has no text. The survivor keeps its kind. The joined block's children become the survivor's last children
    /// when it holds children, otherwise they follow it as siblings at its depth; either way they are rewritten. A
    /// survivor whose text does not change (the joined block is empty) keeps its source.
    @discardableResult public mutating func join(_ id: BlockID) -> (into: BlockID, offset: Int)? {
        let order = flattened.map(\.block)
        guard let position = order.firstIndex(where: { $0.id == id }), position > 0 else { return nil }
        let joined = order[position]
        let into = order[position - 1]
        guard into.kind.hasText, joined.kind.hasText, let joinedPath = path(of: id), let intoPath = path(of: into.id) else { return nil }
        claimByteOrderMark()
        let removed = detach(at: joinedPath)
        let text = into.kind.keepsRuns ? into.text + removed.text : InlineText(into.text.string + removed.text.string)
        let children = removed.children.map { child in
            var child = child
            child.forgetSubtree()
            return child
        }
        let holds = into.kind.holdsChildren
        withSiblings(parent: intoPath.dropLast()) { siblings in
            let index = intoPath[intoPath.count - 1]
            if text != siblings[index].text {
                siblings[index].text = text
                siblings[index].source = nil
            }
            if holds { siblings[index].children += children } else { siblings.insert(contentsOf: children, at: index + 1) }
        }
        return (into.id, into.text.count)
    }

    /// Makes the block the last child of the list item before it. Only a list item whose previous sibling is a list
    /// item can; false when not possible. The block and its descendants are rewritten, as their depth changed.
    @discardableResult public mutating func indent(_ id: BlockID) -> Bool {
        guard let path = path(of: id), let index = path.last, index > 0, block(at: path).kind.holdsChildren else { return false }
        var previousPath = Array(path)
        previousPath[previousPath.count - 1] = index - 1
        guard block(at: previousPath).kind.holdsChildren else { return false }
        claimByteOrderMark()
        var moved = detach(at: path)
        moved.forgetSubtree()
        withBlock(at: previousPath) { previous in
            // A first child has no blank line before it.
            if previous.children.isEmpty { moved.gapBefore = nil }
            previous.children.append(moved)
        }
        return true
    }

    /// Makes the child follow its parent, and its later siblings its own children. Only a child can; false when not
    /// possible. The block and its earlier descendants are rewritten, as their depth changed. The later siblings keep
    /// their depth, so they keep their lines unless they no longer sit under their parent's text.
    @discardableResult public mutating func outdent(_ id: BlockID) -> Bool {
        guard let path = path(of: id), path.count > 1 else { return false }
        claimByteOrderMark()
        let parentPath = Array(path.dropLast())
        let index = path[path.count - 1]
        withSiblings(parent: parentPath.dropLast()) { siblings in
            let parentIndex = parentPath[parentPath.count - 1]
            var moved = siblings[parentIndex].children[index]
            let later = Array(siblings[parentIndex].children[(index + 1)...])
            siblings[parentIndex].children.removeSubrange(index...)
            moved.forgetSubtree()
            moved.children += later
            siblings.insert(moved, at: parentIndex + 1)
        }
        return true
    }

    /// Moves the block and its children to follow `sibling` under `parent` (nil sibling: first; nil parent: top level).
    /// False, and no change, for an unknown id, a parent that holds no children (or a block that no child can be), a
    /// parent inside the block's own subtree, and a sibling that is not a child of `parent`. A move to where the block
    /// already is changes nothing.
    ///
    /// A move that keeps the depth keeps the block's source, and so its bytes, and takes the gap rule of the writer for
    /// its new place; one that changes the depth rewrites the block and its descendants. A list item below the top
    /// level also keeps its bytes only beside an untouched item that is indented the same, which proves it still
    /// belongs to the list it lands in; otherwise it is rewritten.
    @discardableResult public mutating func move(_ id: BlockID, toParent parent: BlockID?, after sibling: BlockID?) -> Bool {
        guard let path = path(of: id) else { return false }
        let moving = block(at: path)
        var parentPath: [Int] = []
        if let parent {
            guard let found = self.path(of: parent), block(at: found).kind.holdsChildren, moving.kind.holdsChildren,
                  !found.starts(with: path) else { return false }
            parentPath = found
        }
        var predecessor = -1
        if let sibling {
            guard sibling != id, let found = self.path(of: sibling), Array(found.dropLast()) == parentPath else { return false }
            predecessor = found[found.count - 1]
        }
        if Array(path.dropLast()) == parentPath, path[path.count - 1] - 1 == predecessor { return true }
        claimByteOrderMark()
        let depthChanged = path.count != parentPath.count + 1
        var moved = detach(at: path)
        moved.gapBefore = nil
        if depthChanged { moved.forgetSubtree() }
        // The detach may have shifted the paths of the parent and the sibling.
        let destination = parent.flatMap { self.path(of: $0) } ?? []
        let index = (sibling.flatMap { self.path(of: $0)?.last } ?? -1) + 1
        let original = self.original
        withSiblings(parent: destination[...]) { siblings in
            if !depthChanged, moved.source != nil, moved.kind.holdsChildren {
                let neighbours = [index > 0 ? siblings[index - 1] : nil, index < siblings.count ? siblings[index] : nil]
                if !Self.staysInPlace(moved, among: neighbours, atTopLevel: destination.isEmpty, original: original) { moved.source = nil }
            }
            // The page's leading blank lines stay before its first block.
            if destination.isEmpty, index == 0, let first = siblings.first {
                moved.gapBefore = first.gapBefore
                siblings[0].gapBefore = nil
            }
            siblings.insert(moved, at: index)
        }
        return true
    }

    /// Inserts a new block (it and its descendants are written as new) as a child of `parent` after `sibling`, or at the
    /// top level; a nil sibling is first. Nothing is inserted when `parent` is unknown, holds no children, or `sibling` is
    /// not its child; when a child of a list item is not itself a list item; or when an id of the block is already in
    /// the page. The page is never left with a block no file can say.
    public mutating func insert(_ block: Block, toParent parent: BlockID?, after sibling: BlockID?) {
        var parentPath: [Int] = []
        if let parent {
            guard let found = path(of: parent), self.block(at: found).kind.holdsChildren, block.kind.holdsChildren else { return }
            parentPath = found
        }
        var index = 0
        if let sibling {
            guard let found = path(of: sibling), Array(found.dropLast()) == parentPath else { return }
            index = found[found.count - 1] + 1
        }
        let existing = Set(flattened.map(\.block.id))
        func admissible(_ block: Block) -> Bool {
            !existing.contains(block.id) && block.children.allSatisfy { $0.kind.holdsChildren && admissible($0) }
        }
        guard admissible(block) else { return }
        claimByteOrderMark()
        var added = block
        added.forgetSubtree()
        added.resetGaps()
        withSiblings(parent: parentPath[...]) { siblings in
            if parentPath.isEmpty, index == 0, let first = siblings.first {
                added.gapBefore = first.gapBefore
                siblings[0].gapBefore = nil
            }
            siblings.insert(added, at: index)
        }
    }

    /// Removes the block and its children, with the blank lines before it. An unknown id changes nothing.
    public mutating func remove(_ id: BlockID) {
        guard let path = path(of: id) else { return }
        claimByteOrderMark()
        detach(at: path)
    }
}

// MARK: Tree walking

extension Page {
    /// The index path of the block with `id`: its index in `blocks`, then in each parent's `children`.
    private func path(of id: BlockID) -> [Int]? {
        func search(_ blocks: [Block], _ prefix: [Int]) -> [Int]? {
            for (index, block) in blocks.enumerated() {
                if block.id == id { return prefix + [index] }
                if let found = search(block.children, prefix + [index]) { return found }
            }
            return nil
        }
        return search(blocks, [])
    }

    private func block(at path: [Int]) -> Block {
        var siblings = blocks
        var found = siblings[path[0]]
        for index in path.dropFirst() {
            siblings = found.children
            found = siblings[index]
        }
        return found
    }

    private mutating func withBlock(at path: [Int], _ change: (inout Block) -> Void) {
        withSiblings(parent: path.dropLast()) { change(&$0[path[path.count - 1]]) }
    }

    /// Runs `body` on the sibling array that is `blocks`, or the children of the block at `parent`.
    private mutating func withSiblings<T>(parent: ArraySlice<Int>, _ body: (inout [Block]) -> T) -> T {
        Self.withSiblings(&blocks, parent: parent, body)
    }

    private static func withSiblings<T>(_ blocks: inout [Block], parent: ArraySlice<Int>, _ body: (inout [Block]) -> T) -> T {
        guard let head = parent.first else { return body(&blocks) }
        return withSiblings(&blocks[head].children, parent: parent.dropFirst(), body)
    }

    /// Takes the block at `path` out. A first sibling's gap (the page's leading blank lines, for the first block) goes
    /// to the sibling that becomes first, so those lines stay where they were.
    @discardableResult private mutating func detach(at path: [Int]) -> Block {
        withSiblings(parent: path.dropLast()) { siblings in
            let index = path[path.count - 1]
            let removed = siblings.remove(at: index)
            if index == 0, !siblings.isEmpty { siblings[0].gapBefore = removed.gapBefore }
            return removed
        }
    }

    /// A byte order mark in the first block's gap moves to the page, where it is written first whatever block that is.
    private mutating func claimByteOrderMark() {
        guard !byteOrderMark, original.starts(with: utf8ByteOrderMark) else { return }
        byteOrderMark = true
        let original = self.original
        func strip(_ blocks: inout [Block]) {
            for index in blocks.indices {
                if let gap = blocks[index].gapBefore, original[gap].starts(with: utf8ByteOrderMark) {
                    blocks[index].gapBefore = (gap.lowerBound + utf8ByteOrderMark.count)..<gap.upperBound
                }
                strip(&blocks[index].children)
            }
        }
        strip(&blocks)
        if original[tail].starts(with: utf8ByteOrderMark) { tail = (tail.lowerBound + utf8ByteOrderMark.count)..<tail.upperBound }
    }

    /// Whether an untouched list item moved between `neighbours` is still a sibling of them where its own bytes put it.
    private static func staysInPlace(_ moved: Block, among neighbours: [Block?], atTopLevel: Bool, original: [UInt8]) -> Bool {
        func indent(_ block: Block) -> ArraySlice<UInt8>? {
            block.source.map { original[$0].prefix { $0 == 32 || $0 == 9 } }
        }
        guard let own = indent(moved) else { return true }
        if atTopLevel, own.isEmpty { return true }
        var agreed = false
        for neighbour in neighbours.compactMap({ $0 }) {
            guard let theirs = indent(neighbour) else { continue }
            guard theirs.elementsEqual(own) else { return false }
            agreed = true
        }
        return agreed
    }
}

extension BlockKind {
    /// False for the kinds whose text is not styled: a code block's and a raw block's text is the file's own text.
    fileprivate var keepsRuns: Bool {
        switch self {
        case .code, .raw: false
        default: true
        }
    }
}

extension Block {
    /// Marks the block and every descendant as changed.
    fileprivate mutating func forgetSubtree() {
        source = nil
        for index in children.indices { children[index].forgetSubtree() }
    }

    /// Forgets the original gaps of the block and every descendant: it is a new block.
    fileprivate mutating func resetGaps() {
        gapBefore = nil
        for index in children.indices { children[index].resetGaps() }
    }
}
