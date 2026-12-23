@tool
class_name DatumXlsx
extends RefCounted
## XLSX (Excel) import/export for DatumTable, pure GDScript:
## ZIPPacker/ZIPReader + hand-built/parsed SpreadsheetML, no
## external dependency. Export writes typed cells (numbers stay
## numbers, bools stay bools; every other type rides as the same
## text CSV uses, so array/struct/curve/color/vector/ref cells
## read back through DatumTable.coerce exactly like CSV), a header
## row of "name:type" like CSV, and — unless disabled — a hidden
## "_datum_schema" sheet carrying the full schema JSON
## (constraints, defaults, ref_table, editor_meta) in the same
## encoding as the CSV schema line / to_json. Re-importing an
## unedited export reproduces the table; editing the header so
## it no longer matches the schema sheet makes the header win
## and names the loss, like CSV.
##
## Import also reads basic Excel-made files: shared strings,
## inline strings, rich-text runs, formula cells (cached value),
## error cells (named, imported empty), merged cells (top-left
## value only), date/time number formats (converted to ISO
## text), percent formats (kept as the stored fraction), the
## 1904 date system, sparse/styled-empty cells, and extra
## sheets (first visible data sheet unless options.sheet picks
## one). A header without "id" synthesizes row_1, row_2, …;
## headers without ":type" get their type inferred from the
## cells (bool / int / float / string) and the inference is
## reported in the result's "inferred" dictionary; header names
## that are not valid identifiers are sanitized and named,
## with the original label kept as the column's display_name
## (like CSV/JSON import).
##
## Limits, honestly: no charts/images/pivot tables/macros are
## read or written; conditional formatting, drawings/images,
## external links, defined names, controls/OLE objects, sheet
## protection, data validations, hyperlink targets and cell
## comments are named in issues instead of silently dropped,
## and an Excel Table's totals row is excluded (named)
## instead of importing as a data row (hidden
## rows/columns import too, also named); a formula with no cached value
## imports empty (named); Excel numbers are doubles, so ints
## past 2^53 export as exact text (named) instead of rounding;
## cell text past Excel's 32767-character limit is truncated
## (named); -0.0 and non-finite floats export as text so they
## survive. Import caps: 1048576 rows, 16384 columns,
## 5000000 cells, 256 MB of decompressed parts.
##
## The import calls also read an OpenDocument spreadsheet
## (.ods, LibreOffice's default) by content through the same
## grid pipeline; old binary .xls/.xlsb workbooks are refused
## by name. Export stays .xlsx.
##
## var res := DatumXlsx.export_table(table, "user://weapons.xlsx")
## var back := DatumXlsx.import_file("user://weapons.xlsx")
## if back.ok: use back.table
## Results mirror from_csv/from_json: {ok, error, issues, …};
## ok means no issues at all, error means nothing was produced.

const SCHEMA_SHEET := "_datum_schema"
const SCHEMA_MAGIC := "#datum-schema:v1"
const MAX_ROWS := 1048576
const MAX_COLS := 16384
const MAX_CELLS := 5000000
const MAX_PART_BYTES := 268435456
const MAX_CELL_CHARS := 32767
## Import column cap: building a table is quadratic in the
## column count (add_column duplicate scan + validate), so a
## 2-cell sheet with a stray header at XFD1 (16384 columns)
## hung import for minutes inventing 16383 empty columns.
## Past this many data columns import refuses by name.
const MAX_IMPORT_COLUMNS := 1024
## Zip entry cap: a workbook package holds tens of parts;
## a crafted package with 100k entries made the reader loop
## (and the duplicate-part set) pay for every one before any
## size cap could refuse. Past this, import refuses by name.
const MAX_ZIP_ENTRIES := 4096
const _SCHEMA_CHUNK := 20000
const _MAX_ISSUES := 200
const _EXACT_INT := 9007199254740991

# ---------------------------------------------------------------- export

## "" when every option key is known, else a refusal naming
## the unknown keys and the legal ones (to_translations'
## rule: a misspelled option must never silently half-apply).
static func _unknown_options(options: Dictionary,
		allowed: Array) -> String:
	var unknown: Array = []
	for key in options:
		if str(key) not in allowed:
			unknown.append(str(key))
	if unknown.is_empty():
		return ""
	return "Unknown %s %s (use %s)" \
		% [DatumText.plural(unknown.size(), "option", "options"),
			_bounded_name_list(unknown), ", ".join(allowed)]

## A bounded ", "-joined name list for issue/error text:
## the first few names, each bounded, plus a count of the
## rest. Joining every sheet/option name made one crafted
## workbook produce a 50 KB issue string (3000 sheets).
static func _bounded_name_list(names: Array) -> String:
	var shown: Array = []
	for i in mini(names.size(), 8):
		shown.append("'%s'" % DatumText._bounded_text(str(names[i])))
	var out := ", ".join(shown)
	if names.size() > 8:
		out += ", …and %d more" % (names.size() - 8)
	return out

## Export to a file path (res:// in the editor, user:// or an absolute path
## at runtime). options: include_schema (bool, default true), sheet_name
## (String, default the table name), columns (Array of column names or null
## for all, like to_csv's p_columns; [] exports ids only). An unknown option
## key is refused by name (a typo like "include_schem" would otherwise
## export with the schema anyway, ok=true). {ok, error, issues, path, bytes,
## rows, columns, sheet}
static func export_table(table: Variant, path: String,
		options: Dictionary = {}) -> Dictionary:
	path = DatumText._clean_path(path)  # pasted-path spelling
	if path.is_empty():
		return {"ok": false, "error": "export_table needs a path",
			"issues": [], "path": path, "bytes": PackedByteArray(),
			"rows": 0, "columns": 0, "sheet": ""}
	# A workbook written over a .tres table or a .gd script
	# destroys that file under ok=true; every sibling writer
	# refuses a mismatched extension (save_binary, codegen,
	# the extension exporter), and the editor appends .xlsx
	# before it gets here.
	if not path.to_lower().ends_with(".xlsx"):
		return {"ok": false,
			"error": "export_table path must end in .xlsx: " + path,
			"issues": [], "path": path, "bytes": PackedByteArray(),
			"rows": 0, "columns": 0, "sheet": ""}
	# Absolute/user:// paths are the documented runtime
	# doors; climbing above res:// is not (the runtime
	# layer refuses that spelling, this door wrote through
	# it under ok=true).
	if DatumText._escapes_project(path):
		return {"ok": false,
			"error": "export_table path escapes the project: " + path,
			"issues": [], "path": path, "bytes": PackedByteArray(),
			"rows": 0, "columns": 0, "sheet": ""}
	var write_issue := DatumIO._write_path_issue(path)
	if write_issue != "":
		return {"ok": false,
			"error": "export_table " + write_issue,
			"issues": [], "path": path, "bytes": PackedByteArray(),
			"rows": 0, "columns": 0, "sheet": ""}
	var built := export_bytes(table, options)
	if str(built.error) != "":
		built["path"] = path
		return built
	var err := _write_bytes_atomic(path, built.bytes)
	if err != OK:
		return {"ok": false, "error": "Could not write %s (%s)"
			% [path, error_string(err)], "issues": built.issues,
			"path": path, "bytes": PackedByteArray(),
			"rows": built.rows, "columns": built.columns,
			"sheet": built.sheet}
	built["path"] = path
	built["bytes"] = PackedByteArray()  # the file is the product
	return built

## The .xlsx file as bytes, for callers that store it themselves.
## {ok, error, issues, bytes, rows, columns, sheet}
static func export_bytes(table: Variant,
		options: Dictionary = {}) -> Dictionary:
	var fail := {"ok": false, "error": "", "issues": [],
		"bytes": PackedByteArray(), "rows": 0, "columns": 0,
		"sheet": ""}
	var unknown := _unknown_options(options,
		["include_schema", "sheet_name", "columns"])
	if unknown != "":
		fail.error = unknown
		return fail
	if not (table is DatumTable):
		fail.error = "export needs a DatumTable, got %s" \
			% type_string(typeof(table))
		return fail
	var t: DatumTable = table
	var issues: Array = []
	# Corrupt option types refuse by name: bool() has no
	# String/Array constructor, so include_schema="false" / []
	# script-errored and aborted the export into {}.
	var include_schema_v: Variant = options.get("include_schema", true)
	if not (include_schema_v is bool):
		fail.error = "options.include_schema must be a bool, got %s" \
			% type_string(typeof(include_schema_v))
		return fail
	var include_schema: bool = include_schema_v
	if options.has("sheet_name") \
			and not (options["sheet_name"] is String
				or options["sheet_name"] is StringName):
		fail.error = "options.sheet_name must be a String, got %s" \
			% type_string(typeof(options["sheet_name"]))
		return fail
	# Column selection, validated the same way to_csv
	# validates it. Calling to_json_report for the selection
	# would simulate every cell twice and build the full JSON
	# text (~half of a 10k-row export), and its issue summary
	# in "error" would make any draft/duplicate/unknown-key
	# table fail export entirely instead of exporting with the
	# loss named in issues below.
	var p_columns = options.get("columns", null)
	# Excel's grid is 16384 columns x 1048576 rows including
	# the id column and header row; past that the workbook is
	# invalid, so refuse by name instead of writing one Excel
	# must repair (import already caps at the same grid).
	# Checked before to_json_report, whose per-cell simulation
	# is exactly the work an over-grid table must not trigger.
	var wanted_cols := t.columns.size() if p_columns == null \
		else (p_columns as Array).size() if p_columns is Array else 0
	if wanted_cols + 1 > MAX_COLS:
		fail.error = "Export has %d columns plus id, past Excel's %d-column grid; export fewer columns" \
			% [wanted_cols, MAX_COLS]
		return fail
	if t.rows.size() + 1 > MAX_ROWS:
		var data_rows := 0
		for r in t.rows:
			if r is Dictionary:
				data_rows += 1
		if data_rows + 1 > MAX_ROWS:
			fail.error = "Export has %d rows plus header, past Excel's %d-row grid; split the table" \
				% [data_rows, MAX_ROWS]
			return fail
	var sel := t._export_selection(p_columns)
	if not sel.ok:
		fail.error = str(sel.error)
		return fail
	var sel_names: Array = sel.names
	# Live columns by selection index: get_column deep-
	# copied every selected column (options/fields/default)
	# and rescanned the schema per name — quadratic on a
	# wide table. Export only reads the schema.
	var sel_cols: Array = []
	for idx in sel.indices:
		if t.columns[int(idx)] is Dictionary:
			sel_cols.append(t.columns[int(idx)])
	var sheet := _sheet_name(str(options.get("sheet_name",
		t.table_name)), issues)
	# Excel sheet names are case-insensitive: "_DATUM_SCHEMA"
	# beside the hidden "_datum_schema" is a duplicate-name
	# workbook Excel must repair, and it exported ok=true.
	if DatumText._identity_key(sheet) == SCHEMA_SHEET:
		sheet += "_data"
		issues.append("Sheet name '%s' is reserved for the schema; "
			% SCHEMA_SHEET + "data sheet named '%s'" % sheet)
	# Defaults once per column (missing cell reads as the coerced
	# column default, like get_row).
	var defaults: Array = []
	var sel_col_names: Array = []
	var sel_col_types: Array = []
	var sel_plans: Array = []
	var sel_name_set := {}
	for col in sel_cols:
		defaults.append(_column_default(col))
		sel_col_names.append(str(col.get("name", "")))
		sel_col_types.append(str(col.get("type", "string")))
		sel_plans.append(DatumTable._exact_plan(col))
		sel_name_set[str(col.get("name", ""))] = true
	issues.append_array(_export_schema_issues(t, sel_cols,
		sel.indices.size() - sel_cols.size(), include_schema))
	var counters := {"big_int": 0, "nonfinite": 0, "truncated": 0,
		"bad_chars": 0, "skipped_rows": 0, "unknown_keys": 0,
		"junk_values": 0, "missing_cells": 0, "draft_loss": 0,
		"empty_ids": 0, "trimmed_ids": 0, "nonstring_ids": 0}
	var header: Array = ["id"]
	for col in sel_cols:
		header.append(str(col.get("name", "")) + ":"
			+ DatumTable.type_spec(col))
	var rows_xml := PackedStringArray()
	rows_xml.append(_row_xml(1, header, sel_cols, true, counters))
	var exported := 0
	var seen_ids := {}
	var dup_box := [0]
	for r in t.rows:
		if not (r is Dictionary):
			counters.skipped_rows += 1
			continue
		var rid := str(r.get("id", "")) \
			if (r.get("id") is String or r.get("id") is StringName) \
			else DatumTable.value_to_text(r.get("id"))
		if r.has("id") and not (r["id"] is String
				or r["id"] is StringName):
			counters.nonstring_ids += 1
		if rid.strip_edges().is_empty():
			counters.empty_ids += 1
		elif rid != rid.strip_edges():
			counters.trimmed_ids += 1
		if seen_ids.has(DatumText._identity_key(rid)) \
				and _issue_slot(issues, dup_box):
			var first_id := str(seen_ids[DatumText._identity_key(rid)])
			issues.append(
				"Duplicate row id '%s' exported as-is; "
				% DatumText._bounded_text(rid)
				+ "re-import keeps the first"
				if first_id == rid else
				"Row id '%s' differs only by case or unicode composition from '%s' "
				% [DatumText._bounded_text(rid),
					DatumText._bounded_text(first_id)]
				+ "exported as-is; re-import keeps the first")
		if not seen_ids.has(DatumText._identity_key(rid)):
			seen_ids[DatumText._identity_key(rid)] = rid
		var vals = r.get("values", {})
		if not (vals is Dictionary):
			# A non-object values ("junk") exported as all
			# defaults with ok=true; name the loss like
			# unknown keys below.
			counters.junk_values += 1
		if vals is Dictionary and p_columns == null:
			# Set lookup, not `in sel_names`: the linear scan
			# per stored key made export quadratic in the
			# column count on wide tables.
			for k in vals.keys():
				if not sel_name_set.has(str(k)):
					counters.unknown_keys += 1
		var cells: Array = [rid]
		for i in sel_cols.size():
			var cname: String = sel_col_names[i]
			var v = defaults[i]
			if vals is Dictionary and vals.has(cname):
				v = vals[cname]
				# A draft cell whose exported form re-imports
				# as a different value (12.0 in an int column,
				# "abc" likewise) exported ok=true; exact
				# cells skip the simulation, like import.
				var plan: Array = sel_plans[i]
				var kind := int(plan[0])
				var exact := kind == 3 and v is int \
					or DatumTable._exact_kind_value(v, kind,
						plan[1], plan[2])
				if not exact:
					var col: Dictionary = sel_cols[i]
					var orig := DatumTable.coerce(v, col)
					if not orig.ok:
						counters.draft_loss += 1
					else:
						# Simulate the exported text exactly:
						# clean drafts export canonical text
						# (5.0 in an int column -> "5"), as
						# CSV does, not their raw spelling.
						var text := DatumTable._csv_cell_text_raw(v, col, plan)
						var back := DatumTable.coerce(
							_prepare_value(text, col), col)
						if not back.ok or not DatumTable._values_equal(
								back.value, orig.value):
							counters.draft_loss += 1
			elif vals is Dictionary:
				counters.missing_cells += 1
			cells.append(v)
		exported += 1
		rows_xml.append(_row_xml(exported + 1, cells, sel_cols,
			false, counters, sel_col_types, sel_plans))
	if int(dup_box[0]) > 0:
		issues.append("%d more duplicate row %s exported "
			% [int(dup_box[0]), DatumText.plural(int(dup_box[0]), "id", "ids")]
			+ "as-is; not listed individually")
	if counters.skipped_rows > 0:
		issues.append("%d non-object %s skipped on export"
			% [counters.skipped_rows, DatumText.plural(counters.skipped_rows, "row", "rows")])
	if counters.junk_values > 0:
		issues.append("%d %s held a non-object values; "
			% [counters.junk_values, DatumText.plural(counters.junk_values, "row", "rows")]
			+ "exported with column defaults")
	if counters.empty_ids > 0:
		issues.append("%d %s with an empty id exported as-is; "
			% [counters.empty_ids, DatumText.plural(counters.empty_ids, "row", "rows")] + "re-import skips them")
	if counters.trimmed_ids > 0:
		issues.append("%d row %s with surrounding whitespace "
			% [counters.trimmed_ids, DatumText.plural(counters.trimmed_ids, "id", "ids")]
			+ "exported as-is; re-import trims them")
	if counters.nonstring_ids > 0:
		issues.append("%d non-string row %s exported as text"
			% [counters.nonstring_ids, DatumText.plural(counters.nonstring_ids, "id", "ids")])
	if counters.missing_cells > 0:
		issues.append("%d missing %s exported as the column "
			% [counters.missing_cells, DatumText.plural(counters.missing_cells, "cell", "cells")] + "default")
	if counters.draft_loss > 0:
		issues.append("%d draft %s %s in a form that "
			% [counters.draft_loss, DatumText.plural(counters.draft_loss, "cell", "cells"), DatumText.plural(counters.draft_loss, "exports", "export")]
			+ "does not read back as the same value")
	if counters.unknown_keys > 0:
		issues.append("%d stored %s under unknown columns "
			% [counters.unknown_keys, DatumText.plural(counters.unknown_keys, "value", "values")] + "are not exported")
	if counters.big_int > 0:
		issues.append("%d int %s past 2^53 exported as exact "
			% [counters.big_int, DatumText.plural(counters.big_int, "cell", "cells")]
			+ "text (Excel numbers would round them)")
	if counters.nonfinite > 0:
		issues.append("%d non-finite/-0.0 float %s exported "
			% [counters.nonfinite, DatumText.plural(counters.nonfinite, "cell", "cells")] + "as text so they survive")
	if counters.truncated > 0:
		issues.append("%d %s truncated to Excel's %d-character "
			% [counters.truncated, DatumText.plural(counters.truncated, "cell", "cells"), MAX_CELL_CHARS] + "limit")
	if counters.bad_chars > 0:
		issues.append("Control characters XML cannot carry were "
			+ "removed from %d %s" % [counters.bad_chars, DatumText.plural(counters.bad_chars, "cell", "cells")])
	if not include_schema:
		issues.append("Exported without the schema sheet: "
			+ "constraints, defaults and editor_meta do not "
			+ "survive re-import (header types do)")
		if t.table_name != "Imported":
			issues.append("Plain XLSX does not carry "
				+ "table_name '%s'; " % DatumText._bounded_text(t.table_name)
				+ "import will name it 'Imported'")
	var parts := _workbook_parts(t, sheet, rows_xml, header,
		include_schema, sel.indices, issues)
	var bytes := _zip_parts(parts)
	if bytes.is_empty():
		fail.error = "Could not build the XLSX package"
		fail.issues = issues
		return fail
	return {"ok": issues.is_empty(), "error": "",
		"issues": _cap_issues(issues), "bytes": bytes,
		"rows": exported, "columns": sel_cols.size(),
		"sheet": sheet}

## Schema/identity loss the workbook cannot carry, named
## like the CSV/JSON export report names it: a duplicate /
## invalid / id / unknown-typed column, junk schema fields,
## a bad default, duplicate enum options and editor_meta
## with no JSON form all exported ok=true and only surfaced
## (renamed, dropped or refused) on re-import. Column-count
## work only; cells are judged in the export loop.
static func _export_schema_issues(t: DatumTable, sel_cols: Array,
		skipped_columns: int, include_schema: bool) -> Array:
	var issues: Array = []
	var box := [0]
	if skipped_columns > 0:
		issues.append("%d non-object %s skipped on export"
			% [skipped_columns, DatumText.plural(skipped_columns, "column", "columns")])
	var seen_lower := {}
	for col in sel_cols:
		var cname := DatumTable._name_text(col.get("name", ""))
		var ctype := DatumTable._name_text(col.get("type", ""))
		if col.has("name") and not (col["name"] is String
				or col["name"] is StringName):
			_add_issue(issues, box,
				"Column name is not a string: %s; will not round-trip"
				% DatumText._bounded_text(col["name"]))
		elif cname.strip_edges().is_empty():
			_add_issue(issues, box,
				"Column with empty name; will not round-trip")
		elif not cname.is_valid_identifier():
			_add_issue(issues, box,
				"Column %s: name is not a valid identifier; re-import renames it"
				% DatumText._bounded_text(cname))
		elif DatumText._identity_key(cname) == "id":
			_add_issue(issues, box,
				"Column '%s' conflicts with the row id; re-import renames it" % cname)
		if seen_lower.has(DatumText._identity_key(cname)):
			_add_issue(issues, box,
				"Duplicate column name: %s; re-import renames the later one"
				% DatumText._bounded_text(cname))
		seen_lower[DatumText._identity_key(cname)] = true
		if ctype not in DatumTable.TYPES:
			_add_issue(issues, box,
				"Column %s: unknown type %s; will not round-trip"
				% [DatumText._bounded_text(cname),
					DatumText._bounded_text(col.get("type", ""))])
		elif ctype == "array" and DatumTable.element_type_of(col) \
				not in DatumTable.ELEMENT_TYPES:
			_add_issue(issues, box,
				"Column %s: unknown element type %s; will not round-trip"
				% [DatumText._bounded_text(cname),
					DatumTable.element_type_of(col)])
		else:
			var schema_issue := DatumTable._column_schema_issue(col)
			if schema_issue != "":
				_add_issue(issues, box, "Column %s: %s; will not round-trip"
					% [DatumText._bounded_text(cname), schema_issue])
			else:
				var refusal := DatumTable._column_import_refusal(
					col, include_schema)
				if refusal != "":
					_add_issue(issues, box,
						"Column %s: %s; will not round-trip"
						% [DatumText._bounded_text(cname), refusal])
		var enumish := ctype == "enum" or (ctype == "array"
			and DatumTable.element_type_of(col) == "enum") or (
			ctype == "array"
			and DatumTable.element_type_of(col) == "array"
			and DatumTable.inner_type_of(col) == "enum")
		var opts = col.get("options", [])
		if col.has("options") and not (opts is Array):
			_add_issue(issues, box,
				"Column %s: options is not an array; dropped on import"
				% DatumText._bounded_text(cname))
		elif enumish and opts is Array:
			var seen_opts := {}
			for o in opts:
				if not (o is String or o is StringName):
					_add_issue(issues, box,
						"Column %s: enum option is not a string: %s; will not round-trip"
						% [DatumText._bounded_text(cname),
							DatumText._bounded_text(o)])
				elif seen_opts.has(str(o)):
					_add_issue(issues, box,
						"Column %s: duplicate enum option %s; will not round-trip"
						% [DatumText._bounded_text(cname),
							DatumText._bounded_text(o)])
				seen_opts[str(o)] = true
		if not include_schema:
			continue
		for k in col.keys():
			if not (k is String or k is StringName) \
					or str(k) not in DatumTable.COLUMN_FIELDS:
				_add_issue(issues, box,
					"Column %s: unknown field %s; dropped on import"
					% [DatumText._bounded_text(cname),
						DatumText._bounded_text(k)])
		for k in ["element_type", "ref_table", "pattern",
				"category", "inner_type", "display_name"]:
			if col.has(k) and not (col[k] is String
					or col[k] is StringName):
				_add_issue(issues, box,
					"Column %s: %s is not a string: %s; dropped on import"
					% [DatumText._bounded_text(cname), k,
						DatumText._bounded_text(col[k])])
		for k in ["required", "unique", "unique_rows"]:
			if col.has(k) and not (col[k] is bool):
				_add_issue(issues, box,
					"Column %s: %s is not a bool: %s; dropped on import"
					% [DatumText._bounded_text(cname), k,
						DatumText._bounded_text(col[k])])
		for k in ["min", "max"]:
			if col.has(k) and not DatumTable._bound_value(col[k]).ok:
				_add_issue(issues, box,
					"Column %s: %s is not a finite number: %s; dropped on import"
					% [DatumText._bounded_text(cname), k,
						DatumText._bounded_text(col[k])])
		for k in ["max_length", "min_items", "max_items"]:
			if col.has(k):
				var kv = col[k]
				if kv is String and kv.strip_edges().is_valid_int() \
						and DatumTable._int_string_in_range(
							kv.strip_edges()):
					kv = kv.strip_edges().to_int()
				if not DatumTable._is_int_setting(kv) or int(kv) < 0:
					_add_issue(issues, box,
						"Column %s: %s is not a non-negative integer: %s; dropped on import"
						% [DatumText._bounded_text(cname), k,
							DatumText._bounded_text(col[k])])
		if col.has("default"):
			var dres := DatumTable.coerce(col["default"], col)
			if not dres.ok:
				_add_issue(issues, box,
					"Column %s: bad default: %s; dropped on import"
					% [DatumText._bounded_text(cname), dres.error])
	if include_schema and not t.editor_meta.is_empty():
		for mk in t.editor_meta.keys():
			if not (mk is String):
				_add_issue(issues, box,
					"editor_meta key %s is not a string; it will not round-trip as the same key"
					% DatumText._bounded_text(mk))
			var missue := DatumTable._meta_json_issue(
				t.editor_meta[mk],
				"editor_meta." + DatumTable._name_text(mk))
			if missue != "":
				_add_issue(issues, box, missue
					+ "; it will not round-trip as the same value")
		if t.editor_meta.has("locked") \
				and not (t.editor_meta["locked"] is bool):
			_add_issue(issues, box,
				"editor_meta locked is not a bool; import will drop it")
		if t.editor_meta.has("cond_rules"):
			# Against the selection, like the CSV/JSON report:
			# a rule naming an unselected column drops on
			# re-import even though editor_meta rides whole.
			var meta_names: Array = []
			for col in sel_cols:
				meta_names.append(DatumTable._name_text(
					(col as Dictionary).get("name", "")))
			for cissue in DatumTable._clean_cond_rules(
					t.editor_meta["cond_rules"], meta_names, true)[1]:
				_add_issue(issues, box, "editor_meta "
					+ str(cissue) + "; import will drop it")
	if int(box[0]) > 0:
		issues.append("%d more schema %s not listed individually"
			% [int(box[0]), DatumText.plural(int(box[0]), "issue", "issues")])
	return issues

static func _copy_value(v: Variant) -> Variant:
	return v.duplicate(true) if v is Array or v is Dictionary else v

static func _default_copy(col: Dictionary) -> Variant:
	return _copy_value(_column_default(col))

static func _mark_default_filled(filled: Dictionary,
		col_name: String, row_idx: int) -> void:
	if not filled.has(col_name):
		# Plain Array for the same copy-on-retrieve reason as
		# text_parts in _read_sheet.
		filled[col_name] = []
	(filled[col_name] as Array).append(row_idx)

static func _column_default(col: Dictionary) -> Variant:
	var res := DatumTable.coerce(col.get("default"), col)
	if res.ok:
		return res.value
	var opts: Array = col.get("options", []) \
		if col.get("options", []) is Array else []
	return DatumTable.default_for(str(col.get("type", "string")), opts)

## One <row> of cells. cells[0] is the id (always text); the rest
## align with cols. Header cells are bold text.
static func _row_xml(row_idx: int, cells: Array, cols: Array,
		is_header: bool, counters: Dictionary,
		col_types: Array = [], col_plans: Array = []) -> String:
	var out := PackedStringArray()
	out.append("<row r=\"%d\">" % row_idx)
	# Column letters + row suffix once per row: _cell_ref
	# per cell re-did the cache bounds check and str(row)
	# for every one of a wide sheet's cells.
	if not cells.is_empty():
		_cell_ref(cells.size() - 1, row_idx)
	var row_text := str(row_idx)
	for i in cells.size():
		var ref: String = _col_letters[i] + row_text
		if is_header or i == 0:
			out.append(_text_cell_xml(ref, str(cells[i]),
				is_header, counters))
			continue
		var col: Dictionary = cols[i - 1]
		var ctype: String = col_types[i - 1] \
			if i - 1 < col_types.size() \
			else str(col.get("type", "string"))
		var v = cells[i]
		# Typed cells only when the stored value already is that
		# type; a draft (12.0 in an int column, "true" in a bool
		# column) rides as its canonical CSV text so re-import
		# reads the value it means, exactly like CSV.
		if ctype == "int" and v is int:
			# Range check, not absi(): absi(int64 min) overflows
			# back to negative, so -9223372036854775808 slipped
			# through as a numeric cell Excel would round,
			# while its positive twin rode as exact text.
			if v >= -_EXACT_INT and v <= _EXACT_INT:
				out.append("<c r=\"%s\"><v>%d</v></c>" % [ref, v])
			else:
				counters.big_int += 1
				out.append(_text_cell_xml(ref, str(v), false,
					counters))
		elif ctype == "float" and (v is float or v is int):
			# An int64 draft in a float column is that float
			# (9223372036854775807 means 2^63.0 everywhere it
			# is read), so the numeric cell below is exact
			# for the canonical value, not a silent rounding.
			var fv := float(v)
			var text := DatumTable.value_to_text(fv)
			if is_finite(fv) and not text.contains("0x") \
					and not (fv == 0.0 and 1.0 / fv < 0.0):
				out.append("<c r=\"%s\"><v>%s</v></c>"
					% [ref, text])
			else:
				counters.nonfinite += 1
				out.append(_text_cell_xml(ref, text, false,
					counters))
		elif ctype == "bool" and v is bool:
			out.append("<c r=\"%s\" t=\"b\"><v>%d</v></c>"
				% [ref, 1 if v else 0])
		elif ctype == "random_range":
			var text := DatumTable.format_random_range(v)
			out.append(_text_cell_xml(ref,
				text if text != "" else DatumTable.value_to_text(v),
				false, counters))
		else:
			# Clean drafts ride as their canonical value's
			# text, like CSV (5.0 in an int column -> "5",
			# which re-imports as 5, not a refusal to 0);
			# un-coercible drafts keep raw text and stay
			# named in the export issues.
			out.append(_text_cell_xml(ref,
				DatumTable._csv_cell_text_raw(v, col,
					col_plans[i - 1]
						if i - 1 < col_plans.size() else []),
				false, counters))
	out.append("</row>")
	return "".join(out)

## One scan decides both _xml_clean and _xml_escape for the
## common clean cell (regex-scanning every text cell twice
## would be most of a text-heavy export's cell cost; the
## combined gate is ~3x cheaper).
static var _xml_dirty_re: RegEx
static func _text_cell_xml(ref: String, text: String, bold: bool,
		counters: Dictionary) -> String:
	if text.length() > MAX_CELL_CHARS:
		counters.truncated += 1
		text = text.left(MAX_CELL_CHARS)
	if _xml_dirty_re == null:
		_xml_dirty_re = RegEx.new()
		if _xml_dirty_re.compile("[&<>\\r\\x00-\\x08\\x0B\\x0C"
				+ "\\x0E-\\x1F\\x{D800}-\\x{DFFF}"
				+ "\\x{FFFE}\\x{FFFF}]") != OK:
			_xml_dirty_re = null
	var body := text
	# No NUL branch: a Godot String cannot hold one, and
	# String.chr(0) is U+FFFD plus an engine error — the
	# old branch flagged (and spammed for) every � cell.
	# U+FFFD is a legal XML char and rides as itself.
	if _xml_dirty_re == null \
			or _xml_dirty_re.search(text) != null:
		var clean := _xml_clean(text)
		if clean != text:
			counters.bad_chars += 1
		body = _xml_escape(clean)
	if body.begins_with(char(0xFEFF)):
		# A raw leading BOM is stripped by XML parsers on
		# re-import; the character reference decodes back
		# to the exact character.
		body = "&#65279;" + body.substr(1)
	if not body.is_empty() and body.strip_edges().is_empty() \
			and body.replace(" ", "").replace("\t", "") \
				.replace("\n", "").is_empty():
		# Whitespace-only text rides as character references:
		# Godot's XMLParser drops whitespace-only text nodes
		# outright (xml:space="preserve" does not save them),
		# so a literal " " / tab / newline cell re-imported
		# as "" with ok=true on both sides. References decode
		# back to the exact whitespace in every parser.
		body = body.replace("\t", "&#9;").replace("\n", "&#10;") \
			.replace(" ", "&#32;")
	return "<c r=\"%s\"%s t=\"inlineStr\"><is><t xml:space=\"preserve\">%s</t></is></c>" \
		% [ref, " s=\"1\"" if bold else "", body]

static func _workbook_parts(t: DatumTable, sheet: String,
		rows_xml: PackedStringArray, header: Array,
		include_schema: bool, sel_indices: Array,
		issues: Array) -> Dictionary:
	var last_ref := _cell_ref(maxi(header.size() - 1, 0),
		rows_xml.size())
	var cols_xml := PackedStringArray()
	for i in header.size():
		var w := clampf(float(str(header[i]).length()) + 2.0,
			10.0, 42.0)
		cols_xml.append("<col min=\"%d\" max=\"%d\" width=\"%s\" customWidth=\"1\"/>"
			% [i + 1, i + 1, str(w)])
	# Joined once: a + chain copies the accumulated sheet XML
	# at every step (the rows join is megabytes on a big table).
	var sheet_parts := PackedStringArray([
		"<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
		+ "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">"
		+ "<dimension ref=\"A1:%s\"/>" % last_ref
		+ "<sheetViews><sheetView workbookViewId=\"0\">"
		+ "<pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/>"
		+ "<selection pane=\"bottomLeft\" activeCell=\"A2\" sqref=\"A2\"/>"
		+ "</sheetView></sheetViews>"
		+ "<sheetFormatPr defaultRowHeight=\"15\"/>"
		+ "<cols>", "".join(cols_xml), "</cols><sheetData>",
		"".join(rows_xml),
		"</sheetData><autoFilter ref=\"A1:%s\"/>" % last_ref
		+ "</worksheet>"])
	var sheet_xml := "".join(sheet_parts)
	var sheets_xml := "<sheet name=\"%s\" sheetId=\"1\" r:id=\"rId1\"/>" \
		% _xml_escape_attr(sheet)
	var rels_xml := "<Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet1.xml\"/>"
	var overrides := "<Override PartName=\"/xl/worksheets/sheet1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"
	var parts := {}
	if include_schema:
		var schema_text := _schema_json(t, sel_indices)
		var schema_rows := PackedStringArray()
		var counters := {"truncated": 0, "bad_chars": 0}
		schema_rows.append(_row_xml(1, [SCHEMA_MAGIC], [],
			false, counters))
		var row_idx := 2
		var pos := 0
		while pos < schema_text.length():
			schema_rows.append(_row_xml(row_idx,
				[schema_text.substr(pos, _SCHEMA_CHUNK)], [],
				false, counters))
			pos += _SCHEMA_CHUNK
			row_idx += 1
		if counters.bad_chars > 0:
			# The schema counters would otherwise be discarded: an
			# editor_meta / default carrying U+FFFE would lose the character
			# from the schema sheet silently, ok=true on export and
			# re-import alike.
			issues.append("Schema sheet: %d %s lost XML-invalid "
				% [counters.bad_chars, DatumText.plural(counters.bad_chars, "cell", "cells")]
				+ "characters; schema values may not "
				+ "round-trip exactly")
		parts["xl/worksheets/sheet2.xml"] = "".join(
			PackedStringArray([
			"<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
			+ "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">"
			+ "<sheetData>", "".join(schema_rows),
			"</sheetData></worksheet>"]))
		sheets_xml += "<sheet name=\"%s\" sheetId=\"2\" state=\"hidden\" r:id=\"rId2\"/>" \
			% SCHEMA_SHEET
		rels_xml += "<Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet2.xml\"/>"
		overrides += "<Override PartName=\"/xl/worksheets/sheet2.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"
	rels_xml += "<Relationship Id=\"rId3\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/>"
	parts["[Content_Types].xml"] = \
		"<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" \
		+ "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">" \
		+ "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>" \
		+ "<Default Extension=\"xml\" ContentType=\"application/xml\"/>" \
		+ "<Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/>" \
		+ overrides \
		+ "<Override PartName=\"/xl/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/>" \
		+ "<Override PartName=\"/docProps/core.xml\" ContentType=\"application/vnd.openxmlformats-package.core-properties+xml\"/>" \
		+ "</Types>"
	parts["_rels/.rels"] = \
		"<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" \
		+ "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" \
		+ "<Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"xl/workbook.xml\"/>" \
		+ "<Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties\" Target=\"docProps/core.xml\"/>" \
		+ "</Relationships>"
	parts["xl/workbook.xml"] = \
		"<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" \
		+ "<workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" " \
		+ "xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\">" \
		+ "<workbookPr/>" \
		+ "<bookViews><workbookView xWindow=\"0\" yWindow=\"0\" windowWidth=\"16000\" windowHeight=\"9000\"/></bookViews>" \
		+ "<sheets>" + sheets_xml + "</sheets>" \
		+ "<calcPr calcId=\"191029\"/></workbook>"
	parts["xl/_rels/workbook.xml.rels"] = \
		"<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" \
		+ "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" \
		+ rels_xml + "</Relationships>"
	parts["xl/styles.xml"] = \
		"<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" \
		+ "<styleSheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">" \
		+ "<fonts count=\"2\"><font><sz val=\"11\"/><name val=\"Calibri\"/></font>" \
		+ "<font><b/><sz val=\"11\"/><name val=\"Calibri\"/></font></fonts>" \
		+ "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill>" \
		+ "<fill><patternFill patternType=\"gray125\"/></fill></fills>" \
		+ "<borders count=\"1\"><border/></borders>" \
		+ "<cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs>" \
		+ "<cellXfs count=\"2\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/>" \
		+ "<xf numFmtId=\"0\" fontId=\"1\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyFont=\"1\"/></cellXfs>" \
		+ "<cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles>" \
		+ "</styleSheet>"
	parts["docProps/core.xml"] = \
		"<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" \
		+ "<cp:coreProperties xmlns:cp=\"http://schemas.openxmlformats.org/package/2006/metadata/core-properties\" " \
		+ "xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" \
		+ "<dc:title>%s</dc:title>" % _xml_escape(_xml_clean(t.table_name)) \
		+ "<dc:creator>Datum</dc:creator></cp:coreProperties>"
	parts["xl/worksheets/sheet1.xml"] = sheet_xml
	return parts

## Schema JSON in the CSV-schema encoding: the same schema
## dict to_csv/to_json write (table_name, _schema_columns,
## editor_meta through _json_value). Built directly — the old
## route generated the full to_json text for every row, parsed
## it back and re-stringified the schema part, which cost
## ~0.8 s on a 10k-row export for a few hundred schema bytes
## (and silently fell back to columns=[] if that parse ever
## failed).
static func _schema_json(t: DatumTable, sel_indices: Array) -> String:
	var schema := {"table_name": t.table_name,
		"columns": t._schema_columns(sel_indices)}
	if not t.editor_meta.is_empty():
		schema["editor_meta"] = DatumTable._json_value(t.editor_meta)
	return DatumText.json_stringify(schema)

static func _zip_parts(parts: Dictionary) -> PackedByteArray:
	# ZIPPacker writes to a path; go through a temp file so
	# export_bytes and export_table share one code path. The
	# temp is an unused candidate (DatumIO's rule): a planted
	# symlink or stale file at a predictable name must never
	# be truncated/written through and then deleted.
	var tmp := DatumIO._atomic_temp_unused(
		"user://datum_xlsx.tmp", false)
	if tmp == "":
		return PackedByteArray()
	var packer := ZIPPacker.new()
	if packer.open(tmp) != OK:
		return PackedByteArray()
	# [Content_Types].xml first, like Excel writes it.
	var names: Array = parts.keys()
	names.sort_custom(func(a, b):
		return str(a) == "[Content_Types].xml" \
			or (str(b) != "[Content_Types].xml" and str(a) < str(b)))
	for name in names:
		# Every step checked: an ignored write/close failure
		# (disk full) returned a truncated zip as a good
		# export, ok=true.
		if packer.start_file(str(name)) != OK \
				or packer.write_file(
					str(parts[name]).to_utf8_buffer()) != OK \
				or packer.close_file() != OK:
			packer.close()
			DirAccess.remove_absolute(tmp)
			return PackedByteArray()
	if packer.close() != OK:
		DirAccess.remove_absolute(tmp)
		return PackedByteArray()
	var bytes := FileAccess.get_file_as_bytes(tmp)
	DirAccess.remove_absolute(tmp)
	return bytes

static func _write_bytes_atomic(path: String,
		bytes: PackedByteArray) -> Error:
	var dir := path.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		var mk := DirAccess.make_dir_recursive_absolute(dir)
		if mk != OK:
			return mk
	# Share DatumTable's atomic writer: this file's own copy
	# replaced a symlinked destination instead of writing
	# through it and silently overwrote read-only files,
	# unlike every other save in the addon.
	return DatumTable._write_bytes_atomic(path, bytes)

## Excel sheet-name rules: 31 chars, none of []:*?/\, not blank,
## not "History". Sanitizing is named in issues.
static func _sheet_name(raw: String, issues: Array) -> String:
	var stripped := raw.strip_edges()
	# Trim ALL leading/trailing apostrophes and whitespace, in
	# any order, by index: the old while-loop removed one
	# apostrophe per pass and copied the whole name each pass
	# (40k apostrophes around a name took ~300 ms; a crafted
	# table name could hang export). Control characters are
	# not trim chars here: cleaning below maps them to "_",
	# exactly as the old clean-then-trim order did.
	var lo := 0
	var hi := stripped.length()
	while lo < hi:
		var code := stripped.unicode_at(lo)
		if code == 39 or code == 32 or (code > 32
				and stripped[lo].strip_edges() == ""):
			lo += 1
		else:
			break
	while hi > lo:
		var code := stripped.unicode_at(hi - 1)
		if code == 39 or code == 32 or (code > 32
				and stripped[hi - 1].strip_edges() == ""):
			hi -= 1
		else:
			break
	# Only the first 31 core characters can survive, and
	# cleaning maps one character to one character, so a
	# longer core is cut before cleaning instead of building
	# a cleaned copy of the whole name to truncate it.
	var core := stripped.substr(lo, mini(hi - lo, 31))
	var cleaned_parts := PackedStringArray()
	for i in core.length():
		var code := core.unicode_at(i)
		# XML-invalid control characters (a table name
		# carrying \u0001 or a newline) made the
		# workbook.xml sheet attr invalid XML Excel must
		# repair, unnamed; clean them like cell text, as
		# "_" so word boundaries survive. Excel's own
		# forbidden sheet-name characters join them.
		cleaned_parts.append(core[i] if code >= 32 \
			and code != 0xFFFE and code != 0xFFFF \
			and not (code >= 0xD800 and code <= 0xDFFF) \
			and core[i] not in "[]:*?/\\" else "_")
	var name := "".join(cleaned_parts)
	# Trim again after truncation: cutting at 31 can leave a
	# trailing apostrophe/space, both illegal sheet names.
	# (At most 31 characters, so the loop is bounded.)
	while name != name.strip_edges().trim_prefix("'").trim_suffix("'"):
		name = name.strip_edges().trim_prefix("'").trim_suffix("'")
	if name.is_empty():
		name = "Table"
	if DatumText._identity_key(name) == "history":
		name += "_data"
	if name != stripped:
		issues.append("Sheet name '%s' is not a legal Excel sheet "
			% DatumText._bounded_text(raw)
			+ "name; written as '%s'" % name)
	return name

static var _col_letters: Array = []
static func _cell_ref(col: int, row: int) -> String:
	col = maxi(col, 0)
	# Column letters cached: export builds one ref per cell
	# and the divide/char/concat loop was pure repetition.
	while _col_letters.size() <= col:
		var c := _col_letters.size()
		var letters := ""
		while true:
			letters = char(65 + c % 26) + letters
			c = c / 26 - 1
			if c < 0:
				break
		_col_letters.append(letters)
	return _col_letters[col] + str(row)

static var _xml_bad_re: RegEx
static func _xml_clean(text: String) -> String:
	# Fast path: most cells are clean, and the per-character
	# GDScript rebuild below cost ~0.5 s per 10k text cells —
	# most of an XLSX export. One native regex scan decides;
	# only a cell that actually holds a bad character pays
	# for the rebuild. Compile failure falls back to it.
	if _xml_bad_re == null:
		_xml_bad_re = RegEx.new()
		if _xml_bad_re.compile("[\\x00-\\x08\\x0B\\x0C"
				+ "\\x0E-\\x1F\\x{D800}-\\x{DFFF}"
				+ "\\x{FFFE}\\x{FFFF}]") != OK:
			_xml_bad_re = null
	if _xml_bad_re != null and _xml_bad_re.search(text) == null:
		return text
	var out := PackedStringArray()
	for i in text.length():
		var code := text.unicode_at(i)
		# XML 1.0 Char: tab/LF/CR, then #x20-#xD7FF,
		# #xE000-#xFFFD, #x10000-#x10FFFF. U+FFFE/U+FFFF are
		# not chars; writing them verbatim made Excel offer to
		# repair the file, unnamed. Lone surrogates
		# (U+D800-U+DFFF) are not chars either: they exported
		# ok=true with engine Unicode spam and re-imported as
		# U+FFFD, silently changing the cell.
		if code == 9 or code == 10 or code == 13 \
				or (code >= 32 and code != 0xFFFE
					and code != 0xFFFF
					and not (code >= 0xD800 and code <= 0xDFFF)):
			out.append(text[i])
	return "".join(out)

static var _xml_escape_re: RegEx
static func _xml_escape(text: String) -> String:
	# CR rides as a character reference: a raw CR (or CRLF) in
	# XML text is normalized to LF by every conforming parser,
	# Excel included, so the cell silently changed on an
	# Excel open/save round-trip. &#13; decodes back to CR.
	# Most cells need none of it: one native scan decides
	# instead of four replace scans per text cell.
	if _xml_escape_re == null:
		_xml_escape_re = RegEx.new()
		if _xml_escape_re.compile("[&<>\r]") != OK:
			_xml_escape_re = null
	if _xml_escape_re != null \
			and _xml_escape_re.search(text) == null:
		return text
	return text.replace("&", "&amp;").replace("<", "&lt;") \
		.replace(">", "&gt;").replace("\r", "&#13;")

static func _xml_escape_attr(text: String) -> String:
	# Attribute values normalize tab/LF/CR to spaces unless
	# they ride as character references too.
	return _xml_escape(text).replace("\"", "&quot;") \
		.replace("\t", "&#9;").replace("\n", "&#10;")

## Append an issue unless the list is already at the cap, in
## which case count it in box[0] for the phase's summary line.
## Per-cell/per-row issue generation was unbounded: a crafted
## sheet with 5000 bad cells built 5000 issue strings (5M at
## the cell cap) only for _cap_issues to slice them away at
## return — the formatting and memory were the cost, and the
## summary count was the only part anyone read. The list is
## held one short of the cap so the summary itself fits.
## Raw values interpolated into an issue go through
## DatumText._bounded_text: the count was capped but not the
## size (one crafted cell/id/name made a 100 KB issue
## string naming it).
static func _add_issue(issues: Array, box: Array,
		msg: String) -> void:
	if _issue_slot(issues, box):
		issues.append(msg)

## True when the caller should format and append its issue;
## false (counted in box) past the cap. Hot per-row/per-cell
## sites check this BEFORE formatting: _add_issue alone
## still paid the % formatting and _bounded_text for every
## one of 60k suppressed issues.
static func _issue_slot(issues: Array, box: Array) -> bool:
	if issues.size() < _MAX_ISSUES - 1:
		return true
	box[0] = int(box[0]) + 1
	return false

static func _cap_issues(issues: Array) -> Array:
	if issues.size() <= _MAX_ISSUES:
		return issues
	var out := issues.slice(0, _MAX_ISSUES)
	out.append("…and %d more %s" % [(issues.size() - _MAX_ISSUES), DatumText.plural((issues.size() - _MAX_ISSUES), "issue", "issues")])
	return out

# ---------------------------------------------------------------- import

## Worksheet names in a workbook, in workbook order ([] when
## the file is not a readable XLSX). Chart/dialog/macro sheets
## carry no cells and are not listed. The schema sheet is
## included; check for DatumXlsx.SCHEMA_SHEET if you list sheets
## for a user.
static func list_sheets(path: String) -> Array:
	path = DatumText._clean_path(path)  # pasted-path spelling, like import_file
	if DatumText._scheme_issue(path) != "":
		return []
	if not FileAccess.file_exists(path):
		return []
	return list_sheets_bytes(FileAccess.get_file_as_bytes(path))

static func list_sheets_bytes(bytes: PackedByteArray) -> Array:
	var ods := _ods_package(bytes)
	if bool(ods.is_ods):
		if str(ods.error) != "":
			return []
		var parsed := _ods_parse(ods.content)
		if str(parsed.error) != "":
			return []
		return parsed.sheets.map(
			func(sh): return str(sh.name))
	# Names only: decompressing and holding every worksheet/
	# shared-strings/styles part (megabytes on a big workbook)
	# just to read two small XML files would be waste.
	var book := _open_workbook(bytes, true)
	if str(book.error) != "":
		return []
	var names: Array = []
	for s in book.sheets:
		if str(s.get("kind", "worksheet")) == "worksheet":
			names.append(str(s.name))
	return names

## Import a file. p_name names the table (an explicit name wins over the
## schema sheet's stored name; the default "Imported" keeps it). options:
## sheet (String name or int index among data sheets, default the active
## visible data sheet, else the first visible one). An unknown option key is
## refused by name ({"sheets": …} would otherwise import the first sheet
## anyway, ok=true). {ok, error, table, issues, sheet, sheets, inferred,
## rows_imported, skipped_empty_rows, synthesized_ids} synthesized_ids flags
## row_1… ids invented for a sheet with no id header, like foreign JSON:
## import replaces fine, merge must refuse invented keys.
static func import_file(path: String, p_name: String = "Imported",
		options: Dictionary = {}) -> Dictionary:
	path = DatumText._clean_path(path)  # like export_table
	if DatumText._escapes_project(path):
		return _import_fail(
			"import_file path escapes the project: " + path)
	var scheme_issue := DatumText._scheme_issue(path)
	if scheme_issue != "":
		return _import_fail("import_file " + scheme_issue)
	if DirAccess.dir_exists_absolute(path):
		return _import_fail(
			"a directory sits at %s; nothing read" % path)
	if not FileAccess.file_exists(path):
		# A pipe/socket/device exists but is not a regular file: "No such"
		# would send the caller after a typo that is not there.
		if DatumIO._is_special_file(path) \
				or DatumIO._is_special_file(
					DatumText._canonical_file_path(path)):
			return _import_fail(
				"Not a regular file (pipe/socket/device): " + path)
		return _import_fail("No such file: " + path)
	return import_bytes(FileAccess.get_file_as_bytes(path),
		p_name, options)

static func import_bytes(bytes: PackedByteArray,
		p_name: String = "Imported",
		options: Dictionary = {}) -> Dictionary:
	var unknown := _unknown_options(options, ["sheet"])
	if unknown != "":
		return _import_fail(unknown)
	var ole := _ole_issue(bytes)
	if ole != "":
		return _import_fail(ole)
	var ods := _ods_package(bytes)
	if bool(ods.is_ods):
		if str(ods.error) != "":
			return _import_fail(str(ods.error))
		return _ods_import(ods.content, p_name, options)
	# Names first: decompressing every worksheet up front
	# held (and cap-counted) sheets the import then
	# ignored — a workbook whose other sheets passed the
	# 256 MB cap refused import of a small picked sheet.
	var book := _open_workbook(bytes, true)
	if str(book.error) != "":
		return _import_fail(str(book.error))
	var issues: Array = []
	var sheets: Array = book.sheets
	var data_sheets: Array = []
	var schema_sheet := {}
	for s in sheets:
		if str(s.get("kind", "worksheet")) != "worksheet":
			continue  # chart/dialog/macro/external: no cells
		# Excel sheet names are case-insensitive (export
		# reserves the schema name case-insensitively too):
		# a schema sheet renamed _DATUM_SCHEMA is still
		# the schema sheet, not a data sheet to import.
		if DatumText._identity_key(str(s.name)) == SCHEMA_SHEET:
			schema_sheet = s
		else:
			data_sheets.append(s)
	if data_sheets.is_empty():
		var kinds: Array = []
		for s in sheets:
			kinds.append("%s (%s)" % [str(s.name),
				str(s.get("kind", "worksheet"))])
		return _import_fail("Workbook has no data sheet" \
			+ ("; it holds only %s" \
				% _bounded_name_list(kinds)
				if not kinds.is_empty() else ""))
	# A corrupt sheet option (float/bool/Array/…) would otherwise fall
	# through to the first sheet silently; refuse it by name. StringName is
	# a name, like every typed String action.
	var want_sheet: Variant = options.get("sheet")
	if (want_sheet is String or want_sheet is StringName) \
			and str(want_sheet) == "":
		# "" would otherwise fall through to the first visible sheet.
		return _import_fail(
			"options.sheet is empty; name a sheet or pass an index")
	if want_sheet != null and not (want_sheet is int
			or want_sheet is String or want_sheet is StringName):
		return _import_fail(
			"options.sheet must be a sheet name or index, got %s"
			% type_string(typeof(want_sheet)))
	var active_name := ""
	var active_tab := int(book.get("active_tab", -1))
	if active_tab >= 0 and active_tab < sheets.size():
		active_name = str(sheets[active_tab].name)
	var picked := _pick_sheet(data_sheets, want_sheet, issues,
		active_name)
	if picked.is_empty():
		return _import_fail("No such sheet: %s (sheets: %s)"
			% [DatumText._bounded_text(str(options.get("sheet"))),
				_bounded_name_list(data_sheets.map(
					func(s): return str(s.name)))])
	if data_sheets.size() > 1 and not options.has("sheet"):
		var others: Array = []
		for s in data_sheets:
			if s != picked:
				others.append(str(s.name))
		issues.append("Workbook has %d data sheets; imported '%s' "
			% [data_sheets.size(),
				DatumText._bounded_text(str(picked.name))]
			+ "(ignored: %s; pass options.sheet to choose)"
			% _bounded_name_list(others))
	# Decompress only what this import reads: the picked
	# sheet, the schema sheet, shared strings and styles
	# (plus workbook/rels, re-read small). Other sheets
	# stay compressed and outside the parts cap.
	var wanted := {"xl/workbook.xml": true,
		"xl/_rels/workbook.xml.rels": true,
		"xl/sharedStrings.xml": true,
		"xl/styles.xml": true}
	if str(picked.part) != "":
		wanted[str(picked.part)] = true
	if not schema_sheet.is_empty() \
			and str(schema_sheet.part) != "":
		wanted[str(schema_sheet.part)] = true
	# The picked sheet's rels (hyperlink targets, comment
	# part) plus any comment parts the package holds, so
	# what import drops can be named. Other sheets' rels
	# and comments stay compressed, like other sheets.
	var picked_part := str(picked.part)
	if picked_part != "":
		wanted[picked_part.get_base_dir() + "/_rels/" \
			+ picked_part.get_file() + ".rels"] = true
	book = _open_workbook(bytes, false, wanted)
	if str(book.error) != "":
		return _import_fail(str(book.error))
	# Only the picked sheet's own comment part joins the
	# wanted set (its name is in the sheet rels, just read):
	# another sheet's comments must not cap-refuse this
	# import, like another sheet's cells.
	var picked_rels := _sheet_rels(book, str(picked.part))
	var comments_part := str(picked_rels.get("comments", ""))
	var reopen := false
	if comments_part != "" and not wanted.has(comments_part) \
			and book.parts.has(comments_part):
		wanted[comments_part] = true
		reopen = true
	# Excel Table parts of the picked sheet: their totals
	# row is a summary, not a data row (see _read_sheet).
	for table_part in picked_rels.get("tables", []):
		if str(table_part) != "" \
				and not wanted.has(str(table_part)) \
				and book.parts.has(str(table_part)):
			wanted[str(table_part)] = true
			reopen = true
	for part_name in book.parts:
		if str(part_name).begins_with("xl/tables/") \
				and str(part_name).ends_with(".xml") \
				and not wanted.has(str(part_name)):
			wanted[str(part_name)] = true
			reopen = true
	if reopen:
		book = _open_workbook(bytes, false, wanted)
		if str(book.error) != "":
			return _import_fail(str(book.error))
	var shared := _read_shared_strings(book)
	if str(shared.error) != "":
		return _import_fail(str(shared.error))
	var styles := _read_styles(book)
	if str(styles.error) != "":
		return _import_fail(str(styles.error))
	var grid := _read_sheet(book, picked, shared.strings, styles,
		issues)
	if str(grid.error) != "":
		return _import_fail(str(grid.error))
	var schema_text := ""
	if not schema_sheet.is_empty():
		schema_text = _read_schema_sheet(book, schema_sheet,
			shared.strings, styles, issues)
	var built := _grid_to_table(grid, p_name, issues)
	if str(built.error) != "":
		return _import_fail(str(built.error), issues)
	var t: DatumTable = built.table
	if schema_text != "":
		issues.append_array(_apply_schema(t, schema_text, p_name,
			built.header_specs))
		# Sparse / unconvertible cells were filled with the
		# HEADER default before the schema was adopted; refill
		# them from the adopted columns so a schema default of
		# 99 does not re-import as the header's 0, ok=true.
		# (No schema match: columns unchanged, refill is a no-op.)
		var filled: Dictionary = built.get("default_filled", {})
		for col_name in filled:
			# Live column (read-only here): get_column
			# deep-copied and rescanned per filled column.
			var col := t._live_column(str(col_name))
			if col.is_empty():
				continue
			# Default coerced once per column, not per cell.
			var dv = _column_default(col)
			for row_idx in filled[col_name]:
				if int(row_idx) < t.rows.size():
					t.rows[int(row_idx)].values[str(col_name)] = \
						_copy_value(dv)
	# Workbook features import does not carry, named
	# instead of silently dropped.
	var dn_count := int(book.get("defined_name_count", 0))
	if dn_count > 0:
		issues.append("%d defined %s not carried on import (%s)"
			% [dn_count, DatumText.plural(dn_count, "name", "names"),
				_bounded_name_list(book.get("defined_names", []))])
	var feature_counts := {"external": 0, "pivot": 0,
		"chart": 0, "drawing": 0, "media": 0}
	for part_name in book.parts:
		var pn := str(part_name)
		if pn.begins_with("xl/externalLinks/") \
				and pn.ends_with(".xml"):
			feature_counts.external += 1
		elif pn.begins_with("xl/pivotTables/") \
				and pn.ends_with(".xml"):
			feature_counts.pivot += 1
		elif pn.begins_with("xl/charts/") \
				and pn.ends_with(".xml"):
			feature_counts.chart += 1
		elif pn.begins_with("xl/drawings/") \
				and pn.ends_with(".xml"):
			feature_counts.drawing += 1
		elif pn.begins_with("xl/media/"):
			feature_counts.media += 1
	if int(feature_counts.external) > 0:
		issues.append("%d external-link %s not carried on "
			% [int(feature_counts.external),
				DatumText.plural(int(feature_counts.external),
					"workbook", "workbooks")]
			+ "import (linked values import as stored)")
	if int(feature_counts.pivot) > 0:
		issues.append("%d pivot %s not carried on import"
			% [int(feature_counts.pivot),
				DatumText.plural(int(feature_counts.pivot),
					"table", "tables")])
	if int(feature_counts.chart) > 0:
		issues.append("%d %s not carried on import"
			% [int(feature_counts.chart),
				DatumText.plural(int(feature_counts.chart),
					"chart", "charts")])
	if int(feature_counts.drawing) > 0 \
			or int(feature_counts.media) > 0:
		issues.append("Drawings/images not carried on import "
			+ "(%d drawing %s, %d image %s)"
			% [int(feature_counts.drawing),
				DatumText.plural(int(feature_counts.drawing),
					"part", "parts"),
				int(feature_counts.media),
				DatumText.plural(int(feature_counts.media),
					"file", "files")])
	issues.append_array(t.validate())
	return {"ok": issues.is_empty(), "error": "", "table": t,
		"issues": _cap_issues(issues), "sheet": str(picked.name),
		"sheets": sheets.filter(
			func(s): return str(s.get("kind", "worksheet")) \
				== "worksheet").map(
			func(s): return str(s.name)),
		"inferred": built.inferred,
		"rows_imported": t.row_count(),
		"skipped_empty_rows": grid.skipped_empty_rows,
		"synthesized_ids": bool(built.get("synthesized_ids", false))}

static func _import_fail(error: String,
		issues: Array = []) -> Dictionary:
	return {"ok": false, "error": error, "table": null,
		"issues": _cap_issues(issues), "sheet": "", "sheets": [],
		"inferred": {}, "rows_imported": 0,
		"skipped_empty_rows": 0, "synthesized_ids": false}

## --- OpenDocument spreadsheet (.ods) ---------------------
## LibreOffice's default format refused as "Not an XLSX file
## (no xl/workbook.xml)": a user balancing in LibreOffice
## hit a cryptic wall although the file is the same grid an
## .xlsx carries. import_bytes/list_sheets read it through
## the same grid -> table pipeline (typed/inferred headers,
## synthesized ids, schema sheet, refused-cell merge marks),
## so an .ods and an .xlsx of one sheet import alike.
## Export stays .xlsx (Excel and LibreOffice both open it).

## Byte-subsequence search in the first 8 KB (a zip head is
## binary: ASCII decoding stops at its first NUL and UTF-8
## decoding refuses it whole, so neither sees entry names).
static func _head_contains(bytes: PackedByteArray,
		needle: String) -> bool:
	var pat := needle.to_ascii_buffer()
	var limit := mini(bytes.size(), 8192) - pat.size()
	if limit < 0:
		return false
	for i in limit + 1:
		if bytes[i] != pat[0]:
			continue
		var hit := true
		for j in range(1, pat.size()):
			if bytes[i + j] != pat[j]:
				hit = false
				break
		if hit:
			return true
	return false

## The old binary Excel format and the binary workbook, named
## instead of "not a readable zip" / "no xl/workbook.xml".
static func _ole_issue(bytes: PackedByteArray) -> String:
	if bytes.size() >= 8 and bytes[0] == 0xD0 \
			and bytes[1] == 0xCF and bytes[2] == 0x11 \
			and bytes[3] == 0xE0:
		return "This is an old binary Excel file (.xls, " \
			+ "Excel 97-2003), which Datum cannot read; " \
			+ "open it in Excel/LibreOffice and save it " \
			+ "as .xlsx or .ods, then import that"
	return ""

## {is_ods, error, content}: is_ods only for an OpenDocument
## spreadsheet package; error names an OpenDocument file that
## is not a spreadsheet (a .odt renamed .xlsx read as a
## corrupt workbook before). Anything else is not ours and
## the XLSX path judges it. Declared-size and entry caps run
## before decompression, like _open_workbook.
static func _ods_package(bytes: PackedByteArray) -> Dictionary:
	var none := {"is_ods": false, "error": "",
		"content": PackedByteArray()}
	# Fast gate: an ODS package leads with its mimetype part
	# (the format requires it first), so an .xlsx import does
	# not pay a second central-directory parse to learn it is
	# not an ODS. A package whose first entries name neither
	# part is the XLSX path's to judge, as before.
	if not _head_contains(bytes, "mimetype") \
			and not _head_contains(bytes, "content.xml"):
		return none
	var declared_res := _zip_declared_sizes(bytes)
	if str(declared_res.error) != "":
		return none
	var names := {}
	for entry in declared_res.entries:
		names[str(entry[0])] = int(entry[1])
	if names.has("xl/workbook.xml") \
			or names.has("xl/workbook.bin"):
		return none
	if not names.has("content.xml") \
			and not names.has("mimetype"):
		return none
	if int(names.get("content.xml", 0)) > MAX_PART_BYTES:
		return {"is_ods": true, "content": PackedByteArray(),
			"error": "OpenDocument spreadsheet content.xml " \
				+ "is past the %d MB cap; refusing to " \
					% (MAX_PART_BYTES / 1048576)
				+ "decompress it"}
	var tmp := DatumIO._atomic_temp_unused(
		"user://datum_ods_in.tmp", false)
	var f := FileAccess.open(tmp, FileAccess.WRITE) \
		if tmp != "" else null
	if f == null:
		return {"is_ods": true, "content": PackedByteArray(),
			"error": "Could not stage the file for reading"}
	if not DatumIO._store_all(f, bytes):
		f.close()
		DirAccess.remove_absolute(tmp)
		return {"is_ods": true, "content": PackedByteArray(),
			"error": "Could not stage the file for reading"}
	f.close()
	var reader := ZIPReader.new()
	if reader.open(tmp) != OK:
		DirAccess.remove_absolute(tmp)
		return none
	var parts := {}
	var seen := {}
	var reader_files := reader.get_files()
	if reader_files.size() > MAX_ZIP_ENTRIES:
		reader.close()
		DirAccess.remove_absolute(tmp)
		return {"is_ods": true, "content": PackedByteArray(),
			"error": "Workbook package holds more than %d " \
					% MAX_ZIP_ENTRIES
				+ "zip entries; refusing to import it"}
	for entry in reader_files:
		var name := str(entry).replace("\\", "/")
		while name.begins_with("./") or name.begins_with("/"):
			name = name.trim_prefix("./").trim_prefix("/")
		if name not in ["mimetype", "content.xml"]:
			continue
		if seen.has(name):
			reader.close()
			DirAccess.remove_absolute(tmp)
			return {"is_ods": true,
				"content": PackedByteArray(),
				"error": "Corrupt OpenDocument spreadsheet: " \
					+ "duplicated part '%s' in the package; " \
						% name
					+ "refusing to guess which copy is real"}
		seen[name] = true
		parts[name] = reader.read_file(entry)
	reader.close()
	DirAccess.remove_absolute(tmp)
	var mime := ""
	if parts.has("mimetype"):
		mime = (parts["mimetype"] as PackedByteArray) \
			.get_string_from_utf8().strip_edges()
	if mime != "" and not mime.contains(
			"opendocument.spreadsheet"):
		if mime.contains("opendocument"):
			return {"is_ods": true,
				"content": PackedByteArray(),
				"error": "This is an OpenDocument file (%s), " \
						% DatumText._bounded_text(mime)
					+ "not a spreadsheet; Datum imports " \
					+ ".ods spreadsheets, .xlsx workbooks, " \
					+ "CSV and JSON"}
		return none
	if not parts.has("content.xml"):
		return {"is_ods": true, "content": PackedByteArray(),
			"error": "Corrupt OpenDocument spreadsheet: " \
				+ "no content.xml in the package"}
	var content: PackedByteArray = parts["content.xml"]
	if mime == "":
		# Some writers omit the mimetype part; only a real
		# spreadsheet body claims the file, a random zip
		# holding a content.xml stays the XLSX path's call.
		var probe := content.slice(0, mini(content.size(),
			1048576)).get_string_from_utf8()
		if not probe.contains("office:spreadsheet") \
				and not probe.contains("<table:table"):
			return none
	return {"is_ods": true, "error": "", "content": content}

## ODS duration (PT26H30M00S) as clock text, hours past 24
## kept (a duration, like an Excel time past a day).
static func _ods_time_text(raw: String) -> String:
	var body := raw.strip_edges().trim_prefix("PT")
	var hours := 0
	var minutes := 0
	var seconds := 0.0
	var num := ""
	for i in body.length():
		var ch := body[i]
		if ch == "H" or ch == "M" or ch == "S":
			var parsed := DatumTable._parse_float_text(num) \
				if num.is_valid_float() \
				else {"ok": false, "value": 0.0}
			if not bool(parsed.ok):
				return raw
			if ch == "H":
				hours = int(float(parsed.value))
			elif ch == "M":
				minutes = int(float(parsed.value))
			else:
				seconds = float(parsed.value)
			num = ""
		else:
			num += ch
	var whole := int(floor(seconds))
	var frac := seconds - float(whole)
	var out := "%02d:%02d:%02d" % [hours, minutes, whole]
	if frac > 0.0:
		out += (".%03d" % int(round(frac * 1000.0))) \
			.trim_suffix("0").trim_suffix("0") \
			.trim_suffix("0").trim_suffix(".")
	return out

## One ODS cell element -> [value, refused_reason]. The
## cached value rides in office:* attributes; the <text:p>
## display text is the string form (and the only form a
## string cell has). A formula with no cached value and an
## error display (Err:522, #DIV/0!) are refused cells, like
## XLSX, so a merge keeps the existing value.
static func _ods_cell_value(attrs: Dictionary, text: String,
		counters: Dictionary, issues: Array,
		col_idx: int, row_idx: int) -> Array:
	var vtype := str(attrs.get("office:value-type", ""))
	var formula := str(attrs.get("table:formula", ""))
	match vtype:
		"float", "percentage", "currency":
			var raw := str(attrs.get("office:value", ""))
			if raw == "":
				if formula != "":
					counters.error_cells = int(counters.get(
						"error_cells", 0)) + 1
					return ["", "error cell (Err:… / #DIV/0!)"]
				return ["", ""]
			var parsed := DatumTable._parse_float_text(raw) \
				if raw.is_valid_float() \
				else {"ok": false, "value": 0.0}
			if not bool(parsed.ok):
				if _store_slot(issues, counters):
					issues.append("Cell %s holds non-numeric " \
							% _cell_ref(col_idx, row_idx + 1)
						+ "value '%s'; imported as text" \
							% DatumText._bounded_text(raw))
				return [raw, ""]
			if raw.length() >= 16 and (not DatumTable \
					._big_json_ints("[" + raw.trim_prefix("+")
						+ "]").is_empty()
					or _canonical_big_int(raw)):
				if _store_slot(issues, counters):
					issues.append("Cell %s holds integer %s " \
							% [_cell_ref(col_idx, row_idx + 1),
								DatumText._bounded_text(raw)]
						+ "past the exact number range; " \
						+ "imported as exact text")
				return [raw, ""]
			if vtype == "percentage":
				counters.percent_cells = int(counters.get(
					"percent_cells", 0)) + 1
			elif vtype == "currency":
				counters.currency_cells = int(counters.get(
					"currency_cells", 0)) + 1
			return [float(parsed.value), ""]
		"date":
			var raw_date := str(attrs.get(
				"office:date-value", ""))
			if raw_date == "":
				return [text, ""]
			counters.date_cells = int(counters.get(
				"date_cells", 0)) + 1
			return [raw_date.replace("T", " "), ""]
		"time":
			var raw_time := str(attrs.get(
				"office:time-value", ""))
			if raw_time == "":
				return [text, ""]
			counters.date_cells = int(counters.get(
				"date_cells", 0)) + 1
			return [_ods_time_text(raw_time), ""]
		"boolean":
			var raw_bool := str(attrs.get(
				"office:boolean-value", "")).to_lower()
			if raw_bool == "true":
				return [true, ""]
			if raw_bool == "false":
				return [false, ""]
			counters.bad_bool = int(counters.get(
				"bad_bool", 0)) + 1
			return [false, "bool cell holds no true/false"]
		"string", "":
			if formula != "" and text == "" \
					and vtype == "":
				counters.formula_nocache = int(counters.get(
					"formula_nocache", 0)) + 1
				return ["", "formula cell has no cached value"]
			return [text, ""]
		_:
			counters.unknown_type = int(counters.get(
				"unknown_type", 0)) + 1
			var names: Array = counters.get(
				"unknown_type_names", [])
			var bounded := DatumText._bounded_text(vtype)
			if not names.has(bounded) and names.size() < 8:
				names.append(bounded)
			counters["unknown_type_names"] = names
			return ["", "cell has unknown type '%s'" % bounded]

## content.xml -> {error, sheets:[{name, state, grid,
## counters}], feature issues}. Repeated rows/columns are
## how LibreOffice spells the empty tail of a sheet
## (number-rows-repeated="1048576"): empty repeats advance
## the index without materializing, non-empty repeats copy
## under the same cell/row/column caps as XLSX.
static func _ods_parse(content: PackedByteArray) -> Dictionary:
	if not _is_valid_utf8(content):
		return {"error": "Corrupt OpenDocument spreadsheet: " \
			+ "content.xml is not valid UTF-8; refusing a " \
			+ "partial import"}
	var ent := _xml_entity_error(content, "content.xml", "ODS")
	if ent != "":
		return {"error": ent}
	var decl := _xml_decl_error(content, "content.xml", "ODS")
	if decl != "":
		return {"error": decl}
	var sheets: Array = []
	var seen_names := {}
	var parser := _xml_parser(content)
	var xml := _xml_state()
	var read_err := OK
	var in_spreadsheet := 0
	var sheet: Dictionary = {}
	var counters: Dictionary = {}
	var rows: Dictionary = {}
	var row_idx := 0
	var def_col := 0
	var in_row := false
	var row_repeat := 1
	var row_hidden := false
	var row_cells: Array = []  # [col_idx, value, refused]
	var col_idx := 0
	var in_cell := false
	var cell_covered := false
	var cell_attrs: Dictionary = {}
	var cell_repeat := 1
	var cell_paras: Array = []
	var para := ""
	var in_para := 0
	var in_annotation := 0
	var total_cells := 0
	var named_ranges := 0
	var validations := 0
	var cond_formats := 0
	while true:
		read_err = parser.read()
		if read_err != OK:
			break
		var kind := parser.get_node_type()
		var node_name := parser.get_node_name() \
			if kind == XMLParser.NODE_ELEMENT \
			or kind == XMLParser.NODE_ELEMENT_END else ""
		_xml_track(xml, parser, kind, node_name)
		if kind == XMLParser.NODE_TEXT \
				or kind == XMLParser.NODE_CDATA:
			if in_cell and in_para > 0 \
					and in_annotation == 0:
				para += parser.get_node_data()
			continue
		if kind == XMLParser.NODE_ELEMENT_END:
			var end_node := _local(node_name)
			if end_node == "spreadsheet" \
					and in_spreadsheet > 0:
				in_spreadsheet -= 1
			elif end_node == "annotation" \
					and in_annotation > 0:
				in_annotation -= 1
			elif end_node == "p" and in_cell and in_para > 0:
				in_para -= 1
				if in_annotation == 0:
					cell_paras.append(para)
				para = ""
			elif (end_node == "table-cell" \
					or end_node == "covered-table-cell") \
					and in_cell:
				in_cell = false
				var text := "\n".join(cell_paras)
				if cell_covered:
					col_idx += cell_repeat
				else:
					var judged := _ods_cell_value(
						cell_attrs, text, counters,
						sheet.issues, col_idx, row_idx)
					var value: Variant = judged[0]
					if value is String \
							and value.length() \
								> MAX_CELL_CHARS:
						if _store_slot(sheet.issues,
								counters):
							sheet.issues.append(
								"Cell %s holds %d " \
									% [_cell_ref(col_idx,
										row_idx + 1),
										value.length()]
								+ "characters, past the %d-" \
									% MAX_CELL_CHARS
								+ "character cell limit; " \
								+ "truncated on import")
						value = value.left(MAX_CELL_CHARS)
					if not (value is String and value == "") \
							or str(judged[1]) != "":
						for k in cell_repeat:
							row_cells.append([col_idx + k,
								value, str(judged[1])])
					col_idx += cell_repeat
			elif end_node == "table-row" and in_row:
				in_row = false
				if row_cells.is_empty():
					# Empty repeats: one marker row at
					# most, so skipped-empty counting
					# sees the gap without a million
					# dictionaries for the sheet tail.
					if row_idx < MAX_ROWS \
							and not rows.has(row_idx):
						rows[row_idx] = {}
					row_idx += row_repeat
				else:
					if row_hidden:
						counters.hidden_rows = int(
							counters.get("hidden_rows", 0)) \
							+ row_repeat
					for r in row_repeat:
						if row_idx >= MAX_ROWS:
							counters.out_of_grid = int(
								counters.get(
									"out_of_grid", 0)) \
								+ row_cells.size()
							row_idx += 1
							continue
						var row: Dictionary = {}
						for cell in row_cells:
							var ci := int(cell[0])
							total_cells += 1
							if ci >= MAX_COLS:
								counters.out_of_grid = int(
									counters.get(
										"out_of_grid", 0)) + 1
								continue
							row[ci] = cell[1]
							if str(cell[2]) != "":
								_mark_refused_cell(counters,
									row_idx, ci, str(cell[2]))
						rows[row_idx] = row
						row_idx += 1
				row_cells = []
			elif end_node == "table" \
					and not sheet.is_empty() \
					and in_spreadsheet > 0:
				sheet["grid"] = {"rows": rows,
					"counters": counters}
				sheets.append(sheet)
				sheet = {}
			continue
		if kind != XMLParser.NODE_ELEMENT:
			continue
		var node := _local(node_name)
		var empty_el := parser.is_empty()
		if node == "spreadsheet":
			if not empty_el:
				in_spreadsheet += 1
			continue
		if node == "named-expression" \
				or node == "database-range":
			named_ranges += 1
			continue
		if node == "data-validation":
			validations += 1
			continue
		if node == "conditional-format":
			cond_formats += 1
			continue
		if in_spreadsheet == 0:
			continue
		if node == "table" and sheet.is_empty():
			var attrs := _attrs(parser)
			var sheet_name := str(attrs.get("table:name",
				attrs.get("name", "")))
			if sheet_name == "":
				return {"error": "Corrupt OpenDocument " \
					+ "spreadsheet: a sheet has no name; " \
					+ "refusing a partial import"}
			if seen_names.has(DatumText._identity_key(
					sheet_name)):
				return {"error": "Corrupt OpenDocument " \
					+ "spreadsheet: duplicate sheet name " \
					+ "'%s'; refusing to guess which sheet " \
						% DatumText._bounded_text(sheet_name)
					+ "is real"}
			seen_names[DatumText._identity_key(sheet_name)] = true
			counters = {"refused_cells": {},
				"suppressed_issues": 0}
			rows = {}
			row_idx = 0
			def_col = 0
			sheet = {"name": sheet_name, "state": "visible",
				"issues": [], "counters": counters}
			if empty_el:
				sheet["grid"] = {"rows": rows,
					"counters": counters}
				sheets.append(sheet)
				sheet = {}
			continue
		if sheet.is_empty():
			continue
		if node == "table-column":
			var attrs := _attrs(parser)
			var rep := maxi(_bounded_int(str(attrs.get(
				"table:number-columns-repeated", "1")), 1), 1)
			if str(attrs.get("table:visibility", "")) \
					in ["collapse", "filter"]:
				var spans: Array = counters.get(
					"hidden_cols", [])
				spans.append([def_col, def_col + rep - 1])
				counters["hidden_cols"] = spans
			def_col += rep
		elif node == "table-row" and not in_row:
			var attrs := _attrs(parser)
			row_repeat = maxi(_bounded_int(str(attrs.get(
				"table:number-rows-repeated", "1")), 1), 1)
			row_hidden = str(attrs.get(
				"table:visibility", "")) \
				in ["collapse", "filter"]
			row_cells = []
			col_idx = 0
			if empty_el:
				if row_idx < MAX_ROWS \
						and not rows.has(row_idx):
					rows[row_idx] = {}
				row_idx += row_repeat
			else:
				in_row = true
		elif (node == "table-cell" \
				or node == "covered-table-cell") \
				and in_row and not in_cell:
			cell_attrs = _attrs(parser)
			cell_covered = node == "covered-table-cell"
			cell_repeat = maxi(_bounded_int(str(
				cell_attrs.get(
					"table:number-columns-repeated", "1")),
				1), 1)
			var spanned := maxi(_bounded_int(str(
				cell_attrs.get(
					"table:number-columns-spanned", "1")),
				1), 1) * maxi(_bounded_int(str(
				cell_attrs.get(
					"table:number-rows-spanned", "1")),
				1), 1)
			if spanned > 1 and not cell_covered:
				counters.merged = int(counters.get(
					"merged", 0)) + 1
			cell_paras = []
			para = ""
			in_para = 0
			if empty_el:
				if cell_covered:
					col_idx += cell_repeat
				else:
					var judged := _ods_cell_value(
						cell_attrs, "", counters,
						sheet.issues, col_idx, row_idx)
					if not (judged[0] is String \
							and judged[0] == "") \
							or str(judged[1]) != "":
						for k in cell_repeat:
							row_cells.append([col_idx + k,
								judged[0], str(judged[1])])
					col_idx += cell_repeat
			else:
				in_cell = true
		elif in_cell and node == "p" and not empty_el:
			in_para += 1
			para = ""
		elif in_cell and node == "annotation" \
				and not empty_el:
			in_annotation += 1
			counters.comments = int(counters.get(
				"comments", 0)) + 1
		elif in_cell and node == "a":
			var attrs := _attrs(parser)
			var href := str(attrs.get("xlink:href", ""))
			if href != "" and not href.begins_with("#"):
				counters.hyperlinks = int(counters.get(
					"hyperlinks", 0)) + 1
				if str(counters.get(
						"first_link", "")) == "":
					counters["first_link"] = href
		elif in_cell and node == "s":
			if in_para > 0 and in_annotation == 0:
				var attrs := _attrs(parser)
				var n := maxi(_bounded_int(str(attrs.get(
					"text:c", "1")), 1), 1)
				para += " ".repeat(mini(n, 4096))
		elif in_cell and node == "tab":
			if in_para > 0 and in_annotation == 0:
				para += "\t"
		elif in_cell and node == "line-break":
			if in_para > 0 and in_annotation == 0:
				para += "\n"
		elif node == "frame" or node == "image":
			counters.drawings = int(counters.get(
				"drawings", 0)) + 1
		if total_cells > MAX_CELLS:
			return {"error": "OpenDocument spreadsheet " \
				+ "holds more than %d cells; refusing " \
					% MAX_CELLS
				+ "to import it"}
	var xml_err := _xml_finish(xml, read_err,
		"content.xml", "ODS")
	if xml_err != "":
		return {"error": xml_err}
	if sheets.is_empty():
		return {"error": "OpenDocument spreadsheet lists " \
			+ "no sheets"}
	return {"error": "", "sheets": sheets,
		"named_ranges": named_ranges,
		"validations": validations,
		"cond_formats": cond_formats}

## Counter summaries for the picked ODS sheet, worded like
## the XLSX ones so both spreadsheet doors report alike.
static func _ods_counter_issues(counters: Dictionary,
		rows: Dictionary) -> Array:
	var issues: Array = []
	var n := 0
	n = int(counters.get("error_cells", 0))
	if n > 0:
		issues.append("%d error %s imported empty" \
			% [n, DatumText.plural(n, "cell", "cells")])
	n = int(counters.get("formula_nocache", 0))
	if n > 0:
		issues.append("%d formula %s had no cached value; " \
				% [n, DatumText.plural(n, "cell", "cells")]
			+ "imported empty")
	n = int(counters.get("bad_bool", 0))
	if n > 0:
		issues.append("%d bool %s held no true/false; " \
				% [n, DatumText.plural(n, "cell", "cells")]
			+ "imported as false")
	n = int(counters.get("unknown_type", 0))
	if n > 0:
		issues.append("%d %s had an unknown type (%s); " \
				% [n, DatumText.plural(n, "cell", "cells"),
					", ".join(counters.get(
						"unknown_type_names", []))]
			+ "imported empty")
	n = int(counters.get("out_of_grid", 0))
	if n > 0:
		issues.append("%d %s sat past the sheet grid; " \
				% [n, DatumText.plural(n, "cell", "cells")]
			+ "dropped")
	n = int(counters.get("merged", 0))
	if n > 0:
		issues.append("%d merged %s imported as their " \
				% [n, DatumText.plural(n, "range", "ranges")]
			+ "top-left value only")
	n = int(counters.get("percent_cells", 0))
	if n > 0:
		issues.append("%d percent-formatted %s imported " \
				% [n, DatumText.plural(n, "cell", "cells")]
			+ "as their stored fraction (50% -> 0.5)")
	n = int(counters.get("currency_cells", 0))
	if n > 0:
		issues.append("%d currency %s imported as plain " \
				% [n, DatumText.plural(n, "cell", "cells")]
			+ "numbers (currency symbol dropped)")
	n = int(counters.get("date_cells", 0))
	if n > 0:
		issues.append("%d date/time %s imported as ISO text" \
			% [n, DatumText.plural(n, "cell", "cells")])
	n = int(counters.get("hidden_rows", 0))
	if n > 0:
		issues.append("%d hidden %s imported too " \
				% [n, DatumText.plural(n, "row", "rows")]
			+ "(filtered/hidden rows are not skipped)")
	var hidden_col_count := 0
	if not (counters.get("hidden_cols", []) as Array) \
			.is_empty():
		var max_col := -1
		for r_idx in rows:
			for c_idx in rows[r_idx]:
				max_col = maxi(max_col, int(c_idx))
		var counted := {}
		for span in counters.hidden_cols:
			for c in range(maxi(int(span[0]), 0),
					mini(int(span[1]), max_col) + 1):
				if not counted.has(c):
					counted[c] = true
					hidden_col_count += 1
	if hidden_col_count > 0:
		issues.append("%d hidden %s imported too " \
				% [hidden_col_count,
					DatumText.plural(hidden_col_count,
						"column", "columns")]
			+ "(hidden columns are not skipped)")
	n = int(counters.get("hyperlinks", 0))
	if n > 0:
		var target := str(counters.get("first_link", ""))
		issues.append("%d hyperlink %s imported as display " \
				% [n, DatumText.plural(n, "cell", "cells")]
			+ "text only; link targets are not carried" \
			+ (" (first: %s)" % DatumText._bounded_text(target)
				if target != "" else ""))
	n = int(counters.get("comments", 0))
	if n > 0:
		issues.append("%d cell %s not carried on import" \
			% [n, DatumText.plural(n, "comment", "comments")])
	n = int(counters.get("drawings", 0))
	if n > 0:
		issues.append("Drawings/images not carried on import")
	if int(counters.get("suppressed_issues", 0)) > 0:
		issues.append("%d more cell %s not listed " \
				% [int(counters.suppressed_issues),
					DatumText.plural(
						int(counters.suppressed_issues),
						"issue", "issues")]
			+ "individually")
	return issues

## Schema JSON from an already-read grid (the ODS schema
## sheet; _read_schema_sheet is the XLSX reader + this).
static func _schema_text_from_grid(grid: Dictionary,
		issues: Array) -> String:
	var rows: Dictionary = grid.rows
	var magic := ""
	if rows.has(0) and rows[0].has(0):
		magic = str(rows[0][0]).strip_edges()
	if magic != SCHEMA_MAGIC:
		if magic.begins_with("#datum-schema:v"):
			issues.append("Schema sheet is format %s, " \
					% magic.trim_prefix("#datum-schema:")
				+ "which this build cannot read; imported " \
				+ "from the header only (constraints not " \
				+ "carried)")
		else:
			issues.append("Sheet '%s' is not a Datum schema " \
					% SCHEMA_SHEET
				+ "sheet; imported from the header only")
		return ""
	var chunks := PackedStringArray()
	var row_idx := 1
	while rows.has(row_idx) and rows[row_idx].has(0):
		chunks.append(str(rows[row_idx][0]))
		row_idx += 1
	if chunks.is_empty():
		issues.append("Schema sheet carries no schema JSON; " \
			+ "imported from the header only")
		return ""
	for ri in rows.keys():
		if int(ri) > row_idx and rows[ri].has(0) \
				and str(rows[ri][0]) != "":
			issues.append("Schema sheet has schema rows " \
				+ "after a gap; only the rows before the " \
				+ "gap were read")
			break
	return "".join(chunks)

static func _ods_import(content: PackedByteArray,
		p_name: String, options: Dictionary) -> Dictionary:
	var parsed := _ods_parse(content)
	if str(parsed.error) != "":
		return _import_fail(str(parsed.error))
	var sheets: Array = parsed.sheets
	var data_sheets: Array = []
	var schema_sheet: Dictionary = {}
	for s in sheets:
		if DatumText._identity_key(str(s.name)) == SCHEMA_SHEET:
			schema_sheet = s
		else:
			data_sheets.append(s)
	if data_sheets.is_empty():
		return _import_fail("OpenDocument spreadsheet has " \
			+ "no data sheet")
	var want_sheet: Variant = options.get("sheet")
	if (want_sheet is String or want_sheet is StringName) \
			and str(want_sheet) == "":
		return _import_fail("options.sheet is empty; name a " \
			+ "sheet or pass an index")
	if want_sheet != null and not (want_sheet is int
			or want_sheet is String
			or want_sheet is StringName):
		return _import_fail("options.sheet must be a sheet " \
			+ "name or index, got %s" \
				% type_string(typeof(want_sheet)))
	var issues: Array = []
	var picked := _pick_sheet(data_sheets, want_sheet, issues)
	if picked.is_empty():
		return _import_fail("No such sheet: %s (sheets: %s)" \
			% [DatumText._bounded_text(str(want_sheet)),
				_bounded_name_list(data_sheets.map(
					func(s): return str(s.name)))])
	if data_sheets.size() > 1 and not options.has("sheet"):
		var others: Array = []
		for s in data_sheets:
			if s != picked:
				others.append(str(s.name))
		issues.append("Workbook has %d data sheets; " \
				% data_sheets.size()
			+ "imported '%s' (ignored: %s; pass " \
				% [DatumText._bounded_text(str(picked.name)),
					_bounded_name_list(others)]
			+ "options.sheet to choose)")
	issues.append_array(picked.issues)
	var grid: Dictionary = picked.grid
	var built := _grid_to_table(grid, p_name, issues)
	if str(built.error) != "":
		return _import_fail(str(built.error), issues)
	var t: DatumTable = built.table
	if not schema_sheet.is_empty():
		var schema_issues: Array = []
		schema_issues.append_array(schema_sheet.issues)
		var schema_text := _schema_text_from_grid(
			schema_sheet.grid, schema_issues)
		for sub in schema_issues:
			issues.append("Schema sheet: " + str(sub))
		if schema_text != "":
			issues.append_array(_apply_schema(t, schema_text,
				p_name, built.header_specs))
			var filled: Dictionary = built.get(
				"default_filled", {})
			for col_name in filled:
				var col := t._live_column(str(col_name))
				if col.is_empty():
					continue
				var dv = _column_default(col)
				for row_i in filled[col_name]:
					if int(row_i) < t.rows.size():
						t.rows[int(row_i)].values[
							str(col_name)] = _copy_value(dv)
	issues.append_array(_ods_counter_issues(
		picked.counters, grid.rows))
	if int(parsed.named_ranges) > 0:
		issues.append("%d named %s / database %s not " \
				% [int(parsed.named_ranges),
					DatumText.plural(int(parsed.named_ranges),
						"range", "ranges"),
					DatumText.plural(int(parsed.named_ranges),
						"range", "ranges")]
			+ "carried on import")
	if int(parsed.validations) > 0:
		issues.append("%d data %s ignored on import " \
				% [int(parsed.validations),
					DatumText.plural(int(parsed.validations),
						"validation", "validations")]
			+ "(dropdown/constraint rules are not carried)")
	if int(parsed.cond_formats) > 0:
		issues.append("%d conditional-formatting %s " \
				% [int(parsed.cond_formats),
					DatumText.plural(int(parsed.cond_formats),
						"rule", "rules")]
			+ "ignored on import")
	issues.append_array(t.validate())
	return {"ok": issues.is_empty(), "error": "",
		"table": t, "issues": _cap_issues(issues),
		"sheet": str(picked.name),
		"sheets": sheets.map(func(s): return str(s.name)),
		"inferred": built.inferred,
		"rows_imported": t.row_count(),
		"skipped_empty_rows": grid.skipped_empty_rows,
		"synthesized_ids": bool(built.get(
			"synthesized_ids", false))}

static func _pick_sheet(data_sheets: Array, want: Variant,
		issues: Array, active_name: String = "") -> Dictionary:
	if want is int:
		return data_sheets[want] \
			if want >= 0 and want < data_sheets.size() else {}
	if (want is String or want is StringName) and str(want) != "":
		for s in data_sheets:
			if str(s.name) == str(want):
				return s
		for s in data_sheets:
			if DatumText._identity_key(str(s.name)) == DatumText._identity_key(str(want)):
				return s
		return {}
	# Default: the sheet Excel was showing (activeTab) when
	# it is a visible data sheet, else first visible.
	if active_name != "":
		for s in data_sheets:
			if str(s.name) == active_name \
					and str(s.get("state", "visible")) \
						== "visible":
				return s
	for s in data_sheets:
		if str(s.get("state", "visible")) == "visible":
			return s
	issues.append("Every data sheet is hidden; imported '%s'"
		% str(data_sheets[0].name))
	return data_sheets[0]

## Parts import reads from a workbook package. The picked
## sheet's rels and the comment parts ride along so dropped
## hyperlink targets / cell comments can be named instead
## of silently lost; they are only decompressed when the
## picked sheet actually references them (wanted, below).
static func _is_import_part(name: String) -> bool:
	return name == "xl/workbook.xml" \
		or name == "xl/workbook.bin" \
		or name == "xl/_rels/workbook.xml.rels" \
		or name == "xl/sharedStrings.xml" \
		or name == "xl/styles.xml" \
		or (name.begins_with("xl/worksheets/")
			and name.ends_with(".xml")) \
		or (name.begins_with("xl/worksheets/_rels/")
			and name.ends_with(".rels")) \
		or (name.begins_with("xl/comments")
			and name.ends_with(".xml")) \
		or (name.begins_with("xl/threadedComments/")
			and name.ends_with(".xml")) \
		or (name.begins_with("xl/tables/")
			and name.ends_with(".xml")) \
		or (name.begins_with("xl/drawings/")
			and name.ends_with(".xml")) \
		or name.begins_with("xl/media/") \
		or (name.begins_with("xl/externalLinks/")
			and name.ends_with(".xml")) \
		or (name.begins_with("xl/pivotTables/")
			and name.ends_with(".xml")) \
		or (name.begins_with("xl/charts/")
			and name.ends_with(".xml"))

## {error, entries, found}: entries is [[normalized_name,
## declared_uncompressed_size], …] from the zip central directory.
## found=false when no end-of-central-directory record sits in the tail
## window (not a zip at all; the reader then gives the "not a readable zip"
## refusal). error is set when a directory record IS there but its central
## directory cannot be parsed (or holds past MAX_ZIP_ENTRIES entries): the
## caller refuses instead of decompressing unchecked — trailing garbage
## after the record would otherwise fail the exact-EOF check, skip the
## declared-size pre-check entirely, and let ZIPReader (which scans for the
## record) decompress a zip bomb past the 256 MB cap. Names are normalized
## like the reader loop normalizes them; a non-UTF-8 name rides as "" (it
## can never name an import part, but still counts).
static func _zip_declared_sizes(bytes: PackedByteArray) -> Dictionary:
	var n := bytes.size()
	if n < 22:
		return {"error": "", "entries": [], "found": false}
	# Candidate EOCD offsets in the tail window: the record
	# plus its comment (up to 64 KB) plus up to 1 MB of
	# trailing garbage a reader might scan past. A signature
	# inside the comment or the garbage is a false candidate;
	# candidates are tried last-first and the first whose
	# central directory actually parses wins.
	var floor_at := maxi(0, n - 22 - 65535 - 1048576)
	var candidates: Array = []
	var scan := floor_at
	while scan < n - 3:
		var at := bytes.find(0x50, scan)
		if at < 0 or at > n - 22:
			break
		if bytes[at + 1] == 0x4B and bytes[at + 2] == 5 \
				and bytes[at + 3] == 6 \
				and at + 22 + bytes.decode_u16(at + 20) <= n:
			candidates.append(at)
		scan = at + 1
	if candidates.is_empty():
		return {"error": "", "entries": [], "found": false}
	var over_cap := false
	var tried := 0
	for ci in range(candidates.size() - 1, -1, -1):
		tried += 1
		if tried > 64:
			break
		var parsed := _parse_central_directory(
			bytes, int(candidates[ci]))
		if bool(parsed.get("over_cap", false)):
			over_cap = true
		if str(parsed.get("error", "")) == "":
			return {"error": "", "entries": parsed.entries,
				"found": true}
	if over_cap:
		return {"error": "Workbook package holds more than " \
			+ "%d zip entries; refusing to import it" \
				% MAX_ZIP_ENTRIES,
			"entries": [], "found": true}
	return {"error": "Corrupt XLSX: the zip central " \
		+ "directory cannot be read, so part sizes cannot " \
		+ "be verified; refusing to decompress it unchecked",
		"entries": [], "found": true}

## One central directory at the EOCD offset `eocd`:
## {error, entries, over_cap}. error is "" only when every
## entry parsed and the directory ends at or before the
## record that points to it.
static func _parse_central_directory(bytes: PackedByteArray,
		eocd: int) -> Dictionary:
	var n := bytes.size()
	var fail := {"error": "unparseable", "entries": [],
		"over_cap": false}
	var count := bytes.decode_u16(eocd + 10)
	var cd_off := bytes.decode_u32(eocd + 16)
	if count == 0xFFFF or cd_off == 0xFFFFFFFF \
			or bytes.decode_u32(eocd + 12) == 0xFFFFFFFF:
		# ZIP64: locator (20 bytes) before the EOCD, record
		# at the locator's offset.
		if eocd < 20:
			return fail
		var loc := eocd - 20
		if bytes.decode_u32(loc) != 0x07064B50:
			return fail
		var rec := bytes.decode_u64(loc + 8)
		if rec < 0 or rec + 56 > n \
				or bytes.decode_u32(int(rec)) != 0x06064B50:
			return fail
		count = bytes.decode_u64(int(rec) + 32)
		cd_off = bytes.decode_u64(int(rec) + 48)
		if count < 0 or cd_off < 0:
			return fail
	if count > MAX_ZIP_ENTRIES:
		return {"error": "over cap", "entries": [],
			"over_cap": true}
	var out: Array = []
	var pos := int(cd_off)
	for e in count:
		if pos < 0 or pos + 46 > n or pos + 46 > eocd \
				or bytes.decode_u32(pos) != 0x02014B50:
			return fail
		var usize := bytes.decode_u32(pos + 24)
		var nlen := bytes.decode_u16(pos + 28)
		var elen := bytes.decode_u16(pos + 30)
		var clen := bytes.decode_u16(pos + 32)
		if pos + 46 + nlen + elen + clen > n:
			return fail
		if usize == 0xFFFFFFFF:
			# ZIP64 extra field carries the real size first.
			usize = -1
			var extra := pos + 46 + nlen
			var extra_end := extra + elen
			while extra + 4 <= extra_end:
				var field_id := bytes.decode_u16(extra)
				var field_len := bytes.decode_u16(extra + 2)
				if extra + 4 + field_len > extra_end:
					return fail
				if field_id == 0x0001 and field_len >= 8:
					usize = bytes.decode_u64(extra + 4)
					break
				extra += 4 + field_len
			if usize < 0:
				usize = MAX_PART_BYTES + 1
		var name_bytes := bytes.slice(pos + 46, pos + 46 + nlen)
		var name := ""
		if DatumIO._is_valid_utf8(name_bytes):
			name = name_bytes.get_string_from_utf8() \
				.replace("\\", "/")
			while name.begins_with("./") or name.begins_with("/"):
				name = name.trim_prefix("./").trim_prefix("/")
		out.append([name, usize])
		pos += 46 + nlen + elen + clen
	if pos > eocd:
		return fail
	return {"error": "", "entries": out, "over_cap": false}

## Open the zip and read the parts import needs into
## memory: names_only reads workbook+rels only (sheet
## listing / picking), a non-empty wanted set reads only
## those import parts (picked + schema sheets, shared
## strings, styles), otherwise every import part.
## Unread import parts get empty placeholders so part
## existence checks still work. ZIPReader has no
## open_buffer, so bytes go through a temp file.
## {error, parts, sheets:[{name,state,part}], date1904}
static func _open_workbook(bytes: PackedByteArray,
		names_only: bool = false,
		wanted: Dictionary = {}) -> Dictionary:
	if bytes.is_empty():
		return {"error": "File is empty"}
	# Declared-size pre-check: read_file allocates the
	# central directory's uncompressed size before the
	# total cap below can refuse, so one crafted part
	# declaring gigabytes attempted that allocation on
	# import. Sum the declared sizes of the parts this
	# open would read and refuse past the cap first.
	# A directory record that cannot be parsed refuses by
	# name (see _zip_declared_sizes): decompressing first
	# and capping after is exactly the zip-bomb hole.
	var declared_res := _zip_declared_sizes(bytes)
	if str(declared_res.error) != "":
		return {"error": str(declared_res.error)}
	var declared: Array = declared_res.entries
	if not declared.is_empty():
		var declared_total := 0
		for entry in declared:
			var entry_name := str(entry[0])
			if not _is_import_part(entry_name):
				continue
			if names_only and entry_name != "xl/workbook.xml" \
					and entry_name \
						!= "xl/_rels/workbook.xml.rels":
				continue
			if not wanted.is_empty() \
					and not wanted.has(entry_name):
				continue
			declared_total += int(entry[1])
			if declared_total > MAX_PART_BYTES:
				return {"error": "Workbook parts past the %d MB cap "
					% (MAX_PART_BYTES / 1048576)
					+ "(part '%s' declared %d MB uncompressed; "
					% [DatumText._bounded_text(entry_name),
						int(entry[1]) / 1048576]
					+ "refusing to decompress it)"}
	# Unused-candidate temp (DatumIO's rule), like _zip_parts:
	# staging through a planted symlink overwrote its target
	# with the imported bytes, then deleted the link.
	var tmp := DatumIO._atomic_temp_unused(
		"user://datum_xlsx_in.tmp", false)
	var f := FileAccess.open(tmp, FileAccess.WRITE) \
		if tmp != "" else null
	if f == null:
		return {"error": "Could not stage the file for reading"}
	if not DatumIO._store_all(f, bytes):
		f.close()
		DirAccess.remove_absolute(tmp)
		return {"error": "Could not stage the file for reading"}
	f.close()
	var reader := ZIPReader.new()
	var open_err := reader.open(tmp)
	if open_err != OK:
		DirAccess.remove_absolute(tmp)
		return {"error": "Not an XLSX file (not a readable zip)"}
	var parts := {}
	var total := 0
	var seen_parts := {}
	var reader_files := reader.get_files()
	if reader_files.size() > MAX_ZIP_ENTRIES:
		reader.close()
		DirAccess.remove_absolute(tmp)
		return {"error": "Workbook package holds more than " \
			+ "%d zip entries; refusing to import it" \
				% MAX_ZIP_ENTRIES}
	for entry in reader_files:
		var name := str(entry).replace("\\", "/")
		# Some writers spell entries "./xl/workbook.xml" or
		# "/xl/workbook.xml"; those are the same parts.
		while name.begins_with("./") or name.begins_with("/"):
			name = name.trim_prefix("./").trim_prefix("/")
		if name == "" or name.ends_with("/"):
			continue  # directory entries carry no data
		if seen_parts.has(name):
			# A duplicated part: read_file returns one copy
			# and which one wins is zip-reader luck, so the
			# package is corrupt, named — never a silent
			# import from an arbitrary copy.
			reader.close()
			DirAccess.remove_absolute(tmp)
			return {"error": "Corrupt XLSX: duplicated part " \
				+ "'%s' in the package; refusing to guess " % DatumText._bounded_text(name) \
				+ "which copy is real"}
		seen_parts[name] = true
		if not _is_import_part(name):
			continue
		if (names_only and name != "xl/workbook.xml" \
				and name != "xl/_rels/workbook.xml.rels") \
				or (not wanted.is_empty() \
					and not wanted.has(name)):
			# Placeholder: sheet-part existence/guessing below
			# still works, the bytes are never read.
			parts[name] = PackedByteArray()
			continue
		var data := reader.read_file(entry)
		total += data.size()
		if total > MAX_PART_BYTES:
			reader.close()
			DirAccess.remove_absolute(tmp)
			return {"error": "Workbook parts past the %d MB cap"
				% (MAX_PART_BYTES / 1048576)}
		parts[name] = data
	reader.close()
	DirAccess.remove_absolute(tmp)
	if not parts.has("xl/workbook.xml"):
		if parts.has("xl/workbook.bin"):
			return {"error": "This is a binary Excel " \
				+ "workbook (.xlsb), which Datum cannot " \
				+ "read; open it in Excel/LibreOffice " \
				+ "and save it as .xlsx or .ods, then " \
				+ "import that"}
		return {"error": "Not an XLSX file (no xl/workbook.xml)"}
	var wb: PackedByteArray = parts["xl/workbook.xml"]
	var rels := {}
	if parts.has("xl/_rels/workbook.xml.rels"):
		if not _is_valid_utf8(parts["xl/_rels/workbook.xml.rels"]):
			return {"error": "Corrupt XLSX: xl/_rels/workbook.xml.rels "
				+ "is not valid UTF-8; refusing a partial import"}
		var rels_ent := _xml_entity_error(
			parts["xl/_rels/workbook.xml.rels"],
			"xl/_rels/workbook.xml.rels")
		if rels_ent != "":
			return {"error": rels_ent}
		var rels_decl := _xml_decl_error(
			parts["xl/_rels/workbook.xml.rels"],
			"xl/_rels/workbook.xml.rels")
		if rels_decl != "":
			return {"error": rels_decl}
		var parser := _xml_parser(
			parts["xl/_rels/workbook.xml.rels"])
		var xml := _xml_state()
		var read_err := OK
		while true:
			read_err = parser.read()
			if read_err != OK:
				break
			var kind := parser.get_node_type()
			var node_name := parser.get_node_name() \
				if kind == XMLParser.NODE_ELEMENT \
					or kind == XMLParser.NODE_ELEMENT_END else ""
			_xml_track(xml, parser, kind, node_name)
			if kind == XMLParser.NODE_ELEMENT \
					and _local(node_name) == "Relationship":
				var attrs := _attrs(parser)
				var rel_id := str(attrs.get("Id", ""))
				if rel_id != "" and rels.has(rel_id):
					# Later silently won; which sheet a name
					# resolves to was package-order luck.
					return {"error": "Corrupt XLSX: duplicate "
						+ "relationship Id '%s' in " % DatumText._bounded_text(rel_id)
						+ "xl/_rels/workbook.xml.rels; refusing "
						+ "to guess which target is real"}
				# Type/TargetMode decide what a <sheet>
				# actually is: a chart/dialog/macro sheet
				# or an external target is not a data sheet,
				# however workbook.xml lists it beside them.
				rels[rel_id] = {
					"target": str(attrs.get("Target", "")),
					"type": str(attrs.get("Type", "")),
					"mode": str(attrs.get("TargetMode", ""))}
		var xml_err := _xml_finish(xml, read_err,
			"xl/_rels/workbook.xml.rels")
		if xml_err != "":
			return {"error": xml_err}
	if not _is_valid_utf8(wb):
		return {"error": "Corrupt XLSX: xl/workbook.xml "
			+ "is not valid UTF-8; refusing a partial import"}
	var wb_ent := _xml_entity_error(wb, "xl/workbook.xml")
	if wb_ent != "":
		return {"error": wb_ent}
	var wb_decl := _xml_decl_error(wb, "xl/workbook.xml")
	if wb_decl != "":
		return {"error": wb_decl}
	var sheets: Array = []
	var seen_sheet_names := {}
	var seen_sheet_rids := {}
	var seen_sheet_parts := {}
	var date1904 := false
	var active_tab := -1
	var defined_names: Array = []
	var defined_name_count := 0
	var in_sheets := 0
	var parser := _xml_parser(wb)
	var xml := _xml_state()
	var read_err := OK
	while true:
		read_err = parser.read()
		if read_err != OK:
			break
		var kind := parser.get_node_type()
		var node_name := parser.get_node_name() \
			if kind == XMLParser.NODE_ELEMENT \
				or kind == XMLParser.NODE_ELEMENT_END else ""
		_xml_track(xml, parser, kind, node_name)
		if kind == XMLParser.NODE_ELEMENT_END:
			if _local(node_name) == "sheets" and in_sheets > 0:
				in_sheets -= 1
			continue
		if kind != XMLParser.NODE_ELEMENT:
			continue
		var node := _local(node_name)
		var attrs := _attrs(parser)
		if node == "sheets" and not parser.is_empty():
			in_sheets += 1
		elif node == "workbookPr":
			date1904 = str(attrs.get("date1904", "")).to_lower() \
				in ["1", "true"]
		elif node == "definedName":
			# User defined names (TaxRate, ...) carry values
			# import does not bring; built-ins (_xlnm.Print_
			# Titles etc.) are Excel bookkeeping, not data.
			var dn_name := str(attrs.get("name", ""))
			if dn_name != "" and not dn_name.begins_with("_xlnm."):
				defined_name_count += 1
				if defined_names.size() < 8:
					defined_names.append(dn_name)
		elif node == "workbookView" and active_tab < 0:
			# The sheet Excel shows on open. A workbook saved viewing its
			# second sheet imported the first under an "ignored" issue,
			# though the user was looking at the second when they saved it.
			var at := str(attrs.get("activeTab", ""))
			if at.is_valid_int():
				active_tab = int(at)
		elif node == "sheet" and in_sheets > 0:
			# Only <sheet> inside <sheets> is a workbook sheet;
			# one elsewhere (definedNames, extLst) was counted
			# and could shadow / duplicate-refuse the real one.
			var rid := str(attrs.get("r:id",
				attrs.get("id", "")))
			var rel: Dictionary = rels.get(rid, {})
			var target := str(rel.get("target", ""))
			# What this <sheet> is, from its relationship:
			# only a worksheet carries cells. A chart sheet
			# listed first was counted a data sheet, picked
			# by default, and the import then failed on its
			# chartsheet part (never loaded) although a real
			# data sheet sat beside it; dialog/macro sheets
			# and external targets likewise. No type at all
			# keeps the old guess-a-worksheet fallback.
			var rel_type := str(rel.get("type", ""))
			var sheet_kind := "worksheet"
			if str(rel.get("mode", "")).to_lower() == "external":
				sheet_kind = "external"
			elif rel_type != "" \
					and not rel_type.ends_with("/worksheet") \
					and not rel_type.ends_with("xlWorksheet"):
				sheet_kind = rel_type.get_file().to_lower()
			var part := _resolve_part("xl", target)
			if target == "" \
					and (part == "" or not parts.has(part)):
				# Some writers omit rels targets we can guess:
				# sheetId order is the usual fallback. A target
				# that is present but resolves nowhere (an
				# external URL, a missing part) is not guessed
				# over: that imported whichever sheet sheetId
				# happened to name, ok=true, a sheet the
				# package never claimed for this name.
				var guess := "xl/worksheets/sheet%s.xml" \
					% str(attrs.get("sheetId", ""))
				part = guess if parts.has(guess) else part
			var sheet_name := str(attrs.get("name", ""))
			if sheet_name == "":
				# Excel sheet names are never empty; an unnamed
				# sheet imported ok=true yet could not be
				# picked by name (options.sheet="" refuses).
				return {"error": "Corrupt XLSX: empty sheet "
					+ "name in xl/workbook.xml; refusing a "
					+ "partial import"}
			# Excel sheet names are unique case-insensitively;
			# duplicates silently imported whichever came
			# first, even when options.sheet named it.
			if seen_sheet_names.has(DatumText._identity_key(sheet_name)):
				return {"error": "Corrupt XLSX: duplicate sheet "
					+ "name '%s' in xl/workbook.xml; refusing " % DatumText._bounded_text(sheet_name)
					+ "to guess which sheet is real"}
			seen_sheet_names[DatumText._identity_key(sheet_name)] = true
			if rid != "" and seen_sheet_rids.has(rid):
				return {"error": "Corrupt XLSX: duplicate sheet "
					+ "relationship '%s' in xl/workbook.xml" % DatumText._bounded_text(rid)}
			if rid != "":
				seen_sheet_rids[rid] = true
			# Two sheets resolving to one part (distinct
			# rIds, same target — or the schema sheet
			# aliased onto the data sheet): Excel must
			# repair that package, and which sheet's
			# identity the part carries is guesswork.
			if part != "" and seen_sheet_parts.has(part):
				return {"error": "Corrupt XLSX: sheets '%s' "
					% DatumText._bounded_text(
						str(seen_sheet_parts[part]))
					+ "and '%s' resolve to the same part '%s'; "
					% [DatumText._bounded_text(sheet_name),
						DatumText._bounded_text(part)]
					+ "refusing to guess which sheet is real"}
			if part != "":
				seen_sheet_parts[part] = sheet_name
			sheets.append({"name": sheet_name,
				"state": str(attrs.get("state", "visible")),
				"part": part, "kind": sheet_kind})
	var xml_err := _xml_finish(xml, read_err, "xl/workbook.xml")
	if xml_err != "":
		return {"error": xml_err}
	if sheets.is_empty():
		return {"error": "Workbook lists no sheets"}
	return {"error": "", "parts": parts,
		"sheets": sheets, "date1904": date1904,
		"active_tab": active_tab,
		"defined_names": defined_names,
		"defined_name_count": defined_name_count}

static func _resolve_part(base: String, target: String) -> String:
	if target == "":
		return ""
	target = target.replace("\\", "/").uri_decode()
	if target.begins_with("/"):
		return target.trim_prefix("/")
	var parts: Array = []
	for seg in (base + "/" + target).split("/"):
		if seg == "..":
			if not parts.is_empty():
				parts.remove_at(parts.size() - 1)
		elif seg != "." and seg != "":
			parts.append(seg)
	return "/".join(parts)

static func _read_part(book: Dictionary,
		part: String) -> PackedByteArray:
	return book.parts.get(part, PackedByteArray())

## True when bytes are well-formed UTF-8. Invalid bytes in a part would
## otherwise import as U+FFFD with engine Unicode spam and ok=true (a row id
## silently changed); the part is corrupt and refused by name instead.
## DatumIO's strict validator (the same rules this file's copy enforces) skips
## ASCII runs natively; probing bytes.find() for all 128 high values would
## scan a plain ASCII sheet part ~128 times (~95 ms per MB).
static func _is_valid_utf8(bytes: PackedByteArray) -> bool:
	return DatumIO._is_valid_utf8(bytes)

## "" when every entity reference in the part is one XML
## defines, else the corrupt-part refusal. Godot's parser
## is lenient: &nbsp; imported as the literal text "&nbsp;",
## &#0; as "&#0;", &#xD800; as U+FFFD — all ok=true, where
## Excel must repair the file. CDATA content is escaped by
## the expansion first, so a literal & there stays legal;
## comments are stripped before judging (a bare & is legal
## inside one). The regex only surfaces candidates that
## are not a predefined entity, so a sheet full of &amp;
## pays one native scan.
## "" when the part's XML declaration (if any) agrees
## with the UTF-8 bytes import actually read, else the
## corrupt-part refusal. A declaration claiming UTF-16
## (or a bogus encoding) over UTF-8 bytes imported
## ok=true; Excel must repair that package, and which
## encoding a stricter reader would honour is exactly
## the ambiguity the other corrupt-part refusals name.
## No declaration is fine (UTF-8 is the XML default).
static var _xml_decl_re: RegEx
static func _xml_decl_error(bytes: PackedByteArray,
		part_label: String, format: String = "XLSX") -> String:
	var at := 3 if bytes.size() >= 3 and bytes[0] == 0xEF \
		and bytes[1] == 0xBB and bytes[2] == 0xBF else 0
	var head := bytes.slice(at, mini(bytes.size(), at + 1024)) \
		.get_string_from_ascii()
	if not head.begins_with("<?xml"):
		return ""
	var end := head.find("?>")
	if end < 0:
		return ""  # truncated: the balance tracker names it
	if _xml_decl_re == null:
		_xml_decl_re = RegEx.new()
		if _xml_decl_re.compile(
				"encoding\\s*=\\s*([\"'])(.*?)\\1") != OK:
			_xml_decl_re = null
			return ""
	var m := _xml_decl_re.search(head.left(end))
	if m == null:
		return ""
	var declared := m.get_string(2).strip_edges()
	if declared.to_lower() in ["utf-8", "utf8"]:
		return ""
	return "Corrupt %s: %s declares encoding '%s' but " \
		% [format, part_label, DatumText._bounded_text(declared)] \
		+ "the part is read as UTF-8; refusing a partial import"

static var _xml_bad_entity_re: RegEx
static func _xml_entity_error(bytes: PackedByteArray,
		part_label: String, format: String = "XLSX") -> String:
	if bytes.find(0x26) < 0:  # '&'
		return ""
	var text := bytes.get_string_from_utf8()
	if text.contains("<![CDATA["):
		text = _xml_cdata_expanded(bytes).get_string_from_utf8()
	if text.contains("<!--"):
		var comment_re := RegEx.new()
		if comment_re.compile("(?s)<!--.*?-->") == OK:
			text = comment_re.sub(text, "", true)
	if _xml_bad_entity_re == null:
		_xml_bad_entity_re = RegEx.new()
		if _xml_bad_entity_re.compile(
				"&(?!(?:amp|lt|gt|quot|apos);"
				+ "|#(?:9|10|13);|#x(?:9|A|D);)") != OK:
			_xml_bad_entity_re = null
			return ""
	var pos := 0
	while true:
		var m := _xml_bad_entity_re.search(text, pos)
		if m == null:
			return ""
		var at := m.get_start()
		var semi := text.find(";", at + 1)
		var body := text.substr(at + 1, semi - at - 1) \
			if semi > at and semi - at <= 12 else ""
		var code := -1
		if body.begins_with("#x") and body.length() > 2 \
				and body.substr(2).is_valid_hex_number():
			code = body.substr(2).hex_to_int()
		elif body.begins_with("#") and body.length() > 1 \
				and body.substr(1).is_valid_int():
			code = body.substr(1).to_int() \
				if body.length() <= 8 else 0x110000
		if code == 9 or code == 10 or code == 13 \
				or (code >= 0x20 and code <= 0xD7FF) \
				or (code >= 0xE000 and code <= 0xFFFD) \
				or (code >= 0x10000 and code <= 0x10FFFF):
			pos = semi + 1
			continue
		return "Corrupt %s: %s XML holds an undefined or " \
			% [format, part_label] \
			+ "invalid entity reference '%s'; " \
			% DatumText._bounded_text(text.substr(at,
				mini(16, text.length() - at))) \
			+ "refusing a partial import"
	return ""

static func _xml_parser(bytes: PackedByteArray) -> XMLParser:
	var parser := XMLParser.new()
	# open_buffer on an empty part spams an engine ERROR; an
	# unopened parser reads as EOF and _xml_finish names the
	# missing root instead.
	if not bytes.is_empty():
		parser.open_buffer(_xml_ws_text_expanded(
			_xml_cdata_expanded(bytes)))
	return parser

## Whitespace-only <t> text rewritten as character
## references. Godot's XMLParser drops whitespace-only text
## nodes entirely, so an Excel-authored " " / tab / newline
## cell (inline string or shared string, xml:space="preserve"
## and all) imported as "" with ok=true. Our own export
## already writes references; this keeps other writers'
## literal whitespace exact too. Only <t> runs are touched —
## indentation between elements stays dropped, as before.
## A native-find gate keeps the regex off parts that cannot
## match (ungated, it doubled a 10k-row import; gated, the
## import measured at parity with the base, shared VM).
static var _xml_ws_t_re: RegEx
static func _xml_ws_text_expanded(bytes: PackedByteArray) -> PackedByteArray:
	if _xml_ws_t_re == null:
		_xml_ws_t_re = RegEx.new()
		if _xml_ws_t_re.compile(
				"<(?:[A-Za-z_][\\w.-]*:)?t(?:\\s[^>]*)?>"
				+ "[ \\t\\n]+</(?:[A-Za-z_][\\w.-]*:)?t>") != OK:
			_xml_ws_t_re = null
			return bytes
	var text := bytes.get_string_from_utf8()
	# Cheap native gate before the regex: a whitespace-only
	# <t> run ends in whitespace right before its close tag.
	# Running search_all over every part unconditionally
	# doubled a 10k-row import (shared VM, ratio only); the
	# decode + three finds are noise beside the parse, and
	# the regex only runs on parts that can actually match.
	if text.find(" </t>") < 0 and text.find("\t</t>") < 0 \
			and text.find("\n</t>") < 0 \
			and text.find(":t>") < 0:
		return bytes
	var matches := _xml_ws_t_re.search_all(text)
	if matches.is_empty():
		return bytes
	var parts := PackedStringArray()
	var pos := 0
	for m in matches:
		var whole := m.get_string()
		var gt := whole.find(">")
		var lt := whole.rfind("<")
		var ws := whole.substr(gt + 1, lt - gt - 1)
		parts.append(text.substr(pos, m.get_start() - pos))
		parts.append(whole.substr(0, gt + 1))
		parts.append(ws.replace("\t", "&#9;")
			.replace("\n", "&#10;").replace(" ", "&#32;"))
		parts.append(whole.substr(lt))
		pos = m.get_end()
	parts.append(text.substr(pos))
	return "".join(parts).to_utf8_buffer()

## CDATA sections rewritten as escaped text. Godot's
## XMLParser reports NODE_CDATA but get_node_data() asserts
## on it (engine ERROR, "" back), so a valid CDATA cell or
## shared string from a generator that emits CDATA imported
## empty with ok=true. Expanding before the parse keeps the
## exact text (including <, & and CR, which plain text would
## normalize). An unterminated section is left untouched:
## the balance tracker then refuses the part as truncated.
## Only runs when the marker is present (the common part
## pays one native find).
static func _xml_cdata_expanded(bytes: PackedByteArray) -> PackedByteArray:
	# Marker search on bytes, not a decoded copy of the whole
	# part: every sheet/shared-strings/styles parse paid a
	# full get_string_from_utf8() of a multi-MB part just to
	# learn no CDATA was present. '!' is rare in sheet XML,
	# so each native find lands near the next candidate.
	var bang := bytes.find(0x21)  # '!'
	var found := false
	while bang >= 0 and bang + 8 < bytes.size():
		if bytes[bang + 1] == 0x5B and bytes[bang + 2] == 0x43 \
				and bytes[bang + 3] == 0x44 \
				and bytes[bang + 4] == 0x41 \
				and bytes[bang + 5] == 0x54 \
				and bytes[bang + 6] == 0x41 \
				and bytes[bang + 7] == 0x5B:
			found = true
			break
		bang = bytes.find(0x21, bang + 1)
	if not found:
		return bytes
	var text := bytes.get_string_from_utf8()
	var at := text.find("<![CDATA[")
	if at < 0:
		return bytes
	# Index-based scan, parts joined once: the old loop copied
	# the whole remainder (rest.substr) and re-concatenated the
	# output per section — quadratic in the section count (a
	# generator emitting CDATA per cell: 10k sections in a
	# 619 KB sheet took ~1.9 s; shared VM, ratio only).
	var parts := PackedStringArray()
	var pos := 0
	while at >= 0:
		var end := text.find("]]>", at + 9)
		if end < 0:
			break  # unterminated: tail left untouched below
		parts.append(text.substr(pos, at - pos))
		parts.append(text.substr(at + 9, end - at - 9) \
			.replace("&", "&amp;").replace("<", "&lt;") \
			.replace(">", "&gt;").replace("\r", "&#13;"))
		pos = end + 3
		at = text.find("<![CDATA[", pos)
	parts.append(text.substr(pos))
	return "".join(parts).to_utf8_buffer()

## XMLParser is lenient: read() returns ERR_FILE_EOF for a truncated
## document, a mismatched closing tag and a clean end alike, so every part
## parse tracks element balance itself. A part is corrupt unless the parser
## reaches clean EOF with exactly one root element, fully closed, and no
## stray text outside it — partial rows / strings / styles would otherwise
## import ok=true with the loss unnamed. Balance state as a plain Array
## [stack, root_seen, root_closed, error]: this runs per XML node (750k on a
## 50k-row sheet), where Dictionary string-key lookups and re-fetching the
## node kind/name the caller already holds are most of the tracker's cost.
static func _xml_state() -> Array:
	return [[], false, false, ""]

static func _xml_track(state: Array, parser: XMLParser,
		kind: int, node: String) -> void:
	if state[3] != "":
		return
	if kind == XMLParser.NODE_ELEMENT:
		# Duplicate attributes are not well-formed XML, and
		# which copy won was reader luck (a sheet's second
		# name= won, a cell's first t= won) — Excel must
		# repair the package, so refuse it by name. Most
		# elements carry 0-2 attributes; a crafted element
		# with many takes the set, never a pairwise walk.
		var attr_count := parser.get_attribute_count()
		if attr_count == 2:
			# The common cell shape (r + t): one compare,
			# no set allocation per cell.
			if parser.get_attribute_name(0) \
					== parser.get_attribute_name(1):
				state[3] = "duplicate attribute '%s' on <%s>" \
					% [DatumText._bounded_text(
						parser.get_attribute_name(0)), node]
				return
		elif attr_count > 2:
			var seen_attrs := {}
			for ai in attr_count:
				var attr_name := \
					parser.get_attribute_name(ai)
				if seen_attrs.has(attr_name):
					state[3] = "duplicate attribute '%s' on <%s>" \
						% [DatumText._bounded_text(attr_name),
							node]
					return
				seen_attrs[attr_name] = true
		if state[2]:
			state[3] = "content after the root element (<%s>)" % node
		elif (state[0] as Array).is_empty():
			state[1] = true
			if parser.is_empty():
				state[2] = true
			else:
				(state[0] as Array).append(node)
		elif not parser.is_empty():
			(state[0] as Array).append(node)
	elif kind == XMLParser.NODE_ELEMENT_END:
		var stack: Array = state[0]
		if stack.is_empty() or stack[stack.size() - 1] != node:
			state[3] = "mismatched closing tag </%s>%s" % [node,
				(" (inside <%s>)" % str(stack[stack.size() - 1]))
				if not stack.is_empty() else ""]
		else:
			stack.pop_back()
			if stack.is_empty():
				state[2] = true
	elif kind == XMLParser.NODE_TEXT:
		if (state[0] as Array).is_empty() \
				and parser.get_node_data().strip_edges() != "":
			state[3] = "text outside the root element"
	elif kind == XMLParser.NODE_CDATA:
		if (state[0] as Array).is_empty():
			state[3] = "CDATA outside the root element"

## "" when the part ended cleanly (clean EOF, one balanced
## root), else the corrupt-part refusal naming the part.
static func _xml_finish(state: Array, read_err: Error,
		part_label: String, format: String = "XLSX") -> String:
	if state[3] != "":
		return "Corrupt %s: %s XML is malformed (%s); " \
			% [format, part_label, str(state[3])] \
			+ "refusing a partial import"
	if read_err != ERR_FILE_EOF:
		return "Corrupt %s: %s XML could not be parsed (%s); " \
			% [format, part_label, error_string(read_err)] \
			+ "refusing a partial import"
	if not state[1]:
		return "Corrupt %s: %s XML has no root element; " \
			% [format, part_label] \
			+ "refusing a partial import"
	var stack: Array = state[0]
	if not stack.is_empty():
		return "Corrupt %s: %s XML is truncated " \
			% [format, part_label] \
			+ "(unclosed <%s>); refusing a partial import" \
			% str(stack[stack.size() - 1])
	return ""

static func _local(node_name: String) -> String:
	var colon := node_name.find(":")
	return node_name.substr(colon + 1) if colon >= 0 else node_name

static func _attrs(parser: XMLParser) -> Dictionary:
	var out := {}
	for i in parser.get_attribute_count():
		out[parser.get_attribute_name(i)] = \
			parser.get_attribute_value(i)
	return out

## Shared strings: each <si> is the concatenation of its <t>
## runs (rich text), phonetic <rPh> text excluded.
static func _read_shared_strings(book: Dictionary) -> Dictionary:
	if not book.parts.has("xl/sharedStrings.xml"):
		return {"error": "", "strings": []}
	var data := _read_part(book, "xl/sharedStrings.xml")
	if data.is_empty():
		return {"error": "Could not read shared strings "
			+ "(missing or past the %d MB cap)"
			% (MAX_PART_BYTES / 1048576), "strings": []}
	if not _is_valid_utf8(data):
		return {"error": "Corrupt XLSX: xl/sharedStrings.xml "
			+ "is not valid UTF-8; refusing a partial import",
			"strings": []}
	var ss_ent := _xml_entity_error(data, "xl/sharedStrings.xml")
	if ss_ent != "":
		return {"error": ss_ent, "strings": []}
	var ss_decl := _xml_decl_error(data,
		"xl/sharedStrings.xml")
	if ss_decl != "":
		return {"error": ss_decl, "strings": []}
	var strings: Array = []
	var parser := _xml_parser(data)
	var xml := _xml_state()
	var read_err := OK
	var in_si := false
	var in_t := false
	var phonetic := 0
	# Runs joined once per <si>: current += run was quadratic
	# on a rich-text string with many runs.
	var current := PackedStringArray()
	while true:
		read_err = parser.read()
		if read_err != OK:
			break
		var kind := parser.get_node_type()
		var node_name := parser.get_node_name() \
			if kind == XMLParser.NODE_ELEMENT \
				or kind == XMLParser.NODE_ELEMENT_END else ""
		_xml_track(xml, parser, kind, node_name)
		if kind == XMLParser.NODE_ELEMENT:
			var node := _local(node_name)
			if node == "si":
				if in_si:
					# A nested <si> reset the outer item's
					# runs and merged two strings into one
					# index, ok=true; the part is corrupt.
					return {"error": "Corrupt XLSX: "
						+ "xl/sharedStrings.xml XML is "
						+ "malformed (<si> nested inside "
						+ "<si>); refusing a partial import",
						"strings": []}
				in_si = true
				current = PackedStringArray()
				if parser.is_empty():
					strings.append("")
					in_si = false
			elif in_si and node == "rPh" and not parser.is_empty():
				# An empty <rPh/> has no end event; counting it
				# left phonetic raised and blanked every later
				# shared string.
				phonetic += 1
			elif in_si and node == "t" and phonetic == 0 \
					and not parser.is_empty():
				in_t = true
		elif kind == XMLParser.NODE_ELEMENT_END:
			var node := _local(node_name)
			if node == "si" and in_si:
				strings.append("".join(current))
				in_si = false
			elif node == "rPh" and phonetic > 0:
				phonetic -= 1
			elif node == "t":
				in_t = false
		elif kind == XMLParser.NODE_TEXT and in_si and in_t:
			current.append(parser.get_node_data())
	var xml_err := _xml_finish(xml, read_err,
		"xl/sharedStrings.xml")
	if xml_err != "":
		return {"error": xml_err, "strings": []}
	return {"error": "", "strings": strings}

## Number formats per cellXfs index: {error, xf_formats:
## [format_code]} with built-in ids resolved to a marker
## code. A truncated/mismatched styles part is corrupt
## (error set): partial formats would silently change what
## date/percent cells mean.
static func _read_styles(book: Dictionary) -> Dictionary:
	var custom := {}
	var xf_ids: Array = []
	if book.parts.has("xl/styles.xml"):
		if not _is_valid_utf8(_read_part(book, "xl/styles.xml")):
			return {"error": "Corrupt XLSX: xl/styles.xml "
				+ "is not valid UTF-8; refusing a partial import",
				"xf_formats": []}
		var st_ent := _xml_entity_error(
			_read_part(book, "xl/styles.xml"), "xl/styles.xml")
		if st_ent != "":
			return {"error": st_ent, "xf_formats": []}
		var st_decl := _xml_decl_error(
			_read_part(book, "xl/styles.xml"),
			"xl/styles.xml")
		if st_decl != "":
			return {"error": st_decl, "xf_formats": []}
		var parser := _xml_parser(
			_read_part(book, "xl/styles.xml"))
		var xml := _xml_state()
		var read_err := OK
		var stack: Array = []
		while true:
			read_err = parser.read()
			if read_err != OK:
				break
			var kind := parser.get_node_type()
			var node_name := parser.get_node_name() \
				if kind == XMLParser.NODE_ELEMENT \
					or kind == XMLParser.NODE_ELEMENT_END else ""
			_xml_track(xml, parser, kind, node_name)
			if kind == XMLParser.NODE_ELEMENT:
				var node := _local(node_name)
				var attrs := _attrs(parser)
				if node == "numFmt":
					var fmt_id := str(
						attrs.get("numFmtId", ""))
					if custom.has(fmt_id):
						# The later definition silently
						# won, changing what every cell
						# with that style means.
						return {"error": "Corrupt XLSX: "
							+ "xl/styles.xml holds duplicate "
							+ "numFmt id '%s'; refusing "
							% DatumText._bounded_text(fmt_id)
							+ "a partial import",
							"xf_formats": []}
					custom[fmt_id] = \
						str(attrs.get("formatCode", ""))
				elif node == "xf" and not stack.is_empty() \
						and str(stack[stack.size() - 1]) \
							== "cellXfs":
					# applyNumberFormat="0" means this xf's
					# number format is NOT applied; a date
					# format there converted plain numbers
					# to ISO dates anyway.
					var apply := str(attrs.get(
						"applyNumberFormat", "1")).to_lower()
					xf_ids.append("0" if apply in ["0", "false"]
						else str(attrs.get("numFmtId", "0")))
				if not parser.is_empty():
					stack.append(node)
			elif kind == XMLParser.NODE_ELEMENT_END:
				if not stack.is_empty():
					stack.remove_at(stack.size() - 1)
		var xml_err := _xml_finish(xml, read_err,
			"xl/styles.xml")
		if xml_err != "":
			return {"error": xml_err, "xf_formats": []}
	var formats: Array = []
	for id in xf_ids:
		formats.append(str(custom.get(id,
			_builtin_format(_bounded_int(str(id), -1)))))
	return {"error": "", "xf_formats": formats}

## Integer attr text without to_int() overflow: a crafted
## r/s/numFmtId past int64 spammed an engine ERROR (and a huge
## row r then read as a wrapped row, dropping the header).
## More than 9 significant digits is past every grid/style
## index this importer honours, so it reads as the fallback.
static func _bounded_int(text: String, fallback: int) -> int:
	var t := text.strip_edges()
	if not t.is_valid_int():
		return fallback
	if t.lstrip("-").lstrip("+").lstrip("0").length() > 9:
		return fallback
	return t.to_int()

static func _builtin_format(id: int) -> String:
	# The built-ins that change meaning on import: dates/times
	# and percents. Others (currency, fractions…) keep the raw
	# stored number, which is the value the cell holds.
	if id in [14, 15, 16, 17, 22, 27, 28, 29, 30, 31, 32, 33,
			34, 35, 36, 50, 57]:
		return "yyyy-mm-dd"
	if id in [18, 19, 20, 21, 45, 46, 47]:
		return "hh:mm:ss"
	if id in [9, 10]:
		return "0%"
	return ""

static var _format_kind_cache := {}
static var _format_kind_order: Array = []
static var _format_kind_long := ["", ""]
static func _format_kind(format_code: String) -> String:
	if format_code == "":
		return ""
	# Cached per format code: _store_cell asks once per
	# numeric cell, and the clean/split walk below cost
	# ~8 us a call — an Excel file with a date/percent/
	# custom format on 50k cells paid ~0.4 s to re-derive
	# the same answer (shared VM, ratio only). The cache
	# is capped; format codes come from the file, and a
	# crafted megabyte formatCode must not pin itself in
	# the cache as a key. Long codes therefore keep only
	# a single-entry cache (the last one seen): never
	# caching them at all re-walked a 100k formatCode for
	# every numeric cell carrying that style (~80 ms a
	# cell), while one pinned string is bounded.
	if format_code.length() > 512:
		if _format_kind_long[0] == format_code:
			return _format_kind_long[1]
		var long_kind := _format_kind_uncached(format_code)
		_format_kind_long = [format_code, long_kind]
		return long_kind
	if _format_kind_cache.has(format_code):
		return _format_kind_cache[format_code]
	var kind := _format_kind_uncached(format_code)
	# Evict the oldest entry, not the whole cache: clearing
	# at 1024 made a workbook cycling 2000 custom formats
	# re-derive every format on every cell (cache thrash).
	if _format_kind_cache.size() >= 1024:
		var evict := str(_format_kind_order[0])
		_format_kind_order.remove_at(0)
		_format_kind_cache.erase(evict)
	_format_kind_cache[format_code] = kind
	_format_kind_order.append(format_code)
	return kind

static func _format_kind_uncached(format_code: String) -> String:
	var code := format_code.to_lower()
	# Drop quoted literals and [color]/[locale] sections; elapsed
	# [h]/[m]/[s] keep their letter. Parts joined once:
	# cleaned += ch was quadratic on a crafted long
	# formatCode (100k chars took ~0.5 s for one style).
	var cleaned_parts := PackedStringArray()
	var i := 0
	while i < code.length():
		var ch := code[i]
		if ch == "\"":
			var end := code.find("\"", i + 1)
			i = code.length() if end < 0 else end + 1
		elif ch == "[":
			var end := code.find("]", i + 1)
			var inside := code.substr(i + 1,
				(end - i - 1) if end >= 0 else 0)
			if inside in ["h", "m", "s", "hh", "mm", "ss"]:
				# Elapsed time [mm]/[hh]/[ss] as well as the
				# single-letter forms; the colon keeps a bare
				# [mm] recognisable as a time below.
				cleaned_parts.append(inside + ":")
			i = code.length() if end < 0 else end + 1
		elif ch == "\\":
			i += 2
		else:
			cleaned_parts.append(ch)
			i += 1
	var cleaned := "".join(cleaned_parts)
	var semi := cleaned.find(";")
	var first := cleaned if semi < 0 else cleaned.left(semi)
	# A bare month format ("m", "mm", "mmm"…) carries no
	# separator for the m-check below, so month cells imported
	# as raw serials while "h"/"s" alone already read as dates.
	var bare := first.strip_edges()
	if bare.length() >= 1 and bare.length() <= 5 \
			and bare.replace("m", "") == "":
		return "date"
	# Asian date tokens carry none of y/d/h/s/m: aaaa/aaa is
	# the weekday name, e/ee the era year, ggg the era name,
	# a/p the AM/PM marker. A cell formatted only with those
	# imported as its raw serial, ok=true. Bare a/e/g (with
	# separators) is a date; "general" and scientific
	# 0.00e+00 hold other letters/digits and stay numeric.
	if first.contains("aaa") or first.contains("ggge") \
			or first.contains("a/p"):
		return "date"
	var bare_letters := bare.replace(" ", "") \
		.replace("/", "").replace("-", "") \
		.replace(".", "").replace(":", "")
	if bare_letters.length() >= 1 \
			and bare_letters.length() <= 8 \
			and bare_letters.replace("a", "") \
				.replace("e", "").replace("g", "") == "":
		return "date"
	if first.contains("%"):
		return "percent"
	if first.contains("y") or first.contains("d") \
			or first.contains("h") or first.contains("s") \
			or (first.contains("m") and (first.contains("/") \
				or first.contains("-") or first.contains(":") \
				or first.contains("."))):
		return "date"
	return ""

## The picked sheet's relationships: {targets: {rId: target},
## comments: part name or "", error}. Hyperlink targets and
## the comment part live here, not in the sheet XML; without
## reading them both dropped silently on import (display
## text kept, URL and notes gone, ok=true). A corrupt rels
## part names itself in error instead of refusing the data.
static func _sheet_rels(book: Dictionary,
		part: String) -> Dictionary:
	var out := {"targets": {}, "comments": "", "error": "",
		"tables": []}
	if part == "":
		return out
	var rels_part := part.get_base_dir() + "/_rels/" \
		+ part.get_file() + ".rels"
	if not book.parts.has(rels_part):
		return out
	var data := _read_part(book, rels_part)
	if data.is_empty():
		return out
	if not _is_valid_utf8(data) \
			or _xml_entity_error(data, rels_part) != "" \
			or _xml_decl_error(data, rels_part) != "":
		out["error"] = rels_part
		return out
	var parser := _xml_parser(data)
	var xml := _xml_state()
	var read_err := OK
	while true:
		read_err = parser.read()
		if read_err != OK:
			break
		var kind := parser.get_node_type()
		var node_name := parser.get_node_name() \
			if kind == XMLParser.NODE_ELEMENT \
				or kind == XMLParser.NODE_ELEMENT_END else ""
		_xml_track(xml, parser, kind, node_name)
		if kind == XMLParser.NODE_ELEMENT \
				and _local(node_name) == "Relationship":
			var attrs := _attrs(parser)
			var rel_id := str(attrs.get("Id", ""))
			var target := str(attrs.get("Target", ""))
			var rel_type := str(attrs.get("Type", ""))
			if rel_id != "" and target != "":
				(out["targets"] as Dictionary)[rel_id] = target
			if rel_type.ends_with("/comments") \
					or rel_type.ends_with("/threadedComments"):
				out["comments"] = _resolve_part(
					part.get_base_dir(), target)
			if rel_type.ends_with("/table"):
				(out["tables"] as Array).append(_resolve_part(
					part.get_base_dir(), target))
	if _xml_finish(xml, read_err, rels_part) != "":
		out["error"] = rels_part
		out["targets"] = {}
		out["comments"] = ""
		out["tables"] = []
	return out

## Count cell comments in a comments/threadedComments part;
## -1 when the part is unreadable (named, never a refusal:
## the cells themselves are fine).
static func _count_comments(book: Dictionary,
		part: String) -> int:
	if part == "" or not book.parts.has(part):
		return -1
	var data := _read_part(book, part)
	if data.is_empty() or not _is_valid_utf8(data) \
			or _xml_entity_error(data, part) != "" \
			or _xml_decl_error(data, part) != "":
		return -1
	var parser := _xml_parser(data)
	var xml := _xml_state()
	var read_err := OK
	var count := 0
	while true:
		read_err = parser.read()
		if read_err != OK:
			break
		var kind := parser.get_node_type()
		var node_name := parser.get_node_name() \
			if kind == XMLParser.NODE_ELEMENT \
				or kind == XMLParser.NODE_ELEMENT_END else ""
		_xml_track(xml, parser, kind, node_name)
		if kind == XMLParser.NODE_ELEMENT \
				and _local(node_name) in ["comment",
					"threadedComment"]:
			count += 1
	if _xml_finish(xml, read_err, part) != "":
		return -1
	return count

## Parse one sheet into {error, rows: {row_idx: {col_idx: value}},
## header_row, skipped_empty_rows}. Values are float / bool /
## String; a present-but-empty cell is "".
static func _read_sheet(book: Dictionary, sheet: Dictionary,
		shared: Array, styles: Dictionary,
		issues: Array) -> Dictionary:
	var part := str(sheet.part)
	if part == "" or not book.parts.has(part):
		return {"error": "Sheet '%s' part is missing from the file"
			% DatumText._bounded_text(str(sheet.name))}
	var data := _read_part(book, part)
	if data.is_empty():
		return {"error": "Could not read sheet '%s' (past the %d MB cap?)"
			% [DatumText._bounded_text(str(sheet.name)), MAX_PART_BYTES / 1048576]}
	if not _is_valid_utf8(data):
		return {"error": "Corrupt XLSX: sheet '%s' (%s) "
			% [DatumText._bounded_text(str(sheet.name)),
				DatumText._bounded_text(part)]
			+ "is not valid UTF-8; refusing a partial import"}
	var sheet_ent := _xml_entity_error(data,
		"sheet '%s' (%s)" % [DatumText._bounded_text(str(sheet.name)),
			DatumText._bounded_text(part)])
	if sheet_ent != "":
		return {"error": sheet_ent}
	var sheet_decl := _xml_decl_error(data,
		"sheet '%s' (%s)" % [DatumText._bounded_text(str(sheet.name)),
			DatumText._bounded_text(part)])
	if sheet_decl != "":
		return {"error": sheet_decl}
	var rows := {}
	var counters := {"formula": 0, "formula_nocache": 0,
		"error_cells": 0, "date_cells": 0, "percent_cells": 0,
		"merged": 0, "cells": 0, "out_of_grid": 0,
		"duplicate_cells": 0, "bad_bool": 0,
		"duplicate_values": 0, "unknown_type": 0,
		"unknown_type_names": [], "suppressed_issues": 0,
		"refused_cells": {}, "hyperlinks": 0,
		"hyperlink_formulas": 0, "validations": 0,
		"hidden_rows": 0, "hidden_cols": []}
	var parser := _xml_parser(data)
	var xml := _xml_state()
	var read_err := OK
	var cur_row := -1
	var next_col := 0
	var cell := {}
	var in_cell := false
	var in_row := false
	var in_sheet_data := 0
	var capture := ""  # "v", "t" (inline run) or "f" (formula)
	var cur_row_hidden := false
	var cur_row_counted := false
	var first_link_target := ""
	var phonetic := 0  # inline-string <rPh> depth, text excluded
	var cells_seen := 0
	# Sheet features import does not carry (named below):
	var cond_rules := 0
	var controls := 0
	var ole_objects := 0
	var sheet_protected := false
	var drawing_refs := 0
	var table_refs := 0
	while true:
		read_err = parser.read()
		if read_err != OK:
			break
		var kind := parser.get_node_type()
		var node_name := parser.get_node_name() \
			if kind == XMLParser.NODE_ELEMENT \
				or kind == XMLParser.NODE_ELEMENT_END else ""
		_xml_track(xml, parser, kind, node_name)
		if kind == XMLParser.NODE_ELEMENT:
			var node := node_name if not node_name.contains(":") else _local(node_name)
			# Attributes only on row/c, read by name: building
			# a Dictionary for every row/cell (and for v/t/is/f
			# before that) was pure overhead on a 10k-row sheet.
			if node == "sheetData":
				if not parser.is_empty():
					in_sheet_data += 1
				continue
			if in_sheet_data == 0 and node not in ["mergeCell",
					"hyperlink", "dataValidation", "col",
					"conditionalFormatting", "cfRule",
					"control", "oleObject", "sheetProtection",
					"drawing", "tablePart"]:
				# Only <sheetData> holds cells: a <c> in extLst / controls /
				# conditionalFormatting would overwrite the real cell at its
				# ref. mergeCells legitimately sits outside, and hyperlinks
				# / data validations / column definitions are counted there:
				# each would otherwise drop (or, hidden, import) silently.
				continue
			match node:
				"row":
					if in_row:
						return {"error": "Corrupt XLSX: sheet "
							+ "'%s' (%s) XML is malformed (<row> "
							% [DatumText._bounded_text(str(sheet.name)),
								DatumText._bounded_text(part)]
							+ "nested inside <row>); refusing "
							+ "a partial import"}
					in_row = not parser.is_empty()
					# A huge r lands on the out-of-grid sentinel: ref-less
					# cells there are dropped and named, ref cells keep
					# their own position. r="0"/"-5"/"1.5" would otherwise
					# fall back to sequential/row-1, colliding ref-less
					# header and data cells onto the same row.
					var r_text := parser \
						.get_named_attribute_value_safe("r")
					if r_text == "":
						cur_row += 1
					elif r_text.is_valid_int():
						cur_row = _bounded_int(r_text,
							MAX_ROWS + 1) - 1
						if cur_row < 0:
							cur_row = MAX_ROWS
					else:
						cur_row = MAX_ROWS
					next_col = 0
					cur_row_hidden = parser \
						.get_named_attribute_value_safe(
							"hidden").to_lower() \
						in ["1", "true"]
					cur_row_counted = false
				"mergeCell":
					counters.merged += 1
				"hyperlink":
					counters.hyperlinks += 1
					if first_link_target == "":
						var loc := parser \
							.get_named_attribute_value_safe(
								"location")
						var rid := parser \
							.get_named_attribute_value_safe(
								"r:id")
						if rid == "":
							rid = parser \
								.get_named_attribute_value_safe(
									"id")
						first_link_target = loc \
							if loc != "" else rid
				"dataValidation":
					counters.validations += 1
				"cfRule":
					cond_rules += 1
				"control":
					controls += 1
				"oleObject":
					ole_objects += 1
				"drawing":
					drawing_refs += 1
				"tablePart":
					table_refs += 1
				"sheetProtection":
					if parser.get_named_attribute_value_safe(
							"sheet").to_lower() in ["1", "true"]:
						sheet_protected = true
				"col":
					var hid := parser \
						.get_named_attribute_value_safe(
							"hidden").to_lower()
					if hid in ["1", "true"]:
						var cmin := _bounded_int(parser \
							.get_named_attribute_value_safe(
								"min"), -1)
						var cmax := _bounded_int(parser \
							.get_named_attribute_value_safe(
								"max"), -1)
						if cmin >= 1 and cmax >= cmin:
							(counters.hidden_cols as Array) \
								.append([cmin - 1, cmax - 1])
				"c":
					if cur_row_hidden and not cur_row_counted:
						counters.hidden_rows += 1
						cur_row_counted = true
					cells_seen += 1
					if cells_seen > MAX_CELLS:
						return {"error": "Sheet has more than %d cells; "
							% MAX_CELLS + "refusing to import"}
					if in_cell:
						# A <c> inside a <c> silently replaced
						# the outer cell's value, ok=true.
						return {"error": "Corrupt XLSX: sheet "
							+ "'%s' (%s) XML is malformed (<c> "
							% [DatumText._bounded_text(str(sheet.name)),
								DatumText._bounded_text(part)]
							+ "nested inside <c>); refusing "
							+ "a partial import"}
					in_cell = true
					capture = ""
					var ref := parser \
						.get_named_attribute_value_safe("r")
					var pos := _parse_ref(ref)
					if pos.x >= 0:
						if cur_row < 0:
							cur_row = pos.y
						cell = {"col": pos.x, "row": pos.y}
						next_col = pos.x + 1
					else:
						cell = {"col": next_col,
							"row": maxi(cur_row, 0)}
						next_col += 1
					# has_attribute, not "": an explicit
					# t="" is an unknown type (named in
					# _store_cell), a missing t is numeric.
					cell["t"] = parser \
						.get_named_attribute_value_safe("t") \
						if parser.has_attribute("t") else "n"
					cell["s"] = _bounded_int(parser
						.get_named_attribute_value_safe("s"), -1)
					cell["v"] = null
					cell["text"] = ""
					cell["formula"] = false
					cell["v_seen"] = false
					if parser.is_empty():
						_store_cell(rows, cell, shared, styles,
							book, counters, issues)
						in_cell = false
				"v":
					if in_cell and bool(cell.get("v_seen", false)):
						# A second <v> silently replaced the
						# first value; keep the first, name it.
						counters.duplicate_values += 1
						capture = ""
					elif in_cell:
						capture = "v"
						cell["v"] = ""
						cell["v_seen"] = true
				"f":
					if in_cell:
						cell["formula"] = true
						counters.formula += 1
						if not parser.is_empty():
							capture = "f"
							cell["f_text"] = ""
				"rPh":
					if in_cell and not parser.is_empty():
						phonetic += 1
						capture = ""
				"t":
					if in_cell and phonetic == 0 \
							and not parser.is_empty():
						capture = "t"
		elif kind == XMLParser.NODE_ELEMENT_END:
			var node := node_name if not node_name.contains(":") else _local(node_name)
			if node == "sheetData" and in_sheet_data > 0:
				in_sheet_data -= 1
			elif node == "row":
				in_row = false
			elif node == "c" and in_cell:
				_store_cell(rows, cell, shared, styles, book,
					counters, issues)
				in_cell = false
				capture = ""
				phonetic = 0
			elif node == "rPh" and phonetic > 0:
				phonetic -= 1
			elif node in ["v", "t"]:
				capture = ""
			elif node == "f" and capture == "f":
				capture = ""
				# HYPERLINK(url, text) imports as its display text; the URL
				# itself is lost like a plain hyperlink target, and only the
				# generic formula issue would otherwise hint at it.
				if str(cell.get("f_text", "")).strip_edges() \
						.to_upper().begins_with("HYPERLINK(") \
						or str(cell.get("f_text", "")) \
						.strip_edges().to_upper() \
						.begins_with("_XLFN.HYPERLINK("):
					counters.hyperlink_formulas += 1
		elif kind == XMLParser.NODE_TEXT \
				and in_cell and capture != "":
			if capture == "f":
				# Only the head matters (HYPERLINK check);
				# a huge formula must not ride along whole.
				if str(cell.get("f_text", "")).length() < 64:
					cell["f_text"] = str(cell.get("f_text", "")) \
						+ parser.get_node_data().left(64)
			elif capture == "v":
				# Parts joined once in _store_cell, like
				# inline text below: v += run was quadratic
				# on a <v> split into many text nodes
				# (comments/entities between characters).
				if not cell.has("v_parts"):
					cell["v_parts"] = []
				(cell["v_parts"] as Array) \
					.append(parser.get_node_data())
			else:
				# Inline-string runs joined once in
				# _store_cell: text += run was quadratic on a
				# cell with many rich-text runs or entity-split
				# text nodes. Plain Array, not
				# PackedStringArray: a packed array retrieved
				# from the cell Dictionary is a copy, so
				# appends would not write back. Allocated
				# lazily so numeric cells never pay for it.
				if not cell.has("text_parts"):
					cell["text_parts"] = []
				(cell["text_parts"] as Array) \
					.append(parser.get_node_data())
	var xml_err := _xml_finish(xml, read_err,
		"sheet '%s' (%s)" % [DatumText._bounded_text(str(sheet.name)), DatumText._bounded_text(part)])
	if xml_err != "":
		return {"error": xml_err}
	if int(counters.suppressed_issues) > 0:
		issues.append("%d more cell %s not listed "
			% [int(counters.suppressed_issues), DatumText.plural(int(counters.suppressed_issues), "issue", "issues")] + "individually")
	# Mixed books report both counts: the old elif called
	# every formula cached when any one lacked a cache.
	if counters.formula_nocache > 0:
		issues.append("%d formula %s %s no cached value "
			% [counters.formula_nocache, DatumText.plural(counters.formula_nocache, "cell", "cells"), DatumText.plural(counters.formula_nocache, "has", "have")]
			+ "and imported empty (open and save in Excel first)")
	var cached_formulas: int = counters.formula \
		- counters.formula_nocache
	if cached_formulas > 0:
		issues.append("%d formula %s imported as %s"
			% [cached_formulas, DatumText.plural(cached_formulas, "cell", "cells"), DatumText.plural(cached_formulas, "its cached value", "their cached values")])
	if counters.error_cells > 0:
		issues.append("%d error %s (#DIV/0! etc.) imported "
			% [counters.error_cells, DatumText.plural(counters.error_cells, "cell", "cells")] + "empty")
	if counters.date_cells > 0:
		issues.append("%d date/time %s imported as ISO text"
			% [counters.date_cells, DatumText.plural(counters.date_cells, "cell", "cells")])
	if counters.percent_cells > 0:
		issues.append("%d percent-formatted %s imported as "
			% [counters.percent_cells, DatumText.plural(counters.percent_cells, "cell", "cells")]
			+ "their stored fraction (50% -> 0.5)")
	if counters.merged > 0:
		issues.append("%d merged %s: only the top-left "
			% [counters.merged, DatumText.plural(counters.merged, "range", "ranges")] + "cell carries a value")
	if counters.out_of_grid > 0:
		issues.append("%d %s outside Excel's %dx%d grid "
			% [counters.out_of_grid, DatumText.plural(counters.out_of_grid, "cell", "cells"), MAX_COLS, MAX_ROWS]
			+ "were dropped")
	if counters.duplicate_cells > 0:
		issues.append("%d duplicate %s: the same cell ref "
			% [counters.duplicate_cells, DatumText.plural(counters.duplicate_cells, "cell", "cells")]
			+ "appeared twice; the later value won")
	if counters.duplicate_values > 0:
		issues.append("%d %s held more than one <v> value; "
			% [counters.duplicate_values, DatumText.plural(counters.duplicate_values, "cell", "cells")]
			+ "the first value won")
	if counters.bad_bool > 0:
		issues.append("%d bool %s held a value other than "
			% [counters.bad_bool, DatumText.plural(counters.bad_bool, "cell", "cells")]
			+ "0/1 (empty imported empty, other values as false)")
	if counters.unknown_type > 0:
		issues.append("%d %s held an unknown cell type (%s) "
			% [counters.unknown_type, DatumText.plural(counters.unknown_type, "cell", "cells"),
				", ".join(counters.unknown_type_names)]
			+ "and imported empty")
	# Sheet features import does not carry, named instead of
	# silently dropped (or, hidden, silently included):
	# hyperlink targets, cell comments, data validations,
	# hidden rows/columns.
	var rels := _sheet_rels(book, part)
	if str(rels.get("error", "")) != "":
		issues.append("Sheet relationships part '%s' is "
			% DatumText._bounded_text(str(rels.error))
			+ "unreadable; hyperlink targets and comments "
			+ "could not be checked")
	if counters.hyperlinks > 0:
		var target := first_link_target
		var targets: Dictionary = rels.get("targets", {})
		if targets.has(target):
			target = str(targets[target])
		issues.append("%d %s imported as display text only; "
			% [counters.hyperlinks,
				DatumText.plural(counters.hyperlinks,
					"hyperlink", "hyperlinks")]
			+ "link targets are not carried"
			+ (" (first: %s)" % DatumText._bounded_text(target)
				if target != "" else ""))
	if counters.hyperlink_formulas > 0:
		issues.append("%d HYPERLINK() formula %s imported as "
			% [counters.hyperlink_formulas,
				DatumText.plural(counters.hyperlink_formulas,
					"cell", "cells")]
			+ "display text only; link targets are not carried")
	var comments_part := str(rels.get("comments", ""))
	if comments_part != "":
		var n_comments := _count_comments(book, comments_part)
		if n_comments > 0:
			issues.append("%d cell %s not carried on import"
				% [n_comments, DatumText.plural(n_comments,
					"comment", "comments")])
		elif n_comments < 0:
			issues.append("Cell comments part '%s' is "
				% DatumText._bounded_text(comments_part)
				+ "unreadable; comments were not carried")
	if counters.validations > 0:
		issues.append("%d data %s ignored on import "
			% [counters.validations,
				DatumText.plural(counters.validations,
					"validation", "validations")]
			+ "(dropdown/constraint rules are not carried)")
	if counters.hidden_rows > 0:
		issues.append("%d hidden %s imported too "
			% [counters.hidden_rows,
				DatumText.plural(counters.hidden_rows,
					"row", "rows")]
			+ "(filtered/hidden rows are not skipped)")
	var hidden_col_count := 0
	if not (counters.hidden_cols as Array).is_empty():
		var max_col := -1
		for r_idx in rows:
			for c_idx in rows[r_idx]:
				max_col = maxi(max_col, int(c_idx))
		var counted_cols := {}
		for span in counters.hidden_cols:
			var lo := maxi(int(span[0]), 0)
			var hi := mini(int(span[1]), max_col)
			for c in range(lo, hi + 1):
				if not counted_cols.has(c):
					counted_cols[c] = true
					hidden_col_count += 1
	if hidden_col_count > 0:
		issues.append("%d hidden %s imported too "
			% [hidden_col_count,
				DatumText.plural(hidden_col_count,
					"column", "columns")]
			+ "(hidden columns are not skipped)")
	if cond_rules > 0:
		issues.append("%d conditional-formatting %s ignored "
			% [cond_rules, DatumText.plural(cond_rules,
				"rule", "rules")] + "on import")
	if controls > 0 or ole_objects > 0:
		issues.append("%d form %s and %d embedded %s not "
			% [controls, DatumText.plural(controls,
					"control", "controls"),
				ole_objects, DatumText.plural(ole_objects,
					"object", "objects")]
			+ "carried on import")
	if sheet_protected:
		issues.append("Sheet is protected in Excel; imported "
			+ "cells are editable here (protection not carried)")
	if drawing_refs > 0 and not _book_has_drawing_parts(book):
		issues.append("Sheet drawings/images not carried "
			+ "on import")
	# Excel Table totals row: a summary Excel computes, not
	# a data row. It imported as a fake "Total" row under
	# ok=true; exclude it and name the table.
	var table_parts: Array = rels.get("tables", [])
	if table_parts.is_empty() and table_refs > 0:
		# No sheet rels resolved the tablePart reference:
		# a sole table part in the package is this sheet's;
		# several are guesswork, named instead.
		var candidates: Array = []
		for part_name in book.parts:
			if str(part_name).begins_with("xl/tables/") \
					and str(part_name).ends_with(".xml"):
				candidates.append(str(part_name))
		if candidates.size() == 1:
			table_parts = candidates
		else:
			issues.append("Excel Table on this sheet could "
				+ "not be resolved; its totals row, if "
				+ "any, imported as data")
	for table_part in table_parts:
		var tinfo := _read_table_part(book, str(table_part))
		if str(tinfo.get("error", "")) != "":
			issues.append("Excel Table part '%s' is "
				% DatumText._bounded_text(str(table_part))
				+ "unreadable; its totals row, if any, "
				+ "imported as data")
			continue
		var totals := int(tinfo.get("totals", 0))
		var ref_text := str(tinfo.get("ref", ""))
		var ref_parts := ref_text.split(":")
		var end_pos := _parse_ref(str(ref_parts[-1])) \
			if not ref_parts.is_empty() else Vector2i(-1, -1)
		if totals > 0 and end_pos.y >= 0:
			var dropped := 0
			for tr in range(end_pos.y - totals + 1,
					end_pos.y + 1):
				if rows.has(tr):
					rows.erase(tr)
					dropped += 1
			issues.append("Excel Table '%s' totals %s "
				% [DatumText._bounded_text(
					str(tinfo.get("name", ""))),
					DatumText.plural(totals, "row", "rows")]
				+ "excluded on import (a summary, not data)"
				+ ("; %d held cells" % dropped
					if dropped != totals else ""))
		if int(tinfo.get("header_rows", 1)) == 0:
			issues.append("Excel Table '%s' has no header "
				% DatumText._bounded_text(
					str(tinfo.get("name", "")))
				+ "row; its first row imported as the header")
	return {"error": "", "rows": rows, "counters": counters}

static func _book_has_drawing_parts(book: Dictionary) -> bool:
	for part_name in book.parts:
		var pn := str(part_name)
		if pn.begins_with("xl/drawings/") \
				or pn.begins_with("xl/media/"):
			return true
	return false

## One Excel Table part: {error, name, ref, totals,
## header_rows}. totalsRowCount / headerRowCount default
## to Excel's 0 / 1 when absent.
static func _read_table_part(book: Dictionary,
		part: String) -> Dictionary:
	if part == "" or not book.parts.has(part):
		return {"error": "missing"}
	var data := _read_part(book, part)
	if data.is_empty() or not _is_valid_utf8(data) \
			or _xml_entity_error(data, part) != "" \
			or _xml_decl_error(data, part) != "":
		return {"error": "unreadable"}
	var parser := _xml_parser(data)
	var xml := _xml_state()
	var read_err := OK
	var out := {"error": "", "name": "", "ref": "",
		"totals": 0, "header_rows": 1}
	while true:
		read_err = parser.read()
		if read_err != OK:
			break
		var kind := parser.get_node_type()
		var node_name := parser.get_node_name() \
			if kind == XMLParser.NODE_ELEMENT \
				or kind == XMLParser.NODE_ELEMENT_END else ""
		_xml_track(xml, parser, kind, node_name)
		if kind == XMLParser.NODE_ELEMENT \
				and _local(node_name) == "table":
			var attrs := _attrs(parser)
			out["name"] = str(attrs.get("displayName",
				attrs.get("name", "")))
			out["ref"] = str(attrs.get("ref", ""))
			out["totals"] = clampi(_bounded_int(
				str(attrs.get("totalsRowCount", "0")), 0),
				0, MAX_ROWS)
			out["header_rows"] = clampi(_bounded_int(
				str(attrs.get("headerRowCount", "1")), 1),
				0, MAX_ROWS)
			break
	if str(out["ref"]) == "" and _xml_finish(xml, read_err,
			part) != "":
		return {"error": "unreadable"}
	return out

## _add_issue for _store_cell, counting into its counters.
static func _store_issue(issues: Array, counters: Dictionary,
		msg: String) -> void:
	if _store_slot(issues, counters):
		issues.append(msg)

## _issue_slot for _store_cell; see _issue_slot.
static func _store_slot(issues: Array,
		counters: Dictionary) -> bool:
	if issues.size() < _MAX_ISSUES - 1:
		return true
	counters["suppressed_issues"] = \
		int(counters.get("suppressed_issues", 0)) + 1
	return false

## Canonical scientific spelling (d.dddde<exp>) of an
## inexact integer past 2^53; see _store_cell.
static func _canonical_big_int(text: String) -> bool:
	var body := text.trim_prefix("-").trim_prefix("+")
	return body.length() >= 18 and body[1] == "." \
		and DatumJsonGuard._decorated_big_int(text)

## Record a cell whose stored value is a placeholder for
## data the sheet did not actually supply (error cell,
## missing shared string, bad bool, formula with no cache,
## unknown type): _grid_to_table turns these into the
## table's _import_refused_cells, so merging the sheet
## keeps the existing value instead of overwriting it
## with the placeholder, like CSV/JSON merge. Returns
## true so the caller can tell its own mark from an
## earlier duplicate's.
static func _mark_refused_cell(counters: Dictionary,
		row_idx: int, col_idx: int, reason: String) -> bool:
	if not counters.has("refused_cells"):
		counters["refused_cells"] = {}
	(counters.refused_cells as Dictionary)[
		"%d,%d" % [row_idx, col_idx]] = reason
	return true

static func _store_cell(rows: Dictionary, cell: Dictionary,
		shared: Array, styles: Dictionary, book: Dictionary,
		counters: Dictionary, issues: Array) -> void:
	var row_idx := int(cell.row)
	var col_idx := int(cell.col)
	# Counted before the grid check: out-of-grid cells
	# bypassed MAX_CELLS, so a sheet of millions of XFE
	# cells parsed unbounded under the part-size cap.
	counters.cells += 1
	if row_idx < 0 or row_idx >= MAX_ROWS or col_idx < 0 \
			or col_idx >= MAX_COLS:
		# Past Excel's grid (XFE1, A1048577): dropped, but
		# named in the summary instead of silently.
		counters.out_of_grid = int(counters.get("out_of_grid", 0)) + 1
		return
	var t := str(cell.t)
	var _refused_marked_this_call := false
	var raw = cell.get("v")
	if cell.has("v_parts"):
		var v_parts: Array = cell["v_parts"]
		raw = str(v_parts[0]) if v_parts.size() == 1 \
			else "".join(v_parts)
	# A formula with no cached value: openpyxl writes an
	# empty <v></v>, so raw arrives as "" — not null —
	# and the old end-of-function check (raw == null)
	# missed it, reporting the cell as cached. No cache
	# means no value: omit the cell (sparse) so the
	# column default fills it, and count it for the
	# summary. (An Excel-cached empty-string formula is
	# indistinguishable from this and reads the same.)
	if bool(cell.get("formula", false)) \
			and t != "inlineStr" \
			and (raw == null or raw == ""):
		counters.formula_nocache += 1
		_refused_marked_this_call = _mark_refused_cell(
			counters, row_idx, col_idx,
			"formula cell has no cached value")
		return
	var value: Variant = ""
	match t:
		"s":
			# The index must be a plain integer: "1.9" would otherwise read
			# as index 1 (renaming a row id), and a huge index would spam an
			# engine ERROR from to_int.
			var idx_text := str(raw).strip_edges() \
				if raw != null else ""
			var idx := -1
			if idx_text.is_valid_int() \
					and idx_text.lstrip("-").lstrip("0").length() <= 9:
				idx = idx_text.to_int()
			if idx >= 0 and idx < shared.size():
				value = str(shared[idx])
			elif raw != null and str(raw) != "":
				_refused_marked_this_call = _mark_refused_cell(
					counters, row_idx, col_idx,
					"cell references a missing shared string")
				if _store_slot(issues, counters):
					issues.append(
						"Cell %s references missing shared "
						% _cell_ref(col_idx, row_idx + 1)
						+ "string %s; imported empty"
							% DatumText._bounded_text(str(raw)))
		"inlineStr":
			if cell.has("text_parts"):
				var parts: Array = cell["text_parts"]
				value = str(parts[0]) if parts.size() == 1 \
					else "".join(parts)
			else:
				value = str(cell.get("text", ""))
		"str", "d":
			value = str(raw) if raw != null else ""
		"b":
			var bool_text := str(raw).strip_edges() \
				if raw != null else ""
			if bool_text == "":
				# An empty bool cell is not an explicit false:
				# omit it (sparse) so the column default fills
				# it, and name it like other bad bools.
				counters.bad_bool = \
					int(counters.get("bad_bool", 0)) + 1
				_refused_marked_this_call = _mark_refused_cell(
					counters, row_idx, col_idx,
					"bool cell is empty")
				return
			if bool_text in ["1", "true", "TRUE"]:
				value = true
			elif bool_text in ["0", "false", "FALSE"]:
				value = false
			else:
				counters.bad_bool = \
					int(counters.get("bad_bool", 0)) + 1
				_refused_marked_this_call = _mark_refused_cell(
					counters, row_idx, col_idx,
					"bool cell holds a value other than 0/1")
				value = false
		"e":
			counters.error_cells += 1
			_refused_marked_this_call = _mark_refused_cell(
				counters, row_idx, col_idx,
				"error cell (#DIV/0! etc.)")
			value = ""
		"n":  # numeric (the default cell type)
			var text := str(raw).strip_edges() \
				if raw != null else ""
			if text == "":
				value = ""
			else:
				# _parse_float_text, not to_float: "1e999"
				# spammed an engine WARNING and landed as inf.
				var valid_float := text.is_valid_float()
				var parsed := DatumTable._parse_float_text(text) \
					if valid_float \
					else {"ok": false, "value": 0.0}
				if not bool(parsed.ok):
					if _store_slot(issues, counters):
						issues.append(
							"Cell %s holds %s "
							% [_cell_ref(col_idx, row_idx + 1),
								"non-numeric" if not valid_float
								else "out-of-float-range"]
							+ "value '%s'; imported as text"
							% DatumText._bounded_text(text))
					value = text
				elif text.length() >= 16 and (not DatumTable \
						._big_json_ints("[" + text.trim_prefix("+")
							+ "]").is_empty()
						or _canonical_big_int(text)):
					# Length gate first: a big-int spelling
					# needs 16+ digits (18+ decorated), so
					# ordinary numeric cells skip the
					# bracket-string alloc and regex scans.
					# A numeric cell spelling an integer past
					# 2^53 (9007199254740993, ...93e0) parsed
					# as the neighbouring double and an int
					# column stored the rounded value,
					# ok=true — the JSON big-int trap in
					# spreadsheet form. Keep the exact text
					# (an int column then reads it exactly,
					# like our own big-int text export) and
					# name it. The canonical scientific
					# spelling (9.99999999999999e16) is the
					# one split the JSON gate deliberately
					# leaves clean for foreign float JSON;
					# in a sheet cell the exact-text route
					# costs a float column nothing (coerce
					# reads the same double back), so judge
					# it here instead of rounding an int
					# column silently.
					if _store_slot(issues, counters):
						issues.append(
							"Cell %s holds integer %s "
							% [_cell_ref(col_idx, row_idx + 1),
								DatumText._bounded_text(text)]
							+ "past the exact number range; "
							+ "imported as exact text")
					value = text
				else:
					var num := float(parsed.value)
					var fmt := ""
					var xf: Array = styles.xf_formats
					if int(cell.s) >= 0 and int(cell.s) < xf.size():
						fmt = str(xf[int(cell.s)])
					match _format_kind(fmt):
						"date":
							counters.date_cells += 1
							value = _serial_to_iso(num,
								bool(book.date1904))
						"percent":
							counters.percent_cells += 1
							value = num
						_:
							value = num
		_:
			# Unknown cell type (t="zzz"): silently reading it
			# as a number invented data. Omit the cell
			# (sparse, so the default fills it) and name it.
			counters.unknown_type = \
				int(counters.get("unknown_type", 0)) + 1
			var names: Array = counters.get(
				"unknown_type_names", [])
			# Bounded: a crafted t attribute made the
			# summary issue as long as the attribute.
			var bounded_t := DatumText._bounded_text(t)
			if not names.has(bounded_t) and names.size() < 8:
				names.append(bounded_t)
			counters["unknown_type_names"] = names
			_refused_marked_this_call = _mark_refused_cell(
				counters, row_idx, col_idx,
				"cell has unknown type '%s'" % bounded_t)
			return
	# Excel's own cell limit, enforced on import too: a
	# crafted inline/shared string of megabytes landed whole
	# in one cell (the part cap is 256 MB), where export
	# truncates at MAX_CELL_CHARS. Truncate and name it.
	if value is String and value.length() > MAX_CELL_CHARS:
		if _store_slot(issues, counters):
			issues.append(
				"Cell %s holds %d characters, past the %d-character cell limit; truncated on import"
				% [_cell_ref(col_idx, row_idx + 1),
					value.length(), MAX_CELL_CHARS])
		value = value.left(MAX_CELL_CHARS)
	if not rows.has(row_idx):
		rows[row_idx] = {}
	if rows[row_idx].has(col_idx):
		counters.duplicate_cells = \
			int(counters.get("duplicate_cells", 0)) + 1
		if not _refused_marked_this_call:
			(counters.refused_cells as Dictionary).erase(
				"%d,%d" % [row_idx, col_idx])
	rows[row_idx][col_idx] = value

## Cell ref -> (col, row), both 0-based; (-1,-1) when the ref
## is not letters+digits. Overflow-safe: a crafted ref like
## ZZZZZZZZZZ1 wrapped the column negative and
## A99999999999999999999 spammed an engine ERROR from to_int;
## both now land on an out-of-grid sentinel _store_cell names.
static func _parse_ref(ref: String) -> Vector2i:
	var col := 0
	var i := 0
	# Absolute refs ($A$1, A$1, $A1) from some writers: the $ would
	# otherwise make the ref unparseable, so sparse cells would land by
	# sequential position instead of on their own cell.
	if i < ref.length() and ref[i] == "$":
		i += 1
	var letters_at := i
	while i < ref.length():
		var code := ref.unicode_at(i)
		if code >= 65 and code <= 90:
			col = col * 26 + (code - 64)
		elif code >= 97 and code <= 122:
			col = col * 26 + (code - 96)
		else:
			break
		if col > MAX_COLS:
			col = MAX_COLS + 1  # sentinel, stop accumulating
		i += 1
	if i == letters_at:
		return Vector2i(-1, -1)
	if i < ref.length() and ref[i] == "$":
		i += 1
	var row_text := ref.substr(i)
	if not row_text.is_valid_int():
		return Vector2i(-1, -1)
	var digits := row_text.lstrip("0")
	if digits.length() > 7:  # MAX_ROWS is 7 digits
		return Vector2i(col - 1, MAX_ROWS)
	return Vector2i(col - 1, row_text.to_int() - 1)

## Excel serial -> ISO text. 1900 system (with its fake
## 1900-02-29 at serial 60) or 1904 system.
static func _serial_to_iso(serial: float, date1904: bool) -> String:
	# Excel's last date is 9999-12-31: serial 2958465 in the
	# 1900 system, 2957003 in the 1904 system. Past that the
	# day arithmetic overflowed into garbage dates (serial
	# 1e15 read as year -184863237381); keep the number text.
	var max_serial := 2957003.0 if date1904 else 2958465.0
	if not is_finite(serial) or serial < 0.0 \
			or serial >= max_serial + 1.0:
		return DatumTable.value_to_text(serial)
	var days := int(floor(serial))
	var frac := serial - float(days)
	var seconds := int(round(frac * 86400.0))
	if seconds >= 86400:
		seconds -= 86400
		days += 1
	var time_text := "%02d:%02d:%02d" % [seconds / 3600,
		(seconds / 60) % 60, seconds % 60]
	if days == 0 and not date1904:
		return time_text
	if not date1904 and days == 60:
		return "1900-02-29" + ("" if seconds == 0
			else " " + time_text)
	var epoch_days := days
	if date1904:
		# Serial 0 = 1904-01-01, 1462 days after 1899-12-30.
		epoch_days += 1462
	else:
		if days > 60:
			epoch_days -= 1  # skip the fake leap day
		# Serial 1 = 1900-01-01 = epoch day 2 from 1899-12-30.
		epoch_days += 1
	# Civil-from-days arithmetic (1899-12-30 is Unix day
	# -25569): building a datetime Dictionary and making two
	# Time calls per date cell would cost ~2x this.
	var z := epoch_days - 25569 + 719468
	var era := z / 146097 if z >= 0 else (z - 146096) / 146097
	var doe := z - era * 146097
	var yoe := (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
	var year := yoe + era * 400
	var doy := doe - (365 * yoe + yoe / 4 - yoe / 100)
	var mp := (5 * doy + 2) / 153
	var day := doy - (153 * mp + 2) / 5 + 1
	var month := mp + 3 if mp < 10 else mp - 9
	if month <= 2:
		year += 1
	var date_text := "%04d-%02d-%02d" % [year, month, day]
	return date_text if seconds == 0 \
		else date_text + " " + time_text

static func _read_schema_sheet(book: Dictionary,
		sheet: Dictionary, shared: Array, styles: Dictionary,
		issues: Array) -> String:
	var sub_issues: Array = []
	var grid := _read_sheet(book, sheet, shared, styles,
		sub_issues)
	if str(grid.error) != "":
		issues.append("Schema sheet could not be read; imported "
			+ "from the header only (constraints not carried)")
		return ""
	for sub in sub_issues:
		issues.append("Schema sheet: " + str(sub))
	var rows: Dictionary = grid.rows
	var magic := ""
	if rows.has(0) and rows[0].has(0):
		magic = str(rows[0][0]).strip_edges()
	if magic != SCHEMA_MAGIC:
		# A newer format's marker names its version, like
		# the CSV schema line, instead of reading as a
		# foreign sheet.
		if magic.begins_with("#datum-schema:v"):
			issues.append("Schema sheet is format %s, "
				% magic.trim_prefix("#datum-schema:")
				+ "which this build cannot read; imported "
				+ "from the header only (constraints not "
				+ "carried)")
		else:
			issues.append("Sheet '%s' is not a Datum schema sheet; "
				% SCHEMA_SHEET
				+ "imported from the header only")
		return ""
	var chunks := PackedStringArray()
	var row_idx := 1
	while rows.has(row_idx) and rows[row_idx].has(0):
		chunks.append(str(rows[row_idx][0]))
		row_idx += 1
	if chunks.is_empty():
		issues.append("Schema sheet carries no schema JSON; "
			+ "imported from the header only")
		return ""
	# Chunks after a gap row were silently dropped: the
	# first chunk alone can be valid JSON, so a truncated /
	# hand-edited schema adopted cleanly with the rest lost.
	for ri in rows.keys():
		if int(ri) > row_idx and rows[ri].has(0) \
				and str(rows[ri][0]) != "":
			issues.append("Schema sheet has schema rows after "
				+ "a gap; only the rows before the gap were read")
			break
	return "".join(chunks)

## Grid -> DatumTable. Header row is the first row holding a
## non-empty cell. See the file header for id/inference rules.
static func _grid_to_table(grid: Dictionary, p_name: String,
		issues: Array) -> Dictionary:
	var issue_box := [0]  # suppressed-issue count, see _add_issue
	var rows: Dictionary = grid.rows
	var row_indices: Array = rows.keys()
	row_indices.sort()
	var header_row := -1
	for ri in row_indices:
		for v in rows[ri].values():
			if not (v is String and v == ""):
				header_row = int(ri)
				break
		if header_row >= 0:
			break
	if header_row < 0:
		return {"error": "Sheet is empty"}
	if header_row > 0:
		_add_issue(issues, issue_box, "%d empty %s above the header skipped"
			% [header_row, DatumText.plural(header_row, "row", "rows")])
	var header: Dictionary = rows[header_row]
	var width := 0
	for ci in header.keys():
		if not (header[ci] is String and header[ci] == ""):
			width = maxi(width, int(ci) + 1)
	if width == 0:
		return {"error": "Sheet header row is empty"}
	var first := _cell_text(header.get(0, "")).strip_edges()
	# Unreal's Row Name header counts as the id column, like CSV import —
	# "Name" would otherwise become a data column while row_1… ids would be
	# synthesized over the real keys. A blank first header only counts when
	# data columns follow it (a lone blank header is the synthesize case).
	var has_id := DatumTable._is_id_header(first) \
		and not (first == "" and width <= 1)
	if not has_id:
		_add_issue(issues, issue_box, "First column is not 'id'; row ids "
			+ "synthesized as row_1, row_2, …")
	var start_col := 1 if has_id else 0
	if width - start_col > MAX_IMPORT_COLUMNS:
		return {"error": "Sheet header spans %d data columns, "
			% (width - start_col)
			+ "past the %d-column import limit; delete unused "
			% MAX_IMPORT_COLUMNS
			+ "columns or split the sheet"}
	# Data rows first: inference needs the values.
	var data_rows: Array = []  # [sheet_row_idx, {col: value}]
	var skipped_empty := 0
	for ri in row_indices:
		if int(ri) <= header_row:
			continue
		var row: Dictionary = rows[ri]
		var any := false
		for v in row.values():
			if not (v is String and v == ""):
				any = true
				break
		if not any:
			skipped_empty += 1
			continue
		data_rows.append([int(ri), row])
	grid["skipped_empty_rows"] = skipped_empty
	# Column definitions from the header. A foreign label cleaned to an
	# identifier keeps the original as the column's display_name, like
	# CSV/JSON import — an Arabic header would otherwise become "column"
	# with the label lost entirely.
	var col_defs: Array = []  # {name, spec or "", col_idx, display}
	var inferred := {}
	var used_names := {}
	var rename_next := {}  # lower base name -> next suffix to try
	var need_infer: Array = []  # col_idx awaiting _infer_types
	for ci in range(start_col, width):
		var raw := _cell_text(header.get(ci, "")).strip_edges()
		var col_name := raw
		var spec := ""
		var colon := raw.find(":")
		if colon > 0:
			var maybe_spec := raw.substr(colon + 1).strip_edges()
			var parsed := DatumTable.parse_type_spec(maybe_spec)
			if str(parsed.get("type", "")) in DatumTable.TYPES:
				col_name = raw.substr(0, colon).strip_edges()
				spec = maybe_spec
			elif raw.substr(0, colon).strip_edges().is_valid_identifier() \
					and maybe_spec.is_valid_identifier():
				# "n:foo" is a type attempt, not a weird name:
				# name the unknown type instead of reporting a
				# bogus identifier problem while inferring.
				_add_issue(issues, issue_box, "Header '%s': unknown type '%s'; "
					% [DatumText._bounded_text(raw),
						DatumText._bounded_text(maybe_spec)]
					+ "column imported with an inferred type")
		if col_name == "":
			col_name = "column_%d" % (ci + 1)
			_add_issue(issues, issue_box, "Header cell %s is empty; column named "
				% _cell_ref(ci, header_row + 1) + "'%s'" % col_name)
		var label := col_name
		var display := ""
		var clean := _identifier(col_name)
		if clean != col_name:
			display = DatumTable._import_display_label(label)
			_add_issue(issues, issue_box, "Column name '%s' is not a valid "
				% DatumText._bounded_text(col_name)
					+ "identifier; imported as '%s'"
					% DatumText._bounded_text(clean)
					+ DatumTable._import_label_note(label, display))
			col_name = clean
		if DatumText._identity_key(col_name) == "id":
			col_name = "id_value"
			if display == "":
				display = DatumTable._import_display_label(label)
			_add_issue(issues, issue_box, "Data column named 'id' imported as "
				+ "'id_value' (id is the row id)")
		if used_names.has(DatumText._identity_key(col_name)):
			# Resume the suffix search where this base name
			# left off: restarting at 2 made 1,024 identical
			# headers quadratic in formatted-name lookups.
			# The used_names check still guards suffixes a
			# literal header claimed in between.
			var base_lower := DatumText._identity_key(col_name)
			var n := int(rename_next.get(base_lower, 2))
			while used_names.has(DatumText._identity_key(col_name + "_%d" % n)):
				n += 1
			_add_issue(issues, issue_box, "Duplicate column name '%s'; imported "
				% DatumText._bounded_text(col_name)
					+ "as '%s_%d'"
					% [DatumText._bounded_text(col_name), n])
			rename_next[base_lower] = n + 1
			col_name = col_name + "_%d" % n
		used_names[DatumText._identity_key(col_name)] = true
		if spec == "":
			need_infer.append(ci)
		col_defs.append({"name": col_name, "spec": spec,
			"col_idx": ci, "display": display})
	if not need_infer.is_empty():
		# One pass over the data rows for every inferred
		# column: per-column _infer_type rescanned all rows
		# per column (a sparse 20k-row x 200-column sheet
		# took ~34 s; shared VM, ratio only).
		var inferred_specs := _infer_types(data_rows, need_infer)
		for def in col_defs:
			if str(def.spec) == "":
				def.spec = str(inferred_specs[int(def.col_idx)])
				inferred[str(def.name)] = def.spec
	var t := DatumTable.new()
	t.table_name = p_name
	var header_specs: Array = []
	for def in col_defs:
		# Names were de-duplicated case-insensitively above
		# (used_names), so the duplicate scan is provably
		# empty; skipping it keeps a 1,024-column header
		# linear (see DatumTable._add_column).
		var err := t._add_column(str(def.name), str(def.spec),
			false, [], "string", "", false, "", "", [],
			str(def.get("display", "")), true)
		if err != "":
			return {"error": "Column '%s': %s" % [def.name, err]}
		header_specs.append(DatumTable.type_spec(
			t.columns[t.columns.size() - 1]))
	# Column defaults coerced once, not per sparse/bad cell
	# (_default_copy re-coerced every time: half the cost of a
	# sparse 50k x 20 import).
	var defaults: Array = []
	var plans: Array = []
	for col in t.columns:
		defaults.append(_column_default(col))
		plans.append(DatumTable._exact_plan(col))
	var seen_ids := {}
	var synth := 0
	var null_markers := 0
	# Sparse/bad cells by column name -> row indices, for the
	# schema-default refill in import_bytes. One Array per column:
	# one [row, name] Array per cell was a million small arrays
	# on a sparse 50k x 20 sheet.
	var default_filled := {}
	# Placeholder cells _store_cell marked (error/missing
	# shared/bad bool/no-cache formula/unknown type), by
	# "sheet_row_idx,col_idx": they join the sparse/bad
	# cells below in _import_refused_cells so a merge of
	# this sheet keeps existing values instead of
	# overwriting them with defaults (CSV/JSON merge
	# already did; XLSX merge reported ok=true over the
	# loss).
	var grid_refused: Dictionary = {}
	var grid_counters = grid.get("counters", {})
	if grid_counters is Dictionary \
			and (grid_counters as Dictionary).get(
				"refused_cells") is Dictionary:
		grid_refused = grid_counters.refused_cells
	for entry in data_rows:
		var sheet_row := int(entry[0]) + 1
		var row: Dictionary = entry[1]
		var rid := ""
		if has_id:
			rid = _cell_text(row.get(0, "")).strip_edges()
			if row.has(0) and row[0] is String \
					and str(row[0]) != rid and rid != "" \
					and _issue_slot(issues, issue_box):
				issues.append("Row %d: row id '%s' had surrounding "
					% [sheet_row,
						DatumText._bounded_text(str(row[0]))]
					+ "whitespace; trimmed")
		else:
			synth += 1
			rid = "row_%d" % synth
		for ci in row.keys():
			if int(ci) >= width \
					and not (row[ci] is String and row[ci] == "") \
					and _issue_slot(issues, issue_box):
				issues.append("Row %d: value in column %s is "
					% [sheet_row, _cell_ref(int(ci), sheet_row)]
					+ "beyond the header; ignored")
		if rid == "":
			if _issue_slot(issues, issue_box):
				issues.append("Row %d: row id is empty; row skipped"
					% sheet_row)
			continue
		if seen_ids.has(DatumText._identity_key(rid)):
			if _issue_slot(issues, issue_box):
				var first_id := str(
					seen_ids[DatumText._identity_key(rid)])
				issues.append("Row %d: duplicate row id '%s'; row "
					% [sheet_row, DatumText._bounded_text(rid)]
					+ "skipped" if first_id == rid else
					"Row %d: row id '%s' differs only by case or unicode composition "
					% [sheet_row, DatumText._bounded_text(rid)]
					+ "from '%s'; row skipped"
					% DatumText._bounded_text(first_id))
			continue
		seen_ids[DatumText._identity_key(rid)] = rid
		var vals := {}
		var refused := {}
		for di in col_defs.size():
			var def: Dictionary = col_defs[di]
			var ci := int(def.col_idx)
			var col: Dictionary = t.columns[di]
			if not row.has(ci):
				# Sparse Excel cell: store the default, like
				# CSV import does, so validate() does not flag
				# every blank spreadsheet cell as missing.
				# Refused for merge, like a missing JSON
				# value: the sheet supplied nothing here, so
				# merging must not reset the existing cell
				# to the default.
				vals[str(def.name)] = _copy_value(defaults[di])
				_mark_default_filled(default_filled,
					str(def.name), t.rows.size())
				refused[str(def.name)] = str(grid_refused.get(
					"%d,%d" % [int(entry[0]), ci],
					"missing value in source row"))
				continue
			var grid_reason := str(grid_refused.get(
				"%d,%d" % [int(entry[0]), ci], ""))
			if grid_reason != "":
				refused[str(def.name)] = grid_reason
			if row[ci] is String \
					and str(col.get("type", "")) \
						in ["int", "float", "bool"] \
					and DatumTable._is_null_marker(
						str(row[ci])):
				# A database null marker in a numeric/
				# bool column is an empty cell: default,
				# existing kept on merge, counted below.
				vals[str(def.name)] = _copy_value(
					defaults[di])
				_mark_default_filled(default_filled,
					str(def.name), t.rows.size())
				if not refused.has(str(def.name)):
					refused[str(def.name)] = \
						"null marker in source row"
				null_markers += 1
				continue
			var value = _prepare_value(row[ci], col)
			# Already-exact cells skip coerce: an enum
			# column paid opts.has() — a linear scan of
			# the option list — per cell (2,000 options x
			# 5,000 rows was most of the import), where
			# CSV/JSON import already judge by plan set.
			var plan: Array = plans[di]
			var kind := int(plan[0])
			if kind == 3 and value is int:
				vals[str(def.name)] = float(value)
				continue
			if kind != 10 and DatumTable._exact_scalar(
					value, kind, plan[1]):
				vals[str(def.name)] = value
				continue
			var res := DatumTable.coerce(value, col)
			if res.ok:
				vals[str(def.name)] = res.value
			else:
				if _issue_slot(issues, issue_box):
					issues.append("Row %d, %s: %s"
						% [sheet_row, str(def.name), res.error])
				vals[str(def.name)] = _copy_value(defaults[di])
				_mark_default_filled(default_filled,
					str(def.name), t.rows.size())
				if not refused.has(str(def.name)):
					refused[str(def.name)] = str(res.error)
		t.rows.append({"id": rid, "values": vals})
		if not refused.is_empty():
			t._import_refused_cells[rid] = refused
	if null_markers > 0:
		issues.append(("%d null-marker %s (NULL / \\N / " \
			% [null_markers,
				DatumText.plural(null_markers, "cell", "cells")])
			+ "N/A) imported as empty in numeric/bool "
			+ "columns")
	if int(issue_box[0]) > 0:
		issues.append("%d more row/cell %s not listed "
			% [int(issue_box[0]), DatumText.plural(int(issue_box[0]), "issue", "issues")] + "individually")
	return {"error": "", "table": t, "inferred": inferred,
		"header_specs": header_specs,
		"default_filled": default_filled,
		"synthesized_ids": not has_id}

static func _cell_text(v: Variant) -> String:
	if v is String:
		return v
	if v is bool:
		return "true" if v else "false"
	if v is float:
		if is_finite(v) and v == floor(v) \
				and absf(v) <= float(_EXACT_INT):
			return DatumCoerce._integral_float_text(v)
		return DatumTable.value_to_text(v)
	return DatumTable.value_to_text(v)

## Adapt a sheet value to the column it lands in: numbers and
## bools heading for a text-like column become their canonical
## text; text numbers with thousands separators / a percent
## sign heading for a numeric column become numbers. Everything
## else goes to coerce as-is.
static func _prepare_value(v: Variant, col: Dictionary) -> Variant:
	var ctype := str(col.get("type", "string"))
	if ctype in ["string", "stringname", "enum", "ref",
			"texture", "scene", "resource"] \
			and (v is float or v is bool):
		return _cell_text(v)
	if ctype in ["int", "float"] and v is String:
		var s := str(v).strip_edges()
		if s.ends_with("%"):
			# _parse_float_text, not to_float: "1e999%"
			# spammed an engine WARNING before refusal.
			var body := s.left(s.length() - 1).strip_edges()
			if body.is_valid_float():
				var parsed := DatumTable._parse_float_text(body)
				if bool(parsed.ok):
					return float(parsed.value) / 100.0
			return v
		if s.contains(",") and _is_thousands_grouped(s):
			return s.replace(",", "")
	return v

## Valid thousands grouping only: "1,234", "12,345,678.5",
## "-1,234". A comma decimal ("1,5") or bad grouping
## ("12,34,567") is left for coerce to refuse by name instead
## of silently reading as 15 / 1234567.
static func _is_thousands_grouped(s: String) -> bool:
	var body := s.trim_prefix("-").trim_prefix("+")
	var dot := body.find(".")
	var int_part := body if dot < 0 else body.left(dot)
	var frac_part := "" if dot < 0 else body.substr(dot + 1)
	if dot >= 0 and (frac_part.is_empty()
			or not frac_part.is_valid_int()):
		return false
	var groups := int_part.split(",")
	if groups.size() < 2:
		return false
	for i in groups.size():
		var g := str(groups[i])
		if not g.is_valid_int() or g.begins_with("-") \
				or g.begins_with("+"):
			return false
		if i == 0:
			if g.length() > 3:
				return false
		elif g.length() != 3:
			return false
	return true

static func _infer_type(data_rows: Array, col_idx: int) -> String:
	return str(_infer_types(data_rows, [col_idx])[col_idx])

## {col_idx: spec} for every column in col_indices, one pass
## over the rows' present cells.
static func _infer_types(data_rows: Array,
		col_indices: Array) -> Dictionary:
	var state := {}
	for ci in col_indices:
		# [seen_bool, seen_num, seen_text, all_int]
		state[int(ci)] = [false, false, false, true]
	for entry in data_rows:
		var row: Dictionary = entry[1]
		for ci in row.keys():
			if not state.has(ci):
				continue
			var v = row[ci]
			if v is String and (v == "" \
					or DatumTable._is_null_marker(v)):
				# NULL/\N/N/A text is a blank, not text
				# poisoning a numeric column to string.
				continue
			var st: Array = state[ci]
			if v is bool:
				st[0] = true
			elif v is float:
				st[1] = true
				# -0.0 is not int-shaped: int has no sign,
				# so inferring int stored +0 silently.
				if v != floor(v) or absf(v) > float(_EXACT_INT) \
						or (v == 0.0 and 1.0 / v < 0.0):
					st[3] = false
			else:
				st[2] = true
	var out := {}
	for ci in col_indices:
		var st: Array = state[int(ci)]
		if st[0] and not st[1] and not st[2]:
			out[int(ci)] = "bool"
		elif st[1] and not st[0] and not st[2]:
			out[int(ci)] = "int" if st[3] else "float"
		else:
			out[int(ci)] = "string"
	return out

static func _identifier(raw: String) -> String:
	if raw.is_valid_identifier():
		return raw
	# One pass, parts joined once, underscore runs collapsed
	# inline: out += ch plus the while-replace collapse was
	# quadratic on a long crafted header name (50k dashes
	# took ~110 ms; shared VM). Mapped text holds no
	# whitespace (space/tab map to "_"), so the old
	# strip_edges was a no-op here.
	var parts := PackedStringArray()
	var prev_us := false
	for i in raw.length():
		var ch := raw[i]
		var c := ch if (ch == "_" or ch.is_valid_identifier()
			or ch.is_valid_int()) else "_"
		if c == "_":
			if prev_us:
				continue
			prev_us = true
		else:
			prev_us = false
		parts.append(c)
	var out := "".join(parts).trim_prefix("_").trim_suffix("_")
	if out == "":
		return "column"
	if out[0].is_valid_int():
		out = "_" + out
	return out

## Adopt the schema sheet when it describes exactly the header's
## columns (same names, same type specs) — the CSV schema-line
## rule. Otherwise the header wins and the loss is named.
static func _apply_schema(t: DatumTable, schema_text: String,
		p_name: String, header_specs: Array) -> Array:
	# The schema JSON gets the same numeric guards as every
	# other JSON action: parsed unguarded, a big-int default /
	# editor_meta rounded silently (9007199254740993 ->
	# ...992) and 1e400 became inf, which the probe below
	# then stringified as 1e99999. Named, header wins.
	for token in DatumTable._big_json_ints(schema_text):
		return ["Schema sheet: integer %s is past the exact "
			% str(token)
			+ "JSON number range and was rounded; imported "
			+ "from the header only (constraints not carried)"]
	var guarded := DatumTable._guard_json_exponents(schema_text)
	if not (guarded[1] as Array).is_empty():
		return ["Schema sheet: number %s is outside the finite "
			% str(guarded[1][0])
			+ "JSON number range (overflow/underflow); "
			+ "imported from the header only (constraints "
			+ "not carried)"]
	var nul := DatumJsonGuard._json_nul_replaced(str(guarded[0]))
	var json := JSON.new()
	if json.parse(str(nul[0])) != OK \
			or not (json.data is Dictionary) \
			or not ((json.data as Dictionary).get("columns")
				is Array):
		return ["Schema sheet is not valid Datum schema JSON; "
			+ "imported from the header only (constraints not "
			+ "carried)"]
	var data: Dictionary = json.data
	var issues: Array = []
	# Duplicate keys: the parser kept the last value silently.
	for dup_key in DatumTable._duplicate_json_keys(schema_text):
		issues.append("Schema sheet: duplicate key \"%s\"; the parser kept the last value and dropped the earlier ones" % DatumTable._bounded_text(dup_key))
	if bool(nul[1]):
		issues.append("Schema sheet: \\u0000 escape imported as U+FFFD")
	if nul.size() > 2 and bool(nul[2]):
		issues.append("Schema sheet: unpaired surrogate escape imported as U+FFFD")
	var unknown_box := [0]
	for k in data.keys():
		if str(k) not in ["table_name", "columns", "editor_meta"] \
				and _issue_slot(issues, unknown_box):
			issues.append(
				"Schema sheet: unknown field "
				+ DatumText._bounded_text(str(k)))
	if int(unknown_box[0]) > 0:
		issues.append("Schema sheet: %d more unknown %s "
			% [int(unknown_box[0]), DatumText.plural(int(unknown_box[0]), "field", "fields")] + "not listed individually")
	var probe_data := {"table_name": data.get("table_name", p_name),
		"columns": data.columns, "rows": []}
	if data.has("editor_meta"):
		probe_data["editor_meta"] = data["editor_meta"]
	var probe := DatumTable.from_json(JSON.stringify(probe_data))
	if probe.get("table") == null:
		return ["Schema sheet could not be read; imported from "
			+ "the header only (constraints not carried)"]
	var schema_table: DatumTable = probe.table
	var matches: bool = schema_table.columns.size() \
		== t.columns.size()
	if matches:
		for i in t.columns.size():
			var sc: Dictionary = schema_table.columns[i]
			if str(sc.get("name", "")) \
					!= str(t.columns[i].get("name", "")) \
					or DatumTable.type_spec(sc) \
						!= str(header_specs[i]):
				matches = false
				break
	if not matches:
		issues.append("Schema sheet does not match the header row "
			+ "(columns edited since export?); header wins, "
			+ "constraints not carried")
		return issues
	t.columns = schema_table.columns
	t.editor_meta = schema_table.editor_meta
	var schema_issue_set := {}
	for schema_issue in t.validate():
		schema_issue_set[schema_issue] = true
	for issue in probe.issues:
		if not schema_issue_set.has(issue):
			issues.append(str(issue))
	# A stored "" is a name too: requiring non-empty here
	# silently renamed an unnamed table to 'Imported' on
	# round-trip while the export report said ok (JSON
	# import kept ""). Absence (no key / non-string) is
	# the only case that keeps the import name.
	if p_name == "Imported" and data.get("table_name") is String:
		t.table_name = str(data.table_name)
	return issues
