import Foundation
import Testing
@testable import FoilCore

private func bytes(_ text: String) -> [UInt8] { Array(text.utf8) }
private func text(_ bytes: [UInt8]) -> String { String(bytes: bytes, encoding: .utf8) ?? "" }

private func header(_ source: String) -> FrontMatter {
    guard let found = FrontMatter.split(bytes(source)).frontMatter else {
        Issue.record("no front matter in \(source.debugDescription)")
        return FrontMatter()
    }
    return found
}

private let awkward = "---\r\n# a comment\r\ntitle:   Spaced   out  \r\nmeta:\r\n  nested: 1\r\n  deeper:\r\n    - x\r\n"
    + "tags: [a,b]\r\n\r\n   odd:line\r\nid: 9F2C6E58-1B7A-4D0E-9A53-0C4E5B7D1A22\r\n...\r\nbody\r\n"

@Test func anUntouchedHeaderIsByteIdentical() {
    let split = FrontMatter.split(bytes(awkward))
    #expect(split.bodyStart == awkward.utf8.count - "body\r\n".utf8.count)
    #expect(text(split.frontMatter?.bytes(lineEnding: .lf) ?? []) == String(awkward.dropLast("body\r\n".count)))
    // Reading every key leaves the bytes alone too.
    let found = header(awkward)
    #expect(found.keys == ["title", "tags", "id"])
    #expect(found["title"] == .string("Spaced   out"))
    #expect(text(found.bytes(lineEnding: .lf)) == String(awkward.dropLast("body\r\n".count)))
}

@Test func anUnterminatedLastFenceIsKept() {
    let source = "---\ntitle: x\n---"
    let split = FrontMatter.split(bytes(source))
    #expect(split.bodyStart == source.utf8.count)
    #expect(text(split.frontMatter?.bytes(lineEnding: .crlf) ?? []) == source)
}

@Test func settingOneKeyChangesOnlyItsLines() {
    var found = header(awkward)
    found["title"] = .string("New")
    #expect(text(found.bytes(lineEnding: .lf)) == awkward.replacingOccurrences(
        of: "title:   Spaced   out  \r\n", with: "title: New\n").replacingOccurrences(of: "body\r\n", with: ""))
    // Setting a key to the value it already has changes nothing.
    var same = header(awkward)
    same["title"] = .string("Spaced   out")
    #expect(same == header(awkward))
    #expect(text(same.bytes(lineEnding: .lf)) == text(header(awkward).bytes(lineEnding: .lf)))
}

@Test func aKeyThatOwnsItemLinesReplacesThemAll() {
    let source = "---\nkeep: 1\ntags:\n  - a\n  - b\nafter: 2\n---\n"
    var found = header(source)
    found["tags"] = .list(["x"])
    #expect(text(found.bytes(lineEnding: .lf)) == "---\nkeep: 1\ntags:\n- x\nafter: 2\n---\n")
    found["tags"] = nil
    #expect(text(found.bytes(lineEnding: .lf)) == "---\nkeep: 1\nafter: 2\n---\n")
    var flow = header("---\ntags: [a]\n---\n")
    flow["tags"] = .list(["x", "y,z"])
    #expect(text(flow.bytes(lineEnding: .lf)) == "---\ntags: [x, \"y,z\"]\n---\n")
}

@Test func aNewKeyIsAppendedAndARemovedKeyLeavesNoGap() {
    var found = header("---\r\na: 1\r\nb: 2\r\n---\r\nbody")
    found["c"] = .string("3")
    #expect(text(found.bytes(lineEnding: .crlf)) == "---\r\na: 1\r\nb: 2\r\nc: 3\r\n---\r\n")
    #expect(text(found.bytes(lineEnding: .lf)) == "---\r\na: 1\r\nb: 2\r\nc: 3\n---\r\n")
    found["a"] = nil
    #expect(text(found.bytes(lineEnding: .crlf)) == "---\r\nb: 2\r\nc: 3\r\n---\r\n")
    #expect(found.keys == ["b", "c"])
    var fresh = FrontMatter()
    fresh["id"] = .string("1")
    #expect(text(fresh.bytes(lineEnding: .crlf)) == "---\r\nid: 1\r\n---\r\n")
}

@Test func listsAreReadInBothForms() {
    let found = header("---\na: [x, 'y z', \"w\\\"q\"]\nb:\n  - one\n  - \"two: 2\"\n- three\nc: []\nd: 'it''s'\n---\n")
    #expect(found["a"] == .list(["x", "y z", "w\"q"]))
    #expect(found["b"] == .list(["one", "two: 2", "three"]))
    #expect(found["c"] == .list([]))
    #expect(found["d"] == .string("it's"))
    #expect(found["missing"] == nil)
}

@Test func aDividerAtTheTopIsNotFrontMatter() {
    for source in ["---\n\ntext\n", "---\ntitle: x\n", "text\n---\na: b\n---\n", "--- \nx", "", "-"] {
        let split = FrontMatter.split(bytes(source))
        #expect(split.frontMatter == nil, "\(source.debugDescription)")
        #expect(split.bodyStart == 0)
    }
    #expect(FrontMatter.split(bytes("---\na: 1\n...\nrest")).bodyStart == 13)
}

@Test func idRoundTripsAsAUUID() {
    var found = header("---\nid: 9F2C6E58-1B7A-4D0E-9A53-0C4E5B7D1A22\n---\n")
    #expect(found.id == UUID(uuidString: "9F2C6E58-1B7A-4D0E-9A53-0C4E5B7D1A22"))
    let fresh = UUID()
    found.id = fresh
    #expect(found.id == fresh)
    #expect(found["id"] == .string(fresh.uuidString))
    found.id = nil
    #expect(found.isEmpty)
    #expect(header("---\nid: not-a-uuid\n---\n").id == nil)
}

@Test func stringsThatNeedQuotesAreQuoted() {
    var found = FrontMatter()
    let cases: [(String, String)] = [
        ("plain", "plain"), (" lead", "\" lead\""), ("trail ", "\"trail \""), ("a: b", "\"a: b\""), ("-x", "\"-x\""),
        ("a#b", "\"a#b\""), ("q\"q", "\"q\\\"q\""), ("it's", "\"it's\""), ("100%", "\"100%\""), ("", "\"\""), ("a-b", "a-b"),
        ("line\nbreak", "\"line\\nbreak\""), ("back\\slash", "\"back\\\\slash\"")
    ]
    for (value, written) in cases {
        found["k"] = .string(value)
        #expect(text(found.bytes(lineEnding: .lf)) == "---\nk: \(written)\n---\n", "\(value.debugDescription)")
        let back = FrontMatter.split(found.bytes(lineEnding: .lf)).frontMatter
        #expect(back?["k"] == .string(value), "\(value.debugDescription)")
    }
}

@Test func anEmptyFrontMatterWritesNothing() {
    #expect(FrontMatter().isEmpty)
    #expect(FrontMatter().bytes(lineEnding: .crlf).isEmpty)
    var found = header("---\na: 1\n---\nbody")
    #expect(!found.isEmpty)
    found["a"] = nil
    #expect(found.isEmpty)
    #expect(found.bytes(lineEnding: .lf).isEmpty)
    // A header with nothing in it, read from a file, is still written back as found.
    let empty = FrontMatter.split(bytes("---\n---\nbody"))
    #expect(empty.bodyStart == 8)
    #expect(text(empty.frontMatter?.bytes(lineEnding: .lf) ?? []) == "---\n---\n")
}

@Test func aRepeatedKeyKeepsTheFirstAndTheLaterOneAsText() {
    var found = header("---\na: 1\nb: 2\na: 3\n---\n")
    #expect(found["a"] == .string("1"))
    #expect(found.keys == ["a", "b"])
    found["a"] = .string("9")
    #expect(text(found.bytes(lineEnding: .lf)) == "---\na: 9\nb: 2\na: 3\n---\n")
    found["a"] = nil
    #expect(text(found.bytes(lineEnding: .lf)) == "---\nb: 2\na: 3\n---\n")
    #expect(found["a"] == nil)
}

@Test func aDividerAtTheTopWithALaterDividerIsBody() {
    for source in ["---\n\nIntro\n\n---\n# H\n", "---\nSome text\n---\n", "---\n\ntitle: x\n---\n",
                   "---\n- one\n- two\n---\nbody\n"] {
        let split = FrontMatter.split(bytes(source))
        #expect(split.frontMatter == nil, "\(source.debugDescription)")
        #expect(split.bodyStart == 0)
    }
}

@Test func aHeaderWithNestedMapsCommentsAndBlankLinesIsStillAHeader() {
    let source = "---\ntitle: x\n\nmeta:\n  a: 1\n# note\ndeclined:\n- {x: 1}\nitems:\n# between\n\n- {a: 1}\n- b\n---\nbody"
    let split = FrontMatter.split(bytes(source))
    #expect(split.frontMatter?.keys == ["title", "items"])  // `declined:` and its item stay text; the parser stops `items:` at the comment
    #expect(split.bodyStart == source.utf8.count - 4)
    let written = text(split.frontMatter?.bytes(lineEnding: .lf) ?? [])
    #expect(written == "---\ntitle: x\n\nmeta:\n  a: 1\n# note\ndeclined:\n- {x: 1}\nitems:\n# between\n\n- {a: 1}\n- b\n---\n")
}
