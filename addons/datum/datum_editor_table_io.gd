@tool
extends RefCounted
const EditorText := preload("datum_editor_text.gd")
## Table file I/O: duplicate/adopt/open/save a table,
## export rows (CSV/JSON) with their scope capture,
## import kind sniffing and reading, merge with diff
## preview (confirm/cancel, re-merge, source watch
## hand-off), .datum export, and the shared file-dialog
## pick handler. Static — the editor state it reads or
## replaces and the editor helpers it calls back into
## ride on the host passed by datum_editor.gd's same-name
## wrappers. The formats themselves live in the core
## (datum_io.gd / datum_csv.gd / datum_table.gd).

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

## touched, so no discard confirmation is needed.
static func duplicate_table(ed) -> void:
	if _commit_refused(ed): return
	var copy = ed.table.duplicate_table()
	var widths = ed._col_widths.duplicate()  # same schema: keep the layout
	var rules = DatumTable._deep_copy(ed.cond_rules)
	ed._reset_state()
	ed._col_widths = widths
	ed.cond_rules = rules  # view rules travel; the copy starts unlocked
	ed.table = copy; ed.path = ""; ed.dirty = true
	ed._write_editor_meta()  # copy meta matches: unlocked, rules kept
	ed._land_first_cell()
	ed._show_editor()
	ed.refresh()
	ed._say("Duplicated as '%s' (unsaved copy — Save As… to keep it; the original file is unchanged)." % ed.table.table_name)

## Plugin hand-over: edit this exact resource object (it may
## carry in-memory changes its file does not have, so no
## reload). Same per-table restore as open_table — widths,
## lock and conditional rules from the table's editor_meta /
## saved path. The plugin's old hand-over restored widths
## only, so a locked table opened unlocked and its next save
## wrote the lock away. Dirty by definition: the object
## differs from disk (or has no file yet).
static func adopt_table(ed, t: DatumTable) -> void:
	ed._reset_state()
	ed.table = t
	ed.path = EditorText._canonical_table_path(t.resource_path)
	ed._restore_widths()
	ed._restore_table_prefs()
	ed.dirty = true
	ed._show_editor()  # explicit browser must not hide the hand-over
	ed.refresh()
	ed._say("Opened %s%s" % [
		ed.path if ed.path != "" else t.table_name,
		" 🔒 (locked — unlock to edit)" if ed.locked else ""])

## Content decides, not the extension: a .datum renamed
## .csv still merges (its DATM bytes read through
## from_binary — load_binary itself refuses a non-.datum
## path by name), while a .tres renamed .csv is refused
## cleanly by name instead of reaching ResourceLoader,
## which answered a wrong-extension text resource with
## engine ERROR spam and a bare null. The same guard keeps
## a missing/corrupt/scene file out of ResourceLoader:
## only a [gd_resource head under .tres and an RSRC head
## under .res (the pairings Godot saves) reach it.
static func _load_table_file(ed, p: String) -> DatumTable:
	ed._load_table_error = ""
	var ext := p.get_extension().to_lower()
	var f := FileAccess.open(p, FileAccess.READ)
	if not f:
		ed._load_table_error = "Cannot read %s: %s" % [p,
			error_string(FileAccess.get_open_error())]
		return null
	var head := f.get_buffer(mini(int(f.get_length()), 4096))
	var magic := head.slice(0, 4).get_string_from_ascii() \
		if head.size() >= 4 else ""
	if magic == "DATM":
		f.seek(0)
		var bytes := f.get_buffer(f.get_length())
		f.close()
		var res := DatumTable.from_binary(bytes)
		if res.table == null:
			ed._load_table_error = str(res.error)
		return res.table
	f.close()
	if ext == "datum":
		# Named .datum but not DATM bytes: the core refusal
		# names the corruption, no engine spam.
		var res := DatumTable.load_binary(p)
		if res.table == null:
			ed._load_table_error = str(res.error)
		return res.table
	if magic == "RSRC":
		if ext != "res":
			ed._load_table_error = "%s is a binary Godot " \
				% p + "resource (.res) named .%s — rename " \
				% ext + "it back to .res first; nothing " \
				+ "was loaded."
			return null
		return ResourceLoader.load(p, "",
			ResourceLoader.CACHE_MODE_IGNORE) as DatumTable
	# Text head in the encodings decode_import_bytes
	# accepts, like _sniff_import_kind: strip a BOM and,
	# for UTF-16/32, the NUL padding.
	var text := ""
	if head.size() >= 2 and ((head[0] == 0xFF
			and head[1] == 0xFE)
			or (head[0] == 0xFE and head[1] == 0xFF)):
		var decoded := DatumTable.decode_import_bytes(head)
		text = str(decoded.get("text", "")) \
			if decoded.ok else ""
	else:
		var plain := PackedByteArray()
		for b in head:
			if b != 0:
				plain.append(b)
		text = plain.get_string_from_utf8()
	text = text.strip_edges()
	if text.begins_with("[gd_scene"):
		ed._load_table_error = "%s is a Godot scene, " % p \
			+ "not a Datum table resource."
		return null
	if text.begins_with("[gd_resource"):
		if ext != "tres":
			ed._load_table_error = "%s is a Godot text " \
				% p + "resource (.tres) named .%s — rename " \
				% ext + "it back to .tres first; nothing " \
				+ "was loaded."
			return null
		return ResourceLoader.load(p, "",
			ResourceLoader.CACHE_MODE_IGNORE) as DatumTable
	ed._load_table_error = "Not a Datum table resource: " + p
	return null

static func open_table(ed, p: String) -> void:
	# One identity for the file, whatever spelling arrived
	# (absolute OS path from the native dialog, "//" / "/./"
	# / relative / uid://, or through a symlinked folder):
	# the browser, recents and per-path prefs key on it, so
	# a variant spelling forked the table from its saved
	# lock/widths/rules and listed it twice.
	p = EditorText._canonical_table_path(p)
	# CACHE_MODE_IGNORE: load() returns the cached resource, which is
	# this editor's own object after edits — "Discard changes, Open
	# same file" then kept the edits and cleared the dirty flag over
	# them, and external file changes were never seen.
	var t = _load_table_file(ed, p)
	if not t:
		ed._say("⚠ " + (ed._load_table_error if ed._load_table_error != ""
			else "Not a Datum table resource: " + p))
		ed._restore_lost_focus.call_deferred()
		return
	ed._reset_state()
	ed.table = t; ed.path = p; ed._restore_widths(); ed._restore_table_prefs(); ed._mark_saved(); ed._land_first_cell(); ed._show_editor(); ed._note_browser_recent(p); ed.refresh(); ed._say("Opened " + p + (" 🔒 (locked — unlock to edit)" if ed.locked else ""))

## True only when the file was actually written (false when
## the Save As dialog opened instead, or the write failed) —
## pending New/Open/Import actions must never run over a
## table whose save did not land.
static func save_table(ed) -> bool:
	if _commit_refused(ed): return false  # never write/clear dirty over a refused edit
	if ed.path.is_empty(): ed._popup_save_dialog(); return false
	var existed_before := FileAccess.file_exists(ed.path)
	# Lock + conditional rules travel with the file: write them
	# into editor_meta before saving (this also migrates an old
	# table's per-path editor-metadata rules into the .tres).
	var _meta_changed = ed._write_editor_meta()
	# A .datum path saves through the binary action (checksummed);
	# ResourceSaver would write .tres text into a .datum name.
	var err := OK
	if ed.path.to_lower().ends_with(".datum"):
		var berr = ed.table.save_binary(ed.path)
		err = OK if berr == "" else ERR_CANT_CREATE
		if berr != "":
			ed._say("⚠ Save failed (%s): %s" % [ed.path, berr])
	else:
		err = DatumTable._save_resource_atomic(ed.table, ed.path)
	if err != OK:
		# The file does not hold this state, even when the
		# table was clean before a failed Save As: keep the
		# dirty mark until a save actually lands.
		ed._meta_dirty = true
		ed._meta_dirty_forced = true
		ed._sync_dirty()
		ed._update_title()
	if err == OK:
		ed._mark_saved()
		ed._note_browser_recent(ed.path)
		# Tell the editor filesystem ourselves: an atomic
		# rename into place is invisible to Godot's watcher
		# until some unrelated change forces a rescan, so a
		# brand-new table did not appear in the FileSystem
		# dock (deleting another file
		# made it show). New file = scan, existing = update.
		if Engine.is_editor_hint() and ed.path.begins_with("res://"):
			var ei = Engine.get_singleton("EditorInterface")
			if ei and ei.has_method("get_resource_filesystem"):
				var efs = ei.get_resource_filesystem()
				if efs:
					if existed_before and efs.has_method("update_file"):
						efs.update_file(ed.path)
					elif efs.has_method("scan"):
						efs.scan()
		if ed._browser_open:
			ed._rebuild_browser_cards()
		# ResourceSaver.save does not adopt the path into the object;
		# without this, table.resource_path stays "" after Save As and
		# the same file looks like a different table everywhere.
		if ed.table.resource_path != ed.path and not ed.path.to_lower().ends_with(".datum"): ed.table.take_over_path(ed.path)
		ed._stash_widths()  # Save As: the layout follows the table
		ed._persist_workspace_prefs()  # lock + rules adopt the path
		ed._log_history("save", ed.path)
		# No grid rebuild: saving changed no data, and refresh()
		# freed the cell being edited — Ctrl+S mid-typing dropped
		# keyboard focus to nothing. Title/dirty tint is enough.
		ed._update_title()
	if err == OK:
		# Drafts save as-is by design, but a plain "Saved"
		# read as "valid": name invalid rows at save time.
		var invalid = ed._invalid_set().size()
		ed._say("Saved " + ed.path + (
			" — ⚠ %d invalid %s saved as drafts (Validate lists them)." % [invalid, ed._plural(invalid, "row", "rows")]
			if invalid > 0 else ""))
	elif not ed.path.to_lower().ends_with(".datum"):
		ed._say("⚠ Save failed (%s): %s" % [ed.path, error_string(err)])
	return err == OK

## Export just the selected rows (or, with nothing selected, the
## shown search/filter rows) — the scoped balance pass whole-file
## Export cannot do: filter to rare weapons, export, tweak in a
## spreadsheet, Merge back by row id. Copy TSV already had this
## scope; the file actions did not. Selection wins, stored order is
## kept, duplicate ids travel together (selection is by id), the
## CSV keeps its schema line, and the table itself is untouched.
## {set: id -> true, count, scope, skipped}: skipped counts
## non-object rows in the shown view, which no export can carry.
static func _capture_export_scope(ed) -> Dictionary:
	var id_set: Dictionary = {}
	var count := 0
	var skipped := 0
	var scope := ""
	if not ed.selected.is_empty():
		for r in ed.table.rows:
			if r is Dictionary and ed.selected.has(str(r.get("id", ""))):
				id_set[str(r.get("id", ""))] = true
				count += 1
		scope = "selected"
	else:
		for r in ed._filtered_rows():
			if r is Dictionary:
				id_set[str(r.get("id", ""))] = true
				count += 1
			else:
				skipped += 1
		scope = "shown"
	return {"set": id_set, "count": count, "scope": scope,
		"skipped": skipped}

static func _clear_export_capture(ed) -> void:
	ed._export_row_id_set = {}
	ed._export_row_count = 0
	ed._export_scope = ""
	ed._export_skipped = 0

## The scoped rows as CSV/JSON text, from the captured scope when
## one is held (file dialog open) else the current selection/view.
## {ok, error, text, count, scope, skipped, table} — table is the
## subset the text came from (for the validation note).
static func export_rows_text(ed, is_json: bool) -> Dictionary:
	var cap = {"set": ed._export_row_id_set, "count": ed._export_row_count,
		"scope": ed._export_scope, "skipped": ed._export_skipped} \
		if ed._export_row_count > 0 else _capture_export_scope(ed)
	if int(cap.count) == 0:
		return {"ok": false, "text": "", "count": 0,
			"scope": str(cap.scope), "skipped": int(cap.skipped),
			"error": "Nothing to export — no rows selected or shown. Clear the search/filter, or select rows first."}
	# Copy only the scoped rows: duplicate_table() would deep-copy
	# every row of a 10k-row table to export two of them.
	var subset := DatumTable.new()
	subset.table_name = ed.table.table_name
	subset.columns = DatumTable._deep_copy_exact(ed.table.columns)
	for r in ed.table.rows:
		if r is Dictionary \
				and (cap.set as Dictionary).has(str(r.get("id", ""))):
			subset.rows.append(DatumTable._deep_copy_exact(r))
	var report := subset.to_json_report() if is_json \
		else subset.to_csv_report(true)
	return {"ok": true, "error": "", "text": str(report.text),
		"count": int(cap.count), "scope": str(cap.scope),
		"skipped": int(cap.skipped), "table": subset,
		"report": report}

static func _open_export_rows_dialog(ed, is_json: bool) -> void:
	if _commit_refused(ed): return
	var cap = _capture_export_scope(ed)
	if int(cap.count) == 0:
		_clear_export_capture(ed)
		ed._say("⚠ Nothing to export — no rows selected or shown. Clear the search/filter, or select rows first.")
		return
	ed._export_row_id_set = cap.set
	ed._export_row_count = int(cap.count)
	ed._export_scope = str(cap.scope)
	ed._export_skipped = int(cap.skipped)
	ed._configure_csv_dialog(
		"export_rows_json" if is_json else "export_rows_csv",
		"Export rows as JSON" if is_json \
			else "Export rows as CSV",
		["*.json ; JSON"] if is_json else ["*.csv ; CSV"],
		FileDialog.FILE_MODE_SAVE_FILE,
		ed._suggested_filename(
			".json" if is_json else ".csv", "_rows"))
	ed.csv_dialog.popup_centered_ratio(0.6)

static func _write_export_rows(ed, p: String, is_json: bool) -> void:
	var ext := ".json" if is_json else ".csv"
	if not p.to_lower().ends_with(ext): p += ext
	var res = export_rows_text(ed, is_json)
	_clear_export_capture(ed)
	if not bool(res.ok):
		ed._say("⚠ " + str(res.error))
		return
	var werr = DatumTable._write_text_atomic(p, str(res.text))
	if werr != OK:
		ed._say("⚠ Cannot write %s: %s" % [p, error_string(werr)])
		return
	ed._say("Exported %d %s %s to %s%s.%s%s" % [int(res.count),
		str(res.scope), ed._plural(int(res.count), "row", "rows"), p,
		"" if is_json else " (schema line carries constraints on re-import)",
		" %d invalid %s skipped (Validate lists them)." % [int(res.skipped), ed._plural(int(res.skipped), "row", "rows")]
			if int(res.skipped) > 0 else "",
		ed._export_note(res.report)])

## Merge a CSV/JSON file into the open table by row id (the
## spreadsheet balance loop): existing rows update only the
## columns the file carries, new ids are added, rows the file
## does not mention stay. One undo step; a merge that changes
## nothing (same file again, or an unreadable file) leaves no
## undo entry and does not dirty the table.
## Read a CSV/JSON file as bytes and decode by content
## (DatumTable.decode_import_bytes): get_as_text() assumed UTF-8,
## so UTF-16 spreadsheet exports failed cryptically and
## Windows-1252 ones imported as silent mojibake. Sets
## _import_note when the encoding was not plain UTF-8 so the
## status line can name what was decoded. {ok, text, error}.
## Format from the file's own head bytes, not its extension:
## "detected from the file" was extension-only, so a JSON
## export renamed .csv (or CSV text named .xlsx) imported as
## garbage or refused with a misleading parse error. Returns
## "csv" / "json" / "xlsx" / "table" (.tres/.datum content),
## or "" when the head says nothing (empty/unreadable — the
## caller falls back to the extension so the existing read
## errors still name the real problem). Head only: sniffing
## a 50 MB workbook must not read it twice.
static func _sniff_import_kind(ed, p: String) -> String:
	var f := FileAccess.open(p, FileAccess.READ)
	if not f:
		return ""
	var head := f.get_buffer(mini(int(f.get_length()), 4096))
	f.close()
	if head.size() >= 4 and head[0] == 0x50 and head[1] == 0x4B \
			and head[2] in [3, 5, 7] and head[3] in [4, 6, 8]:
		return "xlsx"  # zip container (PK\x03\x04 et al.)
	if head.size() >= 4 and head.slice(0, 4).get_string_from_ascii() == "DATM":
		return "table"
	if head.size() >= 4 and head.slice(0, 4).get_string_from_ascii() == "RSRC":
		return "table"  # binary .res content, any name
	# Text head in the encodings decode_import_bytes accepts:
	# strip a BOM and, for UTF-16/32, the NUL padding, then
	# judge the first real characters.
	var text := ""
	if head.size() >= 2 and ((head[0] == 0xFF and head[1] == 0xFE)
			or (head[0] == 0xFE and head[1] == 0xFF)):
		var decoded := DatumTable.decode_import_bytes(head)
		text = str(decoded.get("text", "")) if decoded.ok else ""
	else:
		var bytes := head
		if bytes.size() >= 3 and bytes[0] == 0xEF \
				and bytes[1] == 0xBB and bytes[2] == 0xBF:
			bytes = bytes.slice(3)
		# BOM-less UTF-16/32 ASCII heads are NUL-padded; the
		# first characters decide either way once NULs go.
		var plain := PackedByteArray()
		for b in bytes:
			if b != 0:
				plain.append(b)
		text = plain.get_string_from_utf8()
	text = text.strip_edges()
	if text.begins_with("[gd_resource") \
			or text.begins_with("[gd_scene"):
		return "table"
	if text.begins_with("{") or text.begins_with("["):
		return "json"
	if text == "":
		return ""
	return "csv"

static func _read_import_file(ed, p: String) -> Dictionary:
	ed._import_note = ""
	var f := FileAccess.open(p, FileAccess.READ)
	if not f:
		return {"ok": false, "text": "",
			"error": "Cannot read %s: %s" % [p,
				error_string(FileAccess.get_open_error())]}
	var bytes := f.get_buffer(f.get_length())
	f.close()
	var decoded := DatumTable.decode_import_bytes(bytes)
	if not decoded.ok:
		return {"ok": false, "text": "",
			"error": "Cannot import %s: %s" % [p, decoded.error]}
	if str(decoded.encoding) != "UTF-8":
		ed._import_note = " (decoded as %s)" % decoded.encoding
	return {"ok": true, "text": str(decoded.text), "error": ""}

static func _merge_picked(ed, p: String, is_json: bool,
		on_cancelled: Callable = Callable()) -> bool:
	if ed._locked_refuse("merging a file"):
		return false
	var read = _read_import_file(ed, p)
	if not read.ok:
		ed._say("⚠ " + str(read.error))
		return false
	var text = str(read.text)
	var res = _merge_with_preview(ed, p.get_file(),
		func(target: DatumTable) -> Dictionary:
			return target.merge_json(text) if is_json \
				else target.merge_csv(text),
		func(res: Dictionary):
			_record_merge_source(ed, p, "json" if is_json else "csv")
			ed._start_csv_watch(p, "json" if is_json else "csv")
			ed._log_history("merge", "%s (+%d, ~%d)" % [p.get_file(),
				int(res.get("added", 0)),
				int(res.get("updated", 0))]),
		on_cancelled)
	return str(res.get("error", "")) == "" and not res.is_empty()

## Merge with a diff preview first: probe runs the merge on a
## clone; nothing touches the real table until Merge is
## clicked (then probe re-runs on it, one Undo). A merge that
## would change nothing skips the dialog — "already up to
## date" in the status, source still recorded so Re-merge
## keeps working. Errors report exactly as before.
## Returns the probe result ({} when it cannot run).
static func _merge_with_preview(ed, label: String, probe: Callable,
		on_applied: Callable,
		on_cancelled: Callable = Callable()) -> Dictionary:
	var clone := DatumTable.new()
	clone.table_name = ed.table.table_name
	clone.columns = DatumTable._deep_copy_exact(ed.table.columns)
	clone.rows = DatumTable._deep_copy_exact(ed.table.rows)
	clone.editor_meta = DatumTable._deep_copy_exact(ed.table.editor_meta)
	# The clone stands in for the open table, self-ref
	# columns included: without its path the preview judged
	# a self-reference against the stale file and promised
	# issues the real merge never lands. _own_path carries
	# the identity without take_over_path stealing it.
	clone._own_path = ed.table.resource_path \
		if ed.table.resource_path != "" else ed.table._own_path
	var res: Dictionary = probe.call(clone)
	if str(res.get("error", "")) != "":
		_finish_merge(ed, res, label, false)
		return res
	if int(res.get("added", 0)) + int(res.get("updated", 0)) == 0:
		ed._import_note = ""
		on_applied.call(res)
		var issues: Array = res.get("issues", [])
		ed._say("%s is already up to date — 0 added, 0 updated, %d unchanged. Nothing merged.%s" % [
			label, int(res.get("unchanged", 0)),
			" " + ed._issues_summary(issues)
			if not issues.is_empty() else ""])
		return res
	ed._pending_merge = {"label": label, "probe": probe,
		"on_applied": on_applied, "on_cancelled": on_cancelled}
	ed.merge_preview_dialog.title = "Merge Preview — %s" % label
	ed._dialog_help(ed.merge_preview_dialog,
		"Nothing is merged yet. Merge applies exactly this; Cancel leaves the table untouched. One Undo reverts a merge.")
	ed.merge_preview_label.text = _merge_preview_text(ed, res,
		ed.table.diff_table(clone), label)
	ed._size_report(ed.merge_preview_label, ed.merge_preview_label.text)
	ed.merge_preview_dialog.reset_size()
	ed.merge_preview_dialog.popup_centered()
	ed.merge_preview_label.grab_focus.call_deferred()
	return res

## The preview report: counts first, then added ids, changed
## cells old → new (from the core diff of clone vs table, so
## it is exactly what Merge will do), then merge issues.
## Lists cap with a "+N more" tail — a 10k-row balance pass
## must not build a 10k-line dialog.
static func _merge_preview_text(ed, res: Dictionary, diff: Dictionary,
		label: String) -> String:
	var lines: Array = []
	lines.append("Merging %s into %s:%s" % [label,
		ed.table.table_name, ed._import_note])
	lines.append("%d added, %d updated, %d unchanged.%s" % [
		int(res.get("added", 0)), int(res.get("updated", 0)),
		int(res.get("unchanged", 0)),
		" Rows the file does not mention stay." ])
	if ed.dirty:
		lines.append("⚠ This table has unsaved changes — the merge lands on top of them (one Undo reverts the merge).")
	var added: Array = res.get("added_ids", [])
	if not added.is_empty():
		lines.append("")
		lines.append("Added rows (%d):" % added.size())
		for rid in added.slice(0, 50):
			lines.append("  + %s" % str(rid))
		if added.size() > 50:
			lines.append("  …+%d more" % (added.size() - 50))
	var changed: Array = diff.get("changed_rows", [])
	if not changed.is_empty():
		lines.append("")
		lines.append("Changed rows (%d):" % changed.size())
		for entry in changed.slice(0, 50):
			lines.append("  ~ " + ed._diff_value_text(entry, 0))
		if changed.size() > 50:
			lines.append("  …+%d more changed rows" % (
				changed.size() - 50))
	var issues: Array = res.get("issues", [])
	if not issues.is_empty():
		lines.append("")
		lines.append("Issues (%d) — these cells/columns are skipped or kept as-is:" % issues.size())
		for issue in issues.slice(0, 20):
			lines.append("  ⚠ " + str(issue))
		if issues.size() > 20:
			lines.append("  …+%d more" % (issues.size() - 20))
	return "\n".join(lines) + "\n"

static func _on_merge_confirmed(ed) -> void:
	if ed._pending_merge.is_empty():
		return
	var pending = ed._pending_merge
	ed._pending_merge = {}
	if ed._locked_refuse("merging a file"):
		return
	ed._preserve_focus_pos()
	var pushed = ed._snapshot()
	var res: Dictionary = (pending.probe as Callable).call(ed.table)
	if str(res.get("error", "")) == "":
		(pending.on_applied as Callable).call(res)
	_finish_merge(ed, res, str(pending.label), pushed)

static func _on_merge_cancelled(ed) -> void:
	if ed._pending_merge.is_empty():
		return
	var pending = ed._pending_merge
	ed._pending_merge = {}
	ed._import_note = ""
	ed._say("Merge cancelled — %s was not merged; the table is unchanged." % str(pending.label))
	var on_cancelled: Callable = pending.get("on_cancelled",
		Callable())
	if on_cancelled.is_valid():
		on_cancelled.call()

## Remember the last successfully merged file for this table,
## so Import -> Re-merge repeats the spreadsheet loop in one
## click (Unreal's reimport, merge-shaped: rows the file does
## not mention stay). The session record always lands: an
## unsaved table has no path to key the per-path record by,
## and recording nothing left its Re-merge grey and its first
## save with no source to adopt. The save pick door writes
## the session record under whatever path the table lands on.
## No file watching: auto-merging under the user's hands while
## they edit in a spreadsheet would fight their undo history;
## the one click is the deliberate slice.
static func _record_merge_source(ed, p: String, kind: String) -> void:
	if "_merge_source_session" in ed:
		ed._merge_source_session = {"file": p, "kind": kind}
	if ed.path.is_empty():
		ed._sync_menus()
		return
	ed._merge_source_by_path[ed.path] = {"file": p, "kind": kind}
	ed._save_editor_prefs()
	ed._sync_menus()

static func _remerge_last(ed) -> void:
	if ed._locked_refuse("re-merging a file"): return
	if _commit_refused(ed): return
	var src: Dictionary = ed._merge_source() \
		if ed.has_method("_merge_source") \
		else ed._merge_source_by_path.get(ed.path, {}) \
			if ed.path != "" else {}
	var file := str(src.get("file", ""))
	if file == "":
		ed._say("⚠ No merged file remembered for this table yet — Merge a CSV/JSON/Excel/table file once first.")
		return
	if not FileAccess.file_exists(file):
		ed._say("⚠ Remembered merge file no longer exists: " + file)
		ed._sync_menus()
		return
	match str(src.get("kind", "csv")):
		"json": _merge_picked(ed, file, true)
		"xlsx": _merge_xlsx(ed, file)
		"tres": merge_table_file(ed, file)
		_: _merge_picked(ed, file, false)

## Merge an Excel workbook by row id: Import already read
## XLSX, but Merge refused it, so the spreadsheet balance
## loop had to detour through a CSV export before the
## preview. The workbook imports to a table first (issues
## ride the preview), then the same merge_table preview
## as a .tres — Cancel leaves this table untouched, one
## Undo reverts, and Re-merge remembers the workbook.
static func _merge_xlsx(ed, p: String,
		on_cancelled: Callable = Callable(),
		sheet: String = "") -> Dictionary:
	if ed._locked_refuse("merging a file"):
		return {}
	if not ed.xlsx_available():
		ed._say("⚠ " + ed._xlsx_unavailable())
		return {}
	if _commit_refused(ed): return {}
	if sheet == "":
		var plan := DatumSheetPicker.plan(p)
		if bool(plan.get("needs_choice", false)):
			DatumSheetPicker.show_dialog(ed, p,
				func(chosen: String) -> void:
					_merge_xlsx(ed, p, on_cancelled, chosen),
				{"on_cancelled": on_cancelled})
			return {}
	var ximp = ed.import_xlsx_from(p, sheet)
	if not bool(ximp.ok):
		ed._say("⚠ Merge failed: " + str(ximp.error))
		return {}
	if bool(ximp.get("synthesized_ids", false)):
		# Invented row_1… keys would merge onto unrelated
		# rows (or add phantom ones) — import replaces
		# fine, merge needs the sheet's own ids, exactly
		# like merge_json's synthesized-id refusal.
		ed._say("⚠ Merge refused: %s has no 'id' header, so its row ids were synthesized as row_1, row_2, …; add an id column to the sheet, or Import it as a new table. Table untouched." % p.get_file())
		return {}
	ed._import_note = " " + ed._issues_summary(ximp.issues) \
		if not ximp.issues.is_empty() else ""
	var src_table = ximp.table
	return _merge_with_preview(ed, p.get_file(),
		func(target: DatumTable) -> Dictionary:
			return target.merge_table(src_table),
		func(_res: Dictionary):
			_record_merge_source(ed, p, "xlsx")
			ed._start_csv_watch(p, "xlsx")
			ed._log_history("merge", p.get_file()),
		on_cancelled)

## Merge another table file (.tres) by row id — merge_table() had
## no editor action, so a teammate's table variant could only be
## merged by exporting it to CSV/JSON first. Same rules as the
## CSV/JSON merge: supplied cells update, new ids are added,
## unmentioned rows stay, unknown columns are reported, one Undo.
## Merging this table's own saved file merges the on-disk state
## over unsaved edits (like merging its CSV export back).
static func merge_table_file(ed, p: String) -> Dictionary:
	if ed._locked_refuse("merging a table file"):
		return {}
	if _commit_refused(ed): return {}
	ed._import_note = ""
	var t = _load_table_file(ed, p)
	if not t:
		ed._say("⚠ " + (ed._load_table_error if ed._load_table_error != ""
			else "Not a Datum table resource: " + p))
		return {}
	# Returns the previewed outcome; the table itself
	# changes only when the user confirms the preview.
	return _merge_with_preview(ed, p.get_file(),
		func(target: DatumTable) -> Dictionary:
			return target.merge_table(t),
		func(_res: Dictionary):
			_record_merge_source(ed, p, "tres")
			ed._log_history("merge", p.get_file()))

static func _finish_merge(ed, res: Dictionary, label: String, pushed: bool) -> void:
	var note = ed._import_note
	ed._import_note = ""
	if str(res.get("error", "")) != "":
		if pushed: ed._discard_snapshot()
		ed._say("⚠ Merge failed: " + str(res.error) + note)
		return
	if int(res.added) + int(res.updated) == 0 and pushed:
		ed._discard_snapshot()
	if int(res.added) + int(res.updated) > 0:
		ed._break_sort_indicator()
	ed.refresh()
	ed._say("Merged %s: %d added, %d updated, %d unchanged%s.%s %s" % [
		label, int(res.added), int(res.updated),
		int(res.unchanged),
		" (one Undo reverts)" if int(res.added) + int(res.updated) > 0 else "",
		note, ed._issues_summary(res.issues)])

## Export binary action core: write the open table as .datum
## without switching the editor to that file (Save As is the
## action that switches). "" on success, else why not.
static func export_datum(ed, p: String) -> String:
	if _commit_refused(ed):
		return "Export stopped: fix the refused cell first (see the status line)."
	var dest := p if p.to_lower().ends_with(".datum") \
		else p + ".datum"
	# Like Save: lock + rules travel with the file, so
	# write the live copy into editor_meta first instead
	# of serializing whatever meta the table happens to
	# carry (stale after an undo past a rule change).
	if ed.has_method("_write_editor_meta"):
		ed._write_editor_meta()
	var err = ed.table.save_binary(dest)
	if err == "":
		ed._log_history("export", dest)
		ed._say("Exported binary table to %s (checksummed .datum — Datum.table reads it; this editor still edits %s)." % [
			dest, ed.path if ed.path != "" else "the unsaved table"])
	else:
		ed._say("⚠ " + err)
	return err

## " Types inferred from the cells: Cost int, Weight float." for a foreign
## import whose headers carried no types — the user sees why a column sorts
## numerically (or not) without opening Edit Column per column. Non-string
## only, capped.
static func _inferred_note(res: Dictionary) -> String:
	var inferred: Dictionary = res.get("inferred", {}) \
		if res.get("inferred") is Dictionary else {}
	var parts: Array = []
	for col_name in inferred.keys():
		if str(inferred[col_name]) != "string":
			parts.append("%s %s" % [col_name, inferred[col_name]])
	if parts.is_empty():
		return ""
	var shown := parts.slice(0, 6)
	return " Types inferred from the cells: %s%s." % [
		", ".join(shown),
		" …and %d more" % (parts.size() - 6)
			if parts.size() > 6 else ""]

## XLSX import once the sheet is known ("" = the
## workbook's only/default data sheet).
static func _import_xlsx_picked(ed, p: String,
		sheet: String) -> void:
	var ximp = ed.import_xlsx_from(p, sheet)
	if not bool(ximp.ok):
		ed._say("⚠ Import failed: " + str(ximp.error)); return
	ed._reset_state(); ed.table = ximp.table; ed.path = ""; ed.dirty = true; ed._restore_table_prefs(); ed._land_first_cell(); ed._show_editor(); ed.refresh()
	ed._log_history("import", "%s (%d rows)" % [p.get_file(), ed.table.rows.size()])
	ed._say("Imported XLSX %d rows.%s %s" % [ed.table.rows.size(),
		_inferred_note(ximp),
		ed._issues_summary(ximp.issues)])

static func _on_csv_picked(ed, p: String) -> void:
	# Every OS pick (import, merge, export) is the folder the
	# next one starts in, across sessions — remembering only
	# imports, and only until the editor closes, would make
	# the balance loop re-navigate daily.
	# External absolute path (spaces/Arabic included): readers
	# below use FileAccess, never res:// joins.
	if p.get_base_dir() != "":
		ed._last_import_dir = p.get_base_dir()
		ed._save_editor_prefs()
	ed._reset_csv_dialog_scope()
	if ed.csv_mode == "":
		# A pick with no mode is a stale dialog from before a table swap; it
		# would otherwise fall through to a CSV export of whatever table is
		# open now.
		ed._say("⚠ Nothing to do with %s — reopen Import/Export and pick again." % p)
		return
	if ed.csv_mode == "import_any":
		# Content first, extension as fallback (see
		# _sniff_import_kind): a misnamed file imports as
		# what it is, and the watch/re-merge kind follows.
		var kind = _sniff_import_kind(ed, p)
		if kind == "":
			kind = p.get_extension().to_lower()
		if kind == "table":
			ed._say("⚠ %s is a Datum table file — File → Open… opens it (Import is for CSV/JSON/XLSX)." % p)
			return
		if kind == "xlsx":
			if not ed.xlsx_available():
				ed._say("⚠ " + ed._xlsx_unavailable()); return
			ed.csv_mode = "import_xlsx"
		elif kind == "json":
			ed.csv_mode = "import_json"
		elif kind == "csv":
			ed.csv_mode = "import"
		else:
			ed._say("⚠ Import needs a .csv, .json, .yaml, .xml, .html, .toml, .ini, .sql, .xlsx or .ods file: %s" % p)
			return
	if ed.csv_mode == "merge_any":
		var mext := p.get_extension().to_lower()
		if mext in ["tres", "res", "datum"]:
			merge_table_file(ed, p); return
		var mkind = _sniff_import_kind(ed, p)
		if mkind == "":
			mkind = mext
		if mkind == "table":
			merge_table_file(ed, p); return
		if mkind == "xlsx":
			_merge_xlsx(ed, p); return
		if mkind == "json":
			_merge_picked(ed, p, true); return
		if mkind == "csv":
			_merge_picked(ed, p, false); return
		ed._say("⚠ Merge needs a .csv, .json, .yaml, .xml, .html, .toml, .ini, .sql, .xlsx, .ods or table (.tres/.datum) file: %s" % p)
		return
	if ed.csv_mode == "export_rows_csv" or ed.csv_mode == "export_rows_json":
		_write_export_rows(ed, p, ed.csv_mode == "export_rows_json")
		return
	if ed.csv_mode == "export_cols_csv" or ed.csv_mode == "export_cols_json":
		ed._write_export_columns(p, ed.csv_mode == "export_cols_json")
		return
	if ed.csv_mode == "export_datum":
		export_datum(ed, p)
		return
	if ed.csv_mode == "export_xlsx":
		var xres = ed.export_xlsx_to(p)
		if not bool(xres.ok):
			ed._say("⚠ " + str(xres.error)); return
		var xp := p if p.to_lower().ends_with(".xlsx") else p + ".xlsx"
		ed._log_history("export", "XLSX → " + xp)
		ed._say("Exported XLSX to " + xp
			+ ed._export_note({"issues": xres.issues}))
		return
	if ed.csv_mode in ["import", "import_json", "import_xlsx"] \
			and ed._locked_refuse("importing (it would replace the locked table)"):
		return
	if ed.csv_mode == "import_xlsx":
		# Several data sheets: ask which one instead of
		# silently importing the first (DatumSheetPicker).
		var plan := DatumSheetPicker.plan(p)
		if bool(plan.get("needs_choice", false)):
			DatumSheetPicker.show_dialog(ed, p,
				func(sheet: String) -> void:
					_import_xlsx_picked(ed, p, sheet),
				{"on_cancelled": func() -> void:
					ed._say("Import cancelled — no sheet chosen.")})
			return
		_import_xlsx_picked(ed, p, "")
		return
	if ed.csv_mode == "merge_csv" or ed.csv_mode == "merge_json":
		_merge_picked(ed, p, ed.csv_mode == "merge_json")
		return
	if ed.csv_mode == "export_json":
		if not p.to_lower().ends_with(".json"): p += ".json"
		# Text first, destination last: opening WRITE first
		# truncated the previous export before the new text
		# even existed. The write itself is atomic.
		var jrep = ed.table.to_json_report()
		var jerr = DatumTable._write_text_atomic(p, str(jrep.text))
		if jerr != OK: ed._say("⚠ Cannot write %s: %s" % [p, error_string(jerr)]); return
		ed._log_history("export", "JSON → " + p)
		ed._say("Exported JSON to " + p + ed._export_note(jrep)); return
	if ed.csv_mode == "import_json":
		var jread = _read_import_file(ed, p)
		if not jread.ok: ed._say("⚠ " + str(jread.error)); return
		var jnote = ed._import_note; ed._import_note = ""
		var jres = DatumTable.from_json(str(jread.text))
		if jres.get("table") != null:
			ed._reset_state(); ed.table = jres.table; ed.path = ""; ed.dirty = true; ed._restore_table_prefs(); ed._land_first_cell(); ed._show_editor(); ed.refresh()
			ed._start_csv_watch(p, "json")
			ed._log_history("import", "%s (%d rows)" % [p.get_file(), ed.table.rows.size()])
			ed._say("Imported JSON %d rows.%s%s %s" % [ed.table.rows.size(), jnote, _inferred_note(jres), ed._issues_summary(jres.issues)])
		else: ed._say("⚠ Import failed: " + str(jres.get("error","")) + jnote)
		return
	if ed.csv_mode == "import":
		var read = _read_import_file(ed, p)
		if not read.ok: ed._say("⚠ " + str(read.error)); return
		var note = ed._import_note; ed._import_note = ""
		var res = DatumTable.from_csv(str(read.text), p.get_file().get_basename())
		if res.get("table") != null:
			ed._reset_state()
			ed.table = res.table; ed.path = ""; ed.dirty = true; ed._restore_table_prefs(); ed._land_first_cell(); ed._show_editor(); ed.refresh()
			ed._start_csv_watch(p, "csv")
			ed._log_history("import", "%s (%d rows)" % [p.get_file(), ed.table.rows.size()])
			ed._say("Imported %d rows.%s%s %s" % [ed.table.rows.size(), note, _inferred_note(res), ed._issues_summary(res.issues)])
		else: ed._say("⚠ Import failed: " + str(res.get("error","")) + note)
	else:
		if not p.to_lower().ends_with(".csv"): p += ".csv"
		var crep = ed.table.to_csv_report(ed.csv_mode != "export_plain")
		var cerr = DatumTable._write_text_atomic(p, "\ufeff" + str(crep.text))  # BOM: Excel on Windows detects UTF-8; Datum import strips it
		if cerr != OK: ed._say("⚠ Cannot write %s: %s" % [p, error_string(cerr)]); return
		ed._log_history("export", "CSV → " + p)
		ed._say("Exported CSV to " + p + (" (plain, no schema line)" \
			if ed.csv_mode == "export_plain" \
			else " (schema line carries constraints on re-import)") + ed._export_note(crep))

## A new row that does not match the active view (search /
## filter / invalid-only) is invisible: "Added row_3" with
## no row on screen reads as a bug. Clear the view (and say
## so), like Paste TSV.
static func _reveal_row(ed, rid: String) -> bool:
	if ed._view_desc() != "" \
			and not ed._filtered_rows().any(func(r): return r is Dictionary and str(r.get("id", "")) == rid):
		ed._clear_view_filters()
		return true
	return false
