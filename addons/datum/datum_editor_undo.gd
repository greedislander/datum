@tool
extends RefCounted
## Undo/redo: snapshot push (with coalescing), discard of
## refused or unchanged edits, exact stored-value equality
## for no-op detection, focus preservation across rebuilds,
## and the undo/redo steps themselves. Static — the editor
## state it reads or replaces and the editor helpers it
## calls back into ride on the host passed by
## datum_editor.gd's same-name wrappers. The Undo/Redo button
## sync stays with the dialog sync helpers
## (datum_editor_dialogs.gd) behind ed._sync_undo_btns().
## Returns true if a snapshot was pushed. A non-empty key coalesces
## rapid repeats (color-picker drags) into a single undo step.
## Copies go through DatumTable._deep_copy_exact, not
## duplicate(true): cyclic corrupt cell values made
## duplicate(true) print engine recursion ERRORs on every
## edit; the exact copy bounds only cycles/>128 nesting to
## placeholders. The bounded _deep_copy must not be used
## here: its budget truncated valid huge tables (rows past
## ~1,221 of an array<struct<array>> table became
## "<truncated>"), so one Undo destroyed them.
static func _snapshot(ed, key: String = "") -> bool:
	ed._data_version += 1  # every edit path snapshots first (incl. coalesced drags)
	var now := Time.get_ticks_msec()
	# A Save inside the coalesce window splits the drag:
	# coalescing past it meant a re-pick of the saved
	# value dirtied the table with no change, and Undo
	# jumped over the saved state to before the drag.
	if key != "" and key == ed._snap_key \
			and now - ed._snap_time < 2000 \
			and ed._state_id != ed._saved_state_id:
		ed._snap_time = now
		ed._next_state_id += 1  # content is still changing under one undo step
		ed._state_id = ed._next_state_id
		ed._sync_dirty()
		return false
	ed._snap_key = key
	ed._snap_time = now
	# A new edit invalidates redo; the snapshot keeps the redo stack
	# so a refused edit (discarded snapshot) restores it untouched.
	# The sort indicator rides along: undoing a sort restored
	# the stored order but left the header arrow claiming the
	# rows were still sorted (and redoing an edit that had
	# cleared the arrow brought the claim back over unsorted
	# rows). Every snapshot carries the indicator that was
	# true for the rows it holds.
	# Column widths ride along too: rename/delete/duplicate
	# column move or mint a width entry keyed by column
	# name, so undoing the rename left the width under the
	# new name and the restored column lost its layout (and
	# a later column reusing the new name inherited it).
	# Checked rows ride along for _restore_selection: undoing
	# a delete/rename dropped the checks on the restored row
	# (refresh pruned the renamed id), so a bulk edit after
	# Undo silently acted on fewer rows than were checked.
	var snap := {"columns": DatumTable._deep_copy_exact(ed.table.columns), "rows": DatumTable._deep_copy_exact(ed.table.rows),
		"editor_meta": DatumTable._deep_copy_exact(ed.table.editor_meta),
		"col_widths": ed._col_widths.duplicate(),
		"table_name": ed.table.table_name,
		"sort_col": ed.sort_col, "has_sort": bool(ed._has_sort) if "_has_sort" in ed else ed.sort_col != "", "sort_asc": ed.sort_asc,
		"sort_view_only": ed._sort_view_only, "sort_by_row_id": bool(ed._sort_by_row_id) if "_sort_by_row_id" in ed else false,
		"filter_conditions": DatumTable._deep_copy_exact(ed.filter_conditions),
		"selected": ed.selected.duplicate(),
		"select_anchor": ed._select_anchor, "has_select_anchor": ed._has_select_anchor,
		"export_columns": ed._export_columns.duplicate(),
		"stats_col": ed.stats_col if "stats_col" in ed else "",
		"fill_target": ed.fill_target if "fill_target" in ed else "",
		"retype_target": ed.retype_target if "retype_target" in ed else "",
		"prop_filter": ed.row_editor_filter.text if ed.row_editor_filter else "",
		"dirty": ed.dirty, "state_id": ed._state_id, "redo": ed.redo_stack.duplicate()}
	ed.undo_stack.append(snap)
	if ed.undo_stack.size() > 50:
		# Remember the evicted oldest step: if this edit is then
		# refused or turns out a no-op, discarding its snapshot
		# must give the oldest step back instead of destroying
		# it for an edit that never happened.
		snap["_popped_undo"] = ed.undo_stack.pop_front()
	ed.redo_stack.clear()
	ed._next_state_id += 1
	ed._state_id = ed._next_state_id
	ed._sync_dirty()
	ed._sync_undo_btns()
	return true

## Undo a snapshot whose edit was refused, restoring the dirty flag.
static func _discard_snapshot(ed) -> void:
	if ed.undo_stack.is_empty(): return
	var snap: Dictionary = ed.undo_stack.pop_back()
	if snap.has("_popped_undo"):
		ed.undo_stack.push_front(snap["_popped_undo"])
	if snap.has("state_id"):
		ed._state_id = int(snap.state_id)
		ed._sync_dirty()
	else:
		ed.dirty = bool(snap.get("dirty", ed.dirty))
	if snap.has("redo"): ed.redo_stack = snap.redo
	ed._snap_key = ""
	ed._sync_undo_btns()

## Exact stored-value equality for no-op detection: type
## and float sign bit count, unlike semantic equality
## (0.0 == -0.0 and 5 == 5.0 there). A sign-only or
## draft-normalizing edit is a real edit — it changes
## what exports and what is stored — so it must dirty
## and take an undo step. var_to_bytes spells that
## exactly; callers pass scalars or exact/bounded copies
## (acyclic, placeholders in place), never raw cyclic
## corrupt containers. Dictionary key order counts: a
## reorder-only edit keeps its undo step, harmlessly.
static func _exact_same(a: Variant, b: Variant) -> bool:
	return var_to_bytes(a) == var_to_bytes(b)

## True when the table still equals the snapshot on top of the undo
## stack. Compared through the exact-copy form: a direct ==
## on cyclic corrupt values ERROR-spams "Max recursion reached"
## (the sort no-op check did exactly that), while both sides here
## carry "<circular>" placeholders and compare cleanly. Exact,
## not semantic: a bulk fill changing 0.0 to -0.0 (or an int
## draft to its float) discarded its snapshot as "unchanged"
## and restored the clean dirty flag over changed content.
static func _state_matches_snapshot(ed) -> bool:
	if ed.undo_stack.is_empty(): return false
	var snap: Dictionary = ed.undo_stack[ed.undo_stack.size() - 1]
	return ed.table.table_name == str(snap.get("table_name", ed.table.table_name)) \
		and _exact_same(DatumTable._deep_copy_exact(ed.table.columns),
			snap.get("columns")) \
		and _exact_same(DatumTable._deep_copy_exact(ed.table.rows),
			snap.get("rows")) \
		and (not snap.has("editor_meta")
			or _exact_same(DatumTable._deep_copy_exact(ed.table.editor_meta),
				snap.get("editor_meta")))

## An edit that changed nothing (Save Column untouched, Fill with
## the value every row already has, Bulk add 0…) must not dirty
## the table or bury real edits under an empty undo step — the
## same rule sort already followed. Returns true when discarded.
## Only valid right after _snapshot() returned true (the top of
## the stack is then this edit's snapshot, not an older one).
static func _discard_if_unchanged(ed, pushed: bool) -> bool:
	# pushed=false only from a coalesced snapshot: a drag
	# that returns to its starting value is no edit at
	# all, so its snapshot (and the redo it parked) goes
	# back instead of leaving false dirty + an empty step.
	if (pushed or ed._snap_key != "") \
			and _state_matches_snapshot(ed):
		_discard_snapshot(ed)
		return true
	return false

## Targeted twin of _discard_if_unchanged for one-cell
## edits (color drags): the generic check deep-copies the
## whole table, which per drag tick on a big table is the
## lag coalescing exists to avoid. The snapshot cell and
## the current cell decide: equal means the drag is back
## where it started (or never moved), so the snapshot —
## and the redo it parked — goes back. A cell missing in
## the snapshot materialized its default: a real edit.
static func _discard_if_cell_restored(ed, pushed: bool,
		rid: String, cn: String) -> bool:
	if ed.undo_stack.is_empty():
		return false
	if not pushed and ed._snap_key == "":
		return false
	var snap: Dictionary = ed.undo_stack[ed.undo_stack.size() - 1]
	var snap_rows = snap.get("rows")
	if not (snap_rows is Array):
		return false
	var snap_val: Variant = null
	var snap_has := false
	for r in snap_rows:
		if r is Dictionary \
				and DatumTable._name_text(r.get("id", "")) == rid:
			var vals = r.get("values")
			if vals is Dictionary and vals.has(cn):
				snap_val = vals[cn]
				snap_has = true
			break
	if not snap_has:
		return false
	var cur_row: Dictionary = ed.table._lookup_row(rid)
	var cur_vals = cur_row.get("values")
	if not (cur_vals is Dictionary) or not cur_vals.has(cn):
		return false
	if _exact_same(DatumTable._deep_copy_exact(snap_val),
			DatumTable._deep_copy_exact(cur_vals[cn])):
		_discard_snapshot(ed)
		return true
	return false

## Keep the editing position across a grid rebuild (undo/redo/
## delete): without it focus fell back to an unrelated cell.
static func _preserve_focus_pos(ed) -> void:
	if ed._focus_in_panel and ed._focused_row_known() and ed.table \
			and ed.table.has_row(ed._focused_rid):
		ed._queue_focus(ed._focused_rid, ed._focused_col, true)
		ed._pending_focus_preserve = true
		# Shown position too: if this step deletes the row
		# (Delete row, Redo of a delete), refresh lands on
		# the neighbour there instead of leaving a ghost
		# focused id (see refresh's pending-focus heal).
		if ed._row_local.has(ed._focused_rid):
			ed._pending_focus_pos = [
				int(ed._row_local[ed._focused_rid]), ed._focused_col]
	elif ed._focused_row_known() and ed._row_local.has(ed._focused_rid):
		ed._pending_focus_pos = [int(ed._row_local[ed._focused_rid]), ed._focused_col]
		ed._pending_focus_preserve = true

## Checked rows across an undo/redo step. Checks on rows that
## still exist are kept as they are now (checking rows after an
## edit, then undoing that edit, must not uncheck them), and a
## row that only exists again because of this step (undo of a
## delete or rename, redo of an add or rename) gets its check
## back when it was checked in the snapshot being restored.
## Refresh still prunes checks naming rows that are gone.
static func _restore_selection(ed, snap: Dictionary,
		before_ids: Dictionary) -> void:
	if not (snap.get("selected") is Dictionary):
		return
	var restored := {}
	for rid in ed.table.row_ids():
		restored[str(rid)] = true
	var kept := {}
	for rid in ed.selected:
		if restored.has(str(rid)):
			kept[str(rid)] = true
	for rid in snap.selected:
		if restored.has(str(rid)) \
				and not before_ids.has(str(rid)):
			kept[str(rid)] = true
	ed.selected = kept

## The Shift+click anchor across an undo/redo step, like
## the checks above: refresh prunes an anchor whose row is
## gone (a recreated id must not revive it), so undoing
## the delete/rename that took the row away restores the
## anchor from the snapshot. A live anchor is kept as is.
static func _restore_anchor(ed, snap: Dictionary,
		before_ids: Dictionary) -> void:
	if not snap.has("select_anchor"):
		return
	if ed._has_select_anchor and ed.table.has_row(ed._select_anchor):
		return
	var anchor := str(snap.select_anchor)
	if bool(snap.get("has_select_anchor", false)) \
			and ed.table.has_row(anchor) \
			and not before_ids.has(anchor):
		ed._select_anchor = anchor
		ed._has_select_anchor = true

static func _row_id_set(ed) -> Dictionary:
	var out := {}
	for rid in ed.table.row_ids():
		out[str(rid)] = true
	return out

static func undo(ed) -> void:
	if ed._locked_refuse("undo"): return
	# Commit first: refresh() at the end would otherwise commit the
	# typed edit onto the RESTORED table, clearing the redo stack
	# the undo just created. Committing first makes Undo revert the
	# typed edit, exactly as clicking the Undo button does (its
	# focus-exit commits before the press).
	ed._commit_focused()
	if ed._nav_suppressed:
		# Refused commit: reverting another edit over it
		# buried the refusal and rebuilt the bad cell away.
		ed._nav_suppressed = false
		return
	if ed.undo_stack.is_empty(): ed._say("Nothing to undo."); return
	_preserve_focus_pos(ed)
	ed.redo_stack.append({"columns": DatumTable._deep_copy_exact(ed.table.columns), "rows": DatumTable._deep_copy_exact(ed.table.rows),
		"editor_meta": DatumTable._deep_copy_exact(ed.table.editor_meta),
		"col_widths": ed._col_widths.duplicate(),
		"table_name": ed.table.table_name, "state_id": ed._state_id,
		"sort_col": ed.sort_col, "has_sort": bool(ed._has_sort) if "_has_sort" in ed else ed.sort_col != "", "sort_asc": ed.sort_asc,
		"sort_view_only": ed._sort_view_only, "sort_by_row_id": bool(ed._sort_by_row_id) if "_sort_by_row_id" in ed else false,
		"filter_conditions": DatumTable._deep_copy_exact(ed.filter_conditions),
		"selected": ed.selected.duplicate(),
		"select_anchor": ed._select_anchor, "has_select_anchor": ed._has_select_anchor,
		"export_columns": ed._export_columns.duplicate(),
		"stats_col": ed.stats_col if "stats_col" in ed else "",
		"fill_target": ed.fill_target if "fill_target" in ed else "",
		"retype_target": ed.retype_target if "retype_target" in ed else "",
		"prop_filter": ed.row_editor_filter.text if ed.row_editor_filter else ""})
	if ed.redo_stack.size() > 50: ed.redo_stack.pop_front()
	var before_ids := _row_id_set(ed)
	var before_names := {}
	for cn in ed.table.column_names(): before_names[str(cn)] = true
	var snap: Dictionary = ed.undo_stack.pop_back()
	ed.table.columns = snap.columns; ed.table.rows = snap.rows
	_restore_selection(ed, snap, before_ids)
	_restore_anchor(ed, snap, before_ids)
	if snap.has("editor_meta") and snap.editor_meta is Dictionary:
		ed.table.editor_meta = snap.editor_meta
	if snap.has("col_widths") and snap.col_widths is Dictionary:
		ed._col_widths = (snap.col_widths as Dictionary).duplicate()
		ed._stash_widths()
	ed._adopt_meta_cond_rules()
	if snap.has("table_name"): ed.table.table_name = str(snap.table_name)
	if snap.has("sort_col"):
		ed.sort_col = str(snap.sort_col)
		if "_has_sort" in ed:
			ed._has_sort = bool(snap.get("has_sort", ed.sort_col != ""))
		ed.sort_asc = bool(snap.get("sort_asc", true))
		ed._sort_view_only = bool(snap.get("sort_view_only", false))
		if "_sort_by_row_id" in ed:
			ed._sort_by_row_id = bool(snap.get("sort_by_row_id", false))
	# The filter rides along like the sort indicator: undoing a
	# column rename/delete restored the column but refresh had
	# already pruned the filter naming it, so the view silently
	# widened to every row. Restoring the snapshot's filter
	# (which matches the restored schema) keeps the view.
	if snap.has("filter_conditions") and snap.filter_conditions is Array:
		ed.filter_conditions = snap.filter_conditions
		ed._sync_filter_btn()
	# The remembered export set names columns: a rename
	# rewrites it, so undo/redo must carry it back/forth
	# or the next export silently drops the column.
	if snap.has("export_columns") \
			and snap.export_columns is Array:
		ed._export_columns = snap.export_columns.duplicate()
	# Stats/fill targets ride along for the same reason:
	# rename rewrites them and delete clears them, so
	# undo/redo must carry the name that matches the
	# restored schema, not the one from the other side.
	if snap.has("stats_col") and "stats_col" in ed:
		ed.stats_col = str(snap.stats_col)
	if snap.has("fill_target") and "fill_target" in ed:
		ed.fill_target = str(snap.fill_target)
	# Retype target rides along like stats/fill (it was
	# the one dialog target left behind: undoing a rename
	# left it naming the renamed-away column). The Row
	# Editor property filter rides along too, restored
	# only when this step took its column away.
	if snap.has("retype_target") and "retype_target" in ed:
		ed.retype_target = str(snap.retype_target)
	if snap.has("prop_filter"):
		ed._restore_prop_filter(str(snap.prop_filter), before_names)
	ed._data_version += 1
	if snap.has("state_id"):
		ed._state_id = int(snap.state_id)
		ed._sync_dirty()
	else:
		ed.dirty = true
	ed._snap_key = ""
	ed._sync_undo_btns()
	ed._log_history("undo", ed.table.table_name)
	ed.refresh()
	# Lock/rules take no undo step, so the snapshot meta
	# restored above can disagree with the live lock/rule
	# list (a rule added/removed after the snapshot, a
	# dead column's rule pruned by refresh). Re-sync meta
	# from live or a door that serializes the table as-is
	# (Export .datum) silently loses/resurrects a rule.
	if ed.has_method("_write_editor_meta"):
		ed._write_editor_meta()
	ed._say("Undone.")

static func redo(ed) -> void:
	if ed._locked_refuse("redo"): return
	ed._commit_focused()  # a typed edit is a new edit: it clears redo
	if ed._nav_suppressed:
		ed._nav_suppressed = false
		return  # refused commit: stay on the bad cell
	if ed.redo_stack.is_empty(): ed._say("Nothing to redo."); return
	_preserve_focus_pos(ed)
	ed.undo_stack.append({"columns": DatumTable._deep_copy_exact(ed.table.columns), "rows": DatumTable._deep_copy_exact(ed.table.rows),
		"editor_meta": DatumTable._deep_copy_exact(ed.table.editor_meta),
		"col_widths": ed._col_widths.duplicate(),
		"table_name": ed.table.table_name,
		"sort_col": ed.sort_col, "has_sort": bool(ed._has_sort) if "_has_sort" in ed else ed.sort_col != "", "sort_asc": ed.sort_asc,
		"sort_view_only": ed._sort_view_only, "sort_by_row_id": bool(ed._sort_by_row_id) if "_sort_by_row_id" in ed else false,
		"filter_conditions": DatumTable._deep_copy_exact(ed.filter_conditions),
		"selected": ed.selected.duplicate(),
		"select_anchor": ed._select_anchor, "has_select_anchor": ed._has_select_anchor,
		"export_columns": ed._export_columns.duplicate(),
		"stats_col": ed.stats_col if "stats_col" in ed else "",
		"fill_target": ed.fill_target if "fill_target" in ed else "",
		"retype_target": ed.retype_target if "retype_target" in ed else "",
		"prop_filter": ed.row_editor_filter.text if ed.row_editor_filter else "",
		"dirty": ed.dirty, "state_id": ed._state_id, "redo": []})
	if ed.undo_stack.size() > 50: ed.undo_stack.pop_front()
	var before_ids := _row_id_set(ed)
	var before_names := {}
	for cn in ed.table.column_names(): before_names[str(cn)] = true
	var snap: Dictionary = ed.redo_stack.pop_back()
	ed.table.columns = snap.columns; ed.table.rows = snap.rows
	_restore_selection(ed, snap, before_ids)
	_restore_anchor(ed, snap, before_ids)
	if snap.has("editor_meta") and snap.editor_meta is Dictionary:
		ed.table.editor_meta = snap.editor_meta
	if snap.has("col_widths") and snap.col_widths is Dictionary:
		ed._col_widths = (snap.col_widths as Dictionary).duplicate()
		ed._stash_widths()
	ed._adopt_meta_cond_rules()
	if snap.has("table_name"): ed.table.table_name = str(snap.table_name)
	if snap.has("sort_col"):
		ed.sort_col = str(snap.sort_col)
		if "_has_sort" in ed:
			ed._has_sort = bool(snap.get("has_sort", ed.sort_col != ""))
		ed.sort_asc = bool(snap.get("sort_asc", true))
		ed._sort_view_only = bool(snap.get("sort_view_only", false))
		if "_sort_by_row_id" in ed:
			ed._sort_by_row_id = bool(snap.get("sort_by_row_id", false))
	# The filter rides along like the sort indicator: undoing a
	# column rename/delete restored the column but refresh had
	# already pruned the filter naming it, so the view silently
	# widened to every row. Restoring the snapshot's filter
	# (which matches the restored schema) keeps the view.
	if snap.has("filter_conditions") and snap.filter_conditions is Array:
		ed.filter_conditions = snap.filter_conditions
		ed._sync_filter_btn()
	# The remembered export set names columns: a rename
	# rewrites it, so undo/redo must carry it back/forth
	# or the next export silently drops the column.
	if snap.has("export_columns") \
			and snap.export_columns is Array:
		ed._export_columns = snap.export_columns.duplicate()
	# Stats/fill targets ride along for the same reason:
	# rename rewrites them and delete clears them, so
	# undo/redo must carry the name that matches the
	# restored schema, not the one from the other side.
	if snap.has("stats_col") and "stats_col" in ed:
		ed.stats_col = str(snap.stats_col)
	if snap.has("fill_target") and "fill_target" in ed:
		ed.fill_target = str(snap.fill_target)
	# Retype target rides along like stats/fill (it was
	# the one dialog target left behind: undoing a rename
	# left it naming the renamed-away column). The Row
	# Editor property filter rides along too, restored
	# only when this step took its column away.
	if snap.has("retype_target") and "retype_target" in ed:
		ed.retype_target = str(snap.retype_target)
	if snap.has("prop_filter"):
		ed._restore_prop_filter(str(snap.prop_filter), before_names)
	ed._data_version += 1
	if snap.has("state_id"):
		ed._state_id = int(snap.state_id)
		ed._sync_dirty()
	else:
		ed.dirty = true
	ed._snap_key = ""
	ed._sync_undo_btns()
	ed._log_history("redo", ed.table.table_name)
	ed.refresh()
	# Lock/rules take no undo step, so the snapshot meta
	# restored above can disagree with the live lock/rule
	# list (a rule added/removed after the snapshot, a
	# dead column's rule pruned by refresh). Re-sync meta
	# from live or a door that serializes the table as-is
	# (Export .datum) silently loses/resurrects a rule.
	if ed.has_method("_write_editor_meta"):
		ed._write_editor_meta()
	ed._say("Redone.")
