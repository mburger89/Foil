import Testing
@testable import FoilVault

@Suite struct SQLiteTests {
    @Test func anFTS5TableFindsAWordAndItsPrefix() throws {
        let db = try SQLiteDatabase.inMemory()
        try db.execute("CREATE VIRTUAL TABLE pages USING fts5(title, body, tokenize = \"unicode61 remove_diacritics 2\")")
        try db.execute("INSERT INTO pages(title, body) VALUES ('Café au lait', 'milk'), ('Tea', 'leaves')")
        let statement = try db.prepare("SELECT title FROM pages WHERE pages MATCH ?")
        try statement.bind([.text("cafe*")])
        #expect(try statement.step())
        #expect(statement.column(0) == .text("Café au lait"))
        #expect(try !statement.step())
        try statement.bind([.text("tea")])
        #expect(try statement.step())
        #expect(statement.column(0) == .text("Tea"))
    }

    @Test func aStatementBindsAndReadsEveryType() throws {
        let db = try SQLiteDatabase.inMemory()
        try db.execute("CREATE TABLE t(a, b, c, d, e)")
        let insert = try db.prepare("INSERT INTO t VALUES (?, ?, ?, ?, ?)")
        try insert.bind([.null, .integer(Int64.max), .real(2.5), .text("héllo ☕"), .blob([0, 1, 255])])
        #expect(try !insert.step())
        let select = try db.prepare("SELECT a, b, c, d, e FROM t")
        #expect(try select.step())
        #expect(select.column(0) == .null)
        #expect(select.column(1) == .integer(Int64.max))
        #expect(select.column(2) == .real(2.5))
        #expect(select.column(3) == .text("héllo ☕"))
        #expect(select.column(4) == .blob([0, 1, 255]))
        #expect(try !select.step())
        // Rebinding replaces the earlier values and starts over.
        try insert.bind([.integer(1), .integer(2), .integer(3), .text(""), .blob([])])
        #expect(try !insert.step())
        let count = try db.prepare("SELECT count(*), max(length(e)), max(length(d)) FROM t")
        #expect(try count.step())
        #expect(count.column(0) == .integer(2))
    }

    @Test func aFailedTransactionRollsBack() throws {
        let db = try SQLiteDatabase.inMemory()
        try db.execute("CREATE TABLE t(a)")
        struct Boom: Error {}
        #expect(throws: Boom.self) {
            try db.transaction {
                try db.execute("INSERT INTO t VALUES (1)")
                throw Boom()
            }
        }
        let count = try db.prepare("SELECT count(*) FROM t")
        #expect(try count.step())
        #expect(count.column(0) == .integer(0))
        count.reset()
        let value = try db.transaction {
            try db.execute("INSERT INTO t VALUES (2)")
            return 7
        }
        #expect(value == 7)
        #expect(try count.step())
        #expect(count.column(0) == .integer(1))
    }

    @Test func userVersionRoundTrips() throws {
        let db = try SQLiteDatabase.inMemory()
        #expect(try db.userVersion == 0)
        try db.setUserVersion(42)
        #expect(try db.userVersion == 42)
    }

    @Test func anErrorCarriesSQLitesMessage() throws {
        let db = try SQLiteDatabase.inMemory()
        do {
            try db.execute("SELEC nonsense")
            Issue.record("bad SQL did not throw")
        } catch let error as SQLiteError {
            #expect(error.message.contains("syntax error"))
            #expect(error.code != 0)
        }
    }
}
