@tool
extends RefCounted
## Analysis dialogs: the Curve Preview and Pivot / Cross-Tab
## dialog build/open/run logic (Analyze menu). Static — the
## editor state a helper reads (table, dialog controls, the
## curve graph) and the editor actions it calls back into are
## passed explicitly by datum_editor.gd's same-name wrappers;
## state that moves (the built controls, the curve/pivot
## report text) returns to the wrapper to store, or moves
## through its setter callback at the same point it moved
## inline. The report numbers themselves come from
## datum_editor_analysis.gd through the wrappers, and the curve
## graph control is built by the editor (its inner class) and
## handed in. Native editor theme only — plain controls, and
## the button builder is the caller's.

## --- Curve Preview dialog ---
const EditorTheme := preload("datum_editor_theme.gd")
const EditorDialogChrome := preload(
	"datum_editor_dialog_chrome.gd")

## Height the curve report needs at the graph's width,
## measured from its rendered content (see _size_report:
## the font estimate counted the trailing newline and
## misjudged wrapping, leaving dead space under a short
## refusal — no numeric columns, bad From). Long sample
## lists cap and scroll, as before. Refits the open
## dialog too: typing a bad From shrank the report but
## the window kept the tall box over dead space.
static func _fit_curve_label(curve_label: RichTextLabel,
		_settled: bool = false) -> void:
	var width := EditorTheme._scaled(640.0)
	curve_label.size = Vector2(width, curve_label.size.y)
	var vpad := 0.0
	var sb := curve_label.get_theme_stylebox(
		"normal", "RichTextLabel")
	if sb != null:
		vpad = sb.content_margin_top \
			+ sb.content_margin_bottom
	curve_label.custom_minimum_size = Vector2(width, clampf(
		float(curve_label.get_content_height()) + vpad
			+ EditorTheme._scaled(12.0),
		EditorTheme._scaled(56.0), EditorTheme._scaled(150.0)))
	EditorDialogChrome._refit_visible_dialog(curve_label)
	if not _settled:
		# The message label's wrapped height settles a
		# frame after the resize; without a second fit
		# the dialog kept ~26px of dead height.
		Callable(_fit_curve_label).call_deferred(
			curve_label, true)

static func _build_curve_dialog(host: Control,
		curve_graph, btn: Callable, clipboard_ok: Callable,
		get_curve_text: Callable, say: Callable,
		restore_lost_focus: Callable,
		on_curve_columns_changed: Callable,
		run_curve: Callable,
		fit_curve_range: Callable) -> Array:
	var curve_dialog := AcceptDialog.new(); curve_dialog.title = "Curve Preview"
	curve_dialog.ok_button_text = "Close"
	var v := VBoxContainer.new(); curve_dialog.add_child(v)
	var row := HBoxContainer.new(); v.add_child(row)
	var key_label := Label.new(); key_label.text = "Key:"
	row.add_child(key_label)
	var curve_key_pick := OptionButton.new()
	curve_key_pick.tooltip_text = "Numeric column the curve is read at (level, xp threshold, distance…)"
	curve_key_pick.item_selected.connect(func(_i): on_curve_columns_changed.call())
	row.add_child(curve_key_pick)
	var value_label := Label.new(); value_label.text = "Value:"
	row.add_child(value_label)
	var curve_value_pick := OptionButton.new()
	curve_value_pick.tooltip_text = "Numeric column interpolated between the authored rows (hp, damage, price…)"
	curve_value_pick.item_selected.connect(func(_i): on_curve_columns_changed.call())
	row.add_child(curve_value_pick)
	var easing_label := Label.new(); easing_label.text = "Easing:"
	row.add_child(easing_label)
	var curve_easing_pick := OptionButton.new()
	curve_easing_pick.tooltip_text = "How the value bends between authored rows: linear is straight, step holds until the next key, ease_out front-loads the gain, smoothstep eases both ends, catmull_rom splines through the neighbouring rows (can overshoot)"
	for easing in DatumTable.CURVE_EASINGS:
		curve_easing_pick.add_item(easing)
		curve_easing_pick.set_item_metadata(
			curve_easing_pick.item_count - 1, easing)
	curve_easing_pick.item_selected.connect(func(_i): run_curve.call())
	row.add_child(curve_easing_pick)
	var row2 := HBoxContainer.new(); v.add_child(row2)
	var from_label := Label.new(); from_label.text = "From:"
	row2.add_child(from_label)
	# LineEdits, not SpinBoxes: a SpinBox snaps typed values to its
	# step, which would move a float key like 0.25. Text parses
	# through the core, so the dialog accepts exactly what
	# interpolate() accepts as x.
	var curve_from := LineEdit.new()
	curve_from.custom_minimum_size.x = EditorTheme._scaled(90)
	curve_from.tooltip_text = "First x to sample (outside the authored keys the value clamps flat)"
	curve_from.text_changed.connect(func(_t): run_curve.call())
	row2.add_child(curve_from)
	var to_label := Label.new(); to_label.text = "To:"
	row2.add_child(to_label)
	var curve_to := LineEdit.new()
	curve_to.custom_minimum_size.x = EditorTheme._scaled(90)
	curve_to.tooltip_text = "Last x to sample (before From samples descending)"
	curve_to.text_changed.connect(func(_t): run_curve.call())
	row2.add_child(curve_to)
	var steps_label := Label.new(); steps_label.text = "Samples:"
	row2.add_child(steps_label)
	var curve_steps := SpinBox.new()
	curve_steps.min_value = 2; curve_steps.max_value = 501
	curve_steps.step = 1; curve_steps.value = 17
	curve_steps.tooltip_text = "Rows in the sampled x → value report below (the graph always draws a denser line)"
	curve_steps.value_changed.connect(func(_n): run_curve.call())
	row2.add_child(curve_steps)
	var curve_fit_btn: Button = btn.call("Fit to keys", func():
		fit_curve_range.call()
		run_curve.call(),
		"Reset From/To to the smallest and largest authored key")
	row2.add_child(curve_fit_btn)
	curve_graph.tooltip_text = "Dots are authored rows; the line is the eased value between them. Outside the authored keys it clamps flat."
	v.add_child(curve_graph)
	var curve_msg := Label.new()
	curve_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	curve_msg.custom_minimum_size.x = EditorTheme._scaled(640)
	v.add_child(curve_msg)
	var curve_label := RichTextLabel.new()
	curve_label.selection_enabled = true
	curve_label.custom_minimum_size = Vector2(EditorTheme._scaled(640), EditorTheme._scaled(150))
	v.add_child(curve_label)
	# The copy lambda relabels its own button; the holder
	# lets it reach the button btn is about to return.
	var copy_holder: Array = [null]
	var curve_copy_btn: Button = btn.call("Copy report", func():
		if not clipboard_ok.call():
			copy_holder[0].text = "Clipboard unavailable"
			return
		DisplayServer.clipboard_set(str(get_curve_text.call()))
		copy_holder[0].text = "Copied ✓"
		say.call("Curve report copied to the clipboard."))
	copy_holder[0] = curve_copy_btn
	curve_copy_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(curve_copy_btn)
	curve_dialog.visibility_changed.connect(func():
		if not curve_dialog.visible: restore_lost_focus.call())
	host.add_child(curve_dialog)
	return [curve_dialog, curve_key_pick,
		curve_value_pick, curve_easing_pick, curve_from,
		curve_to, curve_steps, curve_graph, curve_label,
		curve_msg, curve_copy_btn, curve_fit_btn]

static func _open_curve_dialog(table: DatumTable,
		curve_dialog: AcceptDialog,
		curve_key_pick: OptionButton,
		curve_value_pick: OptionButton,
		curve_from: LineEdit, curve_to: LineEdit,
		curve_label: RichTextLabel, curve_msg: Label,
		curve_graph, curve_copy_btn: Button,
		commit_focused: Callable, pick_metadata: Callable,
		curve_numeric_columns: Callable,
		set_curve_controls_enabled: Callable,
		fill_curve_pick: Callable,
		fit_curve_range: Callable, run_curve: Callable,
		set_curve_text: Callable) -> void:
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return
	# Per table, like Pivot: last table's level -> hp picks
	# must not override this table's sensible defaults just
	# because the column names happen to exist here too.
	var same_table: bool = curve_dialog.has_meta("datum_table") \
		and int(curve_dialog.get_meta("datum_table")) \
		== table.get_instance_id()
	curve_dialog.set_meta("datum_table", table.get_instance_id())
	var previous_key := pick_metadata.call(curve_key_pick) \
		if same_table else ""
	var previous_value := pick_metadata.call(curve_value_pick) \
		if same_table else ""
	var numeric := curve_numeric_columns.call()
	curve_dialog.title = "Curve Preview — " + table.table_name
	if curve_copy_btn: curve_copy_btn.text = "Copy report"
	if numeric.is_empty():
		set_curve_controls_enabled.call(false)
		var curve_text := "⚠ No numeric (int/float) columns to curve.\n" \
			+ "A curve reads one numeric column at another — e.g. " \
			+ "level:int → hp:int, one authored row per level. " \
			+ "Add two numeric columns (Edit → Add column…) and rows for the " \
			+ "points, then Analyze ▾ → Curve preview… shows the " \
			+ "eased shape between them."
		set_curve_text.call(curve_text)
		curve_label.text = curve_text
		_fit_curve_label(curve_label)
		curve_msg.text = "No numeric columns — nothing to preview. Read-only: nothing was edited."
		curve_graph.clear_curve("No numeric columns")
		curve_dialog.reset_size()
		curve_dialog.popup_centered()
		return
	set_curve_controls_enabled.call(true)
	# Sensible defaults: keep the last picks while they still
	# exist; otherwise a level-sounding key and a stat-sounding
	# value win over schema order, so a progression table opens
	# on level → hp, not price → price.
	var key_name := previous_key if previous_key in numeric else ""
	if key_name == "":
		for hint in ["level", "xp", "xp_needed", "threshold",
				"distance", "stage", "tier", "rank", "wave",
				"floor", "time", "day", "count", "x"]:
			if hint in numeric:
				key_name = hint
				break
	if key_name == "":
		key_name = str(numeric[0])
	var value_name := previous_value \
		if previous_value in numeric \
			and (previous_value != key_name or numeric.size() == 1) else ""
	if value_name == "":
		for hint in ["hp", "health", "damage", "dmg", "attack",
				"defense", "price", "cost", "reward", "value",
				"amount", "speed", "y"]:
			if hint in numeric and hint != key_name:
				value_name = hint
				break
	if value_name == "":
		for cn in numeric:
			if cn != key_name:
				value_name = cn
				break
	if value_name == "":
		value_name = key_name  # one numeric column: it curves against itself
	fill_curve_pick.call(curve_key_pick, numeric, key_name)
	fill_curve_pick.call(curve_value_pick, numeric, value_name)
	fit_curve_range.call()
	run_curve.call()
	curve_dialog.reset_size()
	curve_dialog.popup_centered()
	# Land in From, selected, like Replace/Filter land in their
	# main field: opening focused on Close would leave typing
	# a range doing nothing until a click/tab search.
	curve_from.grab_focus.call_deferred()
	curve_from.select_all.call_deferred()

static func _on_curve_columns_changed(
		fit_curve_range: Callable,
		run_curve: Callable) -> void:
	# A new key column means a new span: refit From/To to its
	# authored keys instead of sampling the old column's range.
	fit_curve_range.call()
	run_curve.call()

## From/To := smallest/largest usable key for the picked columns.
## Left alone when there is no usable point — _run_curve() then
## explains why, with the fields showing what was asked.
static func _fit_curve_range(
		curve_key_pick: OptionButton,
		curve_value_pick: OptionButton,
		curve_from: LineEdit, curve_to: LineEdit,
		pick_metadata: Callable,
		curve_points_cached: Callable) -> void:
	if curve_key_pick.item_count == 0:
		return
	var res := curve_points_cached.call(pick_metadata.call(curve_key_pick),
		pick_metadata.call(curve_value_pick))
	if not res.ok:
		return
	var points: Array = res.points
	curve_from.text = DatumTable.value_to_text(points[0].key)
	curve_to.text = DatumTable.value_to_text(points[-1].key)

static func _run_curve(curve_key_pick: OptionButton,
		curve_value_pick: OptionButton,
		curve_easing_pick: OptionButton,
		curve_from: LineEdit, curve_to: LineEdit,
		curve_steps: SpinBox, curve_graph,
		curve_label: RichTextLabel, curve_msg: Label,
		curve_copy_btn: Button, max_drawn_markers: int,
		pick_metadata: Callable, parse_curve_x: Callable,
		curve_preview: Callable,
		set_curve_text: Callable) -> void:
	if not curve_key_pick or curve_key_pick.item_count == 0:
		return
	var key_name := pick_metadata.call(curve_key_pick)
	var value_name := pick_metadata.call(curve_value_pick)
	var easing := pick_metadata.call(curve_easing_pick)
	var from_parsed := parse_curve_x.call(curve_from.text)
	var to_parsed := parse_curve_x.call(curve_to.text)
	var preview: Dictionary
	if not from_parsed.ok or not to_parsed.ok:
		var bad := "From" if not from_parsed.ok else "To"
		var bad_text := curve_from.text if not from_parsed.ok \
			else curve_to.text
		# Bound the echo: a pasted 5k non-number flooded
		# the report whole.
		bad_text = bad_text.strip_edges()
		if bad_text.length() > 80:
			bad_text = bad_text.left(79) + "…"
		preview = {"ok": false, "samples": [], "points": [],
			"excluded": [],
			"text": "⚠ %s is not a number: \"%s\". Type a plain number (e.g. 1 or 2.5), or Fit to keys." % [bad, bad_text]}
	else:
		preview = curve_preview.call(key_name, value_name, easing,
			float(from_parsed.value), float(to_parsed.value),
			int(curve_steps.value))
	var curve_text := str(preview.text)
	set_curve_text.call(curve_text)
	curve_label.text = curve_text
	_fit_curve_label(curve_label)
	if preview.ok:
		curve_graph.set_curve(preview.samples, preview.points,
			key_name, value_name)
		var point_count := (preview.points as Array).size()
		# Past the drawn-marker cap the dots are an even stride of
		# the rows, not every row — say so instead of claiming all.
		var dots := "dots are rows" if point_count \
			<= max_drawn_markers else \
			"dots are every %dth row (too many to draw each)" \
				% int(ceil(float(point_count)
					/ float(max_drawn_markers)))
		curve_msg.text = "%d authored %s%s — %s, the line is %s between them. Read-only: nothing was edited." % [
			point_count, DatumText.plural(point_count, "point", "points"),
			", %d %s excluded (named below)" \
				% [(preview.excluded as Array).size(), DatumText.plural((preview.excluded as Array).size(), "row", "rows")]
				if not (preview.excluded as Array).is_empty() else "",
			dots,
			easing]
	else:
		curve_graph.clear_curve("No curve to draw — see the report below")
		curve_msg.text = "⚠ No curve drawn. Read-only: nothing was edited."
	# A fresh preview is a new report: "Copied ✓" must not claim
	# the numbers now on screen are the ones on the clipboard.
	if curve_copy_btn: curve_copy_btn.text = "Copy report"

## --- Pivot / Cross-Tab dialog ---
static func _build_pivot_dialog(host: Control,
		btn: Callable, clipboard_ok: Callable,
		get_pivot_text: Callable, say: Callable,
		run_pivot: Callable,
		on_pivot_value_selected: Callable,
		on_pivot_agg_selected: Callable) -> Array:
	var pivot_dialog := AcceptDialog.new(); pivot_dialog.title = "Pivot / Cross-Tab"
	pivot_dialog.ok_button_text = "Close"
	var v := VBoxContainer.new(); pivot_dialog.add_child(v)
	var row := HBoxContainer.new(); v.add_child(row)
	var row_label := Label.new(); row_label.text = "Rows:"
	row.add_child(row_label)
	var pivot_row_pick := OptionButton.new()
	pivot_row_pick.tooltip_text = "Column whose values become the matrix rows (id groups by row id; an array column groups by element, so a row joins each element's group)"
	pivot_row_pick.item_selected.connect(func(_i): run_pivot.call())
	row.add_child(pivot_row_pick)
	var col_label := Label.new(); col_label.text = "Columns:"
	row.add_child(col_label)
	var pivot_col_pick := OptionButton.new()
	pivot_col_pick.tooltip_text = "Column whose values become the matrix columns (id groups by row id; an array column groups by element, so a row joins each element's group)"
	pivot_col_pick.item_selected.connect(func(_i): run_pivot.call())
	row.add_child(pivot_col_pick)
	var row2 := HBoxContainer.new(); v.add_child(row2)
	var value_label := Label.new(); value_label.text = "Value:"
	row2.add_child(value_label)
	var pivot_value_pick := OptionButton.new()
	pivot_value_pick.tooltip_text = "Numeric column aggregated into each cell for sum/avg/min/max/median/mode; (none) counts rows per cell"
	pivot_value_pick.item_selected.connect(
		func(_i): on_pivot_value_selected.call())
	row2.add_child(pivot_value_pick)
	var agg_label := Label.new(); agg_label.text = "Aggregate:"
	row2.add_child(agg_label)
	var pivot_agg_pick := OptionButton.new()
	pivot_agg_pick.tooltip_text = "count = rows per cell; sum/avg/min/max/median/mode aggregate the Value column (— in a cell means nothing contributed)"
	for agg in [["count", "count (rows per cell)"],
			["sum", "sum"], ["avg", "avg (average)"],
			["min", "min"], ["max", "max"], ["median", "median"], ["mode", "mode"]]:
		pivot_agg_pick.add_item(str(agg[1]))
		pivot_agg_pick.set_item_metadata(
			pivot_agg_pick.item_count - 1, str(agg[0]))
	pivot_agg_pick.item_selected.connect(
		func(_i): on_pivot_agg_selected.call())
	row2.add_child(pivot_agg_pick)
	# Scrollable, unlike the Roll report: a 50-column matrix at
	# fit_content width would size the dialog past the screen.
	var pivot_label := RichTextLabel.new()
	pivot_label.selection_enabled = true
	pivot_label.custom_minimum_size = Vector2(EditorTheme._scaled(480), EditorTheme._scaled(120))  # sized to the matrix in _run_pivot
	v.add_child(pivot_label)
	# The copy lambda relabels its own button; the holder
	# lets it reach the button btn is about to return.
	var copy_holder: Array = [null]
	var pivot_copy_btn: Button = btn.call("Copy report", func():
		if not clipboard_ok.call():
			copy_holder[0].text = "Clipboard unavailable"
			return
		DisplayServer.clipboard_set(str(get_pivot_text.call()))
		copy_holder[0].text = "Copied ✓"
		say.call("Pivot report copied to the clipboard."))
	copy_holder[0] = pivot_copy_btn
	pivot_copy_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(pivot_copy_btn)
	host.add_child(pivot_dialog)
	return [pivot_dialog, pivot_row_pick,
		pivot_col_pick, pivot_value_pick, pivot_agg_pick,
		pivot_label, pivot_copy_btn]

static func _open_pivot_dialog(table: DatumTable,
		pivot_dialog: AcceptDialog,
		pivot_row_pick: OptionButton,
		pivot_col_pick: OptionButton,
		pivot_value_pick: OptionButton,
		pivot_agg_pick: OptionButton,
		commit_focused: Callable, pick_metadata: Callable,
		pivot_axis_names: Callable,
		pivot_default_axes: Callable,
		fill_pivot_axis_pick: Callable,
		curve_numeric_columns: Callable,
		select_pick_metadata: Callable,
		run_pivot: Callable) -> void:
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return
	# Picks are per table: search/filter/selection reset on a
	# table switch, but these survived — opening Pivot on an
	# empty table (id x id) then on a real one kept the useless
	# id x id matrix instead of the categorical defaults.
	var same_table: bool = pivot_dialog.has_meta("datum_table") \
		and int(pivot_dialog.get_meta("datum_table")) \
		== table.get_instance_id()
	pivot_dialog.set_meta("datum_table", table.get_instance_id())
	# Keep the previous picks while they still exist (an
	# empty-name axis pick reads back as "", so "had a pick" is
	# tracked apart from the name itself).
	var had_row := same_table and pivot_row_pick.item_count > 0 \
		and pivot_row_pick.selected >= 0
	var had_col := same_table and pivot_col_pick.item_count > 0 \
		and pivot_col_pick.selected >= 0
	var previous_row := pick_metadata.call(pivot_row_pick)
	var previous_col := pick_metadata.call(pivot_col_pick)
	var previous_value := pick_metadata.call(pivot_value_pick) \
		if same_table else ""
	var previous_agg := pick_metadata.call(pivot_agg_pick) \
		if same_table else ""
	if previous_agg == "":
		previous_agg = "count"
	var axes := pivot_axis_names.call()
	var defaults := pivot_default_axes.call()
	var row_name := previous_row if had_row \
		and previous_row in axes else str(defaults[0])
	var col_name := previous_col if had_col \
		and previous_col in axes else str(defaults[1])
	fill_pivot_axis_pick.call(pivot_row_pick, axes, row_name)
	fill_pivot_axis_pick.call(pivot_col_pick, axes, col_name)
	# Value: (none) + numeric columns. An empty-name numeric
	# column cannot be the value — pivot_rows reads "" as "no
	# value column" — so it is not offered.
	var numeric: Array = []
	for cn in curve_numeric_columns.call():
		if str(cn) != "":
			numeric.append(str(cn))
	pivot_value_pick.clear()
	pivot_value_pick.add_item("(none)")
	pivot_value_pick.set_item_metadata(0, "")
	for cn in numeric:
		pivot_value_pick.add_item(str(cn))
		pivot_value_pick.set_item_metadata(
			pivot_value_pick.item_count - 1, str(cn))
	var value_name := previous_value if previous_value in numeric else ""
	if previous_agg != "count" and value_name == "" \
			and not numeric.is_empty():
		value_name = str(numeric[0])
	select_pick_metadata.call(pivot_value_pick, value_name)
	select_pick_metadata.call(pivot_agg_pick, previous_agg)
	pivot_dialog.title = "Pivot / Cross-Tab — " + table.table_name
	run_pivot.call()
	pivot_dialog.reset_size()
	pivot_dialog.popup_centered()
	# Land on the Rows pick, the dialog's main control, not
	# Close (the dialog-landing rule).
	pivot_row_pick.grab_focus.call_deferred()

## Picking an aggregate that needs a value supplies the first
## numeric column instead of landing on the core's refusal;
## with no numeric column at all the refusal is shown verbatim.
static func _on_pivot_agg_selected(
		pivot_agg_pick: OptionButton,
		pivot_value_pick: OptionButton,
		pick_metadata: Callable,
		curve_numeric_columns: Callable,
		select_pick_metadata: Callable,
		run_pivot: Callable) -> void:
	if pick_metadata.call(pivot_agg_pick) != "count" \
			and pick_metadata.call(pivot_value_pick) == "":
		for cn in curve_numeric_columns.call():
			if str(cn) != "" and select_pick_metadata.call(
					pivot_value_pick, str(cn)):
				break
	run_pivot.call()

## Picking a value column means aggregate it (sum first);
## clearing it back to (none) means count again. The two picks
## can therefore never sit in a combination the core refuses,
## except sum/avg/min/max/median/mode with no numeric column to offer.
static func _on_pivot_value_selected(
		pivot_value_pick: OptionButton,
		pivot_agg_pick: OptionButton,
		pick_metadata: Callable,
		select_pick_metadata: Callable,
		run_pivot: Callable) -> void:
	var value_name := pick_metadata.call(pivot_value_pick)
	var agg := pick_metadata.call(pivot_agg_pick)
	if value_name != "" and agg == "count":
		select_pick_metadata.call(pivot_agg_pick, "sum")
	elif value_name == "" and agg != "count":
		select_pick_metadata.call(pivot_agg_pick, "count")
	run_pivot.call()

static func _run_pivot(pivot_row_pick: OptionButton,
		pivot_col_pick: OptionButton,
		pivot_value_pick: OptionButton,
		pivot_agg_pick: OptionButton,
		pivot_label: RichTextLabel,
		pivot_dialog: AcceptDialog,
		pivot_copy_btn: Button, pick_metadata: Callable,
		pivot_report_text: Callable, size_report: Callable,
		set_pivot_text: Callable) -> void:
	if not pivot_row_pick or pivot_row_pick.item_count == 0:
		return
	var pivot_text: String = pivot_report_text.call(
		pick_metadata.call(pivot_row_pick),
		pick_metadata.call(pivot_col_pick),
		pick_metadata.call(pivot_value_pick),
		pick_metadata.call(pivot_agg_pick))
	set_pivot_text.call(pivot_text)
	pivot_label.text = pivot_text
	# A 3x3 matrix is not a fixed 640x300 empty box; a wide
	# one still caps and scrolls (see _size_report).
	size_report.call(pivot_label, pivot_text)
	if pivot_dialog and pivot_dialog.visible:
		pivot_dialog.reset_size()
	# A fresh matrix is a new report: "Copied ✓" must not claim
	# the numbers now on screen are the ones on the clipboard.
	if pivot_copy_btn: pivot_copy_btn.text = "Copy report"
