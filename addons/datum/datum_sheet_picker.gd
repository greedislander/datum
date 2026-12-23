@tool
class_name DatumSheetPicker
extends RefCounted
## Pick which sheet of an Excel workbook to import.
##
## DatumXlsx.import_file silently takes the active/first
## data sheet unless options.sheet names one — fine for a
## one-sheet file, a wrong-table surprise for a workbook
## with Weapons + Armor + Loot. This is the missing step
## in front of it, built on DatumXlsx.list_sheets:
##
##   var plan := DatumSheetPicker.plan(path)
##   if plan.needs_choice:
##       DatumSheetPicker.show_dialog(self, path,
##           func(sheet): import_it(sheet))
##   else:
##       import_it(plan.default_sheet)
##
## or in one call, refusing to guess when several data
## sheets exist:
##
##   var res := DatumSheetPicker.import_sheet(path, "Armor")
##   var res2 := DatumSheetPicker.import_sheet(path)
##   # res2.ok == false when a choice is needed; it names
##   # the sheets instead of importing the first one.
##
## The hidden _datum_schema sheet Datum writes on export
## is never offered as a choice. Choice indexes count data
## sheets only, matching DatumXlsx's options.sheet index.


## {ok, error, path, sheets, data_sheets, choices,
## needs_choice, default_sheet, default_index,
## selected_sheet, message}
## choices: [{index, name, label}] over data sheets.
## options.preferred (String) pre-selects a sheet by name
## (exact, then case-insensitive) when it exists.
static func plan(path: String,
		options: Dictionary = {}) -> Dictionary:
	var out := {"ok": false, "error": "", "path": path,
		"sheets": [], "data_sheets": [], "choices": [],
		"needs_choice": false, "default_sheet": "",
		"default_index": -1, "selected_sheet": "",
		"message": ""}
	if path.strip_edges().is_empty():
		out.error = "No workbook path given"
		out.message = out.error
		return out
	if not FileAccess.file_exists(path):
		out.error = "No such file: " + path
		out.message = out.error
		return out
	var sheets := DatumXlsx.list_sheets(path)
	out.sheets = sheets
	if sheets.is_empty():
		out.error = "%s is not a readable Excel/ODS workbook " \
			% path + "(no sheets could be listed)"
		out.message = out.error
		return out
	var data: Array = []
	for name in sheets:
		if str(name).to_lower() \
				!= DatumXlsx.SCHEMA_SHEET.to_lower():
			data.append(str(name))
	out.data_sheets = data
	if data.is_empty():
		out.error = "%s holds only Datum's schema sheet; " \
			% path + "there is no data sheet to import"
		out.message = out.error
		return out
	for i in data.size():
		out.choices.append({"index": i, "name": data[i],
			"label": data[i]})
	out.ok = true
	out.default_sheet = data[0]
	out.default_index = 0
	out.needs_choice = data.size() > 1
	out.selected_sheet = data[0]
	var preferred := str(options.get("preferred", ""))
	if preferred != "":
		var picked := resolve(out, preferred)
		if picked.ok:
			out.selected_sheet = str(picked.sheet)
	out.message = "One data sheet: %s." % data[0] \
		if not out.needs_choice else \
		"%d data sheets (%s); pick one to import." % [
			data.size(), ", ".join(data)]
	return out


## Turn a pick — sheet name (exact, then case-insensitive)
## or data-sheet index — into {ok, sheet, index, error}.
## Accepts a plan() result or a workbook path.
static func resolve(plan_or_path: Variant,
		choice: Variant) -> Dictionary:
	var p: Dictionary = plan_or_path \
		if plan_or_path is Dictionary \
		else plan(str(plan_or_path))
	if not bool(p.get("ok", false)):
		return {"ok": false, "sheet": "", "index": -1,
			"error": str(p.get("error",
				"Workbook cannot be read"))}
	var data: Array = p.get("data_sheets", [])
	if choice is int:
		if choice >= 0 and choice < data.size():
			return {"ok": true, "sheet": str(data[choice]),
				"index": choice, "error": ""}
		return {"ok": false, "sheet": "", "index": -1,
			"error": "Sheet index %d is out of range; the " \
				% choice + "workbook has %d data sheet(s): %s" \
				% [data.size(), ", ".join(data)]}
	var want := str(choice).strip_edges()
	if want == "":
		return {"ok": false, "sheet": "", "index": -1,
			"error": "No sheet picked; the workbook has: %s" \
				% ", ".join(data)}
	for i in data.size():
		if str(data[i]) == want:
			return {"ok": true, "sheet": want, "index": i,
				"error": ""}
	for i in data.size():
		if str(data[i]).to_lower() == want.to_lower():
			return {"ok": true, "sheet": str(data[i]),
				"index": i, "error": ""}
	return {"ok": false, "sheet": "", "index": -1,
		"error": "No data sheet named '%s'; the workbook " \
			% want + "has: %s" % ", ".join(data)}


## Import one sheet through DatumXlsx.import_file.
## choice null means "only when there is nothing to
## choose": a multi-sheet workbook then fails by name
## instead of silently importing its first sheet.
## Returns DatumXlsx's result plus {sheet, sheet_index,
## sheets, data_sheets, needs_choice}.
static func import_sheet(path: String,
		choice: Variant = null,
		p_name: String = "Imported") -> Dictionary:
	var p := plan(path)
	if not p.ok:
		return {"ok": false, "error": p.error, "table": null,
			"issues": [], "sheet": "", "sheet_index": -1,
			"sheets": p.sheets, "data_sheets": p.data_sheets,
			"needs_choice": false}
	if choice == null and p.needs_choice:
		return {"ok": false, "table": null, "issues": [],
			"error": p.message, "sheet": "",
			"sheet_index": -1, "sheets": p.sheets,
			"data_sheets": p.data_sheets,
			"needs_choice": true}
	var picked := resolve(p, p.default_sheet \
		if choice == null else choice)
	if not picked.ok:
		return {"ok": false, "error": picked.error,
			"table": null, "issues": [], "sheet": "",
			"sheet_index": -1, "sheets": p.sheets,
			"data_sheets": p.data_sheets,
			"needs_choice": p.needs_choice}
	var res := DatumXlsx.import_file(path, p_name,
		{"sheet": str(picked.sheet)})
	res["sheet"] = str(picked.sheet)
	res["sheet_index"] = int(picked.index)
	res["sheets"] = p.sheets
	res["data_sheets"] = p.data_sheets
	res["needs_choice"] = p.needs_choice
	return res


## A plain pick-a-sheet dialog for a plan() result. The
## caller adds it to the tree (or use show_dialog).
## on_chosen(sheet_name) fires on OK / double-click;
## on_cancelled() on cancel/close when given.
static func build_dialog(p: Dictionary,
		on_chosen: Callable,
		on_cancelled: Callable = Callable()) -> ConfirmationDialog:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Import Excel sheet"
	dialog.ok_button_text = "Import"
	var list := ItemList.new()
	list.custom_minimum_size = Vector2(320, 180)
	for entry in p.get("choices", []):
		list.add_item(str(entry.get("label", "")))
	var selected := 0
	for i in (p.get("data_sheets", []) as Array).size():
		if str(p.data_sheets[i]) \
				== str(p.get("selected_sheet", "")):
			selected = i
	if list.item_count > 0:
		list.select(selected)
	dialog.add_child(list)
	var finish := func() -> void:
		var picked := list.get_selected_items()
		var index := picked[0] if not picked.is_empty() \
			else selected
		if on_chosen.is_valid():
			on_chosen.call(str(p.data_sheets[index]))
	dialog.confirmed.connect(finish)
	list.item_activated.connect(func(_index: int) -> void:
		dialog.hide()
		finish.call())
	if on_cancelled.is_valid():
		dialog.canceled.connect(func() -> void:
			on_cancelled.call())
	return dialog


## plan() + dialog in one step. A single data sheet (or
## options.auto_single=false to always ask) skips the
## dialog and calls on_chosen right away. Returns the
## plan plus {dialog} (null when no dialog was shown).
static func show_dialog(parent: Node, path: String,
		on_chosen: Callable,
		options: Dictionary = {}) -> Dictionary:
	var p := plan(path, options)
	p["dialog"] = null
	if not p.ok:
		return p
	if not p.needs_choice \
			and bool(options.get("auto_single", true)):
		if on_chosen.is_valid():
			on_chosen.call(str(p.default_sheet))
		return p
	var dialog := build_dialog(p, on_chosen,
		options.get("on_cancelled", Callable()))
	parent.add_child(dialog)
	dialog.popup_centered()
	p["dialog"] = dialog
	return p
