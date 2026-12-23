@tool
extends RefCounted
## Focus tracking and landing: which cell the user is
## editing (grid or Row Editor panel), keeping it on
## screen, queueing focus back onto it across rebuilds,
## and where focus lands when a dialog closes, a table
## opens, or the view hides every row. Static — the
## state lives on the editor host passed by
## datum_editor.gd's same-name wrappers, which stay the
## doors every caller already uses.

## Click-away: commit any typed edit (a refused commit keeps
## focus on the bad cell and says why, never silently drops
## the text), then drop keyboard focus and the focused-row
## state. Checked selection is untouched: it is a deliberate
## multi-row pick, not cell focus, and a header sort must not
## throw it away. False when the commit was refused.
static func _clear_grid_focus(ed) -> bool:
	ed._commit_focused()
	if ed._nav_suppressed:
		ed._nav_suppressed = false
		return false
	var prev = ed._focused_rid
	var owner = ed.get_viewport().gui_get_focus_owner() \
		if ed.is_inside_tree() else null
	if owner != null and owner != ed.search:
		owner.release_focus()
	ed._has_focused_row = false
	# Cancel any queued focus-restore: Esc pressed twice
	# (clear selection, then deselect) otherwise had the
	# first press's preserve-restore land after the
	# second and re-light the row just deselected.
	ed._pending_focus_set = false
	ed._pending_focus_pos = []
	ed._focused_rid = ""
	ed._focused_col = 0
	ed._focused_col_name = ""
	ed._focus_in_panel = false
	ed._focused_line = null
	ed._focused_custom = null
	if prev != "":
		ed._refresh_row_style(prev)
	ed._sync_toolbar_state()
	ed._sync_row_editor()
	return true

## Row Editor click-away: commit any typed edit (refusal
## keeps focus and says why, as above), then drop the field
## focus only. The row stays the focused/shown row — the
## sheet keeps naming it, toolbar actions keep their target,
## and Esc's final layer still deselects it fully. What goes
## away is the lit input field the user could not cancel
## when properties filled the whole panel.
static func _clear_panel_focus(ed) -> bool:
	ed._commit_focused()
	if ed._nav_suppressed:
		ed._nav_suppressed = false
		return false
	var owner = ed.get_viewport().gui_get_focus_owner() \
		if ed.is_inside_tree() else null
	if owner != null and owner != ed.search \
			and owner != ed.title_edit:
		owner.release_focus()
	ed._pending_focus_set = false
	ed._pending_focus_pos = []
	ed._focus_in_panel = false
	ed._focused_line = null
	ed._focused_custom = null
	ed._sync_toolbar_state()
	ed._sync_row_editor()
	return true

## One click-away rule for the whole screen, run from
## _input before the GUI sees the press: a left press on
## anything that is not an editable field or an action
## control clears cell focus. Per-surface handlers would
## miss the surfaces nobody wired — the sticky header
## (whose sort then preserves and restores the very focus
## the user is trying to leave), header/toolbar/footer
## background, cell-panel padding, the Row Editor's bands
## and section bars — leaving the last cell lit with no way
## out when rows fill the pane.
##
## Kept (the press does its own job, focus and its target
## survive): editable fields and custom cell editors,
## buttons/menus/checkboxes/option lists (Duplicate, Remove
## and the row/column menus act on the focused row/column;
## clearing first would orphan them — the ribbon rule from
## Excel/Unreal), scrollbars and sliders (dragging must not
## deselect mid-drag), the column-resize grip and the split
## drag strip, and Row Editor property labels (their own
## handler focuses the field, or clears it when it is
## already focused). The one button exception is the header
## name/id sort button: sorting needs no focus target, so
## the press clears and the release still sorts. Right and
## wheel presses never clear (context menus, scrolling);
## only the press counts, so a drag that starts in a field
## (text selection) or on a scrollbar never deselects on
## the way out. A refused commit swallows the press, so a
## sort or double-click-add cannot proceed over a bad edit
## the user has not seen refused yet.
static func _click_away_input(ed, event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed \
			or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if not ed.is_visible_in_tree() or ed._browser_open \
			or ed._any_dialog_open() \
			or not ed._col_drag.is_empty():
		return
	if not ed._focused_row_known():
		return
	var owner = ed.get_viewport().gui_get_focus_owner()
	# Search and the inline title rename are modes of their
	# own: clicking away from them is their handlers' call
	# (Esc round-trips back to the cell), not a deselect.
	if owner != null and (owner == ed.search \
			or owner == ed.title_edit):
		return
	var hovered: Control = \
		ed.get_viewport().gui_get_hovered_control()
	if hovered == null or not is_instance_valid(hovered) \
			or (hovered != ed and not ed.is_ancestor_of(hovered)):
		return  # another dock/screen, a popup: not ours
	var in_panel: bool = ed.row_editor_panel != null \
		and ed.row_editor_panel.is_ancestor_of(hovered)
	var in_header := false
	for panel in ed._grid_header_panels:
		if not is_instance_valid(panel):
			continue
		var hp := panel as Control
		# The resize grip's edge zone, geometrically: a
		# press on a header's right edge is resize
		# territory even when the hit lands on the panel
		# or on a data row scrolled under the sticky
		# header, not on the grip itself.
		if hp.get_global_rect().has_point(mb.global_position) \
				and mb.global_position.x >= hp.global_position.x \
					+ hp.size.x - ed._scaled(9.0):
			return
		if panel == hovered \
				or (panel as Node).is_ancestor_of(hovered):
			in_header = true
	var node: Node = hovered
	while node != null and node != ed:
		if node is Control:
			var ctrl := node as Control
			if ctrl.has_meta("datum_custom_root") \
					or ctrl.has_meta("datum_custom_editor") \
					or ctrl.has_meta("datum_click_to_edit"):
				return
			if ctrl is LineEdit or ctrl is TextEdit \
					or ctrl is Range or ctrl is ItemList \
					or ctrl is Tree or ctrl is RichTextLabel:
				return
			# The split drag strip itself, not the split
			# as a layout ancestor of both panes.
			if ctrl is SplitContainer and node == hovered:
				return
			if ctrl.mouse_default_cursor_shape \
					== Control.CURSOR_HSIZE:
				return  # the column-resize grip
			if ctrl is BaseButton:
				# Header sort button only: clear, then let
				# the release sort. Every other button,
				# menu and checkbox keeps its target.
				if in_header and not ctrl is MenuButton \
						and not ctrl is CheckBox:
					break
				return
		node = node.get_parent()
	var cleared: bool = _clear_panel_focus(ed) if in_panel \
		else _clear_grid_focus(ed)
	if not cleared:
		ed.get_viewport().set_input_as_handled()

static func _track_focus(ed, ctrl: Control, rid: String, col: int, col_name: String,
		in_panel: bool = false) -> void:
	ed._wire_field_inset(ctrl)
	ctrl.focus_entered.connect(func():
		var prev = ed._focused_rid
		var had_prev = ed._has_focused_row
		ed._focused_rid = rid
		ed._has_focused_row = true
		ed._focused_col = col
		ed._focused_col_name = col_name
		ed._focus_in_panel = in_panel
		# A non-text cell holds no uncommitted text; keeping the old
		# LineEdit here made Esc/commit act on a cell focus had left.
		ed._focused_line = ctrl if ctrl is LineEdit else null
		ed._focused_custom = ctrl.get_meta("datum_custom_root") \
			if ctrl.has_meta("datum_custom_root") else null
		if had_prev and prev != rid: ed._refresh_row_style(prev)
		ed._refresh_row_style(rid)
		ed._sync_toolbar_state()
		# The Row Editor follows the focused row. Focusing a panel
		# control names the row it already shows, so this never
		# frees the control being edited (rebuild is rid-gated).
		ed._sync_row_editor()
		# Keep the focused cell on screen (arrows/Enter/Tab/
		# click/programmatic landings alike), except a
		# preserve-restore after a rebuild: the user may have
		# scrolled elsewhere with the mouse, and restoring
		# keyboard focus must not yank the view back.
		if not ed._suppress_focus_scroll:
			var sc = ed.row_editor_scroll if in_panel else ed.scroll
			if sc:
				ed._ensure_focus_visible.call_deferred(
					sc, weakref(ctrl)))

## Queue focus back onto the cell the user was editing, for actions
## whose refresh() rebuilds (and frees) that cell: sort, width cycle,
## selection ops, dialog applies… Without it focus fell to nothing
## and the next keystrokes went nowhere. Callers whose dialog stays
## open (Filter, Replace) must NOT use this — it would steal focus
## from the dialog field behind the rebuild.
## A non-empty focused rid / edit target implies the flag (older
## white-box tests set the string directly); the flag exists for
## the empty-id row / empty-name column, where "" is the value.
static func _focused_row_known(ed) -> bool:
	return ed._has_focused_row or ed._focused_rid != ""

static func _is_editing_column(ed) -> bool:
	return ed.EditorDialogs._is_editing_column(ed.col_edit_target, ed._col_editing)

## Deferred ensure-visible: layout settles after the rebuild
## that created the cell, and the weakref guards a cell freed
## by another rebuild before the deferred call runs.
static func _ensure_focus_visible(ed, sc: ScrollContainer,
		ctrl_ref: WeakRef) -> void:
	var ctrl: Control = ctrl_ref.get_ref()
	if ctrl and is_instance_valid(ctrl) and ctrl.is_inside_tree() \
			and sc and is_instance_valid(sc) \
			and sc.is_ancestor_of(ctrl) \
			and ctrl.has_focus():
		sc.ensure_control_visible(ctrl)
		# Frozen id: ensure-visible may park a data cell at
		# the left edge, underneath the pinned ids. Scroll
		# back just enough to clear them (never for an id
		# cell itself — it is the pinned column).
		if sc == ed.scroll and ed.freeze_id and not ed._id_panels.is_empty() \
				and is_instance_valid(ed._id_panels[0]):
			var in_id := false
			for panel in ed._id_panels:
				if is_instance_valid(panel) \
						and (panel as Node).is_ancestor_of(ctrl):
					in_id = true
					break
			if not in_id:
				var clear_x := sc.global_position.x \
					+ (ed._id_panels[0] as Control).size.x
				var overlap := clear_x - ctrl.global_position.x
				if overlap > 0.0:
					sc.scroll_horizontal = maxi(0,
						sc.scroll_horizontal - int(ceil(overlap)))

## Preserve-restore grabs: focus returns to the edited cell
## without scrolling to it (see _track_focus).
static func _focus_cell_preserving_scroll(ed, row: int, col: int) -> void:
	ed._suppress_focus_scroll = true
	ed._focus_cell(row, col)
	ed._suppress_focus_scroll = false

static func _focus_panel_cell_preserving_scroll(ed, col: int) -> void:
	ed._suppress_focus_scroll = true
	ed._focus_panel_cell(col)
	ed._suppress_focus_scroll = false

static func _focus_array_element_preserving_scroll(ed, rid: String,
		col: int, element: int, in_panel: bool = false) -> void:
	ed._suppress_focus_scroll = true
	ed._focus_array_element(rid, col, element, in_panel)
	ed._suppress_focus_scroll = false

## Queue focus onto a row after the next rebuild. The rid may be
## "" (empty-id row), so the flag — not the string — says queued.
static func _queue_focus(ed, rid: String, col: int, in_panel: bool = false) -> void:
	ed._pending_focus_rid = rid
	ed._pending_focus_col = col
	ed._pending_focus_set = true
	ed._pending_focus_pos = []
	ed._pending_focus_panel = in_panel
	ed._pending_focus_element = -1
	ed._pending_focus_preserve = false

static func _preserve_focus(ed) -> void:
	if ed._focused_row_known() and ed.table and ed.table.has_row(ed._focused_rid):
		ed._queue_focus(ed._focused_rid, ed._focused_col, ed._focus_in_panel)
		ed._pending_focus_preserve = true
		if ed._row_local.has(ed._focused_rid):
			ed._pending_focus_pos = [
				int(ed._row_local[ed._focused_rid]), ed._focused_col]

## A cancelled dialog returns focus to the cell being edited
## (see _build). Deferred: the dialog window is still closing
## when canceled fires, and an immediate grab can be undone by
## the close. No rebuild — the grid cells are still there.
static func _restore_focus_after_dialog(ed) -> void:
	if ed._browser_open:
		ed._browser_landing_target().grab_focus.call_deferred()
		return
	if ed._focused_row_known() and ed.table and ed.table.has_row(ed._focused_rid):
		if ed._focus_in_panel and ed._row_editor_has \
				and ed._row_editor_rid == ed._focused_rid:
			ed._focus_panel_cell.call_deferred(ed._focused_col)
			return
		if ed._row_local.has(ed._focused_rid):
			ed._focus_cell.call_deferred(
				int(ed._row_local[ed._focused_rid]), ed._focused_col)
			return
	# The edited row is hidden by the view (or no cell was ever
	# focused): cancelling landed focus on nothing and the next
	# keystrokes went nowhere. Fall back like a lost focus —
	# deferred, so the dialog has finished closing and a
	# follow-up dialog opening instead is honoured.
	ed._restore_lost_focus.call_deferred()

## Table-swap landing (New / Open / Duplicate / Import): the
## rebuild frees every cell and the file/menu dialog held
## focus, so keyboard work started from nothing until a
## click. Land on the first shown row like a just-created
## already did — only while this screen is actually visible,
## so the sample table built at plugin load never steals
## editor focus from the screen the user is on.
static func _land_first_cell(ed) -> void:
	if ed.is_visible_in_tree():
		ed._focus_first_shown(0)

## Queue focus onto the first shown row at a column (a just-added
## column, a fill/bulk target when no cell was focused before).
static func _focus_first_shown(ed, col: int) -> void:
	for r in ed._filtered_rows():
		if r is Dictionary:
			ed._queue_focus(str(r.get("id", "")), col)
			return
	# No shown row to land on (first column added before any row,
	# schema-only table, fill/bulk over an empty view): focus would
	# otherwise stay wherever the dialog was opened from. Land on the next
	# step instead, resolved after the caller's refresh rebuilds the empty
	# state.
	ed._land_next_step.call_deferred()

## The next step on an empty sheet, as a focus target: a
## blank table's centred + Add Column (not + Row in the
## toolbar — schema first, and the CTA is where the eye
## already is), Add Row once columns exist, else the
## search box hiding the rows. Deferred by callers so the
## empty overlay exists; never steals focus off-screen or
## from the table browser.
static func _land_next_step(ed) -> void:
	if not ed.is_visible_in_tree() or ed._browser_open or not ed.table:
		return
	var target: Control = null
	if ed.table.columns.is_empty():
		target = ed._empty_add_btn if ed._empty_add_btn \
				and is_instance_valid(ed._empty_add_btn) \
				and ed._empty_add_btn.is_visible_in_tree() \
				and not ed._empty_add_btn.disabled else ed.add_col_btn
	elif ed.table.rows.is_empty():
		target = ed.add_row_btn
	else:
		target = ed.search
	if target and is_instance_valid(target) \
			and not (target is Button and (target as Button).disabled):
		target.grab_focus()

static func _search_focused(ed) -> bool:
	return ed.search != null and ed.search.has_focus()

static func _grid_focused(ed) -> bool:
	var owner = ed.get_viewport().gui_get_focus_owner() if ed.is_inside_tree() else null
	return owner != null and ed.grid != null and ed.grid.is_ancestor_of(owner)

static func _panel_focused(ed) -> bool:
	var owner = ed.get_viewport().gui_get_focus_owner() if ed.is_inside_tree() else null
	return owner != null and ed.row_editor_panel != null \
		and ed.row_editor_panel.is_ancestor_of(owner)

## A cell editor holds focus, in the grid or the Row Editor.
static func _cell_focused(ed) -> bool:
	return ed._grid_focused() or ed._panel_focused()

## A dialog that refreshed the grid behind itself (Filter, Replace)
## freed the focused cell; closing it left focus on nothing and
## the next keystrokes went nowhere. Land back on the edited cell
## (or the first shown row) — only when focus is actually lost, so
## dialogs that already queued a landing spot keep it.
static func _restore_lost_focus(ed) -> void:
	if not ed.is_inside_tree() or ed._any_dialog_open():
		return
	if ed.get_viewport().gui_get_focus_owner() != null:
		return
	if ed._browser_open:
		ed._browser_landing_target().grab_focus.call_deferred()
		return
	if ed._focus_cells.is_empty():
		# An empty sheet lands on its next step (blank:
		# centred + Add Column, not toolbar + Row — schema
		# first, same landing as table creation).
		if ed.table and (ed.table.columns.is_empty() \
				or ed.table.rows.is_empty()):
			ed._land_next_step.call_deferred()
			return
		# The view hides every row (Invalid only with none
		# invalid, a filter matching nothing): focus dropped
		# to nothing and Esc/Ctrl+F had no home. Land in
		# search, where Esc peels the view layer by layer.
		if ed.search:
			ed.search.grab_focus.call_deferred()
		return
	if ed._focus_in_panel and ed._row_editor_has and ed._focused_row_known() \
			and ed._row_editor_rid == ed._focused_rid:
		ed._focus_panel_cell.call_deferred(ed._focused_col)
		return
	var row := int(ed._row_local.get(ed._focused_rid, 0)) if ed._focused_row_known() else 0
	ed._focus_cell.call_deferred(row, ed._focused_col)

## Enter/Down in the search box: apply the search now (the debounce
## timer would rebuild the grid under the landing focus) and land
## on the first shown row's id, ready to edit.
static func _jump_from_search(ed) -> void:
	ed.search_timer.stop()
	ed.page = 0
	ed.refresh()
	# First focusable row, not blindly row 0: an invalid
	# (non-object) first row has no cell, and Enter reported
	# "no rows match" over a table full of good rows below it.
	for row in ed._focus_cells.size():
		if ed._row_has_focusable(row):
			ed._focus_cell(row, 0)
			return
	ed._say("No rows match the current view — nothing to jump to.")
	ed.search.grab_focus()

## Esc in search with nothing left to peel leaves the search
## box back to the cell being edited (else the first shown
## row, else Add Row on an empty table) — Ctrl+F / Esc is a
## round trip instead of Esc doing nothing in an empty box.
static func _leave_search(ed) -> void:
	if ed._focus_in_panel and ed._row_editor_has \
			and ed._focused_row_known() \
			and ed._row_editor_rid == ed._focused_rid:
		ed._focus_panel_cell(ed._focused_col)
		return
	if ed._focused_row_known() and ed._row_local.has(ed._focused_rid):
		ed._focus_cell(int(ed._row_local[ed._focused_rid]), ed._focused_col)
		return
	for row in ed._focus_cells.size():
		if ed._row_has_focusable(row):
			ed._focus_cell(row, 0)
			return
	if ed.table and ed.table.rows.is_empty() and ed.add_row_btn \
			and not ed.add_row_btn.disabled:
		ed.add_row_btn.grab_focus()
