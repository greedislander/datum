class_name Datum
extends RefCounted
## One-line access: var sword = Datum.row("res://data/weapons.tres", "sword")
static var _cache := {}
## One cache entry per file: "res://data//weapons.tres",
## "data/weapons.tres" (load() resolves it against res://) and the
## file's uid:// spelling are the same table, and reload_table()
## must not leave a stale instance cached under a variant spelling.
static func _key(path: String) -> String:
	path = path.strip_edges().replace("\\", "/")
	if path.is_empty(): return ""  # not "res://", which read as a table path
	# Pasted Windows / short spellings of the same file must share
	# one cache entry: "res:\data\weapons.tres", "res:/data/…" and
	# "res:data/…" are "res://data/…" (load() itself refuses the
	# short forms, so without this they read as a missing table).
	# The scheme's case is part of the spelling, not the file:
	# "RES://data/weapons.tres" / "User:…" / "UID://…" read as a
	# missing table too, so the scheme is matched case-insensitively
	# and rewritten lower-case (the rest of the path — a uid payload
	# included — keeps its case; file names stay case-sensitive).
	var lower := path.to_lower()
	for scheme in ["res", "user", "uid"]:
		if lower.begins_with(scheme + "://"):
			path = scheme + "://" + path.substr(scheme.length() + 3)
			break
		if scheme != "uid" and lower.begins_with(scheme + ":/"):
			path = scheme + "://" + path.substr(scheme.length() + 2)
			break
		if scheme != "uid" and lower.begins_with(scheme + ":"):
			path = scheme + "://" + path.substr(scheme.length() + 1)
			break
	# An unexpanded shell/OS spelling ("~/...", "$HOME/...",
	# "C:...", a UNC share off Windows) stays as written so
	# _scheme_issue refuses it by name instead of the key
	# inventing res://~/... or /C:...; a UNC share on
	# Windows keeps its "//" identity.
	if DatumText._path_spelling_issue(path) != "":
		return path
	if path.begins_with("//"):
		return "//" + path.substr(2).simplify_path()
	if path.begins_with("uid://"):
		var id := ResourceUID.text_to_id(path)
		if id >= 0 and ResourceUID.has_id(id):
			path = ResourceUID.get_id_path(id)
	elif not path.contains("://") and not path.begins_with("/") \
			and not (path.length() > 1 and path[1] == ":"):
		path = "res://" + path
	path = path.simplify_path()
	# A symlinked file/folder is the same table as its target:
	# two cache entries let a stale copy saved second silently
	# clobber the first copy's edit. Canonicalize through the
	# link (a climb above res:// keeps its spelling, so the
	# escape refusal below still judges it).
	if _escapes_project(path):
		return path
	return DatumText._canonical_file_path(path)
## simplify_path() keeps a leading "../" under res://, and load()
## follows it out of the project: "res://../demo/data/weapons.tres"
## loaded the same file under a second cache key, so reload_table()
## on the canonical path left the escape spelling serving stale
## rows. A res:// path that climbs above res:// is no table.
static func _escapes_project(key: String) -> bool:
	if not key.begins_with("res://"): return false
	var rest := key.substr(6)
	return rest == ".." or rest.begins_with("../")
## A .tres/.res whose bytes are not a resource at all
## (zero-byte, merge-conflict markers, a text file renamed)
## would make load() spam engine ERRORs on every read,
## looking like an addon crash. Sniff the format header
## first and refuse silently. Only the header: a file with
## a valid header but a corrupt body still errors inside
## load(). A file that cannot be opened directly (remapped
## in an export) is left to load() to judge.
## The header block of a text resource: leading BOM / blank
## space / ";" comment lines skipped (however long they
## run, up to a 4 MB trivia cap), then "[gd_resource"
## through the ext_resource lines, stopping at
## [sub_resource] / [resource]. "" when the file is not a
## text resource, null when it cannot be opened directly
## (remapped in an export; load() judges those). A fixed
## 8 KB window would refuse a valid file whose header sits
## past long leading comments, and an anywhere-in-4 KB
## sniff would count a plain Resource that merely mentions
## datum_table.gd in a metadata string.
static func _tres_header(path: String) -> Variant:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return null
	var text := ""
	var total := 0
	var in_comment := false
	while total < 4194304:
		var chunk := f.get_buffer(65536)
		if chunk.is_empty(): break
		total += chunk.size()
		text += chunk.get_string_from_utf8()
		if in_comment:
			# A comment line longer than one chunk: its
			# continuation is still comment, not content.
			var nl0 := text.find("\n")
			if nl0 < 0:
				text = ""
				if f.eof_reached(): break
				continue
			text = text.substr(nl0 + 1)
			in_comment = false
		if text.begins_with("\ufeff"): text = text.substr(1)
		var i := 0
		while i < text.length():
			var ch := text[i]
			if ch in [" ", "\t", "\n", "\r"]:
				i += 1
			elif ch == ";":
				var nl := text.find("\n", i)
				if nl < 0:
					in_comment = true
					i = text.length()
					break
				i = nl + 1
			else:
				break
		if i >= text.length():
			text = ""
			if f.eof_reached(): break
			continue
		text = text.substr(i)
		if not text.begins_with("[gd_resource"):
			if "[gd_resource".begins_with(text) \
					and not f.eof_reached():
				continue  # header split across chunks
			f.close()
			return ""
		while text.find("\n[resource]") < 0 \
				and text.find("\n[sub_resource") < 0 \
				and text.length() < 65536 \
				and not f.eof_reached():
			var more := f.get_buffer(65536)
			if more.is_empty(): break
			text += more.get_string_from_utf8()
		f.close()
		return text
	f.close()
	return ""
static func _has_resource_header(path: String) -> bool:
	var ext := path.get_extension().to_lower()
	if ext != "tres" and ext != "res": return true
	if ext == "res":
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null: return true
		var head := f.get_buffer(8192)
		f.close()
		return head.size() >= 4 and head.slice(0, 4).get_string_from_ascii() == "RSRC"
	var header: Variant = _tres_header(path)
	return header == null or str(header) != ""
## A loaded table whose stored fields were wrong-typed
## (rows/columns/table_name/editor_meta in a hand-edited
## .tres) is missing that data: refuse it by name instead
## of handing back a silently empty table a later
## save_table() would write over the file. Returns the
## table when clean, null (with a warning) when not.
static func _checked(t: DatumTable, path: String) -> DatumTable:
	if t:
		t._record_load_type_issues(
			DatumTable._tres_raw_field_issues(path))
	if t and not t.load_type_issues().is_empty():
		push_warning("Datum: refusing to load %s — %s"
			% [path, str(t.load_type_issues()[0])])
		return null
	return t

## The cached key naming the same file as `path` under
## another name (a hard link), or "". Canonical spellings
## already share one key; a hard-linked name cannot fold
## lexically, so the cache is asked by file identity.
static func _cached_alias(path: String) -> String:
	for key in _cache:
		if str(key) != path \
				and DatumText._same_file(str(key), path):
			return str(key)
	return ""

## Cache `t` under `path`, re-pointing any hard-linked
## alias key at the same object: one file, one live table,
## whichever name a save/reload/load came through.
static func _cache_put(path: String, t: DatumTable) -> void:
	for key in _cache.keys():
		if str(key) != path \
				and DatumText._same_file(str(key), path):
			_cache[key] = t
	_cache[path] = t

static func table(path: String) -> DatumTable:
	path = _key(path)
	if path.is_empty() or _escapes_project(path) \
			or DatumText._scheme_issue(path) != "":
		return null
	if _cache.has(path): return _cache[path]
	var alias := _cached_alias(path)
	if alias != "":
		_cache[path] = _cache[alias]
		return _cache[path]
	# .datum is not a Godot resource: load() refuses
	# the extension and ResourceLoader.exists() answers false,
	# so the binary path reads it (corrupt/missing = null, no
	# engine error spam, never cached so a fixed file retries).
	if path.get_extension().to_lower() == DatumTable.BINARY_EXTENSION:
		var loaded := DatumTable.load_binary(path)
		var bt: DatumTable = loaded.table
		if bt: _cache_put(path, bt)
		return bt
	# exists() first: load() on a missing path spams engine errors.
	# _resource_exists, not ResourceLoader.exists: the latter also
	# spams an ERROR for an unrecognized uid:// path.
	if not DatumTable._resource_exists(path): return null
	if not _has_resource_header(path): return null
	# Outside the editor, bypass Godot's resource cache
	# like reload_table and the ref-target loader do:
	# plain load() handed back the same object after
	# clear_cache(), so an unsaved mutation survived the
	# documented "next read loads from disk" and a later
	# save_table() persisted it. The editor keeps live
	# load() semantics — the possibly-unsaved editor
	# object is the truth there.
	var loaded: DatumTable
	if Engine.is_editor_hint():
		loaded = load(path) as DatumTable
	else:
		loaded = ResourceLoader.load(path, "",
			ResourceLoader.CACHE_MODE_IGNORE) as DatumTable
	var t := _checked(loaded, path)
	if t: _cache_put(path, t)
	return t
## Drop the cached copy and load the file again (e.g. after it changed
## on disk). Existing references keep the old table.
static func reload_table(path: String) -> DatumTable:
	path = _key(path)
	# Every name of the same file reloads together: erasing
	# only this spelling left a hard-linked alias serving
	# the stale object (and its save clobbering the reload).
	var stale: Variant = _cache.get(path)
	for key in _cache.keys():
		if str(key) == path \
				or (stale != null and _cache[key] == stale) \
				or DatumText._same_file(str(key), path):
			_cache.erase(key)
	if path.is_empty() or _escapes_project(path) \
			or DatumText._scheme_issue(path) != "":
		return null
	if path.get_extension().to_lower() == DatumTable.BINARY_EXTENSION:
		var loaded := DatumTable.load_binary(path)
		var bt: DatumTable = loaded.table
		if bt: _cache_put(path, bt)
		return bt
	if not DatumTable._resource_exists(path) \
			or not _has_resource_header(path): return null
	var t := _checked(ResourceLoader.load(path, "",
			ResourceLoader.CACHE_MODE_IGNORE) as DatumTable, path)
	if t: _cache_put(path, t)
	return t
static func row(path: String, row_id: String) -> Dictionary:
	var t := table(path)
	return t.get_row(row_id) if t else {}
static func rows(path: String) -> Array:
	var t := table(path)
	return t.all_rows() if t else []
static func row_ids(path: String) -> Array:
	var t := table(path)
	return t.row_ids() if t else []
static func has_row(path: String, row_id: String) -> bool:
	var t := table(path)
	return t.has_row(row_id) if t else false
## One cell: var dmg = Datum.cell(path, "sword", "damage", 0)
static func cell(path: String, row_id: String, col_name: String, fallback: Variant = null) -> Variant:
	var t := table(path)
	return t.get_cell(row_id, col_name, fallback) if t else fallback
## Roll a random_range cell (uniform in [min, max], NAN when the
## table/row/column is missing or the cell is not a valid range).
static func roll_range(path: String, row_id: String, col_name: String,
		rng: RandomNumberGenerator = null) -> float:
	var t := table(path)
	return t.roll_range(row_id, col_name, rng) if t else NAN
## Sample a curve cell value directly (the cell's easing bends
## the fraction, absent = linear; clamped; NAN when
## invalid/empty) — DatumTable.sample_curve_cell.
static func sample_curve_cell(cell: Variant, x: float) -> float:
	return DatumTable.sample_curve_cell(cell, x)
## The easing a curve cell samples with ("linear" when it
## carries none, "" when invalid) — DatumTable.curve_cell_easing.
static func curve_cell_easing(cell: Variant) -> String:
	return DatumTable.curve_cell_easing(cell)
## Sample a gradient cell value directly (linear, clamped;
## transparent black when invalid/empty).
static func sample_gradient_cell(cell: Variant, t: float) -> Color:
	return DatumTable.sample_gradient_cell(cell, t)
## Sample one row's curve cell in a table file, easing included
## (NAN when the table/row/column is missing or the column is
## not a curve).
static func sample_curve_value(path: String, row_id: String,
		col_name: String, x: float) -> float:
	var t := table(path)
	return t.sample_curve_value(row_id, col_name, x) if t else NAN
## Sample one row's gradient cell in a table file (transparent
## black when missing or not a gradient column).
static func sample_gradient_value(path: String, row_id: String,
		col_name: String, t: float) -> Color:
	var tb := table(path)
	return tb.sample_gradient_value(row_id, col_name, t) if tb \
		else Color(0, 0, 0, 0)
## Table metadata stored in the file (editor "cond_rules" /
## "locked", or game data): whole Dictionary copy, one key, set
## and erase. Set/erase mutate the cached table only — save_table
## persists, like every mutator here.
static func editor_meta(path: String) -> Dictionary:
	var t := table(path)
	return t.editor_meta_copy() if t else {}
static func get_editor_meta(path: String, key: String,
		fallback: Variant = null) -> Variant:
	var t := table(path)
	return t.get_editor_meta(key, fallback) if t else fallback
static func set_editor_meta(path: String, key: String,
		value: Variant) -> String:
	var t := table(path)
	return t.set_editor_meta(key, value) if t \
		else "No such table: " + _key(path)
static func erase_editor_meta(path: String, key: String) -> bool:
	var t := table(path)
	return t.erase_editor_meta(key) if t else false
static func find_rows(path: String, col_name: String, value: Variant) -> Array:
	var t := table(path)
	return t.find_rows(col_name, value) if t else []
static func find_first(path: String, col_name: String, value: Variant) -> Dictionary:
	var t := table(path)
	return t.find_first(col_name, value) if t else {}
static func count_rows(path: String, col_name: String, value: Variant) -> int:
	var t := table(path)
	return t.count_rows(col_name, value) if t else 0
## ANDed filter conditions; {ok, error, rows} as DatumTable.query_rows.
static func query_rows(path: String, conditions: Array) -> Dictionary:
	var t := table(path)
	return t.query_rows(conditions) if t else {"ok": false, "error": "No such table: " + _key(path), "rows": []}
## Compile query conditions once, test many row Dictionaries
## against them with row_matches_query (the pair behind
## query_rows); shapes as the DatumTable methods of the same names.
static func compile_query(path: String, conditions: Array) -> Dictionary:
	var t := table(path)
	return t.compile_query(conditions) if t else {"ok": false, "error": "No such table: " + _key(path), "compiled": []}
static func row_matches_query(path: String, row_dict: Dictionary,
		compiled: Array) -> bool:
	var t := table(path)
	return t.row_matches_query(row_dict, compiled) if t else false
static func sorted_rows(path: String, col_name: String, ascending: bool = true) -> Array:
	var t := table(path)
	return t.sorted_rows(col_name, ascending) if t else []
## One-line array cell: var tags = Datum.array_value(path, "sword", "tags")
static func array_value(path: String, row_id: String, col_name: String) -> Array:
	var t := table(path)
	return t.array_value(row_id, col_name) if t else []
## Load the resource a texture/scene/resource path cell points at.
static func resource_value(path: String, row_id: String, col_name: String) -> Resource:
	var t := table(path)
	return t.resource_value(row_id, col_name) if t else null
static func has_element(path: String, row_id: String, col_name: String, value: Variant) -> bool:
	var t := table(path)
	return t.has_element(row_id, col_name, value) if t else false
## Referenced row of a ref cell ({} when empty/missing).
static func resolve_ref(path: String, row_id: String, col_name: String) -> Dictionary:
	var t := table(path)
	return t.resolve_ref(row_id, col_name) if t else {}
## Row ids a ref column may point at (for dropdowns/validation).
static func ref_ids(path: String, col_name: String) -> Array:
	var t := table(path)
	return t.ref_ids(col_name) if t else []
## Rename a row in the cached table and rewrite ref / array-of-ref
## cells pointing at it in this table and each referrer (a table
## path or DatumTable); shape as DatumTable.rename_row_everywhere.
## All-or-nothing, mutates the cached tables only — nothing is
## saved, and reload_table(path) discards the change. Tables not
## named as referrers are not scanned.
static func rename_row_everywhere(path: String, old_id: String,
		new_id: String, referrers: Array = []) -> Dictionary:
	var out := {"ok": false, "error": "", "old_id": old_id,
		"new_id": new_id.strip_edges(), "renamed": false,
		"rewritten_cells": 0, "rewritten_elements": 0,
		"default_rewrites": 0, "tables": [], "excluded": [],
		"issues": []}
	var t := table(path)
	if not t:
		out["error"] = "No such table: " + _key(path)
		return out
	var refs: Array = []
	for entry in referrers:
		if entry is DatumTable:
			refs.append(entry)
		elif entry is String or entry is StringName:
			var rt := table(str(entry))
			if not rt:
				out["error"] = "No such table: " + _key(str(entry))
				return out
			refs.append(rt)
		else:
			out["error"] = "rename_row_everywhere referrers must be table paths or DatumTable objects"
			return out
	return t.rename_row_everywhere(old_id, new_id, refs)
## Change a column's type in the cached table, converting every
## cell and the default; shape and refusals as
## DatumTable.change_column_type (options / element_type /
## ref_table null keeps the spec's or current column's).
## All-or-nothing, mutates the cached table only — nothing is
## saved, and reload_table(path) discards the change.
static func change_column_type(path: String, col_name: String,
		new_type: String, options: Variant = null,
		element_type: Variant = null,
		ref_table: Variant = null, inner_type: Variant = null,
		fields: Variant = null) -> Dictionary:
	var out := {"ok": false, "error": "", "column": col_name,
		"old_type": "", "new_type": new_type.strip_edges(),
		"converted_cells": 0, "missing_cells": 0,
		"dropped_constraints": [], "preserved_invalid_cells": 0,
		"excluded": [], "issues": [], "issue_count": 0}
	var t := table(path)
	if not t:
		out["error"] = "No such table: " + _key(path)
		out["issues"] = [out["error"]]
		out["issue_count"] = 1
		return out
	return t.change_column_type(col_name, new_type, options,
		element_type, ref_table, inner_type, fields)
## Composite lookup over a stack of tables, base
## first, patch tables after: later tables
## override earlier ones per stored cell, sparse patch rows
## leave other base cells standing, and nothing is merged into
## or saved over any source — see DatumTable.composite_row for the
## full semantics. Each source is a table path or a DatumTable.
## All-or-nothing sources: one missing/invalid source (or an
## empty stack) reads as {}/[]/fallback, never a partial stack
## silently missing a layer; filter optional layers with
## table(path) != null before calling.
static func _composite_tables(sources: Array) -> Array:
	var out: Array = []
	for entry in sources:
		if entry is DatumTable:
			out.append(entry)
		elif entry is String or entry is StringName:
			var t := table(str(entry))
			if not t: return []
			out.append(t)
		else:
			return []
	return out
static func composite_row(sources: Array, row_id: String) -> Dictionary:
	return DatumTable.composite_row(_composite_tables(sources), row_id)
static func composite_rows(sources: Array) -> Array:
	return DatumTable.composite_rows(_composite_tables(sources))
static func composite_row_ids(sources: Array) -> Array:
	return DatumTable.composite_row_ids(_composite_tables(sources))
static func composite_cell(sources: Array, row_id: String,
		col_name: String, fallback: Variant = null) -> Variant:
	return DatumTable.composite_cell(_composite_tables(sources),
		row_id, col_name, fallback)
static func filter_rows(path: String, predicate: Callable) -> Array:
	var t := table(path)
	return t.filter_rows(predicate) if t else []
static func column_names(path: String) -> Array:
	var t := table(path)
	return t.column_names() if t else []
## One column's schema as a deep COPY ({} when the table/column
## is missing), like DatumTable.get_column: handing the cached
## table's live schema to game code would let a stray write
## rename/retype the column for every later read.
static func get_column(path: String, col_name: String) -> Dictionary:
	var t := table(path)
	if not t: return {}
	return t.get_column(col_name)  # already a deep copy
static func has_column(path: String, col_name: String) -> bool:
	var t := table(path)
	return t.has_column(col_name) if t else false
## Column categories (editor grouping; see DatumTable.categories).
static func categories(path: String) -> Array:
	var t := table(path)
	return t.categories() if t else []
static func column_category(path: String, col_name: String) -> String:
	var t := table(path)
	return t.column_category(col_name) if t else ""
static func columns_in_category(path: String, category: String) -> Array:
	var t := table(path)
	return t.columns_in_category(category) if t else []
## Mutates the cached table only — nothing is saved (save_table
## writes it back, reload_table discards it), like the other
## mutator wrappers. "" = ok.
static func set_column_category(path: String, col_name: String,
		category: String) -> String:
	var t := table(path)
	return t.set_column_category(col_name, category) if t \
		else "No such table: " + _key(path)
static func row_count(path: String) -> int:
	var t := table(path)
	return t.row_count() if t else 0
static func column_count(path: String) -> int:
	var t := table(path)
	return t.column_count() if t else 0
## Validation issues ([] = valid; ["No such table: ..."] when missing).
static func validate(path: String) -> Array:
	var t := table(path)
	return t.validate() if t else ["No such table: " + _key(path)]
## validate() plus a custom per-row hook for cross-field rules;
## hook(row, table) returns ""/null/[]/true, an issue String, an
## Array of them, or false — see DatumTable.validate_with.
static func validate_with(path: String, hook: Callable) -> Array:
	var t := table(path)
	return t.validate_with(hook) if t else ["No such table: " + _key(path)]
## Missing-translation report for <field>_<locale> string
## columns; shape as DatumTable.missing_translations.
static func missing_translations(path: String,
		locales: Array) -> Dictionary:
	var t := table(path)
	if not t:
		return {"ok": false, "error": "No such table: " + _key(path),
			"locales": locales.duplicate(), "fields": [], "checked_rows": 0,
			"missing_count": 0, "missing": [],
			"text": "No such table: " + _key(path)}
	return t.missing_translations(locales)
## True when a .tres file's header names DatumTable as its script
## class (or datum_table.gd as its script), so folder validation
## can skip other resources without loading them. A DatumTable
## subclass saved under its own script_class is not sniffed
## and is reported skipped, never silently validated.
static func _bytes_contain(haystack: PackedByteArray,
		needle: String) -> bool:
	var n := needle.to_utf8_buffer()
	if n.is_empty() or haystack.size() < n.size():
		return false
	var at := haystack.find(n[0])
	while at >= 0 and at + n.size() <= haystack.size():
		if haystack.slice(at, at + n.size()) == n:
			return true
		at = haystack.find(n[0], at + 1)
	return false
## 1 = a Datum file, 0 = some other resource,
## -1 = cannot be opened at all. Reading -1 as 0 would skip
## an unreadable (chmod-000) table as "not a Datum" and
## let validate_folder pass CI green over the tables it
## could read.
static func _table_file_state(path: String) -> int:
	if path.get_extension().to_lower() == "res":
		# A binary resource's string table sits near the head and names its
		# script class + exported properties. Every .res would otherwise
		# count as a table, so a plain Resource .res would be reported as an
		# invalid Datum instead of skipped like other resources.
		var rf := FileAccess.open(path, FileAccess.READ)
		if rf == null: return -1
		var rhead := rf.get_buffer(262144)
		rf.close()
		return 1 if _bytes_contain(rhead, "DatumTable") \
			and _bytes_contain(rhead, "table_name") \
			and _bytes_contain(rhead, "columns") \
			and _bytes_contain(rhead, "rows") else 0
	if path.get_extension().to_lower() == DatumTable.BINARY_EXTENSION:
		var bf := FileAccess.open(path, FileAccess.READ)
		if bf == null: return -1
		var magic := bf.get_buffer(4).get_string_from_ascii()
		bf.close()
		return 1 if magic == DatumTable.BINARY_MAGIC else 0
	var header: Variant = _tres_header(path)
	if header == null: return -1
	if str(header) == "": return 0
	# Line-based, not substring: a header COMMENT mentioning
	# datum_table.gd / script_class="DatumTable" counted a plain
	# Resource as a Datum (invalid instead of skipped).
	for line in str(header).split("\n"):
		var t := line.strip_edges()
		if t.begins_with("[gd_resource") \
				and t.contains("script_class=\"DatumTable\""):
			return 1
		if t.begins_with("[ext_resource") \
				and t.contains("datum_table.gd"):
			return 1
	return 0

## Sort one candidate file into found/skipped for
## validate_folder. A file that cannot be opened is an
## incomplete scan, never a quiet skip — unless it still
## loads as a table (a remapped export resource cannot
## be opened directly, but load() judges it).
static func _classify_table_file(path: String,
		found: Array, skipped: Array) -> void:
	var state := _table_file_state(path)
	if state == 1:
		found.append(path)
	elif state == -1:
		# Only an exported game's res:// remap can be
		# unopenable yet loadable; in the editor (CI) and
		# under user:// / absolute paths an unopenable
		# file is simply unreadable, and load() over it
		# would only spam engine ERRORs.
		var remapped := path.begins_with("res://") \
			and not OS.has_feature("editor")
		if remapped and table(path):
			found.append(path)
		else:
			skipped.append({"path": path,
				"reason": "cannot open file; not scanned"})
	else:
		skipped.append({"path": path,
			"reason": "not a Datum table"})
## Directory identity with link components resolved, so a
## symlink cycle (sub/loop -> the scan root) is recognised as
## the same directory instead of being walked to the depth
## cap and counting its tables many times.
static func _canonical_dir(dir: String) -> String:
	var path := ProjectSettings.globalize_path(dir) \
		if dir.begins_with("res://") or dir.begins_with("user://") \
		else dir
	path = path.replace("\\", "/").simplify_path()
	for _round in 40:
		var parts := path.split("/")
		var prefix := ""
		var resolved := false
		for i in parts.size():
			prefix = str(parts[i]) if i == 0 \
				else prefix + "/" + str(parts[i])
			if prefix == "" or prefix.ends_with(":"):
				continue
			var probe := DirAccess.open(prefix.get_base_dir())
			if probe != null and probe.is_link(prefix):
				var target := probe.read_link(prefix)
				if not target.begins_with("/") \
						and not (target.length() > 1
							and target[1] == ":"):
					target = prefix.get_base_dir() + "/" + target
				var rest := "/".join(parts.slice(i + 1))
				path = (target + ("/" + rest if rest != "" else "")) \
					.replace("\\", "/").simplify_path()
				resolved = true
				break
		if not resolved:
			break
	return path
static func _scan_tables(dir: String, recursive: bool,
		depth: int, found: Array, skipped: Array,
		visited: Dictionary = {}) -> void:
	if depth > 32:
		# Silently stopping here let validate_folder pass on
		# a subset; name the unscanned subtree instead.
		skipped.append({"path": dir,
			"reason": "past the 32-level scan depth; not scanned"})
		return
	var canonical := _canonical_dir(dir)
	for seen_dir in visited:
		if str(seen_dir) != canonical \
				and DatumText._same_file(str(seen_dir), canonical):
			visited[canonical] = true
			skipped.append({"path": dir,
				"reason": "already scanned (same directory via another path)"})
			return
	if visited.has(canonical):
		skipped.append({"path": dir,
			"reason": "already scanned (same directory via another path)"})
		return
	visited[canonical] = true
	var d := DirAccess.open(dir)
	if d != null:
		# Hidden folders hold tables too; .godot/.git are
		# skipped by name below, like .godot always was.
		d.include_hidden = true
	if d == null:
		skipped.append({"path": dir, "reason": "cannot open directory"})
		return
	var names: Array = []
	d.list_dir_begin()
	var entry := d.get_next()
	while entry != "":
		if entry != "." and entry != "..": names.append(entry)
		entry = d.get_next()
	d.list_dir_end()
	names.sort()
	var base := dir if dir.ends_with("/") else dir + "/"
	for name in names:
		var path: String = base + name
		if d.dir_exists(name):
			if recursive and name not in [".godot", ".git"]:
				_scan_tables(path, recursive, depth + 1,
					found, skipped, visited)
		elif name.get_extension().to_lower() in ["tres", "res", "datum"]:
			_classify_table_file(path, found, skipped)
## The table as it stands on disk, for validate_folder:
## judging the cached copy let a CI gate pass on an
## unsaved in-memory fix while the file stayed invalid
## (and fail a valid file over an unsaved break). The
## disk copy is loaded beside the cache, never into it,
## so cached unsaved work survives the scan. The editor
## keeps live load() semantics, like table().
static func _disk_table(path: String) -> DatumTable:
	if Engine.is_editor_hint():
		return table(path)
	if path.get_extension().to_lower() == DatumTable.BINARY_EXTENSION:
		return DatumTable.load_binary(path).table
	if not DatumTable._resource_exists(path) \
			or not _has_resource_header(path):
		return null
	return _checked(ResourceLoader.load(path, "",
		ResourceLoader.CACHE_MODE_IGNORE) as DatumTable, path)

## Validate every Datum in a folder (or one table file):
## the folder-of-tables report for CI and pre-release checks.
## Scans recursively for .tres/.res/.datum Datum (other resources
## are listed in `skipped`, never loaded), judges each file
## as it stands on disk (not the cached copy), runs its
## validate() — which already cross-checks ref cells against
## their target tables, so dangling references surface with the
## file that holds them — and, when `locales` names two or
## more, folds missing-translation entries into that table's
## issues (a single/duplicated locale fails by name instead
## of silently skipping the check; an incomplete scan past
## the depth cap or into an unreadable directory fails too). Returns {ok, error, folder, recursive, table_count,
## valid_tables, invalid_tables, issue_count, tables: [{path,
## table_name, rows, valid, issue_count, issues,
## invalid_rows}], skipped: [{path, reason}], text}; text is
## the human/CI report, one block per file. ok means at least
## one table was found and every table is valid: a missing
## folder or a folder with no Datum is a failure, not a
## vacuous pass, so a typo'd CI path cannot go green.
static func validate_folder(folder: String,
		recursive: bool = true, locales: Array = []) -> Dictionary:
	var out := {"ok": false, "error": "", "folder": folder,
		"recursive": recursive, "table_count": 0,
		"valid_tables": 0, "invalid_tables": 0, "issue_count": 0,
		"tables": [], "skipped": [], "text": ""}
	var key := _key(folder)
	var found: Array = []
	var skipped: Array = []
	# An empty folder scanned the filesystem root
	# (DirAccess answers "" as a directory and the walk
	# built "/name" paths): CI could pass on tables the
	# caller never named, after walking the whole tree.
	if key.is_empty():
		out["error"] = "validate_folder needs a folder path"
		out["text"] = out["error"]
		return out
	if _escapes_project(key):
		out["error"] = "Folder escapes the project: " + key
		out["text"] = out["error"]
		return out
	var scheme_issue := DatumText._scheme_issue(key)
	if scheme_issue != "":
		out["error"] = scheme_issue
		out["text"] = out["error"]
		return out
	# A single (or duplicated-away) locale would otherwise be silently
	# ignored: missing_translations needs two, so the CI check the caller
	# asked for would never run and the folder would pass.
	var locale_error := ""
	if not locales.is_empty():
		# A non-string entry would otherwise clean away silently: ["en",
		# "ar", 42] would pass CI green on a locale that was never checked.
		locale_error = DatumTable._locales_issue(locales)
		if locale_error == "" \
				and DatumTable._clean_locales(locales).size() < 2:
			locale_error = "validate_folder locales needs at least " \
				+ "two distinct locales, got %s" % str(locales)
	if key.get_extension().to_lower() in ["tres", "res", "datum"] \
			and FileAccess.file_exists(key):
		_classify_table_file(key, found, skipped)
	elif DirAccess.dir_exists_absolute(key):
		_scan_tables(key, recursive, 0, found, skipped)
	else:
		out["error"] = "No such folder: " + key
		out["text"] = out["error"]
		return out
	found.sort()
	# One file reached through a symlink and by its real name
	# is one table: counting both doubled table/issue counts
	# (the directory walk already dedupes linked folders).
	# Keep the canonical spelling when the scan found it.
	var by_real := {}
	for found_path in found:
		var canon := DatumText._canonical_file_path(str(found_path))
		if not by_real.has(canon) \
				or str(found_path) == canon:
			by_real[canon] = str(found_path)
	if by_real.size() < found.size():
		var kept: Array = []
		for found_path in found:
			var canon := DatumText._canonical_file_path(
				str(found_path))
			if str(by_real[canon]) == str(found_path) \
					and str(found_path) not in kept:
				kept.append(str(found_path))
			else:
				skipped.append({"path": str(found_path),
					"reason": "already scanned (same file via another path)"})
		found = kept
		found.sort()
	# Hard-linked names are one file with two directory
	# entries: canonical spelling cannot fold them, so the
	# scan counted (and judged) the one table twice. Keep
	# the first name, name the alias as skipped. Same size
	# first, so a folder of distinct tables pays no
	# pairwise equivalence tests.
	var deduped: Array = []
	for found_path in found:
		var alias_of := ""
		for kept_path in deduped:
			# get_size spams an engine ERROR on a pipe/
			# socket; only regular files can be hard links.
			if FileAccess.file_exists(str(kept_path)) \
					and FileAccess.file_exists(str(found_path)) \
					and FileAccess.get_size(str(kept_path)) \
					== FileAccess.get_size(str(found_path)) \
					and DatumText._same_file(str(kept_path),
						str(found_path)):
				alias_of = str(kept_path)
				break
		if alias_of != "":
			skipped.append({"path": str(found_path),
				"reason": "already scanned (same file as "
					+ alias_of + " via another path)"})
		else:
			deduped.append(found_path)
	found = deduped
	# Two table files in one folder whose names differ only
	# by case or unicode composition are two tables here
	# and one file on Windows / default macOS: a CI pass on
	# Linux shipped a project that overwrote one with the
	# other (or would not check out) there. Name the pair
	# and fail, like an incomplete scan.
	var collision := ""
	var by_identity := {}
	for found_path in found:
		var ident := str(found_path).get_base_dir() + "/" \
			+ DatumText._identity_key(str(found_path).get_file())
		if by_identity.has(ident):
			collision = "Table files %s and %s collide on a case-insensitive or unicode-normalizing filesystem; rename one" \
				% [by_identity[ident], found_path]
			break
		by_identity[ident] = str(found_path)
	var lines: Array = []
	var total_issues := 0
	for path in found:
		var t := _disk_table(path)
		var entry := {"path": path, "table_name": "", "rows": 0,
			"valid": false, "issue_count": 0, "issues": [],
			"invalid_rows": []}
		if not t:
			entry["issues"] = ["Could not be loaded as a Datum table"]
		else:
			entry["table_name"] = str(t.table_name)
			entry["rows"] = t.row_count()
			var report := t.validation_report()
			var issues: Array = report.issues.duplicate()
			entry["invalid_rows"] = report.invalid_rows
			if locales.size() >= 2:
				var loc := t.missing_translations(locales)
				if str(loc.error) != "":
					issues.append(str(loc.error))
				for m in loc.missing:
					issues.append("Missing %s translation: %s"
						% [m.locale, m.column if str(m.row) == ""
							else "%s.%s" % [m.row, m.column]])
			entry["issues"] = issues
		entry["issue_count"] = (entry["issues"] as Array).size()
		entry["valid"] = entry["issue_count"] == 0
		total_issues += int(entry["issue_count"])
		(out["tables"] as Array).append(entry)
		if entry["valid"]:
			out["valid_tables"] = int(out["valid_tables"]) + 1
			lines.append("%s: OK (%d %s)" % [path, entry["rows"], DatumText.plural(int(entry["rows"]), "row", "rows")])
		else:
			out["invalid_tables"] = int(out["invalid_tables"]) + 1
			lines.append("%s: %d %s"
				% [path, entry["issue_count"], DatumText.plural(entry["issue_count"], "issue", "issues")])
			for issue in entry["issues"]:
				lines.append("  - " + str(issue))
	for s in skipped:
		lines.append("%s: skipped (%s)" % [s.path, s.reason])
	out["skipped"] = skipped
	out["table_count"] = found.size()
	out["issue_count"] = total_issues
	# An incomplete scan (past-depth subtree, unreadable
	# directory) must not pass on the subset it reached.
	var incomplete := ""
	for s in skipped:
		if str(s.reason).contains("scan depth") \
				or str(s.reason).contains("cannot open"):
			incomplete = "Scan incomplete: %s (%s)" % [s.path, s.reason]
			break
	if locale_error != "":
		lines.append(locale_error)
	if incomplete != "":
		lines.append(incomplete)
	if collision != "":
		lines.append(collision)
	if found.is_empty():
		out["error"] = "No Datum table files found in " + key
		lines.append(out["error"])
	else:
		lines.append("%d %s, %d valid, %d invalid, %d %s"
			% [found.size(), DatumText.plural(found.size(), "table", "tables"), out["valid_tables"],
				out["invalid_tables"], total_issues, DatumText.plural(total_issues, "issue", "issues")])
	if out["error"] == "" and locale_error != "":
		out["error"] = locale_error
	elif out["error"] == "" and incomplete != "":
		out["error"] = incomplete
	elif out["error"] == "" and collision != "":
		out["error"] = collision
	out["ok"] = not found.is_empty() and total_issues == 0 \
		and locale_error == "" and incomplete == "" \
		and collision == ""
	out["text"] = "\n".join(lines)
	return out
static func validation_report(path: String) -> Dictionary:
	var t := table(path)
	if not t:
		return {"valid": false, "issue_count": 1, "issues": ["No such table: " + _key(path)],
			"invalid_rows": [], "by_column": {}, "text": "No such table: " + _key(path)}
	return t.validation_report()
static func invalid_row_ids(path: String) -> Array:
	var t := table(path)
	return t.invalid_row_ids() if t else []
static func column_stats(path: String, col_name: String) -> Dictionary:
	var t := table(path)
	return t.column_stats(col_name) if t else {"ok": false, "error": "No such table: " + _key(path)}
## Balance breakdown: count/share per group value, plus numeric
## summary of value_column per group (see DatumTable.group_stats).
static func group_stats(path: String, group_column: String, value_column: String = "") -> Dictionary:
	var t := table(path)
	return t.group_stats(group_column, value_column) if t else {"ok": false, "error": "No such table: " + _key(path), "groups": []}
## Row ids grouped by one column's value (array columns group by
## element membership) — see DatumTable.group_rows.
static func group_rows(path: String, col_name: String) -> Dictionary:
	var t := table(path)
	return t.group_rows(col_name) if t else {"ok": false, "error": "No such table: " + _key(path), "column": col_name, "rows": 0, "corrupt_rows": 0, "groups": []}
## Cross-tab: row_column groups x col_column groups, agg
## count (no value_column) or sum/avg/min/max/median/mode
## over the numeric value_column — see DatumTable.pivot_rows.
static func pivot_rows(path: String, row_column: String,
		col_column: String, value_column: String = "",
		agg: String = "count") -> Dictionary:
	var t := table(path)
	# Mirror DatumTable's error shape exactly (via its own builder,
	# so the shapes cannot drift): res.cells / res.grand_total
	# must be as safe on a missing file as on a bad column.
	return t.pivot_rows(row_column, col_column, value_column, agg) if t else DatumTable._pivot_error(row_column, col_column, value_column, agg.strip_edges().to_lower(), "No such table: " + _key(path))
## Whole-column distribution: median/quartiles/p10/p90/stddev
## plus Tukey-fence outliers (balance typos) — see
## DatumTable.numeric_distribution.
static func numeric_distribution(path: String, col_name: String,
		outlier_k: float = 1.5) -> Dictionary:
	var t := table(path)
	# Mirror DatumTable's error shape exactly: res.count / res.column
	# must be as safe on a missing file as on an unknown column.
	return t.numeric_distribution(col_name, outlier_k) if t else {"ok": false, "error": "No such table: " + _key(path), "column": col_name, "type": "", "rows": 0, "count": 0, "outlier_k": outlier_k, "outliers": [], "excluded": []}
## Uniform random row ({} when the table is missing/empty).
static func pick_random(path: String,
		rng: RandomNumberGenerator = null) -> Dictionary:
	var t := table(path)
	return t.pick_random(rng) if t else {}
## Threshold read: the row with the greatest key <= x ({} below
## the smallest key or when the table/column is missing). See
## DatumTable.curve_row.
static func curve_row(path: String, key_column: String,
		x: Variant) -> Dictionary:
	var t := table(path)
	return t.curve_row(key_column, x) if t else {}
## Scaling read: value_column interpolated at x on the key
## column, clamped to the end values; easing bends the fraction
## between bracketing rows ("ease_out", "step", "smoothstep",
## "catmull_rom" spline, … — DatumTable.CURVE_EASINGS). fallback
## when the table/column is missing, the easing is unknown, or
## no usable point exists. See DatumTable.interpolate.
static func interpolate(path: String, key_column: String,
		value_column: String, x: Variant,
		fallback: Variant = null,
		easing: Variant = "linear") -> Variant:
	var t := table(path)
	return t.interpolate(key_column, value_column, x, fallback,
		easing) if t else fallback
## Full curve read with bracketing points, easing fraction and
## excluded rows; shape as DatumTable.curve_lookup.
static func curve_lookup(path: String, key_column: String,
		value_column: String, x: Variant,
		easing: Variant = "linear") -> Dictionary:
	var t := table(path)
	if not t:
		return {"ok": false, "error": "No such table: " + _key(path),
			"key_column": key_column, "value_column": value_column,
			"x": x, "easing": DatumTable.curve_easing_name(easing),
			"t": null, "eased_t": null, "value": null,
			"clamped": "", "lower": {}, "upper": {},
			"excluded": []}
	return t.curve_lookup(key_column, value_column, x, easing)
## Curve evaluated across a span for balance graphs/checks;
## shape as DatumTable.sample_curve.
static func sample_curve(path: String, key_column: String,
		value_column: String, from_x: Variant, to_x: Variant,
		steps: Variant = 17,
		easing: Variant = "linear") -> Dictionary:
	var t := table(path)
	if not t:
		return {"ok": false, "error": "No such table: " + _key(path),
			"key_column": key_column, "value_column": value_column,
			"easing": DatumTable.curve_easing_name(easing),
			"from": from_x, "to": to_x, "samples": [],
			"excluded": []}
	return t.sample_curve(key_column, value_column, from_x, to_x,
		steps, easing)
## Set a column on rows of the cached table from a formula over
## each row's cells (see DatumTable.apply_formula). "" = ok, else the
## refusal reason. Mutates the cached table only — nothing is
## saved, and reload_table(path) discards the change.
static func apply_formula(path: String, row_ids: Array,
		col_name: String, formula: String) -> String:
	var t := table(path)
	return t.apply_formula(row_ids, col_name, formula) if t \
		else "No such table: " + _key(path)
## The other bulk mutators as one-line wrappers, same contract
## as apply_formula above (cached table only, never saved,
## reload_table(path) discards; "" = ok, else the refusal
## reason; all-or-nothing): set one column on exactly these
## rows, stamp it on every row, balance-pass a numeric column
## ("add" / "multiply_percent"), and find/replace text cells
## (counts Dictionary; apply=false is a dry run, columns=[]
## searches every text/array-of-text column). See the DatumTable
## methods of the same names for the full semantics.
static func set_cells(path: String, row_ids: Array,
		col_name: String, value: Variant) -> String:
	var t := table(path)
	return t.set_cells(row_ids, col_name, value) if t \
		else "No such table: " + _key(path)
static func fill_column(path: String, col_name: String,
		value: Variant) -> String:
	var t := table(path)
	return t.fill_column(col_name, value) if t \
		else "No such table: " + _key(path)
static func adjust_numeric(path: String, row_ids: Array,
		col_name: String, mode: String, amount: Variant) -> String:
	var t := table(path)
	return t.adjust_numeric(row_ids, col_name, mode, amount) if t \
		else "No such table: " + _key(path)
static func find_replace_cells(path: String, find: String,
		replacement: String, match_case: bool = false,
		apply: bool = true, columns: Array = []) -> Dictionary:
	var t := table(path)
	if not t:
		# DatumTable.find_replace_cells' return shape, so callers
		# handle a missing file like any other refusal.
		return {"ok": false, "error": "No such table: " + _key(path),
			"matches": 0, "cells": 0, "changed_cells": 0,
			"replaced": 0, "refused": 0, "corrupt_rows": 0,
			"issues": []}
	return t.find_replace_cells(find, replacement, match_case,
		apply, columns)
## The single-cell / row / element / schema mutators as one-line
## wrappers, same contract as the bulk ones above: they mutate
## the CACHED table only, nothing is saved (save_table below
## writes it, reload_table(path) discards), "" = ok else the
## refusal reason, and a missing file refuses with "No such
## table: ..." instead of crashing. Semantics — coercion, rule
## checks, all-or-nothing batches, draft storage on add_row —
## are exactly the DatumTable methods of the same names.
static func set_cell(path: String, row_id: String,
		col_name: String, value: Variant) -> String:
	var t := table(path)
	return t.set_cell(row_id, col_name, value) if t \
		else "No such table: " + _key(path)
static func add_row(path: String, row_id: String,
		values: Dictionary = {}) -> String:
	var t := table(path)
	return t.add_row(row_id, values) if t \
		else "No such table: " + _key(path)
static func remove_row(path: String, row_id: String) -> String:
	var t := table(path)
	return t.remove_row(row_id) if t \
		else "No such table: " + _key(path)
static func remove_rows(path: String, row_ids: Array) -> String:
	var t := table(path)
	return t.remove_rows(row_ids) if t \
		else "No such table: " + _key(path)
## Rename one row id in the cached table only; ref cells in
## other tables are NOT rewritten (rename_row_everywhere does
## that, for the referrers you name).
static func rename_row(path: String, old_id: String,
		new_id: String) -> String:
	var t := table(path)
	return t.rename_row(old_id, new_id) if t \
		else "No such table: " + _key(path)
static func duplicate_row(path: String, row_id: String) -> String:
	var t := table(path)
	return t.duplicate_row(row_id) if t \
		else "No such table: " + _key(path)
## {ok, error, ids} as DatumTable.duplicate_rows.
static func duplicate_rows(path: String, row_ids: Array) -> Dictionary:
	var t := table(path)
	return t.duplicate_rows(row_ids) if t else {"ok": false,
		"error": "No such table: " + _key(path), "ids": []}
static func move_row(path: String, row_id: String,
		dir: int) -> String:
	var t := table(path)
	return t.move_row(row_id, dir) if t \
		else "No such table: " + _key(path)
## Reorder the cached table's STORED rows by a column (or "id");
## sorted_rows is the read-only form.
static func sort_rows_by(path: String, col_name: String,
		ascending: bool = true) -> String:
	var t := table(path)
	return t.sort_rows_by(col_name, ascending) if t \
		else "No such table: " + _key(path)
static func append_element(path: String, row_id: String,
		col_name: String, value: Variant) -> String:
	var t := table(path)
	return t.append_element(row_id, col_name, value) if t \
		else "No such table: " + _key(path)
static func set_element(path: String, row_id: String,
		col_name: String, index: int, value: Variant) -> String:
	var t := table(path)
	return t.set_element(row_id, col_name, index, value) if t \
		else "No such table: " + _key(path)
static func remove_element(path: String, row_id: String,
		col_name: String, index: int) -> String:
	var t := table(path)
	return t.remove_element(row_id, col_name, index) if t \
		else "No such table: " + _key(path)
static func move_element(path: String, row_id: String,
		col_name: String, index: int, dir: int) -> String:
	var t := table(path)
	return t.move_element(row_id, col_name, index, dir) if t \
		else "No such table: " + _key(path)
static func add_column(path: String, col_name: String,
		type: String = "string", required: bool = false,
		options: Array = [], element_type: String = "string",
		ref_table: String = "",
		unique_rows: bool = false, category: String = "",
		inner_type: String = "", fields: Array = [],
		display_name: String = "") -> String:
	var t := table(path)
	return t.add_column(col_name, type, required, options,
		element_type, ref_table, unique_rows, category,
		inner_type, fields, display_name) if t \
		else "No such table: " + _key(path)
static func rename_column(path: String, old_name: String,
		new_name: String) -> String:
	var t := table(path)
	return t.rename_column(old_name, new_name) if t \
		else "No such table: " + _key(path)
static func move_column(path: String, col_name: String,
		dir: int) -> String:
	var t := table(path)
	return t.move_column(col_name, dir) if t \
		else "No such table: " + _key(path)
static func remove_column(path: String, col_name: String) -> String:
	var t := table(path)
	return t.remove_column(col_name) if t \
		else "No such table: " + _key(path)
## Independent deep copy of the cached table (null when missing),
## unsaved; editing it never touches the cache or the file.
static func duplicate_table(path: String,
		p_name: String = "") -> DatumTable:
	var t := table(path)
	return t.duplicate_table(p_name) if t else null
## Write the cached table back to its file — the save half of
## the mutator wrappers above, which never save on their own.
## "" = saved, else why not (missing table, a path that is not
## .tres/.res/.datum, a directory that does not exist, or the
## ResourceSaver error, e.g. res:// in an exported game).
## Saves to the canonical spelling of `path`, so a uid:// or
## variant spelling writes the same file it read; a .datum
## path writes the binary format. A table that
## was never loaded is refused, never created empty; a cached
## table whose file was deleted since is written back.
static func save_table(path: String) -> String:
	var t := table(path)
	var key := _key(path)
	if not t: return "No such table: " + key
	var ext := key.get_extension().to_lower()
	if ext == DatumTable.BINARY_EXTENSION:
		return t.save_binary(key)
	if ext != "tres" and ext != "res":
		return "save_table path must end in .tres, .res or .datum: " + key
	var tres_issue := t._tres_save_issue(ext)
	if tres_issue != "":
		return "Cannot save table: " + tres_issue
	var write_issue := DatumIO._write_path_issue(key)
	if write_issue != "":
		return "save_table " + write_issue
	var dir := key.get_base_dir()
	if not dir.is_empty() and not DirAccess.dir_exists_absolute(dir):
		return "save_table directory does not exist: " + dir
	var err := DatumTable._save_resource_atomic(t, key)
	return "" if err == OK else \
		"Could not save table to %s (error %d)" % [key, err]
## Merge failure in DatumTable.merge_table's return shape, so callers
## handle a missing file exactly like a merge with issues.
static func _merge_fail(error: String) -> Dictionary:
	return {"ok": false, "error": error, "added": 0, "updated": 0,
		"unchanged": 0, "added_ids": [], "updated_ids": [],
		"issues": [error]}
## Merge CSV text into the cached table by row id (balance patch
## without touching unmentioned rows/cells; see DatumTable.merge_csv).
## Mutates the cached table only — nothing is saved, and
## reload_table(path) discards the merge.
## Public Google Sheet CSV URL for a share/edit link ({ok, error,
## url}); public sheets only, no OAuth, no network here — fetch
## the URL, then merge_google_sheet_csv_text() the body.
static func google_sheet_csv_url(url: String) -> Dictionary:
	return DatumTable.google_sheet_csv_url(url)
## Merge a fetched public-sheet CSV body into the cached table;
## shape and save semantics as merge_csv.
static func merge_google_sheet_csv_text(path: String,
		text: String) -> Dictionary:
	var t := table(path)
	return t.merge_google_sheet_csv_text(text) if t \
		else _merge_fail("No such table: " + _key(path))
static func merge_csv(path: String, text: String) -> Dictionary:
	var t := table(path)
	return t.merge_csv(text) if t else _merge_fail("No such table: " + _key(path))
## Merge JSON text into the cached table by row id (see merge_csv).
static func merge_json(path: String, text: String) -> Dictionary:
	var t := table(path)
	return t.merge_json(text) if t else _merge_fail("No such table: " + _key(path))
## Merge another table into the cached one by row id; source is a
## table path or a DatumTable. See merge_csv for save semantics.
static func merge_table(path: String, source: Variant) -> Dictionary:
	var t := table(path)
	if not t: return _merge_fail("No such table: " + _key(path))
	var src: DatumTable = null
	if source is DatumTable:
		src = source
	elif source is String or source is StringName:
		src = table(str(source))
		if not src:
			return _merge_fail("No such table: " + _key(str(source)))
	else:
		return _merge_fail("merge_table source must be a table path or DatumTable")
	return t.merge_table(src)
## Diff the cached table against another table (path or DatumTable):
## {ok, error, …} as DatumTable.diff_table. Resolved through
## has_method so this wrapper also loads against a DatumTable build
## without diff_table, reporting it instead of failing to parse.
## Diff failure in DatumTable.diff_table's error shape, so
## res.identical / res.summary are as safe on a missing file
## (or a wrong-typed argument) as on a real diff error.
static func _diff_fail(error: String) -> Dictionary:
	return {"ok": false, "error": error, "identical": false,
		"added_rows": [], "removed_rows": [], "changed_rows": [],
		"unchanged_rows": [], "added_columns": [],
		"removed_columns": [], "retyped_columns": [],
		"modified_columns": [], "column_order_changed": false,
		"row_order_changed": false, "editor_meta_changed": false,
		"editor_meta": {"old": {}, "new": {}},
		"summary": {"added_rows": 0, "removed_rows": 0,
			"changed_rows": 0, "unchanged_rows": 0,
			"changed_cells": 0, "added_columns": 0,
			"removed_columns": 0, "retyped_columns": 0,
			"modified_columns": 0},
		"issues": []}
static func diff_table(path: String, other: Variant) -> Dictionary:
	var t := table(path)
	if not t:
		return _diff_fail("No such table: " + _key(path))
	var other_table: DatumTable = null
	var other_path := ""
	if other is DatumTable:
		other_table = other
		other_path = other.resource_path
	elif other is String or other is StringName:
		other_path = _key(str(other))
		other_table = table(str(other))
		if not other_table:
			return _diff_fail("No such table: " + other_path)
	else:
		return _diff_fail(
			"diff_table other must be a table path or DatumTable")
	if not t.has_method("diff_table"):
		return _diff_fail(
			"diff_table is not available in this DatumTable version")
	# Pass the form diff_table declares (table object, or path).
	var arg: Variant = other_table
	for m in t.get_method_list():
		if str(m.get("name", "")) == "diff_table":
			var args: Array = m.get("args", [])
			if args.size() >= 1 and int(args[0].get("type", TYPE_OBJECT)) == TYPE_STRING:
				if other_path.is_empty():
					return _diff_fail(
						"diff_table needs the other table's path; the given DatumTable has none")
				arg = other_path
			break
	var res: Variant = t.call("diff_table", arg)
	if res is Dictionary: return res
	return _diff_fail("diff_table returned no result dictionary")
## --- Schema migration ---
## Dry-run / apply a schema upgrade on the cached table.
## target is a table path (its schema is the target), a DatumTable,
## or an Array of column dictionaries (schema_snapshot()).
## Options: {renames: {old: new}, allow_lossy: bool,
## allow_invalid: bool}. Report shape: DatumTable.migration_plan.
## apply_migration mutates the CACHED table only when the plan
## can apply — save_table(path) persists it (in an exported game
## res:// is read-only; save a migrated copy under user://).
## A refused migration changes nothing.
static func _migration_fail(error: String) -> Dictionary:
	return {"ok": false, "can_apply": false, "applied": false,
		"error": error, "added_columns": [], "removed_columns": [],
		"renamed_columns": [], "rename_candidates": [],
		"retyped_columns": [], "constraint_changes": [],
		"unchanged_columns": [], "lossy": [],
		"blocking_issues": [error], "issues": [error],
		"issue_count": 1, "converted_cells": 0, "filled_cells": 0,
		"dropped_cells": 0, "new_invalid_cells": 0,
		"new_invalid_samples": [], "accepted_invalid_cells": 0,
		"preserved_invalid_cells": 0, "summary": {},
		"target_schema": [], "renames": {}, "backup": {}}
static func _migration_target(target: Variant) -> Dictionary:
	if target is DatumTable or target is Array:
		return {"ok": true, "value": target, "error": ""}
	if target is String or target is StringName:
		var t := table(str(target))
		if not t:
			return {"ok": false, "value": null,
				"error": "No such table: " + _key(str(target))}
		return {"ok": true, "value": t, "error": ""}
	return {"ok": false, "value": null,
		"error": "Migration target must be a table path, DatumTable, or Array of column dictionaries"}
static func schema_snapshot(path: String) -> Array:
	var t := table(path)
	return t.schema_snapshot() if t else []
static func migration_plan(path: String, target: Variant,
		options: Dictionary = {}) -> Dictionary:
	var t := table(path)
	if not t:
		return _migration_fail("No such table: " + _key(path))
	var resolved := _migration_target(target)
	if not resolved.ok:
		return _migration_fail(str(resolved.error))
	return t.migration_plan(resolved.value, options)
static func apply_migration(path: String, target: Variant,
		options: Dictionary = {}) -> Dictionary:
	var t := table(path)
	if not t:
		return _migration_fail("No such table: " + _key(path))
	var resolved := _migration_target(target)
	if not resolved.ok:
		return _migration_fail(str(resolved.error))
	return t.apply_migration(resolved.value, options)
## Serialize the cached table ("" when the table is missing).
## The _report forms name everything the export would skip,
## substitute, trim, collapse or drop on re-import — shape as
## DatumTable.to_csv_report/to_json_report, with the same shape
## (ok=false, text="") on a missing table.
## p_columns selects the exported columns (null = all, [] = ids
## only, selection order kept); an invalid selection returns ""
## here and a named error from the _report forms.
static func to_csv(path: String,
		include_schema: bool = true,
		p_columns: Variant = null) -> String:
	var t := table(path)
	return t.to_csv(include_schema, p_columns) if t else ""
static func to_json(path: String,
		p_columns: Variant = null) -> String:
	var t := table(path)
	return t.to_json(p_columns) if t else ""
static func _export_fail(format: String, include_schema: bool,
		error: String) -> Dictionary:
	return {"ok": false, "error": error, "format": format,
		"include_schema": include_schema, "text": "",
		"issues": [error], "issue_count": 1, "exported_rows": 0,
		"skipped_rows": 0, "exported_columns": 0,
		"skipped_columns": 0, "selected_columns": []}
static func to_csv_report(path: String,
		include_schema: bool = true,
		p_columns: Variant = null) -> Dictionary:
	var t := table(path)
	return t.to_csv_report(include_schema, p_columns) if t else \
		_export_fail("csv", include_schema,
			"No such table: " + _key(path))
static func to_json_report(path: String,
		p_columns: Variant = null) -> Dictionary:
	var t := table(path)
	return t.to_json_report(p_columns) if t else \
		_export_fail("json", true, "No such table: " + _key(path))
## --- Column display names ---
## Human label alias per column (any language/script, e.g. an
## Arabic label for "damage"); the identifier stays the key.
## See DatumTable.column_display_name. The setter mutates the
## cached table only — save_table persists, reload_table
## discards, like every mutator here.
static func column_display_name(path: String,
		col_name: String) -> String:
	var t := table(path)
	return t.column_display_name(col_name) if t else ""
static func column_display_alias(path: String,
		col_name: String) -> String:
	var t := table(path)
	return t.column_display_alias(col_name) if t else ""
static func column_display_names(path: String) -> Dictionary:
	var t := table(path)
	return t.column_display_names() if t else {}
static func column_for_display_name(path: String,
		label: String) -> String:
	var t := table(path)
	return t.column_for_display_name(label) if t else ""
static func set_column_display_name(path: String,
		col_name: String, display_name: String) -> String:
	var t := table(path)
	return t.set_column_display_name(col_name, display_name) if t \
		else "No such table: " + _key(path)
## --- Localization / TranslationServer ---
## <field>_<locale> string columns to Godot Translation
## resources; shapes and options as the DatumTable methods.
## register_translations hands them to TranslationServer so
## tr(key) resolves; unregister_translations takes the
## report's translations.values() back out. localized_cell
## reads one cell directly, locale "" = current locale.
static func _translation_fail(error: String,
		locales: Array) -> Dictionary:
	return {"ok": false, "error": error,
		"locales": DatumTable._clean_locales(locales),
		"fields": [], "translations": {}, "messages": {},
		"message_count": 0, "missing_count": 0, "missing": [],
		"skipped_rows": 0, "issues": [error], "issue_count": 1,
		"text": error}
static func translation_key(path: String, row_id: String,
		field: String, key_prefix: Variant = null) -> String:
	var t := table(path)
	return t.translation_key(row_id, field, key_prefix) if t else ""
static func to_translations(path: String, locales: Array,
		options: Dictionary = {}) -> Dictionary:
	var t := table(path)
	return t.to_translations(locales, options) if t \
		else _translation_fail("No such table: " + _key(path),
			locales)
static func register_translations(path: String,
		locales: Array,
		options: Dictionary = {}) -> Dictionary:
	var t := table(path)
	if not t:
		var out := _translation_fail(
			"No such table: " + _key(path), locales)
		out["registered"] = []
		return out
	return t.register_translations(locales, options)
static func unregister_translations(translations: Array) -> int:
	return DatumTable.unregister_translations(translations)
static func save_translations(path: String, dir_path: String,
		locales: Array,
		options: Dictionary = {}) -> Dictionary:
	var t := table(path)
	if not t:
		var out := _translation_fail(
			"No such table: " + _key(path), locales)
		out["dir"] = dir_path
		out["files"] = {}
		return out
	return t.save_translations(dir_path, locales, options)
static func localized_cell(path: String, row_id: String,
		field: String, locale: String = "",
		fallback_locale: String = "") -> String:
	var t := table(path)
	return t.localized_cell(row_id, field, locale,
		fallback_locale) if t else ""
## --- Binary format .datum ---
## table()/reload_table()/save_table() already speak .datum;
## these are the reporting actions. load_binary returns
## DatumTable.load_binary's report and caches a loaded table
## under its path, so cell()/row() read it afterwards.
## save_binary writes the cached table at `path` to a .datum
## destination (export a .tres table as binary, or stamp a
## file under user://); "" = saved.
static func load_binary(path: String) -> Dictionary:
	var key := _key(path)
	if _escapes_project(key):
		# table() refuses res://../ spellings; the binary
		# actions followed them out of the project.
		var why := "load_binary path escapes the project: " + key
		return {"ok": false, "error": why, "table": null,
			"issues": [why], "version": 0, "path": key}
	var out := DatumTable.load_binary(key)
	if out.table:
		_cache_put(key, out.table)
	return out
static func save_binary(path: String,
		dest_path: String) -> String:
	var t := table(path)
	if not t: return "No such table: " + _key(path)
	var dest := _key(dest_path)
	if _escapes_project(dest):
		return "save_binary path escapes the project: " + dest
	var err := t.save_binary(dest)
	if err == "":
		# The destination file now holds this table: a stale
		# cached table under dest kept serving the old rows
		# through table()/cell() after the overwrite. Cache
		# the destination's own loaded copy, never t itself:
		# one object under two paths meant editing through
		# the destination silently mutated the source path's
		# cached table (and a later save_table(source) would
		# write the destination's edits into the source file).
		if dest == _key(path) \
				or DatumText._same_file(dest, _key(path)):
			# The destination is the source file itself
			# under a hard-linked name: one object, or the
			# two names fork into live copies of one file.
			_cache_put(dest, t)
		else:
			var loaded := DatumTable.load_binary(dest)
			if loaded.table:
				_cache[dest] = loaded.table
			else:
				_cache.erase(dest)
	return err
## Drop cached tables and the ref-target cache, so the next
## read loads from disk again.
static func clear_cache() -> void:
	_cache.clear()
	DatumTable.clear_ref_table_cache()
## --- Query + extension actions -----------------------
## Fluent query over a table file: Datum.query(path)
## .where("damage", ">", 10).order_by("damage", true).all()
## Missing table = query with a named error, empty terminals.
static func query(path: String) -> DatumQuery:
	var t := table(path)
	if t == null:
		# Name the path: "table is null" left the caller
		# guessing which of their paths was wrong.
		var missing := DatumQuery.new()
		missing._add_error(
			"DatumQuery: no such table: %s (load it first, e.g. Datum.table(path))" % _key(path))
		return missing
	return DatumQuery.from_table(t)
## validate() plus registered DatumExtensions custom validators,
## messages appended ("[name] issue"); validator failures are
## named too, never a crash. Plain validate() is unchanged.
static func validate_all(path: String) -> Array:
	var issues := validate(path)
	var t := table(path)
	if t:
		var res := DatumExtensions.run_validators(t)
		for m in res.get("messages", []):
			issues.append(str(m))
		for e in res.get("errors", []):
			issues.append(str(e))
	return issues
