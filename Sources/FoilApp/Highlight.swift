import Foundation
import MetalUI

/// Which letters of a title or a line a query matched, for the semibold run in quick open and the search pane.
///
/// The rule is `FoilVault`'s title match: both sides folded to lower case without diacritics, then a whole run if the
/// query is a substring, else the first letters in order (a subsequence).
enum Highlight {
    /// The offsets, in `Character`s of `text`, of the letters `query` matched; empty when it does not match.
    /// `subsequence: false` takes a contiguous match only, which is what a search hit's line shows.
    static func positions(of query: String, in text: String, subsequence: Bool = true) -> [Int] {
        let wanted = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !wanted.isEmpty else { return [] }
        var folded: [(letter: Character, origin: Int)] = []
        for (offset, character) in text.enumerated() {
            for letter in fold(String(character)) { folded.append((letter, offset)) }
        }
        let letters = folded.map(\.letter)
        let target = Array(wanted)
        if let start = firstRun(of: target, in: letters) {
            return unique(folded[start..<start + target.count].map(\.origin))
        }
        guard subsequence else { return [] }
        var found: [Int] = []
        var next = 0
        for entry in folded where next < target.count && entry.letter == target[next] {
            found.append(entry.origin)
            next += 1
        }
        return next == target.count ? unique(found) : []
    }

    /// `text` as one `Text`, the letters at `positions` semibold.
    @MainActor
    static func text(
        _ text: String, marking positions: [Int], size: Double, color: Color, markColor: Color? = nil, fill: Color? = nil
    ) -> Text {
        Text(attributed(text, marking: positions, size: size, color: color, markColor: markColor, fill: fill))
    }

    /// `text` with the letters at `positions` semibold in `markColor` over `fill`, the rest regular in `color`.
    static func attributed(
        _ text: String, marking positions: [Int], size: Double, color: Color, markColor: Color? = nil, fill: Color? = nil
    ) -> AttributedString {
        let marked = Set(positions)
        var result = AttributedString()
        var run = ""
        var runIsMarked = false
        func flush() {
            guard !run.isEmpty else { return }
            var piece = AttributedString(run)
            piece.font = .system(size: size, weight: runIsMarked ? .semibold : .regular)
            piece.foregroundColor = runIsMarked ? (markColor ?? color) : color
            if runIsMarked, let fill { piece.backgroundColor = fill }
            result += piece
            run = ""
        }
        for (offset, character) in text.enumerated() {
            let isMarked = marked.contains(offset)
            if isMarked != runIsMarked { flush() }
            runIsMarked = isMarked
            run.append(character)
        }
        flush()
        return result
    }

    private static func fold(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    }

    private static func firstRun(of target: [Character], in letters: [Character]) -> Int? {
        guard !target.isEmpty, letters.count >= target.count else { return nil }
        for start in 0...(letters.count - target.count) where Array(letters[start..<start + target.count]) == target {
            return start
        }
        return nil
    }

    private static func unique(_ offsets: [Int]) -> [Int] {
        var seen = Set<Int>()
        return offsets.filter { seen.insert($0).inserted }
    }
}
