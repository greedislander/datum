@tool
extends RefCounted
## Filter Rows and Bulk Edit dialogs: building both, the
## filter list sync / open / add-condition actions, and the
## bulk dialog's value-field sync, scope capture on open and
## Apply. Static — the editor state a helper reads (table,
## dialog controls, filter conditions, selection) and the
## editor actions it calls back into are passed explicitly
## by datum_editor.gd's same-name wrappers; the built controls
## return to the wrapper to store. Filter conditions are
## read through a getter in the build closures because
## pruning reassigns the array; the bulk scope and the page
## reset move through setters, and the focused cell/row is
## read through a getter after the commit that can move it.
## FILTER_OPS / BULK_ACTIONS stay in datum_editor.gd (the
## dialog-sync module and bulk_apply read them there) and
## are passed in. bulk_apply itself stays in datum_editor.gd:
## it owns the snapshot/history step. Native editor theme
## only — plain controls, and the button/dialog-help
## builders are the caller's.

const EditorTheme := preload("datum_editor_theme.gd")
const EditorText := preload("datum_editor_text.gd")
const EditorDialogChrome := preload("datum_editor_dialog_chrome.gd")

static func _build_filter_dialog(host: Control,
		filter_ops: Array, get_filter_conditions: Callable,
		set_page: Callable, dialog_help: Callable,
		btn: Callable, sync_filter_buttons: Callable,
		sync_filter_value_enabled: Callable,
		add_filter_condition: Callable,
		sync_filter_dialog: Callable, refresh: Callable,
		restore_lost_focus: Callable) -> Array:
	var filter_dialog := AcceptDialog.new(); filter_dialog.title = "Filter Rows"
	filter_dialog.ok_button_text = "Close"
	var v := VBoxContainer.new(); filter_dialog.add_child(v)
	dialog_help.call(filter_dialog,
		"Rows must match all conditions. View only.")
	var filter_list := ItemList.new()
	filter_list.custom_minimum_size = Vector2(EditorTheme._scaled(440), EditorTheme._scaled(110))
	filter_list.tooltip_text = "Conditions rows must all match (double-click one, or select it and press Delete, to remove it)"
	filter_list.item_selected.connect(
		func(_i): sync_filter_buttons.call())
	v.add_child(filter_list)
	var row := HBoxContainer.new(); v.add_child(row)
	var filter_col_pick := OptionButton.new()
	filter_col_pick.tooltip_text = "Column the condition tests (id = row id)"
	row.add_child(filter_col_pick)
	filter_col_pick.item_selected.connect(func(_i):
		sync_filter_value_enabled.call(); sync_filter_buttons.call())
	var filter_op_pick := OptionButton.new()
	filter_op_pick.tooltip_text = "How the cell is compared to the value"
	for spec in filter_ops: filter_op_pick.add_item(str(spec[1]))
	filter_op_pick.item_selected.connect(func(_i):
		sync_filter_value_enabled.call(); sync_filter_buttons.call())
	row.add_child(filter_op_pick)
	var filter_value := LineEdit.new(); filter_value.placeholder_text = "value"
	filter_value.tooltip_text = "Value to compare against (Enter adds the condition)"
	filter_value.clear_button_enabled = true
	filter_value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filter_value.text_submitted.connect(func(_t): add_filter_condition.call())
	# "is empty" makes the box non-editable, and a
	# non-editable LineEdit never submits: Enter there would
	# do nothing at all.
	filter_value.gui_input.connect(func(event):
		if not filter_value.editable and event is InputEventKey \
				and event.pressed and not event.echo \
				and event.keycode in [KEY_ENTER, KEY_KP_ENTER] \
				and not event.ctrl_pressed and not event.alt_pressed \
				and not event.shift_pressed \
				and not event.meta_pressed:
			filter_value.accept_event()
			add_filter_condition.call())
	row.add_child(filter_value)
	var filter_msg := Label.new()
	# One removal path for the button, double-click and
	# Delete: the rebuild dropped the selection, so Remove
	# greyed out after every removal and the next condition
	# needed a fresh click; removing the last one also
	# disabled the focused Remove button and focus died.
	# Selection lands on the neighbour, else the value box.
	var remove_condition_at := func(idx: int, from_list: bool) -> void:
		var conditions: Array = get_filter_conditions.call()
		if idx < 0 or idx >= conditions.size():
			return
		conditions.remove_at(idx)
		set_page.call(0); sync_filter_dialog.call(); refresh.call()
		if not conditions.is_empty():
			filter_list.select(mini(idx, conditions.size() - 1))
			sync_filter_buttons.call()
		elif not from_list:
			filter_value.grab_focus()
	var btns := HBoxContainer.new(); v.add_child(btns)
	var filter_add_btn: Button = btn.call("Add condition",
		add_filter_condition,
		"Add the condition above (Enter in the value field does the same)")
	btns.add_child(filter_add_btn)
	var filter_remove_btn: Button = btn.call("Remove selected",
		func():
		var sel := filter_list.get_selected_items()
		if sel.is_empty() or sel[0] >= get_filter_conditions.call().size():
			# Silent no-op read as a broken button.
			filter_msg.text = "Select a condition first (or double-click it to remove it)."
			return
		remove_condition_at.call(sel[0], false))
	btns.add_child(filter_remove_btn)
	var filter_clear_all_btn: Button = btn.call("Clear all", func():
		if get_filter_conditions.call().is_empty():
			filter_msg.text = "No conditions to clear — all rows are shown."
			return
		get_filter_conditions.call().clear()
		set_page.call(0); sync_filter_dialog.call(); refresh.call()
		# Clear all disables itself once empty; a focused
		# button disabling under the keyboard drops focus.
		filter_value.grab_focus())
	btns.add_child(filter_clear_all_btn)
	# Double-click a condition removes it — the gesture users
	# try first on a list like this.
	filter_list.item_activated.connect(func(idx):
		remove_condition_at.call(idx, true))
	# Delete on the selected condition, the keyboard twin
	# of double-click (Backspace is the Mac Delete key).
	# One press, one condition: holding it must not sweep
	# the list the way held arrows sweep navigation.
	filter_list.gui_input.connect(func(event):
		if event is InputEventKey and event.pressed \
				and not event.echo \
				and event.keycode in [KEY_DELETE, KEY_BACKSPACE] \
				and not event.ctrl_pressed and not event.alt_pressed \
				and not event.meta_pressed \
				and not event.shift_pressed:
			var sel := filter_list.get_selected_items()
			if not sel.is_empty():
				filter_list.accept_event()
				remove_condition_at.call(sel[0], true))
	filter_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# An autowrap label with no minimum width reports a
	# one-word-per-line minimum height and inflated this
	# dialog to ~800px (Bulk/Replace reached thousands).
	filter_msg.custom_minimum_size.x = EditorTheme._scaled(424)
	v.add_child(filter_msg)
	filter_dialog.visibility_changed.connect(func():
		if not filter_dialog.visible: restore_lost_focus.call())
	host.add_child(filter_dialog)
	return [filter_dialog, filter_list, filter_col_pick,
		filter_op_pick, filter_value, filter_msg,
		filter_remove_btn, filter_add_btn, filter_clear_all_btn]

static func _sync_filter_dialog(table: DatumTable,
		filter_conditions: Array, filter_list: ItemList,
		filter_msg: Label, scaled: Callable,
		filter_condition_text: Callable,
		sync_filter_btn: Callable,
		sync_filter_buttons: Callable,
		filtered_rows: Callable, view_desc: Callable) -> void:
	filter_list.clear()
	for c in filter_conditions:
		filter_list.add_item(filter_condition_text.call(c))
	if filter_conditions.is_empty():
		filter_list.add_item("(no conditions — all rows shown)")
		filter_list.set_item_disabled(0, true)
	# List height follows the conditions, measured in the
	# list's own font: an empty filter was a tall empty
	# box, and 26px/row clipped at larger fonts/scales.
	filter_list.custom_minimum_size.y = \
		EditorTheme._list_height(filter_list,
			filter_list.item_count, 60.0, 110.0)
	sync_filter_btn.call()
	sync_filter_buttons.call()
	# The dialog covers the grid, so adding a condition was blind:
	# say how many rows the current view actually shows.
	if filter_msg and table:
		filter_msg.text = "%d of %d %s shown%s." % [
			filtered_rows.call().size(), table.rows.size(),
			"row" if table.rows.size() == 1 else "rows",
			" (%s)" % view_desc.call() if view_desc.call() != "" else ""]

static func _open_filter_dialog(table: DatumTable,
		filter_dialog: AcceptDialog,
		filter_col_pick: OptionButton,
		filter_op_pick: OptionButton, filter_value: LineEdit,
		filter_msg: Label, get_focused_cell: Callable,
		commit_focused: Callable, prune_filter: Callable,
		sync_filter_dialog: Callable,
		sync_filter_value_enabled: Callable) -> void:
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return
	prune_filter.call()
	filter_col_pick.clear()
	# Metadata carries the identity: "\tid" = the row id, anything else the
	# column name. While a real "id" column exists the two entries must not
	# read alike — the first would otherwise promise the row id while
	# compile_query tests the column, so a row-id filter would be
	# impossible.
	var has_id_column := table.has_column("id")
	filter_col_pick.add_item("id (row id)" if has_id_column else "id")
	filter_col_pick.set_item_metadata(0, "\tid")
	for cn in table.column_names():
		filter_col_pick.add_item(
			"id (column)" if str(cn) == "id" else str(cn))
		filter_col_pick.set_item_metadata(
			filter_col_pick.item_count - 1, str(cn))
	# Start on the column being edited, not always id.
	var focused: Array = get_focused_cell.call()
	if focused[0] and int(focused[1]) >= 1:
		var at := table.column_names().find(str(focused[2]))
		if at >= 0: filter_col_pick.select(at + 1)
	# Fresh condition each open: a stale "is empty" op +
	# leftover value would leave the value box non-editable
	# and focused, so typing would do nothing. Existing
	# conditions (the view) stay listed.
	filter_op_pick.select(0)
	filter_value.text = ""
	filter_msg.text = ""
	sync_filter_dialog.call()
	sync_filter_value_enabled.call()
	filter_dialog.reset_size()  # refit on open: retained size left dead space
	filter_dialog.popup_centered()
	filter_value.grab_focus.call_deferred()

static func _add_filter_condition(table: DatumTable,
		filter_conditions: Array,
		filter_col_pick: OptionButton,
		filter_op_pick: OptionButton, filter_value: LineEdit,
		filter_msg: Label, filter_ops: Array,
		set_page: Callable, sync_filter_dialog: Callable,
		refresh: Callable) -> void:
	var meta: Variant = filter_col_pick.get_item_metadata(
		filter_col_pick.selected)
	var by_row_id := meta != null and str(meta) == "\tid"
	var cn := "id" if by_row_id else str(meta) if meta != null \
		else filter_col_pick.get_item_text(filter_col_pick.selected)
	var col := {} if by_row_id else table.get_column(cn)
	# String values keep their spaces (a name can be " Iron " in
	# draft data); every other type's text form ignores them.
	var keep_spaces: bool = by_row_id \
		or DatumTable._name_text(col.get("type", "")) == "string" \
		or (DatumTable._name_text(col.get("type", "")) == "array"
			and DatumTable.element_type_of(col) == "string")
	var op := str(filter_ops[filter_op_pick.selected][0])
	# in/not_in take a comma-separated list; the core coerces each
	# element to the column type and refuses bad/empty lists by name.
	var value: Variant = filter_value.text if keep_spaces \
		else filter_value.text.strip_edges()
	if op == "in" or op == "not_in":
		var items: Array = []
		var parts := filter_value.text.split(",")
		for i in parts.size():
			var part := str(parts[i])
			var item: String
			if keep_spaces:
				# Spaces are part of a string value (" Iron "
				# must stay matchable, as eq keeps them); only
				# the single space typed after the comma
				# separator is not. A value starting with a
				# space after a comma takes two spaces.
				item = part.substr(1) if i > 0 \
					and part.begins_with(" ") else part
			else:
				item = part.strip_edges()
			if item == "":
				# Dropping it silently widened the filter
				# (not_in ",rare" let empty cells match).
				# Refuse by name; eq "" tests emptiness.
				filter_msg.text = "⚠ The list has an empty item — remove the extra comma (use 'is empty' to test empty cells)."
				return
			items.append(item)
		value = items
	var cond := {"column": cn, "op": op, "value": value}
	if by_row_id and table.has_column("id"):
		# Only while the name is shadowed: unshadowed, plain
		# "id" already means the row id to the core.
		cond["row_id"] = true
	# Validate through the core compiler before adding: a bad value
	# (text for an int column, a non-option enum) is refused here
	# with the reason, not stored as a filter that matches nothing.
	# Row-id conditions are validated by shape instead: the
	# compiler would test the shadowing column.
	if by_row_id:
		if op == "contains" and str(value).strip_edges() == "":
			filter_msg.text = "⚠ id (row id): contains needs a value"
			return
	else:
		var core_conditions: Array = []
		for c in filter_conditions:
			if not (c is Dictionary and c.get("row_id") == true):
				core_conditions.append(c)
		var probe := table.compile_query(core_conditions + [cond])
		if not probe.ok:
			filter_msg.text = "⚠ " + str(probe.error)
			return
	if filter_conditions.has(cond):
		# Same condition twice changed nothing but the button count.
		filter_msg.text = "⚠ That condition is already in the list."
		return
	filter_conditions.append(cond)
	filter_msg.text = ""
	filter_value.text = ""
	set_page.call(0)
	sync_filter_dialog.call()
	refresh.call()
	filter_value.grab_focus()

static func _build_bulk_dialog(host: Control,
		bulk_actions: Array, _btn: Callable,
		dialog_help: Callable, scaled: Callable,
		_scaled_int: Callable, sync_bulk_hint: Callable,
		sync_bulk_value_enabled: Callable,
		apply_bulk_dialog: Callable) -> Array:
	var bulk_dialog := AcceptDialog.new(); bulk_dialog.title = "Bulk Edit"
	# Native footer pair, like every other form dialog:
	# Apply is the OK button with dialog_hide_on_ok off,
	# so a refusal keeps the dialog open with its message.
	# The old custom Cancel/Apply pair in the body plus a
	# hidden native footer left a dead band under the
	# buttons (AcceptDialog still reserves the footer gap
	# and bottom margin: measured 21px of empty panel).
	bulk_dialog.ok_button_text = "Apply"
	bulk_dialog.dialog_hide_on_ok = false
	bulk_dialog.confirmed.connect(
		func(): apply_bulk_dialog.call())
	var bulk_apply_btn := bulk_dialog.get_ok_button()
	bulk_apply_btn.tooltip_text = "Apply to the rows in scope above (all-or-nothing; one Undo reverts)"
	bulk_apply_btn.custom_minimum_size.x = scaled.call(96.0)
	var bulk_cancel := bulk_dialog.add_cancel_button("Cancel")
	bulk_cancel.tooltip_text = "Close without changing any row (Esc does the same)"
	bulk_cancel.custom_minimum_size.x = scaled.call(96.0)
	var v := VBoxContainer.new(); bulk_dialog.add_child(v)
	var bulk_scope_label := Label.new()
	bulk_scope_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bulk_scope_label.custom_minimum_size.x = EditorTheme._scaled(420)
	v.add_child(bulk_scope_label)
	var row := HBoxContainer.new(); v.add_child(row)
	var bulk_col_pick := OptionButton.new()
	bulk_col_pick.tooltip_text = "Column every row in scope gets edited in"
	row.add_child(bulk_col_pick)
	bulk_col_pick.item_selected.connect(func(_i):
		sync_bulk_hint.call(); sync_bulk_value_enabled.call())
	var bulk_action_pick := OptionButton.new()
	bulk_action_pick.tooltip_text = "Set / add / scale / reset / formula — applied to the scope above"
	for a in bulk_actions: bulk_action_pick.add_item(a)
	bulk_action_pick.item_selected.connect(func(_i):
		sync_bulk_value_enabled.call(); sync_bulk_hint.call())
	row.add_child(bulk_action_pick)
	var bulk_value := LineEdit.new(); bulk_value.placeholder_text = "value"
	bulk_value.tooltip_text = "Value for the action above (Enter applies)"
	bulk_value.clear_button_enabled = true
	bulk_value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bulk_value.text_submitted.connect(func(_t): apply_bulk_dialog.call())
	# Same for "Reset to column default": Enter must still apply.
	bulk_value.gui_input.connect(func(event):
		if not bulk_value.editable and event is InputEventKey \
				and event.pressed and not event.echo \
				and event.keycode in [KEY_ENTER, KEY_KP_ENTER] \
				and not event.ctrl_pressed and not event.alt_pressed \
				and not event.shift_pressed \
				and not event.meta_pressed:
			bulk_value.accept_event()
			apply_bulk_dialog.call())
	v.add_child(bulk_value)
	var bulk_hint := Label.new()
	bulk_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bulk_hint.custom_minimum_size.x = EditorTheme._scaled(404)
	v.add_child(bulk_hint)
	dialog_help.call(bulk_dialog,
		"All-or-nothing: one bad row stops everything. One Undo reverts.")
	var bulk_msg := Label.new()
	bulk_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bulk_msg.custom_minimum_size.x = EditorTheme._scaled(404)  # see filter_msg
	v.add_child(bulk_msg)
	host.add_child(bulk_dialog)
	return [bulk_dialog, bulk_scope_label, bulk_col_pick,
		bulk_action_pick, bulk_value, bulk_msg, bulk_hint]

static func _sync_bulk_value_enabled(table: DatumTable,
		bulk_col_pick: OptionButton,
		bulk_action_pick: OptionButton,
		bulk_value: LineEdit) -> void:
	bulk_value.editable = bulk_action_pick.selected != 3
	if bulk_action_pick.selected == 3 and bulk_col_pick.selected >= 0 and table:
		var col := table.get_column(bulk_col_pick.get_item_text(bulk_col_pick.selected))
		# Sheet summary, not raw JSON (see the bulk hint); a
		# blank default names itself instead of "(default: )".
		bulk_value.placeholder_text = "(default: %s)" \
			% EditorText._default_summary_text(col)
	else:
		bulk_value.placeholder_text = "percent, e.g. 10 or -50" if bulk_action_pick.selected == 2 \
			else "amount, e.g. 5 or -2.5" if bulk_action_pick.selected == 1 \
			else "formula, e.g. damage * 2 + 10" if bulk_action_pick.selected == 4 \
			else "value"

static func _open_bulk_dialog(table: DatumTable,
		selected: Dictionary, bulk_dialog: AcceptDialog,
		bulk_scope_label: Label, bulk_col_pick: OptionButton,
		bulk_action_pick: OptionButton, bulk_value: LineEdit,
		bulk_msg: Label, get_focused_cell: Callable,
		set_bulk_scope: Callable, locked_refuse: Callable,
		commit_focused: Callable, say: Callable,
		filtered_rows: Callable, view_desc: Callable,
		sync_bulk_value_enabled: Callable,
		sync_bulk_hint: Callable) -> void:
	if locked_refuse.call("bulk editing"): return
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return
	if table.columns.is_empty():
		say.call("No columns yet — add a column before bulk editing.")
		return
	# Scope is captured at open: checked rows win, else the shown
	# (search/filter) rows, so Bulk after Filter edits exactly the
	# rows on screen.
	var bulk_ids: Array = []
	var bulk_scope := ""
	if not selected.is_empty():
		bulk_ids = DatumTable._unique_ids(table.row_ids().filter(
			func(rid): return selected.has(str(rid))))
		bulk_scope = "%d selected %s" % [bulk_ids.size(),
			"row" if bulk_ids.size() == 1 else "rows"]
	else:
		# Deduped + bounded like bulk_apply itself: the
		# scope label counted duplicate ids twice, and a
		# cyclic container id stringified with an ERROR.
		bulk_ids = DatumTable._unique_ids(
			filtered_rows.call().filter(
				func(r): return r is Dictionary) \
				.map(func(r): return DatumTable._name_text(
					r.get("id", ""))))
		# "250 shown rows" over a 100-row page read as the page;
		# the scope is every row the view matches, all pages.
		var desc := str(view_desc.call())
		bulk_scope = "all %d %s" % [bulk_ids.size(),
			"row" if bulk_ids.size() == 1 else "rows"] \
			if desc == "" else "%d %s matching %s (all pages)" % [
			bulk_ids.size(),
			"row" if bulk_ids.size() == 1 else "rows", desc]
	set_bulk_scope.call(bulk_ids, bulk_scope)
	if bulk_ids.is_empty():
		say.call("Nothing to bulk-edit — no rows selected or shown.")
		return
	bulk_scope_label.text = "Apply to " + bulk_scope + ":"
	bulk_col_pick.clear()
	for cn in table.column_names(): bulk_col_pick.add_item(str(cn))
	# Start on the column being edited: defaulting to the first
	# column made "scale damage" begin as Set on the name column.
	var focused: Array = get_focused_cell.call()
	if focused[0] and int(focused[1]) >= 1:
		var at := table.column_names().find(str(focused[2]))
		if at >= 0: bulk_col_pick.select(at)
	bulk_msg.text = ""
	bulk_value.text = ""
	# Fresh action each open (column/value already reset):
	# keeping "Reset to column default" would leave the value
	# box non-editable and focused, so typing/Enter would do
	# nothing.
	bulk_action_pick.select(0)
	sync_bulk_value_enabled.call()
	sync_bulk_hint.call()
	bulk_dialog.reset_size()  # refit on open: retained size left dead space
	bulk_dialog.popup_centered()
	bulk_value.grab_focus.call_deferred()

static func _apply_bulk_dialog(table: DatumTable,
		bulk_ids: Array, bulk_dialog: AcceptDialog,
		bulk_col_pick: OptionButton,
		bulk_action_pick: OptionButton, bulk_value: LineEdit,
		bulk_msg: Label, get_focused_row: Callable,
		bulk_apply: Callable, say: Callable,
		queue_focus: Callable, focus_col_for: Callable,
		focus_first_shown: Callable, refresh: Callable) -> void:
	var cn := bulk_col_pick.get_item_text(bulk_col_pick.selected)
	var res: Dictionary = bulk_apply.call(bulk_ids, cn,
		bulk_action_pick.selected, bulk_value.text)
	if not res.ok:
		bulk_msg.text = "⚠ " + str(res.error)
		return
	EditorDialogChrome._animate_dialog_out(bulk_dialog)
	say.call(str(res.message))
	var focused: Array = get_focused_row.call()
	if focused[0] and table.has_row(str(focused[1])):
		queue_focus.call(str(focused[1]),
			focus_col_for.call(cn))
	else:
		focus_first_shown.call(focus_col_for.call(cn))
	refresh.call()

