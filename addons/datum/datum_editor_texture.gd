@tool
extends RefCounted
## Texture/icon dropdown grid: building the searchable
## Pick Texture dialog, opening it on a cell, rebuilding
## its tiles for the search text, tile selection and
## keyboard movement, committing the pick through the
## cell's own on_set, and handing the same target to the
## file dialog from Browse files….
## Static — the editor state a helper reads (dialog
## controls, the armed target/on_set, the scanned paths,
## shown tiles and selection) and the editor actions it
## calls back into are passed explicitly by datum_editor.gd's
## same-name wrappers; state that moves (the built
## controls, the opened target and scan, the shown tiles,
## the selection) returns to the wrapper to store, and
## the clear / Browse hand-off state moves through the
## wrapper callbacks at the same point it moved inline.
## Native editor theme only — plain controls, the muted
## label and button builders are the caller's, and tile
## thumbnails fall back to the host's editor-theme icon.

const EditorText := preload("datum_editor_text.gd")
const EditorDialogs := preload("datum_editor_dialogs.gd")
const EditorTheme := preload("datum_editor_theme.gd")
const EditorDialogChrome := preload("datum_editor_dialog_chrome.gd")

## Same values as the host consts TEX_GRID_COLUMNS /
## TEX_GRID_MAX_TILES (kept there for existing access;
## keep the two in step).
const TEX_GRID_COLUMNS := 6
const TEX_GRID_MAX_TILES := 240

static func _build_texture_grid_dialog(host: Control,
		muted_label: Callable, btn: Callable,
		apply_texture_grid_selection: Callable,
		sync_texture_grid: Callable,
		texture_grid_search_key: Callable,
		texture_grid_browse: Callable) -> Array:
	var tex_grid_dialog: AcceptDialog
	var tex_grid_search: LineEdit
	var tex_grid_scroll: ScrollContainer
	var tex_grid_grid: GridContainer
	var tex_grid_hint: Label
	var tex_grid_browse_btn: Button
	tex_grid_dialog = AcceptDialog.new()
	tex_grid_dialog.title = "Pick Texture"
	tex_grid_dialog.ok_button_text = "Use Selected"
	var tex_cancel := tex_grid_dialog.add_cancel_button("Cancel")
	tex_cancel.custom_minimum_size.x = EditorTheme._scaled(96.0)
	# Apply decides when to close (a locked/no-match refusal
	# keeps the grid up with the reason in its hint/status).
	tex_grid_dialog.dialog_hide_on_ok = false
	tex_grid_dialog.confirmed.connect(
		func(): apply_texture_grid_selection.call())
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation",
		EditorTheme._scaled_int(6.0))
	tex_grid_dialog.add_child(v)
	tex_grid_search = LineEdit.new()
	tex_grid_search.placeholder_text = \
		"Search project textures… (name or folder)"
	tex_grid_search.clear_button_enabled = true
	tex_grid_search.custom_minimum_size = \
		Vector2(EditorTheme._scaled(620.0),
		EditorTheme._scaled(30.0))
	tex_grid_search.tooltip_text = \
		"Filters the grid by file name and folder (every word must match). Up/Down choose, Enter uses the selected texture, Esc clears the search (again cancels)."
	tex_grid_search.text_changed.connect(
		func(_t): sync_texture_grid.call())
	tex_grid_search.gui_input.connect(texture_grid_search_key)
	v.add_child(tex_grid_search)
	tex_grid_scroll = ScrollContainer.new()
	tex_grid_scroll.custom_minimum_size = \
		Vector2(EditorTheme._scaled(620.0),
		EditorTheme._scaled(380.0))
	tex_grid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tex_grid_scroll.horizontal_scroll_mode = \
		ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(tex_grid_scroll)
	tex_grid_grid = GridContainer.new()
	tex_grid_grid.columns = TEX_GRID_COLUMNS
	tex_grid_grid.add_theme_constant_override("h_separation",
		EditorTheme._scaled_int(6.0))
	tex_grid_grid.add_theme_constant_override("v_separation",
		EditorTheme._scaled_int(6.0))
	tex_grid_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tex_grid_scroll.add_child(tex_grid_grid)
	tex_grid_hint = muted_label.call("", 11)
	v.add_child(tex_grid_hint)
	var footer := HBoxContainer.new()
	v.add_child(footer)
	tex_grid_browse_btn = btn.call("Browse files…",
		texture_grid_browse,
		"Open the file picker instead — reaches .tres/.res textures and anything the grid scan capped out")
	footer.add_child(tex_grid_browse_btn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)
	footer.add_child(muted_label.call(
		"Click a tile to use it · Enter uses selected · Esc clears / cancels",
		11))
	host.add_child(tex_grid_dialog)
	return [tex_grid_dialog, tex_grid_search,
		tex_grid_scroll, tex_grid_grid, tex_grid_hint,
		tex_grid_browse_btn]

## Focus column to land back on after a resource pick: the
## focused cell when it is this row's (nested struct/array
## editors share their column's focus), else the named column.
static func _resource_focus_col(has_focused_row: bool,
		focused_rid: String, focused_col: int,
		focus_col_for: Callable, rid: String,
		cn: String) -> int:
	if has_focused_row and focused_rid == rid \
			and focused_col >= 1:
		return focused_col
	return int(focus_col_for.call(cn))

static func _open_texture_grid(table: DatumTable,
		tex_grid_dialog: AcceptDialog,
		tex_grid_search: LineEdit, locked_refuse: Callable,
		say: Callable, commit_focused: Callable,
		resource_focus_col: Callable, rid: String,
		cn: String, elem_index: int, in_panel: bool,
		current: String, on_set: Callable) -> Array:
	if bool(locked_refuse.call(
			"picking a texture for %s.%s" % [rid, cn])):
		return []
	# Commit first: its refusal is the news, and a landed commit may be what
	# renames the row into place. False = the typed cell was refused; acting
	# now would use the old value and bury it.
	if commit_focused.call() == false:
		return []
	if not table or not table.has_row(rid):
		say.call("⚠ Row '%s' no longer exists — texture grid not opened." % rid)
		return []
	var target := [rid, cn, elem_index, in_panel,
		int(resource_focus_col.call(rid, cn))]
	var scan := EditorText._scan_project_textures()
	var scan_note := \
		" (scan capped — Browse files… reaches the rest)" \
		if bool(scan.truncated) else ""
	tex_grid_dialog.title = "Pick Texture — %s.%s" % [rid, cn]
	tex_grid_search.text = ""
	tex_grid_search.caret_column = 0
	return [target, on_set, current, current, true,
		scan.paths, scan_note]

static func _scroll_texture_grid_to_selected(
		tex_grid_scroll: ScrollContainer, tiles: Array,
		shown: Array, selected: String,
		has_selection: bool) -> void:
	var at := EditorDialogs._texture_grid_selected_index(
		shown, selected, has_selection)
	if at >= 0 and at < tiles.size() \
			and is_instance_valid(tiles[at]):
		tex_grid_scroll.ensure_control_visible(tiles[at])

## Rebuild the tiles for the current search text. The (none)
## tile leads while unfiltered (and answers to "none"/"clear"),
## so clearing is a pick like any other, one Undo included.
static func _sync_texture_grid(
		tex_grid_dialog: AcceptDialog,
		tex_grid_search: LineEdit,
		tex_grid_grid: GridContainer, tex_grid_hint: Label,
		paths: Array, current: String, scan_note: String,
		muted_label: Callable,
		texture_grid_tile: Callable) -> Array:
	if not tex_grid_grid:
		return []
	for child in tex_grid_grid.get_children():
		tex_grid_grid.remove_child(child)
		child.queue_free()
	var query := tex_grid_search.text.strip_edges()
	var filtered := EditorDialogs._texture_grid_filter(
		paths, query)
	var shown: Array = []
	if query == "" or query.to_lower() in ["none", "(none)",
			"clear"]:
		shown.append("")
	var room := TEX_GRID_MAX_TILES - shown.size()
	shown.append_array(filtered.slice(0, room))
	var tiles: Array = []
	for p in shown:
		var tile: Button = texture_grid_tile.call(str(p))
		tex_grid_grid.add_child(tile)
		tiles.append(tile)
	if filtered.is_empty() and query != "" \
			and shown.size() <= 1:
		var shown_q := query if query.length() <= 80 \
			else query.left(79) + "…"
		var none_found := muted_label.call(
			"No project texture matches '%s' — clear the search or Browse files…" % shown_q)
		none_found.custom_minimum_size.x = EditorTheme._scaled(400.0)
		tex_grid_grid.add_child(none_found)
	var shown_textures := shown.size() \
		- (1 if shown.has("") else 0)
	var capped := ""
	if filtered.size() > shown_textures:
		capped = " · showing first %d, search to narrow" \
			% shown_textures
	tex_grid_hint.text = "%d %s in project%s%s · %s" % [
		paths.size(),
		"texture" if paths.size() == 1 else "textures",
		scan_note, capped,
		"current: " + current \
			if current != "" else "current: (none)"]
	tex_grid_dialog.get_ok_button().disabled = \
		shown.is_empty()
	return [shown, tiles]

## One tile: thumbnail over file name over folder (duplicate
## names in different folders stay tellable apart; the full
## path is the tooltip). Plain Button + labels, so the derived
## theme owns every color; the selected tile wears the theme's
## pressed state. A texture that cannot load yet (unimported)
## shows the editor's image icon and stays pickable — the
## core validates the path, not the preview.
static func _texture_grid_tile(host: Control,
		muted_label: Callable,
		pick_texture_grid_tile: Callable,
		select_texture_grid: Callable, selected: String,
		has_selection: bool, p: String) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.custom_minimum_size = Vector2(
		EditorTheme._scaled(96.0), EditorTheme._scaled(92.0))
	b.tooltip_text = p if p != "" else \
		"Clear this texture (one Undo restores it)"
	b.set_meta("datum_texture_tile", p)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = EditorTheme._scaled(4.0)
	v.offset_top = EditorTheme._scaled(4.0)
	v.offset_right = -EditorTheme._scaled(4.0)
	v.offset_bottom = -EditorTheme._scaled(4.0)
	v.add_theme_constant_override("separation", EditorTheme._scaled_int(2.0))
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	var thumb := TextureRect.new()
	thumb.custom_minimum_size = Vector2(EditorTheme._scaled(52.0),
		EditorTheme._scaled(52.0))
	thumb.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if p != "" and ResourceLoader.exists(p, "Texture2D"):
		thumb.texture = load(p) as Texture2D
	if thumb.texture == null:
		if host.has_theme_icon("ImageTexture", "EditorIcons"):
			thumb.texture = host.get_theme_icon("ImageTexture",
				"EditorIcons")
		thumb.modulate.a = 0.45
	thumb.set_meta("datum_texture_tile_thumb", p)
	v.add_child(thumb)
	var name_label := Label.new()
	name_label.text = p.get_file() if p != "" else "(none)"
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.text_overrun_behavior = \
		TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.add_theme_font_size_override("font_size",
		EditorTheme._scaled_int(11.0))
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(name_label)
	var folder := muted_label.call(
		p.get_base_dir().trim_prefix("res://") \
			if p != "" else "clear the cell", 10)
	if folder.text == "":
		folder.text = "res://"
	folder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	folder.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	folder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(folder)
	b.set_pressed_no_signal(
		EditorDialogs._texture_grid_is_selected(
			selected, has_selection, p))
	# Click uses the tile at once (dropdown behaviour); keyboard
	# focus landing on a tile only selects it, Enter/Space then
	# presses it like any button.
	b.pressed.connect(
		func(): pick_texture_grid_tile.call(p))
	b.focus_entered.connect(
		func(): select_texture_grid.call(p))
	return b

static func _select_texture_grid(tiles: Array,
		shown: Array, p: String) -> String:
	for i in tiles.size():
		if is_instance_valid(tiles[i]):
			(tiles[i] as Button).set_pressed_no_signal(
				EditorDialogs._texture_grid_is_selected(
					p, true, str(shown[i])))
	return p

## Move the selection from the search box (focus stays there,
## typing keeps filtering): Up/Down a grid row, PgUp/PgDn a
## page of rows, clamped at the ends.
static func _move_texture_grid_selection(
		tex_grid_scroll: ScrollContainer, tiles: Array,
		shown: Array, selected: String,
		has_selection: bool, select_texture_grid: Callable,
		delta: int) -> void:
	if shown.is_empty():
		return
	var at := EditorDialogs._texture_grid_selected_index(
		shown, selected, has_selection)
	if at < 0:
		at = 0 if delta > 0 else shown.size() - 1
	else:
		at = clampi(at + delta, 0, shown.size() - 1)
	select_texture_grid.call(str(shown[at]))
	if at < tiles.size() \
			and is_instance_valid(tiles[at]):
		tex_grid_scroll.ensure_control_visible(
			tiles[at])

static func _texture_grid_search_key(
		tex_grid_search: LineEdit,
		apply_texture_grid_selection: Callable,
		close_texture_grid: Callable,
		move_texture_grid_selection: Callable,
		event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed):
		return
	if event.keycode in [KEY_ENTER, KEY_KP_ENTER] \
			and not event.ctrl_pressed and not event.alt_pressed \
			and not event.shift_pressed \
			and not event.meta_pressed:
		if not event.echo:
			tex_grid_search.accept_event()
			apply_texture_grid_selection.call()
	elif event.keycode == KEY_ESCAPE and not event.echo \
			and not event.ctrl_pressed and not event.alt_pressed \
			and not event.shift_pressed \
			and not event.meta_pressed:
		tex_grid_search.accept_event()
		if tex_grid_search.text != "":
			# Esc peels one layer, like every other search
			# box in the addon: clear the filter first, a
			# second Esc cancels back to the cell. Closing
			# outright threw the typed query (and the pick
			# context) away on the key users press to undo
			# a too-narrow search.
			tex_grid_search.text = ""
			tex_grid_search.text_changed.emit("")
		else:
			close_texture_grid.call()
	elif event.keycode == KEY_DOWN \
			and not event.ctrl_pressed and not event.alt_pressed \
			and not event.shift_pressed \
			and not event.meta_pressed:
		tex_grid_search.accept_event()
		move_texture_grid_selection.call(TEX_GRID_COLUMNS)
	elif event.keycode == KEY_UP \
			and not event.ctrl_pressed and not event.alt_pressed \
			and not event.shift_pressed \
			and not event.meta_pressed:
		tex_grid_search.accept_event()
		move_texture_grid_selection.call(-TEX_GRID_COLUMNS)
	elif event.keycode == KEY_PAGEDOWN \
			and not event.ctrl_pressed and not event.alt_pressed \
			and not event.shift_pressed \
			and not event.meta_pressed:
		tex_grid_search.accept_event()
		move_texture_grid_selection.call(TEX_GRID_COLUMNS * 4)
	elif event.keycode == KEY_PAGEUP \
			and not event.ctrl_pressed and not event.alt_pressed \
			and not event.shift_pressed \
			and not event.meta_pressed:
		tex_grid_search.accept_event()
		move_texture_grid_selection.call(-TEX_GRID_COLUMNS * 4)

## Close like Esc / the window button: emit canceled so the
## shared handler lands focus back on the edited cell.
static func _close_texture_grid(
		tex_grid_dialog: AcceptDialog) -> void:
	if tex_grid_dialog and tex_grid_dialog.visible:
		# canceled drives the animated close (chrome).
		tex_grid_dialog.canceled.emit()

static func _pick_texture_grid_tile(
		select_texture_grid: Callable,
		apply_texture_grid_selection: Callable,
		p: String) -> void:
	select_texture_grid.call(p)
	apply_texture_grid_selection.call()

## Commit the selection through the cell's own on_set: plain
## cell, array element and struct field all validate and Undo
## as one step, exactly like a file-dialog pick. While a search
## is typed and the selection is filtered out, Enter uses the
## first match instead of the hidden current value.
static func _apply_texture_grid_selection(
		tex_grid_dialog: AcceptDialog,
		tex_grid_hint: Label, target: Array,
		on_set: Callable, selected: String,
		has_selection: bool, shown: Array,
		locked_refuse: Callable, clear_state: Callable,
		apply_resource_pick: Callable,
		query: String = "") -> bool:
	if not tex_grid_dialog or not tex_grid_dialog.visible \
			or target.size() < 5 \
			or not on_set.is_valid():
		return false
	var rid := str(target[0])
	var cn := str(target[1])
	if bool(locked_refuse.call(
			"picking a texture for %s.%s" % [rid, cn])):
		EditorDialogChrome._animate_dialog_out(tex_grid_dialog)
		clear_state.call(false)
		return false
	var p := selected
	if EditorDialogs._texture_grid_selected_index(
			shown, selected, has_selection) < 0:
		p = ""
		var found := false
		var q := query.strip_edges().to_lower()
		if shown.has("") and (shown.size() == 1
				or q in ["none", "(none)", "clear"]):
			# The (none) tile is the only match, or the
			# search explicitly asked to clear: Enter uses
			# it instead of refusing / picking a texture
			# whose path merely contains "clear".
			found = true
		else:
			for shown_p in shown:
				if str(shown_p) != "":
					p = str(shown_p)
					found = true
					break
		if not found:
			tex_grid_hint.text = \
				"Nothing to use — no texture matches the search. Clear it or Browse files…"
			return false
	var picked_target := target.duplicate()
	var picked_on_set := on_set
	clear_state.call(true)
	EditorDialogChrome._animate_dialog_out(tex_grid_dialog)
	apply_resource_pick.call(p, picked_on_set,
		picked_target)
	return true

## Browse files…: hand the same target to the file dialog
## (.tres/.res textures, capped-out folders). Hiding first —
## exclusive windows cannot stack — and the pick still routes
## through the cell's on_set.
static func _texture_grid_browse(
		tex_grid_dialog: AcceptDialog,
		res_dialog: FileDialog, target: Array,
		on_set: Callable, locked_refuse: Callable,
		store_res: Callable,
		after_dialog_hidden: Callable = Callable()) -> void:
	if target.size() < 5 \
			or not on_set.is_valid():
		return
	if bool(locked_refuse.call(
			"picking a texture for %s.%s" % [
			str(target[0]), str(target[1])])):
		return
	store_res.call(on_set, target.duplicate(),
		[target[0], target[1], target[2], target[3]])
	EditorDialogChrome._animate_dialog_out(tex_grid_dialog)
	res_dialog.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp,*.svg,*.bmp,*.tga,*.dds,*.ktx,*.res,*.tres ; Texture"])
	# The grid fades out over 0.20s while still the parent
	# window's exclusive child; one deferred frame landed
	# inside that fade, Godot refused the file dialog's
	# exclusivity (ERROR) and it opened non-modal. Wait
	# for the hide, like every other dialog hand-off.
	if after_dialog_hidden.is_valid():
		after_dialog_hidden.call(tex_grid_dialog,
			func(): res_dialog.popup_centered_ratio(0.6))
	else:
		res_dialog.popup_centered_ratio.call_deferred(0.6)
