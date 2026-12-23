@tool
extends RefCounted
## Editor dialog sync helpers: the _sync_* actions that
## grey/label the column, conditional-format, filter, bulk,
## rename, history, export-columns and stats
## dialogs, plus the texture-grid picker state. Static —
## the dialog controls and editor state a helper reads are
## passed explicitly by datum_editor.gd's same-name wrappers.
## Native editor theme only.

const EditorTheme := preload("datum_editor_theme.gd")
const EditorDialogChrome := preload(
	"datum_editor_dialog_chrome.gd")

const Helpers := preload("datum_editor_helpers.gd")
const EditorText := preload("datum_editor_text.gd")

## Same value as the host const FILTER_OPS (kept there
## for its other call sites; keep the two in step).
const FILTER_OPS := [["eq", "= equals"], ["ne", "!= not equals"],
	["gt", "> greater than"], ["gte", ">= at least"], ["lt", "< less than"],
	["lte", "<= at most"], ["contains", "contains"],
	["in", "in list (a, b, c)"], ["not_in", "not in list (a, b, c)"],
	["empty", "is empty"], ["not_empty", "is not empty"]]

## Same value as the host const COND_OPS (kept there
## for its other call sites; keep the two in step).
const COND_OPS := [["gt", "> greater than"], ["lt", "< less than"],
	["eq", "= equals"], ["contains", "contains"]]

static func _sync_history_dialog(_history: Array, history_label: RichTextLabel,
		history_clear_btn: Button, history_copy_btn: Button = null) -> void:
	if history_label:
		history_label.text = EditorText.history_report_text(_history)
	if history_copy_btn:
		# Copying "(no changes yet)" only clobbered the
		# clipboard; Clear already named its empty state.
		history_copy_btn.disabled = _history.is_empty()
		history_copy_btn.tooltip_text = \
			"Nothing to copy yet — edits, imports and saves this session land here" \
			if _history.is_empty() else \
			"Copy this session's change history as text"
	if history_clear_btn:
		# Clearing an empty log was a silent no-op that read
		# as a broken button; name the state instead.
		history_clear_btn.disabled = _history.is_empty()
		history_clear_btn.tooltip_text = \
			"Nothing to clear yet — edits, imports and saves this session land here" \
			if _history.is_empty() else \
			"Forget the %d entr%s above (session log only; the table and Undo are untouched)" % \
				[_history.size(), "y" if _history.size() == 1 else "ies"]

static func _open_history_dialog(_history: Array, history_dialog: AcceptDialog,
		history_label: RichTextLabel, history_copy_btn: Button,
		history_clear_btn: Button) -> void:
	if history_copy_btn:
		history_copy_btn.text = "Copy report"
	_sync_history_dialog(_history, history_label, history_clear_btn,
		history_copy_btn)
	history_dialog.reset_size()  # refit to this report, not the last size
	history_dialog.popup_centered()
	# Land on the report itself, not Close: arrow/PageDown
	# scrolling and Ctrl+A/C selection work immediately.
	history_label.grab_focus.call_deferred()

# --- Display alias, relationships, XLSX ---
# Every action here is has_method-guarded and falls back
# honestly when a module is absent: alias from the stored
# display_name key, relationships computed inline from ref
# columns, XLSX refused by name when datum_xlsx.gd is absent.
# Native Godot theme only, like the rest of the screen.

## Remove/Clear name why they are off (no selection / no
## rules) instead of inviting a click that only reports an error or
## claims rules were cleared when there were none.
static func _sync_cond_buttons(cond_rules: Array, cond_list: ItemList,
		cond_col_pick: OptionButton, cond_op_pick: OptionButton,
		cond_role_pick: OptionButton, cond_remove_btn: Button, cond_add_btn: Button,
		cond_clear_all_btn: Button, locked: bool = false) -> void:
	# Rules persist in the table file, so a locked workspace views them but
	# cannot change them — Add / Remove / Clear would otherwise stay live
	# and dirty the file behind the lock every other mutating action
	# honours.
	if cond_remove_btn:
		var has_sel := cond_list \
			and not cond_list.get_selected_items().is_empty() \
			and not cond_rules.is_empty()
		cond_remove_btn.disabled = locked or not has_sel
		cond_remove_btn.tooltip_text = \
			"Workspace is locked — unlock to remove rules" if locked else \
			"Remove the selected rule (double-clicking it, or Delete on it, does the same)" \
			if has_sel else \
			"Select a rule in the list first, then Remove deletes it"
	if cond_add_btn:
		# No columns: Add could only report an error in the message line.
		var no_cols := cond_col_pick == null \
			or cond_col_pick.item_count == 0
		cond_add_btn.disabled = locked or no_cols
		# Name the rule being built, not just "the rule above":
		# the picks are unlabeled, so the tooltip is where the
		# column/op/tint combination reads as one sentence.
		var shape := ""
		if not no_cols and cond_col_pick.selected >= 0 \
				and cond_op_pick \
				and cond_op_pick.selected >= 0 \
				and cond_role_pick \
				and cond_role_pick.selected >= 0:
			shape = "%s %s value → %s tint" % [
				cond_col_pick.get_item_text(
					cond_col_pick.selected),
				str(COND_OPS[cond_op_pick.selected][1]),
				cond_role_pick.get_item_text(
					cond_role_pick.selected)]
		cond_add_btn.tooltip_text = \
			"Workspace is locked — unlock to add rules" if locked else \
			"No columns yet — add a column first, then a rule can watch it" \
			if no_cols else \
			"Add rule: %s (Enter in the value field does the same)" % shape \
			if shape != "" else \
			"Add the rule above (Enter in the value field does the same)"
	if cond_clear_all_btn:
		cond_clear_all_btn.disabled = locked or cond_rules.is_empty()
		cond_clear_all_btn.tooltip_text = \
			"Workspace is locked — unlock to clear rules" if locked else \
			"No rules to clear yet — add one above" \
			if cond_rules.is_empty() else \
			"Remove all %d %s (cell values never change)" % [
				cond_rules.size(),
				EditorText.plural(cond_rules.size(), "rule", "rules")]

static func _sync_cond_dialog(table: DatumTable, cond_rules: Array,
		cond_list: ItemList, cond_col_pick: OptionButton,
		cond_op_pick: OptionButton, cond_role_pick: OptionButton,
		cond_remove_btn: Button, cond_add_btn: Button,
		cond_clear_all_btn: Button, locked: bool = false) -> void:
	if not cond_list:
		return
	cond_list.clear()
	var shown_rules := 0
	for i in cond_rules.size():
		var rule: Variant = cond_rules[i]
		# Every stored rule keeps a row carrying its
		# original index: skipping a non-dictionary rule
		# (hand-edited editor_meta) shifted every row
		# below it, so Remove on the hp row deleted the
		# junk — or the next rule — instead.
		if rule is Dictionary:
			cond_list.add_item(
				EditorText._cond_rule_text(rule))
			shown_rules += 1
		else:
			cond_list.add_item(
				"(invalid rule — Remove deletes it)")
		cond_list.set_item_metadata(
			cond_list.item_count - 1, i)
	if shown_rules == 0 and cond_rules.is_empty():
		# A blank list box read as a broken dialog; the
		# Filter list already names its empty state.
		cond_list.add_item("(no rules yet — add one below)")
		cond_list.set_item_disabled(0, true)
	# Height follows the rule count like Filter's list:
	# a fixed 120 was a tall empty box with no rules and
	# clipped rows at larger editor fonts/scales.
	cond_list.custom_minimum_size.y = EditorTheme._list_height(
		cond_list, cond_list.item_count, 60.0, 120.0)
	_sync_cond_buttons(cond_rules, cond_list, cond_col_pick, cond_op_pick, cond_role_pick, cond_remove_btn, cond_add_btn, cond_clear_all_btn, locked)
	var keep := ""
	if cond_col_pick and cond_col_pick.selected >= 0 \
			and cond_col_pick.item_count > 0:
		keep = cond_col_pick.get_item_text(cond_col_pick.selected)
	cond_col_pick.clear()
	if table:
		for cn in table.column_names():
			cond_col_pick.add_item(str(cn))
	if keep != "":
		for i in cond_col_pick.item_count:
			if cond_col_pick.get_item_text(i) == keep:
				cond_col_pick.select(i)
				break
	_sync_cond_buttons(cond_rules, cond_list, cond_col_pick, cond_op_pick, cond_role_pick, cond_remove_btn, cond_add_btn, cond_clear_all_btn, locked)  # Add honesty needs the refilled picks

## Live count + honest Export… state: with nothing checked the click would
## otherwise refuse only in the status bar, behind this modal — visibly,
## nothing would happen at all.
static func _sync_export_cols_dialog(export_cols_dialog: AcceptDialog,
		export_cols_checks: Array, export_cols_count: Label) -> void:
	var checked := 0
	for e in export_cols_checks:
		if (e.check as CheckBox).button_pressed:
			checked += 1
	if export_cols_count:
		export_cols_count.text = \
			"No columns checked — check at least one column to export." \
			if checked == 0 else \
			"%d of %d %s will be exported (id always travels)." % \
				[checked, export_cols_checks.size(),
					EditorText.plural(export_cols_checks.size(),
						"column", "columns")]
	# Scroll height follows the column count: a fixed 220
	# was dead space under a five-column table.
	if not export_cols_checks.is_empty():
		var box := (export_cols_checks[0].check as CheckBox) \
			.get_parent() as Container
		var scroll := box.get_parent() as ScrollContainer \
			if box else null
		if scroll and box:
			scroll.custom_minimum_size.y = \
				EditorTheme._rows_height(box, 220.0)
	if export_cols_dialog:
		var ok := export_cols_dialog.get_ok_button()
		ok.disabled = checked == 0
		ok.tooltip_text = \
			"Check at least one column first" if checked == 0 else \
			"Choose where to write the %d checked %s" % [checked,
				EditorText.plural(checked, "column", "columns")]

## Longest table name rename_table accepts. The name drives
## the suggested file name (capped at 100 characters there)
## and the generated row class; past this it only truncates
## in one place and overflows in another.
const MAX_TABLE_NAME_LENGTH := 100

## "" when `name` (already stripped) can be a table name,
## else why not. Invisible/bidi characters reuse the row-id
## rule (DatumTable._id_invisible_issue): a zero-width or
## U+202E in a table name made two tables look identical in
## Project Tables while keying different row classes, the
## same spoof the id rule exists for. A slash reads as a
## path everywhere the name is shown or suggested as a file.
static func _table_name_issue(name: String) -> String:
	if name.is_empty():
		return "Table name is empty."
	var invisible := DatumTable._id_invisible_issue(name)
	if invisible != "":
		return invisible.replace("Row id", "Table name") \
			.replace("ids must be visible text so two ids " \
				+ "cannot look alike",
				"table names must be visible text so two " \
				+ "tables cannot look alike")
	if name.contains("/") or name.contains("\\"):
		return "Table name cannot contain '/' or '\\' — " \
			+ "it reads as a path; use '-' or '_' instead."
	if name.length() > MAX_TABLE_NAME_LENGTH:
		return "Table name is too long (%d characters; " \
			% name.length() \
			+ "the limit is %d) — shorten it." \
			% MAX_TABLE_NAME_LENGTH
	return ""

## Rename buttons name why they are off (empty / unchanged /
## already taken) instead of inviting a click that only
## reports an error. Enter still reaches the apply path and its error.
static func _sync_rename_buttons(table: DatumTable, rename_dialog: AcceptDialog,
		rename_edit: LineEdit, rename_row_dialog: AcceptDialog,
		rename_row_edit: LineEdit, rename_row_target: String) -> void:
	if rename_dialog and rename_edit:
		var ok := rename_dialog.get_ok_button()
		var name_now := rename_edit.text.strip_edges()
		var cur := table.table_name if table else ""
		var issue := _table_name_issue(name_now) \
			if name_now != cur else ""
		ok.disabled = name_now.is_empty() or name_now == cur \
			or issue != ""
		ok.tooltip_text = "Type a table name first" \
			if name_now.is_empty() else \
			"Already named '%s' — type a different name" % cur \
			if name_now == cur else \
			issue if issue != "" else \
			"Rename to '%s' (regenerate the row class after)" % name_now
	if rename_row_dialog and rename_row_edit:
		var ok2 := rename_row_dialog.get_ok_button()
		var id_now := rename_row_edit.text.strip_edges()
		# Case-variant of another row counts as taken too
		# (ids are case-insensitive keys; see _rename_row).
		var taken := false
		if table != null and id_now != rename_row_target:
			for existing in table.row_ids():
				if str(existing) != rename_row_target \
						and str(existing).to_lower() \
							== id_now.to_lower():
					taken = true
					break
		ok2.disabled = id_now.is_empty() \
			or id_now == rename_row_target or taken
		ok2.tooltip_text = "Type a row id first" \
			if id_now.is_empty() else \
			"Already '%s' — type a different id" % EditorText._display_id(id_now) \
			if id_now == rename_row_target else \
			"'%s' is already a row in this table" % EditorText._display_id(id_now) \
			if taken else \
			"Rename '%s' to '%s'" % [EditorText._display_id(rename_row_target),
				EditorText._display_id(id_now)]

static func _is_editing_column(col_edit_target: String, _col_editing: bool) -> bool:
	return _col_editing or col_edit_target != ""

## The Page header checkbox's text/tooltip/pressed state for
## the current selection (shared by refresh and the in-place
## selection sync, so the two can never disagree).
static func _sync_page_checkbox(selected: Dictionary, _page_sel_all: CheckBox,
		_page_row_ids: Array, _page_row_count: int) -> void:
	if not _page_sel_all or not is_instance_valid(_page_sel_all):
		return
	var page_selected := 0
	for rid in _page_row_ids:
		if selected.has(str(rid)): page_selected += 1
	var total := _page_row_count
	_page_sel_all.text = "Page" if page_selected == 0 \
		or page_selected == total \
		else "Page (%d/%d)" % [page_selected, total]
	_page_sel_all.tooltip_text = \
		"Deselect all %d %s on this page (selection on other pages is kept)" % [total, EditorText.plural(total, "row", "rows")] \
		if total > 0 and page_selected == total else \
		"%d of %d %s on this page selected — click to select the whole page (Select shown / Ctrl+A selects all matching the search/filter)" % [page_selected, total, EditorText.plural(total, "row", "rows")] \
		if page_selected > 0 else \
		"Select all %d %s on this page only (Select shown / Ctrl+A selects all matching the search/filter)" % [total, EditorText.plural(total, "row", "rows")]
	_page_sel_all.set_pressed_no_signal(
		total > 0 and page_selected == total)
	# An empty page has nothing to select: the checkbox
	# stayed live with a "Select all 0 rows" tooltip, a
	# dead click beside Select shown (0) already greyed.
	_page_sel_all.disabled = total == 0
	if total == 0:
		_page_sel_all.tooltip_text = \
			"No rows on this page — clear the search/filter, or + Add Row"

static func _sync_filter_value_enabled(table: DatumTable,
		filter_col_pick: OptionButton, filter_op_pick: OptionButton,
		filter_value: LineEdit) -> void:
	var op := str(FILTER_OPS[filter_op_pick.selected][0])
	filter_value.editable = op != "empty" and op != "not_empty"
	if not filter_value.editable:
		filter_value.placeholder_text = "(no value needed)"
		return
	# Name the expected value form up front instead of refusing a
	# typed guess afterwards (enum options, numeric, bool…).
	var meta: Variant = filter_col_pick.get_item_metadata(
		filter_col_pick.selected) \
		if filter_col_pick.selected >= 0 else null
	var cn := str(meta) if meta != null else "id"
	if cn == "\tid" or cn == "id" and table \
			and not table.has_column("id") or not table:
		filter_value.placeholder_text = "row id, comma-separated for in list" \
			if op == "in" or op == "not_in" else "row id"
		return
	var col := table.get_column(cn)
	var type := str(col.get("type", "string"))
	var value_type: String = DatumTable.element_type_of(col) if type == "array" else type
	if value_type == "enum":
		filter_value.placeholder_text = "one of: " \
			+ Helpers.options_hint_text(col)
	elif value_type == "bool":
		filter_value.placeholder_text = "true or false"
	else:
		filter_value.placeholder_text = "value (%s)%s" % [type, EditorText._constraint_hint(col)]
	if op == "in" or op == "not_in":
		filter_value.placeholder_text += ", comma-separated list"

## Remove/Clear name why they are off, like the toolbar
## and pager buttons already do; Add names the condition
## shape being built (the picks are unlabeled, so the
## tooltip is where column/op reads as one sentence —
## Conditional's Add rule already did this).
static func _sync_filter_buttons(filter_conditions: Array, filter_list: ItemList,
		filter_col_pick: OptionButton, filter_op_pick: OptionButton,
		filter_remove_btn: Button, filter_add_btn: Button,
		filter_clear_all_btn: Button) -> void:
	if filter_add_btn:
		var shape := ""
		if filter_col_pick and filter_col_pick.selected >= 0 \
				and filter_op_pick \
				and filter_op_pick.selected >= 0:
			var op_id := str(FILTER_OPS[
				filter_op_pick.selected][0])
			shape = "%s %s%s" % [
				filter_col_pick.get_item_text(
					filter_col_pick.selected),
				str(FILTER_OPS[filter_op_pick.selected][1]),
				"" if op_id in ["empty", "not_empty"]
				else " value"]
		filter_add_btn.tooltip_text = \
			"Add condition: %s (Enter in the value field does the same)" % shape \
			if shape != "" else \
			"Add the condition above (Enter in the value field does the same)"
	if filter_remove_btn:
		var has_sel := filter_list \
			and not filter_list.get_selected_items().is_empty() \
			and not filter_conditions.is_empty()
		filter_remove_btn.disabled = not has_sel
		filter_remove_btn.tooltip_text = \
			"Remove the selected condition (double-clicking it, or Delete on it, does the same)" \
			if has_sel else \
			"Select a condition in the list first, then Remove deletes it"
	if filter_clear_all_btn:
		filter_clear_all_btn.disabled = filter_conditions.is_empty()
		filter_clear_all_btn.tooltip_text = \
			"No conditions to clear — all rows are shown" \
			if filter_conditions.is_empty() else \
			"Remove all %d %s and show every row" % [
				filter_conditions.size(),
				EditorText.plural(filter_conditions.size(),
					"condition", "conditions")]

## What form the value must take for the picked column —
## enum options and numeric bounds would be guesswork
## without it.
static func _sync_bulk_hint(table: DatumTable, bulk_col_pick: OptionButton,
		bulk_action_pick: OptionButton, bulk_hint: Label) -> void:
	if not bulk_hint or not table or bulk_col_pick.selected < 0: return
	var cn := bulk_col_pick.get_item_text(bulk_col_pick.selected)
	var col := table.get_column(cn)
	if col.is_empty():
		bulk_hint.text = ""
		return
	var type := str(col.get("type", "string"))
	var type_label: String = EditorText._type_label(col)
	var text := "%s : %s%s" % [cn, type_label, EditorText._constraint_hint(col)]
	var value_type: String = DatumTable.element_type_of(col) if type == "array" else type
	if value_type == "enum":
		text += "\nOptions: " + Helpers.options_hint_text(col)
	elif value_type == "bool":
		text += "\nType true or false."
	elif type == "array":
		text += "\nType a JSON list, e.g. [\"melee\", \"steel\"], or a;b;c."
	# Reset-to-default was blind: name the value it will write,
	# as the sheet reads it — struct/curve/gradient/random_range
	# defaults were raw JSON here ({} for a struct whose reset
	# writes power: 0, …), long after the Row Editor learned
	# the one-line summary.
	text += "\nDefault: " + EditorText._default_summary_text(col)
	if bulk_action_pick.selected == 4:
		text += "\nFormula: column names are variables (this row's cells)," \
			+ " plus row_id / row_index / row_number." \
			+ " E.g. damage * 2 + 10, 100 * pow(1.15, row_index)," \
			+ " [\"common\", \"rare\"][int(damage > 10)] (no ternary)."
	bulk_hint.text = text

## Labeled row: bare fields with placeholder-only meaning forced a
## first-time user to guess which box was which once text was typed.
static func _field_row(col_rows: Dictionary, parent: Container, key: String,
		label: String, field: Control) -> void:
	var row := HBoxContainer.new()
	var l := Label.new(); l.text = label; l.custom_minimum_size.x = EditorTheme._scaled(118)
	row.add_child(l)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(field)
	parent.add_child(row)
	col_rows[key] = row

## Add/Save Column names why it is off while the name is
## empty; every other refusal (bad identifier, duplicate,
## min > max…) still lands in the dialog's error line.
static func _sync_col_ok(col_dialog: AcceptDialog, col_name: LineEdit,
		col_edit_target: String, _col_editing: bool) -> void:
	if not col_dialog or not col_name:
		return
	var ok := col_dialog.get_ok_button()
	var empty := col_name.text.strip_edges().is_empty()
	ok.disabled = empty
	ok.tooltip_text = "Type a column name first (e.g. damage)" \
		if empty else \
		"Save this column (Enter in any field does the same)" \
		if _is_editing_column(col_edit_target, _col_editing) else \
		"Add this column to the table (Enter in any field does the same)"

static func _sync_col_default_placeholder(col_type: OptionButton,
		col_options: LineEdit, col_default: LineEdit, col_fields: LineEdit) -> void:
	if not col_default or not col_type or not col_options: return
	var opts_now: Array = Array(col_options.text.split("|")) \
		.map(func(o): return o.strip_edges()).filter(func(o): return o != "")
	var sel_type := col_type.get_item_text(col_type.selected)
	if sel_type in ["struct", "curve", "gradient"]:
		var probe := {"name": "", "type": sel_type,
			"fields": Helpers.parse_struct_fields(col_fields.text).fields \
				if sel_type == "struct" and col_fields else []}
		col_default.placeholder_text = "blank = %s (or JSON)" \
			% EditorText._composite_summary_text(probe, EditorText._composite_default(probe))
		return
	var blank_text := EditorText._type_value_text(
		sel_type, DatumTable.default_for(sel_type, opts_now))
	if blank_text == "":
		blank_text = '\"\"'
	col_default.placeholder_text = "blank = 0..1 (min..max)" \
		if sel_type == "random_range" else "blank = %s" % blank_text

## Stats disclosure state: toggle label/visibility. The
## summary is computed only while expanded (a whole-table
## scan per edit for a collapsed line was pure waste); the
## toggle stays enabled whenever there is a table to
## summarize, and expanding computes it then.
static func _sync_stats_footer(table: DatumTable, stats_footer: Label,
		stats_toggle: Button, _stats_expanded: bool) -> void:
	if stats_footer:
		stats_footer.visible = _stats_expanded \
			and stats_footer.text != ""
	if stats_toggle:
		stats_toggle.text = "Stats ▾" if _stats_expanded else "Stats ▸"
		var has_stats := table != null \
			and not table.rows.is_empty() \
			and not table.columns.is_empty()
		stats_toggle.disabled = not has_stats
		stats_toggle.tooltip_text = (stats_footer.text \
			+ "\nPer-column summary of all rows. Click to collapse. Full detail: column header menu → Statistics.") \
			if _stats_expanded and stats_footer \
				and stats_footer.text != "" \
			else "Per-column summary of all rows (avg/min/max, filled, distinct). Click to expand." \
			if has_stats \
			else "Per-column summary of all rows (no rows/columns yet)."

static func _fill_curve_pick(pick: OptionButton, names: Array,
		select_name: String) -> void:
	pick.clear()
	for cn in names:
		pick.add_item(cn if cn != "" else "(empty name)")
		# Metadata carries the name (empty-name column, as in Roll).
		pick.set_item_metadata(pick.item_count - 1, cn)
	var at := names.find(select_name)
	if at >= 0:
		pick.select(at)

static func _set_curve_controls_enabled(curve_key_pick: OptionButton,
		curve_value_pick: OptionButton, curve_easing_pick: OptionButton,
		curve_from: LineEdit, curve_to: LineEdit, curve_steps: SpinBox,
		curve_fit_btn: Button, enabled: bool) -> void:
	for ctrl in [curve_key_pick, curve_value_pick,
			curve_easing_pick, curve_fit_btn]:
		ctrl.disabled = not enabled
	# LineEdit/SpinBox have no disabled; editable=false greys them.
	curve_from.editable = enabled
	curve_to.editable = enabled
	curve_steps.editable = enabled

static func _fill_pivot_axis_pick(table: DatumTable, pick: OptionButton, names: Array,
		select_name: String) -> void:
	pick.clear()
	for cn in names:
		var label := str(cn)
		if label == "id" and table.get_column("id").is_empty():
			label = "id (row id)"
		elif label == "":
			label = "(empty name)"
		pick.add_item(label)
		# Metadata carries the name (empty-name column, as in Roll).
		pick.set_item_metadata(pick.item_count - 1, str(cn))
	EditorText._select_pick_metadata(pick, select_name)

## Labeled row for the retype dialog; _field_row registers into
## col_rows, which would clobber the Add/Edit Column dialog's
## row references, so this dialog keeps its own registry.
static func _retype_field_row(retype_rows: Dictionary, parent: Container,
		key: String, label: String, field: Control) -> void:
	var row := HBoxContainer.new()
	var l := Label.new(); l.text = label; l.custom_minimum_size.x = EditorTheme._scaled(118)
	row.add_child(l)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(field)
	parent.add_child(row)
	retype_rows[key] = row

## The dialog's checkboxes as core migration options. The
## per-candidate rename checkboxes (metadata rename_from /
## rename_to, built by datum_editor_reports.gd) feed
## options.renames {old: new} — a candidate the user did
## not tick stays a remove + add, exactly as the core's
## never-auto-applied rule promises.
static func _migration_options(migration_lossy_check: CheckBox,
		migration_invalid_check: CheckBox,
		migration_rename_box: Container = null) -> Dictionary:
	var renames := {}
	if migration_rename_box != null:
		for child in migration_rename_box.get_children():
			if child is CheckBox and child.button_pressed \
					and child.has_meta("rename_from") \
					and child.has_meta("rename_to"):
				renames[str(child.get_meta("rename_from"))] = \
					str(child.get_meta("rename_to"))
	return {"allow_lossy": migration_lossy_check != null
			and migration_lossy_check.button_pressed,
		"allow_invalid": migration_invalid_check != null
			and migration_invalid_check.button_pressed,
		"renames": renames}

static func _show_rename_refs_dialog(path: String, dirty: bool,
		rename_refs_dialog: ConfirmationDialog, rename_refs_label: RichTextLabel,
		rename_refs_only_btn: Button, plan: Dictionary) -> void:
	rename_refs_dialog.title = "Rename '%s' → '%s' — update references?" % [EditorText._display_id(str(plan["old"])), EditorText._display_id(str(plan["new"]))]
	# Size to this preview: after an abort grew the label,
	# the next (shorter) preview reopened over dead space.
	EditorDialogChrome._size_report(rename_refs_label,
		EditorText._rename_refs_text(path, dirty, plan))
	var can_rewrite := str(plan["blocking"]) == "" \
		and (int(plan["total_cells"]) > 0 \
			or int(plan["total_defaults"]) > 0)
	rename_refs_dialog.get_ok_button().disabled = not can_rewrite
	rename_refs_dialog.reset_size()  # refit on open: retained size left dead space
	rename_refs_dialog.popup_centered()
	# The preview itself is the safeguard; Enter confirms the
	# action the user started. When rewriting is impossible,
	# land on Rename only instead of a disabled button.
	var focus_btn := rename_refs_dialog.get_ok_button() \
		if can_rewrite else rename_refs_only_btn
	focus_btn.grab_focus.call_deferred()

static func _rename_refs_abort(rename_refs_dialog: ConfirmationDialog,
		rename_refs_label: RichTextLabel, rename_refs_only_btn: Button,
		msg: String) -> void:
	# Dialog stays open with the reason appended; the preview
	# is stale, so rewriting from it is disabled. Rename only
	# and Cancel remain honest choices.
	# Reason first, sized to the grown preview (refitting
	# the open dialog): appended, it sat below the fold
	# of the capped label and the refusal read as the
	# button silently greying out.
	EditorDialogChrome._size_report(rename_refs_label,
		"⚠ Not applied: " + msg
		+ " Cancel and rename again for a fresh preview.\n\n"
		+ rename_refs_label.text)
	rename_refs_dialog.get_ok_button().disabled = true
	rename_refs_only_btn.grab_focus.call_deferred()

## Search filter: every whitespace-separated word must appear
## in the path (name or folder), case-insensitive, so
## "icons sword" narrows like a file-manager search.
static func _texture_grid_filter(paths: Array, query: String) -> Array:
	# Fold Arabic spelling like the grid search: a texture
	# named الأسلحة.png was unfindable by الاسلحه here.
	var tokens := Helpers._query_words(
		Helpers._normalize_search(query.strip_edges()))
	if tokens.is_empty():
		return paths.duplicate()
	var out: Array = []
	for p in paths:
		var hay := Helpers._normalize_search(str(p))
		var ok := true
		for tok in tokens:
			if not hay.contains(str(tok)):
				ok = false
				break
		if ok:
			out.append(p)
	return out

static func _texture_grid_selected_index(_tex_grid_shown: Array,
		_tex_grid_selected: String, _tex_grid_has_selection: bool) -> int:
	if not _tex_grid_has_selection:
		return -1
	var norm := DatumTable._normalize_resource_path(
		_tex_grid_selected) if _tex_grid_selected != "" else ""
	for i in _tex_grid_shown.size():
		var p := str(_tex_grid_shown[i])
		if p == _tex_grid_selected or (p != "" and p == norm):
			return i
	return -1

static func _texture_grid_is_selected(_tex_grid_selected: String,
		_tex_grid_has_selection: bool, p: String) -> bool:
	if not _tex_grid_has_selection:
		return false
	if p == _tex_grid_selected:
		return true
	return p != "" and _tex_grid_selected != "" \
		and p == DatumTable._normalize_resource_path(
			_tex_grid_selected)

static func _sync_undo_btns(undo_stack: Array, redo_stack: Array, undo_btn: Button,
		redo_btn: Button, locked: bool) -> void:
	if undo_btn:
		undo_btn.disabled = locked or undo_stack.is_empty()
		undo_btn.tooltip_text = \
			"Workspace is locked — unlock to undo (%d %s waiting, Ctrl+Z)" % [undo_stack.size(), EditorText.plural(undo_stack.size(), "step", "steps")] \
			if locked and not undo_stack.is_empty() else \
			"Workspace is locked — unlock to edit; nothing to undo yet (Ctrl+Z)" \
			if locked else \
			"Nothing to undo yet — edits you make here can be undone (Ctrl+Z)" \
			if undo_stack.is_empty() else \
			"Undo last edit (Ctrl+Z) — %d %s available" % [undo_stack.size(), EditorText.plural(undo_stack.size(), "step", "steps")]
	if redo_btn:
		redo_btn.disabled = locked or redo_stack.is_empty()
		redo_btn.tooltip_text = \
			"Workspace is locked — unlock to redo (%d %s waiting, Ctrl+Shift+Z)" % [redo_stack.size(), EditorText.plural(redo_stack.size(), "step", "steps")] \
			if locked and not redo_stack.is_empty() else \
			"Workspace is locked — unlock to edit; nothing to redo (Ctrl+Shift+Z)" \
			if locked else \
			"Nothing to redo — undo an edit first (Ctrl+Shift+Z)" \
			if redo_stack.is_empty() else \
			"Redo undone edit (Ctrl+Shift+Z) — %d %s available" % [redo_stack.size(), EditorText.plural(redo_stack.size(), "step", "steps")]
