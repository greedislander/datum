@tool
extends RefCounted
## Toolbar menu bar: building one native PopupMenu menu
## (File/Import/Export/Edit/Analyze), syncing every
## menu's dynamic labels, disabled/checked state and
## tooltips (_sync_menus), the menu-bar hover-switch
## between sibling menus, the open menu's lit button
## style, the per-frame pointer poll while a menu is
## open, and the click guard after a hover switch.
## Static — the older helpers take the editor state they
## read or replace (the menu set, the open/switched-to
## buttons, the switching flag and switch time) and the
## editor actions they call back into (themed-control
## registration, scaling, menu sync, palette/stylebox
## helpers) explicitly; _sync_menus takes the editor as
## host, since it reads most of its state (menus, table,
## selection, filter/category/conditional rules, locked,
## dirty, path) and calls back into its scope, plural,
## menu-door and toolbar-label helpers. Either way
## datum_editor.gd's same-name wrappers are the doors, and
## the host control carries set_process and the pointer
## position. Menus stay Godot's own MenuButton/
## PopupMenu — no custom popup is drawn here.

const EditorText := preload("datum_editor_text.gd")

## One toolbar menu: items are [text, Callable] or ["-", null]
## for a separator. Dynamic items (Bulk scope, Filter count,
## Invalid-only check, Save/Reload state) sync in _sync_menus()
## by item id, so every old toolbar action stays reachable
## without a row of boxed buttons competing for space.
static func _menu(text: String, tooltip: String, items: Array,
		watch_themed: Callable, scaled: Callable,
		sync_menus: Callable) -> MenuButton:
	var mb := MenuButton.new(); mb.text = text
	mb.flat = false  # MenuButton defaults flat: no hover box ever paints
	# Click opens; once one menu is open, hovering a sibling
	# switches to it (Godot/Unreal menu-bar behaviour, wired
	# in _wire_menu_bar). Hover feedback must read at a
	# glance —
	# the derived theme's hover tint was near-invisible on
	# the toolbar surface, so menus take the pressed step.
	watch_themed.call(mb, "menu_btn")
	mb.tooltip_text = tooltip
	mb.custom_minimum_size.y = scaled.call(28.0)
	var pop := mb.get_popup()
	var by_id := {}
	var next_id := 0
	for i in items.size():
		if str(items[i][0]) == "-":
			pop.add_separator()
			next_id += 1
		else:
			# An item may carry an explicit id as its third
			# element: actions inserted mid-menu (XLSX /
			# relationships) must not renumber the ids
			# _sync_menus and headless tests already key on,
			# so an explicit-id item consumes no id slot.
			var explicit := (items[i] as Array).size() > 2
			var item_id := int(items[i][2]) if explicit \
				else next_id
			if not explicit:
				next_id += 1
			pop.add_item(str(items[i][0]), item_id)
			by_id[item_id] = items[i][1]
	# Native PopupMenu, instant like Godot menus:
	# no slide/custom appear animation.
	pop.id_pressed.connect(func(id):
		var fn: Variant = by_id.get(id)
		if fn is Callable and (fn as Callable).is_valid():
			(fn as Callable).call())
	pop.about_to_popup.connect(func(): sync_menus.call(-1, true))
	return mb

## Import/Export keep their own menus (whole-file actions).
static func _file_menu(text: String, tooltip: String, items: Array,
		watch_themed: Callable, scaled: Callable,
		sync_menus: Callable) -> MenuButton:
	return _menu(text, tooltip, items, watch_themed, scaled,
		sync_menus)

## Menu-bar hover-switch: a menu opens on click only, but
## while one is open, hovering a sibling menu swaps to it
## (Godot's own menu bar, Unreal's). The swap hides the old
## popup and shows the new one at its final position in the
## same frame — the appear slide is skipped for the swapped
## menu, so there is no gap or black flash between them.
## Clicking the open menu, Esc, or clicking elsewhere closes
## as before (popup_hide clears the open state).
static func _wire_menu_bar(host: Control, menus: Array,
		set_menu_bar: Callable, set_open_btn: Callable,
		get_open_btn: Callable, get_switching: Callable,
		set_menu_open_style: Callable,
		menu_hover_switch: Callable,
		menu_click_guard: Callable) -> void:
	set_menu_bar.call(menus)
	host.set_process(false)  # _process polls only while a menu is open
	for mb in menus:
		var btn := mb as MenuButton
		# Godot's own menu-bar switch: while a sibling
		# popup is open (and holding the mouse grab, so
		# mouse_entered on this button may never fire),
		# hovering this button swaps the popup to it.
		# The mouse_entered handler below stays as the
		# embedded-subwindow fallback; whichever runs
		# first wins and the other sees its own menu
		# already open.
		btn.switch_on_hover = true
		var pop := btn.get_popup()
		pop.about_to_popup.connect(func():
			set_open_btn.call(btn)
			set_menu_open_style.call(btn, true)
			host.set_process(true))
		pop.popup_hide.connect(func():
			set_menu_open_style.call(btn, false)
			if get_open_btn.call() == btn and not get_switching.call():
				set_open_btn.call(null)
				host.set_process(false))
		btn.mouse_entered.connect(
			func(): menu_hover_switch.call(btn))
		# Left/Right while a menu is open swaps to the
		# sibling menu (Godot's own menu bar). These menus
		# have no submenus, so the arrows have no other
		# job here; without this the keyboard user was
		# stuck in the first menu they opened.
		pop.window_input.connect(func(event):
			if event is InputEventKey and event.pressed \
					and not event.echo \
					and not event.ctrl_pressed \
					and not event.alt_pressed \
					and not event.shift_pressed \
					and not event.meta_pressed \
					and get_open_btn.call() == btn \
					and event.keycode in [KEY_LEFT, KEY_RIGHT]:
				var idx := menus.find(btn)
				if idx >= 0 and menus.size() > 1:
					var step := 1 if event.keycode == KEY_RIGHT else -1
					var next_btn: MenuButton = menus[
						(idx + step + menus.size()) % menus.size()]
					pop.get_viewport().set_input_as_handled()
					menu_hover_switch.call(next_btn)
					# Highlight the first enabled item so
					# Up/Down/Enter continue from the top,
					# as in Godot's menu bar.
					var npop := next_btn.get_popup()
					if npop.has_method("set_focused_item"):
						for i in npop.item_count:
							if not npop.is_item_separator(i) \
									and not npop.is_item_disabled(i):
								npop.set_focused_item(i)
								break)
		btn.button_down.connect(
			func(): menu_click_guard.call(btn))

static func _menu_hover_switch(btn: MenuButton,
		get_open_btn: Callable, set_open_btn: Callable,
		set_switching: Callable, set_switched_to: Callable,
		set_switched_at: Callable) -> void:
	var open_btn: MenuButton = get_open_btn.call()
	if open_btn == null or open_btn == btn:
		return
	if not open_btn.get_popup().visible:
		set_open_btn.call(null)
		return
	set_switching.call(true)
	btn.get_popup().set_meta("datum_skip_appear", true)
	open_btn.get_popup().hide()
	set_open_btn.call(btn)
	set_switched_to.call(btn)
	set_switched_at.call(Time.get_ticks_msec())
	btn.show_popup()
	set_switching.call(false)

## The open menu's button stays lit while its popup is up.
## MenuButton is not a toggle, so its pressed style never
## shows for a popup opened by click — the bar gave no
## sign which menu was open once the pointer moved into
## the popup. Same tint/margins as hover, so no text shift.
static func _set_menu_open_style(btn: MenuButton, on: bool,
		scaled: Callable, pal_fn: Callable, flat: Callable,
		button_radius: Callable) -> void:
	if btn == null or not is_instance_valid(btn):
		return
	if on:
		var mm := Vector4(scaled.call(8.0), scaled.call(4.0),
				scaled.call(8.0), scaled.call(4.0))
		var pal: Dictionary = pal_fn.call()
		var lit: Color = pal.pressed
		lit = lit.lightened(0.16) \
			if (pal.surface as Color).get_luminance() < 0.5 \
			else lit.darkened(0.16)
		btn.add_theme_stylebox_override("normal",
			flat.call(lit, (pal.border as Color).lerp(
				Color(pal.text, 1.0), 0.35),
				1, button_radius.call(), mm))
	else:
		btn.remove_theme_stylebox_override("normal")

## Hover-switch cannot rely on mouse_entered or
## switch_on_hover alone: an open PopupMenu holds the
## mouse grab, so the main window may never see the
## pointer cross a sibling button (measured in the real
## editor: warp to Edit, File stayed open). While a menu
## is open, poll the pointer position each frame and
## switch when it is over a sibling — the same result
## Godot's and Unreal's menu bars give, grab or not.
## Process is off whenever no menu is open.
static func _process(host: Control, _delta: float,
		get_open_btn: Callable, get_menu_bar: Callable,
		menu_hover_switch: Callable) -> void:
	var open_btn: MenuButton = get_open_btn.call()
	if open_btn == null \
			or not is_instance_valid(open_btn) \
			or not open_btn.get_popup().visible:
		host.set_process(false)
		return
	var pos := host.get_global_mouse_position()
	for mb in get_menu_bar.call():
		var btn := mb as MenuButton
		if btn != null and btn != open_btn \
				and btn.is_visible_in_tree() \
				and btn.get_global_rect().has_point(pos):
			menu_hover_switch.call(btn)
			return

## A click aimed at a sibling menu crosses its hover first,
## which already switched to it; MenuButton would then read
## that same click as "close the open menu". A press within
## a beat of the switch reopens instead of closing — a
## deliberate click-to-close after reading the menu lands
## well past the guard.
static func _menu_click_guard(btn: MenuButton,
		get_switched_to: Callable, set_switched_to: Callable,
		get_switched_at: Callable,
		set_open_btn: Callable) -> void:
	if get_switched_to.call() == btn \
			and Time.get_ticks_msec() - int(get_switched_at.call()) < 300:
		set_switched_to.call(null)
		(func():
			if is_instance_valid(btn) \
					and not btn.get_popup().visible:
				btn.get_popup().set_meta(
					"datum_skip_appear", true)
				set_open_btn.call(btn)
				btn.show_popup()).call_deferred()

## deep=true only when a menu is about to open or the
## palette harvests the actions: the Invalid-only state
## needs a whole-table validation scan, and _sync_menus
## also runs on every refresh (via the pager), where
## that scan per edit would tax big tables for an action
## nobody is looking at. The cached scan is reused
## whenever it is already fresh.
static func _sync_menus(ed, filtered: int = -1, deep: bool = false) -> void:
	if filtered < 0 and ed.table:
		filtered = ed._filtered_rows().size()
	if ed.file_menu:
		# Reserve the dirty star's room up front: the first edit (and every
		# save) would otherwise shift the whole toolbar sideways as "File ▾"
		# gained/lost its *.
		ed._reserve_count_width(ed.file_menu, "File * ▾")
		ed._apply_toolbar_labels()  # File label honours compaction
		var pop: PopupMenu = ed.file_menu.get_popup()
		# File ids: New 0, Open 2, Save 3, Save As 4,
		# Reload 5, Duplicate 7, Rename 8, Lock 10. (Ids 1/96
		# are retired, never reused: renumbering would shift
		# every sync below onto the wrong item.)
		var save_i: int = pop.get_item_index(3)
		pop.set_item_text(save_i,
			"Save")
		pop.set_item_tooltip(save_i,
			"Save As… — this table has no file yet (Ctrl+S)" if ed.path.is_empty()
			else "Save unsaved changes to %s (Ctrl+S)" % ed.path if ed.dirty
			else "Saved to %s — no unsaved changes (Ctrl+S saves again)" % ed.path)
		var reload_i: int = pop.get_item_index(5)
		# Revert-unsaved is Reload with a discard confirm; name
		# it for what the user wants while dirty, Reload while
		# clean (picking up external edits).
		pop.set_item_text(reload_i,
			"Revert unsaved changes (Reload)" if ed.dirty
			else "Reload from file")
		pop.set_item_disabled(reload_i, ed.path.is_empty())
		pop.set_item_tooltip(reload_i,
			"Workspace is locked — unlock to reload the table" if ed.locked
			else "Reload needs a saved file first — Save this table, then Reload re-reads it"
			if ed.path.is_empty() else
			"Discard unsaved changes and re-read %s (asks first; rows changed since the last save carry a ●)" % ed.path
			if ed.dirty else
			"Reload this table from its file; picks up edits made outside this screen")
		ed._menu_door(pop, 95, false,
			"Table browser: every table in this project as searchable row list, plus New / Open / Import — the open table waits behind it, unsaved edits included")
		ed._menu_door(pop, 0, false,
			"Name it, optionally add starting columns (or leave blank), then add rows (asks first if this table has unsaved changes; Ctrl+S saves)")
		ed._menu_door(pop, 2, false,
			"Open a table .tres/.res/.datum from disk (asks first if this table has unsaved changes)")
		ed._menu_door(pop, 4, false,
			"Save a copy of this table to a new .tres/.res/.datum file; editing continues on that file (.datum = checksummed binary for shipping)")
		ed._menu_door(pop, 7, ed.locked,
			"Workspace is locked — unlock to duplicate the table" if ed.locked
			else "Switch to an unsaved copy of this table (schema + rows); the original file is untouched")
		ed._menu_door(pop, 10, false,
			"Unlock the workspace and edit again" if ed.locked
			else "Lock the workspace: viewing, search, sort (view order) and export keep working; every edit is refused until unlocked")
	if ed.edit_menu:
		var pop: PopupMenu = ed.edit_menu.get_popup()
		var bulk_i: int = pop.get_item_index(5)
		var scope_reason: String = ed._scope_empty_reason(filtered)
		var no_cols: bool = ed.table == null or ed.table.columns.is_empty()
		pop.set_item_disabled(bulk_i,
			ed.locked or no_cols or scope_reason != "")
		if not ed.selected.is_empty():
			pop.set_item_text(bulk_i, "Bulk edit (%d selected)…" % ed.selected.size())
			pop.set_item_tooltip(bulk_i,
				"Workspace is locked — unlock to bulk-edit" if ed.locked
				else "No columns yet — add a column before bulk editing" if no_cols
				else "Edit one column on the %d selected %s: set, add, scale by %%, reset, formula — validated, one undo. Clear the selection to bulk-edit the shown rows instead." % [ed.selected.size(), ed._plural(ed.selected.size(), "row", "rows")])
		else:
			pop.set_item_text(bulk_i, "Bulk edit (%d shown)…" % maxi(filtered, 0))
			pop.set_item_tooltip(bulk_i,
				"Workspace is locked — unlock to bulk-edit" if ed.locked
				else "No columns yet — add a column before bulk editing" if no_cols
				else scope_reason if scope_reason != ""
				else "Edit one column on the %d shown %s (search/filter view): set, add, scale by %%, reset, formula — validated, one undo. Check rows first to bulk-edit only those." % [maxi(filtered, 0), ed._plural(maxi(filtered, 0), "row", "rows")])
		var copy_i: int = pop.get_item_index(2)
		pop.set_item_disabled(copy_i, scope_reason != "")
		pop.set_item_tooltip(copy_i,
			scope_reason if scope_reason != ""
			else "Copy the %d selected %s as TSV (Ctrl+C); paste into a spreadsheet" % [ed.selected.size(), ed._plural(ed.selected.size(), "row", "rows")]
			if not ed.selected.is_empty()
			else "Copy every shown row as TSV (Ctrl+C) — check rows first to copy only those; paste into a spreadsheet")
		# Cut is selection-only (unlike Copy it never takes the whole view)
		# and deletes, so it greys while locked or with nothing selected —
		# it would otherwise stay live and tooltip-less, refusing only after
		# the click (and unsearchable in the palette, which harvests
		# tooltips as keywords).
		ed._menu_door(pop, 95,
			ed.locked or ed.selected.is_empty(),
			"Workspace is locked — unlock to cut rows" if ed.locked
			else "Select rows first — Cut TSV copies the selected rows, then deletes them (Ctrl+X; Ctrl+A selects all shown)"
			if ed.selected.is_empty()
			else "Cut the %d selected %s as TSV (Ctrl+X): copy, then delete — Ctrl+V pastes them back, one Undo restores them" % [ed.selected.size(), ed._plural(ed.selected.size(), "row", "rows")])
		pop.set_item_text(pop.get_item_index(7),
			"Filter…" if ed.filter_conditions.is_empty()
			else "Filter (%d)…" % ed.filter_conditions.size())
		ed._menu_door(pop, 7, false,
			"Filter rows by column conditions (damage > 10, rarity = epic…); view only — Copy/Bulk/Select shown use the shown rows"
			if ed.filter_conditions.is_empty() else
			"%d filter %s narrowing the view — edit or clear them here (view only)" % [ed.filter_conditions.size(), ed._plural(ed.filter_conditions.size(), "condition", "conditions")])
		var inv_i: int = pop.get_item_index(8)
		pop.set_item_checked(inv_i, ed.invalid_only)
		# Parity with the Validation report's Show invalid
		# only : on a clean table this action filtered
		# to zero rows and read as a broken click. The scan
		# runs deep (menu-open/palette) or reuses the fresh
		# cache; a plain refresh sync leaves the last known
		# state instead of validating the whole table.
		var inv_key: String = "%d|%d|%d|%d" % [ed.table.get_instance_id(),
			ed._data_version, ed.table.rows.size(),
			ed.table.columns.size()] if ed.table else ""
		if ed.invalid_only:
			ed._menu_door(pop, 8, false,
				"Show every row again (invalid-only view is on)")
		elif ed.table and (deep or ed._invalid_cache_key == inv_key):
			var invalid_n: int = ed._invalid_set().size()
			ed._menu_door(pop, 8, invalid_n == 0,
				"No invalid rows — nothing to filter to (Validate lists the rules checked)"
				if invalid_n == 0 else
				"Show only the %d invalid %s validation flags, so they can be fixed in place" % [invalid_n, ed._plural(invalid_n, "row", "rows")])
		elif pop.get_item_tooltip(inv_i) == "":
			pop.set_item_tooltip(inv_i,
				"Show only rows validation flags, so they can be fixed in place")
		var freeze_i: int = pop.get_item_index(93)
		pop.set_item_checked(freeze_i, ed.freeze_id)
		pop.set_item_tooltip(freeze_i,
			"Keep the id column pinned at the left edge while scrolling sideways through wide tables")
		var density_i: int = pop.get_item_index(94)
		pop.set_item_checked(density_i, ed.compact_rows)
		pop.set_item_tooltip(density_i,
			"Shorter grid rows — about a fifth more rows on screen for balance passes (view only)")
		var clear_i: int = pop.get_item_index(12)
		var row_count: int = ed.table.rows.size() if ed.table else 0
		pop.set_item_disabled(clear_i,
			ed.locked or row_count == 0)
		pop.set_item_tooltip(clear_i,
			"Workspace is locked — unlock to clear rows" if ed.locked
			else "Remove all %d %s; the schema stays and one Undo restores them (asks first)" % [row_count, ed._plural(row_count, "row", "rows")]
			if row_count > 0 else "No rows to clear")
		ed._menu_door(pop, 0, ed.locked,
			"Workspace is locked — unlock to add columns" if ed.locked
			else "Add a typed column (name, type, required, rules) — the schema every row follows (Ctrl+Alt+Enter)")
		ed._menu_door(pop, 3, ed.locked,
			"Workspace is locked — unlock to paste rows" if ed.locked
			else "Paste TSV rows from the clipboard, appended with duplicate ids made unique (Ctrl+V); one Undo reverts")
		ed._menu_door(pop, 4, ed.locked,
			"Workspace is locked — unlock to find & replace" if ed.locked
			else "Find & replace text in string/enum cells (Ctrl+H); matches counted live, one Undo reverts")
		ed._menu_door(pop, 10, false,
			"Generate the typed GDScript row class for this schema to a .gd file (the table itself is unchanged; works while locked, like export)")
		# Schema migration rewrites rows, so the locked workspace greys the
		# action itself — it would otherwise stay live through the file
		# picker into a blocked dialog.
		ed._menu_door(pop, 17, ed.locked,
			"Workspace is locked — unlock to migrate the schema" if ed.locked
			else "Upgrade this table's rows to another table file's schema: dry-run preview first, applying is one Undo")
		# Category filter with no categories could only show
		# the same columns again; grey it naming where
		# categories come from. An active filter stays live:
		# it is the way back to all columns.
		var cats: Array = ed.column_categories()
		pop.set_item_text(pop.get_item_index(14),
			"Category filter (%s)…" % (EditorText._cap_summary(ed.category_filter, 80)
				if ed.category_filter != "" else "uncategorized")
			if ed._category_filter_set else "Category filter…")
		ed._menu_door(pop, 14,
			not ed._category_filter_set and cats.is_empty(),
			"Showing only %s columns in the grid and Row Editor — Esc (or this dialog → All categories) shows every column again" % (
				"'" + EditorText._cap_summary(ed.category_filter, 80) + "'"
				if ed.category_filter != "" else "uncategorized")
			if ed._category_filter_set else
			"No categories yet — set Category in a column's Edit column… dialog, then this shows one category at a time"
			if cats.is_empty() else
			"Show only columns of one category (%s) in the grid and Row Editor (view only; Esc shows all columns again)" % EditorText._bounded_name_list(cats))
		# Group columns: a no-op reorder reported an error after the
		# click ("already grouped"); grey it up front. The
		# key order mirrors group_columns_by_category.
		var group_keys: Array = []
		if ed.table:
			for c in ed.table.columns:
				var cat: String = EditorText._category_key(
					EditorText._category_text(c)) \
					if c is Dictionary else ""
				group_keys.append(cat if cat != "" else "￿")
		var already_grouped: bool = true
		for i in range(1, group_keys.size()):
			if str(group_keys[i]) < str(group_keys[i - 1]):
				already_grouped = false
				break
		ed._menu_door(pop, 15,
			ed.locked or group_keys.size() < 2 or already_grouped,
			"Workspace is locked — unlock to group columns" if ed.locked
			else "No columns yet — add columns (with categories) before grouping" if group_keys.is_empty()
			else "Only one column — nothing to group" if group_keys.size() == 1
			else "Columns are already grouped by category — grouping would move nothing" if already_grouped
			else "Reorder the schema so same-category columns sit together (uncategorized last; one Undo reverts)")
	if ed.import_menu:
		var pop: PopupMenu = ed.import_menu.get_popup()
		var re_i: int = pop.get_item_index(6)
		var src: Dictionary = ed._merge_source() \
			if ed.has_method("_merge_source") \
			else ed._merge_source_by_path.get(ed.path, {}) \
				if ed.path != "" else {}
		var src_file: String = str(src.get("file", ""))
		var src_exists: bool = src_file != "" \
			and FileAccess.file_exists(src_file)
		pop.set_item_text(re_i,
			"Re-merge %s" % src_file.get_file()
			if src_file != "" else "Re-merge last file")
		pop.set_item_disabled(re_i, ed.locked or not src_exists)
		pop.set_item_tooltip(re_i,
			"Workspace is locked — unlock to re-merge (reimport)" if ed.locked
			else "Reimport: merge %s into this table again by row id, preview first (one Undo reverts) — the spreadsheet balance loop without the file picker" % src_file
			if src_exists else
			"That file no longer exists: %s — Merge file above picks a new one" % src_file
			if src_file != "" else
			"Merge a CSV/JSON/Excel/table file once — the file is remembered here for one-click re-merges (Reimport), and follows the table when it is saved"
			if ed.path.is_empty() else
			"Merge a CSV/JSON/Excel/table file once and the file is remembered here for one-click re-merges (Reimport)")
		# Locked Import actions were grey with no reason (and
		# tooltip-less, so palette-unsearchable) while every
		# other locked action named the lock.
		ed._menu_door(pop, 0, ed.locked,
			"Workspace is locked — unlock to import (it would replace the locked table)" if ed.locked
			else "Replace this table with rows from a CSV file (asks first if unsaved; the schema line keeps the rules)")
		ed._menu_door(pop, 2, ed.locked,
			"Workspace is locked — unlock to merge into the table" if ed.locked
			else "Merge a CSV / JSON / XLSX / table file into this table by row id: a preview shows added rows and changed cells first; mentioned rows update, new ids are added, unmentioned rows stay (one Undo reverts)")
	if ed.analyze_menu:
		var pop: PopupMenu = ed.analyze_menu.get_popup()
		ed._menu_door(pop, 0, false,
			"Compare with another table file: added/removed/changed rows and schema differences. Read-only — neither table is edited.")
		# Curve/Pivot on a table that cannot feed them
		# opened a dialog whose only content was the refusal;
		# grey them here naming the fix, like outliers below.
		var analyze_numeric: int = 0
		if ed.table:
			for c in ed.table.columns:
				if c is Dictionary and str(c.get("type", "")) in ["int", "float"]:
					analyze_numeric += 1
		var analyze_rows: int = ed.table.rows.size() if ed.table else 0
		ed._menu_door(pop, 2, analyze_numeric == 0 or analyze_rows == 0,
			"No numeric (int/float) columns to curve — add numeric columns (e.g. level:int and hp:int) first" if analyze_numeric == 0
			else "No rows yet — add rows, then the curve between numeric columns can be previewed" if analyze_rows == 0
			else "Preview a curve (easing) between two numeric columns, level → hp, authored rows as dots on the graph. Read-only.")
		ed._menu_door(pop, 3, analyze_rows == 0,
			"No rows yet — add rows, then two columns can be cross-tabbed" if analyze_rows == 0
			else "Cross-tab two columns into a matrix (rarity × material): count rows per cell, or sum/avg/min/max/median/mode a numeric column, with row/column totals. Either axis may be the row id; an array column groups by element. Read-only.")
		ed._menu_door(pop, 92, false,
			"Map ref-column relationships between tables: copyable list plus a Mermaid flowchart for docs. Read-only.")
		var out_i: int = pop.get_item_index(5)
		pop.set_item_checked(out_i, ed.highlight_outliers)
		# With nothing numeric to tint the toggle only
		# reported an error after the click; grey it naming the fix.
		# Already on it stays live — it is the way off,
		# even if the numeric column was since deleted.
		var numeric_cols: int = 0
		if ed.table:
			for c in ed.table.columns:
				if c is Dictionary and str(c.get("type", "")) in ["int", "float"]:
					numeric_cols += 1
		var out_rows: int = ed.table.rows.size() if ed.table else 0
		ed._menu_door(pop, 5,
			not ed.highlight_outliers
				and (numeric_cols == 0 or out_rows == 0),
			"Outlier highlighting is on — click to turn it off" if ed.highlight_outliers
			else "No numeric (int/float) columns to highlight outliers in — add one first" if numeric_cols == 0
			else "No rows yet — add rows, then outlier cells can tint"
			if out_rows == 0 else
			"Tint numeric cells past the Tukey outlier fence (Q1/Q3 ± 1.5·IQR, the Statistics dialog's outliers) with the editor warning color, in the grid and Row Editor. View only; invalid cells keep their red edge.")
		ed._menu_door(pop, 6, false,
			"Conditional formatting rules (view only while locked — unlock to add or remove rules; they are saved in the table file)."
			if ed.locked else
			"Conditional formatting rules: tint cells matching a column condition (damage > 50 → warning). Cell values never change."
			if ed.cond_rules.is_empty() else
			"%d conditional formatting %s tinting cells — edit or clear them here. Cell values never change." % [ed.cond_rules.size(), ed._plural(ed.cond_rules.size(), "rule", "rules")])
		ed._menu_door(pop, 7, false,
			"Change history for this session: edits, imports and saves, newest first. Read-only.")
		ed._menu_door(pop, 94, false,
			"Composite Studio: stack patch layers over a base table, see where every cell came from, edit overrides and tombstones, bake the result to a table file.")
		ed._menu_door(pop, 95, false,
			"Audit Center: scan a folder of tables for broken refs, missing resources, schema and validation problems; click an issue to jump to its table, row and column.")
		ed._menu_door(pop, 96, false,
			"Go to: search every table, row id and column in a folder and jump straight to it.")
		ed._menu_door(pop, 97, false,
			"Build data: validate a DatumBuildProfile and build its tables and composites into .datum files with a manifest (same profile runs in CI).")
		ed._menu_door(pop, 98, false,
			"Generated code check: is the generated row class / row-id enum still current, and do texture/scene cells point at real resources? Regenerate stale files in one click.")
		# Extension actions only exists once project code
		# registers something — an always-present door to an empty
		# report is clutter for every user who never uses the
		# extension API. PopupMenu has no item visibility, so the
		# item is removed/re-added (same id; the menu's id handler
		# still maps it).
		var ext_total := 0
		for n in DatumExtensions.counts().values():
			ext_total += int(n)
		var ext_i: int = pop.get_item_index(93)
		if ext_total == 0 and ext_i >= 0:
			pop.remove_item(ext_i)
		elif ext_total > 0 and ext_i < 0:
			pop.add_item("Extension actions…", 93)
		if pop.get_item_index(93) >= 0:
			ed._menu_door(pop, 93, false,
				"Extension actions: project validators, actions and cell editors registered for Datum, and what each reported.")

	 # lock: mutating actions disabled in the menus too
	# (the gates still refuse programmatic/keyboard paths).
	if ed.file_menu:
		var pop: PopupMenu = ed.file_menu.get_popup()
		pop.set_item_text(pop.get_item_index(10),
			"Unlock workspace" if ed.locked else "Lock workspace")
		pop.set_item_disabled(pop.get_item_index(5),
			ed.path.is_empty() or ed.locked)
		pop.set_item_disabled(pop.get_item_index(7), ed.locked)
		# Rename was the one mutating File action left live
		# while locked: its click only reported an error in the
		# status bar, unlike Duplicate beside it.
		var rename_i: int = pop.get_item_index(8)
		pop.set_item_disabled(rename_i, ed.locked)
		pop.set_item_tooltip(rename_i,
			"Workspace is locked — unlock to rename the table" if ed.locked
			else "Rename the table (the generated row class name follows; regenerate it after)")
	if ed.edit_menu:
		var pop: PopupMenu = ed.edit_menu.get_popup()
		# Bulk (5), Clear all rows (12), Category (14) and Group (15) sync
		# above with their own reasons; a plain-`locked` loop here would
		# otherwise overwrite them, re-enabling Clear on a zero-row table
		# every sync.
		for idx in [0, 3, 4]:
			pop.set_item_disabled(pop.get_item_index(idx), ed.locked)
	if ed.import_menu:
		var pop: PopupMenu = ed.import_menu.get_popup()
		for idx in [0, 2, 7]:
			pop.set_item_disabled(pop.get_item_index(idx), ed.locked)
		ed._menu_door(pop, 7, ed.locked,
			"Workspace is locked — unlock to merge a Google Sheet" if ed.locked
			else "Fetch an anyone-with-link / published Google Sheet and merge it into this table by row id, preview first (private sheets need OAuth, not implemented)")
		if ed.locked:
			pop.set_item_disabled(pop.get_item_index(6), true)
		pop.set_item_tooltip(pop.get_item_index(0),
			"Workspace is locked — unlock to import (it would replace the locked table)" if ed.locked
			else "Replace this table with rows from a CSV, JSON or XLSX file — format detected from the file (asks first if unsaved; the imported table is unsaved until Ctrl+S)")
	if ed.file_menu:
		var pop: PopupMenu = ed.file_menu.get_popup()
		var browse_i: int = pop.get_item_index(90)
		if browse_i >= 0:
			pop.set_item_disabled(browse_i, ed.path.is_empty())
			pop.set_item_tooltip(browse_i,
				"Save this table first — Browse shows its file in the FileSystem dock" if ed.path.is_empty()
				else "Show %s in the FileSystem dock" % ed.path)
	if ed.export_menu:
		var pop: PopupMenu = ed.export_menu.get_popup()
		var xlsx_i: int = pop.get_item_index(91)
		if xlsx_i >= 0:
			pop.set_item_tooltip(xlsx_i,
				"Export this table as an Excel workbook (.xlsx) for spreadsheet balancing" if ed.xlsx_available()
				else "XLSX export needs the datum_xlsx module, which is not in this build — Export CSV/JSON above works")
		ed._menu_door(pop, 0, false,
			"Export every row as CSV with the schema line, so constraints survive re-import")
		ed._menu_door(pop, 1, false,
			"Export every row as plain CSV for spreadsheets (no schema line; constraints do not travel)")
		ed._menu_door(pop, 2, false,
			"Export every row as JSON for tooling")
		ed._menu_door(pop, 92, false,
			"Export this table as a checksummed .datum binary for shipping (Datum.table reads it; a corrupt file is refused by name). The open table keeps its current file.")
		ed._menu_door(pop, 93, false,
			"Export <field>_<locale> string columns (name_en/name_ar) as .translation files for TranslationServer, and check which translations are missing first.")
		ed._menu_door(pop, 94, false,
			"Translation CSV / PO: Godot translation CSV and gettext PO/POT export and import for <field>_<locale> columns (name_en/name_ar), beside the .translation export above.")
		# Scoped exports share Copy/Bulk's scope rule
		# An empty scope was a live click that
		# only reported an error "Nothing to export".
		var scope_reason: String = ed._scope_empty_reason(filtered)
		var scope_n: int = ed.selected.size() if not ed.selected.is_empty() \
			else maxi(filtered, 0)
		var scope_word: String = "selected" if not ed.selected.is_empty() \
			else "shown"
		ed._menu_door(pop, 3, scope_reason != "",
			scope_reason if scope_reason != "" else
			"Export the %d %s %s as CSV with the schema line (selection wins over the shown view; merge back by row id)" % [scope_n, scope_word, ed._plural(scope_n, "row", "rows")])
		ed._menu_door(pop, 4, scope_reason != "",
			scope_reason if scope_reason != "" else
			"Export the %d %s %s as JSON (selection wins over the shown view; merge back by row id)" % [scope_n, scope_word, ed._plural(scope_n, "row", "rows")])
		var no_cols: bool = ed.table == null or ed.table.columns.is_empty()
		ed._menu_door(pop, 7, no_cols,
			"No columns to export — add a column first" if no_cols
			else "Export every row as CSV with only the columns you check (id always travels)")
		ed._menu_door(pop, 8, no_cols,
			"No columns to export — add a column first" if no_cols
			else "Export every row as JSON with only the columns you check (id always travels)")
