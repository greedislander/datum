@tool
class_name DatumCompositeStudio
extends RefCounted
## Composite Studio: browse, edit, compare and bake the
## composite a DatumCompositeDefinition describes.
##
## The plain composite lookup (DatumTable.composite_row and
## the Datum forms, docs/composite-tables.md) stays the
## read path for a bare stack of tables; this class does
## not reimplement it. It adds what a studio needs on top:
## a saved recipe (base + ordered patch layers), provenance
## for every cell (which layer the value came from), inline
## overrides and tombstones held in the definition, editing
## a patch table sparsely in place, layer/schema comparison
## (through DatumTable.diff_table), and baking the result
## to a real DatumTable (.tres/.res/.datum).
##
## Semantics match the plain composite wherever they overlap
## (a test pins studio rows against composite_row): later
## layers override per stored cell only, a column nobody
## stores reads as its default from the latest layer
## defining it, row/column keys are case-insensitive with
## the first spelling kept, row order is first-appearance,
## unknown stored keys ride along, and sources are
## all-or-nothing — a missing base or enabled patch file
## fails the whole resolve instead of silently dropping a
## layer. On top of that: a row tombstone hides the row and
## everything stored for it below until a later layer stores
## the row again (it then starts fresh, keeping its original
## position); a cell tombstone masks the cells below it so
## the cell reads as its schema default; inline overrides
## apply after their layer's patch table.
##
## Layer numbering: 0 = base, 1..n = patch layers.
##   var studio := DatumCompositeStudio.new(definition)
##   var view := studio.resolve()   # rows + per-cell sources
##   studio.set_override(2, "axe", "damage", 20)
##   studio.tombstone_row(2, "old_wand")
##   var delta := studio.layer_delta(2)  # what layer 2 changes
##   studio.bake_to_file("res://data/weapons_baked.datum")

signal changed

var definition: DatumCompositeDefinition


func _init(p_definition: DatumCompositeDefinition = null) -> void:
	definition = p_definition if p_definition \
		else DatumCompositeDefinition.new()


## One-call studio over a base path and ordered patch paths.
static func from_paths(base_path: String, patch_paths: Array,
		composite_name: String = "Composite") \
		-> DatumCompositeStudio:
	var def := DatumCompositeDefinition.new()
	def.composite_name = composite_name
	def.base_path = base_path
	for path in patch_paths:
		def.add_patch_layer(str(path))
	return DatumCompositeStudio.new(def)


func set_definition(p_definition: DatumCompositeDefinition) -> void:
	definition = p_definition if p_definition \
		else DatumCompositeDefinition.new()
	changed.emit()


# --- Layer stack -------------------------------------------------

## One report per layer, base first:
## {index, name, path, kind ("base"/"patch"/"inline"),
##  enabled, loaded, table_name, row_count, column_count,
##  override_rows, tombstones, cell_tombstones, error}.
## A disabled layer is reported but never loaded.
func layer_reports() -> Array:
	var out: Array = []
	for index in definition.total_layer_count():
		var layer := definition.layer_at(index)
		var path := str(layer.path)
		var kind := "base" if index == 0 \
			else ("patch" if path != "" else "inline")
		var report := {"index": index, "name": str(layer.name),
			"path": path, "kind": kind,
			"enabled": bool(layer.enabled), "loaded": false,
			"table_name": "", "row_count": 0, "column_count": 0,
			"override_rows": (layer.overrides as Dictionary).size(),
			"tombstones": (layer.tombstones as Array).size(),
			"cell_tombstones":
				(layer.cell_tombstones as Dictionary).size(),
			"error": ""}
		if bool(layer.enabled) and path != "":
			var table := Datum.table(path)
			if table:
				report["loaded"] = true
				report["table_name"] = table.table_name
				report["row_count"] = table.row_count()
				report["column_count"] = table.column_count()
			else:
				report["error"] = "No such table: " + path
		out.append(report)
	return out


## The file stack alone (base + enabled patch tables), for
## the plain DatumTable.composite_* reads. Inline overrides
## and tombstones are NOT in this stack — resolve() is the
## full picture. [] when any source fails to load, matching
## the plain composite's all-or-nothing rule.
func source_tables() -> Array:
	var loaded := _entries()
	if not bool(loaded.ok):
		return []
	var out: Array = []
	for entry in loaded.entries:
		if entry.table is DatumTable:
			out.append(entry.table)
	return out


func add_patch_layer(path: String,
		layer_name: String = "") -> int:
	var index := definition.add_patch_layer(path, layer_name)
	changed.emit()
	return index


func add_inline_layer(layer_name: String = "Overrides") -> int:
	var index := definition.add_inline_layer(layer_name)
	changed.emit()
	return index


func remove_layer(index: int) -> String:
	var err := definition.remove_layer(index)
	if err == "":
		changed.emit()
	return err


func move_layer_to(index: int, new_index: int) -> String:
	var err := definition.move_layer_to(index, new_index)
	if err == "":
		changed.emit()
	return err


func set_layer_enabled(index: int, enabled: bool) -> String:
	var err := definition.set_layer_enabled(index, enabled)
	if err == "":
		changed.emit()
	return err


# --- Resolve: browsable result with provenance -------------------

## The composite as the stack sees it:
## {ok, error, issues, columns, schema_columns,
##  unknown_columns, schema, rows, row_ids, tombstoned,
##  source_counts, layers}
## rows: [{id, values, sources, row_source}] in
## first-appearance order; values is the composite row
## (schema cells always present, unknown stored keys when
## stored); sources[column] says where the value came from:
## {layer_index, layer_name, path, kind, stored} with kind
## "base"/"patch"/"inline" for a stored cell, "default"
## (layer = latest defining it) or "tombstone".
## tombstoned: [{id, layer_index, layer_name}] for rows a
## tombstone currently hides. upto_layer resolves only the
## stack up to that layer (0 = base alone); -1 = whole stack.
func resolve(upto_layer: int = -1) -> Dictionary:
	var loaded := _entries(upto_layer)
	if not bool(loaded.ok):
		return {"ok": false, "error": str(loaded.error),
			"issues": loaded.issues, "columns": [],
			"schema_columns": [], "unknown_columns": [],
			"schema": [], "rows": [], "row_ids": [],
			"tombstoned": [], "source_counts": {},
			"layers": layer_reports()}
	var view := _resolve_entries(loaded.entries)
	view["layers"] = layer_reports()
	return view


## Composite row ids in first-appearance order, tombstoned
## rows excluded. [] when the stack does not load.
func row_ids() -> Array:
	return resolve().row_ids


## Every composite row as a plain Dictionary (id + cells),
## like DatumTable.composite_rows. [] on a broken stack.
func rows() -> Array:
	var out: Array = []
	for row in resolve().rows:
		var values: Dictionary = (row.values as Dictionary).duplicate()
		values["id"] = row.id
		out.append(values)
	return out


## One composite row (id + cells), {} when absent,
## tombstoned, or the stack does not load.
func get_row(row_id: String) -> Dictionary:
	var found := _find_row(resolve(), row_id)
	if found.is_empty():
		return {}
	var values: Dictionary = (found.values as Dictionary).duplicate()
	values["id"] = found.id
	return values


func has_row(row_id: String) -> bool:
	return not _find_row(resolve(), row_id).is_empty()


## True when a tombstone currently hides this row.
func is_tombstoned(row_id: String) -> bool:
	var want := DatumText._identity_key(row_id)
	for stone in resolve().tombstoned:
		if DatumText._identity_key(str(stone.id)) == want:
			return true
	return false


## One composite cell, or fallback when the row/column is
## absent (or the stack does not load).
func cell(row_id: String, col_name: String,
		fallback: Variant = null) -> Variant:
	var found := _find_row(resolve(), row_id)
	if found.is_empty():
		return fallback
	if DatumText._identity_key(col_name) == "id":
		return found.id
	var key := DatumCompositeDefinition._ci_key(
		found.values, col_name)
	return found.values[key] if key != "" else fallback


## Where one cell's value came from (the sources shape in
## resolve()), {} when the row/column is absent.
func cell_source(row_id: String, col_name: String) -> Dictionary:
	var found := _find_row(resolve(), row_id)
	if found.is_empty():
		return {}
	var key := DatumCompositeDefinition._ci_key(
		found.sources, col_name)
	return (found.sources[key] as Dictionary).duplicate() \
		if key != "" else {}


## Union schema column names (first spelling, first-
## appearance order). Unknown stored keys are not schema;
## resolve() lists them separately.
func column_names() -> Array:
	return resolve().schema_columns


## Union schema as column Dictionaries (deep copies): the
## latest layer defining a column wins its definition, the
## first spelling wins its name — the schema bake() writes.
func schema() -> Array:
	return resolve().schema


# --- Editing -----------------------------------------------------

## Set an inline override cell in a patch layer, held in
## the definition (the patch file is not touched). The
## value is coerced against the union schema when the
## column is known, and refused when it cannot coerce,
## like DatumTable.set_cell; an unknown column is stored
## raw and named by validate(). Creates the row when no
## layer has it yet. Returns {ok, error, value}.
func set_override(index: int, row_id: String,
		col_name: String, value: Variant) -> Dictionary:
	var out := {"ok": false, "error": "", "value": null}
	if index < 1 or index > definition.patch_layer_count():
		out["error"] = "No patch layer %d" % index
		return out
	var stored: Variant = value
	var col := _union_column(col_name)
	if not col.is_empty():
		var res := DatumTable.coerce(value, col)
		if not bool(res.ok):
			out["error"] = "%s: %s" % [col_name, str(res.error)]
			return out
		stored = res.value
	var err := definition.set_inline_override(
		index, row_id, col_name, stored)
	if err != "":
		out["error"] = err
		return out
	out["ok"] = true
	out["value"] = DatumTable._deep_copy_exact(stored)
	changed.emit()
	return out


## Remove one override from a patch layer: the inline
## override when the layer holds one, otherwise the cell
## the layer's patch table stores (clear_cell, so the cell
## below stands again; a patch row left storing nothing
## for a row no lower layer has is removed with it, or it
## would linger as a phantom row of defaults). The patch
## file is saved unless save_patch is false.
## Returns {ok, error, removed, removed_from, removed_row,
## saved} with removed_from "inline"/"patch_table"/"".
func remove_override(index: int, row_id: String,
		col_name: String, save_patch: bool = true) -> Dictionary:
	var out := {"ok": true, "error": "", "removed": false,
		"removed_from": "", "removed_row": false,
		"saved": false}
	if index < 1 or index > definition.patch_layer_count():
		out["ok"] = false
		out["error"] = "No patch layer %d" % index
		return out
	if definition.remove_inline_override(index, row_id, col_name):
		out["removed"] = true
		out["removed_from"] = "inline"
		changed.emit()
		return out
	var layer := definition.layer_at(index)
	var path := str(layer.path)
	if path == "":
		return out
	var table := Datum.table(path)
	if not table:
		out["ok"] = false
		out["error"] = "No such table: " + path
		return out
	var row_spelling := _ci_spelling(table.row_ids(), row_id)
	var col_spelling := _ci_spelling(table.column_names(), col_name)
	if row_spelling == "" or col_spelling == "" \
			or not table.has_stored_cell(row_spelling, col_spelling):
		return out
	var err := table.clear_cell(row_spelling, col_spelling)
	if err != "":
		out["ok"] = false
		out["error"] = err
		return out
	out["removed"] = true
	out["removed_from"] = "patch_table"
	if _stored_cells(table, row_spelling).is_empty() \
			and not _row_below(index, row_id):
		if table.remove_row(row_spelling) == "":
			out["removed_row"] = true
	if save_patch:
		err = table.save_table_file(path)
		if err != "":
			out["ok"] = false
			out["error"] = "Override removed in memory, but " \
				+ "saving the patch table failed: " + err
			changed.emit()
			return out
		out["saved"] = true
	changed.emit()
	return out


## Edit a cell inside a layer's patch table itself, sparsely:
## a new patch row stores only this cell (the defaults
## add_row stamps are cleared), an existing row just gains
## the stored cell. The column must exist in the patch
## table's own schema — use set_override for a column only
## the base (or a later layer) defines. The patch file is
## saved unless save_patch is false.
## Returns {ok, error, created_row, saved}.
func edit_patch_table_cell(index: int, row_id: String,
		col_name: String, value: Variant,
		save_patch: bool = true) -> Dictionary:
	var out := {"ok": false, "error": "",
		"created_row": false, "saved": false}
	if index < 1 or index > definition.patch_layer_count():
		out["error"] = "No patch layer %d" % index
		return out
	var layer := definition.layer_at(index)
	var path := str(layer.path)
	if path == "":
		out["error"] = "Layer %d (%s) has no patch table; " \
			% [index, str(layer.name)] \
			+ "use set_override for an inline layer"
		return out
	var table := Datum.table(path)
	if not table:
		out["error"] = "No such table: " + path
		return out
	var col_spelling := _ci_spelling(table.column_names(), col_name)
	if col_spelling == "":
		out["error"] = "Patch table %s has no column '%s'; " \
			% [path, col_name] \
			+ "add the column there or use set_override"
		return out
	var row_spelling := _ci_spelling(table.row_ids(), row_id)
	var err := ""
	if row_spelling == "":
		err = table.add_row(row_id, {col_spelling: value})
		if err == "":
			out["created_row"] = true
			for other in table.column_names():
				if str(other) != col_spelling:
					table.clear_cell(row_id, str(other))
	else:
		err = table.set_cell(row_spelling, col_spelling, value)
	if err != "":
		out["error"] = err
		return out
	if save_patch:
		err = table.save_table_file(path)
		if err != "":
			out["error"] = "Cell edited in memory, but saving " \
				+ "the patch table failed: " + err
			changed.emit()
			return out
		out["saved"] = true
	out["ok"] = true
	changed.emit()
	return out


## Hide a row from a patch layer down. {ok, error}.
func tombstone_row(index: int, row_id: String) -> Dictionary:
	return _edit_result(definition.add_tombstone(index, row_id))


## Bring a tombstoned row back (the layers below stand
## again). {ok, error, removed}.
func untombstone_row(index: int, row_id: String) -> Dictionary:
	var out := _edit_result("")
	out["removed"] = definition.remove_tombstone(index, row_id)
	if bool(out.removed):
		changed.emit()
	return out


## Mask one cell from a patch layer down, so it reads as
## its schema default. {ok, error}.
func tombstone_cell(index: int, row_id: String,
		col_name: String) -> Dictionary:
	return _edit_result(definition.add_cell_tombstone(
		index, row_id, col_name))


func untombstone_cell(index: int, row_id: String,
		col_name: String) -> Dictionary:
	var out := _edit_result("")
	out["removed"] = definition.remove_cell_tombstone(
		index, row_id, col_name)
	if bool(out.removed):
		changed.emit()
	return out


func _edit_result(err: String) -> Dictionary:
	if err == "":
		changed.emit()
	return {"ok": err == "", "error": err}


# --- Compare -----------------------------------------------------

## What the cumulative stack up to layer `b` changes against
## the stack up to layer `a`, through DatumTable.diff_table
## on the two baked views: added_rows are rows present by
## `b` and not by `a` (a tombstone between them reads as a
## removed row), changed_rows carry per-cell old/new.
## Returns {ok, error, from_layer, to_layer, diff} where
## diff is diff_table's own report.
func compare_layers(a: int, b: int) -> Dictionary:
	var out := {"ok": false, "error": "", "from_layer": a,
		"to_layer": b, "diff": {}}
	for index in [a, b]:
		if index < 0 or index > definition.patch_layer_count():
			out["error"] = "No layer %d" % index
			return out
	var baked_a := bake("", a)
	if not bool(baked_a.ok):
		out["error"] = str(baked_a.error)
		return out
	var baked_b := bake("", b)
	if not bool(baked_b.ok):
		out["error"] = str(baked_b.error)
		return out
	out["diff"] = (baked_a.table as DatumTable).diff_table(
		baked_b.table)
	out["ok"] = true
	return out


## Exactly what one patch layer changes: compare_layers
## against the stack below it.
func layer_delta(index: int) -> Dictionary:
	if index < 1:
		return {"ok": false,
			"error": "The base has no layer below it",
			"from_layer": index - 1, "to_layer": index,
			"diff": {}}
	return compare_layers(index - 1, index)


## Schema side of compare_layers: columns the cumulative
## union schema gains, loses, retypes or modifies between
## the two layers. (A column a patch adds shows here; an
## inline override on an unknown column does not — it is
## not schema, and validate() names it.)
func schema_diff(a: int, b: int) -> Dictionary:
	var compared := compare_layers(a, b)
	var out := {"ok": bool(compared.ok),
		"error": str(compared.error), "from_layer": a,
		"to_layer": b, "added_columns": [],
		"removed_columns": [], "retyped_columns": [],
		"modified_columns": [], "column_order_changed": false}
	if not bool(compared.ok):
		return out
	var diff: Dictionary = compared.diff
	for key in ["added_columns", "removed_columns",
			"retyped_columns", "modified_columns",
			"column_order_changed"]:
		out[key] = diff.get(key, out[key])
	return out


# --- Validate ----------------------------------------------------

## Everything wrong or dead in the stack, [] = clean: the
## definition's own shape issues, each source table's
## validate() prefixed with its layer (a patch layer's
## missing-cell issues are suppressed — sparse patch rows
## are the pattern, the cell below stands), a column defined
## with different types across layers (the plain composite
## does not reconcile those; the winning stored value is
## whatever its table stored), inline overrides on columns
## no layer defines (they ride along in resolve() and are
## dropped by bake()), and tombstones/overrides that can
## never take effect.
func validate() -> Array:
	var issues: Array = definition.validate_definition()
	var loaded := _entries()
	if not bool(loaded.ok):
		issues.append(str(loaded.error))
		return issues
	var entries: Array = loaded.entries
	for entry in entries:
		if entry.table is DatumTable:
			# A sparse patch row is the documented composite
			# pattern, so a patch layer's missing-cell issues
			# are not defects here — the cell below stands.
			# Suppress exactly the issues validate() raises
			# for cells this patch row does not store; the
			# base keeps every issue, and a stored-but-empty
			# required cell still flags.
			var sparse_ok := {}
			if int(entry.index) > 0:
				sparse_ok = _sparse_missing_issues(
					entry.table)
			for issue in (entry.table as DatumTable).validate():
				if int(sparse_ok.get(str(issue), 0)) > 0:
					sparse_ok[str(issue)] = \
						int(sparse_ok[str(issue)]) - 1
					continue
				issues.append("Layer %d (%s): %s" % [
					int(entry.index), str(entry.name), str(issue)])
	# Schema conflicts + the union column set.
	var union := _union_schema(entries)
	var schema_cols: Dictionary = union.by_key
	var type_by_key := {}
	for entry in entries:
		if not (entry.table is DatumTable):
			continue
		for col in (entry.table as DatumTable).columns:
			if not (col is Dictionary):
				continue
			var col_name := DatumTable._name_text(col.get("name", ""))
			if col_name == "":
				continue
			var key := DatumText._identity_key(col_name)
			var spec := DatumTable.type_spec(col)
			if type_by_key.has(key) \
					and str(type_by_key[key].spec) != spec:
				issues.append("Column '%s' is %s in layer %d "
					% [col_name, str(type_by_key[key].spec),
						int(type_by_key[key].layer)]
					+ "but %s in layer %d (%s); the composite "
					% [spec, int(entry.index), str(entry.name)]
					+ "does not reconcile column types")
			elif not type_by_key.has(key):
				type_by_key[key] = {"spec": spec,
					"layer": int(entry.index)}
	# Dead overrides / tombstones, judged against the stack.
	var view := _resolve_entries(entries)
	var tombstoned_keys := {}
	for stone in view.tombstoned:
		tombstoned_keys[DatumText._identity_key(str(stone.id))] = stone
	for entry in entries:
		var at := "Layer %d (%s)" % [int(entry.index),
			str(entry.name)]
		var overrides: Dictionary = entry.overrides
		for row_id in overrides.keys():
			if tombstoned_keys.has(
					DatumText._identity_key(str(row_id))):
				issues.append("%s override row '%s' is hidden "
					% [at, str(row_id)]
					+ "by a tombstone in layer %d"
					% int(tombstoned_keys[
						DatumText._identity_key(
							str(row_id))].layer_index))
			if overrides[row_id] is Dictionary:
				for col in (overrides[row_id] as Dictionary).keys():
					if not schema_cols.has(
							DatumText._identity_key(str(col))):
						issues.append("%s overrides unknown "
							% at + "column '%s' on row '%s' "
							% [str(col), str(row_id)]
							+ "(no layer defines it; bake drops it)")
		for stone_id in entry.tombstones:
			if not _row_at_or_below(entries, int(entry.index),
					str(stone_id)):
				issues.append("%s tombstones row '%s', which no "
					% [at, str(stone_id)]
					+ "layer up to here stores")
		var cell_stones: Dictionary = entry.cell_tombstones
		for row_id in cell_stones.keys():
			if cell_stones[row_id] is Array:
				for col in cell_stones[row_id]:
					if not schema_cols.has(
							DatumText._identity_key(str(col))):
						issues.append("%s cell-tombstones unknown "
							% at + "column '%s' on row '%s'"
							% [str(col), str(row_id)])
	return issues


# --- Bake ----------------------------------------------------------

## Materialize the composite as a real DatumTable: union
## schema (latest definition wins, first spelling kept),
## one row per visible composite row storing every schema
## cell, tombstoned rows absent. Unknown stored keys are
## dropped and named in the report (validate() flags them
## on a table, so baking them in would ship a dirty table).
## Values are stored as resolved, never coerced behind your
## back — a draft-typed patch cell bakes as-is and the
## baked table's validate() names it. editor_meta records
## where the bake came from.
## Returns {ok, error, table, report}.
func bake(table_name: String = "",
		upto_layer: int = -1) -> Dictionary:
	var out := {"ok": false, "error": "", "table": null,
		"report": {}}
	var loaded := _entries(upto_layer)
	if not bool(loaded.ok):
		out["error"] = str(loaded.error)
		return out
	var view := _resolve_entries(loaded.entries)
	var table := DatumTable.new()
	var name := table_name.strip_edges()
	if name.is_empty():
		name = definition.composite_name.strip_edges()
	table.table_name = name if name != "" else "Composite"
	table.columns = DatumTable._deep_copy_exact(view.schema)
	var schema_keys := {}
	for col_name in view.schema_columns:
		schema_keys[DatumText._identity_key(str(col_name))] = true
	var dropped: Array = []
	var baked_rows: Array = []
	for row in view.rows:
		var values := {}
		for col_name in (row.values as Dictionary).keys():
			if schema_keys.has(
					DatumText._identity_key(str(col_name))):
				values[col_name] = DatumTable._deep_copy_exact(
					row.values[col_name])
			else:
				var source: Dictionary = row.sources.get(
					col_name, {})
				dropped.append({"row": row.id,
					"column": col_name,
					"layer_index": int(source.get(
						"layer_index", -1)),
					"layer_name": str(source.get(
						"layer_name", ""))})
		baked_rows.append({"id": row.id, "values": values})
	table.rows = baked_rows
	var layer_names: Array = []
	for entry in loaded.entries:
		layer_names.append({"index": int(entry.index),
			"name": str(entry.name), "path": str(entry.path),
			"kind": str(entry.kind)})
	table.editor_meta = {"composite_baked_from": {
		"composite_name": definition.composite_name,
		"definition_path": definition.resource_path,
		"base_path": definition.base_path,
		"layers": layer_names}}
	out["ok"] = true
	out["table"] = table
	out["report"] = {"row_count": baked_rows.size(),
		"column_count": (view.schema_columns as Array).size(),
		"tombstoned": view.tombstoned,
		"unknown_columns": view.unknown_columns,
		"dropped_unknown_cells": dropped,
		"source_counts": view.source_counts}
	return out


## Bake and write the table to a .tres/.res/.datum path
## (DatumTable.save_table_file does the writing, binary
## included). Refuses to overwrite the base, any patch
## layer, or the definition itself — a bake must never eat
## its sources. Returns {ok, error, path, report}.
func bake_to_file(path: String,
		table_name: String = "") -> Dictionary:
	var out := {"ok": false, "error": "", "path": path,
		"report": {}}
	var dest := DatumText._clean_path(path)
	if dest.is_empty() or dest.get_extension().to_lower() \
			not in ["tres", "res", "datum"]:
		out["error"] = "Bake path must end in .tres, .res or .datum: " \
			+ path
		return out
	var dest_key := DatumText._identity_key(dest)
	var sources: Array = [definition.base_path,
		definition.resource_path]
	for i in definition.patch_layer_count():
		sources.append(str(definition.layer_at(i + 1).path))
	for source in sources:
		if str(source).strip_edges() != "" and dest_key \
				== DatumText._identity_key(
					DatumText._clean_path(str(source))):
			out["error"] = "Bake path %s is one of the composite's " \
				% dest + "own sources; pick another file"
			return out
	var baked := bake(table_name)
	if not bool(baked.ok):
		out["error"] = str(baked.error)
		return out
	var err := (baked.table as DatumTable).save_table_file(dest)
	if err != "":
		out["error"] = err
		return out
	out["ok"] = true
	out["path"] = dest
	out["report"] = baked.report
	return out


# --- Internals -----------------------------------------------------

## Enabled layers up to upto_layer (-1 = all), tables loaded
## through Datum.table so the editor's live objects are the
## ones read. All-or-nothing like the plain composite: a
## missing base or enabled patch file fails the stack.
func _entries(upto_layer: int = -1) -> Dictionary:
	var out := {"ok": false, "error": "", "issues": [],
		"entries": []}
	var last := definition.patch_layer_count()
	if upto_layer >= 0:
		last = mini(upto_layer, last)
	if definition.base_path.strip_edges().is_empty():
		out["error"] = "Composite has no base path"
		out["issues"] = [out["error"]]
		return out
	for index in last + 1:
		var layer := definition.layer_at(index)
		if index > 0 and not bool(layer.enabled):
			continue
		var path := str(layer.path)
		var table: DatumTable = null
		if path != "":
			table = Datum.table(path)
			if not table:
				out["error"] = "Layer %d (%s): no such table: %s" \
					% [index, str(layer.name), path]
				out["issues"] = [out["error"]]
				return out
		elif index == 0:
			out["error"] = "Composite has no base path"
			out["issues"] = [out["error"]]
			return out
		out.entries.append({"index": index,
			"name": str(layer.name), "path": path,
			"kind": "base" if index == 0
				else ("patch" if path != "" else "inline"),
			"table": table, "overrides": layer.overrides,
			"tombstones": layer.tombstones,
			"cell_tombstones": layer.cell_tombstones})
	out["ok"] = true
	return out


## Union schema over the file layers: first spelling and
## first-appearance order, latest definition wins (the
## plain composite's default rule, kept for the whole
## column so bake writes the newest schema).
func _union_schema(entries: Array) -> Dictionary:
	var order: Array = []
	var by_key := {}
	for entry in entries:
		if not (entry.table is DatumTable):
			continue
		var seen := {}
		for col in (entry.table as DatumTable).columns:
			if not (col is Dictionary):
				continue
			var col_name := DatumTable._name_text(
				col.get("name", ""))
			if col_name == "":
				continue
			var key := DatumText._identity_key(col_name)
			if seen.has(key):
				continue  # first in table, like get_column
			seen[key] = true
			if not by_key.has(key):
				order.append(key)
				by_key[key] = {"name": col_name, "column": null,
					"layer_index": int(entry.index),
					"layer_name": str(entry.name),
					"path": str(entry.path)}
			var slot: Dictionary = by_key[key]
			var copy: Dictionary = DatumTable._deep_copy_exact(col)
			copy["name"] = slot.name
			slot["column"] = copy
			slot["layer_index"] = int(entry.index)
			slot["layer_name"] = str(entry.name)
			slot["path"] = str(entry.path)
	return {"order": order, "by_key": by_key}


func _union_column(col_name: String) -> Dictionary:
	var loaded := _entries()
	if not bool(loaded.ok):
		return {}
	var union := _union_schema(loaded.entries)
	var slot: Dictionary = union.by_key.get(
		DatumText._identity_key(col_name), {})
	return slot.column if not slot.is_empty() else {}


## The resolution walk. Mirrors DatumTable._composite_row's
## stored-cell, spelling and default rules, tracking the
## winning layer per cell and applying tombstones between
## layers (row tombstones, patch cells, inline overrides,
## cell tombstones — in that order within a layer).
func _resolve_entries(entries: Array) -> Dictionary:
	var union := _union_schema(entries)
	var schema_order: Array = union.order
	var schema_by_key: Dictionary = union.by_key
	var spelling := {}  # identity key -> result spelling
	for key in schema_order:
		spelling[key] = schema_by_key[key].name
	var row_order: Array = []  # identity keys, first appearance
	var states := {}  # identity key -> row state
	var unknown_order: Array = []
	for entry in entries:
		# 1. Row tombstones hide everything stored below.
		for stone_id in entry.tombstones:
			var skey := DatumText._identity_key(str(stone_id))
			if states.has(skey):
				var state: Dictionary = states[skey]
				state["present"] = false
				state["cells"] = {}
				state["tombstone"] = {
					"layer_index": int(entry.index),
					"layer_name": str(entry.name)}
		# 2. Patch-table stored cells.
		if entry.table is DatumTable:
			for raw_row in (entry.table as DatumTable).rows:
				if not (raw_row is Dictionary):
					continue
				var row_id := DatumTable._name_text(
					raw_row.get("id", ""))
				var state := _touch_row(states, row_order,
					row_id, entry)
				var vals = raw_row.get("values", {})
				if vals is Dictionary:
					_apply_cells(state, vals, entry,
						str(entry.kind), spelling,
						unknown_order)
		# 3. Inline overrides.
		var overrides: Dictionary = entry.overrides
		for row_id in overrides.keys():
			if not (overrides[row_id] is Dictionary):
				continue
			var state := _touch_row(states, row_order,
				str(row_id), entry)
			_apply_cells(state, overrides[row_id], entry,
				"inline", spelling, unknown_order)
		# 4. Cell tombstones mask the cells below.
		var cell_stones: Dictionary = entry.cell_tombstones
		for row_id in cell_stones.keys():
			var rkey := DatumText._identity_key(str(row_id))
			if not states.has(rkey) \
					or not bool(states[rkey].present) \
					or not (cell_stones[row_id] is Array):
				continue
			var state: Dictionary = states[rkey]
			for col in cell_stones[row_id]:
				var ckey := DatumText._identity_key(str(col))
				if ckey == "id" or not schema_by_key.has(ckey):
					continue
				(state.cells as Dictionary)[ckey] = {
					"value": null, "tombstoned": true,
					"source": _source(entry, "tombstone", false)}
	# Materialize visible rows.
	var schema_columns: Array = []
	var schema: Array = []
	for key in schema_order:
		schema_columns.append(schema_by_key[key].name)
		schema.append(DatumTable._deep_copy_exact(
			schema_by_key[key].column))
	var unknown_columns: Array = []
	for key in unknown_order:
		if schema_by_key.has(key):
			continue
		for rkey in row_order:
			var state: Dictionary = states[rkey]
			if bool(state.present) \
					and (state.cells as Dictionary).has(key):
				unknown_columns.append(spelling[key])
				break
	var rows_out: Array = []
	var row_ids_out: Array = []
	var tombstoned: Array = []
	var source_counts := {}
	for rkey in row_order:
		var state: Dictionary = states[rkey]
		if not bool(state.present):
			if not (state.tombstone as Dictionary).is_empty():
				tombstoned.append({"id": state.id,
					"layer_index": int(
						state.tombstone.layer_index),
					"layer_name": str(
						state.tombstone.layer_name)})
			continue
		var values := {}
		var sources := {}
		for key in schema_order:
			var slot: Dictionary = schema_by_key[key]
			var col_name := str(slot.name)
			var cell_state: Dictionary = \
				(state.cells as Dictionary).get(key, {})
			if cell_state.is_empty():
				values[col_name] = DatumTable._default_view(
					slot.column)
				sources[col_name] = {
					"layer_index": int(slot.layer_index),
					"layer_name": str(slot.layer_name),
					"path": str(slot.path), "kind": "default",
					"stored": false}
			elif bool(cell_state.get("tombstoned", false)):
				values[col_name] = DatumTable._default_view(
					slot.column)
				sources[col_name] = cell_state.source
			else:
				values[col_name] = DatumTable._deep_copy_exact(
					cell_state.value)
				sources[col_name] = cell_state.source
			var kind := str(sources[col_name].kind)
			source_counts[kind] = int(source_counts.get(kind, 0)) + 1
		for key in unknown_order:
			if schema_by_key.has(key):
				continue
			var cell_state: Dictionary = \
				(state.cells as Dictionary).get(key, {})
			if cell_state.is_empty() \
					or bool(cell_state.get("tombstoned", false)):
				continue
			values[spelling[key]] = DatumTable._deep_copy_exact(
				cell_state.value)
			sources[spelling[key]] = cell_state.source
			var kind := str(cell_state.source.kind)
			source_counts[kind] = int(source_counts.get(kind, 0)) + 1
		rows_out.append({"id": state.id, "values": values,
			"sources": sources,
			"row_source": state.row_source})
		row_ids_out.append(state.id)
	return {"ok": true, "error": "", "issues": [],
		"columns": schema_columns + unknown_columns,
		"schema_columns": schema_columns,
		"unknown_columns": unknown_columns, "schema": schema,
		"rows": rows_out, "row_ids": row_ids_out,
		"tombstoned": tombstoned,
		"source_counts": source_counts}


## Fetch-or-create a row state and mark it present. A row
## stored again after a tombstone starts fresh (its cells
## were cleared) and takes the resurrecting layer as its
## row source, keeping its first-appearance position and
## first spelling.
func _touch_row(states: Dictionary, row_order: Array,
		row_id: String, entry: Dictionary) -> Dictionary:
	var key := DatumText._identity_key(row_id)
	if not states.has(key):
		states[key] = {"id": row_id, "present": false,
			"cells": {}, "tombstone": {},
			"row_source": _source(entry, str(entry.kind), true)}
		row_order.append(key)
	var state: Dictionary = states[key]
	if not bool(state.present):
		state["present"] = true
		state["tombstone"] = {}
		state["row_source"] = _source(entry,
			str(entry.kind), true)
	return state


## Apply one row's stored cells over the accumulated state.
## Within the row an exact-spelling key beats a case
## variant, whatever order the keys sit in — the plain
## composite's rule.
func _apply_cells(state: Dictionary, vals: Dictionary,
		entry: Dictionary, kind: String, spelling: Dictionary,
		unknown_order: Array) -> void:
	var exact_written := {}
	for k in vals.keys():
		if not (k is String or k is StringName):
			continue
		var col_name := str(k)
		var key := DatumText._identity_key(col_name)
		if key == "id":
			continue
		if not spelling.has(key):
			spelling[key] = col_name
			unknown_order.append(key)
		var target := str(spelling[key])
		if col_name != target and exact_written.has(target):
			continue
		if col_name == target:
			exact_written[target] = true
		(state.cells as Dictionary)[key] = {
			"value": DatumTable._deep_copy_exact(vals[k]),
			"tombstoned": false,
			"source": _source(entry, kind, true)}


static func _source(entry: Dictionary, kind: String,
		stored: bool) -> Dictionary:
	return {"layer_index": int(entry.index),
		"layer_name": str(entry.name),
		"path": str(entry.path), "kind": kind,
		"stored": stored}


func _find_row(view: Dictionary, row_id: String) -> Dictionary:
	if not bool(view.get("ok", false)):
		return {}
	var want := DatumText._identity_key(row_id)
	for row in view.rows:
		if DatumText._identity_key(str(row.id)) == want:
			return row
	return {}


## Existing spelling in `names` matching `name`
## case-insensitively, "" when absent.
static func _ci_spelling(names: Array, name: String) -> String:
	var want := DatumText._identity_key(name)
	for n in names:
		if DatumText._identity_key(str(n)) == want:
			return str(n)
	return ""


## Column names a table row actually stores (schema or
## not), [] for a missing/sparse-empty row.
static func _stored_cells(table: DatumTable,
		row_id: String) -> Array:
	for raw_row in table.rows:
		if raw_row is Dictionary and DatumTable._name_text(
				raw_row.get("id", "")) == row_id:
			var vals = raw_row.get("values", {})
			return (vals as Dictionary).keys() \
				if vals is Dictionary else []
	return []


## True when a layer below `index` makes the row present
## (so clearing this layer's last stored cell must keep
## the patch row's neighbours, not the row itself).
func _row_below(index: int, row_id: String) -> bool:
	if index <= 0:
		return false
	var loaded := _entries(index - 1)
	if not bool(loaded.ok):
		return true  # broken stack: never delete on a guess
	var view := _resolve_entries(loaded.entries)
	return not _find_row(view, row_id).is_empty()


## The exact validate() issue strings a patch table raises
## for cells its rows do not store, as a multiset
## (issue -> count): "missing value" normally, "required
## is empty" for a required column.
static func _sparse_missing_issues(table: DatumTable) -> Dictionary:
	var out := {}
	for raw_row in table.rows:
		if not (raw_row is Dictionary):
			continue
		var vals = raw_row.get("values", {})
		if not (vals is Dictionary):
			continue
		var row_id := DatumTable._name_text(raw_row.get("id", ""))
		for col in table.columns:
			if not (col is Dictionary):
				continue
			var col_name := DatumTable._name_text(
				col.get("name", ""))
			if col_name == "" or (vals as Dictionary).has(col_name):
				continue
			var issue := "Row %s: required %s is empty" \
				% [row_id, col_name] \
				if bool(col.get("required", false)) \
				else "Row %s: missing value for %s" \
					% [row_id, col_name]
			out[issue] = int(out.get(issue, 0)) + 1
	return out


## True when any entry up to `index` stores the row (patch
## table or inline overrides) — a tombstone there has
## something to hide.
func _row_at_or_below(entries: Array, index: int,
		row_id: String) -> bool:
	var want := DatumText._identity_key(row_id)
	for entry in entries:
		if int(entry.index) > index:
			continue
		if entry.table is DatumTable:
			for rid in (entry.table as DatumTable).row_ids():
				if DatumText._identity_key(str(rid)) == want:
					return true
		for rid in (entry.overrides as Dictionary).keys():
			if DatumText._identity_key(str(rid)) == want:
				return true
	return false
