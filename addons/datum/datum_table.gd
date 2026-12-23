@tool
class_name DatumTable
extends Resource
## Typed data table. Columns: {name,type,required,min,max,options,default}
## Rows: {id:String, values:Dictionary}
## Array columns: type="array" + element_type=<scalar type>; options hold enum
## element options, min/max/pattern/max_length apply per element,
## min_items/max_items bound the length, unique=true forbids duplicate
## elements, required means at least one element. unique_rows=true on
## any column forbids two rows holding the same non-empty value in it
## (empty cells are exempt; equality is semantic, so a draft "12"
## duplicates 12 and -0.0 duplicates 0.0): validate() flags every row
## of a duplicate group, set_cell and the bulk actions refuse creating
## one, and add_row/import/merge store drafts for validate() to flag,
## like the other constraints. Cells store a real Array in
## the .tres; CSV encodes them as JSON (["fire","ice"], [1,2,3]) and also
## accepts the shorthand fire;ice / 1;2;3 on import.
## "stringname" cells store a real StringName (default &"") and behave
## like string for sort/search/query/find-replace, pattern and
## max_length included; CSV/JSON carry the plain text. It is also an
## array element type (array(stringname)).
## "random_range" cells store {"min": float, "max": float} (default
## {"min": 0.0, "max": 1.0}); coerce also accepts a Vector2, a
## [min, max] pair and "min..max" text (the CSV form; JSON carries
## the object). min <= max, both finite. roll_range() rolls one.
## Column min/max/pattern/max_length do not apply to it.
## A column may carry an optional "category" string (editor grouping;
## absent/"" = uncategorized) — see categories()/set_column_category().
## A column may also carry an optional "display_name" string: a
## human label in any language/script (e.g. an Arabic alias for the
## ASCII identifier "damage"). It is display-only — the identifier
## stays the key everywhere (cells, code, CSV/JSON headers, refs) —
## see column_display_name()/set_column_display_name(). Preserved by
## JSON + schema-CSV round-trips, schema_snapshot()/migration,
## rename/retype/duplicate and the binary format; plain CSV headers
## cannot carry it (the export report names the loss).
## Localization: string columns named <field>_<locale> (name_en,
## name_ar) export to Godot Translation resources and register with
## TranslationServer — see to_translations()/register_translations()/
## localized_cell()/missing_translations().
## Binary format: save_binary()/load_binary() write/read ".datum"
## (magic + version + SHA-256 + var_to_bytes payload), the compact
## shipping format.
## Nested arrays: type="array", element_type="array" and
## inner_type=<scalar element type> store an Array of Arrays, one
## extra level only — a deeper inner_type ("array"/"struct"/"curve"…)
## is refused by name. options/ref_table and min/max/pattern/
## max_length apply to the inner scalar; min_items/max_items/unique
## apply to the outer array. Specs: "array(array(int))", "int[][]".
## CSV cells are JSON ([[1,2],[3]]); there is no ";" shorthand for
## the nested form (it cannot spell the inner boundaries).
## "struct" cells store a Dictionary; the column carries
## fields=[{name, type, …}]. A field is a scalar
## (STRUCT_FIELD_TYPES), an array of scalars/enum/ref
## ({type:"array", element_type, options?/ref_table?}), a curve, a
## gradient, or one nested struct ({type:"struct", fields:[…]} —
## the nested struct's fields take the same set minus struct, so
## struct-in-struct is one level only; deeper shapes — array of
## array/struct/curve, a struct in the nested struct — are refused
## by name). A plain ref field ({type:"ref", ref_table}) holds one
## row id, like a ref column. Specs:
## "struct(hp:int,tags:array(string),power:curve,inner:struct(mp:int))",
## "array(struct(hp:int))" for an array of structs
## (element_type="struct" + fields on the column). A missing field
## reads as its type default; an unknown field is refused.
## CSV/JSON cells are the JSON object.
## "curve" cells store {"points": [[x, y], ...]} sorted by x, plus
## an optional "easing" naming how sampling bends between points
## (CURVE_EASINGS — "ease_in", "smoothstep", "catmull_rom", …;
## absent/"linear" is the linear default and canonicalizes away,
## so pre-easing cells read and compare exactly as before;
## "cubic" is an alias of "cubic_in_out"). Duplicate x and unknown
## easings are refused by name; default [[0,0],[1,1]]; empty
## points is a legal cleared cell. "gradient" cells store
## {"stops": [[offset, "#rrggbb"], ...]} sorted by offset in 0..1
## (duplicate offset refused; default black→white). CSV/JSON cells
## are the JSON object; sample_curve_cell()/sample_gradient_cell()
## read them (eased/linear, clamped at the ends).
## editor_meta is generic table metadata stored in the .tres
## (the editor keeps e.g. "cond_rules" and "locked" there so they
## travel with the file). Non-empty editor_meta is preserved by
## JSON export/import and by the CSV schema line, and diff_table
## reports changes to it; plain CSV cannot carry it (the export
## report names the loss) and merge_table does not merge it.
const TYPES := ["string","stringname","int","float","bool","enum","color","vector2","vector3","texture","scene","resource","ref","array","random_range","struct","curve","gradient"]
## Easing names interpolate()/curve_lookup()/sample_curve() accept
## (see curve_easing_name for the aliases); "catmull_rom" is the
## spline through the neighbouring points, the rest remap the
## fraction between the bracketing points.
const CURVE_EASINGS := ["linear","step","ease_in","ease_out","ease_in_out","cubic_in","cubic_out","cubic_in_out","smoothstep","smootherstep","catmull_rom"]
## The closed column schema; validate() and from_json() both flag
## anything else (a hand-edited "minimum" typo silently dropped
## the constraint it meant to set).
const COLUMN_FIELDS := ["name","type","required","options","element_type","ref_table",
	"min","max","pattern","max_length","min_items","max_items","unique","unique_rows","default","category","inner_type","fields","display_name"]
## Array element types: the scalars, plus "array" (one nested level,
## inner_type names the scalar) and "struct" (fields on the column).
const ELEMENT_TYPES := ["string","stringname","int","float","bool","enum","color","vector2","vector3","texture","scene","resource","ref","array","struct"]
## Struct field scalar types (ref carries its ref_table on the
## field, like array(ref)). A struct field may also be one of
## STRUCT_FIELD_CONTAINER_TYPES (array/curve/gradient/nested
## struct, bounded as the header note spells out); a bare
## texture/scene/resource/random_range field is refused.
const STRUCT_FIELD_TYPES := ["string","stringname","int","float","bool","enum","color","vector2","vector3","ref"]
const STRUCT_FIELD_CONTAINER_TYPES := ["array","curve","gradient","struct"]
## What a struct field's array may hold: the scalars (enum
## included, options on the field) plus ref (ref_table on the
## field). Array-of-array/struct/curve/gradient is deeper than
## the one struct level and is refused by name.
const STRUCT_ARRAY_ELEMENT_TYPES := ["string","stringname","int","float","bool","enum","color","vector2","vector3","ref"]
const RESOURCE_EXTS := {"texture":["png","jpg","jpeg","webp","svg","bmp","tga","dds","ktx","res","tres"],"scene":["tscn","scn","res"],"resource":["tres","res","tscn","scn","png","jpg","jpeg","webp","svg","ogg","wav","mp3"]}
## Wrong-typed stored fields a load refused, field -> issue: a hand-edited
## .tres with rows = {...} / columns = "x" / table_name = 42 / editor_meta =
## [...] would otherwise load as a silently EMPTY table (the typed property
## conversion fails before any setter could run, and a setter would also
## strip the property's static type for every `:=` reader), then validate()
## would say clean and the next save would overwrite the file with the empty
## table. Capture is therefore a raw post-load check:
## _tres_raw_field_issues() reads the [resource] assignments in the .tres
## text and names a field whose stored value is the wrong shape.
## Datum.table() records + refuses, validate() names any recorded (or
## still-on-disk) refusal whose field is still at its default, and saving
## over the file is refused while that holds — filling the field (or fixing
## the file) clears it. A binary .res cannot be raw-checked this way; that
## stays a documented limit.
var _load_type_issues := {}

func _record_load_type_issues(issues: Dictionary) -> void:
	for field in issues:
		_load_type_issues[field] = issues[field]

## True while a field still holds its load-refusal default,
## i.e. the refused data has not been replaced in memory.
func _field_at_default(field: String) -> bool:
	match field:
		"table_name": return table_name == "Table"
		"columns": return columns.is_empty()
		"rows": return rows.is_empty()
		"editor_meta": return editor_meta.is_empty()
	return false

## Wrong-typed-field issues still pending ([] when clean):
## recorded at load, plus a raw check of the file this
## table was loaded from when a field still sits at its
## default (the plain load() + validate() path, editor
## included). A field filled since the refusal drops out.
func load_type_issues() -> Array:
	var pending := {}
	for field in _load_type_issues:
		if _field_at_default(str(field)):
			pending[field] = _load_type_issues[field]
	if resource_path.get_extension().to_lower() == "tres" \
			and (table_name == "Table" or columns.is_empty() \
				or rows.is_empty() or editor_meta.is_empty()):
		var raw := _tres_raw_field_issues(resource_path)
		for field in raw:
			if _field_at_default(str(field)):
				pending[field] = raw[field]
	var out: Array = []
	for field in ["table_name", "columns", "rows",
			"editor_meta"]:
		if pending.has(field):
			out.append(pending[field])
	return out

## path -> [modified_time, {field: issue}] raw-scan cache:
## validate() must not re-read a multi-MB .tres per call.
static var _tres_scan_cache := {}

## {field: issue} for [resource] assignments in a .tres
## whose value shape cannot load into the typed field.
static func _tres_raw_field_issues(path: String) -> Dictionary:
	if path.get_extension().to_lower() != "tres" \
			or not FileAccess.file_exists(path):
		return {}
	# mtime alone (second resolution) served a stale clean
	# scan after a same-second rewrite to a wrong-typed file,
	# and the save then destroyed it. The md5 is the identity.
	var md5 := FileAccess.get_md5(path)
	var cached = _tres_scan_cache.get(path)
	if cached is Array and cached.size() == 2 \
			and str(cached[0]) == md5:
		return (cached[1] as Dictionary).duplicate()
	var text := FileAccess.get_file_as_string(path)
	var issues := {}
	# Mask string contents (quotes kept) and ;-comments over the WHOLE file
	# first: a cell or meta note quoting "rows = {...}" across literal
	# newlines would otherwise false-positive, a quoted "rows = []" would
	# mask a real wrong-typed rows, and a multiline string holding a
	# "[section]" line would cut the [resource] region short before the real
	# assignment. Section and assignment spelling then take any whitespace
	# Godot accepts: " [resource]", "[resource]; note", rows={...}, rows\t=
	# ..., a comment or blank lines between the name, the "=" and the value
	# (rows = {...} would load empty and bypass the scan, so the next save
	# would destroy the stored rows).
	var masked := ""
	var in_str := false
	var in_comment := false
	var i := 0
	while i < text.length():
		var ch := text[i]
		if in_comment:
			if ch == "\n":
				in_comment = false
				masked += ch
			else:
				masked += " "
		elif in_str:
			if ch == "\\":
				masked += "  "
				i += 2
				continue
			if ch == "\"":
				in_str = false
				masked += ch
			else:
				masked += "\n" if ch == "\n" else " "
		elif ch == "\"":
			in_str = true
			masked += ch
		elif ch == ";":
			in_comment = true
			masked += " "
		else:
			masked += ch
		i += 1
	var section_re := RegEx.new()
	section_re.compile("(?m)^[ \t]*\\[resource\\][ \t\r]*$")
	var section := section_re.search(masked)
	if section != null:
		var region := masked.substr(section.get_end())
		var next_re := RegEx.new()
		# A section header, not a nested-array line ("[1, 2]"
		# inside a pretty-printed rows value cut the region).
		next_re.compile("(?m)^[ \t]*\\[[a-z_]+[ \t\\]]")
		var next_section := next_re.search(region)
		if next_section != null:
			region = region.substr(0, next_section.get_start())
		var wants := {"table_name": "a String",
			"columns": "an Array", "rows": "an Array",
			"editor_meta": "a Dictionary"}
		var re := RegEx.new()
		re.compile("(?m)^[ \t]*(table_name|columns|rows|editor_meta)[ \t\r\n]*=[ \t\r\n]*([^ \t\r\n])")
		var last := {}
		# Region only: searching the whole file let a
		# sub_resource property spelled rows={…} condemn a
		# table whose [resource] simply omits rows.
		for m in re.search_all(region):
			last[m.get_string(1)] = m.get_string(2)
		for field in wants:
			if not last.has(field):
				continue
			var first := str(last[field])
			var ok := false
			match str(field):
				"table_name":
					ok = first == "\"" or first == "&"
				"columns", "rows":
					ok = first in ["[", "P", "A"]
				"editor_meta":
					ok = first == "{"
			if not ok:
				issues[field] = "Stored %s is not %s; the field was NOT loaded and saving is refused until the file or the field is fixed, so the file is not overwritten with an empty table" % [field, wants[field]]
	_tres_scan_cache[path] = [md5, issues]
	return issues.duplicate()

@export var table_name: String = "Table"
@export var columns: Array = []
@export var rows: Array = []
## Generic table metadata that travels in the .tres (see the header
## note): editor state like conditional-format rules ("cond_rules")
## and the editor lock ("locked"), or anything a game wants beside
## its data. Plain data only — JSON export carries it verbatim.
@export var editor_meta: Dictionary = {}

# Last path this table saved to / loaded from through the
# save/load doors. resource_path is the engine identity and
# only one live resource can own a path: when another table
# already owns it, adopting must not steal it (take_over_path
# silently cleared the first holder's resource_path, so its
# later save_table_file() refused "no path"). This memory
# lets a table whose identity was taken over still save
# back to its file.
var _own_path := ""

# Lazily built id -> [position, row Dictionary, holder count] index.
# The count tracks duplicate ids (hand-edited data): renaming the
# first holder must leave the index pointing at the next one, or
# that row vanished from has_row/get_row on big tables and
# add_row happily created another duplicate. A hit is verified
# (same rows Array object, same size, row still at that position with that
# id), so direct external edits (undo assigning a snapshot Array, in-place
# sort, appends) rebuild instead of serving stale rows. API mutations
# maintain it incrementally, keeping add_row/get_row O(1) on big tables.
var _row_index := {}
# lower(id) -> [first spelling, holder count, first other
# spelling]: row ids are case-insensitive keys (the editor
# rename path and column names already enforce that), so
# Sword/sword must not coexist. Riding the row index keeps
# the add_row/rename case check O(1) on a big table instead
# of the editor's per-rename scan.
var _row_case_index := {}
# Built lazily on the first big-table case check: building
# it in _ensure_index taxed every get_row/remove_rows on a
# big table for a check those paths never make. While live
# it is maintained incrementally; a mutation that cannot
# patch it cheaply just marks it not-live to rebuild once.
var _case_index_live := false
# Cells an import refused (from_csv coerce failures, incl.
# duplicate JSON keys in cell text): rid -> {column: error}.
# The imported table stores the column default there, so a
# merge of that table must skip the cell instead of
# overwriting the existing value with the default.
# Runtime-only, never exported.
var _import_refused_cells := {}
var _index_rows: Array = []
var _index_size := -1
# Owners index for unique_rows single-cell checks on big
# tables: column name -> {owners: coerced value ->
# [[row position, row id], ...] in row order, rows_ref,
# rows_size, col_snapshot}. Proving "no other row holds
# this value" by rescanning every row made one set_cell
# on a 5,000-row unique column cost tens of ms, so a
# balance loop editing cells one by one was quadratic.
# Any mutation that is not the set_cell maintaining the
# index emits changed, which clears it; rows reassignment
# and schema edits are caught by the stored identity /
# snapshot, and rebuild_row_index() clears it too. Only
# past _MISS_SCAN_LIMIT rows, where the row index already
# asks for rebuild_row_index() after direct in-place
# edits — small tables keep the exact scan, so a direct
# edit there is still seen. set_cell suppresses the
# clear for its own emit after updating the index.
var _unique_owners_cache := {}
var _unique_cache_suppress := 0

func _init() -> void:
	changed.connect(_unique_cache_changed)

func _unique_cache_changed() -> void:
	if _unique_cache_suppress == 0:
		_unique_owners_cache.clear()

func _ensure_index() -> void:
	if is_same(rows, _index_rows) and rows.size() == _index_size: return
	_row_index.clear()
	_row_case_index.clear()
	_case_index_live = false
	for i in rows.size():
		var r = rows[i]
		if r is Dictionary:
			var rid := _name_text(r.get("id",""))
			if _row_index.has(rid):
				var e: Array = _row_index[rid]
				e[2] = int(e[2]) + 1
			else:
				_row_index[rid] = [i, r, 1]
	_index_rows = rows
	_index_size = rows.size()

## Past this many rows a lookup miss trusts the index instead of
## scanning every row to catch an in-place id edit
## (rows[0]["id"] = "x"): scanning made has_row()/get_row() of a
## missing id ~15 ms each on a 10k table (1,000 misses = 15 s), so
## any "check then add" loop over new ids went quadratic. Small
## tables still scan, so in-place renames keep working there; on a
## big table call rebuild_row_index() after direct rows edits (the
## same contract _has_row_fast/add_row already had).
const _MISS_SCAN_LIMIT := 512

## Internal raw row Dictionary (not a copy), {} when absent.
func _lookup_row(row_id: String) -> Dictionary:
	_ensure_index()
	var entry = _row_index.get(row_id)
	if entry is Array and entry.size() >= 2:
		var pos := int(entry[0])
		var stored_id: Variant = (entry[1] as Dictionary) \
			.get("id", "")
		if pos >= 0 and pos < rows.size() and is_same(rows[pos], entry[1]) \
				and ((stored_id is String \
						and stored_id == row_id) \
					or (not (stored_id is String) \
						and _name_text(stored_id) == row_id)):
			return entry[1]
		_index_size = -1; _ensure_index()  # moved/replaced in place: rebuild
		entry = _row_index.get(row_id)
		if entry is Array and entry.size() >= 2: return entry[1]
		return {}
	# Miss: an in-place id rename is invisible to the index checks above,
	# so confirm with one scan before reporting absence — but only on
	# small tables (see _MISS_SCAN_LIMIT); a big table's index is
	# trusted, exactly as add_row already trusted it.
	if rows.size() > _MISS_SCAN_LIMIT: return {}
	for r in rows:
		if r is Dictionary and _name_text(r.get("id","")) == row_id:
			_index_size = -1; _ensure_index()
			return r
	return {}

## Duplicate check for add_row; same miss-scan contract as
## _lookup_row (see _MISS_SCAN_LIMIT).
func _has_row_fast(row_id: String) -> bool:
	_ensure_index()
	if _row_index.has(row_id):
		return not _lookup_row(row_id).is_empty()
	if rows.size() > _MISS_SCAN_LIMIT: return false
	for r in rows:
		if r is Dictionary and _name_text(r.get("id","")) == row_id:
			_index_size = -1; _ensure_index()
			return true
	return false

## Force the id index to rebuild on next lookup. Only needed after
## editing `rows` in place on a table larger than the miss-scan limit.
func rebuild_row_index() -> void:
	_index_size = -1
	_unique_owners_cache.clear()

## Index a just-appended row (index live, size one behind).
## Callers append only ids they proved new; if an entry somehow
## exists, count the extra holder instead of replacing the
## first, so a later rename still finds a remaining holder.
func _index_appended(row_id: String, row: Dictionary) -> void:
	if _row_index.has(row_id):
		var e: Array = _row_index[row_id]
		e[2] = int(e[2]) + 1
	else:
		_row_index[row_id] = [rows.size() - 1, row, 1]
	if _case_index_live:
		_case_index_add(row_id)
	_index_size = rows.size()

func _build_case_index() -> void:
	_row_case_index.clear()
	for r in rows:
		if r is Dictionary:
			_case_index_add(_name_text(r.get("id", "")))
	_case_index_live = true

func _case_index_add(rid: String) -> void:
	var lower := DatumText._identity_key(rid)
	var e = _row_case_index.get(lower)
	if e is Array:
		e[1] = int(e[1]) + 1
		if str(e[2]).is_empty() and str(e[0]) != rid:
			e[2] = rid
	else:
		_row_case_index[lower] = [rid, 1, ""]

## Existing row id that differs from new_id only by case,
## "" when there is none. An exact match is not a variant
## (callers report the exact duplicate in its own words);
## except_row/except_id name the row being renamed, so
## recasing it is allowed while another holder of the same
## spelling still blocks. Small tables scan (an in-place id
## edit is invisible to the index, like _lookup_row); big
## tables trust the case index, the _MISS_SCAN_LIMIT
## contract add_row already had.
func _case_variant_of(new_id: String,
		except_row: Dictionary = {},
		except_id: String = "") -> String:
	var lower := DatumText._identity_key(new_id)
	if rows.size() <= _MISS_SCAN_LIMIT:
		for r in rows:
			if r is Dictionary and not is_same(r, except_row):
				var rid := _name_text(r.get("id", ""))
				if rid != new_id and DatumText._identity_key(rid) == lower:
					return rid
		return ""
	_ensure_index()
	if not _case_index_live:
		_build_case_index()
	var e = _row_case_index.get(lower)
	if not (e is Array):
		return ""
	if str(e[0]) == new_id:
		return str(e[2])
	if int(e[1]) == 1 and str(e[0]) == except_id:
		return ""
	return str(e[0])

## First stored spelling of a case-insensitive id, "" when
## absent. composite_row_ids/rows keep the first of a corrupt
## case-variant duplicate pair; composite_row must read that
## same row, not the exact-spelling later duplicate.
func _first_case_spelling(row_id: String) -> String:
	var lower := DatumText._identity_key(row_id)
	if rows.size() <= _MISS_SCAN_LIMIT:
		for r in rows:
			if r is Dictionary:
				var rid := _name_text(r.get("id", ""))
				if DatumText._identity_key(rid) == lower:
					return rid
		return ""
	_ensure_index()
	if not _case_index_live:
		_build_case_index()
	var e = _row_case_index.get(lower)
	return str(e[0]) if e is Array else ""

static func _case_variant_error(new_id: String,
		existing: String) -> String:
	return "Row id '%s' differs only by case or unicode composition from '%s'" \
		% [new_id, existing] \
		+ " — ids are case-insensitive keys"

## "" when the id carries no invisible character, else why
## not, naming the code point. A newline/tab inside an id, a
## zero-width space (U+200B), a bidi control (U+200E/U+200F,
## U+202A-U+202E, U+2066-U+2069) or a BOM (U+FEFF) made two
## ids look identical in every list while keying different
## rows (and U+202E can visually reorder a name into a
## spoof). Arabic, emoji and other visible text stay legal
## (ZWNJ/ZWJ included — emoji sequences and Persian /
## Arabic-script words need them);
## a plain space inside an id stays legal too (only the
## edges are stripped, as before).
static func _id_invisible_issue(row_id: String) -> String:
	for i in row_id.length():
		var cp := row_id.unicode_at(i)
		if cp < 0x20 or cp == 0x7F \
				or (cp >= 0x80 and cp <= 0x9F) \
				or cp == 0xAD or cp == 0x180E \
				or cp == 0x200B or cp == 0x200E \
				or cp == 0x200F \
				or (cp >= 0x202A and cp <= 0x202E) \
				or (cp >= 0x2060 and cp <= 0x2064) \
				or (cp >= 0x2066 and cp <= 0x206F) \
				or cp == 0xFEFF or cp == 0xFFFC:
			return "Row id %s contains an invisible or " \
				% _bounded_text(row_id) \
				+ "control character (U+%04X); ids must be " % cp \
				+ "visible text so two ids cannot look alike"
	return ""

## Issue lists handed back to callers are capped like XLSX
## import's: the first 200 issues plus one summary naming
## how many more there are and the total. A crafted CSV /
## JSON / table with 100k bad rows built a 100k-entry list
## (and validation_report numbered every one into its text)
## when the first page and the total are all anyone reads.
## ok / issue_count are always judged on the uncapped total.
const _MAX_ISSUES := 200
## Hidden-entry count a cap summary stands for, or -1
## when the entry is a real issue. Reports compose capped
## lists (merge folds the import report into the merge
## report; import folds in validate()'s list), and a
## plain re-cap counted the summary as one issue and
## claimed "201 total" for 5000 — the summary must fold
## back into the arithmetic instead of being sliced away.
static func _cap_summary_hidden(issue: Variant) -> int:
	if not (issue is String):
		return -1
	var s: String = issue
	if not s.begins_with("…and ") \
			or not s.ends_with(" total)"):
		return -1
	var mid := s.find(" more issues (")
	if mid < 0:
		return -1
	var hidden_text := s.substr(5, mid - 5)
	var total_text := s.substr(mid + 14,
		s.length() - mid - 21)
	if not hidden_text.is_valid_int() \
			or not total_text.is_valid_int():
		return -1
	var hidden := int(hidden_text)
	# Only this function's own shape folds: the total is
	# the shown page plus the hidden remainder.
	if hidden < 0 or int(total_text) != _MAX_ISSUES + hidden:
		return -1
	return hidden

static func _cap_issues(issues: Array) -> Array:
	var shown: Array = []
	var hidden := 0
	for issue in issues:
		var folded := _cap_summary_hidden(issue)
		if folded >= 0:
			hidden += folded
		else:
			shown.append(issue)
	var total := shown.size() + hidden
	if total <= _MAX_ISSUES:
		return shown
	var out := shown.slice(0, _MAX_ISSUES)
	out.append("…and %d more issues (%d total)" \
		% [total - _MAX_ISSUES, total])
	return out

func column_names() -> Array:
	# String fast path inline: _name_text is a call plus a
	# str() copy per name, and a valid table only stores
	# String names. Corrupt non-strings read as before.
	var out := []
	out.resize(columns.size())
	for i in columns.size():
		var c = columns[i]
		var n: Variant = c.get("name", "") \
			if c is Dictionary else ""
		out[i] = n if n is String else _name_text(n)
	return out

## The column Dictionary for col_name, {} when missing. A
## copy, like get_row: the live Dictionary let a caller
## rename the column or append an enum option by mutating
## the result, silently corrupting the schema with no
## validation and no changed signal. Edit the schema through
## add/rename/retype/remove_column (or the exported columns
## Array directly, the documented raw path).
func get_column(col_name: String) -> Dictionary:
	return _deep_copy(_live_column(col_name))

## The live schema Dictionary for col_name, {} when missing.
## Internal mutators only (set_column_category/display_name,
## change_column_type, the editor's Edit Column):
## get_column's deep copy silently swallowed their writes.
## Never hand this to callers — mutating it edits the schema
## with no validation and no changed signal.
func _live_column(col_name: String) -> Dictionary:
	for c in columns:
		if c is Dictionary:
			var n: Variant = c.get("name", "")
			if (n is String and n == col_name) \
					or (not (n is String) \
						and _name_text(n) == col_name):
				return c
	return {}

func has_column(col_name: String) -> bool:
	for c in columns:
		if c is Dictionary:
			var n: Variant = c.get("name", "")
			if (n is String and n == col_name) \
					or (not (n is String) \
						and _name_text(n) == col_name):
				return true
	return false
func row_count() -> int: return rows.size()
func column_count() -> int: return columns.size()

## --- Column categories: optional editor grouping ---
## Stored as a "category" string on the column schema, only when
## non-empty (absent = uncategorized). Preserved by rename/move/
## change_column_type/duplicate_table and by JSON + schema-CSV
## round-trips; plain CSV headers cannot carry it (the export
## report names the loss). Category names are free text.

## The column's category, "" when uncategorized or unknown column.
func column_category(col_name: String) -> String:
	# Live schema read : get_column deep-copied the
	# whole column (options/fields/default) to read one
	# string, and columns_in_category paid it per column.
	var col := _live_column(col_name)
	var cat = col.get("category", "")
	return str(cat).strip_edges() if cat is String or cat is StringName else ""

## Every category in use, first-appearance (column) order.
func categories() -> Array:
	var out: Array = []
	var seen := {}
	for c in columns:
		if c is Dictionary:
			var cat = c.get("category", "")
			if cat is String or cat is StringName:
				var name := str(cat).strip_edges()
				if name != "" and not seen.has(name):
					seen[name] = true
					out.append(name)
	return out

## Column names in `category`, in column order; "" lists the
## uncategorized columns.
func columns_in_category(category: String) -> Array:
	var want := category.strip_edges()
	var out: Array = []
	for c in columns:
		if c is Dictionary:
			var n := _name_text(c.get("name", ""))
			if n == "":
				continue
			var cat = c.get("category", "")
			var have := str(cat).strip_edges() \
				if cat is String or cat is StringName else ""
			if have == want: out.append(n)
	return out

## Refusal when a column name is defined more than once
## (hand-edited schema): readers resolve the first
## definition, so a schema edit touching only it leaves the
## schema ambiguous under a success report — rename_column
## and change_column_type already refuse this shape.
## remove_column remains the cleanup action. "" when the
## name is defined at most once.
func _duplicate_definition_issue(col_name: String) -> String:
	var definitions := 0
	for c in columns:
		if c is Dictionary and _name_text(c.get("name", "")) == col_name:
			definitions += 1
	if definitions > 1:
		return "Column %s is defined %d times; fix the duplicate definition first" \
			% [col_name, definitions]
	return ""

## Set (or, with "", clear) a column's category. "" = ok.
func set_column_category(col_name: String, category: String) -> String:
	var col := _live_column(col_name)
	if col.is_empty(): return "No such column: " + col_name
	var dup_issue := _duplicate_definition_issue(col_name)
	if dup_issue != "": return dup_issue
	var cat := category.strip_edges()
	if cat.is_empty(): col.erase("category")
	else: col["category"] = cat
	emit_changed(); return ""

## --- Column display names: human label alias ---
## Stored as a "display_name" string on the column schema, only
## when non-empty (absent = the identifier is the label). Any
## language/script — an Arabic alias ("الضرر") for "damage", a
## spaced English label ("Crit Chance") — while the identifier
## stays the one key code, cells, refs and file headers use, so
## renaming the label never breaks a lookup. Preserved by
## rename/move/change_column_type/duplicate_table, by JSON +
## schema-CSV round-trips, by schema_snapshot()/migration (a
## changed alias reports as a constraint change) and by the
## binary format; plain CSV headers cannot carry it (the export
## report names the loss). Duplicate aliases are allowed (free
## text, like categories); column_for_display_name() then
## resolves to the first column carrying the label.

## The column's display label: its display_name alias when set,
## else the identifier itself; "" for an unknown column.
func column_display_name(col_name: String) -> String:
	var col := _live_column(col_name)
	if col.is_empty(): return ""
	var label := _display_alias_of(col)
	return label if label != "" else col_name

## The display alias carried by one live column Dictionary
## ("" when none/corrupt), shared by the per-column reads
## and the whole-schema scans below.
static func _display_alias_of(col: Dictionary) -> String:
	var alias = col.get("display_name", "")
	if not (alias is String or alias is StringName):
		return ""
	var label := str(alias).strip_edges()
	if label.contains("\n") or label.contains("\r"):
		return ""
	return label

## The raw alias only ("" when the column has none or is
## unknown) — column_display_name() is the label to show. A
## corrupt alias the setter would refuse (multi-line, blank,
## non-string; only reachable by assigning columns in code)
## reads as no alias, so a header never renders it raw —
## validate() is the action that names it.
func column_display_alias(col_name: String) -> String:
	return _display_alias_of(_live_column(col_name))

## Every column's display label, {identifier: label} in column
## order — what an editor header row or a UI list should show.
func column_display_names() -> Dictionary:
	# One pass over the live schema : routing each
	# column through column_display_name deep-copied its
	# schema twice and rescanned the column list, so a
	# 1,500-column table took ~15 s to label its headers.
	var out := {}
	for c in columns:
		if c is Dictionary:
			var n := _name_text(c.get("name", ""))
			if n != "" and not out.has(n):
				var label := _display_alias_of(c)
				out[n] = label if label != "" else n
	return out

## Resolve a display label back to its column identifier: an
## exact identifier match wins, then the first column whose
## alias equals the label; "" when neither matches.
func column_for_display_name(label: String) -> String:
	var want := label.strip_edges()
	if want.is_empty(): return ""
	if has_column(want): return want
	for c in columns:
		if c is Dictionary:
			var n := _name_text(c.get("name", ""))
			if n != "" and _display_alias_of(c) == want:
				return n
	return ""

## Set (or, with "", clear) a column's display_name alias.
## "" = ok. The identifier does not move.
func set_column_display_name(col_name: String,
		display_name: String) -> String:
	var col := _live_column(col_name)
	if col.is_empty(): return "No such column: " + col_name
	var dup_issue := _duplicate_definition_issue(col_name)
	if dup_issue != "": return dup_issue
	var label := display_name.strip_edges()
	if label.contains("\n") or label.contains("\r"):
		return "Column %s: display_name must be one line: %s" \
			% [col_name, _bounded_text(display_name)]
	if label.is_empty(): col.erase("display_name")
	else: col["display_name"] = label
	emit_changed(); return ""

## --- Random ranges ---
## Canonical cell: {"min": float, "max": float}. The text form is
## "min..max" with exact float text (the CSV cell form, and what an
## editor text field should show/edit).

## "min..max" for a range value in any coerce-accepted form
## (Dictionary / Vector2 / [min, max] / text); "" when invalid.
static func format_random_range(v: Variant) -> String:
	var res := coerce(v, {"type": "random_range"})
	if not res.ok: return ""
	var d: Dictionary = res.value
	return "%s..%s" % [_float_text(float(d["min"])),
		_float_text(float(d["max"]))]

## Parse "min..max" text: {ok, value, error}, coerce's shape.
static func parse_random_range(text: String) -> Dictionary:
	return coerce(text, {"type": "random_range"})

## Roll one value from a range in any coerce-accepted form,
## uniformly in [min, max]; NAN when the value is not a valid
## range. Pass a seeded RandomNumberGenerator for reproducibility;
## null uses the global RNG.
static func roll_random_range(v: Variant,
		rng: RandomNumberGenerator = null) -> float:
	var res := coerce(v, {"type": "random_range"})
	if not res.ok: return NAN
	var d: Dictionary = res.value
	var lo := float(d["min"]); var hi := float(d["max"])
	if lo == hi: return lo
	# The engine's randf_range overflows at extreme bounds: a
	# valid -1e308..1e308 range rolled NaN every time and
	# 0..DBL_MAX rolled inf (its span arithmetic leaves double
	# range). Blend lo/hi by a unit roll there instead — each
	# term stays within the larger bound, so the result is
	# finite and in [lo, hi]. Ordinary ranges keep randf_range,
	# so seeded sequences for them do not change.
	if not is_finite(hi - lo) \
			or hi > 8.98846567431158e307 \
			or lo < -8.98846567431158e307:
		var t := rng.randf() if rng else randf()
		return clampf(lo * (1.0 - t) + hi * t, lo, hi)
	return rng.randf_range(lo, hi) if rng else randf_range(lo, hi)

## Roll a random_range cell: uniform in [min, max], NAN when the
## row/column does not exist, the column is not random_range, or
## the stored cell is not a valid range (validate() flags those).
func roll_range(row_id: String, col_name: String,
		rng: RandomNumberGenerator = null) -> float:
	var col := _live_column(col_name)
	if col.is_empty() \
			or _name_text(col.get("type", "")) != "random_range" \
			or not has_row(row_id):
		return NAN
	return roll_random_range(_raw_cell(row_id, col), rng)

## --- Table metadata: editor_meta in the file ---
## Values are deep-copied in and out (bounded, like every copy
## here), so callers never alias the stored Dictionary. Keys are
## free text; the editor uses "cond_rules" and "locked".

func has_editor_meta(key: String) -> bool:
	return editor_meta.has(key)

## The stored value for key (a copy), or fallback when absent.
func get_editor_meta(key: String, fallback: Variant = null) -> Variant:
	if not editor_meta.has(key): return fallback
	var v = editor_meta[key]
	return _deep_copy_exact(v)

## Whole metadata as an independent copy.
func editor_meta_copy() -> Dictionary:
	return _deep_copy_exact(editor_meta)

## The editor's conditional-format vocabulary (datum_editor's
## COND_OPS / COND_ROLES); core owns the stored shape so junk
## rules cannot ride in through import or this API and then sit
## invisible/undeletable in the editor's rules dialog.
const COND_RULE_OPS := ["gt", "lt", "eq", "contains"]
const COND_RULE_ROLES := ["warning", "error", "accent"]

## [clean_rules, issues] for a cond_rules value: each rule
## normalized to {column, op, value, role} (missing role reads
## "warning" and a numeric/bool value reads as its text, the
## editor's own defaults), anything else named in issues and
## dropped. check_columns also drops rules naming a column the
## table does not have (import/validate; set_editor_meta leaves
## that to validate() so meta may be set before its columns).
static func _clean_cond_rules(rules: Variant,
		names: Array, check_columns: bool) -> Array:
	if not (rules is Array):
		return [[], ["cond_rules is not an array: " + _bounded_text(rules)]]
	var clean: Array = []
	var issues: Array = []
	for idx in (rules as Array).size():
		var rule = rules[idx]
		var at := "cond_rules[%d]" % idx
		if not (rule is Dictionary):
			issues.append("%s is not an object: %s" % [at, _bounded_text(rule)])
			continue
		var extra := ""
		for k in (rule as Dictionary).keys():
			if not (k is String or k is StringName) \
					or str(k) not in ["column", "op", "value", "role"]:
				extra = _bounded_text(k)
				break
		if extra != "":
			issues.append("%s has unknown key %s (use column, op, value, role)" % [at, extra])
			continue
		var column = (rule as Dictionary).get("column", "")
		if not (column is String or column is StringName) \
				or str(column).strip_edges().is_empty():
			issues.append("%s column is not a column name: %s" % [at, _bounded_text(column)])
			continue
		if str(column) != str(column).strip_edges():
			issues.append("%s column %s has surrounding spaces and can never match a column" % [at, _bounded_text(column)])
			continue
		column = str(column).strip_edges()
		if check_columns and column not in names:
			issues.append("%s names unknown column %s" % [at, _bounded_text(column)])
			continue
		var op = (rule as Dictionary).get("op", "")
		if not (op is String or op is StringName) \
				or str(op) not in COND_RULE_OPS:
			issues.append("%s op is not one of %s: %s" % [at, "/".join(COND_RULE_OPS), _bounded_text(op)])
			continue
		var value = (rule as Dictionary).get("value", "")
		if value is String or value is StringName:
			value = str(value)
		elif value is bool:
			value = "true" if value else "false"
		elif value is int:
			value = str(value)
		elif value is float and is_finite(value):
			value = str(int(value)) if value == floor(value) \
				and absf(value) < 9007199254740992.0 else _float_text(value)
		else:
			issues.append("%s value is not text: %s" % [at, _bounded_text(value)])
			continue
		if str(op) != "eq" and value.strip_edges().is_empty():
			issues.append("%s value is empty (only eq compares against empty)" % at)
			continue
		if str(op) in ["gt", "lt"] \
				and not _parse_float_text(value.strip_edges()).ok:
			issues.append("%s value %s is not a number (%s compares numerically and can never match)" % [at, _bounded_text(value), str(op)])
			continue
		var role = (rule as Dictionary).get("role", "warning")
		if not (role is String or role is StringName) \
				or str(role) not in COND_RULE_ROLES:
			issues.append("%s role is not one of %s: %s" % [at, "/".join(COND_RULE_ROLES), _bounded_text(role)])
			continue
		var normalized := {"column": column, "op": str(op),
			"value": value, "role": str(role)}
		# Rules saved before the editor refused duplicates
		# load back stacked; the first matching rule tints
		# the cell, so an identical later rule is dead
		# weight. Keep the first, drop exact repeats (a
		# different role/value/op is a different rule).
		# Semantic duplicate: eq " " vs eq "", contains
		# case variants, gt "5" vs "5.0" match the exact
		# same cells, so the later rule is unreachable
		# (first match wins) even though text differs.
		var semantic: String = str(value).strip_edges().to_lower()
		var parsed := _parse_float_text(value.strip_edges())
		if str(op) in ["gt", "lt", "eq"] and parsed.ok:
			semantic = "num:" + str(float(parsed.value))
		var sem_key: String = column + "|" + str(op) + "|" + semantic
		var dup := false
		for kept in clean:
			var kept_sem := str(kept.value).strip_edges().to_lower()
			var kept_parsed := _parse_float_text(
				str(kept.value).strip_edges())
			if str(kept.op) in ["gt", "lt", "eq"] and kept_parsed.ok:
				kept_sem = "num:" + str(float(kept_parsed.value))
			if str(kept.column) + "|" + str(kept.op) + "|" \
					+ kept_sem == sem_key:
				dup = true
				break
		if dup:
			issues.append("%s duplicates an earlier rule on %s %s %s (same cells match; the later rule can never tint)" % [at, column, str(op), _bounded_text(value)])
			continue
		if not clean.has(normalized):
			clean.append(normalized)
	return [clean, issues]

## "" when value is plain data editor_meta can carry,
## else why not, with the path to the offending value.
## A Callable/Object/cyclic container stored under ""
## success, then saved to .tres as null / a fresh object /
## the "<circular>" placeholder — silent loss on the next
## reload, with validate() calling the table clean. The
## binary writer already refuses these by name; the meta
## door (and validate, for direct assignment) does too.
static func _editor_meta_plain_issue(value: Variant,
		path: String, ancestors: Array = [],
		depth: int = 0, memo: Dictionary = {}) -> String:
	return _plain_data_issue(value, path, ancestors, depth,
		128, memo)

## Plain-data guard shared by editor_meta and the .tres/.res
## save door: Object/Callable/cyclic values segfaulted
## ResourceSaver, a >100-deep nest silently truncated in
## .tres under success, and a leading U+FEFF in any string
## was stripped by the resource/XML layers on reload.
## Shared substructure (DAG) is memoized by identity at the
## deepest proven depth — re-walking it once per path
## hung validate() on a 20-level DAG, and a subtree proven
## shallow must be re-judged when reused deeper, where
## the same height can pass the depth limit.
static func _plain_data_issue(value: Variant, path: String,
		ancestors: Array = [], depth: int = 0,
		depth_limit: int = 128, memo: Dictionary = {}) -> String:
	var vt := typeof(value)
	if vt == TYPE_OBJECT or vt == TYPE_CALLABLE \
			or vt == TYPE_SIGNAL or vt == TYPE_RID:
		return "%s is a %s; only plain data can be stored" \
			% [path, type_string(vt)]
	if value is String or value is StringName:
		if str(value).begins_with(char(0xFEFF)):
			return "%s starts with a byte-order mark (U+FEFF), which saving would silently strip" % path
		return ""
	if vt != TYPE_ARRAY and vt != TYPE_DICTIONARY:
		return ""
	for anc in ancestors:
		if is_same(value, anc):
			return "%s is cyclic; only plain data can be stored" % path
	if depth >= depth_limit:
		return "%s is nested too deep to store safely" % path
	var bucket := DatumValue._visited_bucket(value)
	var proven: Array = memo.get(bucket, [])
	for entry in proven:
		if is_same(entry[0], value) and int(entry[1]) >= depth:
			return ""
	ancestors.append(value)
	var issue := ""
	if vt == TYPE_DICTIONARY:
		# In place normally; a container key cannot be
		# hashed for its value (a cyclic one prints a
		# recursive_hash ERROR), so meeting one redoes
		# this Dictionary by index, like the binary guard.
		var by_index := false
		for k in value:
			if k is Array or k is Dictionary:
				by_index = true
				break
			issue = _plain_data_issue(k, path + " key",
				ancestors, depth + 1, depth_limit, memo)
			if issue != "": break
			var child_path := path + "." + str(k) \
				if k is String or k is StringName \
				else path + "[" + _bounded_text(k) + "]"
			issue = _plain_data_issue(value[k], child_path,
				ancestors, depth + 1, depth_limit, memo)
			if issue != "": break
		if by_index and issue == "":
			var keys: Array = (value as Dictionary).keys()
			var vals: Array = (value as Dictionary).values()
			for i in keys.size():
				issue = _plain_data_issue(keys[i],
					path + " key", ancestors, depth + 1,
					depth_limit, memo)
				if issue != "": break
				issue = _plain_data_issue(vals[i],
					path + "[" + _bounded_text(keys[i]) + "]",
					ancestors, depth + 1, depth_limit, memo)
				if issue != "": break
	else:
		for i in (value as Array).size():
			issue = _plain_data_issue(value[i],
				"%s[%d]" % [path, i], ancestors, depth + 1,
				depth_limit, memo)
			if issue != "": break
	ancestors.pop_back()
	if issue == "":
		proven.append([value, depth])
		if proven.size() > 256: proven.pop_front()
		memo[bucket] = proven
	return issue

## "" when meta is plain data and the known keys are
## well-formed (locked a bool, cond_rules clean), else
## the first problem. Unknown keys are the caller's game
## data, untouched beyond the plain-data rule.
func _editor_meta_issue(meta: Dictionary) -> String:
	var plain := _editor_meta_plain_issue(meta, "editor_meta")
	if plain != "": return plain
	if meta.has("locked") and not (meta["locked"] is bool):
		# _bounded_text directly: JSON.stringify first
		# printed a circular-structure ERROR (and built the
		# whole text) for a cyclic/huge locked value.
		return "editor_meta locked must be a bool: " + _bounded_text(meta["locked"])
	if meta.has("cond_rules"):
		var cleaned := _clean_cond_rules(meta["cond_rules"], [], false)
		if not (cleaned[1] as Array).is_empty():
			return "editor_meta " + str(cleaned[1][0])
	return ""

## Set one key. "" = ok. The known keys are shape-checked (locked must be a
## bool, cond_rules must be clean rules — a hand-written "false" lock or
## junk rule would otherwise store verbatim and then misbehave invisibly in
## the editor); other keys are free-form game data.
func set_editor_meta(key: String, value: Variant) -> String:
	if key.strip_edges().is_empty(): return "editor_meta key is empty"
	var issue := _editor_meta_issue({key: value})
	if issue != "": return issue
	if key == "cond_rules":
		value = _clean_cond_rules(value, [], false)[0]
	if editor_meta.has(key) \
			and _values_equal(editor_meta[key], value):
		return ""  # same value: no changed spam
	editor_meta[key] = _deep_copy_exact(value)
	emit_changed(); return ""

## Replace the whole metadata Dictionary. "" = ok; the known
## keys are shape-checked like set_editor_meta, all-or-nothing.
func replace_editor_meta(meta: Dictionary) -> String:
	var issue := _editor_meta_issue(meta)
	if issue != "": return issue
	editor_meta = _deep_copy_exact(meta)
	if editor_meta.has("cond_rules"):
		editor_meta["cond_rules"] = _clean_cond_rules(
			editor_meta["cond_rules"], [], false)[0]
	emit_changed(); return ""

## Remove one key; true when it was present.
func erase_editor_meta(key: String) -> bool:
	if not editor_meta.has(key): return false
	editor_meta.erase(key); emit_changed(); return true

## --- Curve / gradient cells ---
## sample_curve() above interpolates between ROWS of key/value
## columns; these sample one stored curve/gradient CELL instead.

## Sample of a curve cell (any coerce-accepted form) at x,
## clamped to the end points outside their range. The cell's
## easing bends the fraction between the bracketing points
## exactly as interpolate()'s easing does (absent = linear,
## "catmull_rom" splines through the neighbouring points and may
## overshoot a plateau). NAN when the cell is not a valid curve
## (an unknown easing included), has no points, or x is not
## finite.
static func sample_curve_cell(cell: Variant, x: float) -> float:
	if not is_finite(x): return NAN
	var res := coerce(cell, {"type": "curve"})
	if not res.ok: return NAN
	var points: Array = res.value["points"]
	if points.is_empty(): return NAN
	var easing := str(res.value.get("easing", "linear"))
	if easing == "linear":
		if x <= float(points[0][0]): return float(points[0][1])
		var last: Array = points[points.size() - 1]
		if x >= float(last[0]): return float(last[1])
		for i in range(1, points.size()):
			var hi: Array = points[i]
			if x <= float(hi[0]):
				var lo: Array = points[i - 1]
				var span := float(hi[0]) - float(lo[0])
				# A -1e308..1e308 span overflows to inf and the
				# fraction collapsed to 0 (the midpoint read the
				# first point's value); halve like the eased
				# evaluator (_curve_evaluate) there.
				var frac := 0.0
				if is_inf(span):
					var dk := float(hi[0]) * 0.5 - float(lo[0]) * 0.5
					frac = clampf((x * 0.5 - float(lo[0]) * 0.5) / dk,
						0.0, 1.0) if dk > 0.0 else 0.0
				elif span > 0.0:
					frac = (x - float(lo[0])) / span
				# Weighted blend: y0 + (y1-y0)*frac overflows for
				# opposite-extreme y values.
				return float(lo[1]) * (1.0 - frac) + float(hi[1]) * frac
		return float(last[1])
	# Eased: the row-curve evaluator, so a cell easing and an
	# interpolate() easing can never drift apart (halved-span
	# fraction, exact-key reads, catmull tangents included).
	var dict_points: Array = []
	for p in points:
		dict_points.append({"key": float(p[0]), "value": float(p[1])})
	return float(_curve_evaluate(dict_points, true, x, easing).value)

## The easing a curve cell samples with (canonical
## CURVE_EASINGS name; "linear" when the cell carries none), or
## "" when the cell is not a valid curve.
static func curve_cell_easing(cell: Variant) -> String:
	var res := coerce(cell, {"type": "curve"})
	if not res.ok: return ""
	return str(res.value.get("easing", "linear"))

## Linear sample of a gradient cell (any coerce-accepted form) at
## t, clamped to 0..1 and to the end stops. Transparent black
## when the cell is not a valid gradient, has no stops, or t is
## not finite.
static func sample_gradient_cell(cell: Variant, t: float) -> Color:
	if not is_finite(t): return Color(0, 0, 0, 0)
	var res := coerce(cell, {"type": "gradient"})
	if not res.ok: return Color(0, 0, 0, 0)
	var stops: Array = res.value["stops"]
	if stops.is_empty(): return Color(0, 0, 0, 0)
	var at := clampf(t, 0.0, 1.0)
	if at <= float(stops[0][0]): return Color.html(str(stops[0][1]))
	var last: Array = stops[stops.size() - 1]
	if at >= float(last[0]): return Color.html(str(last[1]))
	for i in range(1, stops.size()):
		var hi: Array = stops[i]
		if at <= float(hi[0]):
			var lo: Array = stops[i - 1]
			var span := float(hi[0]) - float(lo[0])
			var frac := (at - float(lo[0])) / span if span > 0.0 else 0.0
			return Color.html(str(lo[1])).lerp(
				Color.html(str(hi[1])), frac)
	return Color.html(str(last[1]))

## Sample one row's curve cell; NAN when the row/column is
## missing, the column is not a curve, or the cell is invalid.
func sample_curve_value(row_id: String, col_name: String,
		x: float) -> float:
	var col := _live_column(col_name)
	if col.is_empty() \
			or _name_text(col.get("type", "")) != "curve" \
			or not has_row(row_id):
		return NAN
	return sample_curve_cell(_raw_cell(row_id, col), x)

## Sample one row's gradient cell; transparent black when the
## row/column is missing, the column is not a gradient, or the
## cell is invalid.
func sample_gradient_value(row_id: String, col_name: String,
		t: float) -> Color:
	var col := _live_column(col_name)
	if col.is_empty() \
			or _name_text(col.get("type", "")) != "gradient" \
			or not has_row(row_id):
		return Color(0, 0, 0, 0)
	return sample_gradient_cell(_raw_cell(row_id, col), t)

## Copy of the row's values plus "id"; columns missing from storage
## (hand-edited .tres) read as their default instead of vanishing.
## The value a missing cell reads as: the column default coerced to
## the column type (a hand-edited default may be "5" for an int
## column), or the type default when even that cannot be coerced.
## Every reader of a missing cell must use this, not the raw
## default: find_rows/sort/stats would otherwise see the raw "1" string
## while get_row showed 1, so they disagreed about the same row.
## --- Value primitives (datum_value.gd) --------------------
## Bounded/exact deep copy lives in DatumValue; DatumTable
## delegates to it.
static func _deep_copy(v: Variant, ancestors: Array = [],
		depth: int = 0, budget: Array = []) -> Variant:
	return DatumValue._deep_copy(v, ancestors, depth, budget)

static func _deep_copy_exact(v: Variant) -> Variant:
	return DatumValue._deep_copy_exact(v)

static func _default_view(col: Dictionary) -> Variant:
	var res := coerce(col.get("default"), col)
	var d = res.value if res.ok else _column_default(col)
	return _deep_copy(d)

## Stored cell if present (draft types kept raw, as stored), else
## the coerced default a missing cell reads as in get_row.
static func _cell_view(r: Dictionary, col: Dictionary) -> Variant:
	var vals = r.get("values", {})
	var n := _name_text(col.get("name", ""))
	if vals is Dictionary and (vals as Dictionary).has(n):
		return (vals as Dictionary)[n]
	return _default_view(col)

## [names, default views] aligned with columns, computed once for a
## whole-table read: _row_dict otherwise re-reads every column name
## (and re-coerces a missing cell's default) for every row.
func _column_views() -> Array:
	var names: Array = []
	var defaults: Array = []
	for c in columns:
		if c is Dictionary:
			names.append(_name_text(c.get("name", "")))
			defaults.append(_default_view(c))
		else:
			names.append("")
			defaults.append(null)
	return [names, defaults]

func _row_dict(r: Dictionary, views: Array = []) -> Dictionary:
	var vals = r.get("values",{})
	var out: Dictionary = _deep_copy(vals) if vals is Dictionary else {}
	if views.is_empty():
		for c in columns:
			if c is Dictionary:
				var n := _name_text(c.get("name",""))
				if n != "" and not out.has(n):
					out[n] = _default_view(c)
	else:
		var names: Array = views[0]
		var defaults: Array = views[1]
		for i in names.size():
			var n := str(names[i])
			if n != "" and not out.has(n):
				var d = defaults[i]
				# The cached default is shared across rows; hand
				# each row its own copy, as _default_view would.
				out[n] = _deep_copy(d)
	out["id"] = _name_text(r.get("id",""))
	return out

func get_row(row_id: String) -> Dictionary:
	var r := _lookup_row(row_id)
	return _row_dict(r) if not r.is_empty() else {}

func has_row(row_id: String) -> bool: return not _lookup_row(row_id).is_empty()

## Row a ref cell names: exact spelling first, then the
## case-insensitive key match (ids cannot differ only by
## case, so at most one row answers). Ref resolution reads
## ids this way — validate(), resolve_ref(), join_ref and
## the relationship graph agree — while get_row()/has_row()
## stay exact-spelling identity reads.
func _lookup_row_ci(ref_id: String) -> Dictionary:
	var exact := _lookup_row(ref_id)
	if not exact.is_empty():
		return exact
	var variant := _case_variant_of(ref_id)
	return _lookup_row(variant) if variant != "" else {}

func row_ids() -> Array:
	var out := []
	out.resize(rows.size())
	for i in rows.size():
		var r = rows[i]
		var idv: Variant = r.get("id", "") \
			if r is Dictionary else ""
		out[i] = idv if idv is String else _name_text(idv)
	return out

## Every row as a Dictionary, in table order. O(n), unlike
## row_ids() + get_row() per id.
func all_rows() -> Array:
	var out := []
	var views := _column_views()
	for r in rows:
		if r is Dictionary: out.append(_row_dict(r, views))
	return out

## Composite lookup (Unreal's Composite Data Table,
## as a read-only view — no new asset type, nothing is merged
## into or saved over any source table): stack tables base
## first, patch tables after, and read
## one row as the stack sees it.
## Semantics, decided for sparse patch tables:
## - Later tables override earlier ones PER CELL, but only with
## cells the patch row actually STORES: a patch row holding
## just {damage: 20} changes damage and leaves every other
## base cell standing, instead of stamping the patch table's
## defaults over them. Storing a value explicitly — even ""
## or the default — does override.
## Building that patch row through add_row stamps every
## default in, so clear_cell() the columns the patch does
## not mean to override (see clear_cell); has_stored_cell()
## shows what a row actually stores.
## - A column no table stores for the row reads as its default,
## from the LATEST table defining that column (the newest
## schema wins), so a column a patch table adds appears on base
## rows with its default. Unknown stored keys ride along,
## like get_row.
## - There is no tombstone: a patch table cannot delete a row or a
## cell, only override values and add rows/columns.
## - Same column name with different types across the stack is
## not reconciled: the winning stored value is whatever its
## own table stored (validate() each source; the composite is
## a view, not a schema merge).
## - Row ids and column names are case-insensitive keys, as
## everywhere else (add/rename refuse a variant, merge maps
## one): a patch row "sword" under an "HP" column overrides
## base "Sword"/"hp" instead of landing beside it as a
## second row with phantom defaults for both spellings.
## The first spelling in the stack is the one results carry.
## - All-or-nothing sources: an empty stack, or any entry that
## is not a DatumTable, reads as no row / no rows / fallback —
## never a partial stack silently missing a layer. Filter
## optional layers out before calling.
## The result is a fresh Dictionary of deep copies, like get_row.
static func _composite_defaults(tables: Array) -> Dictionary:
	var defaults := {}
	var spelling := {}  # lower -> first spelling in the stack
	for t in tables:
		var seen := {}
		for c in (t as DatumTable).columns:
			if not (c is Dictionary): continue
			var n := _name_text(c.get("name", ""))
			if n == "" or seen.has(DatumText._identity_key(n)): continue
			seen[DatumText._identity_key(n)] = true  # first in table, like get_column
			if not spelling.has(DatumText._identity_key(n)):
				spelling[DatumText._identity_key(n)] = n
			# Latest table defining the column wins the
			# default, under the stack's first spelling.
			defaults[spelling[DatumText._identity_key(n)]] = _default_view(c)
	return defaults

static func _composite_stack_ok(tables: Array) -> bool:
	if tables.is_empty(): return false
	for t in tables:
		if not (t is DatumTable): return false
	return true

static func _composite_row(tables: Array, row_id: String,
		defaults: Dictionary,
		lower_maps: Array = []) -> Dictionary:
	var merged := {}
	var found := false
	var canonical_id := row_id
	# lower -> spelling results carry: schema columns first,
	# then unknown stored keys in first-appearance order.
	var spelling := {}
	for n in defaults:
		spelling[DatumText._identity_key(str(n))] = n
	for ti in tables.size():
		var table := tables[ti] as DatumTable
		var r: Dictionary = {}
		if ti < lower_maps.size():
			# Whole-stack read: lower -> [[spelling, row], ...]
			# built once by composite_rows, so a miss in one
			# table never rescans it per requested id.
			var entries: Array = (lower_maps[ti] as Dictionary) \
				.get(DatumText._identity_key(row_id), [])
			if not entries.is_empty():
				r = entries[0][1]
		else:
			var first := table._first_case_spelling(row_id)
			# "" is both "absent" and the spelling of an
			# empty-id row (hand-edited; composite_row_ids
			# lists it and composite_rows carries it), so an
			# empty request still looks the row up by "" —
			# _lookup_row returns {} when no such row exists.
			if first != "" or row_id == "":
				r = table._lookup_row(first)
		if r.is_empty(): continue
		if not found:
			canonical_id = _name_text(r.get("id", row_id))
		found = true
		var vals = r.get("values", {})
		if not (vals is Dictionary): continue
		# Within one row an exact-spelling key beats a case
		# variant of it, whatever order the keys sit in.
		var exact_written := {}
		for k in (vals as Dictionary).keys():
			if not (k is String or k is StringName):
				merged[k] = _deep_copy((vals as Dictionary)[k])
				continue
			var kn := str(k)
			if DatumText._identity_key(kn) == "id":
				continue
			if not spelling.has(DatumText._identity_key(kn)):
				spelling[DatumText._identity_key(kn)] = kn
			var target: String = spelling[DatumText._identity_key(kn)]
			if kn != target and exact_written.has(target):
				continue
			if kn == target:
				exact_written[target] = true
			merged[target] = _deep_copy((vals as Dictionary)[k])
	if not found: return {}
	for n in defaults:
		if not merged.has(n):
			var d = defaults[n]
			merged[n] = _deep_copy(d)
	merged["id"] = canonical_id
	return merged

static func composite_row(tables: Array, row_id: String) -> Dictionary:
	if not _composite_stack_ok(tables): return {}
	return _composite_row(tables, row_id, _composite_defaults(tables))

## Every composite row id, in first-appearance order across the
## stack (base order first; rows a patch table adds append in
## stack order; an overridden row keeps its base position).
static func composite_row_ids(tables: Array) -> Array:
	if not _composite_stack_ok(tables): return []
	var out: Array = []
	var seen := {}
	for t in tables:
		for r in (t as DatumTable).rows:
			if not (r is Dictionary): continue
			var rid := _name_text(r.get("id", ""))
			if seen.has(DatumText._identity_key(rid)): continue
			seen[DatumText._identity_key(rid)] = true
			out.append(rid)
	return out

static func composite_rows(tables: Array) -> Array:
	if not _composite_stack_ok(tables): return []
	var defaults := _composite_defaults(tables)
	var lower_maps: Array = []
	for t in tables:
		var map := {}
		for r in (t as DatumTable).rows:
			if not (r is Dictionary): continue
			var rid := _name_text(r.get("id", ""))
			var lower := DatumText._identity_key(rid)
			if not map.has(lower): map[lower] = []
			(map[lower] as Array).append([rid, r])
		lower_maps.append(map)
	var out: Array = []
	for rid in composite_row_ids(tables):
		out.append(_composite_row(tables, rid, defaults,
			lower_maps))
	return out

static func composite_cell(tables: Array, row_id: String,
		col_name: String, fallback: Variant = null) -> Variant:
	var row := composite_row(tables, row_id)
	if row.is_empty():
		return fallback
	# Column names and "id" are case-insensitive keys, as in
	# composite_row: composite_cell(t, "sword", "HP") and
	# ("sword", "ID") read the hp cell / the row id instead
	# of falling back while composite_row carried both.
	if row.has(col_name):
		return row[col_name]
	var lower := DatumText._identity_key(col_name)
	for k in row.keys():
		if (k is String or k is StringName) \
				and DatumText._identity_key(str(k)) == lower:
			return row[k]
	return fallback

## One cell, or `fallback` when the row/column does not exist.
## var dmg = table.get_cell("sword", "damage", 0)
## Reads the stored cell directly: going through get_row() deep-
## copied every value in the row to return one of them. An
## array/dictionary cell still comes back as a copy, so mutating
## the result never edits the table.
func get_cell(row_id: String, col_name: String, fallback: Variant = null) -> Variant:
	# Live schema : get_column deep-copied the column
	# (options/fields/default) on every cell read, so a game
	# loop reading cells paid a schema copy per cell. The
	# column is only read here (_cell_view/coerce never
	# mutate it); get_column stays the copying public action.
	var col := _live_column(col_name)
	if col.is_empty():
		if col_name == "id":
			return row_id if has_row(row_id) else fallback
		return fallback
	var r := _lookup_row(row_id)
	if r.is_empty(): return fallback
	var v = _cell_view(r, col)
	return _deep_copy(v)

## Stored cell (or missing-cell default view) with NO copy, for
## read-only internal use. Callers must not mutate the result.
func _raw_cell(row_id: String, col: Dictionary) -> Variant:
	var r := _lookup_row(row_id)
	return _cell_view(r, col) if not r.is_empty() else null

## --- Value primitives (datum_value.gd) --------------------
## Exact numeric compare + type-safe equality live in
## DatumValue; DatumTable delegates to it.
static func _compare_numeric(a: Variant, b: Variant) -> int:
	return DatumValue._compare_numeric(a, b)

static func _values_equal(a: Variant, b: Variant, depth: int = 0,
		state: Dictionary = {}) -> bool:
	return DatumValue._values_equal(a, b, depth, state)

## Raw rows whose cell equals `value`. The query value is coerced to
## the column type first, so find_rows("damage", "12"),
## find_rows("flag", 1) and find_rows("tint", "#ff0000") all work; an
## un-coercible query (or unknown column) matches nothing. Constraint
## violations (min/max/...) are not applied: draft rows still match.
## Raw matching rows, or just their count when count_only (the
## count is returned as a one-element Array so the return type
## stays Array; count_rows unwraps it).
func _matching_rows(col_name: String, value: Variant, limit: int = -1,
		count_only: bool = false) -> Array:
	var out := []
	var col := get_column(col_name)
	if col_name == "id" and col.is_empty():
		if value is String or value is StringName or value is int \
				or (value is float and is_finite(value) and value == floor(value) and absf(value) < 9007199254740992.0):
			var r := _lookup_row(str(int(value)) if value is float else str(value))
			if not r.is_empty(): out.append(r)
		return [out.size()] if count_only else out
	if col.is_empty(): return [0] if count_only else out
	# Null equals only null, as in DatumQuery: coerce(null) is the column's
	# empty value, so find_rows(col, null) would otherwise match every
	# empty/default cell and find_rows(col, "") would match stored nulls —
	# the two query surfaces would disagree on the same table. A missing
	# cell reads as its default, never as null, so only a stored null
	# matches null.
	var want: Variant = null
	if value != null:
		var res := coerce(value, col)
		if not res.ok: return [0] if count_only else out
		want = res.value
	# Name + missing-cell default once, not per row (_cell_view
	# re-read the name and re-coerced the default for every row
	# whose cell was missing; the shared default is only compared,
	# never mutated, so sharing it here is safe).
	var cn := _name_text(col.get("name", ""))
	var default_view = _default_view(col)
	var mkind := _match_kind(col)
	var n := 0
	for r in rows:
		if not (r is Dictionary): continue
		var vals = r.get("values", {})
		var cell = (vals as Dictionary)[cn] \
			if vals is Dictionary and (vals as Dictionary).has(cn) else default_view
		# Draft-typed cells compare as the value they mean, like
		# query eq (_match_value): a stored "12" in an int column
		# validates clean and query finds it, so find_rows must
		# too. Already-typed cells take _match_value's fast paths.
		# A stored null is not a draft of the empty value: it
		# matches a null query and nothing else.
		if (cell == null and want == null) \
				or (cell != null and want != null \
					and _values_equal(
						_match_value(cell, col, mkind), want)):
			n += 1
			if not count_only:
				out.append(r)
				if limit > 0 and out.size() >= limit: break
	return [n] if count_only else out

func find_rows(col_name: String, value: Variant) -> Array:
	var views := _column_views()
	return _matching_rows(col_name, value).map(func(r): return _row_dict(r, views))

## First matching row as a Dictionary, {} when none. Early-exits.
func find_first(col_name: String, value: Variant) -> Dictionary:
	var hits := _matching_rows(col_name, value, 1)
	return _row_dict(hits[0]) if not hits.is_empty() else {}

## How many rows match, without copying (or even collecting) them.
func count_rows(col_name: String, value: Variant) -> int:
	return int(_matching_rows(col_name, value, -1, true)[0])

## Rows where predicate(row_dict) is truthy, in table order.
## var rares = table.filter_rows(func(r): return r.rarity == "rare")
## Truthiness for predicate results: bool() script-errors on a
## String/null return ("return r.name" / a forgotten return), which
## aborted filter_rows into a silent empty result.
static func _truthy(v: Variant) -> bool:
	if v is bool: return v
	if v is int or v is float: return v != 0
	if v is String or v is StringName: return not str(v).is_empty()
	if v is Array or v is Dictionary: return not v.is_empty()
	return v != null

func filter_rows(predicate: Callable) -> Array:
	var out := []
	# A predicate taking 0 or 2+ arguments script-errored on the
	# first call and aborted into a silent empty result; a bound
	# callable reports its remaining count, so this stays exact.
	if not predicate.is_valid() or predicate.get_argument_count() != 1: return out
	var views := _column_views()
	# Snapshot: a predicate that adds/removes rows while it
	# runs shifted the live Array under the iterator and
	# silently skipped rows. Every row present at the call
	# is judged exactly once.
	for r in rows.duplicate():
		if not (r is Dictionary): continue
		var row := _row_dict(r, views)
		if _truthy(predicate.call(row)): out.append(row)
	return out

## Do a and b have an honest order (the pairs
## _compare_values orders by value, not by type rank)?
## row_matches_query's ordered ops require it; sorting
## keeps the total order below.
static func _ordered_comparable(a: Variant,
		b: Variant) -> bool:
	if (a is int or a is float) and (b is int or b is float):
		return true
	if a is bool and b is bool:
		return true
	if (a is String or a is StringName) \
			and (b is String or b is StringName):
		return true
	if a is Vector2 and b is Vector2:
		return true
	if a is Vector3 and b is Vector3:
		return true
	if a is Color and b is Color:
		return true
	if a is Array and b is Array:
		return true
	return a is Dictionary and b is Dictionary

## Total order across cell types, for sorted_rows. Numbers compare
## numerically (int64-exact), strings naturally ("item2" < "item10"),
## bools false<true, vectors/colors component-wise, arrays element-wise.
## Array pairs on their own comparison path compare equal, and
## proven-equal pairs are remembered (state, as in
## _values_equal): two wide cyclic cells otherwise recursed
## once per element per level and sorted_rows hung outright.
static func _compare_values(a: Variant, b: Variant, depth: int = 0,
		state: Dictionary = {}) -> int:
	if a == null or b == null:
		return 0 if a == null and b == null else (-1 if a == null else 1)
	if (a is int or a is float) and (b is int or b is float):
		return _compare_numeric(a, b)
	if a is bool and b is bool: return int(a) - int(b)
	if (a is String or a is StringName) and (b is String or b is StringName):
		# Equal text first: naturalnocasecmp_to is not
		# reflexive for dot-only strings ("." vs "." reads
		# 1), so an equal cell ordered after itself.
		if str(a) == str(b): return 0
		var c := str(a).naturalnocasecmp_to(str(b))
		return c if c != 0 else str(a).casecmp_to(str(b))
	if a is Vector2 and b is Vector2:
		var cx := _compare_values(a.x, b.x); return cx if cx != 0 else _compare_values(a.y, b.y)
	if a is Vector3 and b is Vector3:
		var cx := _compare_values(a.x, b.x)
		if cx != 0: return cx
		var cy := _compare_values(a.y, b.y); return cy if cy != 0 else _compare_values(a.z, b.z)
	if a is Color and b is Color:
		for pair in [[a.r,b.r],[a.g,b.g],[a.b,b.b],[a.a,b.a]]:
			var c := _compare_values(pair[0], pair[1])
			if c != 0: return c
		return 0
	if a is Dictionary and b is Dictionary \
			and a.size() == 2 and b.size() == 2 \
			and a.has("min") and a.has("max") \
			and b.has("min") and b.has("max"):
		# Random-range cells order by min, then max — the text
		# fallback below would rank {"min": 10} before {"min": 2}.
		# Guarded to the min/max shape : probing every
		# struct dict with coerce built a bounded-text error
		# per comparison. Canonical numeric bounds compare
		# directly; only draft bounds pay the coerce.
		var alo: Variant = a.get("min")
		var ahi: Variant = a.get("max")
		var blo: Variant = b.get("min")
		var bhi: Variant = b.get("max")
		if (alo is int or alo is float) \
				and (ahi is int or ahi is float) \
				and (blo is int or blo is float) \
				and (bhi is int or bhi is float) \
				and is_finite(float(alo)) and is_finite(float(ahi)) \
				and is_finite(float(blo)) and is_finite(float(bhi)) \
				and _compare_numeric(alo, ahi) <= 0 \
				and _compare_numeric(blo, bhi) <= 0:
			var cmin0 := _compare_numeric(alo, blo)
			return cmin0 if cmin0 != 0 \
				else _compare_numeric(ahi, bhi)
		var ra := coerce(a, {"type": "random_range"})
		var rb := coerce(b, {"type": "random_range"})
		if ra.ok and rb.ok:
			var cmin := _compare_numeric(ra.value["min"], rb.value["min"])
			return cmin if cmin != 0 else _compare_numeric(
				ra.value["max"], rb.value["max"])
	if (a is Array and b is Array
			or a is Dictionary and b is Dictionary) \
			and depth < 128:
		# Proven pairs bucket-indexed like _values_equal: a linear
		# proven scan would make comparing a 4,000-subarray cell
		# quadratic (~9-16 s), the same trap equality avoids.
		# Depth 128, matching equality/copy (at 64 an 80-deep cell
		# would fall to the text fallback and order by its bounded
		# prefix). Dicts compare structurally too: the text
		# fallback would order {"hp": -10} after {"hp": -2} and
		# {"hp": 1.5} before {"hp": 1.25}.
		if state.is_empty():
			state = {"pairs": [], "proven": {},
				"left": 100000, "taint": 0}
		for pair in state.pairs:
			if is_same(pair[0], a) and is_same(pair[1], b):
				state.taint = int(state.taint) + 1
				return 0
		var proven_bucket := DatumValue._pair_bucket(a) + "#" \
			+ DatumValue._pair_bucket(b)
		for pair in (state.proven as Dictionary).get(
				proven_bucket, []):
			if is_same(pair[0], a) and is_same(pair[1], b):
				return 0
		if int(state.left) > 0:
			state.left = int(state.left) - 1
			var taint_before := int(state.taint)
			(state.pairs as Array).append([a, b])
			var result := -1 if a.size() < b.size() \
				else (1 if a.size() > b.size() else 0)
			if a is Array:
				for i in mini(a.size(), b.size()):
					var c := _compare_values(a[i], b[i],
						depth + 1, state)
					if c != 0:
						result = c
						break
			else:
				var a_entries := _dict_entries(a, depth, state)
				var b_entries := _dict_entries(b, depth, state)
				for i in mini(a_entries.size(),
						b_entries.size()):
					var ck := _compare_values(
						a_entries[i][0], b_entries[i][0],
						depth + 1, state)
					var cv := _compare_values(
						a_entries[i][1], b_entries[i][1],
						depth + 1, state) if ck == 0 else ck
					if cv != 0:
						result = cv
						break
			(state.pairs as Array).remove_at(
				(state.pairs as Array).size() - 1)
			if result == 0 \
					and int(state.taint) == taint_before:
				DatumValue._pair_index_store(state.proven,
					proven_bucket, [a, b])
			return result
	# Mixed/corrupt types: stable rank, then text.
	var rank := func(v: Variant) -> int:
		if v is bool: return 1
		if v is int or v is float: return 2
		if v is String or v is StringName: return 3
		if v is Array: return 4
		return 5
	var ra: int = rank.call(a); var rb: int = rank.call(b)
	if ra != rb: return -1 if ra < rb else 1
	var a_text := value_to_text(a)
	var b_text := value_to_text(b)
	return 0 if a_text == b_text \
		else a_text.naturalnocasecmp_to(b_text)

## [key, value] entries sorted by key then value (the
## value tiebreak canonicalizes equal keys like 1/1.0).
## By index, never a[k]: hashing a cyclic container key
## prints a recursive_hash ERROR.
static func _dict_entries(d: Dictionary, depth: int,
		state: Dictionary) -> Array:
	var keys: Array = d.keys()
	var vals: Array = d.values()
	var entries: Array = []
	for i in keys.size():
		entries.append([keys[i], vals[i]])
	# Already key-ordered (the struct shape): one adjacent
	# scan instead of a sort_custom per comparison .
	var ordered := true
	for i in range(1, entries.size()):
		var ck0 := _compare_values(entries[i - 1][0],
			entries[i][0], depth + 1, state)
		if ck0 > 0 or (ck0 == 0 and _compare_values(
				entries[i - 1][1], entries[i][1],
				depth + 1, state) > 0):
			ordered = false
			break
	if ordered:
		return entries
	entries.sort_custom(func(x: Array, y: Array) -> bool:
		var ck := _compare_values(x[0], y[0], depth + 1, state)
		if ck != 0:
			return ck < 0
		return _compare_values(x[1], y[1], depth + 1, state) < 0)
	return entries

## Sort key whose plain lexicographic order is exactly
## _compare_values' string order (naturalnocasecmp_to, then
## casecmp_to as tiebreak on the original) for printable-ASCII
## text. Godot's natural compare is not codepoint order: a
## leading run of '.' ranks before everything (even "" ranks
## after a dot-prefixed string), digit runs compare numerically
## and rank before space, then space/punctuation (a non-leading
## '.' at its codepoint, between '-' and '/'), then letters
## case-insensitively, then [\]^_`{|}~. Upper-casing puts letters
## at 65-90, between the two punctuation blocks, so only leading
## dots and digit runs need rewriting: leading '.' -> \x01 each,
## a digit run -> \x02 + length-prefix + digits (leading zeros
## stripped, so numeric order is lexicographic). One deliberate
## deviation: Godot's natural compare is not reflexive for
## dot-only strings (".".naturalnocasecmp_to(".") == 1), so the
## comparator ordered identical "." cells arbitrarily; equal
## keys here keep table order, like every other equal cell.
static var _nonprint_re: RegEx
static func _string_sort_key(s: String) -> String:
	if s.is_empty(): return char(1) + char(127)  # "" > ".anything", < the rest
	var dots := 0
	while dots < s.length() and s[dots] == ".":
		dots += 1
	var up := s.to_upper() if dots == 0 \
		else char(1).repeat(dots) + s.substr(dots).to_upper()
	# Digit runs rewritten by a manual scan: a RegEx
	# search_all allocated a match object per run and cost
	# ~40% more than the scan on 20k item names.
	var parts := []
	var pos := 0
	var i := 0
	var n := up.length()
	while i < n:
		var c := up.unicode_at(i)
		if c < 48 or c > 57:
			i += 1
			continue
		var j := i + 1
		while j < n:
			var cj := up.unicode_at(j)
			if cj < 48 or cj > 57: break
			j += 1
		parts.append(up.substr(pos, i - pos))
		var digits := up.substr(i, j - i).lstrip("0")
		var dl := str(digits.length())
		parts.append(char(2) + char(64 + dl.length()) + dl + digits)
		i = j
		pos = j
	if parts.is_empty(): return up
	parts.append(up.substr(pos))
	return "".join(parts)

static func _components_finite(v: Variant) -> bool:
	if v is Vector2:
		return is_finite(v.x) and is_finite(v.y)
	if v is Vector3:
		return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)
	if v is Color:
		return is_finite(v.r) and is_finite(v.g) \
			and is_finite(v.b) and is_finite(v.a)
	return false

## A canonical random_range cell whose [min, max] pair is
## a native sort key: float bounds, finite, min <= max.
## Anything else (int bounds a double would round, an
## inverted/NaN range, a struct that merely has min/max
## fields of another type) keeps the exact comparator.
static func _range_sort_key(v: Variant) -> bool:
	if not (v is Dictionary) or v.size() != 2 \
			or not v.has("min") or not v.has("max"):
		return false
	var lo: Variant = v.get("min")
	var hi: Variant = v.get("max")
	return lo is float and hi is float \
		and is_finite(lo) and is_finite(hi) and lo <= hi

## Option-order ranks for an enum column ({option: index},
## first spelling wins on a duplicate), {} for every other
## column and for an enum with no options. Enum order is the
## authored option order everywhere a column's values are
## ordered — group_stats/group_rows/pivot already ranked
## common < rare < epic that way, while where/query gt,
## order_by, sorted_rows/sort_rows_by (and so the editor grid
## sort) and aggregate min/max compared the spellings as text,
## so rarity > "rare" matched nothing and max(rarity) read
## "rare" over "epic": the one ordering a rarity column exists
## for was the one no query could ask.
static func _enum_option_ranks(col: Dictionary) -> Dictionary:
	var ranks := {}
	var type := _name_text(col.get("type", ""))
	if type != "enum" and not (type == "array"
			and _name_text(col.get("element_type", "")) == "enum"):
		return ranks
	var opts: Variant = col.get("options", [])
	if opts is Array:
		for i in (opts as Array).size():
			var name := _name_text((opts as Array)[i])
			if not ranks.has(name):
				ranks[name] = i
	return ranks

## Ordered compare of two enum readings by option rank, or
## null when ranks do not decide (no ranks, or a non-text
## side — the caller's general compare owns those). A draft
## outside the options ranks after every option, as in
## group_stats/pivot; two drafts order as text (natural,
## case tiebreak), so the order stays total and stable.
static func _enum_order_compare(a: Variant, b: Variant,
		ranks: Dictionary, depth: int = 0) -> Variant:
	if ranks.is_empty() or depth > 128:
		return null
	if a is Array and b is Array:
		# array(enum) cells order element-wise by rank, as
		# group_rows ranks their elements; an element pair
		# ranks cannot decide (and equality does not) hands
		# the whole pair back to the general compare.
		for i in mini((a as Array).size(), (b as Array).size()):
			var ec: Variant = _enum_order_compare(
				(a as Array)[i], (b as Array)[i], ranks,
				depth + 1)
			if ec == null:
				if _values_equal((a as Array)[i],
						(b as Array)[i]):
					continue
				return null
			if int(ec) != 0:
				return ec
		return -1 if (a as Array).size() < (b as Array).size() \
			else (1 if (a as Array).size() > (b as Array).size()
				else 0)
	if not (a is String or a is StringName) \
			or not (b is String or b is StringName):
		return null
	var sa := str(a)
	var sb := str(b)
	if sa == sb: return 0
	var ra := int(ranks.get(sa, ranks.size()))
	var rb := int(ranks.get(sb, ranks.size()))
	if ra != rb:
		return -1 if ra < rb else 1
	var c := sa.naturalnocasecmp_to(sb)
	return c if c != 0 else sa.casecmp_to(sb)

## Decorated [cell, table_index, row] entries sorted stably.
## Homogeneous int / finite-float / bool cells sort with the
## engine's native Array.sort (the [cell, index] prefix compares
## exactly as _compare_values does for those types, index breaks
## ties): a GDScript comparator lambda cost ~380 ms per 10k-row
## sort where native sort costs ~7 ms. Printable-ASCII strings
## sort natively on _string_sort_key (the comparator cost ~360 ms
## of a ~460 ms 10k string sort; keys are cached per distinct
## value). Anything else (non-ASCII/control text, mixed/corrupt
## types, NaN, int64-vs-float where a double would round) keeps
## the exact _compare_values comparator. Descending native order
## is the ascending order with equal-cell runs kept in table
## order, matching the comparator's stable descending.
static func _sort_decorated(decorated: Array, ascending: bool,
		ranks: Dictionary = {}) -> void:
	if not ranks.is_empty():
		# Enum column: option order (drafts last ascending),
		# non-text cells keep the general total order, equals
		# keep table order in both directions.
		decorated.sort_custom(func(x: Array, y: Array) -> bool:
			var ec: Variant = _enum_order_compare(x[0], y[0], ranks)
			var c := int(ec) if ec != null \
				else _compare_values(x[0], y[0])
			if c != 0:
				return c < 0 if ascending else c > 0
			return int(x[1]) < int(y[1]))
		return
	# 0 int, 1 float, 2 bool (decorated as int), 3 string,
	# 4 Vector2, 5 Vector3, 6 Color, 7 random_range
	# (component keys).
	var kind := -1
	for d in decorated:
		var v = d[0]
		var k := 0 if v is int else 1 if v is float else 2 if v is bool \
			else 3 if v is String or v is StringName \
			else 4 if v is Vector2 else 5 if v is Vector3 \
			else 6 if v is Color \
			else 7 if _range_sort_key(v) else -1
		if k < 0 or (v is float and not is_finite(v)) \
				or (k >= 4 and k <= 6 and not _components_finite(v)):
			kind = -2
			break
		if kind < 0: kind = k
		elif k != kind:
			kind = -2
			break
	if kind >= 4:
		# Component-wise order is exactly lexicographic on
		# the components: key natively instead of paying a
		# GDScript comparator (with recursive calls) per
		# comparison — a Color column sorted 15-30x slower
		# than a scalar one, and a random_range column paid
		# a coerce per comparison in _compare_values.
		var keyed: Array = []
		for d in decorated:
			var v = d[0]
			var key: Array = [v.x, v.y, d[1], d] if kind == 4 \
				else [v.x, v.y, v.z, d[1], d] if kind == 5 \
				else [v.r, v.g, v.b, v.a, d[1], d] if kind == 6 \
				else [v.get("min"), v.get("max"), d[1], d]
			keyed.append(key)
		keyed.sort()
		if not ascending:
			var ncomp := 2 if kind == 4 or kind == 7 \
				else 3 if kind == 5 else 4
			_reverse_equal_runs(keyed,
				func(e): return e.slice(0, ncomp))
		decorated.assign(keyed.map(func(e): return e[e.size() - 1]))
		return
	if kind == 3:
		if _sort_decorated_strings(decorated, ascending): return
		kind = -2  # non-printable text: exact comparator below
	if kind < 0:
		decorated.sort_custom(func(x, y):
			var c := _compare_values(x[0], y[0])
			if c != 0: return c < 0 if ascending else c > 0
			return int(x[1]) < int(y[1]))
		return
	if kind == 2:
		for d in decorated: d[0] = int(d[0])
	decorated.sort()
	if not ascending:
		_reverse_equal_runs(decorated, func(d): return [d[0]])

## Equal-run reversal shared by the native sort paths: descending
## keeps equal cells in table order, so reverse the order of the
## runs, not of the entries inside a run.
static func _reverse_equal_runs(decorated: Array, key_of: Callable) -> void:
	var out: Array = []
	var i := decorated.size()
	while i > 0:
		var j := i - 1
		var top_key: Array = key_of.call(decorated[i - 1])
		while j > 0 and key_of.call(decorated[j - 1]) == top_key:
			j -= 1
		for k in range(j, i): out.append(decorated[k])
		i = j
	decorated.assign(out)

## Native string sort on _string_sort_key; false (nothing moved)
## when any value is not printable ASCII, so the caller falls
## back to the exact comparator for the whole sort.
static func _sort_decorated_strings(decorated: Array, ascending: bool) -> bool:
	if _nonprint_re == null:
		_nonprint_re = RegEx.new()
		if _nonprint_re.compile("[^\\x20-\\x7E]") != OK:
			_nonprint_re = null
			return false
	var cache := {}
	var keyed: Array = []
	for d in decorated:
		var s := str(d[0])
		var k = cache.get(s)
		if k == null:
			if _nonprint_re.search(s) != null: return false
			k = _string_sort_key(s)
			cache[s] = k
		keyed.append([k, s, d[1], d])
	keyed.sort()
	if not ascending:
		_reverse_equal_runs(keyed, func(e): return [e[0], e[1]])
	decorated.assign(keyed.map(func(e): return e[3]))
	return true

## Every row as a Dictionary, sorted by a column (or "id"); the stored
## order is untouched and equal cells keep table order (stable).
## Unknown column -> []. Descending keeps equals in table order too.
func sorted_rows(col_name: String, ascending: bool = true) -> Array:
	var col := get_column(col_name)
	if col_name != "id" and col.is_empty(): return []
	# Decorate with the compared cell only (like sort_rows_by);
	# deep-copying every row before the sort made big tables pay
	# the copy plus a Dictionary lookup per comparison.
	var cn := _name_text(col.get("name", ""))
	var default_view = _default_view(col) if not col.is_empty() else null
	var mkind := _match_kind(col)
	var decorated := []
	var i := 0
	for r in rows:
		if r is Dictionary:
			var v: Variant
			if col_name == "id" and col.is_empty():
				v = _name_text(r.get("id", ""))
			else:
				var vals = r.get("values", {})
				# Draft-typed cells sort as the value they mean
				# ("12" among the numbers, not after them), like
				# query comparisons; un-coercible cells stay raw.
				v = _match_value((vals as Dictionary)[cn] \
					if vals is Dictionary and (vals as Dictionary).has(cn) \
					else default_view, col, mkind)
			decorated.append([v, i, r]); i += 1
	_sort_decorated(decorated, ascending,
			_enum_option_ranks(col))
	var views := _column_views()
	return decorated.map(func(d): return _row_dict(d[2], views))

## --- Filter queries: ANDed conditions, spreadsheet-style ---
## A condition is {column, op, value}; op is one of QUERY_OPS.
## "contains" is substring on text columns and has-element on array
## columns; "in"/"not_in" test the cell against a list of values
## (whole-value equality, like eq against each); "empty"/"not_empty"
## need no value ("" / [] / missing).
## Values are coerced to the column type once, up front: a bad
## condition is an error the caller can show, never a silent
## match-nothing (the find_rows contract, but reported).
const QUERY_OPS := ["eq", "ne", "gt", "gte", "lt", "lte", "contains", "in", "not_in", "empty", "not_empty"]

func compile_query(conditions: Array) -> Dictionary:
	var compiled: Array = []
	for cond in conditions:
		if not (cond is Dictionary):
			return {"ok": false, "error": "Filter condition is not an object", "compiled": []}
		for k in cond.keys():
			if not (k is String or k is StringName) \
					or str(k) not in ["column", "op", "value"]:
				return {"ok": false, "error": "Unknown filter condition key: %s (use column, op, value)" % _bounded_text(k), "compiled": []}
		var cn := str(cond.get("column", "")) \
			if cond.get("column", "") is String \
				or cond.get("column", "") is StringName \
			else _bounded_text(cond.get("column", ""))
		var op := (str(cond.get("op", "eq")) \
			if cond.get("op", "eq") is String \
				or cond.get("op", "eq") is StringName \
			else _bounded_text(cond.get("op", "eq"))).strip_edges().to_lower()
		if not QUERY_OPS.has(op):
			return {"ok": false, "error": "Unknown filter operator: %s (use %s)" % [op, ", ".join(QUERY_OPS)], "compiled": []}
		var col := get_column(cn)
		if col.is_empty() and cn == "id":
			col = {"name": "id", "type": "string", "required": true, "options": [], "default": ""}
		if col.is_empty():
			return {"ok": false, "error": "No such column: " + cn, "compiled": []}
		# A missing value would otherwise coerce null, which is "" / [] for
		# text/array/ref columns: a typo'd condition would silently match
		# the empty cells instead of reporting. An explicit null value keeps
		# coerce's null-as-empty meaning.
		if op not in ["empty", "not_empty"] and not cond.has("value"):
			return {"ok": false, "error": "%s: %s needs a value" % [cn, op], "compiled": []}
		var type := _name_text(col.get("type", "string"))
		# Per-condition facts row_matches_query needs for every row,
		# computed once here instead of per row: the missing-cell default
		# view (Dictionary.get's default argument is eager, so it would
		# otherwise re-coerce the default for every row), the array element
		# column, the contains needle, and whether "id" means the row id or
		# a real id column.
		var entry := {"column": cn, "op": op, "col": col, "value": null,
			"default": _default_view(col),
			"ecol": element_column(col) if type == "array" else {},
			"kind": _match_kind(col),
			"ekind": _match_kind(element_column(col)) if type == "array" else 0,
			"is_id": cn == "id" and not has_column("id"),
			"needle": "",
			"enum_ranks": _enum_option_ranks(col)}
		if op in ["empty", "not_empty"]:
			pass
		elif op == "contains" and type == "array" \
				and cond.get("value") == null:
			# Membership of a null element, as in DatumQuery.
			entry["value"] = null
			entry["null_value"] = true
		elif op == "contains" and type == "array":
			var eres := coerce(cond.get("value"), element_column(col))
			if not eres.ok:
				return {"ok": false, "error": "%s: %s" % [cn, eres.error], "compiled": []}
			entry["value"] = eres.value
		elif op in ["in", "not_in"]:
			# The list is the value: each element coerces to the
			# column type like an eq value, so in ["12", 20] on an
			# int column and a draft "12" cell meet as numbers.
			# A bare scalar or an empty list is a typo'd condition,
			# reported instead of silently matching nothing/everything.
			var raw_list = cond.get("value")
			if _is_packed_array(raw_list): raw_list = Array(raw_list)
			if not (raw_list is Array):
				return {"ok": false, "error": "%s: %s needs an array of values" % [cn, op], "compiled": []}
			if raw_list.is_empty():
				return {"ok": false, "error": "%s: %s needs a non-empty array of values" % [cn, op], "compiled": []}
			var values: Array = []
			for item in raw_list:
				# Null in the list means the null cell, as in
				# DatumQuery — coerce(null) would turn it into
				# the empty value and match empty cells.
				if item == null:
					values.append(null)
					continue
				var ires := coerce(item, col)
				if not ires.ok:
					return {"ok": false, "error": "%s: %s" % [cn, ires.error], "compiled": []}
				values.append(ires.value)
			entry["value"] = values
			if values.size() > 8:
				# Long list: key the values once so each row is a
				# Dictionary lookup, not a scan of the whole list
				# (10k rows x a 1k list). _semantic_key equality is
				# _values_equal's for coerced values (1 == 1.0,
				# -0.0 == 0.0, int64 exact); short lists scan.
				var value_set := {}
				for item in values: value_set[_semantic_key(item)] = true
				entry["value_set"] = value_set
		elif op == "contains":
			if not (type in ["string", "stringname", "enum", "ref", "texture", "scene", "resource"]):
				return {"ok": false, "error": "%s: contains only works on text and array columns" % cn, "compiled": []}
			if cond.get("value") == null:
				return {"ok": false, "error": "%s: contains needs a value" % cn, "compiled": []}
			if cond.get("value") is Array or cond.get("value") is Dictionary \
					or _is_packed_array(cond.get("value")) \
					or cond.get("value") is Object:
				# str() of a cyclic needle printed an engine
				# ERROR and then searched for its expansion.
				return {"ok": false, "error": "%s: contains needs a text value" % cn, "compiled": []}
			var needle := _name_text(cond.get("value", ""))
			if needle.is_empty():
				return {"ok": false, "error": "%s: contains needs a value" % cn, "compiled": []}
			entry["value"] = needle
			# Case-sensitive, like DatumQuery's contains (the documented rule):
			# query_rows would otherwise lowercase both sides, so the two
			# surfaces would match different rows for the same condition.
			entry["needle"] = needle
		elif cond.get("value") == null:
			# eq/ne against null judge the null cell itself
			# (DatumQuery semantics); an ordered comparison
			# against null matches nothing. coerce(null)
			# is the empty value and matched empty cells.
			entry["value"] = null
			entry["null_value"] = true
		else:
			var res := coerce(cond.get("value"), col)
			if not res.ok:
				return {"ok": false, "error": "%s: %s" % [cn, res.error], "compiled": []}
			entry["value"] = res.value
		compiled.append(entry)
	return {"ok": true, "error": "", "compiled": compiled}

## _match_value fast-path kind for a column, computed once per
## scan instead of str(col.type) + string match per cell.
static func _match_kind(col: Dictionary) -> int:
	match _name_text(col.get("type", "string")):
		"int": return 1
		"float": return 2
		"bool": return 3
		"string": return 4
		"enum": return 11
		"stringname": return 9
		"random_range": return 10
		"color": return 5
		"vector2": return 6
		"vector3": return 7
		"texture", "scene", "resource", "ref": return 8
	return 0

## Stored cells are normally typed, but a hand-edited draft ("12" in
## an int column) should still filter as the number it means; a cell
## that cannot be coerced compares raw instead of erroring the view.
## Already-typed cells (the overwhelmingly common case in a scan)
## skip coerce entirely: each fast path returns exactly what
## coerce-then-fallback-to-raw would. Enum is its own kind: an
## exact option is itself, but a case/padding variant ("EPIC",
## " epic ") coerces to the option it means — kind 4 returned it
## raw, so where/find/query eq missed a row group_by/values
## already read as epic, while validate flagged the spelling.
## An un-coercible draft (mythic) still compares raw, as does a
## non-finite color/vector (coerce refuses).
static func _match_value(raw: Variant, col: Dictionary, kind: int = -1) -> Variant:
	match kind if kind >= 0 else _match_kind(col):
		1:
			if raw is int: return raw
		2:
			if raw is float and is_finite(raw): return raw
			if raw is int: return float(raw)
		3:
			if raw is bool: return raw
		4:
			if raw is String: return raw
		11:
			if raw is String:
				var opts: Variant = col.get("options", [])
				if not (opts is Array) or (opts as Array).is_empty() \
						or (opts as Array).has(raw):
					return raw
		5:
			if raw is Color: return raw
		6:
			if raw is Vector2: return raw
		7:
			if raw is Vector3: return raw
		8:
			if raw is String: return raw.strip_edges()
		9:
			if raw is StringName: return raw
		10:
			# Canonical stored range: already what coerce returns.
			if raw is Dictionary and raw.size() == 2 \
					and raw.get("min") is float \
					and raw.get("max") is float \
					and is_finite(raw["min"]) and is_finite(raw["max"]) \
					and raw["min"] <= raw["max"]:
				return raw
	var res := coerce(raw, col)
	return res.value if res.ok else raw

## [value, keyable] for distinct/group keying: the cell as
## the column value it means, plus whether a container
## value may key a Dictionary by itself. Exact typed cells
## and cleanly coerced drafts are keyable — canonical
## element/component types are uniform within the column,
## so Dictionary key equality is the semantic equality
## _semantic_key spells out (the unique_rows precedent),
## without building a key string per cell. An un-coercible
## draft stays raw and unkeyable: it may be cyclic (hashing
## it prints a recursive-hash ERROR) or mix element types
## ([1, 2] vs [1.0, 2.0] hash apart), so it keys
## semantically. plan is _exact_plan(col), resolved once
## per scan by the caller.
static func _canonical_keyed(raw: Variant, col: Dictionary,
		plan: Array) -> Array:
	var kind := int(plan[0])
	if kind == 3 and raw is int:
		return [float(raw), true]
	if _exact_kind_value(raw, kind, plan[1], plan[2]):
		return [raw, true]
	var res := coerce(raw, col)
	return [res.value, true] if res.ok else [raw, false]

## Dictionary key for a non-scalar distinct/group value:
## the canonical value itself when keyable, else its
## semantic-key string. Keyable Dictionary cells
## (struct/curve/gradient/random_range) key by themselves
## too: canonical field types are uniform within the
## column (exact cells checked field by field, drafts
## coerced), so no NaN-bearing or int/float-mixed field
## can reach the key, and -0.0 components hash with 0.0 —
## the unique_rows precedent. Mixed key types in one
## Dictionary cannot collide: a semantic string never
## equals a Color/Vector/Array/Dictionary key.
static func _other_key(v: Variant, keyable: bool) -> Variant:
	if keyable and (v is Color or v is Vector2 \
			or v is Vector3 or v is Array
			or v is Dictionary):
		return v
	return _semantic_key(v)

## Dictionary key for a scalar distinct/group value: an
## integral float keys as its int (1 == 1.0, -0.0 == 0),
## everything else keys as itself (NaN/inf merge in
## Dictionary keys on both engines).
static func _scalar_key(v: Variant) -> Variant:
	if v is float and is_finite(v) and v == floor(v) \
			and v >= -9223372036854775808.0 \
			and v < 9223372036854775808.0:
		return int(v)
	return v

## Column-name set for row_matches_query, built into the
## caller's Dictionary so query_rows builds it once for the
## whole scan instead of has_column rescanning the schema
## per row/key . True when a column is named
## "values" (the flat-vs-stored ambiguity below).
func _has_values_column(name_set: Dictionary) -> bool:
	if name_set.is_empty():
		for n in column_names():
			name_set[str(n)] = true
	return name_set.has("values")

## True when a NaN hides anywhere in the value (float,
## vector/color component, array/dict key or value).
## Ancestor-guarded so a cyclic draft cell terminates.
static func _contains_nan(v: Variant,
		ancestors: Array = []) -> bool:
	if v is float:
		return is_nan(v)
	if v is Vector2:
		return is_nan(v.x) or is_nan(v.y)
	if v is Vector3:
		return is_nan(v.x) or is_nan(v.y) or is_nan(v.z)
	if v is Color:
		return is_nan(v.r) or is_nan(v.g) \
			or is_nan(v.b) or is_nan(v.a)
	if v is Array or v is Dictionary:
		for anc in ancestors:
			if is_same(v, anc):
				return false
		ancestors.append(v)
		var found := false
		if v is Array:
			for item in v:
				if _contains_nan(item, ancestors):
					found = true
					break
		else:
			var d_keys: Array = (v as Dictionary).keys()
			var d_vals: Array = (v as Dictionary).values()
			for i in d_keys.size():
				if _contains_nan(d_keys[i], ancestors) \
						or _contains_nan(d_vals[i], ancestors):
					found = true
					break
		ancestors.remove_at(ancestors.size() - 1)
		return found
	return false

## Does one stored row ({id, values}; a row Dictionary from
## get_row/all_rows also works) satisfy every compiled condition?
## compiled is compile_query's result Dictionary or its inner
## compiled Array; an ok=false result (or junk) matches nothing
## instead of script-erroring on the Dictionary.
func row_matches_query(row: Dictionary, compiled_in: Variant,
		name_set: Dictionary = {}) -> bool:
	var compiled: Array = []
	if compiled_in is Dictionary:
		if compiled_in.has("ok") \
				and not bool(compiled_in.ok):
			return false
		if not (compiled_in.get("compiled") is Array):
			return false
		compiled = compiled_in.compiled
	elif compiled_in is Array:
		compiled = compiled_in
	else:
		return false
	# Stored rows carry {id, values}; get_row/all_rows dicts carry the
	# columns at top level. A missing "values" key must not read as an
	# empty values Dictionary (every column then matched its default).
	var vals = row.get("values") if row.has("values") else row
	if not (vals is Dictionary):
		vals = row
	elif _has_values_column(name_set):
		# A struct column named "values" makes the flat get_row
		# form carry that cell under the stored row's own key:
		# reading it as a stored row judged every other column
		# by its default. Flat when another column rides at top
		# level, or when the nested Dictionary holds no column
		# name at all (only-values column: {values: {x: 7}} is
		# the cell, {values: {values: {x: 7}}} the stored row).
		var flat := false
		for k in row.keys():
			if (k is String or k is StringName) \
					and str(k) not in ["id", "values"] \
					and name_set.has(str(k)):
				flat = true
				break
		if not flat and not (vals as Dictionary).is_empty():
			var nested_has_column := false
			for k in (vals as Dictionary).keys():
				if (k is String or k is StringName) \
						and name_set.has(str(k)):
					nested_has_column = true
					break
			flat = not nested_has_column
		if flat: vals = row
	for entry in compiled:
		# Hand-built/malformed compiled entries must not script-error
		# (entry.column on a String aborted into a silent false).
		if not (entry is Dictionary) or not (entry.get("col") is Dictionary):
			return false
		if not (entry.get("column", "") is String
				or entry.get("column", "") is StringName) \
				or not (entry.get("op", "") is String
					or entry.get("op", "") is StringName):
			return false
		var cn := str(entry.get("column", ""))
		var col: Dictionary = entry.col
		var op := str(entry.get("op", ""))
		if not QUERY_OPS.has(op): return false
		# Precomputed kind/ekind are ints; int([]) script-errored
		# on a hand-built entry instead of falling back to -1
		# (compute from the column, as a missing kind does).
		var kind: int = entry.get("kind", -1) \
			if entry.get("kind", -1) is int else -1
		var ekind: int = entry.get("ekind", -1) \
			if entry.get("ekind", -1) is int else -1
		# compile_query always carries a coerced non-null value for these
		# ops; a hand-built entry without one would otherwise match the
		# literal text "<null>" in contains.
		if op != "empty" and op != "not_empty" \
				and entry.get("value") == null \
				and entry.get("null_value") != true:
			return false
		# compile_query precomputes is_id/default/ecol/needle;
		# hand-built entries fall back to computing them here (the
		# default only when the cell is actually missing — as a
		# Dictionary.get default argument it was eager per row).
		var is_id: bool = entry.get("is_id") \
			if entry.get("is_id") is bool \
			else cn == "id" and not has_column("id")
		var raw: Variant
		if is_id:
			raw = str(row.get("id", "")) \
				if row.get("id", "") is String \
					or row.get("id", "") is StringName \
					or row.get("id", "") is int \
					or row.get("id", "") is float \
				else _bounded_text(row.get("id", ""))
		elif (vals as Dictionary).has(cn):
			raw = (vals as Dictionary)[cn]
		elif entry.has("default"):
			raw = entry["default"]
		else:
			raw = _default_view(col)
		if op == "empty" or op == "not_empty":
			if _is_empty_value(raw) != (op == "empty"): return false
			continue
		if op == "contains" and _name_text(col.get("type", "")) == "array":
			# Elements are coerced one by one below; coercing the
			# whole array first (the old _match_value call) did the
			# same work twice. A non-array draft still goes through
			# _match_value so shorthand text ("fire;ice") matches.
			var arr = raw if raw is Array else _match_value(raw, col, kind)
			if not (arr is Array): return false
			var ecol: Dictionary = entry.get("ecol", {}) \
				if entry.get("ecol", {}) is Dictionary else {}
			if ecol.is_empty(): ecol = element_column(col)
			var hit := false
			for e in arr:
				# A null element matches only a null needle
				# (and vice versa), as in DatumQuery; _match_value
				# would read it as the element default.
				if e == null or entry.get("value") == null:
					if e == null and entry.get("value") == null:
						hit = true; break
					continue
				if _values_equal(_match_value(e, ecol, ekind), entry.get("value")):
					hit = true; break
			if not hit: return false
			continue
		# A stored null is the null cell, not a draft of the
		# empty value: eq null matches it, eq "" does not,
		# contains/ordering against it are false — DatumQuery's
		# documented semantics, now shared by query_rows.
		var v = null if raw == null \
			else _match_value(raw, col, kind)
		if op == "contains":
			if v == null:
				return false
			var needle := str(entry.get("needle", "")) \
				if entry.get("needle", "") is String \
					or entry.get("needle", "") is StringName else ""
			if needle.is_empty():
				needle = str(entry.get("value")) \
					if entry.get("value") is String \
						or entry.get("value") is StringName \
					else _bounded_text(entry.get("value"))
			if needle.is_empty():
				# compile_query refuses contains "";
				# a hand-built entry carrying it
				# matched every row ("" is in every
				# string) instead of nothing.
				return false
			var haystack := str(v) if v is String or v is StringName \
				else _bounded_text(v)
			if not haystack.contains(needle):
				return false
			continue
		if op == "in" or op == "not_in":
			# compile_query stores the coerced list; a hand-built
			# entry whose value is not a list matches nothing
			# (not_in included: a malformed condition must not
			# silently pass every row).
			if not (entry.get("value") is Array): return false
			var hit := false
			if entry.get("value_set") is Dictionary:
				hit = (entry["value_set"] as Dictionary).has(_semantic_key(v))
			else:
				for item in entry["value"]:
					if _values_equal(v, item):
						hit = true
						break
			if hit != (op == "in"): return false
			continue
		if op == "eq":
			if not _values_equal(v, entry.get("value")): return false
			continue
		if op == "ne":
			if _values_equal(v, entry.get("value")): return false
			continue
		# NaN sorts below every number (sorted_rows order), so
		# lt/lte against any bound matched a NaN cell. An ordered
		# comparison with NaN is false, like DatumQuery: exclude it
		# from gt/gte/lt/lte alike (eq/ne/in already read it as
		# a value distinct from every finite bound). NaN nested
		# in a vector/struct/array cell slipped the scalar guard
		# : lt matched Vector2(NAN, 0) / {"hp": NAN} /
		# [NAN] here while DatumQuery excluded all three.
		if _contains_nan(v) or _contains_nan(entry.get("value")):
			return false
		# An un-coercible draft cell ("abc" / true / a Color
		# in an int column) has no honest order against the
		# coerced bound: _compare_values is the sorting total
		# order, so it ranked such cells by type — text,
		# color and array drafts read greater than every
		# number and bool/null drafts less, matching gt and
		# lt alike by type alone. DatumQuery's ordered ops
		# exclude incomparable pairs; do the same here.
		if not _ordered_comparable(v, entry.get("value")):
			return false
		var ranks: Dictionary = entry.get("enum_ranks") \
			if entry.get("enum_ranks") is Dictionary \
			else _enum_option_ranks(col)
		var ec: Variant = _enum_order_compare(v,
			entry.get("value"), ranks)
		var c := int(ec) if ec != null \
			else _compare_values(v, entry.get("value"))
		match op:
			"gt": if c <= 0: return false
			"gte": if c < 0: return false
			"lt": if c >= 0: return false
			"lte": if c > 0: return false
	return true

## Rows matching every condition, as Dictionaries, in table order.
## {ok, error, rows}: ok=false names the bad condition.
## var strong = table.query_rows([{"column":"rarity","op":"eq","value":"rare"},
## {"column":"damage","op":"gte","value":10}]).rows
func query_rows(conditions: Array) -> Dictionary:
	var q := compile_query(conditions)
	if not q.ok: return {"ok": false, "error": q.error, "rows": []}
	var out: Array = []
	var views := _column_views()
	var name_set := {}
	for r in rows:
		if r is Dictionary \
				and row_matches_query(r, q.compiled, name_set):
			out.append(_row_dict(r, views))
	return {"ok": true, "error": "", "rows": out}

## Reorder the STORED rows by a column (or "id"), stably: equal cells
## keep table order in both directions. One comparator for the editor
## sort and sorted_rows, so the two can never disagree on ordering
## (the editor's old ad-hoc comparator ordered bools/colors/arrays
## by their text form and flipped equal rows when descending).
## "" = ok, otherwise why nothing moved.
func sort_rows_by(col_name: String, ascending: bool = true) -> String:
	var col := get_column(col_name)
	if col_name != "id" and col.is_empty(): return "No such column: " + col_name
	var cn := _name_text(col.get("name", ""))
	var default_view = _default_view(col) if not col.is_empty() else null
	var mkind := _match_kind(col)
	var decorated: Array = []
	for i in rows.size():
		var r = rows[i]
		var v: Variant
		if r is Dictionary:
			# Same cell view sorted_rows reads: a missing cell's raw string
			# default ("1") would otherwise rank after every number here
			# while sorted_rows places it as 1.
			if col_name == "id" and col.is_empty():
				v = _name_text(r.get("id", ""))
			else:
				var vals = r.get("values", {})
				v = _match_value((vals as Dictionary)[cn] \
					if vals is Dictionary and (vals as Dictionary).has(cn) \
					else default_view, col, mkind)
		decorated.append([v, i, r])
	_sort_decorated(decorated, ascending,
			_enum_option_ranks(col))
	var reordered := false
	for i in decorated.size():
		if int(decorated[i][1]) != i:
			reordered = true
			break
	if not reordered:
		return ""  # already sorted: no changed spam
	rows = decorated.map(func(d): return d[2])
	_index_size = -1  # positions changed; rebuild on next lookup
	emit_changed()
	return ""

## Resource cells store a res:// path (diff/CSV-friendly); load on demand.
func resource_value(row_id: String, col_name: String) -> Resource:
	# Validation strips path cells before checking them, so a stored
	# " res://icon.svg " validates; load the stripped path it checked.
	var col := _live_column(col_name)
	var v = _raw_cell(row_id, col) if not col.is_empty() else ""
	var path := str(v).strip_edges() if v is String or v is StringName else ""
	return load(_normalize_resource_path(path)) as Resource \
		if path != "" and _resource_exists(path) else null

## Array cells: a copy, so mutating the result never edits the table.
## The copy is untyped even when the stored cell is a typed array
## (Array[int] assigned directly): element edits append to it, and
## appending a wrong-typed value to a typed array only prints an
## engine error, after which set_cell saw the unchanged array and
## reported success for an edit that never happened.
func array_value(row_id: String, col_name: String) -> Array:
	var col := _live_column(col_name)
	var v = _raw_cell(row_id, col) if not col.is_empty() else []
	var out := []
	# append_array into an untyped array drops the element type;
	# Array(typed)/duplicate() both keep it.
	if v is Array and not col.is_empty() \
			and _name_text(col.get("type", "")) == "array":
		# Stored elements read as the value they mean, like
		# the shorthand form below and every other reader: a
		# validate-clean ["4", 5.0] in an array(int) column
		# came back raw while "4;5" came back [4, 5].
		# Exact cells skip coerce (the common typed case);
		# an un-coercible cell keeps its raw copy, so corrupt
		# elements stay visible instead of reading as [].
		if bool(_exact_coerced(v, col)[0]):
			# Scalar elements copy by value into out, so
			# append_array is the whole copy; _deep_copy
			# rescanned every element for containers the
			# exact check already ruled out. Container
			# elements (struct) still deep-copy.
			var ekind := int(_exact_plan(col)[1])
			if ekind in [1, 2, 3, 4, 5, 6, 7, 8, 9, 11]:
				out.append_array(v)
			else:
				out.append_array(_deep_copy(v))
		else:
			var res := coerce(v, col)
			out.append_array(res.value if res.ok \
				else _deep_copy(v))
	elif v is Array:
		out.append_array(_deep_copy(v))
	elif not col.is_empty() and _name_text(col.get("type", "")) == "array":
		# Draft forms validation accepts read as their elements: a stored
		# shorthand "fire;ice" (or packed array) would otherwise read as []
		# here while has_element saw both elements, and append_element would
		# then overwrite the cell with just the new element, silently
		# dropping the stored ones.
		var res := coerce(v, col)
		if res.ok: out.append_array(res.value)
	return out

## Element edits build on array_value + set_cell. A corrupt
## nested element reads there as a "<circular>"/"<nested>"
## placeholder String, which set_cell would happily store —
## laundering corruption into a literal element and destroying
## the original cell. Refuse while any element that would
## survive the edit is nested (set/remove of that very element
## is the repair path and stays allowed), and refuse a stored
## cell that is not an array at all instead of overwriting it.
func _element_edit_issue(row_id: String, col: Dictionary,
		skip_index: int = -1) -> String:
	# Nested-array / struct elements ARE containers by design;
	# set_cell re-coerces the whole cell, so a corrupt deeper
	# element is refused there by name instead of laundered.
	if element_type_of(col) in ["array", "struct"]: return ""
	var stored = _raw_cell(row_id, col)
	if stored is Array:
		for i in (stored as Array).size():
			# Packed array types are the tail of the
			# Variant.Type enum; a helper call per element
			# made editing a large array cell pay it
			# thousands of times.
			if i != skip_index and (stored[i] is Array
					or stored[i] is Dictionary
					or typeof(stored[i])
						>= TYPE_PACKED_BYTE_ARRAY):
				return "Cell contains nested values; replace the whole cell before editing elements"
		return ""
	return "" if coerce(stored, col).ok \
		else "Cell is not an array; replace the whole cell before editing elements"

## Ref columns store a row id in another table (ref_table = res:// path).
## Empty = no reference. Validation refuses ids the target table lacks.
static func ref_table_of(col: Dictionary) -> String:
	return _name_text(col.get("ref_table","")).strip_edges()

## Strong cache of ref target tables, runtime only:
## path -> [modified_time, size, DatumTable]. load() alone caches
## only while something references the resource, so a
## resolve_ref() loop dropped the target after every call and
## re-parsed the whole .tres each time (~285 ms per resolve
## against a 5k-row target on the bench VM, vs ~0 cached).
## The editor keeps plain load() semantics — the live, possibly
## unsaved, editor object is what ref validation must see —
## while a running game gets the cache, invalidated when the
## file's mtime or size changes (user:// save data).
## A same-size rewrite inside one mtime second can still read
## stale; clear_ref_table_cache() is the explicit action.
static var _ref_table_cache := {}
## .datum ref targets currently loading (see _load_table_path).
static var _ref_loading := {}

static func clear_ref_table_cache() -> void:
	_ref_table_cache.clear()

## Does a ref_table path name an existing file? A .datum
## target is not a Godot resource — ResourceLoader.exists()
## answers false for it — so a ref column pointing at a
## shipped binary table read "ref table not found" and
## ref_ids()/resolve_ref() came back empty for a file
## Datum.table() loads fine. Binary targets are judged
## by the filesystem, like load_binary judges them.
static func _ref_table_exists(path: String) -> bool:
	var npath := _resolved_resource_path(
		path.strip_edges().replace("\\", "/"))
	if npath.get_extension().to_lower() == BINARY_EXTENSION:
		return FileAccess.file_exists(npath)
	return _resource_exists(path)

static func _load_table_path(path: String) -> DatumTable:
	var npath := _resolved_resource_path(path)
	if npath.is_empty() or not _ref_table_exists(path):
		_ref_table_cache.erase(npath)
		return null
	var is_binary := npath.get_extension().to_lower() \
		== BINARY_EXTENSION
	if Engine.is_editor_hint() and not is_binary:
		return load(npath) as DatumTable
	var mtime := FileAccess.get_modified_time(npath)
	var size := -1
	var f := FileAccess.open(npath, FileAccess.READ)
	if f:
		size = int(f.get_length())
		f.close()
	var entry = _ref_table_cache.get(npath)
	if entry is Array and entry.size() == 3 \
			and int(entry[0]) == mtime and int(entry[1]) == size \
			and entry[2] is DatumTable:
		return entry[2]
	# A hard-linked second name of a cached target is the
	# same table: loading it again forked the ref cache
	# into two copies, one of which a same-size rewrite
	# inside one mtime second left stale.
	for key in _ref_table_cache:
		var other = _ref_table_cache[key]
		if str(key) != npath and other is Array \
				and other.size() == 3 \
				and int(other[0]) == mtime \
				and int(other[1]) == size \
				and other[2] is DatumTable \
				and DatumText._same_file(str(key), npath):
			_ref_table_cache[npath] = other
			return other[2]
	# CACHE_MODE_IGNORE: load() would hand back a stale cached
	# resource after an external rewrite; the mtime/size check
	# above is the invalidation, so the reload must be real.
	# A .datum target loads through the binary action (in the
	# editor too — load() cannot read it at all), under the
	# same mtime/size cache. The in-progress mark stops a
	# self- or mutually-referencing binary table recursing
	# load_binary -> validate -> load_binary forever: the
	# inner read gets an empty placeholder, whose dangling-ref
	# issue lands only in the discarded inner report, while
	# the outer table caches with its real rows.
	var t: DatumTable
	if is_binary:
		if _ref_loading.has(npath):
			return DatumTable.new()
		_ref_loading[npath] = true
		t = load_binary(npath).table
		_ref_loading.erase(npath)
	else:
		t = ResourceLoader.load(npath, "",
			ResourceLoader.CACHE_MODE_IGNORE) as DatumTable
	# A wrong-typed stored field refused at load: the target
	# is missing that data, so refs into it must read as a
	# broken target, not as dangling ids in an empty table.
	if t and not t.load_type_issues().is_empty():
		t = null
	if t:
		_ref_table_cache[npath] = [mtime, size, t]
	else:
		_ref_table_cache.erase(npath)
	return t

static func load_ref_table(col: Dictionary) -> DatumTable:
	var path := ref_table_of(col)
	if path.is_empty(): return null
	return _load_table_path(path)

## True when a ref_table path names THIS table's own file.
## A self-referencing column (parent -> own table) judged
## against the file on disk, so a row added since the last
## save was invisible: validate() called a grandchild's
## parent dangling, set_cell refused pointing at the new
## row, ref_ids/resolve_ref missed it, and merging kid +
## grandkid in one file reported ok=false — all clean the
## moment the table was saved. The live rows are the
## target; the disk copy is only this table's past.
func _is_self_ref(path: String) -> bool:
	var own := resource_path if resource_path != "" else _own_path
	if own == "" or path.strip_edges() == "":
		return false
	# A hard-linked second name of this table's file is still
	# this table: judged by spelling alone, the column would
	# load the stale disk copy and unsaved rows would read as
	# dangling through the other name.
	return _ref_target_key(path) == _ref_target_key(own) \
		or DatumText._same_file(path, own)

## Seed a cell_issue ctx with this table's live row ids
## (plus extra_ids, e.g. the rows a merge is about to add)
## for every self-referencing ref path in the schema, so
## cell_issue answers from the live table instead of
## loading the stale file. Non-self refs load as before.
func _seed_self_ref_ctx(ctx: Dictionary,
		extra_ids: Array = []) -> Dictionary:
	var own := resource_path if resource_path != "" else _own_path
	if own == "":
		return ctx
	var self_paths: Array = []
	for c in columns:
		if not (c is Dictionary):
			continue
		for p in _col_ref_paths(c):
			var rp := str(p).strip_edges()
			if rp != "" and _is_self_ref(rp) \
					and not ctx.has("ref:" + rp) \
					and rp not in self_paths:
				self_paths.append(rp)
	if self_paths.is_empty():
		return ctx
	var ids := {}
	for rid in row_ids():
		ids[DatumText._identity_key(str(rid))] = true
	for rid in extra_ids:
		ids[DatumText._identity_key(str(rid))] = true
	for rp in self_paths:
		ctx["ref:" + rp] = {"ids": ids, "error": ""}
	return ctx

## Every ref_table path a column carries (its own, plus
## struct-field targets).
static func _col_ref_paths(c: Dictionary) -> Array:
	var paths := [ref_table_of(c)]
	if _name_text(c.get("type", "")) in ["struct", "array"] \
			and c.get("fields") is Array:
		for rf in _struct_ref_fields(c["fields"]):
			paths.append(str(rf["ref_table"]))
	return paths

## cell_issue ctx for one column: seeded only when the
## column actually self-references, so a plain set_cell
## on a big table pays no id-set build.
func _cell_ctx(col: Dictionary) -> Dictionary:
	for p in _col_ref_paths(col):
		if _is_self_ref(str(p)):
			return _seed_self_ref_ctx({})
	return {}

func ref_ids(col_name: String) -> Array:
	var col := _live_column(col_name)
	if _is_self_ref(ref_table_of(col)):
		return row_ids()
	var t := load_ref_table(col)
	return t.row_ids() if t else []

## The referenced row as a Dictionary ({} when empty/missing).
func resolve_ref(row_id: String, col_name: String) -> Dictionary:
	var col := _live_column(col_name)
	var target: DatumTable = self \
		if _is_self_ref(ref_table_of(col)) else load_ref_table(col)
	# Same stripping validation applies: " iron " is a valid ref
	# cell and must resolve, not read as a dangling id.
	var v = _raw_cell(row_id, col) if not col.is_empty() else ""
	# Draft forms validation accepts resolve as the id they mean:
	# " iron ", &"iron", 5 and 5.0 are all the iron/5 row (coerce
	# ref semantics), not dangling ids.
	var cres := coerce(v, {"type": "ref"})
	var ref_id := str(cres.value) if cres.ok else ""
	if not target or ref_id == "":
		return {}
	var raw := target._lookup_row_ci(ref_id)
	return target._row_dict(raw, target._column_views()) \
		if not raw.is_empty() else {}

func has_element(row_id: String, col_name: String, value: Variant) -> bool:
	var col := _live_column(col_name)
	if col.is_empty() or _name_text(col.get("type","")) != "array": return false
	var res := coerce([value], col)
	if not res.ok: return false
	# Compare coerced elements, like query contains: a stored draft " iron "
	# is the iron ref validation/resolve see, so a raw Array.has("iron")
	# would otherwise deny an element that is there.
	var ecol := element_column(col)
	var stored = _raw_cell(row_id, col)
	if not (stored is Array):
		# Shorthand/JSON text draft ("fire;ice") holds elements
		# query contains sees; coerce it the same way.
		var sres := coerce(stored, col)
		if not sres.ok: return false
		stored = sres.value
	# An element already exact for the element column coerces
	# to itself, so compare it directly: coercing every stored
	# element made one probe of a large array cell cost tens
	# of ms. Draft elements ("4", 5.0, " iron ") still coerce.
	var want = res.value[0]
	var eplan := _exact_plan(ecol)
	var ekind := int(eplan[0])
	for e in stored:
		if typeof(e) == typeof(want) and e == want:
			return true
		# Exact elements coerce to themselves, so a
		# non-matching one needs no coerce; the common
		# scalar kinds check inline instead of a helper
		# call per element.
		var exact := false
		match ekind:
			1: exact = e is String
			2: exact = e is int
			3: exact = e is float and is_finite(e)
			4: exact = e is bool
			11: exact = e is StringName
			0: exact = false
			_:
				exact = _exact_kind_value(e, ekind,
					eplan[1], eplan[2])
		if exact:
			if _values_equal(e, want): return true
			continue
		var eres := coerce(e, ecol)
		if eres.ok and _values_equal(eres.value, want): return true
	return false

## Element edits go through set_cell, so validation refuses bad results
## (wrong type, below min_items, duplicate in a unique column, ...) and the
## old array is kept. "" = ok, otherwise the refusal reason.
func append_element(row_id: String, col_name: String, value: Variant) -> String:
	var col := _live_column(col_name)
	if col.is_empty(): return "No such column: " + col_name
	if _name_text(col.get("type","")) != "array": return "Not an array column: " + col_name
	if not has_row(row_id): return "No such row: " + row_id
	var issue := _element_edit_issue(row_id, col)
	if issue != "": return issue
	var arr := array_value(row_id, col_name); arr.append(value)
	return set_cell(row_id, col_name, arr)

func set_element(row_id: String, col_name: String, index: int, value: Variant) -> String:
	var col := _live_column(col_name)
	if col.is_empty(): return "No such column: " + col_name
	if _name_text(col.get("type","")) != "array": return "Not an array column: " + col_name
	if not has_row(row_id): return "No such row: " + row_id
	var arr := array_value(row_id, col_name)
	if index < 0 or index >= arr.size(): return "Element index out of range: %d" % index
	var issue := _element_edit_issue(row_id, col, index)
	if issue != "": return issue
	arr[index] = value
	return set_cell(row_id, col_name, arr)

func remove_element(row_id: String, col_name: String, index: int) -> String:
	var col := _live_column(col_name)
	if col.is_empty(): return "No such column: " + col_name
	if _name_text(col.get("type","")) != "array": return "Not an array column: " + col_name
	if not has_row(row_id): return "No such row: " + row_id
	var arr := array_value(row_id, col_name)
	if index < 0 or index >= arr.size(): return "Element index out of range: %d" % index
	var issue := _element_edit_issue(row_id, col, index)
	if issue != "": return issue
	arr.remove_at(index)
	return set_cell(row_id, col_name, arr)

## A row whose stored values is present but not an object
## (hand-edited .tres) is corrupt data validate() flags; a
## write action must never replace it with {} and report
## success, destroying whatever it held — merge_table already
## skips such rows for exactly this reason. A missing values
## key is different: nothing is stored, so creating the
## object is a repair, not a loss.
static func _values_corrupt(r: Dictionary) -> bool:
	return r.has("values") and not (r["values"] is Dictionary)

## True when the row's cell already reads as value
## (a draft canonicalizes first, a missing cell reads
## as its default): writing it again changes nothing,
## so the write actions skip it and emit no changed —
## rename/move/DatumRowRef already suppress same-value.
func _cell_already(r: Dictionary, col: Dictionary,
		value: Variant) -> bool:
	# Semantic equality alone swallowed real writes: -0.0 over
	# +0.0 (and canonical 5 over a stored draft "5") reported
	# success, stored nothing and emitted no changed. The
	# stored form must also match exactly; a missing cell
	# reads as its default, so writing the default stays a
	# no-op.
	var vals = r.get("values", {})
	var cname := str(col.get("name", ""))
	var stored = vals[cname] if vals is Dictionary \
		and (vals as Dictionary).has(cname) else _cell_view(r, col)
	return _values_equal(_match_value(_cell_view(r, col),
		col, _match_kind(col)), value) \
		and DatumValue._exact_equal(stored, value)

func set_cell(row_id: String, col_name: String, value: Variant) -> String:
	# Live schema, like get_cell: get_column deep-copied the
	# column (options/fields/default) on every cell write, so
	# a balance loop over a wide enum/struct column paid a
	# whole-schema copy per cell. The column is only read here
	# (coerce/cell_issue never mutate it); get_column stays
	# the copying public action.
	var col := _live_column(col_name)
	if col.is_empty(): return "No such column: " + col_name
	var res := coerce(value, col)
	if not res.ok: return str(res.error)
	if _issue_check_needed(col):
		var issue := cell_issue(col, res.value, _cell_ctx(col))
		if issue != "": return issue
	var r := _lookup_row(row_id)
	if r.is_empty(): return "No such row: " + row_id
	if _values_corrupt(r):
		return "Row %s: values is not an object" % row_id
	if _cell_already(r, col, res.value):
		return ""
	var unique_own: Array = []
	if _flag(col, "unique_rows") and not _is_empty_value(res.value):
		# Re-setting the row's own current value (a missing
		# cell's default included) creates nothing new, even
		# amid a pre-existing draft duplicate; any other value
		# must not land on a value another row holds. Element
		# edits inherit this through set_cell.
		unique_own = _unique_rows_cell(r, col_name, col,
			_exact_plan(col), _default_view(col))
		if not (unique_own[0]
				and _values_equal(unique_own[1], res.value)):
			var dup_issue := _unique_rows_plan_issue(col,
				[row_id], [res.value])
			if dup_issue != "": return dup_issue
	elif _flag(col, "unique_rows"):
		# Clearing a unique cell still moves the row out of
		# its old owners group below.
		unique_own = _unique_rows_cell(r, col_name, col,
			_exact_plan(col), _default_view(col))
	if not (r.get("values") is Dictionary): r["values"] = {}
	(r["values"] as Dictionary)[col_name] = res.value
	if _unique_owners_cache.is_empty():
		emit_changed(); return ""
	# This write is the one mutation the owners index can
	# follow exactly; every other column's index is also
	# untouched by it, so the changed clear is suppressed
	# for this emit only.
	if not unique_own.is_empty():
		_unique_owners_follow(col, col_name, row_id,
			unique_own, res.value)
	_unique_cache_suppress += 1
	emit_changed()
	_unique_cache_suppress -= 1
	return ""

## True when the row actually STORES a cell for the
## column (a case-variant stored key counts, as the
## composite reads it), false when the cell is missing
## and reads as the column default — or the row/column
## does not exist ("id" included: the row id is not a
## stored cell unless a real id column exists).
func has_stored_cell(row_id: String, col_name: String) -> bool:
	if _live_column(col_name).is_empty():
		return false
	var r := _lookup_row(row_id)
	if r.is_empty() or _values_corrupt(r):
		return false
	var vals = r.get("values")
	if not (vals is Dictionary):
		return false
	var lower := DatumText._identity_key(col_name)
	for k in (vals as Dictionary).keys():
		if (k is String or k is StringName) \
				and DatumText._identity_key(str(k)) == lower:
			return true
	return false

## Remove the row's stored cell for the column, so the
## cell is missing again and reads as the column
## default. "" = ok, otherwise why nothing was removed
## (unknown row/column, a corrupt values object, or
## "id" with no id column: the row id cannot be
## cleared). Clearing a cell that is not stored is a
## no-op ok with no changed signal, like a same-value
## set_cell. Case-variant stored keys go too, or a
## composite would still read them as stored.
## This is the sparse-patch tool: add_row stamps every
## column's default into a new row, so a same-schema
## patch row built with add_row("axe", {damage: 20})
## stores name "" / tags [] / ... and a composite over
## [base, patch] reads those defaults over the base
## cells. clear_cell each column the patch does not
## mean to override and only damage stands:
## patch.clear_cell("axe", "name")
## patch.clear_cell("axe", "tags")
## var axe = DatumTable.composite_row([base, patch], "axe")
## # axe.damage == 20, axe.name/tags from the base row
func clear_cell(row_id: String, col_name: String) -> String:
	if _live_column(col_name).is_empty():
		if col_name == "id":
			return "id is the row id, not a cell; it cannot be cleared"
		return "No such column: " + col_name
	var r := _lookup_row(row_id)
	if r.is_empty(): return "No such row: " + row_id
	if _values_corrupt(r):
		return "Row %s: values is not an object" % row_id
	var vals = r.get("values")
	if not (vals is Dictionary):
		return ""  # nothing stored: already sparse
	var lower := DatumText._identity_key(col_name)
	var drop: Array = []
	for k in (vals as Dictionary).keys():
		if (k is String or k is StringName) \
				and DatumText._identity_key(str(k)) == lower:
			drop.append(k)
	if drop.is_empty():
		return ""  # already missing: no changed spam
	for k in drop:
		(vals as Dictionary).erase(k)
	emit_changed()
	return ""

func rename_row(old_id: String, new_id: String) -> String:
	new_id = new_id.strip_edges()
	if new_id.is_empty(): return "Row id is empty"
	var invisible := _id_invisible_issue(new_id)
	if invisible != "": return invisible
	if new_id != old_id and has_row(new_id): return "Duplicate row id: " + new_id
	var r := _lookup_row(old_id)
	if r.is_empty(): return "No such row: " + old_id
	# No-op rename: moving the index entry onto itself and erasing it would
	# otherwise drop the row from the index, which would let add_row create
	# a duplicate past the miss-scan limit.
	if new_id == old_id: return ""
	var variant := _case_variant_of(new_id, r, old_id)
	if variant != "":
		return _case_variant_error(new_id, variant)
	r["id"] = new_id
	if _row_index.has(old_id):
		var entry: Array = _row_index[old_id]
		var holders := int(entry[2]) if entry.size() >= 3 else 1
		_row_index[new_id] = [int(entry[0]), r, 1]
		if holders > 1:
			# Another row still holds old_id (duplicate ids in
			# hand-edited data): point the index at the next
			# holder instead of erasing it — erasing made that
			# row invisible to has_row/get_row past the
			# miss-scan limit, and add_row then created a
			# fresh duplicate of an id still in the table.
			# The scan runs only in this corrupt case.
			var found := false
			for i in rows.size():
				var other = rows[i]
				if other is Dictionary and not is_same(other, r) \
						and _name_text(other.get("id", "")) == old_id:
					_row_index[old_id] = [i, other, holders - 1]
					found = true
					break
			if not found:
				_row_index.erase(old_id)
		else:
			_row_index.erase(old_id)
	# Case index: patch the common sole-holder rename; a
	# duplicate/variant holder set rebuilds lazily instead
	# of guessing the next first spelling here.
	if _case_index_live:
		var old_lower := DatumText._identity_key(old_id)
		var case_e = _row_case_index.get(old_lower)
		if case_e is Array and int(case_e[1]) == 1 \
				and str(case_e[0]) == old_id:
			_row_case_index.erase(old_lower)
			_row_case_index[DatumText._identity_key(new_id)] = [new_id, 1, ""]
		else:
			_case_index_live = false
	emit_changed(); return ""

## Identity key for a ref_table / resource_path spelling: scheme
## case and short forms, backslashes, a relative path (load()
## resolves it against res://), "." / ".." segments and a uid://
## spelling of a res:// file all name the same table. "" stays "".
static func _ref_target_key(path: String) -> String:
	path = path.strip_edges().replace("\\", "/")
	if path.is_empty(): return ""
	path = _resolved_resource_path(path)
	if DatumText._path_spelling_issue(path) != "" \
			or path.begins_with("//"):
		return path  # refused by name / UNC identity kept
	if not path.contains("://") and not path.begins_with("/") \
			and not (path.length() > 1 and path[1] == ":"):
		path = "res://" + path
	return path.simplify_path()

## True when a ref_table spelling points at the table file
## `self_path` names — by spelling, or by being a
## hard-linked second name of the same file (rename
## rewrites judged the alias column as pointing elsewhere
## and left its cells holding the old id).
static func _ref_points_at(ref_table: String,
		self_path: String) -> bool:
	if ref_table.strip_edges().is_empty() \
			or self_path.strip_edges().is_empty():
		return false
	return _ref_target_key(ref_table) == _ref_target_key(self_path) \
		or DatumText._same_file(ref_table, self_path)

## Could this corrupt value be hiding a reference to old_id?
## Bounded and cycle-safe like _semantic_key; a scalar counts
## when it coerces to old_id as a ref (" iron ", &"iron", 5).
static func _might_contain_ref(v: Variant, old_id: String,
		ancestors: Array = [], budget: Array = []) -> bool:
	if v is String or v is StringName or v is int or v is float:
		var res := coerce(v, {"type": "ref"})
		return res.ok and DatumText._identity_key(str(res.value)) == DatumText._identity_key(old_id)
	if v is Array or v is Dictionary or _is_packed_array(v):
		if budget.is_empty(): budget = [4096]
		if int(budget[0]) <= 0: return true  # cannot prove absence
		budget[0] = int(budget[0]) - 1
		for anc in ancestors:
			if is_same(v, anc): return false  # already searched
		ancestors.append(v)
		var found := false
		if v is Dictionary:
			var d_keys: Array = (v as Dictionary).keys()
			var d_vals: Array = (v as Dictionary).values()
			for i in d_keys.size():
				if _might_contain_ref(d_keys[i], old_id,
						ancestors, budget) \
						or _might_contain_ref(d_vals[i], old_id,
						ancestors, budget):
					found = true
					break
		else:
			for x in Array(v):
				if _might_contain_ref(x, old_id, ancestors, budget):
					found = true
					break
		ancestors.remove_at(ancestors.size() - 1)
		return found
	return false

## [blocking issue, excluded reason] for writing new_id into a
## ref column under its pattern / max_length rules (the rules
## cell_issue would apply to the rewritten cell; the dangling-ref
## check itself cannot run before the rename lands). A corrupt
## rule is validate()'s to flag, reported excluded, not blocking.
static func _ref_rule_check(col: Dictionary,
		new_id: String) -> Array:
	var cn := _name_text(col.get("name", ""))
	if col.has("max_length"):
		if _is_int_setting(col["max_length"]) \
				and int(col["max_length"]) >= 0:
			if new_id.length() > int(col["max_length"]):
				return ["Column %s: '%s' is longer than max_length %s; rename refused" % [cn, new_id, col["max_length"]], ""]
		else:
			return ["", "max_length is not a non-negative integer; left as validate() flags it"]
	if col.has("pattern"):
		var pat = col["pattern"]
		if not (pat is String or pat is StringName):
			return ["", "pattern is not a string; left as validate() flags it"]
		if str(pat) != "":
			var re := RegEx.new()
			if re.compile(str(pat), false) != OK:
				return ["", "pattern is invalid; left as validate() flags it"]
			if not re.search(new_id):
				return ["Column %s: '%s' does not match pattern %s; rename refused" % [cn, new_id, _bounded_text(str(pat))], ""]
	return ["", ""]

## [count, planned] rewriting old_id to new_id inside a coerced
## ref / array-of-ref / nested array-of-ref value.
static func _ref_rewrite_value(v: Variant, col: Dictionary,
		old_id: String, new_id: String) -> Array:
	var type := _name_text(col.get("type", ""))
	if type == "array" and v is Array:
		var ecol := element_column(col)
		var count := 0
		var planned: Array = []
		for e in v:
			var sub := _ref_rewrite_value(e, ecol, old_id, new_id)
			count += int(sub[0])
			planned.append(sub[1])
		return [count, planned]
	if type == "ref" and v is String and DatumText._identity_key(v) == DatumText._identity_key(old_id):
		return [1, new_id]
	return [0, v]

## [here_count, planned, ambiguous_holds, elsewhere_holds,
## ambiguous_reason] rewriting old_id inside a coerced struct /
## array-of-struct value: only ref / array(ref) fields whose
## ref_table demonstrably points at this table (self_key)
## rewrite; a field with no/missing target holding old_id is
## ambiguous, a field pointing at another existing table is
## elsewhere. Other fields pass through untouched.
static func _ref_rewrite_typed(v: Variant, col: Dictionary,
		old_id: String, new_id: String, self_key: String) -> Array:
	var type := _name_text(col.get("type", ""))
	if type == "array" and v is Array:
		var ecol := element_column(col)
		var count := 0
		var planned: Array = []
		var ambiguous := false
		var elsewhere := false
		var reason := ""
		for e in v:
			var sub := _ref_rewrite_typed(e, ecol, old_id, new_id,
				self_key)
			count += int(sub[0])
			planned.append(sub[1])
			ambiguous = ambiguous or bool(sub[2])
			elsewhere = elsewhere or bool(sub[3])
			if reason == "": reason = str(sub[4])
		return [count, planned, ambiguous, elsewhere, reason]
	if type == "struct" and v is Dictionary:
		var count := 0
		var planned: Dictionary = _deep_copy(v)
		var ambiguous := false
		var elsewhere := false
		var reason := ""
		for f in _clean_struct_fields(struct_fields_of(col)):
			var fname := str(f["name"])
			if not planned.has(fname): continue
			var sub := _ref_rewrite_typed(planned[fname],
				_field_column(f), old_id, new_id, self_key)
			count += int(sub[0])
			planned[fname] = sub[1]
			ambiguous = ambiguous or bool(sub[2])
			elsewhere = elsewhere or bool(sub[3])
			if reason == "": reason = str(sub[4])
		return [count, planned, ambiguous, elsewhere, reason]
	if type == "ref" and v is String and DatumText._identity_key(v) == DatumText._identity_key(old_id):
		var rt := ref_table_of(col)
		if rt.is_empty():
			return [0, v, true, false,
				"ref field has no ref_table"]
		if _ref_points_at(rt, self_key):
			return [1, new_id, false, false, ""]
		if _ref_table_exists(rt):
			return [0, v, false, true, ""]
		return [0, v, true, false, "ref table not found: " + rt]
	return [0, v, false, false, ""]

## Does this column carry ref struct fields (struct or
## array-of-struct with a usable schema)?
static func _column_has_struct_refs(col: Dictionary) -> bool:
	var type := _name_text(col.get("type", ""))
	var structish := type == "struct" or (type == "array"
		and element_type_of(col) == "struct")
	return structish \
		and _struct_fields_issue(col.get("fields", [])) == "" \
		and not _struct_ref_fields(struct_fields_of(col)).is_empty()

## Record a rewritten row id in a rename plan step once.
## Membership is keyed: has() on the growing rows Array
## made rewriting N holders O(N^2) string compares.
static func _rename_step_add_row(step: Dictionary,
		rid: String) -> void:
	if not step.has("row_set"):
		step["row_set"] = {}
	var row_set: Dictionary = step["row_set"]
	if not row_set.has(rid):
		row_set[rid] = true
		(step["rows"] as Array).append(rid)

## Blocking issues for a rename rewrite that would land a
## planned result on an untouched row of a unique_rows
## column. Planned results are keyed by coerced value (the
## _unique_groups keying), so each untouched row is one
## lookup — comparing it against every planned result was
## quadratic when half a big table held the old id.
static func _rename_unique_blocking(t: DatumTable, cn: String,
		col: Dictionary, col_writes: Array,
		default_write: Array, planned_rows: Dictionary,
		old_id: String) -> Array:
	var blocking: Array = []
	if not _flag(col, "unique_rows"):
		return blocking
	var planned_set := {}
	for w in col_writes:
		planned_set[_unique_key_value(w[1])] = w[1]
	if not default_write.is_empty():
		planned_set[_unique_key_value(default_write[1])] = default_write[1]
	var uplan := _exact_plan(col)
	var udefault = _default_view(col)
	for ri in t.rows.size():
		var r = t.rows[ri]
		if not (r is Dictionary) or planned_rows.has(ri):
			continue
		if not default_write.is_empty() \
				and r.get("values") is Dictionary \
				and not (r["values"] as Dictionary).has(cn):
			continue  # changes with the default
		var cell := _unique_rows_cell(r, cn, col, uplan,
			udefault)
		if not cell[0]: continue
		if planned_set.has(cell[1]):
			blocking.append("Table %s, row %s, %s: already holds '%s'; rewriting '%s' would duplicate it (unique across rows)" % [str(t.table_name), _name_text(r.get("id", "")), cn, _unique_value_text(planned_set[cell[1]]), old_id])
	return blocking

## rename_row_everywhere's scan for one struct/array-of-struct
## column with ref fields: plan rewrites into step,
## name ambiguous/elsewhere/corrupt holds in blocking/excluded
## exactly as the ref-column scan does.
static func _rename_struct_refs(t: DatumTable, cn: String,
		col: Dictionary, old_id: String, new_id: String,
		self_key: String, step: Dictionary, blocking: Array,
		excluded: Array) -> void:
	var tname := str(t.table_name)
	var tpath: String = t.resource_path
	var col_writes: Array = []
	var planned_rows := {}
	var default_write: Array = []
	var ambiguous_holds := false
	var elsewhere_holds := false
	var ambiguous_reason := ""
	if col.has("default"):
		var dres := coerce(col["default"], col)
		if dres.ok:
			var drewrite := _ref_rewrite_typed(dres.value, col,
				old_id, new_id, self_key)
			if int(drewrite[0]) > 0:
				default_write = [col, drewrite[1]]
			ambiguous_holds = ambiguous_holds or bool(drewrite[2])
			elsewhere_holds = elsewhere_holds or bool(drewrite[3])
			if ambiguous_reason == "":
				ambiguous_reason = str(drewrite[4])
		else:
			excluded.append({"table": tname, "path": tpath,
				"row": "", "column": cn,
				"reason": "bad default left untouched: "
					+ str(dres.error)})
	for ri in t.rows.size():
		var r = t.rows[ri]
		if not (r is Dictionary) \
				or not (r.get("values") is Dictionary):
			continue
		var vals: Dictionary = r["values"]
		if not vals.has(cn): continue
		var rid := _name_text(r.get("id", ""))
		var raw = vals[cn]
		var res := coerce(raw, col)
		if not res.ok:
			if _might_contain_ref(raw, old_id):
				blocking.append("Table %s, row %s, %s: cell cannot be read as a struct (%s) but holds '%s'; fix it before renaming" % [tname, rid, cn, res.error, old_id])
			else:
				excluded.append({"table": tname, "path": tpath,
					"row": rid, "column": cn,
					"reason": "cell cannot be read as a struct (%s); left untouched" % res.error})
			continue
		var rewrite := _ref_rewrite_typed(res.value, col,
			old_id, new_id, self_key)
		ambiguous_holds = ambiguous_holds or bool(rewrite[2])
		elsewhere_holds = elsewhere_holds or bool(rewrite[3])
		if ambiguous_reason == "":
			ambiguous_reason = str(rewrite[4])
		if int(rewrite[0]) == 0: continue
		col_writes.append([vals, rewrite[1], int(rewrite[0]), rid])
		planned_rows[ri] = rewrite[1]
	if ambiguous_holds:
		blocking.append("Table %s, column %s: %s, but struct ref fields hold '%s'; cannot prove they point at this table" % [tname, cn, ambiguous_reason, old_id])
	if elsewhere_holds and self_key.is_empty():
		excluded.append({"table": tname, "path": tpath, "row": "",
			"column": cn,
			"reason": "struct ref fields point at an existing table and hold '%s', but this table has no resource_path to match them against; those fields skipped" % old_id})
	if col_writes.is_empty() and default_write.is_empty():
		return
	blocking.append_array(_rename_unique_blocking(t, cn, col,
		col_writes, default_write, planned_rows, old_id))
	for w in col_writes:
		(step["writes"] as Array).append([w[0], cn, w[1]])
		step["cells"] = int(step["cells"]) + 1
		step["elements"] = int(step["elements"]) + int(w[2])
		_rename_step_add_row(step, str(w[3]))
	if not default_write.is_empty():
		(step["default_writes"] as Array).append(default_write)
		step["defaults"] = int(step["defaults"]) + 1

## Would planned (a rewritten array cell) hold a duplicate
## element the original did not? Semantic keys, so nested
## inner arrays compare by value.
static func _unique_dup_created(original: Variant,
		planned: Variant) -> bool:
	if not (original is Array and planned is Array): return false
	var seen := {}
	var planned_dup := false
	for e in planned:
		var key := _semantic_key(e)
		if seen.has(key): planned_dup = true
		seen[key] = true
	if not planned_dup: return false
	seen.clear()
	for e in original:
		var key := _semantic_key(e)
		if seen.has(key): return false  # already duplicated
		seen[key] = true
	return true

## Rename a row and rewrite every reference to it: ref,
## array-of-ref and struct ref-field cells (nested
## included; and column defaults, which missing cells
## read as) in this table and in each table in `referrers` whose
## ref_table demonstrably points at this table — same file under
## any spelling _ref_target_key folds. Tables not supplied are
## not scanned and keep dangling refs for validate() to flag;
## plain string columns, DatumRowRef resources and generated Id
## enums are not rewritten. Draft cells rewrite as the id they
## mean (" iron ", &"iron", 5, shorthand/packed arrays) and land
## canonical. All-or-nothing: the whole plan is judged before
## anything writes, and a refusal (duplicate/missing id, an
## ambiguous ref column — no ref_table, a missing target file, a
## non-string ref_table — holding old_id, an un-coercible ref
## cell hiding old_id, a rewrite that would create a
## unique-elements / unique-across-rows duplicate or break the
## column's pattern/max_length) changes nothing and names why.
## Corruption that holds no live reference (non-object rows,
## unknown-column cells, a bad default missing cells never read)
## is left untouched and listed in excluded. Returns {ok, error,
## old_id, new_id, renamed, rewritten_cells, rewritten_elements,
## default_rewrites, tables: [{table, path, cells, elements,
## defaults, rows}], excluded: [{table, path, row, column,
## reason}], issues}; ok means renamed with nothing excluded,
## like diff_table. Nothing is saved — saving each mutated table
## stays the caller's call, like every mutation here.
func rename_row_everywhere(old_id: String, new_id: String,
		referrers: Array = []) -> Dictionary:
	var out := {"ok": false, "error": "", "old_id": old_id,
		"new_id": new_id.strip_edges(), "renamed": false,
		"rewritten_cells": 0, "rewritten_elements": 0,
		"default_rewrites": 0, "tables": [], "excluded": [],
		"issues": []}
	new_id = new_id.strip_edges()
	var blocking: Array = out["issues"]
	var excluded: Array = out["excluded"]
	if new_id.is_empty():
		out["error"] = "Row id is empty"
		return out
	if old_id.is_empty() or old_id != old_id.strip_edges():
		# Ref cells coerce stripped, so nothing can point at a
		# whitespace-padded id; renaming it here would report a
		# clean rewrite of references that never resolved.
		out["error"] = "Row id '%s' is empty or has surrounding whitespace; fix it before renaming" % old_id
		return out
	var old_count := 0
	var new_exists := false
	var new_variant := ""
	for r in rows:
		if r is Dictionary:
			var rid := _name_text(r.get("id", ""))
			if rid == old_id: old_count += 1
			if rid == new_id: new_exists = true
			if rid != old_id and rid != new_id \
					and DatumText._identity_key(rid) == DatumText._identity_key(new_id):
				new_variant = rid
	if old_count == 0:
		out["error"] = "No such row: " + old_id
		return out
	if old_count > 1:
		out["error"] = "Duplicate row id: %s (%d rows); references cannot say which one they mean" % [old_id, old_count]
		return out
	if new_id != old_id and new_exists:
		out["error"] = "Duplicate row id: " + new_id
		return out
	if new_id != old_id and new_variant != "":
		out["error"] = _case_variant_error(new_id, new_variant)
		return out
	var scan: Array = [self]
	for entry in referrers:
		if not (entry is DatumTable):
			out["error"] = "rename_row_everywhere referrers must be DatumTable objects"
			return out
		var dup := false
		for t in scan:
			if is_same(t, entry): dup = true
		if not dup: scan.append(entry)
	if new_id == old_id:
		out["ok"] = true
		return out
	var self_key := _ref_target_key(resource_path)
	var plan: Array = []  # per table: {table, writes, defaults, ...}
	for t in scan:
		var tname := str(t.table_name)
		var tpath: String = t.resource_path
		var step := {"table": t, "writes": [], "default_writes": [],
			"cells": 0, "elements": 0, "defaults": 0, "rows": []}
		plan.append(step)
		var first_cols := {}
		for c in t.columns:
			if not (c is Dictionary):
				excluded.append({"table": tname, "path": tpath,
					"row": "", "column": "",
					"reason": "column entry is not an object; skipped"})
				continue
			var cn0 := _name_text(c.get("name", ""))
			if cn0.is_empty():
				excluded.append({"table": tname, "path": tpath,
					"row": "", "column": "",
					"reason": "column with empty name; skipped"})
				continue
			if first_cols.has(cn0):
				# Readers resolve the first definition; a later
				# one is validate()'s duplicate to flag.
				excluded.append({"table": tname, "path": tpath,
					"row": "", "column": cn0,
					"reason": "duplicate column definition; first definition wins"})
				continue
			first_cols[cn0] = c
		# Corrupt rows and unknown-column cells hold no live
		# reference, but one hiding old_id is named, not silent.
		for r in t.rows:
			if not (r is Dictionary):
				excluded.append({"table": tname, "path": tpath,
					"row": "", "column": "",
					"reason": "row entry is not an object; skipped"})
				continue
			var rid0 := _name_text(r.get("id", ""))
			var vals0 = r.get("values", {})
			if not (vals0 is Dictionary):
				excluded.append({"table": tname, "path": tpath,
					"row": rid0, "column": "",
					"reason": "values is not an object; skipped"})
				continue
			var v_keys: Array = (vals0 as Dictionary).keys()
			var v_vals: Array = (vals0 as Dictionary).values()
			for ki in v_keys.size():
				var kn := _name_text(v_keys[ki])
				if not first_cols.has(kn) \
						and _might_contain_ref(v_vals[ki], old_id):
					excluded.append({"table": tname, "path": tpath,
						"row": rid0, "column": kn,
						"reason": "unknown column holds '%s'; left untouched" % old_id})
		for cn in first_cols:
			var col: Dictionary = first_cols[cn]
			var ctype := _name_text(col.get("type", ""))
			var is_array := ctype == "array"
			var is_ref := ctype == "ref" or (is_array \
				and element_type_of(col) == "ref") or (is_array
				and element_type_of(col) == "array"
				and inner_type_of(col) == "ref")
			if _column_has_struct_refs(col):
				_rename_struct_refs(t, cn, col, old_id, new_id,
					self_key, step, blocking, excluded)
				continue
			if not is_ref:
				if ctype.to_lower() == "ref":
					# "Ref" is an unknown type to coerce/
					# validate, so its cells are not live
					# refs — but one holding old_id was
					# probably meant as one.
					for r in t.rows:
						if r is Dictionary \
								and r.get("values") is Dictionary \
								and (r["values"] as Dictionary).has(cn) \
								and _might_contain_ref(
									(r["values"] as Dictionary)[cn],
									old_id):
							blocking.append("Table %s, row %s, %s: unknown column type '%s' holds '%s'; fix the type before renaming" % [tname, _name_text(r.get("id", "")), cn, ctype, old_id])
				continue
			# Where does this column point?
			var state := "here"
			var state_reason := ""
			var raw_rt = col.get("ref_table", null)
			if not (raw_rt is String or raw_rt is StringName):
				state = "ambiguous"
				state_reason = "ref_table is not a string"
			else:
				var rt := str(raw_rt).strip_edges()
				if rt.is_empty():
					state = "ambiguous"
					state_reason = "ref column has no ref_table"
				elif _ref_points_at(rt, self_key):
					state = "here"
				elif _ref_table_exists(rt):
					state = "elsewhere"
				else:
					state = "ambiguous"
					state_reason = "ref table not found: " + rt
			if state == "elsewhere":
				if self_key.is_empty():
					# This table is unsaved, so a column pointing
					# at an existing file demonstrably points at
					# that file's table, not this one — but a
					# caller who supplied the referrer may have
					# meant this table; name it, don't skip mute.
					var elsewhere_holds := false
					if col.has("default") \
							and _might_contain_ref(col["default"], old_id):
						elsewhere_holds = true
					for r in t.rows:
						if r is Dictionary \
								and r.get("values") is Dictionary \
								and (r["values"] as Dictionary).has(cn) \
								and _might_contain_ref(
									(r["values"] as Dictionary)[cn],
									old_id):
							elsewhere_holds = true
							break
					if elsewhere_holds:
						excluded.append({"table": tname,
							"path": tpath, "row": "", "column": cn,
							"reason": "points at %s and holds '%s', but this table has no resource_path to match it against; column skipped" % [_bounded_text(str(raw_rt)), old_id]})
				continue
			var col_writes: Array = []  # [values, planned, elements, row_id]
			var planned_rows := {}  # row Dictionary identity via index
			var default_write: Array = []  # [col, planned default]
			var holds_old := false
			# Column default: missing cells read as it, so a
			# default of old_id is a live reference.
			if col.has("default"):
				var dres := coerce(col["default"], col)
				if dres.ok:
					var drewrite := _ref_rewrite_value(
						dres.value, col, old_id, new_id)
					if int(drewrite[0]) > 0:
						holds_old = true
						if state == "here" and is_array \
								and _flag(col, "unique") \
								and _unique_dup_created(
									dres.value, drewrite[1]):
							blocking.append("Table %s, column %s: rewriting the default '%s' would duplicate element '%s' (unique elements)" % [tname, cn, old_id, new_id])
						default_write = [col, drewrite[1]]
				elif state == "here":
					excluded.append({"table": tname, "path": tpath,
						"row": "", "column": cn,
						"reason": "bad default left untouched: " + str(dres.error)})
			for ri in t.rows.size():
				var r = t.rows[ri]
				if not (r is Dictionary) \
						or not (r.get("values") is Dictionary):
					continue
				var vals: Dictionary = r["values"]
				if not vals.has(cn): continue
				var rid := _name_text(r.get("id", ""))
				var raw = vals[cn]
				var res := coerce(raw, col)
				if not res.ok:
					if _might_contain_ref(raw, old_id):
						holds_old = true
						if state == "here":
							blocking.append("Table %s, row %s, %s: cell cannot be read as a %s (%s) but holds '%s'; fix it before renaming" % [tname, rid, cn, "array of refs" if is_array else "ref", res.error, old_id])
					elif state == "here":
						excluded.append({"table": tname,
							"path": tpath, "row": rid, "column": cn,
							"reason": "cell cannot be read as a %s (%s); left untouched" % ["array of refs" if is_array else "ref", res.error]})
					continue
				var rewrite := _ref_rewrite_value(
					res.value, col, old_id, new_id)
				var n_old: int = int(rewrite[0])
				if n_old == 0: continue
				holds_old = true
				if state != "here": continue
				if is_array and _flag(col, "unique") \
						and _unique_dup_created(res.value, rewrite[1]):
					blocking.append("Table %s, row %s, %s: rewriting '%s' would duplicate element '%s' (unique elements)" % [tname, rid, cn, old_id, new_id])
				col_writes.append([vals, rewrite[1], n_old, rid])
				planned_rows[ri] = rewrite[1]
			if state == "ambiguous":
				if holds_old:
					blocking.append("Table %s, column %s: %s, but cells hold '%s'; cannot prove they point at this table" % [tname, cn, state_reason, old_id])
				else:
					excluded.append({"table": tname, "path": tpath,
						"row": "", "column": cn,
						"reason": state_reason + "; column skipped"})
				continue
			if col_writes.is_empty() and default_write.is_empty():
				continue
			var rule := _ref_rule_check(col, new_id)
			if str(rule[0]) != "":
				blocking.append("Table %s, %s" % [tname, rule[0]])
			elif str(rule[1]) != "":
				excluded.append({"table": tname, "path": tpath,
					"row": "", "column": cn, "reason": str(rule[1])})
			# Refuse only a duplicate the rewrite creates:
			# planned rows already shared old_id (a draft
			# duplicate validate() flags), but an untouched
			# row already holding the planned result would
			# newly collide with every rewritten row.
			blocking.append_array(_rename_unique_blocking(t,
				cn, col, col_writes, default_write,
				planned_rows, old_id))
			for w in col_writes:
				(step["writes"] as Array).append([w[0], cn, w[1]])
				step["cells"] = int(step["cells"]) + 1
				step["elements"] = int(step["elements"]) + int(w[2])
				_rename_step_add_row(step, str(w[3]))
			if not default_write.is_empty():
				(step["default_writes"] as Array).append(default_write)
				step["defaults"] = int(step["defaults"]) + 1
	if not blocking.is_empty():
		out["error"] = str(blocking[0])
		return out
	# Apply: writes first, then the rename (prechecked above to
	# mirror rename_row's refusals, so it cannot fail here).
	for step in plan:
		for w in step["writes"]:
			(w[0] as Dictionary)[w[1]] = w[2]
		for dw in step["default_writes"]:
			(dw[0] as Dictionary)["default"] = dw[1]
	var err := rename_row(old_id, new_id)
	if err != "":
		out["error"] = err
		return out
	out["renamed"] = true
	for step in plan:
		var t: DatumTable = step["table"]
		if not is_same(t, self) and (int(step["cells"]) > 0 \
				or int(step["defaults"]) > 0):
			t.emit_changed()
		out["rewritten_cells"] = int(out["rewritten_cells"]) \
			+ int(step["cells"])
		out["rewritten_elements"] = int(out["rewritten_elements"]) \
			+ int(step["elements"])
		out["default_rewrites"] = int(out["default_rewrites"]) \
			+ int(step["defaults"])
		(out["tables"] as Array).append({
			"table": str(t.table_name), "path": t.resource_path,
			"cells": step["cells"], "elements": step["elements"],
			"defaults": step["defaults"], "rows": step["rows"]})
	out["ok"] = excluded.is_empty()
	return out

static func element_type_of(col: Dictionary) -> String:
	return DatumCoerce.element_type_of(col)

static func inner_type_of(col: Dictionary) -> String:
	return DatumCoerce.inner_type_of(col)

static func _is_scalar_element_type(t: String) -> bool:
	return DatumCoerce._is_scalar_element_type(t)

static func element_column(col: Dictionary) -> Dictionary:
	return DatumCoerce.element_column(col)

static func struct_fields_of(col: Dictionary) -> Array:
	return DatumCoerce.struct_fields_of(col)

static func _struct_fields_issue(fields: Variant,
		depth: int = 0) -> String:
	return DatumCoerce._struct_fields_issue(fields, depth)

static func _field_options_issue(fname: String, fopts: Variant,
		wanted: bool) -> String:
	return DatumCoerce._field_options_issue(fname, fopts, wanted)

static func _clean_struct_fields(fields: Array) -> Array:
	return DatumCoerce._clean_struct_fields(fields)

static func _field_column(field: Dictionary) -> Dictionary:
	return DatumCoerce._field_column(field)

static func _struct_default(fields: Array) -> Dictionary:
	return DatumCoerce._struct_default(fields)

static func _struct_has_int_field(fields: Array) -> bool:
	return DatumCoerce._struct_has_int_field(fields)

## Every ref / array(ref) field in a struct schema, nested included,
## as {path, ref_table} ("links", "inner.links") — validate()
## and rename_row_everywhere share the walk. Call only on a
## schema _struct_fields_issue accepts (depth is bounded there).
static func _struct_ref_fields(fields: Array,
		prefix: String = "") -> Array:
	var out: Array = []
	for f in _clean_struct_fields(fields):
		var path := str(f["name"]) if prefix == "" \
			else prefix + "." + str(f["name"])
		if str(f["type"]) == "ref" or (str(f["type"]) == "array" \
				and str(f.get("element_type", "")) == "ref"):
			out.append({"path": path,
				"ref_table": str(f.get("ref_table", ""))})
		elif str(f["type"]) == "struct":
			out.append_array(_struct_ref_fields(f["fields"], path))
	return out

static func _column_default(col: Dictionary) -> Variant:
	return DatumCoerce._column_default(col)

static func _column_schema_issue(col: Dictionary) -> String:
	return DatumCoerce._column_schema_issue(col)

## Schema shapes _add_column refuses on import that
## _column_schema_issue does not cover: an empty/blank enum
## option, fields/inner_type on a column they do not apply
## to, a blank category. The export scans (CSV/JSON report,
## XLSX) called these ok=true while re-import dropped the
## whole column (JSON) or refused the file (CSV/XLSX
## header), so the loss surfaced only after the export was
## trusted. "" when import would recreate the column.
## schema_carried=false (plain CSV, schema-less XLSX): only
## the header-carried facts (enum options) can break.
static func _column_import_refusal(col: Dictionary,
		schema_carried: bool = true) -> String:
	var type := _name_text(col.get("type", "string"))
	var et := element_type_of(col) if type == "array" else ""
	var enumish := type == "enum" \
		or (type == "array" and et == "enum") \
		or (type == "array" and et == "array"
			and inner_type_of(col) == "enum")
	if enumish and col.get("options", []) is Array:
		for o in col["options"]:
			if (o is String or o is StringName) \
					and str(o).strip_edges().is_empty():
				return "enum option is empty (enum() / a blank option between | is not a choice; name every option)"
	if not schema_carried:
		return ""
	if col.has("fields"):
		if not (col["fields"] is Array):
			return "fields is not an array; dropped on import"
		if not (col["fields"] as Array).is_empty() \
				and type != "struct" \
				and not (type == "array" and et == "struct"):
			return "fields only apply to struct columns, not %s" \
				% type
	if col.has("inner_type") \
			and (col["inner_type"] is String
				or col["inner_type"] is StringName) \
			and str(col["inner_type"]).strip_edges() != "" \
			and not (type == "array" and et == "array"):
		return "inner_type only applies to array(array(...)) columns, not %s" \
			% type
	if col.has("category") \
			and (col["category"] is String
				or col["category"] is StringName) \
			and str(col["category"]).strip_edges().is_empty():
		return "category is not a non-empty string: %s; dropped on import" \
			% _bounded_text(col["category"])
	return ""

static func _is_empty_value(v: Variant) -> bool:
	if v == null: return true
	if (v is String or v is StringName) and str(v).strip_edges().is_empty():
		return true
	if v is Array and v.is_empty(): return true
	if v is Dictionary:
		if (v as Dictionary).is_empty(): return true
		# A cleared curve/gradient cell is "not filled yet" too
		# (an easing on a cleared curve does not fill it).
		if (v as Dictionary).size() <= 2:
			var pts = (v as Dictionary).get("points", null)
			if pts is Array and (pts as Array).is_empty() \
					and (v as Dictionary).keys().all(
						func(k): return (k is String or k is StringName) and str(k) in ["points", "easing"]):
				return true
			var stops = (v as Dictionary).get("stops", null)
			if stops is Array and (stops as Array).is_empty() \
					and (v as Dictionary).size() == 1:
				return true
	return false

## Column flags are bools; a hand-edited "false" string must not be
## truthy (or script-error in bool()). validate() reports the type.
static func _flag(col: Dictionary, key: String) -> bool:
	var v = col.get(key, false)
	return v is bool and v

static func _is_int_setting(v: Variant) -> bool:
	# A float setting past int64 (hand-edited 1e30) would otherwise pass
	# this and then int() wrapped it negative, flagging every cell.
	return v is int or (v is float and is_finite(v) and v == floor(v)
		and v >= -9223372036854775808.0 and v < 9223372036854775808.0)

## {ok, value}: value stays an int when the bound is one (or exact
## int text, the JSON form past 2^53), so bound checks compare
## int64-exactly instead of through a rounding double.
static func _bound_value(b: Variant) -> Dictionary:
	if b is int:
		return {"ok": true, "value": b}
	if b is float:
		return {"ok": is_finite(b), "value": b}
	if b is String:
		var s: String = DatumCoerce._normalize_numeric_text(
			b.strip_edges())
		if s.is_valid_int() and _int_string_in_range(s):
			return {"ok": true, "value": s.to_int()}
		# Bounds ride as exact text in JSON when a double needs it
		# (decimal or hex float); parse both, refuse underflow to 0.
		return _parse_float_text(b)
	return {"ok": false, "value": 0.0}

## Canonical key for "same value" questions (unique elements,
## column_stats distinct): 1 == 1.0, -0.0 == 0 (also inside
## vectors/colors), "x" == &"x", [1,2] == [1.0,2.0] — matching
## _values_equal, where a type+text key counted those as distinct
## (and let a unique vector array hold Vector2(-0,0) and Vector2(0,0)).
## Ancestors + a shared-substructure budget ride in state:
## a branching cyclic value (a = [a, a]) or a shared DAG
## otherwise expanded exponentially — column_stats/group_stats/
## unique checks hung on a two-element corrupt cell. The
## budget counts container objects met AGAIN , not
## distinct containers: counting every container merged two
## 3,000-struct cells differing only in the tail into one
## distinct/unique/in key. Past the budget the key is a
## size-tagged truncation marker, so two distinct corrupt
## monsters can share a key; legit cells never reach it.
## SHA-256 hex of a packed array's bytes (length-prefixed
## UTF-8 per element for PackedStringArray, which has no
## to_byte_array), for _semantic_key's packed form.
static func _packed_digest(v: Variant) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	if v is PackedByteArray:
		ctx.update(v)
	elif v is PackedStringArray:
		for item in v:
			var bytes: PackedByteArray = item.to_utf8_buffer()
			var len_bytes := PackedByteArray()
			len_bytes.resize(8)
			len_bytes.encode_u64(0, bytes.size())
			ctx.update(len_bytes)
			ctx.update(bytes)
	else:
		ctx.update(v.to_byte_array())
	return ctx.finish().hex_encode()

static func _semantic_key(v: Variant, depth: int = 0,
		state: Dictionary = {}) -> String:
	if v == null: return "null:"
	if v is bool: return "b:" + str(v)
	if v is int: return "n:" + str(v)
	if v is float:
		if is_finite(v) and v == floor(v) and v >= -9223372036854775808.0 \
				and v < 9223372036854775808.0:
			return "n:" + str(int(v))
		return "f:" + _float_text(v)
	if v is String or v is StringName:
		# At the top level only strings produce the "s:" prefix, so
		# the plain value is already injective and skips a % format
		# per distinct/unique check. Nested inside an array/dict
		# key the length prefix stays: without it ["x,s:y"] and
		# ["x", "y"] would build the same joined key.
		# Canonically equivalent spellings are one value:
		# a unique column holding café(NFC) and café(NFD)
		# held two look-alike "distinct" values.
		var text := DatumText._decomposed(str(v))
		return "s:" + text if depth == 0 \
			else "s:%d:%s" % [text.length(), text]
	if v is Color:
		return "c:" + ",".join([_semantic_key(v.r), _semantic_key(v.g),
			_semantic_key(v.b), _semantic_key(v.a)])
	if v is Vector2:
		return "v2:" + ",".join([_semantic_key(v.x), _semantic_key(v.y)])
	if v is Vector3:
		return "v3:" + ",".join([_semantic_key(v.x), _semantic_key(v.y),
			_semantic_key(v.z)])
	if v is Array or v is Dictionary:
		if state.is_empty():
			state = {"ancestors": [], "left": 4096,
				"visited": {}}
		for anc in state.ancestors:
			if is_same(v, anc):
				return "%s:circular:%d" % ["a" if v is Array else "d",
					(v as Array).size() if v is Array
					else (v as Dictionary).size()]
		if DatumValue._seen_before(state.visited, v):
			if int(state.left) <= 0:
				return "x:truncated:%d" % v.size()
			state.left = int(state.left) - 1
	if v is Array:
		# Depth 128, matching copy/equality : at 32
		# two 40-deep cells differing only in the tail
		# keyed alike and merged in unique/distinct.
		if depth >= 128: return "a:deep:%d" % v.size()
		(state.ancestors as Array).append(v)
		var parts: Array = []
		for x in v:
			parts.append(_semantic_key(x, depth + 1, state))
		(state.ancestors as Array).remove_at(
			(state.ancestors as Array).size() - 1)
		return "a:[" + ",".join(parts) + "]"
	if v is Dictionary:
		if depth >= 128: return "d:deep:%d" % v.size()
		(state.ancestors as Array).append(v)
		var pairs: Array = []
		var d_keys: Array = (v as Dictionary).keys()
		var d_vals: Array = (v as Dictionary).values()
		for i in d_keys.size():
			# By index: hashing a cyclic container key to
			# look its value up prints a recursive_hash ERROR.
			pairs.append(_semantic_key(d_keys[i], depth + 1, state)
				+ "=" + _semantic_key(d_vals[i], depth + 1, state))
		(state.ancestors as Array).remove_at(
			(state.ancestors as Array).size() - 1)
		pairs.sort()
		return "d:{" + ",".join(pairs) + "}"
	if _is_packed_array(v):
		# Digest, never Array(v): converting a 4 MB packed
		# cell built a 16 MB key string in ~4 s for a
		# distinct/unique check. Type and size stay apart.
		return "p%d:%d:%s" % [typeof(v), v.size(),
			_packed_digest(v)]
	return str(typeof(v)) + ":" + value_to_text(v)

## Display form of a value in a unique_rows issue/refusal:
## strings quoted JSON-style (an embedded quote cannot fake the
## closing one), arrays bounded to a few elements, the rest in
## value_to_text's canonical form. Always bounded: a 200-char
## sku must not print in full once per duplicate row.
static func _unique_value_text(v: Variant) -> String:
	if v is String or v is StringName:
		# Truncate before stringify: escaping a megabyte
		# string whole, then bounding to 81 chars, paid
		# the full scan per duplicate row.
		var text := str(v)
		if text.length() > 76:
			return _bounded_text(
				JSON.stringify(text.left(76)) + "…")
		return _bounded_text(JSON.stringify(text))
	if v is Array:
		return _bounded_text(v)
	return _bounded_text(value_to_text(v))

## Is a coerced cell empty for unique_rows (blank optional
## cells and empty arrays are exempt — many rows may be
## unfilled; 0, false and Vector2.ZERO are values and do
## participate)? _is_empty_value's answer, with a fast path:
## a printable-ASCII first character cannot be all-whitespace,
## so the strip test only runs for strings that could be
## blank. Coerced text is String (StringName for stringname).
static func _unique_empty(coerced: Variant) -> bool:
	if coerced is String or coerced is StringName:
		var text := str(coerced)
		if text.is_empty(): return true
		var first: int = text.unicode_at(0)
		return (first <= 32 or first > 126) \
			and text.strip_edges().is_empty()
	return coerced == null \
		or (coerced is Array and coerced.is_empty()) \
		or (coerced is Dictionary and _is_empty_value(coerced))

## [participates, coerced] for one stored row in a
## unique_rows scan. It does not participate when corrupt
## (values not a Dictionary — validate flags it, and reading
## it as all-defaults would phantom-duplicate every default,
## the column_stats trap), empty, or failing coerce (validate
## already flags the type error; no phantom duplicates). A
## missing cell reads as the default view, like every other
## reader, so a non-empty default is held by that row. A
## coerced value that merely breaks a rule (below min, a
## dangling ref) still participates. Already-typed cells skip
## coerce under the exact plan, mirroring validate()'s row
## loop, so a draft "12" keys like a stored 12 without a
## coerce result Dictionary per cell on a clean table.
## Scans key their Dictionaries by the coerced value itself:
## within one column every coerced value shares a type
## (drafts coerce first, array elements likewise), so key
## equality is the semantic equality _semantic_key spells
## out — 1.0/-0.0, Color/Vector -0.0 components and array
## elements hash and compare equal on both engines — without
## building a key string per cell.
## The owners/groups key for a unique_rows value: strings
## decompose, so café-NFC and café-NFD group as the one
## value they look like (Dictionary key equality alone
## kept them apart and validate() passed the pair).
static func _unique_key_value(v: Variant) -> Variant:
	return DatumText._decomposed(str(v)) \
		if v is String or v is StringName else v

static func _unique_rows_cell(r: Dictionary, cn: String,
		col: Dictionary, plan: Array,
		default_view: Variant) -> Array:
	var vals = r.get("values", {})
	if not (vals is Dictionary): return [false, null]
	var coerced: Variant
	if not (vals as Dictionary).has(cn):
		coerced = default_view
	else:
		var raw = (vals as Dictionary)[cn]
		var kind := int(plan[0])
		var exact := false
		if kind == 3 and raw is int:
			coerced = float(raw)
			exact = true
		elif _exact_kind_value(raw, kind, plan[1], plan[2]):
			coerced = raw
			exact = true
		if exact:
			if kind == 10: coerced = raw
		else:
			var res := coerce(raw, col)
			if not res.ok: return [false, null]
			coerced = res.value
	if _unique_empty(coerced): return [false, null]
	return [true, _unique_key_value(coerced)]

## Participating unique_rows cells grouped by column and
## coerced value: {column: {value: [members, value]}} with
## members {row position: row id} in row order. {} when no
## column is marked — the common case pays no per-row scan.
## One keyed pass per marked column, never pairwise. First
## column of a name wins, as get_column reads the schema: a
## corrupt duplicate definition neither double-reports the
## pair nor enforces a flag the mutation actions cannot
## see. Empty-named columns are skipped: no action can
## address them and validate flags the name itself.
func _unique_groups() -> Dictionary:
	var trackers: Array = []  # [col, name, plan, default]
	var seen_names := {}
	for c in columns:
		if not (c is Dictionary): continue
		var cn := _name_text(c.get("name", ""))
		if cn.is_empty() or seen_names.has(cn): continue
		seen_names[cn] = true
		if _flag(c, "unique_rows"):
			trackers.append([c, cn, _exact_plan(c),
				_default_view(c)])
	if trackers.is_empty(): return {}
	var out := {}
	for tr in trackers:
		out[tr[1]] = {}
	for ri in rows.size():
		var r = rows[ri]
		if not (r is Dictionary): continue
		var rid := _name_text(r.get("id", ""))
		for tr in trackers:
			var cell := _unique_rows_cell(r, tr[1], tr[0],
				tr[2], tr[3])
			if not cell[0]: continue
			var groups: Dictionary = out[tr[1]]
			if not groups.has(cell[1]):
				groups[cell[1]] = [{}, cell[1]]
			(groups[cell[1]][0] as Dictionary)[ri] = rid
	return out

static func _unique_dup_issue(rid: String, cn: String,
		value: Variant, other_rid: String) -> String:
	return "Row %s, %s: %s duplicates row %s (unique across rows)" \
		% [rid, cn, _unique_value_text(value), other_rid]

## Duplicate issues per row position for unique_rows columns,
## computed before validate()'s row loop so each issue lands
## with its row (and invalid ids stay in table order) without
## the loop re-keying every cell. {} when nothing duplicates.
func _unique_rows_dup_issues() -> Dictionary:
	var by_pos := {}
	var grouped := _unique_groups()
	for cn in grouped:
		for key in grouped[cn]:
			var members: Dictionary = grouped[cn][key][0]
			if members.size() < 2: continue
			var positions: Array = members.keys()
			for pos in positions:
				# Every row of the group is flagged, naming the
				# first other row, so invalid-only shows them all.
				var other_pos: int = int(positions[0]) \
					if int(positions[0]) != int(pos) \
					else int(positions[1])
				var issue := _unique_dup_issue(
					str(members[pos]), str(cn),
					grouped[cn][key][1],
					str(members[other_pos]))
				if not by_pos.has(pos):
					by_pos[pos] = []
				(by_pos[pos] as Array).append(issue)
	return by_pos

## [row position, issue] for each unique_rows duplicate a
## mutation created, judged against the _unique_groups()
## snapshot taken before it: a group that newly duplicates
## flags every member, a row joining a pre-existing pair
## flags only itself, and a pair the mutation left alone
## or fixed flags nobody — so merge/paste report the
## duplicates they land (like import) without re-reporting
## old ones on every unchanged re-merge.
func _unique_new_dup_issues(before: Dictionary) -> Array:
	var out: Array = []
	var after := _unique_groups()
	for cn in after:
		for key in after[cn]:
			var members: Dictionary = after[cn][key][0]
			if members.size() < 2: continue
			var before_members: Dictionary = {}
			if before.has(cn) and (before[cn] as Dictionary).has(key):
				before_members = before[cn][key][0]
			var positions: Array = members.keys()
			for pos in positions:
				if before_members.size() >= 2 \
						and before_members.has(pos):
					continue
				var other_pos: int = int(positions[0]) \
					if int(positions[0]) != int(pos) \
					else int(positions[1])
				out.append([int(pos), _unique_dup_issue(
					str(members[pos]), str(cn),
					after[cn][key][1],
					str(members[other_pos]))])
	return out

## Single-planned-value form of _unique_rows_plan_issue
## (set_cell, one-row bulk calls): "does any other row
## already hold this value" needs no owners Dictionary
## keyed by every row's value, and no [participates,
## value] Array per row — building both made one edit
## on a 4,000-row unique column cost ~64 ms, so an
## editor/balance loop editing cells one by one paid
## O(rows) dictionary inserts per keystroke. Exact
## typed cells compare inline; only a draft cell that
## could coerce to the planned value takes the
## _unique_rows_cell path, so draft semantics ("12"
## blocks 12, a missing cell's default blocks, a later
## same-id row still blocks, an absent planned id
## refuses nothing) are unchanged.
func _unique_rows_single_issue(col: Dictionary, cn: String,
		plan: Array, default_view: Variant,
		planned_id: String, planned_value: Variant) -> String:
	if _unique_empty(planned_value):
		return ""
	var kind := int(plan[0])
	var opts: Variant = plan[1]
	# Scalar kinds whose exact cell is simply a value of
	# the planned value's own type (string/int/bool/
	# color/vector2/vector3/stringname): compare inline.
	# Float (int cells convert), enum (options gate) and
	# the container/ref kinds keep their branches below.
	var scalar_exact := (kind >= 1 and kind <= 8
		and kind != 3 and kind != 5) or kind == 11
	var planned_type := typeof(planned_value)
	var default_hits := not _unique_empty(default_view) \
		and _values_equal(default_view, planned_value)
	var planned_seen := false
	var holder_id := ""
	var holder_found := false
	for r in rows:
		if not (r is Dictionary): continue
		if not planned_seen:
			var raw_id = r.get("id", "")
			if raw_id == planned_id or (not (raw_id is String
					or raw_id is StringName)
					and _name_text(raw_id) == planned_id):
				planned_seen = true
				if holder_found:
					break
				continue
		if holder_found:
			continue
		var vals = r.get("values")
		var hit := false
		if vals is Dictionary:
			if not (vals as Dictionary).has(cn):
				hit = default_hits
			else:
				var raw = (vals as Dictionary)[cn]
				if scalar_exact and typeof(raw) == planned_type:
					hit = _values_equal(raw, planned_value) if raw is String or raw is StringName else raw == planned_value
				elif kind == 3 and raw is float:
					hit = raw == planned_value
				elif kind == 3 and raw is int:
					# An int cell in a float column reads
					# as its float, rounding included.
					hit = float(raw) == planned_value
				elif kind == 5 and raw is String:
					# Enum: an exact option spelling is its own canonical
					# value, but a case/padding draft ("RARE", " rare ")
					# canonicalizes like every other draft — it would
					# otherwise escape here while validate() flags the pair
					# the edit created.
					if raw == planned_value and (
							(opts as Dictionary).is_empty()
							or (opts as Dictionary).has(raw)):
						hit = true
					elif not (opts as Dictionary).is_empty() \
							and (opts as Dictionary).has(raw):
						hit = false
					else:
						hit = _unique_draft_hits(r, cn,
							col, plan, default_view,
							planned_value)
				else:
					# Draft cell, or a container/ref kind
					# (a ref draft may strip or respell
					# its scheme into the planned value):
					# the shared cell reading decides.
					hit = _unique_draft_hits(r, cn, col,
						plan, default_view, planned_value)
		elif vals == null and not r.has("values"):
			hit = default_hits
		if hit:
			holder_id = _name_text(r.get("id", ""))
			holder_found = true
			if planned_seen:
				break
	if planned_seen and holder_found:
		return "Row %s, %s: %s duplicates row %s (unique across rows)" % [
			planned_id, cn, _unique_value_text(planned_value),
			holder_id]
	return ""

## Does this row's cell, read as _unique_rows_cell reads
## it, hold planned_value? The draft fallback of the
## single-value scan above.
func _unique_draft_hits(r: Dictionary, cn: String,
		col: Dictionary, plan: Array,
		default_view: Variant, planned_value: Variant) -> bool:
	var cell := _unique_rows_cell(r, cn, col, plan, default_view)
	return bool(cell[0]) and _values_equal(cell[1], planned_value)

## "" when writing the planned values into a unique_rows
## column creates no duplicate, else the refusal naming both
## rows. planned_ids/planned_values align; a planned row is
## the first row of its id (the row _lookup_row/_bulk_targets
## resolved), later same-id rows count as untouched. A
## duplicate refuses when a planned row takes part in it —
## planned vs planned or planned vs untouched; a pre-existing
## pair among untouched rows is validate()'s to flag and does
## not block an edit elsewhere. Callers check the flag first,
## so unmarked columns never pay this O(rows) scan.
## Owners index for one unique_rows column, built once
## and reused while nothing else mutates the table (see
## _unique_owners_cache). Keyed by the coerced value
## itself, like _unique_groups: within one column every
## coerced value shares a type, so Dictionary key
## equality is the semantic equality.
func _unique_owners(col: Dictionary, cn: String) -> Dictionary:
	var entry = _unique_owners_cache.get(cn)
	if entry is Dictionary \
			and is_same(entry.rows_ref, rows) \
			and int(entry.rows_size) == rows.size() \
			and entry.col_snapshot == col:
		return entry.owners
	var plan := _exact_plan(col)
	var default_view = _default_view(col)
	var owners := {}
	for ri in rows.size():
		var r = rows[ri]
		if not (r is Dictionary): continue
		var cell := _unique_rows_cell(r, cn, col, plan,
			default_view)
		if not cell[0]: continue
		if not owners.has(cell[1]): owners[cell[1]] = []
		(owners[cell[1]] as Array).append(
			[ri, _name_text(r.get("id", ""))])
	_unique_owners_cache[cn] = {"owners": owners,
		"rows_ref": rows, "rows_size": rows.size(),
		"col_snapshot": col.duplicate(true)}
	return owners

## Cached form of _unique_rows_single_issue for big
## tables: same refusal, same holder named (first other
## holder in row order; a later same-id row is an
## untouched holder, an absent planned id refuses
## nothing), answered from the owners index.
func _unique_rows_single_issue_cached(col: Dictionary,
		cn: String, planned_id: String,
		planned_value: Variant) -> String:
	if _unique_empty(planned_value):
		return ""
	if _lookup_row(planned_id).is_empty():
		return ""
	var planned_pos := -1
	var index_entry = _row_index.get(planned_id)
	if index_entry is Array and index_entry.size() >= 1:
		planned_pos = int(index_entry[0])
	var owners := _unique_owners(col, cn)
	for holder in owners.get(_unique_key_value(planned_value), []):
		if int(holder[0]) != planned_pos:
			return _unique_dup_issue(planned_id, cn,
				planned_value, str(holder[1]))
	return ""

## Move one row between owners groups after set_cell
## wrote it, when a valid index for the column exists.
## Holders stay in row order so the named holder is the
## scan's holder.
func _unique_owners_follow(col: Dictionary, cn: String,
		row_id: String, own: Array,
		new_value: Variant) -> void:
	var entry = _unique_owners_cache.get(cn)
	if not (entry is Dictionary) \
			or not is_same(entry.rows_ref, rows) \
			or int(entry.rows_size) != rows.size() \
			or entry.col_snapshot != col:
		return
	if _lookup_row(row_id).is_empty():
		_unique_owners_cache.erase(cn)
		return
	var pos := -1
	var index_entry = _row_index.get(row_id)
	if index_entry is Array and index_entry.size() >= 1:
		pos = int(index_entry[0])
	var owners: Dictionary = entry.owners
	if bool(own[0]) and owners.has(own[1]):
		var old_holders: Array = owners[own[1]]
		for i in old_holders.size():
			if int(old_holders[i][0]) == pos:
				old_holders.remove_at(i)
				break
		if old_holders.is_empty():
			owners.erase(own[1])
	if not _unique_empty(new_value):
		var new_key = _unique_key_value(new_value)
		if not owners.has(new_key):
			owners[new_key] = []
		var holders: Array = owners[new_key]
		var at := holders.size()
		for i in holders.size():
			if int(holders[i][0]) > pos:
				at = i
				break
		holders.insert(at, [pos, row_id])

func _unique_rows_plan_issue(col: Dictionary,
		planned_ids: Array, planned_values: Array) -> String:
	var cn := _name_text(col.get("name", ""))
	var plan := _exact_plan(col)
	var default_view = _default_view(col)
	if planned_ids.size() == 1:
		if rows.size() > _MISS_SCAN_LIMIT:
			return _unique_rows_single_issue_cached(col, cn,
				str(planned_ids[0]), planned_values[0])
		return _unique_rows_single_issue(col, cn, plan,
			default_view, str(planned_ids[0]),
			planned_values[0])
	var planned := {}
	for i in planned_ids.size():
		planned[str(planned_ids[i])] = planned_values[i]
	var applied := {}
	var owners := {}  # value -> [row id, was planned, value]
	for r in rows:
		if not (r is Dictionary): continue
		var rid := _name_text(r.get("id", ""))
		var is_planned: bool = planned.has(rid) \
			and not applied.has(rid)
		var participates := false
		var value: Variant
		if is_planned:
			applied[rid] = true
			value = _unique_key_value(planned[rid])
			participates = not _unique_empty(value)
		else:
			var cell := _unique_rows_cell(r, cn, col, plan,
				default_view)
			participates = bool(cell[0])
			value = cell[1]
		if not participates: continue
		if owners.has(value):
			var owner: Array = owners[value]
			if is_planned or bool(owner[1]):
				# Name the planned row first: it is the edit
				# being refused, whichever side scanned first.
				return "Row %s, %s: %s duplicates row %s (unique across rows)" % [
					rid if is_planned else str(owner[0]), cn,
					_unique_value_text(
						value if is_planned else owner[2]),
					str(owner[0]) if is_planned else rid]
			continue  # pre-existing untouched pair; first owner stays
		owners[value] = [rid, is_planned, value]
	return ""

## Bulk-action form of the check above: plan entries are
## [row Dictionary, new value] aligned with ids, as
## adjust_numeric/apply_formula build them. The result state
## is what is judged, so a targeted row keeping a value that
## duplicates another row refuses here even though set_cell
## would allow re-setting its own current value.
func _unique_rows_bulk_issue(col: Dictionary, ids: Array,
		plan: Array) -> String:
	if not _flag(col, "unique_rows"): return ""
	return _unique_rows_plan_issue(col, ids,
		plan.map(func(step): return step[1]))

## Sequential unique_rows gate for find_replace_cells, whose
## replacements land one cell at a time (a refused cell counts
## and the rest still apply): true when writing coerced into
## row creates no duplicate against the table as earlier
## replacements in the batch left it. Without it find &
## replace was a hole around set_cell's refusal. Re-setting
## the row's own current value is fine, as in set_cell.
## cache maps column name -> [owners, exact plan, default
## view], owners being value -> rows holding it, built lazily
## on the first replacement touching the column and updated
## on every accepted write; a refused write leaves it
## untouched, matching the table. Owners are row Dictionaries
## compared by identity: duplicate ids are distinct rows here,
## as find_replace already treats them.
func _find_replace_unique_ok(cache: Dictionary,
		col: Dictionary, cn: String, row: Dictionary,
		coerced: Variant) -> bool:
	if not cache.has(cn):
		var owners := {}
		var plan := _exact_plan(col)
		var default_view = _default_view(col)
		for r in rows:
			if not (r is Dictionary): continue
			var cell := _unique_rows_cell(r, cn, col, plan,
				default_view)
			if not cell[0]: continue
			if not owners.has(cell[1]): owners[cell[1]] = []
			(owners[cell[1]] as Array).append(r)
		cache[cn] = [owners, plan, default_view]
	var entry: Array = cache[cn]
	var owners: Dictionary = entry[0]
	coerced = _unique_key_value(coerced)
	var old := _unique_rows_cell(row, cn, col, entry[1], entry[2])
	var new_empty := _unique_empty(coerced)
	if new_empty and not old[0]: return true
	if not new_empty and old[0] \
			and _values_equal(old[1], coerced):
		return true
	if not new_empty and owners.has(coerced):
		for owner in owners[coerced]:
			if not is_same(owner, row): return false
	if old[0] and owners.has(old[1]):
		var old_owners: Array = owners[old[1]]
		for i in old_owners.size():
			if is_same(old_owners[i], row):
				old_owners.remove_at(i)
				break
		if old_owners.is_empty(): owners.erase(old[1])
	if not new_empty:
		if not owners.has(coerced): owners[coerced] = []
		(owners[coerced] as Array).append(row)
	return true

## Single-cell validation beyond type coercion. "" = ok.
## ctx (internal) caches compiled patterns / ref id sets across a
## validate() pass so big tables don't recompile/reload per cell.
static func cell_issue(col: Dictionary, v: Variant, ctx: Variant = null) -> String:
	var type := _name_text(col.get("type","string"))
	if type == "array":
		var schema_issue := _column_schema_issue(col)
		if schema_issue != "": return schema_issue
		if _flag(col,"required") and _is_empty_value(v): return "required value is empty"
		if not (v is Array): return "not an array"
		# Corrupt (non-numeric) limits are validate()'s to report; never
		# let int() on them script-error here.
		if _is_int_setting(col.get("min_items")) and int(col["min_items"]) >= 0 \
				and v.size() < int(col["min_items"]):
			return "has %d items, below min_items %s" % [v.size(), col["min_items"]]
		if _is_int_setting(col.get("max_items")) and int(col["max_items"]) >= 0 \
				and v.size() > int(col["max_items"]):
			return "has %d items, above max_items %s" % [v.size(), col["max_items"]]
		# validate() pre-builds element columns per column name
		# in ctx; building one per cell was a Dictionary alloc
		# plus constraint copies for every array cell in the table.
		var ecol: Dictionary
		var cached_ecol = null
		if ctx is Dictionary and (ctx as Dictionary).has("ecol_by_name") \
				and (ctx["ecol_by_name"] as Dictionary).has(_name_text(col.get("name", ""))):
			cached_ecol = ctx["ecol_by_name"][_name_text(col.get("name", ""))]
		# The cache is keyed by column name, and an element column
		# shares its parent's name: recursing into a nested
		# array(array(...)) cell, the inner element column would
		# hit the OUTER ecol again and check scalars against it
		# ("element 0: not an array" on clean data). A struct
		# array field named like a top column collides the same
		# way. Reuse the cache only when it really is THIS
		# column's element column: element type (and inner type
		# for a nested element) match, and enum options / ref
		# target agree.
		if cached_ecol is Dictionary \
				and _name_text((cached_ecol as Dictionary).get("type", "")) == element_type_of(col) \
				and (element_type_of(col) != "array" \
					or _name_text((cached_ecol as Dictionary).get("element_type", "")) == inner_type_of(col)) \
				and (cached_ecol as Dictionary).get("options", []) == col.get("options", []) \
				and _name_text((cached_ecol as Dictionary).get("ref_table", "")) == _name_text(col.get("ref_table", "")):
			ecol = cached_ecol
		else:
			ecol = element_column(col)
		var unique := _flag(col, "unique")
		var seen := {}
		var strip_elems: bool = unique \
			and element_type_of(col) in ["ref", "texture", "scene", "resource"]
		for i in v.size():
			var issue := cell_issue(ecol, v[i], ctx)
			if issue != "": return "element %d: %s" % [i, issue]
			if unique:
				var elem = v[i]
				if element_type_of(col) in ["array", "struct"]:
					# Semantic duplicates: [[" iron "]] is [["iron"]]
					# twice, a struct missing a field is the struct
					# with that field at its default.
					var eres := coerce(elem, ecol)
					if eres.ok: elem = eres.value
				if elem is String and strip_elems:
					# Validation/resolve strip these, so ["iron",
					# " iron "] is one ref twice, not two elements.
					elem = (elem as String).strip_edges()
				var key := _semantic_key(elem)
				if seen.has(key): return "duplicate element: " + value_to_text(v[i])
				seen[key] = true
		return ""
	if _flag(col,"required") and (v == null or ((v is String or v is StringName) and str(v).strip_edges().is_empty())
			or (type in ["struct", "curve", "gradient"] and _is_empty_value(v))):
		return "required value is empty"
	if type in ["random_range", "struct", "curve", "gradient"]:
		# Shape is coerce's rules; a draft in any accepted form
		# (Vector2 / "1..5", a struct missing a field, unsorted
		# curve points) is as valid here as a draft "12" is in an
		# int column. Required-empty was checked above (an empty
		# struct / cleared curve or gradient counts).
		var schema_issue := _column_schema_issue(col)
		if schema_issue != "": return schema_issue
		var rres := coerce(v, col)
		if not rres.ok: return str(rres.error)
		if type == "struct":
			# Field rules coerce cannot see: a ref field's
			# ids must exist in its ref_table, like a
			# ref column's (nested struct fields recurse).
			for f in _clean_struct_fields(struct_fields_of(col)):
				var fissue := cell_issue(_field_column(f),
					(rres.value as Dictionary).get(str(f["name"])), ctx)
				if fissue != "":
					return "field %s: %s" % [str(f["name"]), fissue]
		return ""
	if (v is float and (is_nan(v) or is_inf(v))): return "not a finite number"
	if v is Color and not (is_finite(v.r) and is_finite(v.g) and is_finite(v.b) and is_finite(v.a)): return "not a finite color"
	if v is Vector2 and not (is_finite(v.x) and is_finite(v.y)): return "not a finite vector"
	if v is Vector3 and not (is_finite(v.x) and is_finite(v.y) and is_finite(v.z)): return "not a finite vector"
	if (v is int or v is float):
		# Explicit min/max, no ["min","max"] array literal and no
		# _bound_value result Dictionary per cell :
		# validate() calls this for every numeric cell of a
		# bounded column. A text bound is parsed per column, not
		# per cell: cache it in ctx like the compiled patterns.
		if col.has("min"):
			var raw_min = col["min"]
			var min_value: Variant
			if raw_min is int or (raw_min is float and is_finite(raw_min)):
				min_value = raw_min
			else:
				var bmin: Dictionary
				if raw_min is String and ctx is Dictionary:
					var bkey := "bound:" + str(raw_min)
					if (ctx as Dictionary).has(bkey):
						bmin = ctx[bkey]
					else:
						bmin = _bound_value(raw_min)
						ctx[bkey] = bmin
				else:
					bmin = _bound_value(raw_min)
				if not bmin.ok: return "column min is not a finite number: %s" % _bounded_text(raw_min)
				min_value = bmin.value
			if _compare_numeric(v, min_value) < 0:
				return "%s below min %s" % [v, _bounded_text(raw_min)]
		if col.has("max"):
			var raw_max = col["max"]
			var max_value: Variant
			if raw_max is int or (raw_max is float and is_finite(raw_max)):
				max_value = raw_max
			else:
				var bmax: Dictionary
				if raw_max is String and ctx is Dictionary:
					var bkey2 := "bound:" + str(raw_max)
					if (ctx as Dictionary).has(bkey2):
						bmax = ctx[bkey2]
					else:
						bmax = _bound_value(raw_max)
						ctx[bkey2] = bmax
				else:
					bmax = _bound_value(raw_max)
				if not bmax.ok: return "column max is not a finite number: %s" % _bounded_text(raw_max)
				max_value = bmax.value
			if _compare_numeric(v, max_value) > 0:
				return "%s above max %s" % [v, _bounded_text(raw_max)]
	if v is String or v is StringName:
		var text := str(v)
		if _is_int_setting(col.get("max_length")) and int(col["max_length"]) >= 0 \
				and text.length() > int(col["max_length"]): return "longer than max_length %s" % col["max_length"]
		# Empty optional string = not filled yet; pattern applies to values.
		# Type check before str(): a cyclic pattern stringified
		# with an engine ERROR before the invalid-pattern return.
		if text != "" and col.has("pattern") and not (
				(col["pattern"] is String or col["pattern"] is StringName)
				and str(col["pattern"]) == ""):
			# A non-text pattern (hand-edited 5 / ["x"]) would otherwise be
			# str()'d into a working regex ("5", "[\"x\"]" as a character
			# class), so set_cell would accept values against a schema
			# validate() itself flags as not a string.
			if not (col["pattern"] is String or col["pattern"] is StringName):
				return "column pattern is invalid"
			var pat := str(col["pattern"])
			var re: RegEx = null
			if ctx is Dictionary and (ctx as Dictionary).has("re:" + pat):
				re = ctx["re:" + pat]
			else:
				re = RegEx.new()
				# show_error=false: an invalid pattern is reported
				# as an issue below; compile() also printing an
				# engine ERROR made a handled data problem look
				# like an addon crash in the debugger/output.
				if re.compile(pat, false) != OK: re = null
				if ctx is Dictionary: ctx["re:" + pat] = re
			if re == null: return "column pattern is invalid"
			# pat, not col["pattern"]: a non-string pattern (an
			# Array) as the % argument is read as the argument
			# list and script-errors, aborting into "" (ok).
			if not re.search(text): return "does not match pattern %s" % _bounded_text(pat)
	if type == "ref" and v is String and v.strip_edges() != "":
		var ref_path := ref_table_of(col)
		if ref_path != "":
			var entry: Dictionary
			if ctx is Dictionary and (ctx as Dictionary).has("ref:" + ref_path):
				entry = ctx["ref:" + ref_path]
			else:
				entry = {"ids": {}, "error": ""}
				if not _ref_table_exists(ref_path):
					entry["error"] = "ref table not found: " + ref_path
				else:
					var target := _load_table_path(ref_path)
					if target == null:
						entry["error"] = "ref table is not a Datum table: " + ref_path
					else:
						# Ids are case-insensitive keys, so a ref
						# cell spelling the target id in another
						# case ("SWORD" for row "sword", as a
						# spreadsheet round-trip produces) names
						# that row, like merge/composite read it.
						for rid in target.row_ids():
							entry["ids"][DatumText._identity_key(str(rid))] = true
				if ctx is Dictionary: ctx["ref:" + ref_path] = entry
			if str(entry["error"]) != "": return str(entry["error"])
			if not (entry["ids"] as Dictionary).has(DatumText._identity_key(v.strip_edges())):
				return "no row '%s' in %s" % [_bounded_text(v.strip_edges()), _bounded_text(ref_path)]
	if type in RESOURCE_EXTS and v is String and v.strip_edges() != "":
		var path: String = v.strip_edges()
		# uid:// is Godot's other spelling of a res:// file (the
		# picker writes res://, code/hand edits may paste a uid);
		# resource_value already loaded it, validation refused it.
		# Scheme case/short forms ("RES://…", "res:/…") count too,
		# as they do for runtime table paths.
		var npath := _normalize_resource_path(path)
		if not (npath.begins_with("res://") or npath.begins_with("user://") \
				or npath.begins_with("uid://")):
			return "resource path must start with res:// : " + _bounded_text(path)
		if npath.begins_with("uid://") and not _resource_exists(path):
			return "resource not found: " + _bounded_text(path)
		var ext: String = _resolved_resource_path(path).get_extension().to_lower()
		if not (RESOURCE_EXTS[type] as Array).has(ext): return "wrong file type for %s cell: .%s" % [type, ext]
		# Extension alone lies: a Datum .tres is not a texture just
		# because texture cells allow .tres (saved Texture2D resources).
		# Cache check before exists()/load(): a validate pass over a
		# table whose rows share one icon paid both per row.
		var cache_key := "res:" + type + ":" + path
		if ctx is Dictionary and (ctx as Dictionary).has(cache_key):
			return str(ctx[cache_key])
		if not _resource_exists(path):
			if ctx is Dictionary: ctx[cache_key] = "resource not found: " + _bounded_text(path)
			return "resource not found: " + _bounded_text(path)
		var issue := ""
		var loaded := load(_normalize_resource_path(path)) as Resource
		if loaded == null: issue = "resource could not be loaded: " + _bounded_text(path)
		elif type == "texture" and not (loaded is Texture2D):
			issue = "not a texture: " + _bounded_text(path)
		elif type == "scene" and not (loaded is PackedScene):
			issue = "not a scene: " + _bounded_text(path)
		if ctx is Dictionary: ctx[cache_key] = issue
		return issue
	return ""

## type may be a plain type, "array" (+ element_type), or a spec string:
## "int[]", "array(int)", "enum(common|rare)", "array(enum(common|rare))",
## "array(array(int))" / "int[][]" (nested, one extra level),
## "struct(hp:int,tags:array(string),power:curve,inner:struct(mp:int))",
## "array(struct(hp:int))", "curve",
## "gradient". inner_type/fields/display_name are appended last so
## existing positional calls keep their meaning (unique_rows/
## category before them, stored only when set); existing rows
## filled with a
## non-empty type default duplicate as drafts for validate() to
## flag, never a refusal here. The schema shape itself is
## judged like change_column_type() judges it: an enum with
## no options, options on a non-enum column, and a misplaced
## element_type/ref_table are refused by name instead of
## creating a column validate() immediately flags (or
## silently dropping the argument). A ref column with no
## ref_table yet stays legal — a draft target, like the
## editor's blank Ref table field. Importers bypass this
## through _add_column: a file's enum with no options
## imports with an issue and its data kept.
func add_column(col_name: String, type: String = "string", required: bool = false, options: Array = [], element_type: String = "string", ref_table: String = "", unique_rows: bool = false, category: String = "", inner_type: String = "", fields: Array = [], display_name: String = "") -> String:
	return _add_column(col_name, type, required, options,
		element_type, ref_table, unique_rows, category,
		inner_type, fields, display_name, false, true)

## add_column with the duplicate scan optionally skipped:
## bulk importers (from_csv/from_json/XLSX grid) build a
## fresh table column by column and keep their own
## lower-cased name set, so the scan here — O(columns) with
## two to_lower() allocations per existing column, paid per
## added column — made a 4,000-column import quadratic
## (~40 s shared VM; XLSX capped import at 1,024 columns
## for this, CSV/JSON had no cap). Callers pass
## skip_dup_scan only when their set proves the name is
## new; a known duplicate still routes through the scan so
## the refusal and its precedence are unchanged.
func _add_column(col_name: String, type: String = "string", required: bool = false, options: Array = [], element_type: String = "string", ref_table: String = "", unique_rows: bool = false, category: String = "", inner_type: String = "", fields: Array = [], display_name: String = "", skip_dup_scan: bool = false, strict_shape: bool = false) -> String:
	if col_name.strip_edges().is_empty(): return "Column name is empty"
	if not col_name.is_valid_identifier(): return "Column name must be a valid identifier: " + col_name
	if DatumText._identity_key(col_name) == "id": return "Column '%s' conflicts with the row id; pick another name" % col_name
	if not skip_dup_scan:
		var lower_name := DatumText._identity_key(col_name)
		for c in columns:
			if c is Dictionary and DatumText._identity_key(_name_text(c.get("name",""))) == lower_name:
				return "Column already exists: " + col_name
	if not (options is Array): return "Column options must be an array"
	if display_name.strip_edges().contains("\n") \
			or display_name.strip_edges().contains("\r"):
		return "Column %s: display_name must be one line: %s" \
			% [col_name, _bounded_text(display_name)]
	var spec := parse_type_spec(type)
	type = str(spec.type)
	element_type = element_type.strip_edges().to_lower()
	# An explicit element_type wins over the spec, like
	# options/ref_table/inner_type/fields below and change_column_type's
	# element_type: the spec would otherwise override it, so
	# add_column("tags", "array(int)", ..., "bool") would silently build
	# array(int). The default "string" (and "") cannot be told from an
	# explicit "string", so only a non-default argument overrides.
	if spec.has("element_type") and element_type in ["", "string"]:
		element_type = str(spec.element_type)
	if options.is_empty() and spec.has("options"): options = spec.options
	if ref_table.is_empty() and spec.has("ref_table"): ref_table = str(spec.ref_table)
	inner_type = inner_type.strip_edges().to_lower()
	if inner_type.is_empty() and spec.has("inner_type"):
		inner_type = str(spec.inner_type)
	if fields.is_empty() and spec.has("fields"): fields = spec.fields
	if not TYPES.has(type): return "Unknown type: " + _bounded_text(type)
	if type == "array" and not ELEMENT_TYPES.has(element_type):
		if element_type in ["curve", "gradient"]:
			return "%s cannot be an array element (curve/gradient cells stand alone, or live as a struct field)" % element_type
		return "Unknown element type: " + _bounded_text(element_type)
	var structish := type == "struct" \
		or (type == "array" and element_type == "struct")
	var clean_fields: Array = []
	if structish:
		var fields_issue := _struct_fields_issue(fields)
		if fields_issue != "": return fields_issue
		clean_fields = _clean_struct_fields(fields)
	elif not fields.is_empty():
		return "fields only apply to struct columns, not %s" % type
	if type == "array" and element_type == "array":
		if inner_type.is_empty():
			return "nested array needs inner_type (a scalar element type, e.g. array(array(int)))"
		if not _is_scalar_element_type(inner_type):
			return "Unknown inner type: %s (nested arrays are one level only; inner_type must be a scalar element type)" % _bounded_text(inner_type)
	elif not inner_type.is_empty():
		return "inner_type only applies to array(array(...)) columns, not %s" % type
	if strict_shape:
		# Public creation only (see add_column): importers
		# preserve a file's broken shape with an issue.
		var enumish := type == "enum" \
			or (type == "array" and element_type == "enum") \
			or (type == "array" and element_type == "array"
				and inner_type == "enum")
		if enumish and options.is_empty():
			return "Column %s: enum needs options; pass options or a spec like enum(common|rare)" % col_name
		if not enumish and not options.is_empty():
			return "options only apply to enum columns, not %s" % type
		if type != "array" and element_type not in ["", "string"]:
			return "element_type only applies to array columns, not %s" % type
		var refish := type == "ref" \
			or (type == "array" and element_type == "ref") \
			or (type == "array" and element_type == "array"
				and inner_type == "ref")
		if not refish and not ref_table.strip_edges().is_empty():
			return "ref_table only applies to ref columns, not %s" % type
	if type == "enum" or (type == "array" and element_type == "enum") \
			or (type == "array" and element_type == "array"
				and inner_type == "enum"):
		# Options are strings; [1,2] would otherwise create a column whose
		# own default could never be stored. Copy so the caller's array
		# cannot mutate the schema afterwards.
		var clean_opts := []
		var seen_opts := {}
		for o in options:
			if not (o is String or o is StringName):
				return "Enum option is not a string: " + _bounded_text(o)
			if str(o).strip_edges().is_empty():
				return "Enum option is empty (enum() / a blank option between | is not a choice; name every option)"
			if seen_opts.has(DatumText._decomposed(str(o))): return "Duplicate enum option: " + _bounded_text(o)
			seen_opts[DatumText._decomposed(str(o))] = true
			clean_opts.append(str(o))
		options = clean_opts
	else:
		options = _deep_copy(options)
	var col := {"name":col_name,"type":type,"required":required,"options":options}
	if type == "array": col["element_type"] = element_type
	if type == "array" and element_type == "array":
		col["inner_type"] = inner_type
	if structish: col["fields"] = clean_fields
	col["default"] = _column_default(col)
	if type == "ref" or (type == "array" and element_type == "ref") \
			or (type == "array" and element_type == "array"
				and inner_type == "ref"):
		col["ref_table"] = ref_table.strip_edges()
	if unique_rows: col["unique_rows"] = true
	if not category.strip_edges().is_empty():
		col["category"] = category.strip_edges()
	if not display_name.strip_edges().is_empty():
		col["display_name"] = display_name.strip_edges()
	columns.append(col)
	for r in rows:
		# Corrupt values left untouched (validate flags the
		# row; the new column reads as its default there),
		# like rename_column/remove_column skip such rows.
		if r is Dictionary and not _values_corrupt(r):
			if not (r.get("values") is Dictionary): r["values"] = {}
			# Keep a stale value under this name (hand-edited .tres,
			# re-added column) instead of silently overwriting it;
			# validate() flags it if it does not fit the new type.
			if not (r["values"] as Dictionary).has(col_name):
				# Fresh container per row: a shared struct/curve
				# default Dictionary would alias every row.
				(r["values"] as Dictionary)[col_name] = _column_default(col)
	emit_changed(); return ""

## "array(enum(common|rare))" -> {type, element_type, options}; "int[]" too.
## Type keywords are case-insensitive ("Int", "ARRAY(Int)"); enum options
## and ref paths keep their case.
## Nesting past a few levels is never a real spec (the deepest
## legit form is array(enum(...)) / array(ref(...))); an
## uncapped recursion on "array(array(array(...)))" or
## "int[][][]..." stack-overflowed with megabytes of SCRIPT
## ERROR backtrace. Past the cap the remainder reads as one
## unknown type name, which add_column then refuses bounded.
static func parse_type_spec(spec: String) -> Dictionary:
	return _parse_type_spec(spec, 0)

## Wrap a parsed inner spec as an array element: a second array
## level becomes element_type="array" + inner_type (a third level
## lands inner_type="array", which add_column refuses by name);
## options/ref_table/fields ride up from the innermost spec.
static func _spec_wrap_array(inner: Dictionary) -> Dictionary:
	var out := {"type": "array"}
	if str(inner.type) == "array":
		out["element_type"] = "array"
		out["inner_type"] = str(inner.get("element_type", "string"))
	else:
		out["element_type"] = str(inner.type)
	if inner.has("options"): out["options"] = inner.options
	if inner.has("ref_table"): out["ref_table"] = inner.ref_table
	if inner.has("fields"): out["fields"] = inner.fields
	return out

## Split on commas at parenthesis depth 0 (struct field lists,
## where an enum field's options may carry encoded commas).
static func _spec_split_top(text: String) -> Array:
	var parts: Array = []
	var depth := 0
	var start := 0
	for i in text.length():
		if text[i] == "(": depth += 1
		elif text[i] == ")": depth -= 1
		elif text[i] == "," and depth == 0:
			parts.append(text.substr(start, i - start))
			start = i + 1
	parts.append(text.substr(start))
	return parts

static func _parse_type_spec(spec: String, depth: int) -> Dictionary:
	spec = spec.strip_edges()
	var lower := spec.to_lower()
	if depth >= 8: return {"type": lower}
	if spec.ends_with("[]"):
		return _spec_wrap_array(
			_parse_type_spec(spec.substr(0, spec.length() - 2), depth + 1))
	if lower.begins_with("array(") and spec.ends_with(")"):
		return _spec_wrap_array(
			_parse_type_spec(spec.substr(6, spec.length() - 7), depth + 1))
	if lower.begins_with("struct(") and spec.ends_with(")"):
		var inside := spec.substr(7, spec.length() - 8).strip_edges()
		var fields: Array = []
		if not inside.is_empty():
			for part in _spec_split_top(inside):
				var piece := str(part).strip_edges()
				var colon := piece.find(":")
				if colon < 0:
					fields.append({"name": piece, "type": ""})
					continue
				var fspec := _parse_type_spec(
					piece.substr(colon + 1), depth + 1)
				var field := {"name": piece.substr(0, colon).strip_edges(),
					"type": str(fspec.type)}
				# The sub-spec's facts ride onto the field:
				# array(string/enum/ref) element + options/
				# ref_table, nested struct fields, and the
				# deeper forms (array(array(int))) as
				# element_type/inner_type for the schema check
				# to refuse by name.
				for k in ["options", "element_type", "inner_type",
						"ref_table", "fields"]:
					if fspec.has(k): field[k] = fspec[k]
				fields.append(field)
		return {"type": "struct", "fields": fields}
	if lower.begins_with("enum(") and spec.ends_with(")"):
		return {"type":"enum","options":Array(spec.substr(5, spec.length() - 6).split("|")).map(func(o): return _spec_decode(str(o)))}
	if lower.begins_with("ref(") and spec.ends_with(")"):
		return {"type":"ref","ref_table":_spec_decode(spec.substr(4, spec.length() - 5).strip_edges())}
	return {"type":lower}

## Inverse of parse_type_spec, for the CSV header. Enum options ride along so
## they survive a round-trip (older exports wrote a bare "enum", still read).
## Enum options may contain | ) , : — percent-escape them in CSV headers.
static func _spec_encode(s: String) -> String:
	return s.replace("%","%25").replace("|","%7C").replace(")","%29").replace("(","%28") \
		.replace(",","%2C").replace(":","%3A").replace("\n","%0A").replace("\r","%0D").replace('"',"%22") \
		.replace("\t","%09")

static func _spec_decode(s: String) -> String:
	var out := ""; var i := 0
	while i < s.length():
		if s[i] == "%" and i + 2 < s.length() and s.substr(i+1,2).is_valid_hex_number():
			out += char(s.substr(i+1,2).hex_to_int()); i += 3
		else:
			out += s[i]; i += 1
	return out

static func type_spec(col: Dictionary) -> String:
	var type := _name_text(col.get("type","string"))
	if type == "enum":
		# Non-array options (hand-edited schema; validate flags
		# them) script-errored the typed assignment and aborted
		# to_csv's header into a bare "name:".
		var opts: Array = col.get("options",[]) if col.get("options",[]) is Array else []
		return "enum(%s)" % "|".join(opts.map(func(o): return _spec_encode(_name_text(o)))) if not opts.is_empty() else "enum"
	if type == "struct":
		var fields := struct_fields_of(col)
		if _struct_fields_issue(fields) != "": return "struct"
		var parts: Array = []
		for f in _clean_struct_fields(fields):
			parts.append("%s:%s" % [f["name"], type_spec(_field_column(f))])
		return "struct(%s)" % ",".join(parts)
	if type == "array":
		return "array(%s)" % type_spec(element_column(col))
	if type == "ref":
		var rp := ref_table_of(col)
		# Only escape what would break header parsing; res:// stays readable.
		var enc := rp.replace("%","%25").replace(")","%29").replace(",","%2C") \
			.replace("\n","%0A").replace("\r","%0D").replace('"',"%22").replace("\t","%09")
		return "ref(%s)" % enc if rp != "" else "ref"
	return type

func rename_column(old_name: String, new_name: String) -> String:
	new_name = new_name.strip_edges()
	if new_name.is_empty() or not new_name.is_valid_identifier():
		return "Column name must be a valid identifier: " + new_name
	if not has_column(old_name): return "No such column: " + old_name
	var definitions := 0
	for c in columns:
		if c is Dictionary and _name_text(c.get("name", "")) == old_name:
			definitions += 1
	if definitions > 1:
		# Renaming moved every definition to the new name, so
		# the schema stayed ambiguous under a fresh label;
		# change_column_type already refuses this. remove_column
		# remains the cleanup action for duplicate definitions.
		return "Column %s is defined %d times; fix the duplicate definition first" \
			% [old_name, definitions]
	if DatumText._identity_key(new_name) == "id": return "Column '%s' conflicts with the row id; pick another name" % new_name
	if new_name == old_name: return ""  # no-op; the value move below
	# (vals[new] = vals[old]; erase(old)) would wipe every cell
	if new_name != old_name:
		for c in columns:
			# Skip the column itself so a case-only rename works.
			if c is Dictionary and _name_text(c.get("name","")) != old_name \
					and DatumText._identity_key(_name_text(c.get("name",""))) == DatumText._identity_key(new_name):
				return "Column already exists: " + new_name
		# A stale value under the new name is data, not ours to overwrite.
		for r in rows:
			if r is Dictionary and r.get("values") is Dictionary and (r["values"] as Dictionary).has(new_name):
				return "Rows already hold a value named '%s'; remove it first" % new_name
	for c in columns:
		if c is Dictionary and _name_text(c.get("name","")) == old_name: c["name"] = new_name
	for r in rows:
		if not (r is Dictionary) or not (r.get("values") is Dictionary): continue
		var vals: Dictionary = r["values"]
		if vals.has(old_name):
			vals[new_name] = vals[old_name]; vals.erase(old_name)
	# Conditional-format rules live in the file now; a rename
	# that left them pointing at the old name would silently
	# stop every tint for this column.
	var rules = editor_meta.get("cond_rules", [])
	if rules is Array:
		for rule in rules:
			if rule is Dictionary and _name_text((rule as Dictionary).get("column", "")) == old_name:
				(rule as Dictionary)["column"] = new_name
	emit_changed(); return ""

## Change a column's type in place, converting every stored cell and the
## default: the schema fix delete-and-recreate would otherwise force (int
## damage that should be float, string rarity that should be enum, scalar
## tag that should be array). new_type is a plain type or a spec like
## add_column's ("int[]", "enum(common|rare)",
## "array(ref(res://data/items.tres))"). options / element_type / ref_table
## are null to keep what the spec or the current column already says (enum
## options and a ref target survive a retype that still needs them), or an
## explicit value to replace them; an explicit value the new type cannot
## use, an enum left with no options, and a ref left with no ref_table are
## refused by name.
##
## Plan-then-apply, all-or-nothing: a cell that cannot convert
## without losing data refuses the whole change and is named in
## issues (float 1.5 to int, an int float cannot spell exactly,
## 2 to bool, Vector3 with z != 0 to vector2, a multi-element
## array to a scalar, text that is not in the new enum options,
## a path/id the new ref/texture rules reject, a conversion
## that would create a unique/unique_rows duplicate). Nothing
## is silently dropped: constraints the new type cannot use
## (min on a string, pattern on an int, item rules/unique off
## an array, enum options off an enum) are listed in
## dropped_constraints; required/unique_rows and every
## constraint that still applies are preserved and re-checked
## on the converted values. An empty cell (blank text, null,
## []) is "not filled yet" and becomes the new type's default,
## as does an empty default; a missing cell keeps reading as
## the converted default, so its effective value does not move.
## A scalar wraps as a one-element array (no splitting: "a;b"
## becomes ["a;b"]); a one-element array unwraps. Draft cells
## convert as the value they mean under the old type ("12" in
## an int column becomes "12" text, not a refusal); a draft
## that does not fit the old type at all converts from its raw
## stored form when that fits the new type ("abc" in an int
## column rescues to string), and a column whose current type
## is unknown (hand-edited "Int") can be rescued the same way,
## landing only if every cell is clean under the new type.
## A cell already invalid under the old rules (below min, a
## pre-existing unique duplicate) may stay invalid under the
## new ones — counted in preserved_invalid_cells, still
## validate()'s to flag — but a clean cell may not become
## invalid. Corrupt rows (values not an object) are left
## untouched and listed in excluded, like
## rename_row_everywhere: ok=false with error="" and no issues
## can mean converted-with-exclusions, so check
## converted_cells/issues, not ok alone. Regenerate any typed
## row class afterwards; other tables' ref columns are not
## affected (they point at row ids, not this column).
## Returns {ok, error, column, old_type, new_type,
## converted_cells, missing_cells, dropped_constraints,
## preserved_invalid_cells, excluded, issues, issue_count};
## types are type_spec text. issues is capped at 100 entries,
## issue_count is the true total.
## inner_type / fields follow the same null-keeps rule as
## options/element_type/ref_table (spec first, then the current
## column's, when the new type still uses them).
func change_column_type(col_name: String, new_type: String,
		options: Variant = null, element_type: Variant = null,
		ref_table: Variant = null, inner_type: Variant = null,
		fields: Variant = null) -> Dictionary:
	var out := {"ok": false, "error": "", "column": col_name,
		"old_type": "", "new_type": new_type.strip_edges(),
		"converted_cells": 0, "missing_cells": 0,
		"dropped_constraints": [], "preserved_invalid_cells": 0,
		"excluded": [], "issues": [], "issue_count": 0}
	# Live, not get_column's copy: the apply step clears and
	# refills this Dictionary in place so the schema (and any
	# holder of it) sees the new type. Planning only reads it.
	var col := _live_column(col_name)
	if col.is_empty():
		return _retype_refuse(out, "No such column: " + col_name)
	out["old_type"] = type_spec(col)
	var definitions := 0
	for c in columns:
		if c is Dictionary \
				and _name_text(c.get("name", "")) == col_name:
			definitions += 1
	if definitions > 1:
		# Readers resolve the first definition; retyping only it
		# would leave the second definition claiming the old
		# type, so the schema stays ambiguous either way.
		return _retype_refuse(out,
			"Column %s is defined %d times; fix the duplicate definition first"
			% [col_name, definitions])
	var spec := parse_type_spec(new_type)
	var type := str(spec.type)
	if not TYPES.has(type):
		return _retype_refuse(out,
			"Unknown type: " + _bounded_text(type))
	var old_type := _name_text(col.get("type", ""))
	var old_is_array := old_type == "array"
	var old_known := TYPES.has(old_type) \
		and _column_schema_issue(col) == ""
	# --- resolve element_type / options / ref_table ---
	if element_type != null \
			and not (element_type is String
				or element_type is StringName):
		return _retype_refuse(out,
			"element_type must be a string: "
			+ _bounded_text(element_type))
	if element_type != null and type != "array":
		return _retype_refuse(out,
			"element_type only applies to array columns, not %s"
			% type)
	var elem := "string"
	if type == "array":
		if element_type != null:
			elem = str(element_type).strip_edges().to_lower()
		elif spec.has("element_type"):
			elem = str(spec.element_type)
		elif old_is_array:
			elem = element_type_of(col)
		if not ELEMENT_TYPES.has(elem):
			return _retype_refuse(out,
				"Unknown element type: " + _bounded_text(elem)
				+ " (pass element_type to set it)")
	# --- resolve inner_type / fields (nested array / struct) ---
	if inner_type != null and not (inner_type is String
			or inner_type is StringName):
		return _retype_refuse(out,
			"inner_type must be a string: " + _bounded_text(inner_type))
	var nested := type == "array" and elem == "array"
	if inner_type != null and not nested:
		return _retype_refuse(out,
			"inner_type only applies to array(array(...)) columns, not %s" % type)
	var inner := ""
	if nested:
		if inner_type != null:
			inner = str(inner_type).strip_edges().to_lower()
		elif spec.has("inner_type"):
			inner = str(spec.inner_type)
		elif old_is_array and element_type_of(col) == "array":
			inner = inner_type_of(col)
		if inner.is_empty():
			return _retype_refuse(out,
				"Column %s: nested array needs inner_type; pass inner_type or a spec like array(array(int))" % col_name)
		if not _is_scalar_element_type(inner):
			return _retype_refuse(out,
				"Unknown inner type: %s (nested arrays are one level only; inner_type must be a scalar element type)" % _bounded_text(inner))
	if fields != null and not (fields is Array):
		return _retype_refuse(out,
			"fields must be an array: " + _bounded_text(fields))
	var structish := type == "struct" \
		or (type == "array" and elem == "struct")
	if fields != null and not structish:
		return _retype_refuse(out,
			"fields only apply to struct columns, not %s" % type)
	var new_fields: Array = []
	if structish:
		var raw_fields: Variant = null
		if fields != null:
			raw_fields = fields
		elif spec.has("fields"):
			raw_fields = spec.fields
		elif old_type == "struct" or (old_is_array
				and element_type_of(col) == "struct"):
			raw_fields = col.get("fields", [])
		var fields_issue := _struct_fields_issue(
			raw_fields if raw_fields != null else [])
		if fields_issue != "":
			return _retype_refuse(out,
				"Column %s: %s; pass fields or a spec like struct(hp:int,mp:int)" % [col_name, fields_issue])
		new_fields = _clean_struct_fields(raw_fields)
	var value_type := inner if nested else (elem if type == "array" else type)
	var enumish := value_type == "enum"
	var refish := value_type == "ref"
	var old_value_type := old_type
	if old_is_array:
		old_value_type = inner_type_of(col) \
			if element_type_of(col) == "array" \
			else element_type_of(col)
	if options != null and not (options is Array):
		return _retype_refuse(out,
			"Column options must be an array: "
			+ _bounded_text(options))
	if options != null and not enumish:
		return _retype_refuse(out,
			"options only apply to enum columns, not %s"
			% type_spec({"name": col_name, "type": type,
				"element_type": elem, "inner_type": inner,
				"fields": new_fields}))
	var new_options: Array = []
	if enumish:
		var raw_options: Variant = null
		if options != null:
			raw_options = options
		elif spec.has("options"):
			raw_options = spec.options
		elif old_value_type == "enum":
			raw_options = col.get("options", [])
		if raw_options != null:
			var cleaned := _retype_clean_options(raw_options)
			if not cleaned.ok:
				return _retype_refuse(out,
					("Existing enum options are corrupt (%s); pass options to replace them"
						% cleaned.error)
					if options == null and not spec.has("options")
					else str(cleaned.error))
			new_options = cleaned.options
		if new_options.is_empty():
			return _retype_refuse(out,
				"Column %s: enum needs options; pass options or a spec like enum(common|rare)"
				% col_name)
	if ref_table != null \
			and not (ref_table is String
				or ref_table is StringName):
		return _retype_refuse(out,
			"ref_table must be a string: "
			+ _bounded_text(ref_table))
	if ref_table != null and not refish:
		return _retype_refuse(out,
			"ref_table only applies to ref columns, not %s"
			% type_spec({"name": col_name, "type": type,
				"element_type": elem, "inner_type": inner,
				"fields": new_fields}))
	var new_ref_table := ""
	if refish:
		if ref_table != null:
			new_ref_table = str(ref_table).strip_edges()
		elif spec.has("ref_table"):
			new_ref_table = str(spec.ref_table).strip_edges()
		elif old_value_type == "ref":
			new_ref_table = ref_table_of(col)
		if new_ref_table.is_empty():
			return _retype_refuse(out,
				"Column %s: ref needs a ref_table; pass ref_table or a spec like ref(res://data/items.tres)"
				% col_name)
	# --- build the new schema, preserving what still applies ---
	# Deep copy first so unknown (corrupt) fields survive for
	# validate() to keep flagging instead of vanishing silently;
	# the bounded copy also keeps a cyclic unknown field from
	# erroring the way a plain Dictionary copy would.
	var new_col: Dictionary = _deep_copy(col)
	var dropped: Array = out["dropped_constraints"]
	new_col["name"] = col_name
	new_col["type"] = type
	new_col["options"] = new_options
	if not enumish and col.has("options") \
			and not (col["options"] is Array
				and (col["options"] as Array).is_empty()):
		dropped.append("options")
	if type == "array":
		new_col["element_type"] = elem
	else:
		new_col.erase("element_type")
	if nested:
		new_col["inner_type"] = inner
	elif new_col.has("inner_type"):
		if inner_type_of(col) != "":
			dropped.append("inner_type")
		new_col.erase("inner_type")
	if structish:
		new_col["fields"] = new_fields
	elif new_col.has("fields"):
		if col.get("fields", []) is Array \
				and not (col.get("fields", []) as Array).is_empty():
			dropped.append("fields")
		new_col.erase("fields")
	if refish:
		new_col["ref_table"] = new_ref_table
	else:
		new_col.erase("ref_table")
	var textish := value_type in ["string", "stringname", "enum", "ref",
		"texture", "scene", "resource"]
	for bound in ["min", "max"]:
		if value_type not in ["int", "float"] and new_col.has(bound):
			new_col.erase(bound)
			dropped.append(bound)
	if not textish and new_col.has("pattern"):
		# Type check first: a corrupt pattern (5, ["x"], true)
		# compared against "" script-errored and aborted the
		# whole retype into null instead of this report. Anything
		# but an empty text pattern was a constraint attempt, so
		# it is named as dropped like a real pattern.
		if not ((new_col["pattern"] is String
				or new_col["pattern"] is StringName)
				and str(new_col["pattern"]) == ""):
			dropped.append("pattern")
		new_col.erase("pattern")
	if not textish and new_col.has("max_length"):
		new_col.erase("max_length")
		dropped.append("max_length")
	if type != "array":
		for k in ["min_items", "max_items"]:
			if new_col.has(k):
				new_col.erase(k)
				dropped.append(k)
		if new_col.has("unique"):
			# As pattern above: a corrupt unique (5, "yes", ["x"])
			# compared against false script-errored the retype
			# into null. Only an explicit false is no constraint.
			if not (col["unique"] is bool and not col["unique"]):
				dropped.append("unique")
			new_col.erase("unique")
	out["new_type"] = type_spec(new_col)
	var ctx := _seed_self_ref_ctx({})  # pattern/ref/resource caches
	var issues: Array = []
	# --- convert the default (missing cells read as it) ---
	var default_value: Variant
	var default_old_issue := ""
	if col.has("default"):
		var dconv := _retype_cell(col["default"], col, new_col,
			old_known, ctx)
		if not dconv.ok:
			issues.append("Column %s default: %s"
				% [col_name, dconv.error])
		else:
			default_value = dconv.value
			default_old_issue = str(dconv.old_issue)
	else:
		# No default key: the column read as its type default.
		var old_default: Variant = _column_default(col)
		if old_known:
			default_old_issue = cell_issue(col, old_default, ctx)
		var dconv := _retype_convert(old_default,
			new_col, old_is_array, true)
		if not dconv.ok:
			issues.append("Column %s default: %s"
				% [col_name, dconv.error])
		else:
			default_value = dconv.value
	if issues.is_empty():
		var d_issue := cell_issue(new_col, default_value, ctx)
		# validate()'s exemption: an empty default is "not
		# filled yet" for required/array columns, not an error.
		if d_issue != "" and default_old_issue == "" \
				and not (_is_empty_value(default_value)
					and (_flag(new_col, "required")
						or type == "array")):
			issues.append("Column %s default: %s"
				% [col_name, d_issue])
	# --- plan every stored cell ---
	var plan: Array = []  # [row Dictionary, converted value]
	var excluded: Array = out["excluded"]
	var missing := 0
	var preserved_invalid := 0
	# unique_rows before/after participation per row position,
	# only when the flag survives (it always does) and is set.
	var track_unique := _flag(new_col, "unique_rows")
	var before_rep := {}  # row index -> first row index of its group
	var after_groups := {}  # converted value -> [row indices]
	if track_unique:
		var owners := {}  # meant value -> first row index
		for ri in rows.size():
			var r = rows[ri]
			if not (r is Dictionary):
				continue
			var vals = r.get("values", {})
			if not (vals is Dictionary):
				continue
			var meant: Variant
			if (vals as Dictionary).has(col_name):
				var res := coerce(
					(vals as Dictionary)[col_name], col)
				if not res.ok:
					continue  # draft: no meant value, no group
				meant = res.value
			else:
				meant = _default_view(col)
			if _unique_empty(meant):
				continue
			if owners.has(meant):
				before_rep[ri] = owners[meant]
			else:
				owners[meant] = ri
				before_rep[ri] = ri
	for ri in rows.size():
		var r = rows[ri]
		if not (r is Dictionary):
			excluded.append({"row": "",
				"reason": "row entry is not an object; skipped"})
			continue
		var rid := _name_text(r.get("id", ""))
		var vals = r.get("values", {})
		if not (vals is Dictionary):
			excluded.append({"row": rid,
				"reason": "values is not an object; skipped"})
			continue
		var converted: Variant
		if not (vals as Dictionary).has(col_name):
			missing += 1
			converted = default_value
		else:
			var conv := _retype_cell(
				(vals as Dictionary)[col_name], col, new_col,
				old_known, ctx)
			if not conv.ok:
				issues.append("Row %s, %s: %s"
					% [rid, col_name, conv.error])
				continue
			converted = conv.value
			var new_issue := cell_issue(new_col, converted, ctx)
			if new_issue != "":
				if str(conv.old_issue) == "":
					issues.append("Row %s, %s: %s"
						% [rid, col_name, new_issue])
					continue
				preserved_invalid += 1
			plan.append([r, converted])
		if track_unique and not _unique_empty(converted):
			if not after_groups.has(converted):
				after_groups[converted] = []
			(after_groups[converted] as Array).append(ri)
	if track_unique:
		for value in after_groups:
			var group: Array = after_groups[value]
			if group.size() < 2:
				continue
			# Preserved only when every row already shared one
			# duplicate group before conversion; a group that
			# gained a member (or formed from clean rows) is a
			# duplicate the conversion created.
			var rep: Variant = before_rep.get(group[0])
			var preserved: bool = rep != null
			if preserved:
				for ri in group:
					if before_rep.get(ri) != rep:
						preserved = false
						break
			if not preserved:
				issues.append(
					"Row %s, %s: %s duplicates row %s (unique across rows) after conversion"
					% [_name_text((rows[group[0]] as Dictionary)
							.get("id", "")),
						col_name, _unique_value_text(value),
						_name_text((rows[group[1]] as Dictionary)
							.get("id", ""))])
	out["missing_cells"] = missing
	out["preserved_invalid_cells"] = preserved_invalid
	if not issues.is_empty():
		out["error"] = str(issues[0])
		out["issue_count"] = issues.size()
		out["issues"] = issues.slice(0, 100)
		if issues.size() > 100:
			(out["issues"] as Array).append(
				"... and %d more" % (issues.size() - 100))
		return out
	# --- apply: schema in place (holders of the column
	# Dictionary keep seeing it), then the planned cells ---
	new_col["default"] = _deep_copy(default_value)
	col.clear()
	for k in new_col:
		col[k] = new_col[k]
	for step in plan:
		var r: Dictionary = step[0]
		(r["values"] as Dictionary)[col_name] = \
			_deep_copy(step[1])
	out["converted_cells"] = plan.size()
	out["ok"] = excluded.is_empty()
	emit_changed()
	return out

static func _retype_refuse(out: Dictionary,
		error: String) -> Dictionary:
	out["error"] = error
	out["issues"] = [error]
	out["issue_count"] = 1
	return out

## Enum options as add_column cleans them: strings only, no
## duplicates, copied so the caller's array cannot mutate the
## schema afterwards.
static func _retype_clean_options(raw: Variant) -> Dictionary:
	if not (raw is Array):
		return {"ok": false, "options": [],
			"error": "enum options are not an array: "
				+ _bounded_text(raw)}
	var clean: Array = []
	var seen := {}
	for o in raw:
		if not (o is String or o is StringName):
			return {"ok": false, "options": [],
				"error": "Enum option is not a string: "
					+ _bounded_text(o)}
		if str(o).strip_edges().is_empty():
			return {"ok": false, "options": [],
				"error": "Enum option is empty (enum() / a blank option between | is not a choice; name every option)"}
		if seen.has(DatumText._decomposed(str(o))):
			return {"ok": false, "options": [],
				"error": "Duplicate enum option: "
					+ _bounded_text(o)}
		seen[DatumText._decomposed(str(o))] = true
		clean.append(str(o))
	return {"ok": true, "options": clean, "error": ""}

## {ok, value, error, old_issue} for one stored cell/default:
## convert the value it means under the old type; a draft that
## does not fit the old type converts from its raw form. An
## unknown old type has no meant value, so old_issue stays ""
## and the caller requires the result clean under the new type.
static func _retype_cell(raw: Variant, old_col: Dictionary,
		new_col: Dictionary, old_known: bool,
		ctx: Dictionary) -> Dictionary:
	var from_array := _name_text(old_col.get("type", "")) == "array"
	if old_known:
		var res := coerce(raw, old_col)
		if res.ok:
			var conv := _retype_convert(res.value, new_col,
				from_array, true)
			conv["old_issue"] = cell_issue(old_col, res.value, ctx)
			return conv
	var conv := _retype_convert(raw, new_col, from_array, true)
	# A raw draft was already invalid under the old rules, so a
	# result that is still invalid is preserved, not created —
	# unless the old type itself is unknown, where landing
	# clean is the whole point of the rescue.
	conv["old_issue"] = "does not fit the old type" \
		if old_known else ""
	return conv

## Convert one value to a struct column field by field, so a
## schema edit converts instead of refusing whole: a scalar
## field becoming array(scalar) wraps, an array field becoming
## scalar unwraps one element (more would drop data), new
## fields take their defaults, and a field the new schema lacks
## refuses by name (converting would drop it). A non-Dictionary
## value (JSON text included when it parses to an object) goes
## through the same path; anything else is coerce's refusal.
static func _retype_struct(value: Variant,
		new_col: Dictionary) -> Dictionary:
	if value is String or value is StringName:
		var text := str(value).strip_edges()
		if text.begins_with("{"):
			var dup_err := _duplicate_key_error(text, "struct")
			if dup_err != "":
				return {"ok": false, "value": {}, "error": dup_err}
			var guarded := _guard_json_exponents(text)
			if (guarded[1] as Array).is_empty():
				var json := JSON.new()
				if json.parse(str(guarded[0])) == OK and json.data is Dictionary:
					value = json.data
	if not (value is Dictionary):
		var cres := coerce(value, new_col)
		return {"ok": cres.ok, "value": cres.value,
			"error": str(cres.get("error", ""))}
	var fields := _clean_struct_fields(struct_fields_of(new_col))
	var names: Array = []
	for f in fields: names.append(str(f["name"]))
	var v_keys: Array = (value as Dictionary).keys()
	var v_vals: Array = (value as Dictionary).values()
	for ki in v_keys.size():
		var k = v_keys[ki]
		if not (k is String or k is StringName) or str(k) not in names:
			return {"ok": false, "value": {},
				"error": "field %s would be dropped converting to %s"
					% [_bounded_text(k), type_spec(new_col)]}
	var built := {}
	for f in fields:
		var fname := str(f["name"])
		if not (value as Dictionary).has(fname): continue
		var fv = (value as Dictionary)[fname]
		var conv := _retype_convert(fv, _field_column(f),
			fv is Array, false)
		if not conv.ok:
			return {"ok": false, "value": {},
				"error": "field %s: %s" % [fname, conv.error]}
		built[fname] = conv.value
	var cres := coerce(built, new_col)
	return {"ok": cres.ok, "value": cres.value,
		"error": str(cres.get("error", ""))}

## Convert one meant (or raw draft) value to the new column.
## Dispatch is on the value's own type: meant values are
## canonical (int column means int, enum means String, …), so
## this covers draft rescue with the same rules. top=false is
## an array element, where empty/null/container elements are
## real data and refuse instead of becoming a default.
static func _retype_convert(value: Variant,
		new_col: Dictionary, from_array: bool,
		top: bool) -> Dictionary:
	var type := _name_text(new_col.get("type", "string"))
	if top and _is_empty_value(value):
		# "Empty" here is semantic (whitespace text, a cleared
		# curve/gradient): those are stored legal values, and
		# retyping to a type that holds them must keep them,
		# not resurrect the column default and drop e.g. a
		# cleared curve's easing. Only a value the new type
		# cannot hold becomes the new default. A cleared
		# curve/gradient to text falls through to its JSON.
		if not (value is Dictionary and type in ["string", "stringname"]):
			var keep := coerce(value, new_col)
			if keep.ok:
				return {"ok": true, "error": "", "value": keep.value}
			return {"ok": true, "error": "",
				"value": _column_default(new_col)}
	if type == "array":
		var ecol := element_column(new_col)
		if value is Array:
			var out_arr: Array = []
			for i in value.size():
				var e := _retype_element(value[i], ecol)
				if not e.ok:
					return {"ok": false, "value": [],
						"error": "element %d: %s" % [i, e.error]}
				out_arr.append(e.value)
			return {"ok": true, "value": out_arr, "error": ""}
		var single := _retype_element(value, ecol)
		if not single.ok:
			return single
		return {"ok": true, "value": [single.value], "error": ""}
	if type in ["struct", "curve", "gradient"]:
		if from_array and value is Array and value.size() == 1 \
				and value[0] is Dictionary:
			value = value[0]  # one-element array unwraps, as scalars do
		if type == "struct":
			return _retype_struct(value, new_col)
		# The container itself is the value (curve points list,
		# JSON text); coerce judges it.
		var cres := coerce(value, new_col)
		return {"ok": cres.ok, "value": cres.value,
			"error": str(cres.get("error", ""))}
	if value is Array:
		if not from_array:
			return {"ok": false, "value": null,
				"error": "stored value is an array, not a %s"
					% type}
		if value.size() > 1:
			return {"ok": false, "value": null,
				"error": "has %d elements; converting to %s would drop %d"
					% [value.size(), type, value.size() - 1]}
		if value.is_empty():
			# Top-level empty became the default above; an empty
			# element/field is data with no scalar to unwrap.
			return {"ok": false, "value": null,
				"error": "empty array is not a %s" % type}
		return _retype_element(value[0], new_col)
	return _retype_element(value, new_col)

## Scalar-to-scalar conversion with the lossy cases coerce()
## alone would let through refused: int to float must be
## exact, numeric to bool only 0/1, vector3 to vector2 only
## at z == 0, float to text in exact round-trip form.
static func _retype_element(value: Variant,
		new_col: Dictionary) -> Dictionary:
	var type := _name_text(new_col.get("type", "string"))
	if type == "array":
		# A nested-array element: an inner array converts element
		# by element, a scalar wraps as a one-element inner array
		# (flat array(int) -> array(array(int)) keeps every value).
		return _retype_convert(value, new_col, value is Array, false)
	if type == "struct":
		return _retype_struct(value, new_col)
	if type in ["curve", "gradient"]:
		var cres := coerce(value, new_col)
		return {"ok": cres.ok, "value": cres.value,
			"error": str(cres.get("error", ""))}
	if value == null:
		return {"ok": false, "value": null,
			"error": "null is not a %s" % type}
	if value is Dictionary and type == "random_range":
		var dres := coerce(value, new_col)
		return {"ok": dres.ok, "value": dres.value,
			"error": str(dres.get("error", ""))}
	if value is Dictionary and type in ["string", "stringname"] \
			and (coerce(value, {"type": "curve"}).ok
				or coerce(value, {"type": "gradient"}).ok):
		# A curve/gradient cell converts to its JSON object text,
		# which coerce reads back whole.
		var json_text := value_to_text(value)
		return {"ok": true, "error": "",
			"value": StringName(json_text)
				if type == "stringname" else json_text}
	if value is Dictionary and type in ["string", "stringname", "vector2"]:
		# A range cell converts to its "min..max" text, or to
		# Vector2(min, max); anything else dict-shaped refuses
		# below like every other nested value.
		var rres := coerce(value, {"type": "random_range"})
		if rres.ok:
			if type == "vector2":
				# Vector2 components are float32: bounds that do
				# not survive exactly refuse, like int->float.
				var built := Vector2(rres.value["min"],
					rres.value["max"])
				if float(built.x) != float(rres.value["min"]) \
						or float(built.y) != float(rres.value["max"]):
					return {"ok": false, "value": null,
						"error": "range bounds are not exact in a vector2: %s" % _bounded_text(value)}
				return {"ok": true, "error": "", "value": built}
			var range_text := format_random_range(rres.value)
			return {"ok": true, "error": "",
				"value": StringName(range_text)
					if type == "stringname" else range_text}
	if value is Array or value is Dictionary \
			or _is_packed_array(value) or value is Object:
		return {"ok": false, "value": null,
			"error": "nested arrays/objects are not a %s" % type}
	if value is String and value.strip_edges().is_empty() \
			and type not in ["string", "stringname", "enum", "ref",
				"texture", "scene", "resource"]:
		# coerce("") is false for bool and a refusal elsewhere;
		# an empty element is data, not a value to invent from.
		return {"ok": false, "value": null,
			"error": "empty value is not a %s" % type}
	if type in ["string", "stringname", "enum", "ref", "texture",
			"scene", "resource"] and not (value is String
				or value is StringName):
		var text: String
		if value is bool:
			text = "true" if value else "false"
		elif value is int:
			text = str(value)
		elif value is float:
			if not is_finite(value):
				return {"ok": false, "value": null,
					"error": "not a finite number: "
						+ _bounded_text(value)}
			text = _float_text(value)
		elif value is Color or value is Vector2 \
				or value is Vector3:
			text = value_to_text(value)
		else:
			return {"ok": false, "value": null,
				"error": "not a %s: %s"
					% [type, _bounded_text(value)]}
		if type == "string":
			return {"ok": true, "value": text, "error": ""}
		if type == "stringname":
			return {"ok": true, "value": StringName(text), "error": ""}
		var tres := coerce(text, new_col)
		return {"ok": tres.ok, "value": tres.value,
			"error": str(tres.get("error", ""))}
	if value is bool and type in ["int", "float"]:
		return {"ok": true, "error": "",
			"value": (1 if value else 0) if type == "int"
				else (1.0 if value else 0.0)}
	if value is int and type == "float":
		var f := float(value)
		if f >= 9223372036854775808.0 or int(f) != value:
			return {"ok": false, "value": null,
				"error": "integer %d is not exactly representable as float"
					% value}
		return {"ok": true, "value": f, "error": ""}
	if (value is int or value is float) and type == "bool":
		if value != 0 and value != 1:
			return {"ok": false, "value": null,
				"error": "%s is not 0 or 1; converting to bool would lose its magnitude"
					% _bounded_text(value)}
		return {"ok": true, "value": value == 1, "error": ""}
	if value is Vector2 and type == "vector3":
		if not (is_finite(value.x) and is_finite(value.y)):
			return {"ok": false, "value": null,
				"error": "not a finite vector"}
		return {"ok": true, "error": "",
			"value": Vector3(value.x, value.y, 0.0)}
	if value is Vector3 and type == "vector2":
		if not (is_finite(value.x) and is_finite(value.y)
				and is_finite(value.z)):
			return {"ok": false, "value": null,
				"error": "not a finite vector"}
		if value.z != 0.0:
			return {"ok": false, "value": null,
				"error": "z=%s would be dropped converting to vector2"
					% _float_text(value.z)}
		return {"ok": true, "error": "",
			"value": Vector2(value.x, value.y)}
	var res := coerce(value, new_col)
	return {"ok": res.ok, "value": res.value,
		"error": str(res.get("error", ""))}

## dir -1 = left, +1 = right; larger steps shift that far, clamped
## to the edge (never a silent no-move; a swap scrambled the
## entries in between). "" ok (incl. already at the edge).
## move_row / move_element shift the same way.
func move_column(col_name: String, dir: int) -> String:
	# Duplicate definitions: moving the first past the
	# second flipped which definition every reader resolves
	# (an int hp read as the string hp after the move).
	var dup_issue := _duplicate_definition_issue(col_name)
	if dup_issue != "": return dup_issue
	for i in columns.size():
		if columns[i] is Dictionary and _name_text(columns[i].get("name","")) == col_name:
			var j := clampi(i + clampi(dir, -columns.size(), columns.size()), 0, columns.size() - 1)
			if j == i: return ""
			var col = columns[i]
			columns.remove_at(i)
			columns.insert(j, col)
			emit_changed(); return ""
	return "No such column: " + col_name

func move_row(row_id: String, dir: int) -> String:
	# Index position first: the editor's move scanned from
	# row 0 every press, so moving a row near the end of a
	# big table paid a full scan per step.
	_ensure_index()
	var entry = _row_index.get(row_id)
	if entry is Array and entry.size() >= 2:
		var pos := int(entry[0])
		if pos >= 0 and pos < rows.size() \
				and is_same(rows[pos], entry[1]) \
				and _name_text((entry[1] as Dictionary).get("id", "")) == row_id:
			return _move_row_at(pos, dir)
	for i in rows.size():
		if rows[i] is Dictionary and _name_text(rows[i].get("id","")) == row_id:
			return _move_row_at(i, dir)
	return "No such row: " + row_id

func _move_row_at(i: int, dir: int) -> String:
	# Clamp dir first: i + int64max wraps negative and the
	# "move to end" swapped the row to the front instead.
	var j := clampi(i + clampi(dir, -rows.size(), rows.size()), 0, rows.size() - 1)
	if j == i: return ""
	var row = rows[i]
	# Duplicate ids (hand-edited data): the moved row is the
	# first holder, and moving it past another holder makes
	# that holder first — patching the entry to the moved
	# row's new slot kept get_row/set_cell/rename acting on
	# the later holder, where a rebuild points at the first.
	# Invalidate instead; the corrupt case pays one rebuild.
	var dup_move := false
	if is_same(rows, _index_rows) and _index_size == rows.size() \
			and row is Dictionary:
		var moved_entry = _row_index.get(
			_name_text(row.get("id", "")))
		dup_move = not (moved_entry is Array) \
				or moved_entry.size() < 3 \
				or not is_same(moved_entry[1], row) \
				or int(moved_entry[2]) > 1
	rows.remove_at(i)
	rows.insert(j, row)
	# Only the shifted range changed position; patch those
	# index entries instead of rebuilding the whole index
	# on the next lookup. A stale entry still fails
	# _lookup_row's identity check and rebuilds there.
	if dup_move:
		_index_size = -1
	elif is_same(rows, _index_rows) and _index_size == rows.size():
		for p in range(mini(i, j), maxi(i, j) + 1):
			var r = rows[p]
			if r is Dictionary:
				var entry = _row_index.get(_name_text(r.get("id", "")))
				if entry is Array and entry.size() >= 2 \
						and is_same(entry[1], r):
					entry[0] = p
	else:
		_index_size = -1
	emit_changed(); return ""

func move_element(row_id: String, col_name: String, index: int, dir: int) -> String:
	# Same guards as append/set/remove_element: a missing row or a non-array
	# column would otherwise read as an empty array and report a misleading
	# "Element index out of range".
	var col := _live_column(col_name)
	if col.is_empty(): return "No such column: " + col_name
	if _name_text(col.get("type","")) != "array": return "Not an array column: " + col_name
	if not has_row(row_id): return "No such row: " + row_id
	var arr := array_value(row_id, col_name)
	if index < 0 or index >= arr.size(): return "Element index out of range: %d" % index
	var issue := _element_edit_issue(row_id, col)
	if issue != "": return issue
	var j := clampi(index + clampi(dir, -arr.size(), arr.size()), 0, arr.size() - 1)
	if j == index: return ""
	var elem = arr[index]
	arr.remove_at(index)
	arr.insert(j, elem)
	return set_cell(row_id, col_name, arr)

## Bulk fill: every row gets the value, or none do (validated first).
func fill_column(col_name: String, value: Variant) -> String:
	var col := _live_column(col_name)
	if col.is_empty(): return "No such column: " + col_name
	var res := coerce(value, col)
	if not res.ok: return str(res.error)
	if _issue_check_needed(col):
		var issue := cell_issue(col, res.value, _cell_ctx(col))
		if issue != "": return issue
	for r in rows:
		# Fill claims every row: a non-object entry cannot hold
		# the value, so success would be a lie about that row —
		# refuse all-or-nothing, like the corrupt-values row
		# below (add_column/rename skip such rows instead
		# because the schema change itself still lands whole).
		if not (r is Dictionary):
			return "Row entry is not an object; fill refused"
		if _values_corrupt(r):
			return "Row %s: values is not an object" \
				% _name_text(r.get("id", ""))
	if _flag(col, "unique_rows") and not _is_empty_value(res.value):
		# One non-empty value stamped on two writable rows is a
		# duplicate by construction. Counted directly, not via
		# _unique_rows_plan_issue: duplicate row ids would
		# collapse there, and fill writes every row entry.
		var first_id := ""
		var writable := 0
		for r in rows:
			if r is Dictionary:
				writable += 1
				if writable == 1:
					first_id = _name_text(r.get("id", ""))
				else:
					return "Row %s, %s: %s duplicates row %s (unique across rows)" % [
						first_id, col_name,
						_unique_value_text(res.value),
						_name_text(r.get("id", ""))]
	var fill_changed := false
	for r in rows:
		if r is Dictionary \
				and not _cell_already(r, col, res.value):
			fill_changed = true
			if not (r.get("values") is Dictionary): r["values"] = {}
			(r["values"] as Dictionary)[col_name] = _deep_copy(res.value)
	if fill_changed: emit_changed()
	return ""

## --- Bulk row ops: all-or-nothing, like fill_column ---
## Every target and value is validated before anything changes, so a
## refused bulk edit never leaves half the selection edited. The
## editor wraps each in one undo snapshot.

static func _unique_ids(row_ids: Array) -> Array:
	var out: Array = []
	var seen := {}
	for rid in row_ids:
		# _name_text, not str(): a cyclic container id
		# stringified with an engine ERROR + kilobyte echo.
		var s := _name_text(rid)
		if not seen.has(s):
			seen[s] = true
			out.append(s)
	return out

## {ok, error, ids, rows}: rows are the raw row Dictionaries aligned with
## ids, resolved once — callers would otherwise has_row() every id here and
## then _lookup_row() each again to edit it.
func _bulk_targets(row_ids: Array) -> Dictionary:
	var ids := _unique_ids(row_ids)
	if ids.is_empty():
		return {"ok": false, "error": "No rows selected", "ids": [], "rows": []}
	var found: Array = []
	for rid in ids:
		var r := _lookup_row(rid)
		if r.is_empty():
			return {"ok": false, "error": "No such row: " + rid, "ids": [], "rows": []}
		found.append(r)
	return {"ok": true, "error": "", "ids": ids, "rows": found}

## Set one column on exactly these rows (the selected/filtered set,
## where fill_column sets every row). "" = ok.
func set_cells(row_ids: Array, col_name: String, value: Variant) -> String:
	var col := _live_column(col_name)
	if col.is_empty(): return "No such column: " + col_name
	var t := _bulk_targets(row_ids)
	if not t.ok: return str(t.error)
	for idx in t.rows.size():
		if _values_corrupt(t.rows[idx]):
			return "Row %s: values is not an object" % t.ids[idx]
	var res := coerce(value, col)
	if not res.ok: return str(res.error)
	if _issue_check_needed(col):
		var issue := cell_issue(col, res.value, _cell_ctx(col))
		if issue != "": return issue
	if _flag(col, "unique_rows"):
		var planned_values: Array = []
		planned_values.resize(t.ids.size())
		planned_values.fill(res.value)
		var dup_issue := _unique_rows_plan_issue(col, t.ids,
			planned_values)
		if dup_issue != "": return dup_issue
	var cells_changed := false
	for r in t.rows:
		if not _cell_already(r, col, res.value):
			cells_changed = true
			if not (r.get("values") is Dictionary): r["values"] = {}
			(r["values"] as Dictionary)[col_name] = _deep_copy(res.value)
	if cells_changed: emit_changed()
	return ""

## Balance pass on a numeric column: mode "add" (amount added) or
## "multiply_percent" (amount=10 means +10%, -50 halves). Int results
## round to the nearest integer; every result must still satisfy
## min/max, or nothing changes. "" = ok.
func adjust_numeric(row_ids: Array, col_name: String, mode: String, amount: Variant) -> String:
	var col := _live_column(col_name)
	if col.is_empty(): return "No such column: " + col_name
	var type := _name_text(col.get("type", ""))
	if type != "int" and type != "float":
		return "%s is %s, not numeric" % [col_name, _bounded_text(type)]
	if mode != "add" and mode != "multiply_percent":
		return "Unknown adjust mode: " + mode
	if amount is bool or not (amount is int or amount is float) or not is_finite(float(amount)):
		return "Not a finite number: " + _bounded_text(amount)
	var t := _bulk_targets(row_ids)
	if not t.ok: return str(t.error)
	var plan: Array = []  # [row Dictionary, new value], applied only if all pass
	var adjust_changed := false
	# A missing cell adjusts from what it reads as (the coerced
	# default view), not the raw default: a schema with no
	# default key read as 0 in get_row but refused here. Computed
	# once: as a Dictionary.get default argument it was eager
	# (a coerce per row, present cell or not).
	var default_view = _default_view(col)
	var issue_needed := _issue_check_needed(col)
	for idx in t.ids.size():
		var rid: String = t.ids[idx]
		var r: Dictionary = t.rows[idx]
		if _values_corrupt(r):
			return "%s.%s: values is not an object" % [rid, col_name]
		var vals = r.get("values", {})
		var raw = (vals as Dictionary)[col_name] \
			if vals is Dictionary and (vals as Dictionary).has(col_name) \
			else default_view
		# Already-numeric cells skip the coerce round-trip.
		var cur: Dictionary
		if type == "int" and raw is int:
			cur = {"ok": true, "value": raw}
		elif type == "float" and (raw is float or raw is int) \
				and not (raw is float and not is_finite(raw)):
			cur = {"ok": true, "value": float(raw)}
		else:
			cur = coerce(raw, col)
		if not cur.ok: return "%s.%s: %s" % [rid, col_name, cur.error]
		var nv: Variant
		if type == "int" and mode == "add" and (amount is int \
				or (float(amount) == floor(float(amount)) \
					and absf(float(amount)) < 9223372036854775808.0)):
			# Integer arithmetic: float(int64 max) is 2^63, so the float
			# path refused max+0 and silently rounded 2^53+1 down. An
			# int amount is exact at any magnitude: gating it on
			# absf(float(amount)) < 2^63 pushed int64 min/max amounts
			# into the float path, which rounded min+5 down to min
			# and refused max-5 as out of range.
			var cur_i: int = cur.value
			var delta := int(amount)
			if (delta > 0 and cur_i > 9223372036854775807 - delta) \
					or (delta < 0 and cur_i < -9223372036854775807 - 1 - delta):
				return "%s.%s: result out of 64-bit range" % [rid, col_name]
			nv = cur_i + delta
		elif type == "int" and (int(cur.value) > 9007199254740991 or int(cur.value) < -9007199254740991):
			# Percent/fractional math on a value float cannot spell
			# would silently change it by more than the adjustment.
			return "%s.%s: value too large for exact percent/fractional adjust" % [rid, col_name]
		else:
			var f := float(cur.value) + float(amount) if mode == "add" \
				else float(cur.value) * (1.0 + float(amount) / 100.0)
			if not is_finite(f): return "%s.%s: result is not finite" % [rid, col_name]
			if type == "int":
				var rounded := roundf(f)
				if rounded >= 9223372036854775808.0 or rounded < -9223372036854775808.0:
					return "%s.%s: result out of 64-bit range" % [rid, col_name]
				nv = int(rounded)
			else:
				nv = f
		if issue_needed:
			var issue := cell_issue(col, nv)
			if issue != "":
				return "%s.%s: %s" % [rid, col_name, issue]
		if not _values_equal(cur.value, nv):
			adjust_changed = true
		plan.append([r, nv])
	if not adjust_changed:
		return ""  # adjust by 0: no changed spam
	var dup_issue := _unique_rows_bulk_issue(col, t.ids, plan)
	if dup_issue != "": return dup_issue
	for step in plan:
		var r: Dictionary = step[0]
		if not (r.get("values") is Dictionary): r["values"] = {}
		(r["values"] as Dictionary)[col_name] = step[1]
	emit_changed(); return ""

## --- Formula helpers (datum_formula.gd) -------------------
## Formula scanning for apply_formula lives in DatumFormula;
## DatumTable delegates to it.
static func _formula_has_ternary(text: String) -> bool:
	return DatumFormula._formula_has_ternary(text)

static func _formula_nesting_issue(text: String) -> String:
	return DatumFormula._formula_nesting_issue(text)

static func _formula_words(text: String) -> Array:
	return DatumFormula._formula_words(text)

static func _formula_name_binds(name: String) -> bool:
	return DatumFormula._formula_name_binds(name)

static func _formula_number_tokens(text: String) -> Array:
	return DatumFormula._formula_number_tokens(text)

static func _formula_unary_negated(text: String, start: int) -> bool:
	return DatumFormula._formula_unary_negated(text, start)

static func _formula_literal_issue(text: String) -> String:
	return DatumFormula._formula_literal_issue(text)

static func _formula_trailing_junk(text: String) -> String:
	return DatumFormula._formula_trailing_junk(text)

static func _formula_int_overflow(expr: Expression, text: String,
		names: Array, inputs: Array, result: Variant) -> bool:
	return DatumFormula._formula_int_overflow(expr, text, names,
		inputs, result)

static func _formula_overflow_prepare(text: String,
		names: Array) -> Dictionary:
	return DatumFormula._formula_overflow_prepare(text, names)

static func _formula_overflow_check(prepared: Dictionary,
		inputs: Array, result: Variant) -> bool:
	return DatumFormula._formula_overflow_check(prepared,
		inputs, result)

## --- Division guard -------------------------------------
## Expression evaluates int64-min / -1 (and % -1) in C++
## and the process dies with SIGFPE before any overflow
## check can run — one cell at int64-min and a formula
## "damage / -1" killed the editor. Pre-evaluating the
## operands to check the pair would run impure/random
## subexpressions twice and could judge a different value
## than the execute uses, so apply_formula instead
## rewrites every / and % operator in the formula to a
## call on this recorder, which receives each operand
## exactly once, in place: the crash pair (int64-min
## divided by -1) is refused by name, division by zero
## and invalid operands keep the engine's own error
## text, and every other combination
## computes exactly what Expression would. The first
## refusal sticks in `issue`; the call returns null so
## the rest of the expression fails fast instead of
## allocating on a poisoned value, and apply_formula
## checks `issue` before the result. String % formatting
## and exotic operand pairs go through a cached
## Expression so their semantics (and error text) are the
## engine's, never a GDScript Variant operation that
## would script-error on an invalid pair.
class _DivGuard:
	extends RefCounted
	var issue := ""
	# Dead-branch stack for and/or (see begin_logic):
	# Expression evaluates both sides of and/or, unlike
	# GDScript, so the guard idiom "hp != 0 and 100 / hp
	# > 2" divided by zero on exactly the row it guards.
	# The rewrite wraps each and/or right side in
	# begin_logic/end_logic markers; evaluation is
	# left-to-right, so a division between the markers
	# of a decided branch is dead and its refusal is
	# suppressed (placeholder 0), while a live division
	# refuses exactly as before.
	var _dead: Array = []
	var _div_expr := Expression.new()
	var _mod_expr := Expression.new()
	var _index_expr := Expression.new()
	var _shl_expr := Expression.new()
	var _shr_expr := Expression.new()
	var _pow_expr := Expression.new()

	func reset() -> void:
		issue = ""
		_dead.clear()

	func begin_logic(v: Variant, is_and: bool) -> Variant:
		_dead.append(not DatumTable._truthy(v) if is_and
			else DatumTable._truthy(v))
		return v

	func end_logic(v: Variant) -> Variant:
		if not _dead.is_empty():
			_dead.pop_back()
		return v

	func _in_dead_branch() -> bool:
		return _dead.has(true)

	# len() is plain GDScript but Expression does not
	# bind it ("unknown name"); the rewrite routes it
	# here when no column is named len.
	func len_of(v: Variant) -> Variant:
		if v is String or v is StringName:
			return str(v).length()
		if v is Array or v is Dictionary:
			return v.size()
		if v is PackedByteArray or v is PackedInt32Array \
				or v is PackedInt64Array \
				or v is PackedFloat32Array \
				or v is PackedFloat64Array \
				or v is PackedStringArray \
				or v is PackedVector2Array \
				or v is PackedVector3Array \
				or v is PackedColorArray \
				or v is PackedVector4Array:
			return v.size()
		if issue == "" and not _in_dead_branch():
			issue = "len() needs a string, array or " \
				+ "dictionary, got %s" \
				% DatumTable._bounded_text(v)
		return 0

	# Static type methods (Color.html, String.num,
	# Basis.from_euler, ...) and char() route here:
	# Expression cannot parse/bind them (see
	# DatumFormula._formula_type_statics). Each judges
	# its degenerate spellings by name instead of
	# storing the engine fallback, and a call in a
	# dead and/or branch returns a placeholder of
	# the right shape without judging, like division.
	func _static_fail(msg: String,
			placeholder: Variant) -> Variant:
		if issue == "" and not _in_dead_branch():
			issue = msg
		return placeholder

	func _static_num(v: Variant) -> Array:
		if v is int:
			return [true, float(v)]
		if v is float and is_finite(v):
			return [true, float(v)]
		return [false, 0.0]

	func _static_int(v: Variant) -> Array:
		if v is int:
			return [true, int(v)]
		if v is float and is_finite(v) \
				and v == floorf(v) \
				and v >= -9223372036854775808.0 \
				and v < 9223372036854775808.0:
			return [true, int(v)]
		return [false, 0]

	func char_of(v: Variant) -> Variant:
		if _in_dead_branch():
			return ""
		var code := _static_int(v)
		if not bool(code[0]) or int(code[1]) < 1 \
				or int(code[1]) > 1114111 \
				or (int(code[1]) >= 55296 \
				and int(code[1]) <= 57343):
			return _static_fail(
				("char(%s) is not a character code; "
				+ "Expression would store empty text "
				+ "with an engine error - pass a code "
				+ "like 65 for 'A'"
				) % DatumTable._bounded_text(v), "")
		return char(int(code[1]))

	# String.chr is char() spelled as a static; it
	# parse-refused beside the working String.num
	# family. Same judgement as char_of.
	func string_chr(v: Variant) -> Variant:
		if _in_dead_branch():
			return ""
		var code := _static_int(v)
		if not bool(code[0]) or int(code[1]) < 1 \
				or int(code[1]) > 1114111 \
				or (int(code[1]) >= 55296
				and int(code[1]) <= 57343):
			return _static_fail(
				("String.chr(%s) is not a character "
					+ "code; Expression would store empty "
					+ "text with an engine error - pass a "
					+ "code like 65 for 'A'"
				) % DatumTable._bounded_text(v), "")
		return String.chr(int(code[1]))

	func color_html(v: Variant) -> Variant:
		if _in_dead_branch():
			return Color.BLACK
		if not (v is String or v is StringName) \
				or not Color.html_is_valid(str(v)):
			return _static_fail(
				("Color.html(%s) is not a hex color "
				+ "code; Expression would silently "
				+ "store black with an engine error - "
				+ "pass a code like \"#ff8000\", or "
				+ "Color.from_string(name, fallback) "
				+ "for a color name"
				) % DatumTable._bounded_text(v), Color.BLACK)
		return Color.html(str(v))

	func color_html_is_valid(v: Variant) -> Variant:
		if _in_dead_branch():
			return false
		if not (v is String or v is StringName):
			return _static_fail(
				("Color.html_is_valid() needs text, "
				+ "got %s") % DatumTable._bounded_text(v),
				false)
		return Color.html_is_valid(str(v))

	func color_from_string(v: Variant,
			def: Variant) -> Variant:
		if _in_dead_branch():
			return Color.BLACK
		if not (v is String or v is StringName) \
				or not (def is Color):
			return _static_fail(
				("Color.from_string() needs a color "
				+ "name and a fallback Color, got %s "
				+ "and %s") % [DatumTable._bounded_text(v),
				DatumTable._bounded_text(def)], Color.BLACK)
		return Color.from_string(str(v), def)

	func color_from_hsv(h: Variant, s: Variant,
			v: Variant, a: Variant = 1.0) -> Variant:
		if _in_dead_branch():
			return Color.BLACK
		var hn := _static_num(h)
		var sn := _static_num(s)
		var vn := _static_num(v)
		var an := _static_num(a)
		if not (bool(hn[0]) and bool(sn[0])
				and bool(vn[0]) and bool(an[0])) \
				or float(sn[1]) < 0.0 \
				or float(sn[1]) > 1.0 \
				or float(vn[1]) < 0.0 \
				or float(vn[1]) > 1.0 \
				or float(an[1]) < 0.0 \
				or float(an[1]) > 1.0:
			return _static_fail(
				"Color.from_hsv() saturation, value "
				+ "and alpha must be finite and "
				+ "within 0..1; Expression would "
				+ "silently store an out-of-range "
				+ "color - check the components",
				Color.BLACK)
		return Color.from_hsv(float(hn[1]),
			float(sn[1]), float(vn[1]), float(an[1]))

	func color_from_ok_hsl(h: Variant, s: Variant,
			l: Variant, a: Variant = 1.0) -> Variant:
		if _in_dead_branch():
			return Color.BLACK
		var hn := _static_num(h)
		var sn := _static_num(s)
		var ln := _static_num(l)
		var an := _static_num(a)
		if not (bool(hn[0]) and bool(sn[0])
				and bool(ln[0]) and bool(an[0])) \
				or float(sn[1]) < 0.0 \
				or float(sn[1]) > 1.0 \
				or float(ln[1]) < 0.0 \
				or float(ln[1]) > 1.0 \
				or float(an[1]) < 0.0 \
				or float(an[1]) > 1.0:
			return _static_fail(
				"Color.from_ok_hsl() saturation, "
				+ "lightness and alpha must be "
				+ "finite and within 0..1; Expression "
				+ "would silently store an "
				+ "out-of-range color - check the "
				+ "components", Color.BLACK)
		return Color.from_ok_hsl(float(hn[1]),
			float(sn[1]), float(ln[1]), float(an[1]))

	func color_from_rgba8(r: Variant, g: Variant,
			b: Variant, a: Variant = 255) -> Variant:
		if _in_dead_branch():
			return Color.BLACK
		for part in [r, g, b, a]:
			var pn := _static_int(part)
			if not bool(pn[0]) or int(pn[1]) < 0 \
					or int(pn[1]) > 255:
				return _static_fail(
					"Color.from_rgba8() components "
					+ "must be whole numbers within "
					+ "0..255; Expression would "
					+ "silently store an out-of-range "
					+ "color - check the components",
					Color.BLACK)
		return Color.from_rgba8(int(_static_int(r)[1]),
			int(_static_int(g)[1]),
			int(_static_int(b)[1]),
			int(_static_int(a)[1]))

	func string_num(v: Variant,
			decimals: Variant = -1) -> Variant:
		if _in_dead_branch():
			return ""
		var vn := _static_num(v)
		var dn := _static_int(decimals)
		if not bool(vn[0]):
			return _static_fail(
				"String.num() of a non-finite value "
				+ "would store \"nan\"/\"inf\" text - "
				+ "check the value", "")
		if not bool(dn[0]) or int(dn[1]) < -1 \
				or int(dn[1]) > 100:
			return _static_fail(
				("String.num() decimals %s is outside "
				+ "-1..100; Expression would silently "
				+ "ignore it or build a huge text - "
				+ "pass -1 for the shortest spelling"
				) % DatumTable._bounded_text(decimals), "")
		return String.num(float(vn[1]), int(dn[1]))

	func string_num_int64(v: Variant,
			base: Variant = 10,
			caps: Variant = false) -> Variant:
		if _in_dead_branch():
			return ""
		var vn := _static_int(v)
		var bn := _static_int(base)
		if not bool(vn[0]) or not (caps is bool):
			return _static_fail(
				("String.num_int64() needs a whole "
				+ "number, got %s"
				) % DatumTable._bounded_text(v), "")
		if not bool(bn[0]) or int(bn[1]) < 2 \
				or int(bn[1]) > 36:
			return _static_fail(
				("String.num_int64() base %s is "
				+ "outside 2..36; Expression would "
				+ "store empty text with an engine "
				+ "error - pass a base like 16 for hex"
				) % DatumTable._bounded_text(base), "")
		return String.num_int64(int(vn[1]),
			int(bn[1]), bool(caps))

	func string_num_uint64(v: Variant,
			base: Variant = 10,
			caps: Variant = false) -> Variant:
		if _in_dead_branch():
			return ""
		var vn := _static_int(v)
		var bn := _static_int(base)
		if not bool(vn[0]) or not (caps is bool):
			return _static_fail(
				("String.num_uint64() needs a whole "
				+ "number, got %s"
				) % DatumTable._bounded_text(v), "")
		if not bool(bn[0]) or int(bn[1]) < 2 \
				or int(bn[1]) > 36:
			return _static_fail(
				("String.num_uint64() base %s is "
				+ "outside 2..36; Expression would "
				+ "store empty text with an engine "
				+ "error - pass a base like 16 for hex"
				) % DatumTable._bounded_text(base), "")
		return String.num_uint64(int(vn[1]),
			int(bn[1]), bool(caps))

	func string_num_scientific(v: Variant) -> Variant:
		if _in_dead_branch():
			return ""
		var vn := _static_num(v)
		if not bool(vn[0]):
			return _static_fail(
				"String.num_scientific() of a "
				+ "non-finite value would store "
				+ "\"nan\"/\"inf\" text - check the "
				+ "value", "")
		return String.num_scientific(float(vn[1]))

	func string_humanize_size(v: Variant) -> Variant:
		if _in_dead_branch():
			return ""
		var vn := _static_int(v)
		if not bool(vn[0]) or int(vn[1]) < 0:
			return _static_fail(
				("String.humanize_size(%s) is not a "
				+ "byte count; Expression would "
				+ "silently store a huge size like "
				+ "\"16.00 EiB\" - pass 0 or more"
				) % DatumTable._bounded_text(v), "")
		return String.humanize_size(int(vn[1]))

	func vector2_from_angle(v: Variant) -> Variant:
		if _in_dead_branch():
			return Vector2.ZERO
		var vn := _static_num(v)
		if not bool(vn[0]):
			return _static_fail(
				"Vector2.from_angle() of a "
				+ "non-finite angle would store a "
				+ "NaN vector - check the angle",
				Vector2.ZERO)
		return Vector2.from_angle(float(vn[1]))

	func basis_from_euler(v: Variant,
			order: Variant = 2) -> Variant:
		if _in_dead_branch():
			return Basis()
		var on := _static_int(order)
		if not (v is Vector3) \
				or not is_finite((v as Vector3).x) \
				or not is_finite((v as Vector3).y) \
				or not is_finite((v as Vector3).z) \
				or not bool(on[0]) \
				or int(on[1]) < 0 or int(on[1]) > 5:
			return _static_fail(
				"Basis.from_euler() needs a finite "
				+ "Vector3 and an order within 0..5; "
				+ "Expression would silently store "
				+ "the identity basis with an engine "
				+ "error - check the angles and order",
				Basis())
		return Basis.from_euler(v, int(on[1]))

	func basis_looking_at(target: Variant,
			up: Variant = Vector3.UP,
			use_model_front: Variant = false) -> Variant:
		if _in_dead_branch():
			return Basis()
		if not (target is Vector3) or not (up is Vector3) \
				or not (use_model_front is bool) \
				or not is_finite((target as Vector3).length()) \
				or not is_finite((up as Vector3).length()) \
				or (target as Vector3).length_squared() == 0.0 \
				or (up as Vector3).length_squared() == 0.0 \
				or (target as Vector3).cross(up).length_squared() \
				<= 1e-12 * (target as Vector3).length_squared() \
				* (up as Vector3).length_squared():
			return _static_fail(
				"Basis.looking_at() target and up "
				+ "must be finite, non-zero and not "
				+ "colinear; Expression would "
				+ "silently store an unrotated or "
				+ "arbitrary basis with an engine "
				+ "error - aim at a real direction",
				Basis())
		return Basis.looking_at(target, up,
			bool(use_model_front))

	# Basis.from_scale parse-refused beside the
	# working Basis.from_euler/looking_at. A zero
	# component is a defined singular basis (its
	# inverse() refuses by name) and stores; a
	# non-finite one stores NaN components.
	func basis_from_scale(v: Variant) -> Variant:
		if _in_dead_branch():
			return Basis()
		if not (v is Vector3) \
				or not is_finite((v as Vector3).x) \
				or not is_finite((v as Vector3).y) \
				or not is_finite((v as Vector3).z):
			return _static_fail(
				"Basis.from_scale() needs a finite "
					+ "Vector3; Expression would silently "
					+ "store NaN components - check the scale",
				Basis())
		return Basis.from_scale(v)

	func quaternion_from_euler(v: Variant) -> Variant:
		if _in_dead_branch():
			return Quaternion.IDENTITY
		if not (v is Vector3) \
				or not is_finite((v as Vector3).x) \
				or not is_finite((v as Vector3).y) \
				or not is_finite((v as Vector3).z):
			return _static_fail(
				"Quaternion.from_euler() needs a "
				+ "finite Vector3; Expression would "
				+ "silently store a NaN quaternion - "
				+ "check the angles",
				Quaternion.IDENTITY)
		return Quaternion.from_euler(v)

	func _projection_fail(what: String) -> Variant:
		return _static_fail(
			("Projection.%s would silently store a "
			+ "degenerate projection; check the "
			+ "frustum numbers") % what, Projection())

	func projection_create_perspective(fovy: Variant,
			aspect: Variant, near: Variant,
			far: Variant,
			flip_fov: Variant = false) -> Variant:
		if _in_dead_branch():
			return Projection()
		var fn := _static_num(fovy)
		var an := _static_num(aspect)
		var nn := _static_num(near)
		var rn := _static_num(far)
		if not (bool(fn[0]) and bool(an[0])
				and bool(nn[0]) and bool(rn[0])
				and flip_fov is bool) \
				or float(fn[1]) <= 0.0 \
				or float(fn[1]) >= 180.0 \
				or float(an[1]) <= 0.0 \
				or float(nn[1]) <= 0.0 \
				or float(rn[1]) <= float(nn[1]):
			return _projection_fail(
				"create_perspective() with this fov, "
				+ "aspect, near or far")
		return Projection.create_perspective(
			float(fn[1]), float(an[1]), float(nn[1]),
			float(rn[1]), bool(flip_fov))

	func projection_create_orthogonal(left: Variant,
			right: Variant, bottom: Variant,
			top: Variant, near: Variant,
			far: Variant) -> Variant:
		if _in_dead_branch():
			return Projection()
		var vals := [_static_num(left), _static_num(right),
			_static_num(bottom), _static_num(top),
			_static_num(near), _static_num(far)]
		for entry in vals:
			if not bool(entry[0]):
				return _projection_fail(
					"create_orthogonal() with a "
					+ "non-finite edge")
		if float(vals[0][1]) == float(vals[1][1]) \
				or float(vals[2][1]) == float(vals[3][1]) \
				or float(vals[4][1]) == float(vals[5][1]):
			return _projection_fail(
				"create_orthogonal() with an empty "
				+ "left/right, bottom/top or "
				+ "near/far range")
		return Projection.create_orthogonal(
			float(vals[0][1]), float(vals[1][1]),
			float(vals[2][1]), float(vals[3][1]),
			float(vals[4][1]), float(vals[5][1]))

	func projection_create_frustum(left: Variant,
			right: Variant, bottom: Variant,
			top: Variant, near: Variant,
			far: Variant) -> Variant:
		if _in_dead_branch():
			return Projection()
		var vals := [_static_num(left), _static_num(right),
			_static_num(bottom), _static_num(top),
			_static_num(near), _static_num(far)]
		for entry in vals:
			if not bool(entry[0]):
				return _projection_fail(
					"create_frustum() with a "
					+ "non-finite edge")
		# Inverted left/right or bottom/top is not a
		# flipped frustum (create_orthogonal mirrors
		# legitimately): the engine errors and stores
		# the identity projection as success.
		if float(vals[1][1]) <= float(vals[0][1]) \
				or float(vals[3][1]) <= float(vals[2][1]) \
				or float(vals[4][1]) <= 0.0 \
				or float(vals[5][1]) <= float(vals[4][1]):
			return _projection_fail(
				"create_frustum() with an empty or "
				+ "inverted range or a near plane at "
				+ "or behind the eye")
		return Projection.create_frustum(
			float(vals[0][1]), float(vals[1][1]),
			float(vals[2][1]), float(vals[3][1]),
			float(vals[4][1]), float(vals[5][1]))

	func projection_create_depth_correction(
			flip_y: Variant = false) -> Variant:
		if _in_dead_branch():
			return Projection()
		if not (flip_y is bool):
			return _projection_fail(
				"create_depth_correction() without "
				+ "a bool")
		return Projection.create_depth_correction(
			bool(flip_y))

	func projection_create_orthogonal_aspect(
			size: Variant, aspect: Variant,
			near: Variant, far: Variant,
			flip_fov: Variant = false) -> Variant:
		if _in_dead_branch():
			return Projection()
		var sn := _static_num(size)
		var an := _static_num(aspect)
		var nn := _static_num(near)
		var rn := _static_num(far)
		if not (bool(sn[0]) and bool(an[0])
				and bool(nn[0]) and bool(rn[0])
				and flip_fov is bool) \
				or float(sn[1]) <= 0.0 \
				or float(an[1]) <= 0.0 \
				or float(nn[1]) == float(rn[1]):
			return _projection_fail(
				"create_orthogonal_aspect() with "
				+ "this size, aspect, near or far")
		return Projection.create_orthogonal_aspect(
			float(sn[1]), float(an[1]), float(nn[1]),
			float(rn[1]), bool(flip_fov))

	func projection_create_frustum_aspect(
			size: Variant, aspect: Variant,
			offset: Variant, near: Variant,
			far: Variant,
			flip_fov: Variant = false) -> Variant:
		if _in_dead_branch():
			return Projection()
		var sn := _static_num(size)
		var an := _static_num(aspect)
		var nn := _static_num(near)
		var rn := _static_num(far)
		if not (bool(sn[0]) and bool(an[0])
				and bool(nn[0]) and bool(rn[0])
				and flip_fov is bool) \
				or not (offset is Vector2) \
				or not is_finite((offset as Vector2).x) \
				or not is_finite((offset as Vector2).y) \
				or float(sn[1]) <= 0.0 \
				or float(an[1]) <= 0.0 \
				or float(nn[1]) <= 0.0 \
				or float(rn[1]) <= float(nn[1]):
			return _projection_fail(
				"create_frustum_aspect() with this "
				+ "size, aspect, offset, near or far")
		return Projection.create_frustum_aspect(
			float(sn[1]), float(an[1]), offset,
			float(nn[1]), float(rn[1]), bool(flip_fov))

	func projection_create_fit_aabb(
			v: Variant) -> Variant:
		if _in_dead_branch():
			return Projection()
		if not (v is AABB) \
				or not is_finite((v as AABB).position.x) \
				or not is_finite((v as AABB).position.y) \
				or not is_finite((v as AABB).position.z) \
				or (v as AABB).size.x <= 0.0 \
				or (v as AABB).size.y <= 0.0 \
				or (v as AABB).size.z <= 0.0 \
				or not is_finite((v as AABB).size.x) \
				or not is_finite((v as AABB).size.y) \
				or not is_finite((v as AABB).size.z):
			return _projection_fail(
				"create_fit_aabb() of an empty or "
				+ "non-finite box")
		return Projection.create_fit_aabb(v)

	func projection_create_light_atlas_rect(
			v: Variant) -> Variant:
		if _in_dead_branch():
			return Projection()
		if not (v is Rect2) \
				or not is_finite((v as Rect2).position.x) \
				or not is_finite((v as Rect2).position.y) \
				or not is_finite((v as Rect2).size.x) \
				or not is_finite((v as Rect2).size.y) \
				or (v as Rect2).size.x < 0.0 \
				or (v as Rect2).size.y < 0.0:
			return _projection_fail(
				"create_light_atlas_rect() of a "
				+ "negative-size or non-finite rect")
		return Projection.create_light_atlas_rect(v)

	# create_perspective_hmd and create_for_hmd were
	# the Projection statics left parse-refusing
	# beside their working siblings.
	func projection_create_perspective_hmd(
			fovy: Variant, aspect: Variant,
			near: Variant, far: Variant,
			eye: Variant, intraocular_dist: Variant,
			convergence_dist: Variant,
			flip_fov: Variant = false) -> Variant:
		if _in_dead_branch():
			return Projection()
		var fn := _static_num(fovy)
		var an := _static_num(aspect)
		var nn := _static_num(near)
		var rn := _static_num(far)
		var en := _static_int(eye)
		var dn := _static_num(intraocular_dist)
		var cn := _static_num(convergence_dist)
		if not (bool(fn[0]) and bool(an[0])
				and bool(nn[0]) and bool(rn[0])
				and bool(en[0]) and bool(dn[0])
				and bool(cn[0]) and flip_fov is bool) \
				or float(fn[1]) <= 0.0 \
				or float(fn[1]) >= 180.0 \
				or float(an[1]) <= 0.0 \
				or float(nn[1]) <= 0.0 \
				or float(rn[1]) <= float(nn[1]) \
				or int(en[1]) < 0 or int(en[1]) > 1 \
				or float(dn[1]) < 0.0 \
				or float(cn[1]) < 0.0:
			return _projection_fail(
				"create_perspective_hmd() with this "
					+ "fov, aspect, near, far, eye or "
					+ "distance")
		return Projection.create_perspective_hmd(
			float(fn[1]), float(an[1]), float(nn[1]),
			float(rn[1]), int(en[1]), float(dn[1]),
			float(cn[1]), bool(flip_fov))

	# Eye 0 is the mono eye and stores the identity
	# by design; 1/2 are the two eyes. Any other eye
	# stored that same identity silently, and a NaN
	# aspect stored NaN components.
	func projection_create_for_hmd(eye: Variant,
			aspect: Variant,
			intraocular_dist: Variant,
			display_width: Variant,
			display_to_lens: Variant,
			oversample: Variant, near: Variant,
			far: Variant) -> Variant:
		if _in_dead_branch():
			return Projection()
		var en := _static_int(eye)
		var an := _static_num(aspect)
		var dn := _static_num(intraocular_dist)
		var wn := _static_num(display_width)
		var ln := _static_num(display_to_lens)
		var on := _static_num(oversample)
		var nn := _static_num(near)
		var rn := _static_num(far)
		if not (bool(en[0]) and bool(an[0])
				and bool(dn[0]) and bool(wn[0])
				and bool(ln[0]) and bool(on[0])
				and bool(nn[0]) and bool(rn[0])) \
				or int(en[1]) < 0 or int(en[1]) > 2 \
				or float(an[1]) <= 0.0 \
				or float(dn[1]) < 0.0 \
				or float(wn[1]) <= 0.0 \
				or float(ln[1]) <= 0.0 \
				or float(on[1]) <= 0.0 \
				or float(nn[1]) <= 0.0 \
				or float(rn[1]) <= float(nn[1]):
			return _projection_fail(
				"create_for_hmd() with this eye, "
				+ "aspect, distance, display size, "
				+ "oversample, near or far")
		return Projection.create_for_hmd(int(en[1]),
			float(an[1]), float(dn[1]), float(wn[1]),
			float(ln[1]), float(on[1]), float(nn[1]),
			float(rn[1]))

	# Indexing routes here for the same dead-branch
	# reason as division: "len(tags) > 0 and
	# tags[0] == \"fire\"" indexed the empty array on
	# exactly the row the guard protects, because
	# Expression evaluates both sides of and/or. Live
	# indexing runs through a cached Expression so
	# semantics and error text stay the engine's.
	func index_of(a: Variant, b: Variant) -> Variant:
		if _in_dead_branch():
			# Placeholder shaped like the element the
			# index would have read: 0 == "fire" is an
			# invalid-operands failure in Expression,
			# so a numeric placeholder broke the very
			# comparison the guard idiom writes. null
			# compares ==/!= safely against anything.
			if a is String or a is StringName \
					or a is PackedStringArray:
				return ""
			if a is Array and not (a as Array).is_empty():
				match typeof((a as Array)[0]):
					TYPE_STRING, TYPE_STRING_NAME:
						return ""
					TYPE_INT:
						return 0
					TYPE_FLOAT:
						return 0.0
					TYPE_BOOL:
						return false
					TYPE_ARRAY:
						return []
					TYPE_DICTIONARY:
						return {}
				return null
			if a is PackedInt32Array \
					or a is PackedInt64Array \
					or a is PackedByteArray:
				return 0
			if a is PackedFloat32Array \
					or a is PackedFloat64Array \
					or a is Vector2 or a is Vector3 \
					or a is Vector4 or a is Color \
					or a is Vector2i or a is Vector3i \
					or a is Vector4i:
				return 0.0
			return null
		var result: Variant = _index_expr.execute(
			[a, b], null, false)
		if _index_expr.has_execute_failed():
			if issue == "":
				issue = _index_expr.get_error_text()
			return null
		return result

	func _init() -> void:
		_div_expr.parse("__datum_a / __datum_b",
			PackedStringArray(["__datum_a", "__datum_b"]))
		_mod_expr.parse("__datum_a % __datum_b",
			PackedStringArray(["__datum_a", "__datum_b"]))
		_index_expr.parse("__datum_a[__datum_b]",
			PackedStringArray(["__datum_a", "__datum_b"]))
		_shl_expr.parse("__datum_a << __datum_b",
			PackedStringArray(["__datum_a", "__datum_b"]))
		_shr_expr.parse("__datum_a >> __datum_b",
			PackedStringArray(["__datum_a", "__datum_b"]))
		_pow_expr.parse("__datum_a ** __datum_b",
			PackedStringArray(["__datum_a", "__datum_b"]))

	func sdiv(a: Variant, b: Variant) -> Variant:
		return _op(a, b, "/")

	func smod(a: Variant, b: Variant) -> Variant:
		return _op(a, b, "%")

	# Shifts route here because Expression refuses ANY
	# negative operand ("Invalid operands to operator
	# <<, int and int") where GDScript shifts a negative
	# value fine (-4 << 1 is -8, -4 >> 1 is -2), so a
	# formula over a signed column refused on exactly
	# the negative rows. A negative COUNT is refused by
	# name instead: GDScript only reaches it through a
	# variable and silently masks it (1 << -1 stored
	# int64-min), the same masked-count wrong value the
	# >= 64 refusal already names. That refusal stays
	# the overflow shadow's: count >= 64 returns the
	# masked result here and the shadow refuses it.
	# Non-int operands keep the engine's error text.
	func shl(a: Variant, b: Variant) -> Variant:
		return _shift(a, b, true)

	func shr(a: Variant, b: Variant) -> Variant:
		return _shift(a, b, false)

	# ** routes here because 0 ** -1 silently stores
	# int64-min, even through str(), where pow(0, -1) and
	# 0.0 ** -1 refuse as non-finite. A non-zero int base with
	# a negative exponent stores 0, exactly as GDScript does;
	# every other shape keeps the engine's semantics and error
	# text.
	func spow(a: Variant, b: Variant) -> Variant:
		if _in_dead_branch():
			return 0
		if a is int and b is int and int(a) == 0 \
				and int(b) < 0:
			if issue == "":
				issue = ("0 ** %d is undefined "
					+ "(division by zero); Expression "
					+ "would silently store int64-min "
					+ "— guard the exponent") % int(b)
			return null
		var result: Variant = _pow_expr.execute(
			[a, b], null, false)
		if _pow_expr.has_execute_failed():
			if issue == "":
				issue = _pow_expr.get_error_text()
			return null
		return result

	func _shift(a: Variant, b: Variant,
			left: bool) -> Variant:
		if _in_dead_branch():
			return 0
		if a is int and b is int:
			if int(b) < 0:
				if issue == "":
					issue = "shift count is negative (%d): %s would silently mask it to %d — guard the count" \
						% [int(b), "<<" if left else ">>",
							int(b) & 63]
				return null
			return int(a) << (int(b) & 63) if left \
				else int(a) >> (int(b) & 63)
		var expr := _shl_expr if left else _shr_expr
		var result: Variant = expr.execute([a, b], null,
			false)
		if expr.has_execute_failed():
			if issue == "":
				issue = expr.get_error_text()
			return null
		return result

	func _components(v: Variant) -> Array:
		match typeof(v):
			TYPE_VECTOR2I:
				var v2 := v as Vector2i
				return [v2.x, v2.y]
			TYPE_VECTOR3I:
				var v3 := v as Vector3i
				return [v3.x, v3.y, v3.z]
			TYPE_VECTOR4I:
				var v4 := v as Vector4i
				return [v4.x, v4.y, v4.z, v4.w]
		return []

	func _crash_pair(a: Variant, b: Variant) -> bool:
		# Vector2i/3i/4i components are int32 and the
		# engine wraps their -1 division safely (verified);
		# only the int64 pair crashes.
		return a is int and b is int \
			and int(a) == -9223372036854775807 - 1 \
			and int(b) == -1

	func _op(a: Variant, b: Variant, op: String) -> Variant:
		if _in_dead_branch():
			# Decided and/or branch: GDScript would not
			# evaluate this at all. Placeholder keeps the
			# surrounding comparison numeric; the branch
			# result cannot change the and/or outcome.
			return str(a) if op == "%" and (a is String
				or a is StringName) else 0
		if _crash_pair(a, b):
			if issue == "":
				issue = ("division -9223372036854775808 "
					+ "/ -1 crashes the engine; the "
					+ "mathematical result is out of "
					+ "64-bit range — guard the divisor "
					+ "or divide as floats") \
					if op == "/" else \
					("modulo -9223372036854775808 % -1 "
					+ "crashes the engine; the "
					+ "mathematical result is 0 — write "
					+ "0 or guard the divisor")
			return null
		if a is int and b is int:
			if int(b) == 0:
				if issue == "":
					issue = "division by zero"
				return null
			return int(a) / int(b) if op == "/" \
				else int(a) % int(b)
		if op == "/" and (a is int or a is float) \
				and (b is int or b is float):
			return float(a) / float(b)
		var comps := _components(a)
		if not comps.is_empty() and (b is int
				or typeof(b) == typeof(a)):
			# A zero divisor component falls through to the
			# Expression below for the engine's error text.
			var zero := b is int and int(b) == 0
			if not zero and typeof(b) == typeof(a):
				zero = _components(b).has(0)
			if not zero:
				return a / b if op == "/" else a % b
		if op == "%" and (a is String or a is StringName):
			var width_issue := DatumFormula._format_issue([a, b])
			if width_issue != "":
				if issue == "":
					issue = width_issue
				return null
		var expr := _div_expr if op == "/" else _mod_expr
		var result: Variant = expr.execute([a, b], null, false)
		if expr.has_execute_failed():
			if issue == "":
				issue = expr.get_error_text()
			return null
		return result

## Rewrite every / and % operator in a formula to a
## _DivGuard call (see above): {ok, text, has_guard}.
## Shifts rewrite too: Expression refuses a negative
## shifted value GDScript shifts fine (see _shift),
## and ** rewrites because 0 ** -1 silently stores
## int64-min (see spow).
## and/or right sides gain begin/end markers so a
## division in a decided branch stays dead, and a
## len(...) call (rewrite_len, when no column is named
## len) routes to the guard. Indexing routes to the
## guard too, and an and/or formula with an index
## rewrites even without a division, so the
## "len(tags) > 0 and tags[0] == ..." guard idiom
## does not index the empty array it protects. A
## formula needing none of these returns untouched,
## so exotic shapes the small parser below does not
## model keep working; a division shape it cannot
## parse returns ok=false and apply_formula refuses
## by name rather than executing a division it could
## not guard (a len/index-only shape it cannot parse
## falls back to the untouched text, today's error).
## The parser is a precedence climber over the
## Expression grammar (or/and/comparison/bitwise/shift/
## add/mul/power/unary/postfix/primary); generation
## parenthesizes every binary/unary node, so precedence
## is preserved by construction and leaves keep their
## original spelling.
static func _formula_guard_division(text: String,
		guard_name: String,
		rewrite_len: bool = false,
		force_guard: bool = false) -> Dictionary:
	var tokens := _guard_tokens(text)
	var has_div := false
	var has_len := false
	var has_logic := false
	var has_index := false
	var has_shift := false
	var has_pow := false
	var has_not_in := false
	for ti in tokens.size():
		var tok: Dictionary = tokens[ti]
		if str(tok.kind) == "op" \
				and str(tok.text) in ["/", "%"]:
			has_div = true
		if str(tok.kind) == "op" \
				and str(tok.text) in ["<<", ">>"]:
			has_shift = true
		if str(tok.kind) == "op" \
				and str(tok.text) == "**":
			has_pow = true
		if (str(tok.kind) == "op" \
				and str(tok.text) in ["&&", "||"]) \
				or (str(tok.kind) == "ident" \
				and str(tok.text) in ["and", "or"]):
			has_logic = true
		# An index bracket follows a value (name, string,
		# number, closing bracket); an array literal
		# follows an operator, separator or opener.
		if str(tok.kind) == "open" \
				and str(tok.text) == "[" and ti > 0 \
				and str(tokens[ti - 1].kind) \
				in ["ident", "close", "str", "num"]:
			has_index = true
		if rewrite_len and str(tok.kind) == "ident" \
				and str(tok.text) == "len" \
				and ti + 1 < tokens.size() \
				and str(tokens[ti + 1].kind) == "open" \
				and str(tokens[ti + 1].text) == "(" \
				and (ti == 0
					or str(tokens[ti - 1].kind) != "dot"):
			has_len = true
	for ti in tokens.size():
		# "x not in y": Expression cannot parse it, the
		# parser below models it as one comparison and
		# generation spells it not (x in y).
		if ti + 2 < tokens.size() \
				and str(tokens[ti].kind) in ["ident",
					"num", "str", "close"] \
				and str(tokens[ti].text) not in ["and",
					"or", "not", "in", "is", "as"] \
				and str(tokens[ti + 1].kind) == "ident" \
				and str(tokens[ti + 1].text) == "not" \
				and str(tokens[ti + 2].kind) == "ident" \
				and str(tokens[ti + 2].text) == "in":
			has_not_in = true
	# force_guard: a static call (Color.html) beside
	# and/or needs the dead-branch markers too, or
	# "hp > 0 and Color.html(name) == Color.RED"
	# judged the invalid color on the guarded row.
	if not has_div and not has_len and not has_shift \
			and not has_pow and not has_not_in \
			and not (has_logic and has_index) \
			and not (force_guard and has_logic):
		return {"ok": true, "text": text, "has_guard": false}
	var state := {"tokens": tokens, "pos": 0, "ok": true}
	var node: Dictionary = _guard_parse_expr(state)
	if not bool(state.ok) \
			or int(state.pos) != tokens.size():
		if has_div or has_not_in:
			return {"ok": false, "text": text,
				"has_guard": true,
				"why": "not in" if has_not_in
					and not has_div else ""}
		return {"ok": true, "text": text, "has_guard": false}
	return {"ok": true, "has_guard": true,
		"text": _guard_gen(node, guard_name, has_len)}

static func _guard_tokens(text: String) -> Array:
	var numbers := {}
	for tok in _formula_number_tokens(text):
		numbers[int(tok.start)] = int(tok.end)
	var tokens: Array = []
	var i := 0
	var n := text.length()
	while i < n:
		var ch := text[i]
		if ch in " \t\r\n\u000b\u000c":
			i += 1
			continue
		if numbers.has(i):
			var end := int(numbers[i])
			tokens.append({"kind": "num",
				"text": text.substr(i, end - i)})
			i = end
			continue
		if ch == "\"" or ch == "'":
			var j := i + 1
			while j < n:
				if text[j] == "\\":
					j += 1
				elif text[j] == ch:
					break
				j += 1
			j = mini(j + 1, n)
			tokens.append({"kind": "str",
				"text": text.substr(i, j - i)})
			i = j
			continue
		if ch.is_valid_identifier() and not ch.is_valid_int():
			var j := i
			while j < n and (text[j].is_valid_identifier()
					or text[j].is_valid_int()):
				j += 1
			tokens.append({"kind": "ident",
				"text": text.substr(i, j - i)})
			i = j
			continue
		var multi := ""
		for op in ["**", "<<", ">>", "<=", ">=", "==", "!=",
				"&&", "||", "+=", "-=", "*=", "/=", "%=",
				":=", "->"]:
			if text.substr(i, 2) == op:
				multi = op
				break
		if multi != "":
			tokens.append({"kind": "op", "text": multi})
			i += 2
			continue
		var kind := "op"
		if ch in "([{":
			kind = "open"
		elif ch in ")]}":
			kind = "close"
		elif ch in ",:;":
			kind = "sep"
		elif ch == ".":
			kind = "dot"
		tokens.append({"kind": kind, "text": ch})
		i += 1
	return tokens

static func _guard_peek(state: Dictionary) -> Dictionary:
	var tokens: Array = state.tokens
	return tokens[int(state.pos)] \
		if int(state.pos) < tokens.size() else {}

static func _guard_at(state: Dictionary, kind: String,
		texts: Array) -> String:
	var tok := _guard_peek(state)
	if not tok.is_empty() and str(tok.kind) == kind \
			and str(tok.text) in texts:
		state.pos = int(state.pos) + 1
		return str(tok.text)
	return ""

static func _guard_binary(op: String, left: Dictionary,
		right: Dictionary) -> Dictionary:
	return {"kind": "binary", "op": op,
		"left": left, "right": right}

static func _guard_parse_expr(state: Dictionary) -> Dictionary:
	return _guard_parse_or(state)

static func _guard_parse_or(state: Dictionary) -> Dictionary:
	var left := _guard_parse_and(state)
	while bool(state.ok):
		var op := _guard_at(state, "op", ["||"])
		if op == "":
			op = _guard_at(state, "ident", ["or"])
		if op == "":
			break
		left = _guard_binary(op, left, _guard_parse_and(state))
	return left

static func _guard_parse_and(state: Dictionary) -> Dictionary:
	var left := _guard_parse_not(state)
	while bool(state.ok):
		var op := _guard_at(state, "op", ["&&"])
		if op == "":
			op = _guard_at(state, "ident", ["and"])
		if op == "":
			break
		left = _guard_binary(op, left, _guard_parse_not(state))
	return left

## "not" and "!" bind looser than comparison and
## division but tighter than "and" in Expression
## (not 1 == 2 is not(1 == 2), !0 / 2 is !(0 / 2),
## not true and false is (not true) and false) — parsing
## them as mul-level unary changed those meanings.
static func _guard_parse_not(state: Dictionary) -> Dictionary:
	var op := _guard_at(state, "ident", ["not"])
	if op == "":
		op = _guard_at(state, "op", ["!"])
	if op != "":
		return {"kind": "unary", "op": op,
			"arg": _guard_parse_not(state)}
	return _guard_parse_compare(state)

static func _guard_parse_compare(
		state: Dictionary) -> Dictionary:
	var left := _guard_parse_bitor(state)
	while bool(state.ok):
		var op := _guard_at(state, "op",
			["==", "!=", "<", ">", "<=", ">="])
		if op == "":
			op = _guard_at(state, "ident", ["in", "is", "as"])
		if op == "":
			# "x not in y": two word tokens, one operator.
			var tok := _guard_peek(state)
			var tokens: Array = state.tokens
			var at := int(state.pos)
			if str(tok.get("kind", "")) == "ident" \
					and str(tok.get("text", "")) == "not" \
					and at + 1 < tokens.size() \
					and str(tokens[at + 1].kind) == "ident" \
					and str(tokens[at + 1].text) == "in":
				state.pos = at + 2
				op = "not in"
		if op == "":
			break
		left = _guard_binary(op, left, _guard_parse_bitor(state))
	return left

static func _guard_parse_bitor(state: Dictionary) -> Dictionary:
	var left := _guard_parse_bitxor(state)
	while bool(state.ok):
		var op := _guard_at(state, "op", ["|"])
		if op == "":
			break
		left = _guard_binary(op, left,
			_guard_parse_bitxor(state))
	return left

static func _guard_parse_bitxor(state: Dictionary) -> Dictionary:
	var left := _guard_parse_bitand(state)
	while bool(state.ok):
		var op := _guard_at(state, "op", ["^"])
		if op == "":
			break
		left = _guard_binary(op, left,
			_guard_parse_bitand(state))
	return left

static func _guard_parse_bitand(state: Dictionary) -> Dictionary:
	var left := _guard_parse_shift(state)
	while bool(state.ok):
		var op := _guard_at(state, "op", ["&"])
		if op == "":
			break
		left = _guard_binary(op, left, _guard_parse_shift(state))
	return left

static func _guard_parse_shift(state: Dictionary) -> Dictionary:
	var left := _guard_parse_add(state)
	while bool(state.ok):
		var op := _guard_at(state, "op", ["<<", ">>"])
		if op == "":
			break
		left = _guard_binary(op, left, _guard_parse_add(state))
	return left

static func _guard_parse_add(state: Dictionary) -> Dictionary:
	var left := _guard_parse_mul(state)
	while bool(state.ok):
		var op := _guard_at(state, "op", ["+", "-"])
		if op == "":
			break
		left = _guard_binary(op, left, _guard_parse_mul(state))
	return left

static func _guard_parse_mul(state: Dictionary) -> Dictionary:
	var left := _guard_parse_unary(state)
	while bool(state.ok):
		var op := _guard_at(state, "op", ["*", "/", "%"])
		if op == "":
			break
		left = _guard_binary(op, left, _guard_parse_unary(state))
	return left

static func _guard_parse_unary(state: Dictionary) -> Dictionary:
	var op := _guard_at(state, "op", ["-"])
	if op != "":
		# Unary binds looser than power in Expression
		# (-2 ** 2 is -(2 ** 2), 10 / -2 ** 2 divides by
		# -4): the operand is a full unary/power chain.
		return {"kind": "unary", "op": op,
			"arg": _guard_parse_unary(state)}
	return _guard_parse_power(state)

static func _guard_parse_power(state: Dictionary) -> Dictionary:
	var left := _guard_parse_postfix(state)
	while bool(state.ok):
		var op := _guard_at(state, "op", ["**"])
		if op == "":
			break
		left = _guard_binary(op, left,
			_guard_parse_postfix(state))
	return left

static func _guard_parse_postfix(
		state: Dictionary) -> Dictionary:
	var node := _guard_parse_primary(state)
	while bool(state.ok):
		if _guard_at(state, "dot", ["."]) != "":
			var name_tok := _guard_peek(state)
			if str(name_tok.get("kind", "")) != "ident":
				state.ok = false
				break
			state.pos = int(state.pos) + 1
			node = {"kind": "prop", "base": node,
				"name": str(name_tok.text)}
		elif _guard_at(state, "open", ["["]) != "":
			var index := _guard_parse_expr(state)
			if _guard_at(state, "close", ["]"]) == "":
				state.ok = false
				break
			node = {"kind": "index", "base": node,
				"index": index}
		elif _guard_at(state, "open", ["("]) != "":
			var args := _guard_parse_list(state, ")")
			node = {"kind": "call", "func": node, "args": args}
		else:
			break
	return node

## Comma-separated expressions up to the closing token
## (already-opened call parens / array brackets); a
## trailing comma is legal in both.
static func _guard_parse_list(state: Dictionary,
		closer: String) -> Array:
	var items: Array = []
	if _guard_at(state, "close", [closer]) != "":
		return items
	while bool(state.ok):
		items.append(_guard_parse_expr(state))
		if _guard_at(state, "close", [closer]) != "":
			break
		if _guard_at(state, "sep", [","]) == "":
			state.ok = false
			break
		if _guard_at(state, "close", [closer]) != "":
			break
	return items

static func _guard_parse_primary(
		state: Dictionary) -> Dictionary:
	var tok := _guard_peek(state)
	if tok.is_empty():
		state.ok = false
		return {"kind": "leaf", "text": ""}
	var kind := str(tok.kind)
	var text := str(tok.text)
	if kind in ["num", "str"]:
		state.pos = int(state.pos) + 1
		return {"kind": "leaf", "text": text}
	if kind == "ident":
		if text in ["and", "or", "in", "is", "as", "not"]:
			state.ok = false
			return {"kind": "leaf", "text": text}
		state.pos = int(state.pos) + 1
		return {"kind": "leaf", "text": text}
	if kind == "open" and text == "(":
		state.pos = int(state.pos) + 1
		var inner := _guard_parse_expr(state)
		if _guard_at(state, "close", [")"]) == "":
			state.ok = false
		return {"kind": "paren", "arg": inner}
	if kind == "open" and text == "[":
		state.pos = int(state.pos) + 1
		return {"kind": "array",
			"elems": _guard_parse_list(state, "]")}
	if kind == "open" and text == "{":
		state.pos = int(state.pos) + 1
		var entries: Array = []
		if _guard_at(state, "close", ["}"]) == "":
			while bool(state.ok):
				var key := _guard_parse_expr(state)
				var sep := _guard_at(state, "sep", [":"])
				if sep == "":
					sep = _guard_at(state, "op", ["="])
				if sep == "":
					state.ok = false
					break
				var value := _guard_parse_expr(state)
				entries.append([key, sep, value])
				if _guard_at(state, "close", ["}"]) != "":
					break
				if _guard_at(state, "sep", [","]) == "":
					state.ok = false
					break
				if _guard_at(state, "close", ["}"]) != "":
					break
		return {"kind": "dict", "entries": entries}
	state.ok = false
	return {"kind": "leaf", "text": text}

static func _guard_gen(node: Dictionary,
		guard_name: String,
		rewrite_len: bool = false) -> String:
	match str(node.kind):
		"leaf":
			return str(node.text)
		"paren":
			return "(" + _guard_gen(node.arg, guard_name,
				rewrite_len) + ")"
		"unary":
			return "(" + str(node.op) \
				+ (" " if str(node.op) == "not" else "") \
				+ _guard_gen(node.arg, guard_name,
					rewrite_len) + ")"
		"binary":
			var left := _guard_gen(node.left, guard_name,
				rewrite_len)
			var right := _guard_gen(node.right, guard_name,
				rewrite_len)
			if str(node.op) == "/":
				return "(%s.sdiv(%s, %s))" \
					% [guard_name, left, right]
			if str(node.op) == "%":
				return "(%s.smod(%s, %s))" \
					% [guard_name, left, right]
			if str(node.op) == "<<":
				return "(%s.shl(%s, %s))" \
					% [guard_name, left, right]
			if str(node.op) == ">>":
				return "(%s.shr(%s, %s))" \
					% [guard_name, left, right]
			if str(node.op) == "**":
				return "(%s.spow(%s, %s))" \
					% [guard_name, left, right]
			if str(node.op) == "not in":
				return "(not (%s in %s))" % [left, right]
			if str(node.op) in ["and", "&&", "or", "||"]:
				# Markers make the right side's divisions
				# dead when the left side already decides
				# the result (Expression evaluates both
				# sides; GDScript would not).
				return "(%s.begin_logic(%s, %s) %s %s.end_logic(%s))" \
					% [guard_name, left,
						"true" if str(node.op) in ["and", "&&"]
							else "false",
						str(node.op), guard_name, right]
			return "(%s %s %s)" % [left, str(node.op), right]
		"prop":
			return _guard_gen_base(node.base, guard_name,
				rewrite_len) + "." + str(node.name)
		"index":
			return "(%s.index_of(%s, %s))" % [guard_name,
				_guard_gen(node.base, guard_name,
					rewrite_len),
				_guard_gen(node.index, guard_name,
					rewrite_len)]
		"call":
			var arg_texts: Array = []
			for arg in node.args:
				arg_texts.append(_guard_gen(arg, guard_name,
					rewrite_len))
			if rewrite_len and node.args.size() == 1 \
					and str(node.func.kind) == "leaf" \
					and str(node.func.text) == "len":
				return "(%s.len_of(%s))" \
					% [guard_name, arg_texts[0]]
			return _guard_gen_base(node.func, guard_name,
				rewrite_len) \
				+ "(" + ", ".join(arg_texts) + ")"
		"array":
			var elem_texts: Array = []
			for elem in node.elems:
				elem_texts.append(_guard_gen(elem, guard_name,
					rewrite_len))
			return "[" + ", ".join(elem_texts) + "]"
		"dict":
			var entry_texts: Array = []
			for entry in node.entries:
				entry_texts.append(
					_guard_gen(entry[0], guard_name,
						rewrite_len)
					+ str(entry[1]) + " "
					+ _guard_gen(entry[2], guard_name,
						rewrite_len))
			return "{" + ", ".join(entry_texts) + "}"
	return ""

static func _guard_gen_base(node: Dictionary,
		guard_name: String,
		rewrite_len: bool = false) -> String:
	var text := _guard_gen(node, guard_name, rewrite_len)
	return text if str(node.kind) in ["leaf", "prop",
		"index", "call", "paren", "array", "dict"] \
		else "(" + text + ")"

## Set one column on these rows from a formula over the row's own
## cells — the derived-column / progression-curve pass bulk set/add/
## scale cannot express ("price = damage * 2 + 10",
## "hp = 100 * pow(1.15, row_index)"). Every column name is a
## variable holding that row's coerced cell (draft "12" reads 12, a
## missing cell its default), plus row_id, row_index (0-based, in
## the order row_ids were given) and row_number (1-based) unless a
## column already has that name. GDScript expression syntax incl.
## utility functions (pow/min/max/clamp/round/…) and the common
## type constants (Color.RED, Vector2.ZERO). The GDScript
## ternary is refused: Godot's Expression parses "a if c else b"
## but silently always returns a — use ["common", "rare"]
## [int(damage > 10)] instead. The target column reads
## its pre-edit value on every row. Results are coerced and checked
## against the column rules like any bulk edit — a float result for
## an int column rounds to the nearest integer, as scale does — and
## the whole batch is all-or-nothing: one row failing (bad formula,
## division by zero, rule break) changes nothing and names the row.
## An arithmetic-only int formula whose result wraps past 64 bits
## is refused the same way (see _formula_int_overflow for the
## exact reach); other formulas keep GDScript wrap semantics.
## Division/modulo by -1 at int64-min, which crashes the
## engine inside Expression, is refused by name before it
## can execute (see _DivGuard). and/or guard as in
## GDScript: a division or index in the branch the
## left side already decided ("hp != 0 and 100 / hp
## > 2", "len(tags) > 0 and tags[0] == ...") does not
## refuse, even though Expression evaluates both
## sides. A null result (a void call like append())
## refuses by name instead of silently clearing the
## cell; return "" / [] to clear on purpose.
## len(x) works as in GDScript (string/array/dictionary)
## unless a column is named len, which binds the cell.
## ~x, a signed ** exponent (2.0 ** -level), shifting
## a negative value, x not in y, a StringName literal
## (&"rare") and a float literal ending in a dot
## (5. + damage) work as in GDScript too, though
## Expression parses/executes none of them; a negative
## shift count refuses by name (GDScript would mask it).
## The formula is the caller's own expression, evaluated in-process
## like their GDScript; it is never stored in the table. "" = ok.
func apply_formula(row_ids: Array, col_name: String, formula: String) -> String:
	var col := _live_column(col_name)
	if col.is_empty(): return "No such column: " + col_name
	var text := formula.strip_edges()
	if text.is_empty(): return "Formula is empty"
	if text.length() > 2000: return "Formula is too long (2000 characters max)"
	# A referenced column whose name Expression cannot bind
	# (PI/true/pow/if/…) would read the keyword, constant or
	# function instead of the cell — refuse by name instead of
	# silently writing the wrong value. Unreferenced columns
	# with such names do not block the formula.
	var col_name_set := {}
	for c in columns:
		if c is Dictionary:
			var cn := _name_text(c.get("name", ""))
			if cn != "": col_name_set[cn] = true
	# GDScript type constants (Color.RED, Vector2.ZERO)
	# do not parse in Expression; rewrite the common
	# ones to constructor form (see DatumFormula). A type
	# name that is also a column is left for the check
	# below to refuse by name.
	text = DatumFormula._formula_type_constants(text,
		col_name_set)
	# Static type methods (Color.html, String.num,
	# Basis.from_euler) and char() do not parse/bind
	# in Expression either; they rewrite to guard
	# calls (see DatumFormula), so the guard name is
	# picked now, colliding with neither a column
	# nor a word the formula itself reads.
	var guard_name := "__datum_div_guard"
	while col_name_set.has(guard_name) \
			or text.contains(guard_name):
		guard_name += "_"
	var statics := DatumFormula._formula_type_statics(
		text, col_name_set, guard_name)
	text = str(statics.text)
	var has_statics := bool(statics.has_statics)
	# Void / side-effect globals refuse before
	# anything executes: str(seed(1)) stored
	# "<null>" text and [print("x"), hp][1] printed
	# three times while checking (see DatumFormula).
	var void_call := DatumFormula._formula_void_call(text)
	if void_call != "":
		if void_call == "weakref":
			return "weakref() cannot be used in a formula: it reaches a live object, and str() of it stored \"<WeakRef#...>\" text; a formula must only produce a cell value"
		return "%s() cannot be used in a formula: it returns nothing and has a side effect, so the formula would store \"<null>\" text or run it several times while checking; a formula must only produce a cell value" % void_call
	# GDScript ~x and a signed ** exponent do not parse
	# in Expression either; rewrite them the same way
	# (see DatumFormula) so every later scan — words,
	# literals, conversion sites, overflow shadow —
	# judges the form that actually executes.
	text = DatumFormula._formula_gdscript_operators(text)
	# Bracket depth is not bounded by the length cap, and
	# the overflow shadow parser recurses per level: ~150
	# nested brackets stack-overflowed it (SCRIPT ERROR)
	# while the result still stored. Refuse by name.
	var nesting_issue := _formula_nesting_issue(text)
	if nesting_issue != "": return nesting_issue
	var formula_words := _formula_words(text)
	for word in formula_words:
		# A column named row_id/row_index/row_number shadows
		# the formula builtin of the same name (the extras
		# below are only added when no such column exists), so
		# row_id in a formula read the cell and the row id was
		# unreachable — silently. Refuse the ambiguous name.
		if col_name_set.has(word) and word in ["row_id",
				"row_index", "row_number"]:
			return "Column '%s' cannot be a formula variable: the name is also the formula builtin %s, so the formula would read the cell instead of the %s; rename the column to use it in a formula" % [word, word, word.replace("_", " ")]
		# if/else/elif bind as bare inputs, but in a formula they
		# are ternary syntax first — a reference to such a column
		# cannot be told apart from a ternary, so it is refused
		# with the same message instead of the ternary one.
		if col_name_set.has(word) and (word in ["if", "else", "elif"]
				or not _formula_name_binds(word)):
			return "Column '%s' cannot be a formula variable: the name is a GDScript keyword, constant or function, so the formula would read that instead of the cell; rename the column to use it in a formula" % word
	if _formula_has_ternary(text):
		return "The ternary (a if condition else b) is not supported" \
			+ " — it would silently always pick a. Use" \
			+ " [b, a][int(condition)] instead"
	# Out-of-range numeric literals wrap/clamp/flush silently in
	# Expression (9223372036854775808 reads as int64 min,
	# 0xFFFFFFFFFFFFFFFF clamps to max with an engine ERROR,
	# 1e-999 stores 0 with an engine WARNING) — refuse by name
	# before the parser ever sees them, like the JSON guards.
	var literal_issue := _formula_literal_issue(text)
	if literal_issue != "": return literal_issue
	# Expression parses the first complete expression and
	# silently ignores the rest (".5e" wrote 5.0, "2n" wrote
	# 2, "n + 1 2" dropped the 2) — refuse adjacent values.
	var junk_issue := _formula_trailing_junk(text)
	if junk_issue != "": return junk_issue
	var t := _bulk_targets(row_ids)
	if not t.ok: return str(t.error)
	# Variable names in column order; a hand-edited schema can hold
	# duplicate/blank names, and Expression inputs must be unique.
	var names: Array = []
	var name_cols: Array = []
	for c in columns:
		if not (c is Dictionary): continue
		var n := _name_text(c.get("name", ""))
		if n.is_empty() or names.has(n): continue
		names.append(n)
		name_cols.append(c)
	var extras: Array = []
	for extra in ["row_id", "row_index", "row_number"]:
		if not names.has(extra):
			names.append(extra)
			extras.append(extra)
	# Only referenced columns are coerced per row: every column would
	# otherwise coerce on every row, so a wide table paid 40 array coercions
	# per row for "n + 1". _formula_words names exactly the variable
	# positions; a column named only as a call (pow(...)), a property
	# (.length) or a dict key is not a variable read, and its input slot
	# stays null. The overflow shadow reads the same slots, so it judges the
	# same values.
	var referenced := {}
	for word in formula_words:
		referenced[str(word)] = true
	var expr := Expression.new()
	# A `not in` formula does not parse in Expression at
	# all; the guard rewrite below spells it not (x in y),
	# so a parse failure is only final once the guard
	# has had its chance to rewrite the shape.
	var parse_error := ""
	if expr.parse(text, PackedStringArray(names)) != OK:
		parse_error = expr.get_error_text()
	# Division guard (see _DivGuard): rewrite / and % to
	# recorder calls before anything executes — the real
	# execute below and the conversion-site argument
	# evaluations alike (int(damage / -1) judged its
	# argument by executing it, crash included). The
	# guard name was picked above, before the statics
	# rewrite started spelling it.
	var rewrite_len := not col_name_set.has("len")
	var guarded := _formula_guard_division(text, guard_name,
		rewrite_len, has_statics)
	if not bool(guarded.ok):
		if parse_error != "":
			return "Formula does not parse: " + parse_error
		return "Formula division/modulo shape cannot be " \
			+ "checked safely before it runs (int64-min " \
			+ "divided by -1 crashes the engine); simplify " \
			+ "the division or add parentheses around it"
	var has_guard := bool(guarded.has_guard) \
		or has_statics
	var div_guard: _DivGuard = _DivGuard.new() if has_guard \
		else null
	if has_guard:
		var guarded_expr := Expression.new()
		var guarded_names := names.duplicate()
		guarded_names.append(guard_name)
		if guarded_expr.parse(str(guarded.text),
				PackedStringArray(guarded_names)) != OK:
			if parse_error != "" and not has_statics:
				return "Formula does not parse: " \
					+ parse_error
			if has_statics:
				return "Formula does not parse: " \
					+ guarded_expr.get_error_text()
			return "Formula division/modulo shape cannot be " \
				+ "checked safely before it runs (int64-min " \
				+ "divided by -1 crashes the engine); " \
				+ "simplify the division or add parentheses " \
				+ "around it"
		expr = guarded_expr
	elif parse_error != "":
		return "Formula does not parse: " + parse_error
	var type := _name_text(col.get("type", ""))
	# Overflow shadow prepared lazily on the first int
	# result and reused for every row (see DatumFormula).
	var overflow_prepared := {}
	# String -> number conversion sites, judged per row
	# before the real execute can clamp/garble/noise
	# (int("999...") stored int64-max with an engine
	# ERROR, int("0x10") stored 10, float("inf") 0).
	var formula_types := {}
	for ci in name_cols.size():
		formula_types[names[ci]] = _name_text(
			(name_cols[ci] as Dictionary).get("type", ""))
	formula_types["row_id"] = "string"
	# Judged sites and the overflow shadow evaluate
	# subexpressions of the rewritten text, so they
	# need the guard name/input too when a static
	# call is present (String.num_int64(hp * 4) at
	# hp = 2^62 wrapped inside the call).
	var judged_names := names.duplicate()
	if has_statics:
		judged_names.append(guard_name)
	var conversion_sites := DatumFormula \
		._formula_conversion_prepare(text,
			judged_names, formula_types)
	if has_guard:
		# Judged arguments execute before the real formula,
		# so a division inside one gets the same guard
		# rewrite; arguments without a division keep their
		# original parse (extra inputs are ignored).
		var guarded_names2 := names.duplicate()
		guarded_names2.append(guard_name)
		for site in conversion_sites:
			var site_args: Array = site.get("args", [])
			var site_exprs: Array = site.get("exprs", [])
			for ai in site_exprs.size():
				if site_exprs[ai] == null \
						or ai >= site_args.size():
					continue
				var arg_guarded := _formula_guard_division(
					str(site_args[ai]).strip_edges(),
					guard_name, rewrite_len, has_statics)
				if not bool(arg_guarded.ok):
					return "Formula division/modulo shape " \
						+ "cannot be checked safely before " \
						+ "it runs (int64-min divided by -1 " \
						+ "crashes the engine); simplify " \
						+ "the division or add parentheses " \
						+ "around it"
				if not bool(arg_guarded.has_guard):
					continue
				var arg_expr := Expression.new()
				if arg_expr.parse(str(arg_guarded.text),
						PackedStringArray(guarded_names2)) != OK:
					return "Formula division/modulo shape " \
						+ "cannot be checked safely before " \
						+ "it runs (int64-min divided by -1 " \
						+ "crashes the engine); simplify " \
						+ "the division or add parentheses " \
						+ "around it"
				site_exprs[ai] = arg_expr
			site["exprs"] = site_exprs
	var plan: Array = []  # [row Dictionary, new value], applied only if all pass
	var formula_changed := false
	var formula_issue_needed := _issue_check_needed(col)
	var formula_ctx := _cell_ctx(col)
	for idx in t.ids.size():
		var rid: String = t.ids[idx]
		var r: Dictionary = t.rows[idx]
		if _values_corrupt(r):
			return "%s.%s: values is not an object" % [rid, col_name]
		var inputs: Array = []
		inputs.resize(names.size())
		var placeholder_issue := ""
		for ci in name_cols.size():
			if not referenced.has(names[ci]):
				continue
			var c: Dictionary = name_cols[ci]
			var raw = _cell_view(r, c)
			var coerced := coerce(raw, c)
			# An un-coercible draft stays raw: a formula that never
			# touches it still runs, one that does fails by row.
			# But the bounded copy of a cyclic / too-deep /
			# shared-DAG draft carries "<circular>"-style
			# placeholders, and an identity formula stored
			# the placeholder back as valid data, laundering
			# the corrupt cell clean. Refuse that read.
			if coerced.ok:
				inputs[ci] = coerced.value
			else:
				var raw_copy: Variant = _deep_copy(raw)
				if placeholder_issue == "" and DatumFormula \
						._placeholder_introduced(raw, raw_copy):
					placeholder_issue = "formula reads %s, whose stored value is cyclic or nested too deep to copy exactly; fix that cell first" % names[ci]
				inputs[ci] = raw_copy
		for ei in extras.size():
			var extra: String = extras[ei]
			inputs[name_cols.size() + ei] = rid \
				if extra == "row_id" \
				else idx if extra == "row_index" else idx + 1
		var exec_inputs := inputs
		if has_guard:
			exec_inputs = inputs.duplicate()
			exec_inputs.append(div_guard)
			div_guard.reset()
		if not conversion_sites.is_empty():
			var conv_issue := DatumFormula \
				._formula_conversion_issue(
					conversion_sites, exec_inputs)
			if conv_issue != "":
				return "%s.%s: %s" % [rid, col_name,
					conv_issue]
			if has_guard and div_guard.issue != "":
				# A division inside a judged argument hit
				# the crash pair / zero / invalid operands;
				# the real execute would hit it too.
				return "%s.%s: formula failed: %s" \
					% [rid, col_name, div_guard.issue]
		if has_guard:
			div_guard.reset()
		# After the judged sites, so their specific
		# refusals (encode_var on a cyclic cell) keep
		# priority over this aggregate one.
		if placeholder_issue != "":
			return "%s.%s: %s" % [rid, col_name,
				placeholder_issue]
		var result: Variant = expr.execute(exec_inputs, null, false)
		if has_guard and div_guard.issue != "":
			return "%s.%s: formula failed: %s" \
				% [rid, col_name, div_guard.issue]
		if expr.has_execute_failed():
			var why := expr.get_error_text()
			# int/int and int%int are valid operands; the
			# engine's "Invalid operands" here only ever
			# means the divisor was zero.
			if why.contains("int and int") and (why.contains(
					"Invalid operands to operator /") or why.contains(
					"Invalid operands to operator %")):
				why = "division by zero"
			# A wrong static call names the guard method ("On call to
			# 'color_html':"); spell it back as the user wrote it.
			if has_statics:
				for static_key in DatumFormula._TYPE_STATICS:
					why = why.replace(
						"'" + str(DatumFormula
						._TYPE_STATICS[static_key]) + "'",
						"'" + str(static_key) + "'")
				why = why.replace("'char_of'", "'char'")
			if why.contains("self can't be used"):
				why = "unknown name (variables are the column names" \
					+ (", " + ", ".join(extras) if not extras.is_empty() else "") + ")"
			return "%s.%s: formula failed: %s" % [rid, col_name, why]
		if result == null:
			# A void call (tags.append("x"), sort(), …)
			# or a bare null: coerce reads null as the
			# empty value for string/array/ref/curve/…
			# targets, so the formula silently cleared
			# the cell and reported success — the exact
			# opposite of what append() was written to
			# do. A formula must produce a value;
			# clearing on purpose returns "" / [].
			return "%s.%s: formula result is null — a void call (append(), sort(), ...) returns nothing, and storing it would silently clear the cell; return a value (\"\" or [] to clear on purpose)" \
				% [rid, col_name]
		if result is Object:
			return "%s.%s: formula result is not a cell value: %s" \
				% [rid, col_name, _bounded_text(result)]
		# A Dictionary result is a cell value for struct /
		# curve / gradient / random_range targets (identity
		# "s" and literals {"x": 9} were refused outright);
		# coerce below judges it against the column, like
		# every other result shape.
		# Whole nested content, not just the top level:
		# an array of eleven 90k strings stored 990k
		# characters in one cell under the old check.
		if DatumFormula._result_too_large(result, 100000):
			return "%s.%s: formula result is unreasonably large" % [rid, col_name]
		# A float result can still carry an int wrap
		# (n * 4 + 0.0 stored 0.0, float(b) + n * 4 stored
		# 1), and a string/array/dict result can carry
		# one too (str(n * 4), [min(n * 4, 5)]): judge
		# every result, the recorder speaks for the
		# non-numeric shapes.
		if overflow_prepared.is_empty():
			overflow_prepared = _formula_overflow_prepare(
				text, judged_names)
		if _formula_overflow_check(overflow_prepared,
				exec_inputs if has_statics else inputs,
				result):
			return "%s.%s: formula result out of 64-bit range" \
				% [rid, col_name]
		if type in ["int", "float"] and result is float \
				and not is_finite(result):
			# hp / 0.0, sqrt(-1), log(0): coerce named the
			# stored form ("not an int in 64-bit range: inf")
			# instead of the math that produced it.
			return "%s.%s: formula result is not a finite number (%s) — check for division by zero or invalid math" \
				% [rid, col_name,
				"NaN" if is_nan(result) else "infinity"]
		if type == "int" and result is float and is_finite(result):
			result = roundf(result)
		var res := coerce(result, col)
		if not res.ok: return "%s.%s: %s" % [rid, col_name, res.error]
		if formula_issue_needed:
			var issue := cell_issue(col, res.value, formula_ctx)
			if issue != "":
				return "%s.%s: %s" % [rid, col_name, issue]
		if not _cell_already(r, col, res.value):
			formula_changed = true
		plan.append([r, res.value])
	if not formula_changed:
		return ""  # identity formula: no changed spam
	var dup_issue := _unique_rows_bulk_issue(col, t.ids, plan)
	if dup_issue != "": return dup_issue
	for step in plan:
		var r: Dictionary = step[0]
		if not (r.get("values") is Dictionary): r["values"] = {}
		(r["values"] as Dictionary)[col_name] = \
			_deep_copy(step[1])
	emit_changed(); return ""

## Duplicate each of these rows (copies appended, ids uniquified as
## duplicate_row does; a repeated id makes a copy per occurrence).
## {ok, error, ids=new row ids in input order}.
## A source whose stored values cannot be copied refuses the whole
## batch before any copy is made.
func duplicate_rows(p_row_ids: Array) -> Dictionary:
	# Not _bulk_targets: its dedupe ate a repeated id, so
	# duplicate_rows(["a", "a"]) silently made one copy.
	# Each input occurrence is one copy, ids in input
	# order; an unknown id still refuses the whole batch.
	var t := {"ok": true, "error": "", "ids": [], "rows": []}
	if p_row_ids.is_empty():
		return {"ok": false, "error": "No rows selected",
			"ids": []}
	for rid_in in p_row_ids:
		var rid := _name_text(rid_in)
		var found := _lookup_row(rid)
		if found.is_empty():
			return {"ok": false,
				"error": "No such row: " + rid, "ids": []}
		t.ids.append(rid)
		t.rows.append(found)
	# Build every copy's values first (all-or-nothing): the old
	# path pre-validated with get_row()+coerce per cell, then
	# duplicate_row() deep-copied the row again and add_row()
	# coerced every cell a second time. Values built here are
	# exactly what that path stored: stored cells coerced,
	# missing cells as their default view, unknown stored keys
	# refused (add_row refused them) before any copy lands.
	var views := _column_views()
	var names: Array = views[0]
	var defaults: Array = views[1]
	var name_set := {}
	for n in names:
		if str(n) != "": name_set[str(n)] = true
	var planned: Array = []  # values Dictionary per source, input order
	for idx in t.ids.size():
		var rid: String = t.ids[idx]
		var src: Dictionary = t.rows[idx]
		if _values_corrupt(src):
			# Copying read every cell as its default and reported
			# ok, silently dropping whatever the corrupt values
			# held — the false-success the other write actions
			# refuse . The batch adds nothing.
			return {"ok": false,
				"error": "Row %s: values is not an object" % rid,
				"ids": []}
		var vals = src.get("values", {})
		if vals is Dictionary:
			for k in vals.keys():
				if not name_set.has(_name_text(k)):
					return {"ok": false,
						"error": "Unknown column: " + _bounded_text(k), "ids": []}
		var copy_vals := {}
		var seen_cols := {}
		for ci in columns.size():
			var c = columns[ci]
			if not (c is Dictionary): continue
			var cn := str(names[ci])
			if cn == "": continue
			# Duplicate definitions (hand-edited schema; validate
			# flags them): first wins, like get_column/merge/
			# find_replace. Walking both re-coerced the copy
			# through the second definition (int 1 copied as
			# string "1", or the copy refused outright).
			if seen_cols.has(cn): continue
			seen_cols[cn] = true
			var raw = (vals as Dictionary)[cn] \
				if vals is Dictionary and (vals as Dictionary).has(cn) \
				else defaults[ci]
			var res := coerce(raw, c)
			if not res.ok:
				return {"ok": false, "error": "%s.%s: %s" % [rid, cn, res.error], "ids": []}
			copy_vals[cn] = res.value
		planned.append(copy_vals)
	# One id set for the whole batch, maintained as copies land:
	# rebuilding it from row_ids() per source (twice) made
	# duplicating 1,000 rows of a 10k table take ~36 s.
	var taken := {}
	for existing in row_ids():
		taken[DatumText._identity_key(str(existing))] = true
	var new_ids: Array = []
	for idx in t.ids.size():
		var rid: String = t.ids[idx]
		# Trim like duplicate_row (add_row strips the whole id): copying a
		# hand-edited " a " row would otherwise mint " a _copy", a new
		# whitespace id validate() flags.
		var nid := (rid + "_copy").strip_edges(); var i := 2
		while taken.has(DatumText._identity_key(nid)):
			nid = (rid + "_copy" + str(i)).strip_edges(); i += 1
		taken[DatumText._identity_key(nid)] = true
		var row := {"id": nid, "values": planned[idx]}
		rows.append(row)
		if is_same(rows, _index_rows) and _index_size == rows.size() - 1:
			_index_appended(nid, row)
		new_ids.append(nid)
	emit_changed()
	return {"ok": true, "error": "", "ids": new_ids}

## Remove every row whose id is in drop, in place. The old
## rows.filter() replaced the Array and orphaned the id
## index, so the next lookup rebuilt it whole — a
## remove/add loop on a 10k table paid a full rebuild per
## row. Few removals patch index positions instead; many
## compact the survivors in one pass (one remove_at per
## deleted row shifted the tail every time — deleting the
## first half of a 60k table was quadratic) and invalidate
## the index to rebuild lazily, once.
func _remove_dropped_rows(drop: Dictionary) -> void:
	var positions: Array = []
	for i in rows.size():
		var r = rows[i]
		if r is Dictionary:
			# Plain string ids (the norm) skip _name_text's
			# call + str() per row on a big table.
			var rid = r.get("id", "")
			if drop.has(rid if rid is String else _name_text(rid)):
				positions.append(i)
	if positions.is_empty(): return
	var index_live := is_same(rows, _index_rows) \
		and _index_size == rows.size()
	if positions.size() > 8:
		# One in-place compaction pass, same Array object:
		# positions are ascending, so a single pointer walk
		# copies each survivor at most once.
		var p := 0
		var w := 0
		for i in rows.size():
			if p < positions.size() and int(positions[p]) == i:
				p += 1
				continue
			rows[w] = rows[i]
			w += 1
		rows.resize(w)
		_index_size = -1
		return
	for k in range(positions.size() - 1, -1, -1):
		rows.remove_at(positions[k])
	if index_live and positions.size() <= 8:
		for rid in drop:
			_row_index.erase(rid)
			if _case_index_live:
				var case_e = _row_case_index.get(
					DatumText._identity_key(str(rid)))
				if case_e is Array and int(case_e[1]) == 1 \
						and str(case_e[0]) == str(rid):
					_row_case_index.erase(
						DatumText._identity_key(str(rid)))
				elif case_e is Array:
					# A variant/duplicate holder remains;
					# the next first spelling is a lazy
					# rebuild's job, exact index stays live.
					_case_index_live = false
		for entry in _row_index.values():
			if entry is Array and entry.size() >= 2:
				var shift := 0
				for p in positions:
					if p < int(entry[0]): shift += 1
				if shift > 0: entry[0] = int(entry[0]) - shift
		_index_size = rows.size()
	else:
		_index_size = -1

## Delete exactly these rows. "" = ok; a missing id refuses the batch
## instead of deleting the rest and reporting success.
func remove_rows(row_ids: Array) -> String:
	var t := _bulk_targets(row_ids)
	if not t.ok: return str(t.error)
	var drop := {}
	for rid in t.ids: drop[rid] = true
	_remove_dropped_rows(drop)
	emit_changed(); return ""

## "" ok, otherwise why nothing was removed. (Was void before ;
## callers ignoring the result are unaffected.)
func remove_column(col_name: String) -> String:
	if not has_column(col_name): return "No such column: " + col_name
	columns = columns.filter(func(c): return not (c is Dictionary) or _name_text(c.get("name","")) != col_name)
	for r in rows:
		if r is Dictionary and r.get("values") is Dictionary:
			(r["values"] as Dictionary).erase(col_name)
	# Rules for a deleted column can never match again; drop
	# them instead of carrying dead rules in the file forever.
	# Only when the key is already there: minting
	# cond_rules=[] on a table that never carried editor_meta
	# made the file authoritative in the editor, silently
	# discarding the per-path lock/rules fallback for old
	# tables (and polluted JSON/diff with a meta change the
	# caller never made).
	if editor_meta.has("cond_rules") \
			and editor_meta["cond_rules"] is Array:
		editor_meta["cond_rules"] = \
			(editor_meta["cond_rules"] as Array).filter(
				func(rule): return not (rule is Dictionary) \
					or _name_text((rule as Dictionary).get(
						"column", "")) != col_name)
	emit_changed(); return ""

## Adds a row; values that cannot be coerced to their column type are
## refused (never silently replaced by a fallback), as are unknown
## column keys. Constraint violations (min/max/pattern/...) are stored
## and reported by validate(), matching the editor's draft-row flow.
func add_row(row_id: String, values: Dictionary = {}) -> String:
	row_id = row_id.strip_edges()
	if row_id.is_empty(): return "Row id is empty"
	var invisible := _id_invisible_issue(row_id)
	if invisible != "": return invisible
	if _has_row_fast(row_id): return "Duplicate row id: " + row_id
	var variant := _case_variant_of(row_id)
	if variant != "":
		return _case_variant_error(row_id, variant)
	# One schema scan for the key check : get_column
	# per supplied key re-scanned every column name for every
	# add_row, which a build loop pays rows x columns x keys.
	var known_cols := {}
	for c0 in columns:
		if c0 is Dictionary:
			known_cols[_name_text(c0.get("name", ""))] = true
	for k in values.keys():
		if not (k is String or k is StringName): return "Unknown column: " + _bounded_text(k)
		if not known_cols.has(str(k)): return "Unknown column: " + _bounded_text(k)
	var vals := {}
	var seen_cols := {}
	for c in columns:
		if not (c is Dictionary): continue
		# c["name"] on a nameless hand-edited column script-errored
		# and aborted add_row into returning "" (success) with no
		# row added; skip it like _row_dict does, validate() flags it.
		var n := _name_text(c.get("name", ""))
		if n.is_empty(): continue
		# Duplicate definitions: first wins, like every reader; the second
		# would otherwise re-coerce the stored cell through its own type
		# (int 1 stored as string "1").
		if seen_cols.has(n): continue
		seen_cols[n] = true
		if values.has(n):
			var res := coerce(values[n], c)
			if not res.ok: return "%s: %s" % [n, res.error]
			vals[n] = res.value
		else:
			# No value supplied: store what a missing cell reads
			# as (get_row/_default_view). Coercing the raw default
			# refused the row when the schema has no default key
			# or a bad one, while every reader showed the type
			# default; validate() still flags the bad default.
			vals[n] = _default_view(c)
	var row := {"id":row_id,"values":vals}
	rows.append(row)
	if is_same(rows, _index_rows) and _index_size == rows.size() - 1:
		_index_appended(row_id, row)
	emit_changed(); return ""

## "" ok, otherwise why nothing was removed. Removes every row with
## the id (duplicates only exist in hand-edited data; validate flags).
func remove_row(row_id: String) -> String:
	if not has_row(row_id): return "No such row: " + row_id
	_remove_dropped_rows({row_id: true})
	emit_changed(); return ""

func duplicate_row(row_id: String) -> String:
	# Through duplicate_rows, which coerces the STORED cells:
	# the old get_row + add_row path read a cyclic cell back as
	# its "<circular>" placeholder and stored that literal as a
	# valid element instead of refusing the corrupt source.
	var res := duplicate_rows([row_id])
	return "" if res.ok else str(res.error)

## Independent deep copy of the whole table (schema + rows), for
## "duplicate table" / branching a balance pass. The copy shares no
## Array/Dictionary with the original, so editing either never leaks
## into the other; it has no resource_path (unsaved) even when the
## original was loaded from a .tres. p_name defaults to "<name> Copy".
func duplicate_table(p_name: String = "") -> DatumTable:
	var t := DatumTable.new()
	t.table_name = p_name.strip_edges() if not p_name.strip_edges().is_empty() \
		else str(table_name) + " Copy"
	t.columns = _deep_copy_exact(columns)
	t.rows = _deep_copy_exact(rows)
	t.editor_meta = _deep_copy_exact(editor_meta)
	# The copy is missing whatever a wrong-typed load
	# refused, exactly like the source: it must not read
	# as a clean empty table either.
	t._load_type_issues = _load_type_issues.duplicate()
	return t

## A new empty table carrying this table's structure —
## Unreal's shared Row Structure in practice: every
## column with its type, default and rules, deep-copied,
## zero rows. The editor's New Table dialog offers it as
## "Schema from existing table…". Lock / conditional
## rules (editor_meta) do not travel: the new table
## starts unlocked with no view rules.
func schema_copy(p_name: String = "") -> DatumTable:
	var t := DatumTable.new()
	t.table_name = p_name.strip_edges() \
		if not p_name.strip_edges().is_empty() \
		else str(table_name) + " Copy"
	t.columns = _deep_copy_exact(columns)
	t.rows = []
	t.editor_meta = {}
	return t

## Merge another table into this one by row id — Unreal's CSV
## reimport, and the balance loop Import (replace) cannot do:
## export, tweak numbers in a spreadsheet, merge back without
## losing rows/columns the file does not mention. An existing id
## updates only the cells the source row actually supplies (a
## partial CSV with just id,damage touches damage alone); a new
## id is added with column defaults for unsupplied cells; rows
## only in this table are kept, never deleted. Source columns
## this table does not have are reported once and ignored (adding
## schema is a separate decision). Cells are coerced to this
## table's column types: an un-coercible cell is reported and the
## existing value (or the default, for a new row) is kept; a
## coerced cell that breaks a rule (min/max/pattern…) lands as a
## draft and is reported, exactly like CSV/JSON import. A cell
## already equal to the merged value is not rewritten, so
## re-merging the same file reports all-unchanged.
## Returns {ok, error, added, updated, unchanged, added_ids,
## updated_ids, issues}; ok means no issues. Nothing is saved —
## saving stays the caller's call, like every mutation here.
func merge_table(source: DatumTable) -> Dictionary:
	var out := {"ok": false, "error": "", "added": 0, "updated": 0,
		"unchanged": 0, "added_ids": [], "updated_ids": [], "issues": []}
	if source == null:
		out["error"] = "No source table to merge"
		return out
	var issues: Array = out["issues"]
	# unique_rows is a cross-row rule cell_issue cannot see:
	# snapshot the groups now so duplicates this merge lands
	# (supplied cell, or a new row's unsupplied default) are
	# reported like import reports them, while a pair that
	# already existed and is left alone stays unreported.
	var unique_before := _unique_groups() \
		if not source.rows.is_empty() else {}
	if not source.editor_meta.is_empty() \
			and not _values_equal(source.editor_meta, editor_meta):
		issues.append("Merge: source editor_meta was not merged (table metadata is not row data); copy it explicitly if wanted")
	# name -> [column, exact plan, default, issue-needed]
	# (first wins): one lookup per supplied cell instead of
	# three Dictionary hashes (column, default, plan).
	# issue-needed gates cell_issue below: a supplied cell
	# already exact/coerced clean can only break a rule
	# _cell_issue_needed names, or required-empty, so an
	# unconstrained column (the common spreadsheet merge)
	# pays no cell_issue call per cell, as validate() does.
	var target_info := {}
	for c in columns:
		if c is Dictionary:
			var n := _name_text(c.get("name", ""))
			if n != "" and not target_info.has(n):
				target_info[n] = [c, _exact_plan(c),
					_default_view(c),
					_cell_issue_needed(c)
						or _flag(c, "required")]
	# Column names are case-insensitive keys too (add/rename
	# refuse a variant), so a spreadsheet's HP header merges
	# into hp instead of reporting its values ignored. A
	# hand-edited target with two spellings is ambiguous:
	# only an exact match maps then.
	var target_lower := {}
	for n in target_info:
		var lower := DatumText._identity_key(str(n))
		target_lower[lower] = str(n) \
			if not target_lower.has(lower) else ""
	# Source schema columns this table lacks: report once up front,
	# even if every source row is sparse for them.
	var unknown_reported := {}
	for c in source.columns:
		if c is Dictionary:
			var n := _name_text(c.get("name", ""))
			if n != "" and not target_info.has(n) \
					and str(target_lower.get(
						DatumText._identity_key(n), "")) == "" \
					and not unknown_reported.has(n):
				unknown_reported[n] = true
				issues.append("Merge: source column %s is not in this table; its values were ignored" % n)
	var ctx := _seed_self_ref_ctx({}, source.row_ids())
	var seen_source := {}
	# Duplicate ids in THIS table: merge updates the first match
	# (lookup semantics) and the later row keeps its stale cells.
	# Source duplicates and diff duplicates are already named;
	# target duplicates reported ok, as if every row merged.
	var target_id_counts := {}
	var target_case_counts := {}
	var target_case_first := {}
	for r in rows:
		if r is Dictionary:
			var tid := _name_text(r.get("id", ""))
			target_id_counts[tid] = int(
				target_id_counts.get(tid, 0)) + 1
			var tlower := DatumText._identity_key(tid)
			target_case_counts[tlower] = int(
				target_case_counts.get(tlower, 0)) + 1
			if not target_case_first.has(tlower):
				target_case_first[tlower] = tid
	var dup_target_reported := {}
	# Snapshot the source row list: merging a table into itself
	# appends nothing, but a hand-edited source sharing this rows
	# Array must not grow the iteration.
	var source_rows: Array = source.rows.duplicate()
	for r in source_rows:
		if not (r is Dictionary):
			issues.append("Merge: source row entry is not an object; skipped")
			continue
		# Row ids are identity, exactly as has_row/get_cell/diff
		# read them: a hand-edited " a " is a different row from
		# "a", so merge must not trim it into one (merging a table
		# into itself added a renamed duplicate and reported ok).
		# CSV/JSON text ids are trimmed at parse time, with an
		# issue, before they reach here. A whitespace-only id is
		# still no id at all.
		var rid := _name_text(r.get("id", ""))
		if rid.strip_edges().is_empty():
			issues.append("Merge: source row id is empty; skipped")
			continue
		if seen_source.has(DatumText._identity_key(rid)):
			issues.append("Merge: duplicate source row id: %s; later row skipped" % rid)
			continue
		seen_source[DatumText._identity_key(rid)] = rid
		var supplied = r.get("values", {})
		if not (supplied is Dictionary):
			issues.append("Row %s: values is not an object; skipped" % rid)
			continue
		# Ids are case-insensitive keys: a source "sword"
		# updates this table's "Sword" (its spelling kept)
		# instead of landing as a second row beside it.
		var target_rid := rid
		var existing := _lookup_row(rid)
		if existing.is_empty() \
				and target_case_first.has(DatumText._identity_key(rid)):
			target_rid = str(
				target_case_first[DatumText._identity_key(rid)])
			existing = _lookup_row(target_rid)
		var is_new := existing.is_empty()
		if not is_new and (int(target_id_counts.get(
					target_rid, 0)) > 1 \
				or int(target_case_counts.get(
					DatumText._identity_key(rid), 0)) > 1) \
				and not dup_target_reported.has(
					DatumText._identity_key(rid)):
			dup_target_reported[DatumText._identity_key(rid)] = true
			issues.append("Merge: duplicate row id in this "
				+ "table: %s; later row left untouched"
				% target_rid)
		var vals: Dictionary
		if is_new:
			vals = {}
			for n in target_info:
				var d = target_info[n][2]
				vals[n] = _deep_copy(d)
		else:
			var ev = existing.get("values", {})
			if not (ev is Dictionary):
				# Replacing it with {} destroyed the corrupt
				# stored value and reported the row unchanged
				# with ok=true, even when the source supplied
				# nothing. Report and skip, like a source row
				# whose values is not an object.
				issues.append("Row %s: existing values is not an object; skipped" % rid)
				continue
			vals = ev
		var changed := false
		# keys()/values() by index: iterating the Dictionary
		# (or supplied[k]) hashes each key, and a cyclic
		# container key prints a recursive_hash engine ERROR.
		var supplied_keys: Array = (supplied as Dictionary).keys()
		var supplied_vals: Array = (supplied as Dictionary).values()
		# Refused-cell map once per row: the per-cell get()
		# allocated a fresh {} default for every cell.
		var refused: Dictionary = \
			source._import_refused_cells.get(rid, {})
		var mapped_seen := {}
		for ki in supplied_keys.size():
			var k = supplied_keys[ki]
			var cn: String = k if k is String else _name_text(k)
			var tcn := cn if target_info.has(cn) else str(
				target_lower.get(DatumText._identity_key(cn), ""))
			var info: Array = target_info.get(tcn, [])
			if info.is_empty():
				if not unknown_reported.has(cn):
					unknown_reported[cn] = true
					issues.append("Merge: source column %s is not in this table; its values were ignored" % cn)
				continue
			if mapped_seen.has(tcn):
				issues.append("Row %s, %s: source supplies "
					% [target_rid, tcn]
					+ "this column twice (case variants); "
					+ "later value skipped")
				continue
			mapped_seen[tcn] = true
			var col: Dictionary = info[0]
			if refused.has(cn):
				issues.append("Row %s, %s: %s (%s)" % [target_rid, tcn,
					str(refused[cn]),
					"default used" if is_new else "existing value kept"])
				continue
			# Already-exact supplied cells (the spreadsheet
			# loop's common case: the source just parsed
			# clean) skip coerce's result Dictionary and
			# type dispatch, like CSV/JSON import judges by
			# plan. Containers copy, as coerce's rebuild
			# did, so the source never aliases this table.
			var plan: Array = info[1]
			var kind := int(plan[0])
			var raw = supplied_vals[ki]
			var exact := false
			var value: Variant
			if kind == 10:
				if raw is Array and int(plan[1]) != 0:
					exact = true
					for item in raw:
						if not _exact_scalar(item,
								int(plan[1]), plan[2]):
							exact = false
							break
					if exact:
						var copy := []
						copy.append_array(raw)
						if int(plan[1]) == 12:
							# random_range elements are
							# Dictionaries; coerce rebuilt
							# each, a shallow copy would
							# alias the source's.
							for ei in copy.size():
								copy[ei] = (copy[ei] \
									as Dictionary).duplicate()
						value = copy
			elif kind == 3 and raw is int:
				exact = true
				value = float(raw)
			elif _exact_kind_value(raw, kind, plan[1], plan[2]):
				exact = true
				# Container cells deep-copy, as coerce's
				# rebuild did: the source never aliases.
				value = _deep_copy(raw) if kind >= 12 else raw
			if not exact:
				var res := coerce(raw, col)
				if not res.ok:
					issues.append("Row %s, %s: %s (%s)" % [target_rid, tcn, res.error,
						"default used" if is_new else "existing value kept"])
					continue
				value = res.value
			if info[3]:
				var issue := cell_issue(col, value, ctx)
				if issue != "":
					issues.append("Row %s, %s: %s" % [target_rid, tcn, issue])
			if not is_new:
				var old = vals[tcn] if vals.has(tcn) else info[2]
				# Both sides exact: _match_value(old) is old
				# itself (float int aside, judged numerically)
				# and _values_equal is == on exact scalars /
				# scalar arrays (NaN cannot be exact), so the
				# draft-meaning walk is skipped. Draft stored
				# cells compare as the value they mean ("12"
				# vs 12 is not a change), like find/query; the
				# stored form is left alone.
				var same := false
				if exact and kind != 0:
					if kind == 10:
						same = old is Array \
							and _exact_array(old, plan) \
							and old == value
					elif kind == 3:
						same = (old is float and is_finite(old)
							or old is int) \
							and _compare_numeric(old, value) == 0
					elif _exact_kind_value(old, kind,
							plan[1], plan[2]):
						same = old == value
					else:
						same = _values_equal(
							_match_value(old, col), value)
				else:
					same = _values_equal(
						_match_value(old, col), value)
				if same:
					continue
			vals[tcn] = value
			changed = true
		if is_new:
			# Cells the source did not supply land as this
			# table's defaults, and a default can break a
			# rule the supplied cells were judged against
			# (required name left empty, hp default below
			# min, tags default under min_items): the row
			# was created invalid under ok=true, while the
			# same value supplied in the file was named.
			# Judge the unsupplied defaults like supplied
			# cells; refused supplied cells are in
			# mapped_seen and already named above.
			for n in target_info:
				if mapped_seen.has(n) \
						or not target_info[n][3]:
					continue
				var d_issue := cell_issue(
					target_info[n][0], vals[n], ctx)
				if d_issue != "":
					issues.append("Row %s, %s: %s"
						% [rid, n, d_issue])
		if not is_new and changed and not existing.has("values"):
			# The row had no values object at all: vals was the
			# detached {} from existing.get("values", {}), so the
			# merged cells were written nowhere while the row
			# still counted as updated.
			existing["values"] = vals
		if is_new:
			var row := {"id": rid, "values": vals}
			rows.append(row)
			if is_same(rows, _index_rows) and _index_size == rows.size() - 1:
				_index_appended(rid, row)
			target_case_first[DatumText._identity_key(rid)] = rid
			target_case_counts[DatumText._identity_key(rid)] = 1
			out["added"] = int(out["added"]) + 1
			(out["added_ids"] as Array).append(rid)
		elif changed:
			out["updated"] = int(out["updated"]) + 1
			(out["updated_ids"] as Array).append(target_rid)
		else:
			out["unchanged"] = int(out["unchanged"]) + 1
	if int(out["added"]) + int(out["updated"]) > 0:
		for entry in _unique_new_dup_issues(unique_before):
			issues.append(entry[1])
	if int(out["added"]) + int(out["updated"]) > 0:
		emit_changed()
	out["ok"] = issues.is_empty()
	out["issues"] = _cap_issues(issues)
	return out

## Compare this table (the old/base side) with another table
## (the new side) by row id and column name (paired
## case-insensitively, like merge maps a variant; a
## spelling-only difference is named, not added+removed) —
## the review step
## before a merge/import replaces balance data: what rows and
## columns were added or removed, which cells actually changed,
## and whether the schema was retyped or its rules/defaults
## moved. Returns {ok, error, identical, added_rows,
## removed_rows, changed_rows: [{id, cells: [{column, old,
## new}]}], unchanged_rows, added_columns: [{name, type}],
## removed_columns, retyped_columns: [{name, old_type,
## new_type}], modified_columns: [{name, changes: [{field,
## old, new, old_present, new_present}]}], column_order_changed,
## row_order_changed, summary: {added_rows, removed_rows,
## changed_rows, unchanged_rows, changed_cells, added_columns,
## removed_columns, retyped_columns, modified_columns},
## issues}. Types are type_spec text, so element_type, enum
## options and ref_table changes count as retyped; required/
## bounds/pattern/default/… changes land in modified_columns.
## Cells compare as the values they mean, like find/query/merge:
## a draft "12" vs 12, a missing cell vs its explicit default,
## " iron " vs "iron", shorthand vs array form and NaN vs NaN
## are not changes; old/new report that meant value. Only
## columns present on both sides produce cell changes (an added
## column is a schema change, not every row changing). Corrupt
## entries that make identity ambiguous — non-object or
## duplicate/empty-named columns, non-object or duplicate/
## empty-id rows, values that are not an object, stored keys
## outside the schema — are reported in issues (ok=false) and
## skipped first-wins, like lookup; cyclic/deep cell values
## compare bounded and report as "<circular>"/"<nested>"
## placeholders instead of expanding. identical means no row,
## schema or order difference was found; ok additionally means
## nothing corrupt had to be skipped.
func diff_table(other: DatumTable) -> Dictionary:
	var out := {"ok": false, "error": "", "identical": false,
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
	if other == null:
		out["error"] = "No other table to diff against"
		return out
	var issues: Array = out["issues"]
	var mine := _diff_schema(self, "this table", issues)
	var theirs := _diff_schema(other, "other table", issues)
	var my_cols: Dictionary = mine.by_name
	var their_cols: Dictionary = theirs.by_name
	# Row ids and column names are case-insensitive keys and
	# merge maps a variant onto the existing spelling, so the
	# compare-before-merge report pairs them the same way:
	# exact spelling first, then an unambiguous case variant.
	# Pairing exact-only called a "sword"/"HP" update removed
	# + added with zero changed cells while merge updated the
	# row in place. A spelling-only difference is still named
	# (modified column / id cell), never silently identical.
	var col_pair := _diff_pairing(mine.order, theirs.order)
	var col_pair_rev := {}
	for cn in col_pair: col_pair_rev[col_pair[cn]] = cn
	for cn in theirs.order:
		if not col_pair_rev.has(cn):
			(out["added_columns"] as Array).append(
				{"name": cn, "type": type_spec(their_cols[cn])})
	for cn in mine.order:
		if not col_pair.has(cn):
			(out["removed_columns"] as Array).append(
				{"name": cn, "type": type_spec(my_cols[cn])})
	var common_cols: Array = []
	for cn in mine.order:
		if col_pair.has(cn): common_cols.append(cn)
	var their_common: Array = []
	for cn in theirs.order:
		if col_pair_rev.has(cn):
			their_common.append(col_pair_rev[cn])
	out["column_order_changed"] = common_cols != their_common
	for cn in common_cols:
		var old_col: Dictionary = my_cols[cn]
		var new_col: Dictionary = their_cols[col_pair[cn]]
		if type_spec(old_col) != type_spec(new_col):
			(out["retyped_columns"] as Array).append({"name": cn,
				"old_type": type_spec(old_col),
				"new_type": type_spec(new_col)})
		var changes := _diff_column_changes(old_col, new_col)
		if col_pair[cn] != cn:
			changes.push_front({"field": "name", "old": cn,
				"new": col_pair[cn], "old_present": true,
				"new_present": true})
		if not changes.is_empty():
			(out["modified_columns"] as Array).append(
				{"name": cn, "changes": changes})
	var my_rows := _diff_rows(self, "this table", my_cols, issues)
	var their_rows := _diff_rows(other, "other table", their_cols, issues)
	var my_by_id: Dictionary = my_rows.by_id
	var their_by_id: Dictionary = their_rows.by_id
	var id_pair := _diff_pairing(my_rows.order, their_rows.order)
	var id_pair_rev := {}
	for rid in id_pair: id_pair_rev[id_pair[rid]] = rid
	for rid in their_rows.order:
		if not id_pair_rev.has(rid):
			(out["added_rows"] as Array).append(rid)
	for rid in my_rows.order:
		if not id_pair.has(rid):
			(out["removed_rows"] as Array).append(rid)
	var common_ids: Array = []
	for rid in my_rows.order:
		if id_pair.has(rid): common_ids.append(rid)
	var their_common_ids: Array = []
	for rid in their_rows.order:
		if id_pair_rev.has(rid):
			their_common_ids.append(id_pair_rev[rid])
	out["row_order_changed"] = common_ids != their_common_ids
	# Common-column facts aligned once: the cell loop would otherwise
	# re-derive each column's match kind (a type-string match) and
	# re-look-up both column dictionaries and both defaults for every cell.
	# [name, other name, my col, their col, my kind, their kind, my default,
	# their default]
	var aligned: Array = []
	for cn in common_cols:
		var new_cn: String = col_pair[cn]
		var my_col: Dictionary = my_cols[cn]
		var their_col: Dictionary = their_cols[new_cn]
		aligned.append([cn, new_cn, my_col, their_col,
			_match_kind(my_col), _match_kind(their_col),
			_default_view(my_col), _default_view(their_col)])
	var changed_cells := 0
	for rid in common_ids:
		var old_vals: Dictionary = my_by_id[rid]
		var new_vals: Dictionary = their_by_id[id_pair[rid]]
		var cells: Array = []
		if id_pair[rid] != rid:
			cells.append({"column": "id", "old": rid,
				"new": id_pair[rid]})
		for entry in aligned:
			var cn: String = entry[0]
			var new_cn: String = entry[1]
			var old_raw = old_vals[cn] if old_vals.has(cn) \
				else entry[6]
			var new_raw = new_vals[new_cn] \
				if new_vals.has(new_cn) else entry[7]
			# Identical typed scalars are equal as matched
			# values by construction (match reads them as
			# themselves, ref text strips both sides alike,
			# NaN equals NaN here): skip the match and the
			# _values_equal walk, most of an identical
			# diff's cost. Anything else takes the full path.
			if typeof(old_raw) == typeof(new_raw) \
					and (old_raw is int or old_raw is bool \
						or old_raw is String \
						or old_raw is StringName \
						or old_raw is Color \
						or old_raw is Vector2 \
						or old_raw is Vector3) \
					and old_raw == new_raw:
				continue
			if old_raw is float and new_raw is float \
					and (old_raw == new_raw \
						or (is_nan(old_raw) and is_nan(new_raw))):
				continue
			# Same for an array cell of identical typed
			# scalars (the common tags shape): coerce
			# walked every element on both sides. A draft
			# element ("12" beside 12) or a container
			# element takes the full path, so cyclic or
			# mixed cells keep the protected comparison.
			if old_raw is Array and new_raw is Array \
					and old_raw.size() == new_raw.size():
				var identical := true
				for i in old_raw.size():
					var oe = old_raw[i]
					var ne = new_raw[i]
					if typeof(oe) != typeof(ne) \
							or not (oe is int or oe is float \
								or oe is bool or oe is String \
								or oe is StringName \
								or oe == null) \
							or not (oe == ne \
								or (oe is float and ne is float \
									and is_nan(oe) and is_nan(ne))):
						identical = false
						break
				if identical:
					continue
			var old_v = _match_value(old_raw, entry[2],
				int(entry[4]))
			var new_v = _match_value(new_raw, entry[3],
				int(entry[5]))
			if not _values_equal(old_v, new_v):
				cells.append({"column": cn,
					"old": _deep_copy(old_v, [], 0, [1024]),
					"new": _deep_copy(new_v, [], 0, [1024])})
		if cells.is_empty():
			(out["unchanged_rows"] as Array).append(rid)
		else:
			changed_cells += cells.size()
			(out["changed_rows"] as Array).append(
				{"id": rid, "cells": cells})
	out["editor_meta_changed"] = not _values_equal(
		editor_meta, other.editor_meta)
	out["editor_meta"] = {"old": _deep_copy(editor_meta, [], 0, [1024]),
		"new": _deep_copy(other.editor_meta, [], 0, [1024])}
	var summary: Dictionary = out["summary"]
	summary["added_rows"] = (out["added_rows"] as Array).size()
	summary["removed_rows"] = (out["removed_rows"] as Array).size()
	summary["changed_rows"] = (out["changed_rows"] as Array).size()
	summary["unchanged_rows"] = (out["unchanged_rows"] as Array).size()
	summary["changed_cells"] = changed_cells
	summary["added_columns"] = (out["added_columns"] as Array).size()
	summary["removed_columns"] = (out["removed_columns"] as Array).size()
	summary["retyped_columns"] = (out["retyped_columns"] as Array).size()
	summary["modified_columns"] = (out["modified_columns"] as Array).size()
	out["identical"] = int(summary["added_rows"]) == 0 \
		and int(summary["removed_rows"]) == 0 \
		and int(summary["changed_rows"]) == 0 \
		and int(summary["added_columns"]) == 0 \
		and int(summary["removed_columns"]) == 0 \
		and int(summary["retyped_columns"]) == 0 \
		and int(summary["modified_columns"]) == 0 \
		and not bool(out["column_order_changed"]) \
		and not bool(out["row_order_changed"]) \
		and not bool(out["editor_meta_changed"])
	out["ok"] = issues.is_empty()
	return out

## Pair this side's names with the other side's: exact
## spelling first, then a case variant only when it is the
## sole unmatched candidate on both sides (a hand-edited
## table holding both spellings is ambiguous, like merge).
## Returns {mine: theirs} for paired names only.
static func _diff_pairing(mine: Array, theirs: Array) -> Dictionary:
	var pair := {}
	var taken := {}
	var their_set := {}
	for n in theirs: their_set[n] = true
	for n in mine:
		if their_set.has(n):
			pair[n] = n
			taken[n] = true
	var my_left := {}
	var their_left := {}
	for n in mine:
		if not pair.has(n):
			var lower := DatumText._identity_key(str(n))
			my_left[lower] = n if not my_left.has(lower) else ""
	for n in theirs:
		if not taken.has(n):
			var lower := DatumText._identity_key(str(n))
			their_left[lower] = n \
				if not their_left.has(lower) else ""
	for lower in my_left:
		var m: String = my_left[lower]
		var t: String = their_left.get(lower, "")
		if m != "" and t != "":
			pair[m] = t
	return pair

## {order, by_name} for one diff side, first column of a name
## wins (get_column semantics); corrupt entries are issues.
static func _diff_schema(t: DatumTable, side: String,
		issues: Array) -> Dictionary:
	var order: Array = []
	var by_name := {}
	var by_lower := {}
	for c in t.columns:
		if not (c is Dictionary):
			issues.append("Diff: column entry in %s is not an object; skipped" % side)
			continue
		var cn := _name_text(c.get("name", ""))
		if cn.is_empty():
			issues.append("Diff: column with empty name in %s; skipped" % side)
			continue
		if by_name.has(cn):
			issues.append("Diff: duplicate column name in %s: %s; later column skipped" % [side, _bounded_text(cn)])
			continue
		# Column names are case-insensitive keys: a hand-edited
		# hp+HP pair is a duplicate like hp+hp, not an added
		# column (merge names the same pair duplicate and
		# skips the later one; diff reported it added, ok).
		if by_lower.has(DatumText._identity_key(cn)):
			issues.append("Diff: duplicate column name in %s: %s differs only by case or unicode composition from %s; later column skipped" % [side, _bounded_text(cn), _bounded_text(str(by_lower[DatumText._identity_key(cn)]))])
			continue
		by_name[cn] = c
		by_lower[DatumText._identity_key(cn)] = cn
		order.append(cn)
	return {"order": order, "by_name": by_name}

## {order, by_id} of values Dictionaries for one diff side,
## first row of an id wins (_lookup_row semantics).
static func _diff_rows(t: DatumTable, side: String,
		schema: Dictionary, issues: Array) -> Dictionary:
	var order: Array = []
	var by_id := {}
	var by_lower := {}
	var unknown_reported := {}
	# Stored keys map onto the schema spelling by case, like
	# merge maps a supplied "HP" onto "hp"; ambiguous when the
	# schema itself holds both spellings (exact only then).
	var schema_lower := {}
	for cn in schema:
		var lower := DatumText._identity_key(str(cn))
		schema_lower[lower] = cn \
			if not schema_lower.has(lower) else ""
	for r in t.rows:
		if not (r is Dictionary):
			issues.append("Diff: row entry in %s is not an object; skipped" % side)
			continue
		var rid := _name_text(r.get("id", ""))
		if rid.is_empty():
			issues.append("Diff: row with empty id in %s; skipped" % side)
			continue
		if by_id.has(rid):
			issues.append("Diff: duplicate row id in %s: %s; later row skipped" % [side, _bounded_text(rid)])
			continue
		# Row ids are case-insensitive keys: Sword+sword in one
		# table is a duplicate like Sword+Sword, not an added
		# row (merge names it duplicate and skips the later
		# row; diff reported it added with ok=true, so the
		# merge preview promised a row merge never lands).
		if by_lower.has(DatumText._identity_key(rid)):
			issues.append("Diff: duplicate row id in %s: %s differs only by case or unicode composition from %s; later row skipped" % [side, _bounded_text(rid), _bounded_text(str(by_lower[DatumText._identity_key(rid)]))])
			continue
		var vals = r.get("values", {})
		if not (vals is Dictionary):
			issues.append("Diff: row %s in %s: values is not an object; read as empty" % [_bounded_text(rid), side])
			vals = {}
		var canon: Dictionary = vals
		var canon_copied := false
		var exact_present := {}
		for k in (vals as Dictionary).keys():
			var kn := _name_text(k)
			if schema.has(kn):
				exact_present[kn] = true
				continue
			var target: String = schema_lower.get(
				DatumText._identity_key(kn), "")
			if target == "":
				if not unknown_reported.has(kn):
					unknown_reported[kn] = true
					issues.append("Diff: row %s in %s holds unknown column %s; ignored" % [_bounded_text(rid), side, _bounded_text(kn)])
				continue
			if not canon_copied:
				canon = (vals as Dictionary).duplicate()
				canon_copied = true
			if exact_present.has(target) \
					or (vals as Dictionary).has(target):
				issues.append("Diff: row %s in %s holds column %s twice (case variants); the exact spelling wins" % [_bounded_text(rid), side, target])
				canon.erase(k)
			else:
				canon[target] = canon[k]
				canon.erase(k)
		by_id[rid] = canon
		by_lower[DatumText._identity_key(rid)] = rid
		order.append(rid)
	return {"order": order, "by_id": by_id}

## Schema rule/default changes for a column present on both
## sides, beyond the type_spec facts retyped_columns reports.
## Missing fields read as their effective value (required/
## unique/unique_rows false, pattern "", default the coerced
## default view), so spelling a default out explicitly is not
## a change.
static func _diff_column_changes(old_col: Dictionary,
		new_col: Dictionary) -> Array:
	var changes: Array = []
	var fields: Array = []
	for f in COLUMN_FIELDS:
		if f not in ["name", "type", "element_type", "options",
				"ref_table", "inner_type", "fields"]:
			fields.append(f)
	var extra := {}
	for col in [old_col, new_col]:
		for k in col.keys():
			var kn := _name_text(k)
			if kn not in COLUMN_FIELDS and not extra.has(kn):
				extra[kn] = true
				fields.append(kn)
	for f in fields:
		var old_e := _diff_field_value(old_col, f)
		var new_e := _diff_field_value(new_col, f)
		if bool(old_e.present) != bool(new_e.present) \
				or not _values_equal(old_e.value, new_e.value):
			changes.append({"field": f,
				"old": _deep_copy(old_e.value, [], 0, [1024]),
				"new": _deep_copy(new_e.value, [], 0, [1024]),
				"old_present": bool(old_e.present),
				"new_present": bool(new_e.present)})
	return changes

## {present, value}: the effective value of one schema field.
static func _diff_field_value(col: Dictionary, field: String) -> Dictionary:
	match field:
		"required", "unique", "unique_rows":
			return {"present": true, "value": _flag(col, field)}
		"default":
			return {"present": true, "value": _default_view(col)}
		"category", "display_name":
			var cv = col.get(field, "")
			return {"present": true,
				"value": str(cv).strip_edges()
					if cv is String or cv is StringName else cv}
		"pattern":
			if not col.has(field):
				return {"present": true, "value": ""}
			var pv = col[field]
			return {"present": true, "value": str(pv)
				if pv is String or pv is StringName else pv}
		"min", "max":
			if not col.has(field):
				return {"present": false, "value": null}
			var bv := _bound_value(col[field])
			return {"present": true,
				"value": bv.value if bv.ok else col[field]}
		"max_length", "min_items", "max_items":
			if not col.has(field):
				return {"present": false, "value": null}
			var iv = col[field]
			return {"present": true,
				"value": int(iv) if _is_int_setting(iv) else iv}
	if not col.has(field):
		return {"present": false, "value": null}
	return {"present": true, "value": col[field]}

## --- Schema migration --------------------------------
## Safe upgrade of this table's rows to a NEW schema: the target
## is another DatumTable (its columns are the target schema; its
## rows are ignored) or a plain Array of column dictionaries
## (e.g. schema_snapshot() saved earlier). migration_plan() is a
## dry run — it simulates the whole migration on a deep copy and
## reports exactly what apply_migration() would do, without
## touching this table. apply_migration() re-simulates and only
## adopts the result when nothing blocks, so a refused migration
## leaves schema and rows byte-identical (no partial upgrade, no
## silent data loss). Both return the same report Dictionary:
## {ok, can_apply, applied, error,
## added_columns: [{name, type, default, filled_cells,
## existing_cells}],
## removed_columns: [{name, type, stored_cells,
## nonempty_cells, lossy}],
## renamed_columns: [{from, to}],
## rename_candidates: [{from, to, type}] (same-type
## removed/added pairs that MIGHT be a rename — reported,
## never auto-applied; pass options.renames to confirm),
## retyped_columns: [{name, old_type, new_type,
## converted_cells, issues, issue_count}],
## constraint_changes: [{name, changes: [{field, old, new}]}],
## unchanged_columns: [name],
## lossy: [String], blocking_issues: [String],
## issues: [String] (blocking, capped), issue_count,
## converted_cells, filled_cells, dropped_cells,
## new_invalid_cells, new_invalid_samples: [String],
## accepted_invalid_cells, preserved_invalid_cells,
## summary: {...counts}, target_schema, renames, backup}
## Rules, in order: renames (options.renames {old: new}) move
## values; removed columns drop their cells — lossy when any
## stored cell is non-empty, and blocking unless
## options.allow_lossy; retyped columns convert through
## change_column_type, which refuses lossy conversions by name
## (float 1.5 -> int, int a float cannot spell, text outside the
## new enum options, a ref id the new target lacks...) — those
## refusals block the migration, allow_lossy does NOT override
## them (truncating data is never done silently); added columns
## fill every row with the target default (a stale value already
## stored under the new name is kept and checked, like
## add_column); constraint changes (required, min/max, pattern,
## max_length, item rules, unique/unique_rows, default...) are
## checked cell by cell — a cell that was clean and would become
## invalid blocks unless options.allow_invalid (then it is
## counted in accepted_invalid_cells for validate() to flag).
## Cells already invalid before stay invalid and are counted in
## preserved_invalid_cells, never a new blocker. Orphan values
## (stored under a name neither schema knows) block unless
## allow_lossy drops them. Corrupt rows / duplicate column
## definitions block: migration cannot promise safety over data
## it cannot read. Column order becomes the target's order.
## apply_migration returns backup {table_name, columns, rows,
## editor_meta} (deep copies) — restore_migration_backup()
## puts it back; the editor action also pushes its normal Undo
## snapshot, so Ctrl+Z reverts a migration like any edit.
## table_name and editor_meta are kept (schema only); cond_rules
## follow renames and drop with removed columns.

## Deep copy of the column schema, for saving as a migration
## target or diffing later. Mutating it edits nothing here.
func schema_snapshot() -> Array:
	return _deep_copy_exact(columns)

## Dry-run report for migrating to target's schema. Never
## mutates this table (or the target).
func migration_plan(target: Variant,
		options: Dictionary = {}) -> Dictionary:
	return _migration_simulate(target, options).report

## Migrate this table to target's schema if the plan can apply;
## otherwise change nothing. See the section note for options
## (renames, allow_lossy, allow_invalid) and the report shape.
func apply_migration(target: Variant,
		options: Dictionary = {}) -> Dictionary:
	var sim := _migration_simulate(target, options)
	var report: Dictionary = sim.report
	if not bool(report.can_apply):
		return report
	report["backup"] = {"table_name": table_name,
		"columns": _deep_copy_exact(columns),
		"rows": _deep_copy_exact(rows),
		"editor_meta": _deep_copy_exact(editor_meta)}
	var dup: DatumTable = sim.table
	columns = dup.columns
	rows = dup.rows
	editor_meta = dup.editor_meta
	_row_index.clear()
	_index_rows = []
	_index_size = -1
	report["applied"] = true
	emit_changed()
	return report

## Put back a backup dict from apply_migration. "" = ok. The shape is
## checked before anything changes: a backup apply_migration produced always
## holds named column dictionaries (no exact duplicates — migration blocks
## those), row dictionaries whose values are dictionaries, a String
## table_name and a Dictionary editor_meta, and no other keys. Anything else
## would otherwise restore under "" anyway — junk entries would replace the
## live table, a non-string name/meta would silently keep the old ones
## beside the new columns/rows. Shaped-but-invalid data (draft cells, orphan
## stored keys, a bad default) still round-trips: that is what a real backup
## can hold, and validate() flags it.
func restore_migration_backup(backup: Dictionary) -> String:
	if not (backup.get("columns") is Array) \
			or not (backup.get("rows") is Array):
		return "Not a migration backup (needs columns and rows arrays)"
	for k in backup.keys():
		if not (k is String or k is StringName) \
				or str(k) not in ["table_name", "columns",
					"rows", "editor_meta"]:
			return "Not a migration backup: unknown key %s (use table_name, columns, rows, editor_meta)" \
				% _bounded_text(k)
	if backup.has("table_name") \
			and not (backup["table_name"] is String
				or backup["table_name"] is StringName):
		return "Not a migration backup: table_name is not a string: %s" \
			% _bounded_text(backup["table_name"])
	if backup.has("editor_meta") \
			and not (backup["editor_meta"] is Dictionary):
		return "Not a migration backup: editor_meta is not an object: %s" \
			% _bounded_text(backup["editor_meta"])
	if backup.get("editor_meta") is Dictionary:
		# Plain-data only: shaped-but-invalid known keys
		# (a junk locked) still round-trip, as before.
		var meta_issue := _editor_meta_plain_issue(
			backup["editor_meta"], "editor_meta")
		if meta_issue != "":
			return "Not a migration backup: " + meta_issue
	var seen_cols := {}
	for c in backup["columns"]:
		if not (c is Dictionary):
			return "Not a migration backup: column entry is not an object: %s" \
				% _bounded_text(c)
		var cn := _name_text((c as Dictionary).get("name", ""))
		if cn.is_empty():
			return "Not a migration backup: column with empty name"
		if seen_cols.has(cn):
			return "Not a migration backup: column %s is defined more than once" % cn
		seen_cols[cn] = true
	for r in backup["rows"]:
		if not (r is Dictionary):
			return "Not a migration backup: row entry is not an object: %s" \
				% _bounded_text(r)
		if (r as Dictionary).has("values") \
				and not ((r as Dictionary)["values"]
					is Dictionary):
			return "Not a migration backup: row %s values is not an object" \
				% _bounded_text((r as Dictionary).get("id", ""))
	columns = _deep_copy_exact(backup["columns"])
	rows = _deep_copy_exact(backup["rows"])
	if backup.get("editor_meta") is Dictionary:
		editor_meta = _deep_copy_exact(backup["editor_meta"])
	if backup.get("table_name") is String \
			or backup.get("table_name") is StringName:
		table_name = str(backup["table_name"])
	_row_index.clear()
	_index_rows = []
	_index_size = -1
	emit_changed()
	return ""

static func _migration_block(report: Dictionary, msg: String) -> void:
	(report["blocking_issues"] as Array).append(msg)

## One cell's issue under a column, validate()-style: coerce
## first (a draft "12" in an int column is the number it means),
## then the constraint check on the coerced value.
static func _migration_cell_issue(col: Dictionary, raw: Variant,
		ctx: Dictionary, plan: Array = []) -> String:
	# An already-exact typed cell (the stored shape) is
	# what coerce would return: skip its result Dictionary
	# per cell, like merge/validate do. An exact scalar on
	# a column with no rule that can report (and not
	# required) cannot issue at all.
	if not plan.is_empty():
		var kind := int(plan[0])
		if kind == 3 and raw is int:
			return cell_issue(col, float(raw), ctx) \
				if _issue_check_needed(col) else ""
		if kind != 0 and _exact_kind_value(raw, kind,
				plan[1], plan[2]):
			if kind <= 11 and kind != 10 \
					and not _issue_check_needed(col):
				return ""
			return cell_issue(col, raw, ctx)
	var res := coerce(raw, col)
	if not res.ok: return str(res.error)
	return cell_issue(col, res.value, ctx)

## Target-schema sanity: every problem is a blocking issue, so a
## hand-edited target can never stamp a broken schema onto rows.
static func _migration_target_issues(cols: Array) -> Array:
	var issues: Array = []
	var seen := {}
	for c in cols:
		if not (c is Dictionary):
			issues.append("Target schema: column entry is not an object")
			continue
		var col: Dictionary = c
		var cn := _name_text(col.get("name", ""))
		if cn.is_empty() or not cn.is_valid_identifier():
			issues.append("Target schema: column name is not a valid identifier: "
				+ _bounded_text(col.get("name", "")))
			continue
		if DatumText._identity_key(cn) == "id":
			issues.append("Target schema: column '%s' conflicts with the row id" % cn)
		if seen.has(DatumText._identity_key(cn)):
			issues.append("Target schema: duplicate column name: " + cn)
		seen[DatumText._identity_key(cn)] = true
		for k in col.keys():
			if not (k is String or k is StringName) \
					or str(k) not in COLUMN_FIELDS:
				issues.append("Target schema: column %s: unknown field %s"
					% [cn, _bounded_text(k)])
		var type := _name_text(col.get("type", ""))
		if not TYPES.has(type):
			issues.append("Target schema: column %s: unknown type %s"
				% [cn, _bounded_text(col.get("type", ""))])
			continue
		var schema_issue := _column_schema_issue(col)
		if schema_issue != "":
			issues.append("Target schema: column %s: %s" % [cn, schema_issue])
		var enumish := type == "enum" \
			or (type == "array" and element_type_of(col) == "enum") \
			or (type == "array" and element_type_of(col) == "array"
				and inner_type_of(col) == "enum")
		if enumish:
			var clean := _retype_clean_options(col.get("options", []))
			if not clean.ok:
				issues.append("Target schema: column %s: %s" % [cn, clean.error])
			elif (clean.options as Array).is_empty():
				issues.append("Target schema: column %s: enum has no options" % cn)
		for bound in ["min", "max"]:
			if col.has(bound) and not _bound_value(col[bound]).ok:
				issues.append("Target schema: column %s: %s is not a finite number: %s"
					% [cn, bound, _bounded_text(col[bound])])
		if col.has("min") and col.has("max") \
				and _bound_value(col["min"]).ok \
				and _bound_value(col["max"]).ok \
				and _compare_numeric(_bound_value(col["min"]).value,
					_bound_value(col["max"]).value) > 0:
			issues.append("Target schema: column %s: min is above max" % cn)
		for k in ["min_items", "max_items", "max_length"]:
			if col.has(k) and (not _is_int_setting(col[k])
					or int(col[k]) < 0):
				issues.append("Target schema: column %s: %s must be a non-negative integer"
					% [cn, k])
		if _is_int_setting(col.get("min_items")) \
				and _is_int_setting(col.get("max_items")) \
				and int(col["min_items"]) > int(col["max_items"]):
			issues.append("Target schema: column %s: min_items is above max_items" % cn)
		if col.has("pattern") and col["pattern"] is String \
				and str(col["pattern"]) != "":
			var re := RegEx.new()
			if re.compile(str(col["pattern"]), false) != OK:
				issues.append("Target schema: column %s: pattern is invalid" % cn)
		if col.has("display_name") and not (col["display_name"] is String
				and str(col["display_name"]).strip_edges() != ""
				and not str(col["display_name"]).contains("\n")
				and not str(col["display_name"]).contains("\r")):
			issues.append("Target schema: column %s: display_name is not a non-empty one-line string: %s"
				% [cn, _bounded_text(col["display_name"])])
		if col.has("default") and schema_issue == "":
			var dres := coerce(col["default"], col)
			if not dres.ok:
				issues.append("Target schema: column %s: bad default: %s"
					% [cn, dres.error])
			else:
				# A default breaking its own rules (min above the
				# default, pattern it fails) would stamp a schema
				# validate() flags forever; empty required/array
				# defaults are the legal "not filled yet" draft.
				var dissue := cell_issue(col, dres.value, {})
				if dissue != "" and not (_is_empty_value(dres.value)
						and (_flag(col, "required") or type == "array")):
					issues.append("Target schema: column %s: default %s"
						% [cn, dissue])
	return issues

func _migration_simulate(target: Variant,
		options: Dictionary) -> Dictionary:
	var report := {"ok": false, "can_apply": false, "applied": false,
		"error": "", "added_columns": [], "removed_columns": [],
		"renamed_columns": [], "rename_candidates": [],
		"retyped_columns": [], "constraint_changes": [],
		"unchanged_columns": [], "lossy": [], "blocking_issues": [],
		"issues": [], "issue_count": 0, "converted_cells": 0,
		"filled_cells": 0, "dropped_cells": 0, "new_invalid_cells": 0,
		"new_invalid_samples": [], "accepted_invalid_cells": 0,
		"preserved_invalid_cells": 0, "summary": {},
		"target_schema": [], "renames": {}, "backup": {}}
	var allow_lossy := options.get("allow_lossy", false) is bool \
		and bool(options.get("allow_lossy", false))
	var allow_invalid := options.get("allow_invalid", false) is bool \
		and bool(options.get("allow_invalid", false))
	for k in options.keys():
		if str(k) not in ["renames", "allow_lossy", "allow_invalid"]:
			_migration_block(report,
				"Unknown migration option: " + _bounded_text(k))
	# A wrong-typed flag read as false: {"allow_lossy":
	# "true"} planned can_apply=true with nothing named,
	# the opposite of what the caller spelled. The
	# translation/xlsx options refuse it by name; so does
	# migration (blocking, so apply changes nothing).
	for flag in ["allow_lossy", "allow_invalid"]:
		if options.has(flag) \
				and not (options[flag] is bool):
			_migration_block(report,
				"Migration option %s must be a bool: %s"
				% [flag, _bounded_text(options[flag])])
	# --- resolve target schema ---
	var target_cols: Array = []
	if target is DatumTable:
		target_cols = (target as DatumTable).columns
	elif target is Array:
		target_cols = target
	else:
		report["error"] = "Migration target must be a DatumTable or an Array of column dictionaries"
		_migration_block(report, str(report["error"]))
		return {"report": report, "table": null}
	report["target_schema"] = _deep_copy_exact(target_cols)
	for issue in _migration_target_issues(target_cols):
		_migration_block(report, str(issue))
	# --- current schema / rows sanity ---
	var cur_by_name := {}
	var cur_order: Array = []
	for c in columns:
		if not (c is Dictionary):
			_migration_block(report,
				"Current schema: column entry is not an object; fix it before migrating")
			continue
		var cn := _name_text(c.get("name", ""))
		if cn.is_empty():
			_migration_block(report,
				"Current schema: column with empty name; fix it before migrating")
			continue
		if cur_by_name.has(cn):
			_migration_block(report,
				"Current schema: column %s is defined more than once; fix the duplicate first" % cn)
			continue
		cur_by_name[cn] = c
		cur_order.append(cn)
	var corrupt_rows := 0
	for r in rows:
		if not (r is Dictionary) \
				or (r.has("values") and not (r["values"] is Dictionary)):
			corrupt_rows += 1
	if corrupt_rows > 0:
		_migration_block(report,
			"%d corrupt %s (not an object / values not an object); fix them before migrating"
			% [corrupt_rows, DatumText.plural(corrupt_rows, "row", "rows")])
	# --- renames ---
	var renames := {}
	var raw_renames = options.get("renames", {})
	if not (raw_renames is Dictionary):
		_migration_block(report, "options.renames must be a Dictionary {old_name: new_name}")
		raw_renames = {}
	var target_by_name := {}
	var target_order: Array = []
	for c in target_cols:
		if c is Dictionary:
			var tn := _name_text(c.get("name", ""))
			if tn != "" and not target_by_name.has(tn):
				target_by_name[tn] = c
				target_order.append(tn)
	# Column names are case-insensitive keys (add/rename
	# refuse a variant; merge/diff/composite pair one), so
	# migration pairs them too: a target hp -> HP is the
	# same column renamed, not remove+add dropping every
	# cell behind the lossy checkbox. A hand-edited schema
	# holding both spellings is ambiguous: only an exact
	# match maps then, like merge.
	var cur_lower := {}
	for cn in cur_order:
		var lower := DatumText._identity_key(str(cn))
		cur_lower[lower] = str(cn) \
			if not cur_lower.has(lower) else ""
	var target_lower := {}
	for tn in target_order:
		var lower := DatumText._identity_key(str(tn))
		target_lower[lower] = str(tn) \
			if not target_lower.has(lower) else ""
	var rename_dest := {}  # new -> old
	for k in (raw_renames as Dictionary).keys():
		var old_given := _name_text(k)
		var new_given := _name_text((raw_renames as Dictionary)[k])
		if old_given == new_given:
			continue
		var old_name := old_given if cur_by_name.has(old_given) \
			else str(cur_lower.get(DatumText._identity_key(old_given), ""))
		var new_name := new_given \
			if target_by_name.has(new_given) \
			else str(target_lower.get(DatumText._identity_key(new_given), ""))
		if old_name != "" and old_name == new_name:
			continue
		if old_name == "":
			_migration_block(report,
				"Rename %s -> %s: no such current column" % [old_given, new_given])
		elif new_name == "":
			_migration_block(report,
				"Rename %s -> %s: target schema has no column %s"
				% [old_given, new_given, new_given])
		elif DatumText._identity_key(old_name) != DatumText._identity_key(new_name) \
				and target_by_name.has(old_name):
			_migration_block(report,
				"Rename %s -> %s: %s also exists in the target schema; ambiguous"
				% [old_given, new_given, old_name])
		elif DatumText._identity_key(old_name) != DatumText._identity_key(new_name) \
				and cur_by_name.has(new_name):
			_migration_block(report,
				"Rename %s -> %s: %s already exists in the current schema"
				% [old_given, new_given, new_name])
		elif rename_dest.has(new_name):
			_migration_block(report,
				"Rename %s -> %s: %s is already the rename target of %s"
				% [old_given, new_given, new_name, rename_dest[new_name]])
		else:
			renames[old_name] = new_name
			rename_dest[new_name] = old_name
			(report["renamed_columns"] as Array).append(
				{"from": old_name, "to": new_name})
	# --- map target columns to current ones ---
	var mapped_old := {}   # target name -> current name
	var added: Array = []
	var claimed := {}
	for old_name in renames.keys():
		claimed[old_name] = true
	for tn in target_order:
		if rename_dest.has(tn):
			mapped_old[tn] = rename_dest[tn]
		elif cur_by_name.has(tn):
			mapped_old[tn] = tn
		elif str(cur_lower.get(DatumText._identity_key(str(tn)), "")) != "" \
				and not claimed.has(
					str(cur_lower[DatumText._identity_key(str(tn))])):
			# Case-only spelling: the same column, renamed
			# to the target spelling (cells ride along).
			var cur_name := str(cur_lower[DatumText._identity_key(str(tn))])
			mapped_old[tn] = cur_name
			claimed[cur_name] = true
			renames[cur_name] = tn
			(report["renamed_columns"] as Array).append(
				{"from": cur_name, "to": tn})
		else:
			added.append(tn)
	report["renames"] = renames.duplicate()
	var removed: Array = []
	for cn in cur_order:
		if cn not in mapped_old.values():
			removed.append(cn)
	# Rename candidates: same type_spec on both sides. Reported
	# only — a guess must never move data by itself.
	for cn in removed:
		for tn in added:
			if type_spec(cur_by_name[cn]) == type_spec(target_by_name[tn]):
				(report["rename_candidates"] as Array).append(
					{"from": cn, "to": tn,
						"type": type_spec(cur_by_name[cn])})
	# --- simulate on a deep copy ---
	var dup := duplicate_table(table_name)
	dup._own_path = resource_path if resource_path != "" else _own_path
	# Orphan values: stored under a name neither schema knows.
	var orphan_cells := {}
	for r in dup.rows:
		if not (r is Dictionary) or not (r.get("values") is Dictionary):
			continue
		for k in (r["values"] as Dictionary).keys():
			var kn := _name_text(k)
			if not cur_by_name.has(kn) and not target_by_name.has(kn):
				orphan_cells[kn] = int(orphan_cells.get(kn, 0)) + 1
	for kn in orphan_cells.keys():
		var msg := "%d %s stored under unknown column '%s' would be dropped" \
			% [int(orphan_cells[kn]), DatumText.plural(int(orphan_cells[kn]), "cell", "cells"), kn]
		(report["lossy"] as Array).append(msg)
		if allow_lossy:
			report["dropped_cells"] = int(report["dropped_cells"]) \
				+ int(orphan_cells[kn])
			for r in dup.rows:
				if r is Dictionary and r.get("values") is Dictionary:
					# Erase the stored key itself, not its
					# text spelling: a corrupt non-string
					# key (5, true, ["x"]) counted as
					# dropped but survived erase(kn).
					var vals: Dictionary = r["values"]
					for k in vals.keys():
						if _name_text(k) == kn:
							vals.erase(k)
		else:
			_migration_block(report, msg + " (pass allow_lossy to drop them)")
	# Renames first, so every later step speaks target names.
	for old_name in renames.keys():
		var err := dup.rename_column(old_name, renames[old_name])
		if err != "":
			_migration_block(report, "Rename %s -> %s: %s"
				% [old_name, renames[old_name], err])
	# Removed columns: count what would be lost, then drop in the
	# simulation either way so the preview shows the full result.
	for cn in removed:
		var stored := 0
		var nonempty := 0
		for r in rows:
			if r is Dictionary and r.get("values") is Dictionary \
					and (r["values"] as Dictionary).has(cn):
				stored += 1
				if not _is_empty_value((r["values"] as Dictionary)[cn]):
					nonempty += 1
		var entry := {"name": cn, "type": type_spec(cur_by_name[cn]),
			"stored_cells": stored, "nonempty_cells": nonempty,
			"lossy": nonempty > 0}
		(report["removed_columns"] as Array).append(entry)
		if nonempty > 0:
			var msg := "Removing column '%s' drops %d non-empty %s" \
				% [cn, nonempty, DatumText.plural(nonempty, "cell", "cells")]
			(report["lossy"] as Array).append(msg)
			if allow_lossy:
				report["dropped_cells"] = int(report["dropped_cells"]) + stored
			else:
				_migration_block(report, msg
					+ " (pass allow_lossy to drop the column anyway)")
		dup.remove_column(cn)
	# Retypes + constraint diffs for mapped columns.
	# Columns needing the clean->invalid cell check below:
	# [target name, old col, new col] for constraint changes,
	# [name, {}, new col, filled, existing] for added columns.
	# A pure retype needs no re-check: change_column_type
	# already refuses any conversion that would make a clean
	# cell invalid under the preserved constraints, and with no
	# constraint changes the target rules are those constraints.
	var changed_cols: Array = []
	var unique_risk := false
	var failed_retype := {}
	for tn in target_order:
		if not mapped_old.has(tn):
			continue
		var old_col: Dictionary = cur_by_name[mapped_old[tn]]
		var new_col: Dictionary = target_by_name[tn]
		var changes := _diff_column_changes(old_col, new_col)
		if not changes.is_empty():
			(report["constraint_changes"] as Array).append(
				{"name": tn, "changes": changes})
		var retyped := type_spec(old_col) != type_spec(new_col)
		var retype_preserved := 0
		if retyped:
			var res := dup.change_column_type(tn, type_spec(new_col))
			var entry := {"name": tn,
				"old_type": type_spec(old_col),
				"new_type": type_spec(new_col),
				"converted_cells": int(res.get("converted_cells", 0)),
				"issues": res.get("issues", []),
				"issue_count": int(res.get("issue_count", 0))}
			(report["retyped_columns"] as Array).append(entry)
			report["converted_cells"] = int(report["converted_cells"]) \
				+ int(entry["converted_cells"])
			retype_preserved = int(res.get("preserved_invalid_cells", 0))
			if not bool(res.get("ok", false)) \
					or int(entry["issue_count"]) > 0:
				failed_retype[tn] = true
				for issue in (entry["issues"] as Array).slice(0, 5):
					_migration_block(report, "Retype %s %s -> %s: %s"
						% [tn, entry["old_type"], entry["new_type"], issue])
				if int(entry["issue_count"]) > 5:
					_migration_block(report,
						"Retype %s: …and %d more conversion %s"
						% [tn, int(entry["issue_count"]) - 5, DatumText.plural(int(entry["issue_count"]) - 5, "issue", "issues")])
		if _flag(new_col, "unique_rows") and (retyped
				or not _flag(old_col, "unique_rows")):
			unique_risk = true
		if not changes.is_empty():
			changed_cols.append([tn, old_col, new_col])
		elif retyped:
			report["preserved_invalid_cells"] = \
				int(report["preserved_invalid_cells"]) + retype_preserved
		elif mapped_old[tn] == tn:
			(report["unchanged_columns"] as Array).append(tn)
	# Stamp the exact target schema onto mapped columns (a failed
	# retype keeps its old definition — the plan is blocked and
	# the simulation is only a preview).
	for tn in target_order:
		if not mapped_old.has(tn) or failed_retype.has(tn):
			continue
		for i in dup.columns.size():
			var c = dup.columns[i]
			if c is Dictionary and _name_text(c.get("name", "")) == tn:
				dup.columns[i] = _deep_copy_exact(target_by_name[tn])
				break
	# Added columns: schema + default fill (stale stored values
	# under the new name are kept, then checked below).
	for tn in added:
		var new_col: Dictionary = target_by_name[tn]
		dup.columns.append(_deep_copy_exact(new_col))
		var filled := 0
		var existing := 0
		var existing_cells: Array = []  # [row id, stored value]
		if _flag(new_col, "unique_rows"):
			unique_risk = true
		for r in dup.rows:
			if not (r is Dictionary):
				continue
			if not (r.get("values") is Dictionary):
				r["values"] = {}
			var vals: Dictionary = r["values"]
			if vals.has(tn):
				existing += 1
				existing_cells.append(
					[_name_text(r.get("id", "")), vals[tn]])
			else:
				vals[tn] = _default_view(new_col)
				filled += 1
		report["filled_cells"] = int(report["filled_cells"]) + filled
		(report["added_columns"] as Array).append({"name": tn,
			"type": type_spec(new_col),
			"default": _default_view(new_col),
			"filled_cells": filled, "existing_cells": existing})
		changed_cols.append([tn, {}, new_col, filled, existing_cells])
	# Target column order.
	var ordered: Array = []
	for tn in target_order:
		for c in dup.columns:
			if c is Dictionary and _name_text(c.get("name", "")) == tn:
				ordered.append(c)
				break
	dup.columns = ordered
	# --- clean -> invalid check on every changed/added column ---
	var ctx := dup._seed_self_ref_ctx({})
	var new_invalid := 0
	var samples: Array = []
	for spec in changed_cols:
		var tn: String = spec[0]
		var old_col: Dictionary = spec[1]
		var new_col: Dictionary = spec[2]
		if failed_retype.has(tn):
			continue
		if spec.size() > 3:
			# Added column: every filled cell holds the same
			# default, so judge it once and count; only stale
			# pre-existing values are checked cell by cell.
			if int(spec[3]) > 0:
				var fill_issue := _migration_cell_issue(new_col,
					_default_view(new_col), ctx)
				if fill_issue != "":
					new_invalid += int(spec[3])
					if samples.size() < 20:
						samples.append("%s: filled default %s (%d %s)"
							% [tn, fill_issue, int(spec[3]), DatumText.plural(int(spec[3]), "cell", "cells")])
			for pair in spec[4]:
				var ex_issue := _migration_cell_issue(new_col,
					pair[1], ctx)
				if ex_issue != "":
					new_invalid += 1
					if samples.size() < 20:
						samples.append("Row %s, %s: %s"
							% [pair[0], tn, ex_issue])
			continue
		var old_name := str(mapped_old.get(tn, ""))
		var old_plan := _exact_plan(old_col) \
			if not old_col.is_empty() else []
		var new_plan := _exact_plan(new_col)
		for i in rows.size():
			var nrow = dup.rows[i]
			var nvals = nrow.get("values", {}) \
				if nrow is Dictionary else {}
			var new_raw: Variant = (nvals as Dictionary)[tn] \
				if nvals is Dictionary \
					and (nvals as Dictionary).has(tn) \
				else _default_view(new_col)
			var new_issue := _migration_cell_issue(new_col,
				new_raw, ctx, new_plan)
			if new_issue == "":
				continue
			# The old side only decides new vs preserved:
			# judge it only when the new cell breaks (a
			# loosening migration judged every old cell
			# for a count that stayed zero).
			var old_issue := ""
			if not old_col.is_empty():
				var orow = rows[i]
				var ovals = orow.get("values", {}) \
					if orow is Dictionary else {}
				var old_raw: Variant = \
					(ovals as Dictionary)[old_name] \
					if ovals is Dictionary \
						and (ovals as Dictionary).has(old_name) \
					else _default_view(old_col)
				old_issue = _migration_cell_issue(old_col,
					old_raw, ctx, old_plan)
			if old_issue != "":
				report["preserved_invalid_cells"] = \
					int(report["preserved_invalid_cells"]) + 1
			else:
				new_invalid += 1
				if samples.size() < 20:
					var rid := _name_text((rows[i] as Dictionary).get("id", "")) \
						if rows[i] is Dictionary else ""
					samples.append("Row %s, %s: %s" % [rid, tn, new_issue])
	# unique_rows duplicates the migration would create (added
	# unique column filled with one default, unique_rows switched
	# on, retype already refuses its own case).
	# Only when a unique_rows rule is new/added/retyped can the
	# migration create duplicates; otherwise both scans are
	# O(rows) semantic-key work for a count that cannot grow.
	# Counted per target column, never as one net total:
	# removing a duplicate-holding column must not offset
	# duplicates an added/switched-on column creates (the
	# net count let remove-A + add-B pass). A mapped
	# column's pre-existing duplicates (under its old
	# name, renames included) stay preserved, not new.
	var new_dups := 0
	if unique_risk:
		var before_groups := _unique_groups()
		var after_groups := dup._unique_groups()
		for tn in after_groups.keys():
			var after_n := 0
			for key in (after_groups[tn] as Dictionary).keys():
				var members: Dictionary = \
					after_groups[tn][key][0]
				if members.size() >= 2:
					after_n += members.size()
			var before_n := 0
			var old_name := str(mapped_old.get(tn, ""))
			if old_name != "" and before_groups.has(old_name):
				for key in (before_groups[old_name] \
						as Dictionary).keys():
					var members: Dictionary = \
						before_groups[old_name][key][0]
					if members.size() >= 2:
						before_n += members.size()
			if after_n > before_n:
				new_dups += after_n - before_n
	if new_dups > 0:
		new_invalid += new_dups
		if samples.size() < 20:
			samples.append("%d %s would duplicate a unique-across-rows value"
				% [new_dups, DatumText.plural(new_dups, "cell", "cells")])
	report["new_invalid_cells"] = new_invalid
	report["new_invalid_samples"] = samples
	if new_invalid > 0:
		if allow_invalid:
			report["accepted_invalid_cells"] = new_invalid
		else:
			_migration_block(report,
				"%d %s would become invalid under the new schema (first: %s) — fix the data/defaults or pass allow_invalid"
				% [new_invalid, DatumText.plural(new_invalid, "cell", "cells"), str(samples[0]) if not samples.is_empty() else ""])
	# --- verdict ---
	var blocking: Array = report["blocking_issues"]
	report["issues"] = blocking.slice(0, 100)
	report["issue_count"] = blocking.size()
	report["ok"] = true
	report["can_apply"] = blocking.is_empty()
	if not blocking.is_empty() and str(report["error"]) == "":
		report["error"] = str(blocking[0])
	report["summary"] = {
		"added_columns": (report["added_columns"] as Array).size(),
		"removed_columns": (report["removed_columns"] as Array).size(),
		"renamed_columns": (report["renamed_columns"] as Array).size(),
		"retyped_columns": (report["retyped_columns"] as Array).size(),
		"constraint_changes": (report["constraint_changes"] as Array).size(),
		"unchanged_columns": (report["unchanged_columns"] as Array).size(),
		"converted_cells": int(report["converted_cells"]),
		"filled_cells": int(report["filled_cells"]),
		"dropped_cells": int(report["dropped_cells"]),
		"new_invalid_cells": new_invalid,
		"blocking_issues": blocking.size()}
	return {"report": report, "table": dup}

## Merge CSV text by row id (see merge_table). The file may carry
## a subset of this table's columns — only those cells update.
## Parse issues and merge issues are combined (exact duplicates
## reported once); a file that cannot be parsed at all changes
## nothing and returns ok=false with error set.
## --- Public Google Sheet CSV import ---
## Public sheets only ("Anyone with the link" / published to the
## web): there is no OAuth/API-key flow here, and the core does
## no network I/O. google_sheet_csv_url() turns a share/edit URL
## into the CSV export URL; fetch it with HTTPRequest (editor or
## game code; the editor's Merge Google Sheet action does
## this fetch for you) and hand the body to from_google_sheet_csv_text()
## or merge_google_sheet_csv_text(), which parse it exactly like
## from_csv/merge_csv and name the not-public case (Google serves
## an HTML sign-in page instead of CSV) instead of a CSV error.

## {ok, error, url}: the export?format=csv URL for a
## docs.google.com/spreadsheets share/edit/view/export URL
## (the signed-in-account spreadsheets/u/<digits>/d/… form
## included; gid preserved when the URL carries one, the
## fragment gid winning over a query gid), or the
## pub?output=csv URL for a published-to-web (d/e/…) URL.
static func google_sheet_csv_url(url: String) -> Dictionary:
	var fail := func(msg: String) -> Dictionary:
		return {"ok": false, "error": msg, "url": ""}
	var text := url.strip_edges()
	if text.is_empty():
		return fail.call("Google Sheet URL is empty")
	var scheme_at := text.find("://")
	if scheme_at < 0:
		return fail.call("Not a Google Sheet URL: " + _bounded_text(text))
	var scheme := text.left(scheme_at).to_lower()
	if scheme not in ["http", "https"]:
		return fail.call("Google Sheet URL must be http(s): " \
			+ _bounded_text(text))
	var rest := text.substr(scheme_at + 3)
	var slash := rest.find("/")
	if slash < 0:
		return fail.call("Not a Google Sheet URL: " + _bounded_text(text))
	var host := rest.left(slash).to_lower()
	# The default port spelled out (a copied link through
	# a proxy/redirect) is the same host; any other port
	# or a userinfo "@" is not.
	if host == "docs.google.com:" \
			+ ("443" if scheme == "https" else "80"):
		host = "docs.google.com"
	if host != "docs.google.com":
		return fail.call("Not a Google Sheet URL (host %s; " \
			% _bounded_text(host) \
			+ "share the sheet and copy its docs.google.com link)")
	var path_query := rest.substr(slash)
	var path := path_query
	for sep in ["?", "#"]:
		var at := path.find(sep)
		if at >= 0: path = path.left(at)
	var seg := path.split("/")
	# ["", "spreadsheets", "d", id, ...], [..., "d", "e",
	# id, ...], or the signed-in-account form with a
	# "u/<digits>" account slot before the "d":
	# spreadsheets/u/0/d/<id>/edit is the URL the browser
	# address bar actually shows, and it was refused.
	if seg.size() < 4 or seg[1] != "spreadsheets":
		return fail.call("Not a Google Sheet URL: " + _bounded_text(text))
	var at := 2
	if seg[2] == "u":
		var account := str(seg[3])
		var digits_only := not account.is_empty()
		for i in account.length():
			if account[i] < "0" or account[i] > "9":
				digits_only = false
		if not digits_only:
			return fail.call("Not a Google Sheet URL: " + _bounded_text(text))
		at = 4
	if seg.size() < at + 2 or seg[at] != "d":
		return fail.call("Not a Google Sheet URL: " + _bounded_text(text))
	# "d/e/<id>" is published-to-web only when what
	# follows the "e" is an id, not an action: a sheet
	# whose id is literally "e" (d/e/edit) read as a
	# published sheet named "edit" and fetched a pub URL
	# for a sheet that does not exist.
	var published := seg.size() >= at + 3 and seg[at + 1] == "e" \
		and str(seg[at + 2]) not in ["edit", "view",
			"pubhtml", "pub", "export", "copy", "preview",
			"htmlview", "gviz"]
	var sheet_id := str(seg[at + 2]) if published else str(seg[at + 1])
	if sheet_id.is_empty():
		return fail.call("Google Sheet URL has no sheet id: " \
			+ _bounded_text(text))
	for i in sheet_id.length():
		var ch := sheet_id[i]
		if not ((ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") \
				or (ch >= "0" and ch <= "9") or ch == "_" or ch == "-"):
			return fail.call("Google Sheet id has unexpected " \
				+ "characters: " + _bounded_text(sheet_id))
	# gid is a whole query/fragment parameter: a bare find
	# also matched "xgid=9" and "foo=gid=5" (wrong sheet
	# fetched) and read "gid=0abc" as gid 0. The fragment
	# gid wins over a query gid (the fragment is where
	# Sheets itself writes the active sheet, so a stale
	# ?gid= in a copied link must not override it): the
	# fragment is scanned first and a gid found there
	# decides, junk included; the query is only read when
	# the fragment carries no gid at all.
	var gid := ""
	var query_params := ""
	var fragment_params := ""
	var q_at := path_query.find("?")
	var h_at := path_query.find("#")
	if h_at >= 0:
		fragment_params = path_query.substr(h_at + 1)
	if q_at >= 0 and (h_at < 0 or q_at < h_at):
		query_params = path_query.substr(q_at + 1,
			h_at - q_at - 1) if h_at >= 0 \
			else path_query.substr(q_at + 1)
	for params_v in [fragment_params, query_params]:
		var params: String = params_v
		var found := false
		for pair_v in params.split("&"):
			var pair: String = pair_v
			var eq := pair.find("=")
			if eq < 0 or pair.substr(0, eq) != "gid":
				continue
			var value := pair.substr(eq + 1)
			var hash_at := value.find("#")
			if hash_at >= 0:
				value = value.left(hash_at)
			if value.is_empty() or not value.is_valid_int() \
					or value.begins_with("-") \
					or value.begins_with("+"):
				return fail.call("Google Sheet URL gid is not a number: " \
						+ _bounded_text(text))
			gid = value
			found = true
			break
		if found:
			break
	var out_url: String
	if published:
		out_url = "https://docs.google.com/spreadsheets/d/e/" \
			+ sheet_id + "/pub?output=csv"
	else:
		out_url = "https://docs.google.com/spreadsheets/d/" \
			+ sheet_id + "/export?format=csv"
	if gid != "": out_url += "&gid=" + gid
	return {"ok": true, "error": "", "url": out_url}

## The not-public failure as a named error, "" for CSV text:
## Google answers a private sheet's export URL with an HTML
## sign-in page, which from_csv would only call a bad header.
static func _google_sheet_html_error(text: String) -> String:
	# Slice before stripping: strip_edges() copied the whole
	# fetched CSV (megabytes) to judge its first bytes, and
	# a BOM before the doctype hid the sign-in page.
	var head := text.left(4096).strip_edges() \
		.trim_prefix("\ufeff").strip_edges().to_lower()
	# Leading HTML comments hid the doctype behind them.
	while head.begins_with("<!--"):
		var comment_end := head.find("-->")
		if comment_end < 0:
			break
		head = head.substr(comment_end + 3).strip_edges()
	head = head.left(512)
	# Only a document/error start counts: a CSV cell
	# holding "<title>sign in" is data, not a sign-in page.
	# Google also answers quota/permission failures with
	# an XML or JSON error body, which read as a bad CSV
	# header instead of the refusal it is.
	if head.begins_with("<?xml") \
			or head.begins_with("{\"error\"") \
			or head.begins_with("{ \"error\""):
		return "Google returned an error page, not CSV: " \
			+ "the sheet may not be public, or the export " \
			+ "was refused (quota/permission). Share it as " \
			+ "'Anyone with the link' (or publish it to " \
			+ "the web) and retry."
	if head.begins_with("<!doctype") or head.begins_with("<html"):
		return "Google returned a sign-in page, not CSV: the " \
			+ "sheet is not public. Share it as 'Anyone with " \
			+ "the link' (or publish it to the web) and retry; " \
			+ "private sheets need OAuth, which Datum " \
			+ "does not do."
	return ""

## from_csv for a fetched public-sheet CSV body (same return
## shape), with the not-public HTML case named above. The first
## sheet row must be the id header, like any CSV import.
static func from_google_sheet_csv_text(text: String,
		p_name: String = "Imported") -> Dictionary:
	var html_error := _google_sheet_html_error(text)
	if html_error != "":
		return {"ok": false, "error": html_error, "table": null,
			"issues": [html_error]}
	return from_csv(text, p_name)

## merge_csv for a fetched public-sheet CSV body (same return
## shape); the not-public HTML case merges nothing.
func merge_google_sheet_csv_text(text: String) -> Dictionary:
	var html_error := _google_sheet_html_error(text)
	if html_error != "":
		return {"ok": false, "error": html_error, "added": 0,
			"updated": 0, "unchanged": 0, "added_ids": [],
			"updated_ids": [], "issues": [html_error]}
	return merge_csv(text)

func merge_csv(text: String) -> Dictionary:
	var parsed := from_csv(text)
	# YAML/XML text read through from_csv can carry
	# synthesized row ids or a conversion guard hit
	# (duplicate key, rounded big int) exactly like
	# merge_json text: merging either would land values
	# on invented rows or overwrite with a value known
	# to differ from the file, so refuse whole.
	if parsed.get("table") != null \
			and bool(parsed.get("synthesized_ids", false)):
		var serr := ("Rows carry no 'id'/'Name' key; "
			+ "merge refused, table untouched — add row "
			+ "ids to the file, or Import it as a new table")
		return {"ok": false, "error": serr, "added": 0,
			"updated": 0, "unchanged": 0,
			"added_ids": [], "updated_ids": [],
			"issues": [serr]}
	var guard := _converted_guard_issue(parsed)
	if guard != "":
		return {"ok": false, "error": guard, "added": 0,
			"updated": 0, "unchanged": 0,
			"added_ids": [], "updated_ids": [],
			"issues": [guard]}
	return _merge_parsed(parsed)

## A YAML/XML conversion whose JSON form tripped a
## guard (duplicate key, big/rounded number, NUL): the
## merge_json rescan reads the original text, which for
## converted text cannot rebuild the blocker, so the
## named guard issue itself becomes the refusal.
static func _converted_guard_issue(
		parsed: Dictionary) -> String:
	var converted := false
	var guard := ""
	for issue in parsed.get("issues", []):
		var text_issue := str(issue)
		if text_issue.contains(" read as JSON"):
			converted = true
		if text_issue.begins_with("JSON integer ") \
				or text_issue.begins_with("JSON number ") \
				or text_issue.begins_with(
					"JSON duplicate key ") \
				or text_issue.begins_with(
					"JSON string contains"):
			guard = text_issue
	if converted and guard != "":
		return guard + "; merge refused, table untouched"
	return ""

## Merge JSON text by row id (see merge_table / merge_csv).
## Text holding an unquoted integer past exact double range,
## a duplicate object key, a \u0000 escape, or a number
## outside the finite double range refuses whole, table
## untouched: the parser already rounded / dropped / flushed
## a value before any cell could be named, so merging would
## overwrite good data with a value known to differ from the
## file (the rounded 9007199254740992 over a stored 7, the
## last duplicate "hp" over the stored struct, the 1e-999
## flushed to a clean-looking 0.0 over a stored 2.5) while
## merge_csv keeps the existing value for the same shapes,
## whose cells coerce can refuse one by one. Refused/missing
## cells in otherwise clean text merge like CSV: existing
## value kept, named in issues (see _import_refused_cells).
func merge_json(text: String) -> Dictionary:
	var parsed := from_json(text)
	if parsed.get("table") != null \
			and bool(parsed.get("synthesized_ids", false)):
		# Invented row_1… keys would merge onto unrelated
		# rows (or add phantom ones) — import replaces fine,
		# merge needs the file's own ids.
		var serr := ("JSON rows carry no 'id'/'Name' key; "
			+ "merge refused, table untouched — add row ids "
			+ "to the file, or Import it as a new table")
		return {"ok": false, "error": serr, "added": 0,
			"updated": 0, "unchanged": 0, "added_ids": [],
			"updated_ids": [], "issues": [serr]}
	if parsed.get("table") != null:
		# from_json already ran both guards and named any
		# hit in its issues; only rescan to build the exact
		# blocker wording when one actually fired. The
		# unconditional rescan paid the big-int regexes and
		# the duplicate-key byte walk a second time on
		# every clean merge.
		var guard_hit := false
		for issue in parsed.get("issues", []):
			var text_issue := str(issue)
			if text_issue.begins_with("JSON integer ") \
					or text_issue.begins_with("JSON number ") \
					or text_issue.begins_with(
						"JSON duplicate key ") \
					or text_issue.begins_with(
						"JSON string contains"):
				guard_hit = true
				break
		var clean_text := str(DatumJsonGuard
			._json_foreign_rewrite(text)[0])
		var blockers: Array = []
		if guard_hit:
			for token in _big_json_ints(clean_text):
				blockers.append("JSON integer %s is past exact number range and was rounded on import; merge refused, table untouched — quote it as \"%s\" to keep it exact" % [token, token])
			# The exponent guard rewrote the token before the
			# parser saw it (overflow to inf, which coerce then
			# refuses per cell — but underflow/flushed to 0.0,
			# a clean float that merged over the stored value).
			for token in _guard_json_exponents(
					text.trim_prefix("\ufeff"))[1]:
				blockers.append("JSON number %s is outside the finite number range and changed value on import (overflow/underflow); merge refused, table untouched — quote it as \"%s\" to keep it exact text" % [token, token])
			for dup_key in _duplicate_json_keys(clean_text):
				blockers.append("JSON duplicate key \"%s\": the parser kept the last value and dropped the earlier ones; merge refused, table untouched" % _bounded_text(dup_key))
			if _json_has_nul_escape(text):
				blockers.append("JSON string contains a \\u0000 escape, which the parser would replace with U+FFFD; merge refused, table untouched")
			if DatumJsonGuard._json_has_unpaired_surrogate(text):
				blockers.append("JSON string contains an unpaired surrogate escape, which imports as U+FFFD; merge refused, table untouched")
		if blockers.is_empty():
			# Converted YAML/XML: the rescan above read
			# the original text and cannot rebuild the
			# blocker its JSON form tripped.
			var converted := _converted_guard_issue(parsed)
			if converted != "":
				blockers.append(converted)
		if not blockers.is_empty():
			return {"ok": false, "error": str(blockers[0]),
				"added": 0, "updated": 0, "unchanged": 0,
				"added_ids": [], "updated_ids": [],
				"issues": blockers}
	return _merge_parsed(parsed)

func _merge_parsed(parsed: Dictionary) -> Dictionary:
	if parsed.get("table") == null:
		var err := str(parsed.get("error", "Import failed"))
		return {"ok": false, "error": err, "added": 0, "updated": 0,
			"unchanged": 0, "added_ids": [], "updated_ids": [],
			"issues": [err]}
	var out := merge_table(parsed["table"])
	var issues: Array = []
	# Set dedup, order kept: issues.has() per issue made a
	# merge with thousands of bad rows quadratic in the
	# issue count (8,000 bad rows: ~11 s shared VM).
	var seen_issues := {}
	# Cap summaries are counts, not issues: two identical
	# summaries from the import and merge reports each
	# stand for their own hidden entries, so deduping
	# them halved the folded total _cap_issues reports.
	for issue in parsed.get("issues", []):
		if _cap_summary_hidden(issue) >= 0 \
				or not seen_issues.has(issue):
			seen_issues[issue] = true
			issues.append(issue)
	for issue in out["issues"]:
		if _cap_summary_hidden(issue) >= 0 \
				or not seen_issues.has(issue):
			seen_issues[issue] = true
			issues.append(issue)
	out["ok"] = issues.is_empty()
	out["issues"] = _cap_issues(issues)
	return out

static func default_for(type: String, options: Array = []) -> Variant:
	return DatumCoerce.default_for(type, options)

## --- Scalar text primitives (datum_text.gd) ---------------
## Int/float text, bounded display text and resource-path
## helpers live in DatumText; DatumTable delegates to it.
static func _int_string_in_range(s: String) -> bool:
	return DatumText._int_string_in_range(s)

static func _is_packed_array(v: Variant) -> bool:
	return DatumText._is_packed_array(v)

static func _bounded_text(v: Variant, depth: int = 0) -> String:
	return DatumText._bounded_text(v, depth)

static func _name_text(v: Variant) -> String:
	return DatumText._name_text(v)

static func _normalize_resource_path(path: String) -> String:
	return DatumText._normalize_resource_path(path)

static func _resource_exists(path: String) -> bool:
	return DatumText._resource_exists(path)

static func _resolved_resource_path(path: String) -> String:
	return DatumText._resolved_resource_path(path)

static func _hex_float_text(v: float) -> String:
	return DatumText._hex_float_text(v)

static func _parse_float_text(s: String) -> Dictionary:
	return DatumText._parse_float_text(
		DatumCoerce._normalize_numeric_text(s))

## --- JSON numeric guards (datum_json_guard.gd) -----------
## Pre-parse JSON number scans live in DatumJsonGuard;
## DatumTable delegates to it.
static func _big_json_ints(text: String) -> Array:
	return DatumJsonGuard._big_json_ints(text)

static func _guard_json_exponents(text: String) -> Array:
	return DatumJsonGuard._guard_json_exponents(text)

static func _sig_above(sig: String, limit: String) -> bool:
	return DatumJsonGuard._sig_above(sig, limit)

static func _json_exponent_error(token: String) -> String:
	return DatumJsonGuard._json_exponent_error(token)

static func _duplicate_json_keys(text: String) -> Array:
	return DatumJsonGuard._duplicate_json_keys(text)

static func _json_has_nul_escape(text: String) -> bool:
	return DatumJsonGuard._json_has_nul_escape(text)

static func _duplicate_key_error(text: String, label: String) -> String:
	return DatumCoerce._duplicate_key_error(text, label)

static func _coerce_random_range(value: Variant) -> Dictionary:
	return DatumCoerce._coerce_random_range(value)

static func _coerce_struct(value: Variant, col: Dictionary) -> Dictionary:
	return DatumCoerce._coerce_struct(value, col)

static func _cell_coord(v: Variant) -> Array:
	return DatumCoerce._cell_coord(v)

static func _coerce_point_list(value: Variant, key: String,
		label: String, allow_easing: bool = false) -> Dictionary:
	return DatumCoerce._coerce_point_list(value, key, label, allow_easing)

static func _coerce_curve(value: Variant) -> Dictionary:
	return DatumCoerce._coerce_curve(value)

static func _coerce_gradient(value: Variant) -> Dictionary:
	return DatumCoerce._coerce_gradient(value)

static func coerce(value: Variant, col: Dictionary) -> Dictionary:
	return DatumCoerce.coerce(value, col)

## Exactness plan for a column: [kind, aux, aux2]. kind: 1 string,
## 2 int, 3 float, 4 bool, 5 enum (aux = options), 6 color,
## 7 vector2, 8 vector3, 9 path/ref, 10 array (aux = element
## kind, aux2 = element aux), 11 stringname, 12 random_range
## (canonical dict), 13 struct (aux = [[field name, field plan],
## ...]), 14 curve, 15 gradient (canonical dicts),
## 0 = never exact (coerce decides). Struct/curve/gradient were
## kind 0, so distinct/group/stats/validate paid a full coerce
## plus a semantic-key string for every stored cell (a 20k-row
## struct distinct ran ~14x a string column's).
## validate() builds one plan per column instead of re-reading
## str(col.type) and allocating a result Array per cell.
static func _exact_plan(col: Dictionary) -> Array:
	match _name_text(col.get("type", "string")):
		"string": return [1, null, null]
		"int": return [2, null, null]
		"float": return [3, null, null]
		"bool": return [4, null, null]
		"enum":
			# Options as a set : validate() checked
			# every cell with Array.has over the option list,
			# so a 1,000-option enum cost a linear scan per
			# row. _exact_scalar accepts the set or a list.
			var opt_set := {}
			if col.get("options", []) is Array:
				for o in col["options"]:
					opt_set[o] = true
			return [5, opt_set, null]
		"color": return [6, null, null]
		"vector2": return [7, null, null]
		"vector3": return [8, null, null]
		"texture", "scene", "resource", "ref": return [9, null, null]
		"stringname": return [11, null, null]
		"random_range": return [12, null, null]
		"curve": return [14, null, null]
		"gradient": return [15, null, null]
		"struct":
			# A corrupt schema stays kind 0: coerce flags it
			# by name, the exact check never guesses.
			if _struct_fields_issue(col.get("fields", [])) != "":
				return [0, null, null]
			var field_plans: Array = []
			for f in _clean_struct_fields(struct_fields_of(col)):
				field_plans.append([str(f["name"]),
					_exact_plan(_field_column(f))])
			return [13, field_plans, null]
		"array":
			var ep := _exact_plan(element_column(col))
			# Nested arrays are not an element type: never exact.
			return [10, int(ep[0]) if int(ep[0]) != 10 else 0, ep[1]]
	return [0, null, null]

## Is v already exactly what coerce(v, col) would return, for a
## scalar kind from _exact_plan? (A float column's int cell is
## handled by callers: it converts. An int element in a float
## array is NOT exact, matching coerce's array rebuild.)
static func _exact_scalar(v: Variant, kind: int, opts: Variant) -> bool:
	match kind:
		1: return v is String
		2: return v is int
		3: return v is float and is_finite(v)
		4: return v is bool
		5: return v is String and (opts.is_empty() or opts.has(v))
		6: return v is Color and is_finite(v.r) and is_finite(v.g) \
			and is_finite(v.b) and is_finite(v.a)
		7: return v is Vector2 and is_finite(v.x) and is_finite(v.y)
		8: return v is Vector3 and is_finite(v.x) and is_finite(v.y) \
			and is_finite(v.z)
		9: return v is String and v == v.strip_edges()
		11: return v is StringName
		12: return v is Dictionary and v.size() == 2 \
			and v.get("min") is float and v.get("max") is float \
			and is_finite(v["min"]) and is_finite(v["max"]) \
			and v["min"] <= v["max"]
	return false

## Is every element of v exact under an array plan (kind 10)?
static func _exact_array(v: Array, plan: Array) -> bool:
	var ekind := int(plan[1])
	if ekind == 0:
		return false
	# Common scalar kinds inline: a helper call per element
	# made every exactness scan of a large array cell (read,
	# validate, stats) pay thousands of calls.
	match ekind:
		1:
			for item in v:
				if not (item is String): return false
			return true
		2:
			for item in v:
				if not (item is int): return false
			return true
		3:
			for item in v:
				if not (item is float and is_finite(item)):
					return false
			return true
		4:
			for item in v:
				if not (item is bool): return false
			return true
		11:
			for item in v:
				if not (item is StringName): return false
			return true
	for item in v:
		if not _exact_kind_value(item, ekind, plan[2], null):
			return false
	return true

## Is v already exactly what coerce would return, under a
## plan kind + its aux slots? Container kinds recurse on
## the plan, never on the value's shape alone, so a cyclic
## or over-deep corrupt cell terminates at the schema's
## depth and reads not-exact (coerce refuses it by name).
## The container checks are stricter than coerce: only the
## canonical stored shape is exact (every struct field
## present and exact, curve points sorted float pairs,
## gradient stops sorted with canonical hex), so anything
## coerce would rewrite falls through to coerce.
static func _exact_kind_value(v: Variant, kind: int,
		aux: Variant, aux2: Variant) -> bool:
	match kind:
		10:
			return v is Array and _exact_array(v,
				[10, aux, aux2])
		13:
			if not (v is Dictionary):
				return false
			var fields: Array = aux
			if (v as Dictionary).size() != fields.size():
				return false
			for fp in fields:
				if not (v as Dictionary).has(fp[0]):
					return false
				var fplan: Array = fp[1]
				if not _exact_kind_value(
						(v as Dictionary)[fp[0]],
						int(fplan[0]), fplan[1], fplan[2]):
					return false
			return true
		14:
			if not (v is Dictionary) \
					or (v as Dictionary).size() < 1 \
					or (v as Dictionary).size() > 2 \
					or not (v as Dictionary).has("points"):
				return false
			for k in (v as Dictionary).keys():
				# Size 1..2 + points alone let {points, bogus}
				# read exact: JSON import/merge and validate
				# accepted an unknown key clean where coerce
				# (CSV/XLSX text) refuses it by name.
				if not (k is String) \
						or (str(k) != "points"
							and str(k) != "easing"):
					return false
			if (v as Dictionary).has("easing"):
				var easing = (v as Dictionary)["easing"]
				if not (easing is String) \
						or easing == "linear" \
						or easing not in CURVE_EASINGS:
					return false
			var points = (v as Dictionary)["points"]
			if not (points is Array) \
					or (points as Array).size() > 10000:
				return false
			var prev_x := 0.0
			for i in (points as Array).size():
				var pt = (points as Array)[i]
				if not (pt is Array) \
						or (pt as Array).size() != 2 \
						or not ((pt as Array)[0] is float) \
						or not ((pt as Array)[1] is float) \
						or not is_finite((pt as Array)[0]) \
						or not is_finite((pt as Array)[1]) \
						or (i > 0
							and float((pt as Array)[0])
								<= prev_x):
					return false
				prev_x = float((pt as Array)[0])
			return true
		15:
			if not (v is Dictionary) \
					or (v as Dictionary).size() != 1 \
					or not (v as Dictionary).has("stops"):
				return false
			var stops = (v as Dictionary)["stops"]
			if not (stops is Array) \
					or (stops as Array).size() > 10000:
				return false
			var prev_at := 0.0
			for i in (stops as Array).size():
				var stop = (stops as Array)[i]
				if not (stop is Array) \
						or (stop as Array).size() != 2 \
						or not ((stop as Array)[0] is float) \
						or not is_finite((stop as Array)[0]) \
						or float((stop as Array)[0]) < 0.0 \
						or float((stop as Array)[0]) > 1.0 \
						or (i > 0
							and float((stop as Array)[0])
								<= prev_at) \
						or not _exact_gradient_hex(
							(stop as Array)[1]):
					return false
				prev_at = float((stop as Array)[0])
			return true
	return _exact_scalar(v, kind, aux)

## Canonical gradient stop color: "#rrggbb", or "#rrggbbaa"
## only when alpha is below 1 (coerce drops a trailing ff),
## lowercase hex throughout.
static func _exact_gradient_hex(v: Variant) -> bool:
	if not (v is String):
		return false
	var s: String = v
	if (s.length() != 7 and s.length() != 9) \
			or not s.begins_with("#"):
		return false
	if s.length() == 9 and s.ends_with("ff"):
		return false
	for i in range(1, s.length()):
		var ch := s[i]
		if not ((ch >= "0" and ch <= "9")
				or (ch >= "a" and ch <= "f")):
			return false
	return true

## Can cell_issue(col, coerced) ever report anything, for a value
## that already coerced cleanly? validate() skips the call for
## unconstrained columns (the common case): required-empty is
## checked by validate itself, coerced values are always finite,
## and bounds/pattern/max_length only bite the types below.
## The write-path gate: cell_issue on a value coerce already
## accepted can only report a rule _cell_issue_needed names,
## or required-empty. validate/merge/paste already skip the
## call for unconstrained columns; the single/bulk writers
## below paid it per cell anyway, so appending one element
## to a large array cell rescanned every stored element.
static func _issue_check_needed(col: Dictionary) -> bool:
	return _cell_issue_needed(col) or _flag(col, "required")

static func _cell_issue_needed(col: Dictionary) -> bool:
	var type := _name_text(col.get("type", "string"))
	if type == "array":
		if _flag(col, "unique"): return true
		for k in ["min_items", "max_items"]:
			if _is_int_setting(col.get(k)) and int(col[k]) >= 0:
				return true
		return _cell_issue_needed(element_column(col))
	if type in ["ref", "texture", "scene", "resource"]: return true
	if type == "struct":
		# Only a ref field (nested included) can report
		# on a coerced struct; a corrupt schema is coerce's to
		# flag in validate's row loop, never exact here.
		if _struct_fields_issue(col.get("fields", [])) != "":
			return false
		for f in _clean_struct_fields(struct_fields_of(col)):
			if _cell_issue_needed(_field_column(f)): return true
		return false
	if (type == "int" or type == "float") \
			and (col.has("min") or col.has("max")):
		return true
	if type == "string" or type == "stringname" or type == "enum":
		if _is_int_setting(col.get("max_length")) \
				and int(col["max_length"]) >= 0:
			return true
		if col.has("pattern") and not (
				(col["pattern"] is String or col["pattern"] is StringName)
				and str(col["pattern"]) == ""):
			return true
	return false

## [true, value] when v is already exactly what coerce(v, col)
## would return, so validate() can skip the coerce round-trip
## (a result Dictionary per cell) on stored, typed data. Mirrors
## coerce's conversions: a float column's int cell converts, a
## path/ref cell must already be stripped, an enum cell must be
## in options, array elements must each be exact.
static func _exact_coerced(v: Variant, col: Dictionary, ecol_hint: Dictionary = {}) -> Array:
	var plan := _exact_plan(col)
	var kind := int(plan[0])
	if kind == 10:
		if not (v is Array): return [false, null]
		var ekind := int(plan[1])
		var eopts: Variant = plan[2]
		if not ecol_hint.is_empty():
			var ep := _exact_plan(ecol_hint)
			ekind = int(ep[0]) if int(ep[0]) != 10 else 0
			eopts = ep[1]
		if ekind == 0: return [false, null]
		for item in v:
			if not _exact_kind_value(item, ekind, eopts, null):
				return [false, null]
		return [true, v]
	if kind == 3 and v is int: return [true, float(v)]
	return [true, v] if _exact_kind_value(v, kind, plan[1],
		plan[2]) else [false, null]

## CSV cell text -> typed value for the shapes a spreadsheet /
## to_csv actually emits, [true, value]; [false, null] hands the
## cell to coerce(), which stays the authority for everything
## else (whitespace-padded numbers, hex floats, color/vector
## text, every refusal and its message). CSV cells are always
## text, so int/float/bool/array columns otherwise paid a full
## coerce() — result Dictionary, type match, element_column
## rebuild — per cell (~195 ms of a 10k-row from_csv).
static func _csv_text_value(raw: String, plan: Array) -> Array:
	var kind := int(plan[0])
	match kind:
		1, 5, 9:  # string / enum / path-ref: exact as-is or coerce
			return [true, raw] if _exact_scalar(raw, kind, plan[1]) \
				else [false, null]
		11:  # stringname: the cell text is the name
			return [true, StringName(raw)]
		2:  # int: is_valid_int rejects padding, so no strip needed
			if raw.is_valid_int() and _int_string_in_range(raw):
				return [true, raw.to_int()]
		3:
			var f := _csv_float_value(raw)
			if f[0]: return f
		4:  # bool: coerce's exact lowercase spellings
			if raw in ["true", "1", "yes", "y", "on"]: return [true, true]
			if raw in ["false", "0", "no", "n", "off", ""]:
				return [true, false]
		10:
			return _csv_array_value(raw, plan)
	return [false, null]

## [true, float] for plain decimal text _parse_float_text would
## accept unchanged. Hex text, padded text and absurd exponents
## fall back: to_float() warns past ~1e1000 and reads overflow as
## inf / underflow as 0, all of which _parse_float_text refuses
## with a message instead of storing a changed value.
static func _csv_float_value(raw: String) -> Array:
	if raw.length() > 400 or not raw.is_valid_float() \
			or DatumText._float_text_dangling_exponent(raw):
		# Dangling exponent (".5e"): to_float() below read
		# it as 5.0; coerce refuses it by name instead.
		return [false, null]
	var e_at := raw.find("e")
	if e_at < 0: e_at = raw.find("E")
	if e_at >= 0:
		# Exponent magnitude past 400 can only overflow/underflow
		# (or warn in to_float); a long zero-padded mantissa
		# compensating it is coerce's call, not the fast path's.
		var exp_digits := raw.substr(e_at + 1).trim_prefix("-") \
			.trim_prefix("+").lstrip("0")
		if exp_digits.length() > 3 \
				or (not exp_digits.is_empty() and exp_digits.to_int() > 400):
			return [false, null]
	var f := raw.to_float()
	if not is_finite(f): return [false, null]
	if f == 0.0:
		# Nonzero mantissa flushing to 0 is a refusal in coerce.
		for ch in raw:
			if ch >= "1" and ch <= "9": return [false, null]
	return [true, f]

## Array CSV cell: JSON form (["a","b"], [1,2]) or shorthand
## (a;b, 1;2) with scalar elements. Anything the element checks
## below do not model exactly — nested values, numeric elements
## in a string/enum/ref array (coerce textifies them), color /
## vector element text, big unquoted ints — falls back whole.
static func _csv_array_value(raw: String, plan: Array) -> Array:
	var ekind := int(plan[1])
	# Only scalar element kinds are modeled below; struct
	# (13), random_range (12), curve (14) and gradient (15)
	# elements fell through the match appending nothing and
	# imported as [] with ok=true. Fall back whole so
	# coerce reads them exactly.
	if ekind not in [1, 2, 3, 4, 5, 9, 11]:
		return [false, null]
	if raw.is_empty() or raw.strip_edges().is_empty():
		return [true, []]  # coerce: empty text is an empty array
	if raw.begins_with("["):
		# Same \u0000 refusal as coerce: the JSON parser
		# rewrites the escape to U+FFFD (with engine
		# Unicode spam), so a string element carrying it
		# imported changed under ok=true — and merge_csv
		# overwrote a good cell with the U+FFFD form.
		# One native scan; a literal escaped backslash
		# also falls back, where coerce's parity-aware
		# guard accepts it exact. (An unpaired surrogate
		# escape already fails the parse below into the
		# same fallback. Numeric/bool element kinds
		# refuse a string element on type anyway, so
		# only string-like kinds pay the scan.)
		if ekind in [1, 5, 9, 11] and raw.contains("\\u0000"):
			return [false, null]
		# Same big-int refusal as coerce (float elements exempt):
		# fall back so the issue text is coerce's.
		if ekind != 3 and raw.length() >= 16 \
				and not _big_json_ints(raw).is_empty():
			return [false, null]
		var guarded := _guard_json_exponents(raw)
		if not (guarded[1] as Array).is_empty():
			return [false, null]  # coerce names the exponent
		var json := JSON.new()
		if json.parse(str(guarded[0])) != OK or not (json.data is Array):
			return [false, null]
		var out := []
		for item in json.data:
			match ekind:
				1:
					if not (item is String): return [false, null]
					out.append(item)
				11:
					if not (item is String): return [false, null]
					out.append(StringName(item))
				5:
					if not (item is String) \
							or not _exact_scalar(item, 5, plan[2]):
						return [false, null]
					out.append(item)
				9:
					if not (item is String) or item != item.strip_edges():
						return [false, null]
					out.append(item)
				2:
					# JSON numbers arrive as float; 1.5 must not
					# truncate (coerce refuses it).
					if item is int: out.append(item)
					elif item is float and is_finite(item) \
							and item == floor(item) \
							and item >= -9223372036854775808.0 \
							and item < 9223372036854775808.0:
						out.append(int(item))
					else: return [false, null]
				3:
					if item is float and is_finite(item): out.append(item)
					elif item is int: out.append(float(item))
					else: return [false, null]
				4:
					if not (item is bool): return [false, null]
					out.append(item)
		return [true, out]
	if raw.strip_edges().begins_with("["):
		return [false, null]  # padded JSON: coerce strips, we don't
	# Shorthand: elements are stripped text (coerce's split).
	var out := []
	for piece in raw.split(";"):
		var s := piece.strip_edges()
		match ekind:
			1, 9:
				out.append(s)
			11:
				out.append(StringName(s))
			5:
				if not _exact_scalar(s, 5, plan[2]):
					return [false, null]
				out.append(s)
			2:
				if not s.is_valid_int() or not _int_string_in_range(s):
					return [false, null]
				out.append(s.to_int())
			3:
				var f := _csv_float_value(s)
				if not f[0]: return [false, null]
				out.append(f[1])
			4:
				if s in ["true", "1", "yes", "y", "on"]: out.append(true)
				elif s in ["false", "0", "no", "n", "off", ""]:
					out.append(false)
				else: return [false, null]
	return [true, out]

func validate() -> Array:
	return _cap_issues(_validate_impl().issues)

## validate() plus a custom per-row hook, for the cross-field
## rules schema constraints cannot express ("an epic must cost
## more than a common", "damage below health"). The hook is
## called once per row as hook(row, table) with a get_row-style
## Dictionary copy (missing cells read as defaults; editing it
## edits nothing) and returns: "" / null / [] / true for ok, a
## String issue, an Array of String issues, or false for a
## generic failure. Issues come back after validate()'s, each
## prefixed "Row <id>: " — return the bare message. Any other
## return type is itself reported by row instead of being
## silently treated as ok. The hook is code, never stored in
## the .tres, and must not script-error (GDScript errors cannot
## be caught here); an invalid Callable is reported, not called,
## and so is one taking other than exactly 2 arguments — a
## func(row) hook script-errored per row and its null result
## read as "ok", a green [] for a rule that never ran (the
## DatumQuery.where_callable / extension-registration rule). A
## bound callable reports its remaining count, so bind() stays
## exact.
func validate_with(hook: Callable) -> Array:
	# Uncapped base, capped once at the end, so the summary
	# total counts hook issues too.
	var issues: Array = _validate_impl().issues
	if not hook.is_valid():
		issues.append("Custom validation hook is not a valid Callable")
		return _cap_issues(issues)
	if hook.get_argument_count() != 2:
		issues.append("Custom validation hook must take exactly 2 "
			+ "arguments (row, table); it takes %d; wrap it: "
			% hook.get_argument_count()
			+ "func(row, table): return mine(row)")
		return _cap_issues(issues)
	for row in all_rows():
		var rid := str((row as Dictionary).get("id", ""))
		var res: Variant = hook.call(row, self)
		# Type checks before ==: Variant equality across types ("x" == true)
		# is a script error, not false. A blank String is no issue, bare or
		# inside the Array: [""] would otherwise report "Row a: " while ""
		# alone is OK.
		if res == null or (res is String and res.strip_edges() == "") \
				or (res is StringName and str(res).strip_edges() == "") \
				or (res is bool and res):
			continue
		if res is Array and (res as Array).is_empty():
			continue
		if res is String or res is StringName:
			issues.append("Row %s: %s" % [rid, res])
		elif res is Array:
			for entry in res:
				if (entry is String or entry is StringName) \
						and str(entry).strip_edges() == "":
					continue
				issues.append("Row %s: %s" % [rid, entry] \
					if entry is String or entry is StringName \
					else "Row %s: custom validation returned a non-string issue: %s"
						% [rid, _bounded_text(entry)])
		elif res is bool:
			issues.append("Row %s: custom validation failed" % rid)
		else:
			issues.append(
				"Row %s: custom validation returned %s, not an issue string"
				% [rid, _bounded_text(res)])
	return _cap_issues(issues)

## --- Localization / TranslationServer ---------------
## The column-per-locale layout missing_translations() already
## reports on — string columns named <field>_<locale> (name_en,
## name_ar, desc_en, desc_ar) — now also exports to Godot's own
## localization: to_translations() builds one Translation
## resource per locale, register_translations() hands them to
## TranslationServer (so tr(key) / TranslationServer.translate
## resolve them, with Godot's locale fallback: ar_EG reads ar),
## save_translations() writes <name>_<locale>.translation files
## for Project Settings > Internationalization, and
## localized_cell() reads one cell straight from the table
## without registering anything. Message keys are
## "<key_prefix>.<row_id>.<field>" (key_prefix defaults to
## table_name, "" drops it): stable across edits as long as row
## ids are, and namespaced so two tables never collide.
## Only stored cells become messages — a missing cell does not
## stamp the column default into every language — and blank
## cells are skipped unless options.include_empty, so an
## untranslated string falls back through TranslationServer
## instead of showing "". The missing list reuses
## missing_translations() (two or more locales), so the export
## report and the CI report can never disagree. stringname
## locale columns are not read, same as missing_translations:
## one layout, one rule.

## Locales stripped, de-duplicated, non-strings and blanks
## dropped (order kept), each in Godot's canonical spelling
## (language lower-case, script Title-case, region
## upper-case, underscore-joined): "EN" -> en, "en-us" ->
## en_US, "zh-hans-cn" -> zh_Hans_CN. Keeping the caller's
## spelling exported a Translation whose locale was "EN",
## which TranslationServer never matches for a game running
## in "en" — the export reported ok and every string
## silently stayed untranslated; the file was likewise
## <name>_EN.translation. De-duplication is on the canonical
## form: ["en", "EN"] is one locale spelled twice, and
## counting it as two let missing_translations run a
## two-locale check over a single language.
static func _canonical_locale(s: String) -> String:
	var parts := s.replace("-", "_").split("_", false)
	var out: Array = []
	for i in parts.size():
		var part := str(parts[i])
		if i == 0:
			out.append(part.to_lower())
		elif part.length() == 4:
			out.append(part.substr(0, 1).to_upper()
				+ part.substr(1).to_lower())
		else:
			out.append(part.to_upper())
	return "_".join(out)

static func _clean_locales(locales: Array) -> Array:
	var clean: Array = []
	var seen := {}
	for loc in locales:
		if loc is String or loc is StringName:
			var s := str(loc).strip_edges()
			if s == "":
				continue
			var canon := _canonical_locale(s)
			if not seen.has(canon):
				seen[canon] = true
				clean.append(canon)
	return clean

## "" when every locale entry is a string, else a refusal
## naming the junk: _clean_locales dropped a non-string
## entry silently, so to_translations(["en", 42]) and
## save_translations(["en", 42]) reported ok=true (the
## save even wrote files) and validate_folder passed CI
## green on a locale that was never checked. Every
## sibling name-list door (export columns, DatumQuery.select,
## bulk row ids) refuses a non-string entry by name.
## Blank strings and duplicates still clean away.
static func _locales_issue(locales: Array) -> String:
	for loc in locales:
		if not (loc is String or loc is StringName):
			return "Locale is not a string: %s (%s)" % [
				_bounded_text(loc),
				type_string(typeof(loc))]
	return ""

## field -> {locale: column name} for the <field>_<locale>
## string columns; first definition wins like every reader.
## The longest matching locale suffix wins, whatever order the
## caller listed locales in: with ["en", "us_en"], name_us_en
## is field "name" in us_en, not field "name_us" in en (which
## left the us_en export silently empty). The suffix match
## is case-insensitive: locales are not case-sensitive
## ("EN" is en), so name_en answers a caller asking for
## "EN" instead of matching no field at all — which
## missing_translations then passed vacuously.
func _locale_fields(clean: Array,
		issues: Variant = null) -> Dictionary:
	var by_length := clean.duplicate()
	by_length.sort_custom(func(a, b):
		return str(a).length() > str(b).length())
	var fields := {}
	# Field identity is case-insensitive like column
	# identity: name_en + Name_ar is one field (the first
	# spelling keys it), not two fields each missing the
	# other locale with keys differing only by case.
	var field_by_lower := {}
	for c in columns:
		if not (c is Dictionary): continue
		var n := _name_text(c.get("name", ""))
		if n == "": continue
		if _name_text(c.get("type", "")) != "string": continue
		for loc in by_length:
			# Column names are identifiers, so the suffix
			# a column can carry is the underscore form
			# whatever spelling the caller used.
			var suffix := "_" + str(loc).replace("-", "_")
			if n.length() > suffix.length() \
					and n.to_lower().ends_with(suffix.to_lower()):
				var raw_field := n.substr(0,
					n.length() - suffix.length())
				var field := str(field_by_lower.get(
					DatumText._identity_key(raw_field), raw_field))
				field_by_lower[DatumText._identity_key(raw_field)] = field
				if not fields.has(field): fields[field] = {}
				if (fields[field] as Dictionary).has(loc):
					# A second column for one field+locale
					# (name_en beside Name_en) was silently
					# shadowed / exported under a second
					# key; first wins, named when the
					# caller collects issues.
					if issues is Array:
						(issues as Array).append(
							"Column %s duplicates %s for field %s locale %s; first column kept in translation export"
							% [n, str(fields[field][loc]),
								field, str(loc)])
				else:
					(fields[field] as Dictionary)[loc] = n
				break
	return fields

## The TranslationServer message key for one localized cell:
## "<key_prefix>.<row_id>.<field>". key_prefix null (the
## default) uses table_name; "" drops the prefix.
func translation_key(row_id: String, field: String,
		key_prefix: Variant = null) -> String:
	var prefix := table_name.strip_edges() if key_prefix == null \
		else str(key_prefix).strip_edges()
	# Escape % and . inside each part: table "a.b" row "c"
	# and table "a" row "b.c" both joined to a.b.c.name and
	# the second table was silently shadowed.
	var parts: Array = []
	# Only the prefix segment may drop out: an empty row
	# or field segment keeps its place, or ("", "name")
	# and ("name", "") spelled one key and shadowed.
	var segments := [prefix, row_id, field]
	for i in segments.size():
		if i == 0 and str(segments[i]) == "":
			continue
		parts.append(str(segments[i]).replace("%", "%25") \
			.replace(".", "%2E"))
	return ".".join(parts)

## Options shared by to_translations/register_translations/
## save_translations: {key_prefix: String (default table_name,
## "" = none), include_empty: bool (default false)}. Returns
## {ok, error, key_prefix, include_empty}; unknown keys and
## wrong types are refused by name, like migration options.
func _translation_options(options: Dictionary) -> Dictionary:
	var out := {"ok": false, "error": "",
		"key_prefix": table_name.strip_edges(),
		"include_empty": false}
	for k in options.keys():
		if str(k) not in ["key_prefix", "include_empty"]:
			out["error"] = "Unknown translation option: " + str(k)
			return out
	if options.has("key_prefix"):
		if not (options["key_prefix"] is String
				or options["key_prefix"] is StringName):
			out["error"] = "key_prefix must be a string: " \
				+ _bounded_text(options["key_prefix"])
			return out
		out["key_prefix"] = str(options["key_prefix"]).strip_edges()
	if options.has("include_empty"):
		if not (options["include_empty"] is bool):
			out["error"] = "include_empty must be a bool: " \
				+ _bounded_text(options["include_empty"])
			return out
		out["include_empty"] = bool(options["include_empty"])
	out["ok"] = true
	return out

## Build one Translation resource per locale from the
## <field>_<locale> string columns. Returns {ok, error,
## locales, fields, translations: {locale: Translation},
## messages: {locale: {key: text}}, message_count,
## missing_count, missing (missing_translations entries, two
## or more locales), skipped_rows, issues, issue_count, text}.
## ok means the export is clean; missing translations are
## reported in missing_count but do not flip ok (the strict
## action is missing_translations), while a non-string draft
## cell, a duplicate row id overwriting a key, or a corrupt
## row is named in issues and flips it. Nothing is registered
## or saved here.
func to_translations(locales: Array,
		options: Dictionary = {}) -> Dictionary:
	var clean := _clean_locales(locales)
	var out := {"ok": false, "error": "", "locales": clean,
		"fields": [], "translations": {}, "messages": {},
		"message_count": 0, "missing_count": 0, "missing": [],
		"skipped_rows": 0, "issues": [], "issue_count": 0,
		"text": ""}
	var locale_issue := _locales_issue(locales)
	if locale_issue != "":
		out["error"] = locale_issue
		out["text"] = out["error"]
		return out
	if clean.is_empty():
		out["error"] = "to_translations needs at least one locale"
		out["text"] = out["error"]
		return out
	var opts := _translation_options(options)
	if not opts.ok:
		out["error"] = str(opts.error)
		out["text"] = out["error"]
		return out
	var locale_issues: Array = []
	var fields := _locale_fields(clean, locale_issues)
	var field_names: Array = fields.keys()
	field_names.sort()
	out["fields"] = field_names
	if field_names.is_empty():
		out["error"] = "No <field>_<locale> string columns for locales %s" \
			% ", ".join(clean)
		out["text"] = out["error"]
		return out
	var translations := {}
	var messages := {}
	for loc in clean:
		var tr := Translation.new()
		tr.locale = str(loc)
		translations[loc] = tr
		messages[loc] = {}
	var issues: Array = []
	issues.append_array(locale_issues)
	var seen_ids := {}
	var key_owners := {}  # locale -> {key: [row_id, field]}
	for loc in clean:
		key_owners[loc] = {}
	var skipped := 0
	for r in rows:
		if not (r is Dictionary) \
				or not ((r as Dictionary).get("values") is Dictionary):
			skipped += 1
			continue
		var rid := _name_text((r as Dictionary).get("id", ""))
		if rid.strip_edges().is_empty():
			# An empty id exported under key ".<field>" with
			# ok=true; corrupt identity is named, like a
			# duplicate id below, and the row is skipped.
			issues.append("Row id is empty; skipped in translation export")
			skipped += 1
			continue
		if seen_ids.has(rid):
			issues.append("Duplicate row id %s: its translation keys overwrite the first row's" % rid)
		seen_ids[rid] = true
		var vals: Dictionary = (r as Dictionary)["values"]
		for field in field_names:
			var cols: Dictionary = fields[field]
			for loc in clean:
				if not cols.has(loc): continue
				var cname: String = cols[loc]
				if not vals.has(cname): continue
				var v = vals[cname]
				var text := ""
				if v == null:
					if not bool(opts.include_empty):
						continue
				elif not (v is String or v is StringName):
					issues.append("Row %s, %s: not a string (%s); skipped in translation export"
						% [rid, cname, _bounded_text(v)])
					continue
				else:
					text = str(v)
					if text.strip_edges().is_empty() \
							and not bool(opts.include_empty):
						continue
				var key := translation_key(rid, field,
					opts.key_prefix)
				var owners: Dictionary = key_owners[loc]
				if owners.has(key) \
						and owners[key] != [rid, field]:
					# Two row/field pairs spelling one key (dotted row ids
					# against dotted corrupt column names): the second text
					# would otherwise silently replace the first. A
					# duplicate row id keeps its named overwrite above.
					issues.append("Translation key %s collides: row %s field %s and row %s field %s produce the same key; first text kept"
						% [key, owners[key][0], owners[key][1],
							rid, field])
					continue
				owners[key] = [rid, field]
				(messages[loc] as Dictionary)[key] = text
	if skipped > 0:
		issues.append("%d corrupt %s skipped in translation export" % [skipped, DatumText.plural(skipped, "row", "rows")])
	out["skipped_rows"] = skipped
	var total := 0
	for loc in clean:
		var msgs: Dictionary = messages[loc]
		total += msgs.size()
		var tr: Translation = translations[loc]
		for key in msgs:
			tr.add_message(str(key), str(msgs[key]))
	out["translations"] = translations
	out["messages"] = messages
	out["message_count"] = total
	if clean.size() >= 2:
		var report := missing_translations(clean)
		out["missing"] = report.missing
		out["missing_count"] = int(report.missing_count)
	out["issue_count"] = issues.size()
	out["issues"] = issues.slice(0, 50)
	if issues.size() > 50:
		(out["issues"] as Array).append(
			"... and %d more" % (issues.size() - 50))
	out["ok"] = issues.is_empty()
	out["text"] = "%d %s for %s; %d missing %s%s" \
		% [total, DatumText.plural(total, "message", "messages"), ", ".join(clean), int(out["missing_count"]), DatumText.plural(int(out["missing_count"]), "translation", "translations"),
			"" if issues.is_empty()
			else "; %d %s, first: %s" % [issues.size(), DatumText.plural(issues.size(), "issue", "issues"), issues[0]]]
	return out

## to_translations() plus TranslationServer.add_translation
## for each locale, so tr(translation_key(...)) resolves in
## game. Same report plus registered: [locale]. Registering
## the same table twice stacks a second Translation per
## locale (Godot keeps both; the newest wins a lookup) —
## unregister_translations(report.translations.values())
## removes exactly the ones a call added. A refused export
## (error set) registers nothing; named issues still register
## what exported cleanly.
func register_translations(locales: Array,
		options: Dictionary = {}) -> Dictionary:
	var out := to_translations(locales, options)
	out["registered"] = []
	if str(out["error"]) != "":
		return out
	for loc in out["locales"]:
		var fresh: Translation = \
			(out["translations"] as Dictionary)[loc]
		# Godot lookup keeps the FIRST matching
		# translation, so a plain re-register left stale
		# text winning. Remove existing same-locale
		# translations carrying any of these keys first,
		# preserving their other messages into the fresh
		# one, so the newest export truly wins.
		var fresh_keys := fresh.get_message_list()
		# Key membership, not message text: an include_empty
		# export carries "" messages, and judging by text
		# read them as absent — the preserve step copied the
		# stale text back over the fresh empty one, and an
		# old empty message never counted as overlapping.
		var fresh_key_set := {}
		for k in fresh_keys:
			fresh_key_set[k] = true
		for old in TranslationServer.get_translations():
			if old == fresh or old.locale != fresh.locale:
				continue
			var overlaps := false
			for k in old.get_message_list():
				if fresh_key_set.has(k):
					overlaps = true
					break
			if not overlaps:
				continue
			for k in old.get_message_list():
				if not fresh_key_set.has(k):
					fresh.add_message(k, old.get_message(k))
			TranslationServer.remove_translation(old)
		TranslationServer.add_translation(fresh)
		(out["registered"] as Array).append(loc)
	return out

## Remove Translation resources a register_translations()
## call added (pass report.translations.values()). Returns
## how many were removed; non-Translation entries are
## ignored, and so are translations the server does not
## hold (never registered, already removed, or a duplicate
## entry) — counting those reported a removal that never
## happened.
static func unregister_translations(translations: Array) -> int:
	var present: Array = TranslationServer.get_translations()
	var removed := 0
	for tr in translations:
		if tr is Translation and present.has(tr):
			TranslationServer.remove_translation(tr)
			present.erase(tr)
			removed += 1
	return removed

## Write one <name>_<locale>.translation file per locale into
## dir_path (created when missing), atomically like every
## save here, ready for Project Settings > Internationalization
## > Locale > Translations. Same report as to_translations
## plus {dir, files: {locale: path}}; a write failure is
## named in error and files lists what did land. The file
## stem is key_prefix (table_name by default) with characters
## a file name cannot carry replaced by "_".
func save_translations(dir_path: String, locales: Array,
		options: Dictionary = {}) -> Dictionary:
	var out := to_translations(locales, options)
	# Report the canonical dir the files land in: a relative
	# or spaced/short-scheme spelling named a different
	# place than the files{} paths beside it.
	out["dir"] = DatumText._clean_path(dir_path)
	out["files"] = {}
	if str(out["error"]) != "":
		return out
	# The locale rides in the file name unsanitized: a locale
	# carrying path separators ("en/../../evil") would write
	# outside dir_path (or fail after earlier locales already
	# landed). Refuse by name before anything is written.
	for loc in out["locales"]:
		var loc_text := str(loc)
		if loc_text.contains("/") or loc_text.contains("\\") \
				or loc_text in [".", ".."]:
			out["ok"] = false
			out["error"] = "save_translations locale %s cannot ride in a file name (path separators); nothing written" \
				% _bounded_text(loc_text)
			out["text"] = out["error"]
			return out
	var opts := _translation_options(options)
	# Unicode letters ride in the stem, like the suggested
	# Save-As name: is_valid_identifier() turned an Arabic
	# table name into underscores, so two same-length
	# Arabic tables wrote the same files and the second
	# silently replaced the first under ok=true.
	var stem := ""
	var stem_has_letter := false
	var stem_prev_letter := false
	for ch in str(opts.key_prefix):
		var is_letter := DatumText._is_filename_letter(ch) \
			or DatumText._is_filename_digit(ch)
		var is_mark := stem_prev_letter and not is_letter \
			and DatumText._is_filename_mark(ch)
		# A combining mark rides with its letter: folding
		# it to "_" made a diacritic table write the same
		# files as the underscore spelling, overwriting it.
		if is_letter or is_mark or ch in "._-":
			stem += ch
			stem_has_letter = stem_has_letter or is_letter
			stem_prev_letter = is_letter or is_mark
		else:
			stem += "_"
			stem_prev_letter = false
	while stem.begins_with("."):
		stem = stem.substr(1)
	if stem.strip_edges().is_empty():
		# Hash form, not plain "datum": an unnamed table
		# and a table literally named "datum" wrote the
		# same files, the second silently replacing the
		# first under ok=true.
		stem = "datum_" \
			+ str(opts.key_prefix).md5_text().left(8)
	elif stem != str(opts.key_prefix):
		# Sanitizing folded characters to "_" ("a b", "a/b"
		# and "a_b" all stem to a_b): distinct tables wrote
		# one file and the later save silently replaced the
		# earlier under ok=true, the same loss the Arabic /
		# symbol-only / long-name hashes below already
		# prevent. A name that rides verbatim keeps its
		# plain stem.
		stem += "_" + str(opts.key_prefix).md5_text().left(8)
	elif not stem_has_letter:
		# A symbol-only name is all underscores: two such
		# tables of one length would still collide, so the
		# stem carries a hash of the real name.
		stem = "datum_" \
			+ str(opts.key_prefix).md5_text().left(8)
	# Cap by bytes (component limits count bytes, and the
	# locale + ".translation" still has to fit): a long
	# stem failed inside the resource saver with an
	# engine ERROR, and plain truncation would merge two
	# names sharing a prefix into one file — the hash
	# tail keeps them distinct.
	if stem.to_utf8_buffer().size() > 200:
		stem = DatumText._truncate_utf8_bytes(stem, 191) \
			+ "_" + str(opts.key_prefix).md5_text().left(8)
	# Two locales spelling one file name apart only by case
	# ("en" / "EN") are one file on a case-insensitive
	# filesystem (Windows, default macOS): the second write
	# silently replaced the first locale while the report
	# listed both files ok. Refuse by name before anything
	# is written, like the separator refusal above.
	var seen_files := {}
	for loc in out["locales"]:
		var file_name := stem + "_" + str(loc) + ".translation"
		var lower := DatumText._identity_key(file_name)
		if seen_files.has(lower):
			out["ok"] = false
			out["error"] = "save_translations locales %s and %s would write the same file %s on a case-insensitive filesystem; nothing written" \
				% [_bounded_text(str(seen_files[lower])),
					_bounded_text(str(loc)), file_name]
			out["text"] = out["error"]
			return out
		seen_files[lower] = loc
	# A locale carrying a Windows-illegal character rides in
	# the file name: refuse before the output dir is created,
	# like the separator/case refusals above.
	for loc in out["locales"]:
		var name_issue := DatumIO._windows_name_issue(
			stem + "_" + str(loc) + ".translation")
		if name_issue != "":
			out["ok"] = false
			out["error"] = "save_translations " + name_issue
			out["text"] = out["error"]
			return out
	var dir := DatumText._clean_path(dir_path)
	if dir.is_empty():
		out["ok"] = false
		out["error"] = "save_translations needs a directory path"
		out["text"] = out["error"]
		return out
	if DatumText._escapes_project(dir):
		out["ok"] = false
		out["error"] = "save_translations directory escapes the project: " + dir
		out["text"] = out["error"]
		return out
	var write_issue := DatumIO._write_path_issue(dir, true)
	if write_issue != "":
		out["ok"] = false
		out["error"] = "save_translations " + write_issue
		out["text"] = out["error"]
		return out
	if FileAccess.file_exists(dir) \
			and not DirAccess.dir_exists_absolute(dir):
		out["ok"] = false
		out["error"] = "Could not create directory %s: a file sits at that path; nothing written" % dir
		out["text"] = out["error"]
		return out
	var mk := DirAccess.make_dir_recursive_absolute(dir)
	if mk != OK and not DirAccess.dir_exists_absolute(dir):
		out["ok"] = false
		out["error"] = "Could not create directory %s (error %d)" \
			% [dir, mk]
		out["text"] = out["error"]
		return out
	# Preflight every destination before writing any: a directory sitting at
	# a later locale's path would otherwise fail mid-loop with the earlier
	# locales already landed — a mismatched pair on disk under ok=false,
	# where the separator/case refusals above write nothing.
	var dest_paths := {}
	for loc in out["locales"]:
		var dest := dir.rstrip("/") + "/" + stem + "_" \
			+ str(loc) + ".translation"
		if DirAccess.dir_exists_absolute(dest):
			out["ok"] = false
			out["error"] = "Could not save translation to %s: a directory sits at that path; nothing written" \
				% dest
			out["text"] = out["error"]
			return out
		# The locale rides in the file name: "en:evil" / a
		# reserved stem landed on Linux and failed on Windows.
		var dest_issue := DatumIO._write_path_issue(dest)
		if dest_issue != "":
			out["ok"] = false
			out["error"] = "Could not save translation to %s: %s" \
				% [dest, dest_issue]
			out["text"] = out["error"]
			return out
		if dest.get_file().to_utf8_buffer().size() > 255:
			out["ok"] = false
			out["error"] = "Could not save translation to %s: file name too long; nothing written" % dest
			out["text"] = out["error"]
			return out
		if FileAccess.file_exists(dest):
			var probe := FileAccess.open(dest,
				FileAccess.READ_WRITE)
			if probe == null:
				out["ok"] = false
				out["error"] = "Could not save translation to %s: existing file is not writable; nothing written" % dest
				out["text"] = out["error"]
				return out
			probe.close()
		dest_paths[loc] = dest
	for loc in out["locales"]:
		var path: String = dest_paths[loc]
		var err := _save_translation_atomic(
			(out["translations"] as Dictionary)[loc], path)
		if err != OK:
			out["ok"] = false
			out["error"] = "Could not save translation to %s (error %d)" \
				% [path, err]
			out["text"] = out["error"]
			return out
		(out["files"] as Dictionary)[loc] = path
	return out

## One localized cell straight from the table, no registration
## needed: the <field>_<locale> column, then its language-only
## form (ar_EG reads name_ar), then fallback_locale the same
## way, then a plain <field> string column. Blank cells fall
## through to the next candidate, so an untranslated string
## shows the fallback language instead of "". locale ""
## (default) is TranslationServer.get_locale(). "" when the
## row/field has no text anywhere.
func localized_cell(row_id: String, field: String,
		locale: String = "",
		fallback_locale: String = "") -> String:
	var r := _lookup_row(row_id)
	if r.is_empty(): return ""
	var vals = r.get("values", {})
	if not (vals is Dictionary): return ""
	var want := locale.strip_edges()
	if want.is_empty():
		want = TranslationServer.get_locale()
	var candidates: Array = []
	for loc_v in [want, fallback_locale.strip_edges()]:
		var loc := str(loc_v)
		if loc.is_empty(): continue
		candidates.append(field + "_" + loc)
		# The underscore form of a regional locale:
		# "en-US" reads name_en_US (a column name cannot
		# carry the hyphen), before the language-only
		# fallback below.
		var underscored := field + "_" \
			+ loc.replace("-", "_")
		if underscored not in candidates:
			candidates.append(underscored)
		# The language part lower-cased: "EN" / "EN-US"
		# read name_en, as "en-US" already did — locales
		# are not case-sensitive, and the exact-spelling
		# candidate alone left an upper-case locale
		# reading no text at all.
		var lang: String = loc.replace("-", "_") \
			.split("_")[0].to_lower()
		if field + "_" + lang not in candidates:
			candidates.append(field + "_" + lang)
	candidates.append(field)
	# Column identity is case-insensitive everywhere
	# else (add_column refuses a case variant), so a
	# candidate resolves to the column it names in any
	# case: "EN-us" reads name_en_US, not only the
	# exact-spelling or language-only forms.
	var by_lower := {}
	for existing in column_names():
		by_lower[DatumText._identity_key(str(existing))] = str(existing)
	for cand in candidates:
		var cname: String = by_lower.get(
			DatumText._identity_key(str(cand)), "")
		if cname == "": continue
		var v = (vals as Dictionary).get(cname)
		if (v is String or v is StringName) \
				and str(v).strip_edges() != "":
			return str(v)
	return ""

## Missing-translation report for the column-per-locale layout:
## string columns named <field>_<locale> (name_en, name_ar,
## desc_en, desc_ar, …). Pass the locales explicitly — suffixes
## are never guessed, so a damage_type column is not mistaken
## for a translation. A cell counts missing when it is absent,
## null, or blank/whitespace, but only for rows where at least
## one locale of the same field has text (a field blank in
## every locale is intentionally blank, not untranslated). A
## field with no column at all for a locale is reported once
## (row ""), since every row is missing it. This covers the
## one-table layout only; one-table-per-locale projects can
## diff composite_row_ids() across their locale tables.
## Returns {ok, error, locales, fields, checked_rows,
## missing_count, missing: [{row, field, locale, column}],
## text}; ok means nothing is missing.
func missing_translations(locales: Array) -> Dictionary:
	var clean := _clean_locales(locales)
	var out := {"ok": false, "error": "", "locales": clean,
		"fields": [], "checked_rows": 0, "missing_count": 0,
		"missing": [], "text": ""}
	var locale_issue := _locales_issue(locales)
	if locale_issue != "":
		out["error"] = locale_issue
		out["text"] = out["error"]
		return out
	if clean.size() < 2:
		out["error"] = "missing_translations needs at least two locales"
		out["text"] = out["error"]
		return out
	var fields := _locale_fields(clean)
	var field_names: Array = fields.keys()
	field_names.sort()
	out["fields"] = field_names
	if field_names.is_empty():
		# No <field>_<locale> column matched any named
		# locale: the check the caller asked for never
		# ran, and ok=true here passed CI green on a
		# typo'd locale pair (["fr", "de"] over en/ar
		# columns). to_translations already refuses this
		# shape by name; the missing report does too.
		out["error"] = "No <field>_<locale> string columns for locales %s" \
			% ", ".join(clean)
		out["text"] = out["error"]
		var dict_rows := 0
		for r in rows:
			if r is Dictionary: dict_rows += 1
		out["checked_rows"] = dict_rows
		return out
	var missing: Array = []
	for field in field_names:
		for loc in clean:
			if not (fields[field] as Dictionary).has(loc):
				missing.append({"row": "", "field": field,
					"locale": loc,
					"column": "%s_%s" % [field,
						str(loc).replace("-", "_")]})
	# Stored cells only: all_rows() fills column defaults,
	# so an absent cell with a default counted translated
	# while the export emitted no message for it.
	var rows_view: Array = []
	for r in rows:
		if r is Dictionary and not _values_corrupt(r):
			var vals: Dictionary = r.get("values", {})
			var view := {"id": _name_text(r.get("id", ""))}
			for k in vals:
				view[k] = vals[k]
			rows_view.append(view)
	out["checked_rows"] = rows_view.size()
	for row in rows_view:
		var rid := str((row as Dictionary).get("id", ""))
		for field in field_names:
			var cols: Dictionary = fields[field]
			var present := false
			var blank: Array = []
			for loc in clean:
				if not cols.has(loc): continue
				var v = (row as Dictionary).get(cols[loc])
				if v is String or v is StringName:
					if str(v).strip_edges() == "":
						blank.append(loc)
					else:
						present = true
				elif v == null:
					blank.append(loc)
				else:
					present = true  # draft non-string; validate flags it
			if present:
				for loc in blank:
					missing.append({"row": rid, "field": field,
						"locale": loc, "column": cols[loc]})
	out["missing"] = missing
	out["missing_count"] = missing.size()
	out["ok"] = missing.is_empty()
	var lines: Array = []
	for m in missing:
		lines.append("Missing %s translation: %s" % [m.locale,
			m.column if str(m.row) == "" else "%s.%s" % [m.row, m.column]])
	out["text"] = "\n".join(lines)
	return out

## Stored enum spellings coerce would canonicalize ("EPIC"
## for the epic option), named wherever they hide: scalar,
## array elements, struct fields (incl. array(enum) fields
## and one nested struct), and array-of-struct elements.
## Input is forgiving, but a stored draft keeps its spelling
## on every surface, so Validate flags it instead of
## blessing a value no dropdown shows as chosen. Walks the
## exactness plan (schema depth), never the value's shape,
## so a cyclic corrupt cell terminates. Capped per cell: a
## 10k-element draft array is one fact, not 10k issues.
static func _enum_draft_issues(prefix: String, path: String,
		v: Variant, coerced: Variant, plan: Array,
		out: Array) -> void:
	if out.size() >= 8:
		return
	match int(plan[0]):
		5:
			if v is String and coerced is String and coerced != v:
				out.append("%s: %snot in enum options: %s (did you mean %s?)" % [
					prefix, (path + " ") if path != "" else "",
					_bounded_text(v), coerced])
		10:
			if v is Array and coerced is Array:
				var eplan := [int(plan[1]), plan[2], null]
				for ei in mini(v.size(), coerced.size()):
					var epath := ((path + " ") if path != "" else "") \
						+ "element %d" % ei
					_enum_draft_issues(prefix, epath, v[ei],
						coerced[ei], eplan, out)
					if out.size() >= 8:
						return
		13:
			if v is Dictionary and coerced is Dictionary:
				for fp in plan[1]:
					var fname := str(fp[0])
					if not (v as Dictionary).has(fname) \
							or not (coerced as Dictionary).has(fname):
						continue
					var fplan: Array = fp[1]
					# A nested struct reads inner.rank; other
					# fields join the path with a space
					# (element 0 tier, kinds element 0).
					var fpath := fname if path == "" \
						else path + fname if path.ends_with(".") \
						else path + " " + fname
					if int(fplan[0]) == 13:
						fpath += "."
					_enum_draft_issues(prefix, fpath,
						(v as Dictionary)[fname],
						(coerced as Dictionary)[fname], fplan, out)
					if out.size() >= 8:
						return

## One pass producing both the issue list and the invalid
## row ids: running validate() + invalid_row_ids() would
## coerce and check every cell twice (~2.3 s on a 10k-row
## table). Issue text/order is validate()'s, unchanged.
func _validate_impl() -> Dictionary:
	var issues := []
	# Wrong-typed stored fields refused at load (see
	# _load_type_issues): named first, never a clean bill
	# for a table whose rows/columns never loaded.
	issues.append_array(load_type_issues())
	var invalid: Array = []
	var emitted := {}
	var ctx := _seed_self_ref_ctx({})  # patterns + ref id sets
	var seen := {}
	var name_set := {}
	for n in column_names(): name_set[n] = true
	var id_counts := {}
	var case_first := {}
	for r in rows:
		if r is Dictionary:
			var rid0 := _name_text(r.get("id", ""))
			id_counts[rid0] = int(id_counts.get(rid0, 0)) + 1
			var lower0 := DatumText._identity_key(rid0)
			if not case_first.has(lower0):
				case_first[lower0] = rid0
	var case_emitted := {}
	var seen_cols := {}
	for c in columns:
		if not (c is Dictionary):
			issues.append("Column entry is not an object"); continue
		var cname := _name_text(c.get("name",""))
		for k in c.keys():
			if not (k is String or k is StringName) or str(k) not in COLUMN_FIELDS:
				issues.append("Column %s: unknown field %s" % [cname, _bounded_text(k)])
		if c.has("name") and not (c["name"] is String):
			issues.append("Column name is not a string: %s" % _bounded_text(c["name"]))
		if c.has("type") and not (c["type"] is String):
			issues.append("Column %s: type is not a string: %s" % [cname, _bounded_text(c["type"])])
		if c.has("element_type") and not (c["element_type"] is String):
			issues.append("Column %s: element_type is not a string: %s" % [cname, _bounded_text(c["element_type"])])
		if c.has("inner_type") and not (c["inner_type"] is String):
			issues.append("Column %s: inner_type is not a string: %s" % [cname, _bounded_text(c["inner_type"])])
		var fields_not_array: bool = c.has("fields") and not (c["fields"] is Array)
		if fields_not_array:
			issues.append("Column %s: fields is not an array: %s" % [cname, _bounded_text(c["fields"])])
		if c.has("ref_table") and not (c["ref_table"] is String):
			issues.append("Column %s: ref_table is not a string: %s" % [cname, _bounded_text(c["ref_table"])])
		if c.has("pattern") and not (c["pattern"] is String):
			issues.append("Column %s: pattern is not a string: %s" % [cname, _bounded_text(c["pattern"])])
		if c.has("category") and not (c["category"] is String):
			issues.append("Column %s: category is not a string: %s" % [cname, _bounded_text(c["category"])])
		elif c.has("category") and str(c["category"]).strip_edges().is_empty():
			issues.append("Column %s: category is empty (remove it for uncategorized)" % cname)
		if c.has("display_name") and not (c["display_name"] is String):
			issues.append("Column %s: display_name is not a string: %s" % [cname, _bounded_text(c["display_name"])])
		elif c.has("display_name") and str(c["display_name"]).strip_edges().is_empty():
			issues.append("Column %s: display_name is empty (remove it for no alias)" % cname)
		elif c.has("display_name") and (str(c["display_name"]).contains("\n") or str(c["display_name"]).contains("\r")):
			issues.append("Column %s: display_name must be one line" % cname)
		if cname.strip_edges().is_empty(): issues.append("Column with empty name")
		elif not cname.is_valid_identifier(): issues.append("Column %s: name is not a valid identifier" % cname)
		elif DatumText._identity_key(cname) == "id": issues.append("Column '%s' conflicts with the row id" % cname)
		if seen_cols.has(DatumText._identity_key(cname)): issues.append("Duplicate column name: " + cname)
		seen_cols[DatumText._identity_key(cname)] = true
		for flag_key in ["required", "unique", "unique_rows"]:
			if c.has(flag_key) and not (c[flag_key] is bool):
				issues.append("Column %s: %s is not a bool: %s" % [cname, flag_key, _bounded_text(c[flag_key])])
		if not TYPES.has(_name_text(c.get("type",""))): issues.append("Column %s: unknown type %s" % [cname, _bounded_text(c.get("type",""))])
		if _name_text(c.get("type","")) == "array" and not ELEMENT_TYPES.has(element_type_of(c)):
			issues.append("Column %s: unknown element type %s" % [cname, element_type_of(c)])
		var schema_issue := _column_schema_issue(c)
		# fields-not-an-array was just named above in those
		# words; the schema issue is the same fact again.
		if schema_issue != "" and not fields_not_array and not (_name_text(c.get("type","")) == "array"
				and not ELEMENT_TYPES.has(element_type_of(c))):
			issues.append("Column %s: %s" % [cname, schema_issue])
		if c.has("inner_type") and inner_type_of(c) != "" and not (
				_name_text(c.get("type","")) == "array"
				and element_type_of(c) == "array"):
			issues.append("Column %s: inner_type only applies to array(array(...)) columns" % cname)
		if c.has("fields") and c["fields"] is Array \
				and not (c["fields"] as Array).is_empty() and not (
				_name_text(c.get("type","")) == "struct"
				or (_name_text(c.get("type","")) == "array"
					and element_type_of(c) == "struct")):
			issues.append("Column %s: fields only apply to struct columns" % cname)
		if _name_text(c.get("type","")) == "ref" or (_name_text(c.get("type","")) == "array" and element_type_of(c) == "ref") or (_name_text(c.get("type","")) == "array" and element_type_of(c) == "array" and inner_type_of(c) == "ref"):
			var rp := ref_table_of(c)
			if rp == "": issues.append("Column %s: ref column has no ref_table" % cname)
			elif not _is_self_ref(rp) and not _ref_table_exists(rp): issues.append("Column %s: ref table not found: %s" % [cname, rp])
			elif not _is_self_ref(rp) and _load_table_path(rp) == null: issues.append("Column %s: ref table is not a Datum table: %s" % [cname, rp])
		if (_name_text(c.get("type","")) == "struct" or (_name_text(c.get("type","")) == "array" and element_type_of(c) == "struct")) \
				and _struct_fields_issue(c.get("fields", [])) == "":
			# ref struct fields carry their own target.
			for rf in _struct_ref_fields(struct_fields_of(c)):
				var frp := str(rf["ref_table"])
				if frp == "":
					issues.append("Column %s: struct field %s: ref field has no ref_table" % [cname, str(rf["path"])])
				elif not _is_self_ref(frp) and not _ref_table_exists(frp):
					issues.append("Column %s: struct field %s: ref table not found: %s" % [cname, str(rf["path"]), frp])
				elif not _is_self_ref(frp) and _load_table_path(frp) == null:
					issues.append("Column %s: struct field %s: ref table is not a Datum table: %s" % [cname, str(rf["path"]), frp])
		if _name_text(c.get("type","")) == "enum" or (_name_text(c.get("type","")) == "array" and element_type_of(c) == "enum") or (_name_text(c.get("type","")) == "array" and element_type_of(c) == "array" and inner_type_of(c) == "enum"):
			var opts = c.get("options",[])
			if not (opts is Array): issues.append("Column %s: enum options are not an array" % cname)
			elif opts.is_empty(): issues.append("Column %s: enum has no options" % cname)
			else:
				var seen_opts := {}
				for o in opts:
					if not (o is String): issues.append("Column %s: enum option is not a string: %s" % [cname, _bounded_text(o)])
					if seen_opts.has(_semantic_key(o)): issues.append("Column %s: duplicate enum option %s" % [cname, _bounded_text(o)])
					seen_opts[_semantic_key(o)] = true
		# A known constraint on a type it can never bite (pattern
		# on an int column, min on a string column, unique on a
		# scalar) was silently ignored by cell_issue — the same
		# dropped-rule trap unknown fields are flagged for.
		# Applicability mirrors cell_issue exactly: min/max bite
		# numeric values, pattern/max_length bite text values
		# (enum/ref/path included), item rules bite arrays.
		var ctype := _name_text(c.get("type", ""))
		if TYPES.has(ctype):
			# Constraints bite the innermost scalar of a nested
			# array; struct/curve/gradient take none of them.
			var value_type := ctype
			if ctype == "array":
				value_type = inner_type_of(c) \
					if element_type_of(c) == "array" \
					else element_type_of(c)
			var type_label := ctype
			if ctype == "array":
				type_label = "array(array(%s))" % value_type \
					if element_type_of(c) == "array" \
					else "array(%s)" % value_type
			if ctype != "array":
				for k in ["min_items", "max_items"]:
					if c.has(k):
						issues.append("Column %s: %s only applies to array columns" % [cname, k])
				if _flag(c, "unique"):
					issues.append("Column %s: unique only applies to array columns" % cname)
			if value_type not in ["int", "float"]:
				for bound in ["min", "max"]:
					if c.has(bound):
						issues.append("Column %s: %s does not apply to %s columns" % [cname, bound, type_label])
			if value_type not in ["string", "stringname", "enum", "ref",
					"texture", "scene", "resource"]:
				if c.has("pattern") and (c["pattern"] is String
						or c["pattern"] is StringName) \
						and str(c["pattern"]) != "":
					issues.append("Column %s: pattern does not apply to %s columns" % [cname, type_label])
				if c.has("max_length"):
					issues.append("Column %s: max_length does not apply to %s columns" % [cname, type_label])
			if value_type != "enum" and c.has("options") \
					and (not (c["options"] is Array)
						or not (c["options"] as Array).is_empty()):
				issues.append("Column %s: options only apply to enum columns" % cname)
		for bound in ["min", "max"]:
			if c.has(bound) and not _bound_value(c[bound]).ok:
				issues.append("Column %s: %s is not a finite number: %s" % [cname,bound, _bounded_text(c[bound])])
		if c.has("min") and c.has("max") and _bound_value(c["min"]).ok and _bound_value(c["max"]).ok \
				and _compare_numeric(_bound_value(c["min"]).value, _bound_value(c["max"]).value) > 0:
			issues.append("Column %s: min %s is above max %s" % [cname, _bounded_text(c["min"]), _bounded_text(c["max"])])
		for k in ["min_items", "max_items", "max_length"]:
			if c.has(k):
				var kv = c[k]
				if not _is_int_setting(kv):
					issues.append("Column %s: %s is not an integer in 64-bit range: %s" % [cname, k, _bounded_text(kv)])
				elif int(kv) < 0:
					issues.append("Column %s: %s must not be negative" % [cname,k])
		if _is_int_setting(c.get("min_items")) and _is_int_setting(c.get("max_items")) and int(c["min_items"]) > int(c["max_items"]):
			issues.append("Column %s: min_items %s is above max_items %s" % [cname, _bounded_text(c["min_items"]), _bounded_text(c["max_items"])])
		if c.has("pattern") and str(c["pattern"]) != "" \
				and (c["pattern"] is String or c["pattern"] is StringName):
			var re := RegEx.new()
			# Silent compile (see cell_issue): the issue below is
			# the report. Cache the failure too, or every cell
			# recompiled the same invalid pattern.
			if re.compile(str(c["pattern"]), false) != OK:
				issues.append("Column %s: pattern is invalid" % cname)
				ctx["re:" + str(c["pattern"])] = null
			else:
				ctx["re:" + str(c["pattern"])] = re
		# A broken schema / unknown type already named above:
		# the default cannot be judged against it, and coerce's
		# refusal would only repeat the schema fact.
		if c.has("default") and schema_issue == "" \
				and TYPES.has(_name_text(c.get("type", ""))):
			var dres := coerce(c["default"], c)
			if not dres.ok: issues.append("Column %s: bad default: %s" % [cname,dres.error])
			# Empty default = "not filled yet" for required columns and arrays
			# (required/min_items; no editor UI for defaults). Other bad
			# defaults (pattern, element min...) are still flagged. An empty
			# optional string also skips the pattern check in cell_issue.
			else:
				# A draft-spelled enum default ("EPIC") coerces
				# clean but seeds every new row with a spelling
				# no dropdown shows as chosen; name it like a
				# stored cell draft.
				var default_drafts: Array = []
				_enum_draft_issues("Column %s: default" % cname, "",
					c["default"], dres.value, _exact_plan(c),
					default_drafts)
				issues.append_array(default_drafts)
				var default_issue := cell_issue(c, dres.value, ctx)
				if default_issue != "" and not (_is_empty_value(dres.value) and (_flag(c,"required") or _name_text(c.get("type","")) == "array")):
					issues.append("Column %s: default %s" % [cname, default_issue])
	# Known editor_meta keys, hand-edited .tres included: junk
	# cond_rules never match and the editor dialog lists only
	# dict entries, so without this they are invisible forever;
	# a non-bool locked must not read as a lock.
	var meta_plain := _editor_meta_plain_issue(editor_meta,
		"editor_meta")
	if meta_plain != "":
		issues.append(meta_plain)
	if editor_meta.has("locked") and not (editor_meta["locked"] is bool):
		issues.append("editor_meta locked is not a bool: " + _bounded_text(editor_meta["locked"]))
	if editor_meta.has("cond_rules"):
		var meta_names: Array = []
		for n in column_names(): meta_names.append(str(n))
		for missue in _clean_cond_rules(editor_meta["cond_rules"],
				meta_names, true)[1]:
			issues.append("editor_meta " + str(missue))
	# Per-column plan once: [column, name, required, exact kind,
	# exact aux, exact aux2, cell_issue needed, schema issue].
	# A column whose schema is broken (or type unknown) is named
	# once above; its cells cannot be judged, so the row loop
	# marks them invalid without repeating the schema fact per
	# row. The row loop
	# otherwise re-reads name/required/type from the schema
	# Dictionary, allocates an exactness result, and calls
	# cell_issue for every cell (~430 ms on a clean 10k-row
	# table, most of it those three).
	var col_plan: Array = []
	var ecol_by_name := {}
	var name_counts := {}
	for c in columns:
		if c is Dictionary:
			var cn0 := _name_text(c.get("name", ""))
			name_counts[cn0] = int(name_counts.get(cn0, 0)) + 1
	for c in columns:
		if c is Dictionary:
			var cn := _name_text(c.get("name", ""))
			var ep := _exact_plan(c)
			var plan_issue := _column_schema_issue(c)
			if plan_issue == "" and not TYPES.has(_name_text(c.get("type", ""))):
				plan_issue = "unknown type"
			col_plan.append([c, cn, _flag(c, "required"),
				int(ep[0]), ep[1], ep[2], _cell_issue_needed(c),
				plan_issue])
			# Only unambiguous names: with duplicate column names
			# (flagged above) cell_issue must build each column's
			# own element column, not reuse the first one's.
			if _name_text(c.get("type", "")) == "array" and int(name_counts.get(cn, 0)) == 1:
				ecol_by_name[cn] = element_column(c)
	ctx["ecol_by_name"] = ecol_by_name
	# unique_rows duplicates by row position ({} unless a column
	# is marked), emitted with each row below so issue order
	# and invalid-id order stay in table order.
	var dup_by_pos := _unique_rows_dup_issues()
	var ri := -1
	for r in rows:
		# Position tracked only when duplicates exist, so the
		# common validate pays no per-row bookkeeping for them.
		if not dup_by_pos.is_empty(): ri += 1
		if not (r is Dictionary):
			issues.append("Row entry is not an object"); continue
		var rid := _name_text(r.get("id",""))
		var trimmed := rid.strip_edges()
		var dup_id := int(id_counts.get(rid, 0)) > 1
		var bad: bool = trimmed.is_empty() or rid != trimmed \
			or dup_id \
			or (r.has("id") and not (r["id"] is String))
		if not (r.size() == 2 and r.has("id") and r.has("values")):
			for k in r.keys():
				# No str(k) / ["id","values"] literal per row: both
				# allocated on every row of a clean table. StringName
				# keys compare equal to their String spelling.
				if (k != "id" and k != "values") if (k is String or k is StringName) \
						else _bounded_text(k) not in ["id", "values"]:
					issues.append("Row %s: unknown field %s" % [rid, _bounded_text(k)]); bad = true
		if r.has("id") and not (r["id"] is String):
			issues.append("Row id is not a string: %s" % _bounded_text(r["id"]))
		if trimmed.is_empty(): issues.append("Row with empty id")
		elif rid != trimmed: issues.append("Row id has surrounding whitespace: '" + rid + "'")
		var invisible := _id_invisible_issue(rid)
		if invisible != "":
			issues.append(invisible)
			bad = true
		# Duplicate tracking only for ids that actually repeat:
		# a seen-set insert per row was pure overhead on the
		# (normal) all-unique table.
		if dup_id and not trimmed.is_empty():
			if seen.has(rid):
				issues.append("Duplicate row id: " + rid)
			seen[rid] = true
		# Case-variant pair (Sword/sword): ids are
		# case-insensitive keys, so the later spelling is
		# the invalid row, like a duplicate column name.
		if not trimmed.is_empty() and rid == trimmed:
			var first_spelling := str(case_first.get(
				DatumText._identity_key(rid), rid))
			if first_spelling != rid \
					and not case_emitted.has(rid):
				case_emitted[rid] = true
				issues.append(_case_variant_error(
					rid, first_spelling))
				bad = true
		var vals = r.get("values",{})
		if not (vals is Dictionary):
			issues.append("Row %s: values is not an object" % rid)
			bad = true
		else:
			for k in vals.keys():
				# Dictionary lookup already equates String and
				# StringName keys; str(k) per cell was pure alloc.
				if not name_set.has(k if (k is String or k is StringName) else _bounded_text(k)):
					issues.append("Row %s: unknown column %s" % [rid,_bounded_text(k)]); bad = true
			for plan in col_plan:
				var c: Dictionary = plan[0]
				var n: String = plan[1]
				if not vals.has(n):
					bad = true
					if plan[2]:
						issues.append("Row %s: required %s is empty" % [rid,n])
					else:
						issues.append("Row %s: missing value for %s" % [rid,n])
					continue
				var v = vals[n]
				if plan[2] and _is_empty_value(v):
					issues.append("Row %s: required %s is empty" % [rid,n]); bad = true; continue
				if str(plan[7]) != "":
					bad = true; continue
				var kind := int(plan[3])
				var exact_ok := false
				var coerced: Variant
				if kind == 10:
					if v is Array and int(plan[4]) != 0:
						exact_ok = true
						for item in v:
							if not _exact_kind_value(item, int(plan[4]), plan[5], null):
								exact_ok = false
								break
						if exact_ok: coerced = v
				elif kind == 3 and v is int:
					exact_ok = true
					coerced = float(v)
				else:
					# _exact_scalar inlined for the common kinds:
					# a call per cell was a visible slice of
					# validate() on a clean 10k-row table. Kinds
					# 0/6/7/8 keep the shared helper.
					match kind:
						1: exact_ok = v is String
						2: exact_ok = v is int
						3: exact_ok = v is float and is_finite(v)
						4: exact_ok = v is bool
						5: exact_ok = v is String \
							and ((plan[4] as Dictionary).is_empty() \
								or (plan[4] as Dictionary).has(v))
						9: exact_ok = v is String and v == v.strip_edges()
						_: exact_ok = _exact_kind_value(v, kind, plan[4], plan[5])
					if exact_ok: coerced = v
				if not exact_ok:
					var res := coerce(v, c)
					if not res.ok:
						issues.append("Row %s, %s: %s" % [rid,n,res.error]); bad = true; continue
					coerced = res.value
					# Enum input is forgiving (coerce canonicalizes
					# "Epic" to the epic option), but a stored draft
					# keeps its spelling: runtime reads and the
					# grid dropdown see "EPIC", not the option, so
					# Validate still names it instead of blessing
					# a value no surface displays as chosen —
					# scalar, array, struct field, nested struct
					# and array-of-struct alike.
					var draft_issues: Array = []
					_enum_draft_issues("Row %s, %s" % [rid, n], "",
						v, coerced, [kind, plan[4], plan[5]],
						draft_issues)
					if not draft_issues.is_empty():
						issues.append_array(draft_issues); bad = true
				if plan[6]:
					var issue := cell_issue(c, coerced, ctx)
					if issue != "":
						issues.append("Row %s, %s: %s" % [rid,n,issue]); bad = true
		if not dup_by_pos.is_empty() and dup_by_pos.has(ri):
			for dup_issue in dup_by_pos[ri]:
				issues.append(dup_issue)
			bad = true
		if bad and not emitted.has(rid):
			emitted[rid] = true
			invalid.append(rid)
	return {"issues": issues, "invalid": invalid}

## Ids of rows validate() would flag (bad/duplicate/empty id, unknown
## or missing values, required-empty, type/constraint/ref/resource
## issues, unique_rows duplicates), in table order, each id once.
## Powers the editor's invalid-only view; schema-only problems
## (min above max) do not mark rows unless a cell actually
## trips them, as in validate().
func invalid_row_ids() -> Array:
	return _validate_impl().invalid

## validate() as a report a human can act on: totals, per-column counts, the
## invalid rows, and every issue verbatim, numbered. {valid, issue_count,
## issues, invalid_rows, by_column, text}. Per-column attribution matches
## the known column names in the issue text ("Row x, damage: ..." / "Column
## damage: ..."). Row issues are verified against the actual row ids: a row
## id containing ", damage: " would otherwise attribute its name-column
## issue to damage. (If another row's id makes the text truly ambiguous,
## column order decides; the total never changes.)
func validation_report() -> Dictionary:
	var impl := _validate_impl()
	var issues: Array = impl.issues
	var invalid: Array = impl.invalid
	var by_column := {}
	var row_id_set := {}
	if not issues.is_empty():
		for rid in row_ids(): row_id_set[str(rid)] = true
	# Column names + attribution markers once: rebuilding
	# the marker strings per issue per column made a report
	# over a large invalid table quadratic in string allocs.
	var col_markers: Array = []
	for c in columns:
		if not (c is Dictionary): continue
		var cn0 := _name_text(c.get("name", ""))
		if cn0 == "": continue
		col_markers.append([cn0, [", " + cn0 + ": ",
			": required " + cn0 + " is empty",
			": missing value for " + cn0,
			": unknown column " + cn0]])
	for issue in issues:
		var s := str(issue)
		for entry in col_markers:
			var cn: String = entry[0]
			var attributed := s.begins_with("Column " + cn + ":") \
				or s == "Duplicate column name: " + cn
			if not attributed and s.begins_with("Row "):
				var rest := s.substr(4)
				for marker in entry[1]:
					var pos := rest.find(marker)
					while pos >= 0 and not attributed:
						# The last three markers end the issue;
						# without that, "unknown column damage2"
						# counted for the damage column.
						if marker.begins_with(", ") \
								or pos + marker.length() == rest.length():
							attributed = row_id_set.has(rest.left(pos))
						pos = rest.find(marker, pos + 1)
					if attributed: break
			if attributed:
				by_column[cn] = int(by_column.get(cn, 0)) + 1
				break
	var lines: Array = []
	if issues.is_empty():
		lines.append("Valid — %s: %d %s, %d %s, no issues." % [
			table_name, rows.size(),
			"row" if rows.size() == 1 else "rows",
			columns.size(),
			"column" if columns.size() == 1 else "columns"])
	else:
		lines.append("Validation report — %s: %d %s, %d invalid %s of %d, %d %s." % [
			table_name, issues.size(),
			"issue" if issues.size() == 1 else "issues",
			invalid.size(),
			"row" if invalid.size() == 1 else "rows",
			rows.size(), columns.size(),
			"column" if columns.size() == 1 else "columns"])
		if not by_column.is_empty():
			var parts: Array = []
			for c in columns:
				if c is Dictionary and by_column.has(_name_text(c.get("name", ""))):
					parts.append("%s %d" % [_name_text(c.get("name", "")), int(by_column[_name_text(c.get("name", ""))])])
			lines.append("By column: " + ", ".join(parts))
		var shown := _cap_issues(issues)
		for i in shown.size():
			lines.append("%d. %s" % [i + 1, str(shown[i])])
	return {"valid": issues.is_empty(), "issue_count": issues.size(), "issues": _cap_issues(issues),
		"invalid_rows": invalid, "by_column": by_column, "text": "\n".join(lines)}

## Does this column hold searchable text somewhere inside it
## (struct text fields, nested-array text, array-of-struct text)?
static func _column_has_text(col: Dictionary,
		depth: int = 0) -> bool:
	if depth > 4: return false  # corrupt cyclic schema
	var type := _name_text(col.get("type", ""))
	if type in ["string", "stringname", "enum"]: return true
	if type == "struct":
		# Text anywhere inside: a scalar text field, an
		# array(string/enum) field, or the nested struct's.
		for f in struct_fields_of(col):
			if f is Dictionary and _column_has_text(
					_field_column(f), depth + 1):
				return true
		return false
	if type == "array":
		return _column_has_text(element_column(col), depth + 1)
	return false

## [matches, new_value] replacing text inside a coerced struct /
## nested-array / array-of-struct value, field/element by
## field/element. Non-text leaves pass through untouched; the
## caller re-coerces the result through set_cell's rules, so a
## replacement breaking an enum option is refused there.
static func _find_replace_value(v: Variant, col: Dictionary,
		find: String, replacement: String, match_case: bool,
		apply: bool) -> Array:
	var type := _name_text(col.get("type", ""))
	if type in ["string", "stringname", "enum"]:
		var text := str(v) if v is String or v is StringName else ""
		var n: int = text.count(find) if match_case else text.countn(find)
		if n == 0 or not apply: return [n, v]
		var replaced := text.replace(find, replacement) if match_case \
			else text.replacen(find, replacement)
		return [n, StringName(replaced) if type == "stringname" else replaced]
	if type == "struct" and v is Dictionary:
		var total := 0
		var out: Dictionary = _deep_copy(v)
		for f in _clean_struct_fields(struct_fields_of(col)):
			var fname := str(f["name"])
			if out.has(fname):
				var sub := _find_replace_value(out[fname],
					_field_column(f), find, replacement, match_case, apply)
				total += int(sub[0])
				out[fname] = sub[1]
		return [total, out]
	if type == "array" and v is Array:
		var ecol := element_column(col)
		var total := 0
		var out: Array = []
		for e in v:
			var sub := _find_replace_value(e, ecol,
				find, replacement, match_case, apply)
			total += int(sub[0])
			out.append(sub[1])
		return [total, out]
	return [0, v]

## Find & replace text in cells: string/stringname/enum cells and
## string/stringname/enum array elements (row ids are never touched —
## renaming ids is rename_row, and refs elsewhere would dangle). p_columns
## limits the scope to those columns (unknown names are reported, not
## ignored). apply=false is a dry run: counts only, nothing changes.
## Applying goes through set_cell per changed cell, so a replacement that
## breaks validation (enum option, pattern, max_length…) is refused, counted
## in "refused", and that cell keeps its old value; other cells still change
## (the editor wraps this in one undo step). Returns {ok, error, matches,
## cells, changed_cells, replaced, refused}: matches = occurrences found,
## cells = cells containing one, changed_cells = cells actually written,
## replaced = occurrences actually written (0 on a dry run). cells must not
## shrink to the changed count on apply; that would contradict the dry run.
## Could a replaced value in this column be refused at apply time (enum
## options, pattern, length, unique_rows, required emptiness, struct/array
## element rules)? A dry run builds the replaced value only for such
## columns, so it can predict refusals without paying to build every string.
static func _find_replace_may_refuse(col: Dictionary) -> bool:
	var type := _name_text(col.get("type", ""))
	if type in ["enum", "struct"]:
		return true
	if _flag(col, "unique_rows") or _flag(col, "required"):
		return true
	for k in ["pattern", "max_length", "min_items", "max_items"]:
		if col.has(k):
			return true
	if type == "array":
		var et := element_type_of(col)
		if et in ["enum", "struct"] or _flag(col, "unique"):
			return true
	return false

func find_replace_cells(find: String, replacement: String,
		match_case: bool = false, apply: bool = true,
		p_columns: Array = []) -> Dictionary:
	var out := {"ok": true, "error": "", "matches": 0, "cells": 0,
		"changed_cells": 0, "replaced": 0, "refused": 0,
		"corrupt_rows": 0, "issues": []}
	if find.is_empty():
		out.ok = false; out.error = "Type something to find first."
		return out
	var scope := {}
	for cn in p_columns:
		if not has_column(_name_text(cn)):
			out.ok = false; out.error = "No such column: " + _bounded_text(cn)
			return out
		scope[_name_text(cn)] = true
	# Searchable columns resolved once, not per row (name/type/element-type
	# reads per cell dominated a 10k-row dry run). [column Dictionary, name,
	# is_array, missing-cell default, element column]. Duplicate column
	# names (hand-edited schema; validate flags them) search once, first
	# wins like get_column — both entries would otherwise count every match
	# twice and apply the same cell twice.
	var targets: Array = []
	var seen_target_names := {}
	for c in columns:
		if not (c is Dictionary): continue
		var cn := _name_text(c.get("name", ""))
		if not scope.is_empty() and not scope.has(cn): continue
		if seen_target_names.has(cn): continue
		seen_target_names[cn] = true
		var type := _name_text(c.get("type", ""))
		if type in ["string", "stringname", "enum"]:
			targets.append([c, cn, false, _default_view(c), {}, false])
		elif type == "array" and element_type_of(c) in ["string", "stringname", "enum"]:
			targets.append([c, cn, true, _default_view(c),
				element_column(c), false])
		elif _column_has_text(c):
			# Struct text fields, nested-array text, array-of-
			# struct text: searched through the coerced value.
			targets.append([c, cn, false, _default_view(c), {}, true])
	var plan: Array = []  # [row Dictionary, column Dictionary, new_value, matches]
	var fr_ctx := _seed_self_ref_ctx({})
	for r in rows:
		# Corrupt rows cannot be searched; skipping them silently
		# reported ok with a match count that pretended the whole
		# table was searched (the stats corrupt_rows pattern).
		# Clean rows still replace; ok/error/issues name the rest.
		if not (r is Dictionary):
			out.corrupt_rows = int(out.corrupt_rows) + 1
			(out.issues as Array).append(
				"Row entry is not an object; skipped")
			continue
		var vals = r.get("values", {})
		if not (vals is Dictionary):
			out.corrupt_rows = int(out.corrupt_rows) + 1
			(out.issues as Array).append(
				"Row %s: values is not an object; skipped"
				% _name_text(r.get("id", "")))
			continue
		for target in targets:
			var c: Dictionary = target[0]
			# A missing cell reads as its default everywhere else
			# (get_row/query/stats); find & replace would otherwise skip it,
			# so text the grid shows was never counted or replaced. Applying
			# materializes the cell.
			var v = (vals as Dictionary)[str(target[1])] \
				if (vals as Dictionary).has(str(target[1])) else target[3]
			# Draft-typed cells search as the text they mean,
			# like query/has_element/array_value read them: an
			# int 123 in a string column, a shorthand "fire;ice"
			# or JSON-text array cell, a packed array, an int
			# element in a string array all validated/read as
			# text everywhere else but were invisible here.
			# Stored text itself is searched raw even when it
			# breaks a rule (an out-of-options enum draft), so
			# replace can still repair it into validity.
			if target.size() > 5 and target[5]:
				var dres := coerce(v, c)
				if dres.ok:
					var build := apply or _find_replace_may_refuse(c)
					var deep := _find_replace_value(dres.value, c,
						find, replacement, match_case, build)
					if int(deep[0]) > 0:
						plan.append([r, c,
							deep[1] if build else null, int(deep[0])])
				continue
			var scalar_text := ""
			var have_scalar_text := false
			if not target[2]:
				if v is String or v is StringName:
					# StringName draft cells validate clean and
					# show in the grid; text cells like String.
					scalar_text = str(v)
					have_scalar_text = true
				else:
					var cres := coerce(v, c)
					if cres.ok:
						scalar_text = str(cres.value)
						have_scalar_text = true
			if not target[2] and have_scalar_text:
				var text := scalar_text
				var n: int = text.count(find) if match_case else text.countn(find)
				if n > 0:
					# Columns whose replaced value could be refused
					# are the exception: the dry run predicts that.
					var build := apply or _find_replace_may_refuse(c)
					# A dry run counts only: building every
					# replaced string just to discard it was
					# most of the dry-run cost.
					plan.append([r, c,
						(text.replace(find, replacement) if match_case \
							else text.replacen(find, replacement)) if build else null, n])
			elif target[2]:
				# Elements of every draft form coerce() accepts:
				# a real Array, a packed array, shorthand
				# "fire;ice" or JSON text. Parsed without the
				# option check so an out-of-options shorthand
				# element can still be repaired by replace;
				# applying materializes the Array form.
				var elems: Variant = null
				if v is Array:
					elems = v
				elif _is_packed_array(v):
					elems = Array(v)
				elif v is String or v is StringName:
					var s := str(v).strip_edges()
					if s.is_empty():
						elems = []
					elif s.begins_with("["):
						# The duplicate-key / \u0000 guard
						# coerce applies: parsing without it
						# materialized the U+FFFD rewrite of
						# a refused draft cell on apply.
						# Gated on the only spellings that
						# can trip it, so clean JSON array
						# cells pay two native finds.
						var guarded := _guard_json_exponents(s)
						if (guarded[1] as Array).is_empty() \
								and not ((s.contains("{") \
									or s.contains("\\u")) \
									and _duplicate_key_error(
										s, "array") != ""):
							var json := JSON.new()
							if json.parse(str(guarded[0])) == OK \
									and json.data is Array:
								elems = json.data
					else:
						elems = Array(s.split(";")).map(
							func(x): return str(x).strip_edges())
				if elems is Array:
					var build_arr := apply or _find_replace_may_refuse(c)
					var n := 0
					var new_arr: Array = []
					for e in elems:
						var etext := ""
						var have_etext := false
						if e is String or e is StringName:
							etext = str(e)
							have_etext = true
						else:
							var eres := coerce(e, target[4])
							if eres.ok:
								etext = str(eres.value)
								have_etext = true
						if have_etext:
							var en: int = etext.count(find) \
								if match_case else etext.countn(find)
							n += en
							if build_arr:
								new_arr.append(etext.replace(find, replacement) \
									if match_case and en > 0 else
									etext.replacen(find, replacement) if en > 0 else e)
						elif build_arr:
							new_arr.append(e)
					if n > 0:
						plan.append([r, c, new_arr if build_arr else null, n])
	for step in plan:
		out.matches = int(out.matches) + int(step[3])
	out.cells = plan.size()
	if int(out.corrupt_rows) > 0:
		out.ok = false
		out.error = "%d corrupt %s skipped; matches cover " \
			% [int(out.corrupt_rows), DatumText.plural(int(out.corrupt_rows), "row", "rows")] + "the readable rows only"
	if plan.is_empty(): return out
	var changed := 0
	var unique_cache := {}  # see _find_replace_unique_ok
	for step in plan:
		# Apply to the planned row itself, not set_cell(id): with
		# duplicate ids (hand-edited data) set_cell always edits the
		# first match, so later rows were counted replaced but kept
		# the old text. Validation is set_cell's: coerce + cell_issue
		# + the unique_rows gate. A dry run validates the cells
		# that could be refused (their replaced values were built
		# for exactly this) and writes nothing, so its refused
		# count/issues predict the apply instead of the refusal
		# surfacing only after the user commits. A refused cell
		# is named in issues with its reason and ok=false:
		# counting it silently read as a clean run.
		if step[2] == null and not apply:
			continue  # unconstrained column: cannot be refused
		var col: Dictionary = step[1]
		var res := coerce(step[2], col)
		var row: Dictionary = step[0]
		var cn := _name_text(col.get("name", ""))
		# No-op replacement (hello -> hello): the stored cell
		# already holds exactly the replaced value, so nothing
		# is written, counted changed, or refused — the editor
		# used changed_cells to keep an Undo step and a dirty
		# marker for an edit that never happened. A draft form
		# ("fire;ice", an int in a string column) still counts:
		# applying materializes the canonical value.
		if res.ok and (row.get("values") is Dictionary) \
				and (row["values"] as Dictionary).has(cn):
			var stored = (row["values"] as Dictionary)[cn]
			if typeof(stored) == typeof(res.value) \
					and _values_equal(stored, res.value):
				continue
		var reason := ""
		if not res.ok:
			reason = str(res.error)
		else:
			reason = cell_issue(col, res.value, fr_ctx)
			if reason == "" and _flag(col, "unique_rows") \
					and not _find_replace_unique_ok(unique_cache,
						col, cn, row, res.value):
				reason = "duplicates another row (unique across rows)"
		if reason == "":
			if apply:
				if not (row.get("values") is Dictionary): row["values"] = {}
				(row["values"] as Dictionary)[cn] = res.value
				changed += 1
				out.replaced = int(out.replaced) + int(step[3])
		else:
			out.refused = int(out.refused) + 1
			(out.issues as Array).append("%s.%s: replacement refused: %s"
				% [_name_text(row.get("id", "")), cn, reason])
	if int(out.refused) > 0:
		out.ok = false
		if str(out.error) == "":
			out.error = "%d %s refused the replacement (see issues); the rest %s" % [int(out.refused), DatumText.plural(int(out.refused), "cell", "cells"), "were replaced" if apply else "would be replaced"]
	if changed > 0: emit_changed()
	out.changed_cells = changed
	return out

## The number a stats summary reads from a cell, or null: raw
## int/float as stored (a draft 2.5 in an int column counts,
## rule), a draft string coerced like find/query/curve/
## numeric read it ("30" is 30), a bool never a number, and
## anything un-coercible stays out of the summary.
static func _stats_number(v: Variant, col: Dictionary) -> Variant:
	if v is int or v is float:
		return v if is_finite(float(v)) else null
	if v is String or v is StringName:
		var c := coerce(v, col)
		if c.ok and (c.value is int or c.value is float) \
				and is_finite(float(c.value)):
			return c.value
	return null

## _stats_number of the value the cell means, as
## column_stats/aggregate read it: an int draft in a float
## column is that float (group/pivot/distribution read the
## raw int, so [max, min] summed to -1 there and 0.0 in
## stats), a 5.0 draft in an int column is the int 5, and
## an un-coercible draft (2.5 in an int column) stays raw
## and still counts as stored. Typed cells take the exact
## fast path in _canonical_keyed.
static func _stats_number_canonical(raw: Variant,
		col: Dictionary, plan: Array) -> Variant:
	# Typed numeric cells are their own canonical number:
	# routing them through _canonical_keyed + _stats_number
	# (two calls + an Array per cell) doubled numeric /
	# curve reads over typed columns.
	var kind := int(plan[0]) if not plan.is_empty() else 0
	if kind == 2 and raw is int:
		return raw
	if kind == 3:
		if raw is float and is_finite(raw):
			return raw
		if raw is int:
			return float(raw)
	return _stats_number(_canonical_keyed(raw, col, plan)[0], col)

## Structured statistics for one column (the editor's Stats dialog and stats
## footer render this). {ok, error, column, type, required, rows, filled,
## empty, distinct, most_common: [{value, count}] (top 5, text form, count
## desc then value asc), numeric: {count, min, max, sum, average,
## sum_overflow} for int/float columns ({} otherwise; int min/max stay exact
## int64, an all-int sum that fits int64 is the exact int (average stays
## float), other sums are floats; sum saturates at ±DBL_MAX with
## sum_overflow=true when the true sum is past double range, instead of
## reporting inf), true_count / false_count for bool, total_elements /
## average_elements for array, missing_files for texture/scene/resource,
## corrupt_rows}. A row whose "values" is not an object (hand-edited .tres)
## is excluded from every tally and counted in corrupt_rows, never read as
## the column default — the phantom defaults would drag
## min/average/most-common toward a value no row holds (the same
## silent-default trap curve excludes with a reason; validate() names the
## row). "id" stats still count it: the id itself is readable. corrupt_rows
## also counts row entries that are not objects at all; rows counts
## Dictionary row entries, so filled + empty == rows minus the corrupt
## Dictionary rows (non-id column).
func column_stats(col_name: String) -> Dictionary:
	var col := get_column(col_name)
	# "id" stats like find/query/sort treat it: the row ids
	# themselves (filled/distinct/most-common), unless a real
	# (hand-edited) id column shadows it.
	var is_id := col_name == "id" and col.is_empty()
	if is_id:
		col = {"name": "id", "type": "string", "required": true, "options": [], "default": ""}
	elif col.is_empty():
		return {"ok": false, "error": "No such column: " + col_name}
	var type := _name_text(col.get("type", ""))
	var filled := 0
	var empty := 0
	# Distinct + most common, keyed by semantic value (see
	# _semantic_key): scalar cells key the Dictionary directly —
	# an integral float normalizes to its int, so 1 == 1.0 and
	# -0.0 == 0, while "1"/1/true stay apart and "x" == &"x" —
	# and only color/vector/array/dict/null cells pay for a
	# semantic-key string. Building "s:" + value (plus display
	# text) for every cell of a 10k-distinct string column cost
	# ~2.5x the raw-key count. Values are [count, first-seen
	# representative]; display text is made only for top-5
	# candidates below.
	var counts := {}
	var other_counts := {}
	var num_count := 0
	var num_min: Variant = 0  # kept in the cell's own type: an int
	var num_max: Variant = 0  # column with a draft float cell (2.5)
	var num_sum := 0.0        # reporting only the ints would skew min/max
	var num_comp := 0.0       # Neumaier compensation for num_sum
	# Exact integer part beside the float sum: ints and
	# integral floats sum in int64 (float(max) + float(min)
	# read sum 0.0 for a true -1), only the non-integral
	# float remainder rides as float — a mixed draft column
	# ([max, min, 0.5]) otherwise summed to +0.5.
	var num_int_sum := 0
	var num_int_overflow := false
	var num_any_float := false
	var num_float_sum := 0.0
	var num_float_comp := 0.0
	var num_has_float_terms := false
	var true_count := 0
	var false_count := 0
	var total_elements := 0
	var missing_files := 0
	var row_total := 0
	var corrupt_rows := 0
	var default_view = _default_view(col)
	var stat_plan := _exact_plan(col)
	for r in rows:
		if not (r is Dictionary):
			corrupt_rows += 1
			continue
		row_total += 1
		if not is_id and r.has("values") \
				and not (r["values"] is Dictionary):
			corrupt_rows += 1
			continue
		var v: Variant
		if is_id:
			v = _name_text(r.get("id", ""))
		else:
			var vals = r.get("values", {})
			v = (vals as Dictionary)[col_name] \
				if vals is Dictionary and (vals as Dictionary).has(col_name) \
				else default_view
		# Same emptiness as required/query: a whitespace-only
		# string is not filled.
		if _is_empty_value(v):
			empty += 1
		else:
			filled += 1
		# Distinct is by semantic value: corrupt cells "1"
		# (string), 1 (int) and true/"true" stay apart in a
		# string column, while 1/1.0, "x"/&"x", [1,2]/[1.0,2.0]
		# and -0.0/0.0 (also inside vectors) count once, as
		# _values_equal sees them. Every other column reads
		# the value the cell means, like query/group: a draft
		# "5" in an int column, "true" in a bool column,
		# "#ff0000" in a color column or "1;2" in an array
		# column is that value's group, not a second
		# most-common entry beside the typed one. An
		# un-coercible draft stays raw.
		var keyable := false
		if type != "string" and not is_id:
			var canon := _canonical_keyed(v, col, stat_plan)
			v = canon[0]
			keyable = bool(canon[1])
		if v is bool or v is int or v is String or v is StringName:
			var entry = counts.get(v)
			if entry is Array: entry[0] = int(entry[0]) + 1
			else: counts[v] = [1, v]
		elif v is float:
			var key: Variant = int(v) if is_finite(v) and v == floor(v) \
				and v >= -9223372036854775808.0 \
				and v < 9223372036854775808.0 else v
			var entry = counts.get(key)
			if entry is Array: entry[0] = int(entry[0]) + 1
			else: counts[key] = [1, v]
		else:
			var key: Variant = _other_key(v, keyable)
			var entry = other_counts.get(key)
			if entry is Array: entry[0] = int(entry[0]) + 1
			else: other_counts[key] = [1, v]
		if type == "int" or type == "float":
			# Draft cells count as the number they mean,
			# like every other reader.
			var nv = _stats_number(v, col)
			if nv != null:
				# _compare_numeric is int64-exact across
				# int/float; float(int64 max) rounds to 2^63
				# and wraps in int().
				if num_count == 0 or _compare_numeric(nv, num_min) < 0: num_min = nv
				if num_count == 0 or _compare_numeric(nv, num_max) > 0: num_max = nv
				num_count += 1
				var term := float(nv)
				var exact_add: Variant = null
				if nv is int:
					exact_add = nv
				else:
					num_any_float = true
					if term == floor(term) \
							and term >= -9223372036854775808.0 \
							and term < 9223372036854775808.0:
						exact_add = int(term)
					else:
						num_has_float_terms = true
						var fnext := num_float_sum + term
						if is_finite(fnext):
							if absf(num_float_sum) >= absf(term):
								num_float_comp += \
									(num_float_sum - fnext) + term
							else:
								num_float_comp += \
									(term - fnext) + num_float_sum
						num_float_sum = fnext
				if exact_add != null and not num_int_overflow:
					var add: int = exact_add
					if (add > 0 and num_int_sum
							> 9223372036854775807 - add) \
							or (add < 0 and num_int_sum
							< -9223372036854775807 - 1 - add):
						num_int_overflow = true
					else:
						num_int_sum += add
				# Compensated sum, like DatumQuery: plain
				# addition reported sum 0 for
				# [1e16, 1, -1e16] (true sum 1).
				var next := num_sum + term
				if is_finite(next):
					if absf(num_sum) >= absf(term):
						num_comp += (num_sum - next) + term
					else:
						num_comp += (term - next) + num_sum
				num_sum = next
		# v == true script-errors on a corrupt int cell (1 in a bool
		# column); type-check first, count it as neither. A draft
		# "true"/"false" string reads coerced, like query does.
		if type == "bool":
			var bv: Variant = v
			if (v is String or v is StringName):
				var bc := coerce(v, col)
				bv = bc.value if bc.ok else null
			if bv is bool and bv: true_count += 1
			elif bv is bool and not bv: false_count += 1
		if type == "array":
			if v is Array:
				total_elements += v.size()
			elif v is String or v is StringName or _is_packed_array(v):
				# Shorthand/JSON-text/packed draft: count the
				# elements every other reader sees.
				var ac := coerce(v, col)
				if ac.ok and ac.value is Array:
					total_elements += (ac.value as Array).size()
		if type in ["texture", "scene", "resource"] \
				and (v is String or v is StringName) \
				and str(v).strip_edges() != "" \
				and not _resource_exists(str(v).strip_edges()):
			missing_files += 1
	# Top 5 only (count desc, then value asc). A GDScript
	# selection loop over every distinct value (candidate
	# Dictionary + shortlist compare per value) cost ~170 ms on
	# a 10k-distinct string column — most of column_stats. The
	# fifth-largest count is the threshold: entries above it
	# (at most four) are in, entries at it compete on label
	# alone, so their labels sort natively and only the needed
	# few survive. Display text is made only for those two sets.
	var raw_entries: Array = counts.values()
	raw_entries.append_array(other_counts.values())
	# most_common renders text only, so raw-distinct corrupt
	# cells with one label (1 / "1" / &"1" in a string
	# column) produced duplicate indistinguishable rows and
	# pushed real entries out of the top 5. Merge by label;
	# distinct above stays semantic.
	var by_label := {}
	for entry in raw_entries:
		var label := value_to_text(entry[1])
		if by_label.has(label):
			by_label[label][0] = int(by_label[label][0]) + int(entry[0])
		else:
			by_label[label] = [int(entry[0]), entry[1]]
	var entries: Array = by_label.values()
	# [count, representative value, label]: the tie-break reads the value in
	# sorted_rows order, not the label text — an int column's top 5 would
	# otherwise come out 10, 100, 2, 9 and the threshold cut would keep the
	# wrong five on a tie.
	var ranked: Array = []
	if entries.size() <= 5:
		for entry in entries:
			ranked.append([int(entry[0]), entry[1],
				value_to_text(entry[1])])
	else:
		var tallies: Array = []
		for entry in entries: tallies.append(int(entry[0]))
		tallies.sort()
		var threshold := int(tallies[tallies.size() - 5])
		var ties: Array = []
		for entry in entries:
			if int(entry[0]) > threshold:
				ranked.append([int(entry[0]), entry[1],
					value_to_text(entry[1])])
			elif int(entry[0]) == threshold:
				ties.append([threshold, entry[1],
					value_to_text(entry[1])])
		ties.sort_custom(func(a, b):
			var c := _compare_values(a[1], b[1])
			return c < 0 if c != 0 else str(a[2]) < str(b[2]))
		for i in mini(5 - ranked.size(), ties.size()):
			ranked.append(ties[i])
	ranked.sort_custom(func(a, b):
		if int(a[0]) != int(b[0]):
			return int(a[0]) > int(b[0])
		var c := _compare_values(a[1], b[1])
		return c < 0 if c != 0 else str(a[2]) < str(b[2]))
	var pairs: Array = []
	for entry in ranked:
		pairs.append({"value": entry[2], "count": int(entry[0])})
	var numeric := {}
	if num_count > 0:
		# The exact integer part wins over the float sum
		# when it fits int64 (max + min is -1, not the float
		# sum's 0.0; [max, min, 0.5] is -0.5, not +0.5). An
		# intermediate overflow can still cancel back into
		# range (max + max + min), so that case rescans
		# through the limb sum.
		var exact_sum: Variant = null
		if not num_int_overflow:
			exact_sum = num_int_sum
		else:
			var int_values: Array = []
			for r in rows:
				if not (r is Dictionary): continue
				if r.has("values") \
						and not (r["values"] is Dictionary):
					continue
				var vals3 = r.get("values", {})
				var v3 = (vals3 as Dictionary)[col_name] \
					if vals3 is Dictionary \
						and (vals3 as Dictionary).has(col_name) \
					else default_view
				var nv3 = _stats_number_canonical(v3, col, stat_plan)
				if nv3 is int:
					int_values.append(nv3)
				elif nv3 is float and float(nv3) == floor(float(nv3)) \
						and float(nv3) >= -9223372036854775808.0 \
						and float(nv3) < 9223372036854775808.0:
					int_values.append(int(nv3))
			var exact := _exact_int_sum(int_values)
			if bool(exact[0]): exact_sum = int(exact[1])
		if is_finite(num_sum) and is_finite(num_comp):
			num_sum += num_comp
		var average := num_sum / float(num_count)
		var sum_overflow := false
		var sum_value: Variant = num_sum
		var use_exact := false
		if exact_sum != null:
			var exact_total := _sum_exact_and_float(
				int(exact_sum), num_float_sum, num_float_comp) \
				if num_has_float_terms else float(exact_sum)
			if is_finite(exact_total):
				use_exact = true
				average = exact_total / float(num_count)
				# All-int keeps the exact int sum; any
				# float cell keeps the sum float.
				sum_value = exact_total if num_any_float \
					else exact_sum
		if use_exact:
			pass
		elif not is_finite(num_sum):
			# The running sum overflowed. That does not mean the
			# true sum is past double range: 1e308 + 1e308 - 1e308
			# reported inf for a finite 1e308 (and the average
			# rescale alone left sum=inf for two 1e308 cells).
			# Recompute scaled by the largest magnitude: every
			# term is in [-1, 1], so the scaled sum cannot
			# overflow, and unscaling decides honestly — a true
			# sum past DBL_MAX saturates there with the flag set
			# instead of inf, which JSON.stringify would turn
			# into null and stats text into a bare "inf".
			var scale := maxf(absf(float(num_min)), absf(float(num_max)))
			var scaled := 0.0
			var scaled_comp := 0.0
			for r in rows:
				if not (r is Dictionary): continue
				if r.has("values") \
						and not (r["values"] is Dictionary):
					continue  # corrupt: excluded above, not a default
				var vals2 = r.get("values", {})
				var v2 = (vals2 as Dictionary)[col_name] \
					if vals2 is Dictionary \
						and (vals2 as Dictionary).has(col_name) \
					else default_view
				var nv2 = _stats_number_canonical(v2, col, stat_plan)
				if nv2 != null:
					var sterm := float(nv2) / scale
					var snext := scaled + sterm
					if absf(scaled) >= absf(sterm):
						scaled_comp += (scaled - snext) + sterm
					else:
						scaled_comp += (sterm - snext) + scaled
					scaled = snext
			scaled += scaled_comp
			average = scaled / float(num_count) * scale
			num_sum = scaled * scale
			if not is_finite(num_sum):
				sum_overflow = true
				num_sum = 1.7976931348623157e308 if scaled > 0.0 \
					else -1.7976931348623157e308
			sum_value = num_sum
		numeric = {"count": num_count, "min": num_min, "max": num_max,
			"sum": sum_value,
			"average": average, "sum_overflow": sum_overflow}
	return {"ok": true, "error": "", "column": col_name, "type": type,
		"element_type": element_type_of(col) if type == "array" else "",
		"inner_type": inner_type_of(col) if type == "array"
			and element_type_of(col) == "array" else "",
		"required": _flag(col, "required"), "rows": row_total,
		"filled": filled, "empty": empty,
		"distinct": counts.size() + other_counts.size(),
		"most_common": pairs, "numeric": numeric,
		"true_count": true_count, "false_count": false_count,
		"total_elements": total_elements,
		# filled + empty is the rows actually tallied:
		# row_total - corrupt_rows also subtracted the
		# non-object entries row_total never counted, so
		# three junk rows doubled the reported average.
		"average_elements": float(total_elements)
			/ maxf(1.0, float(filled + empty)),
		"missing_files": missing_files,
		"corrupt_rows": corrupt_rows}

## Groups in report order (rank first for enum/bool, then count descending,
## then the group value in the order sorted_rows reads it — numeric groups
## would otherwise tie-break on label text and come out 10, 100, 2, 9). The
## decorated entries are plain Arrays, not the group Dictionaries: a
## sort_custom lambda doing Dictionary dot-access per comparison would make
## grouping a 5,000-distinct column cost ~1 s, most of it the sort. Label,
## then the build index, break value ties, so equal groups keep build order
## instead of sort_custom's unspecified order. _sort_rank is erased.
static func _sorted_groups(groups: Array,
		ranked: bool) -> Array:
	var decorated: Array = []
	for i in groups.size():
		var g: Dictionary = groups[i]
		decorated.append([int(g._sort_rank) if ranked else 0,
			-int(g.count), g.get("value"), str(g.label), i, g])
		g.erase("_sort_rank")
	decorated.sort_custom(func(a, b):
		if int(a[0]) != int(b[0]): return int(a[0]) < int(b[0])
		if int(a[1]) != int(b[1]): return int(a[1]) < int(b[1])
		var c := _compare_values(a[2], b[2])
		if c != 0: return c < 0
		if str(a[3]) != str(b[3]): return str(a[3]) < str(b[3])
		return int(a[4]) < int(b[4]))
	var out: Array = []
	for entry in decorated:
		out.append(entry[5])
	return out

## Balance breakdown by group — the spreadsheet pivot column_stats
## cannot answer ("average damage by rarity", "how many legendary
## weapons, and their median price"). Groups are the distinct
## semantic values of group_column (enum/bool/string/ref/int…;
## "id" groups by row id, like column_stats). Enum groups come in
## option order and bool groups false-then-true, including
## zero-count groups (a rarity with no rows is balance signal,
## not a missing line); draft values outside the options follow.
## Other columns group count-descending, then value ascending.
## With value_column (int/float) each group also carries
## numeric {count, min, max, sum, average, median, sum_overflow}
## over its finite numeric cells — {} when it has none, the
## column_stats contract; sum saturates like column_stats.
## Returns {ok, error, group_column, value_column, rows,
## corrupt_rows, groups: [{value, label, count, share, numeric}]}.
## A row whose "values" is not an object cannot be grouped (its
## group cell is unreadable, not the default group) and is counted
## in corrupt_rows instead — phantom default-group rows dragged
## that group's median/average. Grouping by "id" still counts it
## (the id is readable) but its value cell stays out of numeric.
## share is of grouped rows, so shares sum to 1.
func group_stats(group_column: String, value_column: String = "") -> Dictionary:
	var gcol := get_column(group_column)
	var is_id := group_column == "id" and gcol.is_empty()
	if is_id:
		gcol = {"name": "id", "type": "string", "required": true,
			"options": [], "default": ""}
	elif gcol.is_empty():
		return {"ok": false, "error": "No such column: " + group_column,
			"groups": []}
	if _name_text(gcol.get("type", "")) == "array":
		return {"ok": false, "groups": [],
			"error": "Cannot group by array column %s (group by a scalar column)" % group_column}
	var vcol: Dictionary = {}
	if value_column != "":
		vcol = _live_column(value_column)
		if vcol.is_empty() and value_column == "id":
			vcol = {"name": "id", "type": "string",
				"required": true, "options": [],
				"default": ""}
		if vcol.is_empty():
			return {"ok": false, "error": "No such column: " + value_column,
				"groups": []}
		if _name_text(vcol.get("type", "")) not in ["int", "float"]:
			return {"ok": false, "groups": [],
				"error": "Value column %s is not numeric (int/float)" % value_column}
	var gdefault = _default_view(gcol)
	var vdefault = _default_view(vcol) if not vcol.is_empty() else null
	# Same keying as column_stats distinct: normalized scalar keys
	# plus semantic keys for the rest, in separate dictionaries so
	# a string cell can never collide with a vector's key text.
	# Entries: [count, representative, numeric values]
	var by_scalar := {}
	var by_other := {}
	var row_total := 0
	var grouped_total := 0
	var corrupt_rows := 0
	var gplan := _exact_plan(gcol)
	var gkind := int(gplan[0])
	var vplan := _exact_plan(vcol) if not vcol.is_empty() else []
	for r in rows:
		if not (r is Dictionary):
			corrupt_rows += 1
			continue
		row_total += 1
		var values_corrupt: bool = r.has("values") \
			and not (r["values"] is Dictionary)
		if values_corrupt and not is_id:
			corrupt_rows += 1
			continue
		grouped_total += 1
		var vals = r.get("values", {})
		var gv: Variant
		var keyable := false
		if is_id:
			gv = _name_text(r.get("id", ""))
		else:
			gv = (vals as Dictionary)[group_column] \
				if vals is Dictionary \
					and (vals as Dictionary).has(group_column) \
				else gdefault
			# Group by the value the cell means, like
			# find/query/diff: a draft "true"/1 in a bool
			# column is the true group, "5" in an int column
			# the 5 group — grouping raw split each into a
			# phantom group beside the real one. A draft that
			# cannot coerce (" rare ") stays raw, as find
			# sees it. Typed cells take the exact fast path,
			# so only drafts pay for coerce. The common
			# scalar kinds check inline: _canonical_keyed
			# plus its [value, keyable] Array per row was a
			# measurable slice of a high-cardinality group.
			if (gkind == 1 and gv is String) \
					or (gkind == 2 and gv is int) \
					or (gkind == 4 and gv is bool) \
					or (gkind == 11 and gv is StringName) \
					or (gkind == 3 and gv is float \
						and is_finite(gv)):
				keyable = true
			elif gkind == 3 and gv is int:
				gv = float(gv)
				keyable = true
			else:
				var canon := _canonical_keyed(gv, gcol, gplan)
				gv = canon[0]
				keyable = bool(canon[1])
		var entry: Variant
		if gv is bool or gv is int or gv is String or gv is StringName:
			entry = by_scalar.get(gv)
			if entry == null:
				entry = [0, gv, []]
				by_scalar[gv] = entry
		elif gv is float:
			var key: Variant = int(gv) if is_finite(gv) \
				and gv == floor(gv) \
				and gv >= -9223372036854775808.0 \
				and gv < 9223372036854775808.0 else gv
			entry = by_scalar.get(key)
			if entry == null:
				entry = [0, gv, []]
				by_scalar[key] = entry
		else:
			var key: Variant = _other_key(gv, keyable)
			entry = by_other.get(key)
			if entry == null:
				entry = [0, gv, []]
				by_other[key] = entry
		entry[0] = int(entry[0]) + 1
		if not vcol.is_empty() and not values_corrupt:
			var vv = (vals as Dictionary)[value_column] \
				if vals is Dictionary \
					and (vals as Dictionary).has(value_column) \
				else vdefault
			var nv = _stats_number_canonical(vv, vcol, vplan)
			if nv != null:
				(entry[2] as Array).append(nv)
	# Zero-count enum options / bool sides join as empty groups.
	var gtype := _name_text(gcol.get("type", ""))
	if gtype == "enum":
		var opts = gcol.get("options", [])
		if opts is Array:
			for o in opts:
				if not by_scalar.has(_name_text(o)):
					by_scalar[_name_text(o)] = [0, _name_text(o), []]
	elif gtype == "bool":
		for b in [false, true]:
			if not by_scalar.has(b):
				by_scalar[b] = [0, b, []]
	var groups: Array = []
	for source in [by_scalar, by_other]:
		for k in source:
			var entry: Array = source[k]
			var rep = entry[1]
			groups.append({
				"value": _deep_copy(rep)
					if rep is Array or rep is Dictionary else rep,
				"label": rep if rep is String \
					else str(rep) if rep is StringName \
					else value_to_text(rep),
				"count": int(entry[0]),
				"share": float(entry[0]) / maxf(1.0, float(grouped_total)),
				"numeric": _group_numeric(entry[2]),
				"_sort_rank": _group_rank(gcol, rep) \
					if gtype in ["enum", "bool"] else 0})
	groups = _sorted_groups(groups, gtype in ["enum", "bool"])
	return {"ok": true, "error": "", "group_column": group_column,
		"value_column": value_column, "rows": row_total,
		"corrupt_rows": corrupt_rows, "groups": groups}

## Rows grouped by one column's value — the row-id companion to
## group_stats ("which weapons are legendary?", "which rows carry
## the fire tag?"), which find_rows can only answer one value at a
## time and group_stats refuses for array columns. Returns
## {ok, error, column, rows, corrupt_rows, groups: [{value,
## label, count, share, row_ids}]} with group_stats' grouping
## semantics: semantic values (a draft "5" in an int column groups
## as 5, -0.0 with 0), enum groups in option order and bool
## false-then-true including zero-count groups, other columns
## count-descending then value ascending, "id" groups by row id,
## and a row whose "values" is not an object is counted in
## corrupt_rows instead of joining the default group. An array
## column groups by element membership: a row joins each distinct
## element's group once (share is of grouped rows, so array shares
## can sum past 1), rows with an empty array form the [] group,
## and array(enum)/array(bool) keep the zero-count groups. A
## draft cell that cannot coerce groups raw, like group_stats.
## row_ids are in table order; value is a copy, safe to mutate.
func group_rows(col_name: String) -> Dictionary:
	var col := get_column(col_name)
	var is_id := col_name == "id" and col.is_empty()
	if is_id:
		col = {"name": "id", "type": "string", "required": true,
			"options": [], "default": ""}
	elif col.is_empty():
		return {"ok": false, "error": "No such column: " + col_name,
			"column": col_name, "rows": 0, "corrupt_rows": 0,
			"groups": []}
	var type := _name_text(col.get("type", ""))
	var is_array := type == "array"
	var ecol := element_column(col) if is_array else col
	var rank_col := ecol if is_array else col
	var rank_type := _name_text(rank_col.get("type", ""))
	var default_view = _default_view(col)
	var plan := _exact_plan(col)
	var plan_kind := int(plan[0])
	var eplan := _exact_plan(ecol)
	# Same keying as group_stats: normalized scalar keys plus
	# canonical-value / semantic keys for the rest, in
	# separate dictionaries.
	# Entries: [row_ids, representative]
	var by_scalar := {}
	var by_other := {}
	var row_total := 0
	var grouped_total := 0
	var corrupt_rows := 0
	for r in rows:
		if not (r is Dictionary):
			corrupt_rows += 1
			continue
		row_total += 1
		var values_corrupt: bool = r.has("values") \
			and not (r["values"] is Dictionary)
		if values_corrupt and not is_id:
			corrupt_rows += 1
			continue
		grouped_total += 1
		var rid := _name_text(r.get("id", ""))
		var vals = r.get("values", {})
		var gv: Variant
		var gkeyable := false
		if is_id:
			gv = rid
		else:
			gv = (vals as Dictionary)[col_name] \
				if vals is Dictionary \
					and (vals as Dictionary).has(col_name) \
				else default_view
			if not is_array and ((plan_kind == 1 \
						and gv is String) \
					or (plan_kind == 2 and gv is int) \
					or (plan_kind == 4 and gv is bool) \
					or (plan_kind == 11 \
						and gv is StringName) \
					or (plan_kind == 3 and gv is float \
						and is_finite(gv))):
				gkeyable = true
			elif not is_array and plan_kind == 3 \
					and gv is int:
				gv = float(gv)
				gkeyable = true
			else:
				var canon := _canonical_keyed(gv, col, plan)
				gv = canon[0]
				gkeyable = bool(canon[1])
		var members: Array = []
		if is_array and gv is Array:
			if (gv as Array).is_empty():
				members = [[[], "empty-array-cell", false]]
			else:
				# Distinct elements once per row, keyed like
				# the groups below (scalar / other apart, so
				# a semantic-key string cannot collide with
				# a string element spelling it).
				var seen_scalar := {}
				var seen_other := {}
				for item in gv:
					var ecanon := _canonical_keyed(item, ecol, eplan)
					var mv: Variant = ecanon[0]
					var mkeyable := bool(ecanon[1])
					if mv is bool or mv is int or mv is float \
							or mv is String or mv is StringName:
						var skey: Variant = _scalar_key(mv)
						if seen_scalar.has(skey): continue
						seen_scalar[skey] = true
					else:
						var okey: Variant = _other_key(mv, mkeyable)
						if seen_other.has(okey): continue
						seen_other[okey] = true
					members.append([mv, "", mkeyable])
		else:
			members = [[gv, "", gkeyable]]
		for member in members:
			var mv2: Variant = member[0]
			var entry: Variant
			if str(member[1]) != "":
				entry = by_other.get(member[1])
				if entry == null:
					entry = [[], mv2]
					by_other[member[1]] = entry
			elif mv2 is bool or mv2 is int or mv2 is String \
					or mv2 is StringName:
				entry = by_scalar.get(mv2)
				if entry == null:
					entry = [[], mv2]
					by_scalar[mv2] = entry
			elif mv2 is float:
				var key: Variant = int(mv2) if is_finite(mv2) \
					and mv2 == floor(mv2) \
					and mv2 >= -9223372036854775808.0 \
					and mv2 < 9223372036854775808.0 else mv2
				entry = by_scalar.get(key)
				if entry == null:
					entry = [[], mv2]
					by_scalar[key] = entry
			else:
				var key2: Variant = _other_key(mv2, bool(member[2]))
				entry = by_other.get(key2)
				if entry == null:
					entry = [[], mv2]
					by_other[key2] = entry
			(entry[0] as Array).append(rid)
	# Zero-count enum options / bool sides join as empty groups,
	# for array(enum)/array(bool) membership too.
	if rank_type == "enum":
		var opts = rank_col.get("options", [])
		if opts is Array:
			for o in opts:
				if not by_scalar.has(_name_text(o)):
					by_scalar[_name_text(o)] = [[], _name_text(o)]
	elif rank_type == "bool":
		for b in [false, true]:
			if not by_scalar.has(b):
				by_scalar[b] = [[], b]
	var groups: Array = []
	for source in [by_scalar, by_other]:
		for k in source:
			var entry: Array = source[k]
			var rep = entry[1]
			groups.append({
				"value": _deep_copy(rep)
					if rep is Array or rep is Dictionary else rep,
				"label": rep if rep is String \
					else str(rep) if rep is StringName \
					else value_to_text(rep),
				"count": (entry[0] as Array).size(),
				"share": float((entry[0] as Array).size())
					/ maxf(1.0, float(grouped_total)),
				"row_ids": (entry[0] as Array).duplicate(),
				"_sort_rank": _group_rank(rank_col, rep) \
					if rank_type in ["enum", "bool"] else 0})
	groups = _sorted_groups(groups,
		rank_type in ["enum", "bool"])
	return {"ok": true, "error": "", "column": col_name,
		"rows": row_total, "corrupt_rows": corrupt_rows,
		"groups": groups}

## Cross-tab / pivot — group_stats answers one axis ("average
## damage by rarity"); pivot_rows answers two ("average damage
## by rarity x element", "how many weapons per rarity and
## tag"). agg is "count" (row memberships per cell; takes no
## value_column), or "sum"/"avg"/"min"/"max"/"median"/"mode"
## over the numeric value_column (int/float, required for
## those six). Case and surrounding space in agg are
## ignored; anything else is
## refused by name, never silently counted.
## Both axes group exactly like group_rows: semantic values (a
## draft "5" in an int column is the 5 group, -0.0 with 0, a
## draft that cannot coerce groups raw), "id" groups by row
## id, a missing cell reads as the column default, and an
## array column groups by element membership — a row joins
## each distinct element's group once per axis, an empty array
## is the [] group, so counts/totals are memberships and can
## sum past the row count when an axis is an array. Enum axes
## come in option order and bool axes false-then-true,
## including zero-count groups (array(enum)/array(bool) too);
## draft values outside the options follow. Within the same
## rank, groups order count-descending, then value ascending,
## then semantic key, so axis order never depends on row
## order. The same column may serve both axes (diagonal).
## Returns {ok, error, row_column, col_column, value_column,
## agg, rows, grouped_rows, corrupt_rows, excluded_values,
## sum_overflow, row_groups, col_groups, cells, counts,
## value_counts, row_totals, col_totals, grand_total}:
## - row_groups/col_groups: [{value, label, count}] in axis
## order; count is memberships on that axis; value is a
## copy, safe to mutate.
## - cells[i][j]: the agg for row group i x col group j.
## count is an int (0 when empty); sum keeps the value
## column's type (exact int for an int column, 0 when no
## numeric value contributed; float otherwise, saturating
## like group_stats
## with sum_overflow set); avg is a float or null when
## nothing contributed; min/max keep the contributing
## cell's own type (int stays exact) or null; median is a
## float or null (even count: mean of the middle two, halved
## before adding so a 1e308 pair stays finite — the
## group_stats/numeric_distribution median on the same
## values); mode is the most frequent value or null — ties,
## including all-distinct, take the smallest, so the result
## never depends on row order; an int and a float of the
## same value count together (-0.0 with 0) and mode keeps
## the int type when an int contributed that value, else
## float. counts[i][j] is the memberships behind the
## cell and
## value_counts[i][j] how many of them contributed a
## number, so a 0.0 sum from no values reads differently
## from rows summing to zero.
## - row_totals/col_totals/grand_total aggregate the
## underlying memberships (an avg/median/mode total is taken
## over its values, never over the cell avgs/medians/modes);
## with an array axis a row in two groups contributes to
## both, so the margins
## match the cells they margin.
## - rows counts Dictionary row entries; grouped_rows those
## actually placed. A row whose "values" is not an object
## cannot be placed on a non-id axis and is counted in
## corrupt_rows instead of joining both default groups
## (when both axes are "id" it still places; its value cell
## just contributes nothing); non-object row entries are
## corrupt too. excluded_values counts grouped rows whose
## value cell contributed no number (un-coercible draft,
## bool, non-finite; a draft "30" contributes 30, a missing
## cell the default — the _stats_number/group_stats rule),
## once per row, not per membership.
## Errors keep the same shape (empty axes/cells, grand_total
## null) with the refusal named in error.
func pivot_rows(row_column: String, col_column: String,
		value_column: String = "", agg: String = "count") -> Dictionary:
	var agg_norm := agg.strip_edges().to_lower()
	if agg_norm not in ["count", "sum", "avg", "min", "max",
			"median", "mode"]:
		return _pivot_error(row_column, col_column, value_column,
			agg_norm, "Unknown agg: %s (use count, sum, avg, min, max, median or mode)"
				% agg)
	if agg_norm == "count" and value_column != "":
		return _pivot_error(row_column, col_column, value_column,
			agg_norm, "agg count takes no value_column (drop %s, or use sum/avg/min/max/median/mode)"
				% value_column)
	if agg_norm != "count" and value_column == "":
		return _pivot_error(row_column, col_column, value_column,
			agg_norm, "agg %s needs a value_column (int/float)" % agg_norm)
	var raxis := _pivot_axis(row_column, "row")
	if not raxis.ok:
		return _pivot_error(row_column, col_column, value_column,
			agg_norm, str(raxis.error))
	var caxis := _pivot_axis(col_column, "col")
	if not caxis.ok:
		return _pivot_error(row_column, col_column, value_column,
			agg_norm, str(caxis.error))
	var vcol: Dictionary = {}
	var vdefault: Variant = null
	if value_column != "":
		vcol = get_column(value_column)
		if vcol.is_empty() and value_column == "id":
			vcol = {"name": "id", "type": "string",
				"required": true, "options": [],
				"default": ""}
		if vcol.is_empty():
			return _pivot_error(row_column, col_column, value_column,
				agg_norm, "No such value column: " + value_column)
		if _name_text(vcol.get("type", "")) not in ["int", "float"]:
			return _pivot_error(row_column, col_column, value_column,
				agg_norm, "Value column %s is not numeric (int/float)"
					% value_column)
		vdefault = _default_view(vcol)
	var vplan := _exact_plan(vcol) if not vcol.is_empty() else []
	var both_id: bool = bool(raxis.is_id) and bool(caxis.is_id)
	# [row entry indices, col entry indices, numeric value or
	# null] per placed row; entry indices are pre-sort, remapped
	# once both axes are finished (zero-count groups + order).
	var placed: Array = []
	var row_total := 0
	var grouped_total := 0
	var corrupt_rows := 0
	var excluded_values := 0
	for r in rows:
		if not (r is Dictionary):
			corrupt_rows += 1
			continue
		row_total += 1
		var values_corrupt: bool = r.has("values") \
			and not (r["values"] is Dictionary)
		if values_corrupt and not both_id:
			corrupt_rows += 1
			continue
		grouped_total += 1
		var vals = r.get("values", {})
		var rid := _name_text(r.get("id", ""))
		var ridx: Array = []
		for member in _pivot_members(raxis, vals, rid):
			ridx.append(_pivot_entry_index(raxis, member))
		var cidx: Array = []
		for member in _pivot_members(caxis, vals, rid):
			cidx.append(_pivot_entry_index(caxis, member))
		var nv: Variant = null
		if not vcol.is_empty():
			if values_corrupt:
				excluded_values += 1
			else:
				var vv = (vals as Dictionary)[value_column] \
					if vals is Dictionary \
						and (vals as Dictionary).has(value_column) \
					else vdefault
				nv = _stats_number_canonical(vv, vcol, vplan)
				if nv == null:
					excluded_values += 1
		placed.append([ridx, cidx, nv])
	var rfin := _pivot_finish_axis(raxis)
	var cfin := _pivot_finish_axis(caxis)
	var rgroups: Array = rfin.groups
	var cgroups: Array = cfin.groups
	var rremap: Array = rfin.remap
	var cremap: Array = cfin.remap
	# Occupied cells only, keyed row-major: a dense
	# cell_values grid allocated one Array per output cell
	# and aggregated every empty one, so a pivot over two
	# high-cardinality columns paid seconds for a grid that
	# is almost all empty. Empty cells are filled with the
	# empty aggregate instead; occupied keys are visited in
	# row-major order, so row/column/grand value lists keep
	# the order (and float rounding) they had.
	var csize := cgroups.size()
	var counts: Array = []
	for i in rgroups.size():
		var crow: Array = []
		crow.resize(csize)
		crow.fill(0)
		counts.append(crow)
	var occupied := {}
	for p in placed:
		for ri in p[0]:
			var i2: int = rremap[ri]
			for ci in p[1]:
				var j2: int = cremap[ci]
				counts[i2][j2] = int(counts[i2][j2]) + 1
				if p[2] != null:
					var key := i2 * csize + j2
					if occupied.has(key):
						(occupied[key] as Array).append(p[2])
					else:
						occupied[key] = [p[2]]
	var sum_overflow := false
	var empty_cell = _pivot_agg([], 0, agg_norm, _name_text(vcol.get("type", "")) == "int")[0]
	var cells: Array = []
	var value_counts: Array = []
	for i in rgroups.size():
		var cell_row: Array = []
		cell_row.resize(csize)
		cell_row.fill(empty_cell)
		cells.append(cell_row)
		var vc_row: Array = []
		vc_row.resize(csize)
		vc_row.fill(0)
		value_counts.append(vc_row)
	if agg_norm == "count":
		for i in rgroups.size():
			cells[i] = (counts[i] as Array).duplicate()
	var row_counts: Array = []
	row_counts.resize(rgroups.size())
	row_counts.fill(0)
	var col_lists: Array = []
	var col_count_totals: Array = []
	for j in csize:
		col_lists.append([])
		col_count_totals.append(0)
	for i in rgroups.size():
		for j in csize:
			row_counts[i] = int(row_counts[i]) \
				+ int(counts[i][j])
			col_count_totals[j] = int(col_count_totals[j]) \
				+ int(counts[i][j])
	var values_by_row := {}
	var occ_keys: Array = occupied.keys()
	occ_keys.sort()
	for key in occ_keys:
		var i: int = int(key) / csize
		var j: int = int(key) % csize
		var vals_ij: Array = occupied[key]
		var agg_res := _pivot_agg(vals_ij,
			int(counts[i][j]), agg_norm)
		if bool(agg_res[1]):
			sum_overflow = true
		cells[i][j] = agg_res[0]
		value_counts[i][j] = vals_ij.size()
		if values_by_row.has(i):
			(values_by_row[i] as Array).append_array(vals_ij)
		else:
			values_by_row[i] = vals_ij.duplicate()
		(col_lists[j] as Array).append_array(vals_ij)
	var row_totals: Array = []
	var grand_values: Array = []
	var grand_count := 0
	for i in rgroups.size():
		var row_values: Array = values_by_row.get(i, [])
		var rt := _pivot_agg(row_values,
			int(row_counts[i]), agg_norm)
		if bool(rt[1]):
			sum_overflow = true
		row_totals.append(rt[0])
		grand_values.append_array(row_values)
		grand_count += int(row_counts[i])
	var col_totals: Array = []
	for j in cgroups.size():
		var ct := _pivot_agg(col_lists[j],
			int(col_count_totals[j]), agg_norm)
		if bool(ct[1]):
			sum_overflow = true
		col_totals.append(ct[0])
	var gt := _pivot_agg(grand_values, grand_count, agg_norm)
	if bool(gt[1]):
		sum_overflow = true
	return {"ok": true, "error": "", "row_column": row_column,
		"col_column": col_column, "value_column": value_column,
		"agg": agg_norm, "rows": row_total,
		"grouped_rows": grouped_total,
		"corrupt_rows": corrupt_rows,
		"excluded_values": excluded_values,
		"sum_overflow": sum_overflow,
		"row_groups": rgroups, "col_groups": cgroups,
		"cells": cells, "counts": counts,
		"value_counts": value_counts,
		"row_totals": row_totals, "col_totals": col_totals,
		"grand_total": gt[0]}

## One pivot axis: the column resolved like group_rows ("id"
## fallback, array element column for membership + ranking),
## plus its growing entry list. Entries are [representative,
## membership count, is_empty_array_group]; by_scalar/by_other
## map a member to its entry index with group_stats' keying
## (normalized scalar keys, semantic keys for the rest, in
## separate dictionaries so a string cell can never collide
## with a vector's key text).
func _pivot_axis(col_name: String, role: String) -> Dictionary:
	var col := get_column(col_name)
	var is_id := col_name == "id" and col.is_empty()
	if is_id:
		col = {"name": "id", "type": "string", "required": true,
			"options": [], "default": ""}
	elif col.is_empty():
		return {"ok": false,
			"error": "No such %s column: %s" % [role, col_name]}
	var type := _name_text(col.get("type", ""))
	var is_array := type == "array"
	var ecol := element_column(col) if is_array else col
	var rank_col := ecol if is_array else col
	return {"ok": true, "error": "", "name": col_name, "col": col,
		"is_id": is_id, "is_array": is_array, "ecol": ecol,
		"rank_col": rank_col,
		"rank_type": _name_text(rank_col.get("type", "")),
		"default_view": _default_view(col),
		"plan": _exact_plan(col), "eplan": _exact_plan(ecol),
		"entries": [], "by_scalar": {}, "by_other": {}}

## The groups one row joins on one axis, as [value,
## is_empty_array_group, keyable] triples — group_rows
## membership: an array cell joins each distinct element
## once, an empty array is its own [] group (kept apart
## from an element that is itself []), anything else is
## the single semantic value.
static func _pivot_members(axis: Dictionary, vals: Variant,
		rid: String) -> Array:
	if axis.is_id:
		return [[rid, false, false]]
	var col_name := str(axis.name)
	var gv: Variant = (vals as Dictionary)[col_name] \
		if vals is Dictionary \
			and (vals as Dictionary).has(col_name) \
		else axis.default_view
	var canon := _canonical_keyed(gv, axis.col, axis.plan)
	gv = canon[0]
	if axis.is_array and gv is Array:
		if (gv as Array).is_empty():
			return [[[], true, false]]
		var members: Array = []
		var seen_scalar := {}
		var seen_other := {}
		for item in gv:
			var ecanon := _canonical_keyed(item, axis.ecol,
				axis.eplan)
			var mv: Variant = ecanon[0]
			var mkeyable := bool(ecanon[1])
			if mv is bool or mv is int or mv is float \
					or mv is String or mv is StringName:
				var skey: Variant = _scalar_key(mv)
				if seen_scalar.has(skey):
					continue
				seen_scalar[skey] = true
			else:
				var okey: Variant = _other_key(mv, mkeyable)
				if seen_other.has(okey):
					continue
				seen_other[okey] = true
			members.append([mv, false, mkeyable])
		return members
	return [[gv, false, bool(canon[1])]]

## Entry index for one member, creating the entry on first
## sight and counting the membership. Non-finite floats key
## semantically (one NaN group, one inf group) instead of by
## raw Dictionary key, where NaN never matches itself and
## every corrupt NaN row would split into its own identical
## axis group.
static func _pivot_entry_index(axis: Dictionary,
		member: Array) -> int:
	var mv: Variant = member[0]
	var entries: Array = axis.entries
	var idx := -1
	if bool(member[1]):
		var by_other: Dictionary = axis.by_other
		idx = int(by_other.get("empty-array-cell", -1))
		if idx < 0:
			idx = entries.size()
			entries.append([mv, 0, true])
			by_other["empty-array-cell"] = idx
	elif mv is bool or mv is int or mv is String \
			or mv is StringName:
		var by_scalar: Dictionary = axis.by_scalar
		idx = int(by_scalar.get(mv, -1))
		if idx < 0:
			idx = entries.size()
			entries.append([mv, 0, false])
			by_scalar[mv] = idx
	elif mv is float and is_finite(mv):
		var key: Variant = int(mv) if mv == floor(mv) \
			and mv >= -9223372036854775808.0 \
			and mv < 9223372036854775808.0 else mv
		var by_scalar2: Dictionary = axis.by_scalar
		idx = int(by_scalar2.get(key, -1))
		if idx < 0:
			idx = entries.size()
			entries.append([mv, 0, false])
			by_scalar2[key] = idx
	else:
		var key2: Variant = _other_key(mv, bool(member[2]))
		var by_other2: Dictionary = axis.by_other
		idx = int(by_other2.get(key2, -1))
		if idx < 0:
			idx = entries.size()
			entries.append([mv, 0, false])
			by_other2[key2] = idx
	var entry: Array = entries[idx]
	entry[1] = int(entry[1]) + 1
	return idx

## Finish one axis: zero-count enum options / bool sides join
## (array element types too), then the deterministic order —
## rank (option order / false-then-true, drafts last), count
## descending, value ascending in sorted_rows order (label
## text ranked numeric axes 10, 100, 2, 9), semantic key
## last so equal labels ("1" the string vs 1 the int) still
## order the same whatever the row order was. Returns
## {groups, remap} with remap[pre-sort entry index] = axis
## position.
static func _pivot_finish_axis(axis: Dictionary) -> Dictionary:
	var entries: Array = axis.entries
	var by_scalar: Dictionary = axis.by_scalar
	if str(axis.rank_type) == "enum":
		var opts = (axis.rank_col as Dictionary).get("options", [])
		if opts is Array:
			for o in opts:
				if not by_scalar.has(_name_text(o)):
					by_scalar[_name_text(o)] = entries.size()
					entries.append([_name_text(o), 0, false])
	elif str(axis.rank_type) == "bool":
		for b in [false, true]:
			if not by_scalar.has(b):
				by_scalar[b] = entries.size()
				entries.append([b, 0, false])
	var ranked: bool = str(axis.rank_type) in ["enum", "bool"]
	var rank_col: Dictionary = axis.rank_col
	var ranks: Array = []
	var labels: Array = []
	var keys: Array = []
	var cnts: Array = []
	for e in entries:
		ranks.append(_group_rank(rank_col, e[0]) if ranked else 0)
		labels.append(value_to_text(e[0]))
		keys.append("empty-array-cell" if bool(e[2])
			else _semantic_key(e[0]))
		cnts.append(int(e[1]))
	var order: Array = []
	for i in entries.size():
		order.append(i)
	order.sort_custom(func(a, b):
		if int(ranks[a]) != int(ranks[b]):
			return int(ranks[a]) < int(ranks[b])
		if int(cnts[a]) != int(cnts[b]):
			return int(cnts[a]) > int(cnts[b])
		var c := _compare_values(entries[a][0], entries[b][0])
		if c != 0: return c < 0
		if str(labels[a]) != str(labels[b]):
			return str(labels[a]) < str(labels[b])
		return str(keys[a]) < str(keys[b]))
	var groups: Array = []
	var remap: Array = []
	remap.resize(entries.size())
	for new_i in order.size():
		var old_i: int = order[new_i]
		remap[old_i] = new_i
		var rep = entries[old_i][0]
		groups.append({
			"value": _deep_copy(rep)
				if rep is Array or rep is Dictionary else rep,
			"label": labels[old_i], "count": cnts[old_i]})
	return {"groups": groups, "remap": remap}

## One cell/total aggregate as [value, sum_overflowed], over
## the _group_numeric summary so sum saturation, avg rescale,
## int-exact min/max and the median match group_stats exactly.
## Only a sum reports overflow: an avg/median past the same
## values is still finite and correct, so flagging it would
## cry wolf. Mode skips the summary (no sort, no sum to
## overflow) and counts frequencies directly.
static func _pivot_agg(values: Array, count: int,
		agg: String, sum_is_int: bool = false) -> Array:
	if agg == "count":
		return [count, false]
	if values.is_empty():
		return [(0 if sum_is_int else 0.0) \
			if agg == "sum" else null, false]
	if agg == "mode":
		return [_pivot_mode(values), false]
	var num := _group_numeric(values)
	match agg:
		"sum":
			return [num.sum, bool(num.sum_overflow)]
		"avg":
			return [num.average, false]
		"min":
			return [num.min, false]
		"max":
			return [num.max, false]
		"median":
			return [num.median, false]
	return [null, false]

## Most frequent of a cell's finite numeric values (never
## empty here; _pivot_agg answers null first). Ties take the
## smallest value — all-distinct included — so row order
## cannot change the result. An integral float keys as its
## int, so 5.0 counts with 5 (and -0.0 with 0) like axis
## grouping; the representative upgrades to the int when one
## contributed, keeping mode int-exact like min/max. The
## tie comparison is _compare_numeric, so int64 values past
## 2^53 still order exactly.
static func _pivot_mode(values: Array) -> Variant:
	var freq := {}  # normalized key -> [representative, count]
	for v in values:
		var key: Variant = v
		if v is float and v == floor(v) \
				and v >= -9223372036854775808.0 \
				and v < 9223372036854775808.0:
			key = int(v)
		var slot: Array = freq.get(key, [])
		if slot.is_empty():
			freq[key] = [v, 1]
		else:
			slot[1] = int(slot[1]) + 1
			if slot[0] is float and v is int:
				slot[0] = v
	var best: Variant = null
	var best_count := 0
	for key in freq:
		var slot2: Array = freq[key]
		if int(slot2[1]) > best_count \
				or (int(slot2[1]) == best_count
					and _compare_numeric(slot2[0], best) < 0):
			best = slot2[0]
			best_count = int(slot2[1])
	return best

## The pivot error shape: same keys as a successful pivot,
## so res.cells / res.grand_total are safe on every refusal
## (Datum.pivot_rows returns this for a missing table).
static func _pivot_error(row_column: String, col_column: String,
		value_column: String, agg: String,
		error: String) -> Dictionary:
	return {"ok": false, "error": error,
		"row_column": row_column, "col_column": col_column,
		"value_column": value_column, "agg": agg,
		"rows": 0, "grouped_rows": 0, "corrupt_rows": 0,
		"excluded_values": 0, "sum_overflow": false,
		"row_groups": [], "col_groups": [], "cells": [],
		"counts": [], "value_counts": [], "row_totals": [],
		"col_totals": [], "grand_total": null}

## Distribution + outlier report for one numeric column — the
## balance question column_stats (min/max/average only) and
## group_stats (per-group median) cannot answer for a whole
## column: "what does damage look like, and which rows are
## probably typos?" (a 9999 among 10..40s barely moves the
## average; it stands out past a Tukey fence).
## Returns {ok, error, column, type, rows, count, min, max, mean,
## stddev, median, q1, q3, iqr, p10, p90, outlier_k,
## lower_fence, upper_fence, outliers, excluded}:
## - min/max keep the cell's own type (int64-exact, like
## column_stats); mean/stddev/quantiles/fences are floats.
## stddev is the population deviation (the table is the whole
## population, not a sample). Quantiles use linear
## interpolation between closest ranks (the spreadsheet/numpy
## default), so median matches group_stats on the same values.
## - outliers: [{id, value, side ("low"/"high"), fence, beyond}]
## for cells strictly outside q1 - k*iqr .. q3 + k*iqr
## (k = outlier_k, default the classic 1.5; 3.0 flags only
## extremes). Sorted by value, then id, then table order, so
## the report is deterministic even with duplicate ids.
## beyond is the distance past the fence in column units,
## saturating at DBL_MAX instead of inf. With iqr == 0 (most
## rows share one value) any different value is an outlier —
## standard Tukey behaviour, and usually the typo search wanted.
## With very few rows (< ~8) quartiles are coarse; treat flags
## as hints, not verdicts.
## - Cells read exactly like column_stats: a missing cell is the
## column default, a draft string coerces ("30" is 30), a draft
## float in an int column counts as stored. Rows that cannot
## contribute are named in excluded: [{id, reason}] in table
## order — "not a row", "values is not an object" (never read
## as the default), "value is NaN", "value is infinite", or
## "value is not a number" (bool/junk/null/vector…). count +
## excluded.size() == rows (every entry in rows is accounted).
## - ok is false, with excluded still filled, when the column is
## missing/not int-or-float, outlier_k is negative/NaN/infinite,
## or no row holds a finite number.
## Read-only; O(rows log rows) for the sort. Mean/median are
## the column_stats/group_stats summary of the same values
## (exact int sum when it fits, exact median halves), and
## stddev is taken from differences to the median cell, so a
## small spread at a large offset survives. Quartiles/iqr/
## fences are computed in double-double precision and
## reported as floats (past 2^53 a quartile and its fence
## can round to the same float while iqr stays exact);
## outlier membership/beyond use the exact fence, so an
## int one past 2^53 flags and all-equal values never flag
## against their own rounded fence. p10/p90 are plain
## float quantiles.
func numeric_distribution(col_name: String,
		outlier_k: float = 1.5) -> Dictionary:
	var base := {"ok": false, "error": "", "column": col_name,
		"type": "", "rows": rows.size(), "count": 0,
		"outlier_k": outlier_k, "outliers": [], "excluded": []}
	if is_nan(outlier_k) or not is_finite(outlier_k) \
			or outlier_k < 0.0:
		base.error = "outlier_k must be a finite number >= 0"
		return base
	var col := get_column(col_name)
	if col.is_empty() and col_name == "id":
		# "id" is the synthetic string column every
		# other stats door reads; name it not-numeric
		# like any string column, not missing.
		col = {"name": "id", "type": "string",
			"required": true, "options": [], "default": ""}
	if col.is_empty():
		base.error = "No such column: " + col_name
		return base
	var type := _name_text(col.get("type", ""))
	base.type = type
	if type not in ["int", "float"]:
		base.error = "Column %s is not numeric (int/float)" % col_name
		return base
	var default_view = _default_view(col)
	var stat_plan := _exact_plan(col)
	var entries: Array = []  # [float value, original value, id, position]
	var excluded: Array = []
	for pos in rows.size():
		var r = rows[pos]
		if not (r is Dictionary):
			excluded.append({"id": "", "reason": "not a row"})
			continue
		var rid := _name_text(r.get("id", ""))
		if r.has("values") and not (r["values"] is Dictionary):
			excluded.append({"id": rid,
				"reason": "values is not an object"})
			continue
		var vals = r.get("values", {})
		var raw: Variant = (vals as Dictionary)[col_name] \
			if vals is Dictionary \
				and (vals as Dictionary).has(col_name) \
			else default_view
		var nv = _stats_number_canonical(raw, col, stat_plan)
		if nv == null:
			var reason := "value is not a number"
			if raw is float and is_nan(raw):
				reason = "value is NaN"
			elif raw is float and not is_finite(raw):
				reason = "value is infinite"
			excluded.append({"id": rid, "reason": reason})
			continue
		entries.append([float(nv), nv, rid, pos])
	base.excluded = excluded
	if entries.is_empty():
		base.error = "No row has a finite number in %s" % col_name
		return base
	# Sort the stored numeric values exactly (homogeneous
	# natively, mixed int/float with the int64-exact
	# comparator, as _group_numeric does); their float forms
	# are then already ascending for the quantiles/fences.
	var values: Array = []
	for e in entries: values.append(e[1])
	var homogeneous := true
	var first_is_int: bool = values[0] is int
	for v in values:
		if (v is int) != first_is_int:
			homogeneous = false
			break
	if homogeneous:
		values.sort()
	else:
		values.sort_custom(
			func(a, b): return _compare_numeric(a, b) < 0)
	var sorted: Array = []
	sorted.resize(values.size())
	for i in values.size(): sorted[i] = float(values[i])
	var n := sorted.size()
	# Quartiles/iqr in double-double (see _quantile_exact):
	# past 2^53 the float quartiles/fences all round to the
	# same float, so a float iqr read 0 and the fence could
	# neither flag a real outlier one past 2^53 nor spare
	# all-equal values sitting on their own rounded fence.
	var q1_dd := _quantile_exact(values, 0.25)
	var q3_dd := _quantile_exact(values, 0.75)
	var q1 := float(q1_dd[0]) + float(q1_dd[1])
	var q3 := float(q3_dd[0]) + float(q3_dd[1])
	var iqr_dd := _dd_sum([q3_dd[0], q3_dd[1],
		-float(q1_dd[0]), -float(q1_dd[1])])
	var iqr := float(iqr_dd[0]) + float(iqr_dd[1])
	if not is_finite(iqr):
		iqr = 1.7976931348623157e308  # opposite-extreme quartiles
	# Mean/median from the same summary column_stats /
	# group_stats / pivot use: a scaled float mean/median
	# read [int64max, int64min] as 0.0/0.0 for a true
	# -0.5/-0.5 (and [-1e16, 1e16+2] mean as 1.1102... for
	# 1), disagreeing with every other reader of the column.
	var numeric := _group_numeric(values, true)
	var mean := float(numeric.average)
	var median := float(numeric.median)
	# Stddev from differences to a pivot cell (the median
	# value), not from scaled values: scaling by the largest
	# magnitude threw away a small spread at a large offset
	# ([1e16, +2, +4] read stddev 2.13 for sqrt(8/3); an
	# int64 pair 2 apart read 0). Int differences are exact
	# (float(v - pivot)); only opposite-extreme differences
	# overflow, and those fall back to scaled differences,
	# where the spread is huge and relative error is tiny.
	var pivot: Variant = values[n / 2]
	var diffs: Array = []
	diffs.resize(n)
	var diff_scale := 0.0
	var diff_unit := 1.0
	var diff_overflow := false
	for i in n:
		var v: Variant = values[i]
		var d: float
		if v is int and pivot is int \
				and not ((pivot > 0 and v
						< -9223372036854775807 - 1 + pivot)
					or (pivot < 0 and v
						> 9223372036854775807 + pivot)):
			d = float(v - pivot)
		else:
			d = float(v) - float(pivot)
		if not is_finite(d):
			diff_overflow = true
			break
		diffs[i] = d
		diff_scale = maxf(diff_scale, absf(d))
	if diff_overflow:
		diff_unit = maxf(absf(float(sorted[0])),
			absf(float(sorted[n - 1])))
		diff_scale = 0.0
		for i in n:
			var sd := float(values[i]) / diff_unit \
				- float(pivot) / diff_unit
			diffs[i] = sd
			diff_scale = maxf(diff_scale, absf(sd))
	var stddev := 0.0
	if diff_scale > 0.0:
		var mean_d := 0.0
		var mean_comp := 0.0
		for d in diffs:
			var term := float(d) / diff_scale
			var next := mean_d + term
			if absf(mean_d) >= absf(term):
				mean_comp += (mean_d - next) + term
			else:
				mean_comp += (term - next) + mean_d
			mean_d = next
		mean_d = (mean_d + mean_comp) / float(n)
		var var_sum := 0.0
		var var_comp := 0.0
		for d in diffs:
			var dev := float(d) / diff_scale - mean_d
			var term2 := dev * dev
			var next2 := var_sum + term2
			if var_sum >= term2:
				var_comp += (var_sum - next2) + term2
			else:
				var_comp += (term2 - next2) + var_sum
			var_sum = next2
		stddev = sqrt((var_sum + var_comp) / float(n)) \
			* diff_scale * diff_unit
	var lower_dd := _dd_sum([q1_dd[0], q1_dd[1],
		-outlier_k * float(iqr_dd[0]),
		-outlier_k * float(iqr_dd[1])])
	var upper_dd := _dd_sum([q3_dd[0], q3_dd[1],
		outlier_k * float(iqr_dd[0]),
		outlier_k * float(iqr_dd[1])])
	var lower_fence := float(lower_dd[0]) + float(lower_dd[1])
	var upper_fence := float(upper_dd[0]) + float(upper_dd[1])
	# A huge k pushes a fence past double range; saturate the
	# reported fence (comparisons below behave the same: no
	# finite value lies beyond DBL_MAX).
	if not is_finite(lower_fence):
		lower_fence = -1.7976931348623157e308
		lower_dd = [lower_fence, 0.0]
	if not is_finite(upper_fence):
		upper_fence = 1.7976931348623157e308
		upper_dd = [upper_fence, 0.0]
	var outliers: Array = []
	for e in entries:
		var fv := float(e[0])
		# Strictly inside the float fences is strictly inside
		# the exact fences too (they round to the float ones);
		# only candidates on/past a float fence need the exact
		# difference, where an int past 2^53 shares the
		# fence's float form.
		if fv > lower_fence and fv < upper_fence:
			continue
		var side := ""
		var fence := 0.0
		var beyond := 0.0
		var low := _dd_diff(e[1], lower_dd)
		if int(low[0]) < 0:
			side = "low"; fence = lower_fence
			beyond = float(low[1])
		else:
			var high := _dd_diff(e[1], upper_dd)
			if int(high[0]) > 0:
				side = "high"; fence = upper_fence
				beyond = float(high[1])
		if side == "": continue
		if not is_finite(beyond):
			beyond = 1.7976931348623157e308  # saturate, never inf
		outliers.append({"id": e[2], "value": e[1], "side": side,
			"fence": fence, "beyond": beyond, "_pos": int(e[3])})
	outliers.sort_custom(func(a, b):
		var c := _compare_numeric(a.value, b.value)
		if c != 0: return c < 0
		if str(a.id) != str(b.id): return str(a.id) < str(b.id)
		return int(a._pos) < int(b._pos))
	for o in outliers:
		o.erase("_pos")
	# min/max in the cells' own type, int64-exact across
	# int/float drafts, like column_stats: the ends of the
	# exactly-sorted values.
	var num_min: Variant = values[0]
	var num_max: Variant = values[n - 1]
	base.ok = true
	base.count = n
	# Bracket keys: dot assignment creates StringName keys for
	# new fields, so C#/JSON consumers keying by String missed
	# min/max/mean/... while every other report used Strings.
	base["min"] = num_min
	base["max"] = num_max
	base["mean"] = mean
	base["stddev"] = stddev
	base["median"] = median
	base["q1"] = q1
	base["q3"] = q3
	base["iqr"] = iqr
	base["p10"] = _quantile(sorted, 0.1)
	base["p90"] = _quantile(sorted, 0.9)
	base["lower_fence"] = lower_fence
	base["upper_fence"] = upper_fence
	base.outliers = outliers
	return base

## Linear-interpolation quantile of an ascending float Array
## (p in 0..1): rank = p * (n - 1), blended between neighbours.
## Halves before adding at the extremes so opposite 1e308
## neighbours blend to a finite value instead of inf - inf.
static func _quantile(sorted: Array, p: float) -> float:
	var n := sorted.size()
	if n == 1: return float(sorted[0])
	var rank := p * float(n - 1)
	var lo := int(floor(rank))
	if lo >= n - 1: return float(sorted[n - 1])
	var frac := rank - float(lo)
	var a := float(sorted[lo])
	var b := float(sorted[lo + 1])
	if frac == 0.0 or a == b: return a
	# a + (b - a) * frac overflows when a/b are opposite
	# extremes; the weighted blend does not.
	return a * (1.0 - frac) + b * frac

## A numeric value as an exact float pair [hi, lo] with
## hi + lo == value: an int64 splits at 2^32 (hi a multiple
## of 2^32, lo in [0, 2^32), both exact floats), a float is
## [itself, 0]. Quartile/fence arithmetic in these pairs
## (double-double) keeps the low bits a plain float drops
## past 2^53.
static func _split_number(v: Variant) -> Array:
	if v is int:
		var hi_int: int = (int(v) >> 32) << 32
		return [float(hi_int), float(int(v) - hi_int)]
	return [float(v), 0.0]

## Neumaier sum of float terms as a [total, compensation]
## pair; total + compensation is the sum to double-double
## precision for the cancelling term sets above.
static func _dd_sum(terms: Array) -> Array:
	var total := 0.0
	var comp := 0.0
	for term in terms:
		var t := float(term)
		var next := total + t
		if is_finite(next):
			if absf(total) >= absf(t):
				comp += (total - next) + t
			else:
				comp += (t - next) + total
		total = next
	return [total, comp]

## _quantile over exactly-sorted stored values, as a
## double-double pair: the neighbours split exactly and
## the blend fractions for quartiles are dyadic, so
## [2^53, 2^53, 2^53, 2^53+1] has q3 = 2^53 + 0.25 here
## where the float quantile reads 2^53.
static func _quantile_exact(values: Array, p: float) -> Array:
	var n := values.size()
	if n == 1: return _split_number(values[0])
	var rank := p * float(n - 1)
	var lo := int(floor(rank))
	if lo >= n - 1: return _split_number(values[n - 1])
	var frac := rank - float(lo)
	var a: Variant = values[lo]
	var b: Variant = values[lo + 1]
	if frac == 0.0 or _compare_numeric(a, b) == 0:
		return _split_number(a)
	var sa := _split_number(a)
	var sb := _split_number(b)
	return _dd_sum([float(sa[0]) * (1.0 - frac),
		float(sa[1]) * (1.0 - frac),
		float(sb[0]) * frac, float(sb[1]) * frac])

## [sign, beyond] of a stored cell against a double-double
## fence: sign of (cell - fence) and its absolute distance,
## exact where the float forms coincide past 2^53.
static func _dd_diff(cell: Variant, fence_dd: Array) -> Array:
	var sc := _split_number(cell)
	var dd := _dd_sum([sc[0], sc[1],
		-float(fence_dd[0]), -float(fence_dd[1])])
	var diff := float(dd[0]) + float(dd[1])
	var sign := 1 if diff > 0.0 else (-1 if diff < 0.0 else 0)
	return [sign, absf(diff)]






## One row picked uniformly at random ({} on an empty table).
func pick_random(rng: RandomNumberGenerator = null) -> Dictionary:
	var dict_rows: Array = []
	for r in rows:
		if r is Dictionary: dict_rows.append(r)
	if dict_rows.is_empty(): return {}
	var at := rng.randi_range(0, dict_rows.size() - 1) if rng \
		else randi_range(0, dict_rows.size() - 1)
	return _row_dict(dict_rows[at])


## --- Curve lookup (level thresholds / stat scaling) ---
## Authored rows are curve points: a numeric key column (level,
## xp threshold, distance…) and a numeric value column (hp,
## damage…). curve_row() is the threshold read — the row with
## the greatest key <= x, so an xp total reads its level row —
## and interpolate() is the scaling read between the bracketing
## rows (linear by default; an easing name bends the fraction, or
## "catmull_rom" runs a spline through the neighbouring points)
## and clamped to the end values outside the authored range, like
## Unreal's CurveTable. sample_curve() evaluates a whole span for
## balance graphs/checks. Rows may be in any
## table order; points are sorted by key on each call
## (O(rows log rows), no cached curve to go stale). Duplicate
## keys: the last row in table order at that key wins, at the
## key and in both clamps, so a later row overrides an earlier
## point. A missing cell reads as the column default and a
## draft cell coerced ("12" keys as 12), like other readers; a
## bool is never a number. Rows whose key (or value) is not a
## finite number are left out of the curve — curve_lookup()
## names every one with its reason, so a typo'd threshold cannot
## silently move a level. Bracket order compares keys exactly,
## but the interpolation itself is float, so keys/values past
## 2^53 are not exact there.
static func _curve_number(raw: Variant, col: Dictionary,
		label: String, plan: Array = []) -> Dictionary:
	# Canonical reading, like stats: an int64
	# draft in a float column is that float, so it
	# duplicates a 2^63.0 key instead of sitting beside
	# it as a distinct point no float x can separate;
	# 5.0/"5" in an int column key as int 5. A bool is
	# never a number; an un-coercible numeric draft
	# (2.5 in an int column) keys as stored.
	if raw is bool or raw == null:
		return {"ok": false, "reason": label + " is not a number"}
	var num: Variant = _stats_number_canonical(raw, col,
		plan if not plan.is_empty() else _exact_plan(col))
	if num == null:
		if raw is float and is_nan(raw):
			return {"ok": false, "reason": label + " is NaN"}
		if raw is float and not is_finite(raw):
			return {"ok": false, "reason": label + " is infinite"}
		return {"ok": false, "reason": label + " is not a number"}
	return {"ok": true, "value": num}

## x reads as a float-capable number whatever the key column's
## type (x between int keys is the normal case); a numeric
## string is accepted, a bool/null/other is not. NaN is refused;
## +-inf is a real position — past every key / before every key.
static func _curve_x(x: Variant) -> Dictionary:
	if x is int:
		return {"ok": true, "value": x}
	if x is float:
		if is_nan(x):
			return {"ok": false, "error": "x is NaN"}
		return {"ok": true, "value": x}
	if x is String or x is StringName:
		var c := coerce(x, {"name": "x", "type": "float",
			"options": []})
		if c.ok:
			return {"ok": true, "value": c.value}
	return {"ok": false, "error": "x is not a number"}

## --- Curve easing/evaluation (datum_curve.gd) --------------
## Easing names, easing remap, Catmull-Rom and sorted-point
## evaluation live in DatumCurve; DatumTable delegates to it.
static func curve_easing_name(easing: Variant) -> String:
	return DatumCurve.curve_easing_name(easing)

static func _curve_easing_error(easing: Variant) -> String:
	return DatumCurve._curve_easing_error(easing)

static func _curve_ease(easing: String, t: float) -> float:
	return DatumCurve._curve_ease(easing, t)

static func _curve_catmull_value(points: Array, li: int,
		t: float) -> float:
	return DatumCurve._curve_catmull_value(points, li, t)

static func _curve_evaluate(points: Array, has_value: bool,
		xv: Variant, easing: String) -> Dictionary:
	return DatumCurve._curve_evaluate(points, has_value, xv, easing)

static func _curve_lower_index(points: Array, x: Variant) -> int:
	return DatumCurve._curve_lower_index(points, x)

static func _curve_point_view(p: Dictionary) -> Dictionary:
	return DatumCurve._curve_point_view(p)


## Sorted usable points for a curve read: {ok, error,
## points: [{id, key, value, _row, _order}] by key then table
## order, excluded: [{id, reason}]}. value_column "" is a
## bracket-only read (points carry value null; value cells are
## not judged).
func _curve_points(key_column: String,
		value_column: String) -> Dictionary:
	# Live schema, read-only below: get_column deep-copied
	# the column (options/fields/default) on every read.
	var kcol := _live_column(key_column)
	if kcol.is_empty() and key_column == "id":
		kcol = {"name": "id", "type": "string",
			"required": true, "options": [], "default": ""}
	if kcol.is_empty():
		return {"ok": false, "points": [], "excluded": [],
			"error": "No such column: " + key_column}
	if _name_text(kcol.get("type", "")) not in ["int", "float"]:
		return {"ok": false, "points": [], "excluded": [],
			"error": "Key column %s is not numeric (int/float)"
				% key_column}
	var vcol: Dictionary = {}
	if value_column != "":
		vcol = get_column(value_column)
		if vcol.is_empty() and value_column == "id":
			vcol = {"name": "id", "type": "string",
				"required": true, "options": [],
				"default": ""}
		if vcol.is_empty():
			return {"ok": false, "points": [], "excluded": [],
				"error": "No such column: " + value_column}
		if _name_text(vcol.get("type", "")) not in ["int", "float"]:
			return {"ok": false, "points": [], "excluded": [],
				"error": "Value column %s is not numeric (int/float)"
					% value_column}
	var kdefault = _default_view(kcol)
	var vdefault = _default_view(vcol) if not vcol.is_empty() else null
	var kplan := _exact_plan(kcol)
	var vplan := _exact_plan(vcol) if not vcol.is_empty() else []
	var kkind := int(kplan[0])
	var vkind := int(vplan[0]) if not vplan.is_empty() else 0
	var points: Array = []
	var excluded: Array = []
	var all_int_keys := true
	var all_float_keys := true
	var missing := []  # sentinel: stored null is not missing
	for i in rows.size():
		var r = rows[i]
		if not (r is Dictionary):
			excluded.append({"id": "", "reason": "not a row"})
			continue
		var rid_raw = r.get("id", "")
		var rid: String = rid_raw if rid_raw is String \
			else _name_text(rid_raw)
		# As elsewhere: a corrupt values object is not a
		# missing cell — reading it as the defaults invented a
		# curve point at the default key/value. No values key
		# at all still reads the defaults.
		var vals = r.get("values", missing)
		if not (vals is Dictionary) \
				and not is_same(vals, missing):
			excluded.append({"id": rid,
				"reason": "values is not an object"})
			continue
		var kraw: Variant = (vals as Dictionary).get(
			key_column, missing) if vals is Dictionary else missing
		if is_same(kraw, missing): kraw = kdefault
		# Typed cells are their own canonical number, exactly
		# as _curve_number/_stats_number_canonical read them;
		# routing every cell through a result Dictionary made
		# one read over a big curve cost hundreds of ms, so a
		# per-entity sampling loop was quadratic. Drafts and
		# corrupt cells keep the full path and its reasons.
		var kval: Variant
		if kkind == 2 and kraw is int:
			kval = kraw
		elif kkind == 3 and kraw is float and is_finite(kraw):
			kval = kraw
		elif kkind == 3 and kraw is int:
			kval = float(kraw)
		else:
			var k := _curve_number(kraw, kcol, "key", kplan)
			if not k.ok:
				excluded.append({"id": rid, "reason": k.reason})
				continue
			kval = k.value
		var value: Variant = null
		if not vcol.is_empty():
			var vraw: Variant = (vals as Dictionary).get(
				value_column, missing) \
				if vals is Dictionary else missing
			if is_same(vraw, missing): vraw = vdefault
			if vkind == 2 and vraw is int:
				value = vraw
			elif vkind == 3 and vraw is float \
					and is_finite(vraw):
				value = vraw
			elif vkind == 3 and vraw is int:
				value = float(vraw)
			else:
				var v := _curve_number(vraw, vcol, "value", vplan)
				if not v.ok:
					excluded.append({"id": rid,
						"reason": v.reason})
					continue
				value = v.value
		if kval is int: all_float_keys = false
		else: all_int_keys = false
		points.append({"id": rid, "key": kval, "value": value,
			"_row": r, "_order": i})
	if points.is_empty():
		return {"ok": false, "points": [], "excluded": excluded,
			"error": ("No usable curve points for key column %s"
				% key_column) + ("" if value_column == ""
				else " and value column %s" % value_column)}
	if all_int_keys or all_float_keys:
		# Homogeneous keys sort by a native key Array, table
		# order breaking ties (duplicate keys keep authored
		# order for the collapse below). Mixed int/float keys
		# keep the exact comparator: native Array comparison
		# does not order an int64 past 2^53 against a float
		# the way _compare_numeric does.
		var decorated: Array = []
		for p in points:
			decorated.append([[p.key, p._order], p])
		decorated.sort()
		points.clear()
		for entry in decorated:
			points.append(entry[1])
	else:
		points.sort_custom(func(a, b):
			var c := _compare_numeric(a.key, b.key)
			if c != 0:
				return c < 0
			return int(a._order) < int(b._order))
	# Collapse duplicate keys to their winning (last) point:
	# keeping the shadowed point made a read approaching the
	# key from below interpolate toward it (and curve_lookup
	# name it as upper), then jump to the winner at the key.
	var uniq: Array = []
	for p in points:
		if not uniq.is_empty() and _compare_numeric(
				uniq[-1].key, p.key) == 0:
			# The shadowed point contributes nothing; name it in
			# excluded like every other non-contributing row, or
			# a typo'd duplicate key silently leaves the curve.
			excluded.append({"id": uniq[-1].id,
				"reason": "duplicate key %s; superseded by row %s (last row wins)"
					% [_bounded_text(p.key), p.id]})
			uniq[-1] = p
		else:
			uniq.append(p)
	return {"ok": true, "error": "", "points": uniq,
		"authored": points.size(), "excluded": excluded}

## Full curve read: {ok, error, key_column, value_column, x,
## easing, t, eased_t, value, clamped: "" | "low" | "high",
## lower: {id, key, value} | {}, upper: {id, key, value} | {},
## excluded: [{id, reason}]}. value is the interpolated float
## (null when value_column is "" — a bracket-only read, where
## t/eased_t still report the position). easing is the canonical
## name read (curve_easing_name; an unknown name is refused, not
## silently linear), t the raw fraction between the bracketing
## keys and eased_t that fraction through the easing (t itself
## for catmull_rom, which bends the value instead; both null
## when the read fails). lower is the greatest key <= x and
## upper the smallest key > x; below the smallest key lower is
## {} and value clamps to that key's winning point (upper names
## it), above the largest upper is {} and value clamps to lower.
## At an exact key, value is that key's winning point and
## clamped is "".
func curve_lookup(key_column: String, value_column: String,
		x: Variant, easing: Variant = "linear") -> Dictionary:
	var base := {"ok": false, "error": "",
		"key_column": key_column, "value_column": value_column,
		"x": x, "easing": curve_easing_name(easing),
		"t": null, "eased_t": null, "value": null, "clamped": "",
		"lower": {}, "upper": {}, "excluded": []}
	var px := _curve_x(x)
	if not px.ok:
		base.error = px.error
		return base
	base.x = px.value
	if base.easing == "":
		base.error = _curve_easing_error(easing)
		return base
	var res := _curve_points(key_column, value_column)
	base.excluded = res.excluded
	if not res.ok:
		base.error = res.error
		return base
	var ev := _curve_evaluate(res.points, value_column != "",
		px.value, base.easing)
	base.ok = true
	base.value = ev.value
	base.clamped = ev.clamped
	base.t = ev.t
	base.eased_t = ev.eased_t
	base.lower = _curve_point_view(ev.lower)
	base.upper = _curve_point_view(ev.upper)
	return base

## Threshold read: a copy of the row with the greatest key
## <= x ({} when x is below the smallest key — that level is
## not reached yet — or the column is missing/not numeric, x
## is not a number/NaN, or no row has a usable key;
## curve_lookup() says which). Unlike interpolate() this never
## clamps up to the first row.
## var level = levels.curve_row("xp_needed", player_xp)
func curve_row(key_column: String, x: Variant) -> Dictionary:
	var px := _curve_x(x)
	if not px.ok:
		return {}
	var res := _curve_points(key_column, "")
	if not res.ok:
		return {}
	var li := _curve_lower_index(res.points, px.value)
	if li < 0:
		return {}
	return _row_dict(res.points[li]["_row"])

## Scaling read: value_column interpolated at key column
## position x, clamped to the end values outside the authored
## range. easing bends the fraction between the bracketing rows
## ("ease_out" front-loads the gain, "step" holds the lower
## value until the next key, "smoothstep" eases both ends;
## CURVE_EASINGS lists them, curve_easing_name the aliases), or
## "catmull_rom" runs a spline through the neighbouring points
## (it can overshoot a plateau — the authored shape, unclamped).
## Always a float on success, int columns included; fallback
## when either column is missing/not numeric (value_column ""
## included), x is not a number/NaN, the easing is unknown, or
## no row has a usable key/value pair — curve_lookup() says
## which, and names the rows left out.
## var hp = levels.interpolate("level", "hp", 7.5, 100.0)
## var hp2 = levels.interpolate("level", "hp", 7.5, 100.0, "ease_out")
func interpolate(key_column: String, value_column: String,
		x: Variant, fallback: Variant = null,
		easing: Variant = "linear") -> Variant:
	if value_column == "":
		return fallback
	var res := curve_lookup(key_column, value_column, x, easing)
	return res.value if res.ok else fallback

## Evaluate the curve across a span, for balance graphs and
## checks: {ok, error, key_column, value_column, easing, from,
## to, samples: [{x, value}], excluded: [{id, reason}]} with
## `steps` evenly spaced samples from from_x to to_x inclusive
## (both ends exact; from_x > to_x samples descending, equal
## ends repeat one position). Samples clamp/ease exactly like
## interpolate(), so a span wider than the authored keys shows
## the flat ends. steps must be a whole number in 2..10000
## and both ends finite numbers; steps and the ends coerce
## exactly like curve_lookup()'s x (a numeric string such
## as "50", "17.0" or "1e2" reads as that number, a bool /
## null / NaN / non-whole steps refuses);
## anything else, a missing/non-numeric column (value_column ""
## included), an unknown easing or no usable point is refused
## by name with samples []. Points are sorted once, not per
## sample.
## var graph = levels.sample_curve("level", "hp", 1, 50, 50, "smoothstep")
func sample_curve(key_column: String, value_column: String,
		from_x: Variant, to_x: Variant, steps: Variant = 17,
		easing: Variant = "linear") -> Dictionary:
	var base := {"ok": false, "error": "",
		"key_column": key_column, "value_column": value_column,
		"easing": curve_easing_name(easing), "from": from_x,
		"to": to_x, "samples": [], "excluded": []}
	if base.easing == "":
		base.error = _curve_easing_error(easing)
		return base
	# steps coerce like curve_lookup's x (_curve_x): "50" / "17.0" / "1e2"
	# read as that whole number, where only int / integral float would
	# otherwise pass and a numeric string would refuse while the span ends
	# (also _curve_x) accept one. Bool/null/NaN/non-whole still refuse below
	# by name.
	var n := 0
	var ps := _curve_x(steps)
	if ps.ok:
		if ps.value is int:
			n = ps.value
		elif ps.value is float and is_finite(ps.value) \
				and ps.value == floorf(ps.value) \
				and absf(ps.value) < 9007199254740992.0:
			n = int(ps.value)
	if n < 2 or n > 10000:
		base.error = "steps must be a whole number in 2..10000"
		return base
	var ends: Array = []
	for pair in [[from_x, "from"], [to_x, "to"]]:
		var pe := _curve_x(pair[0])
		if not pe.ok:
			base.error = str(pair[1]) + pe.error.substr(1)
			return base
		if pe.value is float and not is_finite(pe.value):
			base.error = str(pair[1]) + " is infinite"
			return base
		ends.append(float(pe.value))
	base.from = ends[0]
	base.to = ends[1]
	if value_column == "":
		base.error = "sample_curve needs a value column"
		return base
	var res := _curve_points(key_column, value_column)
	base.excluded = res.excluded
	if not res.ok:
		base.error = res.error
		return base
	var samples: Array = []
	for i in n:
		# Weighted-sum position like the lerp: to - from
		# overflows for a -1e308..1e308 span. Ends are exact.
		var u := float(i) / float(n - 1)
		var sx: float
		if i == 0: sx = ends[0]
		elif i == n - 1: sx = ends[1]
		else: sx = ends[0] * (1.0 - u) + ends[1] * u
		var ev := _curve_evaluate(res.points, true, sx,
			base.easing)
		samples.append({"x": sx, "value": ev.value})
	base.ok = true
	base.samples = samples
	return base

## Enum option index / bool side for group ordering; draft values
## outside the options rank after every declared group.
static func _group_rank(gcol: Dictionary, rep: Variant) -> int:
	match _name_text(gcol.get("type", "")):
		"enum":
			var opts = gcol.get("options", [])
			if opts is Array and (rep is String or rep is StringName):
				var at := (opts as Array).find(str(rep))
				if at >= 0: return at
			return 1000000
		"bool":
			return int(rep) if rep is bool else 1000000
	return 0

## Exact sum of int values as [fits_int64, value], sign-
## magnitude base-2^32 limbs (the DatumQuery aggregate sum):
## a running int64 sum overflows mid-stream on values
## whose true total fits (max + max + min), and the float
## sum rounds max + min to 0.0 instead of -1.
static func _exact_int_sum(values: Array) -> Array:
	var sign := 0
	var mag: Array = []
	for value in values:
		if not (value is int) or int(value) == 0:
			continue
		var v: int = value
		var vsign := 1 if v > 0 else -1
		var lo := v & 0xFFFFFFFF
		var hi := (v >> 32) & 0xFFFFFFFF
		var vmag: Array
		if v > 0:
			vmag = [lo, hi]
		else:
			vmag = [(4294967296 - lo) % 4294967296,
				4294967295 - hi + (1 if lo == 0 else 0)]
		while vmag.size() > 1 and int(vmag[vmag.size() - 1]) == 0:
			vmag.remove_at(vmag.size() - 1)
		if sign == 0:
			sign = vsign
			mag = vmag
			continue
		if sign == vsign:
			var carry := 0
			for i in maxi(mag.size(), vmag.size()):
				while mag.size() <= i:
					mag.append(0)
				var limb := int(mag[i]) + carry \
					+ (int(vmag[i]) if i < vmag.size() else 0)
				mag[i] = limb % 4294967296
				carry = limb / 4294967296
			if carry > 0:
				mag.append(carry)
		else:
			var cmp := 0
			if mag.size() != vmag.size():
				cmp = 1 if mag.size() > vmag.size() else -1
			else:
				for i in range(mag.size() - 1, -1, -1):
					if int(mag[i]) != int(vmag[i]):
						cmp = 1 if int(mag[i]) > int(vmag[i]) else -1
						break
			if cmp == 0:
				sign = 0
				mag = []
				continue
			var big: Array = mag if cmp > 0 else vmag
			var small: Array = vmag if cmp > 0 else mag
			if cmp < 0:
				sign = vsign
			var borrow := 0
			var out: Array = []
			for i in big.size():
				var limb := int(big[i]) - borrow \
					- (int(small[i]) if i < small.size() else 0)
				if limb < 0:
					limb += 4294967296
					borrow = 1
				else:
					borrow = 0
				out.append(limb)
			while out.size() > 1 and int(out[out.size() - 1]) == 0:
				out.remove_at(out.size() - 1)
			mag = out
	if sign == 0:
		return [true, 0]
	if mag.size() > 2:
		return [false, 0]
	var mlo := int(mag[0])
	var mhi := int(mag[1]) if mag.size() > 1 else 0
	if mhi > 2147483648 or (mhi == 2147483648
			and (sign > 0 or mlo != 0)):
		return [false, 0]
	if mhi == 2147483648:
		return [true, -9223372036854775807 - 1]
	return [true, sign * (mhi * 4294967296 + mlo)]

## Exact integer part plus a compensated float remainder,
## as one float: the int64 splits into hi/lo floats that
## are both exact (hi a multiple of 2^32, lo in [0, 2^32)),
## so a Neumaier sum of the four terms keeps the low bits
## float(exact_int) alone would round away when the float
## remainder cancels most of it ([2^53+1, -2^53, 0.5] is
## 1.5, not 0.5). May return inf when the remainder itself
## overflowed; callers fall back to their scaled sum then.
static func _sum_exact_and_float(exact_int: int,
		float_sum: float, float_comp: float) -> float:
	var hi_int := (exact_int >> 32) << 32
	var terms := [float(hi_int), float(exact_int - hi_int),
		float_sum, float_comp]
	var total := 0.0
	var comp := 0.0
	for term in terms:
		var next: float = total + float(term)
		if is_finite(next):
			if absf(total) >= absf(term):
				comp += (total - next) + term
			else:
				comp += (term - next) + total
		total = next
	if is_finite(total) and is_finite(comp):
		total += comp
	return total

## Numeric summary of one group's values; {} when empty, like
## column_stats. Median sorts a copy with the int64-exact
## comparator; the integer part of the sum (ints and
## integral floats) is exact when it fits int64, other sums
## rescale on overflow exactly as column_stats does
## (saturate at DBL_MAX + flag, never inf).
static func _group_numeric(values: Array,
		presorted: bool = false) -> Dictionary:
	if values.is_empty(): return {}
	# presorted: caller already sorted exactly as below
	# (numeric_distribution); the array is only read here.
	var sorted: Array = values if presorted else values.duplicate()
	# Homogeneous int/float values sort natively and exactly;
	# a GDScript comparator over every value was most of
	# group_stats on a 10k table. Mixed int/float keeps the
	# int64-exact comparator (native compare rounds past 2^53).
	var homogeneous := true
	var first_is_int: bool = values[0] is int
	for v in values:
		if (v is int) != first_is_int:
			homogeneous = false
			break
	if not presorted:
		if homogeneous:
			sorted.sort()
		else:
			sorted.sort_custom(
				func(a, b): return _compare_numeric(a, b) < 0)
	var n := sorted.size()
	var median: float
	if n % 2 == 1:
		median = float(sorted[n / 2])
	elif sorted[n / 2 - 1] is int and sorted[n / 2] is int:
		# Exact halves: float(max)/2 + float(min)/2 read
		# median 0.0 for a true -0.5. The halved ints sum
		# inside int64; remainders carry the .5.
		var a: int = sorted[n / 2 - 1]
		var b: int = sorted[n / 2]
		median = float(a / 2 + b / 2) \
			+ float(a % 2 + b % 2) / 2.0
	else:
		# Halve before adding: 1e308 + 1e308 is inf, its median
		# is not.
		median = float(sorted[n / 2 - 1]) / 2.0 \
			+ float(sorted[n / 2]) / 2.0
	# Compensated sum (see column_stats): [1e16, 1, -1e16]
	# summed to 0 plain, 1 compensated. Beside it, the
	# integer part (ints and integral floats in int64
	# range) sums exactly and only the non-integral float
	# remainder rides as float: float(int64) rounds past
	# 2^53, so the compensated sum alone read
	# [max, min, 1.0] as 1.0 (true 0) and [max, min, 0.5]
	# as +0.5 (true -0.5) — compensation cannot recover
	# bits the int->float conversion already dropped.
	var sum := 0.0
	var comp := 0.0
	var float_sum := 0.0
	var float_comp := 0.0
	var has_float_terms := false
	var any_float := false
	var running := 0
	var overflowed := false
	for v in values:
		var term := float(v)
		var next := sum + term
		if is_finite(next):
			if absf(sum) >= absf(term):
				comp += (sum - next) + term
			else:
				comp += (term - next) + sum
		sum = next
		var exact_add: Variant = null
		if v is int:
			exact_add = v
		else:
			any_float = true
			if term == floor(term) \
					and term >= -9223372036854775808.0 \
					and term < 9223372036854775808.0:
				exact_add = int(term)
			else:
				has_float_terms = true
				var fnext := float_sum + term
				if is_finite(fnext):
					if absf(float_sum) >= absf(term):
						float_comp += (float_sum - fnext) + term
					else:
						float_comp += (term - fnext) + float_sum
				float_sum = fnext
		if exact_add != null and not overflowed:
			var add: int = exact_add
			if (add > 0 and running > 9223372036854775807 - add) \
					or (add < 0 and running
					< -9223372036854775807 - 1 - add):
				overflowed = true
			else:
				running += add
	if is_finite(sum) and is_finite(comp):
		sum += comp
	var average := sum / float(n)
	var sum_overflow := false
	# Exact integer part when it fits int64, like
	# column_stats (the float sum read max + min as 0.0);
	# the limb sum only when the running sum overflows
	# mid-stream yet may cancel back.
	var exact_sum: Variant = null
	if not overflowed:
		exact_sum = running
	else:
		var int_values: Array = []
		for v in values:
			if v is int:
				int_values.append(v)
			elif float(v) == floor(float(v)) \
					and float(v) >= -9223372036854775808.0 \
					and float(v) < 9223372036854775808.0:
				int_values.append(int(v))
		var exact := _exact_int_sum(int_values)
		if bool(exact[0]):
			exact_sum = int(exact[1])
	var sum_value: Variant = sum
	var use_exact := false
	if exact_sum != null:
		var exact_total := _sum_exact_and_float(int(exact_sum),
			float_sum, float_comp) if has_float_terms \
			else float(exact_sum)
		if is_finite(exact_total):
			use_exact = true
			average = exact_total / float(n)
			# All-int keeps the exact int sum; any float
			# cell keeps the sum float, as before.
			sum_value = exact_total if any_float else exact_sum
	if use_exact:
		pass
	elif not is_finite(sum):
		var scale := maxf(absf(float(sorted[0])),
			absf(float(sorted[n - 1])))
		var scaled := 0.0
		var scaled_comp := 0.0
		for v in values:
			var sterm := float(v) / scale
			var snext := scaled + sterm
			if absf(scaled) >= absf(sterm):
				scaled_comp += (scaled - snext) + sterm
			else:
				scaled_comp += (sterm - snext) + scaled
			scaled = snext
		scaled += scaled_comp
		average = scaled / float(n) * scale
		sum = scaled * scale
		if not is_finite(sum):
			sum_overflow = true
			sum = 1.7976931348623157e308 if scaled > 0.0 \
				else -1.7976931348623157e308
		sum_value = sum
	return {"count": n, "min": sorted[0], "max": sorted[n - 1],
		"sum": sum_value,
		"average": average, "median": median,
		"sum_overflow": sum_overflow}

static func _float_text(v: float) -> String:
	return DatumText._float_text(v)

static func _text_state() -> Dictionary:
	return DatumText._text_state()

static func _text_gate(state: Dictionary, v: Variant) -> bool:
	return DatumText._text_gate(state, v)

static func value_to_text(v: Variant) -> String:
	return DatumText.value_to_text(v)

static func _value_to_text(v: Variant, budget: Dictionary) -> String:
	return DatumText._value_to_text(v, budget)

## First line of a schema-carrying CSV: "#datum-schema:v1:" plus
## compact JSON {table_name, columns} in the same encoding as
## to_json, so required/min/max/pattern/default/unique/
## unique_rows/… survive a CSV round-trip (the header row
## alone only carries name:type).
## Spreadsheets show it as a junk first row — delete it there, or
## export with include_schema=false; from_csv then imports from the
## header alone, exactly as before. If the header row was edited so
## it no longer matches the schema line, the header wins and the
## mismatch is reported instead of silently applying stale rules.
const CSV_SCHEMA_PREFIX := "#datum-schema:v1:"

## --- File IO helpers (datum_io.gd) ------------------------
## Import-byte decoding and atomic writes live in DatumIO;
## DatumTable delegates to it.
static func decode_import_bytes(bytes: PackedByteArray) -> Dictionary:
	return DatumIO.decode_import_bytes(bytes)

static func _decode_utf16(bytes: PackedByteArray,
		big_endian: bool) -> Dictionary:
	return DatumIO._decode_utf16(bytes, big_endian)

static func _decode_utf32(bytes: PackedByteArray,
		big_endian: bool) -> Dictionary:
	return DatumIO._decode_utf32(bytes, big_endian)

static func _is_valid_utf8(bytes: PackedByteArray) -> bool:
	return DatumIO._is_valid_utf8(bytes)

static func _decode_windows_1252(bytes: PackedByteArray) -> String:
	return DatumIO._decode_windows_1252(bytes)

static func _atomic_temp_path(path: String,
		keep_extension: bool) -> String:
	return DatumIO._atomic_temp_path(path, keep_extension)

static func _atomic_dest_state(path: String) -> int:
	return DatumIO._atomic_dest_state(path)

static func _write_text_atomic(path: String, text: String) -> Error:
	return DatumIO._write_text_atomic(path, text)

static func _write_bytes_atomic(path: String,
		bytes: PackedByteArray) -> Error:
	return DatumIO._write_bytes_atomic(path, bytes)

## "" when this table can be written as .tres/.res, else why
## not. The full plain-data guard save_table_file uses, for
## every door: Datum.save_table and the editor save
## (both through _save_resource_atomic) judged only cycles /
## depth, so a leading U+FEFF cell saved under success and
## reloaded stripped, and a Callable in editor_meta saved
## as null. table_name rides too (a BOM name stripped).
func _tres_save_issue(ext: String = "tres") -> String:
	var depth_limit := 100 if ext == "tres" else 128
	for pair in [["table_name", table_name],
			["columns", columns],
			["editor_meta", editor_meta]]:
		var issue := _plain_data_issue(pair[1],
				str(pair[0]), [], 0, depth_limit)
		if issue != "":
			return issue
	if ext == "tres":
		# The text saver writes a subnormal double as
		# 0.0: the cell/meta value flushed to zero on
		# reload under a successful save (.res and
		# .datum keep it exact, CSV/JSON/XLSX spell it
		# as hex text). Refuse by name, like the BOM
		# strip above; -0.0 keeps saving (its sign loss
		# is the documented .tres limitation).
		for pair in [["columns", columns], ["rows", rows],
				["editor_meta", editor_meta]]:
			var sub := _subnormal_issue(pair[1], str(pair[0]))
			if sub != "":
				return sub
	return ""

## First subnormal float under value as a named refusal,
## "" when none. Plain data only (the caller judged it):
## no cycles, depth already bounded by the plain guard.
static func _subnormal_issue(value: Variant,
		path: String) -> String:
	if value is float:
		var f := float(value)
		# Exponent bits, not a decimal literal: the
		# compiler flushes a subnormal-band literal
		# (2.2250738585072014e-308) to 0.0 itself.
		var bytes := PackedByteArray()
		bytes.resize(8)
		bytes.encode_double(0, f)
		var bits: int = bytes.decode_u64(0)
		if f != 0.0 and int((bits >> 52) & 0x7ff) == 0:
			return "%s is a subnormal float (%s), which .tres saving would flush to 0.0; save as .res or .datum to keep it exact" % [path, _float_text(f)]
		return ""
	if value is PackedFloat64Array \
			or value is PackedFloat32Array:
		for i in value.size():
			var issue := _subnormal_issue(
				float(value[i]), "%s[%d]" % [path, i])
			if issue != "":
				return issue
		return ""
	if value is Dictionary:
		for k in value:
			var k_issue := _subnormal_issue(k, path + " key")
			if k_issue != "":
				return k_issue
			var child := path + "." + str(k) \
				if k is String or k is StringName \
				else path + "[" + _bounded_text(k) + "]"
			var issue := _subnormal_issue(value[k], child)
			if issue != "":
				return issue
	elif value is Array:
		for i in (value as Array).size():
			var issue := _subnormal_issue(
				value[i], "%s[%d]" % [path, i])
			if issue != "":
				return issue
	return ""

static func _save_resource_atomic(res: Resource,
		path: String) -> Error:
	# Never save over a file whose stored fields refused to
	# load (wrong-typed rows/columns/...): the in-memory
	# table is missing that data, so writing it would
	# destroy the file's contents. Fix the field (assign a
	# correctly-typed value) or fix the file first.
	if res is DatumTable:
		var tres_issue := (res as DatumTable)._tres_save_issue(
			path.get_extension().to_lower())
		if tres_issue != "":
			push_warning("Datum: refusing to save %s — %s"
				% [path, tres_issue])
			return ERR_INVALID_DATA
		# Also judge the destination file itself: the editor
		# loads with plain load(), so nothing may have
		# recorded the refusal on this table yet.
		var pending: Array = res.load_type_issues()
		var raw := _tres_raw_field_issues(path)
		for field in raw:
			if res._field_at_default(str(field)) \
					and not pending.has(raw[field]):
				pending.append(raw[field])
		if not pending.is_empty():
			push_warning("Datum: refusing to save %s — %s"
				% [path, str(pending[0])])
			return ERR_INVALID_DATA
	return DatumIO._save_resource_atomic(res, path)

static func _save_translation_atomic(tr: Translation,
		path: String) -> Error:
	return DatumIO._save_translation_atomic(tr, path)

## Resolve an export column selection: null = every column (the
## pre-1.0 behaviour), an Array of column names = exactly
## those, in selection order ([] exports ids only). "id" is
## always exported first and must not be listed; unknown,
## duplicate and non-string entries are refused by name.
## {ok, error, indices, names}: indices into `columns` (first
## definition of a name, like get_column), names aligned.
func _export_selection(p_columns: Variant) -> Dictionary:
	var indices: Array = []
	var names: Array = []
	if p_columns == null:
		for i in columns.size():
			indices.append(i)
			if columns[i] is Dictionary:
				names.append(_name_text(columns[i].get("name", "")))
		return {"ok": true, "error": "", "indices": indices,
			"names": names}
	if not (p_columns is Array):
		return {"ok": false, "indices": [], "names": [],
			"error": "Export columns must be an array of column names: " \
				+ _bounded_text(p_columns)}
	var seen := {}
	# Name -> first index once: scanning columns per
	# selected name made a wide reversed selection
	# quadratic (512 columns: ~280 ms shared VM).
	var first_index := {}
	for i in columns.size():
		if columns[i] is Dictionary:
			var existing := _name_text(columns[i].get("name", ""))
			if not first_index.has(existing):
				first_index[existing] = i
	for entry in p_columns:
		if not (entry is String or entry is StringName):
			return {"ok": false, "indices": [], "names": [],
				"error": "Export column is not a string: " \
					+ _bounded_text(entry)}
		var cname := str(entry)
		if DatumText._identity_key(cname) == "id":
			return {"ok": false, "indices": [], "names": [],
				"error": "Export column 'id' is always exported; do not list it"}
		if seen.has(cname):
			return {"ok": false, "indices": [], "names": [],
				"error": "Duplicate export column: " + cname}
		seen[cname] = true
		var found := int(first_index.get(cname, -1))
		if found < 0:
			return {"ok": false, "indices": [], "names": [],
				"error": "No such column: " + cname}
		indices.append(found)
		names.append(cname)
	return {"ok": true, "error": "", "indices": indices,
		"names": names}

## The CSV cell text for one value: value_to_text, except a
## random_range cell writes its canonical "min..max" form (a
## draft Vector2/text cell canonicalizes the same way). The
## export report simulates exactly this text reading back.
## Warning text when exported CSV cell text would read as a
## spreadsheet formula in Excel/Sheets ("=2+5+cmd|...", "-2+3",
## a tab then "@SUM(1+1)"), "" when it would not. A plain
## negative number ("-5") and ordinary prose ("- hello") do
## not warn. The export report names these; the text itself
## is exported unchanged so Datum round-trips stay exact.
static func _csv_formula_issue(text: String, where: String) -> String:
	# Index past the leading whitespace instead of copying
	# the cell: the export report asks this of every CSV
	# cell, and a huge text cell paid two full copies
	# (lstrip + substr) to judge its first two characters.
	# Every whitespace spelling counts, not just space/tab/
	# CR: a quoted cell starting "\n=2+5", VT/FF or a
	# Unicode space (NBSP, em space) before "=" slipped
	# the warning, and spreadsheet readers trim those too.
	var at := 0
	while at < text.length():
		var code := text.unicode_at(at)
		if code in [9, 10, 11, 12, 13, 32, 0xA0, 0x1680,
				0x2028, 0x2029, 0x202F, 0x205F, 0x3000,
				0xFEFF] \
				or (code >= 0x2000 and code <= 0x200A):
			at += 1
		else:
			break
	if at >= text.length(): return ""
	var first := text[at]
	var formula := first in ["=", "@"]
	if not formula and first in ["+", "-"] \
			and text.length() - at > 1:
		var second := text[at + 1]
		if second == "(":
			formula = true
		elif second.is_valid_int() or second == ".":
			# Scan the numeric literal after the sign and
			# judge what follows it: an operator there is
			# a formula (-5-3, -.5/2), anything else is
			# text. Searching the whole cell for an
			# operator anywhere flagged every all-negative
			# random_range ("-5.0..-1.0"), vector
			# ("-1.0,-2.0") and exponent ("-1e-5") cell —
			# and paid eight full scans of a huge cell.
			var j := at + 1
			var seen_dot := false
			var seen_digit := false
			while j < text.length():
				var ch := text[j]
				if ch.is_valid_int():
					seen_digit = true
				elif ch == "." and not seen_dot:
					seen_dot = true
				else:
					break
				j += 1
			if seen_digit and j < text.length() \
					and text[j] in ["e", "E"]:
				# Exponent belongs to the number when
				# digits follow its optional sign.
				var k := j + 1
				if k < text.length() and text[k] in ["+", "-"]:
					k += 1
				if k < text.length() and text[k].is_valid_int():
					j = k
					while j < text.length() \
							and text[j].is_valid_int():
						j += 1
			while j < text.length() and text[j] in [" ", "\t"]:
				j += 1
			formula = seen_digit and j < text.length() \
				and text[j] in ["+", "-", "*", "/", "^",
					"(", "|", "!", "&", "<", ">", "="]
		if not formula and second.is_valid_identifier() \
				and not second.is_valid_int():
			# +SUM(A1) / -A1 are formulas too (the legacy
			# Lotus spelling Excel and Sheets still execute);
			# they slipped the warning because only a digit
			# or "(" after the sign counted. A letter run
			# followed by "(" (a call) or a digit (a cell
			# reference) is the formula shape; "+hello"
			# stays quiet.
			var j := at + 1
			while j < text.length() \
					and text[j].is_valid_identifier() \
					and not text[j].is_valid_int():
				j += 1
			formula = j < text.length() \
				and (text[j] == "(" or text[j].is_valid_int())
	if not formula: return ""
	return "%s: cell text %s looks like a spreadsheet formula; Excel/Sheets may execute it on open (prefix or quote it if that is not intended)" % [where, _bounded_text(text)]

static func _csv_cell_text(v: Variant, col: Dictionary,
		plan: Array = []) -> String:
	var text := _csv_cell_text_raw(v, col, plan)
	# A string cell that spells Excel's apostrophe text
	# marker ("'0123") is data here, not a marker: export
	# doubles the apostrophe ("''0123", Excel's own spelling
	# of a literal leading apostrophe) so re-import — and a
	# merge back — keeps the value instead of stripping it
	# under a clean export report.
	if _name_text(col.get("type", "")) == "string":
		return _csv_escape_apostrophe(text)
	return text

static func _csv_cell_text_raw(v: Variant, col: Dictionary,
		plan: Array = []) -> String:
	if _name_text(col.get("type", "")) == "random_range":
		var formatted := format_random_range(v)
		if formatted != "": return formatted
	# A clean draft exports as the value it means, like
	# JSON import reads it back: raw text for 5.0 in an
	# int column ("5.0") re-imports as a refusal and the
	# cell fell to the default, while every reader (and
	# JSON) saw int 5. Exact typed cells skip coerce via
	# the plan (callers pass theirs; computed once here
	# otherwise). An un-coercible draft keeps its raw
	# text so the export report/issues still name it.
	var use_plan: Array = plan if not plan.is_empty() \
		else _exact_plan(col)
	var kind := int(use_plan[0])
	if kind == 3 and v is int:
		return value_to_text(float(v))
	if _exact_kind_value(v, kind, use_plan[1], use_plan[2]):
		return value_to_text(v)
	if v is String:
		# Exported text is the draft itself, so import
		# coerces exactly what the draft means (or refuses
		# it, named) — canonicalizing here only re-parsed
		# every string draft on export.
		return v
	if v is StringName:
		return str(v)
	var res := coerce(v, col)
	return value_to_text(res.value) if res.ok else value_to_text(v)

## CSV text. p_columns selects the exported columns (see
## _export_selection: null = all, [] = ids only); an invalid
## selection returns "" — use to_csv_report for the named error.
func to_csv(include_schema: bool = true,
		p_columns: Variant = null) -> String:
	var sel := _export_selection(p_columns)
	if not sel.ok: return ""
	var lines := []
	if include_schema:
		var schema := {"table_name": table_name,
			"columns": _schema_columns(sel.indices)}
		if not editor_meta.is_empty():
			schema["editor_meta"] = _json_value(editor_meta)
		lines.append(CSV_SCHEMA_PREFIX + DatumText.json_stringify(schema))
	var header := ["id"]
	# Column names + missing-cell defaults once: the old per-cell
	# Dictionary.get(..., _default_view(c)) re-coerced every
	# column's default for every cell (eager default argument).
	var views := _column_views()
	var names: Array = views[0]
	var defaults: Array = views[1]
	# Plans by column index in a plain Array: a Dictionary
	# lookup per cell was measurable on a 50k-row export.
	var plans: Array = []
	plans.resize(columns.size())
	for i in sel.indices:
		if columns[i] is Dictionary:
			header.append(_name_text(columns[i].get("name","")) + ":" + type_spec(columns[i]))
			plans[i] = _exact_plan(columns[i])
	lines.append(_csv_line(header))
	for r in rows:
		if not (r is Dictionary): continue
		# Row ids read back through the same apostrophe-marker
		# rule as string cells: an id "'007" exported bare
		# merged back as a second row "007".
		var cells := [_csv_escape_apostrophe(
			_name_text(r.get("id","")))]
		var vals = r.get("values",{})
		for i in sel.indices:
			if columns[i] is Dictionary:
				var n: String = names[i]
				var v = (vals as Dictionary)[n] \
					if vals is Dictionary and (vals as Dictionary).has(n) \
					else defaults[i]
				# Already-typed text/int/bool cells are their own
				# CSV text; value_to_text's type dispatch per cell
				# was most of to_csv's remaining cost.
				var kind := int(plans[i][0])
				if kind == 1 and v is String:
					cells.append(_csv_escape_apostrophe(v))
				elif (kind == 5 or kind == 9) and v is String:
					cells.append(v)
				elif kind == 2 and v is int:
					cells.append(str(v))
				elif kind == 4 and v is bool:
					cells.append("true" if v else "false")
				elif kind == 3 and v is float:
					# value_to_text's float branch is
					# exactly _float_text; the generic
					# dispatch (budget Dictionary plus
					# type cascade) per float cell was
					# to_csv's remaining hot spot.
					cells.append(_float_text(v))
				else:
					cells.append(_csv_cell_text(v, columns[i], plans[i]))
		lines.append(_csv_line(cells))
	return "\n".join(lines) + "\n"

## --- CSV text primitives (datum_csv.gd) -------------------
## CSV line encoding, schema-line peel and the exact CSV
## parser live in DatumCsv; DatumTable delegates to it.
static func _csv_line(cells: Array) -> String:
	return DatumCsv._csv_line(cells)

static func _peel_csv_schema(text: String) -> Array:
	return DatumCsv._peel_csv_schema(text)

## Rows of cells; a schema line from to_csv is skipped.
## See DatumCsv.parse_csv for the exact quoting rules.
static func parse_csv(text: String) -> Array:
	return DatumCsv.parse_csv(text)

static func _parse_csv(text: String,
		forced_delim: String = "") -> Dictionary:
	return DatumCsv._parse_csv(text, forced_delim)

static func _parse_csv_fast(text: String) -> Variant:
	return DatumCsv._parse_csv_fast(text)

static func _csv_cell_closed(buf: String) -> bool:
	return DatumCsv._csv_cell_closed(buf)

static func _parse_csv_slow(text: String) -> Dictionary:
	return DatumCsv._parse_csv_slow(text)

## Append a row whose values import already coerced cell by cell.
## add_row would coerce every cell a second time (and look each
## column up again), roughly doubling import cost on big tables;
## the checks that remain are add_row's id checks, same messages.
## Missing columns fill with the default view, as add_row stores.
func _append_imported_row(row_id: String, vals: Dictionary,
		complete: bool = false) -> String:
	if row_id.is_empty(): return "Row id is empty"
	if _has_row_fast(row_id): return "Duplicate row id: " + row_id
	var variant := _case_variant_of(row_id)
	if variant != "":
		return _case_variant_error(row_id, variant)
	# complete: the caller filled every column (from_csv), so the
	# missing-column fill below would only re-walk the schema.
	for c in columns if not complete else []:
		if c is Dictionary:
			var n := _name_text(c.get("name", ""))
			if n != "" and not vals.has(n): vals[n] = _default_view(c)
	var row := {"id": row_id, "values": vals}
	rows.append(row)
	if is_same(rows, _index_rows) and _index_size == rows.size() - 1:
		_index_appended(row_id, row)
	return ""

## The row-id header spellings foreign tools write: Datum's
## "id" (any case), Unreal's Row Name header ("Name" exact —
## lowercase "name" is an ordinary data column — "---", or a
## blank first header cell), and the spelled-out "Row Name".
## A typed spelling ("id:string", beside name:string,hp:int
## in a hand-written header) is the same header: row ids are
## strings, so refusing the whole import over the type the
## other columns all carry helped nobody. A non-string type
## ("id:int") still refuses — ids are not ints here.
static func _is_id_header(raw: String) -> bool:
	var s := raw.strip_edges()
	if s.to_lower() in ["id", "_id", "row name", "row_name", ""] \
			or s in ["Name", "---"]:
		return true
	var colon := s.find(":")
	if colon <= 0:
		return false
	var name_part := s.left(colon).strip_edges()
	var type_part := s.substr(colon + 1).strip_edges() \
		.to_lower()
	return type_part in ["string", "stringname"] \
		and (DatumText._identity_key(name_part) in ["id", "_id", "row name",
				"row_name"]
			or name_part == "Name")

## A foreign header/key as a column name: spreadsheet labels
## ("Display Name", "HP Value", "123abc") are not identifiers,
## and refusing the whole import over one label lost every
## row; XLSX import already cleans these, CSV/JSON now match.
## The original label rides as the column's display_name.
static func _clean_import_name(raw: String) -> String:
	if raw.is_valid_identifier():
		return raw
	var parts := PackedStringArray()
	var prev_us := false
	for i in raw.length():
		var ch := raw[i]
		var c := ch if (ch == "_" or ch.is_valid_identifier()
				or ch.is_valid_int()) else "_"
		if c == "_":
			if prev_us:
				continue
			prev_us = true
		else:
			prev_us = false
		parts.append(c)
	var out := "".join(parts).trim_prefix("_").trim_suffix("_")
	if out == "":
		return "column"
	if out[0].is_valid_int():
		out = "_" + out
	return out

## A foreign label as a storable display_name: one line,
## trimmed, "" when nothing is left to keep (an empty or
## whitespace-only key). A newline label keeps its words
## with the break as a space — display_name must be one
## line, and claiming the raw label was kept while
## dropping it (the old JSON/CSV issue text) was a lie;
## callers word their issue from what this returns.
static func _import_display_label(raw: String) -> String:
	return raw.replace("\r\n", " ").replace("\n", " ") \
		.replace("\r", " ").strip_edges()

## Issue tail naming what happened to a foreign label:
## kept as-is, kept in one-line form, or not kept at all.
static func _import_label_note(raw: String,
		label: String) -> String:
	if label == "":
		return " (no display name: the label is empty)"
	if label == raw.strip_edges():
		return " (label kept as its display name)"
	return " (label kept as its one-line display name '%s')" \
		% _bounded_text(label)

## European decimal-comma float text ("1,5", "1.234,56",
## "-0,25", "1,5e3") as the dot form coerce reads, ""
## when the cell is not that shape. Only semicolon CSV
## reads cells this way (the comma is free there because
## ";" separates); a comma-delimited file never reaches
## here. Thousands groups before the comma may use "."
## or a space/NBSP consistently ("1.234.567,89",
## "1 234,56"); a lone dot stays a decimal point, as
## before ("1.234" is a float, not 1234). canonical
## mirrors _is_canonical_float_text for inference (no
## "+", no leading-zero padding, finite); a typed float
## column passes canonical=false and coerce judges the
## converted text like any float cell.
static func _decimal_comma_float_text(s: String,
		canonical: bool) -> String:
	var t := DatumCoerce._normalize_numeric_text(s)
	if t.is_empty() or t != t.strip_edges():
		return ""
	var sign := ""
	if t.begins_with("-") or t.begins_with("+"):
		if canonical and t.begins_with("+"):
			return ""
		sign = t[0]
		t = t.substr(1)
	var exp_part := ""
	var e_at := maxi(t.find("e"), t.find("E"))
	if e_at >= 0:
		exp_part = t.substr(e_at)
		t = t.substr(0, e_at)
		var exp_digits := exp_part.substr(1) \
			.trim_prefix("+").trim_prefix("-")
		if exp_digits.is_empty() \
				or not exp_digits.is_valid_int():
			return ""
	var comma := t.find(",")
	if comma < 0 or t.find(",", comma + 1) >= 0:
		return ""
	var int_part := t.substr(0, comma)
	var frac_part := t.substr(comma + 1)
	if not frac_part.is_empty() \
			and not frac_part.is_valid_int():
		return ""
	if int_part.is_empty() and frac_part.is_empty():
		return ""
	# Thousands groups: first group 1-3 digits, the rest
	# exactly 3, one separator kind throughout.
	var group_sep := ""
	for sep in [".", " ", "\u00a0"]:
		if int_part.contains(sep):
			if group_sep != "":
				return ""
			group_sep = sep
	var int_digits := int_part
	if group_sep != "":
		var groups := int_part.split(group_sep)
		if groups[0].is_empty() or groups[0].length() > 3 \
				or not str(groups[0]).is_valid_int():
			return ""
		for gi in range(1, groups.size()):
			if str(groups[gi]).length() != 3 \
					or not str(groups[gi]).is_valid_int():
				return ""
		int_digits = "".join(groups)
	elif not int_part.is_empty() \
			and not int_part.is_valid_int():
		return ""
	if canonical and int_digits.length() > 1 \
			and int_digits.begins_with("0"):
		return ""
	var out := sign + (int_digits if int_digits != "" else "0") \
		+ "." + (frac_part if frac_part != "" else "0") \
		+ exp_part
	if canonical and not _float_text_is_finite(out):
		return ""
	return out

## Spreadsheet-formatted number text a CSV export writes for
## a formatted cell: percent ("50%", "12,5%" in a semicolon
## file), thousands groups ("1,234", "1 234", Swiss
## "1'234"), currency ("$1,234.50", "1.234,56 \u20ac",
## "USD 5"), accounting negatives ("(1,234)", "($5.50)",
## "1,234-"). Excel/Sheets CSV carries the DISPLAY text, so
## inference kept these as string and a typed int/float
## column refused them, although XLSX import and editor
## paste already read the same spellings as numbers.
## Returns [] or [kind, canonical_text, flags] with kind
## "int"/"float", flags bit 1 = percent (text already the
## stored fraction, 50% -> 0.5), bit 2 = currency (symbol
## dropped). canonical mirrors inference spelling (no "+",
## no padding, no leading-zero code, finite, int64 range);
## a typed column passes canonical=false and coerce judges
## the converted text. A plain number returns []: the
## existing canonical paths already own it.
static func _csv_formatted_number(s: String,
		decimal_comma: bool, canonical: bool) -> Array:
	var t := DatumCoerce._normalize_numeric_text(s) \
		.replace("\u066a", "%")
	if not canonical:
		t = t.strip_edges()
	if t.is_empty() or t != t.strip_edges():
		return []
	var flags := 0
	var percent := false
	if t.ends_with("%"):
		percent = true
		flags |= 1
		t = t.left(t.length() - 1).strip_edges()
		if t.is_empty():
			return []
	var negative := false
	var wrapped := percent
	if t.begins_with("(") and t.ends_with(")") \
			and t.length() > 2:
		negative = true
		wrapped = true
		t = t.substr(1, t.length() - 2).strip_edges()
	elif t.ends_with("-") and t.length() > 1:
		negative = true
		wrapped = true
		t = t.left(t.length() - 1).strip_edges()
	# Currency symbol/code at either end, sign on either
	# side of it ("-$5", "$-5", "-5 \u20ac", "5 USD").
	var symbols := ["US$", "$", "\u20ac", "\u00a3", "\u00a5",
		"\u20b9", "\u20bd", "\u20a9", "\u00a2"]
	var codes := ["USD", "EUR", "GBP", "JPY", "EGP", "SAR",
		"AED", "KWD", "QAR", "CHF", "CAD", "AUD", "CNY",
		"INR", "RUB", "KRW", "TRY", "PLN", "SEK", "NOK",
		"DKK", "BRL", "MXN", "ZAR", "NGN", "PKR", "BDT"]
	for pass_i in 2:
		var sign := ""
		if t.begins_with("-") or t.begins_with("+"):
			sign = t[0]
			t = t.substr(1).strip_edges()
		var stripped := false
		for sym in symbols:
			if t.begins_with(sym):
				t = t.substr(sym.length()).strip_edges()
				stripped = true
				break
			if t.ends_with(sym):
				t = t.left(t.length() - sym.length()) \
					.strip_edges()
				stripped = true
				break
		if not stripped:
			for code in codes:
				var head := t.left(3)
				var tail := t.right(3)
				if head.to_upper() == code and (t.length() == 3
						or t[3] in " \u00a0" \
						or t[3].is_valid_int()):
					if canonical and head != code:
						return []
					t = t.substr(3).strip_edges()
					stripped = true
					break
				if tail.to_upper() == code and (t.length() == 3
						or t[t.length() - 4] in " \u00a0" \
						or t[t.length() - 4].is_valid_int()):
					if canonical and tail != code:
						return []
					t = t.left(t.length() - 3).strip_edges()
					stripped = true
					break
		if stripped:
			flags |= 2
			wrapped = true
		if sign == "-":
			if negative:
				return []
			negative = true
		elif sign == "+":
			if canonical or negative:
				return []
			wrapped = true
		if not stripped and sign == "":
			break
	if t.is_empty():
		return []
	# Fraction display text ("1/2", "1 1/2", "½"): Excel's
	# fraction number format writes it into CSV like percent
	# and currency above, and it inferred string / refused
	# typed float columns while XLSX carried the number.
	# A percent or currency wrapper makes it not a fraction
	# ("1/2%", "$1/2" stay text); a date ("1/2/2026") has
	# two slashes and never reaches the value.
	if not percent and not (flags & 2):
		var frac := _csv_fraction_value(t, canonical)
		if not frac.is_empty():
			var fvalue := float(frac[0])
			if negative:
				fvalue = -fvalue
			if not is_finite(fvalue):
				return []
			return ["float", _float_text(fvalue), flags | 4]
	# Body: plain (only inside a wrapper), grouped, or a
	# decimal-comma float (semicolon files; a percent or
	# currency wrapper makes the comma unambiguous in any
	# file, like "12,5%").
	var kind := ""
	var text := ""
	var dotted := ""
	if decimal_comma or wrapped:
		# Outside a semicolon file a valid thousands
		# grouping wins over the decimal comma:
		# "$1,234" / "1,234%" is 1234, not 1.234.
		# "12,5%" (no valid grouping) stays decimal.
		var grouped_comma := false
		if not decimal_comma and t.contains(",") \
				and not t.contains("."):
			var cgroups := t.split(",")
			grouped_comma = cgroups.size() >= 2
			for gi in cgroups.size():
				var g := str(cgroups[gi])
				if not g.is_valid_int():
					grouped_comma = false
				elif gi == 0 and g.length() > 3:
					grouped_comma = false
				elif gi > 0 and g.length() != 3:
					grouped_comma = false
		if not grouped_comma:
			dotted = _decimal_comma_float_text(t, canonical)
	if _is_canonical_int_text(t) or (not canonical \
			and t.is_valid_int()):
		if not wrapped:
			return []
		kind = "int"
		text = t
	elif _is_canonical_float_text(t) or (not canonical \
			and t.is_valid_float() \
			and _float_text_is_finite(t)):
		if not wrapped:
			return []
		kind = "float"
		text = t
	elif dotted != "":
		kind = "float"
		text = dotted
	else:
		# Thousands groups with one separator kind: comma
		# (quoted/TSV/semicolon), space/NBSP/narrow NBSP
		# (French), apostrophe (Swiss). Decimal point
		# fraction only; a decimal comma already returned
		# through dotted above.
		var sep := ""
		for cand in [",", " ", "\u00a0", "\u202f", "'"]:
			if t.contains(cand):
				if sep != "":
					return []
				sep = cand
		if sep == "":
			return []
		var dot := t.find(".")
		var int_part := t if dot < 0 else t.left(dot)
		var frac_part := "" if dot < 0 else t.substr(dot + 1)
		if dot >= 0 and (frac_part.is_empty() \
				or not frac_part.is_valid_int()):
			return []
		var groups := int_part.split(sep)
		if groups.size() < 2:
			return []
		for gi in groups.size():
			var g := str(groups[gi])
			if not g.is_valid_int() or g.begins_with("-") \
					or g.begins_with("+"):
				return []
			if gi == 0:
				if g.length() > 3 or (canonical \
						and g.length() > 1 \
						and g.begins_with("0")):
					return []
			elif g.length() != 3:
				return []
		kind = "float" if dot >= 0 else "int"
		text = "".join(groups) \
			+ ("." + frac_part if dot >= 0 else "")
	if negative:
		text = "-" + text
	if kind == "int":
		if canonical and not _int_string_in_range(text):
			return []
	elif not _float_text_is_finite(text):
		return []
	if percent:
		var parsed := _parse_float_text(text)
		if not bool(parsed.get("ok", false)):
			return []
		return ["float", _float_text(float(parsed.value) / 100.0),
			flags]
	return [kind, text, flags]

## Fraction display text as [value], or []: "1/2", mixed
## "1 1/2", improper "3/2", vulgar "½" / "1½". Canonical
## (inference) spelling has no leading-zero parts, so a
## date-shaped "01/02" stays text; typed columns also read
## those. Denominator zero and multi-slash dates refuse.
static func _csv_fraction_value(t: String,
		canonical: bool) -> Array:
	var vulgar := {"\u00bc": 0.25, "\u00bd": 0.5,
		"\u00be": 0.75, "\u2153": 1.0 / 3.0,
		"\u2154": 2.0 / 3.0, "\u2155": 0.2,
		"\u2156": 0.4, "\u2157": 0.6, "\u2158": 0.8,
		"\u2159": 1.0 / 6.0, "\u215a": 5.0 / 6.0,
		"\u215b": 0.125, "\u215c": 0.375,
		"\u215d": 0.625, "\u215e": 0.875}
	var last := t.right(1)
	if vulgar.has(last):
		var whole_text := t.left(t.length() - 1).strip_edges()
		if whole_text == "":
			return [float(vulgar[last])]
		if not whole_text.is_valid_int() \
				or whole_text.begins_with("-") \
				or whole_text.begins_with("+"):
			return []
		if canonical and whole_text.length() > 1 \
				and whole_text.begins_with("0"):
			return []
		var whole := _parse_float_text(whole_text)
		if not bool(whole.get("ok", false)):
			return []
		return [float(whole.value) + float(vulgar[last])]
	if t.count("/") != 1:
		return []
	var sides := t.split("/")
	var den_text := str(sides[1]).strip_edges()
	var num_text := str(sides[0]).strip_edges()
	var whole_value := 0.0
	var gap := num_text.rfind(" ")
	if gap >= 0:
		var whole_text2 := num_text.left(gap).strip_edges()
		num_text = num_text.substr(gap + 1)
		if not whole_text2.is_valid_int() \
				or whole_text2.begins_with("-") \
				or whole_text2.begins_with("+"):
			return []
		if canonical and whole_text2.length() > 1 \
				and whole_text2.begins_with("0"):
			return []
		var whole2 := _parse_float_text(whole_text2)
		if not bool(whole2.get("ok", false)):
			return []
		whole_value = float(whole2.value)
	for part in [num_text, den_text]:
		if not part.is_valid_int() \
				or part.begins_with("-") \
				or part.begins_with("+"):
			return []
		if canonical and part.length() > 1 \
				and part.begins_with("0"):
			return []
	var den := _parse_float_text(den_text)
	var num := _parse_float_text(num_text)
	if not bool(den.get("ok", false)) \
			or not bool(num.get("ok", false)) \
			or float(den.value) == 0.0:
		return []
	return [whole_value + float(num.value) / float(den.value)]

## Excel's leading-apostrophe text marker before a number
## ("'0123" is the text 0123, a code): the marker is not
## data. Only before a numeric shape, so a real string
## ("'tis", "'=x") keeps its apostrophe, like editor paste.
## Returns the text without the marker, or "".
static func _csv_apostrophe_text(s: String,
		decimal_comma: bool) -> String:
	if not s.begins_with("'") or s.length() < 2:
		return ""
	var rest := s.substr(1)
	var norm := DatumCoerce._normalize_numeric_text(rest)
	if _is_canonical_int_text(norm) \
			or _is_canonical_float_text(norm) \
			or norm.trim_prefix("-").is_valid_int() \
			or not _csv_formatted_number(rest,
				decimal_comma, false).is_empty():
		return rest
	return ""

## Leading apostrophes before a numeric shape: how many, or
## 0 when the text is not apostrophe(s)+number. One is
## Excel's text marker; two or more spell that many minus
## one literal apostrophes before the number.
static func _csv_apostrophe_run(s: String,
		decimal_comma: bool) -> int:
	if not s.begins_with("'"):
		return 0
	var n := 0
	while n < s.length() and s[n] == "'":
		n += 1
	if n >= s.length():
		return 0
	return n if _csv_apostrophe_text(
		"'" + s.substr(n), decimal_comma) != "" else 0

## Import side of the doubled spelling: "''0123" is the
## literal text "'0123" (what to_csv writes for that value,
## and what Excel shows for it), so exactly one apostrophe
## drops and no marker is counted. Returns "" when the
## text is not a doubled-apostrophe number.
static func _csv_literal_apostrophe(s: String,
		decimal_comma: bool) -> String:
	return s.substr(1) if _csv_apostrophe_run(
		s, decimal_comma) >= 2 else ""

## Export side: a stored value import would strip (one
## marker apostrophe, or a doubled literal) gains one more
## apostrophe, so it reads back as itself. Anything else
## ("'tis", "'=x", plain text) exports untouched.
static func _csv_escape_apostrophe(s: String) -> String:
	if not s.begins_with("'"):
		return s
	return "'" + s if _csv_apostrophe_run(s, false) >= 1 else s

## Type for an untyped CSV column from its cells, the XLSX
## inference rule in text form: bool / int / float only when
## every non-empty cell is that shape in canonical spelling
## ("007" and " 5" stay string — codes and padded text are
## data, not numbers), else string. {header_index: type}.
## decimal_comma (semicolon files) also reads "1,5" as a
## float: European Excel wrote it that way, and inferring
## string silently kept the text form of a number.
## Database/spreadsheet null markers: NULL / null
## (SQL dumps, JSON-flavoured CSV), \N (Postgres COPY,
## MySQL), N/A and Excel's #N/A. In a numeric/bool
## column they mean "no value"; anywhere else they are
## ordinary text a string/enum column keeps verbatim.
static func _is_null_marker(raw: String) -> bool:
	var s := raw.strip_edges()
	return s == "\\N" or s.to_lower() in ["null", "n/a", "#n/a"]

static func _infer_csv_types(parsed: Array,
		header_indices: Array,
		decimal_comma: bool = false) -> Dictionary:
	var state := {}
	for hi in header_indices:
		# [seen_bool, seen_num, seen_text, all_int]
		state[int(hi)] = [false, false, false, true]
	for ri in range(1, parsed.size()):
		var cells: Array = parsed[ri]
		for hi in header_indices:
			var idx := int(hi)
			if idx >= cells.size():
				continue
			var cell := str(cells[idx])
			if cell == "" or _is_null_marker(cell):
				# A NULL/\N marker is a blank, not text:
				# counting it poisoned a numeric column
				# to string under ok=true.
				continue
			# ٤٢ / ٣٫٥ infer int/float like 42 / 3.5 (coerce
			# reads them as numbers; inferring string kept
			# the text form of a number).
			cell = DatumCoerce._normalize_numeric_text(cell)
			var st: Array = state[idx]
			if cell.to_lower() in ["true", "false"]:
				st[0] = true
			elif _is_canonical_int_text(cell):
				st[1] = true
			elif _is_past_int64_text(cell):
				# Integer text past int64 is valid float
				# text, so it inferred float and rounded
				# silently (int64-max in the same column
				# rounded up with it) under ok=true. It
				# is text, like a leading-zero code: the
				# digits survive exact and from_csv names
				# it, as XLSX/JSON already do.
				st[2] = true
			elif _is_canonical_float_text(cell) \
					or (decimal_comma
						and _decimal_comma_float_text(
							cell, true) != ""):
				st[1] = true
				st[3] = false
			elif _csv_apostrophe_run(cell,
					decimal_comma) >= 1:
				# "'0123" is text by the writer's own
				# marker (and "''0123" is the literal
				# text "'0123"), never a number column.
				st[2] = true
			else:
				var formatted := _csv_formatted_number(
					cell, decimal_comma, true)
				if formatted.is_empty():
					st[2] = true
				else:
					st[1] = true
					if str(formatted[0]) != "int":
						st[3] = false
	var out := {}
	for hi in header_indices:
		var st: Array = state[int(hi)]
		if st[0] and not st[1] and not st[2]:
			out[int(hi)] = "bool"
		elif st[1] and not st[0] and not st[2]:
			out[int(hi)] = "int" if st[3] else "float"
		else:
			out[int(hi)] = "string"
	return out

static func _is_canonical_int_text(s: String) -> bool:
	if not s.is_valid_int() or s.begins_with("+"):
		return false
	var digits := s.trim_prefix("-")
	if digits.length() > 1 and digits.begins_with("0"):
		return false
	return _int_string_in_range(s)

## Canonical integer digits outside int64 ("9223372036854775808",
## "-9223372036854775809"): exact as text, rounded as float.
static func _is_past_int64_text(s: String) -> bool:
	if not s.is_valid_int() or s.begins_with("+"):
		return false
	var digits := s.trim_prefix("-")
	if digits.length() > 1 and digits.begins_with("0"):
		return false
	return not _int_string_in_range(s)

static func _is_canonical_float_text(s: String) -> bool:
	if not s.is_valid_float() or s.begins_with("+"):
		return false
	var lower := s.to_lower()
	if lower.contains("inf") or lower.contains("nan"):
		return false
	var mantissa := lower.split("e")[0].trim_prefix("-")
	var int_part := mantissa.split(".")[0]
	if int_part.length() > 1 and int_part.begins_with("0"):
		return false
	return _float_text_is_finite(s)

## is_finite(text.to_float()) decided without to_float():
## strtod prints an engine WARNING ("Exponent too high")
## for "1e999" / "1e-999" / "0e999", so untyped CSV
## inference spammed the log on a foreign cell it then
## imported as exact text. Effective decimal exponent
## decides: past 308 overflows to inf (a zero mantissa
## too — "0e999" reads inf), exactly 308 is the boundary
## _parse_float_text judges, below it underflows at worst
## to a finite 0/subnormal.
static func _float_text_is_finite(s: String) -> bool:
	var body := s.strip_edges().trim_prefix("-").trim_prefix("+")
	var e_at := body.to_lower().find("e")
	var mantissa := body if e_at < 0 else body.substr(0, e_at)
	var exp_val := 0
	if e_at >= 0:
		var exp_text := body.substr(e_at + 1)
		var exp_digits := exp_text.trim_prefix("-") \
				.trim_prefix("+").lstrip("0")
		exp_val = 1000000000
		if exp_digits.length() <= 9:
			exp_val = exp_text.to_int()
		elif exp_text.begins_with("-"):
			exp_val = -1000000000
	var digits := mantissa.replace(".", "")
	var first_sig := -1
	for i in digits.length():
		if digits[i] >= "1" and digits[i] <= "9":
			first_sig = i; break
	if first_sig < 0:
		return absi(exp_val) <= 308
	var point_at := mantissa.find(".")
	if point_at < 0: point_at = mantissa.length()
	var eff := point_at - first_sig - 1 + exp_val
	if eff > 308:
		return false
	if eff < 308:
		return true
	return _parse_float_text(s).ok

## True for a spreadsheet summary footer row: a Total /
## Grand Total / Subtotal / Sum / Average label (first
## cell, or beside an empty id cell) with only numeric
## or blank cells after it and at least one number. A
## real row id='Total' carrying text ("Total,Shield")
## is data and stays; XLSX totals rows already exclude
## named, CSV imported the fake row under ok=true and
## an Average footer could poison int inference to
## float.
static func _csv_totals_row(cells: Array,
		decimal_comma: bool) -> bool:
	if cells.size() < 2:
		return false
	var labels := ["total", "grand total", "subtotal",
		"sub-total", "sum", "average", "avg", "mean"]
	var label_at := -1
	for ci in cells.size():
		var cell := str(cells[ci]).strip_edges()
		var bare := cell.trim_suffix(":").strip_edges() \
			.to_lower()
		if bare in labels:
			if label_at >= 0:
				return false
			label_at = ci
	if label_at < 0:
		return false
	# Label in the id cell, or anywhere beside an empty
	# id cell (the label column of a report footer).
	if label_at != 0 \
			and str(cells[0]).strip_edges() != "":
		return false
	var numeric := 0
	for ci in cells.size():
		if ci == label_at:
			continue
		var cell := str(cells[ci]).strip_edges()
		if cell == "":
			continue
		if not _csv_formatted_number(cell, decimal_comma,
				false).is_empty() \
				or bool(_parse_float_text(cell) \
					.get("ok", false)):
			numeric += 1
		else:
			return false
	return numeric > 0

## Header: id,name:type,... (type optional — untyped columns
## get their type inferred from the cells, reported in the
## result's "inferred"; enum options name:enum(a|b); arrays
## name:array(int), name:int[], name:array(enum(a|b)). A
## colon followed by an unknown type ("Time: seconds") is
## a foreign label, not a typed header: inferred, label
## kept as display_name, unknown type named — like XLSX.
## The first header may also be Unreal's Row Name header
## ("Name", "---", blank). Array cells are JSON
## (["fire","ice"], [1,2,3]) or shorthand fire;ice.
## Semicolon-delimited files (European Excel) read decimal
## commas in float columns ("1,5" is 1.5).
## Unicode line separators (U+2028/U+2029/U+0085, the
## breaks copy-paste from a web page or PDF carries)
## are line breaks, but the CSV/JSON readers split on
## \n only: the whole file read as one mangled header
## row with zero data rows. Normalize them to \n and
## name the count; Datum's own exports never write
## them, so no round-trip value changes silently.
static func _line_separators_normalized(
		text: String) -> Array:
	var count := 0
	for sep in ["\u2028", "\u2029", "\u0085"]:
		count += text.count(sep)
	if count == 0:
		return [text, 0]
	var out := text.replace("\u2028", "\n") \
		.replace("\u2029", "\n") \
		.replace("\u0085", "\n")
	return [out, count]

static func _with_line_separator_issue(
		result: Dictionary, count: int) -> Dictionary:
	if count <= 0 or result.get("table") == null:
		return result
	var issue := ("%d Unicode line separator(s) "
		+ "(U+2028/U+2029/U+0085) read as line breaks") % count
	var merged: Array = [issue]
	merged.append_array(result.get("issues", []))
	result["issues"] = _cap_issues(merged)
	result["ok"] = false
	if str(result.get("error", "")) == "":
		result["error"] = issue
	return result

## A TOML/INI/SQL file under a comment banner: the
## first content line after #/; comments shapes it.
static func _kv_or_sql_after_comments(text: String) -> bool:
	if DatumJsonGuard._sql_shaped_head(text):
		return true
	for raw_line in text.trim_prefix("\ufeff").split("\n"):
		var line := str(raw_line).strip_edges()
		if line == "" or line.begins_with("#") \
				or line.begins_with(";"):
			continue
		return DatumJsonGuard._kv_shaped_head(line)
	return false

static func from_csv(text: String, p_name: String = "Imported") -> Dictionary:
	var separators := _line_separators_normalized(text)
	if int(separators[1]) > 0:
		return _with_line_separator_issue(
			from_csv(str(separators[0]), p_name),
			int(separators[1]))
	# A YAML or XML row set handed to the CSV door (a
	# merge file picked by content, code feeding the
	# wrong reader) reads through the JSON foreign
	# pipeline instead of refusing as a bad CSV header.
	# Gated on the first content line so ordinary CSV
	# never pays a conversion scan; an HTML table stays
	# here, where the peel converts it.
	var head := text.trim_prefix("\ufeff").strip_edges()
	if head.begins_with("<") \
			and not head.to_lower().contains("<table") \
			and not DatumCsv._legacy_sheet_shaped(text):
		var xml: Array = DatumJsonGuard._xml_to_json(text)
		if not xml.is_empty():
			var converted := from_json(text)
			if converted.get("table") != null \
					and p_name != "Imported":
				converted.table.table_name = p_name
			return converted
	elif not head.begins_with("<") and (
			DatumJsonGuard._script_shaped_head(text) \
			or DatumJsonGuard._sql_shaped_head(text) \
			or DatumJsonGuard._kv_shaped_head(
				head.get_slice("\n", 0)) \
			or ((head.begins_with("#") \
				or head.begins_with(";")) \
				and _kv_or_sql_after_comments(text))):
		var converted3 := from_json(text)
		if converted3.get("table") != null \
				and p_name != "Imported":
			converted3.table.table_name = p_name
		return converted3
	elif head.begins_with("- ") or head == "-" \
			or head.begins_with("---") \
			or head.begins_with("%YAML") \
			or (head.begins_with("#") \
				and not head.begins_with(
					"#datum-schema:")) \
			or not DatumJsonGuard._yaml_key_split(
				head.get_slice("\n", 0)).is_empty():
		var yaml: Array = DatumJsonGuard._yaml_to_json(text)
		if not yaml.is_empty():
			var converted2 := from_json(text)
			if converted2.get("table") != null \
					and p_name != "Imported":
				converted2.table.table_name = p_name
			return converted2
	# Optional schema line (see to_csv): peeled off before parsing so
	# its commas/quotes never reach the CSV reader.
	var peeled := _peel_csv_schema(text)
	var schema_text := str(peeled[0])
	var body := str(peeled[1])
	if peeled.size() > 5 and str(peeled[5]) != "":
		return {"ok": false, "error": str(peeled[5]),
			"table": null, "issues": [str(peeled[5])]}
	var parsed_res := _parse_csv(body,
		str(peeled[4]) if peeled.size() > 4 else "")
	if str(parsed_res.error) != "":
		return {"ok": false, "error": parsed_res.error,
			"table": null, "issues": [parsed_res.error]}
	var parsed: Array = parsed_res.rows
	if parsed.is_empty():
		return {"ok": false, "error": "CSV is empty",
			"table": null, "issues": ["CSV is empty"]}
	# A lone blank cell (" ", a quoted " ") is a blank
	# header with no columns and no rows: it imported and
	# merged as an empty table under ok=true, where "" and
	# "\n" refuse as empty. A blank id header carrying
	# real columns/rows (Unreal) is untouched below.
	if schema_text == "" and parsed.size() == 1 \
			and (parsed[0] as Array).size() == 1 \
			and str(parsed[0][0]).strip_edges() == "":
		return {"ok": false, "error": "CSV is empty",
			"table": null, "issues": ["CSV is empty"]}
	var t := DatumTable.new(); t.table_name = p_name
	var header: Array = parsed[0]
	if header.is_empty() or not _is_id_header(str(header[0])):
		var got := _bounded_text(str(header[0]).strip_edges()) \
			if not header.is_empty() else ""
		var err := ("First CSV column must be 'id' (or 'Name' / "
			+ "'---', the Unreal Row Name header); got '%s' — "
			+ "rename the first header cell to 'id'") % got
		return {"ok": false, "error": err, "table": null,
			"issues": [err]}
	# Name set for _add_column's skip_dup_scan (see there):
	# a wide header otherwise paid the duplicate scan per
	# column. A name already in the set routes through the
	# scan, so the duplicate refusal is unchanged.
	var seen_col_names := {}
	var issues := []
	# A header repeated mid-file (concatenated exports,
	# paginated CSV dumps) imported as a fake row id='id'
	# and poisoned inference: hp int read as string
	# because one cell held the text 'hp'. An exact repeat
	# of the whole header row is a header, not data; a
	# real row id='id' with any other cell stays.
	var repeated_headers := 0
	var kept_rows: Array = [parsed[0]]
	var kept_lines: Array = []
	var raw_lines: Array = parsed_res.get("lines", [])
	if not raw_lines.is_empty():
		kept_lines.append(raw_lines[0])
	for ri in range(1, parsed.size()):
		var cells_r: Array = parsed[ri]
		var is_repeat := cells_r.size() == header.size()
		if is_repeat:
			for ci_r in header.size():
				if str(cells_r[ci_r]).strip_edges() \
						!= str(header[ci_r]).strip_edges():
					is_repeat = false
					break
		if is_repeat:
			repeated_headers += 1
			continue
		kept_rows.append(cells_r)
		if ri < raw_lines.size():
			kept_lines.append(raw_lines[ri])
	if repeated_headers > 0:
		parsed = kept_rows
		parsed_res["lines"] = kept_lines
		issues.append(("%d repeated header %s skipped "
			+ "(concatenated CSV exports repeat the header)")
			% [repeated_headers,
				DatumText.plural(repeated_headers, "row", "rows")])
	# Summary footer rows (Total / Grand Total /
	# Average) at the end of a report CSV imported as
	# fake data rows under ok=true; an Average footer
	# also poisoned int inference to float. Peel the
	# trailing run before inference, named, like XLSX
	# totals rows. At least one real data row must
	# remain, so a lone row id='Total' stays data.
	var totals_rows := 0
	var totals_delim := str(parsed_res.get("delimiter", ","))
	# A Datum-flavoured file (schema line, or every
	# column typed) round-trips exact: its Total row is
	# data the author wrote, not a report footer.
	var totals_foreign := schema_text == "" \
		and not (peeled.size() > 2 and bool(peeled[2]))
	if totals_foreign and header.size() > 1:
		var all_typed := true
		for hi_t in range(1, header.size()):
			var spec_t := str(header[hi_t]).strip_edges()
			var colon_t := spec_t.find(":")
			if colon_t <= 0 or str(parse_type_spec(
					spec_t.substr(colon_t + 1)
					.strip_edges()).get("type", "")) \
					not in TYPES:
				all_typed = false
				break
		totals_foreign = not all_typed
	while totals_foreign and parsed.size() > 2 \
			and _csv_totals_row(
			parsed[parsed.size() - 1],
			totals_delim == ";"):
		parsed.pop_back()
		var plines: Array = parsed_res.get("lines", [])
		if plines.size() > parsed.size():
			plines.pop_back()
			parsed_res["lines"] = plines
		totals_rows += 1
	if totals_rows > 0:
		issues.append(("%d totals/footer %s skipped at "
			+ "the end of the CSV (summary rows are "
			+ "not data)") % [totals_rows,
			DatumText.plural(totals_rows, "row", "rows")])
	# Header cell index per kept column: a reserved-id
	# header (Id / iD / ID — the first cell already means
	# the row id in any case) is skipped with an issue
	# instead of becoming a column that shadows the key,
	# and later columns keep reading their own cells.
	var col_positions: Array = []
	# Untyped headers (a plain spreadsheet/Unreal export) get XLSX's
	# treatment: type inferred from the cells and the label cleaned to an
	# identifier, both reported. A colon only makes a header typed when what
	# follows it is a known type spec ("damage:int"): a foreign label that
	# merely contains a colon ("Time: seconds") would otherwise read
	# "seconds" as a type and refuse the whole import, where XLSX imports
	# the same header inferred with the unknown type named. Typed Datum
	# headers keep the strict duplicate refusal below; foreign labels
	# dedupe.
	var delimiter := str(parsed_res.get("delimiter", ","))
	var decimal_comma := delimiter == ";"
	var untyped: Array = []
	for hi in range(1, header.size()):
		var head_spec := str(header[hi]).strip_edges()
		var head_colon := head_spec.find(":")
		var head_typed := head_colon > 0 and str(parse_type_spec(
			head_spec.substr(head_colon + 1).strip_edges()
			).get("type", "")) in TYPES
		if not head_typed:
			untyped.append(hi)
	var inferred_types := _infer_csv_types(parsed, untyped,
		decimal_comma)
	var inferred := {}
	for hi in range(1, header.size()):
		var spec := str(header[hi]).strip_edges()
		var colon := spec.find(":")
		var name_part := spec.substr(0, colon).strip_edges() \
			if colon > 0 else spec
		var maybe_type := spec.substr(colon + 1).strip_edges() \
			if colon > 0 else ""
		var typed := colon > 0 and str(parse_type_spec(
			maybe_type).get("type", "")) in TYPES
		var col_name := name_part if typed else spec
		var type := maybe_type if typed else "string"
		var label := name_part if typed else spec
		if not typed and colon > 0 \
				and name_part.is_valid_identifier() \
				and maybe_type.is_valid_identifier():
			# "n:foo" is a type attempt, not a weird name:
			# name the unknown type, like XLSX, instead of
			# only reporting an identifier problem.
			issues.append(("CSV header '%s': unknown type "
				+ "'%s'; column imported with an inferred type")
				% [_bounded_text(spec),
					_bounded_text(maybe_type)])
		if DatumText._identity_key(col_name) == "id":
			issues.append(("CSV header: column '%s' conflicts "
				+ "with the row id; its values were ignored")
				% col_name)
			continue
		var display := ""
		var foreign := not typed
		if not typed:
			type = str(inferred_types.get(hi, "string"))
			if spec == "":
				col_name = "column_%d" % (hi + 1)
				issues.append(("CSV header cell %d is empty; "
					+ "column named '%s'") % [hi + 1, col_name])
			else:
				var clean := _clean_import_name(spec)
				if clean != spec:
					display = _import_display_label(spec)
					issues.append(("CSV header '%s' is not a "
						+ "valid identifier; imported as '%s'")
						% [_bounded_text(spec), clean]
						+ _import_label_note(spec, display))
					col_name = clean
		else:
			# A valid type under a foreign label ("HP Value:int")
			# cleans like XLSX instead of refusing the import
			# over the name alone.
			var clean_typed := _clean_import_name(col_name)
			if clean_typed != col_name:
				foreign = true
				display = _import_display_label(label)
				issues.append(("CSV header '%s' is not a "
					+ "valid identifier; imported as '%s'")
					% [_bounded_text(label), clean_typed]
					+ _import_label_note(label, display))
				col_name = clean_typed
		if foreign and seen_col_names.has(DatumText._identity_key(col_name)):
			var base := col_name
			var n := 2
			while seen_col_names.has(
					DatumText._identity_key(base + "_%d" % n)):
				n += 1
			col_name = base + "_%d" % n
			# Distinct labels that clean to one name
			# (two Arabic headers both -> "column") are
			# not duplicate names; say what collided.
			if spec == base:
				issues.append(("CSV header: duplicate column "
					+ "name '%s'; imported as '%s'")
					% [_bounded_text(spec), col_name])
			else:
				issues.append(("CSV header '%s' cleans to "
					+ "column name '%s', already used; "
					+ "imported as '%s'")
					% [_bounded_text(spec), base, col_name])
		if not typed:
			inferred[col_name] = type
		var lower_name := DatumText._identity_key(col_name)
		var err := t._add_column(col_name, type, false, [],
			"string", "", false, "", "", [], "",
			not seen_col_names.has(lower_name))
		if err != "":
			return {"ok": false, "error": err, "table": null,
				"issues": [err]}
		if display != "":
			t.columns[t.columns.size() - 1]["display_name"] = display
		seen_col_names[lower_name] = true
		col_positions.append(hi)
	var has_schema := peeled.size() > 2 and bool(peeled[2])
	var version_issue := str(peeled[3]) \
		if peeled.size() > 3 else ""
	if peeled.size() > 7 and str(peeled[7]) != "":
		issues.append(str(peeled[7]))
	if version_issue != "":
		issues.append(version_issue)
	elif schema_text != "":
		issues.append_array(_apply_csv_schema(t, schema_text, p_name))
	elif has_schema:
		# A present-but-empty schema line imported ok=true as
		# if no schema had ever been written; constraints a
		# deleted/truncated schema carried are lost unnamed.
		issues.append("CSV schema line is empty; imported from "
			+ "the header only (constraints not carried)")
	# Issue row numbers are real file lines: the parser tracks
	# each row's start line (blank lines / multiline quoted
	# cells shift later rows), and a schema line above the
	# header shifts them by one more.
	var line_offset := (1 if has_schema else 0) \
		+ (int(peeled[6]) if peeled.size() > 6 else 0)
	var parsed_lines: Array = parsed_res.get("lines", [])
	# Column names/plans/defaults once: the row loop otherwise
	# re-reads c["name"] (and t.columns) for every cell, and a
	# refused cell re-coerced its column's default.
	var col_names: Array = []
	var col_plans: Array = []
	var col_defaults: Array = []
	var col_types: Array = []
	for c in t.columns:
		col_names.append(_name_text(c.get("name", "")))
		col_plans.append(_exact_plan(c))
		col_defaults.append(_default_view(c))
		col_types.append(_name_text(c.get("type", "")))
	var ncols := t.columns.size()
	# Bulk append: _append_imported_row per row paid two nested
	# calls plus row-index maintenance per row (~90 ms at 10k);
	# a local seen-set is the same duplicate check on a fresh
	# table, and the index rebuilds lazily on first lookup.
	var seen_ids := {}
	# Past-int64 integer cells in an inferred column import
	# as exact text (see _infer_csv_types); name each one,
	# like XLSX's exact-text cells, so ok=false says the
	# column is not the number it looks like.
	for ci in range(ncols):
		var cell_at0: int = col_positions[ci]
		if str(inferred_types.get(cell_at0, "")) != "string":
			continue
		for ri0 in range(1, parsed.size()):
			var cells0: Array = parsed[ri0]
			if cell_at0 >= cells0.size():
				continue
			var raw0 := DatumCoerce._normalize_numeric_text(
				str(cells0[cell_at0]))
			if _is_past_int64_text(raw0):
				var line0 := (int(parsed_lines[ri0])
					if ri0 < parsed_lines.size()
					else ri0 + 1) + line_offset
				issues.append(("CSV row %d, %s: integer %s is "
					+ "past the exact number range; imported "
					+ "as exact text")
					% [line0, col_names[ci], raw0])
	var formatted_counts := {"percent": 0, "currency": 0,
		"apostrophe": 0, "fraction": 0}
	var null_markers := 0
	for ri in range(1, parsed.size()):
		var cells: Array = parsed[ri]
		var file_line := (int(parsed_lines[ri])
			if ri < parsed_lines.size() else ri + 1) + line_offset
		if cells.size() > header.size():
			issues.append("CSV row %d: %d extra %s beyond the header ignored" % [file_line, cells.size() - header.size(), DatumText.plural(cells.size() - header.size(), "cell", "cells")])
		elif cells.size() < header.size():
			# Positional format: a short row may mean shifted cells, so
			# report it even though defaults fill the gaps.
			issues.append("CSV row %d: %d missing %s, defaults used" % [file_line, header.size() - cells.size(), DatumText.plural(header.size() - cells.size(), "cell", "cells")])
		var vals := {}
		var refused_cells := {}
		for ci in range(ncols):
			var cell_at: int = col_positions[ci]
			var raw: String = cells[cell_at] if cell_at < cells.size() else ""
			# A short row's trailing cells were never supplied:
			# "" coerces cleanly for string/bool/array, so
			# without this mark merge_csv overwrote an existing
			# value with that empty default (JSON missing cells
			# and an absent CSV column both keep existing).
			var missing_cell := cell_at >= cells.size()
			if missing_cell:
				# The row-level issue above already names the
				# gap and the default fills it; coercing the
				# absent cell's "" added a second, contradictory
				# "not an int: " error for the same cell (and
				# stored "" instead of a non-empty default).
				var md = col_defaults[ci]
				vals[col_names[ci]] = _deep_copy(md)
				refused_cells[col_names[ci]] = \
					"missing cell in source row"
				continue
			# A blank cell in an inferred numeric/bool column
			# is a blank spreadsheet cell, not a bad value:
			# inference already ignored it. Default on import;
			# the refused mark keeps the existing value on
			# merge, like a missing cell.
			if raw == "" and inferred_types.has(cell_at) \
					and str(inferred_types[cell_at]) != "string":
				var bd = col_defaults[ci]
				vals[col_names[ci]] = _deep_copy(bd)
				refused_cells[col_names[ci]] = \
					"blank cell in source row"
				continue
			# A database null marker (NULL / \N / N/A) in
			# a numeric/bool column is an empty cell, like
			# a blank: default on import, existing kept on
			# merge (refused mark), counted below. Typed
			# columns refused it as a bad number; inferred
			# columns never got here (inference skipped
			# it). String/enum columns keep it verbatim.
			if col_types[ci] in ["int", "float", "bool"] \
					and _is_null_marker(raw):
				vals[col_names[ci]] = _deep_copy(
					col_defaults[ci])
				refused_cells[col_names[ci]] = \
					"null marker in source row"
				null_markers += 1
				continue
			# Semicolon file, float column (typed or inferred):
			# "1,5" is European Excel's 1.5. Only float columns
			# convert — a string column keeps its text, an int
			# column refuses the cell by name as before.
			if decimal_comma and col_types[ci] == "float":
				var dotted := _decimal_comma_float_text(
					raw, false)
				if dotted != "":
					raw = dotted
			# Spreadsheet-formatted numbers ("50%", "$1,234.50",
			# "(1,234)") into a numeric column, like XLSX
			# import and editor paste; a string column keeps
			# its text except Excel's apostrophe text marker
			# before a number ("'0123" is the text 0123).
			if col_types[ci] in ["int", "float"]:
				var formatted := _csv_formatted_number(
					raw, decimal_comma, false)
				if not formatted.is_empty():
					var ftext := str(formatted[1])
					var usable: bool = col_types[ci] == "float" \
						or str(formatted[0]) == "int"
					if not usable:
						# "100%" / "$5.00" into int is the
						# whole number it names (paste's
						# rule); "50%" into int refuses by
						# name below, never rounds to 0/1.
						var fparsed := _parse_float_text(ftext)
						if bool(fparsed.get("ok", false)):
							var fv := float(fparsed.value)
							if fv == floor(fv) and absf(fv) \
									<= 9007199254740991.0:
								ftext = str(int(fv))
								usable = true
					if usable:
						raw = ftext
						if int(formatted[2]) & 1:
							formatted_counts.percent += 1
						if int(formatted[2]) & 2:
							formatted_counts.currency += 1
						if int(formatted[2]) & 4:
							formatted_counts.fraction += 1
			elif col_types[ci] == "string":
				var literal := _csv_literal_apostrophe(
					raw, decimal_comma)
				if literal != "":
					raw = literal
				else:
					var unmarked := _csv_apostrophe_text(
						raw, decimal_comma)
					if unmarked != "":
						raw = unmarked
						formatted_counts.apostrophe += 1
			var fast := _csv_text_value(raw, col_plans[ci])
			if fast[0]:
				vals[col_names[ci]] = fast[1]
				continue
			var res := coerce(raw, t.columns[ci])
			if not res.ok:
				issues.append("CSV row %d, %s: %s" % [file_line, col_names[ci], res.error])
				refused_cells[col_names[ci]] = str(res.error)
				# Keep the row with the column default; the issue above
				# is the record that this cell did not import as written.
				var d = col_defaults[ci]
				res = {"ok": true, "value": _deep_copy(d)
					if d is Array or d is Dictionary else d}
			vals[col_names[ci]] = res.value
		var raw_id: String = cells[0]
		var rid := raw_id.strip_edges()
		if raw_id != rid:
			issues.append("CSV row %d: row id '%s' had surrounding whitespace; trimmed" % [file_line, raw_id])
		var literal_id := _csv_literal_apostrophe(rid,
			decimal_comma)
		if literal_id != "":
			rid = literal_id
		else:
			var unmarked_id := _csv_apostrophe_text(rid,
				decimal_comma)
			if unmarked_id != "":
				rid = unmarked_id
				formatted_counts.apostrophe += 1
		if rid.is_empty():
			issues.append("CSV row %d: Row id is empty" % (file_line))
		elif seen_ids.has(DatumText._identity_key(rid)):
			var first_id := str(seen_ids[DatumText._identity_key(rid)])
			issues.append("CSV row %d: Duplicate row id: %s"
				% [file_line, rid] if first_id == rid else
				"CSV row %d: %s; later row skipped"
				% [file_line,
					_case_variant_error(rid, first_id)])
		else:
			seen_ids[DatumText._identity_key(rid)] = rid
			t.rows.append({"id": rid, "values": vals})
			if not refused_cells.is_empty():
				t._import_refused_cells[rid] = refused_cells
	t._index_size = -1
	if int(formatted_counts.percent) > 0:
		issues.append("%d percent-formatted %s imported as "
			% [int(formatted_counts.percent),
				DatumText.plural(int(formatted_counts.percent),
					"cell", "cells")]
			+ "their stored fraction (50% -> 0.5)")
	if int(formatted_counts.currency) > 0:
		issues.append("%d currency-formatted %s imported as "
			% [int(formatted_counts.currency),
				DatumText.plural(int(formatted_counts.currency),
					"cell", "cells")]
			+ "plain numbers (currency symbol dropped)")
	if int(formatted_counts.fraction) > 0:
		issues.append("%d fraction-formatted %s imported as "
			% [int(formatted_counts.fraction),
				DatumText.plural(int(formatted_counts.fraction),
					"cell", "cells")]
			+ "their stored value (1 1/2 -> 1.5)")
	if int(formatted_counts.apostrophe) > 0:
		issues.append("%d %s carried Excel's leading-"
			% [int(formatted_counts.apostrophe),
				DatumText.plural(int(formatted_counts.apostrophe),
					"cell", "cells")]
			+ "apostrophe text marker; imported as the "
			+ "text after it")
	if null_markers > 0:
		issues.append(("%d null-marker %s (NULL / \\N / " \
			% [null_markers,
				DatumText.plural(null_markers, "cell", "cells")])
			+ "N/A) imported as empty in numeric/bool "
			+ "columns")
	issues.append_array(t.validate())
	return {"ok": issues.is_empty(),
		"error": "" if issues.is_empty() else str(issues[0]),
		"table": t, "issues": _cap_issues(issues),
		"inferred": inferred}

## Apply a CSV schema line to a table whose columns came from the
## header row. The schema is parsed through from_json (same field
## validation as JSON import, no second copy to drift) and only
## adopted when it describes exactly the header's columns — same
## names, same type specs. Otherwise the header wins and the reason
## is returned as issues; a corrupt schema line never blocks import.
static func _apply_csv_schema(t: DatumTable, schema_text: String,
		p_name: String) -> Array:
	var guarded := _guard_json_exponents(schema_text)
	var nul := DatumJsonGuard._json_nul_replaced(str(guarded[0]))
	var json := JSON.new()
	if json.parse(str(nul[0])) != OK or not (json.data is Dictionary) \
			or not ((json.data as Dictionary).get("columns") is Array):
		return ["CSV schema line is not valid Datum schema JSON; " \
			+ "imported from the header only (constraints not carried)"]
	var data: Dictionary = json.data
	var issues := []
	# Scan the raw line: the probe below re-stringifies parsed data,
	# by which point a rounded big integer looks exact again.
	for token in _big_json_ints(schema_text):
		issues.append("CSV schema line: integer %s is past exact JSON number range and was rounded; quote it as \"%s\"" % [token, token])
	for token in guarded[1]:
		issues.append("CSV schema line: number %s is outside the finite JSON number range and changed value on import (overflow/underflow); quote it as \"%s\" to keep it exact text" % [token, token])
	for dup_key in _duplicate_json_keys(schema_text):
		issues.append("CSV schema line: duplicate key \"%s\"; the parser kept the last value and dropped the earlier ones" % _bounded_text(dup_key))
	if bool(nul[1]):
		issues.append("CSV schema line: \\u0000 escape imported as U+FFFD")
	if nul.size() > 2 and bool(nul[2]):
		issues.append("CSV schema line: unpaired surrogate escape imported as U+FFFD")
	for k in data.keys():
		if str(k) not in ["table_name", "columns", "editor_meta"]:
			issues.append("CSV schema line: unknown field " + str(k))
	var probe_data := {"table_name": data.get("table_name", p_name),
		"columns": data.columns, "rows": []}
	if data.has("editor_meta"):
		probe_data["editor_meta"] = data["editor_meta"]
	var probe := from_json(JSON.stringify(probe_data))
	if probe.get("table") == null:
		return ["CSV schema line could not be read; imported from the " \
			+ "header only (constraints not carried)"]
	var schema_table: DatumTable = probe.table
	var matches: bool = schema_table.columns.size() == t.columns.size()
	if matches:
		for i in t.columns.size():
			var hc: Dictionary = t.columns[i]
			var sc: Dictionary = schema_table.columns[i]
			if str(sc.get("name", "")) != str(hc.get("name", "")) \
					or type_spec(sc) != type_spec(hc):
				matches = false
				break
	if not matches:
		issues.append("CSV schema line does not match the header row " \
			+ "(columns edited since export?); header wins, " \
			+ "constraints not carried")
		return issues
	# probe.issues ends with the schema table's validate(); the
	# import appends the adopted table's validate() itself, so
	# schema problems (ref table not found…) were reported twice.
	# Keep only probe issues validate() will not re-report (unknown
	# fields, dropped bad defaults…).
	t.columns = schema_table.columns
	t.editor_meta = schema_table.editor_meta
	var schema_issue_set := {}
	for schema_issue in t.validate():
		schema_issue_set[schema_issue] = true
	for issue in probe.issues:
		if not guarded[1].is_empty() and str(issue).contains(
				"outside the finite number range"):
			continue  # named above for the schema line itself
		if not schema_issue_set.has(issue): issues.append(issue)
	# An explicit import name (the editor passes the file name) wins;
	# the default keeps the exported table's name.
	# A stored "" is a name too: requiring non-empty here
	# silently renamed an unnamed table to 'Imported' on
	# round-trip while the export report said ok (JSON
	# import kept ""). Absence (no key / non-string) is
	# the only case that keeps the import name.
	if p_name == "Imported" and data.get("table_name") is String:
		t.table_name = str(data.table_name)
	return issues

## Columns in JSON-safe form (constraints, defaults, ref_table),
## shared by to_json and the CSV schema line. Color/vector values
## ride as text, coerced back on import.
func _schema_columns(p_indices: Variant = null) -> Array:
	var cols := []
	var picked: Array = []
	if p_indices is Array:
		for i in p_indices: picked.append(columns[int(i)])
	else:
		picked = columns
	for c in picked:
		if not (c is Dictionary): continue
		# Every field through _json_value, not duplicate(true):
		# a cyclic unknown field/default made duplicate() print
		# an engine ERROR and expand kilobytes into the export,
		# and int settings past 2^53 (max_length = int64 max)
		# must ride as exact text or our own JSON round-trip
		# parses them back as an overflowing double.
		var cc := {}
		for k in c.keys():
			cc[_name_text(k)] = _json_value(c[k])
		cols.append(cc)
	return cols

## Export with its loss named. to_csv()/to_json() return bare
## text, so a corrupt table exported "successfully" while
## non-object rows/columns were skipped, corrupt values became
## defaults, unknown keys vanished (CSV) or rode along to be
## dropped on import (JSON), duplicate/whitespace ids collapsed,
## and a draft cell that cannot coerce wrote CSV text that
## re-imports as the default (a clean draft like 12.0 in an
## int column now exports its canonical "12"). The report form
## returns {ok, error, format, include_schema, text, issues,
## issue_count, exported_rows, skipped_rows, exported_columns,
## skipped_columns}: text is exactly to_csv()/to_json() output,
## ok means re-importing it reproduces this table, and every
## issue names one thing that would be skipped, substituted,
## trimmed, collapsed or dropped. Constraint drafts (below min,
## dangling ref, duplicate unique value) are NOT issues: they
## survive the round-trip as drafts for validate() to flag.
## Plain CSV (include_schema=false) additionally names the
## schema facts and table_name it does not carry. The scan
## coerces every cell twice (stored form and exported form), so
## call it on export, not per frame.
## p_columns selects the exported columns (see
## _export_selection); ok then means the exported subset
## round-trips, and selected_columns names it. An invalid
## selection is ok=false with the named error and no text.
func to_csv_report(include_schema: bool = true,
		p_columns: Variant = null) -> Dictionary:
	return _export_report("csv", include_schema, p_columns)

func to_json_report(p_columns: Variant = null) -> Dictionary:
	return _export_report("json", true, p_columns)

## "" when v survives JSON export/import as itself, else why
## not (editor_meta values; cells have their own simulation).
## Ints in the exact-double range are fine even though JSON
## reads them back as floats — the value is the same number.
static func _meta_json_issue(v: Variant, path: String,
		ancestors: Array = [],
		memo: Dictionary = {}) -> String:
	if v == null or v is bool:
		return ""
	if v is String:
		# No NUL check: a Godot String cannot hold one
		# (String.chr(0) is U+FFFD plus an engine error,
		# so the old check flagged every legitimate �).
		return ""
	if v is int:
		return "" if v <= 9007199254740991 and v >= -9007199254740991 \
			else "%s is an int past the exact JSON range" % path
	if v is float:
		if not is_finite(v):
			return "%s is not a finite number" % path
		# -0.0 rides as the text "-0.0" (cells coerce it
		# back, meta import does not), so it returns as a
		# String — name it like big-int meta.
		if v == 0.0 and 1.0 / v < 0.0:
			return "%s is -0.0, which export writes as text" % path
		return ""
	if v is Array or v is Dictionary:
		for anc in ancestors:
			if is_same(v, anc):
				return "%s is cyclic" % path
		if ancestors.size() >= 64:
			return "%s is nested too deep" % path
		# Shared substructure (a DAG in editor_meta) was
		# re-walked once per path: a 22-level DAG hung the
		# export report. A container proven clean at this
		# depth or deeper stays clean here (the depth cap
		# was already judged from there); the bucket ring
		# bounds identical-shape distinct containers.
		var bucket := DatumValue._visited_bucket(v)
		var proven: Array = memo.get(bucket, [])
		for entry in proven:
			if is_same(entry[0], v) \
					and int(entry[1]) >= ancestors.size():
				return ""
		ancestors.append(v)
		var issue := ""
		if v is Dictionary:
			var d_keys: Array = (v as Dictionary).keys()
			var d_vals: Array = (v as Dictionary).values()
			for i in d_keys.size():
				if not (d_keys[i] is String):
					issue = "%s has a non-string key %s" % [path, _bounded_text(d_keys[i])]
					break
				issue = _meta_json_issue(d_vals[i],
					path + "." + str(d_keys[i]), ancestors, memo)
				if issue != "": break
		else:
			for i in (v as Array).size():
				issue = _meta_json_issue((v as Array)[i],
					"%s[%d]" % [path, i], ancestors, memo)
				if issue != "": break
		ancestors.remove_at(ancestors.size() - 1)
		if issue == "":
			proven.append([v, ancestors.size()])
			if proven.size() > 256:
				proven.pop_front()
			memo[bucket] = proven
		return issue
	return "%s is a %s, which JSON export writes as text" % [path, type_string(typeof(v))]

func _export_report(format: String, include_schema: bool,
		p_columns: Variant = null) -> Dictionary:
	var sel := _export_selection(p_columns)
	if not sel.ok:
		return {"ok": false, "error": sel.error, "format": format,
			"include_schema": include_schema, "text": "",
			"issues": [sel.error], "issue_count": 1,
			"exported_rows": 0, "skipped_rows": 0,
			"exported_columns": 0, "skipped_columns": 0,
			"selected_columns": []}
	var is_csv := format == "csv"
	var issues: Array = []
	# No NUL scan: Godot strings cannot hold a NUL (the
	# parser already replaced any \u0000 escape with
	# U+FFFD, named at import), and a legitimate � in a
	# cell round-trips as itself.
	var exported_rows := 0
	var skipped_rows := 0
	var exported_columns := 0
	var skipped_columns := 0
	if is_csv and not include_schema and table_name != "Imported":
		issues.append("Plain CSV does not carry table_name '%s'; "
			% _bounded_text(table_name)
			+ "import will name it 'Imported'")
	if is_csv and not include_schema and not editor_meta.is_empty():
		issues.append("Plain CSV does not carry editor_meta; "
			+ "import will have empty table metadata")
	elif not editor_meta.is_empty():
		# Meta rides as JSON in both schema formats; a value with no JSON
		# form (Vector2, Color, NaN, a cyclic dict, an int past 2^53) would
		# otherwise come back as a string under a green report. Name it
		# instead of losing it silently.
		for mk in editor_meta.keys():
			if not (mk is String):
				issues.append("editor_meta key %s is not a string; it will not round-trip as the same key" % _bounded_text(mk))
			var missue := _meta_json_issue(editor_meta[mk],
				"editor_meta." + _name_text(mk))
			if missue != "":
				issues.append(missue
					+ "; it will not round-trip as the same value")
		# Junk known keys are dropped/normalized on import, so
		# they do not round-trip either (validate() names them).
		if editor_meta.has("locked") and not (editor_meta["locked"] is bool):
			issues.append("editor_meta locked is not a bool; import will drop it")
		if editor_meta.has("cond_rules"):
			# Judge rules against the selection, not every
			# column: editor_meta rides whole but the imported
			# table holds only the selected columns, so a rule
			# naming an unselected column drops on import
			# (the report said ok, import dropped it).
			var meta_names: Array = []
			for n in sel.names: meta_names.append(str(n))
			for cissue in _clean_cond_rules(editor_meta["cond_rules"],
					meta_names, true)[1]:
				issues.append("editor_meta " + str(cissue)
					+ "; import will drop it")
	# Schema scan. sim_cols: [column, name] pairs whose cells are
	# worth simulating — first definition of each name, and only
	# columns import would actually recreate; a column already
	# named as not round-tripping does not also flag every cell.
	var sim_cols: Array = []
	var name_set := {}
	for c in columns:
		if c is Dictionary:
			name_set[_name_text(c.get("name", ""))] = true
	var seen_lower := {}
	for sel_i in sel.indices:
		var c = columns[int(sel_i)]
		if not (c is Dictionary):
			skipped_columns += 1
			issues.append("Column entry is not an object; "
				+ "skipped in export")
			continue
		exported_columns += 1
		var cname := _name_text(c.get("name", ""))
		for k in c.keys():
			if not (k is String or k is StringName) \
					or str(k) not in COLUMN_FIELDS:
				issues.append("Column %s: unknown field %s; "
					% [cname, _bounded_text(k)]
					+ "dropped on import")
		var ctype := _name_text(c.get("type", ""))
		var importable := true
		if c.has("name") and not (c["name"] is String
				or c["name"] is StringName):
			issues.append("Column name is not a string: %s; "
				% _bounded_text(c["name"])
				+ "will not round-trip")
			importable = false
		elif cname.strip_edges().is_empty():
			issues.append("Column with empty name; "
				+ "will not round-trip")
			importable = false
		elif not cname.is_valid_identifier():
			issues.append("Column %s: name is not a valid "
				% cname + "identifier; will not round-trip")
			importable = false
		elif DatumText._identity_key(cname) == "id":
			# Any case: importers drop Id/ID too, so an exact
			# compare reported a green export that lost the
			# column (and its cells) on re-import.
			issues.append("Column '%s' conflicts with the row id; "
				% cname + "will not round-trip")
			importable = false
		if seen_lower.has(DatumText._identity_key(cname)):
			issues.append("Duplicate column name: %s; "
				% cname + "will not round-trip")
			importable = false
		seen_lower[DatumText._identity_key(cname)] = true
		if not TYPES.has(ctype):
			issues.append("Column %s: unknown type %s; "
				% [cname, _bounded_text(c.get("type", ""))]
				+ "will not round-trip")
			importable = false
		elif ctype == "array" \
				and not ELEMENT_TYPES.has(element_type_of(c)):
			issues.append("Column %s: unknown element type %s; "
				% [cname, element_type_of(c)]
				+ "will not round-trip")
			importable = false
		else:
			var schema_issue := _column_schema_issue(c)
			if schema_issue != "":
				issues.append("Column %s: %s; "
					% [cname, schema_issue]
					+ "will not round-trip")
				importable = false
			elif importable:
				var refusal := _column_import_refusal(c,
					not (is_csv and not include_schema))
				if refusal != "":
					issues.append("Column %s: %s; "
						% [cname, refusal]
						+ "will not round-trip")
					importable = false
		var enumish := ctype == "enum" or (ctype == "array"
			and element_type_of(c) == "enum") or (ctype == "array"
			and element_type_of(c) == "array"
			and inner_type_of(c) == "enum")
		var opts = c.get("options", [])
		if enumish and opts is Array:
			var seen_opts := {}
			for o in opts:
				if not (o is String or o is StringName):
					issues.append("Column %s: enum option is "
						% cname + "not a string: %s; "
						% _bounded_text(o)
						+ "will not round-trip")
					importable = false
				elif seen_opts.has(DatumText._decomposed(str(o))):
					issues.append("Column %s: duplicate enum "
						% cname + "option %s; "
						% _bounded_text(o)
						+ "will not round-trip")
					importable = false
				seen_opts[DatumText._decomposed(str(o))] = true
		if not importable:
			continue
		if is_csv and not include_schema:
			# The header carries name/type/element/options/ref
			# target only; everything else schema-shaped is loss.
			var lost: Array = []
			if _flag(c, "required"): lost.append("required")
			for k in ["min", "max", "max_length", "min_items",
					"max_items"]:
				if c.has(k): lost.append(k)
			if c.has("pattern") and _name_text(c["pattern"]) != "":
				lost.append("pattern")
			if _flag(c, "unique"): lost.append("unique")
			if _flag(c, "unique_rows"): lost.append("unique_rows")
			if c.has("category") and _name_text(c["category"]) != "":
				lost.append("category")
			if c.has("display_name") and _name_text(c["display_name"]) != "":
				lost.append("display_name")
			if c.has("default"):
				var dres := coerce(c["default"], c)
				var type_default = _column_default(c)
				if not dres.ok or not _values_equal(
						dres.value, type_default):
					lost.append("default")
			if ctype != "array" and c.has("element_type") \
					and _name_text(c["element_type"]) != "":
				lost.append("element_type")
			if ctype != "ref" and not (ctype == "array"
					and element_type_of(c) == "ref") and not (
					ctype == "array" and element_type_of(c) == "array"
					and inner_type_of(c) == "ref") \
					and c.has("ref_table") \
					and _name_text(c["ref_table"]) != "":
				lost.append("ref_table")
			if not enumish and opts is Array and not opts.is_empty():
				lost.append("options")
			if not lost.is_empty():
				issues.append("Column %s: plain CSV does not "
					% cname + "carry: " + ", ".join(lost))
		else:
			# Schema-carrying formats: fields import would drop.
			for k in ["element_type", "ref_table", "pattern", "category", "inner_type", "display_name"]:
				if c.has(k) and not (c[k] is String
						or c[k] is StringName):
					issues.append("Column %s: %s is not a "
						% [cname, k] + "string: %s; "
						% _bounded_text(c[k])
						+ "dropped on import")
			if c.has("display_name") and (c["display_name"] is String
					or c["display_name"] is StringName) \
					and (str(c["display_name"]).strip_edges().is_empty()
						or str(c["display_name"]).contains("\n")
						or str(c["display_name"]).contains("\r")):
				issues.append("Column %s: display_name is not a "
					% cname + "non-empty one-line string: %s; "
					% _bounded_text(c["display_name"])
					+ "dropped on import")
			for k in ["required", "unique", "unique_rows"]:
				if c.has(k) and not (c[k] is bool):
					issues.append("Column %s: %s is not a bool: "
						% [cname, k] + "%s; dropped on import"
						% _bounded_text(c[k]))
			for k in ["min", "max"]:
				if c.has(k) and not _bound_value(c[k]).ok:
					issues.append("Column %s: %s is not a finite "
						% [cname, k] + "number: %s; "
						% _bounded_text(c[k])
						+ "dropped on import")
			for k in ["max_length", "min_items", "max_items"]:
				if c.has(k):
					var kv = c[k]
					if kv is String and kv.strip_edges().is_valid_int() \
							and _int_string_in_range(
								kv.strip_edges()):
						kv = kv.strip_edges().to_int()
					if not _is_int_setting(kv) or int(kv) < 0:
						issues.append("Column %s: %s is not a "
							% [cname, k]
							+ "non-negative integer: %s; "
							% _bounded_text(c[k])
							+ "dropped on import")
			if c.has("default"):
				var dres := coerce(c["default"], c)
				if not dres.ok:
					issues.append("Column %s: bad default: %s; "
						% [cname, dres.error]
						+ "dropped on import")
		if c.has("options") and not (opts is Array):
			issues.append("Column %s: options is not an array; "
				% cname + "dropped on import")
			continue  # cells cannot be simulated against it
		# Default cell text once per column: a missing cell
		# re-coerced the default and re-rendered its text
		# for every row that lacked the column.
		var sim_plan := _exact_plan(c)
		sim_cols.append([c, cname,
			_csv_cell_text(_default_view(c), c, sim_plan)
				if is_csv else "",
			sim_plan])
	# Row scan: identity first (ids are trimmed on import, so
	# " a " and "a" collapse into one row there), then cells.
	var seen_ids := {}
	for r in rows:
		if not (r is Dictionary):
			skipped_rows += 1
			issues.append("Row entry is not an object; "
				+ "skipped in export")
			continue
		exported_rows += 1
		var rid := _name_text(r.get("id", ""))
		var trimmed := rid.strip_edges()
		if r.has("id") and not (r["id"] is String
				or r["id"] is StringName):
			issues.append("Row id is not a string: %s; "
				% _bounded_text(r["id"])
				+ "exported as '%s'" % rid)
		if trimmed.is_empty():
			issues.append("Row with empty id; dropped on import")
		else:
			if rid != trimmed:
				issues.append("Row id '%s' has surrounding "
					% rid + "whitespace; trimmed to '%s' "
					% trimmed + "on import")
			if seen_ids.has(DatumText._identity_key(trimmed)):
				var first_id := str(
					seen_ids[DatumText._identity_key(trimmed)])
				issues.append("Duplicate row id: %s; later row "
					% trimmed + "dropped on import"
					if first_id == trimmed else
					_case_variant_error(trimmed, first_id)
					+ "; later row dropped on import")
			else:
				seen_ids[DatumText._identity_key(trimmed)] = trimmed
		if is_csv:
			var id_formula := _csv_formula_issue(rid,
				"Row id %s" % _bounded_text(rid))
			if id_formula != "": issues.append(id_formula)
		for k in r.keys():
			if k != "id" and k != "values":
				issues.append("Row %s: unknown field %s; "
					% [rid, _bounded_text(k)]
					+ "dropped in export")
		var vals = r.get("values", {})
		if not (vals is Dictionary):
			issues.append("Row %s: values is not an object; "
				% rid + ("exported as column defaults" if is_csv
					else "exported as empty values"))
			continue
		var val_keys: Array = (vals as Dictionary).keys()
		for k in val_keys:
			if not name_set.has(_name_text(k)):
				issues.append("Row %s: unknown column %s; "
					% [rid, _bounded_text(k)]
					+ ("dropped in CSV export" if is_csv
						else "written but dropped on import"))
		for pair in sim_cols:
			var c: Dictionary = pair[0]
			var cn: String = pair[1]
			if not (vals as Dictionary).has(cn):
				if is_csv:
					issues.append("Row %s: missing value for %s; "
						% [rid, cn]
						+ "column default exported")
					var def_formula := _csv_formula_issue(
						str(pair[2]), "Row %s, %s" % [rid, cn])
					if def_formula != "":
						issues.append(def_formula)
				else:
					# JSON writes no key for a missing cell and
					# import fills the default with an issue;
					# the report called that a clean round-trip
					# while the CSV report named the same row.
					issues.append("Row %s: missing value for %s; "
						% [rid, cn]
						+ "import will fill the column default")
				continue
			var v = (vals as Dictionary)[cn]
			# Cell text once: the formula check and the
			# read-back simulation each rendered it (an
			# array/struct cell JSON-stringified twice).
			var cell_text := _csv_cell_text(v, c, pair[3]) if is_csv else ""
			if is_csv:
				var formula_issue := _csv_formula_issue(
					cell_text, "Row %s, %s" % [rid, cn])
				if formula_issue != "":
					issues.append(formula_issue)
			# Stored-exact cells skip the orig coerce
			# (validate()'s plan judgement): coerce(v)
			# returns v itself for them, and an array
			# cell paid the full element walk twice —
			# once here, once reading the text back.
			var plan: Array = pair[3]
			var kind := int(plan[0])
			var orig_ok := false
			var orig_value: Variant = v
			if kind == 10:
				if v is Array and int(plan[1]) != 0:
					orig_ok = true
					for item in v:
						if not _exact_scalar(item,
								int(plan[1]), plan[2]):
							orig_ok = false
							break
			elif kind == 3 and v is int:
				orig_ok = true
				orig_value = float(v)
			elif _exact_kind_value(v, kind, plan[1], plan[2]):
				orig_ok = true
			if not orig_ok:
				var orig := coerce(v, c)
				if not orig.ok:
					issues.append("Row %s, %s: %s; will not "
						% [rid, cn, orig.error] + "round-trip")
					continue
				orig_value = orig.value
			# Simulate the exported form reading back: a stored
			# form coerce() accepts can still export as text
			# import refuses (a canonical value whose text
			# form does not parse back to it).
			# Already-exact scalar kinds read back as themselves
			# by construction (string/enum/ref text is the value,
			# int/bool text parses exact, float text is the
			# exact _float_text form, StringName rides as its
			# text), so their simulation was a coerce call and
			# a result Dictionary per cell for a foregone
			# conclusion — most of a big report's cost.
			if orig_ok and kind in [1, 2, 3, 4, 5, 9, 11]:
				continue
			var back: Dictionary
			if is_csv:
				back = coerce(cell_text, c)
			else:
				back = coerce(_json_value(v), c)
			if not back.ok or not _values_equal(
					back.value, orig_value):
				issues.append("Row %s, %s: value %s exports in "
					% [rid, cn, _bounded_text(v)]
					+ "a form that does not read back as the "
					+ "same value; will not round-trip")
	return {"ok": issues.is_empty(),
		"error": "" if issues.is_empty() else
			"%d export %s; first: %s"
				% [issues.size(), DatumText.plural(issues.size(), "issue", "issues"), issues[0]],
		"format": format, "include_schema": include_schema,
		"text": to_csv(include_schema, p_columns) if is_csv else to_json(p_columns),
		"issues": issues, "issue_count": issues.size(),
		"exported_rows": exported_rows,
		"skipped_rows": skipped_rows,
		"exported_columns": exported_columns,
		"skipped_columns": skipped_columns,
		"selected_columns": sel.names}

## JSON keeps the full schema (constraints, defaults, ref_table);
## CSV now carries it too via the schema line (see to_csv).
## JSON text. p_columns selects the exported columns (see
## _export_selection: null = all, [] = ids only); an invalid
## selection returns "" — use to_json_report for the named error.
func to_json(p_columns: Variant = null) -> String:
	var sel := _export_selection(p_columns)
	if not sel.ok: return ""
	var cols := _schema_columns(sel.indices)
	var out_rows := []
	for r in rows:
		if not (r is Dictionary): continue
		var vals := {}
		var stored = r.get("values",{})
		if stored is Dictionary:
			if p_columns == null:
				# Keys/values by index (no per-cell hash lookup)
				# and a scalar fast path: null/String/bool and
				# ints within 2^53 are exactly what _json_value
				# returns for them, and a String key is exactly
				# its _name_text — skipping both calls per cell
				# is most of a 50k-row export's GDScript time.
				# Everything else (floats, containers, big ints,
				# corrupt keys/values) takes the full path.
				var s_keys: Array = (stored as Dictionary).keys()
				var s_vals: Array = (stored as Dictionary).values()
				for i in s_keys.size():
					var k = s_keys[i]
					var v = s_vals[i]
					vals[k if k is String else _name_text(k)] = v \
						if v == null or v is String or v is bool \
						or (v is int and v <= 9007199254740991 \
						and v >= -9007199254740991) \
						else _json_value(v)
			else:
				for cname in sel.names:
					if stored.has(cname):
						vals[cname] = _json_value(stored[cname])
		var rid = r.get("id", "")
		out_rows.append({"id": rid if rid is String \
			else _name_text(rid), "values": vals})
	var data := {"table_name": table_name, "columns": cols,
		"rows": out_rows}
	# Non-empty metadata always rides along (cond_rules/locked
	# must survive an export/import cycle); empty is the default
	# on import, so omitting it keeps old exports byte-identical.
	if not editor_meta.is_empty():
		data["editor_meta"] = _json_value(editor_meta)
	return DatumText.json_stringify(data, "\t") + "\n"

static func _json_value(v: Variant, depth: int = 0,
		ancestors: Array = [],
		budget: Dictionary = {}) -> Variant:
	return DatumText._json_value(v, depth, ancestors, budget)

## Foreign JSON (Unreal's Datum JSON is an array of row
## objects keyed by "Name"; plain tools write [{id, …}, …] or
## {row_id: {…}, …}): columns are the union of keys in
## first-seen order, types inferred from the values (the XLSX
## rule), labels cleaned to identifiers with the original as
## display_name. entries: [[rid or null, values Dictionary],
## …] — a null rid synthesizes row_1, row_2, … (named, and
## flagged synthesized_ids so merge can refuse invented keys).
static func _from_json_foreign(entries: Array,
		issues: Array) -> Dictionary:
	var t := DatumTable.new()
	t.table_name = "Imported"
	var key_order: Array = []
	var key_values := {}
	for entry in entries:
		var vals: Dictionary = entry[1]
		for k in vals.keys():
			var key := str(k)
			if not key_values.has(key):
				key_values[key] = []
				key_order.append(key)
			if vals[k] != null:
				key_values[key].append(vals[k])
	var inferred := {}
	var col_for_key := {}
	var field_map_for_key := {}
	var seen_names := {}
	for key in key_order:
		var spec := _infer_json_spec(key_values[key])
		var col_name := _clean_import_name(key)
		var display := _import_display_label(key) \
			if col_name != key else ""
		if DatumText._identity_key(col_name) == "id":
			col_name = "id_value"
			display = _import_display_label(key)
			issues.append(("JSON key '%s' conflicts with the "
				+ "row id; imported as 'id_value'")
				% _bounded_text(key))
		elif col_name != key:
			# An empty key has no label to keep (it would otherwise store
			# display_name "" and import an invalid table) and a newline key
			# keeps only its one-line form; the issue says which.
			issues.append(("JSON key '%s' is not a valid "
				+ "identifier; imported as '%s'")
				% [_bounded_text(key), col_name]
				+ _import_label_note(key, display))
		for field_issue in spec.get("field_issues", []):
			issues.append("JSON key '%s': %s"
				% [_bounded_text(key), str(field_issue)])
		if seen_names.has(DatumText._identity_key(col_name)):
			var base := col_name
			var n := 2
			while seen_names.has(DatumText._identity_key(base + "_%d" % n)):
				n += 1
			col_name = base + "_%d" % n
			issues.append(("JSON key '%s' duplicates an "
				+ "earlier column; imported as '%s'")
				% [_bounded_text(key), col_name])
		seen_names[DatumText._identity_key(col_name)] = true
		var err := t._add_column(col_name, str(spec.type),
			false, [], str(spec.get("element_type", "string")),
			"", false, "", "", spec.get("fields", []), "",
			true)
		if err != "":
			issues.append("JSON key '%s': %s"
				% [_bounded_text(key), err])
			continue
		if display != "":
			t.columns[t.columns.size() - 1]["display_name"] = display
		col_for_key[key] = col_name
		if spec.has("field_map"):
			field_map_for_key[key] = spec.field_map
		inferred[col_name] = str(spec.type)
	var defaults := {}
	for c in t.columns:
		defaults[str(c.name)] = _default_view(c)
	var seen_ids := {}
	var synthesized := false
	var synth := 0
	for entry in entries:
		var rid = entry[0]
		if rid == null:
			synthesized = true
			synth += 1
			rid = "row_%d" % synth
			while seen_ids.has(DatumText._identity_key(str(rid))):
				synth += 1
				rid = "row_%d" % synth
		rid = str(rid).strip_edges()
		if rid == "":
			issues.append("JSON row id is empty; row skipped")
			continue
		if seen_ids.has(DatumText._identity_key(rid)):
			var first_id := str(seen_ids[DatumText._identity_key(rid)])
			issues.append("JSON duplicate row id '%s'; row skipped"
				% _bounded_text(rid) if first_id == rid else
				"JSON row id '%s' differs only by case or unicode composition from "
				% _bounded_text(rid)
				+ "'%s'; row skipped" % _bounded_text(first_id))
			continue
		seen_ids[DatumText._identity_key(rid)] = rid
		var vals := {}
		var refused := {}
		var src: Dictionary = entry[1]
		for key in col_for_key.keys():
			var col_name := str(col_for_key[key])
			if not src.has(key) or src[key] == null:
				var d = defaults[col_name]
				vals[col_name] = _deep_copy(d)
				# Sparse foreign rows store the default on
				# import, but the file supplied nothing here:
				# mark it refused so merge_json keeps the
				# existing cell (named) instead of resetting
				# it to the default under ok=true, like a
				# missing strict-JSON value / sparse XLSX cell.
				refused[col_name] = \
					"missing value in source row" \
					if not src.has(key) \
					else "null value in source row"
				continue
			var col: Dictionary = t.get_column(col_name)
			var value = src[key]
			if str(col.type) == "string" \
					and not (value is String):
				if value is Array or value is Dictionary:
					value = JSON.stringify(value)
				elif (value is float or value is int) \
						and float(value) == floor(float(value)) \
						and absf(float(value)) \
							<= 9007199254740991.0:
					value = DatumCoerce._integral_float_text(float(value))
				else:
					value = str(value)
			if value is Dictionary \
					and field_map_for_key.has(key):
				# Struct values rename through the same map
				# the schema was cleaned with (see
				# _infer_json_spec); without this every
				# renamed field read as unknown and the
				# whole struct zeroed.
				var fmap: Dictionary = field_map_for_key[key]
				var renamed := {}
				for fk in (value as Dictionary).keys():
					renamed[str(fmap.get(str(fk), str(fk)))] \
						= value[fk]
				value = renamed
			var res := coerce(value, col)
			if res.ok:
				vals[col_name] = res.value
			else:
				issues.append("JSON row '%s', %s: %s"
					% [_bounded_text(rid), col_name, res.error])
				refused[col_name] = str(res.error)
				var d2 = defaults[col_name]
				vals[col_name] = _deep_copy(d2)
		t.rows.append({"id": rid, "values": vals})
		if not refused.is_empty():
			t._import_refused_cells[rid] = refused
	if synthesized:
		issues.append("JSON rows carry no 'id'/'Name' key; "
			+ "row ids synthesized as row_1, row_2, …")
	t._index_size = -1
	issues.append_array(t.validate())
	return {"ok": issues.is_empty(),
		"error": "" if issues.is_empty() else str(issues[0]),
		"table": t, "issues": _cap_issues(issues),
		"inferred": inferred,
		"synthesized_ids": synthesized}

## Column spec for one foreign JSON key from its non-null
## values: one kind wins (bool/int/float/string, array of a
## scalar kind, struct of scalar/array fields); mixed kinds
## land as string so nothing is silently retyped.
static func _infer_json_spec(values: Array) -> Dictionary:
	if values.is_empty():
		return {"type": "string"}
	var kind := ""
	for v in values:
		var k := "string"
		if v is bool:
			k = "bool"
		elif v is float or v is int:
			# -0.0 is float kind: int has no sign, so
			# inferring int stored +0 and a merge then
			# overwrote a float cell with it, ok=true.
			k = "int" if float(v) == floor(float(v)) \
				and absf(float(v)) <= 9007199254740991.0 \
				and not (float(v) == 0.0 \
					and 1.0 / float(v) < 0.0) \
				else "float"
		elif v is Array:
			k = "array"
		elif v is Dictionary:
			k = "struct"
		if kind == "":
			kind = k
		elif kind != k:
			if kind in ["int", "float"] and k in ["int", "float"]:
				kind = "float"
			else:
				return {"type": "string"}
	if kind == "array":
		var elems: Array = []
		for v in values:
			for e in v:
				if e != null:
					elems.append(e)
		var espec := _infer_json_spec(elems)
		var et := str(espec.type)
		if et not in ["bool", "int", "float", "string"]:
			# Array of structs/arrays has no Datum element
			# type; JSON text keeps every value readable
			# instead of coercing elements to "".
			return {"type": "string"}
		return {"type": "array", "element_type": et}
	if kind == "struct":
		var field_order: Array = []
		var field_values := {}
		for v in values:
			for fk in (v as Dictionary).keys():
				var fname := str(fk)
				if not field_values.has(fname):
					field_values[fname] = []
					field_order.append(fname)
				if v[fk] != null:
					field_values[fname].append(v[fk])
		var fields: Array = []
		var seen_fields := {}
		# Original field name -> stored field name, plus the
		# rename/collision issues: the schema cleaned field
		# names ("HP Value" -> HP_Value) but row values kept
		# the original keys, so coerce rejected the whole
		# struct and even valid fields zeroed. The caller
		# renames values through this map; a collision
		# ("HP Value" beside "HP_Value", or two labels that
		# clean alike) dedupes with a named issue instead of
		# silently dropping the later field.
		var field_map := {}
		var field_issues: Array = []
		for fname in field_order:
			var fspec := _infer_json_spec(field_values[fname])
			var ft := str(fspec.type)
			if ft not in ["bool", "int", "float", "string"]:
				# A nested struct/array field would coerce
				# to ""; JSON text for the whole column
				# keeps the nested values.
				return {"type": "string"}
			var clean := _clean_import_name(fname)
			if clean != fname:
				field_issues.append(("struct field '%s' is "
					+ "not a valid identifier; imported as '%s'")
					% [_bounded_text(fname), clean])
			if seen_fields.has(DatumText._identity_key(clean)):
				var base := clean
				var n := 2
				while seen_fields.has(
						DatumText._identity_key(base + "_%d" % n)):
					n += 1
				clean = base + "_%d" % n
				field_issues.append(("struct field '%s' "
					+ "duplicates an earlier field; imported "
					+ "as '%s'")
					% [_bounded_text(fname), clean])
			seen_fields[DatumText._identity_key(clean)] = true
			field_map[fname] = clean
			fields.append({"name": clean, "type": ft})
		if fields.is_empty():
			return {"type": "string"}
		return {"type": "struct", "fields": fields,
			"field_map": field_map,
			"field_issues": field_issues}
	return {"type": kind}

## JSON Lines row texts, or [] when the text is not one
## object per line (at least two: a single object parses
## as plain JSON and never reaches here).
static func _json_lines_objects(text: String) -> Array:
	var out: Array = []
	for raw_line in text.split("\n"):
		var line := str(raw_line).strip_edges()
		if line == "":
			continue
		var probe := JSON.new()
		if probe.parse(line) != OK \
				or not (probe.data is Dictionary):
			return []
		out.append(line)
	return out if out.size() >= 2 else []

## Entries ([rid or null, values], …) from an array of
## foreign row objects: the id/Name key is the row id.
## An Airtable record ({id, fields: {…}, createdTime})
## carries its values under "fields"; unwrapping only
## that exact shape keeps a real struct column named
## fields (beside other data) untouched.
static func _json_entries_from_items(items: Array,
		issues: Array) -> Array:
	var entries: Array = []
	var fields_named := false
	var mongo_named := false
	for i in items.size():
		var item = items[i]
		if not (item is Dictionary):
			issues.append("JSON row %d is not an object; "
				% (i + 1) + "skipped")
			continue
		var vals: Dictionary = (item as Dictionary).duplicate()
		var rid = null
		for key in vals.keys():
			if str(key).to_lower() == "id" or str(key) == "Name":
				rid = vals[key]
				vals.erase(key)
				break
		# MongoDB exports key rows by _id (a string/number,
		# or Extended JSON {"$oid": "…"}): with no id/Name
		# beside it, _id is the row id — synthesizing
		# row_1… over the real keys lost every merge key.
		# Beside a real id it stays an ordinary column.
		if rid == null and vals.has("_id"):
			var mongo = vals["_id"]
			if mongo is Dictionary \
					and (mongo as Dictionary).size() == 1 \
					and mongo.get("$oid") is String:
				mongo = mongo["$oid"]
			if mongo is String or mongo is float \
					or mongo is int:
				rid = mongo
				vals.erase("_id")
				if not mongo_named:
					mongo_named = true
					issues.append("JSON row ids read " \
						+ "from '_id' (MongoDB shape)")
		if rid != null and vals.has("_id") \
				and vals["_id"] is Dictionary \
				and (vals["_id"] as Dictionary).size() == 1 \
				and vals["_id"].get("$oid") is String:
			# Beside a real id, an $oid wrapper still
			# reads as the text it wraps, not a struct
			# column named 'oid'.
			vals["_id"] = vals["_id"]["$oid"]
		if vals.get("fields") is Dictionary:
			var airtable := true
			for key in vals.keys():
				if str(key) not in ["fields", "createdTime"]:
					airtable = false
			if airtable:
				vals = (vals["fields"] as Dictionary).duplicate()
				if not fields_named:
					fields_named = true
					issues.append("JSON record values read "
						+ "from each record's 'fields' object "
						+ "(Airtable shape); 'createdTime' "
						+ "is not imported")
		if rid != null and not (rid is String):
			if (rid is float or rid is int) \
					and float(rid) == floor(float(rid)):
				# int(1e20) wraps to int64-min: a huge
				# numeric id silently became the row id
				# "-9223372036854775808", ok=true. Past
				# the int64 range there is no honest id
				# text to invent, so the row is refused
				# by name and the rest still import.
				if float(rid) < -9223372036854775808.0 \
						or float(rid) \
						>= 9223372036854775808.0:
					issues.append(("JSON row %d: numeric "
						+ "id %s is outside the 64-bit "
						+ "integer range; row skipped "
						+ "(quote the id as text to keep it)")
						% [i + 1, _bounded_text(rid)])
					continue
				rid = DatumCoerce._integral_float_text(float(rid))
			else:
				# A bool/array/object/fractional id has
				# no honest id text either: str() invented
				# "true", "[1, 2]" or "{...}" as the row
				# key under ok=true (the strict Datum
				# path refuses the same shapes by name).
				issues.append(("JSON row %d: id is not a "
					+ "string or whole number: %s; row "
					+ "skipped (quote the id as text to "
					+ "keep it)")
					% [i + 1, _bounded_text(rid)])
				continue
		entries.append([rid, vals])
	return entries

## True for an array of arrays whose first row is a text
## header (Sheets "values" / pandas values shape).
static func _json_is_grid(items: Array) -> bool:
	if items.is_empty() or not (items[0] is Array) \
			or (items[0] as Array).is_empty():
		return false
	for cell in items[0]:
		if not (cell is String):
			return false
	for row in items:
		if not (row is Array):
			return false
	return true

## Keys of `data` holding a row array (objects or a
## header-first grid). Any key counts — {"entries": [...]},
## {"weapons": [...]} and GraphQL's field name are the
## same shape as {"rows": [...]} and refused whole before.
## An empty array counts only under a known wrapper key,
## or as the object's only array with no object siblings
## ({"weapons": []} is an empty table; {"tags": [],
## "sword": {...}} is a keyed table, not an empty one).
static func _json_wrapper_candidates(data: Dictionary) -> Array:
	var known := ["rows", "data", "items", "records",
		"results", "result", "values", "entries", "list",
		"payload", "response"]
	var has_dict_sibling := false
	for k in data.keys():
		if data[k] is Dictionary:
			has_dict_sibling = true
	var out: Array = []
	for k in data.keys():
		# A truncated Datum export (columns, no rows) is
		# not a wrapper: its schema is not row data.
		if str(k).to_lower() == "columns":
			continue
		var cand = data[k]
		if not (cand is Array):
			continue
		if (cand as Array).is_empty():
			if str(k).to_lower() in known \
					or not has_dict_sibling:
				out.append(str(k))
			continue
		if _json_is_grid(cand):
			out.append(str(k))
			continue
		var rows_ok := true
		for item in cand:
			if not (item is Dictionary):
				rows_ok = false
				break
		if rows_ok:
			out.append(str(k))
	return out

## Entries from a header-first grid: an id/Name/---/blank
## first header cell makes column 0 the row id, otherwise
## ids synthesize like other foreign shapes. Short rows
## leave keys absent (merge keeps existing), extra cells
## are named, a repeated header name keeps its first
## column and is named.
static func _json_entries_from_grid(items: Array,
		issues: Array) -> Array:
	var header: Array = items[0]
	var id_first := str(header[0]).strip_edges().to_lower() \
			in ["id", "name", "---", ""]
	var keys: Array = []
	var seen_keys := {}
	for hi in range(1 if id_first else 0, header.size()):
		var key := str(header[hi])
		if seen_keys.has(key):
			issues.append(("JSON grid header '%s' repeats; "
				+ "only its first column imports")
				% _bounded_text(key))
			keys.append(null)
			continue
		seen_keys[key] = true
		keys.append(key)
	var entries: Array = []
	for ri in range(1, items.size()):
		var row: Array = items[ri]
		if row.size() > header.size():
			issues.append(("JSON grid row %d: %d extra %s "
				+ "beyond the header ignored")
				% [ri + 1, row.size() - header.size(),
					DatumText.plural(row.size() - header.size(),
						"cell", "cells")])
		var vals := {}
		var first := 1 if id_first else 0
		for ki in keys.size():
			if keys[ki] == null or first + ki >= row.size():
				continue
			vals[str(keys[ki])] = row[first + ki]
		var rid = row[0] if id_first and not row.is_empty() \
				else null
		if rid != null and not (rid is String):
			if (rid is float or rid is int) \
					and float(rid) == floor(float(rid)) \
					and float(rid) >= -9223372036854775808.0 \
					and float(rid) < 9223372036854775808.0:
				rid = DatumCoerce._integral_float_text(float(rid))
			else:
				issues.append(("JSON grid row %d: id is not "
					+ "a string or whole number: %s; row "
					+ "skipped") % [ri + 1, _bounded_text(rid)])
				continue
		entries.append([rid, vals])
	return entries

static func from_json(text: String) -> Dictionary:
	var separators := _line_separators_normalized(text)
	if int(separators[1]) > 0:
		return _with_line_separator_issue(
			from_json(str(separators[0])),
			int(separators[1]))
	# Python json.dump NaN/Infinity literals and JSONC
	# comments refused the whole file; rewrite them
	# outside strings (null / spaces) and name the counts
	# in issues below, like every other import loss.
	var foreign := DatumJsonGuard._json_foreign_rewrite(
		text.trim_prefix("\ufeff"))
	var clean_text := str(foreign[0])
	var foreign_issues := []
	if int(foreign[1]) > 0:
		foreign_issues.append(("%d NaN/Infinity %s imported "
			+ "as empty (null): Datum cells cannot store a "
			+ "non-finite number") % [int(foreign[1]),
			DatumText.plural(int(foreign[1]), "value", "values")])
	if int(foreign[2]) > 0:
		foreign_issues.append(("%d JSON %s skipped "
			+ "(JSONC-style // or /* */ comments)")
			% [int(foreign[2]),
			DatumText.plural(int(foreign[2]), "comment", "comments")])
	var guarded := _guard_json_exponents(clean_text)
	# \u0000 / unpaired-surrogate escapes rewrite to
	# \ufffd before the parser
	# sees them (its own replacement, minus the Unicode
	# error spam); the loss is named in issues below.
	var nul := DatumJsonGuard._json_nul_replaced(str(guarded[0]))
	var json := JSON.new()
	if json.parse(str(nul[0])) != OK:
		# JSON Lines (.jsonl / NDJSON: one row object per
		# line, the shape log/data exports write) refused
		# whole as "Not valid JSON". Every non-blank line
		# an object is unambiguous, so read it as the array
		# of row objects it is; anything else keeps the
		# original parse error.
		var lines := _json_lines_objects(str(nul[0]))
		if not lines.is_empty():
			var lined := from_json("[" + ",".join(lines) + "]")
			if not foreign_issues.is_empty() \
					and lined.get("table") != null:
				var merged: Array = foreign_issues.duplicate()
				merged.append_array(lined.issues)
				lined["issues"] = _cap_issues(merged)
				lined["ok"] = false
				lined["error"] = str(merged[0])
			return lined
		# YAML / XML row sets and HTML tables: strict
		# JSON already refused, so converting can only
		# rescue text that imported nothing. The retry
		# re-runs every JSON guard on the converted
		# text; the conversion is named and ok=false.
		var trimmed := clean_text.strip_edges()
		if trimmed.begins_with("<") \
				and trimmed.to_lower().contains("<table"):
			return from_csv(clean_text)
		# A legacy spreadsheet file (SYLK / DIF) handed to
		# the JSON door reads through the CSV peel that
		# converts it, like the HTML table above.
		if DatumCsv._legacy_sheet_shaped(clean_text):
			return from_csv(clean_text)
		var conversions: Array = []
		if trimmed.begins_with("<"):
			conversions.append(["XML",
				DatumJsonGuard._xml_to_json(clean_text)])
		elif DatumJsonGuard._sql_shaped_head(clean_text):
			conversions.append(["SQL INSERT",
				DatumJsonGuard._sql_to_json(clean_text)])
		if DatumJsonGuard._script_shaped_head(clean_text):
			# Before TOML/INI: 'var weapons = {…}' read
			# as a kv key landed the whole table as
			# JSON text in one synthesized row. A []
			# (bare multi-assignment inline tables)
			# falls through to the kv candidate below.
			var script: Array = \
				DatumJsonGuard._script_to_json(clean_text)
			if not script.is_empty():
				conversions.append([str(script[2]), script])
		if conversions.is_empty() \
				and (DatumJsonGuard._kv_shaped_head(
					trimmed.get_slice("\n", 0)) \
				or ((trimmed.begins_with("#") \
					or trimmed.begins_with(";")) \
					and _kv_or_sql_after_comments(
						clean_text))):
			conversions.append(["TOML/INI",
				DatumJsonGuard._kv_to_json(clean_text)])
		if conversions.is_empty() and (trimmed.begins_with("- ") or trimmed == "-" \
				or trimmed.begins_with("---") \
				or trimmed.begins_with("%YAML") \
				or trimmed.begins_with("#") \
				or not DatumJsonGuard._yaml_key_split(
					trimmed.get_slice("\n", 0)).is_empty()):
			conversions.append(["YAML",
				DatumJsonGuard._yaml_to_json(clean_text)])
		for pair in conversions:
			var converted: Array = pair[1]
			if converted.is_empty():
				continue
			var label := str(pair[0])
			if str(converted[0]) == "":
				var cerr := str(converted[1])
				return {"ok": false, "error": cerr,
					"table": null, "issues": [cerr]}
			var retry2 := from_json(str(converted[0]))
			if retry2.get("table") != null:
				var conv_what := "row mappings/elements converted"
				if label == "TOML/INI":
					conv_what = "sections/key=value pairs converted"
				elif label == "SQL INSERT":
					conv_what = "INSERT rows converted"
				elif label in ["Lua", "GDScript"]:
					conv_what = "table literal converted"
				var conv_issue := ("%s read as JSON "
					+ "(%s; types inferred like "
					+ "foreign JSON)") % [label, conv_what]
				if str(converted[1]) != "":
					conv_issue += "; " \
						+ str(converted[1])
				var merged_conv: Array = [conv_issue]
				merged_conv.append_array(
					foreign_issues)
				merged_conv.append_array(retry2.issues)
				retry2["issues"] = _cap_issues(
					merged_conv)
				retry2["ok"] = false
				retry2["error"] = conv_issue
				return retry2
			break
		# Python-repr / JS-literal spellings (single
		# quotes, True/False/None, unquoted keys): strict
		# JSON already refused, so rewriting can only
		# rescue text that imported nothing. The retry
		# re-runs every guard on the rewritten text; the
		# conversion is named and ok=false.
		var literal := DatumJsonGuard._json_literal_rewrite(
			clean_text)
		if int(literal[1]) > 0:
			var retry := from_json(str(literal[0]))
			if retry.get("table") != null:
				var lit_issue := ("Python/JS literal " \
					+ "spellings read as JSON " \
					+ "(single-quoted strings, " \
					+ "True/False/None, unquoted keys; " \
					+ "%d converted)") % int(literal[1])
				var merged_lit: Array = [lit_issue]
				merged_lit.append_array(
					foreign_issues)
				merged_lit.append_array(retry.issues)
				retry["issues"] = _cap_issues(merged_lit)
				retry["ok"] = false
				retry["error"] = lit_issue
				return retry
		var perr := "Not valid JSON (line %d: %s)" % [
			json.get_error_line(), json.get_error_message()]
		return {"ok": false, "error": perr, "table": null,
			"issues": [perr]}
	var issues := foreign_issues.duplicate()
	# Unquoted integers past 2^53 were rounded by the JSON parser
	# itself; the table below holds the rounded values, so say so
	# instead of reporting a clean import of changed data.
	for token in _big_json_ints(clean_text):
		issues.append("JSON integer %s is past exact number range and was rounded on import; quote it as \"%s\" to keep it exact" % [token, token])
	for token in guarded[1]:
		issues.append("JSON number %s is outside the finite number range and changed value on import (overflow/underflow); quote it as \"%s\" to keep it exact text" % [token, token])
	# Duplicate object keys: the parser kept the last value
	# and dropped the rest unnamed (ok=true data loss).
	for dup_key in _duplicate_json_keys(clean_text):
		issues.append("JSON duplicate key \"%s\": the parser kept the last value and dropped the earlier ones" % _bounded_text(dup_key))
	if bool(nul[1]):
		issues.append("JSON string contains a \\u0000 escape, which is not a storable character; imported as U+FFFD")
	if nul.size() > 2 and bool(nul[2]):
		issues.append("JSON string contains an unpaired surrogate escape, which is not a storable character; imported as U+FFFD")
	# Foreign shapes (see _from_json_foreign): an array of row
	# objects, or an object keyed by row id. A Datum export
	# (columns[] + rows[]) keeps the strict path below.
	if json.data is Array:
		if _json_is_grid(json.data):
			return _from_json_foreign(
				_json_entries_from_grid(json.data, issues),
				issues)
		return _from_json_foreign(
			_json_entries_from_items(json.data, issues),
			issues)
	if not (json.data is Dictionary):
		var serr := ("JSON must be a Datum table object "
			+ "(columns[] + rows[]), an array of row objects, "
			+ "or an object keyed by row id")
		return {"ok": false, "error": serr, "table": null,
			"issues": [serr]}
	var data: Dictionary = json.data
	if not (data.get("columns") is Array) \
			or not (data.get("rows") is Array):
		# Nested wrapper: {"data": {"rows": [...]}},
		# {"result": {"items": [...]}}, GraphQL
		# {"data": {"weapons": [...]}, "errors": [...]}.
		# These imported as a keyed table with one row
		# id='data' and the whole row array as JSON text
		# in a string column, ok=true — silent corruption.
		# One data/result/payload/response object holding
		# exactly one row array (or one row, or a keyed
		# table) unwraps, named; siblings are named
		# ignored. A keyed table with a row named data
		# beside other rows holds scalars/objects there
		# and a dict sibling, so it never reaches this.
		var outer_key := ""
		for k in data.keys():
			if str(k).to_lower() in ["data", "result",
					"payload", "response"] \
					and data[k] is Dictionary:
				outer_key = str(k)
				break
		if outer_key != "":
			var inner: Dictionary = data[outer_key]
			var inner_cands := _json_wrapper_candidates(inner)
			var inner_single := false
			for k in inner.keys():
				if (str(k).to_lower() == "id" \
						or str(k) == "Name") \
						and (inner[k] is String \
							or inner[k] is float \
							or inner[k] is int):
					inner_single = true
			var inner_keyed: Array = []
			var inner_all_objects := not inner.is_empty()
			for k in inner.keys():
				if inner[k] is Dictionary:
					inner_keyed.append([str(k), inner[k]])
				else:
					inner_all_objects = false
			if inner_cands.size() > 1:
				var nerr := ("JSON '%s' object carries more "
					+ "than one row array (%s); import "
					+ "refused rather than guessing which "
					+ "one is the table") % [outer_key,
					", ".join(inner_cands)]
				return {"ok": false, "error": nerr,
					"table": null, "issues": [nerr]}
			if inner_cands.size() == 1 or inner_single \
					or inner_all_objects:
				var ignored: Array = []
				for k in data.keys():
					if str(k) != outer_key:
						ignored.append(str(k))
				if inner_cands.size() == 1:
					for k in inner.keys():
						if str(k) != str(inner_cands[0]):
							ignored.append(
								outer_key + "." + str(k))
				issues.append(("JSON rows read from the "
					+ "'%s' object%s") % [outer_key,
					"; other fields ignored: "
					+ ", ".join(ignored)
					if not ignored.is_empty() else ""])
				if inner_cands.size() == 1:
					var nitems: Array = \
						inner[str(inner_cands[0])]
					if _json_is_grid(nitems):
						return _from_json_foreign(
							_json_entries_from_grid(
								nitems, issues), issues)
					return _from_json_foreign(
						_json_entries_from_items(
							nitems, issues), issues)
				if inner_single:
					return _from_json_foreign(
						_json_entries_from_items(
							[inner], issues), issues)
				return _from_json_foreign(inner_keyed, issues)
		# Wrapper objects: APIs and tools wrap the row
		# array ({"rows": [...]}, {"data": [...]},
		# {"entries": [...]}, {"weapons": [...]}, Airtable
		# {"records": [...]}, Sheets {"values": [[header],
		# ...]}). Exactly one candidate row array reads;
		# sibling metadata (total/page/range) is named
		# ignored; two candidates are ambiguous and
		# refused by name. A keyed table whose rows are
		# named data/rows holds objects there, not
		# arrays, so it never reaches this branch.
		var wrappers := _json_wrapper_candidates(data)
		if wrappers.size() > 1:
			var werr := ("JSON object carries more than "
				+ "one row array (%s); import refused "
				+ "rather than guessing which one is "
				+ "the table") % ", ".join(wrappers)
			return {"ok": false, "error": werr,
				"table": null, "issues": [werr]}
		if wrappers.size() == 1:
			var wkey := str(wrappers[0])
			var siblings: Array = []
			for k in data.keys():
				if str(k) != wkey:
					siblings.append(str(k))
			if not siblings.is_empty():
				issues.append(("JSON rows read from the "
					+ "'%s' array; other top-level "
					+ "fields ignored: %s")
					% [wkey, ", ".join(siblings)])
			var witems: Array = data[wkey]
			if _json_is_grid(witems):
				return _from_json_foreign(
					_json_entries_from_grid(witems, issues),
					issues)
			return _from_json_foreign(
				_json_entries_from_items(witems, issues),
				issues)
		# A keyed wrapper ({"rows": {"sword": {...}}},
		# YAML rows: over a keyed map, TOML [rows.sword]):
		# one known wrapper key holding an object of row
		# objects, scalar siblings named ignored. It read
		# as one row id='rows' with every row a struct
		# column. A dict sibling keeps the keyed reading
		# (a real row named rows beside other rows).
		for k in data.keys():
			if str(k).to_lower() in ["rows", "data",
					"items", "records", "results",
					"result", "entries", "list",
					"payload", "response"] \
					and data[k] is Dictionary \
					and not (data[k] as Dictionary).is_empty():
				var inner_map: Dictionary = data[k]
				var inner_all := true
				for ik in inner_map.keys():
					if not (inner_map[ik] is Dictionary):
						inner_all = false
				var dict_sibling := false
				for sk in data.keys():
					if str(sk) != str(k) \
							and data[sk] is Dictionary:
						dict_sibling = true
				if inner_all and not dict_sibling:
					var kw_ignored: Array = []
					for sk2 in data.keys():
						if str(sk2) != str(k):
							kw_ignored.append(str(sk2))
					issues.append(("JSON rows read from "
						+ "the '%s' object%s") % [str(k),
						"; other fields ignored: " \
							+ ", ".join(kw_ignored) \
						if not kw_ignored.is_empty()
						else ""])
					var kw_keyed: Array = []
					for ik2 in inner_map.keys():
						kw_keyed.append([str(ik2),
							inner_map[ik2]])
					return _from_json_foreign(
						kw_keyed, issues)
		# A single row object ({"id": "a", "hp": 5}).
		for k in data.keys():
			if (str(k).to_lower() in ["id", "_id"]
						or str(k) == "Name") \
					and (data[k] is String or data[k] is float
						or data[k] is int
						or (data[k] is Dictionary
							and (data[k] as Dictionary)
								.size() == 1
							and data[k].get("$oid")
								is String)):
				return _from_json_foreign(
					_json_entries_from_items([data], issues),
					issues)
		var keyed: Array = []
		var all_objects := not data.is_empty()
		for k in data.keys():
			if data[k] is Dictionary:
				keyed.append([str(k), data[k]])
			else:
				all_objects = false
		if all_objects:
			return _from_json_foreign(keyed, issues)
		var kerr := ("JSON needs columns[] and rows[] (Datum "
			+ "export), an array of row objects, a wrapper "
			+ "object ({\"rows\": [...]}), or an object "
			+ "keyed by row id")
		return {"ok": false, "error": kerr, "table": null,
			"issues": [kerr]}
	var t := DatumTable.new()
	for k in data.keys():
		if str(k) not in ["table_name", "columns", "rows", "editor_meta"]:
			issues.append("Unknown top-level field: " + str(k))
	if data.has("editor_meta"):
		if data["editor_meta"] is Dictionary:
			t.editor_meta = _deep_copy_exact(data["editor_meta"])
			# Import accepted meta nested past the export
			# depth cap with a green report, so the loss only
			# surfaced on the next export; name it here, where
			# every other import loss is named.
			for mk in t.editor_meta.keys():
				if _meta_json_issue(t.editor_meta[mk],
						"editor_meta").contains("nested too deep"):
					issues.append("editor_meta.%s is nested too deep; export will not round-trip it" % _name_text(mk))
		else:
			issues.append("editor_meta is not an object: " + _bounded_text(data["editor_meta"]))
	if data.has("table_name") and not (data["table_name"] is String):
		issues.append("table_name is not a string")
	t.table_name = str(data.get("table_name","Imported")) if data.get("table_name") is String else "Imported"
	# Name set for _add_column's skip_dup_scan (see there).
	var seen_col_names := {}
	for c in data.columns:
		if not (c is Dictionary): issues.append("Column entry is not an object"); continue
		if not (c.get("name") is String) or not (c.get("type","string") is String):
			issues.append("Column name/type must be strings"); continue
		for k in c.keys():
			if not (k is String or k is StringName) or str(k) not in COLUMN_FIELDS:
				issues.append("Column %s: unknown field %s" % [c["name"], k])
		if c.has("element_type") and not (c["element_type"] is String):
			issues.append("Column %s: element_type is not a string" % c["name"])
		if c.has("inner_type") and not (c["inner_type"] is String):
			issues.append("Column %s: inner_type is not a string" % c["name"])
		if c.has("fields") and not (c["fields"] is Array):
			issues.append("Column %s: fields is not an array" % c["name"])
		if c.has("ref_table") and not (c["ref_table"] is String):
			issues.append("Column %s: ref_table is not a string" % c["name"])
		var required := false
		if c.has("required") and c["required"] is bool: required = c["required"]
		elif c.has("required"): issues.append("Column %s: required is not a bool" % c["name"])
		var unique_rows := false
		if c.has("unique_rows") and c["unique_rows"] is bool:
			unique_rows = c["unique_rows"]
		var opts = c.get("options",[])
		if not (opts is Array):
			issues.append("Column %s: options is not an array" % c["name"]); opts = []
		# A type spec carrying element_type/options/ref_table plus
		# the same fact as a field: add_column resolves it silently
		# (the field wins, except an element_type of "string" —
		# add_column's default — which the spec still overrides),
		# so a conflicting hand-written schema changed meaning
		# with no trace. Report the conflict and which side won.
		var spec := parse_type_spec(str(c.get("type","string")))
		if spec.has("element_type") and c.get("element_type") is String \
				and str(c["element_type"]).strip_edges().to_lower() != str(spec.element_type):
			issues.append("Column %s: element_type %s conflicts with type spec %s; %s wins" % [c["name"], c["element_type"], c.get("type",""), "spec" if str(c["element_type"]).strip_edges().to_lower() in ["", "string"] else "element_type"])
		if spec.has("options") and opts is Array and not opts.is_empty() \
				and opts.map(func(o): return _name_text(o)) != (spec.options as Array).map(func(o): return _name_text(o)):
			issues.append("Column %s: options conflict with type spec %s; options win" % [c["name"], c.get("type","")])
		if spec.has("ref_table") and c.get("ref_table") is String \
				and str(c["ref_table"]).strip_edges() != "" \
				and str(c["ref_table"]).strip_edges() != str(spec.ref_table):
			issues.append("Column %s: ref_table %s conflicts with type spec %s; ref_table wins" % [c["name"], c["ref_table"], c.get("type","")])
		if spec.has("fields") and c.get("fields") is Array \
				and not (c["fields"] as Array).is_empty() \
				and _struct_fields_issue(spec.fields) == "" \
				and _struct_fields_issue(c["fields"]) == "" \
				and not _values_equal(_clean_struct_fields(spec.fields),
					_clean_struct_fields(c["fields"])):
			issues.append("Column %s: fields conflict with type spec %s; fields win" % [c["name"], c.get("type","")])
		var lower_name := DatumText._identity_key(str(c["name"]))
		var err := t._add_column(str(c["name"]), str(c.get("type","string")),
			required, opts,
			str(c.get("element_type","string")) if c.get("element_type","string") is String else "string",
			str(c.get("ref_table","")) if c.get("ref_table","") is String else "",
			unique_rows, "",
			str(c.get("inner_type","")) if c.get("inner_type","") is String else "",
			c.get("fields", []) if c.get("fields", []) is Array else [],
			"", not seen_col_names.has(lower_name))
		if err != "": issues.append(err); continue
		seen_col_names[lower_name] = true
		var col: Dictionary = t.columns[t.columns.size()-1]
		# add_column only stores element_type/ref_table where they
		# apply; on other types they were silently dropped, so a
		# JSON round-trip lost schema fields every other field
		# (pattern, min_items…) survives. Preserve them verbatim.
		if c.get("element_type") is String and not col.has("element_type"):
			col["element_type"] = c["element_type"]
		if c.get("ref_table") is String and not col.has("ref_table"):
			col["ref_table"] = c["ref_table"]
		if c.get("inner_type") is String and not col.has("inner_type"):
			col["inner_type"] = c["inner_type"]
		if c.get("fields") is Array and not col.has("fields"):
			col["fields"] = _deep_copy(c["fields"])
		if c.has("category"):
			if c["category"] is String \
					and str(c["category"]).strip_edges() != "":
				col["category"] = str(c["category"]).strip_edges()
			else:
				issues.append("Column %s: category is not a non-empty string: %s" % [c["name"], _bounded_text(c["category"])])
		if c.has("display_name"):
			if c["display_name"] is String \
					and str(c["display_name"]).strip_edges() != "" \
					and not str(c["display_name"]).contains("\n") \
					and not str(c["display_name"]).contains("\r"):
				col["display_name"] = str(c["display_name"]).strip_edges()
			else:
				issues.append("Column %s: display_name is not a non-empty one-line string: %s" % [c["name"], _bounded_text(c["display_name"])])
		for k in ["min","max"]:
			if c.has(k):
				if _bound_value(c[k]).ok: col[k] = c[k]
				else: issues.append("Column %s: %s is not a finite number: %s" % [c["name"],k,_bounded_text(c[k])])
		if c.has("pattern"):
			if c["pattern"] is String: col["pattern"] = c["pattern"]
			else: issues.append("Column %s: pattern is not a string" % c["name"])
		for k in ["max_length","min_items","max_items"]:
			if c.has(k):
				var kv = c[k]
				# Exact text form (to_json rides int64 settings as
				# strings past 2^53); range-checked, never wrapped.
				if kv is String and kv.strip_edges().is_valid_int() \
						and _int_string_in_range(kv.strip_edges()):
					kv = kv.strip_edges().to_int()
				if (kv is int or (kv is float and is_finite(kv) and kv == floor(kv)
						and absf(kv) < 9223372036854775808.0)) and int(kv) >= 0:
					col[k] = int(kv)
				else: issues.append("Column %s: %s is not a non-negative integer: %s" % [c["name"],k,_bounded_text(c[k])])
		if c.has("unique"):
			if c["unique"] is bool: col["unique"] = c["unique"]
			else: issues.append("Column %s: unique is not a bool" % c["name"])
		if c.has("unique_rows"):
			# add_column stored true; this keeps an explicit
			# false explicit, as the round-trip always has.
			if c["unique_rows"] is bool: col["unique_rows"] = c["unique_rows"]
			else: issues.append("Column %s: unique_rows is not a bool" % c["name"])
		if c.has("default"):
			var dres := coerce(c["default"], col)
			if dres.ok: col["default"] = dres.value
			else: issues.append("Column %s: bad default: %s" % [c["name"], dres.error])
	var col_by_name := {}
	var col_names: Array = []
	var col_defaults: Array = []
	for c in t.columns:
		if c is Dictionary and not col_by_name.has(_name_text(c.get("name", ""))):
			col_by_name[_name_text(c.get("name", ""))] = [c, _exact_plan(c),
				_default_view(c)]
			col_names.append(_name_text(c.get("name", "")))
			col_defaults.append(col_by_name[_name_text(c.get("name", ""))][2])
	# Bulk append with a local seen-set, as in from_csv.
	var seen_ids := {}
	for r in data.rows:
		if not (r is Dictionary): issues.append("Row entry is not an object"); continue
		if not (r.size() == 2 and r.has("id") and r.has("values")):
			for k in r:
				if k != "id" and k != "values":
					issues.append("Row entry: unknown field " + str(k))
		var raw_id = r.get("id","")
		var rid := ""
		if raw_id is String:
			rid = raw_id.strip_edges()
			if rid != raw_id:
				issues.append("Row id '%s' had surrounding whitespace; trimmed to '%s'" % [raw_id, rid])
		elif raw_id is int: rid = str(raw_id)
		elif raw_id is float and is_finite(raw_id) and raw_id == floor(raw_id) and absf(raw_id) < 9007199254740992.0:
			rid = DatumCoerce._integral_float_text(raw_id)
		else: issues.append("Row id is not a string: %s" % _bounded_text(raw_id)); continue
		if not (r.get("values",{}) is Dictionary):
			issues.append("Row %s: values is not an object" % rid); continue
		var stored: Dictionary = r.get("values",{})
		var vals := {}
		var present := 0
		# Cells import refused or never supplied, tracked for
		# merge_table like from_csv: the default stored below
		# must not overwrite an existing value on merge_json
		# (it did — a refused float merged as 0.0 over 2.5,
		# where merge_csv kept 2.5 and said so).
		var refused_cells := {}
		for k in stored:
			# get(k, []) would allocate the default Array per cell.
			var entry = col_by_name.get(k)
			if entry == null:
				issues.append("Row %s: unknown column %s" % [rid,k]); continue
			present += 1
			# Exactness check inlined: a helper call plus a
			# result Array per cell was ~120 ms at 10k rows.
			var plan: Array = entry[1]
			var kind := int(plan[0])
			var v = stored[k]
			var exact_ok := false
			var exact_val: Variant
			if kind == 10:
				if v is Array and int(plan[1]) != 0:
					# JSON emits int elements as integral
					# floats and stringname elements as
					# strings, so those two element kinds
					# never read exact and paid a full
					# coerce() per array cell. Convert
					# exactly as coerce would; anything
					# else still falls through to it.
					var ekind := int(plan[1])
					if ekind == 2 or ekind == 11:
						exact_ok = true
						var converted := []
						for item in v:
							if ekind == 2:
								if item is int:
									converted.append(item)
								elif item is float \
										and is_finite(item) \
										and item == floor(item) \
										and item >= -9223372036854775808.0 \
										and item < 9223372036854775808.0:
									converted.append(int(item))
								else:
									exact_ok = false
									break
							elif item is StringName:
								converted.append(item)
							elif item is String:
								converted.append(StringName(item))
							else:
								exact_ok = false
								break
						if exact_ok:
							exact_val = converted
					else:
						exact_ok = true
						for item in v:
							if not _exact_kind_value(item, ekind, plan[2], null):
								exact_ok = false
								break
						if exact_ok:
							var copy := []
							copy.append_array(v)
							exact_val = copy
			elif kind == 3 and v is int:
				exact_ok = true
				exact_val = float(v)
			elif kind == 2 and v is float:
				# JSON numbers arrive as floats: an int
				# cell was never exact and paid coerce()
				# per cell. Integral in-range floats are
				# exactly what coerce returns for them.
				if is_finite(v) and v == floor(v) \
						and v >= -9223372036854775808.0 \
						and v < 9223372036854775808.0:
					exact_ok = true
					exact_val = int(v)
			elif kind == 11 and v is String:
				exact_ok = true
				exact_val = StringName(v)
			else:
				match kind:
					1: exact_ok = v is String
					2: exact_ok = v is int
					3: exact_ok = v is float and is_finite(v)
					4: exact_ok = v is bool
					5: exact_ok = v is String \
						and ((plan[1] as Dictionary).is_empty() \
							or (plan[1] as Dictionary).has(v))
					9: exact_ok = v is String and v == v.strip_edges()
					_: exact_ok = _exact_kind_value(v, kind, plan[1], plan[2])
				exact_val = v
			if exact_ok:
				vals[k] = exact_val
				continue
			var res := coerce(stored[k], entry[0])
			if not res.ok:
				issues.append("Row %s, %s: %s" % [rid,k,res.error])
				refused_cells[k] = str(res.error)
				var d = entry[2]
				res = {"ok": true, "value": _deep_copy(d)
					if d is Array or d is Dictionary else d}
			vals[k] = res.value
		# A column absent from values (or no values object at all)
		# silently took the default, laundering a sparse/typo'd row
		# into a clean one; CSV import reports short rows the same way.
		# The name list is only built for rows that are actually
		# short (present counts known keys; duplicate column names
		# cannot exist here, add_column refused them).
		var missing: Array = []
		if present < t.columns.size():
			for ci in col_names.size():
				if not stored.has(col_names[ci]):
					missing.append(col_names[ci])
					refused_cells[col_names[ci]] = \
						"missing value in source row"
					# Missing columns fill with the default view,
					# as add_row stores (own copy per row).
					var d = col_defaults[ci]
					vals[col_names[ci]] = _deep_copy(d)
		if not missing.is_empty():
			issues.append("Row %s: missing %s for %s, defaults used" % [
				rid, DatumText.plural(missing.size(), "value", "values"),
				", ".join(missing.slice(0, 5)) + (" …" if missing.size() > 5 else "")])
		if rid.is_empty():
			issues.append("Row id is empty")
		elif seen_ids.has(DatumText._identity_key(rid)):
			var first_id := str(seen_ids[DatumText._identity_key(rid)])
			issues.append("Duplicate row id: " + rid
				if first_id == rid else
				_case_variant_error(rid, first_id)
				+ "; later row skipped")
		else:
			seen_ids[DatumText._identity_key(rid)] = rid
			t.rows.append({"id": rid, "values": vals})
			if not refused_cells.is_empty():
				t._import_refused_cells[rid] = refused_cells
	t._index_size = -1
	_sanitize_editor_meta(t, issues)
	issues.append_array(t.validate())
	return {"ok": issues.is_empty(),
		"error": "" if issues.is_empty() else str(issues[0]),
		"table": t, "issues": _cap_issues(issues)}

## Known editor_meta keys are sanitized once the columns exist
## (JSON and binary import share this): a junk rule/lock is
## dropped with its reason named in issues, instead of riding
## verbatim into the file where the editor can neither show
## nor delete it.
static func _sanitize_editor_meta(t: DatumTable,
		issues: Array) -> void:
	if t.editor_meta.has("locked") and not (t.editor_meta["locked"] is bool):
		issues.append("editor_meta locked is not a bool: %s; dropped" % _bounded_text(t.editor_meta["locked"]))
		t.editor_meta.erase("locked")
	if t.editor_meta.has("cond_rules"):
		var cleaned := _clean_cond_rules(t.editor_meta["cond_rules"],
			t.column_names(), true)
		for cissue in cleaned[1]:
			issues.append("editor_meta " + str(cissue) + "; dropped")
		if t.editor_meta["cond_rules"] is Array:
			t.editor_meta["cond_rules"] = cleaned[0]
		else:
			t.editor_meta.erase("cond_rules")

## --- Binary format .datum ---------------------------
## The compact shipping format beside .tres/.res and
## CSV/JSON: save_binary()/load_binary() (and to_binary()/
## from_binary() for bytes in hand). Layout, all integers
## little-endian: magic "DATM" (4 bytes), format version u16,
## reserved u16 (0), payload length u32, SHA-256 of the payload
## (32 bytes), then the payload: var_to_bytes() of
## {format, version, table_name, columns, editor_meta,
## ids, col_values, ...} (columnar, see to_binary)
## with plain Variant data only — exact types survive (int64,
## StringName, Color, Vector2/3, nested arrays/structs/curves,
## even -0.0, which .tres loses), unlike JSON text.
## Objects, Callables, Signals and
## RIDs cannot ride: save refuses them by name and path instead
## of letting the encoder turn them into junk, and cyclic or
## absurdly deep containers refuse the same way. Load verifies
## magic, version, length and checksum BEFORE decoding, so a
## truncated or bit-flipped file is refused by name as corrupt
## with no table and no engine error spam; a checksum-valid
## payload is still shape-checked and validate()d like JSON
## import (invalid data returns the table plus named issues,
## corrupt structure returns no table). The format is NOT
## encryption or signing — the checksum catches accidents, not
## tampering; anyone can write a .datum.
const BINARY_MAGIC := "DATM"
const BINARY_FORMAT_VERSION := 1
const BINARY_EXTENSION := "datum"
const _BINARY_HEADER_SIZE := 44  # magic+version+reserved+len+sha256
const _BINARY_MAX_CONTAINERS := 4000000

static func _sha256(bytes: PackedByteArray) -> PackedByteArray:
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	# update() on an empty buffer spams an engine ERROR; an
	# empty payload's checksum is the empty hash finish()
	# already returns, and the payload check below refuses it.
	if not bytes.is_empty():
		hc.update(bytes)
	return hc.finish()

## "" when v can ride in a binary payload, else why not, with
## the path to the offending value (columns[1].default,
## rows[0].values.icon, editor_meta.note). Also the load-side
## guard against a crafted payload decoding to objects.
## The path rides as segments, formatted only when an issue
## is found: building a path string (and keys()/values()
## copies) per node made the scan most of to_binary()'s
## cost on a 20k-row table (~25x the raw var_to_bytes).
## typed_flag[0] is set when a typed container holds a
## nested container — the one shape _deep_copy_exact would
## have untyped, so callers copy only then (see to_binary).
## typed_flag[1] counts expanded container visits across
## the whole scan: var_to_bytes expands shared
## substructure once per path, so a 30-level DAG in
## editor_meta encoded toward gigabytes and hung/OOMed
## instead of refusing; past the cap the save refuses by
## name. A legit million-row table stays under it.
static func _binary_value_issue(v: Variant, path: String,
		ancestors: Array = [], depth: int = 0,
		typed_flag: Array = []) -> String:
	if typed_flag.is_empty():
		typed_flag = [false, 0]
	return _binary_issue_at(v, [path], ancestors, depth,
		typed_flag)

static func _binary_path(segments: Array) -> String:
	var parts := PackedStringArray()
	for i in segments.size():
		var seg = segments[i]
		if i == 0:
			parts.append(str(seg))
		elif seg is Dictionary and seg.has("__key__"):
			parts.append(" key " + _bounded_text(seg["__key__"]))
		elif seg is String or seg is StringName:
			parts.append("." + str(seg))
		elif seg is int:
			parts.append("[%d]" % seg)
		else:
			parts.append("[" + _bounded_text(seg) + "]")
	return "".join(parts)

static func _binary_issue_at(v: Variant, segments: Array,
		ancestors: Array, depth: int,
		typed_flag: Array) -> String:
	# typeof dispatch, not `is` chains: this walk touches
	# every container in the table on each binary save/load,
	# and the chains re-tested every child several times.
	var vt := typeof(v)
	if (v is String or v is StringName) \
			and str(v).begins_with(char(0xFEFF)):
		# var_to_bytes strips a leading BOM, so the payload
		# could never re-encode canonically: save reported
		# success and produced an unloadable file.
		return "%s starts with a byte-order mark (U+FEFF), which the binary format cannot store" % _binary_path(segments)
	if vt == TYPE_OBJECT:
		return "%s is an Object (%s), which the binary format cannot store" \
			% [_binary_path(segments), _bounded_text(v)]
	if vt == TYPE_CALLABLE or vt == TYPE_SIGNAL or vt == TYPE_RID:
		return "%s is a %s, which the binary format cannot store" \
			% [_binary_path(segments), type_string(vt)]
	if vt != TYPE_ARRAY and vt != TYPE_DICTIONARY:
		return ""
	if typed_flag.size() < 2:
		typed_flag.append(0)
	var count: int = typed_flag[1] + 1
	typed_flag[1] = count
	if count > _BINARY_MAX_CONTAINERS:
		return "%s expands past %d containers (shared substructure is written once per path), which the binary format cannot store" % [_binary_path(segments), _BINARY_MAX_CONTAINERS]
	for anc in ancestors:
		if is_same(v, anc):
			return "%s is cyclic, which the binary format cannot store" % _binary_path(segments)
	if depth >= 128:
		return "%s is nested too deep for the binary format" % _binary_path(segments)
	ancestors.append(v)
	var issue := ""
	var has_nested := false
	if vt == TYPE_DICTIONARY:
		# One pass over the keys in place; keys()/values()
		# copied both arrays per row/values Dictionary, and
		# a separate container-key pre-scan walked every
		# Dictionary twice. A container key cannot be hashed
		# for its value (a cyclic one prints a recursive_hash
		# ERROR), so meeting one redoes this Dictionary by
		# index — entries already walked are walked again,
		# with the container count rewound so the cap judges
		# the same total either way. Only containers and
		# Object-likes can carry an issue; a scalar child
		# recursed (segments append/pop + call) just to
		# return "" — most of this walk on a big table,
		# where nearly every cell is a scalar.
		var saved_count: int = typed_flag[1]
		for k in v:
			var kt := typeof(k)
			if kt == TYPE_ARRAY or kt == TYPE_DICTIONARY:
				has_nested = true
				typed_flag[1] = saved_count
				issue = ""
				var keys: Array = (v as Dictionary).keys()
				var vals: Array = (v as Dictionary).values()
				for i in keys.size():
					segments.append({"__key__": keys[i]})
					issue = _binary_issue_at(keys[i], segments,
						ancestors, depth + 1, typed_flag)
					segments.pop_back()
					if issue != "": break
					segments.append(keys[i])
					issue = _binary_issue_at(vals[i], segments,
						ancestors, depth + 1, typed_flag)
					segments.pop_back()
					if issue != "": break
				break
			if kt == TYPE_OBJECT or kt == TYPE_CALLABLE \
					or kt == TYPE_SIGNAL or kt == TYPE_RID \
					or ((k is String or k is StringName)
						and str(k).begins_with(char(0xFEFF))):
				segments.append({"__key__": k})
				issue = _binary_issue_at(k, segments,
					ancestors, depth + 1, typed_flag)
				segments.pop_back()
				break
			var child = v[k]
			var ct := typeof(child)
			if ct == TYPE_ARRAY or ct == TYPE_DICTIONARY:
				has_nested = true
			elif ct != TYPE_OBJECT and ct != TYPE_CALLABLE \
					and ct != TYPE_SIGNAL and ct != TYPE_RID \
					and not ((child is String or child is StringName)
						and str(child).begins_with(char(0xFEFF))):
				continue
			segments.append(k)
			issue = _binary_issue_at(child, segments,
				ancestors, depth + 1, typed_flag)
			segments.pop_back()
			if issue != "": break
	else:
		var idx := 0
		for child in v:
			var ct := typeof(child)
			if ct == TYPE_ARRAY or ct == TYPE_DICTIONARY:
				has_nested = true
			elif ct != TYPE_OBJECT and ct != TYPE_CALLABLE \
					and ct != TYPE_SIGNAL and ct != TYPE_RID \
					and not ((child is String or child is StringName)
						and str(child).begins_with(char(0xFEFF))):
				idx += 1
				continue
			segments.append(idx)
			issue = _binary_issue_at(child, segments,
				ancestors, depth + 1, typed_flag)
			segments.pop_back()
			if issue != "": break
			idx += 1
	ancestors.pop_back()
	if issue == "" and has_nested and not typed_flag.is_empty() \
			and ((vt == TYPE_ARRAY and (v as Array).is_typed())
				or (vt == TYPE_DICTIONARY
					and (v as Dictionary).is_typed())):
		typed_flag[0] = true
	return issue


## Columnar payload (see to_binary). Exactness: a cell
## present in values rides in its column array (packed only
## when every present cell shares the packed type, so int
## never becomes float or vice versa); the presence mask
## separates missing from a stored null/default; values
## keys outside the schema and row keys beside id/values
## ride in sparse extras. Rows that are not Dictionaries
## (corrupt hand-assigned data) ride verbatim in raw_rows.
func _binary_payload(deep: bool) -> Dictionary:
	var names: Array = []
	for c in columns:
		names.append(str(c.get("name", "")) \
			if c is Dictionary else "")
	var ids := PackedStringArray()
	var id_present := PackedByteArray()
	var col_values: Array = []
	var col_present: Array = []
	for ci in names.size():
		col_values.append([])
		col_present.append([])
	var extras := {}
	var raw_rows := {}
	for ri in rows.size():
		var r = rows[ri]
		if not (r is Dictionary):
			raw_rows[ri] = _deep_copy_exact(r) if deep else r
			ids.append("")
			id_present.append(0)
			for ci in names.size():
				(col_values[ci] as Array).append(null)
				(col_present[ci] as Array).append(0)
			continue
		var rd: Dictionary = r
		ids.append(str(rd.get("id", "")) \
			if rd.get("id") is String else "")
		id_present.append(1 if rd.get("id") is String else 0)
		var vals = rd.get("values")
		var vd: Dictionary = vals if vals is Dictionary else {}
		var extra := {}
		for k in rd.keys():
			if str(k) not in ["id", "values"]:
				extra[k] = rd[k]
		if not (vals is Dictionary) and rd.has("values"):
			extra["__values__"] = vals
		for k in vd.keys():
			if str(k) not in names:
				extra["__value__" + str(k)] = vd[k]
		if not extra.is_empty():
			extras[ri] = _deep_copy_exact(extra) if deep else extra
		for ci in names.size():
			var cn: String = names[ci]
			if vd.has(cn):
				var cell = vd[cn]
				var ct := typeof(cell)
				if ct == TYPE_OBJECT or ct == TYPE_CALLABLE \
						or ct == TYPE_SIGNAL or ct == TYPE_RID:
					return {"__error__":
						"rows[%d].values.%s is a %s, which the binary format cannot store"
						% [ri, cn, type_string(ct)]}
				if (cell is String or cell is StringName) \
						and str(cell).begins_with(char(0xFEFF)):
					return {"__error__":
						"rows[%d].values.%s starts with a byte-order mark (U+FEFF), which the binary format cannot store"
						% [ri, cn]}
				if ct == TYPE_ARRAY or ct == TYPE_DICTIONARY:
					var cissue := _binary_value_issue(cell,
						"rows[%d].values.%s" % [ri, cn])
					if cissue != "":
						return {"__error__": cissue}
				(col_values[ci] as Array).append( \
					_deep_copy_exact(vd[cn]) \
					if deep and (vd[cn] is Array \
						or vd[cn] is Dictionary) else vd[cn])
				(col_present[ci] as Array).append(1)
			else:
				(col_values[ci] as Array).append(null)
				(col_present[ci] as Array).append(0)
	for ri in extras.keys():
		var eissue := _binary_value_issue(extras[ri],
			"rows[%d]" % int(ri))
		if eissue != "":
			return {"__error__": eissue}
	for ri in raw_rows.keys():
		var rissue := _binary_value_issue(raw_rows[ri],
			"rows[%d]" % int(ri))
		if rissue != "":
			return {"__error__": rissue}
	var packed_cols: Array = []
	var present_packed: Array = []
	for ci in names.size():
		var mask := PackedByteArray(col_present[ci])
		present_packed.append(mask)
		packed_cols.append(_binary_pack_column(
			col_values[ci], mask))
	return {"format": "datum-binary",
		"version": BINARY_FORMAT_VERSION,
		"table_name": table_name,
		"columns": _deep_copy_exact(columns) if deep else columns,
		"editor_meta": _deep_copy_exact(editor_meta) \
			if deep else editor_meta,
		"ids": ids, "id_present": id_present,
		"col_values": packed_cols,
		"col_present": present_packed,
		"extras": extras, "raw_rows": raw_rows,
		"row_count": rows.size()}

## One column as a packed array when every present cell is
## the same packable type; missing slots hold the type's
## zero and the presence mask says they are missing.
static func _binary_pack_column(values: Array,
		present: PackedByteArray) -> Variant:
	var kind := -1
	for i in values.size():
		if present[i] == 0:
			continue
		var t := typeof(values[i])
		if t not in [TYPE_INT, TYPE_FLOAT, TYPE_BOOL,
				TYPE_STRING]:
			return values
		if kind == -1:
			kind = t
		elif kind != t:
			return values
	if kind == -1:
		return values
	match kind:
		TYPE_INT:
			var out := PackedInt64Array()
			out.resize(values.size())
			for i in values.size():
				if present[i]: out[i] = int(values[i])
			return out
		TYPE_FLOAT:
			var out := PackedFloat64Array()
			out.resize(values.size())
			for i in values.size():
				if present[i]: out[i] = float(values[i])
			return out
		TYPE_BOOL:
			var out := PackedByteArray()
			out.resize(values.size())
			for i in values.size():
				if present[i]: out[i] = 1 if values[i] else 0
			return out
		_:
			var out := PackedStringArray()
			out.resize(values.size())
			for i in values.size():
				if present[i]: out[i] = str(values[i])
			return out

## Rebuild rows[] from the payload; "" ok, else why not.
static func _binary_rows(data: Dictionary) -> Array:
	var names: Array = []
	for c in data.get("columns", []):
		names.append(str(c.get("name", "")) \
			if c is Dictionary else "")
	var ids = data.get("ids")
	var id_present = data.get("id_present")
	var col_values = data.get("col_values")
	var col_present = data.get("col_present")
	var extras = data.get("extras", {})
	var raw_rows = data.get("raw_rows", {})
	var count := int(data.get("row_count", -1))
	if not (ids is PackedStringArray) \
			or not (id_present is PackedByteArray) \
			or not (col_values is Array) \
			or not (col_present is Array) \
			or not (extras is Dictionary) \
			or not (raw_rows is Dictionary) \
			or count < 0 or ids.size() != count \
			or id_present.size() != count \
			or (col_values as Array).size() != names.size() \
			or (col_present as Array).size() != names.size():
		return ["payload columnar shape is wrong", []]
	for ci in names.size():
		var cv = col_values[ci]
		var cp = col_present[ci]
		var cv_size := -1
		if cv is Array or cv is PackedInt64Array \
				or cv is PackedFloat64Array \
				or cv is PackedByteArray \
				or cv is PackedStringArray:
			cv_size = cv.size()
		if cv_size != count or not (cp is PackedByteArray) \
				or (cp as PackedByteArray).size() != count:
			return ["payload column %d shape is wrong" % ci, []]
	var out: Array = []
	out.resize(count)
	for ri in count:
		if (raw_rows as Dictionary).has(ri):
			out[ri] = raw_rows[ri]
			continue
		var vals := {}
		for ci in names.size():
			if (col_present[ci] as PackedByteArray)[ri]:
				var cv = col_values[ci]
				vals[names[ci]] = bool(cv[ri]) \
					if cv is PackedByteArray else cv[ri]
		var row := {}
		if (id_present as PackedByteArray)[ri]:
			row["id"] = ids[ri]
		row["values"] = vals
		var extra = (extras as Dictionary).get(ri, {})
		if extra is Dictionary:
			for k in (extra as Dictionary).keys():
				var ks := str(k)
				if ks == "__values__":
					row["values"] = extra[k]
				elif ks.begins_with("__value__"):
					vals[ks.substr(9)] = extra[k]
				else:
					row[k] = extra[k]
		out[ri] = row
	return ["", out]

## This table as .datum bytes: {ok, error, bytes, byte_count,
## version}. A table holding an Object/Callable/cyclic value
## (only reachable by assigning columns/rows/editor_meta in
## code) refuses by name with empty bytes.
func to_binary() -> Dictionary:
	var out := {"ok": false, "error": "",
		"bytes": PackedByteArray(), "byte_count": 0,
		"version": BINARY_FORMAT_VERSION}
	if not load_type_issues().is_empty():
		out["error"] = "Cannot save binary: " \
			+ str(load_type_issues()[0])
		return out
	# Scan the live fields: a cycle must refuse here, not
	# reach the encoder (or a copy that would placeholder
	# it into silently changed data).
	var typed_flag := [false]
	for pair in [["table_name", table_name],
			["columns", columns],
			["editor_meta", editor_meta]]:
		var issue := _binary_value_issue(pair[1], str(pair[0]),
			[], 0, typed_flag)
		if issue != "":
			out["error"] = "Cannot save binary: " + issue
			return out
	# Encode the live fields directly: var_to_bytes does
	# not mutate them, and the deep copy this replaced was
	# most of to_binary()'s cost on a big table. Only a
	# typed container holding nested containers still
	# copies, because _deep_copy_exact untyped that shape
	# and the encoded form must not change.
	# Columnar payload: ids once and one array per
	# column (packed when the column is uniformly
	# int/float/bool/String), a presence mask per
	# column so missing cells stay missing, sparse
	# extras for keys outside the schema, then ZSTD.
	var payload := _binary_payload(typed_flag[0])
	if payload.has("__error__"):
		out["error"] = "Cannot save binary: " \
			+ str(payload["__error__"])
		return out
	var raw := var_to_bytes(payload)
	var body := PackedByteArray()
	body.resize(4)
	body.encode_u32(0, raw.size())
	body += raw.compress(FileAccess.COMPRESSION_ZSTD)
	if body.is_empty():
		out["error"] = "Cannot save binary: payload could not be encoded"
		return out
	var header := PackedByteArray()
	header.resize(_BINARY_HEADER_SIZE)
	for i in 4:
		header[i] = BINARY_MAGIC.unicode_at(i)
	header.encode_u16(4, BINARY_FORMAT_VERSION)
	header.encode_u16(6, 0)
	header.encode_u32(8, body.size())
	var digest := _sha256(body)
	for i in 32:
		header[12 + i] = digest[i]
	var bytes := header + body
	out["ok"] = true
	out["bytes"] = bytes
	out["byte_count"] = bytes.size()
	return out

## A table from .datum bytes: {ok, error, table, issues,
## version}. Corrupt structure (bad magic, unsupported
## version, truncated, checksum mismatch, wrong payload
## shape) refuses by name with table null; data that decodes
## but breaks schema rules returns the table with validate()
## issues named and ok=false, like from_json().
static func from_binary(bytes: PackedByteArray) -> Dictionary:
	var out := {"ok": false, "error": "", "table": null,
		"issues": [], "version": 0}
	if bytes.size() < _BINARY_HEADER_SIZE:
		out["error"] = "Not a Datum binary table (.datum) file: %d %s, shorter than the %d-byte header" \
			% [bytes.size(), DatumText.plural(bytes.size(), "byte", "bytes"), _BINARY_HEADER_SIZE]
		return out
	if bytes.slice(0, 4).get_string_from_ascii() != BINARY_MAGIC:
		out["error"] = "Not a Datum binary table (.datum) file: bad magic"
		return out
	var version := bytes.decode_u16(4)
	out["version"] = version
	if version != BINARY_FORMAT_VERSION:
		out["error"] = "Unsupported .datum format version %d (this build reads version %d)" \
			% [version, BINARY_FORMAT_VERSION]
		return out
	# The checksum covers the payload only, so a nonzero
	# reserved field is header corruption nothing else
	# catches; a future format that uses it bumps the
	# version above instead of riding in silently.
	if bytes.decode_u16(6) != 0:
		out["error"] = "Corrupt .datum file: reserved header field is %d, must be 0" \
			% bytes.decode_u16(6)
		return out
	var payload_len := bytes.decode_u32(8)
	if bytes.size() != _BINARY_HEADER_SIZE + payload_len:
		out["error"] = "Corrupt .datum file: header promises %d payload %s, file holds %d" \
			% [payload_len, DatumText.plural(payload_len, "byte", "bytes"), bytes.size() - _BINARY_HEADER_SIZE]
		return out
	var body := bytes.slice(_BINARY_HEADER_SIZE)
	if _sha256(body) != bytes.slice(12, _BINARY_HEADER_SIZE):
		out["error"] = "Corrupt .datum file: checksum mismatch (truncated or modified since save)"
		return out
	# Body: u32 raw size + ZSTD(var_to_bytes payload).
	if body.size() < 4:
		out["error"] = "Corrupt .datum file: payload too short"
		return out
	var raw_size := body.decode_u32(0)
	if raw_size > 512 * 1024 * 1024:
		out["error"] = "Corrupt .datum file: payload declares %d bytes" % raw_size
		return out
	var raw := body.slice(4).decompress(raw_size,
		FileAccess.COMPRESSION_ZSTD)
	if raw.size() != raw_size:
		out["error"] = "Corrupt .datum file: payload does not decompress to its declared size"
		return out
	body = raw
	# Judge the encoding before the engine decoder sees it:
	# a checksum-valid but corrupt/crafted payload otherwise
	# drew decoder ERROR spam (truncation, invalid UTF-8, an
	# Object encoding, a deep nest's cascade) under a generic
	# "not a table object", and a declared count could size
	# an allocation the payload never backed. See
	# DatumIO._binary_payload_issue.
	var payload_issue := DatumIO._binary_payload_issue(body)
	if payload_issue != "":
		out["error"] = "Corrupt .datum file: " + payload_issue
		return out
	var payload = bytes_to_var(body)
	if not (payload is Dictionary):
		out["error"] = "Corrupt .datum file: payload is not a table object"
		return out
	var data: Dictionary = payload
	if str(data.get("format", "")) != "datum-binary" \
			or not (data.get("version") is int) \
			or int(data.get("version", 0)) != version:
		out["error"] = "Corrupt .datum file: payload is not a version %d Datum table" \
			% version
		return out
	if not (data.get("columns") is Array):
		out["error"] = "Corrupt .datum file: payload needs columns[]"
		return out
	var rebuilt := _binary_rows(data)
	if str(rebuilt[0]) != "":
		out["error"] = "Corrupt .datum file: " + str(rebuilt[0])
		return out
	data["rows"] = rebuilt[1]
	var typed_flag := [false]
	var issues: Array = []
	for k in data.keys():
		if str(k) not in ["format", "version", "table_name",
				"columns", "rows", "editor_meta", "ids",
				"id_present", "col_values", "col_present",
				"extras", "raw_rows", "row_count"]:
			issues.append("Unknown top-level field: " + str(k))
	var t := DatumTable.new()
	if data.has("table_name") and not (data["table_name"] is String):
		issues.append("table_name is not a string")
	t.table_name = str(data.get("table_name", "Imported")) \
		if data.get("table_name") is String else "Imported"
	# Adopt the decoded containers directly: the payload
	# was just decoded and nothing else references it, so
	# the deep copy was pure overhead (most of
	# from_binary()'s cost past the decode). A typed
	# container holding nested containers still copies
	# to untype it, exactly as the copy always did.
	if typed_flag[0]:
		t.columns = _deep_copy_exact(data["columns"])
		t.rows = _deep_copy_exact(data["rows"])
	else:
		t.columns = data["columns"]
		t.rows = data["rows"]
	if data.has("editor_meta"):
		if data["editor_meta"] is Dictionary:
			t.editor_meta = _deep_copy_exact(data["editor_meta"]) \
				if typed_flag[0] else data["editor_meta"]
		else:
			issues.append("editor_meta is not an object: "
				+ _bounded_text(data["editor_meta"]))
	t._index_size = -1
	_sanitize_editor_meta(t, issues)
	issues.append_array(t.validate())
	out["table"] = t
	out["issues"] = issues
	out["ok"] = issues.is_empty()
	if not issues.is_empty():
		out["error"] = str(issues[0])
	return out

## Adopt dest as this table's own path after a save/load
## through it (Save As semantics): without this, a fresh
## table's later save_table_file() refused "no path", and
## a table loaded from orig.tres and saved-as copy.tres
## silently overwrote orig.tres on the next no-argument
## save while copy.tres kept the older edits.
## take_over_path, not resource_path assignment: assigning
## a path another cached resource owns spams an engine
## ERROR and clears the path to "".
func _adopt_saved_path(dest: String) -> void:
	var resolved := _resolved_resource_path(dest)
	if resolved == "":
		return
	_own_path = resolved
	if resolved == resource_path:
		return
	# Another live table may already own this path (a second
	# load_binary() of one .datum, a Save As onto a table
	# still held elsewhere): take_over_path steals the
	# identity and silently clears that holder's
	# resource_path, orphaning its pathless save. Record the
	# path on the holder first (unless it already remembers
	# a newer save-as target) so its save_table_file() falls
	# back to _own_path; this table still adopts the
	# identity, as load_binary/Save As promise.
	var holder = ResourceLoader.get_cached_ref(resolved)
	if holder is DatumTable and holder != self \
			and (holder as DatumTable)._own_path == "":
		(holder as DatumTable)._own_path = resolved
	take_over_path(resolved)

## Save THIS table object to path (default: its own
## resource_path), .tres/.res atomically or .datum binary.
## "" = saved, else why not. A successful explicit-path
## save adopts that path (Save As), so a later
## save_table_file() writes the same file; save_binary()
## stays an export door and adopts nothing.
## Datum.save_table(path) saves the cached table
## instead — a handle holding its own loaded copy (the C#
## DatumHandle) must save itself, or its edits
## silently vanish under success.
func save_table_file(path: String = "") -> String:
	# Pasted spellings ("RES:/x", "res:x", backslashes,
	# surrounding spaces) normalize like save_binary's,
	# and climbing above res:// refuses like save_binary
	# (this door wrote through both spellings before).
	var dest := DatumText._clean_path(path)
	if dest.is_empty():
		dest = DatumText._clean_path(resource_path)
	if dest.is_empty():
		# Identity was taken over by a later copy (see
		# _adopt_saved_path): _own_path is this table's file.
		dest = DatumText._clean_path(_own_path)
	if dest.is_empty():
		return "Table has no path; pass a .tres, .res or .datum path"
	var ext := dest.get_extension().to_lower()
	if ext == BINARY_EXTENSION:
		var bin_err := save_binary(dest)
		if bin_err == "":
			_adopt_saved_path(dest)
		return bin_err
	if ext != "tres" and ext != "res":
		return "save_table_file path must end in .tres, .res or .datum: " + dest
	if DatumText._escapes_project(dest):
		return "save_table_file path escapes the project: " + dest
	var write_issue := DatumIO._write_path_issue(dest)
	if write_issue != "":
		return "save_table_file " + write_issue
	# Plain-data guard: a cyclic value (direct assignment)
	# segfaulted ResourceSaver, a deep nest truncated in
	# .tres under success, and a leading U+FEFF stripped on
	# reload. Refuse by name; the destination stays untouched.
	var pissue := _tres_save_issue(ext)
	if pissue != "":
		return "Cannot save table: " + pissue
	# Create the parent folder like the .datum branch (and
	# save_binary / XLSX / extension export) already did:
	# save_table_file("user://saves/game.tres") on first run
	# refused "directory does not exist" while the same
	# call with .datum landed the file.
	var dir := dest.get_base_dir()
	if not dir.is_empty() and not DirAccess.dir_exists_absolute(dir):
		var mk := DirAccess.make_dir_recursive_absolute(dir)
		if mk != OK:
			return "Could not create directory %s (error %d)" \
				% [dir, mk]
	var err := _save_resource_atomic(self, dest)
	if err != OK:
		return "Could not save table to %s (error %d)" \
			% [dest, err]
	_adopt_saved_path(dest)
	return ""

## Write this table to a .datum file, atomically (temp file +
## rename; a read-only destination refuses untouched, a
## symlinked one is written through). The parent directory is
## created when missing, so a file can land in a
## fresh user:// folder on first run. "" = saved, else why not.
func save_binary(path: String) -> String:
	var dest := DatumText._clean_path(path)
	if dest.is_empty():
		return "save_binary needs a .datum path"
	if dest.get_extension().to_lower() != BINARY_EXTENSION:
		return "save_binary path must end in .datum: " + dest
	if DatumText._escapes_project(dest):
		return "save_binary path escapes the project: " + dest
	var write_issue := DatumIO._write_path_issue(dest)
	if write_issue != "":
		return "save_binary " + write_issue
	var made := to_binary()
	if not made.ok:
		return str(made.error)
	var dir := dest.get_base_dir()
	if not dir.is_empty() and not DirAccess.dir_exists_absolute(dir):
		var mk := DirAccess.make_dir_recursive_absolute(dir)
		if mk != OK:
			return "Could not create directory %s (error %d)" \
				% [dir, mk]
	var err := _write_bytes_atomic(dest, made.bytes)
	return "" if err == OK else \
		"Could not save binary to %s (error %d)" % [dest, err]

## Read a .datum file: from_binary()'s report plus path.
## A missing file, a non-.datum path and a corrupt file all
## refuse by name with table null.
static func load_binary(path: String) -> Dictionary:
	var src := DatumText._clean_path(path)
	var out := {"ok": false, "error": "", "table": null,
		"issues": [], "version": 0, "path": src}
	if src.is_empty() \
			or src.get_extension().to_lower() != BINARY_EXTENSION:
		out["error"] = "load_binary path must end in .datum: " + src
		return out
	if DatumText._escapes_project(src):
		out["error"] = "load_binary path escapes the project: " + src
		return out
	var scheme_issue := DatumText._scheme_issue(src)
	if scheme_issue != "":
		out["error"] = "load_binary " + scheme_issue
		return out
	if DirAccess.dir_exists_absolute(src):
		out["error"] = "a directory sits at %s; nothing read" % src
		return out
	if not FileAccess.file_exists(src):
		# A pipe/socket/device exists but is not a regular file: "No such"
		# would send the caller after a typo that is not there.
		out["error"] = ("Not a regular file (pipe/socket/device): " + src) \
			if DatumIO._is_special_file(src) \
				or DatumIO._is_special_file(
					DatumText._canonical_file_path(src)) \
			else "No such binary table: " + src
		return out
	var f := FileAccess.open(src, FileAccess.READ)
	if f == null:
		out["error"] = "Could not open binary table %s (error %d)" \
			% [src, FileAccess.get_open_error()]
		return out
	var bytes := f.get_buffer(f.get_length())
	f.close()
	out = from_binary(bytes)
	out["path"] = src
	# The table came from this file: adopt the path like a
	# loaded .tres carries its own, so save_table_file()
	# saves back here instead of refusing "no path", and
	# self-ref identity has a path to match against.
	if out.table is DatumTable:
		(out.table as DatumTable)._adopt_saved_path(src)
	return out
