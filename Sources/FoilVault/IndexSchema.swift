import Foundation

/// The index's tables. The index is disposable: a change to this text bumps `version`, and a database of another
/// version is deleted and made again.
enum IndexSchema {
    static let version = 1

    /// `pages` holds one row per page; `links` its relative `.md` link targets in document order; `body` is the FTS5
    /// table over the title and the plain text, its rowid equal to `pages.id`. `readable` is 0 for a page that is not
    /// UTF-8: it has a title and nothing else. `front_matter` is JSON of `[String: FrontMatterValue]`.
    static let statements = [
        """
        CREATE TABLE pages(
            id INTEGER PRIMARY KEY,
            path TEXT NOT NULL UNIQUE,
            title TEXT NOT NULL,
            size INTEGER NOT NULL,
            modified REAL NOT NULL,
            readable INTEGER NOT NULL,
            front_matter TEXT NOT NULL
        )
        """,
        """
        CREATE TABLE links(
            page INTEGER NOT NULL REFERENCES pages(id) ON DELETE CASCADE,
            ord INTEGER NOT NULL,
            target TEXT NOT NULL,
            PRIMARY KEY(page, ord)
        ) WITHOUT ROWID
        """,
        "CREATE VIRTUAL TABLE body USING fts5(title, text, tokenize = \"unicode61 remove_diacritics 2\")"
    ]

    /// Opens the database at `url`, deleting it (with its `-wal` and `-shm` files) first when its version is not ours.
    static func open(at url: URL) throws -> SQLiteDatabase {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var database = try SQLiteDatabase(url: url)
        let found = try database.userVersion
        if found == version { return database }
        if found != 0 {
            database = try SQLiteDatabase.inMemory()  // closes the file's connection before the files go
            for suffix in ["", "-wal", "-shm"] {
                try? FileManager.default.removeItem(atPath: url.path + suffix)
            }
            database = try SQLiteDatabase(url: url)
        }
        try database.transaction {
            for statement in statements { try database.execute(statement) }
        }
        try database.setUserVersion(version)
        return database
    }
}
