import Testing
@testable import FoilVault

@Suite struct TitleMatchTests {
    private func rank(_ query: String, _ title: String) -> TitleMatch.Rank? {
        TitleMatch.rank(query: TitleMatch.fold(query), title: TitleMatch.fold(title))
    }

    @Test func titleMatchRanksAsSpecified() {
        #expect(rank("notes", "Notes") == .whole)
        #expect(rank("not", "Notes") == .prefix)
        #expect(rank("pla", "Project Plan") == .wordStart)
        #expect(rank("oje", "Project Plan") == .substring)
        #expect(rank("ppn", "Project Plan") == .subsequence)
        #expect(rank("zzz", "Project Plan") == nil)
        #expect(rank("", "Project Plan") == nil)
        #expect(TitleMatch.Rank.whole < .prefix && TitleMatch.Rank.substring < .subsequence)
    }

    @Test func foldingIgnoresCaseAndAccents() {
        #expect(rank("CAFE", "Café") == .whole)
        #expect(rank("cafe", "Cafe\u{301}") == .whole)
    }
}
