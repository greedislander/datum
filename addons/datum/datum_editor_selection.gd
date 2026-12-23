@tool
extends RefCounted
## Row selection and paging: selection visuals sync, the
## Page header checkbox, select/clear/invert/range/extend,
## the numeric selection aggregate in the status line,
## page and rows-per-page changes, and the selected-rows
## actions (duplicate, delete, clear all rows). Static —
## the editor state it reads or replaces (selection, page,
## focused row/column, row panels, the clear-rows dialog)
## and the editor helpers it calls back into ride on the
## host passed by datum_editor.gd's same-name wrappers. The
## Page checkbox sync itself lives with the dialog sync
## helpers (datum_editor_dialogs.gd). Native editor theme
## only: selection tints come from the host row styles.

const EditorDialogs := preload("datum_editor_dialogs.gd")
const EditorText := preload("datum_editor_text.gd")

## Commit the focused cell; true when it was refused.
## The refusal already named the reason and queued focus
## back on the bad cell, so the action must stop instead
## of running on the old value and overwriting the
## refusal with its own success (Save even cleared the
## dirty flag over the refused edit). The flag is
## consumed here so it cannot eat the next Enter.
static func _commit_refused(ed) -> bool:
	ed._commit_focused()
	if ed._nav_suppressed:
		ed._nav_suppressed = false
		return true
	return false

## Sync selection visuals in place: shown-page row tints +
## ops checkboxes, the Page header checkbox, pager counts
## and the Row Editor target. Selection is a tint/checkbox
## change; rebuilding the whole grid for it was the slowest
## click in the editor on a big table (and dropped focus).
## Focused row after committing a typed cell: null on a
## refused commit, else the (possibly renamed) id — ""
## included, an empty-id row is selectable like any other.
## Hosts predating the null form reported refusal as "".
static func _resolve_focused(ed) -> Variant:
	if ed.has_method("_resolve_row_after_commit"):
		return ed._resolve_row_after_commit(ed._focused_rid)
	var old: String = ed._resolve_after_commit(ed._focused_rid)
	return null if old == "" else old

static func _sync_selection_ui(ed) -> void:
	for rid in ed._row_panels:
		ed._refresh_row_style(str(rid))
		var panels: Array = ed._row_panels[rid]
		if panels.is_empty() or not is_instance_valid(panels[-1]):
			continue
		var ops: Control = (panels[-1] as PanelContainer).get_child(0)
		if not ops: continue
		for child in ops.get_children():
			if child is CheckBox:
				(child as CheckBox).set_pressed_no_signal(
					ed.selected.has(str(rid)))
				break
	_sync_page_checkbox(ed)
	ed._update_pager(ed._filtered_rows().size())
	ed._sync_row_editor()

static func _sync_page_checkbox(ed) -> void:
	EditorDialogs._sync_page_checkbox(ed.selected, ed._page_sel_all, ed._page_row_ids,
		ed._page_row_count)

static func _clear_selection(ed) -> void:
	if _commit_refused(ed): return
	var had: bool = not ed.selected.is_empty()
	ed.selected.clear()
	_sync_selection_ui(ed)
	# Invert/Select shown report their count; Clear was silent,
	# so the click read as a no-op next to the count vanishing.
	if had:
		ed._say("Selection cleared.")

static func set_page(ed, p: int) -> void:
	# Pager buttons / Ctrl+Home/End / PageUp/Down are
	# doors like every other: paging over a refused cell
	# rebuilt the grid on the next page, buried the
	# refusal and left the flag to eat the next Enter
	# (the rows/page pick already stopped; this did not).
	if _commit_refused(ed):
		ed._pending_focus_pos = []
		return
	var pages: int = ed._page_count(ed._filtered_rows().size()) \
		if ed.table else 1
	var target := clampi(p, 0, pages - 1)
	if target == ed.page:
		# First on page 1 / PageDown on the last page:
		# a rebuild here only dropped focus for a move
		# that never happened.
		ed._pending_focus_pos = []
		return
	ed.page = target
	ed.refresh()

## Rows/page change must not jump back to page 1 and drop
## focus, losing the row being edited on a big table. Keep
## the focused row (else the current page's first row) on
## screen instead.
static func _set_page_size(ed, n: int) -> void:
	if n <= 0 or n == ed.page_size:
		return
	if _commit_refused(ed): return
	var rows: Array = ed._filtered_rows()
	var anchor: int = ed.page * ed.page_size
	var focus_rid := ""
	var has_focus_rid := false
	if ed._focused_row_known():
		for i in rows.size():
			if rows[i] is Dictionary and str(rows[i].get("id", "")) == ed._focused_rid:
				anchor = i
				focus_rid = ed._focused_rid
				has_focus_rid = true
				break
	ed.page_size = n
	ed.page = anchor / ed.page_size if not rows.is_empty() else 0
	if has_focus_rid:
		ed._queue_focus(focus_rid, ed._focused_col)
	ed._save_editor_prefs()
	ed.refresh()

## Distinct shown ids, first occurrence order. Duplicate-id
## rows share one selection identity (the dictionary key),
## so counting/toggling occurrences cancelled a duplicated
## id on Invert and inflated every shown count.
static func _distinct_ids(rows: Array) -> Array:
	var ids: Array = []
	var seen := {}
	for r in rows:
		if not (r is Dictionary):
			continue
		var rid := str(r.get("id", ""))
		if not seen.has(rid):
			seen[rid] = true
			ids.append(rid)
	return ids

## Drop selected ids the table no longer has, so a stale
## check cannot ride Select shown / Invert totals as a
## row behind the view. Returns how many went.
static func _prune_stale_selection(ed) -> int:
	var stale: Array = []
	for rid in ed.selected:
		if not ed.table.has_row(str(rid)):
			stale.append(rid)
	for rid in stale:
		ed.selected.erase(rid)
	return stale.size()

static func toggle_select(ed, rid: String, on: bool) -> void:
	# The ops checkbox is FOCUS_NONE, so clicking it never
	# focus-exits the typed cell: this was the one selection
	# door with no commit guard — checking a row over a bad
	# cell changed the selection and the aggregate summed
	# the OLD stored value (a typed valid value likewise
	# missed the sum). Stop on refusal like every other
	# selection door, and put the clicked box back.
	if _commit_refused(ed):
		var panels0: Array = ed._row_panels.get(rid, [])
		if not panels0.is_empty() \
				and is_instance_valid(panels0[-1]):
			var ops0: Control = (panels0[-1] as PanelContainer).get_child(0)
			if ops0:
				for child in ops0.get_children():
					if child is CheckBox:
						(child as CheckBox).set_pressed_no_signal(
							ed.selected.has(rid))
						break
		return
	if on and not ed.table.has_row(rid):
		# A stale checkbox (row renamed/deleted under it)
		# checked a ghost into the selection silently; it
		# then rode every selection total. Unchecking a
		# stale id still clears it below.
		ed._say("⚠ No such row: " + rid)
		_sync_selection_ui(ed)
		return
	if on: ed.selected[rid] = true
	else: ed.selected.erase(rid)
	if ed.table.has_row(rid):
		ed._select_anchor = rid
		ed._has_select_anchor = true
	ed._refresh_row_style(rid)  # tint in place; a refresh would drop focus
	# Programmatic selection (not the checkbox's own click) must
	# still show in the ops checkbox. Find the CheckBox by type:
	# child 0 is the unsaved-dot label, so indexing it silently
	# never synced the box.
	var panels: Array = ed._row_panels.get(rid, [])
	if not panels.is_empty() and is_instance_valid(panels[-1]):
		var ops: Control = (panels[-1] as PanelContainer).get_child(0)
		if ops:
			for child in ops.get_children():
				if child is CheckBox:
					(child as CheckBox).set_pressed_no_signal(on)
					break
	_sync_page_checkbox(ed)
	ed._update_pager(ed._filtered_rows().size())
	ed._sync_row_editor()
	# Excel's status-bar aggregate, in the status line:
	# checking rows in a numeric column is usually a balance
	# question ("what do these cost together?"); without it,
	# the answer means opening Statistics for the whole column.
	var agg := _selection_aggregate_text(ed)
	if agg != "":
		ed._say("%d %s selected — %s" % [ed.selected.size(), ed._plural(ed.selected.size(), "row", "rows"), agg])

## Sum/avg/min/max of the focused numeric column over the
## selected rows ("" when fewer than two rows are selected or
## the focused column is not int/float). Read-only; values are
## the stored cells (missing = column default, as displayed).
static func _selection_aggregate_text(ed) -> String:
	# "" is both the id cell and the empty-name column:
	# the focused column index tells them apart (a name
	# set without an index still counts, as before).
	if ed.table == null or ed.selected.size() < 2 \
			or (ed._focused_col_name == "" \
				and ("_focused_col" not in ed \
					or ed._focused_col < 1)):
		return ""
	var c: Dictionary = ed.table.get_column(ed._focused_col_name)
	var type := str(c.get("type", ""))
	if type != "int" and type != "float":
		return ""
	var count := 0
	var total := 0.0
	var lo := 0.0
	var hi := 0.0
	# Int columns aggregate in int64, not float: routing
	# 9007199254740993 through float printed …992 for min/max
	# and a rounded scientific sum. A float draft cell (or an
	# overflowing sum) falls back to the float path.
	var all_int := type == "int"
	var int_total := 0
	var int_lo := 0
	var int_hi := 0
	var seen_ids := {}
	for r in ed.table.rows:
		if not (r is Dictionary) \
				or not ed.selected.has(str(r.get("id", ""))):
			continue
		# Duplicate-id copies share the selection identity:
		# summing both read "over 3 selected" beside a
		# 2-row selection. First occurrence, like every
		# other id lookup.
		var rid := str(r.get("id", ""))
		if seen_ids.has(rid):
			continue
		seen_ids[rid] = true
		var v: Variant = DatumTable._cell_view(r, c)
		if v is bool or not (v is int or v is float):
			continue
		var f := float(v)
		if not is_finite(f):
			continue
		if count == 0:
			lo = f
			hi = f
			if v is int:
				int_lo = v
				int_hi = v
		else:
			lo = minf(lo, f)
			hi = maxf(hi, f)
			if v is int:
				int_lo = mini(int_lo, v)
				int_hi = maxi(int_hi, v)
		if all_int:
			if not (v is int) \
					or (v > 0 and int_total > 9223372036854775807 - v) \
					or (v < 0 and int_total < -9223372036854775807 - 1 - v):
				all_int = false
			else:
				int_total += v
		total += f
		count += 1
	if count < 2:
		return ""
	if all_int:
		var avg: String = str(int_total / count) if int_total % count == 0 \
			else ed._fmt_stat(float(int_total) / count, false)
		return "%s over %d selected: sum %s · avg %s · min %s · max %s" % [
			EditorText._column_label(ed._focused_col_name, ed.table), count, str(int_total), avg,
			str(int_lo), str(int_hi)]
	var as_int := type == "int"
	return "%s over %d selected: sum %s · avg %s · min %s · max %s" % [
		EditorText._column_label(ed._focused_col_name, ed.table), count, ed._fmt_stat(total, as_int),
		ed._fmt_stat(total / count, false), ed._fmt_stat(lo, as_int),
		ed._fmt_stat(hi, as_int)]

## Shift+Space in a grid cell: toggle the focused row's
## checkbox without leaving the keyboard (see _cell_key).
static func _toggle_focused_selection(ed) -> void:
	if not ed._focused_row_known():
		ed._say("Click a row first, then Shift+Space selects it.")
		return
	var resolved = _resolve_focused(ed)
	if resolved == null:
		return  # refused commit; "" is a real empty-id row
	if not ed.table.has_row(str(resolved)):
		ed._say("⚠ No such row: " + str(resolved)
			+ " — click a row first, then Shift+Space selects it.")
		return
	var rid := str(resolved)
	var on: bool = not ed.selected.has(rid)
	toggle_select(ed, rid, on)
	if _selection_aggregate_text(ed) == "":
		ed._say("%s row '%s' — %d selected (Shift+Up/Down extends, Esc clears)." % [
			"Selected" if on else "Deselected", rid, ed.selected.size()])

## Shift+Up/Down in a grid cell: add the neighbouring shown
## row to the selection and move focus onto it, so holding
## the chord walks a range. Additive only — it never
## deselects (Esc / Shift+Space / Clear do that).
static func _extend_selection(ed, dir: int, col: int) -> void:
	if not ed._focused_row_known():
		ed._say("Click a row first, then Shift+Up/Down extends the selection.")
		return
	var resolved = _resolve_focused(ed)
	if resolved == null:
		return  # refused commit; "" is a real empty-id row
	var rid := str(resolved)
	if not ed.table.has_row(rid):
		ed._say("⚠ No such row: " + rid
			+ " — click a row first, then Shift+Up/Down extends the selection.")
		return
	# Distinct ids: extending onto a duplicate copy of the
	# same id selected nothing new and the next press
	# found the first copy again — the walk was stuck.
	var ids := _distinct_ids(ed._filtered_rows())
	var at := ids.find(rid)
	if at < 0:
		return
	var target_at := clampi(at + dir, 0, ids.size() - 1)
	if target_at == at:
		ed._say("Already on the %s shown row — selection unchanged (%d selected)." % [
			"first" if dir < 0 else "last", ed.selected.size()])
		return
	var target := str(ids[target_at])
	ed.selected[rid] = true
	ed.selected[target] = true
	ed._select_anchor = rid
	ed._has_select_anchor = true
	_sync_selection_ui(ed)
	if ed._row_local.has(target):
		ed._focus_cell(int(ed._row_local[target]), col)
	else:
		ed._follow_row(target)
		ed._queue_focus(target, col)
		ed.refresh()
	var agg := _selection_aggregate_text(ed)
	ed._say("%d %s selected.%s" % [ed.selected.size(), ed._plural(ed.selected.size(), "row", "rows"),
		" " + agg if agg != "" else ""])

## Shift+click: apply the clicked checkbox's new state to every
## shown row between the anchor and the click. The anchor stays put
## so the range can be adjusted with another Shift+click.
static func select_range(ed, rid: String, on: bool) -> void:
	if _commit_refused(ed): return
	# No anchor set: _select_anchor is "", which an
	# empty-id row in the view then impersonated — the
	# whole span from it selected. Toggle one row.
	if not ed._has_select_anchor:
		toggle_select(ed, rid, on)
		return
	var ids := _distinct_ids(ed._filtered_rows())
	var a := ids.find(ed._select_anchor)
	var b := ids.find(rid)
	if a < 0 or b < 0:
		toggle_select(ed, rid, on)
		return
	for i in range(mini(a, b), maxi(a, b) + 1):
		if on: ed.selected[ids[i]] = true
		else: ed.selected.erase(ids[i])
	var agg := _selection_aggregate_text(ed)
	ed._say("%d %s selected.%s" % [ed.selected.size(), ed._plural(ed.selected.size(), "row", "rows"),
		" " + agg if agg != "" else ""])
	_sync_selection_ui(ed)

static func delete_selected(ed) -> void:
	if ed._locked_refuse("deleting rows"): return
	if _commit_refused(ed): return
	# Prune ids the table no longer has (renamed/deleted since checked).
	var had_selection: bool = not ed.selected.is_empty()
	var ids: Array = ed.selected.keys().filter(func(rid): return ed.table.has_row(rid))
	if ids.is_empty():
		# Stale checks only: silent clear read as a delete
		# that worked (or a dead Remove button). Nothing
		# checked at all is a different fact.
		ed.selected.clear()
		ed._say("⚠ The selected rows no longer exist — selection cleared, nothing deleted."
			if had_selection else
			"No rows selected — nothing deleted.")
		ed.refresh(); return
	var rows_before: int = ed.table.rows.size()
	var pushed: bool = ed._snapshot()
	var err: String = ed.table.remove_rows(ids)
	if err != "":
		if pushed: ed._discard_snapshot()
		ed._say("⚠ " + err); ed.refresh(); return
	ed.selected.clear()
	ed._preserve_focus_pos()
	# Duplicate-id copies share the selected identity and
	# all go: report rows actually removed, not ids.
	var removed: int = rows_before - ed.table.rows.size()
	ed._log_history("delete rows", "%d selected" % removed)
	ed._say("Deleted %d selected %s (Undo to restore)." % [removed, ed._plural(removed, "row", "rows")])
	ed.refresh()

## Clear all rows (schema stays): the competitor action for
## starting a table over without deleting the file. Confirm
## first — undoable, but a misclick should not need Undo.
static func _open_clear_rows(ed) -> void:
	if ed._locked_refuse("clearing all rows"): return
	if _commit_refused(ed): return
	if ed.table.rows.is_empty():
		ed._say("No rows to clear.")
		return
	ed.clear_rows_dialog.dialog_text = "Clear all %d %s from '%s'? The columns stay; one Undo restores the rows." % [
		ed.table.rows.size(), ed._plural(ed.table.rows.size(), "row", "rows"), ed.table.table_name]
	ed.clear_rows_dialog.reset_size()  # refit on open: retained size left dead space
	ed.clear_rows_dialog.popup_centered()
	# Same trap as Discard: OK (Clear all rows) was the
	# focused button, so Enter cleared. Land on Keep rows;
	# clearing stays one deliberate Tab/click away.
	ed.clear_rows_dialog.get_cancel_button().grab_focus.call_deferred()

static func clear_all_rows(ed) -> void:
	if ed._locked_refuse("clearing all rows"): return
	if _commit_refused(ed): return
	var ids: Array = []
	var corrupt := 0
	for r in ed.table.rows:
		if r is Dictionary: ids.append(str(r.get("id", "")))
		else: corrupt += 1
	if ids.is_empty():
		ed._say("No rows to clear." if corrupt == 0 else
			"⚠ Only %d corrupt row %s — Validate lists them; nothing cleared." % [corrupt, ed._plural(corrupt, "entry", "entries")])
		return
	var pushed: bool = ed._snapshot()
	var err: String = ed.table.remove_rows(ids)
	if err != "":
		if pushed: ed._discard_snapshot()
		ed._say("⚠ " + err); ed.refresh(); return
	ed.selected.clear()
	ed.page = 0
	ed._log_history("clear rows", "%d %s" % [ids.size(), ed._plural(ids.size(), "row", "rows")])
	ed._say("Cleared %d %s — schema kept (Undo to restore).%s" % [
		ids.size(), ed._plural(ids.size(), "row", "rows"),
		" %d corrupt %s remain (Validate lists them)." % [corrupt, ed._plural(corrupt, "entry", "entries")]
		if corrupt > 0 else ""])
	ed.refresh()

static func select_shown(ed) -> void:
	if _commit_refused(ed): return
	_prune_stale_selection(ed)
	var shown_ids := _distinct_ids(ed._filtered_rows())
	var shown := shown_ids.size()
	for rid in shown_ids:
		ed.selected[rid] = true
	if shown == 0:
		# "Selected 0 rows" would read as a successful select of
		# an empty view (invert's twin).
		ed._say("No rows shown to select — nothing changed%s." % \
			(" (%d selected behind the view; clear the search/filter to reach them)" \
				% ed.selected.size() if not ed.selected.is_empty() \
				else ""))
		return
	var agg := _selection_aggregate_text(ed)
	# The total includes rows checked behind the view:
	# "Selected 5 rows" for a 1-row view read as five
	# shown rows selected. Name both when they differ.
	ed._say(("Selected %d shown %s (%d selected in total).%s" % [
			shown, ed._plural(shown, "row", "rows"),
			ed.selected.size(), " " + agg if agg != "" else ""])
		if ed.selected.size() != shown else
		"Selected %d %s.%s" % [ed.selected.size(), ed._plural(ed.selected.size(), "row", "rows"),
		" " + agg if agg != "" else ""])
	_sync_selection_ui(ed)

static func invert_selection(ed) -> void:
	if _commit_refused(ed): return
	_prune_stale_selection(ed)
	var shown_ids := _distinct_ids(ed._filtered_rows())
	var shown := shown_ids.size()
	for rid in shown_ids:
		if ed.selected.has(rid): ed.selected.erase(rid)
		else: ed.selected[rid] = true
	if shown == 0:
		# Nothing inverted, but the count line below read
		# as a successful swap of the hidden selection.
		ed._say("No rows shown to invert — nothing changed%s." % (
			" (%d selected behind the view; clear the search/filter to reach them)"
			% ed.selected.size() if not ed.selected.is_empty()
			else ""))
		return
	var agg := _selection_aggregate_text(ed)
	ed._say("%d %s selected.%s" % [ed.selected.size(), ed._plural(ed.selected.size(), "row", "rows"),
		" " + agg if agg != "" else ""])
	_sync_selection_ui(ed)

static func duplicate_selected(ed) -> void:
	if ed._locked_refuse("duplicating rows"): return
	if _commit_refused(ed): return
	var had_selection: bool = not ed.selected.is_empty()
	# Distinct ids in stored order: duplicate-id copies
	# share the selection identity, and feeding both
	# occurrences to duplicate_rows copied the FIRST row
	# twice — the second row's values never copied.
	var ids: Array = []
	for rid in ed.table.row_ids():
		if ed.selected.has(str(rid)) \
				and not ids.has(str(rid)):
			ids.append(str(rid))
	if ids.is_empty():
		ed.selected.clear()
		ed._say("⚠ The selected rows no longer exist — selection cleared, nothing duplicated."
			if had_selection else
			"No rows selected — nothing duplicated.")
		ed.refresh(); return
	var pushed: bool = ed._snapshot()
	var res: Dictionary = ed.table.duplicate_rows(ids)
	if not res.ok:
		if pushed: ed._discard_snapshot()
		ed._say("⚠ " + str(res.error)); ed.refresh(); return
	ed._break_sort_indicator()
	ed.selected.clear()
	for nid in res.ids: ed.selected[str(nid)] = true
	var cleared := false
	if not res.ids.is_empty():
		cleared = ed._ensure_visible(str(res.ids[0]))
		ed._queue_focus(str(res.ids[0]), ed._focused_col)
	ed._say("Duplicated %d %s; the copies are selected (Undo to revert).%s" % [
		res.ids.size(), ed._plural(res.ids.size(), "row", "rows"), " Search/filter cleared so they are visible." if cleared else ""])
	ed.refresh()
