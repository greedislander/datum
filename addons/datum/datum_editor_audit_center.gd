@tool
class_name DatumEditorAuditCenter
extends VBoxContainer
## Project Data Audit Center panel: a plain, clickable
## issue list over DatumAuditCenter reports. Native
## controls and theme only — no custom colours, so it
## sits inside the editor (or any Control host) as-is.
##
## This file is deliberately not wired into plugin.gd /
## datum_editor.gd: the host adds the panel where it
## wants it and connects navigation_requested(issue) to
## its own "open table / select row / select column"
## action. Every issue Dictionary carries table, row and
## column for that jump (see datum_audit_center.gd).
##
## var panel := DatumEditorAuditCenter.new()
## panel.navigation_requested.connect(
##     func(issue): open_table_at(issue.table,
##         issue.row, issue.column))
## panel.scan_folder("res://data")
##
## Re-scanning keeps the previous report and shows the
## diff line (added / resolved / unchanged) above the
## list, so fixing a problem and pressing Scan again
## proves the fix instead of just shortening the list.

signal navigation_requested(issue: Dictionary)
signal report_changed(report: Dictionary)

const FILTERS := ["All issues", "Broken refs",
	"Missing resources", "Schema", "Validation",
	"Dependency", "Scan"]
const FILTER_CATEGORIES := ["", "broken_ref",
	"missing_resource", "schema", "validation",
	"dependency", "scan"]

var _folder_edit: LineEdit
var _scan_button: Button
var _filter: OptionButton
var _summary_label: Label
var _diff_label: Label
var _list: ItemList
var _report: Dictionary = {}
var _visible_issues: Array = []
var _navigation_callback: Callable

func _init() -> void:
	var toolbar := HBoxContainer.new()
	add_child(toolbar)
	_folder_edit = LineEdit.new()
	_folder_edit.placeholder_text = "Folder to audit, e.g. res://data"
	_folder_edit.size_flags_horizontal = \
		Control.SIZE_EXPAND_FILL
	_folder_edit.text_submitted.connect(
		func(_text): scan_folder(_folder_edit.text))
	toolbar.add_child(_folder_edit)
	_scan_button = Button.new()
	_scan_button.text = "Scan"
	_scan_button.pressed.connect(
		func(): scan_folder(_folder_edit.text))
	toolbar.add_child(_scan_button)
	_filter = OptionButton.new()
	for label in FILTERS:
		_filter.add_item(label)
	_filter.item_selected.connect(
		func(_index): _refresh_list())
	toolbar.add_child(_filter)
	_summary_label = Label.new()
	_summary_label.text = "No audit yet."
	_summary_label.autowrap_mode = \
		TextServer.AUTOWRAP_WORD_SMART
	add_child(_summary_label)
	_diff_label = Label.new()
	_diff_label.autowrap_mode = \
		TextServer.AUTOWRAP_WORD_SMART
	_diff_label.visible = false
	add_child(_diff_label)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_on_item_selected)
	_list.item_activated.connect(_on_item_selected)
	add_child(_list)

## Audit a folder now. The previous report (if any) is
## diffed against the new one and the diff line shown.
## Returns the new report.
func scan_folder(folder: String) -> Dictionary:
	_folder_edit.text = folder
	var previous := _report
	var report := DatumAuditCenter.audit_folder(folder)
	if not previous.is_empty():
		var diff := DatumAuditCenter.diff_reports(
			previous, report)
		_diff_label.text = str(diff.text).split("\n")[0]
		_diff_label.visible = true
	set_report(report)
	return report

## Show a report built elsewhere (audit_tables(), a CI
## run, a test). Clears the diff line.
func set_report(report: Dictionary) -> void:
	_report = report
	if _diff_label != null and report.is_empty():
		_diff_label.visible = false
	_refresh_list()
	report_changed.emit(report)

func get_report() -> Dictionary:
	return _report

## Issues currently shown, after the category filter.
func visible_issues() -> Array:
	return _visible_issues.duplicate()

func issue_count() -> int:
	return _visible_issues.size()

## The selected issue Dictionary, {} when none.
func selected_issue() -> Dictionary:
	var selected := _list.get_selected_items()
	if selected.is_empty() \
			or selected[0] >= _visible_issues.size():
		return {}
	return _visible_issues[selected[0]]

## Select (and navigate to) the issue at a visible index,
## as a click would. False when out of range.
func select_issue(index: int) -> bool:
	if index < 0 or index >= _visible_issues.size():
		return false
	_list.select(index)
	_on_item_selected(index)
	return true

## Set the category filter by category name ("",
## "broken_ref", "missing_resource", "schema",
## "validation", "dependency", "scan"). False when the
## name is unknown.
func set_filter(category: String) -> bool:
	var index := FILTER_CATEGORIES.find(category)
	if index < 0:
		return false
	_filter.select(index)
	_refresh_list()
	return true

## Alternative to the signal: one Callable(issue) the
## host wants called on every navigation request.
func set_navigation_callback(callback: Callable) -> void:
	_navigation_callback = callback

func _refresh_list() -> void:
	_visible_issues.clear()
	_list.clear()
	if _report.is_empty():
		_summary_label.text = "No audit yet."
		return
	var summary: Dictionary = _report.get("summary", {})
	_summary_label.text = \
		"%d tables, %d rows — %d issues (%d errors, %d warnings). Broken refs: %d, missing resources: %d, schema: %d." \
		% [int(summary.get("table_count", 0)),
		int(summary.get("row_count", 0)),
		int(summary.get("issue_count", 0)),
		int(summary.get("error_count", 0)),
		int(summary.get("warning_count", 0)),
		int(summary.get("broken_ref_count", 0)),
		int(summary.get("missing_resource_count", 0)),
		int(summary.get("schema_issue_count", 0))]
	var category := str(FILTER_CATEGORIES[
		_filter.selected]) if _filter.selected >= 0 else ""
	for issue in _report.get("issues", []):
		if not (issue is Dictionary):
			continue
		if category != "" \
				and str(issue.category) != category:
			continue
		_visible_issues.append(issue)
		_list.add_item(_issue_text(issue))
		_list.set_item_tooltip(
			_list.item_count - 1,
			"Table: %s\nRow: %s\nColumn: %s" % [
				str(issue.table),
				str(issue.row) if str(issue.row) != ""
					else "(none)",
				str(issue.column)
					if str(issue.column) != ""
					else "(none)"])

func _issue_text(issue: Dictionary) -> String:
	var where := str(issue.table_name)
	if where == "":
		where = str(issue.table)
	if str(issue.row) != "":
		where += " / " + str(issue.row)
	if str(issue.column) != "":
		where += " / " + str(issue.column)
	return "[%s] %s — %s" % [str(issue.category), where,
		str(issue.message)]

func _on_item_selected(index: int) -> void:
	if index < 0 or index >= _visible_issues.size():
		return
	var issue: Dictionary = _visible_issues[index]
	navigation_requested.emit(issue)
	if _navigation_callback.is_valid():
		_navigation_callback.call(issue)
