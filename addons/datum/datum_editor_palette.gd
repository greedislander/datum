@tool
extends RefCounted
## Quick Actions palette: building the dialog, harvesting
## the actions live from the toolbar and menus, the
## searchable list (recent actions first on an empty query),
## its keyboard handling, and running the chosen action.
## Static — the editor state a helper reads (dialog
## controls, toolbar/menu buttons, focused row/column, the
## recent list) and the editor actions it calls back into
## are passed explicitly by datum_editor.gd's same-name
## wrappers; state that moves (the built controls, the
## harvested entries, the shown/recent counts, the recent
## list) returns to the wrapper to store. Native editor
## theme only — plain controls, no colours decided here.

const EditorText := preload("datum_editor_text.gd")
const Helpers := preload("datum_editor_helpers.gd")

## Same values as the host consts PALETTE_RECENT_MAX /
## PALETTE_RECENT_SHOWN / PALETTE_PAGE (kept there for
## existing access; keep the two in step).
const PALETTE_RECENT_MAX := 8
const PALETTE_RECENT_SHOWN := 5
const PALETTE_PAGE := 10

## Quick Actions palette: the actions live in five menus plus the
## toolbar and the row/column ▾ menus — a first-time user
## cannot find Pivot / Merge / Bulk without opening each one.
## One searchable list over the SAME actions: entries are read
## from the real PopupMenus on open (dynamic Bulk scope, Filter
## count, checked toggles, locked/disabled state included) and
## running one emits that menu's id_pressed, so the palette can
## never drift from the menus it mirrors. Plain controls only —
## the derived editor theme styles them like every other dialog.
static func _build_palette_dialog(host: Control,
		scaled: Callable, scaled_int: Callable,
		muted_label: Callable, sync_palette_list: Callable,
		palette_search_key: Callable,
		run_palette_at: Callable) -> Array:
	var palette_dialog: AcceptDialog
	var palette_search: LineEdit
	var palette_list: ItemList
	var palette_hint: Label
	palette_dialog = AcceptDialog.new()
	palette_dialog.title = "Quick Actions"
	palette_dialog.get_ok_button().hide()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", int(scaled_int.call(6.0)))
	palette_dialog.add_child(v)
	palette_search = LineEdit.new()
	palette_search.placeholder_text = \
		"Type to find an action… (pivot, merge, validate, excel)"
	palette_search.clear_button_enabled = true
	palette_search.custom_minimum_size = Vector2(float(scaled.call(540.0)),
			float(scaled.call(30.0)))
	palette_search.tooltip_text = \
		"Filters every Datum action by name and description. Recently used actions come first; Up/Down, Tab, Ctrl+N/P or PgUp/PgDn choose, Enter runs, Esc clears the search first (again, or Ctrl+Shift+K, closes back to the cell)."
	palette_search.text_changed.connect(
		func(_t): sync_palette_list.call())
	palette_search.gui_input.connect(palette_search_key)
	v.add_child(palette_search)
	palette_list = ItemList.new()
	palette_list.custom_minimum_size = Vector2(float(scaled.call(540.0)),
			float(scaled.call(360.0)))
	palette_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	palette_list.tooltip_text = \
		"Click selects (typing keeps filtering), double-click or Enter runs; greyed actions name why in their tooltip"
	# Clicking the list would otherwise steal keyboard focus from the search
	# box, so the next typed letters / Backspace would go nowhere and native
	# ItemList arrows could land on greyed actions. FOCUS_NONE keeps focus
	# (and typing) in the search box; mouse select / double-click / wheel
	# still work, and every keyboard path lives in _palette_search_key.
	palette_list.focus_mode = Control.FOCUS_NONE
	palette_list.item_activated.connect(run_palette_at)
	palette_list.gui_input.connect(palette_search_key)
	v.add_child(palette_list)
	palette_hint = muted_label.call("", 11) as Label
	v.add_child(palette_hint)
	host.add_child(palette_dialog)
	return [palette_dialog, palette_search,
			palette_list, palette_hint]


## Returns [opened, entries]; sync_palette_list is called
## with the harvested entries so the wrapper can store them
## before the list sync reads them, exactly as the in-editor
## version assigned _palette_entries first.
static func _open_palette(palette_dialog: AcceptDialog,
		palette_search: LineEdit, commit_focused: Callable,
		sync_menus: Callable, sync_toolbar_state: Callable,
		sync_undo_btns: Callable, palette_actions: Callable,
		sync_palette_list: Callable) -> Array:
	if palette_dialog and palette_dialog.visible:
		return [false, []]  # already open; Ctrl+Shift+K inside it closes
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return [false, []]
	sync_menus.call(-1, true)  # dynamic labels/state are read below
	sync_toolbar_state.call()
	sync_undo_btns.call()
	var entries: Array = palette_actions.call()
	palette_search.text = ""
	palette_search.caret_column = 0
	sync_palette_list.call(entries)
	palette_dialog.reset_size()  # refit on open: retained size left dead space
	palette_dialog.popup_centered()
	palette_search.grab_focus.call_deferred()
	return [true, entries]


## Close like Esc / the window button: emit canceled so the
## shared handler lands focus back on the edited cell (a bare
## hide() skipped it and left the keyboard nowhere).
static func _close_palette(palette_dialog: AcceptDialog) -> void:
	if palette_dialog and palette_dialog.visible:
		# canceled drives the animated close (chrome).
		palette_dialog.canceled.emit()


## Harvest the actions: toolbar-only actions first (the constant
## ones), then each menu in toolbar order, then the focused
## row's and column's ▾ menus when there is a focused cell.
static func _palette_actions(table: DatumTable,
		add_row_btn: Button, duplicate_btn: Button,
		remove_btn: Button, row_editor_prev_btn: Button,
		row_editor_next_btn: Button, undo_btn: Button,
		redo_btn: Button, select_shown_btn: Button,
		invert_selected_btn: Button,
		clear_selected_btn: Button, stats_toggle: Button,
		search: LineEdit, file_menu: MenuButton,
		import_menu: MenuButton, export_menu: MenuButton,
		edit_menu: MenuButton, analyze_menu: MenuButton,
		row_editor_has: bool, stats_expanded: bool,
		focused_rid: String, focused_col: int,
		focused_col_name: String, row_menus: Dictionary,
		col_menus: Dictionary, add_row: Callable,
		duplicate_toolbar: Callable,
		remove_toolbar: Callable, show_validation: Callable,
		step_row_editor: Callable,
		focus_row_editor_filter: Callable, undo: Callable,
		redo: Callable, select_shown: Callable,
		invert_selection: Callable,
		clear_selection: Callable,
		toggle_stats_footer: Callable,
		open_help_dialog: Callable,
		focused_row_known: Callable) -> Array:
	var out: Array = []
	var manual := [
		["+ Add Row  (Ctrl+Enter)", "Add a row at the end and edit its id (Ctrl+Enter)",
			add_row, add_row_btn != null and add_row_btn.disabled],
		["Duplicate selected / focused rows",
			duplicate_btn.tooltip_text if duplicate_btn else "",
			duplicate_toolbar,
			duplicate_btn != null and duplicate_btn.disabled],
		["Remove selected / focused rows",
			remove_btn.tooltip_text if remove_btn else "",
			remove_toolbar,
			remove_btn != null and remove_btn.disabled],
		["Validate", "Validation report: every issue, per-column counts, copyable",
			show_validation, false],
		["Row Editor: previous row",
			row_editor_prev_btn.tooltip_text if row_editor_prev_btn else "",
			func(): step_row_editor.call(-1),
			row_editor_prev_btn == null or row_editor_prev_btn.disabled],
		["Row Editor: next row",
			row_editor_next_btn.tooltip_text if row_editor_next_btn else "",
			func(): step_row_editor.call(1),
			row_editor_next_btn == null or row_editor_next_btn.disabled],
		["Row Editor: filter properties…",
			"Show only properties matching name, type or category",
			focus_row_editor_filter,
			not row_editor_has],
		["Undo  (Ctrl+Z)", undo_btn.tooltip_text if undo_btn else "", undo,
			undo_btn != null and undo_btn.disabled],
		["Redo  (Ctrl+Shift+Z)", redo_btn.tooltip_text if redo_btn else "", redo,
			redo_btn != null and redo_btn.disabled],
		["Search rows…  (Ctrl+F)",
			search.tooltip_text if search and search.tooltip_text != ""
				else "Filter rows by id or any cell value (Ctrl+F)",
			func(): search.grab_focus(); search.select_all(),
			search == null or not search.editable],
		["Select shown rows  (Ctrl+A)",
			select_shown_btn.tooltip_text if select_shown_btn
				else "Select every row matching the search/filter (Ctrl+A)",
			select_shown,
			select_shown_btn != null and select_shown_btn.disabled],
		["Invert selection",
			invert_selected_btn.tooltip_text if invert_selected_btn else "",
			invert_selection,
			invert_selected_btn != null and invert_selected_btn.disabled],
		["Clear selection",
			clear_selected_btn.tooltip_text if clear_selected_btn else "",
			clear_selection,
			clear_selected_btn != null and clear_selected_btn.disabled],
		["%s column stats footer" % ("Hide" if stats_expanded else "Show"),
			"Per-column summary under the grid (avg/min/max, filled, distinct)",
			toggle_stats_footer,
			stats_toggle != null and stats_toggle.disabled],
		["? Help", "How Datum works: workflow, shortcuts, column types, runtime code",
			open_help_dialog, false],
	]
	for m in manual:
		out.append({"group": "Actions", "label": str(m[0]),
			"keywords": str(m[1]), "run": m[2],
			"disabled": bool(m[3]), "checked": false})
	var menus := [["File", file_menu], ["Import", import_menu],
		["Export", export_menu], ["Edit", edit_menu],
		["Analyze", analyze_menu]]
	if bool(focused_row_known.call()) and table \
			and table.has_row(focused_rid) \
			and row_menus.has(focused_rid):
		menus.append(["Row '%s'" % EditorText._display_id(focused_rid),
			row_menus[focused_rid]])
	if focused_col >= 1 and col_menus.has(focused_col_name):
		menus.append(["Column '%s'"
			% EditorText._cap_summary(focused_col_name, 80),
			col_menus[focused_col_name]])
	for pair in menus:
		var mb: MenuButton = pair[1]
		if not mb or not is_instance_valid(mb):
			continue
		var pop := mb.get_popup()
		# The focused row menu builds its items lazily on first popup;
		# harvesting it unopened would otherwise miss every row action.
		# Populate empty menus the same way opening them would.
		if pop.item_count == 0:
			pop.about_to_popup.emit()
		for i in pop.item_count:
			if pop.is_item_separator(i):
				continue
			var item_id := pop.get_item_id(i)
			out.append({"group": str(pair[0]),
				"label": pop.get_item_text(i),
				"keywords": pop.get_item_tooltip(i),
				"disabled": pop.is_item_disabled(i),
				"checked": pop.is_item_checked(i),
				# The menu's own action, not a copy of it.
				"run": func(): pop.id_pressed.emit(item_id)})
	return out


## Returns [shown, recent_shown] for the wrapper to store,
## or [] when there is no list yet (state then stays as-is).
static func _sync_palette_list(palette_list: ItemList,
		palette_search: LineEdit, palette_hint: Label,
		entries: Array, recent: Array) -> Array:
	var shown: Array = []
	var recent_shown: int = 0
	if not palette_list:
		return []
	var q := palette_search.text.strip_edges()
	var order: Array = []  # [entry index, is_recent]
	recent_shown = 0
	if q == "":
		# Empty query: recently run actions first (moved, never
		# duplicated), then the curated group order. A recent
		# action that no longer exists (row/column gone, module
		# absent) simply does not match and is skipped.
		var used := {}
		for key in recent:
			if recent_shown >= PALETTE_RECENT_SHOWN:
				break
			for i in entries.size():
				if not used.has(i) and EditorText._palette_key(
						entries[i]) == str(key):
					used[i] = true
					order.append([i, true])
					recent_shown += 1
					break
		for i in entries.size():
			if not used.has(i):
				order.append([i, false])
	else:
		var scored: Array = []
		for i in entries.size():
			var e: Dictionary = entries[i]
			var score := Helpers.palette_score(q,
				str(e.group) + " " + str(e.label), str(e.keywords))
			if score >= 0:
				scored.append([score, i])
		# Best match first; ties keep the curated group order.
		scored.sort_custom(func(a, b):
			return a[0] > b[0] if a[0] != b[0] else a[1] < b[1])
		for pair in scored:
			order.append([int(pair[1]), false])
	palette_list.clear()
	shown = []
	var runnable := 0
	for pair in order:
		var e: Dictionary = entries[int(pair[0])]
		shown.append(int(pair[0]))
		# Toolbar actions carry no prefix: "Actions —" on
		# every one of them was pure repetition. Menu
		# actions keep their menu name, recents say so.
		var group := str(e.group)
		var prefix := ""
		if bool(pair[1]) and group != "Actions":
			prefix = "Recent · " + group + " — "
		elif bool(pair[1]):
			prefix = "Recent — "
		elif group != "Actions":
			prefix = group + " — "
		palette_list.add_item("%s%s%s" % [prefix, str(e.label),
			"  ✓ on" if bool(e.checked) else ""])
		var at := palette_list.item_count - 1
		palette_list.set_item_disabled(at, bool(e.disabled))
		if not bool(e.disabled):
			runnable += 1
		var tip := str(e.keywords)
		if bool(e.disabled):
			tip = ("Unavailable right now. " + tip).strip_edges()
		palette_list.set_item_tooltip(at, tip)
	# Land on the first runnable action so Enter just works.
	for i in palette_list.item_count:
		if not palette_list.is_item_disabled(i):
			palette_list.select(i)
			palette_list.ensure_current_is_visible()
			break
	# Esc peels one layer like every other search box in
	# the addon: with a query typed it clears, only an
	# empty query closes. The hint names the layer Esc
	# will actually peel, not always "closes".
	var esc_word := "Esc clears" if q != "" else "Esc closes"
	if shown.is_empty():
		# Bound the echoed query like the grid/browser
		# no-results notes: a pasted 5k search flooded
		# the hint whole.
		var shown_q := q if q.length() <= 80 \
			else q.left(79) + "…"
		palette_hint.text = \
			"No action matches '%s' — try pivot, merge, validate, export, column… · %s" \
				% [shown_q, esc_word]
	elif runnable == 0:
		# Enter would do nothing; say so instead of promising it.
		palette_hint.text = \
			"%d %s, none available right now — hover one for why · %s" \
				% [shown.size(),
					"action" if shown.size() == 1 else "actions",
					esc_word]
	elif q == "" and recent_shown > 0:
		palette_hint.text = \
			"Recent first · %d %s · ↑↓ choose · Enter runs · %s" \
				% [shown.size(),
					"action" if shown.size() == 1 else "actions",
					esc_word]
	else:
		palette_hint.text = \
			"%d %s · ↑↓ choose · Enter runs · %s" \
				% [shown.size(),
					"action" if shown.size() == 1 else "actions",
					esc_word]
	return [shown, recent_shown]


## Returns the new recent list; the wrapper stores it and
## only then saves prefs, so the saved list is the new one.
static func _palette_record_recent(recent: Array,
		e: Dictionary) -> Array:
	var key := EditorText._palette_key(e)
	recent.erase(key)
	recent.push_front(key)
	recent = recent.slice(0, PALETTE_RECENT_MAX)
	return recent


## Keyboard from the search box (focus never has to leave it):
## Up/Down, Tab/Shift+Tab and Ctrl+P/N step (holding the key
## repeats), PgUp/PgDn jump a page of items, Enter runs,
## Esc clears a typed query first and closes on an empty
## one, Ctrl+Shift+K toggles closed outright. Selection
## skips greyed actions; stepping wraps, page jumps clamp
## at the ends. Plain Home/End stay the search box's keys.
static func _palette_search_key(palette_search: LineEdit,
		palette_list: ItemList, close_palette: Callable,
		run_palette_at: Callable, palette_move: Callable,
		palette_jump: Callable, event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed):
		return
	if event.ctrl_pressed and event.shift_pressed \
			and not event.alt_pressed and not event.meta_pressed \
			and event.physical_keycode == KEY_K:
		if not event.echo:
			palette_search.accept_event()
			close_palette.call()
	elif event.keycode == KEY_ESCAPE and not event.echo \
			and not event.ctrl_pressed and not event.alt_pressed \
			and not event.shift_pressed \
			and not event.meta_pressed:
		# The dialog's native Esc closed the palette over
		# a typed query, throwing it away — the one search
		# box that did not peel one layer first. Clearing
		# here (and accepting the event) keeps the native
		# close for the empty-query press.
		palette_search.accept_event()
		if palette_search.text != "":
			palette_search.text = ""
			palette_search.text_changed.emit("")
		else:
			close_palette.call()
	elif event.keycode in [KEY_ENTER, KEY_KP_ENTER] \
			and not event.ctrl_pressed and not event.alt_pressed \
			and not event.shift_pressed \
			and not event.meta_pressed:
		if not event.echo:
			palette_search.accept_event()
			var sel := palette_list.get_selected_items()
			if not sel.is_empty():
				run_palette_at.call(sel[0])
	elif (event.keycode == KEY_DOWN \
				and not event.ctrl_pressed and not event.alt_pressed \
				and not event.shift_pressed \
				and not event.meta_pressed) \
			or (event.ctrl_pressed and not event.shift_pressed \
				and not event.alt_pressed \
				and not event.meta_pressed \
				and event.physical_keycode == KEY_N) \
			or (event.keycode == KEY_TAB and not event.shift_pressed \
				and not event.ctrl_pressed and not event.alt_pressed \
				and not event.meta_pressed):
		palette_search.accept_event()
		palette_move.call(1)
	elif (event.keycode == KEY_UP \
				and not event.ctrl_pressed and not event.alt_pressed \
				and not event.shift_pressed \
				and not event.meta_pressed) \
			or (event.ctrl_pressed and not event.shift_pressed \
				and not event.alt_pressed \
				and not event.meta_pressed \
				and event.physical_keycode == KEY_P) \
			or (event.keycode == KEY_TAB and event.shift_pressed \
				and not event.ctrl_pressed and not event.alt_pressed \
				and not event.meta_pressed):
		palette_search.accept_event()
		palette_move.call(-1)
	elif event.keycode == KEY_PAGEDOWN \
			and not event.ctrl_pressed and not event.alt_pressed \
			and not event.shift_pressed \
			and not event.meta_pressed:
		palette_search.accept_event()
		palette_jump.call(PALETTE_PAGE)
	elif event.keycode == KEY_PAGEUP \
			and not event.ctrl_pressed and not event.alt_pressed \
			and not event.shift_pressed \
			and not event.meta_pressed:
		palette_search.accept_event()
		palette_jump.call(-PALETTE_PAGE)


static func _palette_move(palette_list: ItemList,
		dir: int) -> void:
	var n := palette_list.item_count
	if n == 0:
		return
	var sel := palette_list.get_selected_items()
	# No selection (every match greyed, or a click cleared it): Down starts
	# at the top, Up at the bottom — starting Up from -1 would otherwise
	# wrap to the second-to-last item.
	var at := int(sel[0]) if not sel.is_empty() else (0 if dir < 0 else -1)
	for _step in n:
		at = wrapi(at + dir, 0, n)
		if not palette_list.is_item_disabled(at):
			palette_list.select(at)
			palette_list.ensure_current_is_visible()
			return


## PgUp/PgDn: jump PALETTE_PAGE items, clamped to the ends
## (no wrap — a page jump that teleports to the other end
## reads as losing your place), landing on a runnable item.
static func _palette_jump(palette_list: ItemList,
		delta: int) -> void:
	var n := palette_list.item_count
	if n == 0:
		return
	var sel := palette_list.get_selected_items()
	var at := int(sel[0]) if not sel.is_empty() \
		else (n - 1 if delta < 0 else 0)
	var target := clampi(at + delta, 0, n - 1)
	var dir := 1 if delta > 0 else -1
	for cand in range(target, n if dir > 0 else -1, dir):
		if not palette_list.is_item_disabled(cand):
			palette_list.select(cand)
			palette_list.ensure_current_is_visible()
			return
	for cand in range(target, -1 if dir > 0 else n, -dir):
		if not palette_list.is_item_disabled(cand):
			palette_list.select(cand)
			palette_list.ensure_current_is_visible()
			return


static func _run_palette_at(shown: Array, entries: Array,
		palette_dialog: AcceptDialog,
		record_recent: Callable, after_run: Callable,
		list_index: int) -> void:
	if list_index < 0 or list_index >= shown.size():
		return
	var e: Dictionary = entries[int(shown[list_index])]
	if bool(e.disabled):
		return
	record_recent.call(e)
	# Hide first, run deferred: most actions open their own
	# (exclusive) dialog, which cannot stack over this one.
	# hide() is not a cancel, so focus is the action's to place —
	# but actions that place none (toggles, stats footer, lock)
	# left it on the hidden search box, and the next typing /
	# shortcut went nowhere. The after-run check lands it back
	# on the edited cell only when nothing else claimed it.
	palette_dialog.hide()
	(e.run as Callable).call_deferred()
	after_run.call_deferred()


static func _palette_after_run(host: Control,
		any_dialog_open: Callable,
		restore_lost_focus: Callable) -> void:
	if bool(any_dialog_open.call()) or not host.is_inside_tree():
		return  # the action opened its own dialog; it owns focus
	var owner := host.get_viewport().gui_get_focus_owner()
	if owner != null and is_instance_valid(owner) \
			and owner.is_visible_in_tree():
		return  # the action placed focus (new row, search, …)
	if owner != null and is_instance_valid(owner):
		owner.release_focus()  # stale owner in the hidden palette
	restore_lost_focus.call()
