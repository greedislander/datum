@tool
class_name DatumCompositeDefinition
extends Resource
## Saved composite recipe: one base table plus ordered patch
## layers, read as one table by DatumCompositeStudio. This is
## the asset the plain composite lookup never had — see
## docs/composite-tables.md for the read semantics it builds
## on (later layers override per stored cell, sparse patch
## rows leave other base cells standing, case-insensitive
## row/column keys, first spelling wins).
##
## Layer numbering everywhere in the studio: 0 is the base,
## 1..n are the patch layers in `layers` order. A layer is a
## Dictionary:
##   {
##     "name": String,            # shown in provenance
##     "path": String,            # patch table .tres/.res/.datum,
##                                # "" for an inline-only layer
##     "enabled": bool,           # disabled layers are skipped
##     "overrides": {row_id: {column: value}},
##     "tombstones": [row_id, ...],
##     "cell_tombstones": {row_id: [column, ...]},
##   }
## A file layer may also carry inline overrides/tombstones:
## they apply after that layer's patch table, so a balance
## tweak or a row deletion never has to touch the patch file.
## Tombstones are the one thing a patch table cannot say:
## a row tombstone hides the row (and everything stored for
## it below) until a later layer stores the row again; a
## cell tombstone masks the cells below it, so the cell
## reads as its schema default. Within one layer the order
## is row tombstones, patch-table cells, inline overrides,
## then cell tombstones.
##
## Save it like any resource (.tres/.res), e.g.
##   var def := DatumCompositeDefinition.new()
##   def.base_path = "res://data/weapons.tres"
##   def.add_patch_layer("res://data/weapons_dlc.tres", "DLC")
##   var hotfix := def.add_inline_layer("Hotfix")
##   def.set_inline_override(hotfix, "axe", "damage", 20)
##   def.add_tombstone(hotfix, "old_wand")
##   def.save_to("res://data/weapons_composite.tres")

@export var composite_name: String = "Composite"
@export var base_path: String = ""
## Ordered patch layers (Dictionaries, shape above). Edited
## through the helpers below, or directly in the Inspector.
@export var layers: Array = []

const TABLE_EXTS := ["tres", "res", "datum"]


static func make_layer(layer_name: String,
		path: String = "") -> Dictionary:
	return {"name": layer_name, "path": path, "enabled": true,
		"overrides": {}, "tombstones": [],
		"cell_tombstones": {}}


## Patch layers only; the studio counts the base too, so the
## last layer index is patch_layer_count().
func patch_layer_count() -> int:
	return layers.size()


func total_layer_count() -> int:
	return layers.size() + 1


## Append a patch-table layer; returns its studio index
## (base is 0, so the first patch layer is 1).
func add_patch_layer(path: String,
		layer_name: String = "") -> int:
	var n := layer_name.strip_edges()
	if n.is_empty():
		n = path.get_file().get_basename()
		if n.is_empty():
			n = "Patch %d" % (layers.size() + 1)
	layers.append(make_layer(n, path.strip_edges()))
	emit_changed()
	return layers.size()


## Append an inline-only layer (overrides/tombstones held in
## this definition, no patch file); returns its studio index.
func add_inline_layer(layer_name: String = "Overrides") -> int:
	var n := layer_name.strip_edges()
	if n.is_empty():
		n = "Overrides"
	layers.append(make_layer(n, ""))
	emit_changed()
	return layers.size()


## "" = ok. The base (index 0) cannot be removed here; clear
## base_path instead.
func remove_layer(index: int) -> String:
	if index < 1 or index > layers.size():
		return "No patch layer %d" % index
	layers.remove_at(index - 1)
	emit_changed()
	return ""


## Move a patch layer to a new studio index (1..n), shifting
## the layers between. "" = ok.
func move_layer_to(index: int, new_index: int) -> String:
	if index < 1 or index > layers.size():
		return "No patch layer %d" % index
	if new_index < 1 or new_index > layers.size():
		return "No patch layer %d" % new_index
	if index == new_index:
		return ""
	var layer = layers[index - 1]
	layers.remove_at(index - 1)
	layers.insert(new_index - 1, layer)
	emit_changed()
	return ""


func set_layer_enabled(index: int, enabled: bool) -> String:
	var layer := _mutable_layer(index)
	if layer.is_empty():
		return "No patch layer %d" % index
	layer["enabled"] = enabled
	emit_changed()
	return ""


func rename_layer(index: int, layer_name: String) -> String:
	var layer := _mutable_layer(index)
	if layer.is_empty():
		return "No patch layer %d" % index
	if layer_name.strip_edges().is_empty():
		return "Layer name is empty"
	layer["name"] = layer_name.strip_edges()
	emit_changed()
	return ""


## Normalized deep copy of one layer; index 0 is the base as
## a synthetic layer. {} when the index names no layer.
## Hand-edited shapes (missing keys, wrong types) read as
## their defaults here and are named by validate_definition.
func layer_at(index: int) -> Dictionary:
	if index == 0:
		return {"name": "Base", "path": base_path,
			"enabled": true, "overrides": {},
			"tombstones": [], "cell_tombstones": {}}
	if index < 1 or index > layers.size():
		return {}
	return _normalized(layers[index - 1],
		"Patch %d" % index)


## Enabled patch-table paths in stack order (inline layers
## contribute none). The plain composite stack is
## [base_path] + patch_paths().
func patch_paths() -> Array:
	var out: Array = []
	for i in layers.size():
		var layer := layer_at(i + 1)
		if bool(layer.enabled) and str(layer.path) != "":
			out.append(str(layer.path))
	return out


## Store one inline override cell in a patch layer. The
## value is kept as given; DatumCompositeStudio.set_override
## coerces it against the union schema first. Setting an
## override clears a cell tombstone for the same cell in the
## same layer (the two would fight). "" = ok.
func set_inline_override(index: int, row_id: String,
		col_name: String, value: Variant) -> String:
	var layer := _mutable_layer(index)
	if layer.is_empty():
		return "No patch layer %d" % index
	if row_id.strip_edges().is_empty():
		return "Row id is empty"
	if col_name.strip_edges().is_empty():
		return "Column name is empty"
	if DatumText._identity_key(col_name) == "id":
		return "id is the row id, not a cell; it cannot be overridden"
	var overrides: Dictionary = layer.overrides
	var row_key := _ci_key(overrides, row_id)
	if row_key == "":
		row_key = row_id
		overrides[row_key] = {}
	var cells: Dictionary = overrides[row_key] \
		if overrides[row_key] is Dictionary else {}
	var col_key := _ci_key(cells, col_name)
	cells[col_key if col_key != "" else col_name] = \
		DatumTable._deep_copy_exact(value)
	overrides[row_key] = cells
	remove_cell_tombstone(index, row_id, col_name)
	emit_changed()
	return ""


func has_inline_override(index: int, row_id: String,
		col_name: String) -> bool:
	var layer := layer_at(index)
	if layer.is_empty():
		return false
	var overrides: Dictionary = layer.overrides
	var row_key := _ci_key(overrides, row_id)
	if row_key == "" or not (overrides[row_key] is Dictionary):
		return false
	return _ci_key(overrides[row_key], col_name) != ""


## True when an inline override was actually removed.
func remove_inline_override(index: int, row_id: String,
		col_name: String) -> bool:
	var layer := _mutable_layer(index)
	if layer.is_empty():
		return false
	var overrides: Dictionary = layer.overrides
	var row_key := _ci_key(overrides, row_id)
	if row_key == "" or not (overrides[row_key] is Dictionary):
		return false
	var cells: Dictionary = overrides[row_key]
	var col_key := _ci_key(cells, col_name)
	if col_key == "":
		return false
	cells.erase(col_key)
	if cells.is_empty():
		overrides.erase(row_key)
	emit_changed()
	return true


## Drop every inline override for one row in one layer.
## True when anything was removed.
func remove_inline_row(index: int, row_id: String) -> bool:
	var layer := _mutable_layer(index)
	if layer.is_empty():
		return false
	var overrides: Dictionary = layer.overrides
	var row_key := _ci_key(overrides, row_id)
	if row_key == "":
		return false
	overrides.erase(row_key)
	emit_changed()
	return true


## Hide a row from this layer down (until a later layer
## stores it again). "" = ok, already-tombstoned included.
func add_tombstone(index: int, row_id: String) -> String:
	var layer := _mutable_layer(index)
	if layer.is_empty():
		return "No patch layer %d" % index
	if row_id.strip_edges().is_empty():
		return "Row id is empty"
	var stones: Array = layer.tombstones
	for s in stones:
		if DatumText._identity_key(str(s)) \
				== DatumText._identity_key(row_id):
			return ""
	stones.append(row_id)
	emit_changed()
	return ""


func has_tombstone(index: int, row_id: String) -> bool:
	var layer := layer_at(index)
	if layer.is_empty():
		return false
	for s in layer.tombstones:
		if DatumText._identity_key(str(s)) \
				== DatumText._identity_key(row_id):
			return true
	return false


## True when a tombstone was actually removed.
func remove_tombstone(index: int, row_id: String) -> bool:
	var layer := _mutable_layer(index)
	if layer.is_empty():
		return false
	var stones: Array = layer.tombstones
	var kept: Array = []
	for s in stones:
		if DatumText._identity_key(str(s)) \
				!= DatumText._identity_key(row_id):
			kept.append(s)
	if kept.size() == stones.size():
		return false
	layer["tombstones"] = kept
	emit_changed()
	return true


## Mask one cell from this layer down: it reads as its
## schema default until a later layer stores it again.
## Tombstoning a cell drops an inline override for it in
## the same layer. "" = ok.
func add_cell_tombstone(index: int, row_id: String,
		col_name: String) -> String:
	var layer := _mutable_layer(index)
	if layer.is_empty():
		return "No patch layer %d" % index
	if row_id.strip_edges().is_empty():
		return "Row id is empty"
	if col_name.strip_edges().is_empty():
		return "Column name is empty"
	if DatumText._identity_key(col_name) == "id":
		return "id is the row id, not a cell; it cannot be tombstoned"
	var stones: Dictionary = layer.cell_tombstones
	var row_key := _ci_key(stones, row_id)
	if row_key == "":
		row_key = row_id
		stones[row_key] = []
	var cols: Array = stones[row_key] \
		if stones[row_key] is Array else []
	for c in cols:
		if DatumText._identity_key(str(c)) \
				== DatumText._identity_key(col_name):
			stones[row_key] = cols
			return ""
	cols.append(col_name)
	stones[row_key] = cols
	remove_inline_override(index, row_id, col_name)
	emit_changed()
	return ""


func has_cell_tombstone(index: int, row_id: String,
		col_name: String) -> bool:
	var layer := layer_at(index)
	if layer.is_empty():
		return false
	var stones: Dictionary = layer.cell_tombstones
	var row_key := _ci_key(stones, row_id)
	if row_key == "" or not (stones[row_key] is Array):
		return false
	for c in stones[row_key]:
		if DatumText._identity_key(str(c)) \
				== DatumText._identity_key(col_name):
			return true
	return false


## True when a cell tombstone was actually removed.
func remove_cell_tombstone(index: int, row_id: String,
		col_name: String) -> bool:
	var layer := _mutable_layer(index)
	if layer.is_empty():
		return false
	var stones: Dictionary = layer.cell_tombstones
	var row_key := _ci_key(stones, row_id)
	if row_key == "" or not (stones[row_key] is Array):
		return false
	var kept: Array = []
	for c in stones[row_key]:
		if DatumText._identity_key(str(c)) \
				!= DatumText._identity_key(col_name):
			kept.append(c)
	if kept.size() == (stones[row_key] as Array).size():
		return false
	if kept.is_empty():
		stones.erase(row_key)
	else:
		stones[row_key] = kept
	emit_changed()
	return true


## Shape problems in this definition alone (no file is
## loaded): empty base, a layer that is not a Dictionary,
## non-table paths, the same file stacked twice, override /
## tombstone entries that cannot mean anything. [] = clean.
## DatumCompositeStudio.validate() adds the loaded tables,
## schema conflicts and dead overrides/tombstones.
func validate_definition() -> Array:
	var issues: Array = []
	if base_path.strip_edges().is_empty():
		issues.append("Base path is empty")
	elif base_path.get_extension().to_lower() not in TABLE_EXTS:
		issues.append("Base path is not a table (.tres/.res/.datum): "
			+ base_path)
	var seen_paths := {}
	if base_path.strip_edges() != "":
		seen_paths[DatumText._identity_key(
			DatumText._clean_path(base_path))] = "the base"
	for i in layers.size():
		var at := "Layer %d" % (i + 1)
		if not (layers[i] is Dictionary):
			issues.append("%s is not a layer Dictionary" % at)
			continue
		var raw: Dictionary = layers[i]
		var layer := layer_at(i + 1)
		at = "Layer %d (%s)" % [i + 1, str(layer.name)]
		for key in raw.keys():
			if str(key) not in ["name", "path", "enabled",
					"overrides", "tombstones",
					"cell_tombstones"]:
				issues.append("%s holds unknown key '%s'"
					% [at, str(key)])
		var path := str(layer.path)
		if path != "":
			if path.get_extension().to_lower() not in TABLE_EXTS:
				issues.append("%s path is not a table "
					% at + "(.tres/.res/.datum): " + path)
			var pkey := DatumText._identity_key(
				DatumText._clean_path(path))
			if bool(layer.enabled) and seen_paths.has(pkey):
				issues.append("%s stacks %s again (already %s); "
					% [at, path, str(seen_paths[pkey])]
					+ "the second copy changes nothing")
			elif bool(layer.enabled):
				seen_paths[pkey] = at
		elif (layer.overrides as Dictionary).is_empty() \
				and (layer.tombstones as Array).is_empty() \
				and (layer.cell_tombstones as Dictionary).is_empty():
			issues.append("%s is empty (no patch table, no "
				% at + "overrides, no tombstones)")
		var overrides: Dictionary = layer.overrides
		for row_id in overrides.keys():
			if str(row_id).strip_edges().is_empty():
				issues.append("%s overrides an empty row id" % at)
			if not (overrides[row_id] is Dictionary):
				issues.append("%s override row '%s' is not a "
					% [at, str(row_id)] + "Dictionary of cells")
				continue
			for col in (overrides[row_id] as Dictionary).keys():
				if str(col).strip_edges().is_empty():
					issues.append("%s overrides an empty column "
						% at + "on row '%s'" % str(row_id))
				elif DatumText._identity_key(str(col)) == "id":
					issues.append("%s overrides 'id' on row '%s'; "
						% [at, str(row_id)]
						+ "the row id is not a cell")
		var seen_stones := {}
		for s in layer.tombstones:
			if str(s).strip_edges().is_empty():
				issues.append("%s tombstones an empty row id" % at)
			elif seen_stones.has(DatumText._identity_key(str(s))):
				issues.append("%s tombstones '%s' twice"
					% [at, str(s)])
			seen_stones[DatumText._identity_key(str(s))] = true
		var cell_stones: Dictionary = layer.cell_tombstones
		for row_id in cell_stones.keys():
			if not (cell_stones[row_id] is Array):
				issues.append("%s cell tombstones for '%s' are "
					% [at, str(row_id)] + "not a column list")
				continue
			for col in cell_stones[row_id]:
				if DatumText._identity_key(str(col)) == "id":
					issues.append("%s cell-tombstones 'id' on "
						% at + "row '%s'" % str(row_id))
	return issues


## Independent copy (no shared Array/Dictionary with this
## definition), unsaved.
func duplicate_definition() -> DatumCompositeDefinition:
	var def := DatumCompositeDefinition.new()
	def.composite_name = composite_name
	def.base_path = base_path
	def.layers = DatumTable._deep_copy_exact(layers)
	return def


## Save this definition to a .tres/.res path, creating the
## parent folder when missing. "" = saved, else why not.
## (.datum is the table binary format, not a definition.)
func save_to(path: String) -> String:
	var dest := DatumText._clean_path(path)
	if dest.is_empty():
		return "save_to needs a .tres or .res path"
	if dest.get_extension().to_lower() not in ["tres", "res"]:
		return "Composite definition path must end in .tres or .res: " \
			+ dest
	if DatumText._escapes_project(dest):
		return "Composite definition path escapes the project: " + dest
	var dir := dest.get_base_dir()
	if not dir.is_empty() and not DirAccess.dir_exists_absolute(dir):
		var mk := DirAccess.make_dir_recursive_absolute(dir)
		if mk != OK:
			return "Could not create directory %s (error %d)" \
				% [dir, mk]
	var err := ResourceSaver.save(self, dest)
	if err != OK:
		return "Could not save composite definition to %s (error %d)" \
			% [dest, err]
	return ""


## {ok, error, definition}. Reads the file fresh (the
## resource cache is bypassed, like Datum.reload_table), so
## a definition edited on disk is the one you get.
static func load_from(path: String) -> Dictionary:
	var out := {"ok": false, "error": "", "definition": null}
	var src := DatumText._clean_path(path)
	if src.is_empty() \
			or src.get_extension().to_lower() not in ["tres", "res"]:
		out["error"] = "Composite definition path must end in " \
			+ ".tres or .res: " + src
		return out
	if DatumText._escapes_project(src):
		out["error"] = "Composite definition path escapes the " \
			+ "project: " + src
		return out
	if not FileAccess.file_exists(src):
		out["error"] = "No such composite definition: " + src
		return out
	var loaded := ResourceLoader.load(src, "",
		ResourceLoader.CACHE_MODE_IGNORE)
	if not (loaded is DatumCompositeDefinition):
		out["error"] = "Not a composite definition: " + src
		return out
	out["ok"] = true
	out["definition"] = loaded
	return out


## The live normalized layer Dictionary inside `layers`
## (mutations land in the saved shape), {} for no such
## patch layer. A hand-edited entry is repaired in place
## on first touch; validate_definition names what was off
## before that.
func _mutable_layer(index: int) -> Dictionary:
	if index < 1 or index > layers.size():
		return {}
	var layer := _normalized(layers[index - 1],
		"Patch %d" % index)
	layers[index - 1] = layer
	return layer


static func _normalized(raw: Variant,
		fallback_name: String) -> Dictionary:
	var layer := make_layer(fallback_name)
	if not (raw is Dictionary):
		return layer
	var d: Dictionary = raw
	if d.get("name") is String or d.get("name") is StringName:
		if str(d.name).strip_edges() != "":
			layer["name"] = str(d.name)
	if d.get("path") is String or d.get("path") is StringName:
		layer["path"] = str(d.path).strip_edges()
	if d.get("enabled") is bool:
		layer["enabled"] = d.enabled
	if d.get("overrides") is Dictionary:
		layer["overrides"] = DatumTable._deep_copy_exact(
			d.overrides)
	if d.get("tombstones") is Array:
		var stones: Array = []
		for s in d.tombstones:
			if s is String or s is StringName:
				stones.append(str(s))
		layer["tombstones"] = stones
	if d.get("cell_tombstones") is Dictionary:
		layer["cell_tombstones"] = DatumTable._deep_copy_exact(
			d.cell_tombstones)
	return layer


## Existing key in `dict` matching `key` case-insensitively
## (Datum's identity key), "" when absent — so "SWORD"
## edits the stored "sword" entry instead of forking it.
static func _ci_key(dict: Dictionary, key: String) -> String:
	if dict.has(key):
		return key
	var want := DatumText._identity_key(key)
	for k in dict.keys():
		if (k is String or k is StringName) \
				and DatumText._identity_key(str(k)) == want:
			return str(k)
	return ""
