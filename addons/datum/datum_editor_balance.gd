@tool
extends RefCounted
## Balance dialogs: the Column Statistics dialog (with the
## per-column stats footer line). Static — the editor state
## a helper reads (table, dialog controls, the stats
## column/footer cache) and the editor actions it calls
## back into are passed explicitly by datum_editor.gd's
## same-name wrappers; state that moves (the built
## controls, the stats column, the footer cache key)
## returns to the wrapper to store. Native editor theme
## only, and the button builder is the caller's.

const EditorText := preload("datum_editor_text.gd")
const EditorTheme := preload("datum_editor_theme.gd")
const EditorDialogChrome := preload(
	"datum_editor_dialog_chrome.gd")

# --- Column statistics ---

## Width the stats label to its longest line (the Rows /
## corrupt-row / breakdown lines), measured from its
## rendered content (see _size_report: a font estimate
## overshoots the size the editor actually renders at,
## leaving a dead strip down the dialog's right side)
## and capped so a long column name or group line wraps
## instead of opening a banner-wide dialog. Height stays
## fit_content's. A breakdown change refits the dialog to
## the new report in both directions: grow-only left the
## plain report in the breakdown's tall/wide box (dead
## space right and under Close) when switched back, and
## reopening refits too (see _open_stats).
static func _fit_stats_label(stats_dialog: AcceptDialog,
		stats_label: RichTextLabel,
		_settled: bool = false) -> void:
	# Widen to the cap first so autowrap does not fold a
	# long line before its true width is measured.
	stats_label.size = Vector2(EditorTheme._scaled(520.0),
		stats_label.size.y)
	stats_label.custom_minimum_size.x = clampf(
		float(stats_label.get_content_width())
			+ EditorTheme._scaled(16.0),
		EditorTheme._scaled(340.0), EditorTheme._scaled(520.0))
	if stats_dialog != null and stats_dialog.visible:
		stats_dialog.size = Vector2i(
			stats_dialog.get_contents_minimum_size())
		if not _settled:
			# fit_content height settles a frame after the
			# resize (wrapping at the new width); without a
			# second fit the breakdown dialog kept ~48px of
			# dead height under its report.
			Callable(_fit_stats_label).call_deferred(
				stats_dialog, stats_label, true)

static func _build_stats_dialog(host: Control, btn: Callable,
		clipboard_ok: Callable, say: Callable,
		stats_text_current: Callable) -> Array:
	var stats_dialog: AcceptDialog
	var stats_group_pick: OptionButton
	var stats_label: RichTextLabel
	var stats_copy_btn: Button
	stats_dialog = AcceptDialog.new(); stats_dialog.title = "Column Statistics"
	stats_dialog.ok_button_text = "Close"
	var v := VBoxContainer.new(); stats_dialog.add_child(v)
	# Balance breakdown ("average damage by rarity"): pick another
	# column to group by; the text below gains one line per group
	# (capped — a string column can have a group per row).
	var group_row := HBoxContainer.new(); v.add_child(group_row)
	var group_label := Label.new(); group_label.text = "Break down by:"
	group_row.add_child(group_label)
	# The pick lambda reads the label/copy button created
	# below it; the holder lets it reach them once built.
	var stats_holder: Array = [null, null]
	stats_group_pick = OptionButton.new()
	stats_group_pick.tooltip_text = "Group rows by another column (counts, share, and this column's average/median per group)"
	stats_group_pick.add_item("(no breakdown)")
	stats_group_pick.item_selected.connect(func(_i):
		# stats_col may be "" (empty-name column); visibility is
		# the "a column is being shown" signal, not the name.
		if stats_dialog and stats_dialog.visible:
			stats_holder[0].text = stats_text_current.call()
			_fit_stats_label(stats_dialog, stats_holder[0])
			# New breakdown = new text; a stale "Copied ✓" would
			# claim it is already on the clipboard.
			if stats_holder[1]: stats_holder[1].text = "Copy statistics")
	group_row.add_child(stats_group_pick)
	stats_label = RichTextLabel.new()
	stats_label.selection_enabled = true
	stats_label.fit_content = true
	stats_label.scroll_active = false
	# Sized to the text on open (_fit_stats_label); this is
	# only the pre-open floor, scaled like the rest.
	stats_label.custom_minimum_size.x = EditorTheme._scaled(340.0)
	v.add_child(stats_label)
	# The copy lambda relabels its own button; the holder
	# lets it reach the button btn is about to return.
	var copy_holder: Array = [null]
	stats_copy_btn = btn.call("Copy statistics", func():
		if not clipboard_ok.call():
			copy_holder[0].text = "Clipboard unavailable"
			return
		DisplayServer.clipboard_set(stats_label.text)
		copy_holder[0].text = "Copied ✓"
		say.call("Column statistics copied to the clipboard."))
	copy_holder[0] = stats_copy_btn
	stats_holder[0] = stats_label
	stats_holder[1] = stats_copy_btn
	stats_copy_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(stats_copy_btn)
	host.add_child(stats_dialog)
	return [stats_dialog, stats_group_pick, stats_label,
		stats_copy_btn]

static func _open_stats(cn: String, table: DatumTable,
		stats_dialog: AcceptDialog,
		stats_group_pick: OptionButton,
		stats_label: RichTextLabel, stats_copy_btn: Button,
		commit_focused: Callable, set_stats_col: Callable,
		column_stats_text_fn: Callable) -> void:
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return
	set_stats_col.call(cn)
	stats_dialog.title = "Statistics — " + EditorText._column_label(cn, table)
	stats_group_pick.clear()
	stats_group_pick.add_item("(no breakdown)")
	for c in table.columns:
		if c is Dictionary and str(c.get("name", "")) != cn \
				and str(c.get("type", "")) in ["enum", "bool", "string", "ref", "int", "float"]:
			# Metadata carries the name: an empty-name column's
			# item text is "" and reads back as "no breakdown".
			stats_group_pick.add_item(str(c.get("name", "")))
			stats_group_pick.set_item_metadata(
				stats_group_pick.item_count - 1, str(c.get("name", "")))
	stats_group_pick.select(0)
	stats_group_pick.disabled = stats_group_pick.item_count <= 1
	stats_group_pick.tooltip_text = "No other column to break down by — add an enum/bool/string column to group rows" \
		if stats_group_pick.disabled else \
		"Group rows by another column (counts, share, and this column's average/median per group)"
	if stats_copy_btn: stats_copy_btn.text = "Copy statistics"
	stats_label.text = column_stats_text_fn.call(cn)
	_fit_stats_label(stats_dialog, stats_label)
	# Refit on open: popup_centered keeps a previous size,
	# so a breakdown-grown or user-enlarged dialog reopened
	# as a wide box with the plain report stranded left.
	stats_dialog.reset_size()
	stats_dialog.popup_centered()
	# The breakdown pick is the dialog's one control; landing
	# on Close made changing it a Tab search. Disabled pick
	# (nothing to break down by) keeps the Close landing.
	if not stats_group_pick.disabled:
		stats_group_pick.grab_focus.call_deferred()

static func _update_stats_footer(table: DatumTable,
		stats_footer: Label, data_version: int,
		stats_footer_key: String, font_color: Color,
		sync_stats_footer: Callable) -> String:
	if not stats_footer or not table: return stats_footer_key
	# Muted, theme-derived (re-applied here, before the cache
	# return, so a theme switch + refresh repaints it): the stats
	# line is reference, the status line below it is the verdict —
	# at equal weight they competed.
	stats_footer.add_theme_color_override("font_color",
		Color(font_color, 0.72))
	# Counts ride along like _invalid_set: rows appended without
	# a changed signal must not keep the old averages.
	var key := "%d|%d|%d|%d" % [table.get_instance_id(),
		data_version, table.rows.size(), table.columns.size()]
	if stats_footer_key == key:
		return stats_footer_key
	stats_footer_key = key
	if table.columns.is_empty() or table.rows.is_empty():
		stats_footer.text = ""
		sync_stats_footer.call()
		return stats_footer_key
	if table.rows.size() * table.columns.size() > 50000:
		stats_footer.text = "Stats: %d rows × %d columns — footer summary paused at this size; column menu → Statistics for one column." % [
			table.rows.size(), table.columns.size()]
		sync_stats_footer.call()
		return stats_footer_key
	var parts: Array = []
	for c in table.columns:
		if not (c is Dictionary): continue
		var cn := str(c.get("name", ""))
		var st := table.column_stats(cn)
		if not st.ok: continue
		var numeric: Dictionary = st.numeric
		if not numeric.is_empty():
			var lo := str(int(numeric.min)) if numeric.min is int else EditorText._fmt_stat(float(numeric.min), false, true)
			var hi := str(int(numeric.max)) if numeric.max is int else EditorText._fmt_stat(float(numeric.max), false, true)
			parts.append("%s avg %s (%s–%s)" % [EditorText._column_label(cn, table), EditorText._fmt_stat(float(numeric.average), false, true), lo, hi])
		elif str(st.type) == "bool":
			# Words, not ✓/✗: the footer is read at a glance by
			# someone who has never seen the legend for the glyphs.
			parts.append("%s %d true / %d false" % [EditorText._column_label(cn, table), int(st.true_count), int(st.false_count)])
		elif str(st.type) == "array":
			parts.append("%s avg %.1f items/row" % [EditorText._column_label(cn, table), float(st.average_elements)])
		else:
			parts.append("%s %d filled, %d distinct" % [EditorText._column_label(cn, table), int(st.filled), int(st.distinct)])
	# One part per column: a 300-column table would otherwise
	# build a multi-thousand-char autowrap label (and tooltip)
	# and push the grid off screen.
	if parts.size() > 12:
		var shown_parts: Array = parts.slice(0, 12)
		shown_parts.append("…and %d more %s (column menu → Statistics)" % [
			parts.size() - 12,
			EditorText.plural(parts.size() - 12, "column", "columns")])
		parts = shown_parts
	stats_footer.text = "Stats: " + "  •  ".join(parts) if not parts.is_empty() else ""
	sync_stats_footer.call()
	return stats_footer_key

