@tool
extends RefCounted
## Grid context menus: the slim header/row menu buttons,
## the column actions menu (edit/retype/fill/statistics/
## sort/move/width/insert/duplicate/delete), duplicating a
## column with its schema and values, and the row actions
## menu (rename/duplicate/insert/move/copy/delete). Static
## — the editor state these read or replace (table, lock,
## column widths, conditional rules, undo stack, focus)
## and the editor actions they call back into ride on the
## host passed by datum_editor.gd's same-name wrappers.
## Menus stay Godot's own MenuButton/PopupMenu, styled
## from the editor's live theme palette.

## Column actions menu. A header button per action
## (< > Edit Fill… W Stats ×) would force each column as
## wide as its header chrome — an int column would render
## ~340px wide and push the actual data off-screen. One
## menu button keeps column width driven by the data; items
## stay fully labeled.
## Header / row-menu buttons carry no side margins: the
## editor button margins (8+8) plus a 30px menu button and
## the 10px grip would leave a 96px column (the drag floor)
## only 40px for its name — "damage" would read "da" at the
## narrowest width the drag allows. Slim margins give the
## name the space; hover/pressed/focus tints stay the
## palette's.
## Commit the focused cell; true when it was refused.
## The refusal already named the reason and queued focus
## back on the bad cell, so the action must stop instead of
## running on the old value and overwriting the refusal
## with its own success (Save would even clear the dirty
## flag over the refused edit). The flag is consumed here
## so it cannot eat the next Enter.
const EditorText := preload("datum_editor_text.gd")

static func _commit_refused(ed) -> bool:
	ed._commit_focused()
	if ed._nav_suppressed:
		ed._nav_suppressed = false
		return true
	return false

static func _slim_header_btn(ed, b: BaseButton) -> void:
	var pal: Dictionary = ed._pal()
	var m := Vector4(0, ed._scaled(2.0), 0, ed._scaled(2.0))
	var r: int = ed._button_radius()
	b.add_theme_stylebox_override("normal",
		ed._flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, r, m))
	b.add_theme_stylebox_override("hover",
		ed._flat(pal.hover, Color(0, 0, 0, 0), 0, r, m))
	b.add_theme_stylebox_override("pressed",
		ed._flat(pal.pressed, Color(0, 0, 0, 0), 0, r, m))
	b.add_theme_stylebox_override("hover_pressed",
		ed._flat(pal.pressed, Color(0, 0, 0, 0), 0, r, m))
	b.add_theme_stylebox_override("disabled",
		ed._flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, r, m))
	b.add_theme_stylebox_override("focus",
		ed._flat(Color(0, 0, 0, 0),
			(pal.border as Color).lerp(Color(pal.text, 1.0), 0.38),
			1, r, m))

static func _column_menu(ed, cn: String) -> MenuButton:
	# Bounded display name for tooltips: a long imported
	# column name rode whole into every menu tooltip.
	var shown_cn: String = EditorText._column_label(ed._display_id(cn), ed.table) \
		if cn != "" else "(empty name)"
	var mb := MenuButton.new(); mb.flat = false; mb.focus_mode = Control.FOCUS_NONE
	_slim_header_btn(ed, mb)
	mb.custom_minimum_size.x = ed._scaled(18.0)
	mb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mb.add_theme_color_override("font_color", ed._pal().muted)
	mb.add_theme_color_override("font_hover_color", ed._pal().text)
	mb.add_theme_color_override("icon_normal_color", ed._pal().muted)
	mb.add_theme_color_override("icon_hover_color", ed._pal().text)
	mb.add_theme_color_override("icon_pressed_color", ed._pal().text)
	mb.add_theme_color_override("icon_focus_color", ed._pal().text)
	if ed.has_theme_icon("GuiDropdown", "EditorIcons"):
		mb.icon = ed.get_theme_icon("GuiDropdown", "EditorIcons")
	else:
		mb.text = "v"
	mb.tooltip_text = "Actions for column '%s': edit rules, change type, fill, statistics, sort, move, width, insert, duplicate, delete (Ctrl+Shift+F10 from a cell in this column)" % shown_cn
	var pop := mb.get_popup()
	# No commit guard in about_to_popup: refusing there
	# refresh-rebuilds the grid and frees this popup
	# mid-show (engine crash, measured). The keyboard /
	# right-click doors guard before popping; a chevron
	# click's items each guard before acting.
	# Native PopupMenu, instant like Godot menus:
	# no slide/custom appear animation.
	pop.add_item("Edit column…", 0)
	pop.add_item("Change type…", 12)
	pop.add_item("Fill all rows…", 1)
	pop.add_item("Statistics", 2)
	pop.add_separator()
	pop.add_item("Sort ascending", 3)
	pop.add_item("Sort descending", 4)
	pop.add_separator()
	pop.add_item("Move left", 5)
	pop.add_item("Move right", 6)
	var w := int(ed._col_widths.get(cn, 0))
	# Verb first: "Width: auto" read as a status line, not
	# the cycle action it performs.
	pop.add_item("Cycle width (%s)" % ("auto" if w == 0 else str(w) + "px"), 7)
	pop.add_separator()
	pop.add_item("Insert column left…", 8)
	pop.add_item("Insert column right…", 9)
	pop.add_item("Duplicate column", 10)
	pop.add_separator()
	pop.add_item("Delete column", 11)
	if ed.has_theme_icon("Remove", "EditorIcons"):
		pop.set_item_icon(pop.get_item_index(11),
			ed.get_theme_icon("Remove", "EditorIcons"))
	var col_pos: int = ed._column_position(cn)
	# Move swaps with the next SHOWN column (category
	# filter), so the edge state must read the shown
	# position: the only shown column offered Move left
	# and the action then refused as first shown.
	var shown_pos: Array = []
	for i in ed.table.columns.size():
		var c = ed.table.columns[i]
		if c is Dictionary and ed._column_visible(c):
			shown_pos.append(i)
	var shown_at := shown_pos.find(col_pos)
	var move_left_off: bool = ed.locked or (shown_at <= 0 \
		if shown_at >= 0 else col_pos <= 0)
	var move_right_off: bool = ed.locked or (shown_at >= shown_pos.size() - 1 \
		if shown_at >= 0 else col_pos < 0 \
			or col_pos >= ed.table.columns.size() - 1)
	if ed.locked:
		for mid in [0, 12, 1, 5, 6, 8, 9, 10, 11]:
			pop.set_item_disabled(pop.get_item_index(mid), true)
	pop.set_item_disabled(pop.get_item_index(5), move_left_off)
	pop.set_item_disabled(pop.get_item_index(6), move_right_off)
	# Every action names itself (palette keywords) and a
	# grey action names why: these menus carried no
	# tooltips at all, so locked/edge states were mute.
	var lock_tip := "Workspace is locked — unlock to %s"
	ed._menu_door(pop, 0, ed.locked, lock_tip % "edit the column" if ed.locked
		else "Edit '%s': name, type, required, min/max, pattern, category, default" % shown_cn)
	ed._menu_door(pop, 12, ed.locked, lock_tip % "change the column type" if ed.locked
		else "Change '%s' to another type, converting every cell (lossy conversions refused by name)" % shown_cn)
	ed._menu_door(pop, 1, ed.locked, lock_tip % "fill the column" if ed.locked
		else "Fill every row's '%s' with one value or a sequence (one Undo reverts)" % shown_cn)
	ed._menu_door(pop, 2, false,
		"Statistics for '%s': counts, avg/min/max/median, outliers, breakdown by another column. Read-only." % shown_cn)
	ed._menu_door(pop, 3, false,
		"Sort rows by '%s' ascending (view order only while locked; one Undo reverts)" % shown_cn)
	ed._menu_door(pop, 4, false,
		"Sort rows by '%s' descending (view order only while locked; one Undo reverts)" % shown_cn)
	ed._menu_door(pop, 5, move_left_off,
		lock_tip % "move the column" if ed.locked
		else "'%s' is the first shown column — nowhere to move left" % shown_cn if move_left_off
		else "Move '%s' one column left (Alt+Left from a cell)" % shown_cn)
	ed._menu_door(pop, 6, move_right_off,
		lock_tip % "move the column" if ed.locked
		else "'%s' is the last shown column — nowhere to move right" % cn
		if move_right_off
		else "Move '%s' one column right (Alt+Right from a cell)" % shown_cn)
	ed._menu_door(pop, 7, false,
		"Cycle '%s' column width: auto, then fixed widths (dragging the header edge sets it exactly)" % shown_cn)
	ed._menu_door(pop, 8, ed.locked, lock_tip % "insert a column" if ed.locked
		else "Insert a new typed column left of '%s'" % shown_cn)
	ed._menu_door(pop, 9, ed.locked, lock_tip % "insert a column" if ed.locked
		else "Insert a new typed column right of '%s'" % shown_cn)
	ed._menu_door(pop, 10, ed.locked, lock_tip % "duplicate the column" if ed.locked
		else "Duplicate '%s' (schema, rules, default and every value) right after it" % shown_cn)
	ed._menu_door(pop, 11, ed.locked, lock_tip % "delete the column" if ed.locked
		else "Delete '%s' and its values (one Undo restores it)" % shown_cn)
	pop.id_pressed.connect(func(id):
		if id == 0: ed._open_edit_col_dialog(cn)
		elif id == 12: ed._open_retype_dialog(cn)
		elif id == 1: ed._open_fill(cn)
		elif id == 2: ed._open_stats(cn)
		elif id == 3: ed.sort_by(cn, 1, true)
		elif id == 4: ed.sort_by(cn, -1, true)
		elif id == 5: ed._move_column(cn, -1)
		elif id == 6: ed._move_column(cn, 1)
		elif id == 7: ed._cycle_col_width(cn)
		elif id == 8: ed._open_col_dialog(ed._column_position(cn))
		elif id == 9: ed._open_col_dialog(ed._focus_col_for(cn))
		elif id == 10: ed.duplicate_column(cn)
		elif id == 11:
			if ed._locked_refuse("deleting a column"):
				return
			if _commit_refused(ed): return
			ed._preserve_focus_pos()
			var pushed: bool = ed._snapshot()
			var err: String = ed.table.remove_column(cn)
			if err != "":
				if pushed: ed._discard_snapshot()
				ed._say("⚠ " + err)
			else:
				# Core dropped the column's cond rules from
				# editor_meta; drop them from the live copy
				# too and persist, or the next save writes
				# the dead rule back (reviving it if the
				# name is recreated). The snapshot keeps
				# the pre-delete rules so Undo restores
				# rule and column together even when they
				# only lived in the per-path fallback.
				if pushed and not ed.undo_stack.is_empty():
					var snap: Dictionary = ed.undo_stack[ed.undo_stack.size() - 1]
					if snap.get("editor_meta") is Dictionary:
						(snap["editor_meta"] as Dictionary)["cond_rules"] = DatumTable._deep_copy(ed.cond_rules)
				ed.cond_rules = ed.cond_rules.filter(func(rule):
					return not (rule is Dictionary) \
						or str(rule.get("column", "")) != cn)
				# Same for filter conditions: deleting the real
				# "id" column would leave its condition compiling
				# as a row-id filter it never was. Row-id
				# conditions (row_id flag) stay.
				ed.filter_conditions = ed.filter_conditions.filter(
					func(c): return not (c is Dictionary) \
						or c.get("row_id") == true \
						or str(c.get("column", "")) != cn)
				# Same sweep for the remembered export set
				# and dialog targets: a dead name in the
				# export set silently shrank the next
				# selected-columns export, and stats/fill
				# kept aiming at the deleted column. The
				# snapshot carries all three, so Undo
				# restores them with the column.
				ed._export_columns = ed._export_columns.filter(
					func(n): return str(n) != cn)
				if ed.stats_col == cn:
					ed.stats_col = ""
				if ed.fill_target == cn:
					ed.fill_target = ""
				if ed.retype_target == cn:
					ed.retype_target = ""
				ed._follow_prop_filter({}, {cn: true})
				# The remembered width is keyed by name too:
				# leaving it meant a later column reusing
				# this name silently inherited the deleted
				# column's width. The snapshot carries the
				# widths, so Undo restores it with the
				# column and Redo prunes it again.
				if ed._col_widths.has(cn):
					ed._col_widths.erase(cn)
					ed._stash_widths()
				ed._persist_workspace_prefs()
				ed._log_history("delete column", cn)
				# Deleting the filtered category's last
				# column left an id-only grid with no
				# explanation (add/recategorize already
				# name the Esc escape; delete did not).
				var cat_hint := ""
				if ed._category_filter_set \
						and not ed.table.columns.is_empty() \
						and ed._shown_column_names().is_empty():
					cat_hint = " The category filter now hides every column — Esc shows all columns."
				ed._say("Deleted column %s (Undo to restore).%s" % [shown_cn, cat_hint])
			ed.refresh())
	return mb

## Copy a column (schema, rules, default and every value)
## right after its source — the balance-pass starting point
## ("damage_v2"); without it, that means recreate + Fill +
## retype. One undo step; array values are deep copies,
## rows missing the cell stay missing (the column default
## reads through, same as the source).
static func duplicate_column(ed, cn: String) -> void:
	if ed._locked_refuse("duplicating a column"): return
	if _commit_refused(ed): return
	var pos: int = ed._column_position(cn)  # first definition, like the core
	if pos < 0:
		ed._say("⚠ No such column: " + EditorText._column_label(cn, ed.table))
		return
	var taken := {}
	for name in ed.table.column_names():
		taken[str(name).to_lower()] = true
	var new_name := cn + "_copy"
	var n := 2
	while taken.has(new_name.to_lower()):
		new_name = cn + "_copy" + str(n)
		n += 1
	if not new_name.is_valid_identifier():
		ed._say("⚠ Cannot duplicate '%s': '%s' is not a valid column name." % [cn, new_name])
		return
	var dup_issue: String = ed.table._duplicate_definition_issue(cn)
	if dup_issue != "":
		ed._say("⚠ " + dup_issue)
		return
	# A stale value stored under the copy name is data, not
	# ours to overwrite (rename_column refuses the same
	# shape): copying over it silently destroyed it under a
	# "Duplicated" success, and where the source cell was
	# missing the stale value became the copy's value.
	for r in ed.table.rows:
		if r is Dictionary and r.get("values") is Dictionary \
				and (r["values"] as Dictionary).has(new_name):
			ed._say("⚠ Rows already hold a value named '%s'; remove it first (Validate lists it as an unknown column)." % new_name)
			return
	ed._snapshot()
	var col: Dictionary = DatumTable._deep_copy(ed.table.columns[pos])
	col["name"] = new_name
	ed.table.columns.insert(pos + 1, col)
	for r in ed.table.rows:
		if r is Dictionary and r.get("values") is Dictionary \
				and (r["values"] as Dictionary).has(cn):
			var v = (r["values"] as Dictionary)[cn]
			(r["values"] as Dictionary)[new_name] = \
				DatumTable._deep_copy(v)
	if ed._col_widths.has(cn):
		ed._col_widths[new_name] = ed._col_widths[cn]
		ed._stash_widths()
	ed.table.emit_changed()
	ed._say("Duplicated column %s as %s (Undo to revert)." % [EditorText._column_label(cn, ed.table), new_name])
	if ed._focused_row_known() and ed.table.has_row(ed._focused_rid):
		# Cells right of the source shifted one column; follow them.
		ed._queue_focus(ed._focused_rid, ed._focused_col + (1 if ed._focused_col > pos + 1 else 0))
	ed.refresh()

## Row actions menu, same reasoning: Duplicate/Delete text buttons
## made the ops column 300px of chrome on every row.
## known_pos is accepted for call-site compatibility and
## ignored: items populate on first open (see below), so
## the Move up/down edge states read the position then —
## one scan per menu actually opened, none per rebuild.
static func _row_menu(ed, rid: String, known_pos: int = -2) -> MenuButton:
	var shown_rid: String = ed._display_id(rid)
	var mb := MenuButton.new(); mb.flat = false; mb.focus_mode = Control.FOCUS_NONE
	_slim_header_btn(ed, mb)
	mb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mb.add_theme_color_override("font_color", ed._pal().muted)
	mb.add_theme_color_override("font_hover_color", ed._pal().text)
	mb.add_theme_color_override("icon_normal_color", ed._pal().muted)
	mb.add_theme_color_override("icon_hover_color", ed._pal().text)
	mb.add_theme_color_override("icon_pressed_color", ed._pal().text)
	mb.add_theme_color_override("icon_focus_color", ed._pal().text)
	if ed.has_theme_icon("GuiDropdown", "EditorIcons"):
		mb.icon = ed.get_theme_icon("GuiDropdown", "EditorIcons")
	else:
		mb.text = "v"
	mb.tooltip_text = "Actions for row '%s': rename id (updating references), duplicate, insert, move, copy as TSV, delete (Shift+F10 from a cell in this row)" % shown_rid
	var pop := mb.get_popup()
	# Items populate on first open, not per rebuild:
	# a 100-row page built 100 popups x 13 items (plus
	# door tooltips) on every refresh for menus that
	# mostly never open. Lock/edge states also read
	# fresher at open time than at build time.
	pop.about_to_popup.connect(func():
		# Rebuild on every open (still lazy: no items until
		# first open/palette harvest): lock and Move edge
		# states must read live, not as of the first open.
		pop.clear()
		# Native PopupMenu, instant like Godot menus:
		# no slide/custom appear animation.
		pop.add_item("Rename row id (F2)", 7)
		pop.add_item("Rename row id + update refs…", 8)
		pop.add_separator()
		pop.add_item("Duplicate row (below)", 0)
		pop.add_item("Insert row above", 1)
		pop.add_item("Insert row below", 2)
		pop.add_separator()
		pop.add_item("Move up", 3)
		pop.add_item("Move down", 4)
		pop.add_separator()
		pop.add_item("Copy row as TSV", 5)
		pop.add_separator()
		pop.add_item("Delete row", 6)
		if ed.has_theme_icon("Remove", "EditorIcons"):
			pop.set_item_icon(pop.get_item_index(6),
				ed.get_theme_icon("Remove", "EditorIcons"))
		# Position at open time (one scan per open): the
		# build-time known_pos went stale if rows moved
		# around this menu without a rebuild.
		var row_pos: int = ed._row_position(rid)
		# Move swaps with the next SHOWN row and does
		# nothing under a view-only sort, so the edge/
		# grey state reads the shown view, not stored
		# position: the first shown row offered Move up
		# and the action then refused.
		var shown_ids: Array = []
		for r in ed._filtered_rows():
			if r is Dictionary:
				shown_ids.append(str(r.get("id", "")))
		var shown_at := shown_ids.find(rid)
		var view_sorted: bool = "_sort_view_only" in ed \
			and "_has_sort" in ed and bool(ed._sort_view_only) \
			and bool(ed._has_sort)
		var move_up_off: bool = ed.locked or view_sorted \
			or (shown_at <= 0 if shown_at >= 0 else row_pos <= 0)
		var move_down_off: bool = ed.locked or view_sorted \
			or (shown_at >= shown_ids.size() - 1 \
				if shown_at >= 0 else row_pos < 0 \
					or row_pos >= ed.table.rows.size() - 1)
		if ed.locked:
			for mid in [7, 8, 0, 1, 2, 3, 4, 6]:
				pop.set_item_disabled(pop.get_item_index(mid), true)
		pop.set_item_disabled(pop.get_item_index(3), move_up_off)
		pop.set_item_disabled(pop.get_item_index(4), move_down_off)
		# Same naming rule as the column menu: live actions
		# describe themselves, grey actions name the lock/edge.
		var lock_tip := "Workspace is locked — unlock to %s"
		ed._menu_door(pop, 7, ed.locked, lock_tip % "rename the row" if ed.locked
			else "Rename row id '%s' in place (F2); references in other tables are not updated" % shown_rid)
		ed._menu_door(pop, 8, ed.locked, lock_tip % "rename the row" if ed.locked
			else "Rename row id '%s' and rewrite ref cells pointing at it, in this table and project tables" % shown_rid)
		ed._menu_door(pop, 0, ed.locked, lock_tip % "duplicate the row" if ed.locked
			else "Duplicate row '%s' below itself with a fresh id" % shown_rid)
		ed._menu_door(pop, 1, ed.locked, lock_tip % "insert a row" if ed.locked
			else "Insert a new row above '%s' and edit its id" % shown_rid)
		ed._menu_door(pop, 2, ed.locked, lock_tip % "insert a row" if ed.locked
			else "Insert a new row below '%s' and edit its id (Ctrl+Shift+Enter)" % shown_rid)
		var sort_tip := "Rows are sorted by '%s' (view only) — clear the view sort (Esc) to move rows" % ed._sort_label() if ed.has_method("_sort_label") else EditorText._column_label(str(ed.sort_col)) \
			if view_sorted else ""
		ed._menu_door(pop, 3, move_up_off,
			lock_tip % "move the row" if ed.locked
			else sort_tip if view_sorted
			else "'%s' is the first shown row — nowhere to move up" % shown_rid if move_up_off
			else "Move row '%s' up one (Alt+Up from a cell)" % shown_rid)
		ed._menu_door(pop, 4, move_down_off,
			lock_tip % "move the row" if ed.locked
			else sort_tip if view_sorted
			else "'%s' is the last shown row — nowhere to move down" % shown_rid
			if move_down_off
			else "Move row '%s' down one (Alt+Down from a cell)" % shown_rid)
		ed._menu_door(pop, 5, false,
			"Copy row '%s' as TSV (id first); paste into a spreadsheet" % shown_rid)
		ed._menu_door(pop, 6, ed.locked, lock_tip % "delete the row" if ed.locked
			else "Delete row '%s' (one Undo restores it)" % shown_rid))
	pop.id_pressed.connect(func(id):
		if id == 7:
			var resolved = ed._resolve_row_after_commit(rid)
			if resolved != null: ed._focus_row_id(str(resolved))
		elif id == 8: ed._open_rename_row_dialog(rid)
		elif id == 0: ed.duplicate_row_below(rid)
		elif id == 1: ed.insert_row_relative(rid, true)
		elif id == 2: ed.insert_row_relative(rid, false)
		elif id == 3: ed._move_row(rid, -1)
		elif id == 4: ed._move_row(rid, 1)
		elif id == 5: ed.copy_row_tsv(rid)
		elif id == 6: ed._delete_row(rid))
	return mb
