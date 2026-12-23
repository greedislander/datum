# API Reference

The main entry points, all in `addons/datum/`:

- **`DatumTable`** (`datum_table.gd`, extends `Resource`) — the table
  itself and the core API.
- **`Datum`** (`datum_runtime.gd`, extends `RefCounted`) —
  static one-line access by path, with a per-path cache.
- **`DatumQuery`** (`datum_query.gd`) — fluent query builder; see
  [Query Tools](query-tools.md).
- **`DatumCodegen`** (`datum_codegen.gd`, extends `RefCounted`) —
  typed row-class generation; see
  [Code Generation](code-generation.md).
- **`DatumRowRef`** (`datum_row_ref.gd`, extends `Resource`) —
  Inspector handle to one row.
- **`DatumXlsx`** (`datum_xlsx.gd`) — XLSX import/export; see
  [Import / Export](import-export.md#xlsx).
- **`DatumExtensions`** (`datum_extension.gd`) — custom validators,
  exporters, importers, Analyze actions and cell editors; see
  [Extension API](extension-api.md).
- **`DatumRelationships`** (`datum_relationships.gd`) — the
  ref-column graph between tables:
  `scan_folder(folder, options = {})` /
  `from_tables(sources, options = {})` build the graph report,
  `to_text(graph)` / `to_mermaid(graph, options = {})` render
  it (`options.direction`: `"LR"` default, `"TD"`, `"RL"`,
  `"TB"`, `"BT"`; an unknown option or direction renders an
  error node naming it instead of silently drawing LR).

Conventions used throughout:

- Mutating calls return `""` on success or the refusal reason as
  a String — check it. Nothing is written to disk by a mutation;
  saving is `ResourceSaver.save(table, path)` in code,
  `Datum.save_table(path)` for a cached table, or Save in
  the editor.
- Report-style calls return a Dictionary with `ok` / `error`
  plus call-specific fields.
- Rows come back as Dictionary copies (missing cells read as the
  column default); editing a returned Dictionary does not edit
  the table.
- A missing file / row / column reads as `null` / `{}` / `[]` /
  your fallback, so a typo does not crash your game.

## DatumTable properties and constants

```gdscript
@export var table_name: String = "Table"   # names the generated row class
@export var columns: Array = []            # [{name, type, required, ...}]
@export var rows: Array = []               # [{id: String, values: Dictionary}]
@export var editor_meta: Dictionary = {}   # metadata stored in the .tres
```

Constants: `TYPES`, `ELEMENT_TYPES`, `STRUCT_FIELD_TYPES`,
`STRUCT_FIELD_CONTAINER_TYPES`, `STRUCT_ARRAY_ELEMENT_TYPES`,
`COLUMN_FIELDS`, `CURVE_EASINGS`, `QUERY_OPS`,
`CSV_SCHEMA_PREFIX`. See [Type System](type-system.md).

If you edit `table.rows` directly in place on a large table
(e.g. renaming an id inside the array), call
`table.rebuild_row_index()` afterwards — the API methods
maintain the index themselves.

## Reading rows and cells (DatumTable)

| Call | Returns |
|---|---|
| `get_row(row_id)` | Row Dictionary copy, `{}` if missing |
| `has_row(row_id)` | `bool` |
| `row_ids()` | Row ids in table order |
| `all_rows()` | Every row as Dictionary copies |
| `get_cell(row_id, col_name, fallback = null)` | One cell, or `fallback` |
| `row_count()` / `column_count()` | `int` |
| `column_names()` / `has_column(col_name)` / `get_column(col_name)` | Schema reads (`get_column` returns a deep copy of the column Dictionary, `{}` if missing; mutating it edits nothing) |
| `find_rows(col_name, value)` / `find_first(...)` / `count_rows(...)` | Rows whose cell equals `value` (semantic equality) |
| `filter_rows(predicate)` | Rows where `predicate(row)` is truthy |
| `sorted_rows(col_name, ascending = true)` | Sorted copies; stored order kept |
| `query_rows(conditions)` | `{ok, error, rows}` — ANDed conditions, see below |
| `compile_query(conditions)` / `row_matches_query(row, compiled)` | Precompile a query, then test row Dictionaries against it |
| `array_value(row_id, col_name)` | Array cell as an `Array` |
| `has_element(row_id, col_name, value)` | `bool` |
| `resource_value(row_id, col_name)` | Loaded `Resource` for a texture/scene/resource path cell |
| `ref_ids(col_name)` | Row ids in the ref column's target table |
| `resolve_ref(row_id, col_name)` | The referenced row Dictionary (a ref spelling the target id in another case resolves, as Validate and the relationship graph read it) |
| `roll_range(row_id, col_name, rng = null)` | Roll a `random_range` cell |
| `sample_curve_value(row_id, col_name, x)` / `sample_gradient_value(row_id, col_name, t)` | Sample a curve / gradient cell |

`query_rows` conditions are Dictionaries
`{"column": ..., "op": ..., "value": ...}`.
Ops (`DatumTable.QUERY_OPS`): `eq ne gt gte lt lte contains
in not_in empty not_empty`.
`contains` is substring on text columns (case-sensitive)
and has-element on arrays.
`in` / `not_in` take a list value. A bare scalar, an empty
list or a value that cannot be read as the column type is a
named error (`ok = false`), not a silent match-nothing.
A `null` value means the null cell itself: `eq null` matches
only stored nulls, and `find_rows(col, null)` does the same.

```gdscript
var strong = table.query_rows([
    {"column": "rarity", "op": "eq", "value": "rare"},
    {"column": "damage", "op": "gte", "value": 10},
]).rows
```

## Categories and editor metadata (DatumTable)

- `categories()`, `columns_in_category(category)`,
  `column_category(col_name)`,
  `set_column_category(col_name, category) -> String`
- `has_editor_meta(key)`, `get_editor_meta(key, fallback)`,
  `editor_meta_copy()`, `set_editor_meta(key, value) -> String`,
  `replace_editor_meta(meta) -> String`,
  `erase_editor_meta(key) -> bool`

`editor_meta` travels inside the `.tres`. The editor keeps
things like conditional-format rules and the workspace lock
there. It holds plain data only: a Callable, an Object or a
cyclic container is refused by name, and `validate()` flags
one assigned directly. JSON and the CSV schema line preserve
it. Plain CSV cannot carry it, and `merge_table` does not
merge it.

## Mutating (DatumTable)

All return `""` or the refusal reason unless noted. Constraint
violations in `add_row` are stored as drafts for `validate()`;
un-coercible values and unknown columns are refused.
`set_cell`, the bulk calls, and element edits refuse — writing
nothing — if the result would duplicate a value in a
`unique_rows` column.

| Call | Notes |
|---|---|
| `set_cell(row_id, col_name, value)` | |
| `add_row(row_id, values = {})` | |
| `remove_row(row_id)` / `remove_rows(row_ids)` | |
| `duplicate_row(row_id)` | Copy appended with a uniquified id |
| `duplicate_rows(row_ids)` | `{ok, error, ids}` — new ids in input order; all-or-nothing |
| `rename_row(old_id, new_id)` | This table only |
| `rename_row_everywhere(old_id, new_id, referrers = [])` | Report Dictionary; rewrites ref cells in this table and in referrer tables you pass. See [Runtime Examples](runtime-examples.md) |
| `move_row(row_id, dir)` / `sort_rows_by(col_name, ascending = true)` | `move_row` shifts by `dir` places, clamped; `sort_rows_by` reorders the stored rows |
| `append_element(row_id, col_name, value)` / `set_element(row_id, col_name, index, value)` / `remove_element(row_id, col_name, index)` / `move_element(row_id, col_name, index, dir)` | Array-cell element edits |
| `add_column(col_name, type = "string", required = false, options = [], element_type = "string", ref_table = "", unique_rows = false, category = "", inner_type = "", fields = [], display_name = "")` | `type` may be a spec string, e.g. `"int[]"`; an enum needs `options`, and `options`/`element_type`/`ref_table` only apply where the type carries them — misplaced ones are refused by name |
| `rename_column(old_name, new_name)` / `move_column(col_name, dir)` / `remove_column(col_name)` | |
| `change_column_type(col_name, new_type, options = null, element_type = null, ref_table = null, inner_type = null, fields = null)` | Report Dictionary; all-or-nothing conversion, `dropped_constraints` names rules the new type cannot use |
| `fill_column(col_name, value)` | Every row |
| `set_cells(row_ids, col_name, value)` | Selected rows |
| `adjust_numeric(row_ids, col_name, mode, amount)` | `mode` is `"add"` or `"multiply_percent"`; all-or-nothing |
| `apply_formula(row_ids, col_name, formula)` | See the note below the table |
| `find_replace_cells(find, replacement, match_case = false, apply = true, p_columns = [])` | `{ok, error, matches, cells, changed_cells, replaced, refused}`; `apply = false` is a dry run; searches string/enum cells and string/enum array elements; row ids and numbers are never touched |
| `duplicate_table(p_name = "")` | Independent deep copy, unsaved |
| `clear_cell(row_id, col_name)` / `has_stored_cell(row_id, col_name)` | Un-store a cell so it reads as the column default / ask whether a cell is stored. Used for sparse composite patch rows |
| `schema_copy(p_name = "")` | A new empty table with this table's columns |
| `load_type_issues()` | Fields whose stored type did not match on load |

`apply_formula` takes a formula such as `"damage * 2 + 10"`.
Column names are variables, plus `row_id`, `row_index` and
`row_number`. It is all-or-nothing.
A formula that would store a wrong or empty result is
refused by name, and nothing is written. That covers a void
call like `append()` or `print()`, a bad argument to a maths
or text function, and a value the column cannot hold.
Type constants and static type methods work, such as
`Color.ORANGE`, `Vector2.ZERO` and `Color.html("#ff8000")`.

## Validation (DatumTable)

- `validate() -> Array` — issue Strings (empty = valid).
- `validate_with(hook) -> Array` — `validate()` plus a custom
  per-row hook `hook(row, table)` returning `""` / `null` / `[]`
  / `true` for OK, a String issue, an Array of String issues, or
  `false`. See [Validation + CI](validation-ci.md).
- `validation_report() -> Dictionary` —
  `{valid, issue_count, issues, invalid_rows, by_column, text}`.
- `invalid_row_ids() -> Array`
- `missing_translations(locales) -> Dictionary` — for
  column-per-locale layouts (`name_en` / `name_ar`).

## Statistics and curves (DatumTable)

- `column_stats(col_name)` — `{ok, error, column, type,
  required, rows, filled, empty, distinct, most_common, numeric,
  …}`; `numeric` is `{count, min, max, sum, average,
  sum_overflow}` for int/float columns.
- `group_stats(group_column, value_column = "")` — per-group
  count/share, plus numeric summary per group when
  `value_column` is given.
- `group_rows(col_name)` — row ids grouped by value; array
  columns group by element membership.
- `pivot_rows(row_column, col_column, value_column = "", agg =
  "count")` — cross-tab; `agg` is `count`, `sum`, `avg`, `min`,
  `max`, `median`, or `mode` (ties take the smallest).
- `numeric_distribution(col_name, outlier_k = 1.5)` — median,
  quartiles, P10/P90, mean, population std-dev, and Tukey-fence
  `outliers`.
- `pick_random(rng = null)` — uniform pick.
- `curve_row(key_column, x)` — threshold row (greatest key
  `<= x`; `{}` below the smallest).
- `interpolate(key_column, value_column, x, fallback = null,
  easing = "linear")` — interpolated value, clamped at the ends.
- `curve_lookup(key_column, value_column, x, easing =
  "linear")` — full report: brackets, clamping, `t` / `eased_t`,
  excluded rows with reasons.
- `sample_curve(key_column, value_column, from_x, to_x, steps =
  17, easing = "linear")` — `{ok, error, …, samples: [{x,
  value}]}`; steps 2–10,000.

Pass a seeded `RandomNumberGenerator` to `pick_random` for
reproducible picks, or omit it for the global RNG. Easing names and aliases are covered
in [Type System](type-system.md); an unknown easing is refused
by name, never silently linear.

## Schema migration (DatumTable)

See [Schema Migration](schema-migration.md) for the full story.

- `schema_snapshot()` — deep copy of the column schema.
- `migration_plan(target, options = {})` — dry-run report;
  `target` is a `DatumTable` or a schema Array; options
  `{renames, allow_lossy, allow_invalid}`. Never mutates.
- `apply_migration(target, options = {})` — same report plus
  `applied` and `backup`; a blocked plan changes nothing.
- `restore_migration_backup(backup)` — `""` or why not.

## Import, export, merge, diff (DatumTable)

See [Import / Export](import-export.md) for the full story.

- `static from_csv(text, p_name = "Imported")` /
  `static from_json(text)` — `{ok, error, table, issues}` on every branch
  (`table` is null and `issues` names the failure when
  nothing imported).
- `static from_google_sheet_csv_text(text, p_name = "Imported")`
- `to_csv(include_schema = true, p_columns = null)`,
  `to_json(p_columns = null)` — bare export text.
- `to_csv_report(include_schema = true, p_columns = null)`,
  `to_json_report(p_columns = null)` — `{ok, error, format,
  include_schema, text, issues, issue_count, exported_rows,
  skipped_rows, exported_columns, skipped_columns}`; `ok` means
  re-importing reproduces the table, every loss is named.
- `merge_csv(text)` / `merge_json(text)` /
  `merge_google_sheet_csv_text(text)` / `merge_table(source)` —
  `{ok, error, added, updated, unchanged, added_ids,
  updated_ids, issues}`; merge by row id, never deletes.
- `diff_table(other)` — added/removed/changed rows and columns
  with per-cell old → new; read-only.
- `static google_sheet_csv_url(url)` — `{ok, error, url}` CSV
  export URL for an anyone-with-link / published sheet.
- `static parse_csv(text)` — raw CSV rows.

## Display aliases (DatumTable)

A column may carry a `display_name`: a human header label in any
language/script (e.g. an Arabic alias `الضرر` for `damage`),
while the identifier stays the key in code, CSV/JSON and
generated row classes (the alias rides there as a field
comment). Set it in the editor (**Add/Edit Column… → Display
name**) or in code; it survives `.tres`/`.res`, schema-CSV,
JSON, XLSX and `.datum` round-trips and schema migration.
Plain (schema-less) CSV cannot carry it — the export report
names that loss.

- `column_display_name(col_name)` — label to show (alias, else
  the column name; `""` for an unknown column).
- `column_display_alias(col_name)` — raw alias only (`""` when
  none).
- `column_display_names()` — `{column: label}` for every column.
- `column_for_display_name(label)` — column whose name or alias
  equals `label` (`""` when neither matches).
- `set_column_display_name(col_name, display_name) -> String` —
  set, or clear with `""`. One line; duplicates allowed.

## Localization / TranslationServer (DatumTable)

String columns named `<field>_<locale>` (`name_en`, `name_ar`)
export to Godot `Translation` resources.
`stringname` locale columns are not read.
Locale spellings are one identity across case and
hyphen/underscore: `"en-US"`, `"EN_us"` and `"en_US"` all read
the `name_en_US` column, and reports and exported files carry
Godot's canonical spelling (`en`, `en_US`, `ar_EG`).
The editor dialog pre-fills only known language suffixes
(`name_en`, `title_ar_EG`), never paired words like
`damage_min` / `damage_max`.
Message keys are `"<key_prefix>.<row_id>.<field>"`.
`key_prefix` defaults to `table_name`; `""` drops it.
Options are `{key_prefix, include_empty}`.
Blank cells are skipped unless `include_empty`, so an
untranslated string falls back instead of showing `""`.
In the editor, **Export ▾ → Translations…** checks missing
translations and exports the files.

- `translation_key(row_id, field, key_prefix = null)`
- `to_translations(locales, options = {})` — report
  `{ok, error, locales, fields, translations, messages,
  message_count, missing_count, missing, issues, text}`.
  Nothing is registered or saved. A non-string locale entry
  is refused by name; blank strings and duplicates clean away.
  The same refusal covers `register_translations`,
  `save_translations`, `missing_translations` and
  `validate_folder` locales.
- `register_translations(locales, options = {})` — same report
  plus `registered`. It hands each Translation to
  `TranslationServer`, so `tr(key)` resolves, with Godot's
  locale fallback (`ar_EG` reads `ar`).
- `static unregister_translations(translations) -> int` — pass
  a report's `translations.values()`. Returns how many removed.
- `save_translations(dir_path, locales, options = {})` — writes
  `<name>_<locale>.translation` files for Project Settings >
  Internationalization. Report plus `{dir, files}`. Locales
  whose file names differ only by case are refused by name
  before anything is written.
- `localized_cell(row_id, field, locale = "",
  fallback_locale = "")` — one cell straight from the table, no
  registration; `locale ""` is the current TranslationServer
  locale, blank cells fall through to the fallback.
- `missing_translations(locales)` — see Validation above.

```gdscript
Datum.register_translations("res://data/weapons.tres", ["en", "ar"])
var label = tr("Weapons.sword.name")   # follows the game locale
var direct = Datum.localized_cell(
    "res://data/weapons.tres", "sword", "name", "ar", "en")
```

## Binary format `.datum` (DatumTable)

A checksummed binary form of the whole table, for shipping.
It is not a Godot resource: `load()` refuses it, and the
calls below read it.
A corrupt or truncated file is refused by name, with
`table = null`. It is not partly loaded.
A file that decodes but breaks schema rules returns the
table with the issues named and `ok = false`, like JSON import.
The checksum catches corruption. It is not encryption or
signing: anyone can write a `.datum`.
In the editor, **File ▾ → Open…**, **File ▾ → Save As…** and
**Export ▾ → Binary (.datum)…** speak it.
**Project Tables** lists `.datum` tables.
Ctrl+S on an open `.datum` writes binary back.

- `to_binary()` — `{ok, error, bytes, byte_count, version}`.
- `static from_binary(bytes)` — `{ok, error, table, issues,
  version}`.
- `save_binary(path) -> String` — atomic write; path must end
  `.datum`; parent directory created when missing.
- `save_table_file(path = "") -> String` — save this table
  object itself (default: its own path) as `.tres`/`.res`
  or `.datum`. A successful explicit-path save adopts that
  path (Save As), so a later `save_table_file()` writes the
  same file; `save_binary(path)` stays an export door and
  adopts nothing. `Datum.save_table(path)` saves the
  cached table instead, so a separately loaded copy must
  use this or its edits are lost.
- `static load_binary(path)` — `from_binary` report plus `path`;
  the table adopts `path`, so `save_table_file()` saves back
  to the `.datum` it came from.

`Datum.table(path)` / `reload_table` / `save_table` /
`validate_folder` and ref columns all accept `.datum` paths,
and `Datum.load_binary(path)` / `save_binary(path, dest)`
are the reporting calls.

## C# wrapper

`addons/datum/csharp/Datum.cs` is a static C# facade for
.NET (mono) projects. Keep the GDScript addon at
`res://addons/datum/`, or set `Datum.ScriptPath` before the
first call. It mirrors the `Datum` API in PascalCase,
including display aliases, translations and binary tables.
The `DatumTable` instance API is not mirrored wholesale:
`DatumHandle` wraps one loaded table with a smaller subset,
and `Query` returns the GDScript `DatumQuery` object to
drive through `Call`, not a fluent C# builder.
Rows come back as `Godot.Collections.Dictionary`.
Mutators return `""` or the refusal reason.
Nothing is saved until `SaveTable`. Generated
row classes remain GDScript.

```csharp
using Datum;
string label = Datum.ColumnDisplayName(
    "res://data/weapons.tres", "damage");        // الضرر
Datum.RegisterTranslations(
    "res://data/weapons.tres", new[] { "en", "ar" });
string err = Datum.SaveBinary(
    "res://data/weapons.tres", "user://weapons.datum");
```

## Composites (DatumTable, static)

- `static composite_row(tables, row_id)`,
  `composite_rows(tables)`, `composite_row_ids(tables)`,
  `composite_cell(tables, row_id, col_name, fallback = null)` —
  patch-stack reads; see
  [Composite Tables](composite-tables.md).

## Static helpers (DatumTable)

`default_for(type, options)`, `coerce(value, column)`,
`cell_issue(column, value)`, `parse_type_spec(spec)`,
`type_spec(column)`, `element_type_of(column)`,
`inner_type_of(column)`, `element_column(column)`,
`struct_fields_of(column)`, `ref_table_of(column)`,
`load_ref_table(column)`, `format_random_range(v)`,
`parse_random_range(text)`, `roll_random_range(v, rng)`,
`sample_curve_cell(cell, x)`, `curve_cell_easing(cell)`,
`sample_gradient_cell(cell, t)`, `curve_easing_name(easing)`,
`value_to_text(v)`,
`decode_import_bytes(bytes)` (the import text decoder:
UTF-8/16/32 and Windows encodings, named in its report).

## Datum (path-based wrappers)

`Datum` caches one table per path. `table(path)` returns
the cached `DatumTable` (or `null`); `reload_table(path)` drops the
cache entry and loads again; `clear_cache()` drops all entries;
`save_table(path)` writes the cached table back to its file
(`""` = saved, else why not).

Nearly every `DatumTable` call above also exists as
`Datum.<name>(path, …)` on the cached table, including:

- Reads: `row`, `rows`, `row_ids`, `has_row`, `cell`,
  `find_rows`, `find_first`, `count_rows`, `query_rows`,
  `compile_query`, `row_matches_query`, `sorted_rows`,
  `filter_rows`, `array_value`, `resource_value`, `has_element`,
  `resolve_ref`, `ref_ids`, `column_names`, `get_column`,
  `has_column`, `categories`, `column_category`,
  `columns_in_category`, `row_count`, `column_count`.
- Validation: `validate`, `validate_all` (plus registered
  `DatumExtensions` custom validators), `validate_with`,
  `missing_translations`, `validation_report`,
  `invalid_row_ids`, and `validate_folder(folder, recursive =
  true, locales = [])` (see [Validation + CI](validation-ci.md)).
- Analysis: `column_stats`, `group_stats`, `group_rows`,
  `pivot_rows`, `numeric_distribution`, `pick_random`,
  `curve_row`, `interpolate`,
  `curve_lookup`, `sample_curve`, `roll_range`,
  `sample_curve_value`, `sample_gradient_value`.
- Cell helpers without a path: `sample_curve_cell(cell, x)`,
  `curve_cell_easing(cell)`, `sample_gradient_cell(cell, t)`.
- Mutations (on the cached table, never saved for you):
  `set_cell`, `add_row`, `remove_row`, `remove_rows`,
  `rename_row`, `rename_row_everywhere`, `duplicate_row`,
  `duplicate_rows`, `move_row`, `sort_rows_by`,
  `append_element`, `set_element`, `remove_element`,
  `move_element`, `add_column`, `rename_column`, `move_column`,
  `remove_column`, `change_column_type`, `set_column_category`,
  `fill_column`, `set_cells`, `adjust_numeric`, `apply_formula`,
  `find_replace_cells`, `duplicate_table`.
- Editor metadata: `editor_meta(path)`, `get_editor_meta`,
  `set_editor_meta`, `erase_editor_meta`.
- Schema migration: `schema_snapshot(path)`,
  `migration_plan(path, target, options = {})`,
  `apply_migration(path, target, options = {})` — target may
  be a path, a `DatumTable`, or a schema Array.
- Import/export: `merge_csv`, `merge_json`, `merge_table`
  (source may be a path or a `DatumTable`), `diff_table` (other
  may be a path or a `DatumTable`), `to_csv`, `to_json`,
  `to_csv_report`, `to_json_report`, `google_sheet_csv_url`,
  `merge_google_sheet_csv_text`.
- Display aliases, localization, binary: `column_display_name`,
  `column_display_alias`, `column_display_names`,
  `column_for_display_name`, `set_column_display_name`,
  `translation_key`, `to_translations`,
  `register_translations`, `unregister_translations`,
  `save_translations`, `localized_cell`, `load_binary`,
  `save_binary` — see the
  sections above. Paths may be `.tres`, `.res` or `.datum`
  everywhere in this list.
- Composites: `composite_row(sources, row_id)`,
  `composite_rows(sources)`, `composite_row_ids(sources)`,
  `composite_cell(sources, row_id, col_name,
  fallback = null)` — composite sources may be paths or
  `DatumTable` objects.

## DatumRowRef

```gdscript
@export var weapon: DatumRowRef   # pick table, then row, in the Inspector

var row = weapon.resolve()            # Dictionary, {} if unset/missing
var dmg = weapon.value("damage", 0)   # one cell, with fallback
if weapon.is_valid(): pass            # table set and row exists
```

Properties: `table: DatumTable`, `row_id: String`. The Inspector picker lists up to 500 rows (filter to narrow),
marks a row id that no longer exists, and has an
**Edit table in Datum** button.
