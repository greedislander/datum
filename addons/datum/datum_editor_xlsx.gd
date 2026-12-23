@tool
extends RefCounted
## XLSX import/export doors for the editor: availability
## (the datum_xlsx module, or a test override, may be absent —
## the menu actions stay visible and refuse by name), the
## Import/Export menu openers, and the module-door adapters
## that write/read a workbook through datum_xlsx.gd (or a core
## export_xlsx/to_xlsx/from_xlsx action when one lands).
## Static — the editor state these read (table, the shared
## file dialog, the module override) and the editor helpers
## they call back into (module lookup, lock refusal, status,
## discard confirm, dialog configure, focus commit,
## suggested filename) ride on the host passed by
## datum_editor.gd's same-name wrappers. The export-result and
## byte-writing shapes stay in datum_editor_text.gd.
const EditorText := preload("datum_editor_text.gd")

## True when this build carries the XLSX module (or a test
## override). The menu actions stay visible either way and
## refuse by name when absent, so the feature is findable
## and the reason is honest instead of a dead click.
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

static func xlsx_available(ed) -> bool:
	return ed._module_script(ed.XLSX_MODULE_PATH,
		ed._xlsx_script_override) != null

static func _xlsx_unavailable(_ed) -> String:
	return "XLSX needs the datum_xlsx module, which is not in this build — Import/Export CSV or JSON instead, or update the addon."

static func _open_xlsx_import(ed) -> void:
	# Guards before the discard confirm: never ask to throw
	# edits away for an import that cannot run.
	if ed._locked_refuse(
			"importing (it would replace the locked table)"):
		return
	if not xlsx_available(ed):
		ed._say("⚠ " + _xlsx_unavailable(ed))
		return
	ed._confirm_discard(func():
		ed._configure_csv_dialog("import_xlsx",
			"Import Excel workbook",
			["*.xlsx,*.ods ; Excel / ODS workbook"],
			FileDialog.FILE_MODE_OPEN_FILE, "")
		ed.csv_dialog.popup_centered_ratio(0.6))

static func _open_xlsx_export(ed) -> void:
	if _commit_refused(ed): return
	if not xlsx_available(ed):
		ed._say("⚠ " + _xlsx_unavailable(ed))
		return
	ed._configure_csv_dialog("export_xlsx",
		"Export Excel workbook",
		["*.xlsx ; Excel workbook"],
		FileDialog.FILE_MODE_SAVE_FILE,
		ed._suggested_filename(".xlsx"))
	ed.csv_dialog.popup_centered_ratio(0.6)

## Write this table as .xlsx through datum_xlsx.gd (or a core
## export_xlsx/to_xlsx action when that lands instead).
## {ok, error, issues}; the module may write the file
## itself or hand back workbook bytes for us to write.
static func export_xlsx_to(ed, p: String) -> Dictionary:
	if not p.to_lower().ends_with(".xlsx"):
		p += ".xlsx"
	var inst = ed._module_instance(ed.XLSX_MODULE_PATH,
		ed._xlsx_script_override)
	var res = ed._call_module_door(inst,
		["export_table", "export_xlsx", "write_xlsx",
			"save_xlsx", "export_to_xlsx", "to_xlsx_file",
			"to_xlsx"],
		{0: [], 1: [ed.table], 2: [ed.table, p], 3: [ed.table, p, {}],
			-1: [ed.table, p]})
	if not res.found and ed.table \
			and ed.table.has_method("export_xlsx"):
		res = {"found": true,
			"value": ed.table.call("export_xlsx", p)}
	if not res.found and ed.table and ed.table.has_method("to_xlsx"):
		res = {"found": true, "value": ed.table.call("to_xlsx")}
	if not res.found:
		return {"ok": false, "error": _xlsx_unavailable(ed),
			"issues": []}
	return _xlsx_export_result(ed, res.value, p)

static func _xlsx_export_result(_ed, value: Variant,
		p: String) -> Dictionary:
	return EditorText._xlsx_export_result(value, p)

static func _write_xlsx_bytes(_ed, p: String,
		bytes: PackedByteArray) -> Dictionary:
	return EditorText._write_xlsx_bytes(p, bytes)

## Read a .xlsx through datum_xlsx.gd (or a core from_xlsx
## action). {ok, error, table, issues}; does not swap the
## open table — the pick handler does, like CSV/JSON.
static func import_xlsx_from(ed, p: String,
		sheet: String = "") -> Dictionary:
	var inst = ed._module_instance(ed.XLSX_MODULE_PATH,
		ed._xlsx_script_override)
	var res = ed._call_module_door(inst,
		["import_file", "import_xlsx", "read_xlsx",
			"load_xlsx", "from_xlsx", "import_table",
			"parse_xlsx"],
		{0: [], 1: [p],
			2: [p, "Imported"],
			3: [p, "Imported",
				{"sheet": sheet} if sheet != "" else {}],
			-1: [p]})
	if not res.found and ed.table \
			and ed.table.has_method("from_xlsx"):
		res = {"found": true,
			"value": ed.table.call("from_xlsx", p)}
	if not res.found:
		return {"ok": false, "error": _xlsx_unavailable(ed),
			"table": null, "issues": []}
	var value: Variant = res.value
	if value is DatumTable:
		return {"ok": true, "error": "", "table": value,
			"issues": []}
	if value is Dictionary:
		var d := value as Dictionary
		var issues: Array = d.get("issues", []) \
			if d.get("issues") is Array else []
		if d.get("table") is DatumTable \
				and str(d.get("error", "")) == "":
			return {"ok": true, "error": "", "table": d.table,
				"issues": issues,
				"inferred": d.get("inferred", {}),
				"synthesized_ids":
					bool(d.get("synthesized_ids", false))}
		return {"ok": false, "table": null, "issues": issues,
			"error": str(d.get("error",
				"XLSX import failed for %s." % p))}
	return {"ok": false, "table": null, "issues": [],
		"error": "XLSX module returned no table for %s." % p}
