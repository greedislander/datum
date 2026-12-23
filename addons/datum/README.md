# Datum for Godot

Datum is a spreadsheet editor for game data, inside Godot.
Make tables for weapons, enemies, items, levels and the like.
Each column has a type, so a bad value is refused while you
type it. Your code then reads a row in one line.

If your game data lives in spreadsheets or big dictionaries,
Datum lets you check, search and balance it without leaving
Godot.

## Requirements

- Godot **4.6, 4.7.2 or 4.8** (stable), tested.
  Other patch versions were not tested.
- **Godot 4.5 and older are not supported.** It will not load there.
- Tested on Windows, and developed partly on Linux.
  I haven't tried it on macOS.
- Pure GDScript, no dependencies.
  The optional C# wrapper needs a .NET (Mono) Godot build.

## Install

1. Copy `addons/datum` into your project.
   It must sit at `res://addons/datum/`.
2. Enable **Datum** in Project Settings → Plugins.
   A **Datum** tab appears at the top of the editor.
3. If you copied the folder while the editor was open,
   restart the editor once so it scans the new scripts.
4. Keep `addons/datum/` in your project when you export.
   The runtime classes live there.

## Start in five minutes

1. Open the **Datum** tab. You land on **Project Tables**,
   the list of your tables.
2. Click **+ New Table…**. Name it `Weapons`.
   Add one starting column: `damage`, type `int`. Click Create.
3. Click **+ Add Row**.
   Set the row id to `sword`. Set `damage` to `12`.
   The first column, **id (Row Name)**, is the key.
   Code looks rows up by it. Ids are unique.
4. Save with Ctrl+S, as `res://data/weapons.tres`.
   Tables are plain `.tres` resources.
   They diff and merge in version control like any resource.
5. Read it in code:

```gdscript
var sword = Datum.row("res://data/weapons.tres", "sword")
print(sword.damage)  # 12
```

Optional: **Edit ▾ → Generate Row Class (.gd)…** writes a
typed class for the table, with an `Id` enum of the row ids.
A wrong id then fails to compile instead of reading empty:

```gdscript
var table := Datum.table("res://data/weapons.tres")
var sword: WeaponsRow = WeaponsRow.from_id(table, WeaponsRow.Id.SWORD)
print(sword.damage)  # 12
```

Add more columns, then regenerate the class to get them.

## What it does

- **Typed columns.** string, int, float, bool, enum, color,
  vectors, stringname, random_range, texture/scene/resource,
  ref (a row id in another table), struct, curve, gradient
  and arrays. Columns can have rules: required, min/max,
  pattern, unique and more. They can have categories, and a
  display name in any language over the code-safe name.
- **Validation.** A bad cell edit is refused, with the reason.
  The old value stays. **Validate** lists every problem cell.
- **Import and export.** CSV, JSON and XLSX round-trips.
  Files from other tools import too, such as an Unreal
  DataTable export or a plain spreadsheet CSV.
  Merge a file back by row id, with a diff preview first.
  A public Google Sheet can merge the same way.
  That fetch, only when you ask for it, is Datum's only
  network request. Private sheets are not supported.
  Any loss on export is named in the export report.
- **Balance tools.** Search and filters, bulk edits and
  formulas, statistics, curve preview, pivot tables,
  a relationship graph for ref columns, and conditional
  formatting.
- **Code.** One-line reads, a query builder, generated typed
  row classes, an Inspector row picker, composite tables,
  schema migration, folder validation for CI, an extension
  API, localization export, and a checksummed `.datum`
  binary format for shipping.
- **Editor.** It follows your Godot theme, dark and light.
  **Project Tables** lists your tables, searchable and
  sortable. Right-click a table there to open, reveal,
  copy its path or delete it.
  **? Help** tours the workflow inside the editor.
- **Project tools.** Composite Studio stacks patch layers over
  a base table. Audit Center finds broken refs and schema
  problems. Build profiles write `.datum` files, headless too.
- **Safety.** Saving asks first if the file changed on disk,
  and unsaved edits get a recovery copy.
- **Translations.** Godot translation CSV and gettext PO/POT.

## Documentation

Start with [docs/getting-started.md](docs/getting-started.md).
The other guides are under `docs/`.
Once installed, they sit inside `addons/datum/`.

## Limitations

- Datum manages data. It edits, checks, imports, exports and
  serves table data to your code.
  How your game uses that data is your code.
- macOS is untested. See Requirements.
- Resource and ref cells store paths and ids.
  They do not embed the resource or the other row.
- Arrays and structs nest one extra level, no deeper.
  `array(curve)`, `array(gradient)` and `array(random_range)`
  are refused.
- Column names must be valid identifiers and cannot be `id`.
  Any-text names go in the display name instead.
- XLSX carries no charts or macros.
  Formula cells import as their last calculated value.
- The `.datum` checksum catches file corruption.
  It is not encryption or signing.
- Plain CSV carries only the types from its header.
  Use the schema-line CSV, JSON or XLSX to keep every rule.

## Contributing

Bug reports and pull requests are welcome. For a bug, please
include your Godot version, your OS and the steps to
reproduce it. Run the tests in `tests/` before a pull request.

## License

[MIT](LICENSE) © 2026 greedislander
