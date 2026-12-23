@tool
extends RefCounted
## Report dialogs: schema migration (dry-run preview,
## apply as one Undo step), localization (missing-
## translation report and .translation export) and table
## compare (diff report). Static — the editor state a
## helper reads (table, dialog controls, the migration
## target/plan, the compare text) and the editor actions
## it calls back into are passed explicitly by
## datum_editor.gd's same-name wrappers; state that moves
## (the built controls, the refreshed migration plan)
## returns to the wrapper to store, or moves through its
## callbacks at the same point it moved inline (the
## migration target, the compare text). Native editor
## theme only — plain controls, and the help/button
## builders are the caller's.

## --- Schema migration action ---
## Edit -> Schema migration... picks another table file whose
## SCHEMA is the target; the dialog shows the core's dry-run
## plan (added/removed/renamed-candidate/retyped columns,
## constraint changes, lossy drops, cells that would become
## invalid) before anything changes. Apply is disabled while
## the plan blocks; the two checkboxes are the only overrides
## (drop removed columns anyway / accept newly-invalid cells),
## and each rename candidate gets its own checkbox feeding
## options.renames — unticked, it stays a remove + add.
## Lossy retype conversions are never overridable here either —
## the core refuses them by name. Applying pushes the normal
## Undo snapshot first, so one Ctrl+Z reverts the whole
## migration (schema, rows and editor_meta).

const EditorTheme := preload("datum_editor_theme.gd")
const EditorDialogChrome := preload(
	"datum_editor_dialog_chrome.gd")
const EditorText := preload("datum_editor_text.gd")

static func _build_migration_dialog(host: Control,
		dialog_help: Callable,
		refresh_migration_dialog: Callable,
		on_migration_confirmed: Callable,
		restore_lost_focus: Callable) -> Array:
	var migration_dialog: ConfirmationDialog
	var migration_label: RichTextLabel
	var migration_rename_box: VBoxContainer
	var migration_lossy_check: CheckBox
	var migration_invalid_check: CheckBox
	migration_dialog = ConfirmationDialog.new()
	migration_dialog.title = "Schema Migration"
	migration_dialog.ok_button_text = "Apply Migration"
	migration_dialog.cancel_button_text = "Cancel"
	migration_dialog.dialog_hide_on_ok = false
	var v := VBoxContainer.new()
	migration_dialog.add_child(v)
	dialog_help.call(migration_dialog,
		"Dry-run preview first. Apply is one Undo.")
	migration_label = RichTextLabel.new()
	migration_label.selection_enabled = true
	migration_label.custom_minimum_size = Vector2(EditorTheme._scaled(640), EditorTheme._scaled(340))
	v.add_child(migration_label)
	# One checkbox per rename candidate, rebuilt on every
	# refresh (_sync_migration_rename_checks); hidden while
	# the plan has no candidates. Scrolled, height capped
	# on sync: same-type removed x added pairs multiply,
	# and a hundred checkboxes must not push Apply off
	# the screen.
	var rename_scroll := ScrollContainer.new()
	rename_scroll.horizontal_scroll_mode = \
		ScrollContainer.SCROLL_MODE_DISABLED
	rename_scroll.visible = false
	migration_rename_box = VBoxContainer.new()
	migration_rename_box.size_flags_horizontal = \
		Control.SIZE_EXPAND_FILL
	migration_rename_box.visible = false
	rename_scroll.add_child(migration_rename_box)
	v.add_child(rename_scroll)
	migration_lossy_check = CheckBox.new()
	migration_lossy_check.text = "Drop removed columns even though they hold data (lossy)"
	migration_lossy_check.tooltip_text = "Off: a removed column with non-empty cells blocks the migration. On: those cells are dropped. Lossy type conversions (e.g. 1.5 to int) are refused either way."
	migration_lossy_check.toggled.connect(
		func(_on): refresh_migration_dialog.call())
	v.add_child(migration_lossy_check)
	migration_invalid_check = CheckBox.new()
	migration_invalid_check.text = "Accept cells that become invalid under the new rules"
	migration_invalid_check.tooltip_text = "Off: a cell that was clean and would break a new constraint (min/max, required, pattern, unique...) blocks the migration. On: it applies and Validate flags those cells."
	migration_invalid_check.toggled.connect(
		func(_on): refresh_migration_dialog.call())
	v.add_child(migration_invalid_check)
	migration_dialog.confirmed.connect(on_migration_confirmed)
	migration_dialog.visibility_changed.connect(func():
		if not migration_dialog.visible: restore_lost_focus.call())
	host.add_child(migration_dialog)
	return [migration_dialog, migration_label,
		migration_lossy_check, migration_invalid_check,
		migration_rename_box]

## Dry-run plan against a target (DatumTable / schema Array).
## Read-only: no undo entry, no dirty, table untouched.
static func migration_plan_for(table: DatumTable,
		commit_focused: Callable, target: Variant,
		options: Dictionary = {}) -> Dictionary:
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return {"ok": false, "can_apply": false,
					"applied": false,
					"error": "the typed cell was refused — fix it first"}
	if not table.has_method("migration_plan"):
		return {"ok": false, "can_apply": false, "applied": false,
			"error": "migration_plan() not available in this build"}
	return table.migration_plan(target, options)

## Apply a migration to the open table as one Undo step.
## A blocked plan changes nothing and pushes no undo entry.
static func apply_migration_to(table: DatumTable,
		locked_refuse: Callable,
		migration_plan_for: Callable,
		snapshot: Callable, discard_snapshot: Callable,
		discard_if_unchanged: Callable,
		log_history: Callable,
		migration_summary: Callable, refresh: Callable,
		say: Callable, sweep_state: Callable,
		target: Variant,
		options: Dictionary = {}) -> Dictionary:
	if locked_refuse.call("schema migration"):
		return {"ok": false, "can_apply": false, "applied": false,
			"error": "Workspace is locked"}
	var plan: Dictionary = migration_plan_for.call(target, options)
	if not bool(plan.get("can_apply", false)):
		say.call("⚠ Schema migration blocked — nothing changed. "
			+ EditorText._migration_issue_text(
				str(plan.get("error", ""))))
		return plan
	var pushed: bool = snapshot.call()
	var res: Dictionary = table.apply_migration(target, options)
	if not bool(res.get("applied", false)):
		if pushed: discard_snapshot.call()
		say.call("⚠ Schema migration refused — nothing changed. "
			+ EditorText._migration_issue_text(
				str(res.get("error", ""))))
		return res
	# An identical target applies cleanly and changes nothing: the snapshot
	# is discarded as unchanged, so there is no Undo step to promise and no
	# history to log — both would otherwise claim a migration that never
	# happened. Exact state equality decides, so a reorder-only or rule-only
	# migration still counts.
	if bool(discard_if_unchanged.call(pushed)):
		say.call("✓ Schema already matches — no changes, "
			+ "nothing applied and no Undo step added.")
		return res
	# Sweep the editor's live column-name state (filter,
	# sort, export set, widths, dialog targets) before the
	# refresh prunes it as stale: a renamed column's filter
	# was dropped and the view silently widened, while the
	# export set and widths kept naming dead columns. The
	# sweep returns any note the success line must carry
	# (a filter on a removed column), since refresh's own
	# prune note would be overwritten by the success say.
	var note := str(sweep_state.call(res))
	log_history.call("schema migration",
		migration_summary.call(res))
	refresh.call()
	say.call("✓ Schema migration applied — %s. One Undo reverts it; Ctrl+S saves.%s"
		% [migration_summary.call(res), note])
	return res

static func _open_migration_file(
		migration_dialog: ConfirmationDialog,
		migration_label: RichTextLabel,
		migration_lossy_check: CheckBox,
		migration_invalid_check: CheckBox,
		commit_focused: Callable,
		load_table_file: Callable, load_error: Callable,
		say: Callable, store_target: Callable,
		refresh_migration_dialog: Callable,
		p: String,
		migration_rename_box: Container = null) -> void:
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return
	# CACHE_MODE_IGNORE like Compare: migrating to this table's
	# own file must target the saved schema, not this object.
	var t: DatumTable = load_table_file.call(p)
	if not t:
		say.call("⚠ " + (str(load_error.call())
			if str(load_error.call()) != ""
			else "Not a Datum table resource: " + p))
		return
	# Stored through the callback at this point: unchecking
	# the boxes below fires the refresh, which must already
	# see the new target.
	store_target.call(t, p)
	# A ticked rename belongs to the previous target: clear
	# the candidate checkboxes before the unchecks below
	# fire a refresh, or that refresh plans the new target
	# with the old target's renames.
	_clear_migration_rename_checks(migration_rename_box)
	if migration_lossy_check: migration_lossy_check.button_pressed = false
	if migration_invalid_check: migration_invalid_check.button_pressed = false
	refresh_migration_dialog.call()
	migration_dialog.reset_size()
	migration_dialog.popup_centered()
	if migration_label: migration_label.grab_focus.call_deferred()

static func _clear_migration_rename_checks(
		migration_rename_box: Container) -> void:
	if migration_rename_box == null:
		return
	for child in migration_rename_box.get_children():
		migration_rename_box.remove_child(child)
		child.queue_free()
	migration_rename_box.visible = false
	var scroll := migration_rename_box.get_parent() \
		as ScrollContainer
	if scroll:
		scroll.visible = false

## Rebuild the per-candidate rename checkboxes from the
## refreshed plan. A ticked pair leaves the plan's
## rename_candidates (it is a renamed column now), so the
## ticked pairs are carried over and shown checked beside
## the remaining candidates — otherwise ticking a rename
## would make its own checkbox vanish and the choice could
## never be unticked. Ticking one candidate unticks any
## other sharing its old or new name: options.renames is
## {old: new}, so two ticks on one side could only
## silently drop one of them.
static func _sync_migration_rename_checks(
		migration_rename_box: Container,
		plan: Dictionary,
		refresh_migration_dialog: Callable) -> void:
	if migration_rename_box == null:
		return
	var ticked := {}  # "from\nto" -> [from, to]
	for child in migration_rename_box.get_children():
		if child is CheckBox and child.button_pressed \
				and child.has_meta("rename_from") \
				and child.has_meta("rename_to"):
			var from := str(child.get_meta("rename_from"))
			var to := str(child.get_meta("rename_to"))
			ticked[from + "\n" + to] = [from, to]
	var entries: Array = []
	var seen := {}
	for e in plan.get("rename_candidates", []):
		if not (e is Dictionary):
			continue
		var key := str(e.get("from", "")) + "\n" \
			+ str(e.get("to", ""))
		if seen.has(key):
			continue
		seen[key] = true
		entries.append(e)
	for key in ticked.keys():
		if not seen.has(key):
			entries.append({"from": ticked[key][0],
				"to": ticked[key][1], "type": ""})
	_clear_migration_rename_checks(migration_rename_box)
	if entries.is_empty():
		return
	var heading := Label.new()
	heading.text = "Possible renames — tick each one that " \
		+ "really is a rename (its values move):"
	migration_rename_box.add_child(heading)
	for e in entries:
		var from := str(e.get("from", ""))
		var to := str(e.get("to", ""))
		var type := str(e.get("type", ""))
		var check := CheckBox.new()
		check.text = "Rename %s to %s%s" % [from, to,
			" (%s)" % type if type != "" else ""]
		check.tooltip_text = "Tick if %s was renamed to %s: " \
			% [from, to] \
			+ "the values move to the new name. Unticked, " \
			+ "%s is removed and %s starts from its default." \
			% [from, to]
		check.set_meta("rename_from", from)
		check.set_meta("rename_to", to)
		check.set_pressed_no_signal(
			ticked.has(from + "\n" + to))
		check.toggled.connect(func(on: bool):
			if on:
				for other in migration_rename_box.get_children():
					if other is CheckBox and other != check \
							and other.button_pressed \
							and other.has_meta("rename_from") \
							and (str(other.get_meta(
									"rename_from")) == from
								or str(other.get_meta(
									"rename_to")) == to):
						other.set_pressed_no_signal(false)
			if refresh_migration_dialog.is_valid():
				refresh_migration_dialog.call())
		migration_rename_box.add_child(check)
	migration_rename_box.visible = true
	var scroll := migration_rename_box.get_parent() \
		as ScrollContainer
	if scroll:
		scroll.visible = true
		scroll.custom_minimum_size.y = \
			EditorTheme._rows_height(
				migration_rename_box, 190.0)

## Returns the refreshed plan for the wrapper to store,
## or null when there is nothing to refresh (the stored
## plan then stays as-is).
static func _refresh_migration_dialog(table: DatumTable,
		migration_target: Variant,
		migration_target_label: String,
		migration_dialog: ConfirmationDialog,
		migration_label: RichTextLabel, locked: bool,
		migration_plan_for: Callable,
		migration_options: Callable,
		migration_report_text: Callable,
		size_report: Callable,
		migration_summary: Callable,
		migration_rename_box: Container = null,
		refresh_migration_dialog: Callable = Callable()) -> Variant:
	if migration_target == null or migration_label == null:
		return null
	var migration_plan: Dictionary = migration_plan_for.call(
		migration_target, migration_options.call())
	_sync_migration_rename_checks(migration_rename_box,
		migration_plan, refresh_migration_dialog)
	migration_label.text = migration_report_text.call(
		migration_plan, migration_target_label)
	size_report.call(migration_label, migration_label.text)
	if migration_dialog.visible:
		migration_dialog.reset_size()
	migration_dialog.title = "Schema Migration — %s to %s" \
		% [table.table_name, migration_target_label.get_file()]
	var mig_ok := migration_dialog.get_ok_button()
	mig_ok.disabled = locked \
		or not bool(migration_plan.get("can_apply", false))
	# A grey Apply with no reason sent the user searching
	# the preview for which blocker was theirs to fix.
	mig_ok.tooltip_text = \
		"Workspace is locked — unlock to apply the migration" if locked \
		else "Blocked — resolve the issues listed above (the checkboxes below may unblock it)" \
		if not bool(migration_plan.get("can_apply", false)) \
		else "Apply: %s (one Undo reverts; Ctrl+S saves)" \
			% migration_summary.call(migration_plan)
	return migration_plan

static func _on_migration_confirmed(
		migration_target: Variant,
		migration_dialog: ConfirmationDialog,
		apply_migration_to: Callable,
		migration_options: Callable,
		refresh_migration_dialog: Callable) -> void:
	if migration_target == null:
		return
	var res: Dictionary = apply_migration_to.call(
		migration_target, migration_options.call())
	if bool(res.get("applied", false)):
		EditorDialogChrome._animate_dialog_out(migration_dialog)
	else:
		refresh_migration_dialog.call()

## --- Localization / TranslationServer action ---
## The core speaks <field>_<locale> string columns
## (name_en/name_ar) -> Translation resources; this is its
## editor action: check what is missing, export .translation
## files for Project Settings > Internationalization.
## Registering into the editor's TranslationServer is NOT
## offered here (it would leak into every other tool); game
## code calls Datum.register_translations(path, [...]).

## Locales the schema itself suggests: suffixes of string columns that pair
## up (name_en + name_ar -> en, ar). Only a prefill for the dialog — the
## user edits the list. ISO 639-1 language codes a column suffix may spell.
## The prefill would otherwise accept any paired suffix, so string columns
## damage_min/damage_max would suggest locales "max, min" and the export
## would then write damage values as translations under ok=true.
const _KNOWN_LANGUAGES := "aa ab ae af ak am an ar as av ay az ba be bg bh bi bm bn bo br bs ca ce ch co cr cs cu cv cy da de dv dz ee el en eo es et eu fa ff fi fj fo fr fy ga gd gl gn gu gv ha he hi ho hr ht hu hy ia id ie ig ii ik io is it iu ja jv ka kg ki kj kk kl km kn ko kr ks ku kv kw ky la lb lg li ln lo lt lu lv mg mh mi mk ml mn mr ms mt my na nb nd ne ng nl nn no nr nv ny oc oj om or os pa pi pl ps pt qu rm rn ro ru rw sa sc sd se sg si sk sl sm sn so sq sr ss st su sv sw ta te tg th ti tk tl tn to tr ts tt ty ug uk ur uz ve vi vo wa wo xh yi yo za zh zu"

## Locale a column name ends with, canonical spelling, or
## "" — <field>_<lang>, <field>_<lang>_<REGION> and
## <field>_<lang>_<Script>[_<REGION>] with a known language,
## so name_en_US suggests en_US (the old last-segment read
## saw field name_en in locale "US" and suggested nothing).
static func _column_locale(n: String) -> Array:
	var parts := n.split("_")
	if parts.size() < 2:
		return []
	var langs := _KNOWN_LANGUAGES.split(" ")
	# Longest locale suffix first: lang_Script_REGION,
	# lang_REGION / lang_Script, then plain lang.
	for take in [3, 2, 1]:
		if parts.size() <= take:
			continue
		var seg: Array = []
		for i in range(parts.size() - take, parts.size()):
			seg.append(str(parts[i]))
		var lang := str(seg[0]).to_lower()
		if lang.length() != 2 or lang not in langs:
			continue
		var ok := true
		for i in range(1, seg.size()):
			var part := str(seg[i])
			# Region is 2 letters (or 3 digits), script 4.
			if not ((part.length() == 2 and part.is_valid_identifier())
					or part.length() == 4
					or (part.length() == 3 and part.is_valid_int())):
				ok = false
		if not ok:
			continue
		var field_parts: Array = []
		for i in parts.size() - take:
			field_parts.append(str(parts[i]))
		return ["_".join(field_parts),
			DatumTable._canonical_locale("_".join(seg))]
	return []

static func detected_locales(table: DatumTable) -> Array:
	var suffixes := {}
	for c in table.columns:
		if not (c is Dictionary): continue
		if str(c.get("type", "")) != "string": continue
		var found := _column_locale(str(c.get("name", "")))
		if found.is_empty(): continue
		var field := str(found[0])
		var loc := str(found[1])
		if not suffixes.has(field): suffixes[field] = []
		if loc not in suffixes[field]:
			(suffixes[field] as Array).append(loc)
	var out: Array = []
	for field in suffixes:
		if (suffixes[field] as Array).size() >= 2:
			for loc in suffixes[field]:
				if not out.has(loc): out.append(loc)
	out.sort()
	return out

## Missing-translation + export-preview report for the
## dialog (and tests): the core reports, merged with a
## human text. Read-only.
static func localization_report(table: DatumTable,
		locales: Array) -> Dictionary:
	var missing: Dictionary = table.missing_translations(locales) \
		if locales.size() >= 2 else {"missing_count": 0,
			"missing": [], "text": "", "error": ""}
	var preview: Dictionary = table.to_translations(locales)
	var lines: Array = []
	if str(preview.get("error", "")) != "":
		lines.append("⚠ " + str(preview.error))
		lines.append("Name string columns <field>_<locale> "
			+ "(name_en, name_ar) and list those locales above.")
	else:
		lines.append(str(preview.text))
		lines.append("Keys look like %s — tr(key) resolves "
			% table.translation_key("<row_id>", "<field>")
			+ "them once registered in game code "
			+ "(Datum.register_translations) or the "
			+ ".translation files are added in Project "
			+ "Settings > Internationalization.")
		if int(missing.get("missing_count", 0)) > 0:
			lines.append("")
			lines.append(str(missing.text))
		elif locales.size() >= 2:
			lines.append("Nothing missing for %s."
				% ", ".join(locales))
	return {"ok": bool(preview.get("ok", false)),
		"error": str(preview.get("error", "")),
		"locales": locales,
		"message_count": int(preview.get("message_count", 0)),
		"missing_count": int(missing.get("missing_count", 0)),
		"missing": missing.get("missing", []),
		"text": "\n".join(lines)}

## Export .translation files into a directory (created when
## missing). Same report shape as the core save_translations.
static func export_translations(table: DatumTable,
		commit_focused: Callable, log_history: Callable,
		say: Callable, dir_path: String,
		locales: Array) -> Dictionary:
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return {"ok": false,
					"error": "the typed cell was refused — fix it first; nothing exported"}
	var res: Dictionary = table.save_translations(dir_path, locales)
	if str(res.get("error", "")) == "":
		log_history.call("export", dir_path)
		say.call("Exported %d translation %s for %s to %s — add the .translation files in Project Settings > Internationalization, or register in code with Datum.register_translations." % [
			int(res.get("message_count", 0)),
			"message" if int(res.get("message_count", 0)) == 1 else "messages",
			", ".join(locales), dir_path])
	else:
		say.call("⚠ " + str(res.error))
	return res

static func _loc_locales(loc_locales: LineEdit) -> Array:
	var out: Array = []
	for part in loc_locales.text.split(","):
		var loc := part.strip_edges()
		if loc != "" and not out.has(loc):
			out.append(loc)
	return out

static func _refresh_localization(
		loc_dialog: AcceptDialog, loc_locales: LineEdit,
		loc_report: RichTextLabel,
		localization_report: Callable,
		size_report: Callable, scaled: Callable,
		loc_export_btn: Button = null) -> void:
	if loc_report == null:
		return
	var locales: Array = _loc_locales(loc_locales)
	var report: Dictionary = localization_report.call(locales) \
		if not locales.is_empty() else {}
	loc_report.text = str(report.get("text", "")) \
		if not locales.is_empty() else \
		"Type the locales your <field>_<locale> columns use, e.g. en, ar."
	# Export stays off, with the reason, when there is
	# nothing to export — instead of opening a folder picker
	# and only then refusing. Like Export Columns.
	if loc_export_btn:
		var err := str(report.get("error", ""))
		loc_export_btn.disabled = locales.is_empty() or err != ""
		loc_export_btn.tooltip_text = \
			"Type the locales first (e.g. en, ar) — export writes one .translation file per locale" \
			if locales.is_empty() else \
			err + " — fix the locales/columns above first" \
			if err != "" else \
			"Write one <table>_<locale>.translation file per locale into a folder you pick"
	size_report.call(loc_report, loc_report.text, scaled.call(560.0))
	if loc_dialog and loc_dialog.visible:
		loc_dialog.reset_size()

static func _open_localization_dialog(
		loc_dialog: AcceptDialog, loc_locales: LineEdit,
		commit_focused: Callable,
		detected_locales: Callable,
		refresh_localization: Callable) -> void:
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return
	if loc_locales.text.strip_edges() == "":
		var found: Array = detected_locales.call()
		loc_locales.text = ", ".join(found) \
			if not found.is_empty() else "en, ar"
	refresh_localization.call()
	loc_dialog.reset_size()
	loc_dialog.popup_centered()
	loc_locales.grab_focus.call_deferred()

static func _build_localization_dialog(host: Control,
		dialog_help: Callable, btn: Callable,
		refresh_localization: Callable,
		export_translations: Callable,
		loc_locales_of: Callable,
		localization_report: Callable,
		restore_lost_focus: Callable) -> Array:
	var loc_dialog: AcceptDialog
	var loc_locales: LineEdit
	var loc_report: RichTextLabel
	var loc_dir_dialog: FileDialog
	loc_dialog = AcceptDialog.new()
	loc_dialog.title = "Localization (TranslationServer)"
	loc_dialog.ok_button_text = "Close"
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = EditorTheme._scaled(560)
	loc_dialog.add_child(v)
	dialog_help.call(loc_dialog,
		"<field>_<locale> columns (name_en) export as .translation files.")
	var row := HBoxContainer.new()
	var l := Label.new(); l.text = "Locales"
	l.custom_minimum_size.x = EditorTheme._scaled(118)
	row.add_child(l)
	loc_locales = LineEdit.new()
	loc_locales.placeholder_text = "en, ar"
	loc_locales.tooltip_text = "Comma-separated locales matching your <field>_<locale> string columns, e.g. en, ar (ar_EG reads ar at runtime)"
	loc_locales.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	loc_locales.text_changed.connect(
		func(_t): refresh_localization.call())
	row.add_child(loc_locales)
	v.add_child(row)
	loc_report = RichTextLabel.new()
	loc_report.selection_enabled = true
	loc_report.custom_minimum_size = Vector2(EditorTheme._scaled(560), EditorTheme._scaled(96))  # sized to content on refresh
	v.add_child(loc_report)
	# Created before the button whose lambda opens it, so the
	# lambda captures the dialog itself, not an empty slot.
	loc_dir_dialog = FileDialog.new()
	var export_btn: Button = btn.call(
		"Export .translation files…", func():
			loc_dir_dialog.popup_centered_ratio(0.6),
		"Write one <table>_<locale>.translation file per locale into a folder you pick")
	export_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(export_btn)
	loc_dir_dialog.access = FileDialog.ACCESS_RESOURCES
	loc_dir_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	loc_dir_dialog.title = "Folder for .translation files"
	loc_dir_dialog.dir_selected.connect(func(d):
		var res: Dictionary = export_translations.call(d,
			loc_locales_of.call())
		# Size to the grown report (and refit the open dialog): the Wrote/⚠
		# outcome would otherwise append below the fold of the unchanged
		# window, so a successful export would read as nothing happening.
		var outcome: String
		if str(res.get("error", "")) == "":
			outcome = "\n\nWrote: " + ", ".join(
				(res.get("files", {}) as Dictionary).values())
		else:
			outcome = "\n\n⚠ " + str(res.error)
		EditorDialogChrome._size_report(loc_report,
			str(localization_report.call(
				loc_locales_of.call()).text) + outcome,
			EditorTheme._scaled(560.0)))
	loc_dialog.add_child(loc_dir_dialog)
	loc_dialog.visibility_changed.connect(func():
		if not loc_dialog.visible: restore_lost_focus.call())
	host.add_child(loc_dialog)
	return [loc_dialog, loc_locales, loc_report,
		loc_dir_dialog, export_btn]

## --- Compare action ---
static func _build_compare_dialog(host: Control,
		btn: Callable, clipboard_ok: Callable,
		get_compare_text: Callable, say: Callable,
		restore_lost_focus: Callable) -> Array:
	var compare_dialog: AcceptDialog
	var compare_label: RichTextLabel
	var compare_copy_btn: Button
	compare_dialog = AcceptDialog.new(); compare_dialog.title = "Compare Tables"
	compare_dialog.ok_button_text = "Close"
	var v := VBoxContainer.new(); compare_dialog.add_child(v)
	compare_label = RichTextLabel.new()
	compare_label.selection_enabled = true
	compare_label.custom_minimum_size = Vector2(EditorTheme._scaled(600), EditorTheme._scaled(400))
	v.add_child(compare_label)
	# The copy lambda relabels its own button; the holder
	# lets it reach the button _btn is about to return.
	var copy_holder: Array = [null]
	compare_copy_btn = btn.call("Copy report", func():
		if not clipboard_ok.call():
			copy_holder[0].text = "Clipboard unavailable"
			return
		DisplayServer.clipboard_set(str(get_compare_text.call()))
		copy_holder[0].text = "Copied ✓"
		say.call("Compare report copied to the clipboard."))
	copy_holder[0] = compare_copy_btn
	compare_copy_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(compare_copy_btn)
	compare_dialog.visibility_changed.connect(func():
		if not compare_dialog.visible: restore_lost_focus.call())
	host.add_child(compare_dialog)
	return [compare_dialog, compare_label, compare_copy_btn]

static func compare_with_file(commit_focused: Callable,
		load_table_file: Callable, load_error: Callable,
		say: Callable, compare_with_table: Callable,
		p: String) -> Dictionary:
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return {}
	# CACHE_MODE_IGNORE like open_table: comparing against this
	# table's own file must diff the saved state, not this object.
	var t: DatumTable = load_table_file.call(p)
	if not t:
		say.call("⚠ " + (str(load_error.call())
			if str(load_error.call()) != ""
			else "Not a Datum table resource: " + p))
		return {}
	return compare_with_table.call(t, p)

## Read-only: neither table is modified, no undo entry, no dirty.
## The diff itself is the core's (DatumTable.diff_table); this only
## renders it. Guarded with has_method so the editor still loads
## against a core without it.
static func compare_with_table(table: DatumTable,
		compare_dialog: AcceptDialog,
		compare_label: RichTextLabel,
		compare_copy_btn: Button, say: Callable,
		diff_report_text: Callable,
		diff_summary: Callable, size_report: Callable,
		store_compare_text: Callable,
		other: DatumTable, label: String = "") -> Dictionary:
	if other == null:
		say.call("⚠ Nothing to compare with.")
		return {}
	if not table.has_method("diff_table"):
		say.call("⚠ Compare is not available in this build (datum_table.gd has no diff_table()).")
		return {"ok": false, "error": "diff_table() not available"}
	var res: Variant = table.call("diff_table", other)
	if not (res is Dictionary):
		say.call("⚠ Compare failed: diff_table() returned no report.")
		return {"ok": false, "error": "diff_table() returned no report"}
	var other_label := label if label != "" else other.table_name
	var compare_text: String = diff_report_text.call(res,
		other_label)
	store_compare_text.call(compare_text)
	if compare_label:
		compare_label.text = compare_text
		size_report.call(compare_label, compare_text)
		if compare_copy_btn: compare_copy_btn.text = "Copy report"
		compare_dialog.title = "Compare — %s vs %s" % [table.table_name, other_label.get_file()]
		compare_dialog.reset_size()  # refit to this report, not the last size
		compare_dialog.popup_centered()
		# Report first, not Close: so scroll/copy keys work.
		compare_label.grab_focus.call_deferred()
	say.call(diff_summary.call(res, other_label))
	return res

