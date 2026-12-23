@tool
extends RefCounted
## Help dialog (? Help in the header): the plain tour
## text, its heading markup, the soft-inset label style,
## and the dialog build/open. Static — the editor state
## it reads or replaces (the dialog and label controls)
## and the editor helpers it calls back into (palette,
## font size, scaling, flat stylebox, button radius)
## ride on the host passed by datum_editor.gd's same-name
## wrappers. Colours derive live from the editor theme
## through the host palette; no colours of its own.

const Helpers := preload("datum_editor_helpers.gd")

const HELP_TEXT := """Datum — typed spreadsheet data for your game.

START HERE
1. Pick a table
   • The tab opens on All Tables: the project's tables
     (first 120 shown; the count says so when capped).
   • Search (Ctrl+F) or sort the row list; click a row
     (or Enter) to open it. Column headers sort too.
   • The top toolbar creates and fetches: + New Table…,
     Open…, or Import… (CSV / JSON / XLSX).
   • ← All Tables (top-left, or File ▾ → Table browser…)
     returns here any time. Unsaved edits wait behind it.
   • Right-click a table → Delete table… removes its file
     (and its own generated row class / id enum beside it);
     it asks first, and Enter keeps the table.

2. Shape the columns
   • + Add Column (Ctrl+Alt+Enter): name, type, default,
     required first; rules (unique, min/max, pattern,
     category, display name) under More options.
   • New Table starting columns ask name + type only;
     default and required are set later in Edit Column.
   • Column header ▾: edit, change type, duplicate, insert,
     fill, sort, set width, delete. Right-click does the same.
   • Drag a header's right edge to resize; double-click it
     for auto width. Click a header to sort by it. The
     header row stays pinned while rows scroll under it.
   • Double-click the table name (top) to rename it in
     place; Enter confirms, Esc cancels.

3. Add and edit rows
   • + Add Row (Ctrl+Enter), or double-click the empty area.
     Clicking anywhere that is not a field — the header row,
     empty area, ops column, toolbar background — or pressing
     Esc deselects the focused row, even when rows fill the
     whole pane; a pending edit is committed first. In the
     Row Editor, clicking a label, section bar or background
     clears the field focus and keeps the row shown.
     The selected/focused row carries a soft wash of the
     editor theme's accent colour.
   • Edit cells inline. Hovering only tints the row; the
     field box appears once you click into a cell.
   • An accent dot beside Page (and on each changed/new
     row) marks unsaved changes — hover it for the
     count; Ctrl+S saves.
   • Invalid values are refused with the reason; the old
     value is kept. Rule-breaking cells get a red left edge.
   • Row ▾: duplicate, insert, move, copy as TSV, delete.
     Right-clicking a cell in the row opens the same menu.
   • The Row Editor below the grid shows the focused row as
     a property sheet — arrays, structs, curves, gradients
     and textures get full editors there.
   • Check rows to act on them together (Duplicate, Remove,
     Copy, Bulk edit). Shift+click selects a range.

4. Save and use it in code
   • Ctrl+S saves the table file (.tres, .res or .datum;
     the first save asks where, Ctrl+Shift+S saves as).
   • Read a row in one line:
       var sword = Datum.row("res://data/weapons.tres", "sword")
       print(sword.damage)
   • Edit ▾ → Generate Row Class (.gd)… writes a typed
     class per table.
   • @export var weapon: DatumRowRef gives an Inspector picker.

FINDING THINGS
• This Help (? Help): type in its search box to filter
  the tour to matching lines (Esc clears; Down reads
  the text, Ctrl+F returns to the search box).
• Search (Ctrl+F): filters by id or any cell value.
• Actions (Ctrl+Shift+K): find any action by name —
  type pivot, merge, validate… (Esc clears the search
  first, again closes)
• From anywhere else in the editor (and in the table
  browser), Godot's command palette (Ctrl+Shift+P)
  has Datum: Open Datum,
  Datum: New Table and Datum: Table Browser (All Tables).
• Edit ▾ → Filter…: conditions rows must all match.
• Invalid only: just the rows Validate flags.
• Validate: every problem in the table, listed at once.

KEYBOARD
  Ctrl+S save            Ctrl+Z undo, Ctrl+Shift+Z / Ctrl+Y redo
  Ctrl+F search          Ctrl+H find & replace
  Ctrl+Shift+K actions
  Ctrl+A select all shown rows — inside a text cell or
    the search box it selects that text instead
  Ctrl+C / Ctrl+X / Ctrl+V copy / cut / paste rows (TSV) —
    inside a text cell or the search box they copy / cut /
    paste text instead
  Ctrl+Enter add row     Ctrl+Shift+Enter insert row below
  Ctrl+Alt+Enter add column
  Ctrl+Shift+D duplicate focused row
  F2 rename focused row id
  Alt+Up / Alt+Down move row    Alt+Left / Alt+Right move column
  Shift+F10 row menu     Ctrl+Shift+F10 column menu
  Shift+Space select focused row
  Shift+Up / Shift+Down extend selection
  Ctrl+Up / Ctrl+Down first / last row
  Ctrl+Left / Ctrl+Right id / last column
  Ctrl+Home / Ctrl+End first / last page
  Up / Down / Enter move between cells (Shift+Enter goes up)
  Left / Right cross cells at the text edge (caret keys while typing)
  Tab next cell          PageUp / PageDown change page
  Delete deletes selected rows; with none selected, resets
    the focused cell to its column default — inside a text
    cell or the search box, Delete deletes text instead
  Esc cancels an edit, then clears selection, search,
    Filter, Category, locked view sort and finally the
    focused row, one layer at a time

IMPORT, EXPORT, MERGE
• Import file… replaces the table (asks first if unsaved).
  Foreign files import too: Unreal CSV/JSON (Row Name /
  "Name" key), a plain spreadsheet CSV/XLSX, or a JSON array
  of row objects — untyped columns get their type inferred
  from the cells, named in the status line.
• Merge file into table… previews the diff (added rows,
  changed cells old → new, issues), then updates rows by
  id; rows/columns the file does not mention stay.
  One Undo reverts a merge.
• Merge Google Sheet… fetches an anyone-with-link sheet
  and previews the merge by row id (private sheets need
  OAuth, not implemented).
• Reimport / Re-merge repeats the last merged file,
  preview first.
• Export: CSV (schema line keeps rules on re-import, or
  plain for spreadsheets), JSON, XLSX, binary .datum,
  selected/shown rows, chosen columns, translations.

ANALYZE (read-only tools)
• Compare: how another table file differs from this one.
• Highlight outliers: numeric cells past the Tukey fence.
• Curve: preview stat scaling between two numeric columns.
• Pivot / cross-tab: count/sum/avg/min/max/median/mode matrix.
• Relationship graph: ref columns as list + Mermaid flowchart.
• Conditional formatting: tint cells matching a rule.
• Change history: this session's edits, adds, saves.

COLUMNS IN DEPTH
• Types: string, int, float, bool, enum, color, vector2/3,
  texture, scene, resource, ref, array, struct, curve,
  gradient, stringname, random_range.
• Change type… converts every cell and the default together;
  if any cell would lose data, nothing changes and the row
  is named. Regenerate the row class afterwards.
• ref columns store a row id from another table (another
  case spelling of the id still resolves); texture,
  scene and resource columns store a res:// path.
• Renaming a row id checks referencing tables first and
  previews exactly which files would be rewritten.
• Category groups columns (header + Row Editor show it;
  Edit ▾ → Category filter… shows one at a time, Esc = all).
• Display name is an alias for the header only; code and
  exports keep the code name.
• Schema migration (Edit ▾) upgrades rows to another
  table's schema, with a dry-run preview first.

GOOD TO KNOW
• Sorting reorders stored rows (Undo reverts). While
  locked it is view-only; a third header click or Esc
  returns to stored order.
• Lock makes the workspace view-only and travels in the file.
• The id column stays pinned while scrolling sideways
  (Edit ▾ → Freeze id column). Compact rows fits more rows.
• Rows changed since the last save carry a ● mark.
• File ▾ → Reload from file re-reads the file (Revert unsaved
  changes while dirty). Edit ▾ → Clear all rows keeps
  the schema; one Undo restores.
• Drag a texture/scene/resource file from the FileSystem
  dock onto its cell to set it.
• Full docs ship in the addon's docs/ folder.
"""

## A heading line of the tour (ALL-CAPS section or a
## numbered step): the filter keeps it above its matching
## lines so a hit still says which part of the tour it
## belongs to.
static func _is_help_heading(t: String) -> bool:
	return (t.length() >= 4 and t == t.to_upper()
		and t != t.to_lower()) \
		or (t.length() > 3 and t[0].is_valid_int()
			and t.substr(1, 2) == ". ")

## Entries of the tour matching every word of the query
## (headings kept as context, not counted). An entry is a
## bullet with its continuation lines, so a hit reads as
## the whole thought, not the one wrapped line that
## happened to carry the word. The tour is long enough
## that finding "merge" meant scrolling the whole wall;
## the search box filters it like every other list here.
static func _help_blocks() -> Array:
	var blocks: Array = []
	var heading := ""
	var fresh_heading := false
	var first := true
	for line in HELP_TEXT.split("\n"):
		var t := line.strip_edges()
		if t == "":
			continue
		if first:
			first = false
			continue
		if _is_help_heading(t):
			heading = line
			fresh_heading = true
			continue
		# A heading ends the previous entry: KEYBOARD's indented shortcut
		# lines would otherwise continue the last FINDING THINGS bullet,
		# under the wrong heading.
		if not fresh_heading and line.begins_with("  ") \
				and not blocks.is_empty() \
				and str(blocks[-1].lines[0]).begins_with("•"):
			blocks[-1].lines.append(line)
		else:
			blocks.append({"heading": heading, "lines": [line]})
		fresh_heading = false
	return blocks

static func _help_block_matches(block: Dictionary,
		words: Array) -> bool:
	# Headings are searchable too: "keyboard" and
	# "columns depth" named sections whose entries never
	# repeat the heading words, so they matched nothing.
	var low := Helpers._normalize_search(
		str(block.get("heading", "")) + "\n"
		+ "\n".join(block.lines))
	for w in words:
		if not low.contains(w):
			return false
	return true

static func _help_match_count(query: String) -> int:
	var words := Helpers._query_words(Helpers._normalize_search(query.strip_edges()))
	if words.is_empty():
		return -1
	var n := 0
	for block in _help_blocks():
		if _help_block_matches(block, words):
			n += 1
	return n

## Help markup from the plain tour text: section headings
## (ALL-CAPS lines, numbered steps) step up in size and
## take the accent-leaning palette tone, so the wall of
## text scans as organized sections. Colours derive live
## from the editor theme; parsed text is unchanged. A
## query keeps only matching entries under their heading.
static func _help_bbcode(ed, query: String = "") -> String:
	var pal: Dictionary = ed._pal()
	var head_c: Color = (pal.accent as Color).lerp(
		Color(pal.text, 1.0), 0.5)
	var words := Helpers._query_words(Helpers._normalize_search(query.strip_edges()))
	var out: Array = []
	if not words.is_empty():
		var shown_heading := ""
		for block in _help_blocks():
			if not _help_block_matches(block, words):
				continue
			if str(block.heading) != "" \
					and str(block.heading) != shown_heading:
				shown_heading = str(block.heading)
				out.append("[font_size=%d][color=#%s]%s[/color][/font_size]"
					% [ed._ui_font_size() + 3, head_c.to_html(false),
						shown_heading.replace("[", "[lb]")])
			for line in block.lines:
				out.append(str(line).replace("[", "[lb]"))
		if out.is_empty():
			var shown_q := query.strip_edges()
			if shown_q.length() > 80:
				shown_q = shown_q.left(79) + "…"
			return "No help entry matches \"%s\" — clear the search to read the whole tour." \
				% shown_q.replace("[", "[lb]")
		return "\n".join(out)
	var first := true
	for line in HELP_TEXT.split("\n"):
		var t := line.strip_edges()
		var esc := line.replace("[", "[lb]")
		if first and t != "":
			out.append("[font_size=%d][color=#%s]%s[/color][/font_size]"
				% [ed._ui_font_size() + 4, head_c.to_html(false), esc])
			first = false
		elif t.length() >= 4 and t == t.to_upper() \
				and t != t.to_lower():
			out.append("[font_size=%d][color=#%s]%s[/color][/font_size]"
				% [ed._ui_font_size() + 3, head_c.to_html(false), esc])
		elif t.length() > 3 and t[0].is_valid_int() \
				and t.substr(1, 2) == ". ":
			out.append("[font_size=%d][color=#%s]%s[/color][/font_size]"
				% [ed._ui_font_size() + 1, head_c.to_html(false), esc])
		else:
			out.append(esc)
	return "\n".join(out)

## Re-filter the tour from the search box and name the
## hit count beside it (blank while unfiltered, so the
## row does not reflow on the first letter).
static func _apply_help_filter(ed) -> void:
	if not ed.help_label or not ed.help_search:
		return
	var q: String = ed.help_search.text
	ed.help_label.text = _help_bbcode(ed, q)
	if ed.help_count:
		var n := _help_match_count(q)
		ed.help_count.text = "" if n < 0 else \
			"%d matching %s" % [n, "entry" if n == 1 else "entries"]

## Soft inset for the Help text: dialog surface stepped
## down a touch, hairline edge — the copied native
## RichTextLabel box was a near-black slab inside the
## dialog. Re-applied on theme change via _style_dialogs.
static func _style_help_label(ed) -> void:
	if not ed.help_label:
		return
	var pal: Dictionary = ed._pal()
	var bg: Color = (pal.dialog as Color).darkened(0.18) \
		if (pal.dialog as Color).get_luminance() < 0.5 \
		else (pal.dialog as Color).darkened(0.06)
	bg.a = 1.0
	ed.help_label.add_theme_stylebox_override("normal",
		ed._flat(bg, pal.dialog_border, 1, ed._button_radius(),
			Vector4(ed._scaled(12.0), ed._scaled(10.0),
				ed._scaled(12.0), ed._scaled(10.0))))
	ed.help_label.add_theme_constant_override("line_separation",
		ed._scaled_int(3.0))
	if ed.help_label.bbcode_enabled:
		# A theme change mid-filter keeps the filter.
		ed.help_label.text = _help_bbcode(ed,
			ed.help_search.text if ed.help_search else "")
	_size_help(ed)

## Help size measured live: width from the tour's widest
## line in its own font (a fixed unscaled 600 left a dead
## strip beside the hard-wrapped text), height as 26
## lines of that font plus the box padding — a fixed
## scaled 460px viewport showed fewer lines at large
## fonts and overflowed short windows. The live viewport
## caps the height so the dialog always fits the window
## it opens in; the tour scrolls inside. Measured from
## the full tour text, so filtering never resizes it.
static func _size_help(ed) -> void:
	if not ed.help_label:
		return
	var font: Font = ed.help_label.get_theme_font(
		"normal_font", "RichTextLabel")
	var font_size: int = ed.help_label.get_theme_font_size(
		"normal_font_size", "RichTextLabel")
	var widest := 0.0
	for line in HELP_TEXT.split("\n"):
		widest = maxf(widest, font.get_string_size(line,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
	var line_h: float = font.get_height(font_size) \
		+ ed._scaled(3.0)
	var height: float = clampf(26.0 * line_h + ed._scaled(20.0),
		ed._scaled(320.0), ed._scaled(560.0))
	if ed.is_inside_tree():
		var view_h: float = ed.get_viewport_rect().size.y
		if view_h > 0.0:
			# Search row, dialog chrome and Close ride
			# above/below the text.
			height = minf(height, maxf(
				view_h * 0.82 - ed._scaled(96.0),
				ed._scaled(240.0)))
	# Reading floor: at the live font the widest hard-
	# wrapped line measures under it, and a narrower
	# box re-wrapped every bullet mid-phrase.
	ed.help_label.custom_minimum_size = Vector2(clampf(
		widest + ed._scaled(24.0), ed._scaled(540.0),
		ed._scaled(640.0)), height)


static func _build_help_dialog(ed) -> void:
	ed.help_dialog = AcceptDialog.new(); ed.help_dialog.title = "Datum Help"
	ed.help_dialog.ok_button_text = "Close"
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation",
		ed._scaled_int(6.0))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",
		ed._scaled_int(8.0))
	ed.help_search = LineEdit.new()
	ed.help_search.placeholder_text = "Search help… (merge, freeze, shortcut)"
	ed.help_search.clear_button_enabled = true
	ed.help_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ed.help_search.tooltip_text = \
		"Filter the tour to lines matching every word (Esc clears; Down moves into the text to scroll/copy, Ctrl+F returns here)"
	ed._watch_themed(ed.help_search, "search")
	ed.help_search.text_changed.connect(
		func(_t): _apply_help_filter(ed))
	ed.help_search.gui_input.connect(func(event):
		if event is InputEventKey and event.pressed \
				and not event.echo:
			if event.keycode == KEY_ESCAPE \
					and not event.ctrl_pressed \
					and not event.alt_pressed \
					and not event.shift_pressed \
					and not event.meta_pressed \
					and ed.help_search.text != "":
				ed.help_search.accept_event()
				ed.help_search.text = ""
				_apply_help_filter(ed)
			elif event.keycode == KEY_DOWN \
					and not event.ctrl_pressed \
					and not event.alt_pressed \
					and not event.shift_pressed \
					and not event.meta_pressed:
				ed.help_search.accept_event()
				ed.help_label.grab_focus())
	row.add_child(ed.help_search)
	ed.help_count = ed._muted_label("", 11)
	ed.help_count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ed.help_count.custom_minimum_size.x = ed._scaled(96.0)
	ed._watch_themed(ed.help_count, "colors",
		{"font_color": "muted"})
	row.add_child(ed.help_count)
	box.add_child(row)
	ed.help_label = RichTextLabel.new()
	ed.help_label.bbcode_enabled = true
	ed.help_label.text = _help_bbcode(ed)
	_style_help_label(ed)
	ed.help_label.selection_enabled = true
	ed.help_label.gui_input.connect(func(event):
		if event is InputEventKey and event.pressed \
				and not event.echo and event.ctrl_pressed \
				and not event.alt_pressed \
				and not event.shift_pressed \
				and not event.meta_pressed \
				and event.physical_keycode == KEY_F:
			# Down moved focus into the text to scroll/copy;
			# without this, getting back to the search box
			# meant Tab-cycling or the mouse.
			ed.help_label.accept_event()
			ed.help_search.grab_focus()
			ed.help_search.select_all())
	# Paragraphs wrap to the dialog instead of carrying hard
	# line breaks that landed mid-phrase at this width.
	ed.help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_size_help(ed)
	ed.help_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(ed.help_label)
	ed.help_dialog.add_child(box)
	ed.add_child(ed.help_dialog)

## Help lands in its search box (typing filters the tour;
## Down moves into the text so PageDown/arrows scroll it
## and Ctrl+A/C can copy the runtime snippet). A kept
## query is selected, so typing replaces it.
static func _open_help_dialog(ed) -> void:
	# Read-only, still a door: opening Help over a refused
	# cell would hide the refusal behind the dialog and leave
	# the flag to eat the next Enter.
	if ed.has_method("_commit_refused") and ed._commit_refused():
		return
	_size_help(ed)
	ed.help_dialog.reset_size()
	ed.help_dialog.popup_centered()
	if ed.help_search:
		ed.help_search.grab_focus.call_deferred()
		ed.help_search.select_all.call_deferred()
	elif ed.help_label:
		ed.help_label.grab_focus.call_deferred()
