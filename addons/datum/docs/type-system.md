# Type System

Every column has a type. The editor refuses values that break the
column's rules at edit time; `DatumTable.validate()` reports anything
that still got in as a draft (via import, merge, or `add_row`).

The full lists are constants on `DatumTable`:
`DatumTable.TYPES`, `DatumTable.ELEMENT_TYPES`,
`DatumTable.STRUCT_FIELD_TYPES`, `DatumTable.COLUMN_FIELDS`, and
`DatumTable.CURVE_EASINGS`.

## Column types

`DatumTable.TYPES` is:

```
string, stringname, int, float, bool, enum, color, vector2,
vector3, texture, scene, resource, ref, array, random_range,
struct, curve, gradient
```

| Type | Stored value | Default (`DatumTable.default_for`) | Notes |
|---|---|---|---|
| `string` | `String` | `""` | `pattern`, `max_length` rules apply |
| `stringname` | `StringName` | `&""` | Behaves like `string` for sort/search/query/find-replace; CSV/JSON carry plain text |
| `int` | `int` (int64) | `0` | `min` / `max` rules apply |
| `float` | `float` | `0.0` | `min` / `max` rules apply |
| `bool` | `bool` | `false` | |
| `enum` | option `String` | first option, else `""` | `options` lists the allowed values |
| `color` | `Color` | `Color.WHITE` | |
| `vector2` / `vector3` | `Vector2` / `Vector3` | `Vector2.ZERO` / `Vector3.ZERO` | Typed as `x, y` / `x, y, z` in the grid |
| `texture` / `scene` / `resource` | `res://` path `String` | `""` | Paths, not embedded resources; load with `resource_value()` |
| `ref` | row-id `String` | `""` | Points at a row in the table named by `ref_table`; `""` is "(none)" |
| `array` | `Array` | `[]` | `element_type` names the element type (see below) |
| `random_range` | `{"min": float, "max": float}` | `{"min": 0.0, "max": 1.0}` | Edited as `min..max`; roll with `roll_range()` |
| `struct` | `Dictionary` | field defaults | `fields` describes the shape (see below) |
| `curve` | `{"points": [[x, y], …]}` | `{"points": [[0, 0], [1, 1]]}` | Optional `"easing"`; sample with `sample_curve_cell()` |
| `gradient` | `{"stops": [[offset, "#rrggbb"], …]}` | black → white | Offsets in `0..1`; sample with `sample_gradient_cell()` |

A column's own `default` (set in the Add/Edit Column dialog, or
via CSV schema line / JSON / code) overrides the type default;
missing cells read as the column default.

## Column schema fields

A column is a Dictionary. The closed schema is
`DatumTable.COLUMN_FIELDS`:

```
name, type, required, options, element_type, ref_table, min, max,
pattern, max_length, min_items, max_items, unique, unique_rows,
default, category, inner_type, fields, display_name
```

`validate()` and `from_json()` flag any other field, so a
hand-edited typo cannot quietly drop a rule.

Rules:

- `required` — the cell must be non-empty. On array columns it
  means at least one element.
- `options` — allowed values for `enum` (or array-of-enum).
- `min` / `max` — numeric bounds for `int` / `float`. On array
  columns they apply to each element. They do not apply to
  `random_range`.
- `pattern` / `max_length` — for `string` / `stringname`, per
  element on arrays.
- `min_items` / `max_items` — array length bounds.
- `unique` (array columns) — no duplicate elements in one cell.
- `unique_rows` (any column) — no two rows share the same
  value. Empty cells are exempt, but `0` and `false` count.
  Equality is by meaning: a draft `"12"` duplicates `12`.
  An edit that would create a duplicate is refused.
  `add_row`, import and merge store it as a draft for
  `validate()` to flag.
- `category` — optional editor grouping string; absent / `""`
  means uncategorized. See `categories()`,
  `columns_in_category()`, `set_column_category()`.
- `display_name` — optional human header label in any language
  or script (for example an Arabic alias, الضرر, over
  `damage`); absent / `""` means the column name is the label.
  The identifier stays the key in code and files. See
  `column_display_name()`, `set_column_display_name()` in the
  [API Reference](api-reference.md#display-aliases-datumtable).

Column names must be valid GDScript identifiers, cannot be `id`,
and must differ by more than case.

## Type specs

Where a type is written as text (CSV header, `add_column`,
`change_column_type`), a spec string is accepted:

```
int
enum(common|rare|epic)
array(string)          int[]  (same thing)
array(enum(common|rare))
ref(res://data/items.tres)
array(ref(res://data/items.tres))
array(array(int))      int[][]
struct(hp:int,mp:int)
array(struct(hp:int))
```

`DatumTable.parse_type_spec(spec)` parses a spec into a Dictionary;
`DatumTable.type_spec(column)` writes a column back as spec text.
Type keywords are case-insensitive; enum options and ref paths
keep their case.

## Arrays

`type = "array"` plus `element_type`. `DatumTable.ELEMENT_TYPES` is
the scalar types (`string` … `ref`) plus `array` and `struct`:

- **Nested arrays** — `element_type = "array"` with
  `inner_type` naming the scalar: `array(array(int))` / `int[][]`.
  One extra level only; a deeper inner type is refused by name.
  `options` / `ref_table` and `min` / `max` / `pattern` /
  `max_length` apply to the inner scalar;
  `min_items` / `max_items` / `unique` apply to the outer array.
  CSV cells are JSON (`[[1,2],[3]]`); there is no `;` shorthand
  for the nested form.
- **Array of struct** — `element_type = "struct"` with `fields`
  on the column: `array(struct(hp:int))`.
- Plain array cells store a real `Array` in the `.tres`; CSV
  encodes them as JSON (`["fire","ice"]`) and also accepts the
  shorthand `fire;ice` on import.

`array(curve)` / `array(gradient)` / `array(random_range)`
columns are refused — curve and gradient stand alone or live
as struct fields, and random_range stands alone.

## Structs

`type = "struct"` with `fields = [{name, type, …}, …]`; cells
are Dictionaries. A missing field reads as its type default; an
unknown field is refused.

A field may be:

- a scalar from `DatumTable.STRUCT_FIELD_TYPES`:
  `string, stringname, int, float, bool, enum, color, vector2,
  vector3, ref` (a `ref` field carries its own `ref_table`);
- an array of scalars / enum / ref
  (`{type: "array", element_type, options?/ref_table?}`);
- a `curve` or `gradient`;
- one nested `struct(...)`, whose fields take the same set minus
  struct — struct-in-struct is one level only.

Deeper shapes are refused by name. So is a bare `texture`,
`scene`, `resource` or `random_range` field.

```text
struct(name:string,tags:array(string),links:array(ref(res://data/items.tres)),power:curve,tint:gradient,inner:struct(hp:int))
```

CSV/JSON cells are the JSON object. Generated row classes get a
typed inner class per struct column — see
[Code Generation](code-generation.md).

## Curve and gradient cells

- **Curve** — `{"points": [[x, y], …]}` sorted by `x`, plus an
  optional `"easing"`. Duplicate `x` and unknown easings are
  refused by name. Empty points is a legal cleared cell.
  `DatumTable.sample_curve_cell(cell, x)` samples it (eased or
  linear, clamped at the ends);
  `DatumTable.curve_cell_easing(cell)` reads the easing name.
  Per-row: `table.sample_curve_value(row_id, column, x)`.
- **Gradient** — `{"stops": [[offset, "#rrggbb"], …]}` sorted by
  offset in `0..1`; duplicate offsets are refused.
  `DatumTable.sample_gradient_cell(cell, t)` returns a `Color`;
  per-row: `table.sample_gradient_value(row_id, column, t)`.

Easing names (`DatumTable.CURVE_EASINGS`): `linear`, `step`,
`ease_in`, `ease_out`, `ease_in_out`, `cubic_in`, `cubic_out`,
`cubic_in_out`, `smoothstep`, `smootherstep`, `catmull_rom`.
Absent / `"linear"` is the default.

## random_range

Cells store `{"min": float, "max": float}` with `min <= max`,
both finite. Coercion also accepts a `Vector2`, a `[min, max]`
pair, and `"min..max"` text (the CSV form; JSON carries the
object). Helpers: `DatumTable.format_random_range(v)`,
`DatumTable.parse_random_range(text)`,
`DatumTable.roll_random_range(v, rng)`, and per-row
`table.roll_range(row_id, column, rng)`.

## Coercion and single-cell checks

- `DatumTable.coerce(value, column)` — convert a value to the
  column's stored form; returns a Dictionary describing the
  result or the refusal.
- `DatumTable.cell_issue(column, value)` — single-cell validation
  beyond coercion; `""` means OK.
- `DatumTable.default_for(type, options)` — the type default.
- `DatumTable.element_type_of(column)`, `inner_type_of(column)`,
  `element_column(column)`, `struct_fields_of(column)` — read
  back array/struct shape.
- `DatumTable.value_to_text(v)` — one-line text form of a value.

## Changing a column's type

`table.change_column_type(name, new_type, ...)` retypes a
column in place, converting every cell and the default.
It is all-or-nothing: a cell that cannot convert without
losing data refuses the whole change and is named.
Rules the new type cannot use are reported in
`dropped_constraints`, instead of vanishing.
The editor's header menu offers the same as **Change type…**,
with a preview. Regenerate typed row classes afterwards.
