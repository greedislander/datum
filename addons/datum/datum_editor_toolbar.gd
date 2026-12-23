@tool
extends RefCounted
const EditorTheme := preload("datum_editor_theme.gd")
## Toolbar state for the editor: which row actions are
## live and what their tooltips name (selection vs the
## focused row, locked, empty scope), the width-driven
## compaction level, and every toolbar / footer / Row
## Editor header label for that level in one place.
## Static — the editor state these read/write (buttons,
## menus, table, selection, dirty/locked, compaction
## levels) and the editor helpers they call back into
## (scaled sizes, plurals, scope reason, filtered rows,
## pager sync) ride on the host passed by datum_editor.gd's
## same-name wrappers. Building the toolbar and wiring
## its actions stay in datum_editor.gd / datum_editor_menus.gd.

## Toolbar Duplicate/Remove act on the selection when there is
## one, else the focused row (Unreal's row actions); disabled
## when neither exists, with the tooltip naming the target.
static func _sync_toolbar_state(ed) -> void:
	var has_sel: bool = not ed.selected.is_empty()
	var has_focus: bool = ed.table != null and ed._focused_row_known() \
		and ed.table.has_row(ed._focused_rid)
	if ed.search:
		# Searching an empty sheet only traps: typed text
		# survived into the first rows and hid them behind
		# a no-match state. Grey it until a row exists
		# (text already typed stays editable to clear).
		var can_search: bool = ed.table != null \
				and (not ed.table.rows.is_empty() or ed.search.text != "")
		ed.search.editable = can_search
		ed.search.tooltip_text = \
			"Filter rows by id or any cell value — every word must match somewhere in the row (sword epic = name + rarity) (Ctrl+F focuses here; Enter jumps to the first shown row; Esc clears selection / search / Filter / Category / view sort one layer at a time, then returns to the grid)" if can_search else \
			"No rows to search yet — + Add Row first (search then filters by id or any cell value)"
	if ed.add_row_btn:
		ed.add_row_btn.disabled = ed.locked
		ed.add_row_btn.tooltip_text = \
			"Workspace is locked — unlock to add rows" if ed.locked \
			else "Add a row at the end and edit its id (Ctrl+Enter; a row's v menu inserts beside it)"
	if ed.add_col_btn:
		ed.add_col_btn.disabled = ed.locked
		ed.add_col_btn.tooltip_text = \
			"Workspace is locked — unlock to add columns" if ed.locked \
			else "Add a typed column (name, type, required, rules) — the schema every row follows (Ctrl+Alt+Enter)"
	# Save sync stood inside the add_col_btn guard with
	# no guard of its own: a build order change that
	# left add_col_btn null would have frozen the Save
	# label/tooltip (or crashed on a null save_btn).
	if ed.save_btn:
		ed._reserve_count_width(ed.save_btn, "Save *")
		_apply_toolbar_labels(ed)  # Save label honours compaction
		ed.save_btn.tooltip_text = "Save As… — this table has no file yet (Ctrl+S)" if ed.path.is_empty() \
			else "Save unsaved changes to %s (Ctrl+S)" % ed.path if ed.dirty \
			else "Saved to %s — no unsaved changes (Ctrl+S saves again)" % ed.path
	if ed.validate_btn:
		# Honest verdict glyph: neutral until Validate
		# ran at this data version, then success/warning.
		# Any edit bumps the version and the verdict
		# expires back to neutral — never a stale green.
		var verdict: int = ed._validate_verdict \
			if ed._validate_verdict_version == ed._data_version else -1
		# Neutral is text-only: every check glyph in the
		# editor theme reads as a verdict. Validate is
		# last on the bar, so the verdict icon appearing
		# shifts nothing after it.
		var vnames: Array = ["StatusSuccess"] \
			if verdict == 1 else ["StatusWarning"] \
			if verdict == 0 else []
		if vnames.is_empty():
			ed.validate_btn.icon = null
		for vname in vnames:
			if ed.has_theme_icon(vname, "EditorIcons"):
				ed.validate_btn.icon = ed.get_theme_icon(
					vname, "EditorIcons")
				break
		# Name the scope before the click: the report
		# covers every row/column, not the shown page
		# or the selection (the one toolbar action whose
		# tooltip never said what it would check).
		var vrows: int = ed.table.rows.size() if ed.table else 0
		var vcols: int = ed.table.columns.size() if ed.table else 0
		ed.validate_btn.tooltip_text = \
			"Validation report for all %d %s × %d %s (not just the shown page): every issue, per-column counts, copyable (required, min/max, patterns, refs…)" % [
				vrows, "row" if vrows == 1 else "rows",
				vcols, "column" if vcols == 1 else "columns"]
	if ed.browse_btn:
		ed.browse_btn.disabled = ed.path.is_empty()
		ed.browse_btn.tooltip_text = "Save this table first — Browse shows its file in the FileSystem dock" if ed.path.is_empty() \
			else "Show %s in the FileSystem dock" % ed.path
	if ed.reimport_btn:
		var src: Dictionary = ed._merge_source() \
			if ed.has_method("_merge_source") \
			else ed._merge_source_by_path.get(ed.path, {}) \
				if ed.path != "" else {}
		var src_file := str(src.get("file", ""))
		var src_ok := src_file != "" and FileAccess.file_exists(src_file)
		ed.reimport_btn.disabled = ed.locked or not src_ok
		ed.reimport_btn.tooltip_text = \
			"Workspace is locked — unlock to reimport (re-merge) %s" % src_file if ed.locked and src_file != "" \
			else "Workspace is locked — unlock to reimport" if ed.locked \
			else "Reimport %s: merge it into this table again by row id (unmentioned rows stay; one Undo reverts)" % src_file if src_ok \
			else "That merged file no longer exists: %s — Merge file (Import menu) picks a new one" % src_file if src_file != "" \
			else "Merge a CSV/JSON/Excel/table file once (Import menu) and Reimport repeats it in one click, Unreal-style"
	if ed.copy_btn:
		# Same scope rule as Edit → Copy TSV / Bulk: a
		# selection copies from behind the view, else the
		# shown rows — none shown is a grey action, not a
		# click that reports an error "Nothing to copy".
		var copy_reason: String = ed._scope_empty_reason(
			ed._filtered_rows().size() if ed.table else 0)
		ed.copy_btn.disabled = copy_reason != ""
		ed.copy_btn.tooltip_text = copy_reason \
			if copy_reason != "" \
			else "Copy the %d selected %s as TSV (Ctrl+C); paste into a spreadsheet" % [ed.selected.size(), ed._plural(ed.selected.size(), "row", "rows")] if has_sel \
			else "Copy every shown row as TSV (Ctrl+C) — check rows first to copy only those; paste into a spreadsheet"
	if ed.paste_btn:
		ed.paste_btn.disabled = ed.locked
		ed.paste_btn.tooltip_text = "Workspace is locked — unlock to paste rows" if ed.locked \
			else "Paste TSV rows from the clipboard, appended with duplicate ids made unique (Ctrl+V); one Undo reverts"
	if ed.duplicate_btn:
		ed.duplicate_btn.disabled = ed.locked or (not has_sel and not has_focus)
		ed.duplicate_btn.tooltip_text = \
			"Workspace is locked — unlock to duplicate rows" if ed.locked \
			else "Duplicate the %d selected %s; the copies become the selection (one undo step)" % [ed.selected.size(), ed._plural(ed.selected.size(), "row", "rows")] \
			if has_sel else \
			"Duplicate row '%s' below itself (Ctrl+Shift+D)" % ed._focused_rid \
			if has_focus else \
			"Select rows or click a row first, then Duplicate copies it"
	if ed.remove_btn:
		ed.remove_btn.disabled = ed.locked or (not has_sel and not has_focus)
		ed.remove_btn.tooltip_text = \
			"Workspace is locked — unlock to remove rows" if ed.locked \
			else "Remove the %d selected %s (one undo step; Delete key while not editing a cell)" % [ed.selected.size(), ed._plural(ed.selected.size(), "row", "rows")] \
			if has_sel else \
			"Remove row '%s' (undoable)" % ed._focused_rid \
			if has_focus else \
			"Select rows or click a row first, then Remove deletes it"

## Toolbar compaction level from the screen width. Thresholds
## are in unscaled px (editor scale multiplies chrome and
## window alike): full labels need ~1420 (Duplicate/Remove/
## Validate carry editor icons beside their words), short
## labels fit ~1100 on one row, very narrow drops menu
## arrows before anything wraps (separators stay: ~24px).
static func _sync_toolbar_compact(ed,
		queue_header: bool = false) -> void:
	if ed.size.x <= 0.0:
		return
	# Thresholds measured against the visible bar
	# (Browse/Reimport/Lock/Copy/Paste are menu-only):
	# the old 1150/1420 put a normal docked editor
	# (~1024 main screen at 1600) into the very-narrow
	# abbreviations — "+ Col.", icon-only Duplicate,
	# no menu arrows — with ~300px of bar to spare.
	var level := 0
	if ed.size.x < ed._scaled(970.0):
		level = 2
	elif ed.size.x < ed._scaled(1080.0):
		level = 1
	var footer_level := 2 if ed.size.x < ed._scaled(900.0) \
		else 1 if ed.size.x < ed._scaled(1080.0) else 0
	if ed.toolbar_bar and (level != ed._toolbar_compact \
			or footer_level != ed._footer_compact):
		ed._toolbar_compact = level
		ed._footer_compact = footer_level
		_apply_toolbar_labels(ed)
	# The header title sheds by measured width, not by
	# compaction level: every resize re-runs it, level
	# change or not (deferred from resize notifications
	# so a layout storm coalesces).
	if queue_header:
		ed._queue_header_sync()
	else:
		_sync_header_title(ed)

## Every toolbar label for the current compaction level, in
## one place: Save/Lock/File carry state (dirty star,
## locked), and writing them from three different sync
## paths would fight a resize. Icon-only only where the
## editor theme actually supplied an icon — outside the
## editor the short/full word stays, never a blank button.
## Tooltips are untouched and still name every action.
static func _apply_toolbar_labels(ed) -> void:
	if not ed.toolbar_bar:
		return
	var lvl: int = ed._toolbar_compact
	var menus := [[ed.file_menu, "File"], [ed.import_menu, "Import"],
		[ed.export_menu, "Export"], [ed.edit_menu, "Edit"],
		[ed.analyze_menu, "Analyze"]]
	for pair in menus:
		var mb: MenuButton = pair[0]
		if mb:
			var star := " *" if mb == ed.file_menu and ed.dirty else ""
			mb.text = str(pair[1]) + star \
				+ ("" if lvl >= 2 else " ▾")
			if lvl > 0 and mb == ed.file_menu:
				mb.custom_minimum_size.x = 0.0
	var icon_only := func(b: Button, full: String) -> String:
		return "" if lvl > 0 and b != null and b.icon != null \
			else full
	if ed.save_btn:
		ed.save_btn.text = ("*" if ed.dirty else "") \
			if lvl > 0 and ed.save_btn.icon != null \
			else ("Save *" if ed.dirty else "Save")
		if lvl > 0:
			ed.save_btn.custom_minimum_size.x = 0.0
	# Paired actions go icon-only together or not at all: a theme missing
	# one icon of the pair would otherwise leave "Undo" as a word beside an
	# icon-only Redo, which would read as two different kinds of action.
	var undo_pair: bool = lvl > 0 and ed.undo_btn != null \
		and ed.redo_btn != null and ed.undo_btn.icon != null \
		and ed.redo_btn.icon != null
	if ed.undo_btn: ed.undo_btn.text = "" if undo_pair else "Undo"
	if ed.redo_btn: ed.redo_btn.text = "" if undo_pair else "Redo"
	if ed.add_row_btn:
		ed.add_row_btn.text = "+ Add Row" if lvl == 0 else "+ Row"
	# Duplicate/Remove are a pair like Copy/Paste: editor
	# icons beside the words when wide, icon-only together
	# when very narrow — the old "Dup."/"Del." clipped words
	# were the only abbreviations left on the bar, and the
	# icons cost less width than the abbreviations did.
	# Outside the editor (no icons) the full words stay.
	var dup_pair: bool = lvl >= 2 and ed.duplicate_btn != null \
		and ed.remove_btn != null \
		and ed.duplicate_btn.icon != null \
		and ed.remove_btn.icon != null
	if ed.duplicate_btn:
		ed.duplicate_btn.text = "" if dup_pair else "Duplicate"
	if ed.remove_btn:
		ed.remove_btn.text = "" if dup_pair else "Remove"
	var clip_pair: bool = lvl > 0 and ed.copy_btn != null \
		and ed.paste_btn != null and ed.copy_btn.icon != null \
		and ed.paste_btn.icon != null
	if ed.copy_btn: ed.copy_btn.text = "" if clip_pair else "Copy"
	if ed.paste_btn: ed.paste_btn.text = "" if clip_pair else "Paste"
	if ed.add_col_btn:
		ed.add_col_btn.text = "+ Add Column" if lvl == 0 \
			else "+ Column" if lvl == 1 else "+ Col."
	if ed.validate_btn:
		# Never renamed to "Check" when narrow: Validate is
		# the name in the palette, Help and docs, and the
		# icon-only Undo (RotateLeft) freed the width.
		ed.validate_btn.text = "Validate"
	if ed.browse_btn:
		ed.browse_btn.text = icon_only.call(ed.browse_btn, "Browse")
	if ed.reimport_btn:
		ed.reimport_btn.text = icon_only.call(ed.reimport_btn, "Reimport")
	if ed.lock_btn:
		ed.lock_btn.text = ("🔒" if ed.locked else "🔓") if lvl >= 2 \
			else ("🔒 Locked" if ed.locked else "🔓 Lock")
		if lvl > 0:
			ed.lock_btn.custom_minimum_size.x = 0.0
	# Group separators stay at every width: they cost
	# ~24px total, and without them the narrow toolbar
	# read as one undifferentiated run of actions (menus /
	# save+history / row actions / schema / rare actions
	# blurred together at docked width).
	for child in ed.toolbar_bar.get_children():
		if child is VSeparator:
			(child as VSeparator).visible = true
	# Header band compacts with the toolbar: at very narrow
	# widths "? Help" squeezed the search field and title;
	# the ? (and its icon/tooltip) still names the action.
	# _sync_header_title below may shed further by measure.
	if ed.help_btn:
		ed.help_btn.text = ("" if ed.help_btn.icon != null else "?") \
			if lvl >= 2 else "? Help"
	# Footer compacts with the toolbar: at docked/narrow
	# widths the full selection labels + 220px status
	# minimum wrapped the footer to two lines, stranding
	# "Clear selection" alone beside the status verdict.
	# Short names (tooltips still spell them out), a
	# narrower status floor, and no "Rows/page:" caption
	# at the tightest level keep it on one line.
	if ed.status:
		ed.status.custom_minimum_size.x = ed._scaled(
			150.0 if ed._footer_compact > 0 else 220.0)
	# Pager words are the footer's widest dead weight at
	# docked widths: First/Prev/Next/Last (~150px) pushed
	# Stats onto a second line and squeezed the status
	# verdict to an ellipsis at a 1600px window with both
	# docks open. Compact levels use the usual page glyphs
	# (tooltips still name each button and its key); the
	# wide footer keeps the words.
	var pager_glyphs: bool = ed._footer_compact > 0
	for pair in [[ed.pager_first, "First", "«"],
			[ed.pager_prev, "Prev", "‹"],
			[ed.pager_next, "Next", "›"],
			[ed.pager_last, "Last", "»"]]:
		var pb: Button = pair[0]
		if pb:
			pb.text = str(pair[2]) if pager_glyphs \
				else str(pair[1])
			pb.custom_minimum_size.x = ed._scaled(26.0) \
				if pager_glyphs else 0.0
	# _update_pager syncs toolbar state, which re-applies
	# labels: guard so the footer refresh runs once.
	if ed.table and ed.pager and not ed._applying_toolbar_labels:
		ed._applying_toolbar_labels = true
		ed._update_pager(ed._filtered_rows().size())
		ed._applying_toolbar_labels = false
	# Row Editor header compacts with the toolbar: its
	# fixed title + 140px pick + 200px filter + three
	# 88px actions set a 951px screen minimum, clipping
	# Remove at a 900px main screen. Narrow: title yields
	# (the pick still names the row), filter/pick shrink,
	# actions shorten (tooltips keep the full words).
	if ed.row_editor_title:
		ed.row_editor_title.visible = lvl < 2
	if ed.row_editor_pick:
		ed.row_editor_pick.custom_minimum_size.x = ed._scaled(
			96.0 if lvl >= 2 else 140.0)
	if ed.row_editor_filter:
		ed.row_editor_filter.custom_minimum_size.x = ed._scaled(
			124.0 if lvl >= 2 else 200.0)
	if ed.row_editor_filter_count:
		ed.row_editor_filter_count.custom_minimum_size.x = \
			ed._scaled(28.0 if lvl >= 2 else 44.0)
	for pair in [[ed.row_editor_reset_btn, "Reset row", "Reset"],
			[ed.row_editor_dup_btn, "Duplicate", "Dup."],
			[ed.row_editor_remove_btn, "Remove", "Remove"]]:
		var ab: Button = pair[0]
		if ab:
			ab.text = str(pair[2]) if lvl >= 2 else str(pair[1])
			ab.custom_minimum_size.x = ed._scaled(
				62.0 if lvl >= 2 else 88.0)
	if ed.home_btn:
		# Default wording; _sync_header_title may shorten
		# it to "← Tables" only after every lower-priority
		# header item has shed.
		ed.home_btn.text = "← All Tables"
	_sync_header_title(ed)

## Width of [text] in [ctrl]'s real font at its real
## size — the header shed decisions below measure, they
## do not guess from character counts or style names.
static func _measure_text(ctrl: Control, text: String) -> float:
	var font := ctrl.get_theme_font("font")
	var px := ctrl.get_theme_font_size("font_size")
	return font.get_string_size(text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, px).x

## Minimum width of a header button showing [text]:
## real font measure + its stylebox insets + icon.
## Variant widths are measured, never applied, while
## deciding sheds — restoring-then-shedding churned
## the band's minimum width through every intermediate
## state, and at a narrow main screen the editor
## oscillated its allocation until the message queue
## overflowed. Only the final state is applied, and
## only where it differs from what is already shown.
static func _header_btn_min(btn: Button,
		text: String) -> float:
	if btn == null:
		return 0.0
	var w := _measure_text(btn, text)
	var sb := btn.get_theme_stylebox("normal")
	if sb:
		w += sb.content_margin_left + sb.content_margin_right
	if btn.icon:
		w += btn.icon.get_width()
		if text != "":
			w += float(btn.get_theme_constant("h_separation"))
	return w

## Header width left for title + search + Row Type
## under one shed state [st]: the editor width minus
## panel margins, separations, and the fixed items'
## measured minimums (home, Actions, Help, separator).
static func _header_avail(ed, head: Control,
		st: Dictionary) -> float:
	var fixed := 0.0
	var panel: PanelContainer = null
	var up: Node = head.get_parent()
	while up != null and panel == null:
		panel = up as PanelContainer
		up = up.get_parent()
	if panel:
		var sb := panel.get_theme_stylebox("panel")
		if sb:
			fixed += sb.content_margin_left \
				+ sb.content_margin_right
	fixed += _header_btn_min(ed.home_btn, st.home_text)
	fixed += _header_btn_min(ed.actions_btn,
		st.actions_text)
	fixed += _header_btn_min(ed.help_btn, st.help_text)
	for child in head.get_children():
		if child is VSeparator:
			fixed += child.get_combined_minimum_size().x
	var visible := 6  # home, sep, title, search,
	# actions, help
	if st.row_alloc > 0.0:
		visible += 1
	if visible > 1:
		fixed += float(head.get_theme_constant(
			"separation")) * float(visible - 1)
	return ed.size.x - fixed

## Try to fit a title of [need] px beside the Row
## Type. Row Type is never an ellipsized stub
## ("Row Typ..." named nothing): it shows in full,
## else as the bare class name, else not at all —
## and cheaper items shed first (the Actions word,
## the Help word, search width, the All Tables
## wording) before it shortens or hides. Pure
## decision — returns the shed state, mutates
## nothing. Measured against the real fixed widths,
## so the title itself is the last thing to give.
static func _header_fit(ed, head: Control,
		need: float) -> Dictionary:
	var row_full: String = ed._row_type_full_text \
		if ed._row_type_full_text != "" \
		else (ed.row_type_label.text \
			if ed.row_type_label else "")
	var row_short := row_full.trim_prefix("Row Type: ")
	var forms: Array = []
	if row_full != "" and ed.row_type_label:
		forms.append(row_full)
		if row_short != row_full and row_short != "":
			forms.append(row_short)
	forms.append("")
	for form in forms:
		var row_need := 0.0
		if form != "":
			# Buffer past the raw string width, like
			# the title: the shaped rendering runs
			# wider than get_string_size, and +2 left
			# the real editor ellipsizing the class
			# name's last characters at docked width.
			row_need = minf(_measure_text(
				ed.row_type_label, form)
				+ ed._scaled(16.0),
				ed._scaled(300.0))
		for stage in 5:
			var st := {
				"actions_text": "Actions",
				"help_text": ("" if ed.help_btn \
					and ed.help_btn.icon != null else "?") \
					if ed._toolbar_compact >= 2 else "? Help",
				"home_text": "← All Tables",
				"search_min": ed._scaled(150.0),
				"row_alloc": row_need,
				"row_text": form,
				"fits": false, "avail": 0.0,
			}
			if stage >= 1 and ed.actions_btn \
					and ed.actions_btn.icon != null:
				st.actions_text = ""
			if stage >= 2:
				st.help_text = "" if ed.help_btn \
					and ed.help_btn.icon != null else "?"
			if stage >= 3:
				st.search_min = ed._scaled(120.0)
			if stage >= 4:
				st.home_text = "← Tables"
			var avail := _header_avail(ed, head, st)
			st.avail = avail
			st.fits = avail - float(st.search_min) \
				- row_need >= need
			if st.fits:
				return st
			if form == "" and stage == 4:
				return st
	return {"actions_text": "Actions", "help_text": "?",
		"home_text": "← Tables",
		"search_min": ed._scaled(120.0),
		"row_alloc": 0.0, "row_text": "",
		"fits": false, "avail": 0.0}

## Header title allocation for the current width.
## The full title (name + state + path) is measured
## with its real font and reserved as the label's
## minimum, so search expansion and Row Type can no
## longer starve it into an ellipsis while they sit
## at full width. If the full title still cannot
## fit after every shed, the path suffix drops (the
## name and its state outrank it; the tooltip and
## footer keep the path) and the sheds retry against
## the shorter text, restoring whatever then fits.
static func _sync_header_title(ed) -> void:
	ed._header_sync_queued = false
	if not ed.title_label or not ed.search \
			or ed.size.x <= 0.0 or ed._header_syncing:
		return
	var head := ed.title_label.get_parent() as Control
	if head == null:
		return
	var full: String = ed._title_full_text \
		if ed._title_full_text != "" else ed.title_label.text
	var name_only: String = ed._title_name_text \
		if ed._title_name_text != "" else full
	var key := "%d|%s|%s|%s|%d|%s|%d|%d|%d" % [
		int(ed.size.x), full,
		name_only,
		ed._row_type_full_text,
		ed._toolbar_compact, ed._theme_signature,
		ed.title_label.get_theme_font_size("font_size"),
		1 if ed.actions_btn and ed.actions_btn.icon else 0,
		1 if ed.help_btn and ed.help_btn.icon else 0]
	if key == ed._header_sync_key \
			and ed.title_label.text == ed._header_chosen_text \
			and (ed.home_btn == null or ed.home_btn.text \
				in ["← All Tables", "← Tables"]) \
			and (ed.help_btn == null or ed.help_btn.text \
				in ["? Help", "", "?"]) \
			and (ed.actions_btn == null \
				or ed.actions_btn.text in ["Actions", ""]):
		return
	ed._header_syncing = true
	# Buffer past the raw string width: the label's
	# shaped rendering runs a few px wider than
	# get_string_size, and a small buffer left the real
	# editor ellipsizing the last characters.
	var need: float = _measure_text(ed.title_label, full) \
		+ ed._scaled(16.0)
	var st := _header_fit(ed, head, need)
	var chosen := full
	if not st.fits and name_only != full:
		chosen = name_only
		need = _measure_text(ed.title_label, name_only) \
			+ ed._scaled(16.0)
		st = _header_fit(ed, head, need)
	# Apply only what differs from the shown state.
	if ed.actions_btn and ed.actions_btn.text != st.actions_text:
		ed.actions_btn.text = st.actions_text
	if ed.help_btn and ed.help_btn.text != st.help_text:
		ed.help_btn.text = st.help_text
	if ed.home_btn and ed.home_btn.text != st.home_text:
		ed.home_btn.text = st.home_text
	var row_alloc: float = st.row_alloc
	if ed.row_type_label:
		# The chosen form fits whole or hides; pin
		# both bounds to its measured need so the
		# container cannot ellipsize it into a stub.
		if ed.row_type_label.text != st.row_text \
				and st.row_text != "":
			ed.row_type_label.text = st.row_text
		if ed.row_type_label.visible != (row_alloc > 0.0):
			ed.row_type_label.visible = row_alloc > 0.0
		if not is_equal_approx(
				ed.row_type_label.custom_minimum_size.x,
				row_alloc):
			ed.row_type_label.custom_minimum_size.x = row_alloc
		var want_max: float = row_alloc \
			if row_alloc > 0.0 else ed._scaled(300.0)
		if not is_equal_approx(
				EditorTheme._cap_width_of(ed.row_type_label),
				want_max):
			EditorTheme._cap_width(ed.row_type_label, want_max)
	if not is_equal_approx(ed.search.custom_minimum_size.x,
			float(st.search_min)):
		ed.search.custom_minimum_size.x = st.search_min
	if ed.title_label.text != chosen:
		ed.title_label.text = chosen
	var title_min := clampf(need, 0.0, maxf(0.0,
		float(st.avail) - float(st.search_min) - row_alloc))
	if not is_equal_approx(
			ed.title_label.custom_minimum_size.x, title_min):
		ed.title_label.custom_minimum_size.x = title_min
	ed._header_chosen_text = chosen
	ed._header_sync_key = key
	ed._header_syncing = false

