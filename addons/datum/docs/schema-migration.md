# Schema Migration

Move a table to a **new schema**: preview what would change,
apply only when nothing blocks, and see any data loss named
before it happens.

The target schema comes from another table (its columns are the
target; its rows are ignored) or from a saved schema snapshot:

```gdscript
var target := Datum.table("res://data/weapons_v2.tres")
var plan := table.migration_plan(target)          # dry run
if plan.can_apply:
    var res := table.apply_migration(target)      # one step
    # res.backup restores the old schema+rows if needed
else:
    for issue in plan.blocking_issues:
        print(issue)                              # nothing changed
```

Path-based equivalents: `Datum.migration_plan(path, target)`
and `Datum.apply_migration(path, target)`, where `target`
may be a table path, a `DatumTable`, or a schema Array from
`table.schema_snapshot()` / `Datum.schema_snapshot(path)`.
`apply_migration` mutates the cached table only — persist with
`Datum.save_table(path)`. In an exported game `res://` is
read-only: migrate a copy and save it under `user://`.

In the editor: **Edit ▾ → Schema migration…** picks the target
table file and shows the same plan before applying. Applying is
one Undo step (Ctrl+Z reverts schema, rows and editor metadata).

## What the plan reports

`migration_plan()` simulates the whole migration on a deep copy
and returns a Dictionary; `apply_migration()` returns the same
shape plus `applied` and `backup`. Neither mutates anything when
the plan blocks.

| Field | Meaning |
|---|---|
| `ok` / `can_apply` / `applied` / `error` | plan computed / nothing blocks / was applied / first blocking reason |
| `added_columns` | `{name, type, default, filled_cells, existing_cells}` — every row filled with the target default; a stale value already stored under the new name is kept and checked |
| `removed_columns` | `{name, type, stored_cells, nonempty_cells, lossy}` |
| `renamed_columns` | `{from, to}` for renames you confirmed via options, plus case-only spellings (`hp` → `HP` is the same column, renamed) |
| `rename_candidates` | same-type removed/added pairs that *might* be a rename — reported, **never auto-applied** |
| `retyped_columns` | `{name, old_type, new_type, converted_cells, issues, issue_count}` |
| `constraint_changes` | `{name, changes: [{field, old, new}]}` — required, min/max, pattern, max_length, item rules, unique/unique_rows, default, category, display alias |
| `unchanged_columns` | names carried over as-is |
| `lossy` / `blocking_issues` / `issues` / `issue_count` | data-loss warnings and everything that blocks applying |
| `converted_cells` / `filled_cells` / `dropped_cells` | totals |
| `new_invalid_cells` / `new_invalid_samples` | cells clean before that would break the new rules |
| `accepted_invalid_cells` / `preserved_invalid_cells` | newly-invalid cells you accepted / already-invalid cells carried over |
| `summary` | counts of all of the above |
| `target_schema` / `renames` / `backup` | the target columns, applied renames (confirmed + case-only), pre-migration backup (apply only) |

## Options

```gdscript
table.apply_migration(target, {
    "renames": {"damage": "power"},   # move values to the new name
    "allow_lossy": false,             # drop removed columns with data
    "allow_invalid": false,           # accept newly-invalid cells
})
```

- **Renames** are explicit. A removed `damage:int` plus an
  added `power:int` is reported as a rename *candidate*.
  Without `renames` it is remove plus add, and it blocks
  while `damage` holds data. Datum does not guess which
  column your data belongs in. A case-only change (`hp` to
  `HP`) is the same column renamed, cells kept.
- **Removed columns** with non-empty cells are lossy and block
  unless `allow_lossy`. Removing an all-empty column never
  blocks. Orphan values stored under a name neither schema
  knows follow the same rule.
- **Retyped columns** convert through `change_column_type`.
  A conversion that would lose data is refused by name:
  `1.5` to int, text outside the new enum options, or a
  multi-element array to a scalar. Those refusals block the
  migration. `allow_lossy` does not override them.
  Safe conversions, such as int to float or int to string,
  convert every cell.
- **Constraint changes** are checked cell by cell.
  A cell that was clean and would break the new rules blocks
  the migration, unless `allow_invalid` is set. Then it
  applies, and `validate()` flags those cells.
  Cells already invalid before stay invalid. They do not
  block by themselves.
- An unknown option key, or a non-bool `allow_lossy` /
  `allow_invalid`, blocks with the option named.
- A target schema that is itself broken blocks with the
  reason named. So do corrupt rows in the current table.

## What to expect

- **All-or-nothing.** A refused migration leaves schema and rows
  exactly as they were. There is no partial upgrade.
- **Preview = apply.** The plan is a full simulation on a copy;
  applying re-simulates and adopts that result.
- **Backup and undo.** `apply_migration` returns `backup`.
  `table.restore_migration_backup(backup)` puts the old
  schema and rows back. In the editor, one Undo does the same.
  A backup that is not shaped like one is refused by name
  before anything changes.
- Column order becomes the target's order. `table_name` and
  `editor_meta` are kept (conditional-format rules follow
  renames and drop with removed columns).
- Rows are never added or removed by a migration; row ids are
  untouched, so other tables' ref columns keep pointing at the
  same rows. Regenerate typed row classes after migrating.
- Migration is a schema operation, not a data merge: to update
  cell values from another file by row id, use merge
  (`merge_table` / **Import ▾ → Merge file into table…**) instead.
