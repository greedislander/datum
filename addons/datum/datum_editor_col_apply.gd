@tool
extends RefCounted
## Add/Edit Column apply and Fill Column: validating the
## dialog's Default field, adding a column with its chosen
## default and rules, applying an edit (rename fallout,
## struct-field migration, constraint relevance), and the
## Fill Column dialog open/apply. Static — the editor state
## it reads or replaces and the editor helpers it calls back
## into ride on the host passed by datum_editor.gd's same-name
## wrappers. The dialog itself (build, open, per-type sync,
## constraint parsing) lives in datum_editor_col_dialog.gd.
## Native editor theme only.

const Helpers := preload("datum_editor_helpers.gd")
const EditorText := preload("datum_editor_text.gd")

## Commit the focused cell; true when it was refused.
## The refusal already named the reason and queued focus
## back on the bad cell, so the action must stop instead
## of running on the old value and overwriting the
## refusal with its own success (Save even cleared the
## dirty flag over the refused edit). The flag is
## consumed here so it cannot eat the next Enter.
static func _commit_refused(ed) -> bool:
	ed._commit_focused()
	if ed._nav_suppressed:
		ed._nav_suppressed = false
		return true
	return false

## Adding a column the category filter hides (or editing
## one out of the shown category) reported plain success
## while the column vanished from the grid.
static func _category_hidden_note(ed, cn: String) -> String:
	if not ("_category_filter_set" in ed) \
			or not ed._category_filter_set or not ed.table:
		return ""
	var col: Dictionary = ed.table.get_column(cn)
	if col.is_empty() or ed._column_visible(col):
		return ""
	return " The category filter hides it — Esc shows all columns."

static func _on_add_column(ed) -> void:
	if ed._locked_refuse("changing columns"): return
	var parsed: Dictionary = ed._parse_col_constraints()
	if not parsed.ok:
		ed._set_col_advanced(true)  # the bad field lives there
		ed._col_dialog_fail(str(parsed.error)); return
	var type: String = ed.col_type.get_item_text(ed.col_type.selected)
	var element: String = ed.col_element.get_item_text(ed.col_element.selected)
	var inner: String = ed.col_inner.get_item_text(ed.col_inner.selected) \
		if ed.col_inner and ed.col_inner.selected >= 0 else "string"
	var nested: bool = type == "array" and element == "array"
	ed._pending_struct_fields = []
	if type == "struct" or (type == "array" and element == "struct"):
		var fields_res: Dictionary = ed._parse_struct_fields(
			ed.col_fields.text if ed.col_fields else "")
		if not fields_res.ok:
			ed._col_dialog_fail(str(fields_res.error)); return
		ed._pending_struct_fields = fields_res.fields
	if (ed._type_needs_core(type) or (type == "array"
			and ed._element_needs_core(element))
			or (nested and ed._element_needs_core(inner))) \
			and not ed._is_editing_column():
		ed._col_dialog_fail("Type '%s' needs core support that is not in this build yet — pick another type, or update the addon core." % (
			type if ed._type_needs_core(type) else element))
		return
	var opts: Array = []
	if type == "enum" or (type == "array" and element == "enum") \
			or (nested and inner == "enum"):
		if ed._is_editing_column() and ed.col_options.text == ed._col_edit_options_text:
			opts = DatumTable._deep_copy(ed._col_edit_options_orig)
		else:
			opts = Array(ed.col_options.text.split("|")).map(func(s): return s.strip_edges()).filter(func(s): return s != "")
		if opts.is_empty():
			ed._col_dialog_fail("Enum needs at least one option, e.g. common|rare|epic."); return
	var resolved := _resolve_col_default(ed, type, element, opts, parsed.values)
	if not resolved.ok:
		ed._col_dialog_fail(str(resolved.error)); return
	if ed._is_editing_column():
		_apply_edit_column(ed, opts, parsed.values, resolved.value); return
	var new_name: String = ed.col_name.text.strip_edges()
	# Rows add_column is about to fill with the type default: they
	# must get the chosen default instead. A stale value already
	# stored under this name is data, not a fill, and stays.
	var fill_rows: Array = []
	var corrupt_rows := 0
	for r in ed.table.rows:
		if not (r is Dictionary):
			continue
		if DatumTable._values_corrupt(r):
			# Core add_column skips such rows (validate flags them); the
			# fill below would otherwise replace their non-object values
			# with {} and report success, destroying whatever they held.
			corrupt_rows += 1
		elif not (r.get("values") is Dictionary \
				and (r["values"] as Dictionary).has(new_name)):
			fill_rows.append(r)
	var pushed: bool = ed._snapshot()
	# The element/ref rows hide when they do not apply, but
	# their last selection/text survives a type switch;
	# pass only what the chosen type carries, or the core
	# (rightly) refuses the misplaced argument.
	var value_type: String = inner if nested \
		else element if type == "array" else type
	var err: String = ed.table.add_column(new_name, type,
		ed.col_required.button_pressed, opts,
		element if type == "array" else "string",
		ed.col_ref.text.strip_edges() if value_type == "ref" else "",
		false, "",
		inner if nested else "",
		ed._pending_struct_fields if type == "struct"
			or (type == "array" and element == "struct") else [],
		ed.col_display_name.text.strip_edges()
			if ed.col_display_name else "")
	if err != "":
		if pushed: ed._discard_snapshot()
		ed._col_dialog_fail(err); return
	var col: Dictionary = ed.table.columns[ed.table.columns.size() - 1]
	# Composite schema the core add_column signature does not
	# carry: patch it onto the new column (like unique/category).
	if nested:
		col["inner_type"] = inner
	if type == "struct":
		col["fields"] = DatumTable._deep_copy(ed._pending_struct_fields)
	if type == "array" and ed.col_unique.button_pressed:
		col["unique"] = true
	# Guarded: headless logic tests drive this dialog unbuilt
	# (no checkbox), like col_default in _resolve_col_default.
	# A non-empty default filled into several rows duplicates
	# at once; those cells tint until made distinct, as with
	# enabling the rule on existing duplicates in Edit column.
	if ed.col_unique_rows and ed.col_unique_rows.button_pressed:
		col["unique_rows"] = true
	for k in parsed.values: col[k] = parsed.values[k]
	if ed.col_category and ed.col_category.text.strip_edges() != "":
		# Reuse the existing spelling: typing "combat"
		# beside a "Combat" category minted a twin the
		# filter then treated as a different category.
		col["category"] = EditorText._canonical_category(
			ed.table, ed.col_category.text)
	col["default"] = DatumTable._deep_copy(resolved.value) \
		if resolved.value is Array or resolved.value is Dictionary else resolved.value
	for r in fill_rows:
		# Missing values key only (corrupt rows never reach
		# fill_rows): creating the object is a repair, not a loss.
		if not r.has("values"): r["values"] = {}
		(r["values"] as Dictionary)[new_name] = DatumTable._deep_copy(col["default"]) \
			if col["default"] is Array or col["default"] is Dictionary else col["default"]
	if ed._col_insert_at >= 0:
		# Insert beside the column whose menu opened the dialog
		# instead of appending and making the user move it back.
		ed.table.columns.remove_at(ed.table.columns.size() - 1)
		ed.table.columns.insert(clampi(ed._col_insert_at, 0, ed.table.columns.size()), col)
		ed._col_insert_at = -1
	ed.table.emit_changed()
	ed._animate_dialog_out(ed.col_dialog)
	ed._log_history("add column", "%s : %s" % [new_name, type])
	ed._say("Column %s added (default %s).%s%s" % [new_name,
		DatumTable.value_to_text(col["default"]),
		" %d corrupt %s left untouched (Validate lists them)." % [corrupt_rows, ed._plural(corrupt_rows, "row", "rows")]
			if corrupt_rows > 0 else "",
		_category_hidden_note(ed, new_name)])
	# Land in the new column's first cell, ready to fill it.
	ed._focus_first_shown(ed._focus_col_for(new_name))
	ed.refresh()

## The dialog's Default field as a validated value. Blank = type
## default, but even that must obey the rules being set (min 5 with
## a blank int default silently seeded every new row at 0, below
## its own min — Validate then flagged the schema itself).
## Required is exempt: a required string column legitimately starts
## rows empty-and-tinted until typed. {ok, error, value}
static func _resolve_col_default(ed, type: String, element: String, opts: Array,
		constraints: Dictionary) -> Dictionary:
	var probe := {"name": ed.col_name.text.strip_edges(), "type": type,
		"required": false, "options": opts, "element_type": element,
		"ref_table": ed._col_edit_ref_orig if ed._is_editing_column() \
			and ed.col_ref.text == ed._col_edit_ref_text else ed.col_ref.text.strip_edges()}
	for k in constraints: probe[k] = constraints[k]
	if type == "array" and element == "array":
		probe["inner_type"] = ed.col_inner.get_item_text(
			ed.col_inner.selected) if ed.col_inner \
			and ed.col_inner.selected >= 0 else "string"
	if type == "struct" or (type == "array" and element == "struct"):
		probe["fields"] = DatumTable._deep_copy(ed._pending_struct_fields) \
			if not ed._pending_struct_fields.is_empty() \
			else ed._struct_fields_of(ed.table.get_column(ed.col_edit_target)) \
				if ed._is_editing_column() else []
	if type == "array" and ed.col_unique.button_pressed:
		probe["unique"] = true
	if ed.col_unique_rows and ed.col_unique_rows.button_pressed:
		probe["unique_rows"] = true
	# Headless logic tests drive this dialog unbuilt (no field):
	# fall back to the stored default instead of dereferencing null.
	var default_text: String = ed.col_default.text if ed.col_default else \
		(ed._col_edit_default_text if ed._is_editing_column() else "")
	var value: Variant
	if ed._is_editing_column() and default_text == ed._col_edit_default_text:
		# Unchanged field keeps the exact stored value (edge spaces,
		# color precision, array form) like options/pattern/ref.
		value = DatumTable._deep_copy(ed._col_edit_default_orig) \
			if ed._col_edit_default_orig is Array \
			or ed._col_edit_default_orig is Dictionary else ed._col_edit_default_orig
		if value == null:
			value = ed.table.get_column(ed.col_edit_target).get("default",
				DatumTable.default_for(type, opts))
	elif default_text == "" or (type not in ["string", "enum"] \
			and default_text.strip_edges() == ""):
		value = ed._composite_default(probe) \
			if type in ["struct", "curve", "gradient"] \
			else DatumTable.default_for(type, opts)
	elif type in ["struct", "curve", "gradient"] \
			or (type == "array" and element in ["array", "struct"]):
		# Typed composite default is JSON of the stored shape,
		# e.g. {"points": [[0, 0], [1, 1]]} or [[1, 2], [3]].
		# Through coerce, like a cell of this type: a bare
		# JSON.parse stored a \u0000 escape as U+FFFD, kept
		# the last of duplicate keys, rounded ints past
		# 2^53, warned on 1e999, and kept the non-canonical
		# form (float hp, missing fields, unsorted points)
		# under a successful "Column added".
		var cres := DatumTable.coerce(default_text, probe)
		if not cres.ok:
			return {"ok": false, "value": null,
				"error": "Default must be JSON for a %s column (blank = %s): %s" % [
					ed._type_label(probe),
					ed._composite_summary_text(probe,
						ed._composite_default(probe)),
					str(cres.error)]}
		value = cres.value
	elif ed._type_needs_core(type) or (type == "array"
			and ed._element_needs_core(element)):
		value = ed._extra_type_value(type, default_text)
	else:
		var res := DatumTable.coerce(default_text, probe)
		if not res.ok:
			return {"ok": false, "error": "Default: " + str(res.error), "value": null}
		value = res.value
	# Editing struct fields migrates the (unchanged) default
	# too, or cell_issue would refuse it for the removed field.
	if ed._is_editing_column() and not ed._pending_struct_fields.is_empty() \
			and (type == "struct"
				or (type == "array" and element == "struct")):
		var migrate_default := func(old_val: Dictionary) -> Dictionary:
			var new_val := {}
			for f in ed._pending_struct_fields:
				new_val[str(f.name)] = old_val.get(str(f.name),
					ed._field_default(f))
			return new_val
		if type == "struct" and value is Dictionary:
			value = migrate_default.call(value)
		elif type == "array" and value is Array:
			var migrated: Array = []
			for elem in value:
				migrated.append(migrate_default.call(elem) \
					if elem is Dictionary else elem)
			value = migrated
	var issue := "" if ed._type_needs_core(type) \
		or (type == "array" and ed._element_needs_core(element)) \
		else DatumTable.cell_issue(probe, value)
	if issue != "":
		return {"ok": false, "value": null,
			"error": "Default %s breaks the column rules: %s. Set a Default that fits." % [
				DatumTable.value_to_text(value), issue]}
	return {"ok": true, "error": "", "value": value}

static func _apply_edit_column(ed, opts: Array, constraints: Dictionary, default_value: Variant) -> void:
	var target: String = ed.col_edit_target
	var new_name: String = ed.col_name.text.strip_edges()
	if ed.table.get_column(target).is_empty():
		# Deleted (or undone away) while the dialog was open: writing
		# the rules into a detached Dictionary reported "updated"
		# for a column that no longer exists.
		ed._col_dialog_fail("Column '%s' no longer exists — close this dialog and check the table (Undo may restore it)." % target)
		return
	# Duplicate definitions: the writes below land on the
	# first definition only (rename refuses outright), so
	# saving reported "updated" over an ambiguous schema.
	var dup_issue: String = ed.table._duplicate_definition_issue(target)
	if dup_issue != "":
		ed._col_dialog_fail(dup_issue)
		return
	var pushed: bool = ed._snapshot()
	if new_name != target:
		var err: String = ed.table.rename_column(target, new_name)
		if err != "":
			if pushed: ed._discard_snapshot()
			ed._col_dialog_fail(err); return
		if ed._col_widths.has(target):
			ed._col_widths[new_name] = ed._col_widths[target]
			ed._col_widths.erase(target)
			ed._stash_widths()
		if ed.sort_col == target and ("_has_sort" not in ed or ed._has_sort) \
				and not ("_sort_by_row_id" in ed and ed._sort_by_row_id):
			ed.sort_col = new_name
		for c in ed.filter_conditions:
			if str(c.get("column", "")) == target \
					and c.get("row_id") != true:
				c["column"] = new_name
		for rule in ed.cond_rules:
			if rule is Dictionary and str(rule.get("column", "")) == target:
				rule["column"] = new_name
		# The remembered export set names columns too:
		# leaving the old name there silently dropped the
		# renamed column from the next export.
		for i in ed._export_columns.size():
			if str(ed._export_columns[i]) == target:
				ed._export_columns[i] = new_name
		# Dialog targets name the column too: leaving the
		# old name in stats/fill made the next Statistics
		# copy / Fill apply aim at a column that no longer
		# exists (undo carries them back via the snapshot).
		if ed.stats_col == target:
			ed.stats_col = new_name
		if ed.fill_target == target:
			ed.fill_target = new_name
		if ed.retype_target == target:
			ed.retype_target = new_name
		ed._follow_prop_filter({target: new_name}, {})
		if ed._focused_col_name == target:
			ed._focused_col_name = new_name
		ed._persist_workspace_prefs()
	var col: Dictionary = ed.table._live_column(new_name)  # Edit Column writes the schema; get_column is a copy
	if ed.col_display_name:
		var alias: String = ed.col_display_name.text.strip_edges()
		if alias != "" and alias != new_name:
			col["display_name"] = alias
		else:
			col.erase("display_name")
	if ed.col_category:
		if ed.col_category.text.strip_edges() != "":
			col["category"] = EditorText._canonical_category(
				ed.table, ed.col_category.text)
		else:
			col.erase("category")
	col["required"] = ed.col_required.button_pressed
	col["default"] = DatumTable._deep_copy(default_value) \
		if default_value is Array or default_value is Dictionary else default_value
	var type := str(col.get("type", ""))
	if (type == "struct" or ed._is_array_of_struct(col)) \
			and not ed._pending_struct_fields.is_empty() \
			and ed._struct_fields_of(col) != ed._pending_struct_fields:
		# Field edit migrates every row: kept fields keep their
		# values (coerced when the field type changed), new
		# fields start at their type default, removed fields go.
		# Corrupt (non-dict) cells/elements stay for validate().
		var old_fields: Array = ed._struct_fields_of(col)
		col["fields"] = DatumTable._deep_copy(ed._pending_struct_fields)
		var migrate := func(old_val: Dictionary) -> Dictionary:
			var new_val := {}
			for f in ed._pending_struct_fields:
				var fname := str(f.name)
				var kept: Variant = null
				var have := false
				for of in old_fields:
					if str(of.name) == fname and old_val.has(fname):
						kept = old_val[fname]
						have = true
						if ed._field_type_label(of) \
								!= ed._field_type_label(f):
							var cres := DatumTable.coerce(kept,
								ed._field_column_dict(f))
							kept = cres.value if cres.ok \
								else ed._field_default(f)
						break
				new_val[fname] = kept if have \
					else ed._field_default(f)
			return new_val
		for r in ed.table.rows:
			if not (r is Dictionary) \
					or not (r.get("values") is Dictionary):
				continue
			var vals: Dictionary = r["values"]
			if type == "struct":
				if vals.get(new_name) is Dictionary:
					vals[new_name] = migrate.call(vals[new_name])
			elif vals.get(new_name) is Array:
				var migrated: Array = []
				for elem in vals[new_name]:
					migrated.append(migrate.call(elem) \
						if elem is Dictionary else elem)
				vals[new_name] = migrated
	if type == "enum" or (type == "array" and DatumTable.element_type_of(col) == "enum") \
			or (ed._is_nested_array(col) and ed._inner_type_of(col) == "enum"):
		col["options"] = opts
	if type == "ref" or (type == "array" and DatumTable.element_type_of(col) == "ref") \
			or (ed._is_nested_array(col) and ed._inner_type_of(col) == "ref"):
		col["ref_table"] = ed._col_edit_ref_orig if ed.col_ref.text == ed._col_edit_ref_text \
			else ed.col_ref.text.strip_edges()
	if type == "array":
		if ed.col_unique.button_pressed: col["unique"] = true
		else: col.erase("unique")
	# Only touch the flag when the checkbox exists: an unbuilt
	# dialog (headless logic tests) must not erase a rule it
	# never showed, the same trap as pattern/max_length below.
	if ed.col_unique_rows:
		if ed.col_unique_rows.button_pressed: col["unique_rows"] = true
		else: col.erase("unique_rows")
	# Only the constraints this dialog shows for the type are
	# edited; erasing the rest silently dropped rules set via
	# JSON/code that the dialog never displayed (pattern and
	# max_length on an enum column, min on a string column…).
	var value_type: String = ed._inner_type_of(col) \
		if ed._is_nested_array(col) \
		else DatumTable.element_type_of(col) if type == "array" else type
	var relevant: Array = []
	if value_type in ["int", "float"]: relevant.append_array(["min", "max"])
	if value_type in ["string", "stringname"]:
		relevant.append_array(["max_length", "pattern"])
	if type == "array": relevant.append_array(["min_items", "max_items"])
	for k in relevant:
		if constraints.has(k): col[k] = constraints[k]
		else: col.erase(k)
	ed.table.emit_changed()
	# Opening Edit column and saving it untouched would otherwise dirty the
	# table and add an empty undo step.
	var unchanged: bool = ed._discard_if_unchanged(pushed)
	if not unchanged:
		ed._log_history("edit column", new_name)
	ed.col_edit_target = ""
	ed._col_editing = false
	ed._animate_dialog_out(ed.col_dialog)
	ed._say("Column %s unchanged — nothing to save." % new_name if unchanged else
		"Column %s updated. Values breaking the new rules are tinted red (Validate lists them).%s" % [new_name, _category_hidden_note(ed, new_name)])
	# "" is also the id cell: only a data-column focus follows.
	if ("_focused_col" not in ed or ed._focused_col >= 1) \
			and ed._focused_col_name == target:
		ed._focused_col_name = new_name
	if ed._focused_row_known() and ed.table.has_row(ed._focused_rid):
		ed._queue_focus(ed._focused_rid, ed._focus_col_for(new_name))
	else:
		ed._focus_first_shown(ed._focus_col_for(new_name))
	ed.refresh()

static func _open_fill(ed, cn: String) -> void:
	if ed._locked_refuse("filling a column"): return
	if _commit_refused(ed): return
	ed.fill_target = cn
	var col: Dictionary = ed.table.get_column(cn)
	var type := str(col.get("type", ""))
	var type_label: String = ed._type_label(col)
	ed.fill_dialog.title = "Fill " + cn
	ed.fill_hint.text = "Set %s (%s) on all %d %s. Validated, one Undo reverts.%s" % [
		cn, type_label, ed.table.rows.size(), ed._plural(ed.table.rows.size(), "row", "rows"), ed._constraint_hint(col)]
	if type == "enum":
		ed.fill_hint.text += "\nOptions: " + Helpers.options_hint_text(col)
	elif type == "bool":
		ed.fill_hint.text += "\nType true or false."
	elif ed._is_nested_array(col) or ed._is_array_of_struct(col):
		ed.fill_hint.text += "\nType a JSON list, e.g. [[1, 2], [3]]."
	elif type == "array":
		ed.fill_hint.text += "\nType a JSON list, e.g. [\"melee\", \"steel\"], or a;b;c."
	elif type == "struct":
		ed.fill_hint.text += "\nType a JSON object, e.g. {\"hp\": 10, \"mp\": 5}."
	elif type == "curve":
		ed.fill_hint.text += "\nType JSON, e.g. {\"points\": [[0, 0], [1, 1]]}."
	elif type == "gradient":
		ed.fill_hint.text += "\nType JSON, e.g. {\"stops\": [[0, \"#000000\"], [1, \"#ffffff\"]]}."
	ed.fill_edit.text = ""
	ed.fill_error.visible = false
	# The field and its confirm action name the target, type
	# and row count; both were generic ("value for every
	# row" / no tooltip) whatever column/rows were behind.
	ed.fill_edit.placeholder_text = "one of: " \
		+ Helpers.options_hint_text(col) if type == "enum" \
		else "true or false" if type == "bool" \
		else "value for every row (%s)" % type_label
	ed.fill_edit.tooltip_text = "Value written to %s on all %d %s (Enter fills; validated, one Undo reverts)" % [
		cn, ed.table.rows.size(), ed._plural(ed.table.rows.size(), "row", "rows")]
	var fill_ok: Button = ed.fill_dialog.get_ok_button()
	fill_ok.disabled = ed.table.rows.is_empty()
	fill_ok.tooltip_text = "No rows to fill — + Add Row first, then Fill writes every row" \
		if ed.table.rows.is_empty() else \
		"Set %s on all %d %s (Enter in the field does the same; one Undo reverts)" % [
			cn, ed.table.rows.size(), ed._plural(ed.table.rows.size(), "row", "rows")]
	ed.fill_dialog.reset_size()  # refit on open: retained size left dead space
	ed.fill_dialog.popup_centered()
	ed.fill_edit.grab_focus.call_deferred()

static func _on_fill_column(ed) -> void:
	if ed._locked_refuse("filling a column"): return
	var col: Dictionary = ed.table.get_column(ed.fill_target)
	var raw: Variant = ed.fill_edit.text
	if str(col.get("type","")) == "bool":
		var t: String = ed.fill_edit.text.strip_edges().to_lower()
		if t not in ["true", "false", "1", "0", "yes", "no"]:
			ed.fill_error.text = "⚠ Type true or false."
			ed.fill_error.visible = true
			return
		raw = t in ["true", "1", "yes"]
	var pushed: bool = ed._snapshot()
	var err: String = ed.table.fill_column(ed.fill_target, raw)
	if err != "":
		if pushed: ed._discard_snapshot()
		ed.fill_error.text = "⚠ " + err
		ed.fill_error.visible = true
		return
	# Filling with the value every row already has (or filling a
	# table with no rows) changed nothing: no dirty, no undo step.
	var unchanged: bool = ed._discard_if_unchanged(pushed)
	ed._animate_dialog_out(ed.fill_dialog)
	ed._say("Every row already has that %s value — nothing changed." % ed.fill_target
		if unchanged and not ed.table.rows.is_empty() else
		"No rows to fill — nothing changed." if unchanged else
		"Filled %s on %d %s." % [ed.fill_target, ed.table.rows.size(), ed._plural(ed.table.rows.size(), "row", "rows")])
	if ed._focused_row_known() and ed.table.has_row(ed._focused_rid):
		ed._queue_focus(ed._focused_rid, ed._focus_col_for(ed.fill_target))
	else:
		ed._focus_first_shown(ed._focus_col_for(ed.fill_target))
	ed.refresh()
