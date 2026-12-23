@tool
extends RefCounted
## Change Column Type dialog: building it, opening it on a
## column, syncing which rows show for the chosen type, the
## core arguments behind the choices, the live conversion
## preview, and applying the change as one Undo step.
## Static — the editor state a helper reads (table, dialog
## controls, the target column and the exact stored
## options/ref behind the text fields) and the editor
## actions it calls back into are passed explicitly by
## datum_editor.gd's same-name wrappers; state that moves
## (the built controls, the opened target and its stored
## options/ref) returns to the wrapper to store. Native
## editor theme only — plain controls, and the one muted
## colour is the caller's theme-derived value.

const EditorTheme := preload("datum_editor_theme.gd")

const EditorText := preload("datum_editor_text.gd")
const EditorDialogChrome := preload("datum_editor_dialog_chrome.gd")
const Helpers := preload("datum_editor_helpers.gd")

# --- Change column type (core change_column_type action) ---

static func _build_retype_dialog(host: Control,
		editor_types: Array, element_types: Array,
		inner_types: Array, struct_field_types: Array,
		retype_field_row: Callable, btn: Callable,
		open_ref_picker: Callable, muted_color: Color,
		watch_themed: Callable, error_label: Callable,
		sync_retype_dialog: Callable,
		update_retype_preview: Callable,
		apply_retype_dialog: Callable) -> Array:
	var retype_dialog: AcceptDialog
	var retype_type: OptionButton
	var retype_element: OptionButton
	var retype_inner: OptionButton
	var retype_fields: LineEdit
	var retype_options: LineEdit
	var retype_ref: LineEdit
	var retype_preview: Label
	var retype_error: Label
	var retype_preview_timer: Timer
	retype_dialog = AcceptDialog.new()
	retype_dialog.title = "Change Column Type"
	# A refusal (a cell that would lose data) must keep the
	# dialog and the chosen type; the reason names the rows.
	retype_dialog.dialog_hide_on_ok = false
	retype_dialog.ok_button_text = "Change Type"
	var v := VBoxContainer.new(); v.custom_minimum_size.x = EditorTheme._scaled(420)
	retype_dialog.add_child(v)
	retype_type = OptionButton.new()
	for t in editor_types: retype_type.add_item(t)
	retype_type.item_selected.connect(func(_i): sync_retype_dialog.call())
	retype_field_row.call(v, "type", "New type", retype_type)
	retype_element = OptionButton.new()
	for t in element_types: retype_element.add_item(t)
	retype_element.item_selected.connect(func(_i): sync_retype_dialog.call())
	retype_field_row.call(v, "element", "Element type", retype_element)
	# nested arrays pick their inner scalar here, and
	# struct / array(struct) carry the same fields text (with
	# live validation in the preview) as Add/Edit Column —
	# retyping into them must not keep whatever inner/fields the
	# old column happens to have, or refuse with no action to fix.
	retype_inner = OptionButton.new()
	for t in inner_types: retype_inner.add_item(t)
	retype_inner.item_selected.connect(func(_i): sync_retype_dialog.call())
	retype_field_row.call(v, "inner", "Inner type", retype_inner)
	retype_fields = LineEdit.new()
	retype_fields.placeholder_text = "hp:int, tags:array(int), pos:struct(x:float, y:float)"
	retype_fields.tooltip_text = "Struct fields as name:type pairs, comma-separated. Types: " \
		+ "/".join(struct_field_types) \
		+ " — array(int), struct(x:float) nest one level; enum(common|rare) carries options"
	retype_field_row.call(v, "fields", "Struct fields", retype_fields)
	retype_options = LineEdit.new()
	retype_options.placeholder_text = "common|rare|epic"
	retype_options.tooltip_text = "The fixed options, separated by | — every existing value must be one of them"
	retype_field_row.call(v, "options", "Options", retype_options)
	retype_ref = LineEdit.new()
	retype_ref.placeholder_text = "res://data/items.tres"
	# Options/Fields explained themselves; Ref was the one
	# bare field in this dialog.
	retype_ref.tooltip_text = "Table whose row ids this column will reference (Pick… browses); every existing value must be a row id there"
	retype_ref.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var ref_row := HBoxContainer.new()
	ref_row.add_child(retype_ref)
	ref_row.add_child(btn.call("Pick…", func():
		open_ref_picker.call(retype_ref, retype_dialog),
		"Pick the table whose row ids this column will reference"))
	retype_field_row.call(v, "ref", "Ref table", ref_row)
	retype_preview = Label.new()
	retype_preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	retype_preview.custom_minimum_size.x = EditorTheme._scaled(404)
	retype_preview.add_theme_color_override("font_color",
		muted_color)
	watch_themed.call(retype_preview, "colors",
		{"font_color": "muted"})
	v.add_child(retype_preview)
	retype_error = error_label.call(); v.add_child(retype_error)
	# Preview dry-runs on a copy of the whole table; typing in
	# Options/Ref must not pay that copy per keystroke.
	retype_preview_timer = Timer.new()
	retype_preview_timer.one_shot = true
	retype_preview_timer.wait_time = 0.25
	retype_preview_timer.timeout.connect(update_retype_preview)
	host.add_child(retype_preview_timer)
	for f in [retype_options, retype_ref, retype_fields]:
		f.clear_button_enabled = true
		f.text_changed.connect(func(_t): retype_preview_timer.start())
		f.text_submitted.connect(func(_t): apply_retype_dialog.call())
	retype_dialog.confirmed.connect(apply_retype_dialog)
	host.add_child(retype_dialog)
	return [retype_dialog, retype_type,
			retype_element, retype_inner, retype_fields,
			retype_options, retype_ref, retype_preview,
			retype_error, retype_preview_timer]

static func _open_retype_dialog(table: DatumTable,
		retype_dialog: AcceptDialog,
		retype_type: OptionButton,
		retype_element: OptionButton,
		retype_inner: OptionButton, retype_fields: LineEdit,
		retype_options: LineEdit, retype_ref: LineEdit,
		retype_error: Label, editor_types: Array,
		element_types: Array, inner_types: Array,
		locked_refuse: Callable, commit_focused: Callable,
		say: Callable, inner_type_of: Callable,
		struct_fields_text: Callable, dialog_help: Callable,
		cn: String) -> Array:
	if locked_refuse.call("changing a column type"): return []
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return []
	var col := table.get_column(cn)
	if col.is_empty():
		say.call("⚠ No such column: " + cn)
		return []
	var retype_target := cn
	retype_dialog.title = "Change Type — " + cn
	var cur_type := str(col.get("type", ""))
	var spec := DatumTable.type_spec(col)
	var retype_help := "'%s' is %s. All cells convert, or none do." % [cn, spec]
	if not DatumTable.TYPES.has(cur_type):
		# Hand-edited schema ("Int"): no current type to
		# preselect; converting rescues the column when every
		# cell fits the new type (core decides, preview shows).
		retype_help += " Unknown stored type; converting may rescue it."
	dialog_help.call(retype_dialog, retype_help)
	retype_type.select(maxi(0, editor_types.find(cur_type)))
	retype_element.select(maxi(0,
		element_types.find(DatumTable.element_type_of(col))))
	if retype_inner:
		retype_inner.select(maxi(0,
			inner_types.find(inner_type_of.call(col))))
	if retype_fields:
		retype_fields.text = struct_fields_text.call(col)
	retype_options.text = Helpers.options_edit_text(col)
	var options_text := retype_options.text
	var options_orig := DatumTable._deep_copy(Array(col.get("options", []))) \
		if col.get("options", []) is Array else []
	retype_ref.text = str(col.get("ref_table", ""))
	var ref_text := retype_ref.text
	var ref_orig := str(col.get("ref_table", ""))
	retype_error.visible = false
	return [retype_target, options_text, options_orig,
			ref_text, ref_orig]

static func _sync_retype_dialog(retype_dialog: AcceptDialog,
		retype_type: OptionButton,
		retype_element: OptionButton,
		retype_inner: OptionButton, retype_rows: Dictionary,
		type_hints: Dictionary,
		update_retype_preview: Callable) -> void:
	if not retype_type or not retype_element:
		return
	var type := retype_type.get_item_text(retype_type.selected)
	var elem := retype_element.get_item_text(retype_element.selected)
	var is_array: bool = type == "array"
	var nested: bool = is_array and elem == "array"
	var inner := retype_inner.get_item_text(retype_inner.selected) \
		if retype_inner and retype_inner.selected >= 0 else "string"
	# Options/Ref judge the scalar at the bottom: a nested
	# array(enum/ref) needs them too (core value_type rule).
	var value_type: String = inner if nested \
		else elem if is_array else type
	retype_rows.element.visible = is_array
	if retype_rows.has("inner"):
		retype_rows.inner.visible = nested
	if retype_rows.has("fields"):
		retype_rows.fields.visible = type == "struct" \
			or (is_array and elem == "struct")
	retype_rows.options.visible = value_type == "enum"
	retype_rows.ref.visible = value_type == "ref"
	retype_type.tooltip_text = str(type_hints.get(type, ""))
	retype_element.tooltip_text = str(type_hints.get(elem, ""))
	if retype_inner:
		retype_inner.tooltip_text = str(type_hints.get(inner, ""))
	update_retype_preview.call()
	if retype_dialog.visible:
		retype_dialog.reset_size()  # rows shown/hidden per type

## The dialog's choices as core arguments. options / element /
## ref / inner / fields are null when the new type cannot use
## them (core refuses a stray argument by name, so never pass
## one). Unchanged Options/Ref text keeps the exact stored
## value, like Edit Column: an option containing "|" or a path
## with edge spaces cannot survive the join/split/strip
## round-trip. Struct fields text is parsed/validated here so
## the preview names a bad field before Apply.
## {ok, error, type, element, options, ref, inner, fields, same}
static func _retype_args(table: DatumTable, retype_target: String,
		retype_type: OptionButton,
		retype_element: OptionButton,
		retype_inner: OptionButton, retype_fields: LineEdit,
		retype_options: LineEdit, retype_ref: LineEdit,
		options_text: String, options_orig: Array,
		ref_text: String, ref_orig: String,
		parse_struct_fields: Callable,
		inner_type_of: Callable,
		struct_fields_of: Callable) -> Dictionary:
	var col := table.get_column(retype_target)
	var type := retype_type.get_item_text(retype_type.selected)
	var elem := retype_element.get_item_text(retype_element.selected)
	var is_array: bool = type == "array"
	var nested: bool = is_array and elem == "array"
	var structish: bool = type == "struct" \
		or (is_array and elem == "struct")
	var inner := retype_inner.get_item_text(retype_inner.selected) \
		if retype_inner and retype_inner.selected >= 0 else "string"
	var value_type: String = inner if nested \
		else elem if is_array else type
	var out := {"ok": true, "error": "", "type": type,
		"element": elem if is_array else null,
		"options": null, "ref": null,
		"inner": inner if nested else null,
		"fields": null, "same": false}
	var opts: Array = []
	if value_type == "enum":
		if retype_options.text == options_text:
			opts = DatumTable._deep_copy(options_orig)
		else:
			opts = Array(retype_options.text.split("|")) \
				.map(func(s): return s.strip_edges()) \
				.filter(func(s): return s != "")
		if opts.is_empty():
			out.ok = false
			out.error = "Enum needs at least one option, e.g. common|rare|epic."
			return out
		out.options = opts
	var ref_value := ""
	if value_type == "ref":
		ref_value = ref_orig \
			if retype_ref.text == ref_text \
			else retype_ref.text.strip_edges()
		if ref_value.strip_edges().is_empty():
			out.ok = false
			out.error = "Ref needs a table — pick the table whose row ids this column references."
			return out
		out.ref = ref_value
	var new_fields: Array = []
	if structish:
		var fields_res := parse_struct_fields.call(
			retype_fields.text if retype_fields else "")
		if not fields_res.ok:
			out.ok = false
			out.error = str(fields_res.error)
			return out
		new_fields = fields_res.fields
		out.fields = new_fields
	# Same spec as stored = no-op. Enum options / ref target /
	# array element / inner type / struct fields changes under
	# the same type name are real conversions, not no-ops, so
	# they compare too.
	var cur_type := str(col.get("type", ""))
	var same: bool = type == cur_type \
		and (not is_array or elem == DatumTable.element_type_of(col)) \
		and (not nested or inner == inner_type_of.call(col)) \
		and (not structish
			or new_fields == struct_fields_of.call(col))
	if same and value_type == "enum":
		var cur_opts: Array = Array(col.get("options", [])) \
			if col.get("options", []) is Array else []
		same = opts == cur_opts
	if same and value_type == "ref":
		same = ref_value.strip_edges() == DatumTable.ref_table_of(col)
	out.same = same
	return out

## Live preview: dry-run the conversion on a copy, so the
## promise/refusal shown is the core's verdict on this data.
## Advisory only — Apply re-runs on the real table and its
## refusal (data changed behind the dialog, a cyclic corrupt
## cell the copy bounded) still wins and changes nothing.
static func _update_retype_preview(table: DatumTable,
		retype_target: String, retype_preview: Label,
		retype_dialog: AcceptDialog,
		retype_args: Callable) -> void:
	# "" is the empty-name column, not "no target": its
	# preview stayed blank while Apply still converted.
	if not retype_preview or not table:
		return
	var args := retype_args.call()
	if table.get_column(retype_target).is_empty():
		retype_preview.text = "⚠ Column '%s' no longer exists — close this dialog and check the table (Undo may restore it)." % EditorText._column_label(retype_target, table)
	elif not args.ok:
		retype_preview.text = "⚠ " + str(args.error)
	elif args.same:
		retype_preview.text = "'%s' is already %s. Pick a different type, or Cancel — nothing will change." % [
			EditorText._column_label(retype_target, table), DatumTable.type_spec(table.get_column(retype_target))]
	else:
		var res := table.duplicate_table().change_column_type(
			retype_target, str(args.type), args.options,
			args.element, args.ref, args.inner, args.fields)
		if str(res.error) != "":
			retype_preview.text = "⚠ Cannot convert:\n%s\nNothing will change. Fix the cells or pick another type." \
				% EditorText._retype_issues_text(res)
		else:
			retype_preview.text = "Preview: %s → %s converts %d %s.%s Nothing changes until you press Change Type; one Undo reverts it." % [
				str(res.old_type), str(res.new_type),
				int(res.converted_cells),
				EditorText.plural(int(res.converted_cells), "cell", "cells"),
				EditorText._retype_result_notes(res)]
	if retype_dialog.visible:
		retype_dialog.reset_size()

static func _retype_fail(retype_error: Label,
		retype_dialog: AcceptDialog, msg: String) -> void:
	retype_error.text = "⚠ " + msg
	retype_error.visible = true
	if retype_dialog.visible:
		retype_dialog.reset_size()

static func _apply_retype_dialog(table: DatumTable,
		retype_target: String, retype_dialog: AcceptDialog,
		retype_type: OptionButton,
		retype_element: OptionButton,
		retype_inner: OptionButton, focused_rid: String,
		locked_refuse: Callable, type_needs_core: Callable,
		element_needs_core: Callable,
		retype_fail: Callable, retype_args: Callable,
		snapshot: Callable, discard_snapshot: Callable,
		update_retype_preview: Callable, say: Callable,
		focused_row_known: Callable, queue_focus: Callable,
		focus_col_for: Callable, focus_first_shown: Callable,
		refresh: Callable,
		break_sort: Callable = Callable()) -> void:
	if locked_refuse.call("changing a column type"): return
	var want_type := retype_type.get_item_text(retype_type.selected)
	var want_elem := retype_element.get_item_text(retype_element.selected)
	var want_inner := retype_inner.get_item_text(
		retype_inner.selected) if retype_inner \
		and retype_inner.selected >= 0 else ""
	if type_needs_core.call(want_type) or (want_type == "array"
			and element_needs_core.call(want_elem)) \
			or (want_type == "array" and want_elem == "array"
				and element_needs_core.call(want_inner)):
		retype_fail.call("Type '%s' needs core support that is not in this build yet." % (
			want_type if type_needs_core.call(want_type)
			else want_inner if want_elem == "array"
				and element_needs_core.call(want_inner)
			else want_elem))
		return
	if table.get_column(retype_target).is_empty():
		# Deleted (or undone away) while the dialog was open.
		retype_fail.call("Column '%s' no longer exists — close this dialog and check the table (Undo may restore it)." % EditorText._column_label(retype_target, table))
		return
	var args := retype_args.call()
	if not args.ok:
		retype_fail.call(str(args.error))
		return
	if args.same:
		retype_fail.call("'%s' is already %s — pick a different type, or Cancel. Nothing changed." % [
			EditorText._column_label(retype_target, table), DatumTable.type_spec(table.get_column(retype_target))])
		return
	var pushed := snapshot.call()
	var res := table.change_column_type(retype_target,
		str(args.type), args.options, args.element, args.ref,
		args.inner, args.fields)
	if str(res.error) != "":
		# Core plan-then-apply: a refusal mutated nothing.
		if pushed: discard_snapshot.call()
		retype_fail.call(EditorText._retype_issues_text(res) + "\nNothing changed.")
		update_retype_preview.call()
		return
	# ok=false with no error = converted, corrupt rows excluded
	# (named in the notes); that is a success with a caveat.
	EditorDialogChrome._animate_dialog_out(retype_dialog)
	if break_sort.is_valid(): break_sort.call(retype_target)
	say.call("Changed column %s: %s → %s; converted %d %s.%s Undo to revert; regenerate the row class." % [
		EditorText._column_label(retype_target, table), str(res.old_type), str(res.new_type),
		int(res.converted_cells),
		EditorText.plural(int(res.converted_cells), "cell", "cells"),
		EditorText._retype_result_notes(res)])
	if focused_row_known.call() and table.has_row(focused_rid):
		queue_focus.call(focused_rid,
			focus_col_for.call(retype_target))
	else:
		focus_first_shown.call(focus_col_for.call(retype_target))
	refresh.call()

