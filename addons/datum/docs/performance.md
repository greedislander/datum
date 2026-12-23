# Large tables

Plain advice for tables that grow big.
Measured numbers are at the end. Your machine and your
data decide, so measure in your own game if load time
matters to you.

## Reading rows

- Some reads hand back copies, so editing a result never
  edits the table. `get_row`, `all_rows`, `find_rows`,
  `query_rows` and `sorted_rows` copy.
- When you only need one cell, a count or a yes/no,
  use `get_cell`, `count_rows` or `has_row`.
  They do not copy rows.
- In a loop, load the table once with `Datum.table(path)`
  and keep the result. Do not look it up by path each time.
- Ask for the rows you need. A `where` condition, a limit,
  or a page of results beats copying a whole table
  and filtering it yourself.

## Writing and checking

- `validate()` checks the whole table.
  Run it while authoring, or in CI.
  Do not run it every frame.
  See [Validation + CI](validation-ci.md).
- To build a big table in code, import it.
  `from_csv` and `from_json` add rows in bulk.
  An `add_row` loop checks and converts every cell,
  one row at a time.
- Ref columns cache their target table at runtime,
  so resolving a ref does not re-read that file each call.
  `Datum.clear_cache()` (or `DatumTable.clear_ref_table_cache()`)
  forces a fresh load.
  In the editor, ref checks see your unsaved edits.

## Files

- Keep `.tres` while you author. It is text,
  so it diffs well in version control.
- For shipping, `.res` and the binary `.datum` format
  are the compact options. Try them on your own data
  and keep the one that suits your game.
  See [Import / Export](import-export.md).

## In the editor

- The grid shows one page of rows at a time.
  Opening a big table does not build a control per row.
  If a wide table feels heavy, pick a smaller page size
  in the pager.
- Search, filter and sort still read the whole table.
  That is normal for a spreadsheet.
- If one table keeps growing, consider splitting it
  by category or level. Smaller tables are easier
  to read, check and merge, whatever the size.

## Measured

One table shape: `id, name, damage, rarity, price`.
Search is `filter_rows` on a name substring. Filter is
`query_rows` with two conditions. Best of 3 runs
(heavy 50k steps ran once), Godot 4.8 headless on a
shared Linux VM that was busy with other work, so treat
these as an upper bound, not a promise. A quiet desktop
is faster. To get your own numbers, run
`tests/test_performance.gd` from the repository.

| Rows | Search | Filter | Load .tres | Load .datum | Export CSV | Export JSON |
|---|---|---|---|---|---|---|
| 1,000 | 15 ms | 16 ms | 97 ms | ~0.2 s | 20 ms | 100 ms |
| 10,000 | 370 ms | 233 ms | 1.2 s | ~2.5 s | 505 ms | 520 ms |
| 50,000 | 1.7 s | 1.6 s | 5.1 s | ~5.5 s | 2.4 s | 5.2 s |

The `.datum` load column above was measured
separately on the same table shape. The format is
columnar and ZSTD-compressed: 4.5 KB / 22 KB /
95 KB at 1k / 10k / 50k rows against 106 KB / 1.1 MB /
5.6 MB for `.tres`, loading in about 0.2 s / 2.5 s /
5.5 s against 0.3 s / 1.5 s / 6.2 s for `.tres` on the
same busy VM (single runs, `.datum` load includes
validation, `.tres` load does not). Saving `.datum`
is slower than saving `.tres` at these sizes.
Try both on yours.
