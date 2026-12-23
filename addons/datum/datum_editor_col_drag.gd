@tool
extends RefCounted
const EditorTheme := preload("datum_editor_theme.gd")
## Column width drag: the header resize grips and edge
## presses, the drag input (press / motion / release /
## double-click back to auto), the press-time panel cache
## and pins, the live width application while dragging,
## the grid-sort re-fit, and the header menu's width
## cycle.
## Static — the editor state a helper reads (drag state,
## column widths, header/cell/id panels, grid, filler)
## and the editor actions it calls back into are passed
## explicitly by datum_editor.gd's same-name wrappers. The
## drag state is reassigned on press/release, so the
## grip/edge closures and the input handler read and
## replace it through get/set callables; the width/panel
## dictionaries are mutated in place and passed as they
## stand. The sort re-entrancy guard moves through
## get/set callables too.

## The header's right-edge resize grip: a native separator
## with a resize cursor. Dragging sets the same per-column
## width the menu cycles (persisted the same way, view-only
## so locked tables resize too); double-click returns to
## auto, the spreadsheet divider convention.
static func _col_resize_grip(cn: String, id_width_key: String,
		scaled: Callable, get_col_drag: Callable,
		set_grip_highlight: Callable,
		col_grip_input: Callable) -> VSeparator:
	var grip := VSeparator.new()
	grip.custom_minimum_size.x = scaled.call(7.0)
	grip.mouse_filter = Control.MOUSE_FILTER_STOP
	# Never take keyboard focus: a press that stole focus from
	# a cell being edited committed it, rebuilt the grid and
	# freed this grip mid-drag — the drag went dead/sticky.
	grip.focus_mode = Control.FOCUS_NONE
	# The one resize area, sitting exactly on the column
	# boundary: the header panel's right content margin
	# is 0 for column headers, so this grip's right edge
	# IS the black hairline between columns. There is no
	# second edge zone beside it (the old panel-edge
	# strip + inset grip read as two different drag
	# targets, one of them carrying the tooltip).
	grip.add_theme_stylebox_override("separator",
		StyleBoxEmpty.new())
	grip.mouse_default_cursor_shape = Control.CURSOR_HSIZE
	var shown_cn := "id" if cn == id_width_key \
		else cn.left(79) + "…" if cn.length() > 80 else cn
	grip.tooltip_text = "Drag to resize column '%s' — double-click for auto width" % shown_cn
	# The edge lights up under the cursor (and stays lit
	# while dragging): cursor shape alone left users
	# guessing whether they had the divider or the header.
	grip.mouse_entered.connect(func():
		set_grip_highlight.call(grip, true))
	grip.mouse_exited.connect(func():
		if get_col_drag.call().is_empty() \
				or str(get_col_drag.call().get("cn", "")) != cn:
			set_grip_highlight.call(grip, false))
	grip.gui_input.connect(func(event):
		col_grip_input.call(cn, grip, event))
	return grip

## Lit resize edge: a quiet 2px line in the palette's
## border-to-text step (never the blue accent), centred
## in the grip's hit area.
static func _set_grip_highlight(grip: Control, on: bool,
		pal: Callable, scaled_int: Callable) -> void:
	if grip == null or not is_instance_valid(grip):
		return
	if on:
		# Lit edge on the boundary itself: a 2px right
		# border of the grip (its right edge is the
		# column hairline), not a line floating in the
		# middle of the hit area.
		var palette: Dictionary = pal.call()
		var line := StyleBoxFlat.new()
		line.bg_color = Color(0, 0, 0, 0)
		line.border_color = (palette.border as Color).lerp(
			Color(palette.text, 1.0), 0.45)
		line.border_width_right = scaled_int.call(2.0)
		line.content_margin_left = 0.0
		line.content_margin_right = 0.0
		line.content_margin_top = 0.0
		line.content_margin_bottom = 0.0
		grip.add_theme_stylebox_override("separator", line)
	else:
		grip.add_theme_stylebox_override("separator",
			StyleBoxEmpty.new())

## The grip inside a header panel (edge presses land on
## the panel, but the grip is what lights up).
static func _header_grip(panel: Control) -> Control:
	if panel == null or not is_instance_valid(panel):
		return null
	for child in panel.get_children():
		if child is VSeparator:
			return child
		for grand in child.get_children():
			if grand is VSeparator:
				return grand
	return null

## The grip sits inside the header panel's right content
## margin, so pressing the exact column edge — where every
## spreadsheet user grabs — hit the panel, not the grip, and
## nothing happened. The panel itself takes edge presses
## (and forwards motion/release while its drag runs); the
## grip remains the visible affordance + cursor.
static func _wire_header_edge(panel: PanelContainer, cn: String,
		scaled: Callable, get_col_drag: Callable,
		col_grip_input: Callable) -> void:
	# No second press zone on the panel edge: the grip on
	# the boundary is the only place a resize starts (one
	# area, one cursor, one tooltip). The panel only
	# forwards motion/release while that drag runs, so a
	# fast drag that outruns the grip still tracks.
	panel.gui_input.connect(func(event):
		if get_col_drag.call().is_empty() \
				or str(get_col_drag.call().get("cn", "")) != cn:
			return
		if event is InputEventMouseMotion \
				or event is InputEventMouseButton:
			col_grip_input.call(cn, panel, event))

static func _col_grip_input(cn: String, grip: Control,
		event: InputEvent, id_width_key: String,
		get_col_drag: Callable, set_col_drag: Callable,
		col_widths: Dictionary, col_header_panels: Dictionary,
		grid_filler: Control, drag_line: Control,
		cache_col_drag_panels: Callable,
		set_grip_highlight: Callable, stash_widths: Callable,
		say: Callable, preserve_focus: Callable,
		refresh: Callable,
		apply_col_width_live: Callable) -> void:
	var shown := "id" if cn == id_width_key else cn
	if event is InputEventMouseButton \
			and event.button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		grip.accept_event()
		if mb.double_click and mb.pressed:
			_restore_col_drag_pins(get_col_drag.call())
			set_col_drag.call({})
			_clear_drag_line(grid_filler, drag_line)
			if col_widths.has(cn):
				col_widths.erase(cn)
				stash_widths.call()
				say.call("Column %s width: auto." % shown)
				preserve_focus.call()
				refresh.call()
			else:
				say.call("Column %s width is already auto — drag the header edge to set one." % shown)
		elif mb.pressed:
			var panel: Control = col_header_panels.get(cn)
			var start_w := panel.size.x if panel \
				and is_instance_valid(panel) else 140.0
			set_col_drag.call({"cn": cn,
				"start_x": mb.global_position.x,
				"start_w": start_w, "w": start_w,
				"moved": false})
			# Cache the panels this drag moves, with their
			# base geometry: rescanning every cell panel
			# and grid child per mouse-motion made the
			# drag step on a full page.
			cache_col_drag_panels.call(cn)
			set_grip_highlight.call(
				grip if grip is VSeparator
					else _header_grip(panel), true)
		elif not get_col_drag.call().is_empty() \
				and str(get_col_drag.call().get("cn", "")) == cn:
			var moved := bool(get_col_drag.call().get("moved", false))
			if not moved:
				# No rebuild follows a plain click: undo the
				# press-time neighbour pins exactly.
				_restore_col_drag_pins(get_col_drag.call())
			set_col_drag.call({})
			_clear_drag_line(grid_filler, drag_line)
			set_grip_highlight.call(
				grip if grip is VSeparator else _header_grip(
					col_header_panels.get(cn)), false)
			DisplayServer.cursor_set_shape(
				DisplayServer.CURSOR_ARROW)
			if moved:
				stash_widths.call()
				say.call("Column %s: %dpx (double-click edge for auto)." % [
					shown, int(col_widths.get(cn, 0))])
				# One rebuild so the header menu's width label
				# and every placeholder panel agree with the
				# live-applied page; focus is preserved.
				preserve_focus.call()
				refresh.call()
	elif event is InputEventMouseMotion \
			and not get_col_drag.call().is_empty() \
			and str(get_col_drag.call().get("cn", "")) == cn \
			and (event as InputEventMouseMotion).button_mask \
				& MOUSE_BUTTON_MASK_LEFT:
		var mm := event as InputEventMouseMotion
		grip.accept_event()
		# Floor 96, not 60: at 60 the header's menu button + grip would
		# squeeze the name out entirely (only a clipped type fragment would
		# show) — the column would lose its name. The range must contain the
		# auto width it starts from, though: a lone column in a wide window
		# is ~738px auto, and clamping to 640 would make the first -10px
		# motion jump it 98px. A narrow auto column (bool, 76px) likewise
		# grows from where it is. 2048 is the restore clamp's ceiling too,
		# so a stored width always round-trips. Deadzone: a 1-2px hand
		# jitter on the edge would otherwise count as a drag — and the first
		# motion freezes every column at a stored width, so a click meant
		# for the header would permanently pin the whole sheet. Under the
		# threshold nothing has moved yet; release stays a plain click.
		if not bool(get_col_drag.call().get("moved", false)) \
				and absf(mm.global_position.x
					- float(get_col_drag.call().start_x)) < 4.0:
			return
		var start_w := float(get_col_drag.call().start_w)
		var w := clampf(start_w \
			+ mm.global_position.x - float(get_col_drag.call().start_x),
			minf(96.0, start_w), 2048.0)
		get_col_drag.call()["moved"] = true
		get_col_drag.call()["w"] = w
		col_widths[cn] = int(round(w))
		# Live width while dragging (the release message
		# was the first number shown): only when the
		# rounded width changes, so motion stays cheap.
		if int(get_col_drag.call().get("said_w", -1)) != int(round(w)):
			get_col_drag.call()["said_w"] = int(round(w))
			say.call("Column %s: %dpx — release to keep, Esc cancels, double-click edge for auto." % [
				shown, int(round(w))])
		DisplayServer.cursor_set_shape(
			DisplayServer.CURSOR_HSIZE)
		apply_col_width_live.call(cn, w)

## Snapshot what a column drag moves: the column's cell
## panels (minimums) and every grid panel with its press-
## time width, so the first motion can freeze the whole
## sheet at the geometry on screen (see
## _apply_col_width_live) instead of rescanning per motion.
static func _cache_col_drag_panels(cn: String,
		id_width_key: String, col_drag: Dictionary,
		id_panels: Array, cell_panels: Dictionary,
		col_header_panels: Dictionary, grid: GridContainer,
		col_widths: Dictionary) -> void:
	var cells: Array = []
	if cn == id_width_key:
		for panel in id_panels:
			if panel is Control and is_instance_valid(panel):
				cells.append(panel)
	else:
		var suffix := "\n" + cn
		for key in cell_panels:
			if str(key).ends_with(suffix):
				var panel: Control = cell_panels[key]
				if panel and is_instance_valid(panel):
					cells.append(panel)
	col_drag["cells"] = cells
	var left_panels: Array = []
	var col_panels: Array = []
	var right_panels: Array = []
	var all_panels: Array = []
	var pins: Array = []
	var idx_widths: Dictionary = {}
	var header: Control = col_header_panels.get(cn)
	if header and is_instance_valid(header) and grid \
			and is_instance_valid(grid) and grid.columns > 0:
		var col_idx := header.get_index() % grid.columns
		for child in grid.get_children():
			if not child is Control:
				continue
			var panel := child as Control
			all_panels.append([panel, panel.size.x])
			var idx := panel.get_index() % grid.columns
			idx_widths[idx] = maxf(
				float(idx_widths.get(idx, 0.0)), panel.size.x)
			pins.append([panel, panel.custom_minimum_size.x,
				EditorTheme._cap_width_of(panel),
				panel.size_flags_horizontal,
				panel.size_flags_stretch_ratio])
			if idx == col_idx:
				col_panels.append(
					[panel, panel.position.x, panel.size.x])
			elif idx > col_idx:
				right_panels.append(
					[panel, panel.position.x, panel.size.x])
				# Sheet extension stays expanding: pinning
				# it stranded the freed width as a void
				# right of the sheet mid-drag.
				if not panel.has_meta("datum_sheet_ext"):
					_pin_panel_width(panel, panel.size.x)
			else:
				left_panels.append(
					[panel, panel.position.x, panel.size.x])
				_pin_panel_width(panel, panel.size.x)
	col_drag["left_panels"] = left_panels
	col_drag["col_panels"] = col_panels
	col_drag["right_panels"] = right_panels
	col_drag["all_panels"] = all_panels
	col_drag["pins"] = pins
	var header_widths := {}
	for key in col_header_panels:
		var hp: Control = col_header_panels[key]
		if hp and is_instance_valid(hp):
			header_widths[key] = hp.size.x
	col_drag["header_widths"] = header_widths
	col_drag["prev_widths"] = col_widths.duplicate()
	col_drag["frozen"] = false
	# Content width from column widths, not panel x: frozen
	# id panels sit at the scroll offset, which inflated the
	# total (and the filler) by exactly that offset.
	var total_w := 0.0
	for idx in idx_widths:
		total_w += float(idx_widths[idx])
	col_drag["total_w"] = total_w

## Pin one panel to an exact width for the drag's duration.
## Neighbour columns are expand-fill and share leftover
## width, so without pins the GridContainer's deferred sort
## redistributed every neighbour mid-drag: the dragged
## header's edge drifted off the cursor, a void band opened
## beside it, and the ops column slid past the grid edge —
## live geometry and sorted geometry disagreed whenever the
## grid fit the viewport. Pinned at press-time widths, the
## sort confirms the live layout instead; the release
## rebuild then re-shares leftover as designed.
static func _pin_panel_width(panel: Control, w: float) -> void:
	if panel.custom_minimum_size.x != w:
		panel.custom_minimum_size.x = w
	if EditorTheme._cap_width_of(panel) != w:
		EditorTheme._cap_width(panel, w)
	if panel.size_flags_horizontal != Control.SIZE_FILL:
		panel.size_flags_horizontal = Control.SIZE_FILL

## Undo the press-time pins (plain click / double-click, where
## no rebuild follows to discard them).
static func _restore_col_drag_pins(col_drag: Dictionary) -> void:
	for pin in col_drag.get("pins", []):
		var panel: Control = pin[0]
		if not is_instance_valid(panel):
			continue
		panel.custom_minimum_size.x = float(pin[1])
		EditorTheme._cap_width(panel, float(pin[2]))
		panel.size_flags_horizontal = int(pin[3])
		panel.size_flags_stretch_ratio = float(pin[4])

## The container sorted: it reset frozen id panels to their
## slot (x=0 under a scrolled grid) and, mid-drag, would
## re-lay panels its own way. Re-apply the live drag layout
## (or just the frozen pin) after every sort so the frame
## that follows a sort is the geometry the user is dragging.
static func _on_grid_sorted(col_drag_applying: bool,
		freeze_id: bool, scroll: ScrollContainer,
		id_panels: Array, col_drag: Dictionary,
		col_header_panels: Dictionary,
		apply_col_width_live: Callable,
		apply_frozen_id: Callable) -> void:
	if col_drag_applying:
		return
	# Only when the sort actually moved something: re-fitting
	# unconditionally queues another sort, whose handler
	# re-fits again — a frame loop that starves the editor.
	var off := float(scroll.scroll_horizontal) \
		if freeze_id and scroll else 0.0
	var id_drift := false
	if off > 0.0 and not id_panels.is_empty() \
			and is_instance_valid(id_panels[0]):
		id_drift = absf((id_panels[0] as Control).position.x
			- off) > 0.5
	if not col_drag.is_empty() and col_drag.has("col_panels"):
		var cn := str(col_drag.get("cn", ""))
		var header: Control = col_header_panels.get(cn)
		var w := float(col_drag.get("w",
			col_drag.get("start_w", 0.0)))
		var drift := id_drift
		if header and is_instance_valid(header):
			for pair in col_drag.col_panels:
				if pair[0] == header:
					drift = drift \
						or absf(header.position.x
							- float(pair[1])) > 0.5 \
						or absf(header.size.x - w) > 0.5
					break
		if drift:
			apply_col_width_live.call(cn, w)
		# The sort reset the sticky header to row 0 and
		# the frozen ids to their slot; re-pin both so
		# the frame after a sort is the scrolled layout.
		apply_frozen_id.call()
	elif id_drift:
		apply_frozen_id.call()

## Live drag feedback without a grid rebuild (a rebuild per
## mouse-motion would free the grip mid-drag).
##
## Auto columns are EXPAND_FILL sharing the pane width, so
## hand-shifting the dragged column and everything right of
## it cannot work: the GridContainer's deferred sort would
## redistribute the freed (or taken) width among every
## expanding column a frame later, and header/cells would
## jump to a second geometry while the empty-row filler
## stepped sideways at the last-row boundary.
##
## Excel/Unreal semantics instead: the first motion freezes
## every column at the width on screen (recorded in
## _col_widths, so the release rebuild and later sessions
## keep it; double-clicking an edge returns that one column
## to auto/expand). From then on only the dragged column
## changes width and its right neighbours follow the
## separator by exactly the delta. The grid sort is forced
## synchronously (the container's own sort notification) so
## header, cells, inner controls and the filler rules all
## present the same geometry in the same frame — no
## deferred second layout.
static func _apply_col_width_live(cn: String, w: float,
		get_applying: Callable, set_applying: Callable,
		apply_inner: Callable) -> void:
	if get_applying.call():
		return
	set_applying.call(true)
	apply_inner.call(cn, w)
	set_applying.call(false)

static func _apply_col_width_live_inner(cn: String, w: float,
		col_header_panels: Dictionary, col_drag: Dictionary,
		id_width_key: String, id_panels: Array,
		cell_panels: Dictionary, col_widths: Dictionary,
		grid: GridContainer, grid_filler: Control,
		apply_frozen_id: Callable, drag_line: Control,
		pal: Callable) -> void:
	var header: Control = col_header_panels.get(cn)
	if header == null or not is_instance_valid(header):
		return
	var cached: bool = not col_drag.is_empty() \
		and str(col_drag.get("cn", "")) == cn \
		and col_drag.has("cells")
	if cached and not bool(col_drag.get("frozen", false)):
		col_drag["frozen"] = true
		for pair in col_drag.get("all_panels", []):
			var panel: Control = pair[0]
			if is_instance_valid(panel) \
					and not panel.has_meta("datum_sheet_ext"):
				panel.custom_minimum_size.x = float(pair[1])
				EditorTheme._cap_width(panel, float(pair[1]))
				panel.size_flags_horizontal = Control.SIZE_FILL
		var header_widths: Dictionary = \
			col_drag.get("header_widths", {})
		for key in header_widths:
			if str(key) != cn:
				col_widths[key] = int(round(
					float(header_widths[key])))
	# Minimums must move with the visual fit: without them
	# the GridContainer's deferred sort reset the dragged
	# column to its old width while right neighbours kept
	# the manual shift — a void band mid-drag.
	_pin_panel_width(header, w)
	var cells: Array = col_drag.get("cells", []) if cached else []
	if not cached:
		if cn == id_width_key:
			for panel in id_panels:
				if panel is Control and is_instance_valid(panel):
					cells.append(panel)
		else:
			var suffix := "\n" + cn
			for key in cell_panels:
				if str(key).ends_with(suffix):
					var panel: Control = cell_panels[key]
					if panel and is_instance_valid(panel):
						cells.append(panel)
	for panel in cells:
		if is_instance_valid(panel):
			_pin_panel_width(panel as Control, w)
	if grid == null or not is_instance_valid(grid) \
			or grid.columns <= 0:
		return
	if cached and col_drag.has("col_panels"):
		# Absolute layout from the press-time snapshot:
		# no rescan, no delta drift if a motion is dropped.
		# Every panel in the dragged column is pinned to w
		# (guidance/placeholder panels included — only the
		# header+cells were, so an expand-fill placeholder
		# kept the column slot at its old share and the
		# sorted grid showed a void beside the cells), and
		# left panels are re-fit at their base x, which also
		# restores the frozen id offset a sort just reset.
		var shift := w - float(col_drag.get("start_w", w))
		for pair in col_drag.get("left_panels", []):
			var panel: Control = pair[0]
			if not is_instance_valid(panel):
				continue
			grid.fit_child_in_rect(panel, Rect2(
				float(pair[1]), panel.position.y,
				float(pair[2]), panel.size.y))
		for pair in col_drag.col_panels:
			var panel: Control = pair[0]
			if not is_instance_valid(panel):
				continue
			_pin_panel_width(panel, w)
			_fit_col_panel(panel, float(pair[1]), w, grid)
		for pair in col_drag.right_panels:
			var panel: Control = pair[0]
			if is_instance_valid(panel):
				var px := float(pair[1]) + shift
				var pw := float(pair[2])
				if panel.has_meta("datum_sheet_ext"):
					# Absorb exactly the leftover to
					# the grid edge, same frame.
					pw = maxf(0.0, grid.size.x - px)
				grid.fit_child_in_rect(panel, Rect2(
					px, panel.position.y, pw, panel.size.y))
	else:
		var delta := w - header.size.x
		if delta == 0.0:
			return
		var col_idx := header.get_index() % grid.columns
		for child in grid.get_children():
			if not child is Control:
				continue
			var panel := child as Control
			var idx := panel.get_index() % grid.columns
			if idx == col_idx:
				if panel != header:
					panel.custom_minimum_size.x = minf(
						panel.custom_minimum_size.x, w)
				_fit_col_panel(panel, panel.position.x, w, grid)
			elif idx > col_idx:
				grid.fit_child_in_rect(panel, Rect2(
					panel.position.x + delta, panel.position.y,
					panel.size.x, panel.size.y))
	# Frozen ids keep their pinned offset over the shift —
	# whichever column is dragged, the sort this motion
	# queues resets id panels to their slot.
	apply_frozen_id.call()
	var before := {}
	for child in grid.get_children():
		if child is Control:
			before[child.get_instance_id()] = \
				(child as Control).size.x
	grid.notification(Container.NOTIFICATION_SORT_CHILDREN)
	# PanelContainers sort their inner control deferred;
	# force the ones whose width actually changed so cell
	# text, header titles and the lit grip ride the edge
	# in the same frame instead of trailing it.
	for child in grid.get_children():
		if child is Control and is_instance_valid(child) \
				and absf((child as Control).size.x
					- float(before.get(
						child.get_instance_id(), -1.0))) > 0.5:
			_sort_panel_inner(child as Control)
	# Frozen ids keep their pinned offset over the sort too.
	apply_frozen_id.call()
	# The ghost-row filler draws the column separator lines
	# under the rows. Header geometry is final here (the sort
	# above was synchronous), so its rules land on the data
	# separators in this same frame; stretch so a widening
	# last column's line is not clipped by the filler's
	# pre-drag width, and light the dragged edge through the
	# empty bands.
	if grid_filler and is_instance_valid(grid_filler):
		var live_total := 0.0
		for key in col_header_panels:
			var hp: Control = col_header_panels[key]
			if hp and is_instance_valid(hp):
				live_total = maxf(live_total,
					hp.position.x + hp.size.x)
		if grid_filler.size.x < live_total:
			grid_filler.size.x = live_total
		grid_filler.drag_x = header.position.x \
			+ header.size.x - 0.5
		grid_filler.queue_redraw()
	# One continuous edge over header/rows/empty sheet,
	# exactly on the separator hairline (right - 0.5),
	# in pane coordinates so scroll/frozen offsets are
	# already accounted for by the header's global rect.
	if drag_line and is_instance_valid(drag_line):
		var palette: Dictionary = pal.call()
		drag_line.line_color = (palette.border as Color).lerp(
			Color(palette.text, 1.0), 0.45)
		drag_line.line_x = header.global_position.x \
			+ header.size.x - 0.5 \
			- drag_line.global_position.x
		drag_line.queue_redraw()

## One dragged-column panel (and its inner control) laid
## out immediately, not on the panel's deferred sort.
static func _fit_col_panel(panel: Control, x: float, w: float,
		grid: GridContainer) -> void:
	grid.fit_child_in_rect(panel, Rect2(
		x, panel.position.y, w, panel.size.y))
	if panel is PanelContainer and panel.get_child_count() > 0:
		var inner := panel.get_child(0) as Control
		if inner:
			var sb := panel.get_theme_stylebox("panel")
			var ml := sb.get_margin(SIDE_LEFT) if sb else 0.0
			var mr := sb.get_margin(SIDE_RIGHT) if sb else 0.0
			(panel as PanelContainer).fit_child_in_rect(
				inner, Rect2(ml, inner.position.y,
					maxf(w - ml - mr, 0.0), inner.size.y))
		# Grip rides the edge same frame: the inner HBox
		# sort is deferred, so the lit separator lagged
		# the panel border by a frame.
			var grip := _header_grip(panel)
			if grip and grip.get_parent() == inner:
				grip.position.x = maxf(inner.size.x
					- grip.size.x, 0.0)

## Force one panel's inner layout now (its deferred sort
## is what left cell text and the header grip a frame
## behind the panel border during a drag).
static func _sort_panel_inner(panel: Control) -> void:
	if panel is Container:
		panel.notification(Container.NOTIFICATION_SORT_CHILDREN)
	for child in panel.get_children():
		if child is Container:
			_sort_panel_inner(child as Control)

static func _clear_drag_line(grid_filler: Control,
		drag_line: Control) -> void:
	if grid_filler and is_instance_valid(grid_filler) \
			and grid_filler.drag_x >= 0.0:
		grid_filler.drag_x = -1.0
		grid_filler.queue_redraw()
	if drag_line and is_instance_valid(drag_line) \
			and drag_line.line_x >= 0.0:
		drag_line.line_x = -1.0
		drag_line.queue_redraw()

static func _cycle_col_width(cn: String, col_widths: Dictionary,
		stash_widths: Callable, say: Callable,
		preserve_focus: Callable, refresh: Callable) -> void:
	var cur := int(col_widths.get(cn, 0))
	# Step to the next preset above the current width: a dragged 200px would
	# otherwise fall straight back to auto, skipping the 260px preset the
	# message promises.
	var next := 0
	for preset in [90, 160, 260]:
		if cur < preset:
			next = preset
			break
	if next == 0: col_widths.erase(cn)
	else: col_widths[cn] = next
	stash_widths.call()
	# The menu closes on click; without a word here the new width
	# (especially back to auto) was guesswork until reopening it.
	say.call("Column %s width: %s (header menu cycles auto → 90 → 160 → 260px; or drag the header's right edge)." % [
		cn, "auto" if next == 0 else str(next) + "px"])
	preserve_focus.call()
	refresh.call()
