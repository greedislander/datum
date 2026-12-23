@tool
extends RefCounted
## Cell keyboard navigation: Esc-cancel for uncommitted
## text edits, the spreadsheet key flow every cell control
## shares (arrows/Enter/PageUp/PageDown/Home/End, Tab at a
## page edge, Ctrl+arrows, Shift+Space/Shift+arrows
## selection, Ctrl+Z/Y routing), and the focus landing
## helpers behind it (last visible column, row
## focusability, nearest-cell focus with paging).
## Static — the editor state these read or write (focus
## cells/panels, page, pending focus, nav suppression,
## table) and the editor helpers they call back into
## (commit, custom pull, selection, paging, undo/redo,
## row add/insert, status, Esc chain) ride on the host
## passed by datum_editor.gd's same-name wrappers.

## Esc cancels an uncommitted cell edit (spreadsheet convention).
## Without it, Esc fell through to the selection-clear handler,
## whose refresh committed the very edit the user meant to abandon.
## Returns true when an edit was actually cancelled.
static func _wire_cancel(ed, le: LineEdit, original: Array) -> void:
	var cancel := func() -> bool:
		if le.text == str(original[0]): return false
		le.text = str(original[0])
		le.select_all()
		ed._say("Edit cancelled.")
		return true
	le.set_meta("datum_cancel", cancel)
	le.gui_input.connect(func(event):
		if event is InputEventKey and event.pressed and not event.echo \
				and not event.ctrl_pressed and not event.alt_pressed \
				and not event.shift_pressed \
				and not event.meta_pressed \
				and event.keycode == KEY_ESCAPE:
			# The LineEdit consumes Esc itself even with nothing
			# to cancel, so run the Esc chain here or clearing
			# selection/search/filter from a text cell is dead.
			# Accept BEFORE acting: the chain's refresh frees
			# this LineEdit, and an accept afterwards no longer
			# stopped the event reaching _unhandled_key_input —
			# one Esc peeled two layers (selection AND search).
			le.accept_event()
			cancel.call() or ed._handle_escape())

## Spreadsheet keyboard flow for every cell control:
## Up/Down move between rows, Enter commits (text cells)
## and moves down, Shift+Enter moves up, Ctrl+Enter adds a
## row, PageUp/PageDown change page keeping the position,
## and Left/Right/Home/End move across the row from
## non-text cells (text cells keep caret keys).
##
## Modified arrows must NOT be swallowed here: an
## unconditional Down handler would eat Ctrl+Down (jump to
## last row), Alt+Down (move row) and Shift+Down (select
## text), so the documented shortcuts would do nothing from
## a text cell. Likewise a LineEdit submits on
## Ctrl/Shift+Enter and consumes it, so those chords are
## intercepted before the control sees them. Plain arrows
## accept key-repeat echo: holding Down walks the column.
static func _wire_nav(ed, ctrl: Control, row: int, col: int, enter_moves: bool) -> void:
	ctrl.gui_input.connect(func(event):
		if event is InputEventKey and event.pressed:
			_cell_key(ed, ctrl, event, row, col))
	if enter_moves and ctrl is LineEdit:
		(ctrl as LineEdit).text_submitted.connect(func(_t):
			# A refused commit sets this (its handler runs first):
			# Enter stays on the bad cell instead of moving down
			# past the error like nothing happened.
			if ed._nav_suppressed:
				ed._nav_suppressed = false
				return
			# The commit hid/moved the row off this page
			# (rename out of the search, sort to another
			# page): refresh already queued the successor /
			# followed row, and advancing one more row from
			# the old index skipped the successor.
			if _committed_row_left_page(ed):
				return
			_focus_cell.call_deferred(ed, row + 1, col, 1))

## The just-committed row is no longer on this page (and
## the panel is not showing it): refresh's pending landing
## owns where focus goes next.
static func _committed_row_left_page(ed) -> bool:
	return ed._focused_row_known() and ed.table \
		and ed.table.has_row(ed._focused_rid) \
		and not ed._row_local.has(ed._focused_rid) \
		and not (ed._focus_in_panel and ed._row_editor_has \
			and ed._row_editor_rid == ed._focused_rid)

## True when the key was a cell-navigation chord. Accepts the
## event BEFORE acting: actions that rebuild the grid (add row,
## page change) free this control, and an accept_event afterwards
## no longer stopped the event reaching _unhandled_key_input —
## Ctrl+Enter added two rows, one per handler.
## Commit the focused cell before a navigation chord
## moves focus/selection/page: focus-exit alone committed
## AFTER the move, so a refused value was buried on the
## cell the user had left and _nav_suppressed stayed set
## to eat the next clean Enter. True when refused (the
## flag is consumed here; the commit already queued
## focus back on the bad cell and named the reason).
static func _commit_refused(ed) -> bool:
	ed._commit_focused()
	if ed._nav_suppressed:
		ed._nav_suppressed = false
		return true
	return false

static func _cell_key(ed, ctrl: Control, event: InputEventKey, row: int, col: int) -> bool:
	# Ctrl+Z/Y in a text cell: the LineEdit swallows the chord
	# even with no local undo history, so table undo would do
	# nothing from the commonest focus. Typed-but-uncommitted
	# text keeps its local undo; unchanged text routes to the
	# table.
	if event.ctrl_pressed and not event.alt_pressed and not event.meta_pressed \
			and event.physical_keycode in [KEY_Z, KEY_Y] and ctrl is LineEdit:
		if event.physical_keycode == KEY_Y and event.shift_pressed:
			return false  # Ctrl+Shift+Y is not a Datum chord
		if ctrl.has_meta("datum_original") \
				and (ctrl as LineEdit).text != str((ctrl.get_meta("datum_original") as Array)[0]):
			return false
		ctrl.accept_event()
		if event.physical_keycode == KEY_Z and not event.shift_pressed:
			ed.undo()
		else:
			ed.redo()
		return true
	# Keyboard row selection: the ops checkboxes are FOCUS_NONE
	# (Tab stays in cells), so a keyboard user could select all
	# shown rows (Ctrl+A) or none — never one row or a range.
	# Shift+Space toggles the focused row (Excel's select-row
	# chord); Shift+Up/Down extends the selection to the
	# neighbouring shown row and moves focus there, repeatable.
	# Shift+Space is Excel's select-row chord only while the
	# cell is not being typed in: mid-edit (text differs from
	# the stored original) it is just a space the user typed
	# with Shift still down after a capital, and eating it
	# both lost the character and selected the row instead.
	if event.shift_pressed and not event.ctrl_pressed \
			and not event.alt_pressed and not event.meta_pressed \
			and event.keycode in [KEY_SPACE, KEY_UP, KEY_DOWN] \
			and not (event.keycode == KEY_SPACE \
				and ctrl is LineEdit and ctrl.has_meta("datum_original") \
				and (ctrl as LineEdit).text \
					!= str((ctrl.get_meta("datum_original") as Array)[0])):
		ctrl.accept_event()  # before commit/rebuild frees ctrl
		if _commit_refused(ed):
			return true  # refused: stay on the bad cell
		if event.keycode == KEY_SPACE:
			if not event.echo:
				ed._toggle_focused_selection()
		else:
			ed._extend_selection(-1 if event.keycode == KEY_UP else 1, col)
		return true
	# Ctrl+Left/Right: jump to the id / last visible column,
	# the horizontal twin of Ctrl+Up/Down (first/last row).
	# Home/End only did this from non-text cells, so from the
	# commonest focus (a text cell) crossing a wide table was
	# Tab-by-Tab. A grid cell holds one value, not prose, so
	# the LineEdit word-jump gives way here; the Row Editor
	# and search box keep theirs (they never reach _cell_key).
	if event.ctrl_pressed and not event.alt_pressed \
			and not event.meta_pressed and not event.shift_pressed \
			and event.keycode in [KEY_LEFT, KEY_RIGHT]:
		ctrl.accept_event()
		if not event.echo:
			if _commit_refused(ed):
				return true  # refused: stay on the bad cell
			if not _committed_row_left_page(ed):
				_focus_cell(ed, row, 0 if event.keycode == KEY_LEFT else 9999)
		return true
	# Left/Right in a text cell: the caret owns the key while
	# editing (dirty text, or a caret with room to move), but
	# at the text edge — or with the whole value selected, the
	# state navigation lands in — the arrow crosses to the
	# neighbouring cell like every spreadsheet. Without the
	# edge rule, Right from a landed cell would only collapse
	# the selection, then walk the caret, and never leave the
	# cell: crossing a row would mean Tab or the mouse.
	# Home/End keep their caret meaning; Ctrl+Left/Right
	# already jump the row.
	if not event.ctrl_pressed and not event.alt_pressed \
			and not event.shift_pressed and not event.meta_pressed \
			and event.keycode in [KEY_LEFT, KEY_RIGHT] \
			and ctrl is LineEdit:
		var le := ctrl as LineEdit
		var dirty: bool = le.has_meta("datum_original") \
			and le.text != str((le.get_meta("datum_original") as Array)[0])
		var whole: bool = le.has_selection() \
			and le.get_selection_from_column() == 0 \
			and le.get_selection_to_column() == le.text.length()
		var at_edge: bool = whole or (le.caret_column <= 0 \
			if event.keycode == KEY_LEFT \
			else le.caret_column >= le.text.length())
		if dirty or not at_edge:
			return false
		ctrl.accept_event()
		if _commit_refused(ed):
			return true  # refused: stay on the bad cell
		_focus_cell(ed, row, col - 1 if event.keycode == KEY_LEFT \
			else col + 1, 0, -1 if event.keycode == KEY_LEFT else 1)
		return true
	# Tab / Shift+Tab at a page edge: native focus order left the
	# grid for the pager buttons instead of continuing on the
	# next/previous page like Down/Enter already do.
	if event.keycode == KEY_TAB and not event.ctrl_pressed \
			and not event.alt_pressed and not event.meta_pressed:
		var forward := not event.shift_pressed
		var at_edge := false
		if forward:
			at_edge = row == ed._focus_cells.size() - 1 \
				and ed.page < ed._page_count(ed._filtered_rows().size()) - 1 \
				and col >= _last_visible_col(ed)
			if at_edge and col >= 1:
				# Only from the cell's last focusable (an array
				# cell's earlier elements Tab to the next element).
				var panel: PanelContainer = ed._cell_panels.get(
					ed._focused_rid + "\n" + ed._focused_col_name)
				var focusables: Array = []
				if panel and is_instance_valid(panel):
					ed._collect_focusable(panel, focusables)
				at_edge = not focusables.is_empty() \
					and focusables[focusables.size() - 1] == ctrl
		else:
			at_edge = row == 0 and col == 0 and ed.page > 0
		if at_edge:
			ctrl.accept_event()  # before commit/rebuild frees ctrl
			ed._commit_focused()  # typed text lands before paging
			if ed._nav_suppressed:
				ed._nav_suppressed = false
				return true  # refused commit: stay on the bad cell
			ed._pending_focus_rid = ""
			ed._pending_focus_set = false
			ed._pending_focus_pos = [0, 0] if forward else [9999, 9999]
			ed.set_page(ed.page + 1 if forward else ed.page - 1)
			return true
		return false
	var is_enter: bool = event.keycode in [KEY_ENTER, KEY_KP_ENTER]
	var plain: bool = not event.ctrl_pressed and not event.alt_pressed \
		and not event.shift_pressed and not event.meta_pressed
	# Plain Enter in a custom pull editor commits and moves
	# down like a text cell (Buttons/TextEdits keep Enter as
	# activation/newline; push-only editors keep their own).
	var custom_root: Control = ed._custom_root_of(ctrl)
	var custom_enter: bool = plain and is_enter \
		and custom_root != null \
		and custom_root.has_method("get_cell_value") \
		and not (ctrl is BaseButton) and not (ctrl is TextEdit)
	# Plain Enter on a bool/enum/ref cell moves down like a
	# text cell (the Help promises "Enter move between
	# cells"): the native button activation toggled the bool
	# or opened the dropdown instead, so Enter both changed
	# data and stayed put. Space keeps the activation
	# (toggle / open the pick list). Buttons whose whole job
	# is opening an editor (array summary, texture pick,
	# colour) keep Enter as activation; Down leaves them.
	var enter_moves: bool = plain and is_enter \
		and (ctrl is CheckBox or ctrl is OptionButton)
	var handled := false
	if is_enter:
		handled = custom_enter or enter_moves \
			or (not event.alt_pressed \
			and not event.meta_pressed \
			and (event.ctrl_pressed or event.shift_pressed))
	elif plain:
		handled = event.keycode in [KEY_DOWN, KEY_UP, KEY_PAGEDOWN, KEY_PAGEUP] \
			or (not (ctrl is LineEdit) and event.keycode in \
				[KEY_LEFT, KEY_RIGHT, KEY_HOME, KEY_END])
	if not handled:
		return false
	ctrl.accept_event()
	if is_enter:
		if event.echo:
			return true
		if event.ctrl_pressed:
			if _commit_refused(ed):
				return true  # refused: no new row over it
			if event.shift_pressed and ed._focused_row_known() \
					and ed.table.has_row(ed._focused_rid):
				ed.insert_row_relative(ed._focused_rid, false)
			else:
				ed.add_row()
		elif custom_enter:  # plain Enter: commit, move down
			if not ed._commit_custom_pull(custom_root, true):
				ed._nav_suppressed = false
				return true  # refused: stay on the bad cell
			_focus_cell.call_deferred(ed, row + 1, col, 1)
		elif enter_moves:  # plain Enter on bool/enum/ref: move down
			_focus_cell.call_deferred(ed, row + 1, col, 1)
		else:  # Shift+Enter: commit, move up
			if custom_root != null \
					and custom_root.has_method("get_cell_value"):
				if not ed._commit_custom_pull(custom_root, true):
					ed._nav_suppressed = false
					return true
			elif ctrl is LineEdit and ctrl.has_meta("datum_commit"):
				(ctrl.get_meta("datum_commit") as Callable).call()
				if ed._nav_suppressed:
					ed._nav_suppressed = false
					return true
			if not _committed_row_left_page(ed):
				_focus_cell.call_deferred(ed, row - 1, col, -1)
		return true
	# Arrow/page navigation commits first (typed text and
	# custom pull editors alike), so a refusal keeps the
	# keyboard on the bad cell instead of focus-exit
	# committing after the move.
	if _commit_refused(ed):
		return true
	if _committed_row_left_page(ed):
		# Refresh queued the successor/followed row; moving
		# from the old index too would skip or fight it.
		return true
	match event.keycode:
		KEY_DOWN: _focus_cell(ed, row + 1, col, 1)
		KEY_UP: _focus_cell(ed, row - 1, col, -1)
		KEY_PAGEDOWN: ed._pending_focus_pos = [row, col]; ed.set_page(ed.page + 1)
		KEY_PAGEUP: ed._pending_focus_pos = [row, col]; ed.set_page(ed.page - 1)
		KEY_LEFT: _focus_cell(ed, row, col - 1, 0, -1)
		KEY_RIGHT: _focus_cell(ed, row, col + 1, 0, 1)
		KEY_HOME: _focus_cell(ed, row, 0)
		KEY_END: _focus_cell(ed, row, 9999)
	return true

## Grid focus column of the last column the view shows
## (0 = id only): category-hidden and invalid columns have
## no focusable cell, so they cannot be a Tab landing. Tab
## from the last visible column pages forward like Down/
## Enter, instead of leaving the grid for the pager while
## hidden columns sit to the right.
static func _last_visible_col(ed) -> int:
	var last := 0
	for i in ed.table.columns.size():
		var c: Variant = ed.table.columns[i]
		if c is Dictionary and ed._column_visible(c):
			last = i + 1
	return last

static func _row_has_focusable(ed, row: int) -> bool:
	if row < 0 or row >= ed._focus_cells.size():
		return false
	for c in ed._focus_cells[row]:
		if c is Control and is_instance_valid(c):
			return true
	return false

static func _focus_cell(ed, row: int, col: int, dir: int = 0,
		hdir: int = 0) -> void:
	ed._pending_focus_pos = []
	if row < 0:
		if ed.page > 0:
			ed.set_page(ed.page - 1)
			_focus_cell.call_deferred(ed, ed._focus_cells.size() - 1, col, -1)
		return
	if row >= ed._focus_cells.size():
		if ed.page < ed._page_count(ed._filtered_rows().size()) - 1:
			ed.set_page(ed.page + 1)
			_focus_cell.call_deferred(ed, 0, col, 1)
		return
	if not _row_has_focusable(ed, row):
		# An invalid (non-object) row has no cell to land on; Down/Up would
		# otherwise stick on the row above it forever.
		if dir != 0:
			_focus_cell(ed, row + dir, col, dir)
		else:
			for r in range(row + 1, ed._focus_cells.size()):
				if _row_has_focusable(ed, r):
					_focus_cell(ed, r, col)
					return
			for r in range(row - 1, -1, -1):
				if _row_has_focusable(ed, r):
					_focus_cell(ed, r, col)
					return
		return
	# Landing cell in this row. A Left/Right press (hdir)
	# scans in its own direction: category-hidden columns
	# have no cell, and the old left-only scan sent Right
	# back to the cell it started from, so Right could
	# never cross a hidden column while Left and Tab
	# skipped it. Other landings (preserve-restore, Down,
	# queued focus) take the nearest editable cell either
	# side, tie to the left — a focused column that just
	# hid landed on the id cell even when the next shown
	# column sat closer. No cell in the scan direction
	# (Right past the last shown column) leaves focus put.
	var cells: Array = ed._focus_cells[row]
	var order: Array = []
	if hdir > 0:
		order = range(maxi(col, 0), cells.size())
	elif hdir < 0:
		order = range(mini(col, cells.size() - 1), -1, -1)
	else:
		var at := clampi(col, 0, cells.size() - 1)
		for d in cells.size():
			if at - d >= 0: order.append(at - d)
			if d > 0 and at + d < cells.size():
				order.append(at + d)
	for c in order:
		if cells[c] is Control and is_instance_valid(cells[c]):
			(cells[c] as Control).grab_focus()
			if cells[c] is LineEdit: (cells[c] as LineEdit).select_all()
			return
