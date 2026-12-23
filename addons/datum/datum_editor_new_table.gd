@tool
extends RefCounted
## New Table dialog and blank-table creation: name
## first, optional starting columns (name + simple
## type only), validation that mirrors add_column's
## name rules, and Create handing the pre-validated
## schema to the editor's new_table.
## Static — the editor state a helper reads (the dialog
## controls and the starting-column rows, mutated in
## place) and the editor actions it calls back into
## (dialog help, scaling, the muted/button/error
## builders, themed-control registration, button sync,
## row add, apply, table creation, and blank-table
## reset/show/refresh/say/focus landing) are passed
## explicitly by datum_editor.gd's same-name wrappers;
## the built controls return to the wrapper to store.
## Native editor theme only — plain controls, and
## the label / button / error builders are the
## caller's.

## Same values as the host consts NEW_TABLE_TYPES /
## NEW_TABLE_MAX_COLS (kept there for existing access;
## keep the two in step).
const EditorTheme := preload("datum_editor_theme.gd")

const EditorText := preload("datum_editor_text.gd")
const EditorDialogChrome := preload("datum_editor_dialog_chrome.gd")
const NEW_TABLE_TYPES := ["string", "int", "float", "bool"]
const NEW_TABLE_MAX_COLS := 12

static func _build_new_table_dialog(host: Control,
		dialog_help: Callable, scaled_int: Callable,
		scaled: Callable, muted_label: Callable,
		btn: Callable, watch_themed: Callable,
		error_label: Callable, sync_buttons: Callable,
		add_col_row: Callable,
		apply_dialog: Callable,
		pick_schema: Callable = Callable(),
		clear_schema: Callable = Callable()) -> Array:
	var dialog := AcceptDialog.new()
	dialog.title = "New Table"
	dialog.dialog_hide_on_ok = false
	dialog.ok_button_text = "Create"
	var v := VBoxContainer.new(); v.custom_minimum_size.x = EditorTheme._scaled(470)
	v.add_theme_constant_override("separation", int(scaled_int.call(6.0)))
	dialog.add_child(v)
	dialog_help.call(dialog,
		"Starting columns: name + type. Default/required/rules in Edit Column after.")
	v.add_child(muted_label.call("Table name"))
	var edit := LineEdit.new()
	edit.placeholder_text = "e.g. Weapons"
	edit.tooltip_text = "Table name (drives the generated row class name)"
	edit.text_changed.connect(
		func(_t): sync_buttons.call())
	v.add_child(edit)
	v.add_child(HSeparator.new())
	var cols_head := HBoxContainer.new()
	var cols_label := muted_label.call("Starting columns (optional)")
	cols_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cols_head.add_child(cols_label)
	var add_col_btn: Button = btn.call("+ Add column",
		func(): add_col_row.call(),
		"Add a starting column. None = blank table.")
	cols_head.add_child(add_col_btn)
	v.add_child(cols_head)
	# Unreal's shared Row Structure, practically: copy
	# the structure (columns, types, defaults, rules) of
	# an existing table, zero rows. Picking one replaces
	# the starting columns below; ✕ clears it back.
	var schema_row := HBoxContainer.new()
	schema_row.add_theme_constant_override("separation",
		int(scaled_int.call(4.0)))
	var schema_btn: Button = btn.call(
		"Schema from existing table…",
		func(): pick_schema.call(),
		"Copy the columns, types, defaults and rules of an existing table into the new one — no rows")
	schema_row.add_child(schema_btn)
	var schema_label := muted_label.call("", 11)
	schema_label.size_flags_horizontal = \
		Control.SIZE_EXPAND_FILL
	schema_label.size_flags_vertical = \
		Control.SIZE_SHRINK_CENTER
	schema_label.clip_text = true
	schema_row.add_child(schema_label)
	var schema_clear: Button = btn.call("✕",
		func(): clear_schema.call(),
		"Clear the copied schema and use starting columns instead")
	schema_clear.visible = false
	schema_row.add_child(schema_clear)
	v.add_child(schema_row)
	# Name + type only, like an Unreal struct member: the
	# default/required fields crowded every row (four controls
	# plus remove) for settings Edit Column owns after
	# creation. One line per column, name gets the width.
	# Headings only once a starting column exists: with
	# zero rows they were orphan labels over empty space.
	var cols_titles := HBoxContainer.new()
	cols_titles.add_theme_constant_override(
		"separation", int(scaled_int.call(4.0)))
	for spec in [["Name", 0], ["Type", 110], ["", 34]]:
		var t := muted_label.call(str(spec[0]), 11)
		if int(spec[1]) > 0:
			t.custom_minimum_size.x = float(scaled.call(float(spec[1])))
		else:
			t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cols_titles.add_child(t)
	cols_titles.visible = false
	v.add_child(cols_titles)
	var cols_box := VBoxContainer.new()
	cols_box.add_theme_constant_override(
		"separation", int(scaled_int.call(4.0)))
	cols_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Starting rows scroll past a capped height instead
	# of growing the window row after row (twelve rows
	# pushed Create/Cancel down the screen and every
	# click re-laid-out the whole dialog). The cap and
	# its smooth travel live in _sync_new_table_buttons;
	# follow_focus keeps the row being typed in view.
	var cols_scroll := ScrollContainer.new()
	cols_scroll.name = "StartingColumnsScroll"
	cols_scroll.horizontal_scroll_mode = \
		ScrollContainer.SCROLL_MODE_DISABLED
	cols_scroll.vertical_scroll_mode = \
		ScrollContainer.SCROLL_MODE_AUTO
	cols_scroll.follow_focus = true
	cols_scroll.visible = false
	cols_scroll.add_child(cols_box)
	v.add_child(cols_scroll)
	# The warning keeps a reserved one-line slot: it appearing/disappearing
	# would otherwise change the dialog height under the rows, shifting
	# Create/Cancel and (mid-resize) reading as overlap. The label still
	# hides; the slot height does not move.
	var error_slot := VBoxContainer.new()
	error_slot.custom_minimum_size.y = EditorTheme._scaled(24.0)
	var error: Label = error_label.call()
	# Measured at (near) the dialog's real content
	# width: at a narrower minimum the autowrap label
	# reported a two-line height the moment warning
	# text was set, the window grew to fit that
	# transient height, then the label laid out in one
	# line at full width and left the footer shifted
	# over dead space — the overlap/jump in use.
	error.custom_minimum_size.x = EditorTheme._scaled(464)
	error_slot.add_child(error)
	v.add_child(error_slot)
	edit.text_submitted.connect(
		func(_t): apply_dialog.call())
	dialog.confirmed.connect(apply_dialog)
	host.add_child(dialog)
	return [dialog, edit, error, cols_box,
		cols_titles, add_col_btn, schema_btn,
		schema_label, schema_clear]

## One starting-column row: name + simple type + remove.
## Rows live in col_rows as {row, name, type,
## remove} so validation reads exactly what is on screen.
static func _add_new_table_col_row(col_rows: Array,
		cols_box: VBoxContainer, dialog: AcceptDialog,
		col_name: String, type: String,
		scaled_int: Callable, scaled: Callable,
		btn: Callable, sync_buttons: Callable,
		apply_dialog: Callable) -> void:
	if col_rows.size() >= NEW_TABLE_MAX_COLS:
		return
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(scaled_int.call(4.0)))
	var name_edit := LineEdit.new()
	name_edit.text = col_name
	name_edit.placeholder_text = "e.g. damage"
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.tooltip_text = "Column name — a valid identifier, becomes the field name in code (row.damage)"
	name_edit.text_changed.connect(
		func(_t): sync_buttons.call())
	name_edit.text_submitted.connect(
		func(_t): apply_dialog.call())
	row.add_child(name_edit)
	var type_pick := OptionButton.new()
	for t in NEW_TABLE_TYPES:
		type_pick.add_item(t)
	type_pick.selected = maxi(NEW_TABLE_TYPES.find(type), 0)
	type_pick.custom_minimum_size.x = float(scaled.call(110.0))
	type_pick.tooltip_text = "Column type (more types in + Add Column; default/required/rules in Edit Column after creating)"
	type_pick.item_selected.connect(
		func(_i): sync_buttons.call())
	row.add_child(type_pick)
	var entry := {"row": row, "name": name_edit,
		"type": type_pick}
	var remove_btn: Button = btn.call("✕", func():
		# Removing freed the focused ✕ and keyboard focus
		# died with it (Tab restarted from nowhere). Land
		# on the next row's name, else the previous row's,
		# else + Add column — the controls around the gap.
		var idx := col_rows.find(entry)
		col_rows.erase(entry)
		row.queue_free()
		sync_buttons.call()
		if dialog.visible:
			_refit(dialog)
			var land: Control = null
			if idx >= 0 and idx < col_rows.size():
				land = col_rows[idx].name
			elif not col_rows.is_empty():
				land = col_rows[-1].name
			if land == null:
				var stack: Array = [dialog]
				while not stack.is_empty() and land == null:
					var c: Node = stack.pop_back()
					if c is Button and (c as Button).text == "+ Add column":
						land = c
					for ch in c.get_children():
						stack.append(ch)
			if land and is_instance_valid(land):
				land.grab_focus.call_deferred(),
		"Remove this starting column")
	entry["remove"] = remove_btn
	row.add_child(remove_btn)
	col_rows.append(entry)
	cols_box.add_child(row)
	sync_buttons.call()
	if dialog.visible:
		_refit(dialog)
		name_edit.grab_focus.call_deferred()

## One refit per frame however fast rows are added or
## removed: a deferred reset_size per click queued a
## resize (and a centre re-anchor) for every click.
static func _refit(dialog: AcceptDialog) -> void:
	if dialog == null or dialog.has_meta("datum_refit_queued"):
		return
	dialog.set_meta("datum_refit_queued", true)
	(func():
		if is_instance_valid(dialog):
			dialog.remove_meta("datum_refit_queued")
			if dialog.visible:
				dialog.reset_size()).call_deferred()

## Why Create is blocked, or "" when the dialog is valid.
## Mirrors add_column's name rules so creation cannot fail
## halfway: empty, non-identifier, reserved id, duplicate
## in any case.
static func _new_table_issue(edit: LineEdit,
		col_rows: Array, has_schema: bool = false) -> String:
	if edit.text.strip_edges().is_empty():
		return "⚠ Table name is empty."
	if has_schema:
		return ""  # copied schema replaces starting columns
	var seen := {}
	for entry in col_rows:
		var col_name := (entry.name as LineEdit).text.strip_edges()
		if col_name.is_empty():
			return "⚠ Name the starting column, or remove its row with ✕."
		if not col_name.is_valid_identifier():
			return "⚠ Column name must be a valid identifier: " + col_name
		if col_name.to_lower() == "id":
			return "⚠ Column '%s' conflicts with the row id; pick another name." % col_name
		if seen.has(col_name.to_lower()):
			return "⚠ Column already exists: " + col_name
		seen[col_name.to_lower()] = true
		var parsed := _starting_col_default(entry)
		if not parsed.ok:
			return "⚠ Default for '%s': %s" % [
				col_name, parsed.error]
	return ""

## A starting column's Default field as a validated value:
## {ok, error, has, value}. Blank = no stored default
## (the type default), exactly like + Add Column.
static func _starting_col_default(entry: Dictionary) -> Dictionary:
	var field: LineEdit = entry.get("default")
	if field == null:
		return {"ok": true, "error": "", "has": false}
	var type: String = (entry.type as OptionButton).get_item_text(
		(entry.type as OptionButton).selected)
	var text := field.text if type == "string" \
		else field.text.strip_edges()
	if text == "":
		return {"ok": true, "error": "", "has": false}
	var res := DatumTable.coerce(text,
		{"name": "default", "type": type})
	if not res.ok:
		return {"ok": false, "error": str(res.error),
			"has": false}
	return {"ok": true, "error": "", "has": true,
		"value": res.value}

## Height the starting-column scroll area asks for:
## the rows themselves, capped so the dialog stops
## growing and the list scrolls instead.
static func _cols_scroll_height(col_rows: Array) -> float:
	if col_rows.is_empty():
		return 0.0
	var row_h := EditorTheme._scaled(32.0)
	for entry in col_rows:
		var row := entry.get("row") as Control
		if row != null and is_instance_valid(row):
			row_h = maxf(row.get_combined_minimum_size().y,
				EditorTheme._scaled(24.0))
			break
	var sep := float(EditorTheme._scaled_int(4.0))
	var full := row_h * col_rows.size() \
		+ sep * maxi(col_rows.size() - 1, 0)
	return minf(full, EditorTheme._scaled(178.0))

static func _sync_new_table_buttons(dialog: AcceptDialog,
		error: Label, cols_titles: HBoxContainer,
		col_rows: Array, add_col_btn: Button,
		edit: LineEdit, has_schema: bool = false) -> void:
	if cols_titles:
		cols_titles.visible = \
			not col_rows.is_empty()
	# Grow/shrink the scroll area smoothly (its minimum
	# height tweens, the dialog re-anchors its centre
	# each step) instead of the window snapping a row
	# taller/shorter per click. Past the cap the height
	# stops changing, so extra rows cost no resize at
	# all. Typing re-syncs with the same height: no-op.
	var scroll: ScrollContainer = null
	if cols_titles and cols_titles.get_parent():
		scroll = cols_titles.get_parent().get_node_or_null(
			"StartingColumnsScroll") as ScrollContainer
	if scroll:
		var want := _cols_scroll_height(col_rows)
		scroll.visible = not col_rows.is_empty() \
			or scroll.custom_minimum_size.y > 0.5
		var cur := scroll.custom_minimum_size.y
		if dialog == null or not dialog.visible \
				or not scroll.is_inside_tree() \
				or absf(want - cur) < 1.0:
			scroll.custom_minimum_size.y = want
		else:
			var old_tw: Tween = scroll.get_meta(
				"datum_scroll_tween") \
				if scroll.has_meta("datum_scroll_tween") else null
			if old_tw and old_tw.is_valid():
				old_tw.kill()
			dialog.set_meta("datum_content_resize", true)
			var tw := scroll.create_tween()
			tw.set_trans(Tween.TRANS_CUBIC) \
				.set_ease(Tween.EASE_OUT)
			tw.tween_method(func(h: float):
					scroll.custom_minimum_size.y = h
					if dialog.visible:
						dialog.reset_size(),
				cur, want, 0.16)
			scroll.set_meta("datum_scroll_tween", tw)
			tw.finished.connect(func():
				if is_instance_valid(scroll) and want <= 0.5:
					scroll.visible = false
				if is_instance_valid(dialog):
					dialog.remove_meta("datum_content_resize")
					if dialog.visible:
						dialog.reset_size())
	var issue := _new_table_issue(edit, col_rows, has_schema)
	dialog.get_ok_button().disabled = issue != ""
	error.text = issue
	error.visible = issue != ""
	var full := col_rows.size() >= NEW_TABLE_MAX_COLS
	add_col_btn.disabled = full or has_schema
	add_col_btn.tooltip_text = \
		"That is plenty to start — + Add Column adds more after creating" if full \
		else "Add a starting column. None = blank table."

static func _open_new_table_dialog(dialog: AcceptDialog,
		edit: LineEdit, col_rows: Array,
		sync_buttons: Callable) -> void:
	for entry in col_rows:
		(entry.row as Control).queue_free()
	col_rows.clear()
	edit.text = "Table"
	sync_buttons.call()
	dialog.reset_size()  # refit on open: retained size left dead space
	dialog.popup_centered()
	# Deferred: grabbing in the same frame the native
	# window appears lost the selection (name shown plain,
	# typing appended instead of replacing "Table").
	(func():
		if dialog.visible:
			edit.grab_focus()
			edit.select_all()).call_deferred()

static func _apply_new_table_dialog(dialog: AcceptDialog,
		edit: LineEdit, col_rows: Array,
		sync_buttons: Callable,
		new_table_fn: Callable,
		schema_columns: Array = []) -> void:
	var issue := _new_table_issue(edit, col_rows,
		not schema_columns.is_empty())
	if issue != "":
		sync_buttons.call()
		return
	var columns: Array = []
	for entry in col_rows:
		var col := {
			"name": (entry.name as LineEdit).text.strip_edges(),
			"type": (entry.type as OptionButton).get_item_text(
				(entry.type as OptionButton).selected),
			"required": (entry.required as CheckBox).button_pressed \
				if entry.get("required") else false}
		var parsed := _starting_col_default(entry)
		if parsed.has:
			col["default"] = parsed.value
		columns.append(col)
	EditorDialogChrome._animate_dialog_out(dialog)
	new_table_fn.call(edit.text.strip_edges(),
		[] if not schema_columns.is_empty() else columns,
		schema_columns)

## Blank start: no sample schema to delete first. The
## grid's empty state (Add Column) takes it
## from here. starting_columns (from the New Table
## dialog, pre-validated there) seed the schema only —
## still zero rows.
static func _new_blank_table(host: Control,
		table_name: String, starting_columns: Array,
		reset_state: Callable, set_state: Callable,
		show_editor: Callable, refresh: Callable,
		say: Callable, land_next_step: Callable,
		schema_columns: Array = []) -> void:
	reset_state.call()
	var table := DatumTable.new()
	table.table_name = table_name
	if not schema_columns.is_empty():
		# Full copied structure (types/defaults/rules),
		# deep-copied again so the dialog's snapshot and
		# the source table stay independent.
		table.columns = DatumTable._deep_copy_exact(
			schema_columns)
	for c in starting_columns:
		table.add_column(str(c.name), str(c.type),
			bool(c.get("required", false)))
		if c.has("default"):
			var live := table._live_column(str(c.name))
			if not live.is_empty():
				live["default"] = c.default
	var path := ""
	# Never saved: dirty until the first Ctrl+S, like an
	# import or duplicate. _mark_saved() here made a named
	# blank table discardable with no prompt (and edit+undo
	# back to blank read as saved). The landing blank behind
	# the browser is exempted in _confirm_discard instead.
	var dirty := true
	# Stored before show/refresh, as inline: both read
	# the editor's table/path/dirty.
	set_state.call(table, path, dirty)
	show_editor.call()
	refresh.call()
	if not schema_columns.is_empty():
		say.call("Table '%s' — schema copied (%d %s), no rows yet. + Add Row, Ctrl+S saves." % [
			table.table_name, schema_columns.size(),
			EditorText.plural(schema_columns.size(),
				"column", "columns")])
	elif starting_columns.is_empty():
		say.call("Blank table '%s' — + Add Column to shape it, Ctrl+S saves." % table.table_name)
	else:
		say.call("Table '%s' — %d starting %s, no rows yet. + Add Row, Ctrl+S saves." % [
			table.table_name, starting_columns.size(),
			EditorText.plural(starting_columns.size(), "column", "columns")])
	# Create closed a dialog that held focus; without a
	# landing the keyboard would sit on the editor's tab bar
	# and Enter/Space/typing would do nothing on the new
	# table.
	if host.is_visible_in_tree():
		land_next_step.call_deferred()
