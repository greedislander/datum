@tool
extends EditorInspectorPlugin
## Row dropdown for DatumRowRef.row_id, populated live from its table.
## Tables with many rows get a filter box and a capped item list, so
## opening the Inspector on a 10k-row table stays responsive; the
## currently picked (or stale) row is always shown.

const EditorText := preload("datum_editor_text.gd")

const FILTER_THRESHOLD := 30
const MAX_ITEMS := 500

func _can_handle(object: Object) -> bool:
	return object is DatumRowRef

func _parse_property(object: Object, _type: Variant.Type, name: String, _hint_type: PropertyHint, _hint_string: String, _usage_flags: int, _wide: bool) -> bool:
	if name != "row_id":
		return false
	var editor := RowPicker.new()
	editor.setup(object as DatumRowRef)
	add_property_editor(name, editor)
	return true

class RowPicker:
	extends EditorProperty
	var ref: DatumRowRef
	var options: OptionButton
	var filter_edit: LineEdit
	var preview: Label
	var warn: Label
	var edit_btn: Button
	var _connected_table: DatumTable
	var _refreshing := false
	var _refresh_queued := false
	var _matched_count := 0  # rows matching the filter, last refresh

	func setup(p_ref: DatumRowRef) -> void:
		if ref == p_ref:
			return
		# Re-pointing a live picker would otherwise keep listening to the
		# old ref and showing its row: disconnect/connect here, not only in
		# _ready (which does not run again).
		if is_instance_valid(ref) and ref.changed.is_connected(_queue_refresh):
			ref.changed.disconnect(_queue_refresh)
		ref = p_ref
		if is_inside_tree():
			if is_instance_valid(ref) and not ref.changed.is_connected(_queue_refresh):
				ref.changed.connect(_queue_refresh)
			_queue_refresh()

	func _init() -> void:
		var box := VBoxContainer.new()
		add_child(box)
		filter_edit = LineEdit.new()
		filter_edit.placeholder_text = "Filter rows…"
		filter_edit.tooltip_text = "Filter row ids (large table) — Enter/Down jump to the dropdown, Esc clears"
		# Native in-field clear, like every search box in the
		# main screen: the separate x button appearing on the
		# first keystroke shrank the field and shifted the
		# whole Inspector row sideways.
		filter_edit.clear_button_enabled = true
		filter_edit.visible = false
		filter_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		filter_edit.text_changed.connect(func(_t: String) -> void: _refresh())
		# Enter in the filter lands on the dropdown: the natural
		# flow is type-to-narrow, then pick. With no match the
		# dropdown holds only "(none)" (plus a kept pick), so Enter
		# there would invite clearing the ref by accident; stay in
		# the filter, where the warning and Esc already name the
		# way back.
		filter_edit.text_submitted.connect(func(_t: String) -> void:
			if options and _matched_count > 0:
				options.grab_focus())
		# Esc clears like every other filter box in the addon
		# (search, Row Editor properties, texture grid); without
		# it, the x button would be the only way back to the full
		# list.
		filter_edit.gui_input.connect(func(event: InputEvent) -> void:
			if event is InputEventKey and event.pressed \
					and not event.echo \
					and not event.ctrl_pressed \
					and not event.alt_pressed \
					and not event.shift_pressed \
					and not event.meta_pressed \
					and event.keycode == KEY_DOWN:
				# Down steps to the dropdown like Enter (and
				# like Down from the other search boxes); with
				# no match it stays put, as Enter does.
				filter_edit.accept_event()
				if options and _matched_count > 0:
					options.grab_focus()
			elif event is InputEventKey and event.pressed \
					and not event.echo \
					and not event.ctrl_pressed \
					and not event.alt_pressed \
					and not event.shift_pressed \
					and not event.meta_pressed \
					and event.keycode == KEY_ESCAPE \
					and filter_edit.text != "":
				filter_edit.accept_event()
				filter_edit.text = ""
				_refresh())
		box.add_child(filter_edit)
		options = OptionButton.new()
		options.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		options.clip_text = true
		options.tooltip_text = "Row in the selected table"
		options.item_selected.connect(_on_selected)
		box.add_child(options)
		# The pick was blind: ids alone ("rare_drop") say nothing
		# about the row's values, so checking damage/price meant
		# opening the table. Preview the picked row in place.
		preview = Label.new()
		preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		preview.visible = false
		box.add_child(preview)
		warn = Label.new()
		warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(warn)
		# Jump straight to the spreadsheet: fixing a stale row id or
		# adding the missing row otherwise means searching for the .tres
		# in the FileSystem first.
		edit_btn = Button.new()
		edit_btn.text = "Edit table in Datum"
		edit_btn.tooltip_text = "Open this table in the Datum main screen"
		edit_btn.pressed.connect(_on_edit_table)
		box.add_child(edit_btn)
		set_bottom_editor(box)

	func _on_edit_table() -> void:
		if not is_instance_valid(ref) or not ref.table:
			return
		var ei = Engine.get_singleton("EditorInterface")
		if ei and ei.has_method("edit_resource"):
			ei.edit_resource(ref.table)

	func _ready() -> void:
		# The inspector does not refresh this editor when the sibling
		# `table` property changes, so listen to the ref itself:
		# table swaps and external row_id changes must repopulate.
		if is_instance_valid(ref) and not ref.changed.is_connected(_queue_refresh):
			ref.changed.connect(_queue_refresh)
		_refresh()

	func _enter_tree() -> void:
		# _exit_tree disconnects; _ready does not run again on
		# re-entry, so without this a re-added picker (Inspector
		# section rebuilt) kept showing the rows from before.
		if is_instance_valid(ref) and not ref.changed.is_connected(_queue_refresh):
			ref.changed.connect(_queue_refresh)
		if options:
			_queue_refresh()

	func _exit_tree() -> void:
		if is_instance_valid(ref) and ref.changed.is_connected(_queue_refresh):
			ref.changed.disconnect(_queue_refresh)
		# Disconnect only: _connected_table keeps the table's
		# identity, so a picker the Inspector rebuilds (section
		# re-created) does not read re-entry as a table swap and
		# throw away the filter the user typed. _connect_table
		# re-connects the signal on the next refresh.
		if is_instance_valid(_connected_table) \
				and _connected_table.changed.is_connected(_queue_refresh):
			_connected_table.changed.disconnect(_queue_refresh)

	func _queue_refresh() -> void:
		if not is_instance_valid(ref):
			return
		# Deferred: ref.changed can fire synchronously from inside
		# emit_changed() during _on_selected; rebuilding the
		# OptionButton mid-signal would clear it under the click.
		# Coalesced: a burst of changed signals rebuilds once.
		if is_inside_tree() and not _refresh_queued:
			_refresh_queued = true
			_refresh.call_deferred()

	func _connect_table(t: DatumTable) -> void:
		if is_instance_valid(_connected_table) and _connected_table == t:
			# Same table (possibly after _exit_tree dropped the
			# signal): reconnect, keep the typed filter.
			if t and not t.changed.is_connected(_queue_refresh):
				t.changed.connect(_queue_refresh)
			return
		if is_instance_valid(_connected_table) and _connected_table.changed.is_connected(_queue_refresh):
			_connected_table.changed.disconnect(_queue_refresh)
		_connected_table = t
		if filter_edit:
			filter_edit.text = ""  # a filter for the old table misleads here
		if _connected_table and not _connected_table.changed.is_connected(_queue_refresh):
			_connected_table.changed.connect(_queue_refresh)

	## One-line, length-capped text for items/tooltips/warnings:
	## a hand-edited 5000-char id or table name otherwise floods
	## the popup and the Inspector; metadata keeps the real value.
	## Filter match folds Arabic spelling like the main
	## screen search (tashkeel/tatweel dropped, أ/إ/آ as ا,
	## ة as ه, ى as ي, Arabic-Indic digits as Western):
	## plain to_lower here meant an id the grid search
	## finds could not be found in this dropdown.
	## The needle may arrive raw or already normalized
	## (folding is idempotent).
	static func _id_matches_filter(id: String,
			needle: String) -> bool:
		var q := EditorText._normalize_search(
			needle.strip_edges())
		return q == "" or EditorText._normalize_search(id).contains(q)

	static func _bounded_display(text: String, cap: int = 80) -> String:
		# Only the head can survive the cap; blanking a hand-edited
		# 100k-char id end to end on every picker refresh froze the
		# Inspector for text that is then truncated away.
		var clean := text.left(cap) if text.length() > cap else text
		clean = clean.replace("\n", " ").replace("\r", " ") \
			.replace("\t", " ")
		# Other control characters rode through raw into the
		# popup (a bell/backspace in an id is invisible there,
		# so two ids differing only by one looked identical).
		# Invisible format/bidi controls (U+202E & friends) are
		# worse: they reorder the shown text, so "a<U+202E>b"
		# can display as a different id entirely. Blank them
		# here; _display_lossy tags the item so it stays
		# distinguishable from the id it now resembles.
		for i in clean.length():
			var code := clean.unicode_at(i)
			if code < 32 or code == 127 or _is_invisible(code):
				clean = clean.left(i) + " " + clean.substr(i + 1)
		return clean if text.length() <= cap else clean.left(cap - 1) + "…"

	## Short stable tag distinguishing ids whose display is
	## lossy: two 250-char ids differing only at the end, "a\tb"
	## vs "a b", and " a" vs "a " all displayed identically, so
	## the dropdown held indistinguishable items with different
	## metadata and picking either was a coin flip.
	static func _id_tag(id: String) -> String:
		return " (#%06x)" % (id.hash() & 0xffffff)

	## Characters that render as nothing, as a plain space, or
	## reorder neighbours in the popup, so an id carrying one
	## looked identical to a different id and untagged: bidi /
	## zero-width / format controls, C1 controls (U+0085 &co),
	## line/paragraph separators, unicode spaces (NBSP, em/ideographic
	## space — strip_edges is ASCII-only, so a NBSP-only id showed
	## as a blank item), variation selectors, tag characters,
	## braille blank / hangul fillers and other blank-rendering
	## format chars. Blanked in _bounded_display; _display_lossy
	## tags the item so it stays distinguishable.
	static func _is_invisible(code: int) -> bool:
		return code == 0x00AD or code == 0x061C or code == 0x180E \
			or (code >= 0x0080 and code <= 0x009F) \
			or code == 0x00A0 or code == 0x034F or code == 0x115F \
			or code == 0x1160 or code == 0x1680 \
			or code == 0x17B4 or code == 0x17B5 \
			or (code >= 0x2000 and code <= 0x200F) \
			or (code >= 0x2028 and code <= 0x202F) \
			or (code >= 0x205F and code <= 0x206F) \
			or code == 0x2800 or code == 0x3000 or code == 0xFFA0 \
			or (code >= 0xFE00 and code <= 0xFE0F) or code == 0xFEFF \
			or (code >= 0xFFF0 and code <= 0xFFFC) \
			or code == 0xE0001 \
			or (code >= 0xE0020 and code <= 0xE007F) \
			or (code >= 0xE0100 and code <= 0xE01EF) \
			or (code >= 0x1BCA0 and code <= 0x1BCA3) \
			or (code >= 0x1D173 and code <= 0x1D17A)

	static func _display_lossy(id: String, cap: int = 80) -> bool:
		if id.length() > cap:
			return true
		for i in id.length():
			var code := id.unicode_at(i)
			if code < 32 or code == 127 or _is_invisible(code):
				return true
		# An id already ending in a tag-shaped suffix gets its
		# own tag appended, so it cannot spoof a lossy display.
		if id.length() >= 10 and id.substr(id.length() - 10, 3) == " (#" \
				and id.ends_with(")"):
			var hex := id.substr(id.length() - 7, 6)
			if hex.is_valid_hex_number():
				return true
		return false

	## Tooltip form: bounded like _bounded_display, tagged when
	## the bound hides part of the id.
	static func _bounded_display_id(id: String, cap: int = 200) -> String:
		if _display_lossy(id, cap):
			return _bounded_display(id, cap - 10) + _id_tag(id)
		return _bounded_display(id, cap)

	static func _display_id(id: String) -> String:
		if id == "":
			return "(empty id)"
		# Hand-edited .tres ids can carry newlines/tabs that break the
		# popup layout; the metadata keeps the real value. A
		# whitespace-only id displayed as a blank item (picking it
		# means "(none)" to resolve()), and a padded id looked
		# identical to the trimmed row it does not resolve to.
		if id.strip_edges() == "":
			return "(whitespace id)" + _id_tag(id)
		# strip_edges is ASCII-only: an id of NBSP / ideographic
		# space / zero-width chars only is not caught above and
		# blanked to a spaces-only item. Same label + tag. Only
		# ids within the display cap are scanned whole (a longer
		# id is truncated + tagged anyway, and scanning a huge
		# blank id per refresh is the freeze _bounded_display
		# now avoids); a blank-looking head must not hide a tail.
		var all_blank := id.length() <= 80
		for i in mini(id.length(), 80):
			var code := id.unicode_at(i)
			if code > 32 and code != 127 and not _is_invisible(code):
				all_blank = false
				break
		if all_blank:
			return "(whitespace id)" + _id_tag(id)
		var shown := _bounded_display(id)
		# Edge chars only: strip_edges() copied/scanned a
		# hand-edited 100k id whole on every refresh just
		# to label it padded, and again for the display.
		if id.unicode_at(0) in [9, 10, 11, 12, 13, 32] \
				or id.unicode_at(id.length() - 1) \
					in [9, 10, 11, 12, 13, 32]:
			var head := id.left(200).strip_edges()
			return _bounded_display(
				head if head != "" else "(padded id)", 61) \
				+ " (padded)" + _id_tag(id)
		# A real id that spells a synthetic label — "(none)",
		# "(empty id)", the stale marker "⚠ …", a padded form —
		# displayed identically to the thing it is not, so the
		# dropdown held two "(none)" items and picking the wrong
		# one cleared the ref. Mark it; ids already ending in
		# the mark are marked again, so the mark itself cannot
		# be spoofed by another row id.
		if id in ["(none)", "(empty id)", "(whitespace id)"] \
				or id.begins_with("⚠ ") \
				or id.ends_with(" (padded)") \
				or id.ends_with(" (row id)"):
			var mark := " (row id)"
			shown = _bounded_display(id, 80 - mark.length()) + mark
		if _display_lossy(id):
			shown = _bounded_display(id, 70) + _id_tag(id) \
				if not shown.ends_with(" (row id)") \
				else shown + _id_tag(id)
		return shown

	func _refresh() -> void:
		_refresh_queued = false
		if not options or not is_inside_tree() or not is_instance_valid(ref):
			return
		if _refreshing:
			return  # re-entrant refresh (signal during rebuild)
		_refreshing = true
		_refresh_inner()
		_refreshing = false

	## Native editor theme only (verdict, same as the
	## main screen): the warning takes the editor's error color
	## and the preview the label color at reduced alpha, both
	## read live so dark/light/custom themes follow. No
	## hardcoded colors. Icons likewise come from EditorIcons,
	## with the text label kept as the fallback.
	func _apply_native_theme() -> void:
		if warn:
			if has_theme_color("error_color", "Editor"):
				warn.add_theme_color_override("font_color",
					get_theme_color("error_color", "Editor"))
			else:
				warn.remove_theme_color_override("font_color")
		if preview:
			preview.add_theme_color_override("font_color",
				Color(get_theme_color("font_color", "Label"), 0.75))
		if edit_btn and has_theme_icon("Edit", "EditorIcons"):
			edit_btn.icon = get_theme_icon("Edit", "EditorIcons")

	func _notification(what: int) -> void:
		if what == NOTIFICATION_THEME_CHANGED:
			_queue_refresh()

	func _refresh_inner() -> void:
		_connect_table(ref.table if ref else null)
		_apply_native_theme()
		if edit_btn:
			edit_btn.disabled = not (ref and ref.table)
			edit_btn.tooltip_text = "Open this table in the Datum main screen" \
				if ref and ref.table else \
				"Pick a table above first, then this opens it in the Datum main screen"
		var ids: Array = ref.table.row_ids() if ref and ref.table else []
		# DatumRowRef.resolve()/is_valid() strip row_id, so a code-set
		# " sword " resolves fine; comparing exact here showed it
		# as a stale row that does not exist.
		var picked := ref.row_id.strip_edges() if ref else ""
		filter_edit.visible = ids.size() > FILTER_THRESHOLD
		filter_edit.placeholder_text = "Filter %d row ids…" % ids.size()
		options.tooltip_text = "Row in %s (%d %s)" % [_bounded_display(ref.table.table_name), ids.size(), "row" if ids.size() == 1 else "rows"] \
			if ref and ref.table else "Pick a table first, then a row"
		if not filter_edit.visible and filter_edit.text != "":
			# Rows shrank below the threshold: a hidden stale filter
			# must not resurface when the table grows again.
			# (Programmatic text set does not emit text_changed.)
			filter_edit.text = ""
		var needle := filter_edit.text.strip_edges().to_lower() if filter_edit.visible else ""
		var needle_disp := _bounded_display(filter_edit.text.strip_edges(), 40)
		options.clear()
		options.add_item("(none)")
		options.set_item_metadata(0, "")
		var selected := 0
		var found := false
		var shown := 0
		var matched := 0
		var truncated := false
		var picked_shown := false
		# Duplicate/empty/padded detection rides this same
		# pass (it was a second whole-table walk per refresh,
		# and every keystroke in the filter pays it).
		var seen_ids := {}
		var has_dup := false
		var has_ws := false
		for raw_id in ids:
			var id := str(raw_id)
			if seen_ids.has(id):
				has_dup = true
			seen_ids[id] = true
			if id != "" and id != id.strip_edges():
				has_ws = true
			if id == picked:
				found = true
			var id_matches := _id_matches_filter(id, needle)
			if id_matches:
				matched += 1
			# Only the first occurrence of the picked id is kept past the
			# filter/cap: every duplicate would otherwise bypass MAX_ITEMS,
			# so a table with 2000 copies of the picked id would build a
			# 2001-item dropdown (resolve() means the first duplicate
			# anyway).
			var keep_picked := id == picked and picked != "" and not picked_shown
			if needle != "" and not id_matches and not keep_picked:
				continue
			if shown >= MAX_ITEMS and not keep_picked:
				truncated = true
				continue
			options.add_item(_display_id(id))
			options.set_item_metadata(options.item_count - 1, id)
			options.set_item_tooltip(options.item_count - 1,
				_bounded_display_id(id, 200))
			shown += 1
			if id == picked:
				picked_shown = true
			# First match only: resolve() returns the first of
			# duplicate ids, and an empty pick means "(none)" —
			# selecting the "(empty id)" row (or the last duplicate)
			# displayed a row the ref does not mean.
			if id == picked and picked != "" and selected == 0:
				selected = options.item_count - 1
		if picked != "" and not found:
			# Show the stale id itself (selected, marked) instead of
			# silently displaying "(none)" for a value that is set.
			options.add_item("⚠ " + _display_id(picked))
			options.set_item_metadata(options.item_count - 1, picked)
			options.set_item_tooltip(options.item_count - 1,
				_bounded_display_id(picked, 200))
			selected = options.item_count - 1
		options.select(selected)
		_matched_count = matched
		if not ref.table:
			warn.text = "Pick a table first." if picked == "" \
				else "Pick a table first (row '%s' is set)." % _display_id(picked)
		elif picked != "" and not found:
			warn.text = "⚠ Row not in table: " + _display_id(picked)
		elif ids.is_empty():
			warn.text = "Table has no rows yet."
		elif needle != "" and matched == 0:
			warn.text = "No rows match filter \"%s\" — clear it to see all %d %s." \
				% [needle_disp, ids.size(), DatumText.plural(ids.size(), "row", "rows")]
		elif truncated:
			# shown can exceed MAX_ITEMS by the always-kept
			# selection. Name the total too: "Showing 500
			# rows" alone hid whether 501 or 20000 matched.
			warn.text = "Showing %d of %d rows — filter to narrow." \
				% [shown, matched]
		else:
			warn.text = ""
		# A stale pick (or no table) must not hide why the list
		# looks empty/short: append the filter/truncation note the
		# branches above would have shown on their own.
		if needle != "" and matched == 0 \
				and not warn.text.contains("No rows match filter"):
			var note := "No rows match filter \"%s\" — clear it to see all %d %s." \
				% [needle_disp, ids.size(), DatumText.plural(ids.size(), "row", "rows")]
			warn.text = note if warn.text == "" else warn.text + "\n" + note
		if truncated and not warn.text.contains("filter to narrow"):
			var note := "Showing %d of %d rows — filter to narrow." \
				% [shown, matched]
			warn.text = note if warn.text == "" else warn.text + "\n" + note
		# Duplicate/empty ids (hand-edited data) make the dropdown
		# ambiguous: identical entries, and "(empty id)" picks "(none)".
		# Say so instead of letting a pick silently mean another row.
		if has_dup or seen_ids.has("") or has_ws:
			# Name every problem that exists; fixing only the
			# named one left the picker still ambiguous.
			var kind_list: Array = []
			if has_dup: kind_list.append("duplicate")
			if seen_ids.has(""): kind_list.append("empty")
			if has_ws: kind_list.append("whitespace-padded")
			var kinds := ", ".join(kind_list)
			var extra := "⚠ Table has %s row ids — fix in the Datum editor (Validate)." \
				% kinds
			warn.text = extra if warn.text == "" else warn.text + "\n" + extra
		warn.visible = warn.text != ""
		_update_preview(picked, found)

	## Bounded preview text for one cell, built bounded:
	## value_to_text on a 200k-element array cell built
	## ~1.3 MB of text (and a huge string cell its whole
	## length) on every picker refresh, only for the
	## caller to cap it to 80 chars — the Inspector
	## stalled on a row it was merely previewing.
	## Containers summarize by count plus a few bounded
	## elements; scalars cap at the head. Static so the
	## bound is testable without an editor (RowPicker
	## itself is editor-only), like _is_same_pick.
	static func _preview_value_text(v: Variant) -> String:
		if v is String or v is StringName:
			return _bounded_display(str(v), 80)
		if v is Array or DatumTable._is_packed_array(v):
			var n: int = (v as Array).size() \
				if v is Array else _packed_size(v)
			var bits: Array = []
			var shown := mini(n, 4)
			for i in shown:
				bits.append(_bounded_display(
					DatumTable._name_text(_packed_at(v, i))
						if not (v[i] is String
							or v[i] is StringName
							or v[i] is int
							or v[i] is float
							or v[i] is bool)
						else str(v[i]).left(24), 24))
			return "[%s%s] (%d %s)" % [", ".join(bits),
				", …" if n > shown else "", n,
				"item" if n == 1 else "items"]
		if v is Dictionary:
			var d := v as Dictionary
			var keys := d.keys()
			var bits: Array = []
			for i in mini(keys.size(), 3):
				bits.append("%s: %s" % [
					_bounded_display(
						DatumTable._name_text(keys[i]), 24),
					_bounded_display(
						DatumTable._name_text(d[keys[i]]), 24)])
			return "{%s%s} (%d %s)" % [", ".join(bits),
				", …" if keys.size() > 3 else "",
				d.size(),
				"entry" if d.size() == 1 else "entries"]
		return _bounded_display(DatumTable.value_to_text(v), 80)

	static func _packed_size(v: Variant) -> int:
		return int(v.size()) if v.has_method("size") else 0

	static func _packed_at(v: Variant, i: int) -> Variant:
		return v[i]

	## One-line summary of the picked row ("name: Rare • damage:
	## 9"), capped so a wide table cannot flood the Inspector;
	## the tooltip carries more columns. Hidden for (none), a
	## stale pick, or no table — the warning already names those.
	## Duplicate ids preview the first row, matching resolve().
	func _update_preview(picked: String, found: bool) -> void:
		if not preview:
			return
		if not (ref and ref.table) or picked == "" or not found:
			preview.text = ""
			preview.tooltip_text = ""
			preview.visible = false
			return
		var row := ref.table.get_row(picked)
		var parts: Array = []
		var full: Array = []
		var seen := {}
		var total_cols := 0
		for c in ref.table.columns:
			if not (c is Dictionary):
				continue
			# _name_text, not str(): a corrupt container name
			# (cyclic dictionary) made str() print an engine
			# recursion ERROR, and its expansion never matched
			# the get_row key anyway (also _name_text there).
			var cn := DatumTable._name_text(c.get("name", ""))
			if seen.has(cn):
				continue  # duplicate name: first definition wins
			seen[cn] = true
			total_cols += 1
			# Only the first 20 columns are ever shown (6 in
			# the line, 20 in the tooltip); generating bounded
			# text for every column of a 1500-column table on
			# each refresh was pure waste past that. The rest
			# are counted, not rendered.
			if full.size() >= 20:
				continue
			var v: Variant = row.get(cn)
			var text := _preview_value_text(v) \
				if v != null else ""
			if text == "":
				text = "(empty)"
			# One line, bounded: a value with newlines broke the
			# summary layout, and a huge cell (5000-element array)
			# made a ~64KB tooltip. The table itself has the rest.
			# Through _bounded_display, not just newline blanking:
			# a bidi/invisible control in a cell value reordered
			# the preview text the same way it did row ids.
			text = _bounded_display(text, 80)
			# The label was the one unbounded piece left: a
			# 5000-char column name made a 6KB preview line.
			var label := _bounded_display(
				cn if cn != "" else "(empty name)", 40)
			full.append("%s: %s" % [label, text])
			if parts.size() < 6:
				var short := text if text.length() <= 40 \
					else text.substr(0, 39) + "…"
				parts.append("%s: %s" % [label, short])
		if parts.is_empty():
			preview.text = "(row has no columns)"
			preview.tooltip_text = ""
		else:
			preview.text = " • ".join(parts) \
				+ (" • …and %d more %s" % [total_cols - parts.size(), "column" if total_cols - parts.size() == 1 else "columns"]
					if total_cols > parts.size() else "")
			preview.tooltip_text = "\n".join(full) \
				+ ("\n…and %d more %s" % [total_cols - 20, "column" if total_cols - 20 == 1 else "columns"]
					if total_cols > 20 else "")
		preview.visible = true

	## resolve() strips row_id, so a code-set " sword "
	## already means the sword row: re-picking it (or
	## "(none)" over a whitespace-only ref) is no change,
	## and emitting it dirtied the scene / spammed undo.
	static func _is_same_pick(picked: String,
			current: String) -> bool:
		return picked.strip_edges() == current.strip_edges()

	func _on_selected(index: int) -> void:
		if not options or index < 0 or index >= options.item_count:
			return  # stale index after a rebuild; nothing to pick
		var picked := str(options.get_item_metadata(index))
		if is_instance_valid(ref) \
				and _is_same_pick(picked, ref.row_id):
			return  # re-picking the same row must not dirty/undo-spam
		emit_changed(get_edited_property(), picked)

	func _update_property() -> void:
		_refresh()
