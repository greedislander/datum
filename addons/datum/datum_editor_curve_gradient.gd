@tool
extends RefCounted
## Curve / gradient cell dialogs: the editable graph and
## gradient strip controls, plus the Edit Curve / Edit
## Gradient dialogs (whole column cell, or a curve/gradient
## nested in a struct field / array element). Static — the
## editor state a helper reads (table, dialog controls, the
## target/apply pair, the working stops, locked) and the
## editor actions it calls back into are passed explicitly
## by datum_editor.gd's same-name wrappers; state that moves
## (the built controls, the target/apply pair, the working
## stops) returns to the wrapper to store, or moves through
## its setter at the same point it moved inline. Apply
## commits through the caller's _set_cell / apply callable
## as one Undo step; native editor theme only, and the
## label/button builders are the caller's.

const EditorTheme := preload("datum_editor_theme.gd")

const EditorText := preload("datum_editor_text.gd")
const EditorDialogChrome := preload("datum_editor_dialog_chrome.gd")

## Editable curve-cell graph: drawn polyline through
## the cell's points, DRAGGABLE point markers (x clamped between
## neighbours so order never flips), double-click empty space
## adds a point. Theme colors only, like CurveGraph. The dialog
## owns the working copy; this control only reports changes.
class CurveCellGraph:
	extends Control
	signal points_changed
	var points: Array = []  # [[x, y], ...] floats, sorted by x
	var selected: int = -1
	var editable: bool = true
	 # the cell's easing; the drawn line bends through it
	# (exactly the core evaluator), markers stay on the points.
	var easing: String = "linear"
	var _dragging: bool = false
	var _bounds := Rect2(0, 0, 1, 1)

	func _init() -> void:
		custom_minimum_size = Vector2(EditorTheme._scaled(540), EditorTheme._scaled(260))
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_ALL
		# Tab focus was invisible (Delete acted on a
		# selection nothing showed as focused); the ring
		# in _draw needs a redraw when focus moves.
		focus_entered.connect(queue_redraw)
		focus_exited.connect(queue_redraw)

	func set_points(p: Array) -> void:
		points = []
		for pt in p:
			if pt is Array and (pt as Array).size() >= 2 \
					and (pt[0] is int or pt[0] is float) \
					and (pt[1] is int or pt[1] is float) \
					and is_finite(float(pt[0])) \
					and is_finite(float(pt[1])):
				points.append([float(pt[0]), float(pt[1])])
		points.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
		selected = clampi(selected, -1, points.size() - 1)
		_measure()
		queue_redraw()

	func get_points() -> Array:
		var out: Array = []
		for pt in points:
			out.append([float(pt[0]), float(pt[1])])
		return out

	func _measure() -> void:
		if points.is_empty():
			_bounds = Rect2(0, 0, 1, 1)
			return
		var x0 := INF
		var x1 := -INF
		var y0 := INF
		var y1 := -INF
		for pt in points:
			x0 = minf(x0, float(pt[0])); x1 = maxf(x1, float(pt[0]))
			y0 = minf(y0, float(pt[1])); y1 = maxf(y1, float(pt[1]))
		var pad_x := maxf((x1 - x0) * 0.08, 0.05)
		var pad_y := maxf((y1 - y0) * 0.12, 0.05)
		_bounds = Rect2(x0 - pad_x, y0 - pad_y,
			(x1 - x0) + pad_x * 2.0, (y1 - y0) + pad_y * 2.0)

	func plot_rect() -> Rect2:
		var w := maxf(size.x, custom_minimum_size.x)
		var h := maxf(size.y, custom_minimum_size.y)
		return Rect2(EditorTheme._scaled(52.0),
			EditorTheme._scaled(14.0),
			maxf(w - EditorTheme._scaled(72.0),
				EditorTheme._scaled(10.0)),
			maxf(h - EditorTheme._scaled(46.0),
				EditorTheme._scaled(10.0)))

	func to_plot(x: float, y: float) -> Vector2:
		var r := plot_rect()
		return Vector2(
			r.position.x + (x - _bounds.position.x) / _bounds.size.x * r.size.x,
			r.position.y + (1.0 - (y - _bounds.position.y) / _bounds.size.y) * r.size.y)

	func from_plot(pos: Vector2) -> Vector2:
		var r := plot_rect()
		return Vector2(
			_bounds.position.x + (pos.x - r.position.x) / r.size.x * _bounds.size.x,
			_bounds.position.y + (1.0 - (pos.y - r.position.y) / r.size.y) * _bounds.size.y)

	func point_plot_pos(i: int) -> Vector2:
		return to_plot(float(points[i][0]), float(points[i][1]))

	func set_easing(name: String) -> void:
		var canonical := DatumTable.curve_easing_name(name)
		easing = canonical if canonical != "" else "linear"
		queue_redraw()

	## The eased line in plot pixels: each segment sampled
	## through the core evaluator, so ease_out/smoothstep/
	## catmull_rom preview exactly what sampling the cell reads.
	## Linear (and a single point) is just the points.
	func preview_plot_points() -> PackedVector2Array:
		var out := PackedVector2Array()
		if points.size() < 2 or easing == "linear":
			for i in points.size():
				out.append(point_plot_pos(i))
			return out
		var dicts: Array = []
		for pt in points:
			dicts.append({"key": float(pt[0]),
				"value": float(pt[1])})
		const STEPS := 16
		for i in points.size() - 1:
			var x0 := float(points[i][0])
			var x1 := float(points[i + 1][0])
			for step in STEPS:
				var x := x0 + (x1 - x0) * float(step) / STEPS
				var res := DatumTable._curve_evaluate(
					dicts, true, x, easing)
				out.append(to_plot(x, float(res.value)))
		out.append(point_plot_pos(points.size() - 1))
		return out

	## The drag itself (gui_input and tests share it): x stays
	## between the neighbours, y is free (bounds re-measure on
	## release, so dragging past the top grows the graph then).
	func drag_point_to(i: int, plot_pos: Vector2) -> void:
		if not editable or i < 0 or i >= points.size():
			return
		var data := from_plot(plot_pos)
		var lo := float(points[i - 1][0]) if i > 0 else -INF
		var hi := float(points[i + 1][0]) \
			if i < points.size() - 1 else INF
		points[i] = [clampf(data.x, lo, hi), data.y]
		selected = i
		queue_redraw()
		points_changed.emit()

	func add_point_at(plot_pos: Vector2) -> int:
		if not editable:
			return -1
		var data := from_plot(plot_pos)
		var at := points.size()
		for i in points.size():
			if data.x < float(points[i][0]):
				at = i
				break
		points.insert(at, [data.x, data.y])
		selected = at
		_measure()
		queue_redraw()
		points_changed.emit()
		return at

	## Add at the middle of the widest x gap (the dialog button;
	## double-click adds exactly where clicked).
	func add_point() -> int:
		if points.is_empty():
			return add_point_at(to_plot(0.0, 0.0))
		if points.size() == 1:
			var p: Array = points[0]
			return add_point_at(to_plot(float(p[0]) + 1.0, float(p[1])))
		var best := 0
		var best_gap := -1.0
		for i in points.size() - 1:
			var gap := float(points[i + 1][0]) - float(points[i][0])
			if gap > best_gap:
				best_gap = gap
				best = i
		var mid := Vector2(
			(float(points[best][0]) + float(points[best + 1][0])) * 0.5,
			(float(points[best][1]) + float(points[best + 1][1])) * 0.5)
		return add_point_at(to_plot(mid.x, mid.y))

	func remove_point(i: int) -> bool:
		if not editable or i < 0 or i >= points.size():
			return false
		points.remove_at(i)
		selected = clampi(selected, -1, points.size() - 1)
		_measure()
		queue_redraw()
		points_changed.emit()
		return true

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index != MOUSE_BUTTON_LEFT:
				return
			if mb.pressed:
				grab_focus()
				var hit := -1
				var hit_dist := EditorTheme._scaled(14.0)
				for i in points.size():
					var d := point_plot_pos(i).distance_to(mb.position)
					if d < hit_dist:
						hit_dist = d
						hit = i
				if hit >= 0:
					selected = hit
					_dragging = editable
					queue_redraw()
					points_changed.emit()
					accept_event()
				elif mb.double_click and editable:
					add_point_at(mb.position)
					accept_event()
			elif _dragging:
				_dragging = false
				_measure()
				queue_redraw()
				points_changed.emit()
				accept_event()
		elif event is InputEventMouseMotion and _dragging \
				and selected >= 0:
			drag_point_to(selected,
				(event as InputEventMouseMotion).position)
			accept_event()
		elif event is InputEventKey and editable \
				and (event as InputEventKey).pressed \
				and not (event as InputEventKey).ctrl_pressed \
				and not (event as InputEventKey).alt_pressed \
				and not (event as InputEventKey).shift_pressed \
				and not (event as InputEventKey).meta_pressed \
				and (event as InputEventKey).keycode in \
					[KEY_DELETE, KEY_BACKSPACE] and selected >= 0:
			remove_point(selected)
			accept_event()

	## Axis-label text (glanceable, 4 decimals). Editable
	## fields use _field_num instead: they commit on
	## focus-exit, so this rounding rewrote the stored value
	## (0.123456789 -> 0.1235, 0.00001 -> 0) when the user
	## merely tabbed through the dialog.
	static func _num(v: float) -> String:
		if not is_finite(v):
			return str(v)
		if v == floor(v) and absf(v) < 1e15:
			return str(int(v))
		var s := String.num(v, 4)
		while s.ends_with("0"):
			s = s.left(s.length() - 1)
		return s.trim_suffix(".")

	## Editable-field text: exact round-trip through
	## DatumTable._parse_float_text (the commit parser), so an
	## untouched field commits the value it already held.
	static func _field_num(v: float) -> String:
		if not is_finite(v):
			return str(v)
		if v == 0.0:
			return "-0" if 1.0 / v < 0.0 else "0"
		if v == floor(v) and absf(v) < 1e15:
			return str(int(v))
		return DatumTable._float_text(v)

	func _notification(what: int) -> void:
		if what in [NOTIFICATION_RESIZED, NOTIFICATION_THEME_CHANGED]:
			queue_redraw()

	func _draw() -> void:
		var fg := get_theme_color("font_color", "Label")
		var accent := get_theme_color("accent_color", "Editor") \
			if has_theme_color("accent_color", "Editor") else fg
		var marker := get_theme_color("warning_color", "Editor") \
			if has_theme_color("warning_color", "Editor") \
			else Color.from_hsv(0.08, maxf(accent.s, 0.7),
				maxf(accent.v, 0.85))
		draw_rect(Rect2(Vector2.ZERO, size), Color(fg, 0.05))
		draw_rect(Rect2(Vector2.ZERO, size), Color(fg, 0.28), false, 1.0)
		var r := plot_rect()
		for i in 5:
			var gy := r.position.y + r.size.y * float(i) / 4.0
			var gx := r.position.x + r.size.x * float(i) / 4.0
			draw_line(Vector2(r.position.x, gy),
				Vector2(r.position.x + r.size.x, gy), Color(fg, 0.14), 1.0)
			draw_line(Vector2(gx, r.position.y),
				Vector2(gx, r.position.y + r.size.y), Color(fg, 0.14), 1.0)
		draw_rect(r, Color(fg, 0.4), false, 1.0)
		var line := preview_plot_points()
		if line.size() >= 2:
			draw_polyline(line, accent, 2.0, true)
		for i in points.size():
			var pos := point_plot_pos(i)
			var radius := EditorTheme._scaled(
				7.0 if i == selected else 5.0)
			draw_circle(pos, radius, marker)
			draw_arc(pos, radius, 0.0, TAU, 24,
				Color(fg, 0.9 if i == selected else 0.7),
				1.6 if i == selected else 1.2, true)
		_draw_focus_ring(accent)
		var font := get_theme_default_font()
		if font == null:
			return
		var fs := maxi(11, get_theme_default_font_size() - 3)
		var label_col := Color(fg, 0.85)
		for pair in [[_bounds.position.y + _bounds.size.y, r.position.y],
				[_bounds.position.y, r.position.y + r.size.y]]:
			var text := _num(float(pair[0]))
			var tw := font.get_string_size(text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string(font, Vector2(r.position.x - tw - EditorTheme._scaled(6.0),
				float(pair[1]) + fs * 0.35), text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, fs, label_col)
		var bottom := r.position.y + r.size.y + fs \
			+ EditorTheme._scaled(6.0)
		draw_string(font, Vector2(r.position.x, bottom),
			_num(_bounds.position.x), HORIZONTAL_ALIGNMENT_LEFT,
			-1, fs, label_col)
		var x1_text := _num(_bounds.position.x + _bounds.size.x)
		var x1_w := font.get_string_size(x1_text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, Vector2(r.position.x + r.size.x - x1_w, bottom),
			x1_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, label_col)
		if points.is_empty():
			var msg := "(no points — Add point, or double-click)"
			var mw := font.get_string_size(msg,
				HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string(font, Vector2(maxf((size.x - mw) * 0.5,
				EditorTheme._scaled(8.0)),
				size.y * 0.5), msg, HORIZONTAL_ALIGNMENT_LEFT,
				-1, fs, Color(fg, 0.75))

	## Keyboard focus ring in the live theme accent, like the
	## Relationship Graph canvas: without it Tab into the graph
	## would be invisible and Delete would read as broken.
	func _draw_focus_ring(accent: Color) -> void:
		if not has_focus():
			return
		var w := maxf(EditorTheme._scaled(2.0), 1.0)
		draw_rect(Rect2(Vector2(w * 0.5, w * 0.5),
			size - Vector2(w, w)), accent, false, w)

## Gradient preview strip: the stops lerped across
## the width; the only colors drawn are the cell's own stops.
## In the gradient dialog the strip is editable — drag
## a stop handle along it (clamped 0..1, never past its
## neighbours, so order holds), double-click empty strip adds a
## stop in the blended color there, right-click a handle (or
## Delete on the selected one) removes it. The dialog owns the
## working copy; stops_changed(rebuild_rows) reports edits —
## drag motion passes false so the rows update in place.
class GradientStrip:
	extends Control
	signal stops_changed(rebuild_rows: bool)
	var stops: Array = []  # [[offset float, Color], ...] sorted
	var selected: int = -1
	var _dragging: bool = false
	var editable: bool = false:
		set(v):
			editable = v
			mouse_filter = Control.MOUSE_FILTER_STOP if v \
				else Control.MOUSE_FILTER_IGNORE
			focus_mode = Control.FOCUS_ALL if v \
				else Control.FOCUS_NONE
			if not v:
				_dragging = false
			queue_redraw()

	func _init() -> void:
		custom_minimum_size = Vector2(EditorTheme._scaled(320), EditorTheme._scaled(28))
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Same invisible-Tab-focus trap as the curve graph:
		# Delete removed the selected stop with nothing
		# showing the strip held the keyboard.
		focus_entered.connect(queue_redraw)
		focus_exited.connect(queue_redraw)

	func set_stops(p: Array) -> void:
		stops = []
		for s in p:
			if s is Array and (s as Array).size() >= 2 \
					and (s[0] is int or s[0] is float) \
					and s[1] is Color:
				stops.append([clampf(float(s[0]), 0.0, 1.0), s[1]])
		stops.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
		selected = clampi(selected, -1, stops.size() - 1)
		queue_redraw()

	func get_stops() -> Array:
		var out: Array = []
		for s in stops:
			out.append([float(s[0]), s[1]])
		return out

	func color_at(offset: float) -> Color:
		if stops.is_empty():
			return Color(0, 0, 0, 0)
		if offset <= float(stops[0][0]):
			return stops[0][1]
		for i in stops.size() - 1:
			var a: Array = stops[i]
			var b: Array = stops[i + 1]
			if offset <= float(b[0]):
				var span := float(b[0]) - float(a[0])
				var t := 0.0 if span <= 0.0 \
					else (offset - float(a[0])) / span
				return (a[1] as Color).lerp(b[1], t)
		return stops[stops.size() - 1][1]

	## Strip x pixel for a stop / offset for an x pixel. The
	## strip maps 0..1 across its full width (handles at the
	## ends sit half-clipped on the edge, like Godot's own).
	func stop_x(i: int) -> float:
		return float(stops[i][0]) * size.x

	func offset_at_x(x: float) -> float:
		return clampf(x / maxf(size.x, 1.0), 0.0, 1.0)

	## Nearest handle within grab range of x, else -1.
	func handle_at(x: float) -> int:
		var hit := -1
		var hit_dist := EditorTheme._scaled(11.0)
		for i in stops.size():
			var d := absf(stop_x(i) - x)
			if d < hit_dist:
				hit_dist = d
				hit = i
		return hit

	## The drag itself (gui_input and tests share it): offset
	## clamps to 0..1 and between the neighbours, so a stop can
	## touch but never cross the next one.
	func drag_stop_to(i: int, x: float) -> void:
		if not editable or i < 0 or i >= stops.size():
			return
		var lo := float(stops[i - 1][0]) if i > 0 else 0.0
		var hi := float(stops[i + 1][0]) \
			if i < stops.size() - 1 else 1.0
		stops[i][0] = clampf(offset_at_x(x), lo, hi)
		selected = i
		queue_redraw()
		stops_changed.emit(false)

	## Add a stop at x in the color the blend already shows
	## there (the gradient does not change until it is dragged
	## or recolored). Returns its index, -1 when refused.
	func add_stop_at(x: float) -> int:
		if not editable:
			return -1
		var offset := offset_at_x(x)
		var col := color_at(offset)
		if stops.is_empty():
			col = Color.BLACK
		var at := stops.size()
		for i in stops.size():
			if offset < float(stops[i][0]):
				at = i
				break
		stops.insert(at, [offset, col])
		selected = at
		queue_redraw()
		stops_changed.emit(true)
		return at

	func remove_stop(i: int) -> bool:
		if not editable or i < 0 or i >= stops.size():
			return false
		stops.remove_at(i)
		selected = clampi(selected, -1, stops.size() - 1)
		queue_redraw()
		stops_changed.emit(true)
		return true

	func _gui_input(event: InputEvent) -> void:
		if not editable:
			return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_RIGHT \
					and mb.pressed:
				var hit := handle_at(mb.position.x)
				if hit >= 0 and remove_stop(hit):
					accept_event()
				return
			if mb.button_index != MOUSE_BUTTON_LEFT:
				return
			if mb.pressed:
				grab_focus()
				var hit := handle_at(mb.position.x)
				if hit >= 0:
					selected = hit
					_dragging = true
					queue_redraw()
					stops_changed.emit(false)
					accept_event()
				elif mb.double_click:
					add_stop_at(mb.position.x)
					accept_event()
			elif _dragging:
				_dragging = false
				stops_changed.emit(true)
				accept_event()
		elif event is InputEventMouseMotion and _dragging \
				and selected >= 0:
			drag_stop_to(selected,
				(event as InputEventMouseMotion).position.x)
			accept_event()
		elif event is InputEventKey \
				and (event as InputEventKey).pressed \
				and not (event as InputEventKey).ctrl_pressed \
				and not (event as InputEventKey).alt_pressed \
				and not (event as InputEventKey).shift_pressed \
				and not (event as InputEventKey).meta_pressed \
				and (event as InputEventKey).keycode in \
					[KEY_DELETE, KEY_BACKSPACE] and selected >= 0:
			remove_stop(selected)
			accept_event()

	func _notification(what: int) -> void:
		if what in [NOTIFICATION_RESIZED, NOTIFICATION_THEME_CHANGED]:
			queue_redraw()

	func _draw() -> void:
		var fg := get_theme_color("font_color", "Label")
		if stops.is_empty():
			draw_rect(Rect2(Vector2.ZERO, size), Color(fg, 0.08))
		else:
			var slices := 64
			var w := size.x / float(slices)
			for i in slices:
				draw_rect(Rect2(w * float(i), 0, w + 1.0, size.y),
					color_at((float(i) + 0.5) / float(slices)))
		draw_rect(Rect2(Vector2.ZERO, size), Color(fg, 0.4), false, 1.0)
		if not editable:
			return
		# Stop handles: a stem through the strip with a knob at
		# the bottom, in the stop's own color ringed by the theme
		# foreground (accent + bigger on the selected stop).
		var accent := get_theme_color("accent_color", "Editor") \
			if has_theme_color("accent_color", "Editor") else fg
		for i in stops.size():
			var x := stop_x(i)
			var is_sel := i == selected
			var ring := accent if is_sel else Color(fg, 0.85)
			draw_line(Vector2(x, 0), Vector2(x, size.y), ring,
				2.0 if is_sel else 1.0)
			var knob := Vector2(clampf(x, 6.0, size.x - 6.0),
				size.y - 6.0)
			var radius := EditorTheme._scaled(
				6.0 if is_sel else 5.0)
			draw_circle(knob, radius, stops[i][1])
			draw_arc(knob, radius, 0.0, TAU, 24, ring,
				1.8 if is_sel else 1.2, true)
		_draw_focus_ring(accent)

	## Keyboard focus ring in the live theme accent (see
	## CurveCellGraph): Tab into the strip was invisible.
	func _draw_focus_ring(accent: Color) -> void:
		if not has_focus():
			return
		var w := maxf(EditorTheme._scaled(2.0), 1.0)
		draw_rect(Rect2(Vector2(w * 0.5, w * 0.5),
			size - Vector2(w, w)), accent, false, w)


## The stored easing text as-is ("" when absent), for the
## unknown-name case in the curve dialog.
static func _curve_easing_raw(value: Variant) -> String:
	if value is Dictionary \
			and (value as Dictionary).has("easing"):
		return str((value as Dictionary)["easing"])
	return ""

# --- Curve cell dialog (draggable graph + numeric fallback) ---

static func _build_curve_cell_dialog(host: Control,
		dialog_help: Callable, muted_label: Callable,
		btn: Callable, error_label: Callable,
		sync_rows: Callable, fail: Callable,
		apply_cb: Callable) -> Array:
	var curve_cell_dialog := AcceptDialog.new()
	curve_cell_dialog.title = "Edit Curve"
	curve_cell_dialog.dialog_hide_on_ok = false
	curve_cell_dialog.ok_button_text = "Apply Curve"
	var curve_cell_apply_btn := curve_cell_dialog.get_ok_button()
	var v := VBoxContainer.new()
	curve_cell_dialog.add_child(v)
	dialog_help.call(curve_cell_dialog,
		"Drag points, or type x/y. Apply is one Undo.")
	var easing_row := HBoxContainer.new()
	easing_row.add_theme_constant_override("separation", EditorTheme._scaled_int(6.0))
	var easing_label := muted_label.call("Easing")
	easing_label.custom_minimum_size.x = EditorTheme._scaled(70)
	easing_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	easing_row.add_child(easing_label)
	var curve_cell_graph := CurveCellGraph.new()
	curve_cell_graph.tooltip_text = "Drag a point to move it (it cannot cross its neighbours). Double-click empty space adds a point there; Delete removes the selected point."
	var curve_cell_easing_pick := OptionButton.new()
	curve_cell_easing_pick.tooltip_text = "How the value bends between points: linear is straight, step holds until the next point, ease_out front-loads the gain, smoothstep eases both ends, catmull_rom splines through the neighbouring points (can overshoot). Stored in the cell; sampling reads it."
	for easing in DatumTable.CURVE_EASINGS:
		curve_cell_easing_pick.add_item(easing)
	curve_cell_easing_pick.item_selected.connect(func(_i):
		curve_cell_graph.set_easing(
			curve_cell_easing_pick.get_item_text(
				curve_cell_easing_pick.selected)))
	easing_row.add_child(curve_cell_easing_pick)
	v.add_child(easing_row)
	curve_cell_graph.points_changed.connect(
		func(): sync_rows.call(false))
	v.add_child(curve_cell_graph)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(EditorTheme._scaled(560), EditorTheme._scaled(132))
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true  # Tab through point rows stays visible
	v.add_child(scroll)
	var curve_cell_rows := VBoxContainer.new()
	curve_cell_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(curve_cell_rows)
	var curve_cell_msg: Label = error_label.call()
	v.add_child(curve_cell_msg)
	var btns := HBoxContainer.new()
	v.add_child(btns)
	btns.add_child(btn.call("Add point", func():
		if curve_cell_graph.add_point() >= 0:
			sync_rows.call(true)
		else:
			# Locked graph: the click must name the refusal on
			# screen, not do nothing silently.
			fail.call("Workspace is locked — unlock to edit this curve."),
		"Add a point in the widest gap (double-clicking the graph adds one there)"))
	btns.add_child(btn.call("Remove selected point", func():
		if not curve_cell_graph.editable:
			# Locked: "select a point first" was false with
			# a point already selected — name the lock,
			# like Add point does.
			fail.call("Workspace is locked — unlock to edit this curve.")
		elif curve_cell_graph.remove_point(curve_cell_graph.selected):
			sync_rows.call(true)
		else:
			fail.call("Select a point on the graph first."),
		"Remove the point selected on the graph (Delete does the same while the graph is focused)"))
	curve_cell_dialog.confirmed.connect(apply_cb)
	host.add_child(curve_cell_dialog)
	return [curve_cell_dialog, curve_cell_graph,
		curve_cell_rows, curve_cell_msg,
		curve_cell_apply_btn, curve_cell_easing_pick]

static func _curve_cell_fail(msg_label: Label,
		dialog: AcceptDialog, msg: String) -> void:
	msg_label.text = "⚠ " + msg
	msg_label.visible = true
	if dialog.visible:
		dialog.reset_size()

static func _open_curve_cell_dialog(table: DatumTable,
		rid: String, cn: String,
		commit_focused: Callable,
		show: Callable) -> Array:
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return []
	var c := table.get_column(cn)
	if c.is_empty():
		return []
	show.call("Edit Curve — %s.%s" % [rid, cn],
		table._raw_cell(rid, c))
	return [[rid, cn], Callable()]

## Curve nested in a struct field / array element: same
## dialog, Apply hands {points, easing} to apply_cb (which
## commits the whole root cell, one Undo step).
static func _open_curve_value_dialog(title: String,
		value: Variant, apply_cb: Callable,
		commit_focused: Callable, show: Callable) -> Array:
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return []
	show.call("Edit Curve — " + title, value)
	return [[], apply_cb]

## Add/Remove buttons in a view-only (locked) dialog grey
## like Apply and the fields; the lock note already names
## the reason, so a live button that only refuses is noise.
static func _sync_dialog_edit_buttons(dialog: AcceptDialog,
		locked: bool, texts: Array) -> void:
	var stack: Array = [dialog]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Button and (n as Button).text in texts:
			(n as Button).disabled = locked
		for kid in n.get_children():
			stack.append(kid)

static func _show_curve_cell_dialog(title: String,
		value: Variant, dialog: AcceptDialog, graph: CurveCellGraph,
		easing_pick: OptionButton, apply_btn: Button,
		msg_label: Label, locked: bool,
		sync_rows: Callable) -> void:
	dialog.title = title
	graph.editable = not locked
	graph.selected = -1
	graph.set_points(EditorText._curve_points_of(value))
	# Easing picker: the stored name preselected. An unknown
	# stored name stays as its own item (preview falls back to
	# linear) so Apply cannot silently rewrite it — picking a
	# known easing is the fix, and the core refusal names it
	# if it is applied as-is.
	var canonical := EditorText._curve_easing_of(value)
	var raw := _curve_easing_raw(value)
	easing_pick.clear()
	for easing in DatumTable.CURVE_EASINGS:
		easing_pick.add_item(easing)
	if canonical == "" and raw != "":
		easing_pick.add_item(raw)
		easing_pick.select(
			easing_pick.item_count - 1)
		graph.set_easing("linear")
	else:
		easing_pick.select(maxi(0,
			DatumTable.CURVE_EASINGS.find(canonical)))
		graph.set_easing(canonical)
	easing_pick.disabled = locked
	# A stored value the dialog cannot show whole (unknown
	# keys, a point that is not an [x, y] pair): Apply would
	# delete the unseen part, so it stays off until the cell
	# is fixed where the whole value is visible (Validate
	# names it). Duplicate x / unknown easing stay applyable
	# — the dialog shows those and can repair them.
	var lossy := EditorText._curve_dialog_lossy(value)
	apply_btn.disabled = locked or lossy
	_sync_dialog_edit_buttons(dialog, locked,
		["Add point", "Remove selected point"])
	var notes: Array = []
	if locked:
		notes.append("🔒 Workspace is locked — viewing only. Unlock to edit this curve.")
	if lossy:
		notes.append("⚠ The stored curve holds parts this dialog cannot show, so Apply is off — applying would delete them unseen. Fix the cell first (Validate names the problem).")
	if canonical == "" and raw != "":
		notes.append("⚠ Stored easing '%s' is not a known easing (preview is linear). Pick one above, or Apply will be refused." % raw)
	msg_label.visible = not notes.is_empty()
	msg_label.text = "\n".join(notes)
	sync_rows.call(true)
	dialog.reset_size()  # refit on open: retained size left dead space
	dialog.popup_centered()
	# Land on the easing pick, not Apply: Enter there would otherwise
	# apply-and-close before any editing happened.
	if easing_pick and not easing_pick.disabled:
		easing_pick.grab_focus.call_deferred()
	elif graph:
		graph.grab_focus.call_deferred()

static func _sync_curve_cell_rows(rebuild: bool,
		rows: VBoxContainer, graph: CurveCellGraph,
		msg_label: Label, locked: bool,
		muted_label: Callable, icon_btn: Callable,
		fail: Callable, sync_rows: Callable) -> void:
	if not rows or rows.get_meta("datum_rows_syncing", false):
		return
	var pts := graph.get_points()
	if not rebuild and rows.get_child_count() == pts.size():
		for i in pts.size():
			var row := rows.get_child(i)
			var x_edit := row.get_child(1) as LineEdit
			var y_edit := row.get_child(2) as LineEdit
			if not x_edit.has_focus():
				x_edit.text = CurveCellGraph._field_num(float(pts[i][0]))
			if not y_edit.has_focus():
				y_edit.text = CurveCellGraph._field_num(float(pts[i][1]))
		return
	# Removing the focused point field fires its
	# focus_exited commit, which syncs again mid-rebuild
	# (engine "busy adding/removing children" errors and
	# half-built rows). The guard makes that nested sync
	# a no-op; the outer rebuild already shows the truth.
	rows.set_meta("datum_rows_syncing", true)
	for child in rows.get_children():
		rows.remove_child(child)
		child.queue_free()
	for i in pts.size():
		var idx := i
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", EditorTheme._scaled_int(4.0))
		var label := muted_label.call("Point %d" % (idx + 1))
		label.custom_minimum_size.x = EditorTheme._scaled(70)
		row.add_child(label)
		for axis in 2:
			var edit := LineEdit.new()
			edit.text = CurveCellGraph._field_num(float(pts[idx][axis]))
			edit.custom_minimum_size.x = EditorTheme._scaled(110)
			edit.placeholder_text = "x" if axis == 0 else "y"
			edit.editable = not locked
			var commit := func():
				# Focus leaving because the dialog closed is
				# a cancel, not a commit; rebuilding rows
				# under a hiding dialog errored in the engine.
				if not rows.is_visible_in_tree() \
						or rows.get_meta("datum_rows_syncing", false):
					return
				var parsed := DatumTable._parse_float_text(
					edit.text.strip_edges())
				if not parsed.ok:
					fail.call("Point %d %s must be a finite number: %s" % [
						idx + 1, "x" if axis == 0 else "y", edit.text])
					sync_rows.call(true)
					return
				msg_label.visible = msg_label.text.contains("Apply is off")
				var cur := graph.get_points()
				if idx < cur.size():
					cur[idx][axis] = float(parsed.value)
					graph.set_points(cur)
					sync_rows.call(true)
			edit.text_submitted.connect(func(_t): commit.call())
			edit.focus_exited.connect(commit)
			row.add_child(edit)
		var del := icon_btn.call(["Remove", "GuiClose"], "×",
			"Remove point %d" % (idx + 1))
		del.custom_minimum_size = Vector2(EditorTheme._scaled(26), EditorTheme._scaled(26))
		del.focus_mode = Control.FOCUS_NONE
		del.disabled = locked
		del.pressed.connect(func():
			if graph.remove_point(idx):
				sync_rows.call(true))
		row.add_child(del)
		rows.add_child(row)
	# Scroll height follows the point count: a fixed 132
	# was dead space under a two-point curve.
	var scroll := rows.get_parent() as ScrollContainer
	if scroll:
		scroll.custom_minimum_size.y = \
			EditorTheme._rows_height(rows, 132.0)
	rows.set_meta("datum_rows_syncing", false)

## The refusal _set_cell just put in the status bar, for the
## modal dialog that covers it — guessing "(duplicate x?)"
## misnamed required-empty and row-gone refusals.
static func _refusal_text(status: Label,
		fallback: String) -> String:
	if status and status.text.begins_with("⚠"):
		return status.text.trim_prefix("⚠ ")
	return fallback

static func _apply_curve_cell(target: Array,
		apply_cb: Callable, graph: CurveCellGraph,
		easing_pick: OptionButton, dialog: AcceptDialog,
		locked_refuse: Callable, fail: Callable,
		refusal: Callable, set_cell: Callable,
		queue_focus: Callable, focus_col_for: Callable,
		refresh_cb: Callable, say: Callable) -> void:
	if target.size() < 2 \
			and not apply_cb.is_valid():
		return
	if locked_refuse.call("editing the curve"):
		return
	# Empty points is a legal cleared cell in the core.
	var pts := graph.get_points()
	var easing := easing_pick.get_item_text(
		easing_pick.selected) \
		if easing_pick \
		and easing_pick.selected >= 0 else "linear"
	var new_value := {"points": pts, "easing": easing}
	if apply_cb.is_valid():
		if not bool(apply_cb.call(new_value)):
			fail.call(refusal.call("The core refused this curve — fix the points, Apply again."))
			return
		EditorDialogChrome._animate_dialog_out(dialog)
		refresh_cb.call()
		say.call("Curve updated (%d %s, easing %s, one Undo reverts)." % [pts.size(), EditorText.plural(pts.size(), "point", "points"), easing])
		return
	var rid := str(target[0])
	var cn := str(target[1])
	if not set_cell.call(rid, cn, new_value):
		fail.call(refusal.call("The core refused this curve — fix the points, Apply again."))
	else:
		EditorDialogChrome._animate_dialog_out(dialog)
		queue_focus.call(rid, focus_col_for.call(cn), true)
		refresh_cb.call()
		say.call("%s.%s curve updated (%d %s, easing %s, one Undo reverts)." % [
			rid, cn, pts.size(),
			EditorText.plural(pts.size(), "point", "points"), easing])

# --- Gradient cell dialog (stops + pickers + preview) ---

static func _build_gradient_cell_dialog(host: Control,
		dialog_help: Callable, error_label: Callable,
		btn: Callable, strip_changed: Callable,
		add_stop: Callable, apply_cb: Callable) -> Array:
	var gradient_cell_dialog := AcceptDialog.new()
	gradient_cell_dialog.title = "Edit Gradient"
	gradient_cell_dialog.dialog_hide_on_ok = false
	gradient_cell_dialog.ok_button_text = "Apply Gradient"
	var gradient_cell_apply_btn := gradient_cell_dialog.get_ok_button()
	var v := VBoxContainer.new()
	gradient_cell_dialog.add_child(v)
	dialog_help.call(gradient_cell_dialog,
		"Drag stops, or type offsets. Apply is one Undo.")
	var gradient_cell_strip := GradientStrip.new()
	gradient_cell_strip.custom_minimum_size = Vector2(EditorTheme._scaled(520), EditorTheme._scaled(34))
	gradient_cell_strip.tooltip_text = "Drag a stop to move it (it cannot cross its neighbours). Double-click adds a stop in the blended color; right-click a handle, or Delete on the selected stop, removes it."
	gradient_cell_strip.stops_changed.connect(
		strip_changed)
	v.add_child(gradient_cell_strip)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(EditorTheme._scaled(520), EditorTheme._scaled(150))
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true  # Tab through stop rows stays visible
	v.add_child(scroll)
	var gradient_cell_rows := VBoxContainer.new()
	gradient_cell_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(gradient_cell_rows)
	var gradient_cell_msg: Label = error_label.call()
	v.add_child(gradient_cell_msg)
	var btns := HBoxContainer.new()
	v.add_child(btns)
	btns.add_child(btn.call("Add stop", add_stop,
		"Add a color stop in the widest gap"))
	gradient_cell_dialog.confirmed.connect(apply_cb)
	host.add_child(gradient_cell_dialog)
	return [gradient_cell_dialog, gradient_cell_strip,
		gradient_cell_rows, gradient_cell_msg,
		gradient_cell_apply_btn]

static func _gradient_cell_fail(msg_label: Label,
		dialog: AcceptDialog, msg: String) -> void:
	msg_label.text = "⚠ " + msg
	msg_label.visible = true
	if dialog.visible:
		dialog.reset_size()

static func _open_gradient_cell_dialog(table: DatumTable,
		rid: String, cn: String,
		commit_focused: Callable,
		show: Callable) -> Array:
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return []
	var c := table.get_column(cn)
	if c.is_empty():
		return []
	show.call("Edit Gradient — %s.%s" % [rid, cn],
		table._raw_cell(rid, c))
	return [[rid, cn], Callable()]

## Gradient nested in a struct field / array element: same
## dialog, Apply hands {stops} to apply_cb (one Undo step).
static func _open_gradient_value_dialog(title: String,
		value: Variant, apply_cb: Callable,
		commit_focused: Callable, show: Callable) -> Array:
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return []
	show.call("Edit Gradient — " + title, value)
	return [[], apply_cb]

static func _show_gradient_cell_dialog(title: String,
		value: Variant, dialog: AcceptDialog,
		strip: GradientStrip,
		apply_btn: Button, msg_label: Label,
		rows: VBoxContainer, locked: bool,
		set_stops: Callable,
		sync_rows: Callable) -> void:
	dialog.title = title
	set_stops.call(EditorText._gradient_stops_of(value))
	strip.selected = -1
	strip.editable = not locked
	# Like the curve dialog: a stored value the dialog cannot
	# show whole (bad color, offset outside 0..1, unknown
	# keys) keeps Apply off, so it cannot delete/clamp the
	# unseen part. Duplicate offset stays applyable.
	var lossy := EditorText._gradient_dialog_lossy(value)
	apply_btn.disabled = locked or lossy
	_sync_dialog_edit_buttons(dialog, locked, ["Add stop"])
	var notes: Array = []
	if locked:
		notes.append("🔒 Workspace is locked — viewing only. Unlock to edit this gradient.")
	if lossy:
		notes.append("⚠ The stored gradient holds parts this dialog cannot show, so Apply is off — applying would delete or clamp them unseen. Fix the cell first (Validate names the problem).")
	msg_label.visible = not notes.is_empty()
	msg_label.text = "\n".join(notes)
	sync_rows.call()
	dialog.reset_size()  # refit on open: retained size left dead space
	dialog.popup_centered()
	# Land on the first stop's offset, not Apply (same
	# Enter-applies-immediately trap as the curve dialog).
	var landed := false
	if rows and rows.get_child_count() > 0:
		var first_row := rows.get_child(0)
		if first_row.get_child_count() > 1:
			var offset := first_row.get_child(1) as Control
			if offset and offset.focus_mode != Control.FOCUS_NONE:
				offset.grab_focus.call_deferred()
				landed = true
	if not landed and strip:
		strip.grab_focus.call_deferred()

## Strip drag/add/remove -> working stops. Drag motion
## (rebuild_rows=false) updates the offset fields in place —
## rebuilding the rows under the mouse every motion event
## would churn controls and drop the strip's drag focus.
static func _on_gradient_strip_changed(
		rebuild_rows: bool, strip: GradientStrip,
		msg_label: Label, rows: VBoxContainer,
		set_stops: Callable,
		sync_rows: Callable) -> void:
	var stops: Array = []
	for stop in strip.get_stops():
		stops.append(
			[float(stop[0]), EditorText._color_hex(stop[1])])
	set_stops.call(stops)
	msg_label.visible = msg_label.text.contains("Apply is off")
	if rebuild_rows or not rows \
			or rows.get_child_count() \
				!= stops.size():
		sync_rows.call()
		return
	for i in stops.size():
		var row := rows.get_child(i)
		var offset := row.get_child(1) as LineEdit
		if offset and not offset.has_focus():
			offset.text = CurveCellGraph._field_num(
				float(stops[i][0]))

static func _sync_gradient_strip(stops: Array,
		strip: GradientStrip) -> void:
	var strip_stops: Array = []
	for s in stops:
		strip_stops.append([float(s[0]), EditorText._parse_hex_color(s[1])])
	strip.set_stops(strip_stops)

static func _sync_gradient_cell_rows(stops: Array,
		rows: VBoxContainer, msg_label: Label,
		locked: bool, muted_label: Callable,
		icon_btn: Callable, fail: Callable,
		sync_strip: Callable,
		sync_rows: Callable) -> void:
	if not rows or rows.get_meta("datum_rows_syncing", false):
		return
	sync_strip.call()
	rows.set_meta("datum_rows_syncing", true)
	for child in rows.get_children():
		rows.remove_child(child)
		child.queue_free()
	for i in stops.size():
		var idx := i
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", EditorTheme._scaled_int(4.0))
		var label := muted_label.call("Stop %d" % (idx + 1))
		label.custom_minimum_size.x = EditorTheme._scaled(64)
		row.add_child(label)
		var offset := LineEdit.new()
		offset.text = CurveCellGraph._field_num(
			float(stops[idx][0]))
		offset.custom_minimum_size.x = EditorTheme._scaled(90)
		offset.placeholder_text = "0..1"
		offset.editable = not locked
		var commit_offset := func():
			if not rows.is_visible_in_tree() \
					or rows.get_meta("datum_rows_syncing", false):
				return
			var parsed := DatumTable._parse_float_text(
				offset.text.strip_edges())
			if not parsed.ok or float(parsed.value) < 0.0 \
					or float(parsed.value) > 1.0:
				fail.call(
					"Stop %d offset must be a number from 0 to 1: %s" % [
						idx + 1, offset.text])
				sync_rows.call()
				return
			msg_label.visible = msg_label.text.contains("Apply is off")
			stops[idx][0] = float(parsed.value)
			stops.sort_custom(
				func(a, b): return float(a[0]) < float(b[0]))
			sync_rows.call()
		offset.text_submitted.connect(func(_t): commit_offset.call())
		offset.focus_exited.connect(commit_offset)
		row.add_child(offset)
		var picker := ColorPickerButton.new()
		picker.color = EditorText._parse_hex_color(stops[idx][1])
		picker.custom_minimum_size = Vector2(EditorTheme._scaled(110), EditorTheme._scaled(26))
		picker.disabled = locked
		var hex := muted_label.call(str(stops[idx][1]))
		picker.color_changed.connect(func(col):
			stops[idx][1] = EditorText._color_hex(col)
			hex.text = str(stops[idx][1])
			sync_strip.call())
		row.add_child(picker)
		hex.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(hex)
		var del := icon_btn.call(["Remove", "GuiClose"], "×",
			"Remove stop %d" % (idx + 1))
		del.custom_minimum_size = Vector2(EditorTheme._scaled(26), EditorTheme._scaled(26))
		del.focus_mode = Control.FOCUS_NONE
		del.disabled = locked
		del.pressed.connect(func():
			if idx < stops.size():
				stops.remove_at(idx)
				sync_rows.call())
		row.add_child(del)
		rows.add_child(row)
	# Scroll height follows the stop count: a fixed 150
	# was dead space under a two-stop gradient.
	var scroll := rows.get_parent() as ScrollContainer
	if scroll:
		scroll.custom_minimum_size.y = \
			EditorTheme._rows_height(rows, 150.0)
	rows.set_meta("datum_rows_syncing", false)

static func _add_gradient_stop(stops: Array,
		locked_refuse: Callable, fail: Callable,
		sync_rows: Callable) -> void:
	if locked_refuse.call("editing the gradient"):
		# _locked_refuse speaks in the status bar, behind
		# this modal; say it where the click happened too.
		fail.call("Workspace is locked — unlock to edit this gradient.")
		return
	if stops.is_empty():
		stops.append([0.0, EditorText._color_hex(Color.BLACK)])
	elif stops.size() == 1:
		stops.append([1.0, EditorText._color_hex(Color.WHITE)])
	else:
		var best := 0
		var best_gap := -1.0
		for i in stops.size() - 1:
			var gap := float(stops[i + 1][0]) - float(stops[i][0])
			if gap > best_gap:
				best_gap = gap
				best = i
		var mid_offset := (float(stops[best][0])
			+ float(stops[best + 1][0])) * 0.5
		var mid_color: Color = (EditorText._parse_hex_color(stops[best][1]) as Color) \
			.lerp(EditorText._parse_hex_color(stops[best + 1][1]), 0.5)
		stops.insert(best + 1, [mid_offset, EditorText._color_hex(mid_color)])
	sync_rows.call()

static func _apply_gradient_cell(target: Array,
		apply_cb: Callable, stops: Array,
		dialog: AcceptDialog,
		locked_refuse: Callable, fail: Callable,
		refusal: Callable, set_cell: Callable,
		queue_focus: Callable, focus_col_for: Callable,
		refresh_cb: Callable, say: Callable) -> void:
	if target.size() < 2 \
			and not apply_cb.is_valid():
		return
	if locked_refuse.call("editing the gradient"):
		return
	# Empty stops is a legal cleared cell in the core.
	var sorted_stops: Array = DatumTable._deep_copy(stops)
	sorted_stops.sort_custom(
		func(a, b): return float(a[0]) < float(b[0]))
	if apply_cb.is_valid():
		if not bool(apply_cb.call({"stops": sorted_stops})):
			fail.call(refusal.call("The core refused this gradient — fix the stops, Apply again."))
			return
		EditorDialogChrome._animate_dialog_out(dialog)
		refresh_cb.call()
		say.call("Gradient updated (%d %s, one Undo reverts)." % [sorted_stops.size(), EditorText.plural(sorted_stops.size(), "stop", "stops")])
		return
	var rid := str(target[0])
	var cn := str(target[1])
	if not set_cell.call(rid, cn, {"stops": sorted_stops}):
		fail.call(refusal.call("The core refused this gradient — fix the stops, Apply again."))
	else:
		EditorDialogChrome._animate_dialog_out(dialog)
		queue_focus.call(rid, focus_col_for.call(cn), true)
		refresh_cb.call()
		say.call("%s.%s gradient updated (%d %s, one Undo reverts)." % [
			rid, cn, sorted_stops.size(),
			EditorText.plural(sorted_stops.size(), "stop", "stops")])
