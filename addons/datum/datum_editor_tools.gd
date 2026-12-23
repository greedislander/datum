@tool
extends RefCounted
## Datum editor wiring: the doors from the main screen
## into the tool modules (Composite Studio, Audit Center,
## data Build, Go to, generated-code check, translation
## CSV/PO), plus the save guard and crash recovery hooks.
## Static and host-passed like the other editor modules;
## datum_editor.gd keeps thin same-name wrappers.
##
## Deliberately light: every tool opens in its own dialog
## over the grid, nothing here rebuilds the main screen,
## and the guard/recovery hooks only act on a table that
## was opened from a file (a baseline exists). A table
## with no file, or one never opened through open_table,
## saves exactly as usual.

# --- install / lifecycle -------------------------------------

static func install(ed) -> void:
	if ed._tools11.has("installed"):
		return
	ed._tools11["installed"] = true
	ed._tools11["guard"] = DatumSaveGuard.new()
	ed._tools11["recovery"] = DatumRecovery.new()
	ed._tools11["guard_bypass"] = false
	var timer := Timer.new()
	timer.wait_time = 15.0
	timer.timeout.connect(func() -> void:
		if is_instance_valid(ed) and ed.table != null \
				and ed.path != "":
			(ed._tools11["recovery"] as DatumRecovery).tick(
				ed.table, ed.dirty))
	ed.add_child(timer)
	timer.start()
	ed._tools11["recovery_timer"] = timer
	# Stale-code badge: hidden until a scan finds a stale
	# generated file beside the open table. Clicking it
	# opens the generated-code check.
	var badge := Button.new()
	badge.text = "Generated code stale"
	badge.visible = false
	badge.tooltip_text = "A generated row class / row-id " \
		+ "enum beside this table no longer matches it. " \
		+ "Click to see what drifted and regenerate."
	badge.pressed.connect(func() -> void:
		open_codegen_check(ed))
	if ed.toolbar_bar != null:
		ed.toolbar_bar.add_child(badge)
	ed._tools11["stale_badge"] = badge

## After open_table lands: baseline the file for the save
## guard, point recovery at it, offer a newer recovery
## copy, and refresh the stale badge. All deferred-safe:
## a failed open leaves path/table as they were and the
## checks below simply find nothing to do.
static func on_opened(ed) -> void:
	install(ed)
	if ed.path == "" or ed.table == null:
		return
	(ed._tools11["guard"] as DatumSaveGuard).watch(ed.path)
	(ed._tools11["recovery"] as DatumRecovery).configure(
		ed.path)
	refresh_stale_badge(ed)
	var offer := DatumRecovery.check_recovery(ed.path)
	if bool(offer.get("recovery_newer", false)):
		_offer_recovery(ed, offer)

static func _offer_recovery(ed, offer: Dictionary) -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = "Recover unsaved edits?"
	dlg.dialog_text = str(offer.get("message",
		"A recovery copy of this table is newer than " \
		+ "the file. Restore it?")) \
		+ "\n\nRestore replaces the open table with the " \
		+ "recovery copy (unsaved until Ctrl+S). " \
		+ "Discard deletes the copy and keeps the file."
	dlg.ok_button_text = "Restore"
	dlg.cancel_button_text = "Discard copy"
	ed.add_child(dlg)
	dlg.confirmed.connect(func() -> void:
		var back := DatumRecovery.load_recovery(ed.path)
		if back.get("table") is DatumTable:
			ed._reset_state()
			ed.table = back["table"]
			ed._meta_dirty = true
			ed._sync_dirty()
			ed._land_first_cell()
			ed._show_editor()
			ed.refresh()
			ed._update_title()
			ed._say("Recovered unsaved edits for %s — " \
				% ed.path + "Ctrl+S saves them.")
		else:
			ed._say("⚠ Recovery copy did not load: " \
				+ str(back.get("error", "unknown error")))
		dlg.queue_free())
	dlg.canceled.connect(func() -> void:
		DatumRecovery.discard_recovery(ed.path)
		dlg.queue_free())
	dlg.popup_centered()

## Before a save: ask only when this editor baselined the
## file at open/last save and the bytes changed since.
## Returns true when the save may proceed now; false when
## a dialog took over (its buttons re-enter save_table).
static func guard_allows_save(ed) -> bool:
	install(ed)
	if bool(ed._tools11.get("guard_bypass", false)):
		ed._tools11["guard_bypass"] = false
		return true
	if ed.path == "":
		return true
	var guard: DatumSaveGuard = ed._tools11["guard"]
	if guard.baseline_for(ed.path).is_empty():
		return true
	var verdict := guard.check(ed.path)
	if str(verdict.get("decision", "save")) != "ask":
		return true
	var dlg := ConfirmationDialog.new()
	dlg.title = "File changed on disk"
	dlg.dialog_text = str(verdict.get("message",
		"This file changed outside Datum since it was " \
		+ "opened.")) \
		+ "\n\nOverwrite writes your table over it. " \
		+ "Cancel keeps both — Reload (File menu) reads " \
		+ "the disk version, Save As keeps yours apart."
	dlg.ok_button_text = "Overwrite"
	dlg.cancel_button_text = "Cancel"
	ed.add_child(dlg)
	dlg.confirmed.connect(func() -> void:
		dlg.queue_free()
		ed._tools11["guard_bypass"] = true
		ed.save_table())
	dlg.canceled.connect(func() -> void:
		dlg.queue_free()
		ed._say("Save cancelled — %s changed on disk; " \
			% ed.path + "nothing was written."))
	dlg.popup_centered()
	return false

## After a save this editor made: re-baseline, drop the
## recovery copy, refresh the stale badge.
static func on_saved(ed) -> void:
	install(ed)
	if ed.path == "":
		return
	(ed._tools11["guard"] as DatumSaveGuard).note_saved(
		ed.path)
	(ed._tools11["recovery"] as DatumRecovery) \
		.configure(ed.path)
	(ed._tools11["recovery"] as DatumRecovery) \
		.clear_after_save()
	refresh_stale_badge(ed)

static func refresh_stale_badge(ed) -> void:
	install(ed)
	var badge: Button = ed._tools11.get("stale_badge")
	if badge == null:
		return
	badge.visible = false
	if ed.table == null or ed.path == "":
		return
	var folder: String = ed.path.get_base_dir()
	if folder == "":
		return
	var scan := DatumCodegenStale.scan_folder(ed.table,
		folder)
	var stale := 0
	for v in scan.get("verdicts", []):
		if v is Dictionary and bool(v.get("stale", false)):
			stale += 1
	ed._tools11["stale_scan"] = scan
	if stale > 0:
		badge.text = "⚠ Generated code stale (%d)" % stale
		badge.visible = true

# --- shared dialog shell -------------------------------------

static func _dialog(ed, key: String, title: String,
		size: Vector2) -> AcceptDialog:
	install(ed)
	var old: Variant = ed._tools11.get(key)
	if old is AcceptDialog and is_instance_valid(old):
		return old
	var dlg := AcceptDialog.new()
	dlg.title = title
	dlg.ok_button_text = "Close"
	dlg.min_size = Vector2i(size)
	ed.add_child(dlg)
	ed._tools11[key] = dlg
	return dlg

static func _folder_default(ed) -> String:
	if ed.path != "":
		var dir: String = ed.path.get_base_dir()
		if dir != "":
			return dir
	return "res://data" if DirAccess.dir_exists_absolute(
		"res://data") else "res://"

## Jump to a table / row / column (Audit issue or Go to
## entry). Another table opens through the usual discard
## confirm; the row is revealed even when a view filter
## hid it, and the column lands focused.
static func jump_to(ed, table_path: String, row: String,
		column: String) -> void:
	var land := func() -> void:
		if row != "":
			ed._reveal_row(row)
			var col := 0
			if column != "" and ed.table != null:
				var names: Array = ed.table.column_names()
				var at := names.find(column)
				if at >= 0:
					col = at + 1
			ed._select_row_in_editor(row, col)
		ed._show_editor()
	if table_path == "" or table_path == ed.path:
		land.call()
	else:
		ed._confirm_discard(func() -> void:
			ed.open_table(table_path)
			land.call())

# --- Composite Studio ----------------------------------------

static func open_composite_studio(ed) -> void:
	var dlg := _dialog(ed, "composite_dialog",
		"Composite Studio", Vector2(980, 680))
	if not ed._tools11.has("composite_panel"):
		var panel := DatumCompositeStudioEditor.new()
		panel.custom_minimum_size = Vector2(920, 760)
		panel.size_flags_horizontal = \
			Control.SIZE_EXPAND_FILL
		var scroll := ScrollContainer.new()
		scroll.custom_minimum_size = Vector2(940, 700)
		scroll.add_child(panel)
		dlg.add_child(scroll)
		panel.baked.connect(func(p: String) -> void:
			ed._say("Baked composite table to " + p))
		ed._tools11["composite_panel"] = panel
	var panel: DatumCompositeStudioEditor = \
		ed._tools11["composite_panel"]
	if ed.path != "" and panel.get_definition() \
			.base_path == "":
		var def := DatumCompositeDefinition.new()
		def.base_path = ed.path
		def.composite_name = ed.table.table_name \
			if ed.table != null else "Composite"
		panel.set_definition(def)
	dlg.popup_centered_ratio(0.92)

# --- Audit Center --------------------------------------------

static func open_audit_center(ed) -> void:
	var dlg := _dialog(ed, "audit_dialog",
		"Project Data Audit Center", Vector2(980, 640))
	if not ed._tools11.has("audit_panel"):
		var panel := DatumEditorAuditCenter.new()
		panel.custom_minimum_size = Vector2(940, 560)
		dlg.add_child(panel)
		panel.navigation_requested.connect(
			func(issue: Dictionary) -> void:
				dlg.hide()
				jump_to(ed,
					str(issue.get("table_path",
						issue.get("table", ""))),
					str(issue.get("row", "")),
					str(issue.get("column", ""))))
		ed._tools11["audit_panel"] = panel
	var panel: DatumEditorAuditCenter = \
		ed._tools11["audit_panel"]
	dlg.popup_centered_ratio(0.85)
	panel.scan_folder(_folder_default(ed))

# --- Go to (search table / row / column) ---------------------

static func open_goto(ed) -> void:
	var dlg := _dialog(ed, "goto_dialog",
		"Go to table / row / column", Vector2(760, 560))
	if not ed._tools11.has("goto_list"):
		var v := VBoxContainer.new()
		v.custom_minimum_size = Vector2(720, 480)
		dlg.add_child(v)
		var row := HBoxContainer.new()
		var folder := LineEdit.new()
		folder.placeholder_text = "Folder, e.g. res://data"
		folder.size_flags_horizontal = \
			Control.SIZE_EXPAND_FILL
		row.add_child(folder)
		var scan_btn := Button.new()
		scan_btn.text = "Scan"
		row.add_child(scan_btn)
		v.add_child(row)
		var query := LineEdit.new()
		query.placeholder_text = "Type a table, row id " \
			+ "or column name…"
		v.add_child(query)
		var list := ItemList.new()
		list.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_child(list)
		ed._tools11["goto_folder"] = folder
		ed._tools11["goto_query"] = query
		ed._tools11["goto_list"] = list
		ed._tools11["goto_entries"] = []
		ed._tools11["goto_report"] = {}
		scan_btn.pressed.connect(func() -> void:
			_goto_scan(ed))
		folder.text_submitted.connect(func(_t: String) \
				-> void: _goto_scan(ed))
		query.text_changed.connect(func(_t: String) \
				-> void: _goto_fill(ed))
		list.item_activated.connect(func(index: int) \
				-> void:
			var entries: Array = ed._tools11["goto_entries"]
			if index >= 0 and index < entries.size():
				var e: Dictionary = entries[index]
				dlg.hide()
				jump_to(ed, str(e.table), str(e.row),
					str(e.column)))
	(ed._tools11["goto_folder"] as LineEdit).text = \
		_folder_default(ed)
	dlg.popup_centered_ratio(0.7)
	_goto_scan(ed)
	(ed._tools11["goto_query"] as LineEdit) \
		.grab_focus.call_deferred()

static func _goto_scan(ed) -> void:
	var folder: String = (ed._tools11["goto_folder"] as LineEdit) \
		.text.strip_edges()
	if folder == "":
		folder = "res://"
	ed._tools11["goto_report"] = \
		DatumAuditCenter.audit_folder(folder)
	_goto_fill(ed)

static func _goto_fill(ed) -> void:
	var list: ItemList = ed._tools11["goto_list"]
	var query := (ed._tools11["goto_query"] as LineEdit) \
		.text.strip_edges().to_lower()
	var report: Dictionary = ed._tools11["goto_report"]
	var entries: Array = []
	list.clear()
	for entry in report.get("tables", []):
		if not (entry is Dictionary):
			continue
		var tpath := str(entry.get("path", ""))
		var tname := str(entry.get("name", ""))
		var candidates: Array = [{
			"label": "Table  %s  (%s)" % [tname, tpath],
			"table": tpath, "row": "", "column": ""}]
		for cn in entry.get("column_names", []):
			candidates.append({
				"label": "Column  %s.%s" % [tname, cn],
				"table": tpath, "row": "",
				"column": str(cn)})
		for rid in entry.get("row_ids", []):
			candidates.append({
				"label": "Row  %s / %s" % [tname, rid],
				"table": tpath, "row": str(rid),
				"column": ""})
		for c in candidates:
			if query == "" or str(c.label).to_lower() \
					.contains(query):
				entries.append(c)
				list.add_item(str(c.label))
				if entries.size() >= 500:
					break
		if entries.size() >= 500:
			break
	ed._tools11["goto_entries"] = entries
	if entries.is_empty():
		list.add_item("Nothing matches — scan a folder " \
			+ "that holds .tres/.datum tables.")
		list.set_item_disabled(0, true)

# --- Data Build ----------------------------------------------

static func open_build(ed) -> void:
	var dlg := _dialog(ed, "build_dialog",
		"Build data (.datum)", Vector2(820, 600))
	if not ed._tools11.has("build_output"):
		var v := VBoxContainer.new()
		v.custom_minimum_size = Vector2(780, 520)
		dlg.add_child(v)
		var hint := Label.new()
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.text = "Builds the tables in a " \
			+ "DatumBuildProfile (.tres) into .datum " \
			+ "files. Leave the profile empty to build " \
			+ "just the open table into res://data/build. " \
			+ "Validate writes nothing; Dry run reports " \
			+ "the files a build would write. The same " \
			+ "profile runs headless in CI through " \
			+ "datum_build_cli.gd."
		v.add_child(hint)
		var profile_edit := LineEdit.new()
		profile_edit.placeholder_text = \
			"Profile .tres, e.g. res://data/build_profile.tres (empty = open table only)"
		v.add_child(profile_edit)
		var row := HBoxContainer.new()
		for spec in [["Validate", "validate"],
				["Dry run", "dry"], ["Build", "build"]]:
			var b := Button.new()
			b.text = str(spec[0])
			var mode := str(spec[1])
			b.pressed.connect(func() -> void:
				_run_build(ed, mode))
			row.add_child(b)
		v.add_child(row)
		var output := RichTextLabel.new()
		output.size_flags_vertical = \
			Control.SIZE_EXPAND_FILL
		output.selection_enabled = true
		v.add_child(output)
		ed._tools11["build_profile_edit"] = profile_edit
		ed._tools11["build_output"] = output
	var guess := _folder_default(ed) \
		.path_join("build_profile.tres")
	if FileAccess.file_exists(guess):
		(ed._tools11["build_profile_edit"] as LineEdit) \
			.text = guess
	dlg.popup_centered_ratio(0.75)

static func _build_profile(ed) -> DatumBuildProfile:
	var p := (ed._tools11["build_profile_edit"] \
		as LineEdit).text.strip_edges()
	if p != "":
		var res := ResourceLoader.load(p, "",
			ResourceLoader.CACHE_MODE_IGNORE)
		if res is DatumBuildProfile:
			return res
		return null
	if ed.path == "":
		return null
	var profile := DatumBuildProfile.new()
	profile.profile_name = "Datum Build"
	profile.table_paths = PackedStringArray([ed.path])
	profile.output_dir = "res://data/build"
	return profile

static func _run_build(ed, mode: String) -> void:
	var output: RichTextLabel = ed._tools11["build_output"]
	var profile := _build_profile(ed)
	if profile == null:
		output.text = "No profile to build. Save the " \
			+ "open table first, or name a " \
			+ "DatumBuildProfile .tres above."
		return
	var report: Dictionary
	match mode:
		"validate":
			report = DatumBuildPipeline.validate(profile)
		"dry":
			report = DatumBuildPipeline.build(profile,
				{"dry_run": true})
		_:
			report = DatumBuildPipeline.build(profile)
	var lines: Array = []
	lines.append("%s: %s" % [mode,
		"OK" if bool(report.get("ok", false))
		else "FAILED"])
	lines.append("Output: " + str(report.get(
		"output_dir", profile.output_dir)))
	lines.append("Files: %d (%d bytes)" % [
		int(report.get("file_count", 0)),
		int(report.get("total_bytes", 0))])
	for f in report.get("files", []):
		if f is Dictionary:
			lines.append("  " + str(f.get("path",
				f.get("name", f))))
	for e in report.get("errors", []):
		lines.append("ERROR: " + str(e))
	for w in report.get("warnings", []):
		lines.append("Warning: " + str(w))
	if str(report.get("error", "")) != "":
		lines.append("ERROR: " + str(report["error"]))
	output.text = "\n".join(lines)
	if mode == "build" and bool(report.get("ok", false)):
		ed._say("Built %d .datum file(s) to %s" % [
			int(report.get("file_count", 0)),
			str(report.get("output_dir",
				profile.output_dir))])

# --- Generated-code check + resource cells -------------------

static func open_codegen_check(ed) -> void:
	var dlg := _dialog(ed, "codegen_dialog",
		"Generated code check", Vector2(820, 560))
	if not ed._tools11.has("codegen_output"):
		var v := VBoxContainer.new()
		v.custom_minimum_size = Vector2(780, 480)
		dlg.add_child(v)
		var row := HBoxContainer.new()
		var check_btn := Button.new()
		check_btn.text = "Check again"
		check_btn.pressed.connect(func() -> void:
			_run_codegen_check(ed))
		row.add_child(check_btn)
		var regen_btn := Button.new()
		regen_btn.text = "Regenerate stale files"
		regen_btn.pressed.connect(func() -> void:
			_regen_stale(ed))
		row.add_child(regen_btn)
		var res_btn := Button.new()
		res_btn.text = "Check resource cells"
		res_btn.tooltip_text = "Texture/scene cells: " \
			+ "does each path exist and hold the kind " \
			+ "of resource the column expects?"
		res_btn.pressed.connect(func() -> void:
			_check_resource_cells(ed))
		row.add_child(res_btn)
		v.add_child(row)
		var output := RichTextLabel.new()
		output.size_flags_vertical = \
			Control.SIZE_EXPAND_FILL
		output.selection_enabled = true
		v.add_child(output)
		ed._tools11["codegen_output"] = output
	dlg.popup_centered_ratio(0.75)
	_run_codegen_check(ed)

static func _run_codegen_check(ed) -> void:
	var output: RichTextLabel = \
		ed._tools11["codegen_output"]
	if ed.table == null or ed.path == "":
		output.text = "Open a saved table first — " \
			+ "generated files are matched to it by " \
			+ "the marker header Datum writes."
		return
	var folder: String = ed.path.get_base_dir()
	var scan := DatumCodegenStale.scan_folder(ed.table,
		folder)
	ed._tools11["stale_scan"] = scan
	var lines: Array = []
	var verdicts: Array = scan.get("verdicts", [])
	if verdicts.is_empty():
		lines.append("No generated row class / row-id " \
			+ "enum for this table in " + folder + ".")
		lines.append("Edit ▾ → Generate Row Class " \
			+ "creates one.")
	for v in verdicts:
		if v is Dictionary:
			lines.append(("⚠ " if bool(v.get("stale",
				false)) else "✓ ")
				+ str(v.get("message", v.get("path", ""))))
	output.text = "\n".join(lines)
	refresh_stale_badge(ed)

static func _regen_stale(ed) -> void:
	var output: RichTextLabel = \
		ed._tools11["codegen_output"]
	if ed.table == null:
		return
	var scan: Dictionary = ed._tools11.get("stale_scan",
		{})
	var lines: Array = []
	for v in scan.get("verdicts", []):
		if v is Dictionary and bool(v.get("stale", false)):
			var res := DatumCodegenStale.regenerate(
				ed.table, str(v.get("path", "")))
			lines.append(str(res.get("message",
				res.get("error", ""))))
	if lines.is_empty():
		lines.append("Nothing stale to regenerate.")
	output.text = "\n".join(lines)
	refresh_stale_badge(ed)

static func _check_resource_cells(ed) -> void:
	var output: RichTextLabel = \
		ed._tools11["codegen_output"]
	if ed.table == null:
		output.text = "No table open."
		return
	var lines: Array = []
	var checked := 0
	for c in ed.table.columns:
		if not (c is Dictionary):
			continue
		var expected := DatumResourceWorkflow \
			.expected_kind(c)
		if expected == "":
			continue
		for r in ed.table.rows:
			if not (r is Dictionary):
				continue
			var value: Variant = (r.get("values", {})
				as Dictionary).get(str(c.get("name", "")))
			if value == null or str(value) == "":
				continue
			checked += 1
			var verdict := DatumResourceWorkflow \
				.check_value(value, expected)
			if not bool(verdict.get("ok", true)):
				lines.append("%s / %s: %s" % [
					str(r.get("id", "")),
					str(c.get("name", "")),
					str(verdict.get("message",
						verdict.get("error", "")))])
	if lines.is_empty():
		lines.append("✓ %d resource cell(s) checked, " \
			% checked + "all paths exist and fit " \
			+ "their column.")
	else:
		lines.push_front("%d problem(s) in %d checked " \
			% [lines.size(), checked] + "resource cells:")
	output.text = "\n".join(lines)

# --- Translation CSV / PO ------------------------------------

static func open_translation_io(ed) -> void:
	var dlg := _dialog(ed, "translation_dialog",
		"Translation CSV / PO", Vector2(760, 520))
	if not ed._tools11.has("translation_output"):
		var v := VBoxContainer.new()
		v.custom_minimum_size = Vector2(720, 440)
		dlg.add_child(v)
		var hint := Label.new()
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.text = "Godot translation CSV and gettext " \
			+ "PO/POT round-trip for <field>_<locale> " \
			+ "columns (name_en / name_ar). This sits " \
			+ "beside Export ▾ → Translations… " \
			+ "(.translation files); it does not " \
			+ "replace it."
		v.add_child(hint)
		var locales := LineEdit.new()
		locales.placeholder_text = "Locales, e.g. en, ar"
		locales.text = "en, ar"
		v.add_child(locales)
		var row := HBoxContainer.new()
		for spec in [["Export CSV…", "export_csv"],
				["Export PO…", "export_po"],
				["Export POT…", "export_pot"],
				["Import CSV…", "import_csv"],
				["Import PO…", "import_po"]]:
			var b := Button.new()
			b.text = str(spec[0])
			var mode := str(spec[1])
			b.pressed.connect(func() -> void:
				_translation_pick(ed, mode))
			row.add_child(b)
		v.add_child(row)
		var output := RichTextLabel.new()
		output.size_flags_vertical = \
			Control.SIZE_EXPAND_FILL
		output.selection_enabled = true
		v.add_child(output)
		ed._tools11["translation_locales"] = locales
		ed._tools11["translation_output"] = output
	dlg.popup_centered_ratio(0.7)

static func _translation_locales(ed) -> Array:
	var text := (ed._tools11["translation_locales"] \
		as LineEdit).text
	var out: Array = []
	for part in text.split(","):
		var loc := part.strip_edges()
		if loc != "":
			out.append(loc)
	return out if not out.is_empty() else ["en"]

static func _translation_pick(ed, mode: String) -> void:
	if ed.table == null:
		return
	if mode.begins_with("import") \
			and ed._locked_refuse("importing translations"):
		return
	var fd := FileDialog.new()
	fd.access = FileDialog.ACCESS_RESOURCES
	fd.file_mode = FileDialog.FILE_MODE_SAVE_FILE \
		if mode.begins_with("export") \
		else FileDialog.FILE_MODE_OPEN_FILE
	fd.filters = PackedStringArray(
		["*.csv ; Translation CSV"] if mode.ends_with("csv")
		else ["*.po, *.pot ; Gettext PO/POT"])
	ed.add_child(fd)
	fd.file_selected.connect(func(p: String) -> void:
		_translation_run(ed, mode, p)
		fd.queue_free())
	fd.canceled.connect(func() -> void: fd.queue_free())
	fd.popup_centered_ratio(0.6)

static func _translation_run(ed, mode: String,
		p: String) -> void:
	var output: RichTextLabel = \
		ed._tools11["translation_output"]
	var locales := _translation_locales(ed)
	var res: Dictionary = {}
	match mode:
		"export_csv":
			res = DatumTranslationIO.export_csv_file(
				ed.table, p, locales)
		"export_po":
			res = DatumTranslationIO.export_po_file(
				ed.table, p, str(locales[0]))
		"export_pot":
			res = DatumTranslationIO.export_pot_file(
				ed.table, p)
		"import_csv":
			ed._snapshot()
			res = DatumTranslationIO.import_csv_file(
				ed.table, p)
		"import_po":
			ed._snapshot()
			res = DatumTranslationIO.import_po_file(
				ed.table, p)
	if bool(res.get("ok", false)):
		var extra := ""
		if mode.begins_with("import"):
			extra = " Updated %d, created %d row(s)." % [
				int(res.get("updated", 0)),
				(res.get("created_rows", []) as Array)
					.size()]
			ed.refresh()
			ed._update_title()
		output.text = "✓ %s → %s.%s" % [mode, p, extra]
		ed._say(output.text)
	else:
		output.text = "⚠ " + str(res.get("error",
			"Translation step failed."))
		ed._say(output.text)
