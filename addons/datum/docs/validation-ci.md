# Validation + CI

Bad data is refused while you type it in the editor.
Anything that still got in, such as an imported draft or a
hand-edited `.tres`, is reported by name. You find it here,
not as a failure in your running game.

## In the editor

**Validate** opens a copyable report: totals, per-column
counts, and numbered issues. It covers duplicate or empty
ids and columns, a column named `id`, required fields, type
errors, enum membership, min/max, pattern, array sizes,
duplicate values where a column forbids them, bad defaults,
missing resources, dangling refs, and unknown columns.
The report's **Show invalid only** button (also
**Edit ▾ → Invalid only**) shows just the flagged rows,
so you can fix them in place.
Cells that break rules tint red while editing.

## Audit Center and Build

**Analyze ▾ → Audit Center…** scans a whole folder of
tables at once: broken refs, missing resources, schema
problems, validation issues and dependency cycles, in one
clickable list. Clicking an issue opens its table and
lands on the row and column. Scan again after fixing and
the panel shows what was resolved since the last scan.
**Analyze ▾ → Go to table / row / column…** searches the
same folder by table name, row id or column name.

**Analyze ▾ → Build data…** runs a `DatumBuildProfile`:
the tables and composite stacks that ship, built into
`.datum` files with a manifest. Validate and dry-run
write nothing. A failed build writes nothing either;
outputs land all at once or not at all. The same profile
runs headless:

```bash
godot --headless --path . \
  -s res://addons/datum/datum_build_cli.gd -- \
  --profile res://data/build_profile.tres
```

Exit code is 0 when the build landed, 1 on any issue.
`--validate-only` checks without writing. Authoring
stays in `.tres`; `.datum` is the optional shipping
format the build produces.

## In code

```gdscript
var issues = table.validate()          # Array of issue Strings; empty = valid
var report = table.validation_report() # {valid, issue_count, issues,
                                       #  invalid_rows, by_column, text}
print(report.text)
var bad_ids = table.invalid_row_ids()
```

Path-based forms: `Datum.validate(path)`,
`Datum.validation_report(path)`,
`Datum.invalid_row_ids(path)`. Ref cells are
cross-checked against their target tables, so a dangling
reference is reported with the table that holds it.

### Custom rules with validate_with

For cross-field rules schema constraints cannot express ("an
epic must cost more than a common", "damage below health"):

```gdscript
var issues = table.validate_with(func(row, _table):
    if row.rarity == "epic" and row.price < 100:
        return "epic priced under 100"
    return ""
)
```

The hook is called once per row as `hook(row, table)`.
`row` is a Dictionary copy, so editing it edits nothing.
Return `""`, `null`, `[]` or `true` for OK, a String issue,
an Array of String issues, or `false` for a plain failure.
Issues come back after `validate()`'s, prefixed `Row <id>: `.
Return the bare message.
The hook is code, never stored in the `.tres`.
It must not script-error: GDScript errors cannot be caught
here. An invalid Callable is reported, not called.
`Datum.validate_with(path, hook)` is the path form.

### Missing translations

For the column-per-locale layout — string columns named
`<field>_<locale>` (`name_en`, `name_ar`, `desc_en`, …):

```gdscript
var res = table.missing_translations(["en", "ar"])
# {ok, error, locales, fields, checked_rows, missing_count,
#  missing: [{row, field, locale, column}], text}
# ok means nothing is missing
```

Pass the locales explicitly. Suffixes are never guessed,
so a `damage_type` column is not read as a translation.
A cell counts as missing when it is absent, null or blank,
but only where another locale of the same field has text.
A field blank in every locale counts as intentionally blank.
A field with no column for a locale is reported once.
At least two locales are required.

## Validating a whole folder

```gdscript
var report = Datum.validate_folder("res://data", true, ["en", "ar"])
# {ok, error, folder, recursive, table_count, valid_tables,
#  invalid_tables, issue_count,
#  tables: [{path, table_name, rows, valid, issue_count, issues, invalid_rows}],
#  skipped: [{path, reason}], text}
print(report.text)
```

`validate_folder(folder, recursive = true, locales = [])`
scans for `.tres` / `.res` / `.datum` tables and runs each
table's `validate()`, cross-table refs included.
Other resources are listed in `skipped`, not loaded.
When `locales` names two or more, missing translations fold
into that table's issues. A single table file may be passed
instead of a folder.
`ok` means at least one table was found and every table is
valid. A missing folder, or one with no tables, is a failure,
so a typo in a CI path cannot pass green.

## Headless CI gate

`addons/datum/datum_ci_check.gd` (included in both
packages) wraps `validate_folder` as a command-line gate:

```bash
godot --headless --path . --import   # once, on a fresh checkout
godot --headless --path . \
  -s res://addons/datum/datum_ci_check.gd -- \
  res://data [--locales en,ar] [--no-recursive]
```

- Each argument after `--` is a folder (scanned recursively
  for Datum; other resources are reported skipped) or a
  single table file. Several paths may be given.
- `--locales en,ar` (or `--locales=en,ar`) folds missing
  `<field>_<locale>` translations into the issues.
  An empty value is bad usage, not a skipped check.
- `--no-recursive` limits folder scans to the top level.
- Exit code `0` when every table is valid. Exit code `1` on
  any issue, a missing folder, no tables found, or bad usage.

Run `--import` once first on a fresh checkout, as for any
headless script run. The report prints one block per file,
so CI logs name the file holding each issue.

## What validation cannot catch

- Rules that need game state belong in `validate_with` or in
  game code; schema validation only sees the tables.
- A composite stack is a view, not a schema merge — validate
  each source table (the folder gate does this for every table
  it finds).
- Plain string columns holding row ids, and `DatumRowRef`
  resources, are not cross-checked like `ref` columns are.
  Prefer `ref` columns where the target table is known.
