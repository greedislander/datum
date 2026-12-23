@tool
extends RefCounted
## Bulk text editing: copy/paste rows as TSV (spreadsheet
## interchange) and the Find & Replace dialog over string/enum
## cells. Static — the editor state a helper reads (table,
## selection, the replace dialog controls) and the editor
## actions it calls back into are passed explicitly by
## datum_editor.gd's same-name wrappers; the built replace
## controls return to the wrapper to store. TSV text shaping
## itself lives in datum_editor_text.gd.

const EditorTheme := preload("datum_editor_theme.gd")

const EditorText := preload("datum_editor_text.gd")

# --- Copy / paste rows as TSV (spreadsheet interchange) ---

static func rows_to_tsv(table: DatumTable, rows: Array) -> Dictionary:
	return EditorText.rows_to_tsv(table, rows)

static func _clipboard_ok(say: Callable) -> bool:
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		return true
	say.call("⚠ Clipboard is not available in this display server.")
	return false

static func copy_rows_tsv(table: DatumTable, selected: Dictionary,
		commit_focused: Callable, filtered_rows: Callable,
		say: Callable) -> Dictionary:
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return {}
	var rows: Array
	var what: String
	if not selected.is_empty():
		# _name_text, not str(): a cyclic container id
		# ERROR-spammed the copy beside the selected row.
		rows = table.rows.filter(func(r): return r is Dictionary \
			and selected.has(DatumTable._name_text(
				r.get("id", ""))))
		what = "%d selected %s" % [rows.size(),
			EditorText.plural(rows.size(), "row", "rows")]
	else:
		rows = filtered_rows.call().filter(func(r): return r is Dictionary)
		what = "%d %s%s" % [rows.size(),
			EditorText.plural(rows.size(), "row", "rows"),
			" matching the search" if rows.size() != table.rows.size() else ""]
	return _copy_rows(table, rows, what, say)

## One row as TSV regardless of the selection (row v menu):
## without it, copying a single row means checking it first,
## which replaces the selection the user had built for
## something else.
static func copy_row_tsv(table: DatumTable, rid: String,
		resolve_after_commit: Callable,
		say: Callable) -> Dictionary:
	var resolved = resolve_after_commit.call(rid)
	if resolved == null:
		return {}  # refused commit already named itself
	rid = str(resolved)
	for r in table.rows:
		if r is Dictionary \
				and DatumTable._name_text(r.get("id", "")) == rid:
			return _copy_rows(table, [r], "row " + rid, say)
	say.call("⚠ No such row: " + rid)
	return {}

static func _copy_rows(table: DatumTable, rows: Array,
		what: String, say: Callable) -> Dictionary:
	if rows.is_empty():
		say.call("⚠ Nothing to copy — no rows selected or matching.")
		return {}
	var res := rows_to_tsv(table, rows)
	if not _clipboard_ok(say): return res
	DisplayServer.clipboard_set(str(res.text))
	say.call("Copied %s as TSV — paste into a spreadsheet.%s" % [what,
		" (%d %s quoted so tabs/newlines/formula text paste whole.)" % [
			int(res.get("quoted", 0)),
			EditorText.plural(int(res.get("quoted", 0)),
				"cell", "cells")]
			if int(res.get("quoted", 0)) > 0 else ""])
	return res

static func paste_rows_tsv(table: DatumTable,
		commit_focused: Callable, say: Callable,
		refresh_grid: Callable, locked_refuse: Callable,
		snapshot: Callable, discard_snapshot: Callable,
		fresh_row_id: Callable, log_history: Callable,
		clear_view_filters: Callable, follow_row: Callable,
		queue_focus: Callable,
		break_sort: Callable = Callable(),
		shown_columns: Variant = null) -> void:
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return
	if not _clipboard_ok(say): return
	var text := DisplayServer.clipboard_get()
	if text.strip_edges().is_empty():
		say.call("⚠ Clipboard is empty — copy rows from a spreadsheet (or Copy TSV here) first.")
		return
	var res := paste_tsv_text(table, text, locked_refuse,
		snapshot, discard_snapshot, fresh_row_id, log_history,
		clear_view_filters, follow_row, queue_focus, break_sort,
		shown_columns)
	say.call(str(res.message))
	refresh_grid.call()

## Spreadsheet number spellings into an int/float column,
## normalized editor-side before the core coerces (the
## core stays strict): thousands commas (1,000 /
## 1,000.5), a decimal comma (1,5), European 1.000,5,
## percent (50% -> 0.5), integral float spellings into
## int (1.0, 1e3), and Arabic digits/separators
## (٥, ٥٫٥, ١٬٠٠٠, ٥٠٪). Anything that is not exactly
## one of these shapes returns the raw text untouched,
## so the core's refusal still names what was pasted.
static func _paste_number(raw: String, type: String) -> Variant:
	if type != "int" and type != "float":
		return raw
	var s := raw.strip_edges()
	if s.is_empty():
		return raw
	var folded := ""
	for ch in s:
		var cp := ch.unicode_at(0)
		if cp >= 0x0660 and cp <= 0x0669:
			folded += str(cp - 0x0660)
		elif cp >= 0x06F0 and cp <= 0x06F9:
			folded += str(cp - 0x06F0)
		elif cp == 0x066B:
			folded += "."
		elif cp == 0x066C:
			folded += ","
		elif cp == 0x066A:
			folded += "%"
		else:
			folded += ch
	s = folded
	var percent := false
	if s.ends_with("%"):
		percent = true
		s = s.left(s.length() - 1).strip_edges()
	# Split exponent: mantissa transforms, exponent must
	# stay plain signed digits.
	var mantissa := s
	var exponent := ""
	var epos := maxi(s.find("e"), s.find("E"))
	if epos >= 0:
		mantissa = s.left(epos)
		exponent = s.substr(epos)
		var exp_digits := exponent.substr(1)
		if exp_digits.begins_with("+") \
				or exp_digits.begins_with("-"):
			exp_digits = exp_digits.substr(1)
		if exp_digits.is_empty() \
				or not exp_digits.is_valid_int():
			return raw
	var sign := ""
	var body := mantissa
	if body.begins_with("+") or body.begins_with("-"):
		sign = body.left(1)
		body = body.substr(1)
	if body.is_empty():
		return raw
	for ch in body:
		if ch not in "0123456789.,":
			return raw
	if "," in body and "." in body:
		if body.rfind(",") > body.rfind("."):
			# European: 1.000,5 (dots group thousands).
			var parts := body.split(",")
			if parts.size() != 2 \
					or not _thousands_groups(parts[0], ".") \
					or not parts[1].is_valid_int():
				return raw
			body = parts[0].replace(".", "") + "." + parts[1]
		else:
			# 1,000.5 (commas group thousands).
			var dot := body.find(".")
			var int_part := body.left(dot)
			var frac_part := body.substr(dot + 1)
			if not _thousands_groups(int_part, ",") \
					or not frac_part.is_valid_int():
				return raw
			body = int_part.replace(",", "") + "." + frac_part
	elif "," in body:
		if _thousands_groups(body, ","):
			body = body.replace(",", "")
		else:
			# Decimal comma: 1,5 (one comma, digits both sides).
			var parts := body.split(",")
			if parts.size() != 2 \
					or not parts[0].is_valid_int() \
					or not parts[1].is_valid_int():
				return raw
			body = parts[0] + "." + parts[1]
	var normalized := sign + body + exponent
	if not normalized.is_valid_float():
		return raw
	# Judge the range through the core parser, not
	# to_float(): 1e999 drew an engine "Exponent too high"
	# warning, and 1e-999 flushed to 0.0 — which the int
	# path below then pasted as a real 0 under a success
	# message. Out of double range stays raw, so the
	# core's refusal names what was pasted.
	var parsed := DatumTable._parse_float_text(normalized)
	if not bool(parsed.get("ok", false)):
		return raw
	if percent:
		var f := float(parsed.value) / 100.0
		if type == "float":
			return f
		if is_finite(f) and f == floor(f) \
				and absf(f) <= 9007199254740991.0:
			return int(f)
		return raw
	if type == "float":
		return normalized
	if normalized.is_valid_int():
		return normalized
	# 1.0 / 1e3 into int, only when exactly integral and
	# safely inside float's exact-integer range.
	var fv := float(parsed.value)
	if is_finite(fv) and fv == floor(fv) \
			and absf(fv) <= 9007199254740991.0:
		return str(int(fv))
	return raw

## "1,000,000" shape: first group 1-3 digits, every
## later group exactly 3, at least one separator.
static func _thousands_groups(s: String, sep: String) -> bool:
	var groups := s.split(sep)
	if groups.size() < 2:
		return false
	if groups[0].length() < 1 or groups[0].length() > 3 \
			or not groups[0].is_valid_int():
		return false
	for i in range(1, groups.size()):
		if groups[i].length() != 3 \
				or not groups[i].is_valid_int():
			return false
	return true

## Paste TSV rows: by name when the first record is a header —
## id + column names/display names (Copy TSV / a spreadsheet
## header row), or a header of column names/display names with
## no id at all (ids are generated) — else positionally
## (first cell is the id, the rest map to columns in order).
## Spreadsheet-quoted cells (tab/newline/quote inside) paste whole.
## Rows whose cells cannot be coerced are skipped and reported,
## never silently mangled; duplicate/empty ids are made unique and
## counted. The whole paste is one undo step.
static func paste_tsv_text(table: DatumTable, text: String,
		locked_refuse: Callable, snapshot: Callable,
		discard_snapshot: Callable, fresh_row_id: Callable,
		log_history: Callable, clear_view_filters: Callable,
		follow_row: Callable, queue_focus: Callable,
		break_sort: Callable = Callable(),
		shown_columns: Variant = null) -> Dictionary:
	if locked_refuse.call("pasting rows"):
		return {"pasted": 0, "skipped": 0, "renamed": 0,
			"message": "🔒 Workspace is locked — paste refused. Unlock to edit."}
	# A BOM (Excel/Sheets/Windows clipboard exports) is not
	# part of the first header/id cell.
	while text.begins_with("\uFEFF"):
		text = text.substr(1)
	# Records, not lines: Excel/Sheets quote a cell holding a
	# tab/newline, and splitting lines first shredded it into
	# extra rows. Each record keeps the clipboard line it
	# starts on, so skip reports still name the right line.
	var lines: Array = EditorText.parse_tsv_records(text)
	if lines.is_empty():
		return {"pasted": 0, "skipped": 0, "renamed": 0, "message": "⚠ Nothing to paste."}
	var col_names := table.column_names()
	# Column names are case-insensitive keys: a spreadsheet
	# header HP maps to hp. Display names map too (the
	# header a user reads in the grid / a spreadsheet they
	# titled with the alias), unless the alias is shared by
	# two columns — then it names neither. An exact code
	# name always wins over another column's alias.
	var col_lower := {}
	for cn0 in col_names:
		var lower0 := str(cn0).to_lower()
		col_lower[lower0] = str(cn0) \
			if not col_lower.has(lower0) else null
	var alias_lower := {}
	for c0 in table.columns:
		if not (c0 is Dictionary):
			continue
		var cn1 := DatumTable._name_text(c0.get("name", ""))
		var alias := EditorText.column_display_name(table, c0)
		if alias == "":
			continue
		var alias_key := alias.to_lower()
		alias_lower[alias_key] = cn1 \
			if not alias_lower.has(alias_key) else null
	# null = unknown: "" is a real column name (the
	# empty-name column Copy TSV writes as a blank header
	# cell), so it cannot double as the unknown sentinel —
	# own TSV refused to paste back over it.
	var header_col := func(h: Variant) -> Variant:
		var name := str(h).strip_edges().trim_prefix("\uFEFF") \
			.strip_edges()
		if col_names.has(name):
			return name
		var by_name: Variant = col_lower.get(name.to_lower())
		if by_name != null:
			return by_name
		return alias_lower.get(name.to_lower())
	var mapping: Array = []  # data-cell index -> column name
	var id_offset := 1  # 1: first cell is the id; 0: generated
	var first_cells: Array = (lines[0][0] as Array).duplicate()
	# A trailing tab (wider spreadsheet selection) is not a column.
	while first_cells.size() > 1 and str(first_cells[first_cells.size() - 1]).strip_edges() == "":
		first_cells.pop_back()
	var first_is_id := str(first_cells[0]).strip_edges() \
		.trim_prefix("\uFEFF").strip_edges().to_lower() == "id"
	var rest_known: Array = first_cells.slice(1).map(
		func(h): return header_col.call(h))
	var all_known: Array = first_cells.map(
		func(h): return header_col.call(h))
	# An id-only first record is a header too (Copy TSV from
	# a zero-column table, a spreadsheet id column): without
	# this the header pasted as a row named "id", like a CSV
	# "id" header never does. id + names this table lacks —
	# some or all of them — is a header for another table:
	# refuse by name instead of pasting the header itself
	# as a fake data row and shifting every value.
	if first_is_id and first_cells.size() > 1 \
			and rest_known.any(func(cn): return cn == null):
		var unknown: Array = []
		for hi in range(1, first_cells.size()):
			if rest_known[hi - 1] == null:
				unknown.append(EditorText._column_label(
					str(first_cells[hi]).strip_edges()))
		return {"pasted": 0, "skipped": 0, "renamed": 0,
			"message": "⚠ Paste refused — header names %d unknown %s: %s. Add %s first, or paste without the header row." \
				% [unknown.size(),
					EditorText.plural(unknown.size(),
						"column", "columns"),
					", ".join(unknown),
					"it" if unknown.size() == 1 else "them"]}
	var is_header := first_is_id \
		or all_known.all(func(cn): return cn != null)
	if is_header:
		# A header of known column names/display names with
		# no id column (a spreadsheet range copied without
		# ids, even a single column) maps by name and the
		# row ids are generated like blank ids.
		id_offset = 1 if first_is_id else 0
		mapping = rest_known if first_is_id else all_known
		var seen_header := {}
		for cn in mapping:
			if seen_header.has(cn):
				# Ambiguous: the second column silently overwrote the
				# first one's values in the row Dictionary.
				return {"pasted": 0, "skipped": 0, "renamed": 0,
					"message": "⚠ Paste refused — header lists column '%s' twice." % EditorText._column_label(str(cn), table)}
			seen_header[cn] = true
		lines.pop_front()
	else:
		# Positional paste maps onto what the user sees:
		# under a category filter the stored order put
		# the second pasted value into the hidden column
		# and the shown column after it took the default.
		# shown_columns null = no filter; [] = the filter
		# hides every column, so positional cells have no
		# shown column to land in and are refused below
		# (reading [] as no filter wrote them into the
		# hidden stored columns with no word said).
		var positional: Array = shown_columns \
			if shown_columns is Array else col_names
		for cn in positional: mapping.append(str(cn))
	if lines.is_empty():
		return {"pasted": 0, "skipped": 0, "renamed": 0, "message": "⚠ Clipboard held only a header row — nothing to paste."}
	var category_note := ""
	if shown_columns is Array and not col_names.is_empty():
		if is_header:
			var hidden_mapped: Array = mapping.filter(
				func(cn): return not shown_columns.has(str(cn)))
			if not hidden_mapped.is_empty():
				category_note = " %s hidden by the category filter — the pasted values are in the table (Esc shows %s)." % [
					EditorText._bounded_name_list(hidden_mapped),
					"it" if hidden_mapped.size() == 1 else "them"]
			elif shown_columns.is_empty():
				# Id-only header under a hides-every-column
				# filter: the row lands on defaults the user
				# cannot see; name the filter like the rest.
				category_note = " Category filter on: it hides every column — hidden columns took their defaults (Esc shows all columns)."
		elif not mapping.is_empty():
			category_note = " Category filter on: cells mapped onto the shown columns (%s); hidden columns took their defaults." % \
				EditorText._bounded_name_list(mapping)
		# mapping empty (filter hides every column): the note
		# is worded after the loop, once refused-vs-landed
		# is known.
	# Column types once (first definition wins, like
	# get_column): get_column() deep-copied the schema
	# Dictionary for every pasted cell.
	var col_types := {}
	for c in table.columns:
		if c is Dictionary:
			var cn0 := DatumTable._name_text(c.get("name", ""))
			if not col_types.has(cn0):
				col_types[cn0] = DatumTable._name_text(
					c.get("type", ""))
	# unique_rows duplicates the paste lands are rule breaks
	# cell_issue cannot see (cross-row); snapshot the groups
	# so only duplicates this paste creates are reported.
	var unique_before := table._unique_groups()
	# One taken-id set for the whole paste (ids are
	# case-insensitive keys), maintained as rows land.
	# Probing has_row/_case_variant_of per candidate and
	# rescanning _copy, _copy2, ... from the start for
	# every duplicate made a spreadsheet column of
	# identical ids quadratic (2,000 rows, ~22 s), and the
	# fresh-id callable rescanned the whole table per
	# blank id. Per-base suffix counters keep the minted
	# names identical without the rescans; a skipped row
	# rolls its counter back so its suffix is reused.
	var taken_lower := {}
	for r0 in table.rows:
		if r0 is Dictionary:
			taken_lower[DatumTable._name_text(
				r0.get("id", "")).to_lower()] = true
	var copy_next := {}  # base lower -> next suffix to try
	var fresh_next := -1  # next row_N for blank ids
	var pushed: bool = snapshot.call()
	var pasted := 0
	var renamed := 0
	var defaults_used := 0
	var pasted_ids: Array = []
	var skipped: Array = []
	var first_id := ""
	for entry in lines:
		var line_no := int(entry[1])
		var cells: Array = (entry[0] as Array).duplicate()
		while cells.size() - id_offset > mapping.size() \
				and str(cells[cells.size() - 1]).strip_edges() == "":
			cells.pop_back()  # trailing empty spreadsheet columns
		if cells.size() - id_offset > mapping.size():
			skipped.append("line %d: %d %s for %d %s" % [line_no,
				cells.size() - id_offset,
				EditorText.plural(cells.size() - id_offset, "cell", "cells"),
				mapping.size(),
				EditorText.plural(mapping.size(),
					"column", "columns")])
			continue
		var row_defaults := 0
		if cells.size() - id_offset < mapping.size():
			row_defaults += mapping.size() - (cells.size() - id_offset)
		var values := {}
		for ci in mini(cells.size() - id_offset, mapping.size()):
			var cn := str(mapping[ci])
			var raw := str(cells[ci + id_offset])
			# An empty spreadsheet cell means "no value": leave the
			# column default, except string columns where "" is the
			# value. (Empty int/bool/enum text would refuse or lie.)
			if raw == "" and str(col_types.get(cn, "")) != "string":
				row_defaults += 1
				continue
			values[cn] = _paste_number(raw,
				str(col_types.get(cn, "")))
		var rid := str(cells[0]).strip_edges() \
			if id_offset == 1 else ""
		var row_renamed := 0
		var minted_base := ""
		var minted_suffix := -1
		var minted_fresh := -1
		if rid.is_empty():
			row_renamed = 1
			if fresh_next >= 0:
				# Continue the row_N sequence locally
				# instead of rescanning the table for
				# the smallest free suffix per blank row.
				var n := fresh_next
				while taken_lower.has("row_" + str(n)):
					n += 1
				rid = "row_" + str(n)
				minted_fresh = n
				fresh_next = n + 1
			else:
				rid = str(fresh_row_id.call())
				if rid.begins_with("row_"):
					var tail := rid.substr(4)
					if tail.is_valid_int() \
							and int(tail) > 0 \
							and str(int(tail)) == tail:
						minted_fresh = int(tail)
						fresh_next = minted_fresh + 1
		# Ids are case-insensitive keys: pasting "sword"
		# beside "Sword" is a duplicate, made unique like
		# an exact one instead of landing as a variant.
		if taken_lower.has(rid.to_lower()):
			var base := rid
			minted_base = base.to_lower()
			var suffix := int(copy_next.get(minted_base, 1))
			while true:
				rid = base + "_copy" if suffix == 1 \
					else base + "_copy" + str(suffix)
				if not taken_lower.has(rid.to_lower()):
					break
				suffix += 1
			minted_suffix = suffix
			copy_next[minted_base] = suffix + 1
			row_renamed = 1
		var err := table.add_row(rid, values)
		if err != "":
			if minted_suffix >= 0:
				copy_next[minted_base] = minted_suffix
			if minted_fresh >= 0:
				fresh_next = minted_fresh
			skipped.append("line %d (%s): %s" % [line_no, rid, err])
			continue
		taken_lower[rid.to_lower()] = true
		defaults_used += row_defaults
		renamed += row_renamed
		if first_id == "": first_id = rid
		pasted_ids.append(rid)
		pasted += 1
	if category_note == "" and shown_columns is Array \
			and shown_columns.is_empty() and not is_header \
			and not col_names.is_empty():
		category_note = " Category filter on: it hides every column — hidden columns took their defaults (Esc shows all columns)." \
			if pasted > 0 else \
			" Category filter on: it hides every column, so positional cells have no shown column to land in (Esc shows all columns, then paste again)."
	if pasted == 0:
		if pushed: discard_snapshot.call()
		return {"pasted": 0, "skipped": skipped.size(), "renamed": renamed, "message": "⚠ Paste refused — %s%s" % ["; ".join(skipped.slice(0, 3)), category_note]}
	# add_row stores constraint violations as drafts (min/max/pattern/
	# ref...); a paste that lands below-min values must say so, like
	# CSV import does, instead of reporting plain success.
	var invalid: Array = []
	# Only columns that can report on a coerced/default
	# cell (validate()'s gate plus required-empty), one
	# shared ctx so a pattern compiles / a ref table loads
	# once per paste instead of once per row, and the raw
	# row instead of get_row()'s deep copy per pasted row.
	var check_cols: Array = []
	for c in table.columns:
		if c is Dictionary and (DatumTable._cell_issue_needed(c)
				or DatumTable._flag(c, "required")):
			check_cols.append(c)
	var issue_ctx := {}
	for rid in pasted_ids:
		if check_cols.is_empty(): break
		var raw_row := table._lookup_row(str(rid))
		for c in check_cols:
			var cn := DatumTable._name_text(c.get("name", ""))
			var issue := DatumTable.cell_issue(c,
				DatumTable._cell_view(raw_row, c), issue_ctx)
			if issue != "":
				invalid.append("%s.%s: %s" % [rid, cn, issue])
	var pasted_set := {}
	for rid in pasted_ids: pasted_set[str(rid)] = true
	for entry in table._unique_new_dup_issues(unique_before):
		var pos := int(entry[0])
		if pos >= 0 and pos < table.rows.size() \
				and table.rows[pos] is Dictionary \
				and pasted_set.has(DatumTable._name_text(
					(table.rows[pos] as Dictionary).get("id", ""))):
			invalid.append(str(entry[1]))
	# Appended rows break any stored sort order; the header
	# arrow must not keep claiming it (before the refresh
	# that redraws the header).
	if break_sort.is_valid(): break_sort.call()
	log_history.call("paste rows", "%d %s" % [pasted,
		EditorText.plural(pasted, "row", "rows")])
	var cleared_search: bool = clear_view_filters.call()
	follow_row.call(first_id)
	queue_focus.call(first_id, 0)
	var msg := "Pasted %d %s (one Undo removes %s)." % [pasted,
		EditorText.plural(pasted, "row", "rows"),
		"it" if pasted == 1 else "them all"]
	if renamed > 0:
		msg += " %d %s made unique." % [renamed,
			EditorText.plural(renamed, "id", "ids")]
	if defaults_used > 0:
		msg += " %d empty %s took the column default." % [
			defaults_used,
			EditorText.plural(defaults_used, "cell", "cells")]
	if not invalid.is_empty():
		msg += " ⚠ %d pasted %s %s column rules: %s%s" % [
			invalid.size(),
			EditorText.plural(invalid.size(), "cell", "cells"),
			"breaks" if invalid.size() == 1 else "break",
			"; ".join(invalid.slice(0, 3)),
			" …" if invalid.size() > 3 else ""]
	if not skipped.is_empty():
		msg += " Skipped %d: %s%s" % [skipped.size(), "; ".join(skipped.slice(0, 3)),
			" …" if skipped.size() > 3 else ""]
	msg += category_note
	if cleared_search: msg += " Search/filter cleared so the new rows are visible."
	return {"pasted": pasted, "skipped": skipped.size(), "renamed": renamed,
		"invalid": invalid.size(), "message": msg}

# --- Find & replace (string cells) ---

static func _build_replace_dialog(host: Control,
		dialog_help: Callable, sync_replace_count: Callable,
		apply_replace_dialog: Callable,
		restore_lost_focus: Callable) -> Array:
	var replace_dialog := AcceptDialog.new(); replace_dialog.title = "Find & Replace"
	replace_dialog.ok_button_text = "Replace All"
	replace_dialog.add_cancel_button("Close")  # AcceptDialog has no cancel_button_text
	replace_dialog.dialog_hide_on_ok = false
	var v := VBoxContainer.new(); replace_dialog.add_child(v)
	# Labeled rows, not placeholder-only: once both boxes hold text
	# (the dialog keeps them between opens) nothing said which was
	# find and which was replace — swapping them rewrites the table.
	var find_row := HBoxContainer.new(); v.add_child(find_row)
	var find_label := Label.new(); find_label.text = "Find:"
	find_label.custom_minimum_size.x = EditorTheme._scaled(84); find_row.add_child(find_label)
	var replace_find := LineEdit.new(); replace_find.placeholder_text = "text to find"
	replace_find.tooltip_text = "Text to find in string/enum cells and string/enum list elements (Enter moves to Replace with)"
	replace_find.clear_button_enabled = true
	replace_find.custom_minimum_size.x = EditorTheme._scaled(320)
	replace_find.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	find_row.add_child(replace_find)
	var with_row := HBoxContainer.new(); v.add_child(with_row)
	var with_label := Label.new(); with_label.text = "Replace with:"
	with_label.custom_minimum_size.x = EditorTheme._scaled(84); with_row.add_child(with_label)
	var replace_with := LineEdit.new(); replace_with.placeholder_text = "replacement text"
	replace_with.tooltip_text = "Replacement text (Enter replaces all matches)"
	replace_with.clear_button_enabled = true
	replace_with.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	with_row.add_child(replace_with)
	var replace_case := CheckBox.new(); replace_case.text = "Match case"
	replace_case.tooltip_text = "On: 'Sword' does not match 'sword'. Off: case is ignored."
	v.add_child(replace_case)
	dialog_help.call(replace_dialog,
		"String/enum cells and list elements. Row ids and numbers untouched.")
	var replace_count_label := Label.new(); v.add_child(replace_count_label)
	# Debounce like search: the match count is a full table scan,
	# and recounting on every keystroke lagged typing on big
	# tables (~0.24s/keystroke at 10k rows). Apply/open recount
	# immediately, so the label is never the authority.
	var replace_timer := Timer.new(); replace_timer.one_shot = true
	replace_timer.wait_time = 0.15
	replace_timer.timeout.connect(sync_replace_count)
	host.add_child(replace_timer)
	replace_find.text_changed.connect(func(_t):
		# Empty find turns Replace All off immediately, not after
		# the debounce; a non-empty find recounts on the timer.
		if replace_find.text.is_empty():
			if replace_timer: replace_timer.stop()
			sync_replace_count.call()
		else:
			replace_timer.start())
	replace_case.toggled.connect(func(_on): replace_timer.start())
	# The replacement text decides whether Replace All is
	# a real edit at all (find == replacement is a no-op),
	# so editing it recounts like editing the find text.
	replace_with.text_changed.connect(
		func(_t): replace_timer.start())
	replace_dialog.confirmed.connect(apply_replace_dialog)
	# Enter in Find moves to Replace with (the dialog keeps
	# both texts between opens, so Enter-as-Replace-All here
	# rewrote the table with last session's replacement
	# before the user had even seen it). Enter in Replace
	# with is Replace All, same as the button.
	replace_find.text_submitted.connect(func(_t):
		replace_with.grab_focus()
		replace_with.select_all())
	replace_with.text_submitted.connect(func(_t): apply_replace_dialog.call())
	replace_dialog.visibility_changed.connect(func():
		if not replace_dialog.visible:
			if replace_timer: replace_timer.stop()
			restore_lost_focus.call())
	host.add_child(replace_dialog)
	return [replace_dialog, replace_find, replace_with,
		replace_case, replace_count_label, replace_timer]

static func _apply_replace_dialog(table: DatumTable,
		replace_dialog: AcceptDialog, replace_find: LineEdit,
		replace_with: LineEdit, replace_case: CheckBox,
		replace_count_label: Label, replace_timer: Timer,
		say: Callable, refresh_grid: Callable,
		locked_refuse: Callable, snapshot: Callable,
		discard_snapshot: Callable,
		log_history: Callable,
		on_replaced: Callable = Callable()) -> void:
	if replace_timer: replace_timer.stop()
	var res := find_replace(table, replace_find.text,
		replace_with.text, replace_case.button_pressed, true,
		locked_refuse, snapshot, discard_snapshot, log_history,
		on_replaced)
	say.call(str(res.message)); refresh_grid.call()
	# The result only landed in the status bar, behind this modal
	# dialog: the visible count just dropped to 0 with no word on
	# whether anything was replaced or refused. Say it here too.
	if replace_find.text.is_empty() \
			or replace_find.text == replace_with.text:
		replace_count_label.text = str(res.message)
		var ok0 := replace_dialog.get_ok_button()
		ok0.disabled = true
		ok0.tooltip_text = str(res.message)
	else:
		var left := find_replace(table, replace_find.text,
			replace_with.text, replace_case.button_pressed, false,
			locked_refuse, snapshot, discard_snapshot,
			log_history)
		replace_count_label.text = "%s\n%d %s in %d %s %s." % [
			str(res.message), int(left.matches),
			EditorText.plural(int(left.matches),
				"match", "matches"),
			int(left.cells),
			EditorText.plural(int(left.cells), "cell", "cells"),
			"remains" if int(left.matches) == 1 else "remain"]
		# The matches just left: Replace All must not stay live
		# over a count of zero (the label above keeps the result),
		# nor over matches validation refuses every time.
		var ok := replace_dialog.get_ok_button()
		var left_refused: bool = int(left.cells) > 0 \
			and int(left.get("refused", 0)) >= int(left.cells)
		ok.disabled = int(left.matches) == 0 or left_refused
		ok.tooltip_text = "Nothing left to replace — every match was replaced" \
			if int(left.matches) == 0 else \
			"Every remaining match would be refused by validation" \
			if left_refused else \
			"Replace the remaining %d %s (one Undo reverts)" % [
				int(left.matches),
				EditorText.plural(int(left.matches),
					"match", "matches")]

static func _open_replace_dialog(replace_dialog: AcceptDialog,
		replace_find: LineEdit, replace_timer: Timer,
		locked_refuse: Callable, commit_focused: Callable,
		sync_replace_count: Callable) -> void:
	if locked_refuse.call("find & replace"): return
	# False = the typed cell was refused; acting now would use the old value
	# and bury the refusal.
	if commit_focused.call() == false:
		return
	if replace_timer: replace_timer.stop()
	sync_replace_count.call()
	replace_dialog.reset_size()  # refit on open: retained size left dead space
	replace_dialog.popup_centered()
	replace_find.grab_focus.call_deferred()
	replace_find.select_all.call_deferred()

static func _sync_replace_count(table: DatumTable,
		replace_dialog: AcceptDialog, replace_find: LineEdit,
		replace_with: LineEdit, replace_case: CheckBox,
		replace_count_label: Label, locked_refuse: Callable,
		snapshot: Callable, discard_snapshot: Callable,
		log_history: Callable) -> void:
	if not replace_count_label: return
	var ok := replace_dialog.get_ok_button() \
		if replace_dialog else null
	if replace_find.text.is_empty():
		# A blank count line + a live Replace All read as
		# broken; name the empty state and turn the button off.
		replace_count_label.text = \
			"Type something to find — Replace All turns on when it matches."
		if ok:
			ok.disabled = true
			ok.tooltip_text = "Type something to find first"
		return
	if replace_find.text == replace_with.text:
		# Replace All stayed live over an identical
		# replacement and reported "Replaced 0 matches
		# (one Undo reverts)" — a success that changed
		# nothing. Name it and turn the button off, like
		# the empty-find state above.
		replace_count_label.text = \
			"\"%s\" already reads that way — type a different replacement." \
				% replace_find.text
		if ok:
			ok.disabled = true
			ok.tooltip_text = \
				"The replacement is the same as the find text"
		return
	var res := find_replace(table, replace_find.text,
		replace_with.text, replace_case.button_pressed, false,
		locked_refuse, snapshot, discard_snapshot, log_history)
	replace_count_label.text = "%d %s in %d %s.%s%s" % [
		int(res.matches),
		EditorText.plural(int(res.matches), "match", "matches"),
		int(res.cells),
		EditorText.plural(int(res.cells), "cell", "cells"),
		" %d %s would be refused by validation (e.g. not an enum option) and left unchanged." % [
			int(res.refused),
			EditorText.plural(int(res.refused), "cell", "cells")]
		if int(res.get("refused", 0)) > 0 else "",
		" %d corrupt %s not searched." % [int(res.corrupt_rows),
			EditorText.plural(int(res.corrupt_rows),
				"row", "rows")]
		if int(res.get("corrupt_rows", 0)) > 0 else ""]
	if ok:
		var all_refused: bool = int(res.cells) > 0 \
			and int(res.get("refused", 0)) >= int(res.cells)
		ok.disabled = int(res.matches) == 0 or all_refused
		ok.tooltip_text = \
			"No matches for \"%s\" — nothing to replace" % replace_find.text \
			if int(res.matches) == 0 else \
			"Every match would be refused by validation — nothing to replace" \
			if all_refused else \
			"Replace all %d %s in %d %s (one Undo reverts)" % \
				[int(res.matches),
					EditorText.plural(int(res.matches),
						"match", "matches"),
					int(res.cells),
					EditorText.plural(int(res.cells),
						"cell", "cells")]

## Count (apply=false) or perform (apply=true) a text replacement.
## The work is the core's (DatumTable.find_replace_cells: string/enum
## cells + string/enum array elements, set_cell-validated per cell);
## the editor only adds the one-undo snapshot around an apply.
static func find_replace(table: DatumTable, find: String,
		replacement: String, match_case: bool, apply: bool,
		locked_refuse: Callable, snapshot: Callable,
		discard_snapshot: Callable,
		log_history: Callable,
		on_replaced: Callable = Callable()) -> Dictionary:
	if find.is_empty():
		return {"matches": 0, "cells": 0, "refused": 0, "message": "Type something to find first."}
	if not apply:
		var dry := table.find_replace_cells(find, replacement, match_case, false)
		# The core dry run already knows which cells validation
		# would refuse (enum fire->water); dropping that count
		# promised a replacement Apply then silently skipped.
		return {"matches": int(dry.matches), "cells": int(dry.cells),
			"refused": int(dry.get("refused", 0)),
			"corrupt_rows": int(dry.get("corrupt_rows", 0)),
			"message": ""}
	if locked_refuse.call("find & replace"):
		return {"matches": 0, "cells": 0, "refused": 0,
			"message": "🔒 Workspace is locked — replace refused. Unlock to edit."}
	var dry2 := table.find_replace_cells(find, replacement, match_case, false)
	if int(dry2.matches) == 0:
		var none_msg := "No matches for \"%s\" — nothing changed." % find
		if int(dry2.get("corrupt_rows", 0)) > 0:
			none_msg += " %d corrupt %s %s not searched (Validate lists them)." % [
				int(dry2.corrupt_rows),
				EditorText.plural(int(dry2.corrupt_rows),
					"row", "rows"),
				"was" if int(dry2.corrupt_rows) == 1 else "were"]
		return {"matches": 0, "cells": 0, "refused": 0,
			"corrupt_rows": int(dry2.get("corrupt_rows", 0)),
			"message": none_msg}
	if find == replacement:
		# Enter in the replacement box reaches apply even
		# with Replace All greyed out; an identical
		# replacement must not snapshot, log or report a
		# replacement that never happened.
		return {"matches": int(dry2.matches), "replaced": 0,
			"cells": int(dry2.cells),
			"refused": int(dry2.get("refused", 0)),
			"corrupt_rows": int(dry2.get("corrupt_rows", 0)),
			"message": "Nothing changed — \"%s\" already reads that way. Type a different replacement." % find}
	var pushed: bool = snapshot.call()
	var res := table.find_replace_cells(find, replacement, match_case, true)
	if int(res.changed_cells) == 0 and pushed:
		discard_snapshot.call()
	if int(res.changed_cells) > 0 and on_replaced.is_valid():
		on_replaced.call()
	# Matches inside refused cells were not replaced; counting them
	# here overstated the edit ("Replaced 2" when 1 landed).
	# All-refused changed nothing: no history entry and no
	# "(one Undo reverts)" claim for an edit that never landed
	# (the snapshot above was already discarded).
	if int(res.changed_cells) > 0:
		log_history.call("find & replace", "%d %s in %d %s" % [
			int(res.replaced),
			EditorText.plural(int(res.replaced), "match", "matches"),
			int(res.changed_cells),
			EditorText.plural(int(res.changed_cells),
				"cell", "cells")])
	var msg := "Replaced %d %s in %d %s%s." % [
		int(res.replaced),
		EditorText.plural(int(res.replaced), "match", "matches"),
		int(res.changed_cells),
		EditorText.plural(int(res.changed_cells),
			"cell", "cells"),
		" (one Undo reverts)" if int(res.changed_cells) > 0 else ""]
	if int(res.refused) > 0:
		msg += " %d %s refused by validation (e.g. not an enum option) and left unchanged." % [
			int(res.refused),
			EditorText.plural(int(res.refused), "cell", "cells")]
	if int(res.get("corrupt_rows", 0)) > 0:
		msg += " ⚠ %d corrupt %s %s not searched (Validate lists them)." % [
			int(res.corrupt_rows),
			EditorText.plural(int(res.corrupt_rows),
				"row", "rows"),
			"was" if int(res.corrupt_rows) == 1 else "were"]
	return {"matches": int(res.matches), "replaced": int(res.replaced),
		"cells": int(res.cells), "refused": int(res.refused),
		"corrupt_rows": int(res.get("corrupt_rows", 0)), "message": msg}
