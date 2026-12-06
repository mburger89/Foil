import Testing
@testable import FoilVault

@Suite struct PageNameTests {
    @Test(arguments: ["a/b", "a\\b", "a:b", "a*b", "a?b", "a\"b", "a<b", "a>b", "a|b"])
    func forbiddenCharactersAreRefused(_ title: String) {
        guard case .forbiddenCharacter? = PageName.problem(with: title) else {
            Issue.record("\(title) was not refused for a character")
            return
        }
    }

    @Test(arguments: [" a", "a ", ".", "a.", ".a"])
    func leadingAndTrailingSpacesAndDotsAreRefused(_ title: String) {
        #expect(PageName.problem(with: title) == .leadingOrTrailingSpaceOrDot)
    }

    @Test func anEmptyTitleIsRefused() {
        #expect(PageName.problem(with: "") == .empty)
    }

    @Test(arguments: ["con", "CON", "Com1.txt", "lpt9", "NUL", "aux.md", "Prn"])
    func namesWindowsReservesAreRefused(_ title: String) {
        #expect(PageName.problem(with: title) == .reservedOnWindows)
    }

    @Test(arguments: ["Notes", "Café", "COM10", "console", "a b", "Plan 2026-12", "日本語"])
    func ordinaryNamesPass(_ title: String) {
        #expect(PageName.problem(with: title) == nil)
    }

    @Test func availableAddsTheNextNumber() {
        let taken: Set<String> = [PageName.key("notes"), PageName.key("Notes 2")]
        #expect(PageName.available("Notes", among: taken) == "Notes 3")
        #expect(PageName.available("Other", among: taken) == "Other")
        #expect(PageName.available("Notes", among: []) == "Notes")
    }

    @Test func keysIgnoreCaseAndNormalisation() {
        #expect(PageName.key("Cafe\u{301}") == PageName.key("CAFÉ"))
        // Swift's `==` already treats canonically equal strings as equal, so compare the bytes: a key is stored and
        // hashed outside Swift (the index, a file name), where only the bytes count.
        #expect(Array(PageName.key("Cafe\u{301}").utf8) == Array(PageName.key("CAFÉ").utf8))
        #expect(Array(PageName.key("Cafe\u{301}").utf8) == Array("caf\u{E9}".utf8))
        #expect(PageName.key("Notes") == PageName.key("nOTES"))
        #expect(PageName.key("Notes") != PageName.key("Notes 2"))
    }
}
