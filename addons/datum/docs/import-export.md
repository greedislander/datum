# Import / Export

Tables live as `.tres` / `.res` resources (or the binary
`.datum` format, below). CSV, JSON and XLSX are the
interchange formats: export, tweak in a spreadsheet or another
tool, then import (replace) or merge back by row id.

In the editor, use the **Import ▾** and **Export ▾** menus.
**Import ▾ → Import file…** replaces the table from a file.
In **Project Tables**, the same action is the **Import…** button.
Both open the operating system's file picker, so the file
can live anywhere on disk, outside the project too.
Merge, export and opening a table file use the same picker.
Only Save As and generated-code picks stay inside the project.
In code:
`DatumTable.from_csv` / `from_json`, `table.to_csv` / `to_json`,
`DatumXlsx.export_table` / `import_file`,
`table.merge_csv` / `merge_json` / `merge_table`, and the
`Datum.<name>(path, …)` wrappers on the cached table.
None of these save the table file for you.

## CSV format

The header row carries the types (type optional, defaults to
`string`; `int[]` also works):

```csv
id,name:string,damage:int,rarity:enum(common|rare|epic),tags:array(string),material:ref(res://data/items.tres)
item_a,Item A,12,common,"[""melee"",""steel""]",iron
item_b,Item B,9,rare,"[""ranged"",""wood""]",oak
```

Comma, semicolon, tab and pipe delimited text all import.
When the header line has no comma, the delimiter is detected
from it. Excel's `sep=;` first line is honoured too.
Comment lines, report title lines and a repeated header above
or inside the data are skipped and named in the import issues.
A Total / Average summary footer is excluded and named.
It is not imported as a data row.

### Files from other tools

Datum also reads row data in other shapes. In each case the
conversion is named in the import issues, types are inferred
where the file does not state them, and anything skipped or
refused is named instead of guessed:

- A Markdown, Org-mode or reStructuredText table, as copied
  from a README or wiki page.
- An HTML table, as saved by Excel or Sheets as a web page.
- YAML, XML, TOML, INI, a Godot `.cfg`, `.properties`,
  a Lua table file, a GDScript dictionary literal, and an
  Apple property list (`.plist`).
- Legacy spreadsheet files: SYLK (`.slk`), DIF (`.dif`) and
  SpreadsheetML 2003 XML. Formula cells read as their last
  calculated value.
- A SQL dump of `INSERT` rows. Dump scaffolding such as
  `CREATE TABLE` is skipped and named. An `UPDATE`, an
  `INSERT ... SELECT` or a blob value is refused by name.

Ambiguous files are refused rather than guessed.
For example, YAML anchors and merge keys, XML entity
declarations, and a Lua or GDScript file holding a function
value or more than one declared table.

### Headers, ids and inferred types

The first header may be Unreal's Row Name header (`Name`,
`---`, or blank) instead of `id`, in CSV and XLSX alike.
Merge accepts the same spellings.
MongoDB exports key rows by `_id`. With no `id` beside it,
`_id` becomes the row id, named in the issues.

A header without `:type`, as in a plain spreadsheet export,
gets its type inferred from the cells. `bool`, `int` and
`float` are chosen only when every non-empty cell has that
shape in plain spelling. Codes like `007` stay `string`.
The inference is reported in the result's `inferred`
dictionary and in the editor's status line.
A label that is not an identifier, such as `Display Name`,
imports cleaned to `Display_Name`.
The label is kept as the column's display name.
Empty and duplicate labels are named and renamed.
Typed Datum headers keep the strict refusal.

JSON accepts the same idea in its own shapes:

- Unreal's array of row objects, a plain array of objects
  with an `id` key, and an object keyed by row id.
  Columns are the union of keys. Nested objects become
  `struct` columns and arrays become typed `array` columns.
  Deeper nesting rides as JSON text.
- JSON Lines (`.jsonl`), one row object per line.
- Wrapper objects such as `{"rows": [...]}` or
  `{"data": [...]}`, Airtable records, a Sheets
  `{"values": [[header], ...]}` block, a header-first array
  of arrays, and a single row object.
  Sibling metadata such as `total` is named and ignored.
  Two candidate row arrays are refused rather than guessed.
- Python and JavaScript spellings: `NaN` and `Infinity`
  import as empty cells, named. JSONC comments are skipped
  and named. Single-quoted strings, `True` / `False` /
  `None`, unquoted keys and JSON5 numbers convert.
  A bare variable value still refuses.

Rows with no `id` or `Name` key import with made-up
`row_1`, `row_2`, ... ids, named in the issues.
Merge refuses those files. Merge needs the file's own ids.
A key missing from one row stores the default on import.
On merge, the existing cell is kept and named.

Array cells are JSON (`["fire","ice"]`, `[1,2,3]`), or the
shorthand `fire;ice` on import.
Bad cells are reported by row. A cell that cannot be read
keeps the column default and is named.
A cell that breaks a rule imports as a draft for
`validate()` to flag. The `issues` list is capped, with a
summary naming the total.

### Encodings and number spellings

File bytes are decoded by what they are: UTF-8, UTF-16/32,
Windows-1256 for Arabic text, else Windows-1252.
The import result names the encoding.
Double-byte CJK text (Shift-JIS / GBK / EUC-KR) is refused
by name instead of importing as mojibake.
Re-export it as UTF-8.

Numeric cells may use Arabic-Indic digits, and fullwidth
digits in typed columns. String cells keep their digits.
In a typed numeric column, GDScript spellings read as their
value: `0xFF`, `0b1010`, `1_000`. Past 64-bit refuses by name.
An untyped column keeps `0xFF`-style codes as text.
A typed bool column also reads `T` / `F`, `yes` / `no`,
`on` / `off` and `enabled` / `disabled`.

Spreadsheet-formatted numbers import as numbers too:
percent (`50%` reads as `0.5`, named), thousands groups
(`1,234`), currency (`$1,234.50`, symbol dropped and named),
accounting negatives (`(1,234)`) and fractions (`1/2`).
Database null markers (`NULL`, `\N`, `N/A`) in a numeric or
bool column import as empty cells, named and counted.
A string or enum column keeps the marker as text.
A leading apostrophe before a number (`'0123`) is Excel's
text marker. The cell imports as text, never as a number.

### Schema line vs plain CSV

**Export ▾ → CSV…** writes a `#datum-schema:v1:`
first line carrying the full schema (required, min/max,
pattern, defaults, unique, categories, display aliases,
`editor_meta`, …), so
constraints survive a spreadsheet round-trip. If the header row
was edited to disagree with the schema line, the header wins
and the mismatch is reported.

**CSV (plain, for spreadsheets)…** skips the schema
line. Plain CSV carries only types / enum options / ref targets
from the header — constraints, defaults, categories, display
aliases, `table_name` and `editor_meta` do not survive it (the
export report names each loss).

**Selected/shown rows as CSV/JSON…** writes only the
checked rows (or, with nothing checked, the search/filter
view), with the schema line — a scoped spreadsheet pass you
merge back by row id. An empty scope is refused; invalid rows
are skipped and counted.

Exporting a table that would lose something warns in the
status bar naming the first loss. In code, use the report
forms (below) to get every loss named.

## JSON format

JSON import/export keeps the full schema — constraints,
defaults, ref targets, categories, display aliases,
`editor_meta`. Values this addon
exports round-trip exactly, int64 and float included (big ints
ride as quoted text).

One caveat with foreign JSON: an unquoted integer past 2^53
was already rounded by the JSON parser before Datum saw it.
Import reports those numbers. Quote them to keep them exact.
The same goes for numbers outside the finite double range
and duplicate object keys. `merge_json` refuses such text
whole, table untouched, rather than overwriting stored
values with rounded ones.

## Import (replace) vs merge

- **Import** replaces the current table (the editor asks first
  if there are unsaved edits) and lands as an unsaved table —
  Save As `.tres` to keep it. In code,
  `DatumTable.from_csv(text)` / `DatumTable.from_json(text)` return
  `{ok, error, table, issues}` on every branch and touch nothing
  existing.
- **Merge** is the balance loop: export, tweak in a
  spreadsheet, merge back by row id. Existing ids update only
  the cells the file supplies (a partial CSV with just
  `id,damage` touches damage alone), new ids are added with
  column defaults, unmentioned rows are kept — merge never
  deletes — and unknown source columns are reported and
  ignored. In the editor: **Import ▾ → Merge file into
  table…** — CSV, JSON, Excel (.xlsx) or a table file
  (.tres/.res/.datum) — one undo step; a no-op merge
  leaves no undo entry. The editor previews
every merge first — added rows, changed cells old → new,
issues — and Cancel leaves the table untouched; a merge
that would change nothing reports "already up to date"
instead of opening the preview. **Import ▾ → Re-merge
  last file** repeats the last merge, preview first.
  After an import or merge, the editor watches the source
  file. If it changes, it offers to merge it again,
  preview first. It never overwrites silently.

```gdscript
var res = table.merge_csv(csv_text)
# {ok, error, added, updated, unchanged, added_ids, updated_ids, issues}
# ok means no issues. Nothing is saved.

var res2 = Datum.merge_json("res://data/weapons.tres", json_text)
# merges into the cached runtime table; reload_table(path) discards
```

`merge_table(source)` does the same from another `DatumTable`;
`Datum.merge_table(path, source)` accepts a table path or
a `DatumTable`. Cells are coerced to this table's column types:
an un-coercible cell is reported and the existing value (or
the default, for a new row) is kept; a coerced cell that
breaks a rule lands as a draft and is reported — including
a `unique_rows` duplicate the merge creates (a pair that
already existed and is left alone is not re-reported).
`merge_table` does not merge `editor_meta`.

## Export from code, with losses named

```gdscript
var text = table.to_csv()          # with schema line
var plain = table.to_csv(false)    # plain, for spreadsheets
var json = table.to_json()
var subset = table.to_csv(true, ["name", "damage"])  # choose columns; ids always included
var subset_json = table.to_json(["name", "damage"])

var report = table.to_csv_report()
# {ok, error, format, include_schema, text, issues, issue_count,
#  exported_rows, skipped_rows, exported_columns, skipped_columns}
if not report.ok:
    for issue in report.issues:
        print(issue)
```

`ok` means re-importing the text reproduces the table.
Issues name anything skipped, substituted or dropped,
and any cell that would not read back.
Plain CSV also names the schema facts it does not carry.
A cell that breaks a rule is not an export issue.
It survives the round-trip as a draft for `validate()`.
Call the report forms on export, not per frame.

The same exists by path: `Datum.to_csv(path)`,
`to_json(path)`, `to_csv_report(path)`, `to_json_report(path)`.

## Compare before you merge

**Analyze ▾ → Compare with table file…** diffs the open table
against another table file (`.tres`/`.res`/`.datum`)
read-only: added/removed/changed rows with per-cell
old → new, added/removed/retyped/modified columns, order
changes, summary counts. Comparing the table's own file shows
saved vs unsaved state.

```gdscript
var diff = table.diff_table(other_table)
# {ok, error, identical, added_rows, removed_rows,
#  changed_rows: [{id, cells: [{column, old, new}]}],
#  unchanged_rows, added_columns, removed_columns,
#  retyped_columns, modified_columns, column_order_changed,
#  row_order_changed, summary, issues}
var diff2 = Datum.diff_table("res://data/weapons.tres", other)
```

Equality is type-coerced, like find and merge. A draft `"12"`
against `12` is not a change. Row ids and column names pair
case-insensitively, like merge.

## XLSX

XLSX (Excel) import and export is pure GDScript, no dependency:
**Import ▾ → Import file…** (pick an .xlsx), or
**Export ▾ → XLSX (Excel)…**.
Export writes typed cells, a `name:type` header row, and a
hidden `_datum_schema` sheet carrying the full schema.
Re-importing an unedited export reproduces the table.
Editing the header to disagree makes the header win,
and the loss is named, like CSV.

Basic Excel-made files import too: shared and inline strings,
formula cached values, merged cells, and date formats as ISO
text. A header without `id` gets made-up `row_1`, `row_2`, ...
ids, flagged in the result, and editor Merge refuses them.
Untyped headers get inferred types, reported.

Honest limits:

- No charts, images, pivot tables or macros are read or written.
  Chart and macro sheets are skipped.
- Conditional formatting, drawings, external links, defined
  names, data validations, hyperlink targets and cell comments
  are named in the import issues, not silently dropped.
- Hidden rows and columns import too, and are named.
  An Excel Table's totals row is excluded and named.
- An int past 2^53 exports as exact text, named, instead of
  rounding. Cell text past Excel's length limit is truncated
  and named, on import as well as export.
- A package that declares a huge uncompressed size, or whose
  zip directory cannot be read, is refused.

In code: `DatumXlsx.export_table(table, path)` and
`DatumXlsx.import_file(path)` return `{ok, error, issues, ...}`.
The export path must end in `.xlsx`.
`export_bytes` / `import_bytes` / `list_sheets_bytes` take
bytes in hand, and `list_sheets(path)` lists sheet names.
The same import calls read an OpenDocument spreadsheet
(`.ods`, LibreOffice's default) by content, with the same
rules and named losses. Export stays `.xlsx`, which
LibreOffice opens. Old binary `.xls` and `.xlsb` files are
refused by name, with the save-as step that fixes them.

## Binary format (`.datum`)

Beside `.tres` / `.res`, tables save as `.datum`: a compact,
checksummed binary form that keeps exact Variant types.
It is not encryption or signing. The checksum catches
corruption, not tampering, and anyone can write a `.datum`. In the editor it opens from
**Project Tables** and **File ▾ → Open…**, **Export ▾ → Binary
(.datum)…** writes one, Save As accepts the extension, and
Ctrl+S on an open `.datum` writes binary back. The calls
(`save_binary` / `load_binary`) are in the
[API Reference](api-reference.md#binary-format-datum-datumtable).

## Google Sheets (public only)

In the editor: **Import ▾ → Merge Google Sheet…**, paste an
anyone-with-link or published-to-web share URL, and Datum
downloads the sheet's CSV and shows the merge diff preview
before anything changes (one Undo reverts). That download,
only when you ask for it, is Datum's only network request.

From code, the same flow is manual — build the CSV URL,
fetch it yourself, merge the body:

```gdscript
var built = DatumTable.google_sheet_csv_url(sheet_url)  # {ok, error, url}
if built.ok:
    # fetch built.url with HTTPRequest, then:
    var res = table.merge_google_sheet_csv_text(response_body_text)
    # or DatumTable.from_google_sheet_csv_text(text) for a fresh table
```

There is no OAuth: private sheets are refused by name.
`Datum.google_sheet_csv_url(url)` and
`Datum.merge_google_sheet_csv_text(path, text)` are the
path-based forms.

## TSV copy/paste (editor)

These live in the **Edit ▾** menu and on shortcuts.
There are no toolbar buttons for them.

- **Edit ▾ → Copy TSV** (Ctrl+C) copies the selected rows,
  or all shown rows if none are selected.
- **Edit ▾ → Cut TSV** (Ctrl+X) copies, then deletes
  the selected rows only. One Undo restores them.
- **Edit ▾ → Paste TSV** (Ctrl+V) pastes rows from
  Excel or Sheets.
  The first column is the row id.
  A header row maps cells by column name.
  Without a header, cells map by position.
  One undo step.
Paste appends. Duplicate or empty ids are made unique and
counted. Bad rows are skipped and reported. Cells that break
a rule land as drafts and are reported. Empty cells take the
column default, except in string columns, where empty is the
value. Tabs and newlines inside a cell are flattened to
spaces on copy, counted in the status message.

## Excel sheet picker

Importing or merging a workbook with several data sheets
asks which sheet to read, instead of silently taking the
first. A one-sheet workbook imports as before, with no
extra click. Datum's own hidden schema sheet is never
offered as a choice.

## Translation CSV / PO

**Export ▾ → Translation CSV / PO…** round-trips
`<field>_<locale>` columns (`name_en`, `name_ar`) through
Godot's translation CSV format and gettext PO/POT files,
plurals included. Export, hand the file to a translator,
import it back; the import is one Undo step. This sits
beside the `.translation` export, which still works as
before for `TranslationServer`.
