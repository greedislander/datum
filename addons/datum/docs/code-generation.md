# Code Generation

A generated row class turns a table's schema into typed
GDScript: typed fields instead of Dictionary lookups, an enum
per enum column, and an `Id` enum of the row ids.
A typo'd id then fails to compile, instead of reading empty.

Generate from the editor with **Edit ▾ → Generate Row Class (.gd)…**, or in
code with `DatumCodegen` (below). The class name and default path
come from the table's internal `table_name`, not the file name:
a table named `Weapons` gives `WeaponsRow` at
`res://data/weapons_row.gd` (the dialog lets you pick another
path).

**Regenerate after changing the schema or renaming rows.**
An old generated file keeps the old shape.

## What a generated class looks like

For an example weapons table
(`name:string`, `damage:int`,
`rarity:enum(common|rare|epic)`, `material:ref(...)`,
`tags:array(string)`; rows `sword`, `bow`, `axe`), the
generated `WeaponsRow` carries:

```gdscript
class_name WeaponsRow
const TABLE_NAME := "Weapons"
const COLUMN_NAMES := ["name", "damage", "rarity", "material", "tags"]
enum Id { SWORD, BOW, AXE }
const ID_VALUES := ["sword", "bow", "axe"]
enum Rarity { COMMON, RARE, EPIC }
const RARITY_VALUES := ["common", "rare", "epic"]
var id: String
var name: String
var damage: int
var rarity: Rarity
var material: String
var tags: Array[String]
```

## Using a generated class

```gdscript
var table := Datum.table("res://data/weapons.tres")

var sword: WeaponsRow = WeaponsRow.from_id(table, WeaponsRow.Id.SWORD)
print(sword.damage, " ", sword.rarity_name())   # 12 common
var material = sword.resolve_material()          # referenced row Dictionary

for row in WeaponsRow.all_from_table(table):
    print(row.name, " ", row.damage)

var rares = WeaponsRow.query_from_table(table, [
    {"column": "rarity", "op": "eq", "value": "rare"},
])  # {ok, error, rows} with typed rows

var dict = sword.to_dictionary()           # back to stored form
var nums = sword.to_numeric_dictionary()   # int/float columns only
```

Generated API (names follow your table and columns):

- **Constructors** — `from_row(dict)` (a flat row Dictionary, or
  a raw stored `{"id": …, "values": {…}}` row),
  `from_table(table, row_id)`, `from_id(table, Id.SWORD)`,
  `all_from_table(table)`, `from_rows(rows)`. Returns are typed
  (the row class, or `Array[RowClass]`), so `:=` infers —
  except a class name that is a Godot global enum name like
  `Key`, which returns untyped with a warning.
- **Id enum** — `Id`, `ID_VALUES`, `id_value(Id.SWORD)`,
  `id_from_value("sword")`, `from_id(table, Id.SWORD)`. The
  `Id` enum is omitted (with a warning in the status bar and a
  comment in the file) for empty tables or duplicate/empty row
  ids.
- **Enum columns** — an enum type per column (`Rarity`), a
  `<COLUMN>_VALUES` constant, and a `<column>_name()` helper
  returning the stored option string. Array-of-enum columns get
  `<column>_names()`.
- **Array columns** — typed `Array[T]` fields, array-of-enum
  included. Nested arrays become `Array[Array]` fields whose
  inner arrays are real typed `Array[T]` values (GDScript does
  not allow spelling `Array[Array[T]]`).
- **Resource columns** — `load_<column>()` for texture / scene /
  resource path columns.
- **Ref columns** — `resolve_<column>()` returning the
  referenced row Dictionary; array-of-ref included.
- **random_range columns** — a Dictionary field
  (`{"min": float, "max": float}`) plus `roll_<column>(rng)`.
- **Curve / gradient columns** — Dictionary fields in stored
  form plus `sample_<column>(x)` / `sample_<column>(t)`.
- **Struct columns** — a typed inner class per struct column
  (e.g. `StatsValue` for column `stats`; array-of-struct is
  `Array[StatsValue]`) with typed fields, its own enums,
  `from_dictionary()` / `to_dictionary()`, and
  sample/roll/load/resolve helpers for its fields.
- **Random and query mirrors** —
  `pick_random_from_table(table, rng)` and
  `query_from_table(table, conditions)` returning
  `{ok, error, rows}` with typed rows.
- **Back to Dictionary** — `to_dictionary()` and
  `to_numeric_dictionary()` (int/float columns only).

A column whose name would collide with a generated or built-in
name is renamed with a trailing `_`, noted in the file header.
Column categories and the table's `editor_meta` are editor
state and do not appear in the generated class; a column's
display alias (for example an Arabic header label) rides as a
field comment, and the field itself keeps the code-safe
column name.

## Standalone row-id enum

The generated row class already carries an `Id` enum. For code
that only needs the constants, `DatumCodegen` can also write just
the ids as their own class (see Generating from code below):

```gdscript
var id = WeaponsId.Id.SWORD
var text = WeaponsId.value_of(WeaponsId.Id.SWORD)  # "sword"
var back = WeaponsId.from_value("sword")           # Id value, or -1
var known = WeaponsId.has_value("sword")
var all = WeaponsId.all_values()                   # exact ids, table order
# WeaponsId.VALUES holds the same ids as a constant
```

Unlike the row class, this export **fails** for empty tables or
duplicate/empty row ids — the enum is the whole point of the
file.

## Generating from code (DatumCodegen)

```gdscript
var table := Datum.table("res://data/weapons.tres")

var res = DatumCodegen.generate_to_file(table, "res://data/weapons_row.gd")
# res: {ok, error, source, class_name, path}
if not res.ok:
    push_error(res.error)

var src = DatumCodegen.generate_source(table)          # {ok, error, source, class_name}
var ids = DatumCodegen.generate_row_id_enum_to_file(table, "res://data/weapons_id.gd")
var id_src = DatumCodegen.generate_row_id_enum_source(table)

print(DatumCodegen.class_name_for_table(table))        # "WeaponsRow"
print(DatumCodegen.default_path_for(table))            # "res://data/weapons_row.gd"
print(DatumCodegen.id_class_name_for_table(table))     # "WeaponsId"
print(DatumCodegen.default_id_path_for(table))         # "res://data/weapons_id.gd"
```

`generate_source(table, p_class_name)` and
`generate_to_file(table, path, p_class_name)` accept an
optional class-name override, which must be a valid,
non-reserved identifier.

## Overwrite protection

Generation refuses to overwrite a file that is not a
generated Datum row class, another table's generated file,
or a `class_name` that already lives elsewhere.
A destination that is a directory is refused too.
A ref column with no target table set fails generation
until you set one.

## Limits worth knowing

- Datum stores one nested-array level, and struct fields up
  to the shapes in [Type System](type-system.md).
  Codegen can spell deeper shapes, with a warning that the
  table itself does not store them.
- After upgrading the addon, regenerate row classes.
  Generated helpers follow the rules of the version that
  produced them.
