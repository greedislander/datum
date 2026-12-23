@tool
extends RefCounted
## Row and column operations: add, insert above/below,
## duplicate, delete and move a row, and move a column —
## each one undo step, each refusing while locked, each
## committing a typed cell first (and following it if that
## commit renamed the row). Static — the editor state
## these read or write (table, selection, focused row/
## column) and the editor helpers they call back into
## (snapshot/undo, reveal/follow/queue focus, status,
## refresh, history) ride on the host passed by
## datum_editor.gd's same-name wrappers.

## Commit the focused cell; true when it was refused.
## The refusal already named the reason and queued focus
## back on the bad cell, so the action must stop instead
## of running on the old value and overwriting the
## refusal with its own success (Save even cleared the
## dirty flag over the refused edit). The flag is
## consumed here so it cannot eat the next Enter.
const EditorText := preload("datum_editor_text.gd")

static func _commit_refused(ed) -> bool:
	ed._commit_focused()
	if ed._nav_suppressed:
		ed._nav_suppressed = false
		return true
	return false

## True while a view-only sort orders the shown rows:
## stored-order moves then change nothing on screen.
static func _view_sorted(ed) -> bool:
	# _has_sort, not sort_col != "": a view sort by the
	# empty-name column orders the view like any other.
	return "_sort_view_only" in ed and "_has_sort" in ed \
		and bool(ed._sort_view_only) and bool(ed._has_sort)

## Delete one row (row menu, toolbar Remove, Row Editor header):
## one undo step, focus lands where the row was.
static func _delete_row(ed, rid: String) -> void:
	if ed._locked_refuse("deleting a row"): return
	var resolved = _resolve_row(ed, rid)
	if resolved == null: return  # refused: stay on the bad cell
	rid = str(resolved)
	ed._preserve_focus_pos()
	var rows_before: int = ed.table.rows.size()
	var pushed: bool = ed._snapshot()
	var err: String = ed.table.remove_row(rid)
	if err != "":
		if pushed: ed._discard_snapshot()
		ed._say("⚠ " + err)
	else:
		ed.selected.erase(rid)
		ed._log_history("delete row", rid)
		# Duplicate-id copies share the identity and all
		# go: a singular message hid the extra rows.
		var removed: int = rows_before - ed.table.rows.size()
		ed._say("Deleted row %s (Undo to restore)." % rid
			if removed <= 1 else
			"Deleted %d rows with id '%s' (Undo to restore)."
				% [removed, rid])
	ed.refresh()

static func add_row(ed) -> void:
	if ed._locked_refuse("adding a row"): return
	if _commit_refused(ed): return
	var pushed: bool = ed._snapshot()
	var id: String = ed._fresh_row_id()
	var err: String = ed.table.add_row(id)
	if err != "" and pushed: ed._discard_snapshot()
	var cleared := false
	if err == "":
		ed._break_sort_indicator()
		ed._log_history("add row", id)
		cleared = ed._reveal_row(id)
		ed._follow_row(id)
		ed._queue_focus(id, 0)
	# An id-only row (no columns yet) has no cells to Tab
	# across; naming the real next step keeps the first
	# row from reading as a dead end.
	var next_step: String = "type its id, Tab across its cells" \
			if not ed.table.columns.is_empty() else \
			"type its id, then + Add Column to shape the table"
	ed._say(("⚠ " + err) if err != "" else "Added %s — %s.%s" % [id,
		next_step,
		" Search/filter cleared so it is visible." if cleared else ""]); ed.refresh()

static func _row_position(ed, rid: String) -> int:
	for i in ed.table.rows.size():
		if ed.table.rows[i] is Dictionary and str(ed.table.rows[i].get("id", "")) == rid:
			return i
	return -1

## Move the just-appended last row next to its source. add_row/
## duplicate_row always append, which on a paged/filtered grid put
## the new row screens away from the row the user acted on.
static func _reposition_last_row(ed, target: int) -> void:
	if ed.table.rows.is_empty(): return
	var row = ed.table.rows.pop_back()
	ed.table.rows.insert(clampi(target, 0, ed.table.rows.size()), row)
	ed.table.emit_changed()

## Commit a typed cell first; if that commit renamed the very row
## the action targets (Alt+Down / Ctrl+Shift+D while editing its
## id), act on the renamed row instead of reporting it missing.
## Null when the commit was refused: callers stop (the
## refusal is the news; acting on the old value buried
## it under a success message). Null, not "": an imported
## empty-id row is a real row, and the old "" sentinel made
## every action on it (delete/insert/duplicate/move/reset/
## rename/select) silently do nothing.
static func _resolve_row(ed, rid: String) -> Variant:
	var was_focused: bool = ed._focused_row_known() and ed._focused_rid == rid
	if _commit_refused(ed):
		return null
	if ed.table.has_row(rid):
		return rid
	# Only the focused row can have been renamed by that commit;
	# resolving any missing id to the focused row would move or
	# delete a row the action never named.
	if was_focused and ed._focused_row_known() and ed.table.has_row(ed._focused_rid):
		return ed._focused_rid
	return rid

## Compatibility form for callers that only ever name a
## non-empty id: "" on refusal (or for the empty-id row).
static func _resolve_after_commit(ed, rid: String) -> String:
	var resolved = _resolve_row(ed, rid)
	return "" if resolved == null else str(resolved)

static func insert_row_relative(ed, rid: String, above: bool) -> void:
	if ed._locked_refuse("inserting a row"): return
	var resolved = _resolve_row(ed, rid)
	if resolved == null: return
	rid = str(resolved)
	var pos := _row_position(ed, rid)
	if pos < 0: ed._say("⚠ No such row: " + rid); return
	var pushed: bool = ed._snapshot()
	var id: String = ed._fresh_row_id()
	var err: String = ed.table.add_row(id)
	if err != "":
		if pushed: ed._discard_snapshot()
		ed._say("⚠ " + err); ed.refresh(); return
	ed._break_sort_indicator()
	ed._log_history("add row", "%s (%s %s)" % [id,
		"above" if above else "below", rid])
	_reposition_last_row(ed, pos if above else pos + 1)
	var cleared: bool = ed._reveal_row(id)
	ed._follow_row(id)
	ed._queue_focus(id, 0)
	# Under a view-only sort the shown place comes from
	# the sort value, not the stored neighbour: claiming
	# "below bow" while it lands at the top read as the
	# insert going to the wrong row.
	if _view_sorted(ed):
		ed._say("Inserted %s — the view sort by '%s' places it on screen (stored %s %s).%s" % [
			id, ed._sort_label() if ed.has_method("_sort_label") else EditorText._column_label(ed.sort_col), "before" if above else "after", rid,
			" Search/filter cleared so it is visible." if cleared else ""])
	else:
		ed._say("Inserted %s %s %s.%s" % [id, "above" if above else "below", rid,
			" Search/filter cleared so it is visible." if cleared else ""])
	ed.refresh()

static func duplicate_row_below(ed, rid: String) -> void:
	if ed._locked_refuse("duplicating a row"): return
	var resolved = _resolve_row(ed, rid)
	if resolved == null: return
	rid = str(resolved)
	var pos := _row_position(ed, rid)
	if pos < 0: ed._say("⚠ No such row: " + rid); return
	var before := {}
	for existing in ed.table.row_ids(): before[str(existing)] = true
	var pushed: bool = ed._snapshot()
	var err: String = ed.table.duplicate_row(rid)
	if err != "":
		if pushed: ed._discard_snapshot()
		ed._say("⚠ " + err); ed.refresh(); return
	var nid := ""
	for existing in ed.table.row_ids():
		if not before.has(str(existing)): nid = str(existing)
	_reposition_last_row(ed, pos + 1)
	ed._break_sort_indicator()
	var cleared: bool = ed._reveal_row(nid) if nid != "" else false
	if nid != "":
		ed._follow_row(nid)
		ed._queue_focus(nid, 0)
	ed._log_history("duplicate row", "%s as %s" % [rid, nid])
	if _view_sorted(ed):
		ed._say("Duplicated %s as %s — the view sort by '%s' places the copy on screen.%s" % [
			rid, nid, ed._sort_label() if ed.has_method("_sort_label") else EditorText._column_label(ed.sort_col),
			" Search/filter cleared so it is visible." if cleared else ""])
	else:
		ed._say("Duplicated %s as %s.%s" % [rid, nid,
			" Search/filter cleared so it is visible." if cleared else ""])
	ed.refresh()

## Moving past the edge is a no-op in the table; snapshotting it
## anyway marked the table dirty and buried real edits under
## empty undo steps.
static func _move_row(ed, rid: String, dir: int) -> void:
	if ed._locked_refuse("moving a row"): return
	if dir == 0: return
	dir = 1 if dir > 0 else -1
	# Commit first (it may rename this row), then judge position:
	# checking the edge before committing moved nothing yet still
	# reported "Moved" for a row the rename had just replaced.
	var resolved = _resolve_row(ed, rid)
	if resolved == null: return
	rid = str(resolved)
	if _view_sorted(ed):
		# The shown order is the sort's, so swapping stored
		# neighbours changed nothing on screen while
		# reporting "Moved" and taking an undo step.
		ed._say("Rows are sorted by '%s' (view only) — moving %s would not change the shown order. Press Esc until the view sort clears, then move it." % [
			ed._sort_label() if ed.has_method("_sort_label") else EditorText._column_label(ed.sort_col), rid])
		return
	var pos := _row_position(ed, rid)
	if pos < 0:
		ed._say("⚠ No such row: %s (click a row first)." % rid)
		return
	# Swap with the next SHOWN row, not the stored neighbour:
	# under a filter/search the stored neighbour can be hidden,
	# so the move changed nothing on screen while reporting
	# "Moved". Hidden rows between the pair keep their places.
	# Distinct shown ids: the next shown occurrence of a
	# duplicate id is the same identity, so targeting it
	# moved the row onto itself and still said "Moved".
	var shown_ids: Array = []
	var shown_rows := 0
	for r in ed._filtered_rows():
		if r is Dictionary:
			shown_rows += 1
			var sid := str(r.get("id", ""))
			if not shown_ids.has(sid):
				shown_ids.append(sid)
	var at := shown_ids.find(rid)
	var target_pos := pos + dir
	if at >= 0:
		if at + dir < 0 or at + dir >= shown_ids.size():
			ed._say("%s is already the %s %srow." % [rid,
				"first" if dir < 0 else "last",
				"shown " if shown_rows != ed.table.rows.size()
					else ""])
			return
		target_pos = _row_position(ed, str(shown_ids[at + dir]))
	elif pos + dir < 0 or pos + dir >= ed.table.rows.size():
		ed._say("%s is already the %s row." % [rid, "first" if dir < 0 else "last"])
		return
	var pushed: bool = ed._snapshot()
	if target_pos == pos + dir:
		var err: String = ed.table.move_row(rid, dir)
		if err != "":
			if pushed: ed._discard_snapshot()
			ed._say("⚠ " + err)
			ed.refresh()
			return
	else:
		# Swap the pair's stored places, not remove/insert:
		# remove/insert shifted every hidden row between
		# them by one, so clearing the filter showed the
		# hidden rows had jumped past a shown neighbour.
		var row = ed.table.rows[pos]
		ed.table.rows[pos] = ed.table.rows[target_pos]
		ed.table.rows[target_pos] = row
		ed.table.emit_changed()
	ed._break_sort_indicator()
	ed._follow_row(rid)
	# Keep keyboard focus on the moved row so Alt+Up/Down can repeat.
	ed._queue_focus(rid, ed._focused_col if ed._focused_rid == rid else 0)
	ed._say("Moved %s %s." % [rid, "up" if dir < 0 else "down"])
	ed.refresh()

static func _move_column(ed, cn: String, dir: int) -> void:
	if ed._locked_refuse("moving a column"): return
	if dir == 0: return
	dir = 1 if dir > 0 else -1
	if _commit_refused(ed): return
	var pos: int = ed._column_position(cn)  # first definition, like the core
	if pos < 0:
		ed._say("⚠ No such column: " + cn)
		return
	# The category-filter jump below moves the column by
	# hand, past the core move_column duplicate-definition
	# refusal: moving the first definition past the second
	# would flip which one every reader resolves.
	var dup_issue: String = ed.table._duplicate_definition_issue(cn)
	if dup_issue != "":
		ed._say("⚠ " + dup_issue)
		return
	# Swap with the next SHOWN column, not the stored
	# neighbour: under a category filter the stored neighbour
	# can be hidden, so the move changed nothing on screen
	# while reporting "Moved". Hidden columns keep places.
	var shown_pos: Array = []
	for i in ed.table.columns.size():
		var c = ed.table.columns[i]
		if c is Dictionary and ed._column_visible(c):
			shown_pos.append(i)
	var at := shown_pos.find(pos)
	var target_pos := pos + dir
	if at >= 0:
		if at + dir < 0 or at + dir >= shown_pos.size():
			ed._say("%s is already the %s %scolumn." % [EditorText._column_label(cn, ed.table),
				"first" if dir < 0 else "last",
				"shown " if shown_pos.size() != ed.table.columns.size()
					else ""])
			return
		target_pos = int(shown_pos[at + dir])
	elif pos + dir < 0 or pos + dir >= ed.table.columns.size():
		ed._say("%s is already the %s column." % [EditorText._column_label(cn, ed.table), "first" if dir < 0 else "last"])
		return
	var pushed: bool = ed._snapshot()
	if target_pos == pos + dir:
		var err: String = ed.table.move_column(cn, dir)
		if err != "":
			if pushed: ed._discard_snapshot()
			ed._say("⚠ " + err)
			ed.refresh()
			return
	else:
		# Swap places like _move_row: remove/insert shifted
		# the hidden columns between the pair, breaking
		# the "hidden columns keep places" promise above.
		var col = ed.table.columns[pos]
		ed.table.columns[pos] = ed.table.columns[target_pos]
		ed.table.columns[target_pos] = col
		ed.table.emit_changed()
	if ed._focused_row_known() and ed.table.has_row(ed._focused_rid):
		# Focus follows the edited cell to its column's new index,
		# the id column (col 0) included.
		ed._queue_focus(ed._focused_rid,
			ed._focus_col_for(ed._focused_col_name) if ed._focused_col >= 1 else 0)
	ed._say("Moved column %s %s." % [EditorText._column_label(cn, ed.table), "left" if dir < 0 else "right"])
	ed.refresh()
