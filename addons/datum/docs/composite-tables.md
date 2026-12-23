# Composite Tables

A composite reads several tables as one: base first, then
DLC, mod or balance-patch overlays. It is a read-only view.
Nothing is merged into, or saved over, any source table.

```gdscript
var axe = Datum.composite_row(
    ["res://data/weapons.tres", "res://data/weapons_dlc.tres"], "axe")
var all = Datum.composite_rows([base_path, patch_path])
var ids = Datum.composite_row_ids([base_path, patch_path])
var dmg = Datum.composite_cell([base_path, patch_path], "axe", "damage", 0)
```

Sources may be table paths or `DatumTable` objects in the
`Datum` forms. The core forms take `DatumTable` objects:

```gdscript
var axe = DatumTable.composite_row([base_table, patch_table], "axe")
var ids = DatumTable.composite_row_ids([base_table, patch_table])
var rows = DatumTable.composite_rows([base_table, patch_table])
var dmg = DatumTable.composite_cell([base_table, patch_table], "axe", "damage", 0)
```

## Semantics

How it behaves:

- **Later tables override earlier ones per cell**, but only
  with cells the overlay row actually *stores*. A patch row
  holding just `{damage: 20}` changes damage and leaves every
  other base cell standing, instead of stamping the patch
  table's defaults over them. Storing a value explicitly —
  even `""` or the default — does override. A patch row
  built through `add_row` stores every column's default,
  so `clear_cell(row, column)` each column the patch does
  not mean to override; `has_stored_cell(row, column)`
  shows what a row actually stores. A cleared cell reads
  as the column default on its own table, as any missing
  cell does.
- **A column no table stores for the row** reads as its
  default, from the latest table defining that column (the
  newest schema wins), so a column an overlay adds appears on
  base rows with its default.
- **There is no tombstone in the runtime forms**: an overlay
  table cannot delete a row or a base cell, only override
  values and add rows/columns. Composite Studio (below) adds
  tombstones in its own definition and bake.
  (`clear_cell` un-stores a cell in the patch table itself;
  the base cell then stands, it is not deleted.)
- **Same column name, different types** across the stack is
  not reconciled: the winning stored value is whatever its own
  table stored. Validate each source; the composite is a view,
  not a schema merge.
- **All-or-nothing sources**: an empty stack, or any entry
  that is not a usable table (for the `Datum` forms, a
  path that does not load as a table), reads as no row / no
  rows / the fallback — never a partial stack silently missing
  its overlay. Filter optional overlays out before calling.
- **Row order**: `composite_row_ids` is first-appearance order
  across the stack — base order first, rows an overlay adds
  append in overlay order, an overridden row keeps its base
  position.
- **Case**: row ids and column names are case-insensitive
  keys, as everywhere else. A patch row `sword` under an
  `HP` column overrides base `Sword` / `hp`. Results carry
  the first spelling in the stack.
- Results are fresh Dictionaries of deep copies, like
  `get_row`; editing one edits nothing.

## Example: a balance patch

Base `weapons.tres` has `axe` with damage 18. A patch table
with the same schema stores only one row:

```
id    damage
axe   20
```

`composite_row([base, patch], "axe")` reads damage 20 with
every other cell (name, rarity, material, tags) from the base
row. Removing the patch from the stack restores the base
values — the base file was never touched.

Building that patch in code takes one extra step.
`add_row` stores every column's default, and a stored
default would override the base cell. Clear the columns
the patch does not mean to change:

```gdscript
patch.add_row("axe", {"damage": 20})
patch.clear_cell("axe", "name")
patch.clear_cell("axe", "rarity")
patch.clear_cell("axe", "material")
patch.clear_cell("axe", "tags")
var axe = DatumTable.composite_row([base, patch], "axe")
# axe.damage == 20; axe.name, axe.rarity, axe.material and
# axe.tags are the base row's values.
```

## Composite vs merge

| | Composite | Merge ([Import / Export](import-export.md)) |
|---|---|---|
| Writes to a table | Never — read-only view | Yes, into the target table (unsaved until you save) |
| Override granularity | Per stored cell | Per supplied cell, by row id |
| Deletes rows | No | No (merge never deletes) |
| Typical use | Balance patches layered over the base data at read time | Spreadsheet round-trip into your source table |

## One table per locale

For localization split as one table per locale, compare the
locale tables' row ids to find untranslated rows:
`composite_row_ids` over a single-table stack, or plain
`row_ids()` per table, diffed in code. For the
column-per-locale layout (`name_en` / `name_ar` in one table),
use `missing_translations(locales)` instead — see
[Validation + CI](validation-ci.md).

## Composite Studio

**Analyze ▾ → Composite Studio…** is the visual form of the
stack above. Pick a base table, then add layers over it:

- A **patch layer** is another table file, read like an
  overlay above. Editing a cell in the Studio writes to that
  patch table only when you choose to; the base is never
  touched.
- An **inline layer** lives inside the definition itself:
  per-cell overrides, plus **tombstones** that delete a row,
  or one cell, from the layers below. Tombstones are a
  Studio feature. The runtime `composite_*` forms above do
  not read them, so a stack that needs deletions should be
  baked (below) or built through a data Build profile.
- The grid shows the resolved result. A cell's tooltip names
  the layer its value came from, and the legend counts cells
  by source: base, patch, inline, default, tombstone.
- Layers can be reordered, disabled, compared against the
  stack below them, and validated as one composite.
- **Bake** writes the resolved result to a new table file.
  That file is a plain table. Ship it, or feed it to a
  Build profile.

The stack itself is a `DatumCompositeDefinition` resource:
`composite_name`, `base_path` and the layer list. Save it
as a `.tres` next to your data and reopen it later, or
build one in code:

```gdscript
var def := DatumCompositeDefinition.new()
def.composite_name = "Weapons (DLC)"
def.base_path = "res://data/weapons.tres"
def.add_patch_layer("res://data/weapons_dlc.tres")
var inline := def.add_inline_layer("Balance")
def.set_inline_override(inline, "axe", "damage", 20)
def.add_tombstone(inline, "rusty_sword")
def.save_to("res://data/weapons_composite.tres")

var studio := DatumCompositeStudio.new()
studio.set_definition(def)
var view := studio.resolve()  # {ok, rows, columns, ...}
studio.bake_to_file("res://data/weapons_baked.tres")
```

`DatumCompositeStudio` is the engine under the panel:
`resolve`, `cell_source`, `compare_layers`, `validate`
and `bake` all work without the editor.
