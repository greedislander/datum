class_name DatumResourceWorkflow
extends RefCounted
## Small resource-cell workflow helpers for Datum's texture /
## scene / resource columns: what kind a column expects,
## whether a path or dropped file fits it, preview metadata
## for a picker/tooltip, and the drag-and-drop data shapes
## the editor hands around. Pure helpers — no editor
## dependencies, no table mutation — so the editor, a custom
## cell editor (docs/extension-api.md) and tests all judge a
## drop by the same rules validate() applies to the stored
## cell: res:// / user:// / uid:// scheme, the extension set
## of DatumTable.RESOURCE_EXTS, existence, and the loaded
## class (a Datum .tres is not a texture just because
## texture cells allow .tres).
##
## A "kind" is "texture", "scene" or "resource". Where a
## function takes column_or_kind it accepts a column
## Dictionary ({"type": "texture"} or {"type": "array",
## "element_type": "scene"}), a kind String, or ""/{} for
## "any resource". Reports are Dictionaries with ok/error
## like the rest of the addon. Static only.

const KINDS := ["texture", "scene", "resource"]

## The kind a column expects, "" when the column holds no
## resource (string/int/... or an array of those).
static func expected_kind(column: Dictionary) -> String:
	var type := DatumText._name_text(column.get("type", ""))
	if type in KINDS:
		return type
	if type == "array":
		var element := DatumText._name_text(
			column.get("element_type", ""))
		if element in KINDS:
			return element
	return ""

## True when the column is an array of resources, so a drop
## fills several cells' worth of paths at once.
static func is_array_column(column: Dictionary) -> bool:
	return DatumText._name_text(column.get("type", "")) == "array" \
		and expected_kind(column) != ""

## column_or_kind -> kind String ("" = any resource). An
## unrecognized kind string is returned as-is so check_path
## can refuse it by name instead of silently widening.
static func _kind_of(column_or_kind: Variant) -> String:
	if column_or_kind is Dictionary:
		return expected_kind(column_or_kind)
	if column_or_kind is String or column_or_kind is StringName:
		return str(column_or_kind).strip_edges().to_lower()
	return ""

## Kind a loaded resource satisfies, most specific first:
## a PackedScene is also a Resource, a Texture2D too.
static func kind_of_resource(res: Resource) -> String:
	if res == null:
		return ""
	if res is Texture2D:
		return "texture"
	if res is PackedScene:
		return "scene"
	return "resource"

static func _kind_fits(actual: String, expected: String) -> bool:
	if expected == "" or expected == "resource":
		return actual != ""
	return actual == expected

## Judge one resource path against an expected kind.
## Options: {must_exist: bool (default true), load_check:
## bool (default true; loads the file and checks its class —
## turn off for a path whose import has not run yet)}.
## An empty path is ok with empty=true: clearing a cell is
## always legal. Returns {ok, error, empty, path (normalized
## spelling), resolved_path (uid:// resolved to its file),
## kind (expected, or inferred from the extension), extension,
## exists, resource_class}.
static func check_path(path: String, expected: String = "",
		options: Dictionary = {}) -> Dictionary:
	var out := {"ok": false, "error": "", "empty": false,
		"path": "", "resolved_path": "", "kind": expected,
		"extension": "", "exists": false,
		"resource_class": ""}
	if expected != "" and expected not in KINDS:
		out["error"] = "Unknown resource kind: " + expected
		return out
	var must_exist := true
	var load_check := true
	for k in options.keys():
		if str(k) not in ["must_exist", "load_check"]:
			out["error"] = "Unknown resource check option: " + str(k)
			return out
		if not (options[k] is bool):
			out["error"] = "Option %s must be a bool: %s" % [
				str(k), DatumText._bounded_text(options[k])]
			return out
	must_exist = bool(options.get("must_exist", true))
	load_check = bool(options.get("load_check", true))
	var trimmed := path.strip_edges()
	if trimmed == "":
		out["ok"] = true
		out["empty"] = true
		return out
	var normalized := DatumText._normalize_resource_path(trimmed)
	out["path"] = normalized
	if not (normalized.begins_with("res://")
			or normalized.begins_with("user://")
			or normalized.begins_with("uid://")):
		out["error"] = "resource path must start with res:// : " \
			+ DatumText._bounded_text(trimmed)
		return out
	var resolved := DatumText._resolved_resource_path(trimmed)
	out["resolved_path"] = resolved
	var ext := resolved.get_extension().to_lower()
	out["extension"] = ext
	if expected == "":
		# Infer the narrowest kind whose extension set holds
		# this file; .tres/.res belong to all three and stay
		# plain "resource" until loaded.
		out["kind"] = "resource"
		if ext in ["tscn", "scn"]:
			out["kind"] = "scene"
		elif ext in (DatumTable.RESOURCE_EXTS["texture"] as Array) \
				and ext not in ["res", "tres"]:
			out["kind"] = "texture"
	elif not (DatumTable.RESOURCE_EXTS[expected] as Array).has(ext):
		out["error"] = "wrong file type for %s cell: .%s" % [
			expected, ext]
		return out
	# A file just dropped into the project exists on disk
	# before its import runs; ResourceLoader cannot see it
	# yet, and a drop check that calls it missing refuses
	# the exact file the user is dragging in.
	var exists := DatumText._resource_exists(trimmed) \
		or FileAccess.file_exists(resolved)
	out["exists"] = exists
	if not exists:
		if must_exist:
			out["error"] = "resource not found: " \
				+ DatumText._bounded_text(trimmed)
			return out
		out["ok"] = true
		return out
	if load_check:
		# load() on a not-yet-imported file spams an engine
		# ERROR before returning null; ask the loader first.
		var loaded := load(normalized) as Resource \
			if ResourceLoader.exists(normalized) else null
		if loaded == null:
			out["error"] = "resource could not be loaded: " \
				+ DatumText._bounded_text(trimmed)
			return out
		out["resource_class"] = loaded.get_class()
		var actual := kind_of_resource(loaded)
		if expected == "":
			out["kind"] = actual
		elif not _kind_fits(actual, expected):
			out["error"] = "not a %s: %s (it is %s)" % [
				expected, DatumText._bounded_text(trimmed),
				loaded.get_class()]
			return out
	out["ok"] = true
	return out

## Judge a cell value (path String, Resource, null/"", or an
## Array of those for an array column) against a column or
## kind. Returns {ok, error, kind, empty, value (the path
## spelling to store — uid:// resolved to its file — or an
## Array of them), checks (per-element check_path reports
## for arrays, one report otherwise)}.
static func check_value(value: Variant,
		column_or_kind: Variant = "",
		options: Dictionary = {}) -> Dictionary:
	var kind := _kind_of(column_or_kind)
	var out := {"ok": false, "error": "", "kind": kind,
		"empty": false, "value": "", "checks": []}
	if kind != "" and kind not in KINDS:
		out["error"] = "Unknown resource kind: " + kind
		return out
	var array_column := column_or_kind is Dictionary \
		and is_array_column(column_or_kind)
	if value == null or (value is String
			and str(value).strip_edges() == ""):
		out["ok"] = true
		out["empty"] = true
		out["value"] = [] if array_column else ""
		return out
	if value is Array:
		if not array_column and kind != "":
			out["error"] = "Expected one %s path, got an array of %d" % [
				kind, (value as Array).size()]
			return out
		var values: Array = []
		var checks: Array = []
		for item in value:
			var one := check_value(item, kind, options)
			checks.append(one)
			if not bool(one.ok):
				out["checks"] = checks
				out["error"] = str(one.error)
				return out
			if not bool(one.empty):
				values.append(str(one.value))
		out["ok"] = true
		out["empty"] = values.is_empty()
		out["value"] = values
		out["checks"] = checks
		return out
	if value is Resource:
		var res := value as Resource
		var actual := kind_of_resource(res)
		out["checks"] = [{"ok": _kind_fits(actual, kind),
			"resource_class": res.get_class(), "kind": actual,
			"path": res.resource_path}]
		if not _kind_fits(actual, kind):
			out["error"] = "not a %s: %s" % [kind, res.get_class()]
			return out
		if res.resource_path == "":
			out["error"] = "%s has no file path; save it before storing it in a cell" % res.get_class()
			return out
		out["ok"] = true
		out["value"] = res.resource_path
		return out
	if value is String or value is StringName:
		var check := check_path(str(value), kind, options)
		out["checks"] = [check]
		out["ok"] = bool(check.ok)
		out["error"] = str(check.error)
		out["empty"] = bool(check.empty)
		if bool(check.ok) and not bool(check.empty):
			var resolved := str(check.resolved_path)
			out["value"] = resolved if resolved.begins_with("res://") \
				or resolved.begins_with("user://") \
				else str(check.path)
		return out
	out["error"] = "Not a resource path: %s (%s)" % [
		DatumText._bounded_text(value),
		type_string(typeof(value))]
	return out

## Preview metadata for a picker tile / tooltip / inspector
## line. Accepts a path String or a Resource. Never refuses
## outright for a broken path — a preview must still say
## what it can — so ok means "this fits the expected kind
## and loaded", while the fields describe whatever was
## found: {ok, error, kind, path, resolved_path, file_name,
## extension, exists, size_bytes (-1 unknown), uid,
## resource_class, texture_size (Vector2i, zero when not a
## texture), scene_root_type, scene_node_count,
## audio_length (-1 when not audio), summary (one line)}.
## A texture file that has not been imported yet still
## reports its pixel size, read from the image itself.
static func preview_metadata(value: Variant,
		expected: String = "") -> Dictionary:
	var out := {"ok": false, "error": "", "kind": expected,
		"path": "", "resolved_path": "", "file_name": "",
		"extension": "", "exists": false, "size_bytes": -1,
		"uid": "", "resource_class": "",
		"texture_size": Vector2i.ZERO, "scene_root_type": "",
		"scene_node_count": 0, "audio_length": -1.0,
		"summary": ""}
	var res: Resource = null
	var path := ""
	if value is Resource:
		res = value as Resource
		path = res.resource_path
	elif value is String or value is StringName:
		path = str(value).strip_edges()
	elif value != null:
		out["error"] = "Not a resource path: %s (%s)" % [
			DatumText._bounded_text(value),
			type_string(typeof(value))]
		out["summary"] = str(out.error)
		return out
	if path == "" and res == null:
		out["ok"] = true
		out["summary"] = "(empty)"
		return out
	var normalized := DatumText._normalize_resource_path(path)
	var resolved := DatumText._resolved_resource_path(path) \
		if path != "" else ""
	out["path"] = normalized
	out["resolved_path"] = resolved
	out["file_name"] = resolved.get_file()
	out["extension"] = resolved.get_extension().to_lower()
	out["exists"] = res != null \
		or DatumText._resource_exists(path) \
		or (resolved != "" and FileAccess.file_exists(resolved))
	if resolved.begins_with("res://"):
		out["uid"] = ResourceUID.path_to_uid(resolved)
	var disk_path := resolved
	if disk_path != "" and FileAccess.file_exists(disk_path):
		var f := FileAccess.open(disk_path, FileAccess.READ)
		if f != null:
			out["size_bytes"] = f.get_length()
			f.close()
	if res == null and bool(out.exists) and path != "" \
			and ResourceLoader.exists(normalized):
		res = load(normalized) as Resource
		if res == null:
			out["error"] = "resource could not be loaded: " \
				+ DatumText._bounded_text(path)
	if res != null:
		out["resource_class"] = res.get_class()
		var actual := kind_of_resource(res)
		if expected == "":
			out["kind"] = actual
		if res is Texture2D:
			var tex := res as Texture2D
			out["texture_size"] = Vector2i(tex.get_width(),
				tex.get_height())
		elif res is PackedScene:
			var state := (res as PackedScene).get_state()
			if state != null and state.get_node_count() > 0:
				out["scene_root_type"] = state.get_node_type(0)
				out["scene_node_count"] = state.get_node_count()
		elif res is AudioStream:
			out["audio_length"] = (res as AudioStream).get_length()
		if expected != "" and not _kind_fits(actual, expected):
			out["error"] = "not a %s: %s (it is %s)" % [
				expected, DatumText._bounded_text(path),
				res.get_class()]
	if (out.texture_size as Vector2i) == Vector2i.ZERO \
			and str(out.extension) in ["png", "jpg", "jpeg",
				"webp", "bmp", "tga"] \
			and disk_path != "" \
			and FileAccess.file_exists(disk_path):
		# Unimported image (just dropped into the project):
		# load() has nothing for it yet, the pixels do.
		var img := Image.load_from_file(
			ProjectSettings.globalize_path(disk_path)
			if disk_path.begins_with("res://")
			or disk_path.begins_with("user://") else disk_path)
		if img != null and not img.is_empty():
			out["texture_size"] = img.get_size()
			if expected == "" and str(out.kind) == "":
				out["kind"] = "texture"
	if str(out.kind) == "":
		var check := check_path(path, "",
			{"must_exist": false, "load_check": false})
		out["kind"] = str(check.kind)
	out["ok"] = str(out.error) == "" and bool(out.exists)
	out["summary"] = _preview_summary(out)
	return out

static func _preview_summary(meta: Dictionary) -> String:
	var name := str(meta.file_name)
	if name == "":
		name = str(meta.resource_class)
	if name == "":
		return "(empty)"
	var parts: Array = [name]
	var size: Vector2i = meta.texture_size
	if size != Vector2i.ZERO:
		parts.append("%dx%d" % [size.x, size.y])
	if str(meta.scene_root_type) != "":
		parts.append("%s root, %d %s" % [str(meta.scene_root_type),
			int(meta.scene_node_count),
			DatumText.plural(int(meta.scene_node_count),
				"node", "nodes")])
	if float(meta.audio_length) >= 0.0:
		parts.append("%.1fs" % float(meta.audio_length))
	if str(meta.resource_class) != "":
		parts.append(str(meta.resource_class))
	var bytes := int(meta.size_bytes)
	if bytes >= 0:
		if bytes >= 1024 * 1024:
			parts.append("%.1f MB" % (bytes / 1048576.0))
		elif bytes >= 1024:
			parts.append("%.1f KB" % (bytes / 1024.0))
		else:
			parts.append("%d B" % bytes)
	if not bool(meta.exists):
		parts.append("missing")
	return " · ".join(parts)

## --- drag and drop ---------------------------------------
## The editor's file drag is {"type": "files", "files":
## [...]}; an inspector resource drag is {"type": "resource",
## "resource": res}. Both, a bare path String and an Array
## of paths are read here, so a cell editor's _can_drop_data
## / _drop_data stay one-liners over can_drop() and
## cell_value_from_drag().

## Paths a drag payload carries, [] for payloads that carry
## none (scene nodes, text, ...). Resource payloads give
## their resource_path ("" for an unsaved resource, dropped).
static func paths_from_drag(data: Variant) -> Array:
	var out: Array = []
	if data is String or data is StringName:
		if str(data).strip_edges() != "":
			out.append(str(data).strip_edges())
		return out
	if data is Resource:
		var p := (data as Resource).resource_path
		if p != "":
			out.append(p)
		return out
	if data is Array:
		for item in data:
			out.append_array(paths_from_drag(item))
		return out
	if data is Dictionary:
		var type := str((data as Dictionary).get("type", ""))
		if type == "files":
			var files = (data as Dictionary).get("files", [])
			if files is Array or files is PackedStringArray:
				for f in files:
					if str(f).strip_edges() != "":
						out.append(str(f).strip_edges())
			return out
		if type == "resource":
			return paths_from_drag(
				(data as Dictionary).get("resource"))
		if (data as Dictionary).has("resource"):
			return paths_from_drag(
				(data as Dictionary).get("resource"))
		if (data as Dictionary).has("files"):
			return paths_from_drag({"type": "files",
				"files": (data as Dictionary).get("files")})
	return out

## The editor file-drag payload for paths, the inverse of
## paths_from_drag: dragging a filled cell out to another
## cell or the filesystem dock.
static func make_drag_data(paths: Array) -> Dictionary:
	var files: Array = []
	for p in paths:
		if str(p).strip_edges() != "":
			files.append(str(p).strip_edges())
	if files.is_empty():
		return {}
	return {"type": "files", "files": files}

## Drag payload for a stored cell value (path String or
## Array of paths), {} when the cell is empty.
static func drag_data_for_value(value: Variant) -> Dictionary:
	return make_drag_data(paths_from_drag(value))

## Why a drop would be refused, "" when it fits. For an
## array column at least one dropped file must fit; for a
## single cell the first file decides (the rest are ignored
## by cell_value_from_drag, as a one-path cell cannot hold
## them).
static func drop_issue(data: Variant,
		column_or_kind: Variant = "",
		options: Dictionary = {}) -> String:
	var paths := paths_from_drag(data)
	if paths.is_empty():
		return "Drop carries no file"
	var kind := _kind_of(column_or_kind)
	var array_column := column_or_kind is Dictionary \
		and is_array_column(column_or_kind)
	if array_column:
		for p in paths:
			if bool(check_path(str(p), kind, options).ok):
				return ""
		return str(check_path(str(paths[0]), kind, options).error)
	return str(check_path(str(paths[0]), kind, options).error)

static func can_drop(data: Variant,
		column_or_kind: Variant = "",
		options: Dictionary = {}) -> bool:
	return drop_issue(data, column_or_kind, options) == ""

## The cell value a drop stores: one path String for a
## single cell, an Array of the fitting paths for an array
## column. Returns {ok, error, value, rejected} where
## rejected names each dropped file that did not fit and
## why — ok is false when anything was rejected or nothing
## fit, but value still holds what did fit so the caller
## can store the good part and say what was left out.
static func cell_value_from_drag(data: Variant,
		column_or_kind: Variant = "",
		options: Dictionary = {}) -> Dictionary:
	var kind := _kind_of(column_or_kind)
	var array_column := column_or_kind is Dictionary \
		and is_array_column(column_or_kind)
	var out := {"ok": false, "error": "",
		"value": [] if array_column else "", "rejected": []}
	var paths := paths_from_drag(data)
	if paths.is_empty():
		out["error"] = "Drop carries no file"
		return out
	var fitting: Array = []
	var rejected: Array = []
	var considered: Array = paths if array_column else [paths[0]]
	for p in considered:
		var check := check_value(str(p), kind, options)
		if bool(check.ok) and not bool(check.empty):
			fitting.append(str(check.value))
		else:
			rejected.append({"path": str(p),
				"error": str(check.error)})
	out["rejected"] = rejected
	if fitting.is_empty():
		out["error"] = str(rejected[0].error) \
			if not rejected.is_empty() else "Drop carries no file"
		return out
	out["value"] = fitting if array_column else str(fitting[0])
	out["ok"] = rejected.is_empty()
	if not rejected.is_empty():
		out["error"] = "%d dropped %s did not fit: %s" % [
			rejected.size(),
			DatumText.plural(rejected.size(), "file", "files"),
			str(rejected[0].error)]
	return out
