@tool
extends RefCounted
## Add/Edit Column dialog: build (with the Fill Column
## dialog and the shared ref-table picker it creates), the
## More-options disclosure, the per-type row sync, open for
## add and for edit, the in-dialog error line, and
## constraint parsing. Static — the editor state a helper
## reads (table, dialog controls, edit-session state) and
## the editor actions it calls back into are passed
## explicitly by datum_editor.gd's same-name wrappers; the
## built controls return to the wrapper to store, and the
## edit-session state moves through its setter before the
## fields fill (filling the name fires the OK-button sync,
## which reads the target/editing pair). TYPE_HINTS stays
## in datum_editor.gd (the retype dialog reads it there) and
## is passed in. Native editor theme only — plain
## controls, and the button/label/error/dialog builders
## are the caller's.

const EditorTheme := preload("datum_editor_theme.gd")

const EditorDialogs := preload("datum_editor_dialogs.gd")
const Helpers := preload("datum_editor_helpers.gd")

static func _build_col_dialog(host: Control,
		col_rows: Dictionary, types: Array,
		element_types: Array, inner_types: Array,
		struct_field_types: Array, type_hints: Dictionary,
		col_edit_target: String, col_editing: bool,
		is_editing: bool, scaled_int: Callable,
		field_row: Callable, btn: Callable,
		muted_label: Callable, error_label: Callable,
		dialog: Callable, open_ref_picker: Callable,
		sync_col_ok: Callable, sync_col_dialog: Callable,
		sync_col_default_placeholder: Callable,
		set_col_advanced: Callable,
		on_add_column: Callable, on_fill_column: Callable,
		get_ref_pick_target: Callable,
		get_retype_ref: Callable,
		update_retype_preview: Callable,
		type_needs_core: Callable,
		element_needs_core: Callable,
		dialog_help: Callable) -> Array:
	var col_dialog := AcceptDialog.new(); col_dialog.title = "Add Column"
	# Errors (bad name, min > max…) must keep the dialog and the
	# typed input; AcceptDialog otherwise hides on OK and the reason
	# landed in the status bar behind it.
	col_dialog.dialog_hide_on_ok = false
	col_dialog.ok_button_text = "Add Column"
	var v := VBoxContainer.new(); v.custom_minimum_size.x = EditorTheme._scaled(420)
	v.add_theme_constant_override("separation",
		scaled_int.call(6.0))
	col_dialog.add_child(v)
	# Property-editor convention (Airtable/Notion property,
	# DBeaver/pgAdmin column): name + type lead, the fields the
	# chosen type cannot work without follow it, then default
	# and required. Rules and presentation (unique, min/max,
	# pattern, category, display name) collapse behind
	# "More options" — most columns never set them, and a wall
	# of ten rows made the two fields that matter hard to find.
	# Nothing is removed; editing a column that has rules
	# opens the section (see _open_edit_col_dialog).
	var col_name := LineEdit.new(); col_name.placeholder_text = "e.g. damage"
	col_name.tooltip_text = "Valid GDScript identifier; becomes the field name in code (row.damage)"
	col_name.text_changed.connect(func(_t): sync_col_ok.call())
	field_row.call(v, "name", "Name", col_name)
	var col_type := OptionButton.new()
	for t in types: col_type.add_item(t)
	col_type.item_selected.connect(func(_i): sync_col_dialog.call())
	field_row.call(v, "type", "Type", col_type)
	var col_element := OptionButton.new()
	for t in element_types: col_element.add_item(t)
	col_element.item_selected.connect(func(_i): sync_col_dialog.call())
	field_row.call(v, "element", "Element type", col_element)
	var col_inner := OptionButton.new()
	for t in inner_types: col_inner.add_item(t)
	col_inner.item_selected.connect(func(_i): sync_col_dialog.call())
	field_row.call(v, "inner", "Inner type", col_inner)
	var col_fields := LineEdit.new()
	col_fields.placeholder_text = "hp:int, tags:array(int), pos:struct(x:float, y:float)"
	col_fields.tooltip_text = "Struct fields as name:type pairs, comma-separated. Types: " \
		+ "/".join(struct_field_types) \
		+ " — array(int), struct(x:float) nest one level; enum(common|rare) carries options"
	field_row.call(v, "fields", "Struct fields", col_fields)
	var col_options := LineEdit.new(); col_options.placeholder_text = "common|rare|epic"
	col_options.tooltip_text = "The fixed options, separated by | — cells pick one of them (the first is the blank default)"
	col_options.clear_button_enabled = true
	# The Default placeholder names the blank default (first enum
	# option); typing options must update it, not leave "blank = ".
	col_options.text_changed.connect(func(_t): sync_col_default_placeholder.call())
	field_row.call(v, "options", "Options", col_options)
	var col_ref := LineEdit.new(); col_ref.placeholder_text = "res://data/items.tres"
	col_ref.tooltip_text = "Table whose row ids this column references (Pick… browses); blank = no reference target yet"
	col_ref.clear_button_enabled = true
	col_ref.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var ref_row := HBoxContainer.new()
	ref_row.add_child(col_ref)
	ref_row.add_child(btn.call("Pick…", func():
		open_ref_picker.call(col_ref, col_dialog),
		"Pick the table whose row ids this column references"))
	field_row.call(v, "ref", "Ref table", ref_row)
	# The per-type explanation lives behind the heading
	# ? (set in _sync_col_dialog), not as a paragraph
	# between Type and the checkboxes.
	var col_default := LineEdit.new()
	col_default.tooltip_text = "Value new rows start with (and existing rows when adding the column). Blank = the type default. Editing it does not rewrite existing rows."
	field_row.call(v, "default", "Default", col_default)
	var col_required := CheckBox.new(); col_required.text = "Required"
	col_required.tooltip_text = "Empty required cells are tinted red and reported by Validate"
	v.add_child(col_required)
	var col_advanced_btn := Button.new()
	col_advanced_btn.flat = true
	col_advanced_btn.toggle_mode = true
	col_advanced_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	col_advanced_btn.tooltip_text = "Rules and presentation: unique, min/max, pattern, category, display name"
	col_advanced_btn.toggled.connect(
		func(on): set_col_advanced.call(on))
	v.add_child(col_advanced_btn)
	var col_advanced_box := VBoxContainer.new()
	col_advanced_box.add_theme_constant_override("separation",
		scaled_int.call(6.0))
	v.add_child(col_advanced_box)
	# Unreal Details grouping: Rules (validation) then
	# Presentation (header only). Every needed field stays;
	# pairs that read as one range share a row instead of a
	# ten-row wall.
	col_advanced_box.add_child(muted_label.call("Rules", 11))
	var unique_row := HBoxContainer.new()
	unique_row.add_theme_constant_override("separation",
		scaled_int.call(12.0))
	col_advanced_box.add_child(unique_row)
	var col_unique := CheckBox.new(); col_unique.text = "Unique elements"
	col_unique.tooltip_text = "No element may repeat inside one row's list"
	unique_row.add_child(col_unique)
	var col_unique_rows := CheckBox.new()
	col_unique_rows.text = "Unique across rows"
	col_unique_rows.tooltip_text = "No two rows may share the same non-empty value in this column. Duplicate cells are tinted red and edits that would create a duplicate are refused; empty cells are exempt."
	unique_row.add_child(col_unique_rows)
	var range_row := HBoxContainer.new()
	range_row.add_theme_constant_override("separation",
		scaled_int.call(8.0))
	col_advanced_box.add_child(range_row)
	var col_min := LineEdit.new(); col_min.placeholder_text = "no minimum"
	col_min.tooltip_text = "Smallest allowed value; blank = no minimum. Cells below it are tinted and reported by Validate"
	col_min.clear_button_enabled = true
	field_row.call(range_row, "min", "Min", col_min)
	var col_max := LineEdit.new(); col_max.placeholder_text = "no maximum"
	col_max.tooltip_text = "Largest allowed value; blank = no maximum. Cells above it are tinted and reported by Validate"
	col_max.clear_button_enabled = true
	field_row.call(range_row, "max", "Max", col_max)
	for pair_key in ["min", "max"]:
		var pair_row: HBoxContainer = col_rows[pair_key]
		pair_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		(pair_row.get_child(0) as Label).custom_minimum_size.x = EditorTheme._scaled(36)
	var col_max_length := LineEdit.new(); col_max_length.placeholder_text = "no limit"
	col_max_length.tooltip_text = "Longest allowed text, in characters; blank = no limit"
	col_max_length.clear_button_enabled = true
	field_row.call(col_advanced_box, "max_length", "Max length", col_max_length)
	var col_pattern := LineEdit.new(); col_pattern.placeholder_text = "regex, e.g. ^[a-z_]+$"
	col_pattern.tooltip_text = "Regex every non-empty cell must match; blank = any text"
	col_pattern.clear_button_enabled = true
	field_row.call(col_advanced_box, "pattern", "Pattern", col_pattern)
	var items_row := HBoxContainer.new()
	items_row.add_theme_constant_override("separation",
		scaled_int.call(8.0))
	col_advanced_box.add_child(items_row)
	var col_min_items := LineEdit.new(); col_min_items.placeholder_text = "0"
	col_min_items.tooltip_text = "Fewest elements a list cell may hold; blank or 0 = may be empty"
	col_min_items.clear_button_enabled = true
	field_row.call(items_row, "min_items", "Min items", col_min_items)
	var col_max_items := LineEdit.new(); col_max_items.placeholder_text = "no limit"
	col_max_items.tooltip_text = "Most elements a list cell may hold; blank = no limit"
	col_max_items.clear_button_enabled = true
	field_row.call(items_row, "max_items", "Max items", col_max_items)
	for pair_key in ["min_items", "max_items"]:
		var pair_row: HBoxContainer = col_rows[pair_key]
		pair_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		(pair_row.get_child(0) as Label).custom_minimum_size.x = EditorTheme._scaled(64)
	col_advanced_box.add_child(muted_label.call("Presentation", 11))
	var col_category := LineEdit.new()
	col_category.placeholder_text = "e.g. Combat (optional)"
	col_category.tooltip_text = "Grouping label shown in the column header; Edit → Category filter… shows one category at a time (Esc shows all columns again). Stored in the schema as category."
	field_row.call(col_advanced_box, "category", "Category", col_category)
	var col_display_name := LineEdit.new()
	col_display_name.placeholder_text = "e.g. الضرر (optional)"
	col_display_name.tooltip_text = "Display name (alias) shown in the column header instead of the code name — any language/script, e.g. an Arabic label for damage. Code, CSV/JSON and generated code keep using the code name. Blank = no alias. Stored in the schema as display_name."
	col_display_name.clear_button_enabled = true
	field_row.call(col_advanced_box, "display_name", "Display name", col_display_name)
	_set_col_advanced(col_advanced_box,
		col_advanced_btn, col_dialog, false)
	var col_error: Label = error_label.call(); v.add_child(col_error)
	# Enter submits from every field, not just name/options,
	# so typing a min and pressing Enter works.
	for f in [col_name, col_options, col_ref, col_min, col_max,
			col_max_length, col_pattern, col_min_items, col_max_items,
			col_default, col_category, col_fields, col_display_name]:
		f.text_submitted.connect(func(_t): on_add_column.call())
	col_dialog.confirmed.connect(on_add_column)
	host.add_child(col_dialog)
	var fill_dialog := AcceptDialog.new(); fill_dialog.title = "Fill Column"
	fill_dialog.dialog_hide_on_ok = false
	fill_dialog.ok_button_text = "Fill All Rows"
	var fv := VBoxContainer.new(); fv.custom_minimum_size.x = EditorTheme._scaled(360)
	fill_dialog.add_child(fv)
	var fill_hint := Label.new(); fill_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fill_hint.custom_minimum_size.x = EditorTheme._scaled(344)
	fv.add_child(fill_hint)
	var fill_edit := LineEdit.new(); fill_edit.placeholder_text = "value for every row"
	fill_edit.clear_button_enabled = true
	fv.add_child(fill_edit)
	var fill_error: Label = error_label.call(); fill_error.custom_minimum_size.x = EditorTheme._scaled(344)
	fv.add_child(fill_error)
	fill_edit.text_submitted.connect(func(_t): on_fill_column.call())
	fill_dialog.confirmed.connect(on_fill_column)
	host.add_child(fill_dialog)
	# One ref-table picker serves Add/Edit Column and Change
	# Type; _ref_pick_target says which field the pick lands in
	# (each dialog sets it before popping the picker).
	var ref_dialog: FileDialog = dialog.call(["*.tres,*.res,*.datum ; Datum table (.tres/.res/.datum)"], func(p):
		var pick_target: LineEdit = get_ref_pick_target.call()
		var target := pick_target \
			if is_instance_valid(pick_target) else col_ref
		target.text = p
		target.grab_focus.call_deferred()
		if target == get_retype_ref.call():
			update_retype_preview.call())
	_sync_col_dialog(col_type, col_element, col_inner,
		col_rows, col_unique, col_unique_rows, col_dialog,
		type_hints, is_editing, type_needs_core,
		element_needs_core,
		func(): _sync_col_ok(col_dialog, col_name,
			col_edit_target, col_editing),
		func(): _sync_col_default_placeholder(col_type,
			col_options, col_default, col_fields),
		dialog_help)
	return [col_dialog, col_name, col_type, col_element,
		col_inner, col_fields, col_options, col_ref,
		col_default, col_required, col_advanced_btn,
		col_advanced_box, col_unique, col_unique_rows,
		col_min, col_max, col_max_length, col_pattern,
		col_min_items, col_max_items, col_category,
		col_display_name, col_error, fill_dialog,
		fill_hint, fill_edit, fill_error, ref_dialog,
		col_rows]

## More-options disclosure for Add/Edit Column: rules and
## presentation collapse so name/type/default/required lead.
static func _set_col_advanced(col_advanced_box: VBoxContainer,
		col_advanced_btn: Button, col_dialog: AcceptDialog,
		open: bool) -> void:
	if col_advanced_btn:
		col_advanced_btn.set_pressed_no_signal(open)
		col_advanced_btn.text = "More options ▾" if open \
			else "More options ▸"
	if col_advanced_box == null:
		return
	var box := col_advanced_box
	var old_tw: Tween = box.get_meta("datum_adv_tween") \
		if box.has_meta("datum_adv_tween") else null
	if old_tw and old_tw.is_valid():
		old_tw.kill()
	if col_dialog == null or not col_dialog.visible \
			or not box.is_inside_tree():
		# Building/opening: land in the final state, the
		# opener refits and centres.
		box.visible = open
		box.clip_contents = false
		EditorTheme._cap_height(box, -1.0)
		return
	# Visible toggle: tween the section's height cap so
	# the window grows/shrinks gradually around its
	# centre (the dialog chrome re-anchors each step)
	# instead of snapping a whole section taller with
	# the footer jumping. Children clip while travelling.
	var was_open := box.visible
	box.visible = true
	box.clip_contents = true
	var full := box.get_combined_minimum_size().y
	var from := box.size.y if was_open else 0.0
	var to := full if open else 0.0
	EditorTheme._cap_height(box, from)
	col_dialog.set_meta("datum_content_resize", true)
	col_dialog.reset_size()
	var tw := box.create_tween()
	tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(h: float):
			EditorTheme._cap_height(box, h)
			if col_dialog.visible:
				col_dialog.reset_size(),
		from, to, 0.18)
	box.set_meta("datum_adv_tween", tw)
	tw.finished.connect(func():
		if is_instance_valid(box):
			box.visible = open
			box.clip_contents = false
			EditorTheme._cap_height(box, -1.0)
		if is_instance_valid(col_dialog):
			col_dialog.remove_meta("datum_content_resize")
			if col_dialog.visible:
				col_dialog.reset_size())

static func _sync_col_ok(col_dialog: AcceptDialog,
		col_name: LineEdit, col_edit_target: String,
		col_editing: bool) -> void:
	EditorDialogs._sync_col_ok(col_dialog, col_name,
		col_edit_target, col_editing)

static func _sync_col_default_placeholder(
		col_type: OptionButton, col_options: LineEdit,
		col_default: LineEdit, col_fields: LineEdit) -> void:
	EditorDialogs._sync_col_default_placeholder(col_type,
		col_options, col_default, col_fields)

static func _sync_col_dialog(col_type: OptionButton,
		col_element: OptionButton, col_inner: OptionButton,
		col_rows: Dictionary, col_unique: CheckBox,
		col_unique_rows: CheckBox, col_dialog: AcceptDialog,
		type_hints: Dictionary, is_editing: bool,
		type_needs_core: Callable,
		element_needs_core: Callable,
		sync_col_ok: Callable,
		sync_col_default_placeholder: Callable,
		dialog_help: Callable) -> void:
	var type := col_type.get_item_text(col_type.selected)
	var elem := col_element.get_item_text(col_element.selected)
	var is_array: bool = type == "array"
	var nested: bool = is_array and elem == "array"
	var inner := col_inner.get_item_text(col_inner.selected) \
		if col_inner and col_inner.selected >= 0 else "string"
	# Constraints judge the scalar at the bottom: nested lists
	# constrain their inner elements; struct/curve/gradient
	# have no scalar constraint rows.
	var value_type: String = inner if nested \
		else elem if is_array else type
	if col_rows.has("inner"):
		col_rows.inner.visible = nested
	if col_rows.has("fields"):
		col_rows.fields.visible = type == "struct" \
			or (is_array and elem == "struct")
	col_rows.element.visible = is_array
	col_unique.visible = is_array
	# Unlike unique elements (array-only), unique across rows
	# applies to every type.
	if col_unique_rows: col_unique_rows.visible = true
	col_rows.options.visible = value_type == "enum"
	col_rows.ref.visible = value_type == "ref"
	col_rows.min.visible = value_type in ["int", "float"]
	col_rows.max.visible = value_type in ["int", "float"]
	col_rows.max_length.visible = value_type in ["string", "stringname"]
	col_rows.pattern.visible = value_type in ["string", "stringname"]
	col_rows.min_items.visible = is_array
	col_rows.max_items.visible = is_array
	col_type.tooltip_text = "Type does not change here — use Change type… in the column header menu (it converts every cell)" \
		if is_editing else "Column type: how cells are edited and validated"
	col_element.tooltip_text = "Element type does not change here — use Change type… in the column header menu (it converts every element)" \
		if is_editing else "Type of each element in the list"
	if col_inner:
		# Inner was the one disabled-in-edit picker with no
		# explanation; Type/Element already name Change type….
		col_inner.tooltip_text = "Inner type does not change here — use Change type… in the column header menu (it converts every inner element)" \
			if is_editing else "Type of each element inside the inner lists"
	sync_col_ok.call()
	var help_text := str(type_hints.get(type, ""))
	if nested:
		help_text += " Inner elements: " \
			+ str(type_hints.get(inner, ""))
	elif is_array:
		help_text += " Elements: " + str(type_hints.get(elem, ""))
	if type_needs_core.call(type) or (is_array and element_needs_core.call(elem)) \
			or (nested and element_needs_core.call(inner)):
		help_text += " ⚠ Not supported in this build yet."
	help_text += " Blank Default = type default."
	sync_col_default_placeholder.call()
	if is_editing:
		help_text += " Change type… is in the header menu."
	dialog_help.call(col_dialog, help_text)
	if col_dialog.visible:
		col_dialog.reset_size()  # rows shown/hidden per type

static func _open_col_dialog(insert_at: int,
		col_dialog: AcceptDialog, col_name: LineEdit,
		col_options: LineEdit, col_ref: LineEdit,
		col_min: LineEdit, col_max: LineEdit,
		col_max_length: LineEdit, col_pattern: LineEdit,
		col_min_items: LineEdit, col_max_items: LineEdit,
		col_required: CheckBox, col_unique: CheckBox,
		col_unique_rows: CheckBox, col_default: LineEdit,
		col_category: LineEdit, col_display_name: LineEdit,
		col_type: OptionButton, col_element: OptionButton,
		col_inner: OptionButton, col_fields: LineEdit,
		col_error: Label, inner_types: Array,
		locked_refuse: Callable, commit_focused: Callable,
		set_state: Callable, set_col_advanced: Callable,
		sync_col_dialog: Callable) -> void:
	if locked_refuse.call("adding a column"): return
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return
	# Edit-session state moves before the fields reset:
	# clearing the name fires the OK-button sync, which
	# reads the target/editing pair.
	set_state.call("", false, insert_at, "", null, [])
	col_dialog.title = "Insert Column" if insert_at >= 0 else "Add Column"
	col_dialog.ok_button_text = "Insert Column" if insert_at >= 0 else "Add Column"
	col_name.text = ""
	col_options.text = ""
	col_ref.text = ""
	for f in [col_min, col_max, col_max_length, col_pattern, col_min_items, col_max_items]:
		f.text = ""
	col_required.button_pressed = false
	col_unique.button_pressed = false
	col_unique_rows.button_pressed = false
	col_default.text = ""
	if col_category: col_category.text = ""
	if col_display_name: col_display_name.text = ""
	col_type.disabled = false
	col_element.disabled = false
	if col_inner: col_inner.disabled = false
	if col_fields: col_fields.text = ""
	col_type.select(0)
	col_element.select(0)
	if col_inner:
		col_inner.select(maxi(0, inner_types.find("int")))
	col_error.visible = false
	set_col_advanced.call(false)
	sync_col_dialog.call()
	col_dialog.reset_size()  # refit on open: retained size left dead space
	col_dialog.popup_centered()
	# Deferred like New Table: same-frame grabs in a
	# fresh native window can lose focus/selection.
	col_name.grab_focus.call_deferred()

## Edit an existing column's name/rules. Rules set at
## creation (or only via CSV/code) are editable here;
## delete + recreate would lose every value in the column.
static func _open_edit_col_dialog(cn: String,
		table: DatumTable, col_dialog: AcceptDialog,
		col_name: LineEdit, col_type: OptionButton,
		col_element: OptionButton, col_inner: OptionButton,
		col_fields: LineEdit, col_required: CheckBox,
		col_unique: CheckBox, col_unique_rows: CheckBox,
		col_options: LineEdit, col_ref: LineEdit,
		col_min: LineEdit, col_max: LineEdit,
		col_max_length: LineEdit, col_pattern: LineEdit,
		col_min_items: LineEdit, col_max_items: LineEdit,
		col_category: LineEdit, col_display_name: LineEdit,
		col_default: LineEdit, col_error: Label,
		types: Array, element_types: Array,
		inner_types: Array, locked_refuse: Callable,
		commit_focused: Callable, say: Callable,
		inner_type_of: Callable,
		struct_fields_text: Callable,
		is_composite: Callable, type_value_text: Callable,
		set_state: Callable, set_col_advanced: Callable,
		sync_col_dialog: Callable) -> void:
	if locked_refuse.call("editing a column"): return
	# Commit first: its refusal is the news, and a landed commit may be what
	# renames the column into place. False = the typed cell was refused;
	# acting now would use the old value and bury it.
	if commit_focused.call() == false:
		return
	var c := table.get_column(cn)
	if c.is_empty():
		say.call("⚠ No such column: " + cn)
		return
	var options_text := Helpers.options_edit_text(c)
	var options_orig = DatumTable._deep_copy(
		Array(c.get("options", []))) \
		if c.get("options", []) is Array else []
	var ref_text := str(c.get("ref_table", ""))
	var pattern_text := str(c.get("pattern", ""))
	var cur_default = c.get("default", DatumTable.default_for(
		str(c.get("type", "string")),
		c.get("options", []) if c.get("options", []) is Array else []))
	var default_text: String = JSON.stringify(cur_default) \
		if is_composite.call(c) else type_value_text.call(
		str(c.get("type", "string")), cur_default)
	var default_orig = DatumTable._deep_copy(cur_default) \
		if cur_default is Array or cur_default is Dictionary else cur_default
	set_state.call(cn, true, -1, [], options_text,
		options_orig, ref_text, ref_text, pattern_text,
		pattern_text, default_text, default_orig)
	col_dialog.title = "Edit Column — " + cn
	col_dialog.ok_button_text = "Save Column"
	col_name.text = cn
	col_type.select(maxi(0, types.find(str(c.get("type", "string")))))
	col_element.select(maxi(0, element_types.find(DatumTable.element_type_of(c))))
	if col_inner:
		col_inner.select(maxi(0,
			inner_types.find(inner_type_of.call(c))))
		# Inner type is part of the type: Change type… converts.
		col_inner.disabled = true
	if col_fields:
		col_fields.text = struct_fields_text.call(c)
	col_type.disabled = true
	col_element.disabled = true
	col_required.button_pressed = DatumTable._flag(c, "required")
	col_unique.button_pressed = DatumTable._flag(c, "unique")
	col_unique_rows.button_pressed = DatumTable._flag(c, "unique_rows")
	col_options.text = options_text
	col_ref.text = ref_text
	col_min.text = DatumTable.value_to_text(c["min"]) if c.has("min") else ""
	col_max.text = DatumTable.value_to_text(c["max"]) if c.has("max") else ""
	col_max_length.text = str(c["max_length"]) if c.has("max_length") else ""
	col_pattern.text = pattern_text
	col_min_items.text = str(c["min_items"]) if c.has("min_items") else ""
	col_max_items.text = str(c["max_items"]) if c.has("max_items") else ""
	if col_category:
		col_category.text = str(c.get("category", ""))
	if col_display_name:
		col_display_name.text = table.column_display_alias(cn)
	col_default.text = default_text
	col_error.visible = false
	# A column that already carries rules opens with them
	# visible — collapsing set values would hide state.
	set_col_advanced.call(DatumTable._flag(c, "unique")
		or DatumTable._flag(c, "unique_rows")
		or c.has("min") or c.has("max")
		or c.has("max_length") or c.has("pattern")
		or c.has("min_items") or c.has("max_items")
		or str(c.get("category", "")) != ""
		or table.column_display_alias(cn) != "")
	sync_col_dialog.call()
	col_dialog.reset_size()  # refit on open: retained size left dead space
	col_dialog.popup_centered()
	(func():
		if col_dialog.visible:
			col_name.grab_focus()
			col_name.select_all()).call_deferred()

static func _col_dialog_fail(col_error: Label,
		col_dialog: AcceptDialog, msg: String) -> void:
	col_error.text = "⚠ " + msg
	col_error.visible = true
	if col_dialog.visible: col_dialog.reset_size()

## Parse the constraint fields for the chosen type. Returns
## {ok, error, values: {key: value}} — absent key = no constraint.
static func _parse_col_constraints(
		col_type: OptionButton, col_element: OptionButton,
		col_inner: OptionButton, col_min: LineEdit,
		col_max: LineEdit, col_max_length: LineEdit,
		col_pattern: LineEdit, col_min_items: LineEdit,
		col_max_items: LineEdit, is_editing: bool,
		col_edit_pattern_text: String,
		col_edit_pattern_orig: String) -> Dictionary:
	var type := col_type.get_item_text(col_type.selected)
	var elem := col_element.get_item_text(col_element.selected)
	var inner := col_inner.get_item_text(col_inner.selected) \
		if col_inner and col_inner.selected >= 0 else "string"
	var value_type: String = inner if type == "array" \
		and elem == "array" else elem if type == "array" else type
	var values := {}
	if value_type in ["int", "float"]:
		for pair in [["min", col_min], ["max", col_max]]:
			var text: String = (pair[1] as LineEdit).text.strip_edges()
			if text == "": continue
			# int("9223372036854775808") wraps negative; float("1e999")
			# is inf. Both must be refused here, not stored as bounds.
			if text.is_valid_int():
				# Keep integer bounds as ints (float columns too):
				# bound checks compare int64-exactly, a double bound
				# past 2^53 would round before comparing.
				if not DatumTable._int_string_in_range(text):
					return {"ok": false, "error": "%s is out of 64-bit range: %s" % [pair[0], text]}
				values[pair[0]] = int(text)
			else:
				var bound := DatumTable._parse_float_text(text)
				if not bound.ok:
					return {"ok": false, "error": "%s must be a finite number: %s" % [pair[0], text]}
				values[pair[0]] = bound.value
		if values.has("min") and values.has("max") \
				and DatumTable._compare_numeric(values.min, values.max) > 0:
			return {"ok": false, "error": "Min is above max."}
	if value_type in ["string", "stringname"]:
		var ml := col_max_length.text.strip_edges()
		if ml != "":
			if not ml.is_valid_int() or not DatumTable._int_string_in_range(ml) or int(ml) < 0:
				return {"ok": false, "error": "Max length must be a non-negative whole number."}
			values["max_length"] = int(ml)
		var pat := col_pattern.text.strip_edges()
		if is_editing and col_pattern.text == col_edit_pattern_text:
			pat = col_edit_pattern_orig  # edge spaces are part of it
		if pat != "":
			var re := RegEx.new()
			if re.compile(pat, false) != OK:
				return {"ok": false, "error": "Pattern is not a valid regex: " + pat}
			values["pattern"] = pat
	if type == "array":
		for pair in [["min_items", col_min_items], ["max_items", col_max_items]]:
			var text: String = (pair[1] as LineEdit).text.strip_edges()
			if text == "": continue
			if not text.is_valid_int() or not DatumTable._int_string_in_range(text) or int(text) < 0:
				return {"ok": false, "error": "%s must be a non-negative whole number." % pair[0].replace("_", " ")}
			values[pair[0]] = int(text)
		if values.has("min_items") and values.has("max_items") \
				and int(values.min_items) > int(values.max_items):
			return {"ok": false, "error": "Min items is above max items."}
	return {"ok": true, "error": "", "values": values}
