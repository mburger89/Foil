import Foundation

/// Quick open's matching: how well a typed query fits a page title.
///
/// Both sides go through `fold`: `PageName.key` (NFC, lower case), then diacritics folded, so a composed query finds a
/// decomposed title and `cafe` finds `Café`.
enum TitleMatch {
    /// From best to worst; the raw value orders the ranks.
    enum Rank: Int, Comparable {
        case whole, prefix, wordStart, substring, subsequence

        static func < (lhs: Rank, rhs: Rank) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    static func fold(_ text: String) -> String {
        PageName.key(text).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    }

    /// The rank of `title` for `query`, or `nil` when it does not match. Both are already folded.
    static func rank(query: String, title: String) -> Rank? {
        guard !query.isEmpty else { return nil }
        if title == query { return .whole }
        if title.hasPrefix(query) { return .prefix }
        if startsAWord(query, in: title) { return .wordStart }
        if title.contains(query) { return .substring }
        return isSubsequence(query, of: title) ? .subsequence : nil
    }

    private static func startsAWord(_ query: String, in title: String) -> Bool {
        var previousIsWordCharacter = false
        var index = title.startIndex
        while index < title.endIndex {
            let character = title[index]
            let isWordCharacter = character.isLetter || character.isNumber
            if isWordCharacter, !previousIsWordCharacter, title[index...].hasPrefix(query) { return true }
            previousIsWordCharacter = isWordCharacter
            index = title.index(after: index)
        }
        return false
    }

    private static func isSubsequence(_ query: String, of title: String) -> Bool {
        var remaining = query.makeIterator()
        var wanted = remaining.next()
        for character in title {
            guard let target = wanted else { break }
            if character == target { wanted = remaining.next() }
        }
        return wanted == nil
    }
}
