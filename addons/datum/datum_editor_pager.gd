@tool
extends RefCounted
const EditorTheme := preload("datum_editor_theme.gd")
const EditorText := preload("datum_editor_text.gd")
## Pager and footer: page count, the count-width reserve
## that keeps footer buttons from reflowing as counts
## change, focus rescue when a footer button disables or
## hides under the keyboard, and the pager/footer sync
## (page label and its reserved width, pager button state
## and tooltips, Select shown / Invert / Clear counts).
## Static — the editor state it reads (page, selection,
## category filter, footer controls) and the editor
## helpers it calls back into ride on the host passed by
## datum_editor.gd's same-name wrappers.

static func _page_count(ed, filtered: int) -> int:
	return maxi(1, int(ceil(float(filtered) / float(ed.page_size))))

## Reserve room for the widest text a button/menu will carry
## ("Invert selection (99)", "Select shown (999)", the dirty
## "File * ▾", "🔒 Locked") so a count / dirty star / lock
## word appearing never widens it and shoves its neighbours
## sideways. Measured with the button's live theme font; only
## ever grows within the session (a theme change to a smaller
## font keeps the room, harmless). Counts past the sample
## widen by one digit, once.
static func _reserve_count_width(ed, btn: Button, sample: String,
		exact: bool = false) -> void:
	if not btn:
		return
	var font := btn.get_theme_font("font", "Button")
	var font_size := btn.get_theme_font_size("font_size", "Button")
	if font == null or font_size <= 0:
		return
	var margins: Vector4 = ed._button_margins()
	var need: float = font.get_string_size(sample,
		HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x \
		+ margins.x + margins.z
	# Footer buttons pass exact: their sample shrinks with
	# the compact level, and a grow-only reserve kept the
	# wide minimum forever after one wide layout.
	if exact or need > btn.custom_minimum_size.x:
		btn.custom_minimum_size.x = need

## A footer button that disables under the keyboard (Clear
## clicked/Enter'd, then disabled at zero selection) dropped
## focus to nothing and the next shortcut went nowhere. Hand
## focus to Select shown (else the search box) instead.
static func _rescue_footer_focus(ed, btn: Button) -> void:
	if not btn or not btn.disabled or not btn.has_focus():
		return
	var target: Control = ed.select_shown_btn \
		if ed.select_shown_btn and not ed.select_shown_btn.disabled \
		else ed.search
	if target:
		target.grab_focus.call_deferred()

## A focused button that HIDES (pager buttons on a one-page
## view, the watch Re-merge/Dismiss pair) drops focus to
## nothing — unlike disabling, which keeps it — and the next
## keystrokes go nowhere. Call BEFORE hiding: has_focus is
## already gone afterwards. The landing spot is picked when
## the deferred call runs, so a same-refresh state change
## (Select shown disabling on an empty view) is honoured, and
## a pending cell focus queued later in the refresh wins.
static func _rescue_hidden_focus(ed, btn: Button) -> void:
	if btn and btn.visible and btn.has_focus():
		_focus_fallback.call_deferred(ed)

static func _focus_fallback(ed) -> void:
	if ed.get_viewport() and ed.get_viewport().gui_get_focus_owner():
		return  # something else already landed; do not steal
	var target: Control = ed.select_shown_btn \
		if ed.select_shown_btn and ed.select_shown_btn.visible \
			and not ed.select_shown_btn.disabled \
		else ed.search
	if target:
		target.grab_focus()

static func _update_pager(ed, filtered: int) -> void:
	if not ed.pager: return
	var pages := _page_count(ed, filtered)
	var paging: bool = filtered > ed.page_size
	# Disabled, never hidden, on a single page (like Invert/
	# Clear and Rows/page): hiding First/Prev/Next/Last when
	# search narrowed under one page shifted Select shown
	# ~260px sideways under the mouse, and dropped keyboard
	# focus when it was on a pager button. The disabled state
	# below already says "nowhere to page to".
	ed.pager_prev.visible = true
	ed.pager_next.visible = true
	if ed.pager_first: ed.pager_first.visible = true
	if ed.pager_last: ed.pager_last.visible = true
	# Rows/page stays visible on one page too: hiding it until the
	# table already paged made 50/page unreachable at e.g. 90 rows.
	# Caption hides at any compact level (the pick's
	# tooltip still names it): with pager glyphs it was
	# the last ~65px pushing Stats to a second footer
	# line at narrow widths.
	ed.pager_size_label.visible = ed._footer_compact < 1
	ed.pager_size_pick.visible = true
	var from: int = ed.page * ed.page_size + 1 if filtered > 0 else 0
	var to := mini(filtered, (ed.page + 1) * ed.page_size)
	var text := ""
	if paging:
		text = "Page %d/%d — rows %d-%d of %d" % [ed.page + 1, pages, from, to, filtered]
	elif filtered != ed.table.rows.size():
		# Count only: the view description rode along and
		# ellipsized mid-word ("0 of 3 rows s…") because the
		# reserved width deliberately excludes search text.
		# The grid empty state and the tooltip below name
		# the search/filter in full.
		text = "%d of %d %s shown" % [filtered,
			ed.table.rows.size(), ed._plural(ed.table.rows.size(), "row", "rows")]
	else:
		text = "%d %s" % [filtered,
			"row" if filtered == 1 else "rows"]
	if filtered != ed.table.rows.size() and paging:
		text += " (of %d total)" % ed.table.rows.size()
	if ed._category_filter_set:
		# Hidden columns were named nowhere on screen (only
		# inside the Edit menu): a category matching nothing
		# left id + ops with no explanation. The footer names
		# the active category and its Esc way out; a long
		# category name ellipsizes into the tooltip below.
		text += " — %s columns only (Esc shows all)" % (
			"'" + EditorText._cap_summary(ed.category_filter, 80) + "'" \
			if ed.category_filter != "" else "uncategorized")
	# No "• N selected" suffix here: the count already rides
	# on the Invert/Clear buttons (width reserved), and the
	# suffix widened this label ~80px on the first check,
	# shoving the whole footer sideways — the exact reflow
	# the disabled-not-hidden buttons were kept to prevent.
	ed.pager_label.text = text
	# Reserve the widest text this view can produce (last page,
	# full counts): "rows 1-50" -> "rows 101-150" widened the
	# label per page and shoved Next/Last/Rows-per-page
	# sideways under the mouse. Measured in the label's own
	# theme font; exact (not only-grow) so a narrower view
	# does not keep a stale wide gap.
	# Reserve sample is view-independent (no search text in
	# it): the label width must not breathe while typing.
	var widest := "%d of %d %s shown" % [
		ed.table.rows.size(), ed.table.rows.size(), ed._plural(ed.table.rows.size(), "row", "rows")]
	var reserve_sample := ""
	if paging:
		widest = "Page %d/%d — rows %d-%d of %d (of %d total)" % [
			pages, pages, filtered, filtered, filtered,
			ed.table.rows.size()]
	if ed.table.rows.size() > ed.page_size:
		# Paging is one search-clear away: reserve the paging
		# text width too, or the label (and Next/Last/Select
		# shown after it) jumps when the view crosses one page.
		var total_pages := _page_count(ed, ed.table.rows.size())
		reserve_sample = "Page %d/%d — rows %d-%d of %d (of %d total)" % [
			total_pages, total_pages, ed.table.rows.size(),
			ed.table.rows.size(), ed.table.rows.size(),
			ed.table.rows.size()]
	if ed._category_filter_set:
		# Fixed sample (no category name in it): the label
		# width must not breathe while typing in search with
		# a category active, and a long name ellipsizes.
		widest += " — category columns only (Esc shows all)"
		if reserve_sample != "":
			reserve_sample += \
				" — category columns only (Esc shows all)"
	var label_font: Font = ed.pager_label.get_theme_font("font", "Label")
	var label_size: int = ed.pager_label.get_theme_font_size(
		"font_size", "Label")
	# The selection aggregate rides in the tooltip too: the
	# status line that announced it is one action away from
	# being overwritten, and a permanent footer label would
	# reflow the pager on the first check.
	var sel_agg: String = ed._selection_aggregate_text()
	var view_desc: String = ed._view_desc() \
		if filtered != ed.table.rows.size() else ""
	ed.pager_label.tooltip_text = text \
		+ (" (%s)" % view_desc if view_desc != "" else "") \
		+ ("\n" + sel_agg if sel_agg != "" else "")
	if label_font and label_size > 0:
		var reserve_w := maxf(
			label_font.get_string_size(widest,
				HORIZONTAL_ALIGNMENT_LEFT, -1.0, label_size).x,
			label_font.get_string_size(reserve_sample,
				HORIZONTAL_ALIGNMENT_LEFT, -1.0, label_size).x
				if reserve_sample != "" else 0.0)
		# Slack: the measured sample still ellipsized in
		# the editor ("0 of 3 rows s…").
		reserve_w += ed._scaled(30.0)
		ed.pager_label.custom_minimum_size.x = reserve_w
		EditorTheme._cap_width(ed.pager_label, reserve_w)
	ed.pager_prev.disabled = ed.page <= 0
	ed.pager_next.disabled = ed.page >= pages - 1
	if ed.pager_first: ed.pager_first.disabled = ed.page <= 0
	if ed.pager_last: ed.pager_last.disabled = ed.page >= pages - 1
	# Disabled pager buttons kept promising "Next page
	# (PageDown)" on the last/only page; name the state.
	var one_page := pages <= 1
	ed.pager_prev.tooltip_text = "Already on the first page" \
		if one_page else "Already on the first page (PageUp does nothing here)" if ed.page <= 0 \
		else "Previous page (PageUp)"
	ed.pager_next.tooltip_text = "Only one page of rows" \
		if one_page else "Already on the last page (PageDown does nothing here)" if ed.page >= pages - 1 \
		else "Next page (PageDown)"
	if ed.pager_first:
		ed.pager_first.tooltip_text = "Only one page of rows" \
			if one_page else "Already on the first page" if ed.page <= 0 \
			else "First page (Ctrl+Home)"
	if ed.pager_last:
		ed.pager_last.tooltip_text = "Only one page of rows" \
			if one_page else "Already on the last page" if ed.page >= pages - 1 \
			else "Last page (Ctrl+End)"
	# Disabled, never hidden, at zero selection (see _build):
	# no footer reflow when the first row is checked or the
	# selection clears, and the count width is reserved.
	var has_sel: bool = not ed.selected.is_empty()
	var clear_name := "Clear" if ed._footer_compact > 0 \
		else "Clear selection"
	_reserve_count_width(ed, ed.clear_selected_btn,
		clear_name + " (99)", true)
	ed.clear_selected_btn.visible = true
	ed.clear_selected_btn.disabled = not has_sel
	ed.clear_selected_btn.text = "%s (%d)" % [clear_name,
		ed.selected.size()] if has_sel else clear_name
	ed.clear_selected_btn.tooltip_text = \
		"Uncheck the %d selected %s (Ctrl+A selects all rows matching the search)" % [ed.selected.size(), ed._plural(ed.selected.size(), "row", "rows")] \
		if has_sel else \
		"Select rows first — then Clear unchecks them (Ctrl+A selects all rows matching the search)"
	if ed.invert_selected_btn:
		var invert_name := "Invert" if ed._footer_compact > 0 \
			else "Invert selection"
		_reserve_count_width(ed, ed.invert_selected_btn,
			invert_name + " (99)", true)
		ed.invert_selected_btn.visible = true
		ed.invert_selected_btn.disabled = not has_sel
		ed.invert_selected_btn.text = "%s (%d)" % [invert_name,
			ed.selected.size()] if has_sel else invert_name
		ed.invert_selected_btn.tooltip_text = \
			"Within the shown rows: checked becomes unchecked and vice versa (%d selected now)" % ed.selected.size() \
			if has_sel else \
			"Select rows first — then Invert swaps checked/unchecked among the shown rows"
	if ed.select_shown_btn:
		# Digit changes as the search narrows (15 -> 7) would otherwise
		# shift Invert/Clear/status; reserve three digits.
		var select_name := "Select" if ed._footer_compact >= 2 \
			else "Select shown"
		_reserve_count_width(ed, ed.select_shown_btn,
			select_name + " (999)", true)
		ed.select_shown_btn.text = "%s (%d)" % [select_name, filtered]
		ed.select_shown_btn.disabled = filtered == 0
		ed.select_shown_btn.tooltip_text = "No rows shown to select — clear the search/filter first" if filtered == 0 \
			else "Select every row matching the search/filter (%d %s; Ctrl+A)" % [filtered, ed._plural(filtered, "row", "rows")]
	_rescue_footer_focus(ed, ed.clear_selected_btn)
	_rescue_footer_focus(ed, ed.invert_selected_btn)
	_rescue_footer_focus(ed, ed.select_shown_btn)
	ed._sync_menus(filtered)
	ed._sync_toolbar_state()

