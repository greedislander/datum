@tool
extends RefCounted
## Editor display text, summaries and reports: type/value
## labels, composite summaries, search matching, palette
## keys, diff/migration/rename/relationship report text,
## export text and the project scans behind them. Static
## and stateless — the editor state a helper reads (table,
## path, dirty, picker controls, …) is passed explicitly by
## datum_editor.gd's same-name wrappers. Native editor theme
## only — no colours are decided here.

const Helpers := preload("datum_editor_helpers.gd")
const Codegen := preload("datum_codegen.gd")

## Same value as the host const TEX_GRID_MAX_PATHS (kept there
## for its other call sites; keep the two in step).
const TEX_GRID_MAX_PATHS := 4000

## Same value as the host const TEX_GRID_EXTS (kept there
## for its other call sites; keep the two in step).
const TEX_GRID_EXTS := ["png", "jpg", "jpeg", "webp", "svg",
	"bmp", "tga", "dds", "ktx"]

## Same value as the host const RENAME_SCAN_MAX_ENTRIES (kept there
## for its other call sites; keep the two in step).
const RENAME_SCAN_MAX_ENTRIES := 30000

## Same value as the host const RENAME_SCAN_MAX_TRES (kept there
## for its other call sites; keep the two in step).
const RENAME_SCAN_MAX_TRES := 4000

## Same value as the host const RENAME_SCAN_MAX_RES (kept there
## for its other call sites; keep the two in step).
const RENAME_SCAN_MAX_RES := 128

## Same value as the host const RENAME_SCAN_MAX_CANDIDATES (kept there
## for its other call sites; keep the two in step).
const RENAME_SCAN_MAX_CANDIDATES := 256

## Same value as the host const EDITOR_EXTRA_TYPES (kept there
## for its other call sites; keep the two in step).
const EDITOR_EXTRA_TYPES := ["stringname", "random_range",
	"struct", "curve", "gradient"]

## Same value as the host const DIFF_SECTIONS (kept there
## for its other call sites; keep the two in step).
const DIFF_SECTIONS := [
	[["added_rows", "rows_added", "new_rows", "added"], "Added rows"],
	[["removed_rows", "rows_removed", "deleted_rows", "removed"], "Removed rows"],
	[["changed_rows", "rows_changed", "modified_rows", "changed"], "Changed rows"],
	[["added_columns", "columns_added", "new_columns"], "Added columns"],
	[["removed_columns", "columns_removed", "deleted_columns"], "Removed columns"],
	[["retyped_columns"], "Retyped columns"],
	[["modified_columns", "changed_columns", "columns_changed"], "Modified columns"],
	[["schema_diff", "schema_differences", "schema_changes", "schema"], "Schema differences"],
	[["issues", "warnings"], "Issues"],
]

## Real plurals in counted text a user reads ("1 row", never "1 row(s)").
## Shared by the editor and modules.
static func plural(n: int, one: String, many: String) -> String:
	return DatumText.plural(n, one, many)

## One identity for a table file in the editor, the same
## spelling the core doors adopt: cleaned (spaces,
## backslashes, short scheme, relative = res://, "//" /
## "/./" / "sub/../" folded), uid:// resolved, and a
## symlinked file/folder (or an absolute spelling of a
## res:// / user:// file) mapped to its real target.
## Keying by the handed spelling — open path, per-path
## lock/widths/rules/merge source, browser recents — would
## make the same file reached as "data//weapons.tres",
## through a linked folder, or by its absolute path a
## second table: its saved lock/widths would not apply,
## recents and Project Tables would list it twice, and
## deleting the canonical entry would leave the
## variant-spelled open table pointing at the deleted
## file. "" stays "" (unsaved).
static func _canonical_table_path(p: String) -> String:
	if p.strip_edges() == "":
		return ""
	return DatumText._resolved_resource_path(DatumText._clean_path(p))

## Why Copy/Bulk have nothing to act on, or "" when they
## do: a selection acts from behind the view, otherwise
## the shown rows are the scope — and a view hiding every
## row left both actions live clicks that only reported an error
## ("Nothing to copy" / "Nothing to bulk-edit").
static func _scope_empty_reason(table: DatumTable, selected: Dictionary,
		shown: int) -> String:
	if not selected.is_empty():
		return ""
	if table == null or table.rows.is_empty():
		return "No rows yet — + Add Row, Paste TSV or Import first"
	if shown <= 0:
		return "No rows shown — the search/filter hides all %d %s; clear it (Esc) or check rows first" % [table.rows.size(), plural(table.rows.size(), "row", "rows")]
	return ""

## Row Type label (Unreal's top-right): generated row class name.
static func _row_type_text(table: DatumTable) -> String:
	if not table:
		return ""
	return "Row Type: " + Codegen.class_name_for_table(table)

static func _schema_summary(table: DatumTable) -> String:
	if not table or table.columns.is_empty():
		return "(no columns yet — + Add Column shapes the schema)"
	# Bounded: this rides in the Row Type tooltip, and a
	# long column name / many columns shaped it whole.
	var parts: Array = []
	for i in mini(table.columns.size(), 12):
		var c = table.columns[i]
		if c is Dictionary:
			parts.append(_cap_summary("%s: %s" % [
				str(c.get("name", "")), _type_label(c)], 60))
		else:
			parts.append("(invalid column)")
	if table.columns.size() > 12:
		parts.append("…and %d more" % (table.columns.size() - 12))
	return _cap_summary(", ".join(parts), 640)

static func _editor_types() -> Array:
	var out: Array = []
	for t in DatumTable.TYPES: out.append(str(t))
	for t in EDITOR_EXTRA_TYPES:
		if not out.has(t): out.append(t)
	return out

static func _editor_element_types() -> Array:
	var out: Array = []
	for t in DatumTable.ELEMENT_TYPES: out.append(str(t))
	for t in EDITOR_EXTRA_TYPES:
		if not out.has(t): out.append(t)
	# Nested arrays: element_type="array" + inner_type .
	if not out.has("array"): out.append("array")
	return out

## Display text for a cell of the given column type. The extra
## types get a readable summary whatever shape the core stores
## (StringName, [min, max], {min, max}, Vector2, plain text).
static func _type_value_text(type: String, value: Variant) -> String:
	if type == "stringname":
		return str(value) if value != null else ""
	if type == "random_range":
		if DatumTable.new().has_method("format_random_range"):
			var formatted: String = DatumTable.format_random_range(value)
			if formatted != "":
				return formatted
		if value is Array and (value as Array).size() >= 2:
			return "%s..%s" % [DatumTable.value_to_text(value[0]),
				DatumTable.value_to_text(value[1])]
		if value is Dictionary:
			var d := value as Dictionary
			if d.has("min") or d.has("max"):
				return "%s..%s" % [DatumTable.value_to_text(d.get("min", "")),
					DatumTable.value_to_text(d.get("max", ""))]
		if value is Vector2:
			return "%s..%s" % [DatumTable.value_to_text(value.x),
				DatumTable.value_to_text(value.y)]
	return DatumTable.value_to_text(value)

static func _inner_type_of(c: Dictionary) -> String:
	return str(c.get("inner_type", "string")).strip_edges().to_lower()

static func _is_nested_array(c: Dictionary) -> bool:
	return str(c.get("type", "")) == "array" \
		and DatumTable.element_type_of(c) == "array"

static func _is_array_of_struct(c: Dictionary) -> bool:
	return str(c.get("type", "")) == "array" \
		and DatumTable.element_type_of(c) == "struct"

static func _is_composite(c: Dictionary) -> bool:
	return _is_nested_array(c) or _is_array_of_struct(c) \
		or str(c.get("type", "")) in ["struct", "curve", "gradient"]

## "array<array<int>>" / "struct{hp:int, mp:int}" / "curve" —
## the one type label header, Row Editor and dialogs share.
static func _type_label(c: Dictionary) -> String:
	var type := str(c.get("type", "string"))
	if _is_nested_array(c):
		return "array<array<%s>>" % _inner_type_of(c)
	if _is_array_of_struct(c):
		var sparts: Array = []
		for f in Helpers.struct_fields_of(c):
			sparts.append("%s:%s" % [str(f.name),
				_field_type_label(f)])
		return "array<struct{%s}>" % ", ".join(sparts)
	if type == "array":
		return "array<%s>" % DatumTable.element_type_of(c)
	if type == "struct":
		var parts: Array = []
		for f in Helpers.struct_fields_of(c):
			parts.append("%s:%s" % [str(f.name),
				_field_type_label(f)])
		return "struct{%s}" % ", ".join(parts) \
			if not parts.is_empty() else "struct"
	return type

## One struct field's type as a label: "int", "array<int>",
## "array<array<int>>", "struct{x:float, y:float}", "curve".
static func _field_type_label(f: Dictionary) -> String:
	return _type_label(_field_column_dict(f))

## A struct field as the pseudo-column the rest of the editor
## (summary, default, Row Editor, coerce probe) already speaks:
## {name, type, element_type?, inner_type?, fields?, options?,
## ref_table?} — the same keys a real column carries, so a
## nested field needs no second vocabulary. Unknown extra keys
## on the stored field ride along untouched.
static func _field_column_dict(f: Dictionary) -> Dictionary:
	var out := DatumTable._deep_copy(f) if f is Dictionary else {}
	out["name"] = str(f.get("name", ""))
	out["type"] = str(f.get("type", "string")).strip_edges().to_lower()
	out["required"] = false
	if not (out.get("options") is Array):
		out["options"] = []
	return out

## The type default for one struct field, composite included.
static func _field_default(f: Dictionary) -> Variant:
	var pc := _field_column_dict(f)
	if str(pc.type) in ["struct", "curve", "gradient", "array"]:
		return _composite_default(pc)
	return DatumTable.default_for(str(pc.type),
		pc.options if pc.options is Array else [])

## The editor-side default for a composite column/field (the
## core's default_for cannot see these shapes; blank Default
## in the column dialog means this).
static func _composite_default(c: Dictionary) -> Variant:
	match str(c.get("type", "")):
		"struct":
			var out := {}
			for f in Helpers.struct_fields_of(c):
				out[str(f.name)] = _field_default(f)
			return out
		"curve":
			# No easing key: absent reads as linear, and the
			# dialog writes the key explicitly on Apply.
			return {"points": [[0.0, 0.0], [1.0, 1.0]]}
		"gradient":
			return {"stops": [[0.0, _color_hex(Color.BLACK)],
				[1.0, _color_hex(Color.WHITE)]]}
		_:
			return []

static func _color_hex(col: Color) -> String:
	return "#" + col.to_html(col.a < 1.0)

## "#rrggbb" / "rrggbb" / a Color -> Color, or null.
static func _parse_hex_color(v: Variant) -> Variant:
	if v is Color:
		return v
	var text := str(v).strip_edges()
	if Color.html_is_valid(text):
		return Color.html(text)
	return null

## One finite coordinate from a number or numeric text (the
## forms core curve/gradient coerce accepts), [ok, float].
static func _dialog_coord(v: Variant) -> Array:
	if v is int:
		return [true, float(v)]
	if v is float:
		return [is_finite(v), v]
	if v is String or v is StringName:
		var parsed := DatumTable._parse_float_text(str(v).strip_edges())
		return [parsed.ok, float(parsed.value)]
	return [false, 0.0]

## Raw point/stop list of a stored cell (Dictionary form, bare
## list, or JSON text), [] when there is none to read.
static func _dialog_items_of(value: Variant, key: String) -> Array:
	var raw: Variant = value
	if raw is String or raw is StringName:
		var text := str(raw).strip_edges()
		if text.is_empty():
			return []
		var json := JSON.new()
		if json.parse(text) != OK:
			return []
		raw = json.data
	if raw is Dictionary:
		var items = (raw as Dictionary).get(key)
		return items if items is Array else []
	return raw if raw is Array else []

## Curve cell -> [[x, y], ...] floats sorted by x; [] when the
## stored shape is not a curve (validate() names it; the grid
## summary shows the warning form). Every form core coerce
## accepts reads whole (text coords, {x, y} / Vector2 points,
## JSON text): the old number-only read dropped those points
## from the dialog, and Apply then deleted them for good.
## Null/"" stays [] here (coerce's type default must not
## invent points in a summary). An invalid-but-representable
## draft (duplicate x, unknown easing) still lists its points
## so the dialog can fix it; _curve_dialog_lossy names the
## rest, whose Apply the dialog refuses.
static func _curve_points_of(value: Variant) -> Array:
	if value == null or ((value is String or value is StringName)
			and str(value).strip_edges().is_empty()):
		return []
	var res := DatumTable.coerce(value, {"type": "curve"})
	if res.ok:
		return res.value["points"]
	var out: Array = []
	for pt in _dialog_items_of(value, "points"):
		var pair: Array = []
		if pt is Vector2 or pt is Vector2i:
			pair = [pt.x, pt.y]
		elif pt is Array and (pt as Array).size() == 2:
			pair = [pt[0], pt[1]]
		elif pt is Dictionary and (pt as Dictionary).size() == 2 \
				and (pt as Dictionary).has("x") \
				and (pt as Dictionary).has("y"):
			pair = [(pt as Dictionary)["x"], (pt as Dictionary)["y"]]
		else:
			continue
		var cx := _dialog_coord(pair[0])
		var cy := _dialog_coord(pair[1])
		if cx[0] and cy[0]:
			out.append([float(cx[1]), float(cy[1])])
	out.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	return out

## True when the curve dialog cannot show the whole stored
## value, so Apply would silently delete the unseen part
## (unknown keys, a point that is not an [x, y] pair, junk
## shapes). Duplicate x / unknown easing are NOT lossy: the
## dialog shows them and the user can fix them there.
static func _curve_dialog_lossy(value: Variant) -> bool:
	if value == null or ((value is String or value is StringName)
			and str(value).strip_edges().is_empty()):
		return false
	if DatumTable.coerce(value, {"type": "curve"}).ok:
		return false
	var raw: Variant = value
	if raw is String or raw is StringName:
		var json := JSON.new()
		if json.parse(str(raw).strip_edges()) != OK:
			return true
		raw = json.data
	if raw is Dictionary:
		for k in (raw as Dictionary).keys():
			if not (k is String or k is StringName) \
					or str(k) not in ["points", "easing"]:
				return true
		if not ((raw as Dictionary).get("points") is Array):
			return true
	elif not (raw is Array):
		return true
	# Every listed point must be representable; a duplicate x
	# is the one coerce refusal the dialog itself can repair.
	return _curve_points_of(value).size() \
		!= _dialog_items_of(value, "points").size()

## Curve cell -> its easing name, canonical ("linear" when
## absent); "" when a stored name is not one the core reads —
## the dialog keeps that text visible instead of silently
## rewriting it to linear on Apply.
static func _curve_easing_of(value: Variant) -> String:
	if value is Dictionary \
			and (value as Dictionary).has("easing"):
		return DatumTable.curve_easing_name(
			(value as Dictionary)["easing"])
	return "linear"

## Gradient cell -> [[offset, "#hex"], ...] sorted by offset.
## Every form core coerce accepts reads whole (named/Color
## stops, text offsets, JSON text), like _curve_points_of;
## null/"" stays []. A representable draft (duplicate offset)
## still lists its stops; _gradient_dialog_lossy names the
## rest, whose Apply the dialog refuses instead of clamping
## an offset into range or dropping a stop unseen.
static func _gradient_stops_of(value: Variant) -> Array:
	if value == null or ((value is String or value is StringName)
			and str(value).strip_edges().is_empty()):
		return []
	var res := DatumTable.coerce(value, {"type": "gradient"})
	if res.ok:
		return res.value["stops"]
	var out: Array = []
	for s in _dialog_items_of(value, "stops"):
		if not (s is Array and (s as Array).size() == 2):
			continue
		var co := _dialog_coord(s[0])
		if not co[0]:
			continue
		var cres := DatumTable.coerce(s[1], {"type": "color"})
		if not cres.ok:
			continue
		var c: Color = cres.value
		if c.r < 0.0 or c.r > 1.0 or c.g < 0.0 or c.g > 1.0 \
				or c.b < 0.0 or c.b > 1.0 or c.a < 0.0 or c.a > 1.0:
			continue
		out.append([clampf(float(co[1]), 0.0, 1.0), _color_hex(c)])
	out.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	return out

## True when the gradient dialog cannot show the whole stored
## value (unknown keys, a stop that is not an [offset, color]
## pair, an offset outside 0..1 the strip would clamp, a
## color outside 0..1 / unparseable). Duplicate offset is
## NOT lossy: the dialog shows it and can repair it.
static func _gradient_dialog_lossy(value: Variant) -> bool:
	if value == null or ((value is String or value is StringName)
			and str(value).strip_edges().is_empty()):
		return false
	if DatumTable.coerce(value, {"type": "gradient"}).ok:
		return false
	var raw: Variant = value
	if raw is String or raw is StringName:
		var json := JSON.new()
		if json.parse(str(raw).strip_edges()) != OK:
			return true
		raw = json.data
	if raw is Dictionary:
		for k in (raw as Dictionary).keys():
			if not (k is String or k is StringName) \
					or str(k) != "stops":
				return true
		if not ((raw as Dictionary).get("stops") is Array):
			return true
	elif not (raw is Array):
		return true
	for s in _dialog_items_of(value, "stops"):
		if not (s is Array and (s as Array).size() == 2):
			return true
		var co := _dialog_coord(s[0])
		if not co[0] or float(co[1]) < 0.0 or float(co[1]) > 1.0:
			return true
		var cres := DatumTable.coerce(s[1], {"type": "color"})
		if not cres.ok:
			return true
		var c: Color = cres.value
		if c.r < 0.0 or c.r > 1.0 or c.g < 0.0 or c.g > 1.0 \
				or c.b < 0.0 or c.b > 1.0 or c.a < 0.0 or c.a > 1.0:
			return true
	return false

## Display cap for one-line cell summaries: the grid
## button ellipsizes at column width and the Full-value
## tooltip caps at 600, so building more only froze the
## refresh (5k tags built 44k chars, one huge element
## 50k, a 300-field struct 64k — every refresh).
static func _cap_summary(text: String, cap: int = 600) -> String:
	return text if text.length() <= cap \
		else text.left(cap - 1) + "…"

## One struct field's value in a summary: scalars as text,
## composite fields through the same one-line summary (bounded
## by its own caps), plain arrays joined like the grid does.
static func _field_summary_text(f: Dictionary, value: Variant) -> String:
	var pc := _field_column_dict(f)
	if _is_composite(pc):
		return _composite_summary_text(pc, value)
	if str(pc.type) == "array":
		if not (value is Array):
			var bad := _cap_summary(DatumTable.value_to_text(value))
			return "⚠ " + bad if bad != "" else "(empty)"
		if (value as Array).is_empty():
			return "(empty)"
		var parts: Array = []
		for i in mini((value as Array).size(), 6):
			var t := _cap_summary(_type_value_text(
				DatumTable.element_type_of(pc), value[i]), 120)
			parts.append(t if t != "" else "(blank)")
		if (value as Array).size() > 6:
			parts.append("…")
		return _cap_summary("[%s]" % ", ".join(parts))
	return _cap_summary(_type_value_text(str(pc.type), value))

## One-line grid summary for composite cells (bounded: a huge
## nested list must not build a huge string per refresh).
static func _composite_summary_text(c: Dictionary, value: Variant) -> String:
	var type := str(c.get("type", ""))
	if _is_nested_array(c):
		if not (value is Array):
			var bad := _cap_summary(DatumTable.value_to_text(value))
			return "⚠ " + bad if bad != "" else "(empty)"
		if (value as Array).is_empty():
			return "(empty)"
		var outer: Array = []
		for i in mini((value as Array).size(), 4):
			var inner = value[i]
			if inner is Array:
				var parts: Array = []
				for j in mini((inner as Array).size(), 6):
					var t := _cap_summary(_type_value_text(
						_inner_type_of(c), inner[j]), 120)
					parts.append(t if t != "" else "(blank)")
				if (inner as Array).size() > 6:
					parts.append("…")
				outer.append("[%s]" % ", ".join(parts))
			else:
				outer.append("⚠ " + _cap_summary(
					DatumTable.value_to_text(inner), 120))
		if (value as Array).size() > 4:
			outer.append("…")
		return _cap_summary(", ".join(outer))
	if _is_array_of_struct(c):
		if not (value is Array):
			var bad0 := _cap_summary(DatumTable.value_to_text(value))
			return "⚠ " + bad0 if bad0 != "" else "(empty)"
		if (value as Array).is_empty():
			return "(empty)"
		var items: Array = []
		var probe := {"name": str(c.get("name", "")), "type": "struct",
			"fields": c.get("fields", [])}
		for i in mini((value as Array).size(), 3):
			items.append("{%s}" % _composite_summary_text(probe, value[i]))
		if (value as Array).size() > 3:
			items.append("…")
		return _cap_summary(", ".join(items))
	if type == "struct":
		if not (value is Dictionary):
			var bad2 := _cap_summary(DatumTable.value_to_text(value))
			return "⚠ " + bad2 if bad2 != "" else "(empty)"
		var parts2: Array = []
		var fields := Helpers.struct_fields_of(c)
		var used := 0
		for fi in fields.size():
			var f: Dictionary = fields[fi]
			var fv = (value as Dictionary).get(str(f.name))
			var part := "%s: %s" % [
				_cap_summary(str(f.name), 60),
				_field_summary_text(f, fv) if fv != null else "—"]
			if used + part.length() > 560 and not parts2.is_empty():
				parts2.append("… (%d fields)" % fields.size())
				break
			parts2.append(_cap_summary(part, 200))
			used += part.length() + 2
		if parts2.is_empty():
			for k in (value as Dictionary).keys().slice(0, 6):
				parts2.append("%s: %s" % [
					_cap_summary(str(k), 60),
					_cap_summary(DatumTable.value_to_text(value[k]), 120)])
		return _cap_summary(", ".join(parts2)) \
			if not parts2.is_empty() else "(empty)"
	if type == "curve":
		var pts := _curve_points_of(value)
		if pts.is_empty():
			var bad3 := _cap_summary(DatumTable.value_to_text(value))
			return "⚠ " + bad3 if bad3 != "" else "(no points)"
		var easing := _curve_easing_of(value)
		return _cap_summary("%d %s (%s, %s) → (%s, %s)%s" % [pts.size(), plural(pts.size(), "pt", "pts"),
			_curve_num(float(pts[0][0])),
			_curve_num(float(pts[0][1])),
			_curve_num(float(pts[pts.size() - 1][0])),
			_curve_num(float(pts[pts.size() - 1][1])),
			" · " + easing if easing not in ["", "linear"] else ""])
	if type == "gradient":
		var stops := _gradient_stops_of(value)
		if stops.is_empty():
			var bad4 := _cap_summary(DatumTable.value_to_text(value))
			return "⚠ " + bad4 if bad4 != "" else "(no stops)"
		var hexes: Array = []
		for s in stops.slice(0, 4):
			hexes.append(_cap_summary(str(s[1]), 60))
		if stops.size() > 4:
			hexes.append("…")
		return _cap_summary("%d %s %s" % [stops.size(), plural(stops.size(), "stop", "stops"), " → ".join(hexes)])
	return _cap_summary(DatumTable.value_to_text(value))

## True when the core table carries editor_meta :
## lock + conditional rules then live IN the .tres and travel
## with the file. Older cores/tables keep the per-path editor
## metadata fallback.
static func _has_editor_meta(table: DatumTable) -> bool:
	if not table:
		return false
	for prop in table.get_property_list():
		if str(prop.get("name", "")) == "editor_meta":
			return true
	return false

static func _table_editor_meta(table: DatumTable) -> Dictionary:
	if not _has_editor_meta(table):
		return {}
	var meta = table.get("editor_meta")
	return meta if meta is Dictionary else {}

static func history_report_text(_history: Array) -> String:
	var lines: Array = ["Datum change history (this session, %d entr%s)" % [
		_history.size(), "y" if _history.size() == 1 else "ies"]]
	if _history.is_empty():
		lines.append("(no changes yet)")
	for e in _history:
		lines.append("%s  %-14s %s" % [str(e.get("time", "")),
			str(e.get("action", "")), str(e.get("detail", ""))])
	return "\n".join(lines) + "\n"

## The column's display alias (e.g. an Arabic label) or "".
## A core action wins when it lands (table.column_display_name),
## then the stored display_name key; a non-string stored
## value (hand-edited .tres) reads as no alias, never a
## script error mid-refresh. The code name stays the key
## everywhere else (rows, CSV/JSON, generated code), and
## Edit Column mutates the column dict in place, so an alias
## set via code/JSON survives dialog edits untouched.
static func column_display_name(table: DatumTable, c: Dictionary) -> String:
	var cn := str(c.get("name", ""))
	if table and cn != "" \
			and table.has_method("column_display_alias"):
		var alias_only: Variant = table.call(
			"column_display_alias", cn)
		if alias_only is String or alias_only is StringName:
			var core_alias := str(alias_only).strip_edges()
			if core_alias != "" and core_alias != cn:
				return core_alias
	if table and cn != "" and table.has_method("column_display_name"):
		var from_core: Variant = table.call("column_display_name", cn)
		if from_core is String or from_core is StringName:
			var core_alias := str(from_core).strip_edges()
			if core_alias != "" and core_alias != cn:
				return core_alias
	var raw: Variant = c.get("display_name", "")
	if raw is String or raw is StringName:
		var alias := str(raw).strip_edges()
		if alias != "" and alias != cn:
			return alias
	return ""

## Call the first action the module actually carries
## (has_method-guarded, since a module may name its action
## differently). arg_variants maps declared arity -> args,
## -1 is the fallback for an unlisted arity. {found, value};
## found=false means no known action on the module.
static func _call_module_door(inst: Object, names: Array,
		arg_variants: Dictionary) -> Dictionary:
	if not inst:
		return {"found": false, "value": null}
	for name_v in names:
		var method := str(name_v)
		if not inst.has_method(method):
			continue
		var arity := _method_arg_count(inst, method)
		var args: Array = arg_variants.get(arity,
			arg_variants.get(-1, []))
		return {"found": true, "value": inst.callv(method, args)}
	return {"found": false, "value": null}

static func _first_text(d: Dictionary, keys: Array) -> String:
	for k in keys:
		var v: Variant = d.get(k, "")
		if (v is String or v is StringName) \
				and str(v).strip_edges() != "":
			return str(v).strip_edges()
	return ""

static func _this_table_label(table: DatumTable, path: String) -> String:
	if table and str(table.table_name).strip_edges() != "":
		return str(table.table_name).strip_edges()
	if path != "":
		return path.get_file().get_basename()
	return "(unsaved table)"

## One ref edge, canonical whatever the source:
## {from_table, from_column, to_table, to_path, kind,
## referenced} — referenced counts distinct row ids the
## cells name; -1 when the source did not count them.
static func _relationship_edge(from_table: String, from_column: String,
		to_path: String, kind: String, referenced: int,
		from_path: String = "") -> Dictionary:
	return {"from_table": from_table, "from_column": from_column,
		"from_path": from_path,
		"to_table": to_path.get_file().get_basename()
			if to_path != "" else "",
		"to_path": to_path, "kind": kind,
		"referenced": referenced}

## Distinct non-empty ids a ref cell value names (one id, or
## an array of them); corrupt shapes contribute nothing.
static func _ref_ids_in(value: Variant, is_array: bool, into: Dictionary) -> void:
	if is_array:
		if value is Array:
			for v in value:
				_ref_ids_in(v, false, into)
		return
	if value is String or value is StringName:
		var id := str(value).strip_edges()
		if id != "":
			into[id] = true

static func _column_ref_count(table: DatumTable, cn: String, is_array: bool) -> int:
	var ids := {}
	for r in table.rows:
		if r is Dictionary and r.get("values") is Dictionary:
			_ref_ids_in((r["values"] as Dictionary).get(cn),
				is_array, ids)
	return ids.size()

static func _struct_field_ref_count(table: DatumTable, cn: String, fname: String,
		is_array: bool, column_is_array: bool) -> int:
	var ids := {}
	for r in table.rows:
		if not (r is Dictionary
				and r.get("values") is Dictionary):
			continue
		var cell: Variant = (r["values"] as Dictionary).get(cn)
		var structs = cell if column_is_array \
			and cell is Array else [cell]
		for s in structs:
			if s is Dictionary:
				_ref_ids_in((s as Dictionary).get(fname),
					is_array, ids)
	return ids.size()

## Outgoing ref edges computed inline from the schema:
## ref / array<ref> columns plus ref fields inside struct
## and array<struct> columns. The fallback when
## datum_relationships.gd is absent from the build.
static func _outgoing_relationship_edges(table: DatumTable, path: String) -> Array:
	var edges: Array = []
	if not table:
		return edges
	var from := _this_table_label(table, path)
	for c in table.columns:
		if not (c is Dictionary):
			continue
		var cn := str(c.get("name", ""))
		var ctype := str(c.get("type", ""))
		if _is_ref_column(c):
			var is_array := ctype == "array"
			edges.append(_relationship_edge(from, cn,
				DatumTable.ref_table_of(c),
				"array<ref>" if is_array else "ref",
				_column_ref_count(table, cn, is_array), path))
		elif ctype == "struct" or _is_array_of_struct(c):
			for f in Helpers.struct_fields_of(c):
				var ftype := str(f.get("type", ""))
				var f_is_ref := ftype == "ref" or (ftype == "array"
					and str(f.get("element_type", "")) == "ref")
				if not f_is_ref:
					continue
				var fname := str(f.get("name", ""))
				edges.append(_relationship_edge(from,
					cn + "." + fname, DatumTable.ref_table_of(f),
					"array<ref>" if ftype == "array" else "ref",
					_struct_field_ref_count(table, cn, fname,
						ftype == "array", ctype == "array"), path))
	return edges

## Project tables whose ref columns point at this table's
## file (the rename-references scan, read-only here). Empty
## for a never-saved table: nothing can point at it yet.
## {edges, notes, incomplete}
static func _incoming_relationship_edges(table: DatumTable, path: String) -> Dictionary:
	var edges: Array = []
	if path == "" or not table:
		return {"edges": edges, "notes": [], "incomplete": false}
	var scan := _scan_referrers(path)
	var self_key := DatumTable._ref_target_key(path)
	var uid := ResourceUID.path_to_uid(path)
	for cand in scan.get("candidates", []):
		var t: DatumTable = cand.get("table")
		if not t:
			continue
		var from := str(cand.get("table_name", "")).strip_edges()
		if from == "":
			from = str(cand.get("path", "")) \
				.get_file().get_basename()
		for c in t.columns:
			if not (c is Dictionary) or not _is_ref_column(c):
				continue
			var raw := DatumTable.ref_table_of(c)
			if DatumTable._ref_target_key(raw) != self_key and not (
					uid.begins_with("uid://") and raw == uid):
				continue
			var is_array := str(c.get("type", "")) == "array"
			var cn := str(c.get("name", ""))
			var ids := {}
			for r in t.rows:
				if r is Dictionary \
						and r.get("values") is Dictionary:
					_ref_ids_in(
						(r["values"] as Dictionary).get(cn),
						is_array, ids)
			var edge := _relationship_edge(from, cn, path,
				"array<ref>" if is_array else "ref", ids.size(),
				str(cand.get("path", "")))
			edge["to_table"] = _this_table_label(table, path)
			edges.append(edge)
	return {"edges": edges, "notes": scan.get("notes", []),
		"incomplete": bool(scan.get("incomplete", false))}

## A module edge dict in whatever key spelling, canonicalized;
## {} when it names neither end (skipped, not shown as junk).
static func _normalize_relationship_edge(table: DatumTable, path: String,
		raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {}
	var d := raw as Dictionary
	var from_table := _first_text(d, ["from_table", "from_name",
		"from", "source_table", "source", "table"])
	var from_column := _first_text(d, ["from_column", "column",
		"field", "from_field"])
	var from_path := _first_text(d, ["from_path", "source_path"])
	var to_path := _first_text(d, ["to_path", "ref_path",
		"target_path", "ref_table"])
	var to_table := _first_text(d, ["to_table", "to_name", "to",
		"target_table", "target", "ref_table"])
	if to_table.contains("/") or to_table.ends_with(".tres") \
			or to_table.ends_with(".res"):
		if to_path == "":
			to_path = to_table
		to_table = to_path.get_file().get_basename()
	if from_table == "" and to_table == "" and to_path == "":
		return {}
	if from_table == "":
		from_table = _this_table_label(table, path)
	var kind := _first_text(d, ["kind", "type"])
	var referenced := -1
	for k in ["referenced", "referenced_count", "distinct",
			"count", "refs", "references"]:
		if d.get(k) is int or d.get(k) is float:
			referenced = int(d[k])
			break
	return {"from_table": from_table, "from_path": from_path,
		"from_column": from_column, "to_table": to_table,
		"to_path": to_path,
		"kind": kind if kind != "" else "ref",
		"referenced": referenced}

static func _relationship_edge_line(e: Dictionary) -> String:
	var target := str(e.get("to_table", ""))
	var to_path := str(e.get("to_path", ""))
	var line := "- %s.%s -> %s" % [str(e.get("from_table", "")),
		str(e.get("from_column", "")),
		target if target != "" else "(no target table set)"]
	if to_path != "" and to_path != target:
		line += " (%s)" % to_path
	line += " [%s" % str(e.get("kind", "ref"))
	var referenced := int(e.get("referenced", -1))
	if referenced >= 0:
		line += ", %d referenced row %s" % [referenced, plural(referenced, "id", "ids")]
	return line + "]"

static func _relationship_list_text(table: DatumTable, path: String, edges: Array,
		notes: Array) -> String:
	var lines: Array = [
		"Datum relationships — %s (%d ref %s)" % [
			_this_table_label(table, path), edges.size(), plural(edges.size(), "edge", "edges")]]
	if edges.is_empty():
		lines.append("(no ref columns — a ref column points at another table's row ids; add one via Add Column, type ref)")
	for e in edges:
		lines.append(_relationship_edge_line(e))
	for n in notes:
		lines.append("Note: " + str(n))
	return "\n".join(lines) + "\n"

static func _relationship_mermaid(table: DatumTable, path: String, edges: Array) -> String:
	var lines: Array = ["flowchart LR"]
	if edges.is_empty():
		lines.append("    %% no ref columns in "
			+ _this_table_label(table, path))
		return "\n".join(lines) + "\n"
	var node_ids := {}
	var next_id := 0
	# Node identity is the path when known: two same-named
	# tables in different folders are two nodes, not a
	# self-loop.
	var key_of := func(e: Dictionary, side: String) -> String:
		var pth := str(e.get(side + "_path", ""))
		return pth if pth != "" else str(e.get(side + "_table", ""))
	for e in edges:
		var to_label := str(e.get("to_table", ""))
		if to_label == "":
			to_label = "(no target table set)"
		for pair in [[key_of.call(e, "from"),
				str(e.get("from_table", ""))],
				[key_of.call(e, "to"), to_label]]:
			if not node_ids.has(pair[0]):
				node_ids[pair[0]] = "T%d" % next_id
				next_id += 1
				lines.append("    %s[\"%s\"]" % [node_ids[pair[0]],
					str(pair[1]).replace("\\", "\\\\")
						.replace("\"", "'")])
	for e in edges:
		var edge_label := str(e.get("from_column", ""))
		if str(e.get("kind", "ref")) != "ref":
			edge_label += " (" + str(e.get("kind", "")) + ")"
		lines.append("    %s -->|\"%s\"| %s" % [
			node_ids[key_of.call(e, "from")],
			edge_label.replace("\\", "\\\\").replace("\"", "'"),
			node_ids[key_of.call(e, "to")]])
	return "\n".join(lines) + "\n"

static func _xlsx_export_result(value: Variant, p: String) -> Dictionary:
	if value is PackedByteArray:
		return _write_xlsx_bytes(p, value)
	if value is Dictionary:
		var d := value as Dictionary
		var issues: Array = d.get("issues", []) \
			if d.get("issues") is Array else []
		if str(d.get("error", "")) != "":
			return {"ok": false, "error": str(d.error),
				"issues": issues}
		var bytes: Variant = d.get("bytes", d.get("data", null))
		if bytes is PackedByteArray \
				and not (bytes as PackedByteArray).is_empty():
			var written := _write_xlsx_bytes(p, bytes)
			written["issues"] = issues
			return written
		if FileAccess.file_exists(p):
			return {"ok": true, "error": "", "issues": issues}
		return {"ok": false, "issues": issues,
			"error": "XLSX module reported success but wrote no file at %s." % p}
	if value is int:
		return {"ok": value == OK, "issues": [],
			"error": "" if value == OK else
				"Cannot write %s: %s" % [p, error_string(value)]}
	if value is bool:
		return {"ok": value, "issues": [],
			"error": "" if value else
				"XLSX export failed for %s." % p}
	if value is String or value is StringName:
		return {"ok": str(value) == "", "error": str(value),
			"issues": []}
	if FileAccess.file_exists(p):
		return {"ok": true, "error": "", "issues": []}
	return {"ok": false, "issues": [],
		"error": "XLSX module returned nothing and wrote no file at %s." % p}

static func _write_xlsx_bytes(p: String, bytes: PackedByteArray) -> Dictionary:
	if bytes.is_empty():
		return {"ok": false, "issues": [],
			"error": "XLSX module returned an empty workbook for %s." % p}
	# Atomic like every other export: the direct WRITE
	# truncated the previous workbook first and ignored
	# store_buffer's result (partial file, ok=true).
	var werr := DatumTable._write_bytes_atomic(p, bytes)
	if werr != OK:
		return {"ok": false, "issues": [],
			"error": "Cannot write %s: %s" % [p,
				error_string(werr)]}
	return {"ok": true, "error": "", "issues": []}

static func _cond_rule_text(rule: Dictionary) -> String:
	var symbols := {"gt": ">", "lt": "<", "eq": "=", "contains": "contains"}
	# _name_text + caps, never str(): a hand-edited rule
	# carrying a cyclic container column/value/role
	# ERROR-spammed recursion in the list and tooltips,
	# and a huge value flooded them whole.
	var cap := func(v: Variant, n: int) -> String:
		var text := DatumTable._name_text(v)
		return text if text.length() <= n else text.left(n - 1) + "…"
	return "%s %s %s → %s" % [cap.call(rule.get("column", ""), 60),
		str(symbols.get(cap.call(rule.get("op", ""), 20), "?")),
		cap.call(rule.get("value", ""), 80),
		cap.call(rule.get("role", ""), 30)]

static func _cond_rule_matches(rule: Dictionary, value: Variant) -> bool:
	var op := str(rule.get("op", ""))
	var want := str(rule.get("value", ""))
	var text := DatumTable.value_to_text(value)
	if op == "contains":
		return want != "" and text.to_lower().contains(want.to_lower())
	# Numeric when both sides read as numbers (int64-exact text
	# included via float only past the exact range — a tint
	# boundary, not stored data).
	var cell_num: Variant = null
	if (value is int or value is float) and not (value is bool):
		cell_num = float(value)
	else:
		var parsed := DatumTable._parse_float_text(text.strip_edges())
		if parsed.ok:
			cell_num = float(parsed.value)
	var want_parsed := DatumTable._parse_float_text(want.strip_edges())
	if cell_num != null and want_parsed.ok:
		var w := float(want_parsed.value)
		match op:
			"gt": return float(cell_num) > w
			"lt": return float(cell_num) < w
			"eq": return float(cell_num) == w
	if op == "eq":
		return text.to_lower() == want.strip_edges().to_lower()
	return false

## First matching rule for a cell, or {} — invalid tint still
## wins over it in the grid (a broken rule outranks a tint).
static func _cond_for(cond_rules: Array, cn: String, value: Variant) -> Dictionary:
	for rule in cond_rules:
		if rule is Dictionary and str(rule.get("column", "")) == cn \
				and _cond_rule_matches(rule, value):
			return rule
	return {}

## Category identity: one key everywhere the editor
## compares categories. Group-by-category folded case
## while the list/dialog/filter compared spellings
## exactly, so Combat/combat (or NFC/NFD twins) were
## three categories to the filter and one to Group —
## filtering by one hid its twins. First spelling wins
## as the shown name, like column names.
static func _category_key(cat: String) -> String:
	return DatumText._identity_key(cat.strip_edges())

static func _category_text(c: Dictionary) -> String:
	var cat = c.get("category", "")
	return str(cat).strip_edges() \
		if cat is String or cat is StringName else ""

static func _canonical_category(table: DatumTable,
		cat: String) -> String:
	var want := _category_key(cat)
	if want == "":
		return ""
	if table:
		for c in table.columns:
			if c is Dictionary:
				var have := _category_text(c)
				if have != "" and _category_key(have) == want:
					return have
	return cat.strip_edges()

static func column_categories(table: DatumTable) -> Array:
	var out: Array = []
	var seen := {}
	if table:
		for c in table.columns:
			if c is Dictionary:
				var cat := _category_text(c)
				var key := _category_key(cat)
				if cat != "" and not seen.has(key):
					seen[key] = true
					out.append(cat)
	return out

## Bounded "a, b, c, …and N more" for name lists that ride
## in labels/tooltips (categories in the Edit menu and
## category dialog): joining every name whole would let one
## imported long category flood both.
static func _bounded_name_list(names: Array) -> String:
	var shown: Array = []
	for i in mini(names.size(), 6):
		shown.append(_cap_summary(str(names[i]), 40))
	if names.size() > 6:
		shown.append("…and %d more" % (names.size() - 6))
	return ", ".join(shown)

static func _method_arg_count(obj: Object, method: String) -> int:
	for m in obj.get_method_list():
		if str(m.get("name", "")) == method:
			return (m.get("args", []) as Array).size()
	return -1

## Whole table, chosen columns only. Integration point: when
## the core report accepts a columns argument
## (to_csv_report(include_schema, columns) /
## to_json_report(columns)) it is called directly; until then
## a subset table with just those columns feeds the existing
## report, so the text/schema line carry exactly the selection.
static func export_columns_text(table: DatumTable, is_json: bool,
		columns: Array) -> Dictionary:
	var cols: Array = []
	for c in table.columns:
		if c is Dictionary and columns.has(str(c.get("name", ""))) \
				and not cols.has(str(c.get("name", ""))):
			cols.append(str(c.get("name", "")))
	if cols.is_empty():
		return {"ok": false, "text": "", "columns": cols,
			"error": "No columns selected — check at least one column to export."}
	var report: Dictionary
	var arity := _method_arg_count(table,
		"to_json_report" if is_json else "to_csv_report")
	if is_json and arity >= 1:
		report = table.call("to_json_report", cols)
	elif not is_json and arity >= 2:
		report = table.call("to_csv_report", true, cols)
	else:
		var subset := DatumTable.new()
		subset.table_name = table.table_name
		for c in table.columns:
			if c is Dictionary and cols.has(str(c.get("name", ""))):
				subset.columns.append(DatumTable._deep_copy_exact(c))
		for r in table.rows:
			if not (r is Dictionary):
				continue
			var vals: Dictionary = {}
			var src = r.get("values", {})
			if src is Dictionary:
				for cn in cols:
					if (src as Dictionary).has(cn):
						vals[cn] = DatumTable._deep_copy_exact(src[cn])
			subset.rows.append({"id": str(r.get("id", "")),
				"values": vals})
		report = subset.to_json_report() if is_json \
			else subset.to_csv_report(true)
	return {"ok": true, "error": "", "text": str(report.text),
		"columns": cols, "report": report}

## Ids can carry newlines/tabs (hand-edited data); dialog
## and status text must not break layout over them. Bounded
## too: an imported 5k id would otherwise ride whole into
## the Row Editor pick, prev/next tooltips and rename
## titles, shaping thousands of chars per refresh/hover.
## The real id always rides in metadata, never in this
## label.
## A column name as shown to the user: the empty-name
## column (imported/hand-edited; Validate flags it) must
## not read as a blank in messages, menus and hints.
static func _column_label(cn: String, table: DatumTable = null) -> String:
	if cn == "":
		return "(empty name)"
	# A real column named "id" (imported/hand-edited; Validate
	# flags it) shares its name with the row id: messages about
	# the column must say which id they mean.
	if cn == "id" and table != null and table.has_column("id"):
		return "id (column)"
	return cn

static func _display_id(id: String) -> String:
	var head := id.left(79) if id.length() > 80 else id
	var clean := head.replace("\n", " ").replace("\r", " ") \
		.replace("\t", " ")
	return clean + "…" if id.length() > 80 else clean

## Stable identity for a palette action across opens, for the
## recent list: dynamic label parts (Bulk scope, Filter count,
## Save/Save As, Lock/Unlock, Re-merge file, row/column names)
## must not orphan the entry, while look-alike actions that
## differ only in a meaningful parenthetical (Export CSV vs
## Export CSV (plain…)) must stay distinct.
static func _palette_key(e: Dictionary) -> String:
	var group := _palette_strip_quoted(str(e.group))
	var label := _palette_strip_quoted(str(e.label)).strip_edges()
	# Drop only the dynamic parentheticals.
	var out := ""
	var rest := label
	while true:
		var open := rest.find(" (")
		if open < 0:
			out += rest
			break
		var close := rest.find(")", open)
		if close < 0:
			out += rest
			break
		var inner := rest.substr(open + 2, close - open - 2)
		if inner.is_valid_int() or inner.ends_with(" sel") \
				or inner.ends_with(" shown") \
				or inner in ["Ctrl+S", "view only",
					"show one category"] \
				or label.begins_with("Category filter ("):
			out += rest.substr(0, open)
			rest = rest.substr(close + 1)
		else:
			out += rest.substr(0, close + 1)
			rest = rest.substr(close + 1)
	label = out.strip_edges().trim_suffix("…").strip_edges()
	if label.begins_with("Save") and not label.begins_with("Save As"):
		# Dynamic Save label variants collapse; Save As is a
		# distinct action and keeps its own Recent key.
		label = "Save"
	elif label.begins_with("Revert unsaved changes") \
			or label == "Reload from file":
		label = "Reload"
	elif label in ["Lock workspace", "Unlock workspace"]:
		label = "Lock workspace"
	elif label.begins_with("Re-merge"):
		label = "Re-merge"
	elif label.ends_with("column stats footer"):
		label = "column stats footer"
	return group + "|" + label

static func _palette_strip_quoted(text: String) -> String:
	var out := ""
	var rest := text
	while true:
		var open := rest.find("'")
		if open < 0:
			return out + rest
		var close := rest.find("'", open + 1)
		if close < 0:
			return out + rest
		out += rest.substr(0, open) + "''"
		rest = rest.substr(close + 1)
	return out + rest  # unreachable; satisfies return-path check

## Suggested file name for Save As / Export: an empty filename box
## made a first-time user invent "weapons.tres" from scratch even
## though the table already has a name.
static func _suggested_filename(table: DatumTable, ext: String,
		suffix: String = "") -> String:
	var base := table.table_name.strip_edges() if table else ""
	# A table named "Weapons.tres" suggested "Weapons.tres.tres";
	# drop one known data extension before adding the real one.
	var lower := base.to_lower()
	for known in [".tres", ".res", ".datum", ".csv", ".json",
			".xlsx"]:
		if lower.ends_with(known):
			base = base.left(base.length() - known.length())
			break
	for ch in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]:
		base = base.replace(ch, "_")
	# Control characters (a pasted newline in the name) cannot
	# ride into a filename either.
	var cleaned := ""
	for i in base.length():
		var code := base.unicode_at(i)
		cleaned += "_" if code < 32 or code == 127 else base[i]
	base = cleaned.strip_edges()
	# Leading dots make a hidden file; trailing dots/spaces are
	# stripped by Windows, changing the name under the user.
	while base.begins_with(".") or base.begins_with(" "):
		base = base.substr(1)
	while base.ends_with(".") or base.ends_with(" "):
		base = base.left(base.length() - 1)
	if base.is_empty(): base = "table"
	# Windows device names cannot be files, extension or not.
	if DatumText._is_windows_device_stem(base):
		base += "_"
	# A 300-character table name suggested a filename no
	# filesystem accepts; the dialog field stays editable.
	# Bytes count too: 100 CJK characters are 300 UTF-8
	# bytes, past the component cap on their own.
	if base.length() > 100:
		base = base.left(100)
	base = DatumText._truncate_utf8_bytes(base, 200).strip_edges()
	while base.ends_with(".") or base.ends_with(" "):
		base = base.left(base.length() - 1)
	if base.is_empty(): base = "table"
	return base + suffix + ext

## "Duplicate value: also in row Y (unique across rows)".
## Other rows capped at five names: a 10k-row pile-up would
## otherwise build a 10k-name tooltip per cell (quadratic text).
static func _dup_tooltip(rid: String, ids: Array) -> String:
	var shown: Array = []
	var skipped_self := false
	for other in ids:
		if not skipped_self and str(other) == rid:
			skipped_self = true  # one occurrence is this row itself
			continue
		shown.append("row " + (str(other) if str(other) != "" else "(empty id)"))
		if shown.size() >= 5: break
	var more := ids.size() - 1 - shown.size()
	return "Duplicate value: also in %s%s (unique across rows)" % [
		", ".join(shown),
		" and %d more" % more if more > 0 else ""]

## Panel tooltip for a cell: its own rule break and/or the
## duplicate it takes part in; "" when clean. A long
## value rides along in full: the grid cell clips it with
## no sign of the rest, and reading it meant clicking in
## and scrolling the field (or opening the Row Editor).
static func _cell_tip(issue: String, dup_tip: String, outlier_tip: String = "",
		cond_tip: String = "", long_value: String = "") -> String:
	var parts: Array = []
	if issue != "": parts.append("Invalid value: " + issue)
	if dup_tip != "": parts.append(dup_tip)
	if outlier_tip != "": parts.append(outlier_tip)
	if cond_tip != "": parts.append(cond_tip)
	if long_value != "":
		var shown := long_value if long_value.length() <= 600 \
			else long_value.substr(0, 600) + "…"
		parts.append("Full value: " + shown)
	return "\n".join(parts)

## What is narrowing the view right now, for pager/empty-state text.
static func _view_desc(search: LineEdit, filter_conditions: Array,
		invalid_only: bool, table: DatumTable = null) -> String:
	# Bounded: this rides in the empty-state label, the pager
	# tooltip and the filter dialog, and a pasted 5k search
	# (or a long filter value) would otherwise flood all three
	# whole on every refresh.
	var parts: Array = []
	if search:
		var q := search.text.left(512).strip_edges()
		if q != "":
			parts.append("search \"%s\"" % _cap_summary(q, 80))
	for i in mini(filter_conditions.size(), 3):
		parts.append(_filter_condition_text(filter_conditions[i], table))
	if filter_conditions.size() > 3:
		parts.append("…and %d more %s" % [
			filter_conditions.size() - 3,
			plural(filter_conditions.size() - 3,
				"condition", "conditions")])
	if invalid_only: parts.append("invalid only")
	return ", ".join(parts)

static func _filter_condition_text(c: Dictionary,
		table: DatumTable = null) -> String:
	var raw_cn := DatumTable._name_text(c.get("column", ""))
	var cn := _cap_summary(raw_cn, 60)
	if raw_cn == "id" and c.get("row_id") == true:
		cn = "id (row id)"
	elif raw_cn == "id" and table != null and table.has_column("id"):
		cn = "id (column)"
	elif raw_cn == "":
		cn = "(empty name)"
	var op := str(c.get("op", "eq"))
	var symbols := {"eq": "=", "ne": "!=", "gt": ">", "gte": ">=", "lt": "<", "lte": "<="}
	if op == "empty": return cn + " is empty"
	if op == "not_empty": return cn + " is not empty"
	if op == "contains":
		return "%s contains \"%s\"" % [cn,
			_cap_summary(DatumTable._name_text(c.get("value", "")), 80)]
	if op == "in" or op == "not_in":
		var raw: Array = Array(c.get("value", [])) \
			if c.get("value") is Array else []
		var items: Array = []
		for i in mini(raw.size(), 6):
			items.append(_cap_summary(
				DatumTable._name_text(raw[i]), 40))
		if raw.size() > 6:
			items.append("…and %d more of %d" % [
				raw.size() - 6, raw.size()])
		return "%s %s [%s]" % [cn, "in" if op == "in" else "not in",
			", ".join(items)]
	return "%s %s %s" % [cn, str(symbols.get(op, op)),
		_cap_summary(DatumTable._name_text(c.get("value", "")), 80)]

## Export is allowed on an invalid table (fix it in a spreadsheet),
## but not everything carries over; the core export report names
## every loss, so say that instead of implying a complete copy.
## Plain CSV's deliberate schema/table_name loss is filtered out —
## the user picked plain; the status already says so.
static func _export_note(report: Dictionary = {}) -> String:
	var issues: Array = []
	for i in report.get("issues", []):
		if not str(i).to_lower().contains("plain csv does not"):
			issues.append(str(i))
	if issues.is_empty(): return ""
	return " ⚠ %d export %s: %s%s" % [issues.size(), plural(issues.size(), "issue", "issues"),
		issues[0], " …and %d more." % (issues.size() - 1)
		if issues.size() > 1 else ""]

static func _fresh_row_id(table: DatumTable) -> String:
	# Unreal's Add Row unique-ifies a base name (NewRow,
	# NewRow_1, ...): the smallest free suffix, not a count
	# of rows. Counting minted row_4 in a sword/bow/axe
	# table and skipped numbers after deletions, as if
	# numbered rows had vanished. Godot ids are snake_case
	# code keys, so the base is row_1, row_2, ... Case-
	# variants count as taken (ids are keys, FName-style:
	# ROW_1 beside row_1 would read as the same row).
	var taken := {}
	for r in table.rows:
		if r is Dictionary:
			taken[str(r.get("id", "")).to_lower()] = true
	var n := 1
	while taken.has("row_" + str(n)): n += 1
	return "row_" + str(n)

## True when text reads as a spreadsheet formula lead
## (=, +, -, @ after optional spaces/apostrophes):
## Excel/Sheets would run it instead of showing it
## (CSV/TSV injection). Apostrophes count in the skip
## so a cell that really starts with '= escapes one
## level deeper and still round-trips (see _tsv_cell).
static func _formula_lead(s: String) -> bool:
	var i := 0
	while i < s.length() and s[i] in [" ", "\t", "'"]:
		i += 1
	return i < s.length() and s[i] in ["=", "+", "-", "@"]

## One TSV field, Excel-style: a cell holding a tab,
## newline or quote is double-quoted (inner quotes
## doubled) instead of flattened, so it pastes whole
## here and in a spreadsheet. A text cell starting with
## = + - @ is apostrophe-escaped inside the quotes —
## Excel/Sheets show it as text, not a formula — and
## parse_tsv_records strips exactly that one apostrophe
## back off a quoted field, so our own copy/paste
## round-trips the original exactly (a cell that really
## starts with '= is escaped one apostrophe deeper).
## Numbers keep their plain form: -5 stays a number.
static func _tsv_cell(s: String, is_text: bool) -> String:
	var escape := is_text and _formula_lead(s)
	if not escape and not s.contains("\t") \
			and not s.contains("\n") and not s.contains("\r") \
			and not s.contains("\"") \
			and s == s.strip_edges():
		return s
	var body := ("'" + s) if escape else s
	return "\"" + body.replace("\"", "\"\"") + "\""

## Header + one line per row, tab-separated, values in the same text
## form CSV export uses (arrays as JSON). Cells that need it are
## quoted (see _tsv_cell); nothing is flattened any more —
## "flattened" stays in the result, always 0, for old callers.
static func rows_to_tsv(table: DatumTable, rows: Array) -> Dictionary:
	var lines: Array = []
	var header: Array = ["id"]
	for c in table.columns:
		if c is Dictionary: header.append(str(c.get("name", "")))
	lines.append("\t".join(header))
	var quoted := 0
	for r in rows:
		if not (r is Dictionary): continue
		var id_cell := _tsv_cell(str(r.get("id", "")), true)
		if id_cell.begins_with("\""): quoted += 1
		var cells: Array = [id_cell]
		for c in table.columns:
			if not (c is Dictionary): continue
			# Missing cell: the coerced default get_row reads, not
			# the raw stored default ("5" for an int column).
			var v = DatumTable._cell_view(r, c)
			var cell := _tsv_cell(DatumTable.value_to_text(v),
				v is String or v is StringName)
			if cell.begins_with("\""): quoted += 1
			cells.append(cell)
		lines.append("\t".join(cells))
	return {"text": "\n".join(lines) + "\n",
		"flattened": 0, "quoted": quoted}

## Clipboard TSV as records: [[cells, start_line], ...],
## blank records dropped. Excel/Sheets wrap a cell holding
## a tab, newline or quote in double quotes (inner quotes
## doubled); a field-initial quote with a closing quote
## reads that way, so a multiline description pastes as
## one cell instead of shredding into extra rows. Any
## other quote is literal text. start_line is the physical
## clipboard line the record begins on, for skip reports.
static func parse_tsv_records(text: String) -> Array:
	# Fast path: no field-initial quote anywhere, so plain
	# native splits are exact — a 50k-row paste must not pay
	# the character loop below.
	if not text.begins_with("\"") and not text.contains("\t\"") \
			and not text.contains("\n\"") \
			and not text.contains("\r\""):
		var plain: Array = []
		var raw := text.replace("\r\n", "\n") \
			.replace("\r", "\n").split("\n")
		for i in raw.size():
			if raw[i].strip_edges() != "":
				plain.append([Array(raw[i].split("\t")), i + 1])
		return plain
	var records: Array = []
	var cells: Array = []
	var field := ""
	var field_quoted := false
	var line := 1
	var record_line := 1
	var at_field_start := true
	var in_quotes := false
	var i := 0
	while i < text.length():
		var ch := text[i]
		if in_quotes:
			if ch == "\"":
				if i + 1 < text.length() and text[i + 1] == "\"":
					field += "\""
					i += 2
				else:
					in_quotes = false
					i += 1
			elif ch == "\r":
				field += "\n"
				line += 1
				i += 2 if i + 1 < text.length() \
					and text[i + 1] == "\n" else 1
			else:
				field += ch
				if ch == "\n": line += 1
				i += 1
			continue
		if ch == "\"" and at_field_start \
				and _tsv_quote_closes(text, i):
			in_quotes = true
			field_quoted = true
			at_field_start = false
			i += 1
		elif ch == "\t":
			cells.append(_tsv_unescape(field, field_quoted))
			field = ""
			field_quoted = false
			at_field_start = true
			i += 1
		elif ch == "\n" or ch == "\r":
			cells.append(_tsv_unescape(field, field_quoted))
			field = ""
			field_quoted = false
			at_field_start = true
			_append_tsv_record(records, cells, record_line)
			cells = []
			line += 1
			record_line = line
			i += 2 if ch == "\r" and i + 1 < text.length() \
				and text[i + 1] == "\n" else 1
		else:
			field += ch
			at_field_start = false
			i += 1
	cells.append(_tsv_unescape(field, field_quoted))
	_append_tsv_record(records, cells, record_line)
	return records

## Undo _tsv_cell's formula escape: a QUOTED field whose
## text is an apostrophe before a formula lead loses
## exactly that apostrophe (our copy added it so Excel/
## Sheets keep the cell as text). An unquoted '= typed
## or pasted as plain text stays literal.
static func _tsv_unescape(field: String, quoted: bool) -> String:
	if quoted and field.begins_with("'") \
			and _formula_lead(field.substr(1)):
		return field.substr(1)
	return field

static func _append_tsv_record(records: Array, cells: Array,
		record_line: int) -> void:
	for cell in cells:
		if str(cell).strip_edges() != "":
			records.append([cells, record_line])
			return

## True when the quote at `at` opens spreadsheet quoting:
## its closing quote (doubled quotes inside do not close
## it) is followed by a tab, a line break or the end of
## the text — the only shapes Excel/Sheets copy produces.
## Any other quote is plain text someone typed: the old
## any-later-quote rule let `"hello` on one row swallow
## the tabs and newline up to the next row's quote into
## one cell, and `"abc"xyz` pasted as abcxyz, both
## silently. The first lone quote decides; junk after it
## means the opening quote was literal all along.
static func _tsv_quote_closes(text: String, at: int) -> bool:
	var j := text.find("\"", at + 1)
	while j >= 0:
		if j + 1 < text.length() and text[j + 1] == "\"":
			j = text.find("\"", j + 2)
		else:
			return j + 1 >= text.length() \
				or text[j + 1] in ["\t", "\n", "\r"]
	return false

## short=true is for glanceable surfaces (stats footer, group
## share %): "avg 479.2857" / "33.3333%" is noise there, while the
## Statistics dialog keeps 4 decimals for detail work. Small
## values keep their digits either way (0.001234 must not read
## as 0.0012 in a footer range).
static func _fmt_stat(v: float, as_int: bool, short: bool = false) -> String:
	if not is_finite(v):
		return DatumTable.value_to_text(v)
	if absf(v) >= 1e15:
		# String.num/value_to_text spell 1e308 out as 309 digits.
		return String.num_scientific(v)
	if v == 0.0:
		return "-0" if 1.0 / v < 0.0 else "0"
	# as_int names the column type, not the values: an int
	# column can hold float drafts, and truncating their
	# sum/lo/hi here reported numbers the table does not hold.
	if v == floor(v):
		return str(int(v))
	if absf(v) < (0.01 if short else 0.0001) and v != 0.0:
		return DatumTable.value_to_text(v)
	var decimals := 4
	if short:
		decimals = 2 if absf(v) >= 1.0 else 4
	var s := String.num(v, decimals)
	while s.ends_with("0"): s = s.left(s.length() - 1)
	return s.trim_suffix(".")

## Group lines for the statistics dialog: the picked breakdown
## column when one is chosen, else an enum/bool column's own
## groups (option order, zero-count groups included — "no
## legendary rows yet" is the point). A numeric column broken
## down by a group shows avg/median/range per group.
static func _group_breakdown_lines(table: DatumTable, stats_dialog: AcceptDialog,
		stats_group_pick: OptionButton, stats_col: String, cn: String,
		type: String) -> Array:
	var group_col := ""
	var has_group := false
	# The picker only speaks for the column its dialog is showing;
	# a stale selection from a previous table/column otherwise
	# suppressed (or misapplied) the breakdown here.
	if stats_group_pick and stats_group_pick.selected > 0 \
			and stats_dialog and stats_dialog.visible and stats_col == cn:
		var meta: Variant = stats_group_pick.get_item_metadata(stats_group_pick.selected)
		group_col = str(meta) if meta != null \
			else stats_group_pick.get_item_text(stats_group_pick.selected)
		has_group = true
	elif type in ["enum", "bool"]:
		group_col = cn
		has_group = true
	if not has_group or table.get_column(group_col).is_empty():
		return []
	var value_col := cn if type in ["int", "float"] \
		and group_col != cn else ""
	var res := table.group_stats(group_col, value_col)
	if not res.ok:
		return []
	var lines: Array = []
	lines.append("By %s:" % group_col if value_col != ""
		else "Groups:")
	# Cap: grouping by a near-unique string/int column (or an enum
	# with hundreds of options) made the dialog thousands of lines
	# tall with scrolling off. group_stats() in code returns all.
	var shown_groups: Array = (res.groups as Array).slice(0, 50)
	for g in shown_groups:
		var label := str(g.label)
		var line := "  %s — %d %s (%s%%)" % [
			label if label != "" else "(empty)", int(g.count), plural(int(g.count), "row", "rows"),
			_fmt_stat(float(g.share) * 100.0, false, true)]
		var gn: Dictionary = g.numeric
		if not gn.is_empty():
			line += ", %s avg %s, median %s (%s–%s)" % [value_col,
				_fmt_stat(float(gn.average), false),
				_fmt_stat(float(gn.median), false),
				_fmt_stat(float(gn.min), false),
				_fmt_stat(float(gn.max), false)]
		lines.append(line)
	if (res.groups as Array).size() > shown_groups.size():
		lines.append("  …and %d more %s (group_stats() in code returns all)."
			% [((res.groups as Array).size() - shown_groups.size()), plural(((res.groups as Array).size() - shown_groups.size()), "group", "groups")])
	return lines


## Numeric (int/float) column names in schema order — the only
## columns a curve can read, exactly as the core judges them.
static func _curve_numeric_columns(table: DatumTable) -> Array:
	var out: Array = []
	for c in table.columns:
		if c is Dictionary and str(c.get("type", "")) in ["int", "float"]:
			out.append(str(c.get("name", "")))
	return out

## Sample sorted points exactly as DatumTable.sample_curve() does —
## same weighted-sum x positions (ends exact), same core
## evaluator per sample — without sample_curve() re-scanning and
## re-sorting the whole table to rebuild these points. Easing is
## canonicalized first (aliases like "ease-out" bend the same as
## in sample_curve; the report header still prints what was
## asked). Callers validate steps/ends first and delegate
## refusals to sample_curve() itself.
static func _sample_curve_points(points: Array, from_x: float, to_x: float,
		steps: int, easing: String) -> Array:
	var canonical := DatumTable.curve_easing_name(easing)
	var samples: Array = []
	for i in steps:
		var u := float(i) / float(steps - 1)
		var sx: float
		if i == 0: sx = from_x
		elif i == steps - 1: sx = to_x
		else: sx = from_x * (1.0 - u) + to_x * u
		var ev := DatumTable._curve_evaluate(points, true, sx, canonical)
		samples.append({"x": sx, "value": ev.value})
	return samples

static func _curve_report_lines(key_column: String, value_column: String,
		easing: String, from_x: float, to_x: float, steps: int, points: Array,
		samples: Array, excluded: Array) -> String:
	var lines: Array = []
	lines.append("Curve: %s by %s, easing %s, %s %s → %s, %d samples" % [
		value_column, key_column, easing, key_column,
		_fmt_stat(from_x, false), _fmt_stat(to_x, false), steps])
	var shown: Array = points.slice(0, 50)
	var authored: Array = []
	for p in shown:
		authored.append("%s (%s → %s)" % [
			str(p.id) if str(p.id) != "" else "(empty id)",
			_fmt_stat(float(p.key), false),
			_fmt_stat(float(p.value), false)])
	lines.append("Authored points (%d): %s%s" % [points.size(),
		", ".join(authored),
		", …and %d more" % (points.size() - shown.size())
			if points.size() > shown.size() else ""])
	lines.append("%s → %s:" % [key_column, value_column])
	for s in samples:
		lines.append("  %s → %s" % [_fmt_stat(float(s.x), false),
			_fmt_stat(float(s.value), false)])
	lines.append("Outside the authored keys (%s…%s) the value clamps flat.%s" % [
		_fmt_stat(float(points[0].key), false),
		_fmt_stat(float(points[-1].key), false),
		" catmull_rom can overshoot between points — that is the authored shape."
			if easing == "catmull_rom" else ""])
	lines.append_array(_curve_excluded_lines(excluded))
	lines.append("In code: table.interpolate(\"%s\", \"%s\", x, fallback, \"%s\") / table.sample_curve(\"%s\", \"%s\", %s, %s, %d, \"%s\")." % [
		key_column, value_column, easing, key_column, value_column,
		_fmt_stat(from_x, false), _fmt_stat(to_x, false), steps, easing])
	return "\n".join(lines)

static func _curve_excluded_lines(excluded: Array) -> Array:
	if excluded.is_empty(): return []
	var lines: Array = ["Excluded rows (%d):" % excluded.size()]
	for e in excluded.slice(0, 50):
		lines.append("  %s — %s" % [
			str(e.id) if str(e.id) != "" else "(empty id)",
			str(e.reason)])
	if excluded.size() > 50:
		lines.append("  …and %d more." % (excluded.size() - 50))
	return lines

# --- Pivot / cross-tab (two-axis matrix, read-only) ---

## Axis choices: every column in schema order, plus the row id
## first — unless a real column is named "id", which is what
## pivot_rows("id", …) means then, so a second id entry would
## promise a grouping the core will not do.
static func _pivot_axis_names(table: DatumTable) -> Array:
	var out: Array = []
	var has_id_column := false
	for c in table.columns:
		if c is Dictionary and str(c.get("name", "")) == "id":
			has_id_column = true
	if not has_id_column:
		out.append("id")
	for c in table.columns:
		if c is Dictionary:
			out.append(str(c.get("name", "")))
	return out

static func _select_pick_metadata(pick: OptionButton, value: String) -> bool:
	for i in pick.item_count:
		var meta: Variant = pick.get_item_metadata(i)
		if meta != null and str(meta) == value:
			pick.select(i)
			return true
	return false

## One matrix cell: null (avg/min/max with nothing contributed)
## is —, never 0; ints stay exact, floats use the stats format.
static func _pivot_cell_text(cell: Variant) -> String:
	if cell == null:
		return "—"
	if cell is int:
		return str(cell)
	if cell is float:
		return _fmt_stat(float(cell), false)
	return DatumTable.value_to_text(cell)

## Group/column label for one matrix line: a newline or tab in
## a string value would break the grid, and a huge label would
## push every column off screen, so both are bounded here
## (pivot_rows() in code returns the full label).
static func _pivot_label_text(label: String) -> String:
	var out := label.replace("\r", " ").replace("\n", " ") \
		.replace("\t", " ")
	if out == "":
		return "(empty)"
	if out.length() > 48:
		out = out.left(47) + "…"
	return out

## One constraint field as bounded tooltip text: a hand-edited
## container/cyclic/huge category, pattern or bound would otherwise
## engine-ERROR (str() recursion), script-error (int(container)) or flood
## every cell tooltip.
static func _hint_text(v: Variant) -> String:
	var text := DatumTable._name_text(v)
	return text if text.length() <= 80 else text.left(79) + "…"

## " (min 0, max 100, required)" suffix for tooltips/hints; "" if none.
static func _constraint_hint(col: Dictionary) -> String:
	var parts: Array = []
	var category := _hint_text(col.get("category", "")).strip_edges()
	if category != "":
		parts.append("category " + category)
	if DatumTable._flag(col, "required"): parts.append("required")
	if DatumTable._flag(col, "unique_rows"): parts.append("unique across rows")
	if col.has("min"): parts.append("min " + _hint_text(DatumTable.value_to_text(col["min"])))
	if col.has("max"): parts.append("max " + _hint_text(DatumTable.value_to_text(col["max"])))
	if col.has("max_length"): parts.append("max length " + _hint_text(col["max_length"]))
	var pattern := _hint_text(col.get("pattern", ""))
	if pattern != "": parts.append("pattern " + pattern)
	for pair in [["min_items", "at least"], ["max_items", "at most"]]:
		if col.has(pair[0]):
			var n: int = int(col[pair[0]]) \
				if DatumTable._is_int_setting(col[pair[0]]) else 2
			parts.append("%s %s %s" % [pair[1],
				_hint_text(col[pair[0]]),
				plural(n, "item", "items")])
	if DatumTable._flag(col, "unique"): parts.append("unique elements")
	return " (" + ", ".join(parts) + ")" if not parts.is_empty() else ""

## Suffix sentences both the preview and the success status
## carry, straight from the core result: missing cells,
## dropped rules, pre-existing invalidity, corrupt rows.
static func _retype_result_notes(res: Dictionary) -> String:
	var notes := ""
	var missing := int(res.get("missing_cells", 0))
	if missing > 0:
		notes += " %d missing %s %s reading as the converted default." % [missing, plural(missing, "cell", "cells"), plural(missing, "keeps", "keep")]
	var dropped: Array = res.get("dropped_constraints", [])
	if not dropped.is_empty():
		notes += " Dropped %s the new type cannot use: %s." \
			% [plural(dropped.size(), "rule", "rules"),
				", ".join(dropped.map(func(d): return str(d)))]
	var preserved := int(res.get("preserved_invalid_cells", 0))
	if preserved > 0:
		notes += " %d %s already broke a rule and %s flagged (Validate lists them)." % [preserved, plural(preserved, "cell", "cells"), plural(preserved, "stays", "stay")]
	var excluded: Array = res.get("excluded", [])
	if not excluded.is_empty():
		var names: Array = []
		for e in excluded.slice(0, 3):
			var rid := _display_id(str((e as Dictionary).get("row", "")))
			names.append(rid if rid != "" else "(empty id)")
		notes += " %d corrupt %s left untouched: %s%s (Validate lists them)." % [
			excluded.size(), plural(excluded.size(), "row", "rows"), ", ".join(names),
			", …" if excluded.size() > 3 else ""]
	return notes

## Up to three core issues, one per line, with the true total.
static func _retype_issues_text(res: Dictionary) -> String:
	var issues: Array = res.get("issues", [])
	if issues.is_empty():
		return str(res.get("error", ""))
	var shown: Array = issues.slice(0, 3) \
		.map(func(i): return str(i))
	var total := int(res.get("issue_count", issues.size()))
	if total > shown.size():
		shown.append("…and %d more" % (total - shown.size()))
	return "\n".join(shown)

static func _migration_summary(plan: Dictionary) -> String:
	var s: Dictionary = plan.get("summary", {})
	var parts: Array = []
	for pair in [["added_columns", "added"], ["removed_columns", "removed"],
			["renamed_columns", "renamed"],
			["retyped_columns", "retyped"],
			["constraint_changes", "rule-changed"]]:
		var n := int(s.get(pair[0], 0))
		if n > 0: parts.append("%d %s" % [n, pair[1]])
	if int(s.get("filled_cells", 0)) > 0:
		parts.append("%d %s filled" % [int(s["filled_cells"]), plural(int(s["filled_cells"]), "cell", "cells")])
	if int(s.get("converted_cells", 0)) > 0:
		parts.append("%d %s converted" % [int(s["converted_cells"]), plural(int(s["converted_cells"]), "cell", "cells")])
	return ", ".join(parts) if not parts.is_empty() else "no schema changes"

## Core migration blockers name the API options
## (allow_lossy / allow_invalid); in the dialog those are
## the two checkboxes under the preview, so name them
## instead of sending a first-time user after a flag that
## does not exist on screen.
static func _migration_issue_text(issue: String) -> String:
	return issue \
		.replace(" (pass allow_lossy to drop them)",
			" (tick \"Drop removed columns even though they hold data\" below to drop them)") \
		.replace(" (pass allow_lossy to drop the column anyway)",
			" (tick \"Drop removed columns even though they hold data\" below to drop it anyway)") \
		.replace(" or pass allow_invalid",
			" or tick \"Accept cells that become invalid under the new rules\" below")

## Plain-text rendering of a migration plan for the dialog.
static func migration_report_text(table: DatumTable, plan: Dictionary,
		target_label: String = "") -> String:
	var lines: Array = []
	lines.append("This table: %s — %d %s x %d %s"
		% [table.table_name, table.rows.size(), plural(table.rows.size(), "row", "rows"), table.columns.size(), plural(table.columns.size(), "column", "columns")])
	lines.append("Target schema: %s" % (target_label
		if target_label != "" else "(schema)"))
	lines.append("")
	if bool(plan.get("can_apply", false)):
		lines.append("✓ Can apply — %s." % _migration_summary(plan))
	else:
		lines.append("⚠ Blocked — nothing will change until these are resolved:")
		for issue in (plan.get("blocking_issues", []) as Array).slice(0, 20):
			lines.append("  • " + _migration_issue_text(str(issue)))
	lines.append("")
	for e in plan.get("added_columns", []):
		lines.append("+ Add %s : %s — %d %s filled with the default%s"
			% [e.name, e.type, int(e.filled_cells), plural(int(e.filled_cells), "cell", "cells"),
				", %d existing %s kept" % [int(e.existing_cells), plural(int(e.existing_cells), "value", "values")]
					if int(e.existing_cells) > 0 else ""])
	for e in plan.get("removed_columns", []):
		lines.append("- Remove %s : %s — %d non-empty %s%s"
			% [e.name, e.type, int(e.nonempty_cells), plural(int(e.nonempty_cells), "cell", "cells"),
				" (LOSSY)" if bool(e.lossy) else ""])
	for e in plan.get("renamed_columns", []):
		lines.append("Rename %s -> %s (values move)" % [e.from, e.to])
	for e in plan.get("rename_candidates", []):
		lines.append("? %s and %s are both %s — tick \"Rename %s to %s\" below if that is a rename and its values should move; unticked, the old column's data blocks/drops as shown above."
			% [e.from, e.to, e.type, e.from, e.to])
	for e in plan.get("retyped_columns", []):
		lines.append("Retype %s : %s -> %s — %d %s converted%s"
			% [e.name, e.old_type, e.new_type,
				int(e.converted_cells), plural(int(e.converted_cells), "cell", "cells"),
				", %d %s" % [int(e.issue_count), plural(int(e.issue_count), "issue", "issues")]
					if int(e.issue_count) > 0 else ""])
	for e in plan.get("constraint_changes", []):
		for ch in e.changes:
			lines.append("Rule %s.%s: %s -> %s"
				% [e.name, ch.field, _diff_value_text(ch.old, 0),
					_diff_value_text(ch.new, 0)])
	if int(plan.get("new_invalid_cells", 0)) > 0:
		lines.append("%d %s would become invalid under the new schema:"
			% [int(plan["new_invalid_cells"]), plural(int(plan["new_invalid_cells"]), "cell", "cells")])
		for sample in (plan.get("new_invalid_samples", []) as Array).slice(0, 10):
			lines.append("  • " + str(sample))
	if int(plan.get("preserved_invalid_cells", 0)) > 0:
		lines.append("%d already-invalid %s %s invalid (Validate flags them)."
			% [int(plan["preserved_invalid_cells"]), plural(int(plan["preserved_invalid_cells"]), "cell", "cells"), plural(int(plan["preserved_invalid_cells"]), "stays", "stay")])
	var unchanged: Array = plan.get("unchanged_columns", [])
	if not unchanged.is_empty():
		lines.append("Unchanged: " + ", ".join(unchanged))
	return "\n".join(lines)

static func _diff_section_value(diff: Dictionary, keys: Array) -> Array:
	# [found, key, value]
	for k in keys:
		if diff.has(k):
			return [true, k, diff[k]]
	return [false, "", null]

static func _diff_entry_count(v: Variant) -> int:
	if v is Array: return v.size()
	if v is Dictionary: return v.size()
	return 0

static func _diff_summary(diff: Dictionary, other_label: String) -> String:
	if str(diff.get("error", "")) != "":
		return "⚠ Compare failed: " + str(diff.error)
	var parts: Array = []
	for spec in DIFF_SECTIONS.slice(0, DIFF_SECTIONS.size() - 1):
		var found := _diff_section_value(diff, spec[0])
		if found[0] and _diff_entry_count(found[2]) > 0:
			parts.append("%d %s" % [_diff_entry_count(found[2]),
				str(spec[1]).to_lower()])
	if bool(diff.get("row_order_changed", false)):
		parts.append("row order changed")
	if bool(diff.get("column_order_changed", false)):
		parts.append("column order changed")
	if bool(diff.get("editor_meta_changed", false)):
		parts.append("workspace lock / conditional formatting differ")
	if parts.is_empty():
		return "✓ Identical to %s — no row or schema differences." % other_label.get_file()
	return "Compared with %s: %s. Read-only — nothing changed." % [
		other_label.get_file(), ", ".join(parts)]

static func diff_report_text(table: DatumTable, path: String, diff: Dictionary,
		other_label: String) -> String:
	var lines: Array = []
	lines.append("This table: %s%s — %d %s × %d %s" % [
		table.table_name, " (%s)" % path if path != "" else " (unsaved)",
		table.rows.size(), plural(table.rows.size(), "row", "rows"), table.columns.size(), plural(table.columns.size(), "column", "columns")])
	lines.append("Other table: %s" % other_label)
	# diff_table direction: this table is the old/base side.
	lines.append("Added = only in the other table; removed = only in this table; changed values read this table → other table.")
	lines.append("")
	if str(diff.get("error", "")) != "":
		lines.append("⚠ " + str(diff.error))
		return "\n".join(lines)
	# unchanged_rows is a count, not a list to print; the order
	# flags and identical verdict get their own lines below.
	var consumed := {"error": true, "ok": true, "identical": true,
		"unchanged_rows": true, "row_order_changed": true,
		"column_order_changed": true,
		# Raw core keys: the generic tail below printed
		# "editor_meta_changed: false" plus an empty
		# "Editor Meta (2):" section on every compare.
		"editor_meta_changed": true, "editor_meta": true}
	# Counts first, whichever shape they arrive in.
	var count_parts: Array = []
	for key in ["counts", "summary"]:
		if diff.get(key) is Dictionary:
			consumed[key] = true
			for ck in diff[key]:
				count_parts.append("%s: %s" % [str(ck), _diff_value_text(diff[key][ck], 0)])
	for k in diff:
		if str(k).ends_with("_count") and (diff[k] is int or diff[k] is float):
			consumed[k] = true
			count_parts.append("%s: %s" % [str(k), _diff_value_text(diff[k], 0)])
	if not count_parts.is_empty():
		lines.append("Summary: " + ", ".join(count_parts.map(
			func(p): return str(p).replace("_", " "))))
		lines.append("")
	if bool(diff.get("row_order_changed", false)):
		lines.append("Row order changed (same rows, different sequence).")
	if bool(diff.get("column_order_changed", false)):
		lines.append("Column order changed (same columns, different sequence).")
	if bool(diff.get("editor_meta_changed", false)):
		lines.append("Workspace lock / conditional formatting differ (editor settings stored in the table file).")
	var any_entries := false
	for spec in DIFF_SECTIONS:
		var found := _diff_section_value(diff, spec[0])
		if not found[0]:
			continue
		consumed[found[1]] = true
		any_entries = _append_diff_section(lines, str(spec[1]), found[2]) or any_entries
	# Anything else the core reports still shows, under its own key.
	for k in diff:
		if consumed.has(k):
			continue
		var v: Variant = diff[k]
		if v is Array or v is Dictionary:
			if _diff_entry_count(v) > 0:
				any_entries = _append_diff_section(lines,
					str(k).replace("_", " ").capitalize(), v) or any_entries
		elif v is bool:
			if str(k) in ["identical", "is_identical", "equal", "same"]:
				continue  # the verdict line below covers it
			lines.append("%s: %s" % [str(k), _diff_value_text(v, 0)])
		elif v != null and str(v) != "":
			lines.append("%s: %s" % [str(k), _diff_value_text(v, 0)])
	if bool(diff.get("identical", false)) or not any_entries:
		# Issues (corrupt entries skipped) can accompany identical:
		# both facts belong in the report.
		lines.append("✓ Identical — no row, schema or order differences.")
	return "\n".join(lines)

## One titled section; returns true when it listed anything.
## Capped like the statistics groups: a diff of two 10k-row
## tables must not build a 10k-line dialog.
static func _append_diff_section(lines: Array, title: String, v: Variant) -> bool:
	var entries: Array = []
	if v is Array:
		entries = v
	elif v is Dictionary:
		# Schema diffs may nest {added: [...], removed: [...]} or
		# map id -> changes; either way each key is a sub-entry.
		for k in v:
			var sub: Variant = v[k]
			if sub is Array:
				if not sub.is_empty():
					entries.append("%s (%d):" % [str(k).replace("_", " "), sub.size()])
					for e in sub.slice(0, 50):
						entries.append("  " + _diff_value_text(e, 0))
					if sub.size() > 50:
						entries.append("  …and %d more" % (sub.size() - 50))
			else:
				entries.append("%s: %s" % [str(k), _diff_value_text(sub, 0)])
	elif v != null and str(v) != "":
		entries = [v]
	if entries.is_empty():
		return false
	lines.append("%s (%d):" % [title, _diff_entry_count(v)])
	for e in entries.slice(0, 200):
		lines.append("  " + _diff_value_text(e, 0))
	if entries.size() > 200:
		lines.append("  …and %d more (Copy report copies this capped list)."
			% (entries.size() - 200))
	lines.append("")
	return true

## Bounded one-line rendering of a diff entry: {id, changes:
## {col: {from, to}}} reads as "sword — damage: 12 → 15".
## Depth-capped so a cyclic corrupt value cannot recurse forever.
static func _diff_value_text(v: Variant, depth: int) -> String:
	if v == null:
		return "(empty)"
	if v is String:
		return v if v != "" else "(empty)"
	if v is Array:
		if depth >= 3:
			return "[…]"
		var parts: Array = []
		for e in v.slice(0, 10):
			parts.append(_diff_value_text(e, depth + 1))
		if v.size() > 10:
			parts.append("…+%d" % (v.size() - 10))
		return "[" + ", ".join(parts) + "]"
	if v is Dictionary:
		if depth >= 3:
			return "{…}"
		var keys: Array = v.keys()
		# A bare {from, to} / {old, new} pair is one change, not
		# two fields. With a lead key ({column, old, new}) the
		# arrow is added as a part below instead, keeping the lead.
		for pair in [["from", "to"], ["old", "new"], ["before", "after"]]:
			if v.has(pair[0]) and v.has(pair[1]) and keys.size() == 2:
				return "%s → %s" % [_diff_value_text(v[pair[0]], depth + 1),
					_diff_value_text(v[pair[1]], depth + 1)]
		var lead := ""
		for id_key in ["id", "row_id", "name", "column", "field"]:
			if v.has(id_key):
				lead = _diff_value_text(v[id_key], depth + 1)
				break
		var parts: Array = []
		# {column/field, old, new[, old_present, new_present]} and
		# {name, old_type, new_type} read as one arrow change.
		if v.has("old") and v.has("new"):
			var old_text := "(absent)" if v.get("old_present", true) == false \
				else _diff_value_text(v["old"], depth + 1)
			var new_text := "(absent)" if v.get("new_present", true) == false \
				else _diff_value_text(v["new"], depth + 1)
			parts.append("%s → %s" % [old_text, new_text])
		if v.has("old_type") and v.has("new_type"):
			parts.append("%s → %s" % [_diff_value_text(v["old_type"], depth + 1),
				_diff_value_text(v["new_type"], depth + 1)])
		for k in keys:
			if str(k) in ["id", "row_id", "name", "column", "field"] and lead != "":
				continue
			if str(k) in ["old", "new", "old_present", "new_present",
					"old_type", "new_type"] and not parts.is_empty():
				continue
			var sub: Variant = v[k]
			if sub is Array and str(k) in ["cells", "changes", "fields"]:
				# {id, cells: [{column, old, new}…]} reads as
				# "a — dmg — 9 → 10; name — x → y", no brackets.
				var inner: Array = []
				for e in sub.slice(0, 12):
					inner.append(_diff_value_text(e, depth + 1))
				if sub.size() > 12:
					inner.append("…+%d more" % (sub.size() - 12))
				parts.append("; ".join(inner))
			elif sub is Dictionary and depth < 2:
				# changes: {damage: {from, to}, price: {...}}
				var inner: Array = []
				for ik in sub:
					inner.append("%s: %s" % [str(ik),
						_diff_value_text(sub[ik], depth + 2)])
				parts.append(", ".join(inner) if str(k) in ["changes", "cells", "fields"]
					else "%s: %s" % [str(k), ", ".join(inner)])
			else:
				parts.append("%s: %s" % [str(k), _diff_value_text(sub, depth + 1)])
			if parts.size() >= 12:
				parts.append("…")
				break
		var text := lead
		if not parts.is_empty():
			text += (" — " if text != "" else "") + "; ".join(parts)
		return text if text != "" else "(empty)"
	return DatumTable.value_to_text(v)

## Search-only Arabic normalization, applied to BOTH the
## haystack and the needle so spelling variants find each
## other: tashkeel (harakat/tanwin/shadda…) and tatweel
## are dropped, أ إ آ ٱ read as ا, ة as ه, ى as ي, and
## Arabic-Indic / Eastern digits (٠١٢… / ۰۱۲…) as Western
## (٫ as the decimal point, ٬ dropped). Lower-cases too.
## Find & Replace never uses this — it stays literal.
## Idempotent: normalizing twice changes nothing more.
static func _normalize_search(s: String) -> String:
	# One copy in Helpers (palette/texture/help fold the
	# same way); this name stays for existing callers.
	return Helpers._normalize_search(s)

static func _value_matches_search(v: Variant, q: String, depth: int = 0) -> bool:
	# Scalar fast paths (q is already lower-case): the generic
	# tail below stringified every cell twice — value_to_text
	# plus str() — and lower-cased both, which was most of a
	# search scan on a big table (~2.5x at 20k rows, shared VM).
	# Each path is exactly what the tail computed: text cells
	# are their own value_to_text, int/bool text is already
	# lower-case, float text (decimal/hex/nan/inf) too.
	# Arabic variants fold on both sides (_normalize_search);
	# q may arrive already normalized — folding is idempotent.
	q = _normalize_search(q)
	if v is String or v is StringName:
		return _normalize_search(str(v)).contains(q)
	if v is int or v is bool:
		return str(v).contains(q)
	if v is float:
		return DatumTable.value_to_text(v).contains(q) \
			or str(v).contains(q)
	if v is Array:
		# Depth cap like the Dictionary walk below: a cyclic
		# array cell (hand-edited .tres) recursed until stack
		# overflow on every search keystroke. Legit nesting
		# (array<struct<array<...>>>) is far shallower.
		if depth >= 16: return false
		for e in v:
			if _value_matches_search(e, q, depth + 1): return true
		return false
	if v is Dictionary:
		# Corrupt cell: str() on a cyclic Dictionary ERROR-spams
		# "Maximum dictionary recursion" on every search keystroke.
		# Walk keys/values bounded instead (value_to_text already
		# bounds its own rendering, checked first below).
		if _normalize_search(DatumTable.value_to_text(v)).contains(q): return true
		if depth >= 3: return false
		for k in v:
			if _value_matches_search(k, q, depth + 1) \
					or _value_matches_search(v[k], q, depth + 1):
				return true
		return false
	return _normalize_search(DatumTable.value_to_text(v)).contains(q) \
		or _normalize_search(str(v)).contains(q)

## One row's searchable text, lower-cased, cells joined
## by newlines: every text _value_matches_search would
## test, so a word (never containing whitespace — the
## search box splits on it) matches the haystack exactly
## when it matched some cell, and cannot span cells.
## Cached per data version by the editor: typing paid a
## full per-cell scan per keystroke pause on big tables;
## now the first search builds haystacks once and later
## keystrokes are one contains() per row per word.
static func _search_haystack(r: Dictionary, names: Array,
		defaults: Array) -> String:
	var parts: Array = [_normalize_search(str(r.get("id", "")))]
	var vals = r.get("values", {})
	if vals is Dictionary:
		for i in names.size():
			var cn: String = names[i]
			var v: Variant = (vals as Dictionary)[cn] \
				if (vals as Dictionary).has(cn) \
				else defaults[i]
			_collect_search_text(v, parts, 0)
	return "\n".join(parts)

static func _collect_search_text(v: Variant, parts: Array,
		depth: int) -> void:
	if v is String or v is StringName:
		parts.append(_normalize_search(str(v)))
	elif v is int or v is bool:
		parts.append(str(v))
	elif v is float:
		parts.append(DatumTable.value_to_text(v))
		parts.append(str(v))
	elif v is Array:
		if depth >= 16: return
		for e in v:
			_collect_search_text(e, parts, depth + 1)
	elif v is Dictionary:
		parts.append(_normalize_search(DatumTable.value_to_text(v)))
		if depth >= 16: return
		for k in v:
			_collect_search_text(k, parts, depth + 1)
			_collect_search_text(v[k], parts, depth + 1)
	else:
		parts.append(_normalize_search(DatumTable.value_to_text(v)))
		parts.append(_normalize_search(str(v)))

static func _row_matches_search(r: Dictionary, words: Array, names: Array,
		defaults: Array) -> bool:
	var vals = r.get("values", {})
	var rid := _normalize_search(str(r.get("id", "")))
	for word in words:
		var q := _normalize_search(str(word))
		if rid.contains(q):
			continue
		if not (vals is Dictionary):
			return false  # corrupt values: no readable cells
		# Only schema columns: a value stored under a deleted/
		# unknown column is invisible in the grid, so matching
		# it showed a row with no visible reason. A missing
		# cell reads (and displays) as its column default;
		# searching that default must find it. names/defaults
		# are precomputed per scan by _filtered_rows.
		var hit := false
		for i in names.size():
			var cn: String = names[i]
			var v: Variant = (vals as Dictionary)[cn] \
				if (vals as Dictionary).has(cn) \
				else defaults[i]
			# Scalar fast paths inline, exactly what
			# _value_matches_search computes for them: a
			# function call per cell was a visible slice
			# of a 10k-row search scan. Composite/corrupt
			# values still go through the bounded walk.
			if v is String or v is StringName:
				hit = _normalize_search(str(v)).contains(q)
			elif v is int or v is bool:
				hit = str(v).contains(q)
			elif v is float:
				hit = DatumTable.value_to_text(v).contains(q) \
					or str(v).contains(q)
			else:
				hit = _value_matches_search(v, q)
			if hit:
				break
		if not hit:
			return false
	return true

## Position of a column definition in table.columns, first definition wins
## (the core's rule everywhere). Focus/insert indexes must count non-object
## column entries too: they occupy a grid column, so column_names().find()
## would land focus/inserts one column left of the target past a corrupt
## entry, and the duplicate/move scans below would otherwise pick the LAST
## duplicate definition while the core acts on the first.
static func _column_position(table: DatumTable, cn: String) -> int:
	for i in table.columns.size():
		if table.columns[i] is Dictionary \
				and str(table.columns[i].get("name", "")) == cn:
			return i
	return -1

## Exact stored-form equality, like the Delete-key reset:
## a draft cell of another type ("ten" in an int column,
## [[x, y]] in a curve) script-errored a raw == against
## the default on every Row Editor rebuild, and a draft
## that merely reads as the default ("0", 0.0 for an int)
## is still a stored form Reset would normalize, so it
## counts as modified. Bounded exact copies keep cyclic
## corrupt values from error-spamming the compare.
static func _field_is_default(table: DatumTable, rid: String, col: Dictionary) -> bool:
	if not table or col.is_empty():
		return false
	for r in table.rows:
		if r is Dictionary and str(r.get("id", "")) == rid:
			return var_to_bytes(DatumTable._deep_copy_exact(
					DatumTable._cell_view(r, col))) \
				== var_to_bytes(DatumTable._deep_copy_exact(
					DatumTable._default_view(col)))
	return false

## A column default as the sheet itself would show it:
## struct/curve/gradient defaults read as their one-line
## summary, not raw JSON, and a blank default names
## itself instead of leaving empty parentheses.
static func _default_summary_text(col: Dictionary) -> String:
	if col.is_empty():
		return "empty"
	var text := _field_summary_text(col, DatumTable._default_view(col))
	return text if text != "" else "empty"

static func _is_ref_column(c: Dictionary) -> bool:
	var ctype := str(c.get("type", ""))
	return ctype == "ref" or (ctype == "array" \
		and DatumTable.element_type_of(c) == "ref")

## Does any ref/array-of-ref cell or column default in t hold
## old_id (as the id it coerces to)? Cheap local check for the
## unsaved-table note; the core judges real rewrites.
static func _ref_cells_hold(t: DatumTable, old_id: String) -> bool:
	for c in t.columns:
		if not (c is Dictionary) or not _is_ref_column(c):
			continue
		var cn := str(c.get("name", ""))
		var is_array := str(c.get("type", "")) == "array"
		if c.has("default"):
			var dres := DatumTable.coerce(c["default"], c)
			if dres.ok and _coerced_holds(dres.value, is_array, old_id):
				return true
		for r in t.rows:
			if r is Dictionary and r.get("values") is Dictionary \
					and (r["values"] as Dictionary).has(cn):
				var res := DatumTable.coerce(
					(r["values"] as Dictionary)[cn], c)
				if res.ok and _coerced_holds(res.value, is_array, old_id):
					return true
	return false

static func _coerced_holds(value: Variant, is_array: bool, old_id: String) -> bool:
	if is_array:
		return value is Array and (value as Array).has(old_id)
	return str(value) == old_id

## True when t has a ref/array-of-ref column whose ref_table
## demonstrably names this table's file (any spelling the
## core folds: relative, uid://, backslashes, ./..). A uid://
## spelling equal to this file's uid also counts even when
## the uid is not registered in this session (file created
## outside the editor, cache not yet scanned): discovery is
## broader than the core's resolution, so the preview then
## blocks honestly instead of silently missing the table.
static func _table_points_here(t: DatumTable, self_key: String,
		self_uid: String = "") -> bool:
	for c in t.columns:
		if not (c is Dictionary) or not _is_ref_column(c):
			continue
		var raw = c.get("ref_table", null)
		if raw is String or raw is StringName:
			if DatumTable._ref_target_key(str(raw)) == self_key:
				return true
			if self_uid.begins_with("uid://") \
					and str(raw).strip_edges() == self_uid:
				return true
	return false

static func _contents_equal(a: DatumTable, b: DatumTable) -> bool:
	# Through _deep_copy's bounded form, never raw == (cyclic
	# corrupt cells ERROR-spam; see plugin.gd).
	return a.table_name == b.table_name \
		and DatumTable._deep_copy_exact(a.columns) == DatumTable._deep_copy_exact(b.columns) \
		and DatumTable._deep_copy_exact(a.rows) == DatumTable._deep_copy_exact(b.rows)

## Discover referencing tables in the project. Only files
## that can name this table are loaded: .tres files whose
## header marks a DatumTable and whose text mentions this file's
## name or uid (a ref_table spelling without either cannot
## resolve here), plus .res files up to a cap (binary, so no
## text prefilter). Each candidate is loaded fresh from disk
## (CACHE_MODE_IGNORE — the editor's own object for this
## table may carry unsaved edits the disk copy must not
## judge) and kept only if a ref column points here. A
## candidate whose cached in-memory copy differs from disk
## is diverged: open elsewhere with unsaved changes, or the
## file changed under a stale copy. Either way it is never
## rewritten or saved from here. Caps report incompleteness
## in notes instead of pretending the scan was whole.
static func _scan_referrers(path: String) -> Dictionary:
	var notes: Array = []
	var incomplete := false
	var self_key := DatumTable._ref_target_key(path)
	var basename := path.get_file()
	var uid := ResourceUID.path_to_uid(path)
	var tres_files: Array = []
	var res_files: Array = []
	var stack: Array = ["res://"]
	var entries_seen := 0
	while not stack.is_empty():
		var dir_path: String = str(stack.pop_back())
		var dir := DirAccess.open(dir_path)
		if not dir:
			continue
		for name in dir.get_directories():
			entries_seen += 1
			if not name.begins_with("."):
				stack.append(dir_path.path_join(name))
		for name in dir.get_files():
			entries_seen += 1
			if name.begins_with("."):
				continue
			var ext := name.get_extension().to_lower()
			if ext == "tres":
				tres_files.append(dir_path.path_join(name))
			elif ext == "res":
				res_files.append(dir_path.path_join(name))
		if entries_seen > RENAME_SCAN_MAX_ENTRIES:
			incomplete = true
			notes.append("project scan stopped after %d entries (cap); some tables were not checked" % RENAME_SCAN_MAX_ENTRIES)
			break
	tres_files.sort()
	res_files.sort()
	var candidate_paths: Array = []
	var tres_checked := 0
	var unreadable := 0
	for p in tres_files:
		if DatumTable._ref_target_key(str(p)) == self_key:
			continue
		if tres_checked >= RENAME_SCAN_MAX_TRES:
			incomplete = true
			notes.append("only the first %d .tres files were checked (cap)" % RENAME_SCAN_MAX_TRES)
			break
		tres_checked += 1
		var f := FileAccess.open(str(p), FileAccess.READ)
		if not f:
			unreadable += 1
			continue
		var head := f.get_buffer(8192).get_string_from_utf8()
		f.close()
		if not (head.contains("DatumTable") or head.contains("datum_table")):
			continue
		var text := FileAccess.get_file_as_string(str(p))
		if text.contains(basename) \
				or (uid.begins_with("uid://") and text.contains(uid)):
			candidate_paths.append(str(p))
	if unreadable > 0:
		incomplete = true
		notes.append("%d .tres %s could not be read" % [unreadable, plural(unreadable, "file", "files")])
	if res_files.size() > RENAME_SCAN_MAX_RES:
		incomplete = true
		notes.append("only the first %d of %d .res files were checked (binary tables cannot be text-searched)" % [RENAME_SCAN_MAX_RES, res_files.size()])
		res_files = res_files.slice(0, RENAME_SCAN_MAX_RES)
	for p in res_files:
		if DatumTable._ref_target_key(str(p)) != self_key:
			candidate_paths.append(str(p))
	candidate_paths.sort()
	if candidate_paths.size() > RENAME_SCAN_MAX_CANDIDATES:
		incomplete = true
		notes.append("only the first %d candidate tables were checked (cap)" % RENAME_SCAN_MAX_CANDIDATES)
		candidate_paths = candidate_paths.slice(
			0, RENAME_SCAN_MAX_CANDIDATES)
	var candidates: Array = []
	for p in candidate_paths:
		var t := ResourceLoader.load(str(p), "",
			ResourceLoader.CACHE_MODE_IGNORE) as DatumTable
		if not t or not _table_points_here(t, self_key, uid):
			continue
		var diverged := false
		if ResourceLoader.has_cached(str(p)):
			var cached := ResourceLoader.load(str(p), "",
				ResourceLoader.CACHE_MODE_REUSE) as DatumTable
			diverged = not cached or not _contents_equal(cached, t)
		candidates.append({"path": str(p), "table": t,
			"table_name": str(t.table_name), "diverged": diverged,
			"md5": FileAccess.get_md5(str(p))})
	return {"candidates": candidates, "notes": notes,
		"incomplete": incomplete}

static func _preview_copy(t: DatumTable) -> DatumTable:
	var copy := DatumTable.new()
	copy.table_name = t.table_name
	copy.columns = DatumTable._deep_copy_exact(t.columns)
	copy.rows = DatumTable._deep_copy_exact(t.rows)
	return copy

## Dry-run rename_row_everywhere on copies, so the preview
## counts/refusals are the core's own verdict, not a second
## implementation. The self copy must carry this table's
## path or ref columns cannot match it; take_over_path moves
## the resource cache entry for the synchronous dry-run and
## the previous entry (or none) is restored right after —
## assigning resource_path alone silently no-ops when a
## cached copy exists, and registers the copy when none does.
static func _preview_rename(table: DatumTable, path: String, old_id: String,
		new_id: String, referrers: Array) -> Dictionary:
	var self_copy := _preview_copy(table)
	var copies: Array = []
	for entry in referrers:
		copies.append(_preview_copy(entry["table"]))
	var prev_cached: Resource = null
	if ResourceLoader.has_cached(path):
		prev_cached = ResourceLoader.load(path, "",
			ResourceLoader.CACHE_MODE_REUSE)
	self_copy.take_over_path(path)
	var res := self_copy.rename_row_everywhere(old_id, new_id, copies)
	if prev_cached:
		prev_cached.take_over_path(path)
	elif self_copy.resource_path != "":
		self_copy.take_over_path("")
	return res

static func _rename_refs_text(path: String, dirty: bool, plan: Dictionary) -> String:
	var old_id := _display_id(str(plan["old"]))
	var new_id := _display_id(str(plan["new"]))
	var lines: Array = []
	lines.append("Rename row '%s' to '%s' and update references?" % [old_id, new_id])
	lines.append("")
	if str(plan["blocking"]) != "":
		lines.append("⚠ References cannot be rewritten everywhere:")
		var issues: Array = plan["issues"]
		if issues.is_empty():
			# Early core refusals (duplicate/missing id) carry
			# the reason in error only, with no issue list.
			issues = [str(plan["blocking"])]
		for i in mini(issues.size(), 8):
			lines.append("• " + str(issues[i]))
		if issues.size() > 8:
			lines.append("• …and %d more" % (issues.size() - 8))
		lines.append("Fix the problem and rename again, or rename only and leave referencing cells dangling.")
		lines.append("")
	elif int(plan["total_cells"]) > 0 \
			or int(plan["total_defaults"]) > 0:
		lines.append("%d %s (%d array %s) and %d column %s referencing '%s' will be rewritten to '%s'." % [int(plan["total_cells"]), plural(int(plan["total_cells"]), "cell", "cells"), int(plan["total_elements"]), plural(int(plan["total_elements"]), "element", "elements"), int(plan["total_defaults"]), plural(int(plan["total_defaults"]), "default", "defaults"), old_id, new_id])
		lines.append("")
		lines.append("Files that will be rewritten AND SAVED:")
		for entry in plan["entries"]:
			if int(entry["cells"]) == 0 \
					and int(entry["defaults"]) == 0:
				continue
			var rows: Array = entry["rows"]
			var row_text := ""
			if not rows.is_empty():
				var shown: Array = []
				for i in mini(rows.size(), 6):
					shown.append(_display_id(str(rows[i])))
				row_text = ", rows: " + ", ".join(shown) \
					+ (" …" if rows.size() > 6 else "")
			lines.append("• %s (%s) — %d %s, %d %s%s" % [entry["path"], entry["table_name"], int(entry["cells"]), plural(int(entry["cells"]), "cell", "cells"), int(entry["defaults"]), plural(int(entry["defaults"]), "default", "defaults"), row_text])
		var self_info: Dictionary = plan["self_info"]
		lines.append("• %s (this table) — %d self-reference %s, %d %s; the rename is saved with it%s" % [path, int(self_info["cells"]), plural(int(self_info["cells"]), "cell", "cells"), int(self_info["defaults"]), plural(int(self_info["defaults"]), "default", "defaults"), ", including any other unsaved edits in this table" if dirty else ""])
		lines.append("")
	else:
		lines.append("No referencing cell can be rewritten from here (see skipped tables below).")
		lines.append("")
	if not (plan["skipped"] as Array).is_empty():
		lines.append("⚠ Skipped — open or changed elsewhere, NOT rewritten (their refs to '%s' will dangle):" % old_id)
		for s in plan["skipped"]:
			var detail := "%d %s, %d %s holding '%s'" % [int(s["cells"]), plural(int(s["cells"]), "cell", "cells"), int(s["defaults"]), plural(int(s["defaults"]), "default", "defaults"), old_id] \
				if str(s["error"]) == "" else str(s["error"])
			lines.append("• %s (%s) — %s. Save/close it there and rename again, or fix it by hand." % [s["path"], s["table_name"], detail])
		lines.append("")
	if bool(plan["self_diverged"]):
		lines.append("⚠ This table is also open elsewhere with different contents; saving here overwrites the file, and saving that copy later would undo this rename.")
		lines.append("")
	var excluded: Array = plan["excluded"]
	if not excluded.is_empty():
		lines.append("Left untouched (corrupt or unreadable references):")
		for i in mini(excluded.size(), 8):
			var e: Dictionary = excluded[i]
			var where := str(e["table"])
			if str(e["row"]) != "":
				where += ", row " + _display_id(str(e["row"]))
			if str(e["column"]) != "":
				where += ", column " + str(e["column"])
			lines.append("• %s: %s" % [where, str(e["reason"])])
		if excluded.size() > 8:
			lines.append("• …and %d more" % (excluded.size() - 8))
		lines.append("")
	for n in plan["notes"]:
		lines.append("⚠ Scan incomplete: " + str(n) + ".")
	if not (plan["notes"] as Array).is_empty():
		lines.append("")
	lines.append("Undo in this screen reverts only this table — rewritten files are saved and stay rewritten (rename back to reverse them). Close or save the listed tables elsewhere first. Plain string cells, DatumRowRef picks and generated Id enums are not rewritten. Only tables whose ref columns name this table's path/uid were found; tables embedded in scenes were not scanned.")
	return "\n".join(lines)

## "melee, steel" / "(empty)" — the grid face of an array or
## composite cell (one line, however big the value).
static func _array_summary_text(c: Dictionary, value: Variant) -> String:
	if _is_composite(c):
		return _composite_summary_text(c, value)
	if not (value is Array):
		var text := _cap_summary(DatumTable.value_to_text(value))
		return "⚠ " + text if text != "" else "(empty)"
	if (value as Array).is_empty():
		return "(empty)"
	# Build only what can show (see _cap_summary): stop
	# once the line is full and name the total instead
	# of joining every element on every refresh.
	var parts: Array = []
	var used := 0
	var arr := value as Array
	for i in arr.size():
		var text := _type_value_text(
			DatumTable.element_type_of(c), arr[i])
		if text == "":
			text = "(blank)"
		if used + text.length() > 560 and not parts.is_empty():
			parts.append("… (%d items)" % arr.size())
			break
		parts.append(_cap_summary(text, 560))
		used += text.length() + 2
		if i == arr.size() - 1 and used > 560:
			parts.append("… (%d items)" % arr.size())
	return _cap_summary(", ".join(parts), 640)

static func _current_cell_copy(table: DatumTable, rid: String, c: Dictionary) -> Variant:
	var raw = table._raw_cell(rid, c)
	return DatumTable._deep_copy(raw) \
		if raw is Array or raw is Dictionary else raw

static func _inner_ecol(c: Dictionary, scalar_type: String) -> Dictionary:
	var ecol := {"name": str(c.get("name", "")), "type": scalar_type,
		"required": false,
		"options": c.get("options", []) if c.get("options", []) is Array else [],
		"ref_table": str(c.get("ref_table", ""))}
	for k in ["min", "max", "pattern", "max_length"]:
		if c.has(k):
			ecol[k] = c[k]
	return ecol

## The pseudo-column for an array's elements (array(struct)
## carries fields, array(array) the inner scalar, enum/ref
## their options/table) — mirrors core element_column.
static func _element_column_dict(pc: Dictionary) -> Dictionary:
	var elem := DatumTable.element_type_of(pc)
	var out := {"name": str(pc.get("name", "")), "type": elem,
		"required": false,
		"options": pc.get("options", []) \
			if pc.get("options") is Array else [],
		"ref_table": str(pc.get("ref_table", ""))}
	if elem == "array":
		out["element_type"] = _inner_type_of(pc)
	elif elem == "struct":
		out["fields"] = DatumTable._deep_copy(pc.get("fields", [])) \
			if pc.get("fields") is Array else []
		out["options"] = []
	return out

## A new element starts valid where the schema allows deciding that:
## numeric defaults are clamped into min/max, enum takes its first option.
static func _element_default(c: Dictionary) -> Variant:
	var d = DatumTable.default_for(DatumTable.element_type_of(c), c.get("options", []) if c.get("options", []) is Array else [])
	if d is int:
		# Clamp in int64: a fractional bound (min 0.5 on an int column,
		# settable in the column dialog) would otherwise truncate back below
		# itself, so "+ Add element" would be refused by its own default.
		# Corrupt bounds are validate()'s to report.
		if c.has("min") and DatumTable._bound_value(c["min"]).ok:
			var b = DatumTable._bound_value(c["min"]).value
			if b is int: d = maxi(d, b)
			elif float(b) >= 9223372036854775808.0: d = 9223372036854775807
			else: d = maxi(d, int(ceilf(float(b))))
		if c.has("max") and DatumTable._bound_value(c["max"]).ok:
			var b = DatumTable._bound_value(c["max"]).value
			if b is int: d = mini(d, b)
			elif float(b) < -9223372036854775808.0: d = -9223372036854775807 - 1
			else: d = mini(d, int(floorf(float(b))))
	elif d is float:
		if c.has("min") and DatumTable._bound_value(c["min"]).ok:
			var b = DatumTable._bound_value(c["min"]).value
			d = maxf(d, float(b))
			if b is int and DatumTable._compare_numeric(d, b) < 0:
				d = _next_float_up(d)  # float(2^53+1) rounds below the bound
		if c.has("max") and DatumTable._bound_value(c["max"]).ok:
			var b = DatumTable._bound_value(c["max"]).value
			d = minf(d, float(b))
			if b is int and DatumTable._compare_numeric(d, b) > 0:
				d = _prev_float_down(d)
	return d

## One ulp toward +inf / -inf, via the bit pattern.
static func _next_float_up(v: float) -> float:
	var bytes := PackedByteArray(); bytes.resize(8); bytes.encode_double(0, v)
	var bits: int = bytes.decode_s64(0)
	bytes.encode_s64(0, bits + 1 if bits >= 0 else bits - 1)
	return bytes.decode_double(0)

static func _prev_float_down(v: float) -> float:
	return -_next_float_up(-v)

## Every image texture under res:// (hidden folders like .godot
## skipped), sorted by path. Bounded like the rename scan: a
## huge project reports the cap in the hint instead of hanging
## the dropdown or pretending the list is whole. .tres/.res
## textures are Browse files…' job — scanning every resource
## to find the texture ones would load the whole project.
static func _scan_project_textures(root_path: String = "res://") -> Dictionary:
	var paths: Array = []
	var truncated := false
	var entries_seen := 0
	var stack: Array = [root_path]
	while not stack.is_empty():
		var dir_path: String = str(stack.pop_back())
		var dir := DirAccess.open(dir_path)
		if not dir:
			continue
		for name in dir.get_directories():
			entries_seen += 1
			if not name.begins_with("."):
				stack.append(dir_path.path_join(name))
		for name in dir.get_files():
			entries_seen += 1
			if name.begins_with("."):
				continue
			if name.get_extension().to_lower() in TEX_GRID_EXTS:
				if paths.size() >= TEX_GRID_MAX_PATHS:
					truncated = true
				else:
					paths.append(dir_path.path_join(name))
		if entries_seen > RENAME_SCAN_MAX_ENTRIES:
			truncated = true
			break
	paths.sort()
	return {"paths": paths, "truncated": truncated}

## File path a drag payload offers this resource column, or ""
## when the payload/extension does not fit. FileSystem dock
## drags carry {type: "files", files: [...]}; Inspector
## resource drags carry {type: "resource", resource: ...}.
## Same extension gates as the picker filters per type.
static func _resource_drop_path(type: String, data: Variant) -> String:
	if not (data is Dictionary):
		return ""
	var candidate := ""
	match str(data.get("type", "")):
		"files":
			var files: Array = data.get("files", []) \
				if data.get("files") is Array else []
			if not files.is_empty():
				candidate = str(files[0])
		"resource":
			var res: Variant = data.get("resource")
			if res is Resource:
				candidate = (res as Resource).resource_path
	if candidate == "":
		return ""
	var ext := candidate.get_extension().to_lower()
	var ok_exts: Array = ["png", "jpg", "jpeg", "webp", "svg",
		"bmp", "tga", "dds", "ktx", "res", "tres"] \
		if type == "texture" else ["tscn", "scn", "res"] \
		if type == "scene" else ["tres", "res", "tscn", "scn",
		"png", "jpg", "jpeg", "webp", "svg", "ogg", "wav", "mp3"]
	return candidate if ext in ok_exts else ""

## Rows (as {id} dicts) ordered by row id with the core
## comparator — the order sorted_rows("id") gives when no
## real "id" column shadows it.
static func _row_id_order(table: DatumTable, ascending: bool) -> Array:
	var decorated: Array = []
	for i in table.rows.size():
		var r = table.rows[i]
		if r is Dictionary:
			decorated.append([DatumTable._name_text(r.get("id", "")), i, r])
	DatumTable._sort_decorated(decorated, ascending, {})
	return decorated.map(func(d): return {"id": str(d[2].get("id", ""))})

## dir: 0 = header-click toggle, 1 = ascending, -1 = descending (column v
## menu: choosing descending would otherwise take two header clicks through
## an ascending sort the user never wanted). Locked sort order: the core's
## sorted_rows order applied to the filtered view only — stored rows (and
## dirty) untouched.
static func _view_sorted(table: DatumTable, sort_col: String, sort_asc: bool,
		_sort_view_only: bool, rows: Array,
		has_sort: bool = true, by_row_id: bool = false) -> Array:
	# has_sort, not sort_col != "": an empty-name column is
	# a real sort key, and "" alone meant "no sort".
	if not _sort_view_only or not has_sort or not table:
		return rows
	var queues: Dictionary = {}
	var corrupt: Array = []
	for r in rows:
		if r is Dictionary:
			var rid := str(r.get("id", ""))
			if not queues.has(rid):
				queues[rid] = []
			(queues[rid] as Array).append(r)
		else:
			corrupt.append(r)
	var out: Array = []
	# Row-id sort with a real "id" column present: the core's
	# sorted_rows("id") orders by that column, so order the
	# ids here with the core comparator instead.
	var ordered: Array = table.sorted_rows(sort_col, sort_asc) \
		if not by_row_id else _row_id_order(table, sort_asc)
	for r in ordered:
		if r is Dictionary:
			var rid := str(r.get("id", ""))
			if queues.has(rid) and not (queues[rid] as Array).is_empty():
				out.append((queues[rid] as Array).pop_front())
	for rid in queues:
		out.append_array(queues[rid])
	out.append_array(corrupt)
	return out

## Number text for curve summaries: mirrors
## CurveCellGraph._num in datum_editor_curve_gradient.gd
## (keep the two in step).
static func _curve_num(v: float) -> String:
	if not is_finite(v):
		return str(v)
	if v == floor(v) and absf(v) < 1e15:
		return str(int(v))
	var s := String.num(v, 4)
	while s.ends_with("0"):
		s = s.left(s.length() - 1)
	return s.trim_suffix(".")
