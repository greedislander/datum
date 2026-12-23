# Extension API

`DatumExtensions` (`addons/datum/datum_extension.gd`) is where
your own code plugs custom **validators**, **exporters**,
**importers**, **Analyze actions** and **cell editors** into
Datum, without forking the addon. The same registrations work
in the editor, in a running game and in headless CI.

Registration is process state. It is never written into
table files. Register from your plugin's `_enter_tree()` and
unregister in `_exit_tree()`, or from an autoload's `_ready()`
for runtime-only extensions.
One exception: in a `--script` CI runner, register in
`_initialize()`, or call `DatumExtensions.clear_all()` before
`quit()`. Registering in a `SceneTree` script's `_init()`,
before the main loop exists, cannot hook shutdown.
Names and descriptions show in menus, so control or invisible
characters in either are refused by name.

Every registered Callable takes **exactly one argument**. Extra
state goes in a lambda capture or a bound argument
(`mine.bind(extra)` leaves one remaining argument, which is
accepted); a Callable with defaulted extra parameters is
refused — wrap it: `func(table): return mine(table)`.

Where a hook returns a report Dictionary (`{ok, error, ...}`),
`ok` must be a bool and `error` a String. Anything else is
refused by name in the run report. Return `ok: false` with
the error, or `ok: true` with `error: ""`.

## Validators

A validator receives the table and returns an Array of issues:
Strings, or Dictionaries `{message, row?, column?, severity?}`
(`text` / `error` and `row_id` / `id` are accepted as aliases;
`row` / `column` must be Strings when present, and `severity`
is normalised to trimmed lowercase).
`[]` means no issues. A bare String or Dictionary is accepted
as a single issue.

```gdscript
var reg = DatumExtensions.register_validator("no-free-epics",
    func(table):
        var issues = []
        for row in DatumQuery.from_table(table) \
                .where("rarity", "=", "epic") \
                .where("price", "<=", 0).all():
            issues.append({"message": "epic is free",
                "row": row.id, "column": "price"})
        return issues,
    "Epics must cost something")
if not reg.ok:
    push_error(reg.error)

var report = DatumExtensions.run_validators(table)
if not report.ok:
    for message in report.messages:   # "[no-free-epics] epic is free"
        print(message)
```

`run_validators(table)` runs every validator in registration
order and aggregates:

| Field | Meaning |
|---|---|
| `ok` | `true` only when no issues and no validator failed |
| `error` | Why the run itself was refused (e.g. null table), else `""` |
| `issues` | Normalised `{validator, message, row, column, severity, ...}` dicts |
| `messages` | The same findings as `"[name] message"` strings, ready to append to `table.validate()` output |
| `errors` | `[{validator, error}]` — validators that returned the wrong type |
| `validators_run` | Names, in the order they ran |
| `issue_count` | Total findings (the kept `issues`/`messages`/`errors` lists cap at 200 plus a summary, like `validate()`) |

A validator that returns the wrong type, including `null`,
is named in `errors` and does not stop the others.
Return `[]` for "ok", never `null`.
An issue with an empty message is named in `errors` too.
`run_validator(name, table)` runs one validator with the
same report shape. With none registered, the report is ok
with zero issues.

## Exporters and importers

An exporter claims a file extension and turns a table into
file content; an importer claims an extension and turns file
text back into a table. Extensions normalise (`.YAML` and
`yaml` are the same claim; compound `tar.gz` works). One
exporter and one importer may share an extension; two
exporters (or two importers) may not.

```gdscript
DatumExtensions.register_exporter("YAML list", ".yaml",
    func(table):
        var lines = []
        for row in table.all_rows():
            lines.append("- id: %s\n  damage: %s" % [row.id, row.damage])
        return "\n".join(lines) + "\n")

var written = DatumExtensions.export_to_file("YAML list", table,
    "user://exports/weapons.yaml")   # parent folders are created
if not written.ok:
    push_error(written.error)
```

Exporter Callables return a String, a `PackedByteArray`, or
`{ok, error, content}` / `{ok, error, bytes}`.
`run_exporter(name, table)` returns
`{ok, error, name, extension, content, bytes}`.
`export_to_file(name, table, path)` also writes the file.
The write is atomic. A path whose extension does not match
the exporter's claim is refused, as is a path that climbs
above `res://`. Absolute and `user://` paths stay allowed.

```gdscript
DatumExtensions.register_importer("YAML list", "yaml",
    func(text):
        var table = DatumTable.new()
        table.table_name = "Imported"
        table.add_column("name", "string")
        table.add_row("only", {"name": text.strip_edges()})
        return table)

var imported = DatumExtensions.import_from_file("YAML list",
    "user://exports/weapons.yaml")
if imported.ok:
    var table = imported.table
```

Importer Callables receive the file **text** and return a
`DatumTable` or `{ok, error, table}`.
`run_importer(name, text)` returns
`{ok, error, name, extension, table, issues}`.
The returned table is validated. A table `validate()` rejects
comes back `ok: false` with the issues named, and the table
is still handed back as a draft to fix.
`import_from_file(name, path)` reads the file first. It
refuses on extension mismatch, a missing file, or a path
climbing above `res://`. Text formats only: a binary importer
can read the file itself from a path passed as the text.

## Analyze actions

An Analyze action receives the table and returns a String
report, or `{ok, error, report}` (`text` is accepted for
`report`). The report is copyable in the editor and
printable in CI.

```gdscript
DatumExtensions.register_analyze_action("Damage summary",
    func(table):
        var agg: Dictionary = DatumQuery.from_table(table).aggregate(
            {"count": "count", "avg": ["avg", "damage"]})
        return "%d weapons, average damage %.1f" % [agg.count, agg.avg])

var analysis = DatumExtensions.run_analyze_action("Damage summary", table)
if analysis.ok:
    print(analysis.report)

var all = DatumExtensions.run_all_analyze_actions(table)
# all.reports: [{name, ok, error, report}, ...] — one failing
# action does not stop the others; all.ok needs every one ok.
```

## Cell editors

A cell editor replaces the built-in control for a column's
cells in **both** the grid and the Row Editor — scalar, array
and composite (struct / curve / gradient) columns alike. It
owns the whole column cell; array elements and struct fields
inside a cell keep their built-in editors unless your editor
replaces the whole cell.

Register by column **type** for a type-wide editor, or with a
**predicate** `Callable(column) -> bool` for a column-specific
one (match on `column.name`, `category`, rules…; the column
handed over is a copy). Predicate matches win over type
matches; within each kind the first registered wins, so
unregister to replace an editor. The factory receives one
context Dictionary and returns a fresh, unparented `Control`
(or `{ok, error, control}`).

```gdscript
# A slider for every int column named like a percentage.
var reg = DatumExtensions.register_cell_editor("percent-slider",
    func(column):
        return column.type == "int" \
            and str(column.name).ends_with("_pct"),
    func(ctx):
        var slider := HSlider.new()
        slider.min_value = 0
        slider.max_value = 100
        slider.step = 1
        slider.value = int(ctx.value)
        slider.custom_minimum_size = Vector2(140, 26)
        # Push: commit on release. ctx.commit validates like a
        # built-in edit and returns false when refused.
        slider.drag_ended.connect(func(_changed):
            ctx.commit.call(int(slider.value)))
        return slider,
    "Slider for *_pct int columns")
if not reg.ok:
    push_error(reg.error)
```

Build from plain Godot controls and let the editor theme
style them. Do not hardcode colors.
`ctx.in_panel` tells the compact grid (`false`) from the
Row Editor (`true`), so one factory can return a different
control for each. Returning `{ok: false, error: ""}` declines
that cell: the next candidate, else the built-in editor, is
used. `{ok: false, error: "reason"}` is a named failure.

### Context

| Field | Meaning |
|---|---|
| `name` | This editor's registered name |
| `table` | The live `DatumTable` (read it; edit only via `commit`) |
| `row_id`, `row` | Row id, and the row as a Dictionary copy |
| `column`, `column_name`, `type` | Column schema copy, its name and type |
| `value` | Current cell value (a copy for arrays/dicts) |
| `in_panel` | `true` in the Row Editor, `false` in the grid |
| `locked` | Workspace is locked (view-only) |
| `commit` | `Callable(value) -> bool`, see below |
| `cancel` | `Callable() -> bool`, see below |

Do not store the context beyond the control's life. After
the cell is rebuilt, `commit` / `cancel` from a stale context
are refused by name and change nothing. They are also refused
while the factory is still building the control. Commit from
user interaction, not from the factory. Build the control
complete, with all child widgets, before returning it.

### Commit, cancel, validation, Undo

`ctx.commit(value)` is the one edit entry point, identical in effect
to typing in a built-in cell:

- The value is coerced and checked against the column rules
  (required, min/max, pattern, enum options, …) **before**
  anything is stored. A refusal returns `false`, names the
  reason in the status bar, and keeps your control alive so
  the user can fix the value. `unique_rows` and the workspace
  lock refuse the same way.
- A successful commit is one Undo step (Ctrl+Z reverts it),
  marks the table dirty, logs history, and syncs the other
  surface. Committing the already-stored value is a no-op —
  no empty Undo step.
- Committing `null` is refused by name. Clear a cell with
  the type's empty value (`""`, `0`, `[]`...).

`ctx.cancel()` discards back to the stored value: through
your `set_cell_value()` when present, else by rebuilding the
cell. Esc does the same when there is an uncommitted pull
value (below); on a clean cell Esc keeps its usual
selection/search-clearing meaning.

### Pull protocol and signals

Instead of (or as well as) pushing through `ctx.commit`, the
returned Control may define:

- `get_cell_value() -> Variant` — read on Enter, when focus
  leaves the control, and before refresh/undo/save, but only
  committed when it differs from the value the control was
  built or last synced with. Enter then moves down (grid) /
  to the next property (Row Editor) like a text cell;
  Shift+Enter moves up. Returning `null` is named and never
  committed.
- `set_cell_value(value)` — called on cancel, when the other
  surface commits the same cell, and to normalise your
  control to the coerced stored value after your own commit.
  Without it, a push-only control's counterpart catches up on
  the next rebuild.
- Signals `cell_value_committed(value)` and
  `cell_edit_cancelled()` — honoured when defined with exactly
  those arities, as aliases for `ctx.commit` / `ctx.cancel`.

Grid keyboard flow applies inside your control, like every
other cell: Tab moves cell to cell, arrows navigate, and
Ctrl+Enter adds a row. Give the control a focusable widget
and a sensible `custom_minimum_size`. While the workspace is
locked, editable widgets are disabled like the built-ins,
`ctx.locked` is `true`, and commits refuse.

### When an editor fails

A predicate returning a non-bool, a factory returning a
non-Control or an already-parented Control, or either one
script-erroring does not break the grid. That editor is
skipped, the next candidate or the built-in editor is used,
and the failure is named in the status bar.
**Analyze → Extension actions** lists every registered cell
editor with its matcher.

Programmatic actions, for your own tooling:
`cell_editor_candidates(column)` returns matching names in
precedence order plus predicate `errors`;
`cell_editor_for(column)` the winner;
`create_cell_editor(column, context)` matches and invokes
candidates until one produces a Control;
`create_cell_editor_named(name, context)` invokes one.
`cell_editor_generation()` changes whenever the registry
does, for cache invalidation.

## Registration rules and listing

Every `register_*` returns `{ok, error, name, kind, extension}`.
Registration is refused — nothing is stored — with the reason
named in `error` when:

- the name is blank, padded, over 128 characters, or contains
  line breaks / control characters;
- the name is already registered in that kind (names are
  case-sensitive; a validator and an exporter may share a
  name), or differs from a registered name only by unicode
  composition (café precomposed vs decomposed — the two
  look identical in every menu);
- an exporter/importer extension is malformed or already
  claimed in that kind;
- a cell editor's matcher is neither a known column type
  String nor a predicate Callable, or its predicate/factory
  Callable is invalid or does not take exactly one argument;
- the Callable is invalid or does not take exactly one
  argument.

```gdscript
DatumExtensions.list_validators()       # [{name, kind, extension, description}]
DatumExtensions.list_exporters()
DatumExtensions.list_importers()
DatumExtensions.list_analyze_actions()
DatumExtensions.list_cell_editors()     # + {matcher_kind, type}
DatumExtensions.list_all()              # all five, keyed by kind
DatumExtensions.validator_names()       # registration order
DatumExtensions.exporter_names()
DatumExtensions.importer_names()
DatumExtensions.analyze_action_names()
DatumExtensions.cell_editor_names()
DatumExtensions.has_validator("no-free-epics")
DatumExtensions.has_exporter("YAML list")
DatumExtensions.has_importer("YAML list")
DatumExtensions.has_analyze_action("Damage summary")
DatumExtensions.has_cell_editor("percent-slider")
DatumExtensions.validator_info("no-free-epics")  # {} when unknown
DatumExtensions.exporter_info("YAML list")
DatumExtensions.importer_info("YAML list")
DatumExtensions.analyze_action_info("Damage summary")
DatumExtensions.cell_editor_info("percent-slider")
DatumExtensions.exporter_for_extension(".yaml")   # the claimant, or {}
DatumExtensions.importer_for_extension("yaml")
DatumExtensions.counts()                # {validators, exporters, ..., cell_editors}
DatumExtensions.get_validator("no-free-epics")    # the Callable itself
DatumExtensions.get_exporter("YAML list")
DatumExtensions.get_importer("YAML list")
DatumExtensions.get_analyze_action("Damage summary")
DatumExtensions.get_cell_editor("percent-slider") # the factory Callable
```

Prefer the `run_*()` actions over calling a fetched Callable
yourself: they normalise return values and name failures
instead of propagating them.

`unregister_validator(name)` / `unregister_exporter(name)` /
`unregister_importer(name)` / `unregister_analyze_action(name)`
/ `unregister_cell_editor(name)` remove one registration
(`{ok, error, ...}`; unknown names are refused by name), after
which the name and extension can be registered again.
`clear_all()` removes everything and returns
`{ok, error, removed}`. It also wipes other code's
registrations, so production code should unregister its own. `clear_validators()` / `clear_exporters()`
/ `clear_importers()` / `clear_analyze_actions()` /
`clear_cell_editors()` clear one kind.

Passing a null or non-`DatumTable` table to any `run_*()`
action is refused by name in `error`.
