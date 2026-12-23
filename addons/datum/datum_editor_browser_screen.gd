@tool
extends RefCounted
const EditorTheme := preload("datum_editor_theme.gd")
const EditorText := preload("datum_editor_text.gd")
## Table browser screen: building the start view (top
## toolbar + row list, Godot Project Manager / FileSystem
## shape), scanning the project for tables, rendering and
## filtering the rows, the row context menu, showing/hiding
## the browser against the editor chrome, landing focus,
## and the import-dialog configuration the browser and menus
## share. Static — the editor state it reads or replaces
## and the editor helpers it calls back into ride on the
## host passed by datum_editor.gd's same-name wrappers.
## Row sorting/info helpers live in datum_editor_browser.gd.
## Native editor theme only.


## Commit the focused cell; true when it was refused.
## The refusal already named the reason and queued focus
## back on the bad cell, so the action must stop instead
## of running on the old value and overwriting the
## refusal with its own success (Save even cleared the
## dirty flag over the refused edit). The flag is
## consumed here so it cannot eat the next Enter.
static func _commit_refused(ed) -> bool:
	ed._commit_focused()
	if ed._nav_suppressed:
		ed._nav_suppressed = false
		return true
	return false

static func _build_browser(ed) -> void:
	# Project Tables in Godot's own shape (Project Manager /
	# FileSystem dock): one top toolbar — New / Open / Import,
	# search, sort — over a clean full-width row list (icon,
	# name, faded path, rows, columns, modified). No side rail,
	# no shadow, no fixed colours: hover/selection are the
	# editor theme's own, live in dark/light/custom themes.
	ed._browser_view_mode = "list"
	ed._browser_columns = 1
	ed.browser_view = VBoxContainer.new()
	ed.browser_view.add_theme_constant_override("separation", 0)
	ed.browser_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ed.browser_view.custom_minimum_size.x = ed._scaled(520.0)
	ed.browser_view.visible = false
	ed.add_child(ed.browser_view)
	# Toolbar band on the dock surface, hairline under it.
	var bar_panel := PanelContainer.new()
	ed._browser_rail = bar_panel
	ed._watch_themed(bar_panel, "surface",
		[true, Vector4(10, 6, 10, 6)])
	ed.browser_view.add_child(bar_panel)
	var bar_box := VBoxContainer.new()
	ed._sep(bar_box, 6.0)
	bar_panel.add_child(bar_box)
	var row1 := HBoxContainer.new()
	ed._sep(row1, 6.0)
	bar_box.add_child(row1)
	var heading := Label.new()
	heading.text = "Project Tables"
	heading.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	heading.add_theme_font_size_override("font_size",
		ed._ui_font_size() + ed._scaled_int(4.0))
	row1.add_child(heading)
	ed._browser_count = ed._muted_label("", 11)
	ed._browser_count.size_flags_vertical = \
		Control.SIZE_SHRINK_CENTER
	ed._watch_themed(ed._browser_count, "colors",
		{"font_color": "muted"})
	row1.add_child(ed._browser_count)
	var row1_spacer := Control.new()
	row1_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row1.add_child(row1_spacer)
	ed._browser_new_btn = ed._cta_btn("+ New Table…",
		func(): ed._confirm_discard(ed._open_new_table_dialog),
		"Name it, optionally add starting columns (or leave blank), then add rows (Ctrl+S saves)")
	ed._browser_new_btn.mouse_default_cursor_shape = \
		Control.CURSOR_POINTING_HAND
	ed._watch_themed(ed._browser_new_btn, "cta")
	row1.add_child(ed._browser_new_btn)
	row1.add_child(ed._btn("Open…",
		func(): ed._confirm_discard(
			func(): ed.open_dialog.popup_centered_ratio(0.6)),
		"Pick a table .tres/.res/.datum anywhere on disk",
		["Load", "FolderOpen"]))
	row1.add_child(ed._btn("Import…",
		func(): _popup_import(ed, "import_any"),
		"Replace with rows from a CSV, JSON or XLSX (Excel) file — format detected from the file",
		["Import", "Load"]))
	row1.add_child(VSeparator.new())
	ed._browser_back_btn = ed._btn("← Back",
		func(): ed._return_to_editor(),
		"Return to the table behind the browser (Esc) — nothing was discarded")
	ed._browser_back_btn.clip_text = true
	ed._browser_back_btn.text_overrun_behavior = \
		TextServer.OVERRUN_TRIM_ELLIPSIS
	EditorTheme._cap_width(ed._browser_back_btn, ed._scaled(230.0))
	# clip_text collapses a Button's minimum width to its
	# margins, so without a floor the HBox allocated it a
	# sliver and the label clipped to invisibility. The
	# floor is measured from the actual label in
	# show_table_browser — a fixed wide floor left a dead
	# empty stretch inside the button.
	ed._browser_back_btn.custom_minimum_size.x = ed._scaled(96.0)
	row1.add_child(ed._browser_back_btn)
	var help_btn := Button.new()
	ed._browser_help_btn = help_btn
	if ed.has_theme_icon("Help", "EditorIcons"):
		help_btn.icon = ed.get_theme_icon("Help", "EditorIcons")
	else:
		help_btn.text = "?"
	help_btn.flat = false  # flat paints no hover box
	help_btn.mouse_default_cursor_shape = Control.CURSOR_HELP
	help_btn.tooltip_text = "How Datum works — create a table above, or open one from the project (click for Help)"
	help_btn.pressed.connect(ed._open_help_dialog)
	ed._watch_themed(help_btn, "colors",
		{"font_color": "muted", "font_hover_color": "text"})
	row1.add_child(help_btn)
	# Second toolbar row: search owns the width, sort
	# sits at its right like the FileSystem filter.
	var row2 := HBoxContainer.new()
	ed._sep(row2, 6.0)
	bar_box.add_child(row2)
	ed._browser_search = LineEdit.new()
	ed._browser_search.placeholder_text = \
		"Search tables by name or path… (Ctrl+F)"
	ed._browser_search.custom_minimum_size = Vector2(
		ed._scaled(200.0), ed._scaled(28.0))
	ed._browser_search.size_flags_horizontal = \
		Control.SIZE_EXPAND_FILL
	ed._browser_search.clear_button_enabled = true
	if ed.has_theme_icon("Search", "EditorIcons"):
		ed._browser_search.right_icon = \
			ed.get_theme_icon("Search", "EditorIcons")
	ed._browser_search.tooltip_text = \
		"Filter by table name or file path (every word must match); Down picks a table with the arrows, Enter opens the first match, Esc clears / goes back"
	ed._watch_themed(ed._browser_search, "search_page")
	ed._browser_search.text_changed.connect(
		func(_t): _filter_browser_cards(ed))
	ed._browser_search.gui_input.connect(func(event):
		if event is InputEventKey and event.pressed \
				and not event.echo \
				and not event.ctrl_pressed \
				and not event.alt_pressed \
				and not event.shift_pressed \
				and not event.meta_pressed:
			if event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
				ed._browser_search.accept_event()
				var opened := false
				for entry in ed._browser_cards:
					if (entry.card as Control).visible:
						_open_browser_card(ed, str(entry.path))
						opened = true
						break
				if not opened:
					ed._say("⚠ No match to open for \"%s\" — Esc clears the search and shows all %d %s." % [
						ed._browser_search.text.strip_edges(),
						ed._browser_cards.size(),
						ed._plural(ed._browser_cards.size(),
							"table", "tables")])
			elif event.keycode == KEY_DOWN:
				ed._browser_search.accept_event()
				var landed := false
				for entry in ed._browser_cards:
					if (entry.card as Control).visible:
						ed._browser_focus_card(entry.card)
						landed = true
						break
				if not landed:
					ed._say("⚠ No match to open for \"%s\" — Esc clears the search and shows all %d %s." % [
						ed._browser_search.text.strip_edges(),
						ed._browser_cards.size(),
						ed._plural(ed._browser_cards.size(),
							"table", "tables")])
			elif event.keycode == KEY_ESCAPE:
				ed._browser_search.accept_event()
				if ed._browser_search.text != "":
					ed._browser_search.text = ""
					_filter_browser_cards(ed)
				elif ed._has_open_table:
					ed._return_to_editor())
	row2.add_child(ed._browser_search)
	var sort_label = ed._muted_label("Sort by", 11)
	ed._browser_sort_label = sort_label
	sort_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ed._watch_themed(sort_label, "colors", {"font_color": "muted"})
	row2.add_child(sort_label)
	ed._browser_sort_pick = OptionButton.new()
	ed._browser_sort_pick.tooltip_text = \
		"Order the project tables (remembered)"
	ed._browser_sort_pick.mouse_default_cursor_shape = \
		Control.CURSOR_POINTING_HAND
	for pair in [["Recent", "recent"],
			["Name A-Z", "name_asc"],
			["Name Z-A", "name_desc"],
			["Path A-Z", "path_asc"],
			["Path Z-A", "path_desc"],
			["Most rows", "rows_desc"],
			["Fewest rows", "rows_asc"],
			["Most columns", "cols_desc"],
			["Fewest columns", "cols_asc"],
			["Modified (newest)", "modified_desc"],
			["Modified (oldest)", "modified_asc"]]:
		ed._browser_sort_pick.add_item(str(pair[0]))
		ed._browser_sort_pick.set_item_metadata(
			ed._browser_sort_pick.item_count - 1, str(pair[1]))
	ed._browser_sort_pick.item_selected.connect(
		ed._on_browser_sort_selected)
	row2.add_child(ed._browser_sort_pick)
	# No Refresh button: the list follows the project
	# itself (EditorFileSystem.filesystem_changed, wired
	# in datum_editor._ready, debounced; showing the page
	# always rescans). Search and sort survive updates.
	# Body: dock surface, messages inset, rows full-bleed.
	var main := PanelContainer.new()
	ed._browser_main = main
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ed._watch_themed(main, "browser_main", Vector4(0, 0, 0, 0))
	ed.browser_view.add_child(main)
	var main_box := VBoxContainer.new()
	main_box.add_theme_constant_override("separation", 0)
	main.add_child(main_box)
	ed._browser_msg_margin = MarginContainer.new()
	ed._browser_msg_margin.add_theme_constant_override(
		"margin_left", ed._scaled_int(12.0))
	ed._browser_msg_margin.add_theme_constant_override(
		"margin_right", ed._scaled_int(12.0))
	ed._browser_msg_margin.add_theme_constant_override(
		"margin_top", ed._scaled_int(10.0))
	ed._browser_msg_margin.add_theme_constant_override(
		"margin_bottom", ed._scaled_int(10.0))
	ed._browser_msg_margin.visible = false
	main_box.add_child(ed._browser_msg_margin)
	var msg_box := VBoxContainer.new()
	ed._sep(msg_box, 8.0)
	ed._browser_msg_margin.add_child(msg_box)
	ed._browser_note = ed._muted_label("")
	ed._browser_note.visible = false
	ed._browser_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ed._watch_themed(ed._browser_note, "colors",
		{"font_color": "muted"})
	msg_box.add_child(ed._browser_note)
	# Empty state, centered in the body the way Godot's
	# own empty views sit (Project Manager / docks): a
	# quiet icon, a title, one muted line, and the ways
	# in as real buttons — not a sentence pinned to the
	# top-left corner over a void. The CenterContainer
	# overlays the list area; _filter_browser_cards
	# shows it (and hides the list) exactly when nothing
	# is shown, for an empty project and a no-match
	# search alike.
	ed._browser_empty_box = CenterContainer.new()
	ed._browser_empty_box.visible = false
	main.add_child(ed._browser_empty_box)
	var empty_col := VBoxContainer.new()
	ed._sep(empty_col, 8.0)
	empty_col.custom_minimum_size.x = ed._scaled(420.0)
	ed._browser_empty_box.add_child(empty_col)
	ed._browser_empty_icon = TextureRect.new()
	ed._browser_empty_icon.custom_minimum_size = Vector2(
		ed._scaled(44.0), ed._scaled(44.0))
	ed._browser_empty_icon.size_flags_horizontal = \
		Control.SIZE_SHRINK_CENTER
	ed._browser_empty_icon.expand_mode = \
		TextureRect.EXPAND_IGNORE_SIZE
	ed._browser_empty_icon.stretch_mode = \
		TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ed._browser_empty_icon.mouse_filter = \
		Control.MOUSE_FILTER_IGNORE
	ed._browser_empty_icon.modulate.a = 0.45
	empty_col.add_child(ed._browser_empty_icon)
	ed._browser_empty_title = Label.new()
	ed._browser_empty_title.horizontal_alignment = \
		HORIZONTAL_ALIGNMENT_CENTER
	ed._browser_empty_title.add_theme_font_size_override(
		"font_size", ed._ui_font_size() + ed._scaled_int(3.0))
	empty_col.add_child(ed._browser_empty_title)
	ed._browser_empty = ed._muted_label("")
	ed._browser_empty.horizontal_alignment = \
		HORIZONTAL_ALIGNMENT_CENTER
	ed._browser_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ed._watch_themed(ed._browser_empty, "colors",
		{"font_color": "muted"})
	empty_col.add_child(ed._browser_empty)
	ed._browser_clear_btn = ed._cta_btn("Clear search", func():
		ed._browser_search.text = ""
		_filter_browser_cards(ed)
		ed._browser_search.grab_focus(),
		"Show every table again")
	ed._browser_clear_btn.size_flags_horizontal = \
		Control.SIZE_SHRINK_CENTER
	ed._browser_clear_btn.visible = false
	ed._watch_themed(ed._browser_clear_btn, "cta")
	empty_col.add_child(ed._browser_clear_btn)
	# Empty project: the two ways in, as buttons under the
	# reason — not just a sentence pointing at the toolbar.
	ed._browser_empty_actions = HBoxContainer.new()
	ed._browser_empty_actions.alignment = \
		BoxContainer.ALIGNMENT_CENTER
	ed._sep(ed._browser_empty_actions, 8.0)
	ed._browser_empty_actions.visible = false
	var empty_new = ed._cta_btn("+ New Table…",
		func(): ed._confirm_discard(ed._open_new_table_dialog),
		"Name it, optionally add starting columns (or leave blank), then add rows")
	ed._watch_themed(empty_new, "cta")
	ed._browser_empty_actions.add_child(empty_new)
	var empty_import = ed._cta_btn("Import file…",
		func(): _popup_import(ed, "import_any"),
		"Create a table from a CSV, JSON or XLSX (Excel) file")
	ed._watch_themed(empty_import, "cta")
	ed._browser_empty_actions.add_child(empty_import)
	empty_col.add_child(ed._browser_empty_actions)
	ed._browser_scroll = ScrollContainer.new()
	ed._browser_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ed._browser_scroll.horizontal_scroll_mode = \
		ScrollContainer.SCROLL_MODE_DISABLED
	ed._browser_scroll.follow_focus = true
	main_box.add_child(ed._browser_scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 0)
	ed._browser_scroll.add_child(content)
	ed._browser_grid = null
	ed._browser_view_cards_btn = null
	ed._browser_view_list_btn = null
	ed._browser_view_label = null
	ed._browser_list_box = VBoxContainer.new()
	ed._browser_list_box.size_flags_horizontal = \
		Control.SIZE_EXPAND_FILL
	ed._browser_list_box.add_theme_constant_override("separation", 0)
	content.add_child(ed._browser_list_box)
	var list_head_margin := MarginContainer.new()
	list_head_margin.add_theme_constant_override(
		"margin_left", ed._scaled_int(
			float(ed._style_metrics().list_pad_x)))
	list_head_margin.add_theme_constant_override(
		"margin_right", ed._scaled_int(
			float(ed._style_metrics().list_pad_x)))
	ed._watch_themed(list_head_margin, "list_head_margin")
	ed._browser_list_box.add_child(list_head_margin)
	var list_head := HBoxContainer.new()
	list_head.custom_minimum_size.y = ed._scaled(26.0)
	ed._sep(list_head, 12.0)
	list_head_margin.add_child(list_head)
	var icon_spacer := Control.new()
	icon_spacer.custom_minimum_size.x = ed._scaled(36.0)
	icon_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	list_head.add_child(icon_spacer)
	for head_spec in [["name", "Name", 1.0, 0.0,
			HORIZONTAL_ALIGNMENT_LEFT],
			["rows", "Rows", 0.0, ed._scaled(64.0),
			HORIZONTAL_ALIGNMENT_RIGHT],
			["cols", "Columns", 0.0, ed._scaled(72.0),
			HORIZONTAL_ALIGNMENT_RIGHT],
			["modified", "Modified", 0.0, ed._scaled(152.0),
			HORIZONTAL_ALIGNMENT_RIGHT]]:
		var hb = _browser_list_head_btn(ed, str(head_spec[0]),
			str(head_spec[1]), float(head_spec[2]),
			float(head_spec[3]), head_spec[4])
		ed._browser_list_head_btns[str(head_spec[0])] = hb
		list_head.add_child(hb)
	ed._browser_list_box.add_child(HSeparator.new())
	ed._browser_list_rows = VBoxContainer.new()
	ed._browser_list_rows.size_flags_horizontal = \
		Control.SIZE_EXPAND_FILL
	ed._browser_list_rows.add_theme_constant_override("separation", 0)
	ed._browser_list_box.add_child(ed._browser_list_rows)
	# Slim footer, dock-style: how to drive the list on
	# the left, the project's totals on the right.
	var foot_panel := PanelContainer.new()
	ed._watch_themed(foot_panel, "surface",
		[false, Vector4(12, 4, 12, 4)])
	ed.browser_view.add_child(foot_panel)
	var foot := HBoxContainer.new()
	ed._sep(foot, 8.0)
	foot_panel.add_child(foot)
	var hint = ed._muted_label(
		"Click a table to open it · Enter opens the focused one · Right-click for actions", 11)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.clip_text = true
	hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ed._watch_themed(hint, "colors", {"font_color": "muted"})
	foot.add_child(hint)
	ed._browser_footer_total = ed._muted_label("", 11)
	ed._watch_themed(ed._browser_footer_total, "colors",
		{"font_color": "muted"})
	foot.add_child(ed._browser_footer_total)
	ed.browser_view.resized.connect(ed._sync_browser_columns)
	_sync_browser_controls(ed)

static func _browser_view_btn(ed, text: String, mode: String,
		group: ButtonGroup) -> Button:
	var b = ed._btn(text, func(): _set_browser_view(ed, mode),
		"Grid of table cards" if mode == "cards"
		else "Full-width list: name, path, rows, columns")
	b.toggle_mode = true
	b.button_group = group
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	ed._watch_themed(b, "view_btn")
	b.toggled.connect(func(_on): _style_browser_view_btn(ed, b))
	return b

static func _style_browser_view_btn(ed, b: Button) -> void:
	var pal = ed._pal()
	var pad := float(ed._style_metrics().pad_factor)
	var margins = Vector4(ed._scaled(10.0 * pad),
		ed._scaled(4.0 * pad), ed._scaled(10.0 * pad),
		ed._scaled(4.0 * pad))
	var on := b.button_pressed
	var normal = ed._flat(Color(0, 0, 0, 0),
		pal.accent if on else Color(0, 0, 0, 0), 0, 0, margins)
	normal.border_width_bottom = ed._scaled_int(2.0) if on else 0
	var hover = ed._flat(pal.hover,
		pal.accent if on else Color(0, 0, 0, 0), 0, 0, margins)
	hover.border_width_bottom = ed._scaled_int(2.0) if on else 0
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", normal)
	b.add_theme_stylebox_override("hover_pressed", hover)
	b.add_theme_stylebox_override("focus", ed._flat(
		Color(0, 0, 0, 0),
		(pal.border as Color).lerp(Color(pal.text, 1.0), 0.38),
		1, 0, margins))
	b.add_theme_color_override("font_color",
		pal.accent if on else pal.muted)
	b.add_theme_color_override("font_hover_color",
		pal.accent if on else pal.text)
	b.add_theme_color_override("font_pressed_color", pal.accent)
	b.add_theme_color_override("font_hover_pressed_color",
		pal.accent)
	b.add_theme_color_override("font_focus_color",
		pal.accent if on else pal.text)

## Reflect the persisted sort/view in their controls (load
## path; selecting in code must not re-save or re-render).
static func _sync_browser_controls(ed) -> void:
	if ed._browser_sort_pick:
		for i in ed._browser_sort_pick.item_count:
			if str(ed._browser_sort_pick.get_item_metadata(i)) \
					== ed._browser_sort:
				ed._browser_sort_pick.select(i)
				ed._browser_sort_pick.tooltip_text = \
					"Order the project tables — now: %s (remembered; search combines with it)" % ed._browser_sort_pick.get_item_text(i)
				break
	if ed._browser_view_cards_btn:
		ed._browser_view_cards_btn.set_pressed_no_signal(
			ed._browser_view_mode == "cards")
		_style_browser_view_btn(ed, ed._browser_view_cards_btn)
		ed._browser_view_cards_btn.tooltip_text = \
			ed._browser_view_tooltip("cards")
	if ed._browser_view_list_btn:
		ed._browser_view_list_btn.set_pressed_no_signal(
			ed._browser_view_mode == "list")
		_style_browser_view_btn(ed, ed._browser_view_list_btn)
		ed._browser_view_list_btn.tooltip_text = \
			ed._browser_view_tooltip("list")
	ed._sync_browser_list_heads()
	_sync_browser_dead_controls(ed)


static func _set_browser_view(ed, mode: String) -> void:
	# One view: the row list. Kept as a door so a persisted
	# Cards choice lands on the list.
	ed._browser_view_mode = "list"
	_sync_browser_controls(ed)
	_render_browser_cards(ed)

static func _on_browser_sort_selected(ed, idx: int) -> void:
	ed._browser_sort = str(
		ed._browser_sort_pick.get_item_metadata(idx))
	_sync_browser_controls(ed)
	ed._save_editor_prefs()
	_apply_browser_sort(ed)

## Reorder the shown tables in place (no rescan): entries
## and their controls move together, search filter reapplies
## so sorting and searching always combine.

static func _apply_browser_sort(ed) -> void:
	ed._browser_infos.sort_custom(ed._browser_sort_less)
	ed._browser_cards.sort_custom(ed._browser_sort_less)
	if ed._browser_list_rows:
		for i in ed._browser_cards.size():
			ed._browser_list_rows.move_child(
				ed._browser_cards[i].card, i)
	_filter_browser_cards(ed)

static func _browser_list_head_btn(ed, kind: String, text: String,
		ratio: float, min_w: float,
		align: int) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = align
	b.flat = false  # flat paints no hover box
	b.mouse_default_cursor_shape = \
		Control.CURSOR_POINTING_HAND
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.clip_text = true
	b.text_overrun_behavior = \
		TextServer.OVERRUN_TRIM_ELLIPSIS
	if ratio > 0.0:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.size_flags_stretch_ratio = ratio
	if min_w > 0.0:
		b.custom_minimum_size.x = min_w
	b.custom_minimum_size.y = ed._scaled(26.0)
	b.add_theme_font_size_override("font_size",
		ed._scaled_int(11.0))
	ed._watch_themed(b, "list_head")
	b.pressed.connect(func(): _on_browser_head_sort(ed, kind))
	return b

## Header click: sort by that column, click again reverses.
## Focus stays on the header (the rows move under it), the
## dropdown and the persisted order follow.
static func _on_browser_head_sort(ed, kind: String) -> void:
	var pair := {
		"name": ["name_asc", "name_desc"],
		"path": ["path_asc", "path_desc"],
		"rows": ["rows_desc", "rows_asc"],
		"cols": ["cols_desc", "cols_asc"],
		"modified": ["modified_desc", "modified_asc"],
	}.get(kind, [])
	if pair.is_empty():
		return
	ed._browser_sort = str(pair[1]) \
		if ed._browser_sort == str(pair[0]) else str(pair[0])
	_sync_browser_controls(ed)
	ed._save_editor_prefs()
	_apply_browser_sort(ed)

static func _sync_browser_dead_controls(ed) -> void:
	ed.EditorBrowser._sync_browser_dead_controls(
		_browser_landing_target(ed), ed._browser_sort,
		ed._browser_sort_pick, ed._browser_view_mode, ed._browser_view_cards_btn,
		ed._browser_view_list_btn, ed._browser_list_head_btns, ed._browser_infos,
		ed._browser_cards)
	# The search box must not stay live in an empty project:
	# typing would filter nothing and Enter/Down go nowhere.
	# Grey it with the reason, like Sort and the list headers;
	# Refresh and the rail stay live.
	if ed._browser_search:
		var none: bool = ed._browser_cards.is_empty() \
				and ed._browser_infos.is_empty()
		if none:
			if ed._browser_search.has_focus() and ed._browser_new_btn:
				ed._browser_new_btn.grab_focus()
			ed._browser_search.editable = false
			ed._browser_search.placeholder_text = \
				"No tables to search yet — create or import one above"
			ed._browser_search.tooltip_text = \
				"No tables yet — create or import one above; search returns with the first table"
		else:
			ed._browser_search.editable = true
			ed._browser_search.placeholder_text = \
				"Search tables by name or path… (Ctrl+F)"
			ed._browser_search.tooltip_text = \
				"Filter by table name or file path (every word must match); Down picks a table with the arrows, Enter opens the first match, Esc clears / goes back"

static func _browser_section(ed, text: String) -> Label:
	var l = ed._muted_label(text, 11)
	l.custom_minimum_size.y = ed._scaled(
		26.0 * float(ed._style_metrics().pad_factor))
	ed._watch_geometry(l, "min_h", 26.0)
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	l.add_theme_constant_override("line_spacing", 0)
	ed._watch_themed(l, "colors", {"font_color": "muted"})
	return l

static func _browser_rail_btn(ed, text: String, fn: Callable,
		tooltip: String, primary: bool = false) -> Button:
	var b = ed._cta_btn(text, fn, tooltip) if primary \
		else ed._btn(text, fn, tooltip)
	# Only the primary action is raised; the rest are flat
	# rail actions with clear hover/pressed/focus boxes
	# on the chrome tone (Godot sidebar behaviour).
	if primary:
		ed._watch_themed(b, "cta")
	else:
		ed._watch_themed(b, "rail_btn")
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.y = ed._scaled(float(
		ed._style_metrics().rail_primary_h if primary
		else ed._style_metrics().rail_btn_h))
	ed._watch_geometry(b, "rail_primary_h" if primary
		else "rail_btn_h")
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return b

## Where keyboard focus lands in All Tables: the search box
## when tables exist, + New table in an empty project (the
## search box would be a dead first-use landing there:
## typing, Enter and Down would all do nothing).
static func _browser_landing_target(ed) -> Control:
	if ed._browser_cards.is_empty() and ed._browser_infos.is_empty() \
			and ed._browser_new_btn:
		return ed._browser_new_btn
	return ed._browser_search

## Show the browser, replacing the editor chrome. The open
## table is untouched behind it; Back (or Esc) returns.
static func show_table_browser(ed, explicit: bool = true) -> void:
	if not ed.browser_view:
		return
	if _commit_refused(ed): return  # stay on the bad cell, not the browser
	ed._browser_open = true
	ed._browser_explicit = explicit
	ed._browser_table_ref = ed.table
	_rebuild_browser_cards(ed)
	for chrome in ed._editor_chrome:
		(chrome as Control).visible = false
	ed.browser_view.visible = true
	ed._browser_note.text = ""
	ed._browser_note.visible = false
	ed._browser_back_btn.visible = ed._has_open_table
	if ed._has_open_table and ed.table:
		# Unsaved edits wait behind the browser: name them on
		# the way back (and the open card) so choosing another
		# table's discard prompt never arrives unexplained.
		ed._browser_back_btn.text = "← Back to %s%s" % [
			ed.table.table_name,
			" (unsaved)" if ed.dirty else ""]
		ed._browser_back_btn.tooltip_text = \
			"Return to %s%s (Esc) — nothing was discarded" % [
				ed.table.table_name,
				" (unsaved changes)" if ed.dirty else ""]
		# Floor = the label as themed, capped: no dead
		# empty stretch inside the button, no sliver.
		var back_font: Font = ed._browser_back_btn.get_theme_font(
			"font", "Button")
		if back_font:
			var back_w: float = back_font.get_string_size(
				ed._browser_back_btn.text,
				HORIZONTAL_ALIGNMENT_LEFT, -1.0,
				ed._ui_font_size()).x + ed._scaled(24.0)
			ed._browser_back_btn.custom_minimum_size.x = \
				clampf(back_w, ed._scaled(96.0),
					ed._scaled(230.0))
	_sync_browser_columns(ed)
	if explicit:
		_browser_landing_target(ed).grab_focus.call_deferred()

## Back to the grid: a table was created/opened/chosen.
static func _show_editor(ed) -> void:
	ed._browser_open = false
	ed._browser_explicit = false
	ed._has_open_table = true
	if ed.browser_view:
		ed.browser_view.visible = false
	for chrome in ed._editor_chrome:
		(chrome as Control).visible = true

static func _land_after_frames(ed) -> void:
	for i in 3:
		await ed.get_tree().process_frame
	_land_editor_focus(ed)

static func _land_editor_focus(ed) -> void:
	if not ed.is_visible_in_tree() or ed._any_dialog_open():
		return
	var owner = ed.get_viewport().gui_get_focus_owner() \
		if ed.is_inside_tree() else null
	if owner != null and ed.is_ancestor_of(owner) \
			and owner.is_visible_in_tree():
		return
	if ed._browser_open:
		var landing = _browser_landing_target(ed)
		if landing:
			landing.grab_focus()
		return
	if owner != null:
		owner.release_focus()
	if ed.table and (ed.table.columns.is_empty() \
			or ed.table.rows.is_empty()):
		ed._land_next_step()
	else:
		ed._restore_focus_after_dialog()

## Every csv_dialog use (import, merge, export) picks or
## writes anywhere on disk through the OS file dialog:
## imports come from Downloads/Desktop, exports go to a
## spreadsheet folder — the project-restricted Godot
## picker hid both. One configure door so no use can
## drift back to the embedded picker; pick/cancel resets
## the scope so it never leaks into the next use.
## Where an OS file pick starts: the folder of the last
## import/merge/export/open pick (remembered across
## sessions), else Documents, else Desktop. "" lets the
## OS choose when none of those exist.
static func _os_dialog_start_dir(ed) -> String:
	if ed._last_import_dir != "" \
			and DirAccess.dir_exists_absolute(ed._last_import_dir):
		return ed._last_import_dir
	for which in [OS.SYSTEM_DIR_DOCUMENTS,
			OS.SYSTEM_DIR_DESKTOP]:
		var dir := OS.get_system_dir(which)
		if dir != "" and DirAccess.dir_exists_absolute(dir):
			return dir
	return ""

static func _configure_csv_dialog(ed, mode: String, title: String,
		filters: Array, file_mode: int,
		current_file: String) -> void:
	ed.csv_mode = mode
	# file_mode first: its setter resets the title to
	# Godot's generic "Open a File" / "Save a File", so
	# every OS pick was titled that instead of e.g.
	# "Import file — CSV / JSON / Excel".
	ed.csv_dialog.file_mode = file_mode
	ed.csv_dialog.title = title
	ed.csv_dialog.filters = PackedStringArray(filters)
	ed.csv_dialog.access = FileDialog.ACCESS_FILESYSTEM
	ed.csv_dialog.use_native_dialog = true
	ed.csv_dialog.current_file = current_file
	# Inheriting whatever folder the previous dialog (or another app) left
	# behind would start each Merge/Export pick elsewhere; every OS pick
	# starts from the same remembered folder.
	var start_dir := _os_dialog_start_dir(ed)
	if start_dir != "":
		ed.csv_dialog.current_dir = start_dir

## Import action shared by the Import menu and the browser
## rail, so the two can never drift.
static func _configure_import_dialog(ed, kind: String) -> void:
	_configure_csv_dialog(ed, kind,
		"Import file — CSV / JSON / Excel" \
			if kind == "import_any" else \
			"Import JSON file" if kind == "import_json" else \
			"Import CSV file",
		["*.csv,*.json,*.yaml,*.yml,*.xml,*.html,*.toml,*.ini,*.cfg,*.properties,*.sql,*.lua,*.plist,*.gd,*.slk,*.dif,*.xlsx,*.ods ; CSV / JSON / YAML / XML / HTML / TOML / INI / SQL / Excel / ODS workbook"]
			if kind == "import_any"
			else ["*.json ; JSON"] if kind == "import_json"
			else ["*.csv ; CSV"],
		FileDialog.FILE_MODE_OPEN_FILE, "")
	var start_dir := _os_dialog_start_dir(ed)
	if start_dir != "":
		ed.csv_dialog.current_dir = start_dir

static func _reset_csv_dialog_scope(ed) -> void:
	if ed.csv_dialog:
		ed.csv_dialog.access = FileDialog.ACCESS_RESOURCES
		ed.csv_dialog.use_native_dialog = false
		ed.csv_dialog.title = ""

static func _popup_import(ed, kind: String) -> void:
	if ed._locked_refuse(
			"importing (it would replace the locked table)"):
		return
	ed._confirm_discard(func():
		_configure_import_dialog(ed, kind)
		ed.csv_dialog.popup_centered_ratio(0.6))

static func _note_browser_recent(ed, p: String) -> void:
	# Canonical identity: a variant spelling of a recent
	# file was a second recent (and a second card).
	p = EditorText._canonical_table_path(p)
	if p == "":
		return
	ed._browser_recent_paths = ed._browser_recent_paths.filter(
		func(rp): return EditorText._canonical_table_path(
			str(rp)) != p)
	ed._browser_recent_paths.push_front(p)
	ed._browser_recent_paths = ed._browser_recent_paths.slice(0, 12)
	ed._save_editor_prefs()

## Every DatumTable file in the project (addons/ and hidden
## folders skipped, so sample tables there are not counted
## as the user's data), in the chosen sort order. Bounded:
## at most 400 resource files sniffed, 120 rows shown.
static func _scan_project_tables(ed) -> Array:
	var found := {}
	var stack: Array = ["res://"]
	var visited := {}
	var sniffed := 0
	var capped := false
	while not stack.is_empty() and sniffed < 400:
		var dir_path := EditorText._canonical_table_path(
			str(stack.pop_back()))
		# Canonical folders visited once: a symlinked folder
		# listed its tables again under the link spelling
		# (a link cycle sniffed the same files under ever
		# longer spellings until the cap, claiming a
		# truncated scan over duplicates). A hard-linked /
		# bind-mounted folder is the same folder too.
		if visited.has(dir_path):
			continue
		var dup_dir := false
		for seen_dir in visited:
			if DatumText._same_file(str(seen_dir), dir_path):
				dup_dir = true
				break
		if dup_dir:
			continue
		visited[dir_path] = true
		var dir := DirAccess.open(dir_path)
		if dir == null:
			continue
		dir.list_dir_begin()
		var entry := dir.get_next()
		# The cap binds inside one folder too: a single directory with
		# thousands of resources would otherwise be sniffed whole, freezing
		# Project Tables open.
		while entry != "" and sniffed < 400:
			if not entry.begins_with(".") and not ".datum-tmp-" in entry:
				var full := dir_path.path_join(entry)
				if dir.current_is_dir():
					if entry != "addons":
						stack.append(full)
				elif entry.to_lower().ends_with(".tres") \
						or entry.to_lower().ends_with(".res") \
						or entry.to_lower().ends_with(".datum"):
					sniffed += 1
					# One card per file: a symlinked file (or
					# a hard-linked second name) is the table
					# already listed, not a twin card whose
					# open/delete forks from the first.
					var canon := EditorText._canonical_table_path(full)
					if not found.has(canon) \
							and not _is_hard_link_of_found(found, canon):
						var info = _browser_table_info(ed, canon)
						if not info.is_empty():
							found[canon] = info
			entry = dir.get_next()
		if entry != "":
			capped = true  # unscanned entries remain here
		dir.list_dir_end()
	# Recents outside the scan (another folder, user://)
	# still get their card while the file exists.
	for p in ed._browser_recent_paths:
		if ".datum-tmp-" in str(p):
			continue  # a save temp is never a table card
		# A recent stored under any variant spelling
		# (absolute, "//", linked folder, uid://) of a
		# scanned file is that card, not a second one.
		var canon := EditorText._canonical_table_path(str(p))
		if canon == "" or found.has(canon) \
				or _is_hard_link_of_found(found, canon):
			continue
		if FileAccess.file_exists(canon):
			var info = _browser_table_info(ed, canon)
			if not info.is_empty():
				found[canon] = info
	var out: Array = found.values()
	out.sort_custom(ed._browser_sort_less)
	# The caps above are real (400 files sniffed, 120 rows
	# shown): name them in the count/footer instead of
	# claiming "N tables in this project" over a partial
	# list a search can never complete.
	ed._browser_scan_total = out.size()
	ed._browser_scan_truncated = out.size() > 120 or capped \
		or (sniffed >= 400 and not stack.is_empty())
	return out.slice(0, 120)

## True when [canon] is a hard-linked second name of a
## file already in [found] (canonical spelling cannot
## fold those; same size + same inode can).
static func _is_hard_link_of_found(found: Dictionary,
		canon: String) -> bool:
	if not FileAccess.file_exists(canon):
		return false
	for kept in found:
		if FileAccess.file_exists(str(kept)) \
				and FileAccess.get_size(str(kept)) \
					== FileAccess.get_size(canon) \
				and DatumText._same_file(str(kept), canon):
			return true
	return false

static func _browser_table_info(ed, p: String) -> Dictionary:
	p = EditorText._canonical_table_path(p)
	if p.to_lower().ends_with(".tres"):
		var f := FileAccess.open(p, FileAccess.READ)
		if f == null:
			return {}
		var head := f.get_buffer(4096).get_string_from_utf8()
		if not head.contains('script_class="DatumTable"') \
				and not head.contains("datum_table.gd"):
			return {}
	var t = ed._load_table_file(p)
	if t == null:
		return {}
	var modified := int(FileAccess.get_modified_time(p))
	var recent_at := -1
	for i in ed._browser_recent_paths.size():
		if EditorText._canonical_table_path(
				str(ed._browser_recent_paths[i])) == p:
			recent_at = i
			break
	var shown_name = t.table_name \
		if t.table_name.strip_edges() != "" \
		else p.get_file().get_basename()
	return {
		"path": p,
		"name": shown_name,
		# Search haystack built once at scan: filtering
		# re-lowercased name+path for every card on
		# every keystroke.
		"hay": (shown_name + " " + p).to_lower(),
		"rows": t.rows.size(),
		"cols": t.columns.size(),
		"recent": recent_at >= 0,
		"recent_at": recent_at if recent_at >= 0 else 999,
		"modified": modified,
		"modified_text": _modified_text(modified),
	}

## File modified time as a local date-time for the list
## ("" when the file system reports none).
static func _modified_text(unix: int) -> String:
	if unix <= 0:
		return ""
	var bias := int(Time.get_time_zone_from_system()
		.get("bias", 0)) * 60
	var tbl := Time.get_datetime_dict_from_unix_time(unix + bias)
	return "%04d-%02d-%02d %02d:%02d" % [int(tbl.year),
		int(tbl.month), int(tbl.day), int(tbl.hour), int(tbl.minute)]

## The row list is one column, so Up/Down step one table;
## this only syncs the narrow-width toolbar state.

static func _sync_browser_columns(ed) -> void:
	ed._browser_columns = 1
	_sync_browser_narrow(ed)


static func _sync_browser_narrow(ed) -> void:
	# Narrow main-screen width: the count and the Sort by
	# caption yield first; search keeps a usable floor and
	# the toolbar actions stay reachable (they wrap by
	# row, never clip off the edge).
	if not ed.browser_view or ed.browser_view.size.x <= 0.0:
		return
	var w = ed.browser_view.size.x
	if ed._browser_count:
		ed._browser_count.visible = w >= ed._scaled(760.0)
	if ed._browser_sort_label:
		ed._browser_sort_label.visible = w >= ed._scaled(700.0)
	if ed._browser_sort_pick:
		ed._browser_sort_pick.clip_text = true
		ed._browser_sort_pick.custom_minimum_size.x = \
			0.0 if w >= ed._scaled(700.0) \
			else ed._scaled(120.0)

static func _rebuild_browser_cards(ed) -> void:
	if not ed._browser_list_rows:
		return
	ed._browser_infos = _scan_project_tables(ed)
	ed._browser_fingerprint = _table_fingerprint(ed)
	_render_browser_cards(ed)

## Names+mtimes of candidate table files only — the cheap
## change detector behind auto-update. No file is opened
## or loaded here; the real scan runs only on a change.
static func _table_fingerprint(ed) -> String:
	var parts: Array = []
	var stack: Array = ["res://"]
	var seen := 0
	while not stack.is_empty() and seen < 400:
		var dir_path := str(stack.pop_back())
		var dir := DirAccess.open(dir_path)
		if dir == null:
			continue
		dir.list_dir_begin()
		var entry := dir.get_next()
		while entry != "" and seen < 400:
			if not entry.begins_with(".") and not ".datum-tmp-" in entry:
				var full := dir_path.path_join(entry)
				if dir.current_is_dir():
					if entry != "addons":
						stack.append(full)
				elif entry.to_lower().ends_with(".tres") \
						or entry.to_lower().ends_with(".res") \
						or entry.to_lower().ends_with(".datum"):
					seen += 1
					parts.append(full + "@" +
						str(FileAccess.get_modified_time(full)))
			entry = dir.get_next()
		dir.list_dir_end()
	parts.sort()
	return "|".join(parts)

## Build the shown row controls from the sorted facts;
## search text and sort order survive a re-render.

static func _render_browser_cards(ed) -> void:
	if not ed._browser_list_rows:
		return
	# Rebuilding (auto-update, sort) frees the focused row;
	# remember which table had focus and land on its new
	# row. Focus elsewhere is never stolen.
	var focused_path := ""
	var owner = ed.get_viewport().gui_get_focus_owner() \
		if ed.is_inside_tree() else null
	for entry in ed._browser_cards:
		if owner != null and entry.card == owner:
			focused_path = str(entry.path)
			break
	for child in ed._browser_list_rows.get_children():
		(child as Control).visible = false
		child.queue_free()
	ed._browser_cards.clear()
	for info in ed._browser_infos:
		var ctrl = _browser_list_row(ed, info)
		ed._browser_list_rows.add_child(ctrl)
		var entry: Dictionary = (info as Dictionary).duplicate()
		entry["card"] = ctrl
		ed._browser_cards.append(entry)
	_filter_browser_cards(ed)
	if focused_path != "":
		var landed := false
		for entry in ed._browser_cards:
			if str(entry.path) == focused_path \
					and (entry.card as Control).visible:
				ed._browser_focus_card(entry.card)
				landed = true
				break
		if not landed:
			for entry in ed._browser_cards:
				if (entry.card as Control).visible:
					ed._browser_focus_card(entry.card)
					landed = true
					break
		if not landed:
			_browser_landing_target(ed).grab_focus()


static func _browser_card(ed, info: Dictionary) -> PanelContainer:
	# Returns the row, the one table presentation; the door
	# remains for callers.
	return _browser_list_row(ed, info)

static func _browser_list_label(ed, text: String, ratio: float,
		min_w: float, align: HorizontalAlignment,
		head: bool = false) -> Label:
	var l = ed._muted_label(text, 11) if head else Label.new()
	if not head:
		l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.horizontal_alignment = align
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.clip_text = true
	if ratio > 0.0:
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.size_flags_stretch_ratio = ratio
	if min_w > 0.0:
		l.custom_minimum_size.x = min_w
	if head:
		ed._watch_themed(l, "colors", {"font_color": "muted"})
	return l

## Full-width detail row: name / path / rows / columns.

static func _browser_list_row(ed, info: Dictionary) -> PanelContainer:
	var p := str(info.path)
	var is_current = ed._has_open_table \
		and EditorText._canonical_table_path(p) == ed.path
	var row := PanelContainer.new()
	row.custom_minimum_size.y = ed._scaled(
		float(ed._style_metrics().list_row_h))
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.focus_mode = Control.FOCUS_ALL
	row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	row.set_meta("datum_current", is_current)
	row.set_meta("datum_list", true)
	row.tooltip_text = ed._browser_item_tip(info, is_current)
	_style_browser_card(ed, row)
	ed._watch_themed(row, "card")
	var box := HBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ed._sep(box, 12.0)
	row.add_child(box)
	# Editor icon in a quiet tile, like a Godot dock row's
	# thumbnail. First name the editor theme actually
	# ships wins.
	var tile := PanelContainer.new()
	tile.custom_minimum_size = Vector2(ed._scaled(36.0),
		ed._scaled(36.0))
	tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ed._watch_themed(tile, "browser_tile")
	box.add_child(tile)
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(ed._scaled(20.0),
		ed._scaled(20.0))
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for icon_name in ["Grid", "Table", "Resource", "File"]:
		if ed.has_theme_icon(icon_name, "EditorIcons"):
			icon.texture = ed.get_theme_icon(
				icon_name, "EditorIcons")
			break
	tile.add_child(icon)
	# Name over path, the way Godot lists projects and
	# recent scenes: the name leads, the path whispers
	# under it, and the state is a small chip beside the
	# name instead of a suffix glued to it.
	var name_col := VBoxContainer.new()
	name_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_col.add_theme_constant_override("separation", 1)
	box.add_child(name_col)
	var name_row := HBoxContainer.new()
	name_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ed._sep(name_row, 8.0)
	name_col.add_child(name_row)
	var name_l = _browser_list_label(ed, str(info.name),
		0.0, 0.0, HORIZONTAL_ALIGNMENT_LEFT)
	name_l.add_theme_font_size_override("font_size",
		ed._ui_font_size() + ed._scaled_int(1.0))
	# clip_text collapses a Label's minimum width in a
	# row box (the name vanished, then truncated at a
	# measured floor the editor font outgrew): unclipped,
	# the label's own minimum is the full name. Only a
	# very long name clips, at a capped floor, so it
	# ellipsizes instead of pushing the chip and meta
	# off the row.
	if str(info.name).length() > 42:
		name_l.custom_minimum_size.x = ed._scaled(360.0)
	else:
		name_l.clip_text = false
		name_l.text_overrun_behavior = \
			TextServer.OVERRUN_NO_TRIMMING
	name_row.add_child(name_l)
	var chip_text := ""
	if is_current:
		chip_text = "Open now" \
			+ (" · Unsaved" if ed.dirty else "")
	elif bool(info.recent):
		chip_text = "Recent"
	if chip_text != "":
		var chip := PanelContainer.new()
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ed._watch_themed(chip,
			"browser_chip_open" if is_current
			else "browser_chip")
		var chip_l = ed._muted_label(chip_text, 10)
		chip_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ed._watch_themed(chip_l, "colors",
			{"font_color": "accent" if is_current
			else "muted"})
		chip.add_child(chip_l)
		name_row.add_child(chip)
	var path_l = _browser_list_label(ed, p, 0.0, 0.0,
		HORIZONTAL_ALIGNMENT_LEFT)
	path_l.add_theme_font_size_override("font_size",
		ed._scaled_int(11.0))
	path_l.add_theme_color_override("font_color", ed._pal().muted)
	ed._watch_themed(path_l, "colors", {"font_color": "muted"})
	name_col.add_child(path_l)
	box.add_child(_browser_list_label(ed, str(int(info.rows)), 0.0,
		ed._scaled(64.0), HORIZONTAL_ALIGNMENT_RIGHT))
	box.add_child(_browser_list_label(ed, str(int(info.cols)), 0.0,
		ed._scaled(72.0), HORIZONTAL_ALIGNMENT_RIGHT))
	var mod_l = _browser_list_label(ed,
		str(info.get("modified_text", "")), 0.0,
		ed._scaled(152.0), HORIZONTAL_ALIGNMENT_RIGHT)
	mod_l.add_theme_color_override("font_color", ed._pal().muted)
	ed._watch_themed(mod_l, "colors", {"font_color": "muted"})
	box.add_child(mod_l)
	_wire_browser_item(ed, row, p)
	return row

static func _wire_browser_item(ed, ctrl: PanelContainer, p: String) -> void:
	ctrl.mouse_entered.connect(func():
		ctrl.set_meta("datum_hover", true)
		ctrl.set_meta("datum_hot", true)
		_style_browser_card(ed, ctrl))
	ctrl.mouse_exited.connect(func():
		ctrl.set_meta("datum_hover", false)
		ctrl.set_meta("datum_hot", ctrl.has_focus())
		_style_browser_card(ed, ctrl))
	ctrl.focus_entered.connect(func():
		ctrl.set_meta("datum_hot", true)
		_style_browser_card(ed, ctrl))
	ctrl.focus_exited.connect(func():
		ctrl.set_meta("datum_hot",
			ctrl.get_global_rect().has_point(
				ctrl.get_global_mouse_position()))
		_style_browser_card(ed, ctrl))
	ctrl.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed \
				and event.button_index == MOUSE_BUTTON_RIGHT:
			# FileSystem muscle memory: right-click a table for Open /
			# Reveal / Copy path.
			ctrl.accept_event()
			ctrl.grab_focus()
			_open_browser_context(ed, p,
				ctrl.get_global_rect().position
				+ event.position)
		elif event is InputEventKey and event.pressed \
				and not event.echo \
				and not event.ctrl_pressed \
				and not event.alt_pressed \
				and not event.meta_pressed \
				and ((event.keycode == KEY_MENU \
						and not event.shift_pressed) \
					or (event.keycode == KEY_F10 \
						and event.shift_pressed)):
			ctrl.accept_event()
			var rect := ctrl.get_global_rect()
			_open_browser_context(ed, p,
				rect.position + Vector2(ed._scaled(8.0),
					rect.size.y))
		elif event is InputEventMouseButton and event.pressed \
				and event.button_index == MOUSE_BUTTON_LEFT:
			ctrl.accept_event()
			_open_browser_card(ed, p)
		elif event is InputEventKey and event.pressed \
				and not event.echo \
				and not event.ctrl_pressed \
				and not event.alt_pressed \
				and not event.shift_pressed \
				and not event.meta_pressed \
				and event.keycode in [
				KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
			ctrl.accept_event()
			_open_browser_card(ed, p)
		elif event is InputEventKey and event.pressed \
				and not event.ctrl_pressed \
				and not event.alt_pressed \
				and not event.shift_pressed \
				and not event.meta_pressed \
				and event.keycode in [KEY_HOME, KEY_END]:
			# Navigation keys repeat while held (below too):
			# the echo guard made holding Down walk exactly
			# one card, unlike the grid, the palette and the
			# texture picker. Enter/Space/Menu stay single.
			ctrl.accept_event()
			var visible_cards: Array = []
			for entry in ed._browser_cards:
				if (entry.card as Control).visible:
					visible_cards.append(entry.card)
			if not visible_cards.is_empty():
				ed._browser_focus_card(visible_cards[0]
					if event.keycode == KEY_HOME
					else visible_cards[-1])
		elif event is InputEventKey and event.pressed \
				and not event.ctrl_pressed \
				and not event.alt_pressed \
				and not event.shift_pressed \
				and not event.meta_pressed \
				and event.keycode in [
				KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN,
				KEY_PAGEDOWN, KEY_PAGEUP]:
			ctrl.accept_event()
			var step := 1
			if event.keycode in [KEY_LEFT, KEY_UP]:
				step = -1
			elif event.keycode in [KEY_PAGEDOWN, KEY_PAGEUP]:
				# A screenful at a time: arrowing through
				# a big project one row per press, with
				# Home/End the only faster keys, read as
				# no paging.
				step = 10 if event.keycode == KEY_PAGEDOWN \
					else -10
			if event.keycode == KEY_UP:
				# Down stepped from the search box onto the
				# tables; Up from the first row steps back
				# into it instead of clamping in place, so
				# the keyboard round trip needs no Ctrl+F.
				var vis: Array = []
				for entry in ed._browser_cards:
					if (entry.card as Control).visible:
						vis.append(entry.card)
				var first_row := 1
				if vis.find(ctrl) >= 0 \
						and vis.find(ctrl) < first_row:
					ed._browser_search.grab_focus()
					ed._browser_search.select_all()
					return
			ed._browser_move_focus(ctrl, step))

## Card/row box from the live palette: the sidebar (rail)
## surface at rest, so tables read as part of the rail
## family against the plainer main surface; hover and the
## currently open table get their own distinct fills, with
## an accent edge while hot/open. Zero hardcoded colours.

static func _style_browser_card(ed, card: PanelContainer) -> void:
	# Row look from the live editor theme, FileSystem-dock
	# style: transparent at rest on the dock surface, the
	# editor hover tint under the pointer, the editor
	# selection tint while focused, hairline under each
	# row, accent left edge on the open table. No card
	# fill, no shadow, no radius, no fixed colours.
	var pal = ed._pal()
	var hovered := bool(card.get_meta("datum_hover", false))
	var current := bool(card.get_meta("datum_current", false))
	var metrics: Dictionary = ed._style_metrics()
	var bg: Color = pal.selected if card.has_focus() \
		else pal.hover if hovered else Color(0, 0, 0, 0)
	var sb = ed._flat(bg, pal.border, 0, 0,
		Vector4(ed._scaled(float(metrics.list_pad_x)),
			ed._scaled(6.0),
			ed._scaled(float(metrics.list_pad_x)),
			ed._scaled(6.0)))
	sb.border_width_bottom = 1
	if current:
		sb.border_color = pal.accent
		sb.border_width_left = 2
		# Keep the text column aligned with its neighbours:
		# the accent edge takes its width from the padding.
		sb.content_margin_left = maxf(
			sb.content_margin_left - 2.0, 0.0)
	card.add_theme_stylebox_override("panel", sb)

static func _open_browser_card(ed, p: String) -> void:
	p = EditorText._canonical_table_path(p)
	if ed._has_open_table and p == ed.path:
		# _show_editor alone dropped focus to nothing (the
		# card that held it just hid); land back on the cell.
		ed._return_to_editor()
		return
	ed._confirm_discard(func(): ed.open_table(p))

## Card/row context menu: Godot's own PopupMenu, built
## once and reused. Reveal/Copy are the two things a
## table browser owes beside Open — finding the file in
## the FileSystem dock, and getting its res:// path into
## code without retyping it.
static func _open_browser_context(ed, p: String, at: Vector2) -> void:
	ed._browser_context_path = EditorText._canonical_table_path(p)
	if not ed._browser_menu:
		ed._browser_menu = PopupMenu.new()
		ed._browser_menu.add_item("Open", 0)
		ed._browser_menu.add_item("Reveal in FileSystem", 1)
		ed._browser_menu.add_item("Copy path", 2)
		ed._browser_menu.add_separator()
		ed._browser_menu.add_item("Delete table…", 3)
		ed._browser_menu.id_pressed.connect(ed._on_browser_context)
		ed.add_child(ed._browser_menu)
	ed._browser_menu.popup(Rect2i(Vector2i(at), Vector2i.ZERO))

static func _on_browser_context(ed, id: int) -> void:
	var p = ed._browser_context_path
	if p == "":
		return
	match id:
		0:
			_open_browser_card(ed, p)
		1:
			_reveal_browser_path(ed, p)
		2:
			# The one clipboard_set that skipped the guard
			# every report copy button has: on a display
			# server without a clipboard it claimed "Copied"
			# and the paste held whatever was there before.
			# _clipboard_ok already warned; re-say it naming
			# the path, so it can still be read off the
			# status bar (and its tooltip) by hand.
			if not ed._clipboard_ok():
				ed._say("⚠ Clipboard is not available in this display server — the path is %s." % p)
				return
			DisplayServer.clipboard_set(p)
			ed._say("Copied path %s — paste it anywhere." % p)
		3:
			_confirm_delete_table(ed, p)

static func _reveal_browser_path(ed, p: String) -> bool:
	if Engine.is_editor_hint():
		var ei = Engine.get_singleton("EditorInterface")
		if ei and ei.has_method("get_file_system_dock"):
			var dock = ei.get_file_system_dock()
			if dock and dock.has_method("navigate_to_path"):
				dock.navigate_to_path(p)
				ed._say("Showing %s in the FileSystem dock." % p)
				return true
	ed._say("⚠ Could not show %s in the FileSystem dock." % p)
	return false

static func _filter_browser_cards(ed) -> void:
	if not ed._browser_search:
		return
	# A no-match note names the query that produced it;
	# once the search changes it is stale instructions
	# over cards that may all be back.
	if ed._browser_note and ed._browser_note.visible \
			and ed._browser_note.text.begins_with(
				"⚠ No match to open"):
		ed._browser_note.text = ""
		ed._browser_note.visible = false
	var q = EditorText._normalize_search(
		ed._browser_search.text.strip_edges())
	# Every word must match name or path: "weap tres" and
	# "data items" find their table, where one exact
	# substring across name+path matched nothing.
	var words = q.split(" ", false)
	# Capture before hiding anything: Godot releases focus
	# the moment the focused card hides, so asking afterwards
	# finds no owner and the rescue below never runs.
	var owner = ed.get_viewport().gui_get_focus_owner() \
		if ed.is_inside_tree() else null
	var shown := 0
	for entry in ed._browser_cards:
		var hay = EditorText._normalize_search(
			str(entry.get("hay", "")) \
			if str(entry.get("hay", "")) != "" else \
			str(entry.name) + " " + str(entry.path))
		var hit := true
		for w in words:
			if not hay.contains(w):
				hit = false
				break
		(entry.card as Control).visible = hit
		if hit:
			shown += 1
	# Filtering from a scrolled-down view would leave the matches above the
	# viewport: a blank screen that would read as "no results" while the
	# count said otherwise. Only a query change scrolls top, though:
	# sort/view/refresh re-filter with the same query and would otherwise
	# yank a scrolled-down user (and their focused row) to the top.
	if ed._browser_scroll and q != ed._browser_last_query:
		ed._browser_scroll.scroll_vertical = 0
	ed._browser_last_query = q
	# A focused card the filter just hid kept focus while
	# invisible: arrows/Enter acted on a hidden table.
	# Land on the first shown card, or back in search when
	# nothing matches. Typing in search is untouched (the
	# search box owns focus then, not a card).
	if owner != null:
		for entry in ed._browser_cards:
			if entry.card == owner \
					and not (entry.card as Control).visible:
				var landed := false
				for shown_entry in ed._browser_cards:
					if (shown_entry.card as Control).visible:
						ed._browser_focus_card(shown_entry.card)
						landed = true
						break
				if not landed:
					_browser_landing_target(ed).grab_focus()
				break
	var cap_note := " \u00b7 first 120 shown (list capped)" \
		if ed._browser_scan_truncated else ""
	ed._browser_count.text = ("%d of %d %s" % [shown,
		ed._browser_cards.size(),
		"table" if ed._browser_cards.size() == 1 else "tables"] \
		if q != "" else \
		"1 table in this project" \
		if ed._browser_cards.size() == 1 else \
		"%d tables in this project" % ed._browser_cards.size()) \
		+ cap_note
	# No dangling Name/Rows/Columns header over an empty
	# list (no-match search, empty project): the centered
	# empty state takes the body instead.
	if ed._browser_list_box:
		ed._browser_list_box.visible = shown > 0
	if ed._browser_scroll:
		ed._browser_scroll.visible = shown > 0
	if ed._browser_empty_box:
		ed._browser_empty_box.visible = shown == 0
	ed._browser_empty.visible = shown == 0
	if ed._browser_empty_title:
		ed._browser_empty_title.text = \
			"No tables match" if q != "" else "No tables yet"
	if ed._browser_empty_icon:
		for icon_name in (["Search"] if q != "" else
				["Grid", "Table", "Resource"]):
			if ed.has_theme_icon(icon_name, "EditorIcons"):
				ed._browser_empty_icon.texture = \
					ed.get_theme_icon(icon_name, "EditorIcons")
				break
	# Bound the echoed query: a pasted 20k search flooded
	# the empty-state label whole.
	var shown_q: String = ed._browser_search.text.strip_edges()
	if shown_q.length() > 80:
		shown_q = shown_q.left(79) + "…"
	ed._browser_empty.text = \
		"Nothing matches \"%s\". Clear the search to see all %d %s." \
			% [shown_q,
			ed._browser_cards.size(),
			ed._plural(ed._browser_cards.size(),
				"table", "tables")] if q != "" else \
		"Create a table, or import one from CSV, JSON or XLSX. Tables you save in this project appear here."
	if ed._browser_clear_btn:
		# Only when the search itself is the trap; an empty
		# project needs the create/import actions instead.
		ed._browser_clear_btn.visible = shown == 0 \
			and not ed._browser_cards.is_empty()
	if ed._browser_empty_actions:
		ed._browser_empty_actions.visible = shown == 0 \
			and ed._browser_cards.is_empty()
	if ed._browser_msg_margin:
		ed._browser_msg_margin.visible = \
			ed._browser_note != null \
			and ed._browser_note.visible
	if ed._browser_footer_total:
		var total_rows := 0
		for entry in ed._browser_cards:
			total_rows += int(entry.get("rows", 0))
		ed._browser_footer_total.text = \
			("%d %s \u00b7 %d %s total" % [
			ed._browser_cards.size(),
			ed._plural(ed._browser_cards.size(),
				"table", "tables"),
			total_rows,
			ed._plural(total_rows, "row", "rows")]) + cap_note
	_sync_browser_dead_controls(ed)

## Dynamic menu state: Bulk's scope, Filter's count, the Invalid-only check,
## Save/Reload wording and the dirty mark on File. Synced on every
## refresh/pager update and again as a menu opens, so the label a first-time
## user reads before clicking already names what will happen (the menu item
## itself carries Bulk's scope). Blank start: no sample schema to delete
## first. The grid's empty state (Add Column) takes it from here.
## starting_columns (from the New Table dialog, pre-validated there) seed
## the schema only — still zero rows.
static func _new_blank_table(ed, table_name: String = "Table",
		starting_columns: Array = [],
		schema_columns: Array = []) -> void:
	ed.EditorNewTable._new_blank_table(ed, table_name,
		starting_columns,
		Callable(ed, "_reset_state"),
		func(t: DatumTable, p: String, d: bool):
			ed.table = t; ed.path = p; ed.dirty = d,
		Callable(ed, "_show_editor"),
		Callable(ed, "refresh"), Callable(ed, "_say"),
		Callable(ed, "_land_next_step"), schema_columns)

## One menu action's grey state + reason in one call: the
## palette harvests the tooltip as its keywords, so a
## action without one was unsearchable there and its grey
## state unexplained in both places.
static func _menu_door(ed, pop: PopupMenu, id: int, disabled: bool,
		tip: String) -> void:
	var i := pop.get_item_index(id)
	if i < 0:
		return
	pop.set_item_disabled(i, disabled)
	pop.set_item_tooltip(i, tip)


## Files that belong to a table file and go with it when
## the table is deleted: the table itself, its .uid
## sidecar, and the generated row class / id enum beside
## it (<stem>_row.gd / <stem>_id.gd) — but only when that
## file really is Datum-generated FOR THIS table file.
## The marker alone was not enough: weapons.tres beside a
## weapons.datum twin (or a copied class) deleted the row
## class the surviving table still used, because the
## recorded Datum-Source path was never read. A generated
## file with no source marker (pre-marker / unsaved table)
## keeps the old stem rule. Nothing else is ever touched.
static func _generated_for_table(candidate: String,
		p: String) -> bool:
	if not FileAccess.file_exists(candidate):
		return false
	var head := FileAccess.get_file_as_string(candidate) \
		.substr(0, 1024)
	if not (head.begins_with("# Generated by Datum")
			or head.begins_with("# Generated by Datum")):
		return false
	for line in head.split("\n"):
		var t := line.strip_edges()
		if t.begins_with("# Datum-Source:"):
			var text := t.trim_prefix("# Datum-Source:") \
				.strip_edges()
			var parsed: Variant = JSON.parse_string(text)
			if parsed is String and str(parsed) != "":
				return EditorText._canonical_table_path(
					str(parsed)) \
					== EditorText._canonical_table_path(p)
			return true
		if t != "" and not t.begins_with("#"):
			break
	return true

static func _table_companions(p: String) -> Array:
	var out: Array = [p]
	if FileAccess.file_exists(p + ".uid"):
		out.append(p + ".uid")
	var dir := p.get_base_dir()
	var stem := p.get_file().get_basename()
	for suffix in ["_row.gd", "_id.gd"]:
		var gen := dir.path_join(stem + suffix)
		if _generated_for_table(gen, p):
			out.append(gen)
			if FileAccess.file_exists(gen + ".uid"):
				out.append(gen + ".uid")
	return out

## Built with the editor's other confirmations (see
## datum_editor.gd) so the dialog joins _all_dialogs before
## styling, the keyboard guard, cancel-focus wiring and
## the table-swap hide are derived from that registry.
## Cancel lands back on the card it was opened from.
static func _build_delete_table_dialog(ed) -> void:
	ed._browser_delete_dialog = ConfirmationDialog.new()
	ed._browser_delete_dialog.title = "Delete table"
	ed._browser_delete_dialog.ok_button_text = "Delete"
	ed._browser_delete_dialog.cancel_button_text = "Keep"
	ed._browser_delete_dialog.confirmed.connect(
		func(): _delete_table(ed, ed._browser_delete_path))
	ed._browser_delete_dialog.canceled.connect(
		func(): _focus_browser_card(ed,
			ed._browser_delete_path))
	ed.add_child(ed._browser_delete_dialog)

## Focus the visible card for [p]; the browser landing
## (search / + New Table) when it is gone or filtered out.
static func _focus_browser_card(ed, p: String) -> void:
	for entry in ed._browser_cards:
		if EditorText._canonical_table_path(
				str(entry.get("path", ""))) \
				== EditorText._canonical_table_path(p) \
				and (entry.card as Control).visible:
			ed._browser_focus_card(entry.card)
			return
	var landing = _browser_landing_target(ed)
	if landing:
		landing.grab_focus.call_deferred()

static func _confirm_delete_table(ed, p: String) -> void:
	p = EditorText._canonical_table_path(p)
	if p == "" or not FileAccess.file_exists(p):
		ed._say("⚠ That table file is already gone.")
		_rebuild_browser_cards(ed)
		return
	if not ed._browser_delete_dialog:
		_build_delete_table_dialog(ed)
		ed._style_dialogs()
	# Exclusive sequencing like every other dialog: another
	# dialog still fading out owns the parent window, and
	# popping into it errors and leaves this one non-modal.
	for d in ed._all_dialogs():
		if d and d != ed._browser_delete_dialog \
				and (d as Window).visible:
			ed._after_dialog_hidden(d,
				func(): _confirm_delete_table(ed, p))
			return
	ed._browser_delete_path = p
	var files := _table_companions(p)
	var lines: Array = []
	for f in files:
		lines.append("• " + str(f))
	var text := "Delete this table and its files?\n\n" \
		+ "\n".join(lines)
	if ed.path == p and ed.dirty:
		# The open table's unsaved edits die with the file;
		# the old text never said so.
		text += "\n\nThis table is open with unsaved changes — they will be lost too."
	elif ed.path == p:
		text += "\n\nThis table is open — deleting it closes it."
	text += "\n\nThis cannot be undone from Datum."
	ed._browser_delete_dialog.dialog_text = text
	ed._browser_delete_dialog.reset_size()
	ed._browser_delete_dialog.popup_centered()
	# AcceptDialog focuses its OK button — here that is the
	# irreversible Delete, so a reflexive Enter deleted the
	# table. Land on Keep, like Discard lands on Save.
	ed._browser_delete_dialog.get_cancel_button() \
		.grab_focus.call_deferred()

static func _delete_table(ed, p: String) -> void:
	# Canonical, so deleting the open table closes it
	# whatever spelling either side arrived by — the
	# variant-spelled open table otherwise stayed as a
	# dirty ghost Ctrl+S resurrected over the deletion.
	p = EditorText._canonical_table_path(p)
	if p == "":
		return
	# Re-derive companions at delete time and re-check the
	# table file still exists: the confirm may have sat
	# open while files changed underneath it.
	if not FileAccess.file_exists(p):
		ed._say("⚠ That table file is already gone.")
		_rebuild_browser_cards(ed)
		return
	var files := _table_companions(p)
	# The table file goes first, alone: when it cannot be
	# removed (locked on Windows) the old order had already
	# deleted its row class, erased its recents/prefs and
	# closed the open table, then reported "Deleted ...
	# but could not remove" over a table that still exists.
	if DirAccess.remove_absolute(p) != OK \
			and FileAccess.file_exists(p):
		ed._say("⚠ Could not delete %s — nothing was removed. "
			% p + "Close whatever holds it and try again.")
		_rebuild_browser_cards(ed)
		return
	var failed: Array = []
	for f in files:
		if str(f) == p:
			continue
		if DirAccess.remove_absolute(str(f)) != OK \
				and FileAccess.file_exists(str(f)):
			failed.append(str(f))
	ed._browser_recent_paths = ed._browser_recent_paths.filter(
		func(rp): return EditorText._canonical_table_path(
			str(rp)) != p)
	# Per-path prefs die with the table: a new table saved
	# at this path later inherited the deleted one's merge
	# source (Re-merge then merged the old file into it),
	# lock, conditional rules and column widths.
	for by_path in [ed._widths_by_path, ed._locked_by_path,
			ed._cond_rules_by_path, ed._merge_source_by_path]:
		for k in by_path.keys():
			if EditorText._canonical_table_path(str(k)) == p:
				by_path.erase(k)
	ed._save_editor_prefs()
	if ed.path == p:
		# The open table just went: land on a fresh blank
		# behind the browser, never a dirty ghost pointing
		# at a deleted file (Ctrl+S would resurrect it).
		ed._new_blank_table()
		show_table_browser(ed)
	if Engine.is_editor_hint():
		var ei = Engine.get_singleton("EditorInterface")
		if ei and ei.has_method("get_resource_filesystem"):
			var fs = ei.get_resource_filesystem()
			if fs and fs.has_method("scan"):
				fs.scan()
	_rebuild_browser_cards(ed)
	if ed._browser_open:
		# The card that held focus just went; land on the
		# first remaining card (or the landing control) once
		# the confirm has finished hiding — grabbing main-
		# window focus under its exclusive fade is refused.
		var land := func():
			if not ed._browser_open:
				return
			for entry in ed._browser_cards:
				if (entry.card as Control).visible:
					ed._browser_focus_card(entry.card)
					return
			_focus_browser_card(ed, "")
		if ed._browser_delete_dialog \
				and ed._browser_delete_dialog.visible:
			ed._after_dialog_hidden(
				ed._browser_delete_dialog, land)
		else:
			land.call_deferred()
	if failed.is_empty():
		ed._say("Deleted %s (%d file%s)." % [p, files.size(),
			"s" if files.size() != 1 else ""])
	else:
		ed._say("⚠ Deleted %s but could not remove: %s" \
			% [p, ", ".join(failed)])
