@tool
extends RefCounted
## Analysis report builders: the column-statistics,
## curve-preview and pivot cross-tab report text, plus the
## curve From/To
## parser and the pivot default-axis pick. Static and
## read-only — the editor state a helper reads (table, the
## stats dialog's breakdown pick, the editor's cached curve
## points) is passed explicitly by datum_editor.gd's same-name
## wrappers; the curve-points cache stays in the editor and
## arrives as a Callable. Numbers come from the core, so
## dialog and runtime code can never disagree. Native
## editor theme only — no colours are decided here.

const EditorText := preload("datum_editor_text.gd")

## Same value as the host const CURVE_PREVIEW_STEPS (kept there
## for existing access; keep the two in step).
const CURVE_PREVIEW_STEPS := 97

## Same value as the host const PIVOT_MAX_GROUPS (kept there
## for existing access; keep the two in step).
const PIVOT_MAX_GROUPS := 50

static func column_stats_text(table: DatumTable,
		stats_dialog: AcceptDialog,
		stats_group_pick: OptionButton, stats_col: String,
		cn: String) -> String:
	# Numbers come from the core (DatumTable.column_stats) so the dialog,
	# the stats footer and runtime code can never disagree.
	var st := table.column_stats(cn)
	if not st.ok: return "No such column: " + cn
	var type := str(st.type)
	var type_label: String = EditorText._type_label(table.get_column(cn))
	var lines: Array = []
	lines.append("%s : %s%s" % [EditorText._column_label(cn, table), type_label, " (required)" if bool(st.required) else ""])
	lines.append("Rows: %d   Filled: %d   Empty: %d   Distinct values: %d" % [
		int(st.rows), int(st.filled), int(st.empty), int(st.distinct)])
	var numeric: Dictionary = st.numeric
	if not numeric.is_empty():
		var is_int := type == "int"
		if numeric.min is int and numeric.max is int:
			lines.append("Min: %d   Max: %d" % [int(numeric.min), int(numeric.max)])
		else:
			# Draft float cells in an int column keep their fraction
			# instead of truncating through int().
			lines.append("Min: %s   Max: %s" % [
				EditorText._fmt_stat(float(numeric.min), false), EditorText._fmt_stat(float(numeric.max), false)])
		# An all-int sum arrives exact (int) and prints as
		# itself; a float sum past 2^53 cannot be shown
		# exactly, so print the float text instead of a
		# wrapped or rounded integer pretending to be exact.
		var sum := float(numeric.sum)
		var sum_text := (">1.79e308" if sum > 0.0 else "<-1.79e308") if bool(numeric.get("sum_overflow", false)) else (str(numeric.sum) if numeric.sum is int else (EditorText._fmt_stat(sum, is_int) if absf(sum) < 9007199254740992.0 else DatumTable.value_to_text(sum)))
		lines.append("Average: %s   Sum: %s" % [EditorText._fmt_stat(float(numeric.average), false), sum_text])
		# Distribution + Tukey outliers from the core, so a balance
		# typo (9999 among 10-28) is visible where the average hides it.
		var dist := table.numeric_distribution(cn)
		if bool(dist.get("ok", false)):
			# Two balanced lines, not one long line the
			# label then wraps mid-range ("P10–P90: 9.6–"
			# / "16.8" alone): quartiles with the median,
			# percentiles with the spread. Same line
			# count as before (Std dev rode its own).
			lines.append("Median: %s   Q1–Q3: %s–%s" % [
				EditorText._fmt_stat(float(dist.median), false), EditorText._fmt_stat(float(dist.q1), false),
				EditorText._fmt_stat(float(dist.q3), false)])
			lines.append("P10–P90: %s–%s   Std dev: %s" % [
				EditorText._fmt_stat(float(dist.p10), false),
				EditorText._fmt_stat(float(dist.p90), false),
				EditorText._fmt_stat(float(dist.stddev), false)])
			var outs: Array = dist.outliers
			if outs.is_empty():
				lines.append("Outliers: none")
			else:
				lines.append("⚠ Outliers (%d):" % outs.size())
				for i in mini(outs.size(), 10):
					lines.append("  %s = %s" % [str(outs[i].id),
						DatumTable.value_to_text(outs[i].value)])
				if outs.size() > 10:
					lines.append("  …and %d more" % (outs.size() - 10))
	if int(st.get("corrupt_rows", 0)) > 0:
		lines.append("⚠ %d corrupt %s excluded from these statistics." % [int(st.corrupt_rows), EditorText.plural(int(st.corrupt_rows), "row", "rows")])
	if type == "bool":
		var other := int(st.rows) - int(st.true_count) - int(st.false_count)
		lines.append("True: %d   False: %d%s" % [int(st.true_count), int(st.false_count),
			"   Other/missing: %d" % other if other > 0 else ""])
	if type == "array":
		lines.append("Elements: %d total, %.2f per row on average" % [
			int(st.total_elements), float(st.average_elements)])
	if int(st.missing_files) > 0:
		lines.append("⚠ %d %s %s at %s that %s not exist." % [int(st.missing_files), EditorText.plural(int(st.missing_files), "cell", "cells"), EditorText.plural(int(st.missing_files), "points", "point"), EditorText.plural(int(st.missing_files), "a file", "files"), EditorText.plural(int(st.missing_files), "does", "do")])
	if type in ["string", "enum", "ref", "bool"] and not (st.most_common as Array).is_empty():
		lines.append("Most common:")
		for pair in st.most_common:
			var v := str(pair.value)
			lines.append("  %s — %d" % [v if v != "" else "(empty)", int(pair.count)])
	lines.append_array(EditorText._group_breakdown_lines(table,
		stats_dialog, stats_group_pick, stats_col, cn, type))
	return "\n".join(lines)



## Parse a From/To field the way the core parses x (numeric text
## in, bool/blank/garbage refused). {ok, value}
static func _parse_curve_x(text: String) -> Dictionary:
	var c := DatumTable.coerce(text.strip_edges(),
		{"name": "x", "type": "float", "options": []})
	if not c.ok or not is_finite(float(c.value)):
		return {"ok": false, "value": 0.0}
	return {"ok": true, "value": float(c.value)}

## The whole preview as data + report text, numbers straight from
## the core (sample_curve/_curve_points) so dialog and runtime
## code can never disagree. {ok, text, samples (graph density),
## points, excluded}. Read-only: never edits, dirties, or undoes.
static func _curve_preview(table: DatumTable,
		curve_points: Callable, key_column: String,
		value_column: String,
		easing: String, from_x: float, to_x: float,
		steps: int) -> Dictionary:
	var out := {"ok": false, "text": "", "samples": [],
		"points": [], "excluded": []}
	if DatumTable.curve_easing_name(easing) == "":
		out.text = "⚠ Unknown curve easing: %s (use one of: %s)." % [
			easing, ", ".join(DatumTable.CURVE_EASINGS)]
		return out
	var res: Dictionary = curve_points.call(key_column,
		value_column)
	out.excluded = res.excluded
	if not res.ok:
		out.text = "⚠ " + str(res.error) + ".\n" \
			+ "\n".join(EditorText._curve_excluded_lines(res.excluded))
		return out
	var points: Array = res.points
	out.points = points
	if points.size() < 2 and int(res.get("authored", points.size())) >= 2:
		# Duplicate keys collapsed to one point (last row wins):
		# the rows exist, they just share the only key.
		out.text = "⚠ All %d usable points share %s = %s — nothing to interpolate between. Give a row a different %s so the curve has a span.\n%s" % [
			int(res.authored), key_column,
			DatumTable.value_to_text(points[0].key), key_column,
			"\n".join(EditorText._curve_excluded_lines(res.excluded))]
		return out
	if points.size() < 2:
		out.text = "⚠ Curve needs at least 2 usable points — only %d %s %s a numeric %s and %s. Add another authored row (e.g. the next level) so there is a span to ease across.\n%s" % [
			points.size(), EditorText.plural(points.size(), "row", "rows"), EditorText.plural(points.size(), "has", "have"), key_column, value_column,
			"\n".join(EditorText._curve_excluded_lines(res.excluded))]
		return out
	if DatumTable._compare_numeric(points[0].key, points[-1].key) == 0:
		out.text = "⚠ All %d usable points share %s = %s — nothing to interpolate between. Give a row a different %s so the curve has a span.\n%s" % [
			points.size(), key_column,
			DatumTable.value_to_text(points[0].key), key_column,
			"\n".join(EditorText._curve_excluded_lines(res.excluded))]
		return out
	# Refusals sample_curve() owns (bad steps, infinite ends)
	# still come from sample_curve() verbatim; the happy path
	# samples the cached points through the core evaluator, so
	# graph/report values are sample_curve()'s exactly without
	# re-sorting the table twice per keystroke.
	if steps < 2 or steps > 10000 or not is_finite(from_x) \
			or not is_finite(to_x):
		# Ends first, as the old graph-first order reported them.
		var refused := table.sample_curve(key_column, value_column,
			from_x, to_x,
			CURVE_PREVIEW_STEPS if not is_finite(from_x) \
				or not is_finite(to_x) else steps, easing)
		out.text = "⚠ " + str(refused.error)
		return out
	out.ok = true
	out.samples = EditorText._sample_curve_points(points, from_x, to_x,
		CURVE_PREVIEW_STEPS, easing)
	var report_samples := EditorText._sample_curve_points(points, from_x,
		to_x, steps, easing)
	out.text = EditorText._curve_report_lines(key_column, value_column, easing,
		from_x, to_x, steps, points, report_samples, res.excluded)
	if int(res.get("authored", points.size())) > points.size():
		out.text += "\nDuplicate keys: %d authored %s collapsed to %d %s — last row wins per key." % [
			int(res.authored), EditorText.plural(int(res.authored), "row", "rows"), points.size(), EditorText.plural(points.size(), "point", "points")]
	return out

## Copyable report for one curve (also what the dialog shows).
static func curve_report_text(table: DatumTable,
		curve_points: Callable, key_column: String,
		value_column: String,
		easing: String, from_x: float, to_x: float,
		steps: int) -> String:
	return str(_curve_preview(table, curve_points, key_column,
		value_column, easing,
		from_x, to_x, steps).text)

## Best grouping axis first: enum/bool carry declared groups
## (zero-count ones included), then ref/string/array, numeric
## last — a weapons table opens on rarity × material, not on the
## free-text name column. Schema order breaks ties.
static func _pivot_default_axes(table: DatumTable) -> Array:
	var rank := {"enum": 0, "bool": 1, "ref": 2, "string": 3,
		"array": 4, "int": 5, "float": 6}
	var candidates: Array = []
	for i in table.columns.size():
		var c: Variant = table.columns[i]
		if c is Dictionary:
			candidates.append([int(rank.get(
				str(c.get("type", "")), 7)), i,
				str(c.get("name", ""))])
	candidates.sort_custom(func(a, b):
		if int(a[0]) != int(b[0]): return int(a[0]) < int(b[0])
		return int(a[1]) < int(b[1]))
	if candidates.is_empty():
		return ["id", "id"]
	var row_name := str(candidates[0][2])
	var col_name := ""
	for cand in candidates:
		if str(cand[2]) != row_name:
			col_name = str(cand[2])
			break
	if col_name == "":
		# One column: cross it with the row id (a real column
		# named "id" crosses with itself, the diagonal).
		col_name = "id"
	return [row_name, col_name]

## The whole cross-tab as copyable text (also what the dialog
## shows). Numbers come from the core pivot_rows(), so the
## dialog and runtime code can never disagree; a core refusal
## is shown verbatim. Read-only: never edits or dirties.
static func pivot_report_text(table: DatumTable,
		row_column: String, col_column: String,
		value_column: String = "", agg: String = "count") -> String:
	var res := table.pivot_rows(row_column, col_column,
		value_column, agg)
	if not res.ok:
		return "⚠ " + str(res.error)
	var row_groups: Array = res.row_groups
	var col_groups: Array = res.col_groups
	var shown_rows: Array = row_groups.slice(0, PIVOT_MAX_GROUPS)
	var shown_cols: Array = col_groups.slice(0, PIVOT_MAX_GROUPS)
	var agg_name := str(res.agg)
	var lines: Array = []
	lines.append("%s × %s — %s (%d %s)" % [
		EditorText._pivot_label_text(row_column) if row_column != "" else "(empty name)",
		EditorText._pivot_label_text(col_column) if col_column != "" else "(empty name)",
		"count of rows" if agg_name == "count" else
			"%s of %s" % [agg_name, EditorText._pivot_label_text(value_column)],
		int(res.rows), EditorText.plural(int(res.rows), "row", "rows")])
	# Render to strings first so each column pads to its widest
	# entry (header, cells and the Total row alike).
	var header: Array = ["%s \\ %s" % [
		EditorText._pivot_label_text(row_column) if row_column != "" else "(empty name)",
		EditorText._pivot_label_text(col_column) if col_column != "" else "(empty name)"]]
	for g in shown_cols:
		header.append(EditorText._pivot_label_text(str(g.label)))
	header.append("Total")
	var body: Array = []
	for i in shown_rows.size():
		var line: Array = [EditorText._pivot_label_text(str(shown_rows[i].label))]
		for j in shown_cols.size():
			line.append(EditorText._pivot_cell_text(res.cells[i][j]))
		line.append(EditorText._pivot_cell_text(res.row_totals[i]))
		body.append(line)
	var footer: Array = ["Total"]
	for j in shown_cols.size():
		footer.append(EditorText._pivot_cell_text(res.col_totals[j]))
	footer.append(EditorText._pivot_cell_text(res.grand_total))
	var widths: Array = []
	for j in header.size():
		var w := str(header[j]).length()
		for line in body:
			w = maxi(w, str(line[j]).length())
		widths.append(maxi(w, str(footer[j]).length()))
	var render := func(cells: Array) -> String:
		var parts: Array = []
		for j in cells.size():
			# Row labels read left-aligned; numbers right-align
			# under their column so magnitudes line up.
			parts.append(str(cells[j]).rpad(int(widths[j])) if j == 0
				else str(cells[j]).lpad(int(widths[j])))
		return "  ".join(parts)
	lines.append(render.call(header))
	for line in body:
		lines.append(render.call(line))
	lines.append(render.call(footer))
	if row_groups.size() > shown_rows.size() \
			or col_groups.size() > shown_cols.size():
		lines.append("…and %d more row %s, %d more column %s — totals above cover all groups (pivot_rows() in code returns all)." % [
			row_groups.size() - shown_rows.size(), EditorText.plural(row_groups.size() - shown_rows.size(), "group", "groups"),
			col_groups.size() - shown_cols.size(), EditorText.plural(col_groups.size() - shown_cols.size(), "group", "groups")])
	var row_type := str(table.get_column(row_column).get("type", ""))
	var col_type := str(table.get_column(col_column).get("type", ""))
	if row_type == "array" or col_type == "array":
		lines.append("Array axis: a row joins each element's group, so totals are memberships and can pass the row count.")
	if int(res.corrupt_rows) > 0:
		lines.append("⚠ %d corrupt %s could not be placed on these axes and %s excluded." % [int(res.corrupt_rows), EditorText.plural(int(res.corrupt_rows), "row", "rows"), EditorText.plural(int(res.corrupt_rows), "is", "are")])
	if int(res.excluded_values) > 0:
		lines.append("⚠ %d grouped %s contributed no number to %s (unreadable, bool or non-finite value)." % [
			int(res.excluded_values), EditorText.plural(int(res.excluded_values), "row", "rows"), EditorText._pivot_label_text(value_column)])
	if bool(res.sum_overflow):
		lines.append("⚠ A sum overflowed the float range and saturated — treat that total as capped, not exact.")
	if agg_name == "count":
		lines.append("In code: table.pivot_rows(\"%s\", \"%s\") / Datum.pivot_rows(path, \"%s\", \"%s\")." % [
			row_column.c_escape(), col_column.c_escape(),
			row_column.c_escape(), col_column.c_escape()])
	else:
		lines.append("In code: table.pivot_rows(\"%s\", \"%s\", \"%s\", \"%s\") / Datum.pivot_rows(path, \"%s\", \"%s\", \"%s\", \"%s\")." % [
			row_column.c_escape(), col_column.c_escape(),
			value_column.c_escape(), agg_name,
			row_column.c_escape(), col_column.c_escape(),
			value_column.c_escape(), agg_name])
	return "\n".join(lines)
