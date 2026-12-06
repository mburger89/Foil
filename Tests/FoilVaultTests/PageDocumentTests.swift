import Foundation
import Testing
@testable import FoilVault

/// A clock that moves only when told: `advance(by:)` fires the timers that fall due, in order.
@MainActor final class ManualClock: FoilClock {
    private final class Entry: FoilTimer {
        let due: Date
        let work: @MainActor () -> Void
        var cancelled = false
        init(due: Date, work: @escaping @MainActor () -> Void) { self.due = due; self.work = work }
        func cancel() { cancelled = true }
    }

    private var current: Date
    private var entries: [Entry] = []

    init(_ start: Date) { current = start }

    func now() -> Date { current }

    func after(_ delay: Duration, _ work: @escaping @MainActor () -> Void) -> FoilTimer {
        let entry = Entry(due: current.addingTimeInterval(Self.seconds(delay)), work: work)
        entries.append(entry)
        return entry
    }

    func advance(by delay: Duration) {
        let target = current.addingTimeInterval(Self.seconds(delay))
        while let next = entries.filter({ !$0.cancelled && $0.due <= target }).min(by: { $0.due < $1.due }) {
            entries.removeAll { $0 === next }
            current = max(current, next.due)
            next.work()
        }
        current = target
        entries.removeAll { $0.cancelled }
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }
}

@MainActor struct PageDocumentTests {
    private let zone = TimeZone(secondsFromGMT: 2 * 3600)!

    private var fixedDate: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 14, minute: 30))!
    }

    private func open(_ temp: TempVault, _ path: String = "Name.md", clock: ManualClock? = nil) throws
        -> (PageDocument, ManualClock, Events) {
        let clock = clock ?? ManualClock(fixedDate)
        let document = try PageDocument(vault: temp.vault(), path: path, clock: clock, timeZone: zone)
        let events = Events()
        document.onEvent = { events.list.append($0) }
        return (document, clock, events)
    }

    @MainActor final class Events { var list: [PageEvent] = [] }

    private func bytes(_ temp: TempVault, _ path: String) throws -> Data {
        try Data(contentsOf: temp.root.appendingPathComponent(path))
    }

    @Test func anEditSavesOneSecondAfterTheLastKeystroke() throws {
        let temp = try TempVault()
        try temp.file("Name.md", "old")
        let (document, clock, events) = try open(temp)
        document.edit(body: "one")
        clock.advance(by: .milliseconds(400))
        document.edit(body: "two")
        clock.advance(by: .milliseconds(400))
        document.edit(body: "three")
        // 0.9 s after the third edit, and 1.7 s after the first: nothing is written yet.
        clock.advance(by: .milliseconds(900))
        #expect(events.list.isEmpty)
        #expect(try temp.text("Name.md") == "old")
        clock.advance(by: .milliseconds(100))
        #expect(events.list == [.saved])
        #expect(try temp.text("Name.md") == "three")
        #expect(!document.hasUnsavedChanges)
        clock.advance(by: .seconds(5))
        #expect(events.list == [.saved])
    }

    @Test func anUntouchedPageIsNeverWritten() throws {
        let temp = try TempVault()
        try temp.file("Name.md", "---\ntitle: A\n---\nHello\n")
        let url = temp.root.appendingPathComponent("Name.md")
        let old = Date(timeIntervalSince1970: 1_000_000_000)
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: url.path)
        let before = try bytes(temp, "Name.md")
        let (document, clock, events) = try open(temp)
        document.edit(body: "Hello\n")
        try document.save()
        clock.advance(by: .seconds(5))
        #expect(events.list.isEmpty)
        #expect(try bytes(temp, "Name.md") == before)
        let modified = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        #expect(modified == old)
    }

    @Test func frontMatterAndAByteOrderMarkSurviveAnEdit() throws {
        let temp = try TempVault()
        let header = "\u{FEFF}---\ntitle: \"A\"   # keep\nid: 7\n---\n"
        try temp.file("Name.md", header + "Hello\n")
        let (document, _, _) = try open(temp)
        #expect(document.body == "Hello\n")
        document.edit(body: "Changed\n\nMore\n")
        try document.save()
        #expect(try bytes(temp, "Name.md") == Data((header + "Changed\n\nMore\n").utf8))
        // A mark with no front matter is kept too.
        try temp.file("Plain.md", "\u{FEFF}Text\n")
        let (plain, _, _) = try open(temp, "Plain.md")
        plain.edit(body: "Other\n")
        try plain.save()
        #expect(try bytes(temp, "Plain.md") == Data("\u{FEFF}Other\n".utf8))
    }

    @Test func anOutsideChangeReloadsACleanPage() throws {
        let temp = try TempVault()
        try temp.file("Name.md", "aaaa")
        let (document, _, events) = try open(temp)
        try temp.file("Name.md", "bbbb")
        try document.fileChanged()
        #expect(document.body == "bbbb")
        #expect(events.list == [.reloaded])
        // The same holds when the change is found by a save.
        try temp.file("Name.md", "cccc")
        try document.save()
        #expect(document.body == "cccc")
        #expect(events.list == [.reloaded, .reloaded])
    }

    @Test func bothSidesChangedKeepsBoth() throws {
        let temp = try TempVault()
        try temp.file("Name.md", "start")
        let (document, _, events) = try open(temp)
        document.edit(body: "mine")
        try temp.file("Name.md", "theirs")
        try document.save()
        let copy = "Name (conflict 2026-12-05 1430).md"
        #expect(events.list == [.conflict(copy: copy)])
        #expect(try temp.text("Name.md") == "theirs")
        #expect(try temp.text(copy) == "mine")
        #expect(document.body == "theirs")
        #expect(!document.hasUnsavedChanges)
        // A second conflict in the same minute takes the next free name, in a folder, through the watcher path.
        try temp.file("Sub/Name.md", "start")
        try temp.file("Sub/Name (conflict 2026-12-05 1430).md", "taken")
        let (nested, _, nestedEvents) = try open(temp, "Sub/Name.md")
        nested.edit(body: "mine 2")
        try temp.file("Sub/Name.md", "theirs 2")
        try nested.fileChanged()
        #expect(nestedEvents.list == [.conflict(copy: "Sub/Name (conflict 2026-12-05 1430) 2.md")])
        #expect(try temp.text("Sub/Name (conflict 2026-12-05 1430).md") == "taken")
        #expect(try temp.text("Sub/Name (conflict 2026-12-05 1430) 2.md") == "mine 2")
    }

    @Test func aDeletedFileWithEditsIsRecreated() throws {
        let temp = try TempVault()
        try temp.file("A/Name.md", "---\ntitle: T\n---\nold")
        let (document, _, events) = try open(temp, "A/Name.md")
        document.edit(body: "mine")
        try FileManager.default.removeItem(at: temp.root.appendingPathComponent("A"))
        try document.fileChanged()
        #expect(events.list == [.recreated])
        #expect(try temp.text("A/Name.md") == "---\ntitle: T\n---\nmine")
        #expect(!document.hasUnsavedChanges)
    }

    @Test func aDeletedFileWithoutEditsCloses() throws {
        let temp = try TempVault()
        try temp.file("Name.md", "old")
        let (document, _, events) = try open(temp)
        try FileManager.default.removeItem(at: temp.root.appendingPathComponent("Name.md"))
        try document.fileChanged()
        #expect(events.list == [.deleted])
        #expect(!temp.exists("Name.md"))
    }

    @Test func anOwnWriteIsNotAnOutsideChange() throws {
        let temp = try TempVault()
        try temp.file("Name.md", "old")
        let (document, clock, events) = try open(temp)
        document.edit(body: "new")
        clock.advance(by: .seconds(1))
        #expect(events.list == [.saved])
        try document.fileChanged()
        #expect(events.list == [.saved])
        #expect(document.body == "new")
        #expect(try temp.names() == ["Name.md"])
    }

    @Test func aMovedPageKeepsSavingToItsNewPath() throws {
        let temp = try TempVault()
        try temp.file("Name.md", "old")
        let (document, _, events) = try open(temp)
        try FileManager.default.moveItem(at: temp.root.appendingPathComponent("Name.md"),
                                         to: temp.root.appendingPathComponent("Other.md"))
        document.pageMoved(to: "Other.md")
        try document.fileChanged()
        document.edit(body: "new")
        try document.save()
        #expect(events.list == [.saved])
        #expect(try temp.text("Other.md") == "new")
    }

    @Test func aNonUTF8PageIsReadOnly() throws {
        let temp = try TempVault()
        let latin1 = Data([0x63, 0x61, 0x66, 0xE9, 0x0A])
        try latin1.write(to: temp.root.appendingPathComponent("Name.md"))
        let (document, clock, events) = try open(temp)
        #expect(document.isReadOnly)
        #expect(document.body.isEmpty)
        document.edit(body: "typed")
        #expect(document.body.isEmpty)
        #expect(!document.hasUnsavedChanges)
        clock.advance(by: .seconds(5))
        try document.save()
        try document.fileChanged()
        #expect(events.list.isEmpty)
        #expect(try bytes(temp, "Name.md") == latin1)
        try FileManager.default.removeItem(at: temp.root.appendingPathComponent("Name.md"))
        try document.fileChanged()
        #expect(events.list == [.deleted])
        #expect(!temp.exists("Name.md"))
    }
}
