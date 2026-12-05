/// Character styles a run can carry.
public struct InlineStyle: OptionSet, Hashable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let bold = InlineStyle(rawValue: 1 << 0)
    public static let italic = InlineStyle(rawValue: 1 << 1)
    public static let strikethrough = InlineStyle(rawValue: 1 << 2)
    public static let code = InlineStyle(rawValue: 1 << 3)
}

/// A styled or linked stretch of an `InlineText`.
public struct InlineRun: Hashable, Sendable {
    /// Character offsets into `InlineText.string`.
    public var range: Range<Int>
    public var style: InlineStyle
    /// The link destination; nil for no link.
    public var link: String?

    public init(range: Range<Int>, style: InlineStyle = [], link: String? = nil) {
        self.range = range
        self.style = style
        self.link = link
    }

    fileprivate var isPlain: Bool { style.isEmpty && link == nil }
    fileprivate func sameAttributes(as other: InlineRun) -> Bool { style == other.style && link == other.link }
}

/// A string with styled runs over it. Offsets count `Character`s. Every operation costs time linear in the text's
/// length plus its run count (one pass to turn offsets into string indexes, one over the runs).
public struct InlineText: Hashable, Sendable {
    /// The text. Read-only from outside: every change goes through `replace`, which keeps `runs` pointing at it.
    public private(set) var string: String
    /// Ascending, non-overlapping, never empty-ranged, never unstyled, with neighbours of equal attributes merged.
    public private(set) var runs: [InlineRun]

    /// Runs that overlap are flattened (styles union, the later run's link wins); out-of-range runs are clipped.
    public init(_ string: String = "", runs: [InlineRun] = []) {
        self.string = string
        self.runs = InlineText.normalised(runs, count: runs.isEmpty ? 0 : string.count)
    }

    /// The number of Characters.
    public var count: Int { string.count }

    /// Replaces `range` (clamped to the text) with `text`, shifting and clipping runs. Text that brings no runs of its
    /// own takes the style of the Character before the range, so typing inside a run or at its end extends it and
    /// typing at its start does not. It takes the link only when the Characters on both sides of the range carry the
    /// same link (typing inside it): a link does not grow at its end.
    public mutating func replace(_ range: Range<Int>, with text: InlineText) {
        let oldCount = count
        let lo = min(max(range.lowerBound, 0), oldCount)
        let hi = min(max(range.upperBound, lo), oldCount)
        let insertedCount = text.count
        var inherited: (style: InlineStyle, link: String?)?
        if text.runs.isEmpty && insertedCount > 0 && lo > 0 {
            inherited = attributes(at: lo - 1)
            // A link stops at its end: it is inherited only by text typed inside it.
            if let link = inherited?.link, attributes(at: hi).link != link { inherited?.link = nil }
        }

        let start = string.index(string.startIndex, offsetBy: lo)
        let end = string.index(start, offsetBy: hi - lo)
        string.replaceSubrange(start..<end, with: text.string)

        let delta = insertedCount - (hi - lo)
        var next: [InlineRun] = []
        next.reserveCapacity(runs.count + text.runs.count + 2)
        for run in runs where run.range.lowerBound < lo {
            var head = run
            head.range = run.range.lowerBound..<min(run.range.upperBound, lo)
            next.append(head)
        }
        if let inherited, !(inherited.style.isEmpty && inherited.link == nil) {
            next.append(InlineRun(range: lo..<(lo + insertedCount), style: inherited.style, link: inherited.link))
        }
        for run in text.runs {
            next.append(InlineRun(range: (run.range.lowerBound + lo)..<(run.range.upperBound + lo), style: run.style, link: run.link))
        }
        for run in runs where run.range.upperBound > hi {
            var tail = run
            let from = max(run.range.lowerBound, hi)
            tail.range = (from + delta)..<(run.range.upperBound + delta)
            next.append(tail)
        }
        runs = InlineText.normalised(next, count: string.count)
    }

    /// The text of `range` (clamped) with the runs that overlap it, clipped and shifted to start at 0.
    public func slice(_ range: Range<Int>) -> InlineText {
        let total = count
        let lo = min(max(range.lowerBound, 0), total)
        let hi = min(max(range.upperBound, lo), total)
        let start = string.index(string.startIndex, offsetBy: lo)
        let end = string.index(start, offsetBy: hi - lo)
        var sliced = InlineText()
        sliced.string = String(string[start..<end])
        sliced.runs = runs.compactMap { run in
            let from = max(run.range.lowerBound, lo)
            let to = min(run.range.upperBound, hi)
            guard from < to else { return nil }
            return InlineRun(range: (from - lo)..<(to - lo), style: run.style, link: run.link)
        }
        return sliced
    }

    /// Turns `style` on or off over `range` (clamped), leaving everything else as it was.
    public mutating func setStyle(_ style: InlineStyle, on: Bool, in range: Range<Int>) {
        rewrite(range) { run in
            if on { run.style.formUnion(style) } else { run.style.subtract(style) }
        }
    }

    /// Sets the link over `range` (clamped); nil removes it.
    public mutating func setLink(_ destination: String?, in range: Range<Int>) {
        rewrite(range) { run in run.link = destination }
    }

    /// The style and link of the Character at `offset`; no style and no link outside the text.
    public func attributes(at offset: Int) -> (style: InlineStyle, link: String?) {
        var low = 0
        var high = runs.count
        while low < high {
            let mid = (low + high) / 2
            let run = runs[mid]
            if offset < run.range.lowerBound {
                high = mid
            } else if offset >= run.range.upperBound {
                low = mid + 1
            } else {
                return (run.style, run.link)
            }
        }
        return ([], nil)
    }

    public static func + (a: InlineText, b: InlineText) -> InlineText {
        let shift = a.count
        var joined = InlineText()
        joined.string = a.string + b.string
        let shifted = b.runs.map {
            InlineRun(range: ($0.range.lowerBound + shift)..<($0.range.upperBound + shift), style: $0.style, link: $0.link)
        }
        joined.runs = normalised(a.runs + shifted, count: joined.string.count)
        return joined
    }

    /// Applies `change` to every Character of `range`, including those no run covers yet.
    private mutating func rewrite(_ range: Range<Int>, _ change: (inout InlineRun) -> Void) {
        let total = count
        let lo = min(max(range.lowerBound, 0), total)
        let hi = min(max(range.upperBound, lo), total)
        guard lo < hi else { return }
        var out: [InlineRun] = []
        out.reserveCapacity(runs.count + 2)
        var cursor = lo
        func gap(to end: Int) {
            guard cursor < end else { return }
            var piece = InlineRun(range: cursor..<end)
            change(&piece)
            out.append(piece)
            cursor = end
        }
        for run in runs {
            if run.range.upperBound <= lo {
                out.append(run)
                continue
            }
            if run.range.lowerBound >= hi {
                gap(to: hi)
                out.append(run)
                continue
            }
            if run.range.lowerBound < lo {
                var head = run
                head.range = run.range.lowerBound..<lo
                out.append(head)
            }
            gap(to: max(run.range.lowerBound, lo))
            var middle = run
            middle.range = max(run.range.lowerBound, lo)..<min(run.range.upperBound, hi)
            change(&middle)
            out.append(middle)
            cursor = middle.range.upperBound
            if run.range.upperBound > hi {
                var tail = run
                tail.range = hi..<run.range.upperBound
                out.append(tail)
            }
        }
        gap(to: hi)
        runs = InlineText.normalised(out, count: total)
    }

    /// Clips to `0..<count`, flattens overlaps, drops empty and plain runs, merges equal neighbours.
    private static func normalised(_ given: [InlineRun], count: Int) -> [InlineRun] {
        var clipped: [InlineRun] = []
        clipped.reserveCapacity(given.count)
        for var run in given {
            let lower = max(run.range.lowerBound, 0)
            let upper = min(run.range.upperBound, count)
            guard lower < upper else { continue }
            run.range = lower..<upper
            clipped.append(run)
        }
        var ordered = true
        for index in clipped.indices.dropFirst() where clipped[index].range.lowerBound < clipped[index - 1].range.upperBound {
            ordered = false
            break
        }
        let flat = ordered ? clipped : flatten(clipped)
        var merged: [InlineRun] = []
        merged.reserveCapacity(flat.count)
        for run in flat where !run.isPlain {
            if let last = merged.last, last.range.upperBound == run.range.lowerBound, last.sameAttributes(as: run) {
                merged[merged.count - 1].range = last.range.lowerBound..<run.range.upperBound
            } else {
                merged.append(run)
            }
        }
        return merged
    }

    /// Splits overlapping runs at every boundary: styles union, the later run's link wins. Quadratic in the run count,
    /// and reached only for runs handed to `init` out of order or overlapping.
    private static func flatten(_ runs: [InlineRun]) -> [InlineRun] {
        let points = Array(Set(runs.flatMap { [$0.range.lowerBound, $0.range.upperBound] })).sorted()
        var out: [InlineRun] = []
        for (from, to) in zip(points, points.dropFirst()) {
            var segment = InlineRun(range: from..<to)
            var covered = false
            for run in runs where run.range.lowerBound <= from && to <= run.range.upperBound {
                covered = true
                segment.style.formUnion(run.style)
                if run.link != nil { segment.link = run.link }
            }
            if covered { out.append(segment) }
        }
        return out
    }
}
