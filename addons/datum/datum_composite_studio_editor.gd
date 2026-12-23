@tool
class_name DatumCompositeStudioEditor
extends VBoxContainer
## Simple Composite Studio panel: pick a base table, stack
## patch layers over it, browse the composite result with
## the source of every cell, edit overrides/tombstones in
## the selected layer, compare a layer against the stack
## below it, and bake the result to a table file.
##
## Deliberately plain native controls (no editor-only APIs,
## no baked palette), so the coordinator can drop it into
## the Datum main screen, a dock, or a dialog as-is:
##   var panel := DatumCompositeStudioEditor.new()
##   panel.set_definition(definition)
##   panel.definition_changed.connect(...)
##   panel.baked.connect(...)
## All logic lives in DatumCompositeStudio; this file only
## shows it. Cell tooltips and the status line name the
## layer each value came from.

signal definition_changed
signal baked(path: String)

var _studio: DatumCompositeStudio
var _base_edit: LineEdit
var _layers_list: ItemList
var _patch_path_edit: LineEdit
var _grid: Tree
var _status: Label
var _legend: Label
var _selection_label: Label
var _value_edit: LineEdit
var _bake_path_edit: LineEdit
var _selected_row := ""
var _selected_column := ""
var _view: Dictionary = {}


func _init() -> void:
	_studio = DatumCompositeStudio.new()
	_build()


func get_studio() -> DatumCompositeStudio:
	return _studio


func set_definition(
		definition: DatumCompositeDefinition) -> void:
	_studio.set_definition(definition)
	_selected_row = ""
	_selected_column = ""
	refresh()


func get_definition() -> DatumCompositeDefinition:
	return _studio.definition


## Visible composite rows currently in the grid.
func grid_row_count() -> int:
	if not _grid or not _grid.get_root():
		return 0
	return _grid.get_root().get_child_count()


func refresh() -> void:
	if not _grid:
		return
	var definition := _studio.definition
	if _base_edit.text != definition.base_path:
		_base_edit.text = definition.base_path
	var keep_layer := _selected_layer()
	_layers_list.clear()
	for report in _studio.layer_reports():
		var label := "%d  %s" % [int(report.index),
			str(report.name)]
		if str(report.path) != "":
			label += "  —  " + str(report.path)
		else:
			label += "  —  inline"
		if not bool(report.enabled):
			label += "  (disabled)"
		elif str(report.error) != "":
			label += "  (missing)"
		_layers_list.add_item(label)
	if _layers_list.item_count > 0:
		_layers_list.select(clampi(keep_layer, 0,
			_layers_list.item_count - 1))
	_view = _studio.resolve()
	_grid.clear()
	var columns: Array = ["id"] + (_view.columns as Array) \
		if bool(_view.ok) else ["id"]
	_grid.columns = maxi(columns.size(), 1)
	for i in columns.size():
		_grid.set_column_title(i, str(columns[i]))
		_grid.set_column_expand(i, true)
	var root := _grid.create_item()
	if bool(_view.ok):
		for row in _view.rows:
			var item := _grid.create_item(root)
			item.set_text(0, str(row.id))
			item.set_metadata(0, {"row": row.id, "column": "id"})
			for i in (_view.columns as Array).size():
				var col_name := str(_view.columns[i])
				var value = (row.values as Dictionary).get(
					col_name, null)
				item.set_text(i + 1, _cell_text(value))
				var source: Dictionary = \
					(row.sources as Dictionary).get(col_name, {})
				item.set_tooltip_text(i + 1,
					_source_text(col_name, source))
				item.set_metadata(i + 1,
					{"row": row.id, "column": col_name,
						"source": source})
		var counts: Dictionary = _view.source_counts
		var parts: Array = []
		for kind in ["base", "patch", "inline", "default",
				"tombstone"]:
			if int(counts.get(kind, 0)) > 0:
				parts.append("%s %d" % [kind,
					int(counts[kind])])
		_legend.text = "%d rows · cells by source: %s" % [
			(_view.rows as Array).size(), ", ".join(parts)]
		if not (_view.tombstoned as Array).is_empty():
			var names: Array = []
			for stone in _view.tombstoned:
				names.append(str(stone.id))
			_legend.text += " · tombstoned: " + ", ".join(names)
		_set_status("Select a cell to see where its value "
			+ "came from. Edits apply to the selected layer.")
	else:
		_legend.text = "Composite does not resolve."
		_set_status(str(_view.error))
	_update_selection_label()


func _build() -> void:
	add_theme_constant_override("separation", 6)
	var base_row := HBoxContainer.new()
	base_row.add_child(_label("Base:"))
	_base_edit = LineEdit.new()
	_base_edit.placeholder_text = "res://data/weapons.tres"
	_base_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_base_edit.text_submitted.connect(_on_base_submitted)
	base_row.add_child(_base_edit)
	base_row.add_child(_button("Refresh", refresh))
	add_child(base_row)

	var layers_row := HBoxContainer.new()
	_layers_list = ItemList.new()
	_layers_list.custom_minimum_size = Vector2(0, 96)
	_layers_list.size_flags_horizontal = \
		Control.SIZE_EXPAND_FILL
	layers_row.add_child(_layers_list)
	var layer_buttons := VBoxContainer.new()
	layer_buttons.add_child(_button("Add inline layer",
		_on_add_inline))
	layer_buttons.add_child(_button("Remove layer",
		_on_remove_layer))
	layer_buttons.add_child(_button("Move up",
		func() -> void: _on_move_layer(-1)))
	layer_buttons.add_child(_button("Move down",
		func() -> void: _on_move_layer(1)))
	layer_buttons.add_child(_button("Enable / disable",
		_on_toggle_layer))
	layers_row.add_child(layer_buttons)
	add_child(layers_row)

	var patch_row := HBoxContainer.new()
	_patch_path_edit = LineEdit.new()
	_patch_path_edit.placeholder_text = \
		"res://data/weapons_patch.tres"
	_patch_path_edit.size_flags_horizontal = \
		Control.SIZE_EXPAND_FILL
	_patch_path_edit.text_submitted.connect(
		func(_text: String) -> void: _on_add_patch())
	patch_row.add_child(_patch_path_edit)
	patch_row.add_child(_button("Add patch layer",
		_on_add_patch))
	add_child(patch_row)

	_grid = Tree.new()
	_grid.hide_root = true
	_grid.column_titles_visible = true
	_grid.custom_minimum_size = Vector2(0, 220)
	_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_grid.item_selected.connect(_on_grid_selected)
	_grid.item_mouse_selected.connect(
		func(_pos: Vector2, _button: int) -> void:
			_on_grid_selected())
	add_child(_grid)

	_legend = _label("")
	add_child(_legend)
	_selection_label = _label("No cell selected.")
	add_child(_selection_label)

	var edit_row := HBoxContainer.new()
	_value_edit = LineEdit.new()
	_value_edit.placeholder_text = "New value (JSON or text)"
	_value_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit_row.add_child(_value_edit)
	edit_row.add_child(_button("Set override",
		_on_set_override))
	edit_row.add_child(_button("Edit patch file",
		_on_edit_patch_file))
	edit_row.add_child(_button("Remove override",
		_on_remove_override))
	add_child(edit_row)

	var row_row := HBoxContainer.new()
	row_row.add_child(_button("Tombstone row",
		_on_tombstone_row))
	row_row.add_child(_button("Untombstone row",
		_on_untombstone_row))
	row_row.add_child(_button("Tombstone cell",
		_on_tombstone_cell))
	row_row.add_child(_button("Layer delta",
		_on_layer_delta))
	add_child(row_row)

	var bake_row := HBoxContainer.new()
	_bake_path_edit = LineEdit.new()
	_bake_path_edit.placeholder_text = \
		"res://data/weapons_baked.tres (or .datum)"
	_bake_path_edit.size_flags_horizontal = \
		Control.SIZE_EXPAND_FILL
	bake_row.add_child(_bake_path_edit)
	bake_row.add_child(_button("Bake", _on_bake))
	add_child(bake_row)

	_status = _label("")
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)


func _label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	return label


func _button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	return button


func _set_status(text: String) -> void:
	if _status:
		_status.text = text


func _selected_layer() -> int:
	if not _layers_list:
		return 0
	var selected := _layers_list.get_selected_items()
	return int(selected[0]) if not selected.is_empty() else 0


func _patch_layer_or_warn() -> int:
	var index := _selected_layer()
	if index < 1:
		_set_status("Select a patch layer first — the base "
			+ "is edited in the normal table editor.")
		return -1
	return index


func _cell_or_warn() -> bool:
	if _selected_row == "" or _selected_column == "" \
			or _selected_column == "id":
		_set_status("Select a data cell in the grid first.")
		return false
	return true


func _on_base_submitted(text: String) -> void:
	_studio.definition.base_path = text.strip_edges()
	_studio.definition.emit_changed()
	definition_changed.emit()
	refresh()


func _on_add_patch() -> void:
	var path := _patch_path_edit.text.strip_edges()
	if path.is_empty():
		_set_status("Type a patch table path first.")
		return
	_studio.add_patch_layer(path)
	_patch_path_edit.text = ""
	definition_changed.emit()
	refresh()
	_layers_list.select(_layers_list.item_count - 1)


func _on_add_inline() -> void:
	_studio.add_inline_layer()
	definition_changed.emit()
	refresh()
	_layers_list.select(_layers_list.item_count - 1)


func _on_remove_layer() -> void:
	var index := _patch_layer_or_warn()
	if index < 0:
		return
	var err := _studio.remove_layer(index)
	if err != "":
		_set_status(err)
		return
	definition_changed.emit()
	refresh()


func _on_move_layer(delta: int) -> void:
	var index := _patch_layer_or_warn()
	if index < 0:
		return
	var err := _studio.move_layer_to(index, index + delta)
	if err != "":
		_set_status(err)
		return
	definition_changed.emit()
	refresh()
	_layers_list.select(index + delta)


func _on_toggle_layer() -> void:
	var index := _patch_layer_or_warn()
	if index < 0:
		return
	var layer := _studio.definition.layer_at(index)
	_studio.set_layer_enabled(index, not bool(layer.enabled))
	definition_changed.emit()
	refresh()
	_layers_list.select(index)


func _on_grid_selected() -> void:
	var item := _grid.get_selected()
	if not item:
		return
	var column := _grid.get_selected_column()
	var meta = item.get_metadata(maxi(column, 0))
	if meta is Dictionary:
		_selected_row = str(meta.get("row", ""))
		_selected_column = str(meta.get("column", ""))
		if meta.get("source") is Dictionary:
			_set_status(_source_text(_selected_column,
				meta.source))
	_update_selection_label()


func _update_selection_label() -> void:
	if not _selection_label:
		return
	if _selected_row == "":
		_selection_label.text = "No cell selected."
	else:
		_selection_label.text = "Selected: %s / %s" % [
			_selected_row, _selected_column]


func _on_set_override() -> void:
	var index := _patch_layer_or_warn()
	if index < 0 or not _cell_or_warn():
		return
	var result := _studio.set_override(index, _selected_row,
		_selected_column, _parse_value(_value_edit.text))
	if not bool(result.ok):
		_set_status(str(result.error))
		return
	definition_changed.emit()
	refresh()
	_set_status("Override set in layer %d: %s / %s = %s" % [
		index, _selected_row, _selected_column,
		_cell_text(result.value)])


func _on_edit_patch_file() -> void:
	var index := _patch_layer_or_warn()
	if index < 0 or not _cell_or_warn():
		return
	var result := _studio.edit_patch_table_cell(index,
		_selected_row, _selected_column,
		_parse_value(_value_edit.text))
	if not bool(result.ok):
		_set_status(str(result.error))
		return
	refresh()
	_set_status("Patch table edited and saved: %s / %s" % [
		_selected_row, _selected_column])


func _on_remove_override() -> void:
	var index := _patch_layer_or_warn()
	if index < 0 or not _cell_or_warn():
		return
	var result := _studio.remove_override(index,
		_selected_row, _selected_column)
	if not bool(result.ok):
		_set_status(str(result.error))
		return
	definition_changed.emit()
	refresh()
	_set_status("Override removed from %s." \
		% str(result.removed_from) if bool(result.removed)
		else "Layer %d holds no override for %s / %s." % [
			index, _selected_row, _selected_column])


func _on_tombstone_row() -> void:
	var index := _patch_layer_or_warn()
	if index < 0 or _selected_row == "":
		if _selected_row == "":
			_set_status("Select a row in the grid first.")
		return
	var result := _studio.tombstone_row(index, _selected_row)
	if not bool(result.ok):
		_set_status(str(result.error))
		return
	definition_changed.emit()
	refresh()
	_set_status("Row %s tombstoned in layer %d." % [
		_selected_row, index])


func _on_untombstone_row() -> void:
	var index := _patch_layer_or_warn()
	if index < 0:
		return
	# The grid hides tombstoned rows, so untombstone takes
	# the typed value as the row id when nothing is selected.
	var row_id := _selected_row
	if row_id == "" or not _studio.is_tombstoned(row_id):
		row_id = _value_edit.text.strip_edges()
	if row_id == "":
		_set_status("Type the tombstoned row id in the value "
			+ "box, then untombstone.")
		return
	var result := _studio.untombstone_row(index, row_id)
	definition_changed.emit()
	refresh()
	_set_status("Row %s restored." % row_id
		if bool(result.removed)
		else "Layer %d holds no tombstone for %s." % [
			index, row_id])


func _on_tombstone_cell() -> void:
	var index := _patch_layer_or_warn()
	if index < 0 or not _cell_or_warn():
		return
	var result := _studio.tombstone_cell(index, _selected_row,
		_selected_column)
	if not bool(result.ok):
		_set_status(str(result.error))
		return
	definition_changed.emit()
	refresh()
	_set_status("Cell %s / %s tombstoned in layer %d; it "
		% [_selected_row, _selected_column, index]
		+ "reads as its default now.")


func _on_layer_delta() -> void:
	var index := _patch_layer_or_warn()
	if index < 0:
		return
	var result := _studio.layer_delta(index)
	if not bool(result.ok):
		_set_status(str(result.error))
		return
	var diff: Dictionary = result.diff
	var summary: Dictionary = diff.summary
	_set_status("Layer %d delta: +%d rows, -%d rows, "
		% [index, int(summary.added_rows),
			int(summary.removed_rows)]
		+ "%d changed rows (%d cells), +%d columns, "
		% [int(summary.changed_rows),
			int(summary.changed_cells),
			int(summary.added_columns)]
		+ "%d retyped columns."
		% int(summary.retyped_columns))


func _on_bake() -> void:
	var path := _bake_path_edit.text.strip_edges()
	if path.is_empty():
		_set_status("Type a bake path (.tres/.res/.datum) first.")
		return
	var result := _studio.bake_to_file(path)
	if not bool(result.ok):
		_set_status(str(result.error))
		return
	var report: Dictionary = result.report
	_set_status("Baked %d rows x %d columns to %s." % [
		int(report.row_count), int(report.column_count),
		str(result.path)])
	baked.emit(str(result.path))


## JSON when the text parses as JSON (numbers, bools,
## arrays, objects, quoted strings), else the raw text —
## the studio coerces against the column type either way.
static func _parse_value(text: String) -> Variant:
	var trimmed := text.strip_edges()
	if trimmed == "":
		return ""
	var parsed = JSON.parse_string(trimmed)
	if parsed != null or trimmed == "null":
		return parsed
	return text


static func _cell_text(value: Variant) -> String:
	if value == null:
		return ""
	var text := str(value)
	return text if text.length() <= 48 \
		else text.substr(0, 47) + "…"


static func _source_text(col_name: String,
		source: Dictionary) -> String:
	if source.is_empty():
		return col_name
	var kind := str(source.get("kind", ""))
	var layer := "layer %d (%s)" % [
		int(source.get("layer_index", -1)),
		str(source.get("layer_name", ""))]
	match kind:
		"base":
			return "%s: from the base table (%s)." % [
				col_name, layer]
		"patch":
			return "%s: stored in the patch table of %s." % [
				col_name, layer]
		"inline":
			return "%s: inline override in %s." % [
				col_name, layer]
		"default":
			return "%s: nobody stores it; default from %s." % [
				col_name, layer]
		"tombstone":
			return "%s: masked by a cell tombstone in %s; " \
				% [col_name, layer] + "reads as its default."
	return "%s: %s (%s)." % [col_name, kind, layer]
