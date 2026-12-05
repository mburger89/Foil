@testable import FoilCore
import MetalUIMarkdown
import Testing

private let bold = InlineStyle.bold
private let italic = InlineStyle.italic
private let strike = InlineStyle.strikethrough
private let code = InlineStyle.code

private func run(_ lower: Int, _ upper: Int, _ style: InlineStyle, link: String? = nil) -> InlineRun {
    InlineRun(range: lower..<upper, style: style, link: link)
}

/// Test-only: the reader's runs as an `InlineText` (Task 6 owns the source-side converter). Offsets count Characters.
private func inlineText(_ runs: [MarkdownInlineRun]) -> InlineText {
    var string = ""
    var out: [InlineRun] = []
    var offset = 0
    for piece in runs {
        var style: InlineStyle = []
        if piece.bold { style.insert(.bold) }
        if piece.italic { style.insert(.italic) }
        if piece.strikethrough { style.insert(.strikethrough) }
        if piece.code { style.insert(.code) }
        let count = piece.text.count
        out.append(InlineRun(range: offset..<(offset + count), style: style, link: piece.link))
        string += piece.text
        offset += count
    }
    return InlineText(string, runs: out)
}

private func readBack(_ text: InlineText) -> InlineText { inlineText(markdownInlineRuns(text.markdown())) }

/// A small seeded generator: `SystemRandomNumberGenerator` cannot be seeded (SplitMix64).
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Link destinations that `URL.absoluteString` prints unchanged, so a read-back link equals the written one.
private let destinations = ["g.md", "a/b.md"]

private func randomText(_ generator: inout SeededGenerator, alphabet: [Character]) -> InlineText {
    let length = Int.random(in: 0...14, using: &generator)
    let string = String((0..<length).map { _ in alphabet.randomElement(using: &generator)! })
    guard length > 0 else { return InlineText() }
    var runs: [InlineRun] = []
    for _ in 0..<Int.random(in: 0...5, using: &generator) {
        let lower = Int.random(in: 0..<length, using: &generator)
        let upper = Int.random(in: (lower + 1)...length, using: &generator)
        let style = InlineStyle(rawValue: UInt8.random(in: 0...15, using: &generator))
        let link = Bool.random(using: &generator) ? nil : destinations.randomElement(using: &generator)
        runs.append(InlineRun(range: lower..<upper, style: style, link: link))
    }
    return InlineText(string, runs: runs)
}

@Test func eachStyleIsWritten() {
    #expect(InlineText("ab").markdown() == "ab")
    #expect(InlineText("ab", runs: [run(0, 2, bold)]).markdown() == "**ab**")
    #expect(InlineText("ab", runs: [run(0, 2, italic)]).markdown() == "*ab*")
    #expect(InlineText("ab", runs: [run(0, 2, strike)]).markdown() == "~~ab~~")
    #expect(InlineText("ab", runs: [run(0, 2, code)]).markdown() == "`ab`")
    #expect(InlineText("ab", runs: [run(0, 2, [], link: "g.md")]).markdown() == "[ab](g.md)")
    #expect(InlineText("a b c", runs: [run(2, 3, bold)]).markdown() == "a **b** c")
    // A style wraps a link (the reader keeps no style inside one) and a code span sits inside it.
    #expect(InlineText("ab", runs: [run(0, 2, bold, link: "g.md")]).markdown() == "**[ab](g.md)**")
    #expect(InlineText("ab", runs: [run(0, 2, [bold, code])]).markdown() == "**`ab`**")
    // A destination with a space or a parenthesis goes in angle brackets.
    #expect(InlineText("x", runs: [run(0, 1, [], link: "a b.md")]).markdown() == "[x](<a b.md>)")
    #expect(InlineText("x", runs: [run(0, 1, [], link: "a(b).md")]).markdown() == "[x](<a(b).md>)")
}

@Test func nestedAndAdjacentStylesShareDelimiters() {
    #expect(InlineText("abcde", runs: [run(0, 5, bold), run(2, 5, italic)]).markdown() == "**ab*cde***")
    // Adjacent runs that share a style share one pair.
    #expect(InlineText("abcd", runs: [run(0, 2, [bold, italic]), run(2, 4, bold)]).markdown() == "***ab*cd**")
    #expect(InlineText("abcd", runs: [run(0, 2, [], link: "g.md"), run(2, 4, bold, link: "g.md")]).markdown() == "[ab](g.md)**[cd](g.md)**")
    // Whitespace at a delimiter's edge moves outside it.
    #expect(InlineText(" a ", runs: [run(0, 3, bold)]).markdown() == "&#32;**a** ")  // leading whitespace is a character reference
}

@Test func specialCharactersAreEscaped() {
    #expect(InlineText("1. not a list").markdown() == "1\\. not a list")
    #expect(InlineText("# not a heading").markdown() == "\\# not a heading")
    #expect(InlineText("a*b_c").markdown() == "a\\*b\\_c")
    #expect(InlineText("tick ` tick").markdown() == "tick \\` tick")
    #expect(InlineText("[x] <y> ~z~ \\").markdown() == "\\[x\\] \\<y> \\~z\\~ \\\\")
    #expect(InlineText("> q\n- b\n+ c\n= d\n2) e").markdown() == "\\> q\n\\- b\n\\+ c\n\\= d\n2\\) e")
    #expect(InlineText("a # b - c").markdown() == "a # b - c")
    for text in ["1. not a list", "# not a heading", "a*b_c", "tick ` tick", "[x](y) <b> ~z~ \\", "&amp; &#32;", "!"] {
        #expect(readBack(InlineText(text)) == InlineText(text), "\(text)")
    }
}

@Test func codeWithBackticksGetsALongerFence() {
    #expect(InlineText("a`b", runs: [run(0, 3, code)]).markdown() == "``a`b``")
    #expect(InlineText("a``b`c", runs: [run(0, 6, code)]).markdown() == "```a``b`c```")
    // A leading or trailing backtick, or a space at both ends, is padded with a space.
    #expect(InlineText("`a", runs: [run(0, 2, code)]).markdown() == "`` `a ``")
    #expect(InlineText("a`", runs: [run(0, 2, code)]).markdown() == "`` a` ``")
    #expect(InlineText(" a ", runs: [run(0, 3, code)]).markdown() == "`  a  `")
    // Text inside a code span is never escaped.
    #expect(InlineText("*_#[<", runs: [run(0, 5, code)]).markdown() == "`*_#[<`")
    for text in ["a`b", "a``b`c", "`a", "a`", " a ", "`", "``", " ", "  ", " `", "*_#[<\\"] {
        let value = InlineText(text, runs: [run(0, text.count, code)])
        #expect(readBack(value) == value, "\(text)")
    }
}

@Test func aLinkDestinationThatNeedsNormalisingReadsBackNormalised() {
    // Chosen: the round trip below uses destinations `URL.absoluteString` leaves alone; these two are
    // asserted against the reader's own normalisation.
    let spaced = InlineText("x", runs: [run(0, 1, [], link: "a b.md")])
    #expect(readBack(spaced).runs.first?.link == "a%20b.md")
    let parens = InlineText("x", runs: [run(0, 1, [], link: "a(b).md")])
    #expect(readBack(parens).runs.first?.link == "a(b).md")
}

/// What CommonMark's inline grammar can say, as a sufficient condition (see `knownUnreadableShapes`):
/// - no run is both code and a link (the reader keeps neither inside the other);
/// - every unbroken stretch of bold, italic or strikethrough begins and ends with an unlinked, uncoded ASCII letter or
///   digit (a delimiter does not open before whitespace or close after it, and next to punctuation it opens or closes
///   only beside whitespace or punctuation);
/// - two styles' stretches are nested or apart, never crossing;
/// - the text holds no `www.`, `://` or `@`: the reader turns an address in plain text into a link run, which is
///   the rule `aPlainURLIsWrittenBareAndReadsBackAsALink` pins, not a round trip of the same value.
private func isReadable(_ text: InlineText) -> Bool {
    let lowered = text.string.lowercased()
    if lowered.contains("www.") || lowered.contains("://") || lowered.contains("@") { return false }
    let characters = Array(text.string)
    let attributes = (0..<characters.count).map { text.attributes(at: $0) }
    if attributes.contains(where: { $0.style.contains(.code) && $0.link != nil }) { return false }
    var stretches: [InlineStyle: [Range<Int>]] = [:]
    for style in [InlineStyle.bold, .italic, .strikethrough] {
        var start: Int?
        for index in 0...characters.count {
            let has = index < characters.count && attributes[index].style.contains(style)
            if has, start == nil { start = index }
            if !has, let from = start {
                stretches[style, default: []].append(from..<index)
                start = nil
            }
        }
        for stretch in stretches[style, default: []] {
            for edge in [stretch.lowerBound, stretch.upperBound - 1] {
                let character = characters[edge]
                guard character.isASCII, character.isLetter || character.isNumber,
                      attributes[edge].link == nil, !attributes[edge].style.contains(.code) else { return false }
            }
        }
    }
    let kinds = Array(stretches.keys)
    for (first, second) in kinds.flatMap({ a in kinds.map { (a, $0) } }) where first.rawValue < second.rawValue {
        for one in stretches[first, default: []] {
            for other in stretches[second, default: []] where one.overlaps(other) {
                let nested = (one.lowerBound <= other.lowerBound && other.upperBound <= one.upperBound)
                    || (other.lowerBound <= one.lowerBound && one.upperBound <= other.upperBound)
                if !nested { return false }
            }
        }
    }
    return true
}

@Test func writingThenParsingGivesTheSameText() {
    var generator = SeededGenerator(state: 0xF011)
    let alphabet: [Character] = ["a", "b", " ", "*", "_", "~", "[", "]", "(", ")", "\\", "#", "1", ".", "-", "`"]
    var checked = 0
    var drawn = 0
    while checked < 2000 && drawn < 400_000 {
        drawn += 1
        let text = randomText(&generator, alphabet: alphabet)
        guard isReadable(text) else { continue }
        checked += 1
        #expect(readBack(text) == text, "\(text.string.debugDescription) \(text.runs) -> \(text.markdown().debugDescription)")
    }
    #expect(checked == 2000, "only \(checked) of \(drawn) generated values were readable")
}

@Test func moreCharactersRoundTrip() {
    var generator = SeededGenerator(state: 0xB0B)
    // Newline stays out: a code span cannot hold one (`knownUnreadableShapes`).
    let alphabet: [Character] = ["a", "w", ".", ":", "/", "!", "<", ">", "&", "#", ";", "=", "+", "-", "|", "$", "x", "1", ")", " ",
                                 "*", "_", "~", "`", "[", "]", "\\", "é", "😀"]
    var checked = 0
    var drawn = 0
    while checked < 3000 && drawn < 600_000 {
        drawn += 1
        let text = randomText(&generator, alphabet: alphabet)
        guard isReadable(text) else { continue }
        checked += 1
        #expect(readBack(text) == text, "\(text.string.debugDescription) \(text.runs) -> \(text.markdown().debugDescription)")
    }
    #expect(checked == 3000, "only \(checked) of \(drawn) generated values were readable")
}

@Test func aPlainURLIsWrittenBareAndReadsBackAsALink() {
    // Deliberate normalisation: a URL, `www.` address or e-mail address in plain text is written as typed, and the
    // reader makes it a link run whose text is the address.
    let url = "https://example.com/a"
    let sentence = InlineText("see \(url) now")
    #expect(sentence.markdown() == "see https://example.com/a now")
    #expect(readBack(sentence) == InlineText("see \(url) now", runs: [run(4, 4 + url.count, [], link: url)]))
    let www = InlineText("www.example.com")
    #expect(www.markdown() == "www.example.com")
    #expect(readBack(www) == InlineText("www.example.com", runs: [run(0, 15, [], link: "http://www.example.com")]))
    let mail = InlineText("a@b.co")
    #expect(mail.markdown() == "a@b.co")
    #expect(readBack(mail) == InlineText("a@b.co", runs: [run(0, 6, [], link: "mailto:a@b.co")]))
    // Under a style the address is still bare.
    let styled = InlineText(url, runs: [run(0, url.count, bold)])
    #expect(styled.markdown() == "**https://example.com/a**")
    #expect(readBack(styled) == InlineText(url, runs: [run(0, url.count, bold, link: url)]))
    // A `!` before a link would start an image.
    let bang = InlineText("!x", runs: [run(1, 2, [], link: "g.md")])
    #expect(bang.markdown() == "\\![x](g.md)")
    #expect(readBack(bang) == bang)
    // An entity written out is text.
    #expect(readBack(InlineText("&amp; &#35; &copy;")) == InlineText("&amp; &#35; &copy;"))
}

@Test func aLinkWhoseTextIsItsURLIsWrittenBare() {
    let url = "https://example.com/a"
    let bare = InlineText(url, runs: [run(0, url.count, [], link: url)])
    #expect(bare.markdown() == url)
    #expect(readBack(bare) == bare)
    let inSentence = InlineText("see \(url) now", runs: [run(4, 4 + url.count, [], link: url)])
    #expect(inSentence.markdown() == "see https://example.com/a now")
    #expect(readBack(inSentence) == inSentence)
    let www = InlineText("www.x.com", runs: [run(0, 9, [], link: "http://www.x.com")])
    #expect(www.markdown() == "www.x.com")
    #expect(readBack(www) == www)
    // Each of these must fall back to `[text](destination)`: the bare text would link something else.
    let fallbacks: [(InlineText, String)] = [
        // A letter right after the link would extend the URL.
        (InlineText(url + "b", runs: [run(0, url.count, [], link: url)]), "[\(url)](\(url))b"),
        // A trailing dot is trimmed from an autolink.
        (InlineText(url + ".", runs: [run(0, url.count + 1, [], link: url + ".")]), "[\(url).](\(url).)"),
        // A letter right before `www.` is not a boundary.
        (InlineText("xwww.x.com", runs: [run(1, 10, [], link: "http://www.x.com")]), "x[www.x.com](http://www.x.com)"),
        // The destination is not the one the reader gives the text.
        (InlineText(url, runs: [run(0, url.count, [], link: "g.md")]), "[\(url)](g.md)")
    ]
    for (value, expected) in fallbacks {
        #expect(value.markdown() == expected)
        #expect(readBack(value) == value, "\(expected)")
    }
}

@Test func whitespaceAtAStyledEdgeIsWrittenOutsideTheDelimiters() {
    // `** b**` is not bold, so the space cannot keep the style: the word does, the space is plain.
    let spaced = InlineText(" b ", runs: [run(0, 3, bold)])
    #expect(spaced.markdown() == "&#32;**b** ")
    #expect(readBack(spaced) == InlineText(" b ", runs: [run(1, 2, bold)]))
    // Whitespace inside a stretch keeps its style, at any depth.
    let inner = InlineText("a b", runs: [run(0, 3, [bold, italic])])
    #expect(readBack(inner) == inner)
    // A longer stretch outermost keeps a space between inner runs inside the outer one.
    let around = InlineText("ab cd ef", runs: [run(0, 8, italic), run(3, 5, bold)])
    #expect(around.markdown() == "*ab **cd** ef*")
    #expect(readBack(around) == around)
}

/// Shapes the reader cannot be made to read back as written, each with its exact input. They are known issues:
/// the test fails when one starts to work, so the list stays true.
@Test func knownUnreadableShapes() {
    let cases: [(String, InlineText)] = [
        // A delimiter does not open before whitespace: the whitespace's style is lost.
        ("whitespace at a styled edge", InlineText(" b", runs: [run(0, 2, bold)])),
        // `x**(a)**`: a delimiter between a letter and punctuation does not open.
        ("a styled stretch of punctuation after a letter", InlineText("x(a)", runs: [run(1, 4, bold)])),
        ("a styled link after a letter", InlineText("xb", runs: [run(1, 2, bold, link: "g.md")])),
        // Styles that cross have no delimiters that nest: the later stretch is cut, and its two halves' delimiters meet
        // (`**ab*c****d*`) or, cut at whitespace, the whitespace loses the style.
        ("crossing styles", InlineText("abcd", runs: [run(0, 3, bold), run(2, 4, italic)])),
        ("crossing styles at a space", InlineText("b c d", runs: [run(0, 3, bold), run(2, 5, italic)])),
        // The reader keeps no code inside a link and no link inside code.
        ("code that is a link", InlineText("ab", runs: [run(0, 2, code, link: "g.md")])),
        // The reader turns a newline in a code span into a space.
        ("a newline in code", InlineText("a\nb", runs: [run(0, 3, code)]))
    ]
    for (name, value) in cases {
        withKnownIssue("\(name): \(value.string.debugDescription) -> \(value.markdown().debugDescription)") {
            #expect(readBack(value) == value)
        }
    }
}

@Test func blankLinesAndLeadingWhitespaceInTextRoundTrip() {
    let cases: [(String, String)] = [
        ("a\n\nb", "a&#10;\nb"),
        ("a\n\n\nb", "a&#10;&#10;\nb"),
        ("\ta", "&#9;a"),
        ("  a", "&#32;&#32;a"),
        ("a\n\tb\n c", "a\n&#9;b\n&#32;c"),
        ("\nab", "&#10;ab"),
        ("a b\nc d", "a b\nc d")
    ]
    for (text, written) in cases {
        let value = InlineText(text)
        #expect(value.markdown() == written, "\(text.debugDescription)")
        #expect(readBack(value) == value, "\(written.debugDescription)")
    }
    // Styled and linked text too.
    let styled = InlineText("a\n\n b", runs: [run(0, 1, bold), run(4, 5, italic, link: "g.md")])
    #expect(readBack(styled) == styled, "\(styled.markdown().debugDescription)")
    // Through a page: the block stays one block, in every text kind.
    for source in ["x", "- x", "> x", "1. x"] {
        var page = Page(markdown: source + "\n")
        page.blocks[0].text = InlineText("one\n\n\ttwo\n  three")
        page.blocks[0].source = nil
        #expect(Page(markdown: page.markdown()).blocks == page.blocks, "\(page.markdown().debugDescription)")
    }
}
