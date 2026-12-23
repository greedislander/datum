# Runtime Examples

All examples assume a saved table at `res://data/weapons.tres`.
`Datum` caches one table per path. A missing file reads as
`null`, `{}`, `[]` or your fallback.
Full signatures are in the [API Reference](api-reference.md).

## One-line reads

```gdscript
var sword = Datum.row("res://data/weapons.tres", "sword")
print(sword.damage)

var all = Datum.rows("res://data/weapons.tres")
var ids = Datum.row_ids("res://data/weapons.tres")
var dmg = Datum.cell("res://data/weapons.tres", "sword", "damage", 0)
var exists = Datum.has_row("res://data/weapons.tres", "sword")
```

Rows are Dictionary copies — editing one does not edit the
table. Missing cells read as the column default.

## Work with the table object

```gdscript
var table = Datum.table("res://data/weapons.tres")
if table == null:
    return  # missing or not a table

var rares = table.find_rows("rarity", "rare")
var first_rare = table.find_first("rarity", "rare")
var n = table.count_rows("rarity", "rare")       # no row copies
var cheap = table.sorted_rows("price")           # stored order kept
var material = table.resolve_ref("sword", "material")
var tags = table.array_value("sword", "tags")
var has_steel = table.has_element("sword", "tags", "steel")
var icon = table.resource_value("sword", "icon") # loaded Resource or null
```

## Query with conditions

```gdscript
var result = table.query_rows([
    {"column": "rarity", "op": "eq", "value": "rare"},
    {"column": "damage", "op": "gte", "value": 10},
])
if result.ok:
    for row in result.rows:
        print(row.id, " ", row.damage)
else:
    push_warning(result.error)  # names the bad condition
```

Ops: `eq ne gt gte lt lte contains in not_in empty not_empty`.
`contains` is substring on text columns, has-element on arrays;
`in` / `not_in` take a list value.

For repeated checks against row Dictionaries you already hold,
precompile once:

```gdscript
var q = table.compile_query([
    {"column": "damage", "op": "gte", "value": 10},
])  # {ok, error, compiled}
if q.ok and table.row_matches_query(some_row_dict, q.compiled):
    print("strong enough")
```

## Random picks and random ranges

How your game picks from the data is your logic.
The helpers here are a uniform pick and the
`random_range` column roll:

```gdscript
var rng := RandomNumberGenerator.new()
rng.seed = 12345  # reproducible picks; omit rng for the global RNG

var any_row = table.pick_random(rng)
var damage = table.roll_range("sword", "damage_range", rng)
```

## Progression curves

With a levels table (one row per level: `level`, `xp_needed`,
`hp`):

```gdscript
var lvl = levels.curve_row("xp_needed", xp)  # greatest key <= xp, {} below smallest
var hp = levels.interpolate("level", "hp", 7.5, 100.0)
var hp_eased = levels.interpolate("level", "hp", 7.5, 100.0, "ease_out")
var look = levels.curve_lookup("level", "hp", 7.5)  # brackets, clamping, t/eased_t
var graph = levels.sample_curve("level", "hp", 1, 50, 50, "smoothstep").samples
```

`interpolate` clamps to the end values; `curve_row` never
clamps up. Duplicate keys: last row wins. Easing names are
listed in [Type System](type-system.md).

## Balance statistics

```gdscript
print(table.column_stats("damage").numeric.average)
print(table.group_stats("rarity", "damage"))       # avg/median per rarity
print(table.group_rows("tags"))                    # row ids per tag
print(table.pivot_rows("rarity", "tags", "damage", "avg"))
print(table.numeric_distribution("damage"))        # median/quartiles + outlier rows
print(table.validation_report().text)
```

`pivot_rows` aggregations: `count`, `sum`, `avg`, `min`,
`max`, `median`, `mode` (mode ties take the smallest).

## Inspector row picker

```gdscript
@export var weapon: DatumRowRef   # pick table, then row from a dropdown

func _ready() -> void:
    if weapon.is_valid():
        var dmg = weapon.value("damage", 0)
        var row = weapon.resolve()
```

## Mutating at runtime

Mutations return `""` on success or the refusal reason, and
never save for you:

```gdscript
var err = table.set_cell("sword", "damage", 14)
if err != "":
    push_warning(err)

err = table.add_row("dagger", {"name": "Dagger", "damage": 6})
err = table.adjust_numeric(["sword", "bow"], "damage", "multiply_percent", 10)
err = table.apply_formula(table.row_ids(), "price", "damage * 2 + 10")
var copy = table.duplicate_table()  # independent deep copy, unsaved
```

The same calls exist as `Datum.<name>(path, …)` on the
cached table, e.g. `Datum.set_cell(path, "sword",
"damage", 14)`. Persist with `Datum.save_table(path)` or
`ResourceSaver.save(table, path)`. Note `res://` is read-only
in an exported game — save runtime changes under `user://`.

Renaming a row id everywhere it is referenced:

```gdscript
var ren = items.rename_row_everywhere("iron", "iron_ingot", [weapons])
# ren.ok / ren.renamed / ren.rewritten_cells / ren.excluded / ren.issues
```

This rewrites ref cells in this table and in each referrer
table you pass. It is all-or-nothing, and refuses by name
when a rewrite would break a rule.
Tables you do not pass are not scanned. Plain string columns
and `DatumRowRef` resources are not rewritten.
Saving each changed table stays your call.
Check `renamed` and `error`, not just `ok`: `ok = false` can
mean renamed, with exclusions listed in `excluded`.

## Cache behaviour

```gdscript
Datum.reload_table("res://data/weapons.tres")  # after the file changed on disk
Datum.clear_cache()
```

References you already hold keep the old table after a reload.

## Localization, binary tables and C#

Column-per-locale string columns (`name_en`/`name_ar`) can
register with Godot's TranslationServer
(`Datum.register_translations(path, ["en", "ar"])`, then
`tr(key)`), tables can ship as checksummed `.datum` files,
and .NET
projects get a PascalCase C# facade in
`addons/datum/csharp/Datum.cs`. Signatures and
semantics are in the
[API Reference](api-reference.md#localization--translationserver-datumtable).
