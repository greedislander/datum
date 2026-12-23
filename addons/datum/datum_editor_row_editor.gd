@tool
extends RefCounted
const EditorTheme := preload("datum_editor_theme.gd")
const EditorFocus := preload("datum_editor_focus.gd")
const EditorText := preload("datum_editor_text.gd")
## Row Editor panel: building the property sheet under
## the grid, its filter, row picker and prev/next
## navigation, rebuilding the property rows for the
## focused row, reset-to-default actions, panel
## keyboard/focus handling, and the row-id editor.
## Static — the editor state it reads or replaces and
## the editor helpers it calls back into ride on the
## host passed by datum_editor.gd's same-name wrappers.
## The cell editors it hosts live in datum_editor.gd /
## datum_editor_custom.gd / datum_editor_curve_gradient.gd.
## Native editor theme only.

static func _queue_center_row_editor_filter(ed) -> void:
	if ed._center_filter_queued:
		return
	ed._center_filter_queued = true
	ed._center_row_editor_filter_deferred.call_deferred()

static func _center_row_editor_filter(ed) -> void:
	if not ed._row_editor_filter_spacer_l \
			or not ed._row_editor_filter_spacer_r \
			or not ed.row_editor_filter or not ed.row_editor_panel:
		return
	# Only from settled layout: mid-build the spacers are
	# still 0px and the measured error is fiction — acting
	# on it flung the filter to the bar's right end.
	if ed.row_editor_panel.size.x <= 0.0 \
			or ed.row_editor_filter.size.x <= 0.0 \
			or ed._row_editor_filter_spacer_l.size.x \
				+ ed._row_editor_filter_spacer_r.size.x < 2.0:
		return
	var delta = ed.row_editor_panel.get_global_rect().get_center().x \
		- ed.row_editor_filter.get_global_rect().get_center().x
	if absf(delta) < 1.0:
		return
	ed._row_editor_filter_spacer_l.size_flags_stretch_ratio = \
		maxf(ed._row_editor_filter_spacer_l.size.x + delta, 0.01)
	ed._row_editor_filter_spacer_r.size_flags_stretch_ratio = \
		maxf(ed._row_editor_filter_spacer_r.size.x - delta, 0.01)
	# No self-requeue: the deferred call can run before the
	# container sort lands, see the same error, and loop
	# the message queue dry (measured: queue OOM). The
	# header's next resize re-queues if the bar changes.

static func _build_row_editor(ed, parent: Control = null) -> void:
	ed.row_editor_panel = ed._surface_panel(false, Vector4(0, 0, 0, 0))
	# Lower split pane (~48%): expand so the sheet, not a fixed
	# cap, decides how many properties are visible.
	ed.row_editor_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ed.row_editor_panel.size_flags_stretch_ratio = 0.92
	(parent if parent else ed).add_child(ed.row_editor_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	ed.row_editor_panel.add_child(v)
	var header := PanelContainer.new()
	ed._watch_themed(header, "header2", Vector4(10, 3, 8, 3))
	v.add_child(header)
	var h := HBoxContainer.new()
	ed._sep(h, 6.0)
	header.add_child(h)
	ed.row_editor_toggle = Button.new()
	ed.row_editor_toggle.flat = false  # flat paints no hover box
	ed.row_editor_toggle.mouse_default_cursor_shape = \
		Control.CURSOR_POINTING_HAND
	ed.row_editor_toggle.focus_mode = Control.FOCUS_NONE
	ed.row_editor_toggle.text = "▾"
	ed.row_editor_toggle.tooltip_text = "Collapse / expand the Row Editor"
	# Clear at rest, not just on hover: full text colour,
	# a step larger, and a real hover box (flat=false
	# above) so the door reads as a door.
	ed.row_editor_toggle.add_theme_font_size_override(
		"font_size", ed._ui_font_size() + ed._scaled_int(3.0))
	ed.row_editor_toggle.custom_minimum_size = Vector2(
		ed._scaled(28.0), ed._scaled(26.0))
	ed._watch_themed(ed.row_editor_toggle, "colors",
		{"font_color": "text", "font_hover_color": "accent",
			"font_pressed_color": "accent"})
	ed.row_editor_toggle.pressed.connect(func():
		# The click always flips what the user sees. On an
		# empty table that means peeking at / re-hiding the
		# empty sheet via the auto override, without flipping
		# the manual collapse underneath — otherwise the
		# panel would stay shut when the first row appears
		# for no visible reason. (Expanding a manually
		# collapsed empty panel does clear the manual flag:
		# the user just asked to see it.)
		if ed.table and ed.table.rows.is_empty():
			if ed._row_editor_is_collapsed():
				ed._row_editor_collapsed = false
				ed._row_editor_auto_override = true
			else:
				ed._row_editor_auto_override = false
		else:
			ed._row_editor_collapsed = not ed._row_editor_collapsed
		_sync_row_editor(ed))
	h.add_child(ed.row_editor_toggle)
	ed.row_editor_title = Label.new()
	ed.row_editor_title.text = "Row Editor"
	ed.row_editor_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ed.row_editor_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# Ellipsis alone let the expanding row pick squeeze
	# the title to 1px — the panel lost its name. The id
	# already shows in the pick beside it, so the title
	# is the fixed panel name (plus the unsaved dot).
	# 104, not 148: the wider reserve starved the filter
	# spacers and the filter could not reach the bar's
	# center at editor widths (measured 22px right).
	ed.row_editor_title.custom_minimum_size.x = ed._scaled(104.0)
	h.add_child(ed.row_editor_title)
	# Prev/next steppers around the dropdown (see the var note):
	# FOCUS_NONE like the collapse toggle, so clicking through
	# rows never steals the keyboard from the property being
	# edited — focus lands on the same property of the new row.
	ed.row_editor_prev_btn = ed._btn("◀", func(): _step_row_editor(ed, -1),
		"Previous row in the Row Editor (PageUp while editing a property)")
	ed.row_editor_prev_btn.custom_minimum_size = Vector2(ed._scaled(26.0), ed._scaled(26.0))
	ed.row_editor_prev_btn.focus_mode = Control.FOCUS_NONE
	# Arrows hug the pick as one nav group (2px gaps), not
	# three controls floating in the header separation.
	var nav_box := HBoxContainer.new()
	ed._sep(nav_box, 2.0)
	nav_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(nav_box)
	nav_box.add_child(ed.row_editor_prev_btn)
	# Unreal's row dropdown: jump the sheet to any row by id
	# without searching it in the grid (search/filter/page aside).
	ed.row_editor_pick = OptionButton.new()
	ed.row_editor_pick.custom_minimum_size = Vector2(ed._scaled(140.0), ed._scaled(26.0))
	EditorTheme._cap_width(ed.row_editor_pick, ed._scaled(240.0))
	ed.row_editor_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ed.row_editor_pick.alignment = HORIZONTAL_ALIGNMENT_LEFT
	ed.row_editor_pick.tooltip_text = "Row shown in the Row Editor — pick any row id to edit it here"
	ed.row_editor_pick.item_selected.connect(func(i):
		if i >= 0 and i < ed.row_editor_pick.item_count:
			_select_row_in_editor(ed, str(ed.row_editor_pick.get_item_metadata(i))))
	# Big tables populate the dropdown lazily on open (see
	# _sync_row_editor_pick); small ones are already full.
	ed.row_editor_pick.get_popup().about_to_popup.connect(
		ed._populate_row_editor_pick)
	nav_box.add_child(ed.row_editor_pick)
	ed.row_editor_next_btn = ed._btn("▶", func(): _step_row_editor(ed, 1),
		"Next row in the Row Editor (PageDown while editing a property)")
	ed.row_editor_next_btn.custom_minimum_size = Vector2(ed._scaled(26.0), ed._scaled(26.0))
	ed.row_editor_next_btn.focus_mode = Control.FOCUS_NONE
	nav_box.add_child(ed.row_editor_next_btn)
	# Filter centered in the whole bar: expanding spacers
	# either side, ratios rebalanced on resize (the left
	# title+nav group and the right actions group differ in
	# width, so equal spacers never centered the box).
	var filter_spacer_l := Control.new()
	filter_spacer_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ed._row_editor_filter_spacer_l = filter_spacer_l
	h.add_child(filter_spacer_l)
	# Property filter: a wide schema's sheet was scroll-and-
	# search. Matches name / display alias / category / type;
	# Enter/Down jump to the first match, Esc clears.
	ed.row_editor_filter = LineEdit.new()
	ed.row_editor_filter.placeholder_text = "Filter properties"
	ed.row_editor_filter.clear_button_enabled = true
	ed.row_editor_filter.custom_minimum_size = \
		Vector2(ed._scaled(200.0), ed._scaled(26.0))
	ed.row_editor_filter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# Same inset field box as the row search, or it reads as
	# a plain label in the header band.
	ed._watch_themed(ed.row_editor_filter, "search")
	ed.row_editor_filter.tooltip_text = "Show only properties matching name, type or category — Enter/Down jump to the first match, Esc clears. The filter stays while stepping rows."
	ed.row_editor_filter.text_changed.connect(
		func(_t): _apply_row_editor_filter(ed))
	ed.row_editor_filter.text_submitted.connect(
		func(_t): _focus_first_filtered_property(ed))
	ed.row_editor_filter.gui_input.connect(func(event):
		if event is InputEventKey and event.pressed \
				and not event.echo \
				and not event.ctrl_pressed and not event.alt_pressed \
				and not event.shift_pressed \
				and not event.meta_pressed \
				and event.keycode == KEY_ESCAPE \
				and (ed.row_editor_filter.text != "" \
					or ed._row_editor_modified_only):
			# Modified-only is half the filter (Clear filter drops both);
			# Esc with an empty query would otherwise leave it on, against
			# the tooltip's promise.
			ed.row_editor_filter.accept_event()
			_clear_row_editor_filter(ed)
		elif event is InputEventKey and event.pressed \
				and not event.echo \
				and not event.ctrl_pressed and not event.alt_pressed \
				and not event.shift_pressed \
				and not event.meta_pressed \
				and event.keycode == KEY_DOWN:
			# Down steps into the sheet like Down from the grid/browser
			# search boxes; it would otherwise do nothing here, leaving
			# Enter as the only way in.
			ed.row_editor_filter.accept_event()
			_focus_first_filtered_property(ed))
	h.add_child(ed.row_editor_filter)
	# The pause-bars icon beside the filter, as in Unreal's
	# Details header: one click narrows the sheet to the
	# properties this row actually changed from default.
	ed.row_editor_modified_btn = ed._icon_btn(["Pause"], "❚❚",
		"Show only properties changed from their default")
	ed.row_editor_modified_btn.toggle_mode = true
	ed.row_editor_modified_btn.custom_minimum_size = Vector2(ed._scaled(26.0), ed._scaled(26.0))
	ed.row_editor_modified_btn.size_flags_vertical = \
		Control.SIZE_SHRINK_CENTER
	ed.row_editor_modified_btn.focus_mode = Control.FOCUS_NONE
	ed.row_editor_modified_btn.toggled.connect(func(on):
		ed._row_editor_modified_only = on
		_apply_row_editor_filter(ed))
	h.add_child(ed.row_editor_modified_btn)
	ed.row_editor_filter_count = Label.new()
	ed.row_editor_filter_count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# Reserved slot, always in the layout: appearing only
	# while filtering shoved the centered filter sideways
	# on the first typed letter.
	ed.row_editor_filter_count.custom_minimum_size.x = ed._scaled(44.0)
	ed._watch_themed(ed.row_editor_filter_count, "colors",
		{"font_color": "muted"})
	h.add_child(ed.row_editor_filter_count)
	var filter_spacer_r := Control.new()
	filter_spacer_r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ed._row_editor_filter_spacer_r = filter_spacer_r
	h.add_child(filter_spacer_r)
	h.resized.connect(ed._queue_center_row_editor_filter)
	# The pick/title can change width after the first
	# centering (items populate, hidden-state title),
	# which re-splits the spacers and drifts the filter
	# off center — measured 22px in the real editor.
	ed.row_editor_pick.resized.connect(
		ed._queue_center_row_editor_filter)
	ed.row_editor_title.resized.connect(
		ed._queue_center_row_editor_filter)
	_queue_center_row_editor_filter(ed)
	# Row actions as one organized group at the right:
	# separator, then equal-width buttons (uneven text
	# widths read as three stray labels).
	var actions_sep := VSeparator.new()
	actions_sep.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(actions_sep)
	var actions_box := HBoxContainer.new()
	ed._sep(actions_box, 2.0)
	actions_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(actions_box)
	ed.row_editor_reset_btn = ed._btn("Reset row", func():
		if ed._row_editor_has: _reset_row_to_defaults(ed, ed._row_editor_rid),
		"Reset every field of this row to its column default (one Undo reverts)")
	ed.row_editor_reset_btn.custom_minimum_size = \
		Vector2(ed._scaled(88.0), ed._scaled(26.0))
	actions_box.add_child(ed.row_editor_reset_btn)
	ed.row_editor_dup_btn = ed._btn("Duplicate", func():
		if ed._row_editor_has: ed.duplicate_row_below(ed._row_editor_rid),
		"Duplicate this row below itself")
	ed.row_editor_dup_btn.custom_minimum_size = \
		Vector2(ed._scaled(88.0), ed._scaled(26.0))
	actions_box.add_child(ed.row_editor_dup_btn)
	ed.row_editor_remove_btn = ed._btn("Remove", func():
		if ed._row_editor_has: ed._delete_row(ed._row_editor_rid),
		"Remove this row (undoable)")
	ed.row_editor_remove_btn.custom_minimum_size = \
		Vector2(ed._scaled(88.0), ed._scaled(26.0))
	actions_box.add_child(ed.row_editor_remove_btn)
	# No-match state for the property filter: named cause plus
	# the way out, instead of a mysteriously blank sheet.
	ed.row_editor_filter_empty = HBoxContainer.new()
	ed.row_editor_filter_empty.add_theme_constant_override(
		"separation", ed._scaled_int(8.0))
	ed.row_editor_filter_empty.visible = false
	var filter_empty_pad := Control.new()
	filter_empty_pad.custom_minimum_size.x = ed._scaled(10.0)
	ed.row_editor_filter_empty.add_child(filter_empty_pad)
	ed.row_editor_filter_empty_label = Label.new()
	ed.row_editor_filter_empty_label.size_flags_vertical = \
		Control.SIZE_SHRINK_CENTER
	ed.row_editor_filter_empty_label.text_overrun_behavior = \
		TextServer.OVERRUN_TRIM_ELLIPSIS
	ed._watch_themed(ed.row_editor_filter_empty_label, "colors",
		{"font_color": "muted"})
	ed.row_editor_filter_empty.add_child(ed.row_editor_filter_empty_label)
	var filter_clear_btn = ed._btn("Clear filter",
		func(): _clear_row_editor_filter(ed),
		"Show every property again (Esc in the filter does the same)")
	filter_clear_btn.custom_minimum_size.y = ed._scaled(26.0)
	filter_clear_btn.focus_mode = Control.FOCUS_NONE
	ed.row_editor_filter_empty.add_child(filter_clear_btn)
	v.add_child(ed.row_editor_filter_empty)
	# Hidden-by-view note, same shape as the filter-empty
	# row above: named cause plus the way out, sitting
	# between the header and the sheet it describes. It is
	# a persistent control toggled by _sync_row_editor, so
	# appearing/disappearing never rebuilds the sheet or
	# frees the property being edited.
	ed.row_editor_hidden_note = HBoxContainer.new()
	ed.row_editor_hidden_note.add_theme_constant_override(
		"separation", ed._scaled_int(8.0))
	ed.row_editor_hidden_note.visible = false
	var hidden_pad := Control.new()
	hidden_pad.custom_minimum_size.x = ed._scaled(10.0)
	ed.row_editor_hidden_note.add_child(hidden_pad)
	ed.row_editor_hidden_label = Label.new()
	ed.row_editor_hidden_label.size_flags_vertical = \
		Control.SIZE_SHRINK_CENTER
	ed.row_editor_hidden_label.size_flags_horizontal = \
		Control.SIZE_EXPAND_FILL
	ed.row_editor_hidden_label.text_overrun_behavior = \
		TextServer.OVERRUN_TRIM_ELLIPSIS
	ed._watch_themed(ed.row_editor_hidden_label, "colors",
		{"font_color": "muted"})
	ed.row_editor_hidden_note.add_child(ed.row_editor_hidden_label)
	var hidden_clear_btn = ed._btn("Clear search/filter", func():
		# FOCUS_NONE: over a typed bad property the refresh
		# below refused it after the view already cleared
		# and left the flag to eat the next Enter.
		if ed._commit_refused(): return
		var rid = ed._row_editor_rid
		ed._clear_view_filters()
		ed._follow_row(rid)
		ed._queue_focus(rid, 0, true)
		ed.refresh(),
		"Show every row again and land back on this row")
	hidden_clear_btn.custom_minimum_size.y = ed._scaled(26.0)
	hidden_clear_btn.focus_mode = Control.FOCUS_NONE
	ed.row_editor_hidden_note.add_child(hidden_clear_btn)
	v.add_child(ed.row_editor_hidden_note)
	ed.row_editor_scroll = ScrollContainer.new()
	# Fill the pane (no 196px cap stranding id/name above the
	# fold); the minimum only keeps a dragged split usable.
	ed.row_editor_scroll.custom_minimum_size.y = ed._scaled(140.0)
	ed.row_editor_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ed.row_editor_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# Tabbing down the property sheet walked focus below the
	# fold (only the programmatic _focus_panel_cell ensured
	# visibility); _track_focus ensures it like the grid.
	v.add_child(ed.row_editor_scroll)
	ed.row_editor_body = VBoxContainer.new()
	ed.row_editor_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ed.row_editor_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ed._sep(ed.row_editor_body, 1.0)
	ed.row_editor_scroll.add_child(ed.row_editor_body)

## [has_row, rid] the panel should show right now.
static func _row_editor_target(ed) -> Array:
	if not ed.table:
		return [false, ""]
	if ed._pending_focus_set and ed.table.has_row(ed._pending_focus_rid):
		return [true, ed._pending_focus_rid]
	if ed._focused_row_known() and ed.table.has_row(ed._focused_rid):
		return [true, ed._focused_rid]
	# First selected in stored order, scanned directly:
	# row_ids() built a whole-table array on every sync,
	# and at zero selection the scan is skipped outright.
	if not ed.selected.is_empty():
		for r in ed.table.rows:
			if r is Dictionary:
				var rid = str(r.get("id", ""))
				if ed.selected.has(rid):
					return [true, rid]
	for r in ed._filtered_rows():
		if r is Dictionary and ed.table.has_row(str(r.get("id", ""))):
			return [true, str(r.get("id", ""))]
	return [false, ""]

static func _sync_row_editor(ed, force: bool = false) -> void:
	if not ed.row_editor_panel or not ed.table:
		return
	if not ed.table.rows.is_empty():
		ed._row_editor_auto_override = false
	var collapsed = ed._row_editor_is_collapsed()
	ed.row_editor_scroll.visible = not collapsed
	ed.row_editor_toggle.text = "▸" if collapsed else "▾"
	ed.row_editor_toggle.tooltip_text = \
		"No rows yet — the Row Editor expands when a row exists (click to peek at the empty sheet)" \
		if ed._row_editor_auto_collapsed() \
			and not ed._row_editor_collapsed else \
		"Expand the Row Editor" if collapsed else \
		"Collapse the Row Editor"
	# Collapsed: header only, grid takes the split share back.
	# Expanded: restore the split the user had before the
	# collapse (dragged offset included), not a snap to the
	# default share. The saved offset is captured once, on
	# the way into a collapse; refreshes while collapsed
	# (split_offset already parked at 100000) must not
	# overwrite it.
	ed.row_editor_panel.size_flags_stretch_ratio = \
		0.0 if collapsed else 0.92
	if ed.main_split and collapsed:
		if ed.main_split.split_offset <= 10000:
			ed._split_offset_saved = ed.main_split.split_offset
			ed._split_offset_has_saved = true
		ed.main_split.split_offset = 100000
	elif ed.main_split and ed.main_split.split_offset > 10000:
		ed.main_split.split_offset = ed._split_offset_saved \
			if ed._split_offset_has_saved else 0
	var target = _row_editor_target(ed)
	var has = bool(target[0])
	var rid = str(target[1])
	_sync_row_editor_hidden_note(ed, has, rid, collapsed)
	if not force and has == ed._row_editor_has \
			and (not has or rid == ed._row_editor_rid) \
			and ed.row_editor_body.get_child_count() > 0:
		_sync_row_editor_pick(ed)  # ids may have changed around it
		return  # same row: never free the control being edited
	_rebuild_row_editor(ed, has, rid)

## The sheet keeps its row when the grid view hides it (focused/selected
## row, an edit that leaves the search): yanking it away mid-edit would be
## worse. But silently editing a row the grid says does not match — Remove
## still live — reads as a bug. Name it, with the way out.
static func _sync_row_editor_hidden_note(ed, has: bool, rid: String,
		collapsed: bool) -> void:
	if not ed.row_editor_hidden_note:
		return
	var desc = ed._view_desc() if has and ed.table else ""
	var hidden := false
	if has and desc != "" and not collapsed:
		hidden = true
		for r in ed._filtered_rows():
			if r is Dictionary \
					and str(r.get("id", "")) == rid:
				hidden = false
				break
	ed.row_editor_hidden_note.visible = hidden
	if hidden:
		ed.row_editor_hidden_label.text = \
			"Row '%s' is hidden by the current view (%s) — editing it here still applies." \
			% [ed._display_id(rid), desc]
		ed.row_editor_hidden_label.tooltip_text = \
			ed.row_editor_hidden_label.text

static func _rebuild_row_editor(ed, has: bool, rid: String) -> void:
	# A different row starts at the top (id first): the panel would
	# otherwise keep the previous row's scroll offset, opening mid-sheet
	# with id/name/damage scrolled off above. Same-row rebuilds (refresh
	# under an edit) keep their place; explicit panel focus re-scrolls to
	# its property (see _focus_panel_*).
	var row_changed = has != ed._row_editor_has \
		or (has and rid != ed._row_editor_rid)
	ed._row_editor_has = has
	ed._row_editor_rid = rid if has else ""
	ed._row_editor_cells = {}
	ed._row_editor_panels = {}
	ed._row_editor_editors = []
	for child in ed.row_editor_body.get_children():
		ed.row_editor_body.remove_child(child)
		child.queue_free()
	# Header actions name why they are greyed (locked / no row), in this one
	# place: the has-row tooltip writes further down would otherwise
	# overwrite any locked wording.
	ed.row_editor_dup_btn.disabled = ed.locked or not has
	ed.row_editor_dup_btn.tooltip_text = \
		"Workspace is locked — unlock to duplicate rows" if ed.locked \
		else "Duplicate row '%s' below itself" % rid if has \
		else "Pick a row first, then Duplicate copies it below itself"
	ed.row_editor_remove_btn.disabled = ed.locked or not has
	ed.row_editor_remove_btn.tooltip_text = \
		"Workspace is locked — unlock to remove rows" if ed.locked \
		else "Remove row '%s' (undoable)" % rid if has \
		else "Pick a row first, then Remove deletes it (undoable)"
	if ed.row_editor_reset_btn:
		ed.row_editor_reset_btn.disabled = ed.locked or not has \
			or _row_is_all_defaults(ed, rid)
		ed.row_editor_reset_btn.tooltip_text = \
			"Workspace is locked — unlock to reset rows" if ed.locked \
			else "Row '%s' already holds every column default" % rid \
			if has and _row_is_all_defaults(ed, rid) else \
			"Reset every field of row '%s' to its column default (one Undo reverts)" % rid \
			if has else "Pick a row first, then Reset row restores its column defaults"
	_sync_row_editor_pick(ed)
	if not has:
		ed.row_editor_title.text = "Row Editor"
		ed.row_editor_title.custom_minimum_size.x = ed._scaled(104.0)
		ed.row_editor_title.tooltip_text = ""
		var band = _row_editor_band(ed, 0, false)
		if ed.table.rows.is_empty():
			band.add_child(ed._muted_label("No rows yet."))
		else:
			# Rows exist but the view hides every one: "click a
			# row" was a dead end — there is no row on screen
			# to click. Name the cause and offer the way out,
			# like the grid's own no-match empty state.
			var box := VBoxContainer.new()
			box.add_theme_constant_override("separation",
				ed._scaled_int(6.0))
			var desc = ed._view_desc()
			var note = ed._muted_label(
				"No row to show — the current view (%s) hides all %d %s." % [
					desc, ed.table.rows.size(), ed._plural(ed.table.rows.size(), "row", "rows")] if desc != "" else
				"No readable row to show — Validate lists what is wrong.")
			note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			box.add_child(note)
			if desc != "":
				var clear_btn = ed._cta_btn("Clear search/filter", func():
					ed._clear_view_filters(); ed.page = 0
					ed._focus_first_shown(0); ed.refresh(),
					"Show every row again")
				clear_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
				box.add_child(clear_btn)
			band.add_child(box)
		ed.row_editor_body.add_child(band)
		_apply_row_editor_filter(ed)
		if row_changed:
			_reset_row_editor_scroll(ed)
		return
	# Long ids ellipsize in the header; hover shows the whole
	# id, plus the unsaved note when this row carries the dot.
	ed._sync_row_editor_title()
	var stored: Dictionary = {}
	for r in ed.table.rows:
		if r is Dictionary and str(r.get("id", "")) == rid:
			stored = r
			break
	var dup_cells = ed._duplicate_cells()
	# Section bar first (Unreal Details-shaped):
	# properties group under their category, uncategorized
	# under "Properties". Column order and focus indexes
	# never change — a repeated category repeats its bar.
	var current_section := "Properties"
	ed.row_editor_body.add_child(
		_row_editor_section(ed, current_section))
	# id property first, then one band per column.
	var id_edit = _id_editor(ed, rid, true)
	ed._apply_locked_to(id_edit)
	_wire_panel_control(ed, id_edit, rid, 0, "")
	ed._row_editor_editors.append(id_edit)
	ed.row_editor_body.add_child(_row_editor_property(ed, 
		0, "id", "key", id_edit, false, ""))
	var col_index := 0
	for c in ed.table.columns:
		col_index += 1
		if c is Dictionary and not ed._column_visible(c):
			ed._row_editor_editors.append(null)
			continue
		if not (c is Dictionary):
			ed._row_editor_editors.append(null)
			ed.row_editor_body.add_child(_row_editor_property(ed, 
				col_index, "(invalid column)", "", ed._muted_label(
					"Column entry is not an object — Validate lists it."),
				true, "Column entry is not an object"))
			continue
		var cn = str(c.get("name", ""))
		var section = EditorText._canonical_category(
			ed.table, EditorText._category_text(c))
		if section == "":
			section = "Properties"
		if EditorText._category_key(section) \
				!= EditorText._category_key(current_section):
			current_section = section
			ed.row_editor_body.add_child(
				_row_editor_section(ed, section))
		var v = DatumTable._cell_view(stored, c)
		var res = DatumTable.coerce(v, c)
		var issue: String = str(res.error) if not res.ok \
			else DatumTable.cell_issue(c, res.value)
		var dup_tip = str((dup_cells.get(cn, {}) as Dictionary).get(rid, ""))
		var outlier_tip = str((ed._outlier_cells().get(cn, {}) as Dictionary).get(rid, ""))
		var cond = ed._cond_for(cn, v)
		var cond_role = str(cond.get("role", "")) if not cond.is_empty() else ""
		var ctrl = ed._cell(rid, c, v, true)
		ed._apply_locked_to(ctrl)
		ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var focusables: Array = []
		ed._collect_focusable(ctrl, focusables)
		for fc in focusables:
			_wire_panel_control(ed, fc, rid, col_index, cn)
		ed._row_editor_cells[cn] = ctrl
		ed._row_editor_editors.append(ctrl)
		var type_label: String = ed._type_label(c)
		var cat = str(c.get("category", "")).strip_edges()
		var band = _row_editor_property(ed, col_index, cn,
			(cat + " • " if cat != "" else "") + type_label
			+ (" *" if DatumTable._flag(c, "required") else ""),
			ctrl, issue != "" or dup_tip != "",
			ed._cell_tip(issue, dup_tip, outlier_tip,
				"Conditional formatting: " + ed._cond_rule_text(cond)
				if not cond.is_empty() else ""),
			outlier_tip != "", cond_role, rid, cn)
		ed._row_editor_panels[cn] = band
		# Filter haystack: name + display alias + category +
		# type, so "combat", "int" and the alias all find it.
		band.set_meta("datum_prop_search", (cn + " " \
			+ ed.column_display_name(c) + " " + cat + " " \
			+ type_label).to_lower())
		ed.row_editor_body.add_child(band)
	_apply_row_editor_filter(ed)
	if row_changed:
		_reset_row_editor_scroll(ed)

## Sheet back to the top, now and after layout settles (a focus
## grab during the rebuild can re-scroll it in between).
static func _reset_row_editor_scroll(ed) -> void:
	if not ed.row_editor_scroll:
		return
	# Empty sheet below the last band reads as sheet surface,
	# not the darker scroll void (refreshed here for theme flips).
	ed.row_editor_scroll.add_theme_stylebox_override("panel",
		ed._flat(ed._pal().band_even, Color(0, 0, 0, 0), 0, 0,
			Vector4(0, 0, 0, 0)))
	ed.row_editor_scroll.scroll_vertical = 0
	ed.row_editor_scroll.set_deferred("scroll_vertical", 0)

## Category section bar over a run of properties: header
## tone from the live palette, hairline under, title at
## full text weight. Carries no datum_prop_search, so the
## property filter counts properties only; the filter
## hides a bar whose whole run is filtered out.
static func _row_editor_section(ed, title: String) -> PanelContainer:
	var band := PanelContainer.new()
	band.set_meta("datum_section", true)
	band.set_meta("datum_section_title", title)
	var pal: Dictionary = ed._pal()
	var sb = ed._flat(pal.header, pal.border, 0, 0,
		Vector4(ed._scaled(12.0), ed._scaled(3.0),
			ed._scaled(12.0), ed._scaled(3.0)))
	sb.border_width_bottom = 1
	band.add_theme_stylebox_override("panel", sb)
	var label := Label.new()
	label.text = title
	label.add_theme_color_override("font_color", pal.text)
	label.add_theme_font_size_override("font_size",
		ed._ui_font_size())
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_child(label)
	return band

## One details band: alternating subtle fill, hairline between.
static func _row_editor_band(ed, index: int, invalid: bool,
		outlier: bool = false, cond_role: String = "") -> PanelContainer:
	var band := PanelContainer.new()
	var base := "band" if index % 2 == 0 else "band_even"
	band.set_meta("datum_base", base)
	var sb = ed._stylebox_for(base + "_invalid" if invalid
		else base + "_cond_" + cond_role if cond_role != ""
		else base + "_outlier" if outlier else base).duplicate() as StyleBoxFlat
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	band.add_theme_stylebox_override("panel", sb)
	return band

static func _row_editor_property(ed, index: int, name: String, type_label: String,
		editor: Control, invalid: bool, tooltip: String,
		outlier: bool = false, cond_role: String = "",
		reset_rid: String = "", reset_col: String = "") -> PanelContainer:
	var band = _row_editor_band(ed, index, invalid, outlier, cond_role)
	# Property-filter identity: grid column + searchable text
	# (the caller widens the haystack with alias/category).
	band.set_meta("datum_prop_col", index)
	band.set_meta("datum_prop_search",
		(name + " " + type_label).to_lower())
	# Changed-from-default identity for the pause toggle.
	var mod_col = ed.table.get_column(reset_col) \
		if ed.table and reset_col != "" else {}
	band.set_meta("datum_prop_modified",
		not mod_col.is_empty()
		and not ed._field_is_default(reset_rid, mod_col))
	band.set_meta("datum_prop_name", reset_col)
	if tooltip != "":
		band.tooltip_text = tooltip
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", ed._scaled_int(14.0 * float(ed._style_metrics().sep_factor)))
	band.add_child(h)
	var names := HBoxContainer.new()
	names.add_theme_constant_override("separation", ed._scaled_int(6.0 * float(ed._style_metrics().sep_factor)))
	names.custom_minimum_size.x = ed._scaled(170.0)
	# Top-aligned in the band: a tall array editor's label sits beside its
	# FIRST element, not centered against the stack (tags would otherwise
	# float beside the second element).
	names.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	names.custom_minimum_size.y = ed._scaled(26.0)
	var name_l := Label.new(); name_l.text = name
	# Property name is the scan target (Godot's Inspector keeps
	# it at full text weight); muted name + faint type + full
	# value made the sheet read value-first. Type stays faint.
	name_l.add_theme_color_override("font_color", ed._pal().text)
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# A long column name ellipsizes in the 190px label column;
	# the full name + type ride in the tooltip.
	name_l.tooltip_text = name + (" : " + type_label
		if type_label != "" else "")
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	names.add_child(name_l)
	var type_l: Label = null
	if type_label != "":
		type_l = ed._muted_label(type_label, 11)
		type_l.add_theme_color_override("font_color", ed._pal().faint)
		type_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		names.add_child(type_l)
	# Clicking the property name (or its type) focuses the editor,
	# Inspector-style: the label column is the widest target in the band and
	# would otherwise be dead — the eye lands on the name, so the click
	# should too. Clicking it again while its field is focused clears the
	# field focus (the row stays shown): with properties filling the panel
	# there would be no inert surface left to cancel focus on. Hand cursor +
	# tooltip say so; a band with no focusable editor (an invalid column's
	# note) keeps the plain label, and the screen-wide click-away clears on
	# it.
	var label_target = ed._first_focusable(editor)
	if label_target:
		name_l.tooltip_text += \
			"\nClick to edit; click again to clear focus."
		for lab in [name_l, type_l]:
			if not lab:
				continue
			lab.mouse_filter = Control.MOUSE_FILTER_STOP
			lab.mouse_default_cursor_shape = \
				Control.CURSOR_POINTING_HAND
			# The click-away classifier leaves these to
			# this handler, which decides focus vs clear.
			lab.set_meta("datum_click_to_edit", true)
			var target = label_target
			var editor_root = editor
			lab.gui_input.connect(func(event):
				if event is InputEventMouseButton \
						and event.pressed \
						and event.button_index == MOUSE_BUTTON_LEFT \
						and is_instance_valid(target):
					lab.accept_event()
					var owner = ed.get_viewport() \
						.gui_get_focus_owner() \
						if ed.is_inside_tree() else null
					if owner != null \
							and is_instance_valid(editor_root) \
							and (owner == editor_root \
								or editor_root.is_ancestor_of(owner)):
						EditorFocus._clear_panel_focus(ed)
					else:
						target.grab_focus()
						if target is LineEdit:
							(target as LineEdit).select_all())
	h.add_child(names)
	# Value column capped per editor kind: a details sheet, not
	# a second grid. One 500px cap stranded an enum/ref
	# dropdown's chevron ~480px from its value (the eye had to
	# travel the whole band to find the affordance), while a
	# long string genuinely wants the width.
	editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	editor.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	EditorTheme._cap_width(editor, ed._scaled(
		420.0 if editor is OptionButton
		else 200.0 if editor is CheckBox
			or editor is ColorPickerButton
		else 720.0 if editor is LineEdit else 760.0))
	# A custom editor that declares a wider minimum (a slider
	# with labels, a gradient strip) keeps it; the cap is a
	# layout preference, not a clip.
	if editor.has_meta("datum_custom_editor"):
		EditorTheme._cap_width(editor, maxf(
			EditorTheme._cap_width_of(editor),
			editor.custom_minimum_size.x))
	h.add_child(editor)
	# Unreal's per-property reset arrow: visible action to the
	# column default (Delete on a grid cell already did this
	# invisibly). Disabled when the field already is default.
	if reset_col != "" or (reset_rid != "" and name != "id"):
		var col_def = ed.table.get_column(reset_col) if ed.table else {}
		var at_default = not col_def.is_empty() and ed._field_is_default(reset_rid, col_def)
		var rb = ed._icon_btn(["Reload", "Undo"], "Reset",
			"%s already holds its default (%s)" % [name,
				ed._default_summary_text(col_def)]
			if at_default else
			"Reset %s to its column default (%s) (Undo to revert)" % [name,
				ed._default_summary_text(col_def)])
		rb.set_meta("datum_reset_field", reset_col)
		rb.custom_minimum_size = Vector2(ed._scaled(26.0), ed._scaled(26.0))
		rb.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		rb.focus_mode = Control.FOCUS_NONE
		rb.disabled = ed.locked or at_default or col_def.is_empty()
		# Shown when needed: a reset arrow on every
		# row, mostly disabled, was a column of noise. Alpha
		# keeps the slot so values never shift; hovering the
		# band reveals the disabled arrow + its tooltip.
		var needed: bool = not rb.disabled
		rb.modulate.a = 1.0 if needed else 0.0
		rb.mouse_filter = Control.MOUSE_FILTER_STOP if needed \
			else Control.MOUSE_FILTER_IGNORE
		rb.set_meta("datum_reset_needed", needed)
		if not needed:
			band.mouse_entered.connect(func():
				if is_instance_valid(rb):
					rb.modulate.a = 0.55)
			band.mouse_exited.connect(func():
				if is_instance_valid(rb):
					rb.modulate.a = 0.0)
		var rrid := reset_rid
		var rcol := reset_col
		rb.pressed.connect(func(): _reset_field_to_default(ed, rrid, rcol))
		# Reset arrows form one right-edge column
		# (Unreal details): editor width caps differ per
		# kind, so without the spacer each arrow landed
		# wherever its editor happened to end.
		var reset_spacer := Control.new()
		reset_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		reset_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(reset_spacer)
		h.add_child(rb)
	return band

## Apply the property filter to the bands on screen, in
## place: hiding a band frees nothing, so the editor being
## typed in and the panel scroll survive every keystroke.
## Space-separated words must all match (name/alias/category/
## type). The count and the no-match note keep a filtered
## sheet from reading as lost properties.
static func _apply_row_editor_filter(ed) -> void:
	if not ed.row_editor_filter or not ed.row_editor_body:
		return
	# Capture before hiding: Godot releases focus the
	# moment its band hides, so afterwards the owner is
	# null and the rescue below could not tell a focus
	# this filter dropped from no focus at all.
	var focus_before: Control = null
	if ed.is_inside_tree() and ed.get_viewport():
		var owner = ed.get_viewport().gui_get_focus_owner()
		if owner and ed.row_editor_body.is_ancestor_of(owner):
			focus_before = owner
	var query = EditorText._normalize_search(
		ed.row_editor_filter.text.strip_edges())
	var words = query.split(" ", false)
	var shown := 0
	var total := 0
	for child in ed.row_editor_body.get_children():
		if not child.has_meta("datum_prop_search"):
			continue  # empty-state band: always visible
		total += 1
		var hay = EditorText._normalize_search(
			str(child.get_meta("datum_prop_search")))
		var hit := true
		for w in words:
			if not hay.contains(w):
				hit = false
				break
		if hit and ed._row_editor_modified_only:
			# Recompute live: a field edited since the sheet
			# was built must join/leave the narrowed set.
			var cn = str(child.get_meta("datum_prop_name", ""))
			var col = ed.table.get_column(cn) if ed.table else {}
			if col.is_empty() or ed._field_is_default(
					ed._row_editor_rid, col):
				hit = false
		(child as Control).visible = hit
		if hit:
			shown += 1
	# A section bar with no visible property under it is a
	# stray heading over nothing; hide it with its run.
	var kids = ed.row_editor_body.get_children()
	for i in kids.size():
		var kid = kids[i] as Control
		if kid == null or not kid.has_meta("datum_section"):
			continue
		var any_visible := false
		for j in range(i + 1, kids.size()):
			var below = kids[j] as Control
			if below.has_meta("datum_section"):
				break
			if below.has_meta("datum_prop_search") and below.visible:
				any_visible = true
				break
		kid.visible = any_visible
	var filtering = (query != "" \
		or ed._row_editor_modified_only) and ed._row_editor_has
	if filtering and total > 0:
		ed.row_editor_filter_count.text = "%d/%d" % [shown, total]
		ed.row_editor_filter_count.tooltip_text = \
			"%d of %d properties shown" % [shown, total]
	else:
		ed.row_editor_filter_count.text = ""
		ed.row_editor_filter_count.tooltip_text = ""
	var no_match = filtering and total > 0 and shown == 0
	ed.row_editor_filter_empty.visible = no_match
	if no_match:
		var shown_q: String = ed.row_editor_filter.text.left(512).strip_edges()
		if shown_q.length() > 80:
			shown_q = shown_q.left(79) + "…"
		ed.row_editor_filter_empty_label.text = \
			"No property matches '%s'." % shown_q \
			if query != "" else \
			"Every property holds its default — nothing changed yet."
		# An ellipsis Label reports a near-zero minimum
		# width, so the HBox squeezed the note to 17px and
		# it read as missing (only Clear filter showed).
		# Reserve its measured width, capped so a long
		# query ellipsizes instead of pushing Clear out.
		var note_font = ed.row_editor_filter_empty_label \
			.get_theme_font("font", "Label")
		var note_fs = ed.row_editor_filter_empty_label \
			.get_theme_font_size("font_size", "Label")
		ed.row_editor_filter_empty_label.custom_minimum_size.x = \
			minf(note_font.get_string_size(
				ed.row_editor_filter_empty_label.text,
				HORIZONTAL_ALIGNMENT_LEFT, -1.0, note_fs).x + 16.0,
				ed._scaled(560.0))
	ed.row_editor_filter.editable = ed._row_editor_has
	ed.row_editor_filter.tooltip_text = \
		"Pick a row first, then filter its properties by name, type or category" \
		if not ed._row_editor_has else \
		"Show only properties matching name, type or category — Enter/Down jump to the first match, Esc clears. The filter stays while stepping rows."
	# Hiding the band under the keyboard (the modified-only
	# toggle is FOCUS_NONE, so the click never moved focus)
	# would drop focus to nothing and Down would then do
	# nothing. Land in the filter box instead: Down jumps to
	# the first shown property, Esc clears both filter halves.
	# Deferred with a recheck, so a rebuild's pending-focus
	# landing (or a click elsewhere) in between wins.
	if focus_before and is_instance_valid(focus_before) \
			and not focus_before.is_visible_in_tree() \
			and ed.row_editor_scroll \
			and ed.row_editor_scroll.visible:
		_rescue_hidden_panel_focus.call_deferred(ed, focus_before)

static func _rescue_hidden_panel_focus(ed, dropped: Control) -> void:
	if not ed.is_inside_tree() or not ed.row_editor_filter \
			or not ed.row_editor_filter.is_visible_in_tree():
		return
	var owner = ed.get_viewport().gui_get_focus_owner() \
		if ed.get_viewport() else null
	# Only when the dropped focus is still dropped: a
	# pending-focus landing or a click in between wins.
	if owner == null or owner == dropped:
		ed.row_editor_filter.grab_focus()

## Either half of the property filter narrows the sheet:
## the query text and the modified-only toggle. The focus
## rules below gated on the text alone, so modified-only
## with an empty query hid properties focus then landed
## on invisibly (step/pick/reset) or never cleared for
## an explicit jump.
static func _property_filter_active(ed) -> bool:
	return ed.row_editor_filter != null \
		and (ed.row_editor_filter.text != "" \
			or ed._row_editor_modified_only)

static func _clear_row_editor_filter(ed) -> void:
	if ed.row_editor_filter and ed.row_editor_filter.text != "":
		ed.row_editor_filter.text = ""
	if ed._row_editor_modified_only:
		ed._row_editor_modified_only = false
		if ed.row_editor_modified_btn:
			ed.row_editor_modified_btn.set_pressed_no_signal(false)
	_apply_row_editor_filter(ed)

## Palette / keyboard action: expand the panel if needed and
## land in the filter with its text selected for retyping.
static func _focus_row_editor_filter(ed) -> void:
	if ed._row_editor_collapsed:
		ed._row_editor_collapsed = false
		_sync_row_editor(ed)
	if ed.row_editor_filter:
		ed.row_editor_filter.grab_focus()
		ed.row_editor_filter.select_all()

## Enter in the filter: jump to the first matching property.
static func _focus_first_filtered_property(ed) -> void:
	if not ed.row_editor_body:
		return
	for child in ed.row_editor_body.get_children():
		if child.has_meta("datum_prop_col") \
				and (child as Control).visible:
			_focus_panel_cell(ed, int(child.get_meta("datum_prop_col")))
			return
	ed._say("No property matches the filter — Esc clears it.")

## Fill the dropdown with every cached id (metadata carries
## the real id; the label is display-safe) and select the
## Row Editor's row.
static func _populate_row_editor_pick(ed) -> void:
	if not ed.row_editor_pick:
		return
	if ed._pick_populated:
		# Contents are cached; the selected item still has to
		# follow the Row Editor's row when selection moves
		# without an id change (else the closed dropdown names
		# the previous row).
		if ed._row_editor_has:
			var at = ed._pick_ids.find(ed._row_editor_rid)
			if at >= 0 and at < ed.row_editor_pick.item_count:
				ed.row_editor_pick.selected = at
		return
	ed._pick_populated = true
	ed.row_editor_pick.clear()
	for rid in ed._pick_ids:
		ed.row_editor_pick.add_item(ed._display_id(str(rid)))
		ed.row_editor_pick.set_item_metadata(
			ed.row_editor_pick.item_count - 1, str(rid))
	if ed._row_editor_has:
		var at = ed._pick_ids.find(ed._row_editor_rid)
		if at >= 0:
			ed.row_editor_pick.selected = at
	elif not ed._pick_ids.is_empty():
		ed.row_editor_pick.selected = -1

## Row dropdown contents follow the table's ids. The id list
## is cached on (table, data version, row count) — every
## edit bumps the version via the changed signal — so a
## sync with unchanged ids is O(1), not a whole-table walk
## plus a popup-metadata compare.
static func _sync_row_editor_pick(ed) -> void:
	if not ed.row_editor_pick or not ed.table:
		return
	# Content-keyed: an external same-count rename (Inspector
	# rows edit, code) bumps no version, and the old
	# (table, version, count) key kept ghost ids listed.
	var fresh_ids: Array = []
	for rid in ed.table.row_ids():
		fresh_ids.append(str(rid))
	var key = "%d|%d|%d" % [ed.table.get_instance_id(),
		ed._data_version, fresh_ids.size()]
	if key != ed._pick_cache_key or fresh_ids != ed._pick_ids:
		ed._pick_cache_key = key
		ed._pick_ids = fresh_ids
		ed._pick_populated = false
	var ids = ed._pick_ids
	if ids.size() <= ed.PICK_LAZY_ROWS:
		_populate_row_editor_pick(ed)
	elif not ed._pick_populated:
		# At rest: only the current row, so the closed
		# dropdown still names it. about_to_popup fills
		# the rest before the user sees the list.
		var current = ed._row_editor_rid if ed._row_editor_has \
			and ids.has(ed._row_editor_rid) else str(ids[0])
		ed.row_editor_pick.clear()
		ed.row_editor_pick.add_item(ed._display_id(current))
		ed.row_editor_pick.set_item_metadata(0, current)
		ed.row_editor_pick.selected = 0
	elif ed._row_editor_has:
		var at = ids.find(ed._row_editor_rid)
		if at >= 0:
			ed.row_editor_pick.selected = at
	if not ed._row_editor_has and not ids.is_empty():
		# No row on the sheet (the view hides them all):
		# the closed dropdown kept naming the previous row
		# as if it were shown. Blank it; picking an id
		# still jumps straight to that row.
		ed.row_editor_pick.selected = -1
	ed.row_editor_pick.disabled = ids.is_empty()
	ed.row_editor_pick.tooltip_text = "No rows yet — + Add Row creates the first one" \
		if ids.is_empty() else \
		"No row shown — the current view hides every row; pick any row id to edit it here" \
		if not ed._row_editor_has else \
		"Row shown in the Row Editor (%d %s) — pick any row id to edit it here, wherever it sits in the grid" \
		% [ids.size(), ed._plural(ids.size(), "row", "rows")]
	_sync_row_editor_nav(ed)

## Prev/next stepper state follows the sheet's row: disabled
## at the stored-order ends (the dropdown's order), tooltip
## naming the row a click lands on and where this row sits,
## so stepping a long table is not blind.
static func _sync_row_editor_nav(ed) -> void:
	if not ed.row_editor_prev_btn or not ed.row_editor_next_btn:
		return
	var ids = ed._pick_ids
	var nav_key = ed._pick_cache_key + "\n" + ed._row_editor_rid \
		if ed._row_editor_has else ""
	var at := -1
	if nav_key != "" and nav_key == ed._nav_cache_key:
		at = ed._nav_cache_at
	elif ed._row_editor_has:
		at = ids.find(ed._row_editor_rid)
		ed._nav_cache_key = nav_key
		ed._nav_cache_at = at
	var has_prev := at > 0
	var has_next = at >= 0 and at < ids.size() - 1
	ed.row_editor_prev_btn.disabled = not has_prev
	ed.row_editor_next_btn.disabled = not has_next
	ed.row_editor_prev_btn.tooltip_text = \
		"Previous row '%s' in the Row Editor (PageUp while editing a property) — row %d of %d" % [
			ed._display_id(str(ids[at - 1])), at + 1, ids.size()] \
		if has_prev else \
		"No rows yet — + Add Row creates the first one" \
		if ids.is_empty() else \
		"First row — no previous row (▶ / PageDown steps to the next)"
	ed.row_editor_next_btn.tooltip_text = \
		"Next row '%s' in the Row Editor (PageDown while editing a property) — row %d of %d" % [
			ed._display_id(str(ids[at + 1])), at + 1, ids.size()] \
		if has_next else \
		"No rows yet — + Add Row creates the first one" \
		if ids.is_empty() else \
		"Last row — no next row (◀ / PageUp steps to the previous)"

## Step the sheet to the previous/next row in stored order
## (the dropdown's order), keeping the property being edited
## focused on the new row. A refused commit stays put, like
## Enter in the grid — stepping away would bury the refusal.
static func _step_row_editor(ed, dir: int) -> bool:
	if not ed.table or not ed._row_editor_has:
		return false
	# Reuse the pick cache (synced with every rebuild) instead
	# of rebuilding the id list per step on a big table; the
	# size check guards a cache that predates a table swap.
	var ids = ed._pick_ids
	if ids.size() != ed.table.rows.size():
		ids = []
		for rid in ed.table.row_ids():
			ids.append(str(rid))
	# Commit before the edge verdict too: at the first row
	# "First row" would overwrite a refused edit's reason and
	# leave the flag set. A clean commit can rename the row,
	# so position reads after it.
	ed._commit_focused()
	if ed._nav_suppressed:
		ed._nav_suppressed = false
		return false
	if ids.size() != ed.table.rows.size():
		ids = []
		for rid in ed.table.row_ids():
			ids.append(str(rid))
	var at = ids.find(ed._row_editor_rid)
	if at < 0:
		return false
	var target = at + dir
	if target < 0 or target >= ids.size():
		ed._say("First row — no previous row." if dir < 0
			else "Last row — no next row.")
		return false
	var col = ed._focused_col if ed._focus_in_panel \
		and ed._focused_rid == ed._row_editor_rid else 0
	return _select_row_in_editor(ed, str(ids[target]), col)

## Dropdown pick: show that row in the sheet (and page the grid
## to it when the current view contains it).
static func _select_row_in_editor(ed, rid: String, col: int = 0) -> bool:
	ed._commit_focused()
	if ed._nav_suppressed:
		# Refused commit: stay on the current row like
		# prev/next stepping; switching buried the refusal
		# and left the suppression stale for the next Enter.
		ed._nav_suppressed = false
		_sync_row_editor_pick(ed)
		return false
	if not ed.table or not ed.table.has_row(rid):
		ed._say("⚠ No such row: " + rid)
		_sync_row_editor_pick(ed)
		return false
	ed._row_editor_collapsed = false
	var shown = ed._filtered_rows()
	for i in shown.size():
		if shown[i] is Dictionary and str(shown[i].get("id", "")) == rid:
			ed.page = i / maxi(ed.page_size, 1)
			break
	# Stepping/dropdown keeps the property filter (comparing
	# one property down the sheet is its point); the focus
	# landing below must not read as an explicit jump to a
	# hidden property and clear it.
	ed._prop_filter_keep = [rid, col] \
		if _property_filter_active(ed) else []
	ed._queue_focus(rid, col, true)
	ed.refresh()
	return true

static func _row_is_all_defaults(ed, rid: String) -> bool:
	if not ed.table or not ed.table.has_row(rid):
		return false
	for c in ed.table.columns:
		if c is Dictionary and not ed._field_is_default(rid, c):
			return false
	return true

## Per-field reset (Row Editor arrow): one validated edit.
static func _reset_field_to_default(ed, rid: String, cn: String) -> bool:
	if ed._locked_refuse("resetting %s.%s" % [rid, cn]):
		return false
	var resolved = ed._resolve_row_after_commit(rid)
	if resolved == null: return false  # refusal named itself
	rid = str(resolved)
	var col = ed.table.get_column(cn) if ed.table else {}
	if col.is_empty() or not ed.table.has_row(rid):
		ed._say("⚠ No such field: %s.%s" % [rid, cn])
		return false
	var d = DatumTable._default_view(col)
	if ed._field_is_default(rid, col):
		ed._say("%s.%s is already the default (%s)." % [rid, cn,
			ed._default_summary_text(col)])
		return false
	if ed._set_cell(rid, cn, DatumTable._deep_copy(d)):
		ed._say("Reset %s.%s to the default (%s) (Undo to revert)." % [
			rid, cn, ed._default_summary_text(col)])
		ed._queue_focus(rid, ed._focus_col_for(cn), true)
		ed.refresh()
		return true
	return false

## Whole-row reset (Unreal's row reset): every field to its
## column default as ONE undo step. Pre-validated: a default a
## rule refuses (required empty, unique clash…) refuses the
## whole reset by name instead of half-applying it.
static func _reset_row_to_defaults(ed, rid: String) -> bool:
	if ed._locked_refuse("resetting row '%s'" % rid):
		return false
	var resolved = ed._resolve_row_after_commit(rid)
	if resolved == null: return false
	rid = str(resolved)
	if not ed.table or not ed.table.has_row(rid):
		ed._say("⚠ No such row: " + rid)
		return false
	var plan: Array = []  # [column name, default]
	var blocked: Array = []
	for c in ed.table.columns:
		if not (c is Dictionary):
			continue
		var cn = str(c.get("name", ""))
		if ed._field_is_default(rid, c):
			continue
		var d = DatumTable._default_view(c)
		var res = DatumTable.coerce(d, c)
		var issue: String = str(res.error) if not res.ok \
			else DatumTable.cell_issue(c, res.value)
		if issue == "" and DatumTable._flag(c, "unique_rows") \
				and not DatumTable._is_empty_value(res.value):
			# cell_issue cannot see other rows: a default another
			# row already holds (missing cells read as the
			# default) is refused by set_cell mid-plan, after
			# earlier fields already reset. Name it up front.
			var seen_self := false
			for r in ed.table.rows:
				if not (r is Dictionary):
					continue
				if not seen_self and str(r.get("id", "")) == rid:
					seen_self = true
					continue
				var vals = r.get("values", {})
				if not (vals is Dictionary):
					continue  # corrupt row: core scan skips it
				var other = DatumTable.coerce(
					DatumTable._cell_view(r, c), c)
				if other.ok and DatumTable._values_equal(
						other.value, res.value):
					issue = "%s duplicates row %s (unique across rows)" % [
						DatumTable.value_to_text(res.value),
						str(r.get("id", ""))]
					break
		if issue != "":
			blocked.append("%s (%s)" % [cn, issue])
		else:
			plan.append([cn, DatumTable._deep_copy(res.value)
				if res.value is Array or res.value is Dictionary
				else res.value])
	if not blocked.is_empty():
		ed._say("⚠ Reset row '%s' refused — defaults break rules: %s. Nothing changed." % [
			rid, "; ".join(blocked)])
		return false
	if plan.is_empty():
		ed._say("Row '%s' already holds every column default." % rid)
		return false
	var pushed = ed._snapshot()
	for step in plan:
		var err = ed.table.set_cell(rid, str(step[0]), step[1])
		if err != "":
			# Pre-validation said this cannot happen; roll the
			# partial write back from the snapshot rather than
			# leave a half-reset row. Not ed.undo(): that pushed
			# the partial state onto Redo, and Redo then landed
			# the half-reset the refusal had just undone.
			if pushed and not ed.undo_stack.is_empty():
				var snap: Dictionary = ed.undo_stack[ed.undo_stack.size() - 1]
				ed.table.columns = snap.columns
				ed.table.rows = snap.rows
				if snap.get("editor_meta") is Dictionary:
					ed.table.editor_meta = snap.editor_meta
				if snap.has("table_name"):
					ed.table.table_name = str(snap.table_name)
				if snap.has("sort_col"):
					ed.sort_col = str(snap.sort_col)
					if "_has_sort" in ed:
						ed._has_sort = bool(snap.get("has_sort", ed.sort_col != ""))
					ed.sort_asc = bool(snap.get("sort_asc", true))
					ed._sort_view_only = bool(snap.get("sort_view_only", false))
					if "_sort_by_row_id" in ed:
						ed._sort_by_row_id = bool(snap.get("sort_by_row_id", false))
				if snap.get("filter_conditions") is Array:
					ed.filter_conditions = snap.filter_conditions
				ed._data_version += 1
				ed._discard_snapshot()
			ed._say("⚠ Reset row '%s' refused: %s" % [rid, err])
			ed.refresh()
			return false
	for step in plan:
		ed._break_sort_indicator(str(step[0]))
	ed._log_history("reset row", "%s (%d %s)" % [rid, plan.size(), ed._plural(plan.size(), "field", "fields")])
	ed._say("Reset row '%s' to column defaults (%d %s changed; Undo to revert)." % [
		rid, plan.size(), ed._plural(plan.size(), "field", "fields")])
	ed._queue_focus(rid, 0, true)
	ed.refresh()
	return true

## Panel keyboard: track focus like a grid cell, Up/Down walk
## properties, Ctrl+Enter adds a row, unchanged-text Ctrl+Z/Y
## is table undo (typed text keeps its local undo first).
static func _wire_panel_control(ed, ctrl: Control, rid: String, col: int,
		col_name: String) -> void:
	ed._track_focus(ctrl, rid, col, col_name, true)
	ctrl.gui_input.connect(func(event):
		if event is InputEventKey and event.pressed:
			_panel_key(ed, ctrl, event))

static func _panel_key(ed, ctrl: Control, event: InputEventKey) -> void:
	if event.ctrl_pressed and not event.alt_pressed \
			and not event.meta_pressed \
			and not (event.physical_keycode == KEY_Y \
				and event.shift_pressed) \
			and event.physical_keycode in [KEY_Z, KEY_Y] \
			and ctrl is LineEdit:
		if ctrl.has_meta("datum_original") and (ctrl as LineEdit).text \
				!= str((ctrl.get_meta("datum_original") as Array)[0]):
			return
		ctrl.accept_event()
		if event.physical_keycode == KEY_Z and not event.shift_pressed:
			ed.undo()
		else:
			ed.redo()
		return
	if event.keycode in [KEY_ENTER, KEY_KP_ENTER] \
			and event.ctrl_pressed and not event.alt_pressed \
			and not event.meta_pressed and not event.echo:
		ctrl.accept_event()
		if event.shift_pressed and ed._row_editor_has:
			ed.insert_row_relative(ed._row_editor_rid, false)
		else:
			ed.add_row()
		return
	var custom_root = ed._custom_root_of(ctrl)
	var custom_enter: bool = custom_root != null \
		and custom_root.has_method("get_cell_value") \
		and not (ctrl is BaseButton) and not (ctrl is TextEdit)
	if event.keycode in [KEY_ENTER, KEY_KP_ENTER] \
			and (ctrl is LineEdit or custom_enter) \
			and not event.ctrl_pressed \
			and not event.alt_pressed and not event.meta_pressed \
			and not event.echo:
		# Enter commits and advances to the next property,
		# Shift+Enter to the previous — the grid's flow.
		# Committing and staying would make filling a property
		# sheet mean Enter, search the next field, click.
		# Non-text controls keep Enter as activation; a custom
		# pull editor commits like a text property.
		var focusables: Array = []
		ed._collect_focusable(ed.row_editor_body, focusables)
		var at := focusables.find(ctrl)
		ctrl.accept_event()
		if custom_enter:
			if not ed._commit_custom_pull(custom_root, true):
				ed._nav_suppressed = false
				return  # refused: stay on the bad property
		elif ctrl.has_meta("datum_commit"):
			(ctrl.get_meta("datum_commit") as Callable).call()
		if ed._nav_suppressed:
			# Refused commit: stay on the bad property.
			ed._nav_suppressed = false
			return
		if at >= 0:
			# By index, deferred: the commit may have rebuilt
			# the sheet (id rename), freeing ctrl itself. From
			# a custom editor, land past its own widgets.
			var step := -1 if event.shift_pressed else 1
			var target := at + step
			if custom_enter:
				while target >= 0 and target < focusables.size() \
						and ed._custom_root_of(focusables[target]) == custom_root:
					target += step
			ed._focus_panel_index.call_deferred(target)
		return
	# PageUp/PageDown in the sheet step to the previous/next row (the ◀ ▶
	# steppers' keyboard action). They would otherwise fall through to the
	# global handler, paging the GRID behind the sheet and dropping the
	# property focus in the rebuild.
	if event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN] \
			and not (ctrl is TextEdit) \
			and not event.ctrl_pressed and not event.alt_pressed \
			and not event.meta_pressed and not event.shift_pressed \
			and not event.echo:
		ctrl.accept_event()
		_step_row_editor(ed, -1 if event.keycode == KEY_PAGEUP else 1)
		return
	if event.ctrl_pressed or event.alt_pressed or event.meta_pressed \
			or event.shift_pressed:
		return
	if event.keycode in [KEY_DOWN, KEY_UP] \
			and (ctrl is LineEdit or ctrl is CheckBox or ctrl is Button \
				or custom_root != null):
		if custom_root != null \
				and custom_root.has_method("get_cell_value") \
				and not ed._commit_custom_pull(custom_root):
			ctrl.accept_event()
			return  # refused: stay on the bad property
		var focusables: Array = []
		ed._collect_focusable(ed.row_editor_body, focusables)
		var at := focusables.find(ctrl)
		if at < 0:
			return
		ctrl.accept_event()
		_focus_panel_index(ed, at + (1 if event.keycode == KEY_DOWN else -1))

## Focus the n-th focusable property editor in the sheet
## (out of range = stay where you are).
static func _focus_panel_index(ed, at: int) -> void:
	var focusables: Array = []
	ed._collect_focusable(ed.row_editor_body, focusables)
	if at < 0 or at >= focusables.size():
		return
	var target := focusables[at] as Control
	if not is_instance_valid(target):
		return
	target.grab_focus()
	if target is LineEdit:
		(target as LineEdit).select_all()
	_ensure_panel_visible(ed, target)

## Scroll the sheet so a panel control is visible (after layout;
## a row-change reset to the top must not strand an explicit
## jump-to-array below the fold, and vice versa).
static func _ensure_panel_visible(ed, ctrl: Control) -> void:
	if ed.row_editor_scroll and is_instance_valid(ctrl):
		var target := ctrl
		(func():
			if is_instance_valid(target) and ed.row_editor_scroll:
				ed.row_editor_scroll.ensure_control_visible(target)
		).call_deferred()

## Focus the panel editor for a grid column (0 = id).
static func _focus_panel_cell(ed, col: int) -> void:
	ed._pending_focus_pos = []
	# Jumping to a property the filter hides (array summary
	# click, palette, grid action): show it — landing focus on
	# an invisible editor would strand the keyboard.
	if _property_filter_active(ed) and ed.row_editor_body:
		var keep = ed._prop_filter_keep.size() == 2 \
			and str(ed._prop_filter_keep[0]) == ed._row_editor_rid \
			and int(ed._prop_filter_keep[1]) == col
		if keep:
			ed._prop_filter_keep = []
		for child in ed.row_editor_body.get_children():
			if child.has_meta("datum_prop_col") \
					and int(child.get_meta("datum_prop_col")) == col \
					and not (child as Control).visible:
				if keep:
					# Stepped to a row whose focus property
					# the filter hides: keep the filter and
					# land in its box (Enter = first match)
					# instead of an invisible editor.
					ed.row_editor_filter.grab_focus()
					return
				_clear_row_editor_filter(ed)
				break
	if ed._row_editor_collapsed:
		ed._row_editor_collapsed = false
		_sync_row_editor(ed)
	if col >= 0 and col < ed._row_editor_editors.size():
		var ctrl: Variant = ed._row_editor_editors[col]
		if ctrl is Control and is_instance_valid(ctrl):
			var target = ed._first_focusable(ctrl)
			if target:
				target.grab_focus()
				if target is LineEdit:
					(target as LineEdit).select_all()
				_ensure_panel_visible(ed, target)
				return
	# No panel editor to land on: fall back to the grid cell.
	if ed._row_editor_has and ed._row_local.has(ed._row_editor_rid):
		ed._focus_cell(int(ed._row_local[ed._row_editor_rid]), col)

## Focus one array element (or + Add) in the panel.
static func _focus_panel_array(ed, rid: String, col: int, element: int) -> void:
	if not ed._row_editor_has or ed._row_editor_rid != rid:
		ed._focused_rid = rid
		ed._has_focused_row = true
		_sync_row_editor(ed, true)
	if ed._row_editor_collapsed:
		ed._row_editor_collapsed = false
		_sync_row_editor(ed)
	# An explicit array jump reveals its property like
	# _focus_panel_cell: the editor root stays locally
	# visible inside a filter-hidden band, so collecting
	# its focusables landed on an invisible element.
	if _property_filter_active(ed) and ed.row_editor_body:
		for child in ed.row_editor_body.get_children():
			if child.has_meta("datum_prop_col") \
					and int(child.get_meta("datum_prop_col")) == col \
					and not (child as Control).visible:
				_clear_row_editor_filter(ed)
				break
	if col >= 1 and col < ed._row_editor_editors.size():
		var ctrl: Variant = ed._row_editor_editors[col]
		if ctrl is Control and is_instance_valid(ctrl):
			var editors: Array = []
			ed._collect_focusable(ctrl, editors)
			if not editors.is_empty():
				var target: Control = editors[
					clampi(element, 0, editors.size() - 1)]
				target.grab_focus()
				if target is LineEdit:
					(target as LineEdit).select_all()
				_ensure_panel_visible(ed, target)
				return
	_focus_panel_cell(ed, col)

## The id editor, shared by grid and Row Editor: Enter or
## click-away renames (referencing tables checked first).
## Plain text colour like every other cell — the old accent
## tint read as a blue link, not an editable field. In the
## Row Editor it keeps a permanent inset box (Unreal's row
## Name field in the details panel) so it is obvious the
## id itself can be typed over; grid ids stay plain at
## rest like the cells beside them, inset on hover/focus.
static func _id_editor(ed, rid: String, boxed: bool = false) -> LineEdit:
	var id_edit := LineEdit.new(); id_edit.text = rid
	id_edit.custom_minimum_size = Vector2(ed._scaled(40.0), ed._scaled(26.0))
	id_edit.add_theme_color_override("font_color", ed._pal().text)
	id_edit.tooltip_text = "Row id '%s' — type to rename, Enter or click away applies (referencing tables are checked first; F2 opens the rename dialog)" % rid
	if boxed:
		var margins = Vector4(ed._scaled(6.0), ed._scaled(3.0),
			ed._scaled(6.0), ed._scaled(3.0))
		id_edit.add_theme_stylebox_override("normal",
			ed.EditorTheme._inset_field(ed._pal(), false,
				ed._button_radius(), margins))
		id_edit.add_theme_stylebox_override("focus",
			ed.EditorTheme._inset_field(ed._pal(), true,
				ed._button_radius(), margins))
		# _wire_field_inset removes the normal override on
		# focus-exit/hover-out; the meta tells it this field
		# is boxed at rest (see there).
		id_edit.set_meta("datum_boxed_at_rest", true)
	var id_original := [rid]
	var id_commit := func():
		if ed._refreshing or not id_edit.is_inside_tree() or id_edit.text == id_original[0]: return
		id_original[0] = id_edit.text
		ed._nav_suppressed = false
		ed._rename_row(rid, id_edit.text)
	id_edit.set_meta("datum_commit", id_commit)
	id_edit.set_meta("datum_original", id_original)
	ed._wire_cancel(id_edit, id_original)
	id_edit.text_submitted.connect(func(_t): id_commit.call())
	id_edit.focus_exited.connect(id_commit)
	return id_edit

## Ops column width: a 124px floor, widened to fit the
## Page checkbox text as themed ("Page (1/3 sel)" truncates
## at 124). Measured from the source theme's font and
## checkbox icon — the checkbox is still detached when
## refresh() builds it, so its own theme lookup would read
## Godot's default theme, not the editor's. Panel padding
## is the cell stylebox's _scaled(6) a side.
static func _ops_column_width(ed, page_text: String) -> float:
	var floor_w := 96.0
	if page_text == "Page" or page_text == "":
		return floor_w
	var src = ed._source_theme()
	var font: Font = src.default_font if src != null else null
	if font == null:
		font = ThemeDB.get_fallback_font()
	var fs = maxi(11, ed._ui_font_size() - 1)
	var text_w := font.get_string_size(page_text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var icon_w := 20.0
	var sep := 4.0
	if src != null and src.has_icon("checked", "CheckBox"):
		icon_w = float(src.get_icon("checked", "CheckBox")
			.get_width())
	if src != null and src.has_constant("h_separation", "CheckBox"):
		sep = float(src.get_constant("h_separation", "CheckBox"))
	# The checkbox's own stylebox padding rides inside its
	# minimum size too — omitting it is what left the header
	# a few pixels short and truncating in the editor theme.
	var btn_pad := 16.0
	if src != null:
		btn_pad = 0.0
		for state in ["normal", "hover", "pressed", "focus"]:
			if src.has_stylebox(state, "CheckBox"):
				var sb = src.get_stylebox(state, "CheckBox")
				btn_pad = maxf(btn_pad,
					sb.get_margin(SIDE_LEFT)
						+ sb.get_margin(SIDE_RIGHT))
		if btn_pad <= 0.0:
			btn_pad = 16.0
	# +10 safety: font hinting / focus outline eat a few px
	# the raw measure does not see, and a header that only
	# just fits invites truncation.
	return maxf(floor_w, ceilf(text_w + icon_w + sep + btn_pad
		+ ed._scaled(12.0) + 10.0))
