<div align="center">

# Datum for Godot

**A spreadsheet editor for game data, inside Godot.**

[![Godot 4.6+](https://img.shields.io/badge/Godot-4.6%2B-478CBF?logo=godotengine&logoColor=white)](https://godotengine.org)
[![Tests](https://github.com/greedislander/datum/actions/workflows/tests.yml/badge.svg)](https://github.com/greedislander/datum/actions/workflows/tests.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Release](https://img.shields.io/github/v/release/greedislander/datum)](https://github.com/greedislander/datum/releases)

![Editing a weapons table in Datum](docs/images/editor.png)

</div>

I kept scattering my game data everywhere: weapons in one place, enemies in
another, loot in a text file somewhere. Datum puts those tables inside Godot,
where the game already is.

Each column has a type and rules, so a bad value is refused while you type it
instead of crashing your game later. Tables are plain `.tres` resources, and
reading a row in code takes one line.

## Features

- **Typed tables** for weapons, enemies, items, levels, dialogue and more.
  Strings, numbers, enums, textures, scenes, references to other tables,
  arrays, curves and more.
- **Validation while you type.** Required fields, ranges, patterns, unique
  values and broken references are caught in the editor.
- **Project Tables** lists every table in your project, searchable and
  sortable, so data does not get lost in folders.
- **Import and export** CSV, JSON and XLSX, with merge-by-id and a diff
  preview before anything changes.
- **Balance tools:** search, filters, bulk edits, formulas, statistics,
  pivot tables and a relationship graph.
- **Composite Studio** stacks patch layers over a base table, for difficulty
  modes, DLC or mods, without copying the whole table.
- **Audit Center** checks the whole project for broken references, missing
  resources and schema problems.
- **Build profiles** write compact `.datum` files for shipping, from the
  editor or headless in CI.
- **Translations** export and import Godot translation CSV and gettext
  PO/POT files.
- Follows your Godot theme, dark or light. Pure GDScript, no dependencies.

## Screenshots

### All your tables in one place

![Project Tables](docs/images/project-tables.png)

### Patch layers over a base table

![Composite Studio](docs/images/composite-studio.png)

## Requirements

- Godot **4.6, 4.7.2 or 4.8** (stable). Godot 4.5 and older are not supported.
- Tested on Windows and Linux. macOS is untested.
- The optional C# wrapper needs a .NET (Mono) Godot build.

## Installation

1. Download the latest release, or copy `addons/datum` from this repository
   into your project at `res://addons/datum/`.
2. Enable **Datum** in **Project Settings → Plugins**.
3. Open the **Datum** tab at the top of the editor.

Keep `addons/datum/` in your project when you export. The runtime classes
live there.

## Quick start

1. Open the **Datum** tab and click **+ New Table…**
2. Name it `Weapons` and add a `damage` column of type `int`.
3. Click **+ Add Row**, set the id to `sword` and `damage` to `12`.
4. Save with **Ctrl+S** as `res://data/weapons.tres`.
5. Read it in code:

```gdscript
var sword = Datum.row("res://data/weapons.tres", "sword")
print(sword.damage)  # 12
```

Want compile-time safety? **Edit ▾ → Generate Row Class** writes a typed
class with an `Id` enum, so a wrong id fails to compile instead of reading
empty.

## Documentation

Start with [Getting started](addons/datum/docs/getting-started.md).
The other guides live in [`addons/datum/docs/`](addons/datum/docs/).

## Contributing

Bug reports, ideas and pull requests are welcome.
See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE) © 2026 greedislander
