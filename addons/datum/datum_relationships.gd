@tool
class_name DatumRelationships
extends RefCounted
## Relationship graph over a set of DatumTable resources: which
## tables reference which, through which columns, how many
## references actually point somewhere, and which dangle.
## Every ref shape the schema allows is followed — a plain
## "ref" column, array(ref), array(array(ref)), struct fields
## (ref, array(ref), one nested struct), and
## array(struct(…)) — so the graph matches what validate()
## checks, not just the easy columns. Cells are extracted
## from their coerced form, like validate() reads them: a
## draft coerce() accepts (JSON-text array(struct), a packed
## array of refs) counts its ids, a draft it refuses counts
## none, a missing cell counts the column default it reads
## as, and a non-empty schema default counts once when no
## missing cell already read it.
##
## var graph := DatumRelationships.scan_folder("res://data")
## print(DatumRelationships.to_text(graph))
## print(DatumRelationships.to_mermaid(graph))
##
## Graph shape:
## {ok, error, issues: [String],
## nodes: [{id, name, path, rows, columns, external, missing}],
## edges: [{from, from_name, column, kind, to, to_name,
## ref_table, references, distinct, empty,
## dangling: [row ids], dangling_count}],
## cycles: [[node id, …], …], cycles_truncated: bool (the
## cycle list hit its cap on a dense graph; more exist),
## self_referencing: [node id], unreferenced: [node id]}
## Node id is the normalized resource path when the table has
## one, else "name:<table_name>" (suffixed on collision).
## "external" nodes were pulled in by following a ref_table
## outside the scanned set; "missing" nodes are ref targets
## that could not be loaded at all. kind is one of "ref",
## "array_ref", "struct_ref", "struct_array_ref",
## "nested_struct_ref", "nested_struct_array_ref",
## "array_struct_ref", "array_struct_array_ref",
## "array_nested_struct_ref", "array_nested_struct_array_ref",
## "nested_array_ref";
## column is the dotted path ("drop", "drops.item",
## "stats.weapon").

## "" when every option key is known, else a refusal naming
## the unknown keys and the legal ones (the xlsx/translations/
## migration rule: a misspelled option must never silently
## half-apply — {"follow_ref": false} followed refs anyway
## under ok=true, {"recursiv": false} scanned recursively).
static func _unknown_options(options: Dictionary,
		allowed: Array) -> String:
	var unknown: Array = []
	for key in options:
		# _bounded_text, not str(): a cyclic container key
		# spammed engine recursion ERRORs and built a
		# kilobyte expansion for the refusal line.
		if not (key is String or key is StringName) \
				or str(key) not in allowed:
			unknown.append(DatumText._bounded_text(key))
	if unknown.is_empty():
		return ""
	return "Unknown %s '%s' (use %s)" % [
		DatumText.plural(unknown.size(), "option", "options"),
		"', '".join(unknown), ", ".join(allowed)]

## "" when the option is absent or a bool, else a refusal
## naming it: the bool options read through a fallback
## coercion, so {"follow_refs": []} / {"recursive": "off"}
## silently kept the default true under ok=true, and
## {"follow_refs": "false"} parsed by a private spelling
## table no sibling options Dictionary accepts (migration
## allow_lossy, translation include_empty and xlsx
## include_schema all refuse a non-bool by name).
static func _bool_option_error(options: Dictionary,
		key: String) -> String:
	if not options.has(key) or options[key] is bool:
		return ""
	return "Option '%s' must be a bool, got %s" % [key,
		DatumText._bounded_text(options[key])]

## Scan a folder for .tres/.res/.datum tables (recursive by
## default) and build the graph. options: recursive (bool,
## default true), follow_refs (bool, default true — load ref
## targets outside the folder so dangling checks are real).
## An unknown option key is refused by name. A folder reached
## again through a symlinked spelling is scanned once, and a
## subtree past the scan depth is named in issues instead of
## silently dropped (validate_folder's scan rules).
static func scan_folder(folder: String,
		options: Dictionary = {}) -> Dictionary:
	# An empty folder scanned the process cwd (the project
	# root in the editor) and reported its tables ok=true —
	# a graph of tables the caller never named.
	folder = DatumText._clean_path(folder)
	if folder.is_empty():
		return _fail("scan_folder needs a folder path")
	if DatumText._escapes_project(folder):
		return _fail("scan_folder folder escapes the project: "
			+ folder)
	var scheme_issue := DatumText._scheme_issue(folder)
	if scheme_issue != "":
		return _fail("scan_folder " + scheme_issue)
	var unknown := _unknown_options(options,
		["recursive", "follow_refs"])
	if unknown != "":
		return _fail(unknown)
	for key in ["recursive", "follow_refs"]:
		var type_error := _bool_option_error(options, key)
		if type_error != "":
			return _fail(type_error)
	var recursive := _bool_of(options.get("recursive", true), true)
	var paths: Array = []
	var issues: Array = []
	var err := _collect_table_paths(folder, recursive, paths,
		0, {}, issues)
	if err != "":
		return _fail(err)
	paths.sort()
	# Hard-linked names are one table with two directory
	# entries: the graph grew a phantom twin node (and a
	# phantom unreferenced entry) for the second name.
	var deduped: Array = []
	for path in paths:
		var seen := false
		for kept in deduped:
			# get_size spams an engine ERROR on a pipe/
			# socket; only regular files can be hard links.
			if FileAccess.file_exists(str(kept)) \
					and FileAccess.file_exists(str(path)) \
					and FileAccess.get_size(str(kept)) \
					== FileAccess.get_size(str(path)) \
					and DatumText._same_file(str(kept), str(path)):
				seen = true
				break
		if not seen:
			deduped.append(path)
	paths = deduped
	var sources: Array = []
	for path in paths:
		var t := Datum.table(str(path))
		if t == null:
			issues.append("Skipped %s: not a loadable DatumTable"
				% str(path))
		else:
			sources.append({"path": str(path), "table": t})
	# recursive is scan_folder's own option; from_tables
	# refuses keys it does not know, so pass only its share.
	var graph := from_tables(sources,
		{"follow_refs": options.get("follow_refs", true)})
	graph.issues = issues + graph.issues
	graph.ok = graph.issues.is_empty() \
		and str(graph.error) == ""
	return graph

## Build the graph from tables you already have. Each source is
## a DatumTable, a path String, or {path, table}. A passed table
## wins over loading its path, so unsaved editor state is what
## the graph describes. options: follow_refs (default true).
## An unknown option key is refused by name.
static func from_tables(sources: Array,
		options: Dictionary = {}) -> Dictionary:
	var unknown := _unknown_options(options, ["follow_refs"])
	if unknown != "":
		return _fail(unknown)
	var type_error := _bool_option_error(options, "follow_refs")
	if type_error != "":
		return _fail(type_error)
	var follow := _bool_of(options.get("follow_refs", true), true)
	var issues: Array = []
	var nodes: Array = []
	var by_id := {}
	var tables := {}  # node id -> DatumTable or null (missing)
	var seen_tables := {}  # instance id -> true (same object twice)
	for source in sources:
		var path := ""
		var t: DatumTable = null
		if source is DatumTable:
			t = source
			path = t.resource_path
		elif source is String or source is StringName:
			path = str(source)
			t = Datum.table(path)
			if t == null:
				issues.append("Could not load table: " + path)
				continue
		elif source is Dictionary:
			# A junk path/table would otherwise invent a node path
			# ("res://42", "res://<null>") or SCRIPT ERROR on the `as
			# DatumTable` cast of a non-object and return {} for the whole
			# graph. Name the junk; a real table beside it still gets its
			# node, under no path.
			var raw_path: Variant = source.get("path", "")
			if raw_path is String or raw_path is StringName:
				path = str(raw_path)
			elif raw_path != null:
				issues.append("Source path is not a string: %s"
					% DatumText._bounded_text(raw_path))
			var raw_table: Variant = source.get("table")
			if raw_table is DatumTable:
				t = raw_table
			elif raw_table != null:
				issues.append("Source table is not a DatumTable: %s"
					% DatumText._bounded_text(raw_table))
			if t == null and path != "":
				t = Datum.table(path)
			if t == null:
				issues.append("Source has no table: %s"
					% DatumText._bounded_text(source))
				continue
		else:
			issues.append("Not a table source: %s"
				% DatumText._bounded_text(source))
			continue
		# The same table object listed twice is one node, even unsaved
		# (name: ids suffix per listing, so an unsaved table would otherwise
		# appear twice, with duplicate edges and a phantom unreferenced
		# twin).
		if seen_tables.has(t.get_instance_id()):
			continue
		seen_tables[t.get_instance_id()] = true
		var id := _node_id(path, t.table_name, by_id)
		if by_id.has(id):
			# Same path, a different table object (an unsaved editor copy
			# beside the loaded one): the second would otherwise vanish
			# under ok=true, so the graph would describe whichever came
			# first with no sign the other was dropped.
			issues.append(
				"Table %s listed twice with different contents; "
				% id + "the second listing was ignored")
			continue
		_add_node(nodes, by_id, tables, id, path, t, false, false)
	# Follow refs until the graph closes (bounded: each pass
	# only adds nodes for ref targets not seen yet).
	var edges: Array = []
	var processed := {}
	var queue: Array = by_id.keys()
	while not queue.is_empty():
		var from_id := str(queue.pop_front())
		if processed.has(from_id):
			continue
		processed[from_id] = true
		var t: DatumTable = tables.get(from_id)
		if t == null:
			continue
		for col in t.columns:
			if not (col is Dictionary):
				continue
			for ref in _column_refs(col):
				var target := _resolve_target(str(ref.ref_table),
					nodes, by_id, tables, follow, issues, queue)
				edges.append(_make_edge(from_id, t, col, ref,
					target, tables))
	edges.sort_custom(func(a, b):
		if str(a.from) != str(b.from):
			return str(a.from) < str(b.from)
		return str(a.column) < str(b.column))
	var found := _find_cycles(nodes, edges)
	var graph := {"ok": issues.is_empty(), "error": "",
		"issues": issues, "nodes": nodes, "edges": edges,
		"cycles": found.cycles,
		"cycles_truncated": bool(found.truncated),
		"self_referencing": _self_referencing(edges),
		"unreferenced": _unreferenced(nodes, edges)}
	return graph

static func _fail(error: String) -> Dictionary:
	return {"ok": false, "error": error, "issues": [error],
		"nodes": [], "edges": [], "cycles": [],
		"cycles_truncated": false,
		"self_referencing": [], "unreferenced": []}

static func _add_node(nodes: Array, by_id: Dictionary,
		tables: Dictionary, id: String, path: String,
		t: DatumTable, external: bool, missing: bool) -> void:
	var node := {"id": id,
		"name": t.table_name if t != null else _path_name(path),
		"path": _normalize_path(path),
		"rows": t.row_count() if t != null else 0,
		"columns": t.column_count() if t != null else 0,
		"external": external, "missing": missing}
	nodes.append(node)
	by_id[id] = node
	tables[id] = t

static func _node_id(path: String, table_name: String,
		by_id: Dictionary) -> String:
	var norm := _normalize_path(path)
	if norm != "":
		return norm
	var base := "name:" + (table_name if table_name != ""
		else "Table")
	var id := base
	var n := 2
	while by_id.has(id):
		id = "%s#%d" % [base, n]
		n += 1
	return id

static func _path_name(path: String) -> String:
	var base := path.get_file().get_basename()
	return base if base != "" else path

## Same spellings Datum treats as one file, minus uid
## resolution (a uid:// ref keeps its spelling as its id; the
## loaded table's resource_path is matched as an alias below).
static func _normalize_path(path: String) -> String:
	var p := path.strip_edges().replace("\\", "/")
	if p == "":
		return ""
	var lower := p.to_lower()
	for scheme in ["res", "user", "uid"]:
		if lower.begins_with(scheme + "://"):
			p = scheme + "://" + p.substr(scheme.length() + 3)
			break
		if scheme != "uid" and lower.begins_with(scheme + ":"):
			p = scheme + "://" \
				+ p.substr(scheme.length() + 1).lstrip("/")
			break
	if DatumText._path_spelling_issue(p) != "" \
			or p.begins_with("//"):
		return p  # refused by name / UNC identity kept
	if not p.contains("://") and not p.begins_with("/") \
			and not (p.length() > 1 and p[1] == ":"):
		p = "res://" + p
	return p.simplify_path()

## Collect table paths under folder. Canonical folders are
## visited once: following a symlinked folder with no visited
## set reported ok=true with dozens of duplicate nodes for
## one table (a link cycle only stopped at the OS path
## limit), and .datum tables were silently absent while
## validate_folder reads them. A subtree past the depth cap
## is named in issues, like validate_folder's incomplete
## scan, instead of passing on the subset reached.
static func _collect_table_paths(folder: String, recursive: bool,
		out: Array, depth: int = 0, visited: Dictionary = {},
		issues: Array = []) -> String:
	if depth > 32:
		issues.append(
			"Scan incomplete: %s is past the 32-level scan depth; not scanned"
			% folder)
		return ""
	var canonical := Datum._canonical_dir(folder)
	for seen_dir in visited:
		if str(seen_dir) != canonical \
				and DatumText._same_file(str(seen_dir), canonical):
			visited[canonical] = true
			return ""
	if visited.has(canonical):
		return ""
	visited[canonical] = true
	var dir := DirAccess.open(folder)
	if dir == null:
		return "Cannot open folder: %s (%s)" \
			% [folder, error_string(DirAccess.get_open_error())]
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry != "." and entry != "..":
			var full := folder.path_join(entry)
			if dir.current_is_dir():
				if recursive and not entry.begins_with("."):
					var err := _collect_table_paths(full,
						recursive, out, depth + 1, visited,
						issues)
					if err != "":
						dir.list_dir_end()
						return err
			elif entry.get_extension().to_lower() \
					in ["tres", "res", "datum"]:
				out.append(full)
		entry = dir.get_next()
	dir.list_dir_end()
	return ""

## Resolve one ref_table string to a node id, adding the node
## (external or missing) when it is new.
static func _resolve_target(ref_table: String, nodes: Array,
		by_id: Dictionary, tables: Dictionary, follow: bool,
		issues: Array, queue: Array) -> String:
	var raw := ref_table.strip_edges()
	if raw == "":
		# One shared missing node: _node_id always mints a fresh id, so
		# every empty ref column would otherwise add its own duplicate node
		# and duplicate issue.
		var id := "name:(no ref_table)"
		if not by_id.has(id):
			_add_node(nodes, by_id, tables, id, "", null,
				true, true)
			issues.append("A ref column has no ref_table; "
				+ "its references cannot resolve")
		return id
	var norm := _normalize_path(raw)
	if by_id.has(norm):
		return norm
	# Alias match: a scanned table whose file name or table
	# name is what the ref spells (hand-written ref_table
	# values are not always full paths).
	var matches: Array = []
	for node in nodes:
		if bool(node.missing):
			continue
		if str(node.name) == raw \
				or _path_name(str(node.path)) == raw \
				or str(node.path).get_file() == raw.get_file() \
					and raw.get_file() != "" \
					and not raw.contains("://") \
					and not raw.contains("/") \
					and not raw.contains("\\"):
			matches.append(str(node.id))
	if matches.size() == 1:
		return matches[0]
	if matches.size() > 1:
		issues.append("ref_table '%s' matches %d scanned tables; "
			% [raw, matches.size()] + "use a full path")
	var t: DatumTable = null
	if follow:
		t = Datum.table(raw)
	if t != null:
		var id := _normalize_path(t.resource_path)
		if id == "" or by_id.has(id):
			id = norm
		if not by_id.has(id):
			_add_node(nodes, by_id, tables, id, raw, t,
				true, false)
			queue.append(id)
		return id
	if not by_id.has(norm):
		_add_node(nodes, by_id, tables, norm, raw, null,
			true, true)
		issues.append("Ref target not loadable: " + raw)
	return norm

## Every ref inside one column: [{column, kind, ref_table,
## path}] where path is the extraction path into a cell value
## (["drop"], ["drops", "item"], …) with "*" for array steps.
static func _column_refs(col: Dictionary) -> Array:
	var out: Array = []
	_refs_in(col, str(col.get("name", "")), [], "", out)
	return out

static func _refs_in(shape: Dictionary, label: String,
		path: Array, kind_prefix: String, out: Array,
		depth: int = 0) -> void:
	# Legit nesting is at most array>struct>struct>array; a
	# corrupt schema whose fields contain themselves (only by
	# assigning columns in code) recursed to stack overflow.
	# validate() names the corrupt schema; the graph just stops.
	if depth > 8:
		return
	var type := str(shape.get("type", "string"))
	match type:
		"ref":
			out.append({"column": label,
				"kind": kind_prefix + "ref",
				"ref_table": DatumTable.ref_table_of(shape),
				"path": path})
		"array":
			var element := str(shape.get("element_type", "string"))
			if element == "ref":
				out.append({"column": label,
					"kind": kind_prefix + "array_ref",
					"ref_table": DatumTable.ref_table_of(shape),
					"path": path + ["*"]})
			elif element == "struct":
				_refs_in({"type": "struct",
					"fields": _fields_of(shape)}, label,
					path + ["*"], kind_prefix + "array_", out,
					depth + 1)
			elif element == "array" \
					and DatumTable.inner_type_of(shape) == "ref":
				# array(array(ref)): the one ref shape with no struct in it
				# that this walk would otherwise skip entirely — no edge, so
				# its dangling ids, self-reference and cycles would be
				# invisible under ok=true while validate() flags the same
				# cells.
				out.append({"column": label,
					"kind": kind_prefix + "nested_array_ref",
					"ref_table": DatumTable.ref_table_of(shape),
					"path": path + ["*", "*"]})
		"struct":
			# kind_prefix names the containers outside this
			# struct: "" -> struct_, "array_" -> array_struct_,
			# "struct_" -> nested_struct_, "array_struct_" ->
			# array_nested_struct_.
			var prefix := kind_prefix
			if prefix == "" or prefix.ends_with("array_"):
				prefix += "struct_"
			elif prefix.ends_with("struct_") \
					and not prefix.ends_with("nested_struct_"):
				prefix = prefix.left(prefix.length() - 7) \
					+ "nested_struct_"
			for field in _fields_of(shape):
				_refs_in(field,
					label + "." + str(field.get("name", "")),
					path + [str(field.get("name", ""))],
					prefix, out, depth + 1)

static func _fields_of(shape: Dictionary) -> Array:
	var fields = shape.get("fields", [])
	if not (fields is Array):
		return []
	var out: Array = []
	for f in fields:
		if f is Dictionary:
			out.append(f)
	return out

## Ref ids one coerced cell holds along an extraction path.
## The caller coerces the whole cell through its column
## first, exactly as validate() reads it, so this walk only
## ever sees the canonical form (arrays, struct Dictionaries,
## ref Strings). The hand-rolled draft extraction it
## replaced diverged both ways: JSON-text array(struct) and
## packed-array cells coerce() accepts extracted as zero
## references, while a refused draft (a bare struct object
## in an array(struct) column) counted its id as dangling.
static func _cell_ref_ids(value: Variant, path: Array,
		out: Array) -> void:
	if path.is_empty():
		out.append(str(value) if value is String
			or value is StringName else "")
		return
	var step := str(path[0])
	if step == "*":
		if value is Array:
			for item in value:
				_cell_ref_ids(item, path.slice(1), out)
		return
	if value is Dictionary and value.has(step):
		_cell_ref_ids(value[step], path.slice(1), out)

## [references, empty] one cell's ids add to an edge,
## recording distinct and dangling ids in place.
static func _tally_ref_ids(ids: Array, target: DatumTable,
		target_ids: Dictionary, distinct: Dictionary,
		dangling: Dictionary) -> Array:
	var references := 0
	var empty := 0
	for rid in ids:
		if str(rid) == "":
			empty += 1
			continue
		references += 1
		# Ids are case-insensitive keys: "SWORD" and "sword"
		# are one distinct target and neither dangles when
		# row "sword" exists (validate() reads refs so too).
		distinct[str(rid).to_lower()] = true
		if target != null and not target_ids.has(str(rid).to_lower()) \
				and not dangling.has(str(rid).to_lower()):
			dangling[str(rid).to_lower()] = str(rid)
	return [references, empty]

static func _make_edge(from_id: String, t: DatumTable,
		col: Dictionary, ref: Dictionary, to_id: String,
		tables: Dictionary) -> Dictionary:
	var col_name := str(col.get("name", ""))
	var target: DatumTable = tables.get(to_id)
	var target_ids := {}
	if target != null:
		for rid in target.row_ids():
			target_ids[str(rid).to_lower()] = true
	var references := 0
	var empty := 0
	var distinct := {}
	var dangling := {}
	var missing_cells := 0
	for r in t.rows:
		if not (r is Dictionary):
			continue
		var vals = r.get("values", {})
		if not (vals is Dictionary):
			continue
		# A missing cell reads as the column default
		# (get_cell returns it, validate() flags a dangling
		# one), so it counts as that reference instead of
		# reporting zero for the row.
		var raw: Variant
		if vals.has(col_name):
			raw = vals[col_name]
		else:
			missing_cells += 1
			raw = DatumTable._default_view(col)
		# Coerce through the column, like validate(): a
		# refused cell holds no countable reference (the
		# refusal itself is validate()'s to name).
		var coerced := DatumTable.coerce(raw, col)
		if not coerced.ok:
			continue
		var ids: Array = []
		_cell_ref_ids(coerced.value, ref.path, ids)
		var tally := _tally_ref_ids(ids, target, target_ids,
			distinct, dangling)
		references += int(tally[0])
		empty += int(tally[1])
	if missing_cells == 0:
		# The schema default is a live reference even when
		# no row reads it yet — validate() flags a dangling
		# one with every row stored, and with no rows at
		# all. Count it once; an all-empty default (the
		# usual "" / []) is no reference and stays uncounted
		# so clean tables keep their exact counts.
		var default_ids: Array = []
		_cell_ref_ids(DatumTable._default_view(col),
			ref.path, default_ids)
		var holds_ref := false
		for rid in default_ids:
			if str(rid) != "":
				holds_ref = true
				break
		if holds_ref:
			var tally := _tally_ref_ids(default_ids, target,
				target_ids, distinct, dangling)
			references += int(tally[0])
			empty += int(tally[1])
	var dangling_list: Array = dangling.values()
	dangling_list.sort()
	return {"from": from_id, "from_name": t.table_name,
		"column": str(ref.column), "kind": str(ref.kind),
		"to": to_id,
		"to_name": target.table_name if target != null
			else _path_name(str(ref.ref_table)),
		"ref_table": str(ref.ref_table),
		"references": references, "distinct": distinct.size(),
		"empty": empty, "dangling": dangling_list,
		"dangling_count": dangling_list.size()}

static func _self_referencing(edges: Array) -> Array:
	var out: Array = []
	for e in edges:
		if str(e.from) == str(e.to) and str(e.from) not in out:
			out.append(str(e.from))
	return out

static func _unreferenced(nodes: Array, edges: Array) -> Array:
	var targeted := {}
	for e in edges:
		targeted[str(e.to)] = true
	var out: Array = []
	for node in nodes:
		if not targeted.has(str(node.id)) \
				and not bool(node.missing):
			out.append(str(node.id))
	return out

## Table-level cycles (length > 1; self loops are reported in
## self_referencing). Each cycle once, smallest id first.
## Enumerating every simple cycle is exponential in a dense
## ref graph (12 fully-linked tables hung for minutes), so the
## search is work-bounded: at most _MAX_CYCLES cycles and a
## step budget, with truncated=true when either cut it short —
## the graph still proves cycles exist, it just stops listing
## all of them. Small graphs enumerate exactly as before.
const _MAX_CYCLES := 64
const _CYCLE_STEP_BUDGET := 200000
static func _find_cycles(nodes: Array, edges: Array) -> Dictionary:
	var adjacency := {}
	for node in nodes:
		adjacency[str(node.id)] = []
	for e in edges:
		if str(e.from) != str(e.to) \
				and adjacency.has(str(e.from)) \
				and str(e.to) not in adjacency[str(e.from)]:
			adjacency[str(e.from)].append(str(e.to))
	var cycles: Array = []
	var seen := {}
	var depth_cut := false
	var ids: Array = adjacency.keys()
	ids.sort()
	var steps := 0
	for start in ids:
		# DFS paths that return to start, only through ids
		# >= start so each cycle is found from its smallest id.
		var stack: Array = [[start, [start]]]
		while not stack.is_empty():
			steps += 1
			if steps > _CYCLE_STEP_BUDGET \
					or cycles.size() >= _MAX_CYCLES:
				return {"cycles": cycles, "truncated": true}
			var entry: Array = stack.pop_back()
			var node := str(entry[0])
			var path: Array = entry[1]
			for next in adjacency.get(node, []):
				if str(next) == str(start) and path.size() > 1:
					var key := "->".join(path)
					if not seen.has(key):
						seen[key] = true
						cycles.append(path.duplicate())
				elif str(next) >= str(start) \
						and str(next) not in path:
					# No silent depth cap: a 33-table ring would otherwise
					# report no cycles at all. The step budget bounds the
					# work; only a path past 512 (copy cost) cuts, and that
					# cut is reported as truncated.
					if path.size() < 512:
						stack.append([next, path + [next]])
					else:
						depth_cut = true
	return {"cycles": cycles, "truncated": depth_cut}

# ---------------------------------------------------------------- export

## Dictionary entries of a graph list, skipping anything else:
## to_text/to_mermaid accept a graph a caller built or edited by hand, and a
## corrupt entry would otherwise script-error the whole render instead of
## being skipped.
static func _dict_entries(value: Variant) -> Array:
	var out: Array = []
	if value is Array:
		for entry in value:
			if entry is Dictionary:
				out.append(entry)
	return out

static func _int_of(value: Variant) -> int:
	if value is int:
		return value
	if value is float and is_finite(value):
		return int(value)
	return 0


## Corrupt option values (bool([]) script-errors and aborts
## the whole scan) fall back to the documented default.
static func _bool_of(value: Variant, fallback: bool) -> bool:
	if value is bool:
		return value
	if value is int or value is float:
		return value != 0
	if value is String or value is StringName:
		var text := str(value).to_lower()
		if text in ["true", "1", "yes"]:
			return true
		if text in ["false", "0", "no"]:
			return false
	return fallback

## Graph fields are strings in a graph from_tables/scan_folder
## built, but to_text/to_mermaid also take a hand-built (or
## C#-built) Dictionary: a container/cyclic field through
## str() spammed engine recursion ERRORs and expanded to
## kilobytes of label. _name_text keeps strings/scalars
## verbatim and bounds containers, like every other door.
static func _graph_text(v: Variant) -> String:
	return DatumText._name_text(v)

## Human-readable summary: one block per table, its outgoing
## refs with counts, then cycles / dangling / unreferenced.
static func to_text(graph: Dictionary) -> String:
	if _graph_text(graph.get("error", "")) != "":
		return "Relationship graph failed: " + _graph_text(graph.error)
	var lines: Array = []
	var nodes := _dict_entries(graph.get("nodes", []))
	var edges := _dict_entries(graph.get("edges", []))
	lines.append("Datum relationships: %d %s, %d ref %s"
		% [nodes.size(), DatumText.plural(nodes.size(), "table", "tables"), edges.size(), DatumText.plural(edges.size(), "column", "columns")])
	var by_from := {}
	for e in edges:
		if not by_from.has(_graph_text(e.get("from", ""))):
			by_from[_graph_text(e.get("from", ""))] = []
		by_from[_graph_text(e.get("from", ""))].append(e)
	var sorted_nodes := nodes.duplicate()
	sorted_nodes.sort_custom(func(a, b):
		return _graph_text(a.get("name", "")) < _graph_text(b.get("name", "")))
	for node in sorted_nodes:
		var flags := ""
		if _bool_of(node.get("missing", false), false):
			flags = " [missing]"
		elif _bool_of(node.get("external", false), false):
			flags = " [external]"
		lines.append("")
		lines.append("%s (%s) — %d %s, %d %s%s"
			% [_graph_text(node.get("name", "")),
				_graph_text(node.get("path", ""))
					if _graph_text(node.get("path", "")) != ""
					else _graph_text(node.get("id", "")),
				_int_of(node.get("rows", 0)),
				"row" if _int_of(node.get("rows", 0)) == 1 else "rows",
				_int_of(node.get("columns", 0)),
				"column" if _int_of(node.get("columns", 0)) == 1 else "columns",
				flags])
		var out_edges: Array = by_from.get(_graph_text(node.get("id", "")), [])
		if out_edges.is_empty():
			lines.append("  (no outgoing references)")
		for e in out_edges:
			var line := "  %s [%s] -> %s: %d %s, %d distinct, %d empty" \
				% [_graph_text(e.get("column", "")), _graph_text(e.get("kind", "")),
					_graph_text(e.get("to_name", "")),
					_int_of(e.get("references", 0)),
					"reference" if _int_of(e.get("references", 0)) == 1 else "references",
					_int_of(e.get("distinct", 0)),
					_int_of(e.get("empty", 0))]
			var dangling: Array = e.get("dangling", []) \
				if e.get("dangling", []) is Array else []
			if _int_of(e.get("dangling_count", 0)) > 0:
				line += ", DANGLING: %s" \
					% ", ".join(dangling.slice(0, 8).map(
						func(x): return _graph_text(x)))
				if dangling.size() > 8:
					line += " …(+%d)" % (dangling.size() - 8)
			lines.append(line)
	var cycles: Array = graph.get("cycles", []) \
		if graph.get("cycles", []) is Array else []
	if not cycles.is_empty():
		lines.append("")
		lines.append("Cycles:")
		for cycle in cycles:
			if not (cycle is Array) or cycle.is_empty():
				continue
			var names := _names_for(graph, cycle)
			lines.append("  " + " -> ".join(names) + " -> "
				+ _graph_text(names[0]))
		if _bool_of(graph.get("cycles_truncated", false), false):
			lines.append("  … (cycle list truncated; "
				+ "more cycles exist)")
	elif _bool_of(graph.get("cycles_truncated", false), false):
		# Truncated with none listed yet is not "no cycles":
		# the search was cut before it could prove any.
		lines.append("")
		lines.append("Cycles: … (cycle search truncated; "
			+ "cycles may exist)")
	var self_ref: Array = graph.get("self_referencing", []) \
		if graph.get("self_referencing", []) is Array else []
	if not self_ref.is_empty():
		lines.append("Self-referencing: %s"
			% ", ".join(_names_for(graph, self_ref)))
	var unref: Array = graph.get("unreferenced", []) \
		if graph.get("unreferenced", []) is Array else []
	if not unref.is_empty():
		lines.append("Not referenced by any table: %s"
			% ", ".join(_names_for(graph, unref)))
	var issues: Array = graph.get("issues", []) \
		if graph.get("issues", []) is Array else []
	for issue in issues:
		lines.append("Issue: " + _graph_text(issue))
	return "\n".join(lines) + "\n"

static func _names_for(graph: Dictionary, ids: Array) -> Array:
	var by_id := {}
	for node in _dict_entries(graph.get("nodes", [])):
		by_id[_graph_text(node.get("id", ""))] = _graph_text(node.get("name", ""))
	var out: Array = []
	for id in ids:
		out.append(_graph_text(by_id.get(_graph_text(id), _graph_text(id))))
	return out

## Mermaid flowchart (paste into a .md file or mermaid.live). options:
## direction ("LR" default, "TD", "RL", "TB", "BT"; case-insensitive). An
## unknown option key or a direction mermaid does not know renders an error
## node naming it instead of silently drawing flowchart LR — {"directoin":
## "TD"} would otherwise do exactly that, where scan_folder/from_tables
## refuse the same typo by name. The error node is this render's only error
## channel, like a failed graph's.
static func to_mermaid(graph: Dictionary,
		options: Dictionary = {}) -> String:
	var unknown := _unknown_options(options, ["direction"])
	if unknown != "":
		return "flowchart LR\n    error[\"%s\"]\n" \
			% _mermaid_label(unknown)
	var raw_direction: Variant = options.get("direction", "LR")
	if not (raw_direction is String
			or raw_direction is StringName):
		return "flowchart LR\n    error[\"%s\"]\n" \
			% _mermaid_label(
				"direction must be a string (LR, RL, TD, TB, BT), got %s"
				% DatumText._bounded_text(raw_direction))
	var direction := str(raw_direction).strip_edges().to_upper()
	if direction not in ["LR", "RL", "TD", "TB", "BT"]:
		return "flowchart LR\n    error[\"%s\"]\n" \
			% _mermaid_label(
				"Unknown direction '%s' (use LR, RL, TD, TB, BT)"
				% DatumText._bounded_text(str(raw_direction)))
	var lines: Array = ["flowchart " + direction]
	if _graph_text(graph.get("error", "")) != "":
		lines.append("    error[\"%s\"]"
			% _mermaid_label(_graph_text(graph.error)))
		return "\n".join(lines) + "\n"
	var alias := {}
	var nodes := _dict_entries(graph.get("nodes", []))
	var next_key := 0
	for node in nodes:
		var node_id := _graph_text(node.get("id", ""))
		# A duplicate id would otherwise overwrite the alias, so edges would
		# silently move to the last duplicate; first wins.
		if alias.has(node_id):
			continue
		var key := "n%d" % next_key
		next_key += 1
		alias[node_id] = key
		var missing := _bool_of(node.get("missing", false), false)
		var label := _mermaid_label(_graph_text(node.get("name", "")))
		if missing:
			label += " (missing)"
		else:
			label += "<br/>%d rows" % _int_of(node.get("rows", 0))
		var shape := "[[\"%s\"]]" % label if missing \
			else "[\"%s\"]" % label
		lines.append("    %s%s" % [key, shape])
	for e in _dict_entries(graph.get("edges", [])):
		# An endpoint outside the node list would otherwise default to n0,
		# drawing a confident self-loop on the wrong table; it gets a named
		# missing placeholder instead.
		for endpoint in [_graph_text(e.get("from", "")),
				_graph_text(e.get("to", ""))]:
			if not alias.has(endpoint):
				var key := "n%d" % next_key
				next_key += 1
				alias[endpoint] = key
				lines.append("    %s[[\"%s (missing)\"]]"
					% [key, _mermaid_label(endpoint)])
		var label := _graph_text(e.get("column", ""))
		if _int_of(e.get("dangling_count", 0)) > 0:
			label += " (%d dangling)" \
				% _int_of(e.get("dangling_count", 0))
		lines.append("    %s -->|\"%s\"| %s"
			% [_graph_text(alias[_graph_text(e.get("from", ""))]),
				_mermaid_label(label),
				_graph_text(alias[_graph_text(e.get("to", ""))])])
	return "\n".join(lines) + "\n"

static func _mermaid_label(text: String) -> String:
	# < > too: a table name carrying <br/>/<b> injected live
	# HTML into the rendered label (our own <br/> row suffix
	# is appended after escaping, so it still renders).
	return text.replace("\"", "'").replace("[", "(") \
		.replace("]", ")").replace("|", "/") \
		.replace("<", "&lt;").replace(">", "&gt;") \
		.replace("\n", " ").replace("\r", " ")
