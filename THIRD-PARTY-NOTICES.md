# Third-party notices

## CommonMark and GFM spec examples (test data)

The examples in `Tests/FoilCoreTests/Fixtures/` are test data only; they are not part of the shipped app.

| File | Source | Licence |
|---|---|---|
| `commonmark-0.31.2.json` | The CommonMark Spec, version 0.31.2, <https://spec.commonmark.org/0.31.2/spec.json>. Copyright John MacFarlane. | CC BY-SA 4.0, <https://creativecommons.org/licenses/by-sa/4.0/> |
| `gfm-0.29.json` | The GitHub Flavored Markdown Spec, version 0.29-gfm, <https://github.github.com/gfm/>, as the examples of `test/spec.txt` in <https://github.com/github/cmark-gfm> at tag `0.29.0.gfm.13`, dumped with `python3 test/spec_tests.py --spec test/spec.txt --dump-tests`. Copyright GitHub, Inc. | CC BY-SA 4.0, <https://creativecommons.org/licenses/by-sa/4.0/> |

## SQLite

`Sources/CSQLite/` is the SQLite amalgamation (`sqlite3.c`, `sqlite3.h`), version 3.54.1, from <https://sqlite.org/2026/sqlite-amalgamation-3540100.zip>. SHA3-256 of the zip: `92281c86e2957f9b9305890f9ac04204caa7b677cc868dc326d942689df28e30` (as published on <https://sqlite.org/download.html>). It is compiled into the app with FTS5 enabled.

| Component | Licence |
|---|---|
| SQLite | Public domain: the authors disclaim copyright, <https://sqlite.org/copyright.html> |
