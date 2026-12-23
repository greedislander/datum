@tool
extends RefCounted
## Scalar cell editors and counterpart sync: the one
## control factory plain cells and array elements share
## (bool, enum, color, ref, texture/scene/resource and
## text/numeric LineEdits, each committing through the
## caller's on_set), plus the in-place value sync that
## keeps the grid cell and the Row Editor editor for the
## same row showing the same value after a no-refresh
## edit. Static — the editor state these read or write
## (table, ref cache, resource-pick routing, focus and
## nav flags) and the editor helpers they call back into
## (scaling, constraint hints, texture grid, focus,
## status, refresh) ride on the host passed by
## datum_editor.gd's same-name wrappers.

## A successful no-refresh edit must still show in the other
## surface: grid cell <-> Row Editor editor for the same row.
## Values update in place; neither control is freed, so focus
## (and an open color picker) survives.
## Index of the row a ref value names: exact spelling
## first, then the case-insensitive key match validate()
## and resolve_ref() use — "SWORD" for row "sword" is a
## live ref (spreadsheet round-trips produce it), not a
## stale one, so it must not wear the ⚠ mark.
static func _ref_id_index(ids: Array, cur: String) -> int:
	var exact := ids.find(cur)
	if exact >= 0 or cur == "":
		return exact
	var lower := cur.to_lower()
	for i in ids.size():
		if str(ids[i]).to_lower() == lower:
			return i
	return -1

static func _sync_counterparts(ed, rid: String, cn: String) -> void:
	if not ed.table or not ed.table.has_row(rid):
		return
	var c: Dictionary = ed.table.get_column(cn)
	if c.is_empty():
		return
	var value = ed.table._raw_cell(rid, c)
	var panel: PanelContainer = ed._cell_panels.get(rid + "\n" + cn)
	if panel and is_instance_valid(panel) and panel.get_child_count() > 0:
		_sync_control_value(ed, panel.get_child(0), c, value)
	if ed._row_editor_has and ed._row_editor_rid == rid \
			and ed._row_editor_cells.has(cn):
		var ctrl: Control = ed._row_editor_cells[cn]
		if is_instance_valid(ctrl):
			_sync_control_value(ed, ctrl, c, value)

static func _sync_control_value(ed, ctrl: Control, c: Dictionary, value: Variant) -> void:
	if ctrl.has_meta("datum_custom_editor"):
		# Counterpart sync through set_cell_value. Never stomp
		# a dirty pull value the user is focused in (the origin
		# normalises itself after commit; a focused counterpart
		# keeps its in-progress edit). A push-only control
		# without set_cell_value cannot be synced in place and
		# catches up on the next rebuild.
		if not ctrl.has_method("set_cell_value"):
			return
		var owner: Control = ed.get_viewport().gui_get_focus_owner() \
			if ed.is_inside_tree() else null
		if owner != null and (owner == ctrl \
				or ctrl.is_ancestor_of(owner)) \
				and ed._custom_is_dirty(ctrl):
			return
		ed._custom_syncing = true
		ctrl.call("set_cell_value", DatumTable._deep_copy(value) \
			if value is Array or value is Dictionary else value)
		ed._custom_syncing = false
		if ctrl.has_meta("datum_original"):
			(ctrl.get_meta("datum_original") as Array)[0] = \
				DatumTable._deep_copy(value) \
				if value is Array or value is Dictionary else value
		return
	if ctrl.has_meta("datum_array_summary"):
		var b := ctrl as Button
		b.text = ed._array_summary_text(c, value)
		if b.text == "(empty)":
			b.add_theme_color_override("font_color", ed._pal().faint)
			b.add_theme_color_override("font_hover_color", ed._pal().muted)
		else:
			b.remove_theme_color_override("font_color")
			b.remove_theme_color_override("font_hover_color")
		return
	if ctrl is LineEdit:
		var le := ctrl as LineEdit
		# Never stomp uncommitted typing in the counterpart.
		if le.has_focus() and le.has_meta("datum_original") \
				and le.text != str((le.get_meta("datum_original") as Array)[0]):
			return
		le.text = DatumTable.value_to_text(value)
		if le.has_meta("datum_original"):
			(le.get_meta("datum_original") as Array)[0] = le.text
		return
	if ctrl is CheckBox:
		var cb := ctrl as CheckBox
		var on := bool(DatumTable.coerce(value, c).value)
		cb.set_pressed_no_signal(on)
		cb.text = "true" if on else "false"
		return
	if ctrl is OptionButton:
		var ob := ctrl as OptionButton
		var text := DatumTable.value_to_text(value).strip_edges()
		for i in ob.item_count:
			var item := ob.get_item_text(i)
			if item == text or (text == "" and item in ["(none)", "(empty)"]):
				ob.selected = i
				if ob.has_meta("datum_ref_cur"):
					ob.set_meta("datum_ref_cur", text)
				return
		# Unpopulated ref cell holds only (none) + the old
		# current: a counterpart edit to another id found
		# no item and the cell kept showing the old value
		# until the next rebuild. Rewrite the rest items.
		if ob.has_meta("datum_ref_lazy"):
			var ids: Array = ob.get_meta("datum_ref_ids", [])
			# Populated popup + case-variant value: select
			# the row's own item instead of collapsing the
			# popup back to rest items (whose index 1 would
			# then write ids[0] if re-picked).
			var ci := _ref_id_index(ids, text)
			if ci >= 0:
				for i in ob.item_count:
					if ob.get_item_text(i) == str(ids[ci]):
						ob.selected = i
						ob.set_meta("datum_ref_cur", text)
						return
			ob.set_meta("datum_ref_cur", text)
			ob.clear()
			ob.add_item("(none)")
			if text != "":
				ob.add_item(text if _ref_id_index(ids, text) >= 0
					else "⚠ " + text)
				ob.selected = 1
			else:
				ob.selected = 0
		return
	if ctrl is ColorPickerButton:
		var cres := DatumTable.coerce(value, c)
		if cres.ok and cres.value is Color:
			(ctrl as ColorPickerButton).color = cres.value
		(ctrl as ColorPickerButton).tooltip_text = \
			"%s : color%s — %s" % [str(c.get("name", "")),
				ed._constraint_hint(c),
				DatumTable.value_to_text((ctrl as ColorPickerButton).color)
				if cres.ok else "⚠ %s (not a color — pick one to fix it)"
					% DatumTable.value_to_text(value)]
		return
	# Resource pick box / panel array box: structural changes
	# (clear button, element count) arrive via refresh paths;
	# a scalar counterpart edit cannot change their shape.


## Dropdown chevron only on hover/focus/open: a chevron on every enum/ref
## cell at rest would read as clutter down the whole column (Unreal/Godot
## Inspector show the affordance on the cell you are on). The arrow slot
## keeps its size — a transparent texture of the arrow's own dimensions — so
## text never shifts. Keyboard focus and an open popup always show it; the
## button itself, its tooltip and click are untouched at rest. One shared
## transparent arrow per size: every enum/ref cell would otherwise allocate
## its own Image + ImageTexture for the hidden chevron (a 100-row page with
## two dropdown columns would make 200 throwaway textures per grid rebuild).
static var _blank_arrows: Dictionary = {}

static func _blank_arrow(w: int, h: int) -> Texture2D:
	var key := "%dx%d" % [w, h]
	if not _blank_arrows.has(key):
		var img := Image.create(maxi(w, 1), maxi(h, 1),
			false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		_blank_arrows[key] = ImageTexture.create_from_image(img)
	return _blank_arrows[key]

static func _reveal_chevron(ob: OptionButton) -> void:
	var arrow := ob.get_theme_icon("arrow", "OptionButton")
	if arrow == null:
		return
	var blank := _blank_arrow(arrow.get_width(),
		arrow.get_height())
	ob.set_meta("datum_chevron_reveal", true)
	var state := {"hover": false, "focus": false}
	var sync := func():
		var show: bool = state.hover or state.focus \
			or ob.get_popup().visible
		ob.add_theme_icon_override("arrow",
			arrow if show else blank)
	sync.call()
	ob.mouse_entered.connect(func():
		state.hover = true; sync.call())
	ob.mouse_exited.connect(func():
		state.hover = false; sync.call())
	ob.focus_entered.connect(func():
		state.focus = true; sync.call())
	ob.focus_exited.connect(func():
		state.focus = false; sync.call())
	ob.get_popup().about_to_popup.connect(sync)
	ob.get_popup().visibility_changed.connect(sync)

## Scalar control shared by plain cells and array elements (elem_index >= 0).
## on_set(value, snap_key): snap_key coalesces color-picker drags.
static func _scalar_cell(ed, rid: String, c: Dictionary, value: Variant, on_set: Callable, elem_index: int, in_panel: bool = false) -> Control:
	var cn := str(c.get("name", "")); var type := str(c.get("type", "string"))
	if type == "bool":
		var cb := CheckBox.new(); cb.button_pressed = bool(DatumTable.coerce(value, c).value)
		# Label the state: a bare unchecked box reads as "empty"
		# when scanning a column (and is near-invisible in some
		# themes), while every other cell type shows its value.
		cb.text = "true" if cb.button_pressed else "false"
		# Centered in a grid column; left in the details sheet.
		cb.alignment = HORIZONTAL_ALIGNMENT_LEFT if in_panel \
			else HORIZONTAL_ALIGNMENT_CENTER
		cb.custom_minimum_size.y = ed._scaled(26.0)
		cb.tooltip_text = "%s : bool%s" % [cn, ed._constraint_hint(c)]
		cb.toggled.connect(func(v):
			cb.text = "true" if v else "false"
			on_set.call(v, ""))
		return cb
	if type == "enum":
		var ob := OptionButton.new()
		ob.custom_minimum_size.y = ed._scaled(26.0)
		ob.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var opts: Array = c.get("options", []) if c.get("options", []) is Array else []
		for o in opts: ob.add_item(str(o))
		if opts.is_empty():
			ob.add_item("(no options — Edit column)")
			ob.disabled = true
		# value_to_text, not str(): a cyclic corrupt value in an
		# enum/ref/resource cell ERROR-spammed "Maximum array
		# recursion" on every refresh through str().
		var vtext := DatumTable.value_to_text(value) if value != null else ""
		var idx := opts.find(vtext) if value != null else -1
		if idx < 0:
			# Don't silently display the first option for a stored
			# value that is not one of them — an empty enum cell
			# read as "common" while Validate flagged it empty.
			ob.add_item("(empty)" if vtext == "" else "⚠ " + vtext)
			idx = ob.item_count - 1
		ob.selected = maxi(0, idx)
		ob.tooltip_text = ("No options yet — column header menu → Edit column… and add Options (e.g. common|rare)" \
			if opts.is_empty() else
			"%s : enum%s — %s" % [cn, ed._constraint_hint(c),
			vtext if vtext != "" else "(empty)"])
		ob.item_selected.connect(func(i):
			if i < opts.size(): on_set.call(ob.get_item_text(i), ""))
		_reveal_chevron(ob)
		return ob
	if type == "color":
		var cp := ColorPickerButton.new()
		# A draft hex/string color displays as itself, not white.
		var cres := DatumTable.coerce(value, c)
		cp.color = cres.value if cres.ok and cres.value is Color else Color.WHITE
		cp.tooltip_text = "%s : color%s — %s" % [cn, ed._constraint_hint(c),
			DatumTable.value_to_text(cp.color) if cres.ok
			else "⚠ %s (not a color — pick one to fix it)"
				% DatumTable.value_to_text(value)]
		cp.custom_minimum_size = Vector2(ed._scaled(70.0), ed._scaled(26.0))
		# color_changed fires continuously while dragging in the
		# picker; coalesce into one undo step per drag.
		cp.color_changed.connect(func(v): on_set.call(v, "color:%s:%s:%d" % [rid, cn, elem_index]))
		return cp
	if type == "ref":
		var ob := OptionButton.new()
		ob.custom_minimum_size.y = ed._scaled(26.0)
		ob.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var ref_path := DatumTable.ref_table_of(c)
		if not ed._ref_cache.has(ref_path):
			var target := DatumTable.load_ref_table(c)
			ed._ref_cache[ref_path] = target.row_ids() if target else []
		var ids: Array = ed._ref_cache[ref_path]
		var cur := DatumTable.value_to_text(value).strip_edges()  # validation/resolve strip too; bounded for corrupt values
		var idx := _ref_id_index(ids, cur)
		# Every shown cell would otherwise add every target id as a popup
		# item (page 100 x a 100-row target = 10k items per rebuild; a 10k
		# target would be 1M). Hold only (none) + current (or its ⚠ stale
		# form) at rest and populate on open, like the Row Editor pick — the
		# closed cell shows the same text either way.
		var populated := [false]
		ob.set_meta("datum_ref_lazy", true)
		ob.set_meta("datum_ref_ids", ids)
		# Counterpart sync may move the value while this
		# cell sits unpopulated; the popup reads the live
		# current from meta, not the build-time capture.
		ob.set_meta("datum_ref_cur", cur)
		ob.add_item("(none)")
		if cur != "":
			ob.add_item(cur if idx >= 0 else "⚠ " + cur)
			ob.selected = 1
		ob.get_popup().about_to_popup.connect(func():
			if populated[0]:
				return
			populated[0] = true
			var live := str(ob.get_meta("datum_ref_cur", ""))
			var live_idx := _ref_id_index(ids, live)
			ob.clear()
			ob.add_item("(none)")
			for id in ids: ob.add_item(str(id))
			if live_idx < 0 and live != "":
				ob.add_item("⚠ " + live)
				ob.selected = ids.size() + 1
			else:
				ob.selected = live_idx + 1)
		# A ref column with no target (or a moved target file)
		# showed only "(none)", indistinguishable from a valid
		# empty pick; name the missing step where the user is.
		if ref_path.is_empty():
			ob.tooltip_text = "No ref table set for '%s' — column header menu → Edit column… and set Ref table" % cn
		elif not DatumTable._resource_exists(ref_path):
			ob.tooltip_text = "⚠ Ref table not found: %s — fix the path in column header menu → Edit column…" % ref_path
		elif ids.is_empty():
			ob.tooltip_text = "Ref table %s has no rows yet — add rows there, then pick one here" % ref_path
		else:
			ob.tooltip_text = "%s: row in %s (%d %s); (none) clears" % [cn, ref_path, ids.size(), ed._plural(ids.size(), "row", "rows")]
		ob.item_selected.connect(func(i):
			if i == 0: on_set.call("", "")
			elif populated[0]:
				# The ⚠ stale item sits past the last id:
				# selecting it is a no-op, never a write.
				if i - 1 < ids.size():
					on_set.call(str(ids[i-1]), "")
			# Unpopulated lazy cell: item 1 is the current
			# value (re-pick, no edit) or its ⚠ stale form
			# (no-op) — neither writes.
			)
		_reveal_chevron(ob)
		return ob
	if type in ["texture","scene","resource"]:
		var box := HBoxContainer.new()
		var res_path := DatumTable.value_to_text(value).strip_edges()  # validation strips too; bounded for corrupt values
		# Texture cells are a dropdown (Unreal's icon picker):
		# the button and the thumbnail both open the searchable
		# project-texture grid; Browse files… inside it is the
		# old file dialog. Scene/resource keep the file dialog.
		var open_grid := func(): ed._open_texture_grid(rid, cn,
			elem_index, in_panel, res_path, on_set)
		if type == "texture" and res_path != "" and DatumTable._resource_exists(res_path):
			# Unreal's icon picker shows the art itself; in the
			# Row Editor it gets room to actually read (44px),
			# the grid keeps its compact 28px.
			var thumb := TextureRect.new()
			thumb.texture = load(DatumTable._normalize_resource_path(res_path)) as Texture2D
			var thumb_px: float = ed._scaled(44.0 if in_panel else 28.0)
			thumb.custom_minimum_size = Vector2(thumb_px, thumb_px)
			thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			thumb.tooltip_text = res_path \
				+ "\nClick for the texture grid, or drag an image file here"
			thumb.set_meta("datum_texture_thumb", res_path)
			thumb.mouse_filter = Control.MOUSE_FILTER_STOP
			thumb.mouse_default_cursor_shape = \
				Control.CURSOR_POINTING_HAND
			thumb.gui_input.connect(func(event):
				if event is InputEventMouseButton \
						and event.pressed \
						and event.button_index == MOUSE_BUTTON_LEFT:
					thumb.accept_event()
					open_grid.call())
			box.add_child(thumb)
		elif type == "texture" and in_panel:
			# Empty/missing icon slot still shows where the art
			# will sit (editor's own image icon, theme-native).
			var ph := TextureRect.new()
			ph.custom_minimum_size = Vector2(ed._scaled(44.0), ed._scaled(44.0))
			ph.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			ph.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			ph.modulate.a = 0.45
			if ed.has_theme_icon("ImageTexture", "EditorIcons"):
				ph.texture = ed.get_theme_icon("ImageTexture", "EditorIcons")
			ph.tooltip_text = "No texture picked yet — click for the texture grid, or drag an image file here" \
				if res_path == "" else "Missing file: %s — click for the texture grid" % res_path
			ph.set_meta("datum_texture_placeholder", res_path)
			ph.mouse_filter = Control.MOUSE_FILTER_STOP
			ph.mouse_default_cursor_shape = \
				Control.CURSOR_POINTING_HAND
			ph.gui_input.connect(func(event):
				if event is InputEventMouseButton \
						and event.pressed \
						and event.button_index == MOUSE_BUTTON_LEFT:
					ph.accept_event()
					open_grid.call())
			box.add_child(ph)
		var pick := Button.new()
		# A moved/deleted file looked exactly like a valid pick
		# (filename only); stale enum/ref values already wear ⚠.
		var res_missing := res_path != "" and not DatumTable._resource_exists(res_path)
		var pick_base := ("⚠ " + res_path.get_file()) if res_missing \
			else res_path.get_file() if res_path != "" else "Pick…"
		# The ▾ marks the texture dropdown grid, like Unreal's
		# — on hover/focus only, like every cell chevron.
		pick.text = pick_base
		if type == "texture":
			pick.set_meta("datum_chevron_reveal", true)
			var pick_state := {"hover": false, "focus": false}
			var pick_sync := func():
				pick.text = pick_base + (" ▾" \
					if pick_state.hover or pick_state.focus \
					else "")
			pick.mouse_entered.connect(func():
				pick_state.hover = true; pick_sync.call())
			pick.mouse_exited.connect(func():
				pick_state.hover = false; pick_sync.call())
			pick.focus_entered.connect(func():
				pick_state.focus = true; pick_sync.call())
			pick.focus_exited.connect(func():
				pick_state.focus = false; pick_sync.call())
		if type == "texture":
			pick.set_meta("datum_texture_pick", cn)
			pick.tooltip_text = ("⚠ Missing file: %s — click for the texture grid, drag a file here, × clears" % res_path) \
				if res_missing else (res_path + "\nClick for the texture grid (searchable project textures), or drag a file from the FileSystem dock here") if res_path != "" else "Click for the texture grid (searchable project textures), or drag a file from the FileSystem dock here"
		else:
			pick.tooltip_text = ("⚠ Missing file: %s — click to pick another, drag a file here, × clears" % res_path) \
				if res_missing else (res_path + "\nClick to pick another, or drag a file from the FileSystem dock here") if res_path != "" else "Pick a " + type + ", or drag a file from the FileSystem dock here"
		pick.custom_minimum_size = Vector2(ed._scaled(110.0), ed._scaled(26.0))
		# Fill the cell like every other editor: a 110px button
		# stranded at the left of a wide column clipped long
		# filenames the column had room to show.
		pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pick.text_overrun_behavior = \
			TextServer.OVERRUN_TRIM_ELLIPSIS
		pick.alignment = HORIZONTAL_ALIGNMENT_LEFT
		pick.pressed.connect(func():
			if type == "texture":
				open_grid.call()
				return
			# Origin rides along so the pick lands focus back in
			# the surface it was opened from (grid / Row Editor).
			var from_panel: bool = ed.row_editor_panel != null \
				and ed.row_editor_panel.is_ancestor_of(pick)
			ed.res_target = [rid, cn, elem_index, from_panel]
			# Route through this cell's own on_set (struct fields
			# and nested elements included), not res_target.
			ed._res_on_set = on_set
			ed._res_focus = [rid, cn, elem_index, from_panel,
				ed._resource_focus_col(rid, cn)]
			# Only offer files this column type accepts, instead of
			# letting the user pick one set_cell then refuses.
			match type:
				"scene": ed.res_dialog.filters = PackedStringArray(["*.tscn,*.scn,*.res ; Scene"])
				_: ed.res_dialog.filters = PackedStringArray(["*.tres,*.res,*.tscn,*.scn,*.png,*.jpg,*.jpeg,*.webp,*.svg,*.ogg,*.wav,*.mp3 ; Resource"])
			ed.res_dialog.popup_centered_ratio(0.6))
		box.add_child(pick)
		# Drag a file from the FileSystem dock (or a resource
		# from the Inspector) straight onto the cell — the
		# picker trip for every icon/scene was the slow path.
		# Forwarding on the button and its box (thumbnail area
		# included); extension-gated per column type, and the
		# drop goes through the same on_set validation as a pick.
		var can_drop := func(_pos, data): return ed._resource_drop_path(type, data) != ""
		var do_drop := func(_pos, data): ed._drop_resource(type, data, on_set)
		pick.set_drag_forwarding(Callable(), can_drop, do_drop)
		box.set_drag_forwarding(Callable(), can_drop, do_drop)
		if res_path != "":
			var clear: Button = ed._icon_btn(["Remove", "GuiClose"], "×",
				"Clear %s (currently %s)" % [cn, res_path])
			clear.custom_minimum_size = Vector2(ed._scaled(26.0), ed._scaled(26.0))
			clear.focus_mode = Control.FOCUS_NONE
			clear.pressed.connect(func():
				on_set.call("", "")
				ed._preserve_focus()
				ed.refresh())
			box.add_child(clear)
		return box
	var le := LineEdit.new()
	le.text = ed._type_value_text(type, value)
	le.tooltip_text = "%s : %s%s — Enter or click away commits; invalid values are refused%s" % [
		cn, type, ed._constraint_hint(c),
		" (min..max, e.g. 2..5)" if type == "random_range" else ""]
	if type == "string" and le.text.length() > 40:
		# A long value is clipped in the cell; hover shows it whole.
		le.tooltip_text = le.text + "\n" + le.tooltip_text
	le.custom_minimum_size = Vector2(ed._scaled(
		(80.0 if type in ["int", "float"] else 150.0
			if type in ["vector2", "vector3"] else 120.0)
			if in_panel else 40.0), ed._scaled(26.0))
	# Numeric right-aligns in the grid; in the Row Editor the
	# value sits beside its name like every other property.
	if type in ["int","float"] and not in_panel:
		le.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# Commit on Enter AND on click-away; Enter-only silently lost edits.
	var original := [le.text]
	var commit := func():
		if ed._refreshing or not le.is_inside_tree() or le.text == original[0]: return
		original[0] = le.text
		ed._nav_suppressed = false
		var res := DatumTable.coerce(le.text, c)
		if not res.ok and ed._type_needs_core(type):
			# Core has not landed the type: hand the typed text
			# to set_cell, whose refusal names the unknown type
			# instead of a coerce error here.
			on_set.call(ed._extra_type_value(type, le.text), "")
		elif res.ok: on_set.call(res.value, "")
		else:
			# Refocus the refused cell after the rebuild; without
			# this, Godot's focus fallback landed on an unrelated
			# cell and Tab-flow silently continued from there.
			ed._queue_focus(rid, ed._focus_col_for(cn), ed._op_in_panel(rid))
			ed._pending_focus_element = elem_index
			ed._nav_suppressed = true
			ed._say("⚠ %s.%s: %s" % [rid, cn, res.error]); ed.refresh()
	le.set_meta("datum_commit", commit)
	le.set_meta("datum_original", original)
	ed._wire_cancel(le, original)
	le.text_submitted.connect(func(_t): commit.call())
	le.focus_exited.connect(commit)
	return le

