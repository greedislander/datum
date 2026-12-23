@tool
extends RefCounted
## Row-id rename: renaming a row, scanning the project
## for ref columns that point at it, the rewrite preview
## dialog, and applying or cancelling the rewrite across
## the referencing tables. Static — the editor state it
## reads or replaces and the editor helpers it calls back
## into ride on the host passed by datum_editor.gd's
## same-name wrappers. The scan/preview text helpers live
## in datum_editor_text.gd and the preview dialog rendering
## in datum_editor_dialogs.gd. Native editor theme only.

const EditorText := preload("datum_editor_text.gd")
const EditorDialogs := preload("datum_editor_dialogs.gd")

## Rename a row id. When this table is saved, the project is
## first scanned for tables whose ref columns point at it; if
## any cell references the old id (or rewriting is blocked, or
## a referencing table is open elsewhere with different
## contents), a preview dialog offers rewrite+save, rename
## only, or cancel — nothing changes until the user chooses.
## With no references the rename applies immediately.
## Returns "" when applied or previewed, else the
## refusal (the row-menu dialog shows it in place).
static func _rename_row(ed, old_id: String, new_id: String,
		from_dialog: bool = false) -> String:
	if ed._locked_refuse("renaming a row"):
		return "Workspace is locked — unlock to edit."
	var trimmed := new_id.strip_edges()
	if trimmed == old_id:
		if from_dialog:
			return "Row is already named '%s'." % ed._display_id(old_id)
		ed.refresh()
		return ""
	# Refusals first, mirroring rename_row: scanning the
	# project for a rename that cannot happen helps nobody.
	if trimmed.is_empty():
		return _rename_refused(ed, "Row id is empty", old_id, from_dialog)
	if not ed.table.has_row(old_id):
		return _rename_refused(ed, "No such row: " + old_id,
			old_id, from_dialog)
	if ed.table.has_row(trimmed):
		return _rename_refused(ed, "Duplicate row id: " + trimmed,
			old_id, from_dialog)
	# Ids are keys, not labels: Unreal's FName row names
	# compare case-insensitively, so Sword/sword cannot
	# coexist there. Here they could, and every lookup,
	# ref cell and generated enum then had to guess which
	# one a typed name meant. Refuse a case-variant of a
	# different row (recasing the same row stays allowed).
	for existing in ed.table.row_ids():
		var other := str(existing)
		if other != old_id \
				and DatumText._identity_key(other) == DatumText._identity_key(trimmed):
			return _rename_refused(ed,
				"Row id '%s' differs only by case or unicode composition from '%s' — ids are case-insensitive keys" % [trimmed, other],
				old_id, from_dialog)
	if ed.path.is_empty() or old_id.is_empty() \
			or old_id != old_id.strip_edges():
		# Never saved: no ref column can name this table by
		# path/uid, so there is nothing to discover. A padded
		# or empty id likewise cannot be referenced (ref cells
		# coerce stripped). Rename locally, and say why when
		# ref cells here might have suggested otherwise.
		var note := ""
		if ed.path.is_empty() and _ref_cells_hold(ed, ed.table, old_id):
			note = " This table is not saved yet, so no other table can reference it by path, and ref cells were not rewritten."
		elif old_id != old_id.strip_edges():
			note = " Ref cells cannot reference an id with surrounding spaces, so none were rewritten."
		return _plain_rename_row(ed, old_id, trimmed, note, from_dialog)
	var plan := _rename_refs_plan(ed, old_id, trimmed)
	if not bool(plan["needs_dialog"]):
		return _plain_rename_row(ed, old_id, trimmed,
			str(plan["note"]), from_dialog)
	ed._rename_refs_pending = plan
	# Enter in the id cell must not also move down past the
	# modal preview (see _wire_nav).
	ed._nav_suppressed = true
	if from_dialog and ed.rename_row_dialog:
		# The preview is the next exclusive window: it
		# must wait for this dialog's fade-out hide, or
		# Godot refuses it ("already has another
		# exclusive child") and the preview never shows.
		ed._animate_dialog_out(ed.rename_row_dialog)
		ed._after_dialog_hidden(ed.rename_row_dialog,
			func(): _show_rename_refs_dialog(ed, plan))
	else:
		_show_rename_refs_dialog(ed, plan)
	return ""

static func _rename_refused(ed, msg: String, old_id: String,
		from_dialog: bool) -> String:
	if from_dialog:
		return msg
	ed._nav_suppressed = true
	ed._say("⚠ " + msg)
	ed._queue_focus(old_id, 0, ed._op_in_panel(old_id))
	ed.refresh()
	return msg

## Plain rename: this table only, one undo step.
static func _plain_rename_row(ed, old_id: String, new_id: String,
		note: String, from_dialog: bool) -> String:
	var pushed: bool = ed._snapshot()
	var err: String = ed.table.rename_row(old_id, new_id)
	if err != "":
		if pushed: ed._discard_snapshot()
		return _rename_refused(ed, err, old_id, from_dialog)
	_follow_renamed_row(ed, old_id, new_id)
	ed._log_history("rename row", "%s to %s" % [old_id, new_id])
	ed._say("Renamed row %s to %s.%s" % [old_id, new_id, note])
	# Keep focus on the renamed id so Enter-rename-Tab flows on,
	# in the surface the rename was typed in.
	ed._queue_focus(new_id, 0, ed._op_in_panel(old_id))
	ed.refresh()
	return ""

## Selection / focus / range anchor follow the row's identity
## across a rename; otherwise they point at a vanished id.
static func _follow_renamed_row(ed, old_id: String, new_id: String) -> void:
	ed._break_sort_indicator("id", true)
	if ed.selected.has(old_id):
		ed.selected.erase(old_id)
		ed.selected[new_id] = true
	if ed._focused_row_known() and ed._focused_rid == old_id:
		ed._focused_rid = new_id
	if (ed._has_select_anchor or old_id != "") and ed._select_anchor == old_id:
		ed._select_anchor = new_id
		ed._has_select_anchor = true

static func _is_ref_column(c: Dictionary) -> bool:
	return EditorText._is_ref_column(c)

static func _ref_cells_hold(ed, t: DatumTable, old_id: String) -> bool:
	return EditorText._ref_cells_hold(t, old_id)

static func _coerced_holds(value: Variant, is_array: bool,
		old_id: String) -> bool:
	return EditorText._coerced_holds(value, is_array, old_id)

static func _table_points_here(ed, t: DatumTable, self_key: String,
		self_uid: String = "") -> bool:
	return EditorText._table_points_here(t, self_key, self_uid)

static func _contents_equal(a: DatumTable, b: DatumTable) -> bool:
	return EditorText._contents_equal(a, b)

static func _scan_referrers(ed) -> Dictionary:
	return EditorText._scan_referrers(ed.path)

static func _preview_copy(ed, t: DatumTable) -> DatumTable:
	return EditorText._preview_copy(t)

static func _preview_rename(ed, old_id: String, new_id: String,
		referrers: Array) -> Dictionary:
	return EditorText._preview_rename(ed.table, ed.path, old_id, new_id, referrers)

## Scan + preview into one plan for the dialog (or a fast
## path note when nothing references the id). Diverged
## candidates are previewed separately: they are reported
## when they hold the id, but never block or join the apply
## set, so one table open elsewhere cannot veto rewriting
## the rest.
static func _rename_refs_plan(ed, old_id: String, new_id: String) -> Dictionary:
	var scan := _scan_referrers(ed)
	var entries: Array = []
	var skipped: Array = []
	for cand in scan["candidates"]:
		if bool(cand["diverged"]):
			var sp := _preview_rename(ed, old_id, new_id, [cand])
			# Early core refusals (duplicate/missing id) return
			# no per-table plan; counts are zero, error speaks.
			var info: Dictionary = sp["tables"][1] \
				if (sp["tables"] as Array).size() > 1 \
				else {"cells": 0, "elements": 0, "defaults": 0}
			var holds := int(info["cells"]) > 0 \
				or int(info["defaults"]) > 0 \
				or str(sp["error"]) != ""
			if holds:
				skipped.append({"path": cand["path"],
					"table_name": cand["table_name"],
					"cells": int(info["cells"]),
					"elements": int(info["elements"]),
					"defaults": int(info["defaults"]),
					"error": str(sp["error"])})
		else:
			entries.append(cand)
	var preview := _preview_rename(ed, old_id, new_id, entries)
	var preview_tables: Array = preview["tables"]
	for i in entries.size():
		var info: Dictionary = preview_tables[i + 1] \
			if preview_tables.size() > i + 1 \
			else {"cells": 0, "elements": 0, "defaults": 0,
				"rows": []}
		entries[i]["cells"] = int(info["cells"])
		entries[i]["elements"] = int(info["elements"])
		entries[i]["defaults"] = int(info["defaults"])
		entries[i]["rows"] = info["rows"]
	var self_info: Dictionary = preview_tables[0] \
		if not preview_tables.is_empty() \
		else {"cells": 0, "elements": 0, "defaults": 0, "rows": []}
	var blocking := "" if bool(preview["renamed"]) \
		else str(preview["error"])
	if blocking == "" and not bool(preview["renamed"]):
		blocking = "Rename refused."
	var total_cells := int(preview["rewritten_cells"])
	var total_defaults := int(preview["default_rewrites"])
	var needs_dialog := blocking != "" or total_cells > 0 \
		or total_defaults > 0 or not skipped.is_empty()
	var note := ""
	if not needs_dialog:
		var bits: Array = []
		if not (preview["excluded"] as Array).is_empty():
			bits.append("%d %s in referencing tables could not be checked (corrupt data; Validate lists problems)" % [(preview["excluded"] as Array).size(), ed._plural((preview["excluded"] as Array).size(), "reference", "references")])
		for n in scan["notes"]:
			bits.append(str(n))
		if not bits.is_empty():
			note = " ⚠ Scan incomplete: " + "; ".join(bits) \
				+ " — Validate flags any dangling refs."
	var self_diverged := false
	if ResourceLoader.has_cached(ed.path):
		var cached_self := ResourceLoader.load(ed.path, "",
			ResourceLoader.CACHE_MODE_REUSE) as DatumTable
		self_diverged = cached_self != null \
			and not is_same(cached_self, ed.table) \
			and not _contents_equal(cached_self, ed.table)
	return {"old": old_id, "new": new_id, "entries": entries,
		"skipped": skipped, "self_info": self_info,
		"blocking": blocking, "issues": preview["issues"],
		"excluded": preview["excluded"],
		"total_cells": total_cells,
		"total_elements": int(preview["rewritten_elements"]),
		"total_defaults": total_defaults,
		"notes": scan["notes"], "needs_dialog": needs_dialog,
		"note": note, "self_diverged": self_diverged}

static func _rename_refs_text(ed, plan: Dictionary) -> String:
	return EditorText._rename_refs_text(ed.path, ed.dirty, plan)

static func _show_rename_refs_dialog(ed, plan: Dictionary) -> void:
	EditorDialogs._show_rename_refs_dialog(ed.path, ed.dirty, ed.rename_refs_dialog,
		ed.rename_refs_label, ed.rename_refs_only_btn, plan)
	# One referencing cell is not a fixed 620x380 box.
	ed._size_report(ed.rename_refs_label, ed.rename_refs_label.text)
	ed.rename_refs_dialog.reset_size()

static func _on_rename_refs_canceled(ed) -> void:
	var plan: Dictionary = ed._rename_refs_pending
	ed._rename_refs_pending = {}
	ed._say("Rename cancelled — nothing changed.")
	if not plan.is_empty() and ed.table.has_row(str(plan["old"])):
		ed._queue_focus(str(plan["old"]), 0)
	ed.refresh()

static func _on_rename_refs_only(ed) -> void:
	var plan: Dictionary = ed._rename_refs_pending
	ed._rename_refs_pending = {}
	ed._animate_dialog_out(ed.rename_refs_dialog)
	if plan.is_empty():
		return
	_plain_rename_row(ed, str(plan["old"]), str(plan["new"]),
		" ⚠ Referencing cells in other tables still say '%s' and now dangle — Validate flags them." % ed._display_id(str(plan["old"])),
		false)

static func _rename_refs_abort(ed, msg: String) -> void:
	EditorDialogs._rename_refs_abort(ed.rename_refs_dialog, ed.rename_refs_label,
		ed.rename_refs_only_btn, msg)

static func _on_rename_refs_confirmed(ed) -> void:
	if ed.rename_refs_dialog.get_ok_button().disabled:
		return
	var plan: Dictionary = ed._rename_refs_pending
	if plan.is_empty():
		ed._animate_dialog_out(ed.rename_refs_dialog)
		return
	# Re-verify the preview against disk: the dialog may have
	# sat open while a listed file changed (external tool, a
	# save from the Inspector). Never silently overwrite that.
	var targets: Array = []
	for entry in plan["entries"]:
		var p := str(entry["path"])
		if FileAccess.get_md5(p) != str(entry["md5"]):
			_rename_refs_abort(ed, "%s changed on disk since the preview." % p)
			return
		var disk := ResourceLoader.load(p, "",
			ResourceLoader.CACHE_MODE_IGNORE) as DatumTable
		if not disk:
			_rename_refs_abort(ed, "%s could not be reloaded." % p)
			return
		if ResourceLoader.has_cached(p):
			var cached := ResourceLoader.load(p, "",
				ResourceLoader.CACHE_MODE_REUSE) as DatumTable
			if not cached or not _contents_equal(cached, disk):
				_rename_refs_abort(ed, "%s is now open elsewhere with different contents." % p)
				return
			# Mutate the cached copy so the Inspector and any
			# other holder see the rewrite, not a stale table.
			targets.append(cached)
		else:
			targets.append(disk)
	if not ed.table.has_row(str(plan["old"])) \
			or ed.table.has_row(str(plan["new"])):
		_rename_refs_abort(ed, "this table changed since the preview.")
		return
	var pushed: bool = ed._snapshot()
	var res: Dictionary = ed.table.rename_row_everywhere(
		str(plan["old"]), str(plan["new"]), targets)
	if not bool(res["renamed"]):
		if pushed: ed._discard_snapshot()
		_rename_refs_abort(ed, str(res["error"]))
		return
	ed._rename_refs_pending = {}
	ed._animate_dialog_out(ed.rename_refs_dialog)
	# Save every mutated file. A failure leaves that file's
	# refs dangling on disk; name it exactly instead of
	# implying the whole rewrite landed.
	var saved_files := 0
	var failed: Array = []
	for i in targets.size():
		var info: Dictionary = res["tables"][i + 1]
		if int(info["cells"]) == 0 and int(info["defaults"]) == 0:
			continue
		var err := DatumTable._save_resource_atomic(targets[i],
			str(plan["entries"][i]["path"]))
		if err == OK:
			saved_files += 1
		else:
			failed.append("%s (%s)" % [plan["entries"][i]["path"], error_string(err)])
	var self_err := DatumTable._save_resource_atomic(ed.table, ed.path)
	if self_err == OK:
		ed._mark_saved()
		if ed.table.resource_path != ed.path:
			ed.table.take_over_path(ed.path)
		ed._stash_widths()
	else:
		failed.append("%s (%s)" % [ed.path, error_string(self_err)])
	_follow_renamed_row(ed, str(plan["old"]), str(plan["new"]))
	ed._queue_focus(str(plan["new"]), 0)
	ed.refresh()
	# Claim only the saves that landed: a failed self /
	# referencing save still read "saved … and this
	# table" over the warning appended below.
	var saved_what := ""
	if saved_files > 0 and self_err == OK:
		saved_what = ", saved %d referencing %s and this table" % [
			saved_files, ed._plural(saved_files, "file", "files")]
	elif saved_files > 0:
		saved_what = ", saved %d referencing %s" % [
			saved_files, ed._plural(saved_files, "file", "files")]
	elif self_err == OK:
		saved_what = ", saved this table"
	var msg := "%s Renamed row %s to %s; rewrote %d %s and %d %s%s. Undo reverts only this table." % ["✓" if failed.is_empty() else "⚠", plan["old"], plan["new"], int(res["rewritten_cells"]), ed._plural(int(res["rewritten_cells"]), "cell", "cells"), int(res["default_rewrites"]), ed._plural(int(res["default_rewrites"]), "default", "defaults"), saved_what]
	if not (plan["skipped"] as Array).is_empty():
		msg += " ⚠ %d skipped %s still reference '%s'." % [(plan["skipped"] as Array).size(), ed._plural((plan["skipped"] as Array).size(), "table", "tables"), ed._display_id(str(plan["old"]))]
	if not (res["excluded"] as Array).is_empty():
		msg += " ⚠ %d %s were left untouched (corrupt data)." % [(res["excluded"] as Array).size(), ed._plural((res["excluded"] as Array).size(), "reference", "references")]
	if not failed.is_empty():
		msg += " ⚠ Could not save: " + "; ".join(failed) \
			+ " — refs there still say '%s' on disk; fix the cause and rename back and forth, or edit by hand." % ed._display_id(str(plan["old"]))
	ed._say(msg)
