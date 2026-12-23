@tool
extends RefCounted
## Workspace tools: conditional-formatting rules, the
## column-category filter/grouping, the CSV/JSON source
## watch, and export-column selection. Static — the editor
## state a helper reads (table, dialog controls, rules,
## category/watch/export state) and the editor actions it
## calls back into are passed explicitly by datum_editor.gd's
## same-name wrappers; state that moves returns to the
## wrapper to store, or moves through its setter callback
## at the same point it moved inline (the category filter,
## the watch state — a successful re-merge restarts the
## watch from inside the merge — and the export checks the
## sync reads). Native editor theme only — plain controls,
## and the help/button/error builders are the caller's.

const EditorTheme := preload("datum_editor_theme.gd")

const EditorText := preload("datum_editor_text.gd")
const EditorDialogs := preload("datum_editor_dialogs.gd")
const EditorDialogChrome := preload("datum_editor_dialog_chrome.gd")

## Same values as the host consts COND_OPS / COND_ROLES
## (kept there for existing access; keep the two in step).
const COND_OPS := [["gt", "> greater than"], ["lt", "< less than"],
	["eq", "= equals"], ["contains", "contains"]]
const COND_ROLES := ["warning", "error", "accent"]

# --- Conditional formatting rules ---

## Add one rule {column, op, value, role}; "" or the refusal.
## Persisted into table.editor_meta in the file (dirty until
## saved) with the per-path editor-metadata fallback for old
## tables; unsaved tables adopt them into the file on save.
static func add_cond_rule(table: DatumTable, cond_rules: Array,
		rule: Dictionary, persist: Callable, grid: Control,
		refresh: Callable) -> String:
	var cn := str(rule.get("column", ""))
	var op := str(rule.get("op", ""))
	var role := str(rule.get("role", "warning"))
	var value := str(rule.get("value", ""))
	if table and not table.has_column(cn):
		return "No such column: " + EditorText._column_label(cn, table)
	if cn == "":
		# Rules persist in editor_meta, whose format refuses
		# an empty column name; name that instead of the
		# core's blank-name refusal.
		return "Conditional formatting cannot watch the empty-name column — rename it first (column menu → Edit column)."
	if op not in ["gt", "lt", "eq", "contains"]:
		return "Unknown operator: " + op
	if role not in COND_ROLES:
		return "Unknown color role: " + role
	if value.strip_edges() == "" and op != "eq":
		return "Type a value to compare against."
	var new_rule := {"column": cn, "op": op,
		"value": value, "role": role}
	if cond_rules.has(new_rule):
		# The first matching rule tints the cell, so an
		# identical second rule could never do anything —
		# it only padded the list (Filter already refuses
		# a duplicate condition the same way).
		return "That rule is already in the list."
	var cleaned := DatumTable._clean_cond_rules(
		cond_rules + [new_rule], [], false)
	if not (cleaned[1] as Array).is_empty():
		return str(cleaned[1][0])
	cond_rules.append(new_rule)
	persist.call()
	if grid:
		refresh.call()
	return ""

static func remove_cond_rule(cond_rules: Array, index: int,
		persist: Callable, grid: Control,
		refresh: Callable) -> bool:
	if index < 0 or index >= cond_rules.size():
		return false
	cond_rules.remove_at(index)
	persist.call()
	if grid:
		refresh.call()
	return true

static func _clear_cond_rules(cond_rules: Array,
		persist: Callable, sync_dialog: Callable,
		grid: Control, refresh: Callable, say: Callable) -> void:
	cond_rules.clear()
	persist.call()
	sync_dialog.call()
	if grid: refresh.call()
	say.call("Conditional formatting rules cleared.")

static func _cond_rule_text(rule: Dictionary) -> String:
	return EditorText._cond_rule_text(rule)

static func _cond_rule_matches(rule: Dictionary, value: Variant) -> bool:
	return EditorText._cond_rule_matches(rule, value)

static func _cond_for(cond_rules: Array, cn: String,
		value: Variant) -> Dictionary:
	return EditorText._cond_for(cond_rules, cn, value)

static func _build_cond_dialog(host: Control,
		dialog_help: Callable, btn: Callable,
		error_label: Callable, sync_buttons: Callable,
		remove_rule: Callable, sync_dialog: Callable,
		say: Callable, apply_add: Callable,
		clear_rules: Callable, set_msg: Callable) -> Array:
	var cond_dialog := AcceptDialog.new()
	cond_dialog.title = "Conditional Formatting Rules"
	cond_dialog.ok_button_text = "Close"
	var v := VBoxContainer.new()
	cond_dialog.add_child(v)
	dialog_help.call(cond_dialog,
		"Tint matching cells. View only; rules save with the table.")
	var cond_list := ItemList.new()
	cond_list.custom_minimum_size = Vector2(EditorTheme._scaled(520), EditorTheme._scaled(120))
	cond_list.tooltip_text = "Rules in order — the first matching rule tints the cell (double-click a rule, or select it and press Delete, to remove it)"
	cond_list.item_selected.connect(
		func(_i): sync_buttons.call())
	v.add_child(cond_list)
	var row := HBoxContainer.new()
	v.add_child(row)
	var cond_col_pick := OptionButton.new()
	cond_col_pick.tooltip_text = "Column the rule watches"
	cond_col_pick.item_selected.connect(
		func(_i): sync_buttons.call())
	row.add_child(cond_col_pick)
	var cond_op_pick := OptionButton.new()
	cond_op_pick.tooltip_text = "How the cell is compared to the value"
	for pair in COND_OPS:
		cond_op_pick.add_item(str(pair[1]))
	cond_op_pick.item_selected.connect(
		func(_i): sync_buttons.call())
	row.add_child(cond_op_pick)
	var cond_value := LineEdit.new()
	cond_value.placeholder_text = "value"
	cond_value.tooltip_text = "Value to compare against (Enter adds the rule)"
	# Parity with Filter/Bulk/Find value boxes: native clear.
	cond_value.clear_button_enabled = true
	cond_value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Every other dialog field wires Enter to its apply action;
	# here Enter was dead (dialog stayed, no rule, no message).
	cond_value.text_submitted.connect(
		func(_t): apply_add.call())
	row.add_child(cond_value)
	var cond_role_pick := OptionButton.new()
	cond_role_pick.tooltip_text = "Editor-theme tint for matching cells (warning / error / accent)"
	for role in COND_ROLES:
		cond_role_pick.add_item(role)
	cond_role_pick.item_selected.connect(
		func(_i): sync_buttons.call())
	row.add_child(cond_role_pick)
	var cond_msg: Label = error_label.call()
	v.add_child(cond_msg)
	# One removal path for the button, double-click and
	# Delete, like the Filter list: the rebuild dropped
	# the selection (Remove greyed out after every
	# removal) and removing the last rule disabled the
	# focused Remove button, dropping keyboard focus.
	# Selection lands on the neighbour, else the value box.
	var remove_rule_at := func(idx: int, from_list: bool) -> void:
		# Row -> stored rule via the metadata the sync stamped (a skipped
		# invalid rule would otherwise shift the mapping); idx stays the row
		# for selection.
		var rule_idx := idx
		if idx >= 0 and idx < cond_list.item_count:
			var meta: Variant = \
				cond_list.get_item_metadata(idx)
			if meta is int:
				rule_idx = int(meta)
		if not bool(remove_rule.call(rule_idx)):
			return
		sync_dialog.call()
		# The status line sits behind this modal; the
		# removal verdict belongs in the dialog too.
		set_msg.call(cond_msg,
			"✓ Conditional formatting rule removed.", "success")
		say.call("Conditional formatting rule removed.")
		# The placeholder row is disabled, never selectable:
		# a real rule remains exactly when item 0 is enabled.
		if cond_list.item_count > 0 \
				and not cond_list.is_item_disabled(0):
			cond_list.select(mini(idx, cond_list.item_count - 1))
			sync_buttons.call()
		elif not from_list:
			cond_value.grab_focus()
	# Double-click removes, like the Filter list; without it
	# the gesture would read as broken.
	cond_list.item_activated.connect(func(idx):
		remove_rule_at.call(idx, true))
	# Delete on the selected rule, the keyboard twin of
	# double-click (Backspace is the Mac Delete key). One
	# press, one rule: holding it must not sweep the list.
	cond_list.gui_input.connect(func(event):
		if event is InputEventKey and event.pressed \
				and not event.echo \
				and event.keycode in [KEY_DELETE, KEY_BACKSPACE] \
				and not event.ctrl_pressed and not event.alt_pressed \
				and not event.meta_pressed \
				and not event.shift_pressed:
			var sel := cond_list.get_selected_items()
			if not sel.is_empty():
				cond_list.accept_event()
				remove_rule_at.call(sel[0], true))
	var btns := HBoxContainer.new()
	v.add_child(btns)
	var cond_add_btn: Button = btn.call("Add rule", apply_add,
		"Add the rule above (Enter in the value field does the same)")
	btns.add_child(cond_add_btn)
	var cond_remove_btn: Button = btn.call("Remove selected", func():
		var sel := cond_list.get_selected_items()
		if sel.is_empty():
			set_msg.call(cond_msg,
				"⚠ Select a rule in the list first.", "error")
			return
		remove_rule_at.call(int(sel[0]), false))
	btns.add_child(cond_remove_btn)
	var cond_clear_all_btn: Button = btn.call("Clear all", func():
		clear_rules.call()
		set_msg.call(cond_msg,
			"✓ Conditional formatting rules cleared.", "success")
		# Clear all disables itself once empty; a focused
		# button disabling under the keyboard drops focus.
		cond_value.grab_focus())
	btns.add_child(cond_clear_all_btn)
	host.add_child(cond_dialog)
	return [cond_dialog, cond_list, cond_col_pick, cond_op_pick,
		cond_value, cond_role_pick, cond_msg, cond_remove_btn,
		cond_add_btn, cond_clear_all_btn]

static func _sync_cond_buttons(cond_rules: Array, cond_list: ItemList,
		cond_col_pick: OptionButton, cond_op_pick: OptionButton,
		cond_role_pick: OptionButton, cond_remove_btn: Button,
		cond_add_btn: Button, cond_clear_all_btn: Button,
		locked: bool = false) -> void:
	EditorDialogs._sync_cond_buttons(cond_rules, cond_list, cond_col_pick,
		cond_op_pick, cond_role_pick, cond_remove_btn, cond_add_btn,
		cond_clear_all_btn, locked)

static func _sync_cond_dialog(table: DatumTable, cond_rules: Array,
		cond_list: ItemList, cond_col_pick: OptionButton,
		cond_op_pick: OptionButton, cond_role_pick: OptionButton,
		cond_remove_btn: Button, cond_add_btn: Button,
		cond_clear_all_btn: Button, locked: bool = false) -> void:
	EditorDialogs._sync_cond_dialog(table, cond_rules, cond_list, cond_col_pick,
		cond_op_pick, cond_role_pick, cond_remove_btn, cond_add_btn,
		cond_clear_all_btn, locked)

static func _open_cond_dialog(cond_dialog: AcceptDialog,
		cond_msg: Label, cond_value: LineEdit,
		commit_focused: Callable, sync_dialog: Callable,
		set_msg: Callable) -> void:
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return
	set_msg.call(cond_msg, "", "error")
	sync_dialog.call()
	cond_dialog.reset_size()  # refit on open: retained size left dead space
	cond_dialog.popup_centered()
	# Land in the value field (AcceptDialog otherwise focuses
	# Close, so typing the rule's value would do nothing).
	cond_value.grab_focus.call_deferred()
	cond_value.select_all.call_deferred()

static func _apply_add_cond_rule(cond_rules: Array,
		cond_col_pick: OptionButton, cond_op_pick: OptionButton,
		cond_value: LineEdit, cond_role_pick: OptionButton,
		cond_msg: Label, add_rule: Callable,
		sync_dialog: Callable, say: Callable,
		set_msg: Callable) -> void:
	if cond_col_pick.item_count == 0:
		set_msg.call(cond_msg,
			"⚠ No columns yet — add a column first.", "error")
		return
	var err := str(add_rule.call({
		"column": cond_col_pick.get_item_text(cond_col_pick.selected),
		"op": str(COND_OPS[cond_op_pick.selected][0]),
		"value": cond_value.text,
		"role": cond_role_pick.get_item_text(cond_role_pick.selected)}))
	if err != "":
		set_msg.call(cond_msg, "⚠ " + err, "error")
		return
	set_msg.call(cond_msg, "", "error")
	# Clear the value and land back in it, like Filter's
	# Add condition: the kept value meant a second Enter
	# (or Space on the focused Add button) silently added
	# the same rule again.
	cond_value.text = ""
	sync_dialog.call()
	cond_value.grab_focus()
	say.call("Conditional formatting: %s." % _cond_rule_text(
		cond_rules[cond_rules.size() - 1]))

# --- Column categories ---

static func column_categories(table: DatumTable) -> Array:
	return EditorText.column_categories(table)

static func _column_visible(c: Dictionary, category_filter: String,
		category_filter_set: bool) -> bool:
	if not category_filter_set:
		return true
	return EditorText._category_key(EditorText._category_text(c)) \
		== EditorText._category_key(category_filter)

static func set_category_filter(host: Control, table: DatumTable,
		grid: Control, row_editor_panel: Control,
		cat: String, is_set: bool, set_state: Callable,
		focused_row_known: Callable, focused_rid: String,
		preserve_focus: Callable, focus_first_shown: Callable,
		refresh: Callable, column_visible: Callable,
		say: Callable) -> void:
	# Canonical spelling (first in the table) so the
	# status, menu and pager name the category the
	# columns carry, whichever variant was picked.
	if is_set:
		cat = EditorText._canonical_category(table, cat)
	set_state.call(cat, is_set)
	# Rows do not move under a column filter: resetting to
	# page 1 lost the user's place on a big table for a view
	# change that hides columns only. The rebuild frees the
	# focused cell (and the dialog that applied this held
	# focus in its own window), so land back on the edited
	# cell — nearest visible column when its own column just
	# hid — or the first shown row when nothing was focused
	# and focus would otherwise drop to nothing. Focus on a
	# surviving control (search, toolbar) is left alone when
	# no cell was ever focused.
	if grid:
		var owner := host.get_viewport().gui_get_focus_owner() \
			if host.is_inside_tree() else null
		if bool(focused_row_known.call()) and table \
				and table.has_row(focused_rid):
			preserve_focus.call()
		elif owner == null \
				or (grid and grid.is_ancestor_of(owner)) \
				or (row_editor_panel \
					and row_editor_panel.is_ancestor_of(owner)):
			focus_first_shown.call(0)
		refresh.call()
	if not is_set:
		say.call("Showing all columns (category filter off).")
	else:
		var shown := 0
		for c in table.columns:
			if c is Dictionary and bool(column_visible.call(c)):
				shown += 1
		say.call("Category filter: showing %d %s%s — Esc shows all columns again." % [
			shown, EditorText.plural(shown, "column", "columns"), " in '%s'" % EditorText._cap_summary(cat, 80) if cat != "" else " with no category"])

## Stable reorder of the schema so same-category columns sit
## together (uncategorized last). One undo step.
static func group_columns_by_category(table: DatumTable,
		locked_refuse: Callable, commit_focused: Callable,
		snapshot: Callable, discard_if_unchanged: Callable,
		log_history: Callable, say: Callable,
		refresh: Callable) -> void:
	if bool(locked_refuse.call("grouping columns")):
		return
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return
	var decorated: Array = []
	for i in table.columns.size():
		var c = table.columns[i]
		var cat := EditorText._category_key(
			EditorText._category_text(c)) \
			if c is Dictionary else ""
		decorated.append([cat if cat != "" else "￿", i, c])
	decorated.sort_custom(func(a, b):
		return str(a[0]) < str(b[0]) if str(a[0]) != str(b[0]) \
			else int(a[1]) < int(b[1]))
	var pushed := bool(snapshot.call())
	table.columns = decorated.map(func(e): return e[2])
	table.emit_changed()
	if bool(discard_if_unchanged.call(pushed)):
		say.call("Columns are already grouped by category — nothing changed.")
		return
	log_history.call("group columns", "by category")
	say.call("Grouped columns by category (Undo to revert).")
	refresh.call()

static func _build_category_dialog(host: Control,
		dialog_help: Callable,
		set_filter: Callable) -> Array:
	var category_dialog := AcceptDialog.new()
	category_dialog.title = "Category Filter"
	category_dialog.ok_button_text = "Show"
	category_dialog.dialog_hide_on_ok = false
	var v := VBoxContainer.new()
	category_dialog.add_child(v)
	dialog_help.call(category_dialog,
		"Show one category's columns only. View only.")
	var category_pick := OptionButton.new()
	category_pick.tooltip_text = "Columns of this category stay visible; the rest hide (view only)"
	v.add_child(category_pick)
	var category_msg := Label.new()
	category_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	category_msg.custom_minimum_size.x = EditorTheme._scaled(424)
	v.add_child(category_msg)
	category_dialog.confirmed.connect(func():
		if category_pick.selected < 0:
			return
		var meta: Variant = category_pick.get_item_metadata(
			category_pick.selected)
		EditorDialogChrome._animate_dialog_out(category_dialog)
		if str(meta) == "\u0001all":
			set_filter.call("", false)
		else:
			set_filter.call(str(meta), true))
	host.add_child(category_dialog)
	return [category_dialog, category_pick, category_msg]

static func _open_category_dialog(category_dialog: AcceptDialog,
		category_pick: OptionButton, category_msg: Label,
		category_filter: String, category_filter_set: bool,
		commit_focused: Callable,
		categories: Callable) -> void:
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return
	category_pick.clear()
	category_pick.add_item("All categories")
	category_pick.set_item_metadata(0, "\u0001all")
	category_pick.add_item("(uncategorized)")
	category_pick.set_item_metadata(1, "")
	var cats: Array = categories.call()
	for cat in cats:
		# Label bounded, metadata carries the real name.
		category_pick.add_item(
			EditorText._cap_summary(str(cat), 80))
		category_pick.set_item_metadata(
			category_pick.item_count - 1, str(cat))
	var want := "\u0001all" if not category_filter_set else category_filter
	for i in category_pick.item_count:
		var meta := str(category_pick.get_item_metadata(i))
		if meta == want or (category_filter_set \
				and EditorText._category_key(meta) \
				== EditorText._category_key(want)):
			category_pick.select(i)
			break
	category_msg.text = "Categories in this table: %s" % (
		EditorText._bounded_name_list(cats) if not cats.is_empty()
		else "none yet — set one in a column's Edit column… dialog")
	category_dialog.reset_size()  # refit on open: retained size left dead space
	category_dialog.popup_centered()
	# Arrows change the pick, Enter shows it — not Close-first.
	category_pick.grab_focus.call_deferred()

# --- CSV/JSON source watch ---
# The watch state (file, kind, mtime, pending, dirty-armed)
# moves through set_watch at the same points it moved
# inline: _sync_watch_ui reads it, and a successful
# re-merge restarts the watch from inside the merge, so a
# returned tuple stored afterwards would clobber that.

static func _start_csv_watch(p: String, kind: String,
		watch_timer: Timer, host_inside_tree: bool,
		watch_remerge_btn: Button, watch_dismiss_btn: Button,
		rescue_hidden_focus: Callable,
		set_watch: Callable) -> void:
	if kind not in ["csv", "json", "xlsx"] or p.is_empty():
		return
	set_watch.call(p, kind, FileAccess.get_modified_time(p),
		false, false)
	_sync_watch_ui(false, p, watch_remerge_btn,
		watch_dismiss_btn, rescue_hidden_focus)
	if watch_timer and host_inside_tree:
		watch_timer.start()

static func _stop_csv_watch(watch_timer: Timer,
		watch_remerge_btn: Button, watch_dismiss_btn: Button,
		rescue_hidden_focus: Callable,
		set_watch: Callable) -> void:
	set_watch.call("", "", 0, false, false)
	if watch_timer:
		watch_timer.stop()
	_sync_watch_ui(false, "", watch_remerge_btn,
		watch_dismiss_btn, rescue_hidden_focus)

static func _sync_watch_ui(watch_pending: bool, watch_file: String,
		watch_remerge_btn: Button, watch_dismiss_btn: Button,
		rescue_hidden_focus: Callable) -> void:
	if not watch_pending:
		# Dismiss/Re-merge clicked from the keyboard hid the
		# focused button and dropped focus to nothing.
		rescue_hidden_focus.call(watch_remerge_btn)
		rescue_hidden_focus.call(watch_dismiss_btn)
	if watch_remerge_btn:
		watch_remerge_btn.visible = watch_pending
		watch_remerge_btn.text = "↻ Re-merge %s" % watch_file.get_file()
	if watch_dismiss_btn:
		watch_dismiss_btn.visible = watch_pending

## Poll (timer, 2s): a changed source only OFFERS the re-merge.
static func _check_csv_watch(watch_file: String, watch_kind: String,
		watch_mtime: int, watch_pending: bool,
		watch_dirty_armed: bool, dirty: bool, locked: bool,
		watch_remerge_btn: Button, watch_dismiss_btn: Button,
		rescue_hidden_focus: Callable, set_watch: Callable,
		say: Callable) -> void:
	if watch_file.is_empty() or watch_pending:
		return
	if not FileAccess.file_exists(watch_file):
		if watch_mtime != -1:
			set_watch.call(watch_file, watch_kind, -1,
				watch_pending, watch_dirty_armed)
			say.call("⚠ Watched source file is gone: %s — Import → Merge picks a new one." % watch_file)
		return
	var m := FileAccess.get_modified_time(watch_file)
	if m != watch_mtime:
		set_watch.call(watch_file, watch_kind, watch_mtime,
			true, false)
		_sync_watch_ui(true, watch_file, watch_remerge_btn,
			watch_dismiss_btn, rescue_hidden_focus)
		say.call("↻ %s changed on disk — Re-merge (footer) merges it by row id; nothing was merged automatically.%s%s" % [
			watch_file.get_file(),
			" This table has unsaved changes: Re-merge asks once before merging over them (one Undo reverts)." if dirty else "",
			" Workspace is locked: unlock to re-merge." if locked else ""])

static func _on_watch_remerge(watch_file: String, watch_kind: String,
		watch_mtime: int, watch_pending: bool,
		watch_dirty_armed: bool, dirty: bool,
		watch_remerge_btn: Button, watch_dismiss_btn: Button,
		rescue_hidden_focus: Callable, set_watch: Callable,
		locked_refuse: Callable, merge_picked: Callable,
		say: Callable) -> void:
	if not watch_pending:
		return
	if bool(locked_refuse.call("re-merging the changed file")):
		return
	if dirty and not watch_dirty_armed:
		set_watch.call(watch_file, watch_kind, watch_mtime,
			watch_pending, true)
		say.call("⚠ %s changed and this table has unsaved changes — click Re-merge again to merge over them (one Undo reverts the merge), or Save/Dismiss first." % watch_file.get_file())
		return
	var file := watch_file
	var kind := watch_kind
	set_watch.call(watch_file, watch_kind, watch_mtime,
		false, false)
	_sync_watch_ui(false, watch_file, watch_remerge_btn,
		watch_dismiss_btn, rescue_hidden_focus)
	if not bool(merge_picked.call(file, kind == "json")):
		# Failed merge: keep the offer standing.
		set_watch.call(watch_file, watch_kind, watch_mtime,
			true, false)
		_sync_watch_ui(true, watch_file, watch_remerge_btn,
			watch_dismiss_btn, rescue_hidden_focus)

static func _dismiss_watch_change(watch_file: String,
		watch_kind: String,
		watch_remerge_btn: Button, watch_dismiss_btn: Button,
		rescue_hidden_focus: Callable, set_watch: Callable,
		say: Callable) -> void:
	if watch_file.is_empty():
		return
	set_watch.call(watch_file, watch_kind,
		FileAccess.get_modified_time(watch_file), false, false)
	_sync_watch_ui(false, watch_file, watch_remerge_btn,
		watch_dismiss_btn, rescue_hidden_focus)
	say.call("Ignored the change to %s — a later change offers Re-merge again." % watch_file.get_file())

# --- Export-column selection ---

static func _method_arg_count(obj: Object, method: String) -> int:
	return EditorText._method_arg_count(obj, method)

static func export_columns_text(table: DatumTable, is_json: bool,
		columns: Array) -> Dictionary:
	return EditorText.export_columns_text(table, is_json, columns)

static func _build_export_cols_dialog(host: Control,
		dialog_help: Callable, btn: Callable,
		get_checks: Callable, sync_dialog: Callable,
		apply_dialog: Callable) -> Array:
	var export_cols_dialog := AcceptDialog.new()
	export_cols_dialog.title = "Export Columns"
	export_cols_dialog.ok_button_text = "Export…"
	export_cols_dialog.dialog_hide_on_ok = false
	var v := VBoxContainer.new()
	export_cols_dialog.add_child(v)
	dialog_help.call(export_cols_dialog,
		"Checked columns export (id always included).")
	var export_cols_count := Label.new()
	export_cols_count.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	export_cols_count.custom_minimum_size.x = EditorTheme._scaled(380)
	v.add_child(export_cols_count)
	var scroll_box := ScrollContainer.new()
	scroll_box.custom_minimum_size = Vector2(EditorTheme._scaled(380), EditorTheme._scaled(220))
	scroll_box.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll_box.follow_focus = true  # Tab through checks stays visible
	v.add_child(scroll_box)
	var export_cols_box := VBoxContainer.new()
	export_cols_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_box.add_child(export_cols_box)
	var btns := HBoxContainer.new()
	v.add_child(btns)
	btns.add_child(btn.call("All", func():
		for e in get_checks.call():
			(e.check as CheckBox).button_pressed = true
		sync_dialog.call(),
		"Check every column"))
	btns.add_child(btn.call("None", func():
		for e in get_checks.call():
			(e.check as CheckBox).button_pressed = false
		sync_dialog.call(),
		"Uncheck every column (then check just the ones you want)"))
	export_cols_dialog.confirmed.connect(apply_dialog)
	host.add_child(export_cols_dialog)
	return [export_cols_dialog, export_cols_box, export_cols_count]

static func _open_export_cols_dialog(is_json: bool, table: DatumTable,
		export_cols_dialog: AcceptDialog,
		export_cols_box: VBoxContainer, export_columns: Array,
		commit_focused: Callable, say: Callable,
		sync_dialog: Callable, set_json: Callable,
		set_checks: Callable) -> void:
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return
	if table.columns.is_empty():
		say.call("⚠ No columns to export — add a column first.")
		return
	set_json.call(is_json)
	export_cols_dialog.title = "Export %s — Choose Columns" % (
		"JSON" if is_json else "CSV")
	for child in export_cols_box.get_children():
		export_cols_box.remove_child(child)
		child.queue_free()
	var export_cols_checks: Array = []
	for c in table.columns:
		if not (c is Dictionary):
			continue
		var cn := str(c.get("name", ""))
		var cat := str(c.get("category", "")).strip_edges()
		var check := CheckBox.new()
		check.text = "%s : %s%s" % [cn, str(c.get("type", "string")),
			"  [%s]" % cat if cat != "" else ""]
		check.button_pressed = export_columns.is_empty() \
			or export_columns.has(cn)
		check.toggled.connect(
			func(_on): sync_dialog.call())
		export_cols_box.add_child(check)
		export_cols_checks.append({"name": cn, "check": check})
	# Stored before the sync: the sync reads the editor's
	# checks through its wrapper.
	set_checks.call(export_cols_checks)
	sync_dialog.call()
	export_cols_dialog.reset_size()  # refit on open: retained size left dead space
	export_cols_dialog.popup_centered()
	# Land on the first check, not Export…: the dialog exists
	# to choose columns, and Enter on the old landing exported
	# the remembered set before any choosing happened.
	if not export_cols_checks.is_empty():
		(export_cols_checks[0].check as CheckBox) \
			.grab_focus.call_deferred()

static func _sync_export_cols_dialog(export_cols_dialog: AcceptDialog,
		export_cols_checks: Array, export_cols_count: Label) -> void:
	EditorDialogs._sync_export_cols_dialog(export_cols_dialog,
		export_cols_checks, export_cols_count)

static func _apply_export_cols_dialog(export_cols_checks: Array,
		export_cols_dialog: AcceptDialog, export_cols_json: bool,
		csv_dialog: FileDialog, say: Callable,
		suggested_filename: Callable, set_columns: Callable,
		set_csv_mode: Callable,
		start_dir: Callable = Callable(),
		after_dialog_hidden: Callable = Callable()) -> void:
	var cols: Array = []
	for e in export_cols_checks:
		if (e.check as CheckBox).button_pressed:
			cols.append(str(e.name))
	if cols.is_empty():
		say.call("⚠ No columns checked — check at least one column to export.")
		return
	set_columns.call(cols)
	EditorDialogChrome._animate_dialog_out(export_cols_dialog)
	set_csv_mode.call("export_cols_json" if export_cols_json \
		else "export_cols_csv")
	# OS dialog, filesystem access — same scope as every
	# other export (see _configure_csv_dialog); the pick/
	# cancel reset in the editor clears it afterwards.
	# file_mode before title (its setter resets the
	# title to "Save a File" — see _configure_csv_dialog).
	csv_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	csv_dialog.title = "Export columns as JSON" \
		if export_cols_json else "Export columns as CSV"
	csv_dialog.filters = PackedStringArray(
		["*.json ; JSON"] if export_cols_json else ["*.csv ; CSV"])
	csv_dialog.access = FileDialog.ACCESS_FILESYSTEM
	csv_dialog.use_native_dialog = true
	csv_dialog.current_file = str(suggested_filename.call(
		".json" if export_cols_json else ".csv", "_cols"))
	if start_dir.is_valid() and str(start_dir.call()) != "":
		csv_dialog.current_dir = str(start_dir.call())
	# The columns dialog is still fading out as the parent
	# window's exclusive child; popping the file dialog in
	# that window errored and left it non-modal. Wait for
	# the hide, like every other dialog hand-off.
	if after_dialog_hidden.is_valid():
		after_dialog_hidden.call(export_cols_dialog,
			func(): csv_dialog.popup_centered_ratio(0.6))
	else:
		csv_dialog.popup_centered_ratio(0.6)

static func _write_export_columns(p: String, is_json: bool,
		export_columns: Array, columns_text: Callable,
		say: Callable, log_history: Callable,
		export_note: Callable) -> void:
	var ext := ".json" if is_json else ".csv"
	if not p.to_lower().ends_with(ext):
		p += ext
	var res: Dictionary = columns_text.call(is_json, export_columns)
	if not bool(res.ok):
		say.call("⚠ " + str(res.error))
		return
	var werr := DatumTable._write_text_atomic(p, str(res.text))
	if werr != OK:
		say.call("⚠ Cannot write %s: %s" % [p, error_string(werr)])
		return
	log_history.call("export", "%s (%d %s) → %s" % [
		"JSON" if is_json else "CSV", (res.columns as Array).size(),
		EditorText.plural((res.columns as Array).size(),
			"column", "columns"), p])
	say.call("Exported %s with %d %s (%s) to %s%s" % [
		"JSON" if is_json else "CSV", (res.columns as Array).size(),
		EditorText.plural((res.columns as Array).size(),
			"column", "columns"),
		", ".join(res.columns), p, str(export_note.call(res.report))])
