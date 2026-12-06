import Foundation

/// Why a title cannot be a page's file name.
public enum PageNameProblem: Error, Equatable {
    case empty
    case forbiddenCharacter(Character)
    case leadingOrTrailingSpaceOrDot
    case reservedOnWindows
}

/// The rules for a page's name. The file name is the title, so the rules are the strictest of the three
/// platforms and apply on all of them: a vault must be able to move between machines.
public enum PageName {
    private static let forbidden: Set<Character> = ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]

    private static let reserved: Set<String> = {
        var names: Set<String> = ["con", "prn", "aux", "nul"]
        for digit in 1...9 {
            names.insert("com\(digit)")
            names.insert("lpt\(digit)")
        }
        return names
    }()

    /// What is wrong with `title` as a page name, or `nil` when nothing is.
    public static func problem(with title: String) -> PageNameProblem? {
        if title.isEmpty { return .empty }
        for character in title {
            if forbidden.contains(character) { return .forbiddenCharacter(character) }
            // Control characters are not allowed in a Windows file name either.
            if character.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) {
                return .forbiddenCharacter(character)
            }
        }
        if title.hasPrefix(" ") || title.hasSuffix(" ") || title.hasPrefix(".") || title.hasSuffix(".") {
            return .leadingOrTrailingSpaceOrDot
        }
        // Windows reserves the name with or without an extension: `CON`, `con.txt`, `Com1.tar.gz`.
        let stem = title.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)[0]
        if reserved.contains(stem.trimmingCharacters(in: .whitespaces).lowercased()) { return .reservedOnWindows }
        return nil
    }

    /// The comparison key for a name, used everywhere names are compared: NFC, then lower-cased.
    ///
    /// `lowercased()` over `folding(options: [.caseInsensitive])`: it is Swift's own (no Foundation locale
    /// machinery, the same result on all three platforms) and a file system's case-insensitivity is a simple
    /// per-character map, which is what it does. The second NFC pass covers the few lower-casings that
    /// produce a decomposed sequence (`İ`).
    public static func key(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.lowercased().precomposedStringWithCanonicalMapping
    }

    /// `title`, or `title 2`, `title 3`, ... the first whose key is not in `taken` (a set of keys).
    public static func available(_ title: String, among taken: Set<String>) -> String {
        if !taken.contains(key(title)) { return title }
        var number = 2
        while taken.contains(key("\(title) \(number)")) { number += 1 }
        return "\(title) \(number)"
    }
}
