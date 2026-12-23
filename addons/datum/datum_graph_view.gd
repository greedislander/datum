@tool
class_name DatumGraphView
extends Control
## Canvas relationship graph: tables as boxes, ref columns as
## arrowed edges, drawn in _draw with the native Godot theme
## only (EditorInterface editor theme in the editor, ThemeDB
## default theme otherwise — no baked palette anywhere).
##
## var view := DatumGraphView.new()
## view.node_selected.connect(_on_table_picked)
## view.set_graph(
## [{"id": "res://data/weapons.tres", "label": "weapons",
## "sub": "12 rows · 5 columns"}, …],
## [{"from": "res://data/weapons.tres",
## "to": "res://data/items.tres", "label": "drop"}, …])
##
## The DatumRelationships graph shape is accepted as-is too:
## nodes {id, name, path, rows, columns, external, missing},
## edges {from, from_name, column, kind, to, to_name, …} —
## label/sub/edge-label are derived when not spelled out.
## set_relationship_graph(graph) is the one-call action for that.
##
## Layout is deterministic and layered (sources left, targets
## right; cycles share a layer via SCC condensation) — no
## physics, same input always draws the same picture. Drag
## or arrow keys pan, the wheel zooms around the cursor
## (clamped), F or a
## double-click on empty canvas fits, hovering highlights a
## node and clicking one emits node_selected(id).
##
## Edge cases, all safe: 0 nodes (empty-state text), 1 node,
## self-edges (loop above the box), duplicate/parallel edges
## (fanned into lanes so labels stay readable), an edge whose
## endpoint is not in the node list (a named "(missing)"
## placeholder node is added so the edge stays visible), and
## an edge with an empty endpoint (skipped, named in
## get_issues()). Duplicate node ids keep the first node.

const EditorTheme := preload("datum_editor_theme.gd")

signal node_selected(id: String)

const NODE_W := 184.0
const NODE_H := 54.0
const NODE_SIZE := Vector2(NODE_W, NODE_H)
const GAP_X := 96.0
const GAP_Y := 30.0
const PAD := 24.0
const MIN_ZOOM := 0.2
const MAX_ZOOM := 2.5
const LANE_STEP := 24.0
const DRAG_THRESHOLD := 4.0

## Shown centred when the graph has no nodes.
var empty_text := "No tables to show — add a ref column to link tables."
var show_hint := true

var zoom: float = 1.0:
	set(value):
		# Non-finite keeps the old zoom, like pan_offset:
		# clamp_zoom's 1.0 fallback silently reset the
		# view (and set_zoom then panned for zoom 1).
		if is_finite(value) and value > 0.0:
			zoom = clamp_zoom(value)
		queue_redraw()
var pan_offset: Vector2 = Vector2.ZERO:
	set(value):
		# A NaN/Inf component poisoned every later transform
		# (to_world/to_screen/fit) with no way back short of
		# guessing; non-finite components keep their old value.
		pan_offset = Vector2(
			value.x if is_finite(value.x) else pan_offset.x,
			value.y if is_finite(value.y) else pan_offset.y)
		queue_redraw()
var selected_id: String = "":
	set(value):
		selected_id = value
		queue_redraw()

var _nodes: Array = []        # normalized node dicts
var _edges: Array = []        # normalized edge dicts (with lanes)
var _positions: Dictionary = {}  # id -> Vector2 (top-left, world)
var _issues: Array = []       # Array[String], named skips/placeholders
var _hover_id: String = ""
var _last_mouse_pos := Vector2.ZERO
var _has_mouse_pos := false
# The user zoomed/panned by hand: a theme change then
# re-measures but must not refit their view away.
var _view_touched := false
var _empty_override := ""  # relationship error, shown centred
var _fit_pending := false
var _dragging := false
var _drag_moved := false
var _drag_button := 0
var _press_pos := Vector2.ZERO
var _press_pan := Vector2.ZERO
var _press_node := ""
# Measured live in _measure_geometry: node box, gaps and
# padding follow the theme font and editor scale, never
# the fixed design constants above (those remain the
# defaults for the pure static layout helpers).
var _node_size := NODE_SIZE
var _gap := Vector2(GAP_X, GAP_Y)
var _pad := PAD
var _lane_step := LANE_STEP
var _editor_ui_ready_cached := false
var _pal_cache: Dictionary = {}
var _box_styles: Dictionary = {}


func _init() -> void:
	_measure_geometry()
	# Own theme overrides emit theme_changed, not
	# NOTIFICATION_THEME_CHANGED; both mean re-measure.
	theme_changed.connect(_on_theme_changed)
	custom_minimum_size = Vector2(EditorTheme._scaled(560), EditorTheme._scaled(320))
	mouse_filter = MOUSE_FILTER_STOP
	clip_contents = true
	focus_mode = FOCUS_ALL
	# Tab lands here (F/1/+/- work), so focus must be
	# visible and redraw when it arrives/leaves.
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)


# ------------------------------------------------------------------ graph in

## Replace the graph. nodes: [{id, label, sub, …}],
## edges: [{from, to, label, …}] (see header for the
## DatumRelationships spellings, also accepted). Fits the view
## unless fit_view is false.
func set_graph(p_nodes: Array, p_edges: Array,
		fit_view: bool = true) -> void:
	_empty_override = ""
	var norm := normalize_graph(p_nodes, p_edges)
	_nodes = norm.nodes
	_edges = norm.edges
	_issues = norm.issues
	_relayout()
	if selected_id != "" and not _positions.has(selected_id):
		selected_id = ""
	_hover_id = ""
	tooltip_text = ""
	_view_touched = false
	if fit_view:
		fit()
	else:
		_refresh_hover()
	queue_redraw()


## One-call action for a DatumRelationships graph Dictionary.
func set_relationship_graph(graph: Dictionary,
		fit_view: bool = true) -> void:
	var p_nodes: Array = graph.get("nodes", []) \
		if graph.get("nodes") is Array else []
	var p_edges: Array = graph.get("edges", []) \
		if graph.get("edges") is Array else []
	set_graph(p_nodes, p_edges, fit_view)
	# A failed graph ({ok:false, error:...}, no nodes)
	# rendered as the empty-state "no tables" text: the
	# error was silently swallowed. Name it in the
	# issues and on the canvas instead.
	# ok/error arrive from a hand-built or C#-built
	# dictionary too: ok == false script-errored on
	# "false"/0/[] (aborting before the issue was
	# recorded, so the failure read as "no tables"),
	# and a whitespace error rendered as a blank issue
	# over a blank canvas.
	var err := _bounded_text(
		DatumTable._name_text(graph.get("error", ""))
			.strip_edges(), 500)
	if err == "" and not _safe_bool(graph.get("ok", true)):
		err = "Relationship graph failed."
	if err != "":
		_issues.append(err)
		_empty_override = err
		queue_redraw()


func clear_graph() -> void:
	set_graph([], [])


## The measured node box every node shares: widest label
## or sub-line in the live font plus padding, floored and
## capped in font-relative design pixels; height is the
## label and sub line heights plus padding. A fixed
## 184x54 box ellipsized long names, overflowed at large
## editor fonts/scales, and floated short names in dead
## width.
func node_size() -> Vector2:
	return _node_size


func _sub_font_size() -> int:
	return maxi(int(round(float(_font_size()) * 0.82)), 8)


## How much larger the live font is than the design font
## at this editor scale (a user font preference, not the
## scale itself — the theme font already carries that).
func _font_ratio() -> float:
	return clampf(float(_font_size())
		/ (14.0 * EditorTheme._editor_scale()), 0.75, 2.5)


func _measure_geometry() -> void:
	var font := _font()
	var font_size := _font_size()
	var sub_size := _sub_font_size()
	var ratio := _font_ratio()
	var widest := 0.0
	for node in _nodes:
		widest = maxf(widest, font.get_string_size(
			str(node.label), HORIZONTAL_ALIGNMENT_LEFT,
			-1, font_size).x)
		widest = maxf(widest, font.get_string_size(
			str(node.sub), HORIZONTAL_ALIGNMENT_LEFT,
			-1, sub_size).x)
	_node_size = Vector2(
		clampf(widest + EditorTheme._scaled(24.0),
			EditorTheme._scaled(150.0) * ratio,
			EditorTheme._scaled(280.0) * ratio),
		EditorTheme._scaled(20.0)
			+ font.get_height(font_size)
			+ EditorTheme._scaled(2.0)
			+ font.get_height(sub_size))
	_gap = Vector2(EditorTheme._scaled(GAP_X),
		EditorTheme._scaled(GAP_Y)) * ratio
	_pad = EditorTheme._scaled(PAD) * ratio
	_lane_step = EditorTheme._scaled(LANE_STEP) * ratio


func _relayout() -> void:
	_measure_geometry()
	_positions = layout_positions(_nodes, _edges,
		_node_size, _gap, _pad)
	queue_redraw()


func get_nodes() -> Array:
	return _nodes.duplicate(true)


func get_edges() -> Array:
	return _edges.duplicate(true)


func get_positions() -> Dictionary:
	return _positions.duplicate()


## Named skips/placeholders from the last set_graph, e.g.
## "Edge skipped: empty 'to' endpoint …". Empty when clean.
func get_issues() -> Array:
	return _issues.duplicate()


func node_count() -> int:
	return _nodes.size()


func edge_count() -> int:
	return _edges.size()


func get_hover_id() -> String:
	return _hover_id


## World-space bounds of every box, grown to include
## self-edge loops. Empty Rect2 when there are no nodes.
func graph_bounds() -> Rect2:
	var bounds := layout_bounds(_positions, _node_size)
	if bounds.size == Vector2.ZERO:
		return bounds
	for e in _edges:
		if bool(e.get("self_loop", false)) \
				and _positions.has(str(e.from)):
			var rect := Rect2(_positions[str(e.from)],
				_node_size)
			var loop := loop_rect(rect, int(e.get("lane", 0)))
			bounds = bounds.merge(loop)
	return bounds


# ------------------------------------------------------------------ view math

## Fit the whole graph in the control, centred. Zoom is
## capped at 1.0 here so a lone table does not fill the
## dialog; the wheel can still zoom past it. Safe before
## the control has a size (the fit lands on first resize).
func fit() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		_fit_pending = true
		return
	_fit_pending = false
	_view_touched = false
	var t := fit_transform(graph_bounds(), size, _pad, 1.0)
	zoom = float(t.zoom)
	pan_offset = t.pan
	_refresh_hover()
	queue_redraw()


## Zoom to a level (clamped), keeping the world point under
## anchor (control-space, default centre) where it is.
func set_zoom(value: float, anchor: Vector2 = Vector2(-1, -1)) -> void:
	if not is_finite(value) or value <= 0.0:
		return
	if anchor != Vector2(-1, -1) and not anchor.is_finite():
		return  # a NaN anchor poisoned the pan for good
	# Only the exact (-1, -1) sentinel means "centre": an anchor just off
	# the left edge (x < 0, real y) would otherwise be silently replaced by
	# the centre.
	var at := anchor if anchor != Vector2(-1, -1) else size * 0.5
	var next := clamp_zoom(value)
	pan_offset = zoom_pan(pan_offset, zoom, next, at)
	zoom = next
	_view_touched = true
	_refresh_hover()
	queue_redraw()


func pan_by(delta: Vector2) -> void:
	if not delta.is_finite():
		return
	pan_offset += delta
	if delta != Vector2.ZERO:
		_view_touched = true
	_refresh_hover()
	queue_redraw()


## Hover follows the node actually under the last known
## cursor position: zoom/pan/fit moves the graph under a
## stationary mouse, and the highlight + tooltip must not
## keep naming a node no longer under the cursor.
func _refresh_hover() -> void:
	if not _has_mouse_pos or _dragging:
		return
	var hit := node_at(_last_mouse_pos)
	if hit != _hover_id:
		_hover_id = hit
		mouse_default_cursor_shape = \
			CURSOR_POINTING_HAND if hit != "" \
			else CURSOR_ARROW
		tooltip_text = _tooltip_for(hit)
		queue_redraw()


func to_screen(world: Vector2) -> Vector2:
	return world * zoom + pan_offset


func to_world(screen: Vector2) -> Vector2:
	return (screen - pan_offset) / zoom


## Node id under a control-space point, "" when none.
func node_at(screen_pos: Vector2) -> String:
	return node_at_point(_positions, to_world(screen_pos),
		_node_size)


## Select a node programmatically; emits node_selected only
## when emit is true (a user click always emits).
func select_node(id: String, emit: bool = false) -> void:
	if id != "" and not _positions.has(id):
		return
	selected_id = id
	if emit and id != "":
		node_selected.emit(id)
	queue_redraw()


static func clamp_zoom(value: float) -> float:
	if not is_finite(value) or value <= 0.0:
		return 1.0
	return clampf(value, MIN_ZOOM, MAX_ZOOM)


## Pan that keeps the world point under anchor fixed while
## zoom goes from old_zoom to new_zoom.
static func zoom_pan(pan: Vector2, old_zoom: float,
		new_zoom: float, anchor: Vector2) -> Vector2:
	var world := (anchor - pan) / clamp_zoom(old_zoom)
	return anchor - world * clamp_zoom(new_zoom)


## {zoom, pan} fitting bounds centred in view_size with
## padding on every side; zoom clamped to [MIN_ZOOM,
## max_zoom]. Degenerate bounds/view give zoom 1, pan 0.
static func fit_transform(bounds: Rect2, view_size: Vector2,
		padding: float = PAD,
		max_zoom: float = MAX_ZOOM) -> Dictionary:
	# NaN/Inf anywhere (or a negative max_zoom) would otherwise yield zoom
	# -1 or a NaN pan that would then poison the view.
	if not bounds.position.is_finite() \
			or not bounds.size.is_finite() \
			or not view_size.is_finite() \
			or bounds.size.x <= 0.0 or bounds.size.y <= 0.0 \
			or view_size.x <= 0.0 or view_size.y <= 0.0:
		return {"zoom": 1.0, "pan": Vector2.ZERO}
	var pad := padding if is_finite(padding) and padding >= 0.0 \
		else PAD
	var cap := clampf(max_zoom, MIN_ZOOM, MAX_ZOOM) \
		if is_finite(max_zoom) else MAX_ZOOM
	var avail := Vector2(
		maxf(view_size.x - pad * 2.0, 1.0),
		maxf(view_size.y - pad * 2.0, 1.0))
	var z := clampf(minf(avail.x / bounds.size.x,
		avail.y / bounds.size.y), MIN_ZOOM, cap)
	var pan := view_size * 0.5 - bounds.get_center() * z
	return {"zoom": z, "pan": pan}


# ------------------------------------------------------------------ normalize

## Canonical graph from either spelling (see header).
## Returns {nodes, edges, issues}; pure and deterministic.
## Nodes: {id, label, sub, missing, external, placeholder}.
## Edges: {from, to, label, lane, lane_count, self_loop}.
static func normalize_graph(p_nodes: Array,
		p_edges: Array) -> Dictionary:
	var nodes: Array = []
	var by_id := {}
	var issues: Array = []
	for raw in p_nodes:
		if not (raw is Dictionary):
			issues.append("Node skipped: not a dictionary (%s)"
				% DatumTable._name_text(raw))
			continue
		var d := raw as Dictionary
		var id := _first_id(d, ["id", "path", "name", "label"])
		if id == "":
			issues.append("Node skipped: no id, path, name or label")
			continue
		if by_id.has(id):
			issues.append(
				"Duplicate node id '%s' skipped (first kept)"
					% _bounded_text(id, 120))
			continue
		var node := _normalize_node(d, id, false)
		nodes.append(node)
		by_id[id] = node
	var edges: Array = []
	for raw in p_edges:
		if not (raw is Dictionary):
			issues.append("Edge skipped: not a dictionary (%s)"
				% DatumTable._name_text(raw))
			continue
		var d := raw as Dictionary
		var from_id := _first_id(d,
			["from", "from_id", "source", "source_id",
				"from_table"])
		var to_id := _first_id(d,
			["to", "to_id", "target", "target_id",
				"to_table"])
		var label := _edge_label(d)
		if from_id == "" or to_id == "":
			issues.append(
				"Edge skipped: empty '%s' endpoint (from '%s', to '%s', label '%s')"
				% ["from" if from_id == "" else "to",
					_bounded_text(from_id, 120),
					_bounded_text(to_id, 120),
					_bounded_text(label, 120)])
			continue
		for endpoint in [from_id, to_id]:
			if not by_id.has(endpoint):
				var ghost := _normalize_node(
					{"id": endpoint, "missing": true},
					endpoint, true)
				nodes.append(ghost)
				by_id[endpoint] = ghost
				issues.append(
					"Edge endpoint '%s' is not in the node list; shown as a missing placeholder"
					% _bounded_text(endpoint, 120))
		edges.append({"from": from_id, "to": to_id,
			"label": label, "lane": 0, "lane_count": 1,
			"self_loop": from_id == to_id})
	_assign_lanes(edges)
	return {"nodes": nodes, "edges": edges, "issues": issues}


## Corrupt graph dictionaries (hand-made / stale saves) carry
## whatever type was stored: bool([]) / int([1]) script-error
## and the node collapsed to {}. Coerce only honest scalars.
static func _safe_bool(value: Variant) -> bool:
	if value is bool:
		return value
	if value is int or value is float:
		return value != 0
	if value is String or value is StringName:
		return str(value).to_lower() in ["true", "1", "yes"]
	return false


static func _safe_int(value: Variant) -> int:
	if value is int:
		return value
	if value is float and is_finite(value):
		return int(value)
	if (value is String or value is StringName) \
			and str(value).strip_edges().is_valid_int():
		return str(value).strip_edges().to_int()
	return 0


static func _normalize_node(d: Dictionary, id: String,
		placeholder: bool) -> Dictionary:
	var missing := _safe_bool(d.get("missing", false)) or placeholder
	var label := _first_text(d, ["label", "name"])
	if label.strip_edges() == "":
		label = _sanitize_display(
			id.get_file().get_basename(), 200)
	if label.strip_edges() == "":
		label = _sanitize_display(id, 200)
	if label.strip_edges() == "":
		# A whitespace/invisible-only id (exact identity,
		# kept) drew a blank box: clicking it emitted an
		# id nothing on screen named, and two such boxes
		# were indistinguishable. Name it, tagged like
		# the Inspector picker tags lossy ids.
		label = "(whitespace id) (#%06x)" \
			% (id.hash() & 0xffffff)
	else:
		label = _bounded_text(label.strip_edges(), 200)
	var sub := _first_text(d, ["sub", "subtitle", "detail"])
	if sub == "":
		var bits: Array = []
		if missing:
			bits.append("missing")
		elif d.has("rows") or d.has("columns"):
			bits.append("%d %s · %d %s"
				% [maxi(_safe_int(d.get("rows", 0)), 0),
					DatumText.plural(maxi(_safe_int(d.get("rows", 0)), 0), "row", "rows"),
					maxi(_safe_int(d.get("columns", 0)), 0),
					DatumText.plural(maxi(_safe_int(d.get("columns", 0)), 0), "column", "columns")])
		if _safe_bool(d.get("external", false)) and not missing:
			bits.append("external")
		var path := _first_text(d, ["path"])
		if path != "" and path != id and bits.is_empty():
			bits.append(path)
		sub = " · ".join(bits)
	return {"id": id, "label": label,
		"sub": _sanitize_display(sub, 200).strip_edges(),
		"missing": missing,
		"external": _safe_bool(d.get("external", false)),
		"placeholder": placeholder}


static func _edge_label(d: Dictionary) -> String:
	var label := _first_text(d, ["label"])
	if label != "":
		return _sanitize_display(label, 200).strip_edges()
	label = _first_text(d, ["column", "from_column", "field"])
	var kind := _first_text(d, ["kind"])
	if kind != "" and kind != "ref" and label != "":
		label += " (%s)" % kind
	var dangling := _safe_int(d.get("dangling_count", 0))
	if dangling > 0 and label != "":
		label += " · %d dangling" % dangling
	return _sanitize_display(label, 200).strip_edges()


## Parallel edges (same ordered pair, self-loops included)
## get lane 0..n-1 so drawing can fan them apart.
static func _assign_lanes(edges: Array) -> void:
	# Length-prefixed pair key: a plain "\n" join merged
	# "a\nb"->"c" with "a"->"b\nc" into one lane family.
	var pair_key := func(e: Dictionary) -> String:
		var a := str(e.from)
		return "%d:%s|%s" % [a.length(), a, str(e.to)]
	var counts := {}
	for e in edges:
		var key: String = pair_key.call(e)
		counts[key] = int(counts.get(key, 0)) + 1
	var seen := {}
	for e in edges:
		var key: String = pair_key.call(e)
		e["lane"] = int(seen.get(key, 0))
		e["lane_count"] = int(counts[key])
		seen[key] = int(seen.get(key, 0)) + 1


static func _first_text(d: Dictionary, keys: Array) -> String:
	for k in keys:
		var v: Variant = d.get(k, "")
		if (v is String or v is StringName) \
				and str(v).strip_edges() != "":
			return _sanitize_display(
				str(v).strip_edges(), 200)
	return ""


## Identity text, exact: stripping a padded id merged it
## into its trimmed twin and node_selected then named a
## table the caller never put in the graph. Only a truly
## empty value is no id.
static func _first_id(d: Dictionary, keys: Array) -> String:
	for k in keys:
		var v: Variant = d.get(k, "")
		if (v is String or v is StringName) and str(v) != "":
			return str(v)
	return ""


## Display text cap: a hand-built graph carrying a
## 20k-char label/sub/edge label froze _measure_geometry
## and every tooltip/issue that embedded it. Identity
## (node ids, endpoints) is never capped here.
static func _bounded_text(text: String, cap: int) -> String:
	return text if text.length() <= cap \
		else text.left(cap - 1) + "…"


## Display text with control/invisible/bidi characters
## blanked: a newline in a label/sub/edge label broke
## the one-line box, and a bidi control reordered the
## shown name into a different table's. Only the head
## that can survive the cap is scanned.
static func _sanitize_display(text: String,
		cap: int) -> String:
	var clean := text.left(cap) if text.length() > cap \
		else text
	for i in clean.length():
		var code := clean.unicode_at(i)
		if code < 32 or code == 127 \
				or _is_invisible_code(code):
			clean = clean.left(i) + " " \
				+ clean.substr(i + 1)
	return _bounded_text(clean, cap)


static func _is_invisible_code(code: int) -> bool:
	return code == 0x00AD or code == 0x061C \
		or code == 0x180E or code == 0x00A0 \
		or code == 0x034F or code == 0x115F \
		or code == 0x1160 or code == 0x1680 \
		or (code >= 0x0080 and code <= 0x009F) \
		or (code >= 0x2000 and code <= 0x200F) \
		or (code >= 0x2028 and code <= 0x202F) \
		or (code >= 0x205F and code <= 0x206F) \
		or code == 0x2800 or code == 0x3000 \
		or code == 0xFFA0 or code == 0xFEFF \
		or (code >= 0xFE00 and code <= 0xFE0F) \
		or (code >= 0xFFF0 and code <= 0xFFFC) \
		or code == 0xE0001 \
		or (code >= 0xE0020 and code <= 0xE007F) \
		or (code >= 0xE0100 and code <= 0xE01EF)


# ------------------------------------------------------------------ layout

## Deterministic layered layout: id -> top-left (world).
## Layer = longest ref chain from a source, computed on the
## SCC condensation so cycles share one layer instead of
## spiralling; within a layer, a barycentre sweep over
## predecessors untangles crossings, ties keep input order.
## Accepts raw or normalized nodes/edges.
static func layout_positions(p_nodes: Array,
		p_edges: Array, node_size: Vector2 = NODE_SIZE,
		gap: Vector2 = Vector2(GAP_X, GAP_Y),
		pad: float = PAD) -> Dictionary:
	# Degenerate geometry (NaN/Inf/negative from a
	# hand-built call) poisoned every position with NaN;
	# fall back per component like fit_transform does.
	node_size = Vector2(
		node_size.x if is_finite(node_size.x)
			and node_size.x > 0.0 else NODE_W,
		node_size.y if is_finite(node_size.y)
			and node_size.y > 0.0 else NODE_H)
	gap = Vector2(
		maxf(gap.x, 0.0) if is_finite(gap.x) else GAP_X,
		maxf(gap.y, 0.0) if is_finite(gap.y) else GAP_Y)
	pad = maxf(pad, 0.0) if is_finite(pad) else PAD
	var norm := normalize_graph(p_nodes, p_edges)
	var nodes: Array = norm.nodes
	var edges: Array = norm.edges
	var positions := {}
	if nodes.is_empty():
		return positions
	var index_of := {}
	for i in nodes.size():
		index_of[str(nodes[i].id)] = i
	var adj := {}
	var radj := {}
	var preds := {}
	for node in nodes:
		adj[str(node.id)] = []
		radj[str(node.id)] = []
		preds[str(node.id)] = []
	for e in edges:
		var a := str(e.from)
		var b := str(e.to)
		if a == b:
			continue
		if b not in adj[a]:
			adj[a].append(b)
			radj[b].append(a)
		if a not in preds[b]:
			preds[b].append(a)
	for node in nodes:
		var id := str(node.id)
		adj[id].sort_custom(func(x, y):
			return int(index_of[x]) < int(index_of[y]))
		radj[id].sort_custom(func(x, y):
			return int(index_of[x]) < int(index_of[y]))
	var layer_of := _layers(nodes, adj, radj, index_of)
	var max_layer := 0
	for node in nodes:
		max_layer = maxi(max_layer, int(layer_of[str(node.id)]))
	var layers: Array = []
	for li in max_layer + 1:
		layers.append([])
	for node in nodes:  # input order inside each layer
		layers[int(layer_of[str(node.id)])].append(str(node.id))
	var rank := {}
	for layer in layers:
		for r in layer.size():
			rank[layer[r]] = r
	# Barycentre sweeps: order each layer by where its
	# predecessors sit, stable on ties.
	for sweep in 2:
		for li in range(1, layers.size()):
			var key_of := {}
			for id in layers[li]:
				var sum := 0.0
				var n := 0
				for p in preds[id]:
					if int(layer_of[p]) < li:
						sum += float(rank[p])
						n += 1
				key_of[id] = sum / float(n) if n > 0 \
					else float(rank[id])
			layers[li].sort_custom(func(x, y):
				if not is_equal_approx(float(key_of[x]),
						float(key_of[y])):
					return float(key_of[x]) < float(key_of[y])
				if int(rank[x]) != int(rank[y]):
					return int(rank[x]) < int(rank[y])
				return int(index_of[x]) < int(index_of[y]))
			for r in layers[li].size():
				rank[layers[li][r]] = r
	var tallest := 0
	for layer in layers:
		tallest = maxi(tallest, layer.size())
	for li in layers.size():
		var layer: Array = layers[li]
		var y_off := float(tallest - layer.size()) \
			* (node_size.y + gap.y) * 0.5
		for r in layer.size():
			positions[layer[r]] = Vector2(
				pad + float(li) * (node_size.x + gap.x),
				pad + y_off
					+ float(r) * (node_size.y + gap.y))
	return positions


## Longest-path layer per node on the SCC condensation.
static func _layers(nodes: Array, adj: Dictionary,
		radj: Dictionary, index_of: Dictionary) -> Dictionary:
	# Kosaraju, iterative (no recursion depth to hit).
	var visited := {}
	var finish: Array = []
	for node in nodes:
		var start := str(node.id)
		if visited.has(start):
			continue
		var stack: Array = [[start, 0]]
		visited[start] = true
		while not stack.is_empty():
			var frame: Array = stack[stack.size() - 1]
			var id := str(frame[0])
			var kids: Array = adj[id]
			if int(frame[1]) < kids.size():
				frame[1] = int(frame[1]) + 1
				var next := str(kids[int(frame[1]) - 1])
				if not visited.has(next):
					visited[next] = true
					stack.append([next, 0])
			else:
				finish.append(id)
				stack.pop_back()
	var comp_of := {}
	var comps: Array = []  # each: {members, min_index}
	for i in range(finish.size() - 1, -1, -1):
		var start := str(finish[i])
		if comp_of.has(start):
			continue
		var members: Array = []
		var stack: Array = [start]
		comp_of[start] = comps.size()
		while not stack.is_empty():
			var id := str(stack.pop_back())
			members.append(id)
			for prev in radj[id]:
				if not comp_of.has(prev):
					comp_of[prev] = comps.size()
					stack.append(prev)
		var min_index := nodes.size()
		for m in members:
			min_index = mini(min_index, int(index_of[m]))
		comps.append({"members": members,
			"min_index": min_index})
	# Longest path over the component DAG (Kahn, smallest
	# input index first among ready components).
	var comp_layer: Array = []
	var indegree: Array = []
	var comp_next: Array = []
	for c in comps.size():
		comp_layer.append(0)
		indegree.append(0)
		comp_next.append([])
	for node in nodes:
		var a := int(comp_of[str(node.id)])
		for next in adj[str(node.id)]:
			var b := int(comp_of[next])
			if a != b and b not in comp_next[a]:
				comp_next[a].append(b)
				indegree[b] = int(indegree[b]) + 1
	var done := {}
	while done.size() < comps.size():
		var pick := -1
		for c in comps.size():
			if done.has(c) or int(indegree[c]) > 0:
				continue
			if pick < 0 or int(comps[c].min_index) \
					< int(comps[pick].min_index):
				pick = c
		if pick < 0:
			break  # unreachable on a DAG; never spin
		done[pick] = true
		for b in comp_next[pick]:
			comp_layer[b] = maxi(int(comp_layer[b]),
				int(comp_layer[pick]) + 1)
			indegree[b] = int(indegree[b]) - 1
	var layer_of := {}
	for node in nodes:
		layer_of[str(node.id)] = int(
			comp_layer[int(comp_of[str(node.id)])])
	return layer_of


## Union of node boxes at positions; empty Rect2 when none.
static func layout_bounds(positions: Dictionary,
		node_size: Vector2 = NODE_SIZE) -> Rect2:
	if not node_size.is_finite():
		node_size = NODE_SIZE
	node_size = node_size.abs()
	var bounds := Rect2()
	var first := true
	for id in positions:
		# Corrupt entries script-errored the Rect2 constructor
		# and aborted the whole bounds; skip what is not a
		# finite position.
		if not (positions[id] is Vector2) \
				or not (positions[id] as Vector2).is_finite():
			continue
		var rect := Rect2(positions[id], node_size)
		bounds = rect if first else bounds.merge(rect)
		first = false
	return bounds


## Id whose box contains a world point (later input wins on
## overlap — layout never overlaps, so this is just a
## deterministic tie-break), "" when none.
static func node_at_point(positions: Dictionary,
		point: Vector2, node_size: Vector2 = NODE_SIZE) -> String:
	if not node_size.is_finite() or not point.is_finite():
		return ""
	node_size = node_size.abs()
	var hit := ""
	for id in positions:
		if positions[id] is Vector2 \
				and Rect2(positions[id], node_size).has_point(point):
			hit = str(id)
	return hit


# ------------------------------------------------------------------ edge geometry

## Where one edge runs, in world space:
## {start, end, control, label_pos, self_loop, points}.
## start/end sit on the box borders, end is the arrow tip;
## lane/lane_count fan parallel edges apart. A self-edge
## (same rect) loops above its box instead.
static func edge_endpoints(from_rect: Rect2, to_rect: Rect2,
		lane: int = 0, lane_count: int = 1,
		lane_step: float = LANE_STEP) -> Dictionary:
	if not is_finite(lane_step):
		lane_step = LANE_STEP
	from_rect = from_rect.abs() if from_rect.position.is_finite() \
		and from_rect.size.is_finite() else Rect2()
	to_rect = to_rect.abs() if to_rect.position.is_finite() \
		and to_rect.size.is_finite() else Rect2()
	# Only the same box is a self-loop: two different rects
	# that happen to share a centre (overlap) drew a loop
	# above one box instead of an edge between them.
	if from_rect.is_equal_approx(to_rect):
		var pts := loop_points(from_rect, lane)
		return {"start": pts[0], "end": pts[pts.size() - 1],
			"control": Vector2(from_rect.get_center().x,
				loop_rect(from_rect, lane).position.y),
			"label_pos": Vector2(from_rect.get_center().x,
				loop_rect(from_rect, lane).position.y
					- from_rect.size.y * 0.08),
			"self_loop": true, "points": pts}
	var a := from_rect.get_center()
	var b := to_rect.get_center()
	var start := rect_border_point(from_rect, b)
	var end := rect_border_point(to_rect, a)
	var dir := (end - start)
	dir = dir.normalized() if dir.length() > 0.001 \
		else Vector2.RIGHT
	# Arrow tip just off the border, in proportion to
	# the box it lands on.
	end -= dir * maxf(to_rect.size.y * 0.04, 1.0)
	var offset := (float(lane)
		- float(maxi(lane_count, 1) - 1) * 0.5) * lane_step
	var perp := Vector2(-dir.y, dir.x)
	var control := (start + end) * 0.5 + perp * offset
	# A gentle bow even for a lone edge when it runs
	# backwards (target layer left of source): keeps it off
	# the straight line the forward edges use.
	if offset == 0.0 and b.x < a.x:
		control += perp * lane_step * 0.75
	return {"start": start, "end": end, "control": control,
		"label_pos": _quad(start, control, end, 0.5),
		"self_loop": false,
		"points": curve_points(start, control, end)}


## Point where the ray from rect centre toward `toward`
## crosses the rect border.
static func rect_border_point(rect: Rect2,
		toward: Vector2) -> Vector2:
	var c := rect.get_center()
	var d := toward - c
	if d.length() < 0.001:
		return Vector2(rect.end.x, c.y)
	var half := rect.size * 0.5
	var tx := half.x / absf(d.x) if absf(d.x) > 0.001 else INF
	var ty := half.y / absf(d.y) if absf(d.y) > 0.001 else INF
	return c + d * minf(tx, ty)


static func curve_points(start: Vector2, control: Vector2,
		end: Vector2, segments: int = 24) -> PackedVector2Array:
	var pts := PackedVector2Array()
	# Capped: an unbounded count allocated/hung on one call.
	var n := clampi(segments, 1, 4096)
	for i in n + 1:
		pts.append(_quad(start, control, end,
			float(i) / float(n)))
	return pts


static func _quad(a: Vector2, c: Vector2, b: Vector2,
		t: float) -> Vector2:
	var u := 1.0 - t
	return a * (u * u) + c * (2.0 * u * t) + b * (t * t)


## Bounds of the loop a self-edge of this lane draws.
static func loop_rect(rect: Rect2, lane: int = 0) -> Rect2:
	rect = rect.abs() if rect.position.is_finite() \
		and rect.size.is_finite() else Rect2()
	# Proportional to the node box: fixed radii stranded
	# the loop inside a large-font node and dwarfed a
	# small one.
	var rx := rect.size.x * 0.22 \
		+ float(maxi(lane, 0)) * rect.size.x * 0.08
	var ry := rect.size.y * 0.78 \
		+ float(maxi(lane, 0)) * rect.size.y * 0.3
	return Rect2(rect.get_center().x - rx,
		rect.position.y - ry, rx * 2.0, ry)


## Sampled self-edge loop: right of the top edge, up and
## over, arrow tip landing back on the top edge.
static func loop_points(rect: Rect2,
		lane: int = 0, segments: int = 28) -> PackedVector2Array:
	var box := loop_rect(rect, lane)
	var cx := rect.get_center().x
	var rx := box.size.x * 0.5
	var ry := box.size.y
	var pts := PackedVector2Array()
	var n := clampi(segments, 1, 4096)
	for i in n + 1:
		var theta := PI * float(i) / float(n)
		pts.append(Vector2(cx + cos(theta) * rx,
			rect.position.y - sin(theta) * ry))
	return pts


## Arrowhead triangle at tip, pointing along dir.
static func arrow_head_points(tip: Vector2, dir: Vector2,
		length: float = 10.0,
		half_width: float = 4.5) -> PackedVector2Array:
	if not tip.is_finite():
		tip = Vector2.ZERO
	if not is_finite(length) or length < 0.0:
		length = 10.0
	if not is_finite(half_width) or half_width < 0.0:
		half_width = 4.5
	var d := dir.normalized() if dir.length() > 0.001 \
		else Vector2.RIGHT
	var perp := Vector2(-d.y, d.x)
	var base := tip - d * length
	return PackedVector2Array([tip,
		base + perp * half_width, base - perp * half_width])


## text shortened with an ellipsis to fit max_width.
static func ellipsize(font: Font, text: String,
		max_width: float, font_size: int) -> String:
	# NaN width slipped past <= 0 and returned a bare ellipsis;
	# font_size <= 0 engine-errored inside the text server.
	if font == null or not is_finite(max_width) \
			or max_width <= 0.0 or font_size <= 0:
		return ""
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT,
			-1, font_size).x <= max_width:
		return text
	# Binary search the longest fitting prefix: removing
	# one char and re-measuring the whole string was
	# O(n^2) — a 20k-char label froze the editor.
	var lo := 0
	var hi := text.length()
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if font.get_string_size(text.left(mid) + "…",
				HORIZONTAL_ALIGNMENT_LEFT, -1,
				font_size).x <= max_width:
			lo = mid
		else:
			hi = mid - 1
	return text.left(lo) + "…"


# ------------------------------------------------------------------ input

var _theme_relayouting := false


func _on_theme_changed() -> void:
	if _theme_relayouting:
		return
	_theme_relayouting = true
	_pal_cache.clear()
	_box_styles.clear()
	# Font/scale changed: re-measure and relayout so
	# boxes still fit their text, then refit.
	if not _nodes.is_empty():
		_relayout()
		# Refit only an untouched view: refitting after
		# the user zoomed into one corner threw their
		# place away on every theme/font change.
		if _view_touched:
			_refresh_hover()
			queue_redraw()
		else:
			fit()
	else:
		_measure_geometry()
		queue_redraw()
	_theme_relayouting = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		_on_theme_changed()
	elif what == NOTIFICATION_RESIZED and _fit_pending:
		fit()
	elif what == NOTIFICATION_MOUSE_EXIT:
		_has_mouse_pos = false
		if _hover_id != "":
			_hover_id = ""
			tooltip_text = ""
			queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP \
				or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				_last_mouse_pos = mb.position
				_has_mouse_pos = true
				# mb.factor is the wheel delta: a trackpad
				# sends many small factors, and a fixed
				# 1.1 per event zoomed in jumps.
				var steps := clampf(mb.factor, 0.05, 3.0) \
					if mb.factor > 0.0 else 1.0
				var factor := pow(1.1, steps) \
					if mb.button_index == MOUSE_BUTTON_WHEEL_UP \
					else pow(1.0 / 1.1, steps)
				set_zoom(zoom * factor, mb.position)
				accept_event()
			return
		if mb.button_index in [MOUSE_BUTTON_LEFT,
				MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT]:
			if mb.pressed:
				if _dragging:
					# A second button mid-drag overwrote
					# the press state: releasing the
					# first button then never ended the
					# drag, and plain hover kept panning.
					accept_event()
					return
				if mb.double_click \
						and mb.button_index \
							== MOUSE_BUTTON_LEFT \
						and node_at(mb.position) == "":
					fit()
					accept_event()
					return
				_last_mouse_pos = mb.position
				_has_mouse_pos = true
				_dragging = true
				_drag_moved = false
				_drag_button = mb.button_index
				_press_pos = mb.position
				_press_pan = pan_offset
				_press_node = node_at(mb.position)
				if is_inside_tree():
					grab_focus()
				accept_event()
			elif _dragging and mb.button_index == _drag_button:
				_dragging = false
				_last_mouse_pos = mb.position
				_has_mouse_pos = true
				mouse_default_cursor_shape = CURSOR_ARROW
				_refresh_hover()
				if not _drag_moved \
						and mb.button_index \
							== MOUSE_BUTTON_LEFT:
					var hit := node_at(mb.position)
					if hit != "" and hit == _press_node:
						select_node(hit, true)
				accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_last_mouse_pos = mm.position
		_has_mouse_pos = true
		if _dragging and not (mm.button_mask
				& (1 << (_drag_button - 1))):
			# Released outside the canvas / focus lost:
			# the release never arrived here, so the
			# drag stuck and hover alone panned the
			# graph. The mask is the truth; end it and
			# let this motion hover normally.
			_dragging = false
			_drag_moved = false
			mouse_default_cursor_shape = CURSOR_ARROW
		if _dragging:
			if mm.position.distance_to(_press_pos) \
					> EditorTheme._scaled(DRAG_THRESHOLD):
				_drag_moved = true
			if _drag_moved:
				pan_offset = _press_pan \
					+ (mm.position - _press_pos)
				_view_touched = true
				mouse_default_cursor_shape = CURSOR_DRAG
			accept_event()
		else:
			_refresh_hover()
	elif event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed:
			return
		# Held arrows / zoom keys repeat like every other
		# navigation key in the addon; dropping echo meant
		# crossing a big graph was one press per 48px.
		# Fit / 100% stay press-only (idempotent anyway).
		if k.echo and k.keycode not in [KEY_LEFT, KEY_RIGHT,
				KEY_UP, KEY_DOWN, KEY_EQUAL, KEY_KP_ADD,
				KEY_MINUS, KEY_KP_SUBTRACT]:
			return
		# Modified chords are not graph keys: Ctrl+F
		# fitted instead of staying a find chord, and
		# Ctrl/Alt zoom keys ate the editor's own. Shift
		# only rides the plus key (Shift+= on many
		# layouts); Shift+F is not fit.
		if k.ctrl_pressed or k.alt_pressed or k.meta_pressed:
			return
		if k.shift_pressed and k.keycode not in \
				[KEY_EQUAL, KEY_KP_ADD, KEY_LEFT, KEY_RIGHT,
					KEY_UP, KEY_DOWN]:
			return
		match k.keycode:
			KEY_F, KEY_0:
				fit()
				accept_event()
			KEY_1:
				set_zoom(1.0)
				accept_event()
			KEY_EQUAL, KEY_KP_ADD:
				set_zoom(zoom * 1.15)
				accept_event()
			KEY_MINUS, KEY_KP_SUBTRACT:
				set_zoom(zoom / 1.15)
				accept_event()
			KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN:
				# Keyboard pan (mouse drag was the only
				# way to move the view); Shift steps
				# further. Arrows move the view, so the
				# content slides the other way.
				var step := EditorTheme._scaled(
					160.0 if k.shift_pressed else 48.0)
				var dir := Vector2(
					1.0 if k.keycode == KEY_RIGHT else
					-1.0 if k.keycode == KEY_LEFT else 0.0,
					1.0 if k.keycode == KEY_DOWN else
					-1.0 if k.keycode == KEY_UP else 0.0)
				pan_by(-dir * step)
				accept_event()


func _tooltip_for(id: String) -> String:
	if id == "":
		return ""
	for node in _nodes:
		if str(node.id) == id:
			var bits: Array = [_bounded_text(str(node.label), 200)]
			if str(node.sub) != "":
				bits.append(_bounded_text(str(node.sub), 200))
			if id != str(node.label):
				var shown_id := _sanitize_display(id, 200)
				if shown_id.strip_edges() == "" \
						or id.length() > 200:
					shown_id = shown_id.strip_edges() \
						+ " (#%06x)" \
						% (id.hash() & 0xffffff)
				bits.append(shown_id.strip_edges())
			return "\n".join(bits)
	var shown := _sanitize_display(id, 200).strip_edges()
	return shown if shown != "" else \
		"(whitespace id) (#%06x)" % (id.hash() & 0xffffff)


# ------------------------------------------------------------------ theme

## True only when the editor UI is actually up and
## EditorInterface's UI getters are safe (same guard as
## datum_editor.gd: under a headless editor script there is no
## EditorNode and get_editor_theme() segfaults).
func _editor_ui_ready() -> bool:
	if _editor_ui_ready_cached:
		return true
	if not Engine.is_editor_hint():
		return false
	if not (Engine.get_main_loop() is SceneTree):
		return false
	if EditorInterface.get_editor_settings() == null:
		return false
	_editor_ui_ready_cached = true
	return true


func _source_theme() -> Theme:
	if _editor_ui_ready():
		return EditorInterface.get_editor_theme()
	return ThemeDB.get_default_theme()


func _src_color(pairs: Array) -> Color:
	var src := _source_theme()
	if src != null:
		for pair in pairs:
			if src.has_color(pair[0], pair[1]):
				return src.get_color(pair[0], pair[1])
	return Color(0, 0, 0, 0)


func _src_stylebox_bg(item: String, type_name: String) -> Color:
	var src := _source_theme()
	if src != null and src.has_stylebox(item, type_name):
		var sb := src.get_stylebox(item, type_name)
		if sb is StyleBoxFlat:
			return (sb as StyleBoxFlat).bg_color
	return Color(0, 0, 0, 0)


## Every colour derived from the source theme (composites of
## theme colours where the theme has no exact entry).
func _pal() -> Dictionary:
	if not _pal_cache.is_empty():
		return _pal_cache
	var base := _src_color([["base_color", "Editor"]])
	if base.a <= 0.0:
		base = Color(_src_stylebox_bg("panel", "Panel"), 1.0)
	var mono := _src_color([["mono_color", "Editor"],
		["font_color", "Label"]])
	var text := _src_color([["font_color", "Editor"],
		["font_color", "Label"]])
	var muted := _src_color([["font_disabled_color", "Editor"],
		["font_disabled_color", "Button"],
		["font_color", "Label"]])
	muted.a = maxf(muted.a, 0.65)
	var accent := _src_color([["accent_color", "Editor"],
		["selection_color", "LineEdit"]])
	if accent.a <= 0.0:
		accent = Color(text, 1.0)
	var warn := _src_color([["warning_color", "Editor"],
		["error_color", "Editor"]])
	if warn.a <= 0.0:
		warn = Color.from_hsv(0.09, maxf(accent.s, 0.65),
			maxf(accent.v, 0.8))
	var node_bg := _src_color(
		[["prop_subsection_stylebox_color", "Editor"]])
	if node_bg.a <= 0.0:
		node_bg = base.blend(Color(mono, 0.08))
	var border := base.blend(Color(mono, 0.35))
	_pal_cache = {
		"bg": base, "node_bg": node_bg,
		"node_hover_bg": base.blend(Color(accent, 0.18)),
		"node_selected_bg": base.blend(Color(accent, 0.30)),
		"border": border, "text": text, "muted": muted,
		"accent": accent, "warn": warn,
		"edge": Color(muted, 0.9),
		"edge_hot": accent,
	}
	return _pal_cache


func _font() -> Font:
	# An explicit theme override on the control wins over the
	# editor theme.
	if has_theme_font_override("font"):
		return get_theme_font("font")
	var src := _source_theme()
	if src != null and src.has_font("font", "Label"):
		return src.get_font("font", "Label")
	return get_theme_default_font()


func _font_size() -> int:
	if has_theme_font_size_override("font_size"):
		# Empty type: the override lives on this control,
		# not on "Label" (asking Label returned its size).
		return maxi(get_theme_font_size("font_size"), 8)
	var src := _source_theme()
	if src != null and src.has_font_size("font_size", "Label"):
		return maxi(src.get_font_size("font_size", "Label"), 8)
	return maxi(get_theme_default_font_size(), 8)


func _box_style(state: String, pal: Dictionary) -> StyleBoxFlat:
	var key := state + "@" + str(snappedf(zoom, 0.05))
	if _box_styles.has(key):
		return _box_styles[key]
	var sb := StyleBoxFlat.new()
	sb.bg_color = pal.node_bg
	sb.border_color = pal.border
	sb.set_border_width_all(maxi(1, int(round(
		EditorTheme._scaled(1.0)))))
	sb.set_corner_radius_all(int(clampf(
		EditorTheme._scaled(6.0) * zoom,
		EditorTheme._scaled(2.0),
		EditorTheme._scaled(10.0))))
	sb.anti_aliasing = true
	match state:
		"hover":
			sb.bg_color = pal.node_hover_bg
			sb.border_color = pal.accent
		"selected":
			sb.bg_color = pal.node_selected_bg
			sb.border_color = pal.accent
			sb.set_border_width_all(maxi(2, int(round(
			EditorTheme._scaled(2.0)))))
		"missing":
			sb.border_color = pal.warn
		"missing_hover", "missing_selected":
			sb.bg_color = pal.node_hover_bg \
				if state == "missing_hover" \
				else pal.node_selected_bg
			sb.border_color = pal.warn
			sb.set_border_width_all(maxi(2, int(round(
			EditorTheme._scaled(2.0)))))
	_box_styles[key] = sb
	return sb


# ------------------------------------------------------------------ draw

func _draw() -> void:
	var pal := _pal()
	draw_rect(Rect2(Vector2.ZERO, size), pal.bg)
	if _nodes.is_empty():
		_draw_empty(pal)
		_draw_focus_ring(pal)
		return
	# Edges under boxes; edges touching the hovered/selected
	# node redrawn hot on top of the plain ones.
	for hot_pass in [false, true]:
		for e in _edges:
			var hot := _hover_id != "" and (
				str(e.from) == _hover_id
				or str(e.to) == _hover_id) or (
				selected_id != "" and (
				str(e.from) == selected_id
				or str(e.to) == selected_id))
			if hot != hot_pass:
				continue
			_draw_edge(e, pal, hot)
	for node in _nodes:
		_draw_node(node, pal)
	# Edge labels last so boxes never cover them.
	for e in _edges:
		_draw_edge_label(e, pal)
	if show_hint:
		var font := _font()
		var hint_size := maxi(int(round(
			float(_font_size()) * 0.85)), 8)
		# F/1/+/- only act while the canvas has focus;
		# the hint names them exactly then, instead of
		# promising F to a keyboard that is elsewhere.
		var hint := ellipsize(font,
			"Drag to pan · Scroll to zoom · F fits · +/- zoom · Click a table" \
				if has_focus() else
			"Drag to pan · Scroll to zoom · Click a table",
			maxf(size.x - EditorTheme._scaled(20.0), 8.0),
			hint_size)
		draw_string(font,
			Vector2(EditorTheme._scaled(10.0),
				size.y - EditorTheme._scaled(10.0)),
			hint,
			HORIZONTAL_ALIGNMENT_LEFT, -1, hint_size,
			Color(pal.muted, 0.75))
	_draw_focus_ring(pal)

## Keyboard focus ring in the live theme accent: without
## it, Tab into the canvas would be invisible and the
## F/zoom keys would read as broken.
func _draw_focus_ring(pal: Dictionary) -> void:
	if not has_focus():
		return
	var w := maxf(EditorTheme._scaled(2.0), 1.0)
	draw_rect(Rect2(Vector2(w * 0.5, w * 0.5),
		size - Vector2(w, w)), pal.accent, false, w)


func _draw_empty(pal: Dictionary) -> void:
	var font := _font()
	var font_size := _font_size()
	var text := ellipsize(font,
		_empty_override if _empty_override != ""
			else empty_text,
		maxf(size.x - EditorTheme._scaled(32.0),
			EditorTheme._scaled(10.0)), font_size)
	var w := font.get_string_size(text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	draw_string(font,
		Vector2((size.x - w) * 0.5,
			size.y * 0.5 + (font.get_ascent(font_size)
				- font.get_descent(font_size)) * 0.5),
		text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size,
		pal.muted)


func _node_screen_rect(id: String) -> Rect2:
	return Rect2(to_screen(_positions[id]),
		_node_size * zoom)


func _edge_geometry(e: Dictionary) -> Dictionary:
	var from_rect := Rect2(_positions[str(e.from)],
		_node_size)
	var to_rect := Rect2(_positions[str(e.to)], _node_size)
	return edge_endpoints(from_rect, to_rect,
		int(e.get("lane", 0)), int(e.get("lane_count", 1)),
		_lane_step)


func _draw_edge(e: Dictionary, pal: Dictionary,
		hot: bool) -> void:
	if not _positions.has(str(e.from)) \
			or not _positions.has(str(e.to)):
		return
	var geo := _edge_geometry(e)
	var pts := PackedVector2Array()
	for p in geo.points:
		pts.append(to_screen(p))
	if pts.size() < 2:
		return
	var color: Color = pal.edge_hot if hot else pal.edge
	draw_polyline(pts, color,
		clampf(EditorTheme._scaled(1.6) * zoom, 1.0,
			EditorTheme._scaled(3.0)), true)
	var tip := pts[pts.size() - 1]
	var dir := tip - pts[pts.size() - 2]
	draw_colored_polygon(arrow_head_points(tip, dir,
		clampf(EditorTheme._scaled(11.0) * zoom,
			EditorTheme._scaled(6.0),
			EditorTheme._scaled(16.0)),
		clampf(EditorTheme._scaled(4.5) * zoom,
			EditorTheme._scaled(2.5),
			EditorTheme._scaled(7.0))), color)


func _draw_edge_label(e: Dictionary, pal: Dictionary) -> void:
	var label := str(e.get("label", ""))
	if label == "" or zoom < 0.35:
		return
	if not _positions.has(str(e.from)) \
			or not _positions.has(str(e.to)):
		return
	var font := _font()
	# No fixed cap: at a large editor font or zoom the
	# label grows with its edge instead of shrinking
	# relative to the boxes it names.
	var font_size := maxi(int(round(
		float(_font_size()) * 0.85 * zoom)), 8)
	var text := ellipsize(font, label,
		maxf(_gap.x - EditorTheme._scaled(8.0), 8.0)
			* zoom, font_size)
	var w := font.get_string_size(text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var at := to_screen(_edge_geometry(e).label_pos)
	var pad := EditorTheme._scaled(4.0) * zoom
	var rect := Rect2(at - Vector2(w * 0.5 + pad,
		font_size * 0.75),
		Vector2(w + pad * 2.0, font_size * 1.35))
	draw_rect(rect, Color(pal.bg, 0.85))
	draw_string(font,
		Vector2(at.x - w * 0.5, at.y
			+ (font.get_ascent(font_size)
				- font.get_descent(font_size)) * 0.5),
		text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size,
		pal.muted)


func _draw_node(node: Dictionary, pal: Dictionary) -> void:
	var id := str(node.id)
	if not _positions.has(id):
		return
	var rect := _node_screen_rect(id)
	if not rect.intersects(Rect2(Vector2.ZERO, size)
			.grow(EditorTheme._scaled(80.0))):
		return
	var state := "normal"
	if bool(node.get("missing", false)):
		state = "missing"
	if id == selected_id:
		state = "missing_selected" \
			if state == "missing" else "selected"
	elif id == _hover_id:
		state = "missing_hover" \
			if state == "missing" else "hover"
	draw_style_box(_box_style(state, pal), rect)
	if zoom < 0.22:
		return
	var font := _font()
	# Same padding the box was measured with, scaled by
	# zoom; baselines from the font's own ascent/height
	# so label and sub sit inside the measured box at
	# any font size (fixed 0.35/1.45 factors and 26/20px
	# caps overflowed large fonts).
	var pad := EditorTheme._scaled(12.0) * zoom
	var inner_w := maxf(rect.size.x - pad * 2.0, 8.0)
	var label_size := maxi(int(round(
		float(_font_size()) * zoom)), 8)
	var sub := str(node.get("sub", ""))
	var show_sub := sub != "" and zoom >= 0.45
	var label := ellipsize(font, str(node.label),
		inner_w, label_size)
	var top := rect.position.y \
		+ EditorTheme._scaled(10.0) * zoom
	var label_y := top + font.get_ascent(label_size) \
		if show_sub else rect.get_center().y \
			+ (font.get_ascent(label_size)
				- font.get_descent(label_size)) * 0.5
	draw_string(font, Vector2(rect.position.x + pad, label_y),
		label, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size,
		pal.warn if bool(node.get("missing", false))
			and id != _hover_id and id != selected_id
			else pal.text)
	if show_sub:
		var sub_size := maxi(int(round(
			float(_sub_font_size()) * zoom)), 8)
		draw_string(font,
			Vector2(rect.position.x + pad,
				top + font.get_height(label_size)
					+ EditorTheme._scaled(2.0) * zoom
					+ font.get_ascent(sub_size)),
			ellipsize(font, sub, inner_w, sub_size),
			HORIZONTAL_ALIGNMENT_LEFT, -1, sub_size,
			pal.muted)
