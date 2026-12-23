@tool
extends RefCounted
## Grid diagnostics and view state: pruning stale filter
## conditions and conditional-format rules, the invalid-row
## set, duplicate-cell and outlier-cell maps (with their
## caches), long-value tooltips, the Highlight outliers /
## Invalid only toggles, and clearing or escaping the
## search/filter view. Static — the editor state these read
## or write (table, filter conditions, cond rules, caches,
## toggles, search box, page, pending focus) and the editor
## helpers they call back into (refresh, menus, status,
## focus, filtered rows) ride on the host passed by
## datum_editor.gd's same-name wrappers.

## Conditions naming a column that no longer exists (deleted, or an
## undo restored an older schema) would silently hide every row;
## drop them and say so via the button count instead. The same
## goes for a condition the schema edit made uncompilable (enum
## option removed, contains on a retyped int column): keeping it
## left the view labelled with the filter while _filtered_rows
## fell back to every row, so bulk scope silently covered the
## whole table. Revalidate each condition against the live
## schema and drop only the ones that no longer compile.
static func _prune_filter(ed) -> void:
	if ed.filter_conditions.is_empty() or not ed.table: return
	var core_conditions: Array = []
	for c in ed.filter_conditions:
		if not (c is Dictionary and c.get("row_id") == true):
			core_conditions.append(c)
	var row_id_ok := true
	for c in ed.filter_conditions:
		if c is Dictionary and c.get("row_id") == true \
				and str(c.get("op", "")) not in DatumTable.QUERY_OPS:
			row_id_ok = false
	if row_id_ok and (core_conditions.is_empty() \
			or ed.table.compile_query(core_conditions).ok):
		return
	var kept: Array = []
	var dropped := 0
	for c in ed.filter_conditions:
		if c is Dictionary and c.get("row_id") == true:
			# Row-id condition: valid while its op is, shadowed
			# or not (the scan tests it either way).
			if str(c.get("op", "")) in DatumTable.QUERY_OPS:
				kept.append(c)
			else:
				dropped += 1
		elif c is Dictionary and ed.table.compile_query([c]).ok:
			kept.append(c)
		else:
			dropped += 1
	if dropped == 0 and not core_conditions.is_empty() \
			and not ed.table.compile_query(core_conditions).ok:
		# Each condition compiles alone but not together:
		# keeping any subset would invent a filter the user
		# never asked for, so the whole filter goes.
		dropped = kept.size()
		kept = []
	ed.filter_conditions = kept
	ed._sync_filter_btn()
	var note := " Filter condition%s that no longer fit%s the schema removed — check the filter before bulk edits." % [
		"s" if dropped != 1 else "", "" if dropped != 1 else "s"]
	if ed.status and not ed.status.text.contains("no longer fit"):
		ed._say(ed.status.text + note if ed.status.text != ""
			else note.strip_edges())

## Merge in the rules table.editor_meta carries after an undo/redo restored
## it: undoing a column delete must bring its rule back with the column, but
## a rule added after the snapshot (rules take no undo step) must not be
## reverted by undoing an older data edit. Union, then refresh's prune drops
## whatever names a column the restored schema does not have (redo of the
## delete). A rule the user explicitly removed/cleared after the snapshot is
## tombstoned (ed._cond_rules_deleted): the union would otherwise resurrect
## it on Undo of an unrelated edit. Column-delete removal is not tombstoned,
## so its rule still comes back with the column.
static func _adopt_meta_cond_rules(ed) -> void:
	var meta_rules = ed._table_editor_meta().get("cond_rules", null)
	if not (meta_rules is Array): return
	for rule in meta_rules:
		if _cond_rule_deleted(ed, rule):
			continue
		var known := false
		for live in ed.cond_rules:
			if DatumTable._values_equal(live, rule):
				known = true
				break
		if not known:
			ed.cond_rules.append(DatumTable._deep_copy(rule))

static func _cond_rule_deleted(ed, rule: Variant) -> bool:
	for gone in ed._cond_rules_deleted:
		if DatumTable._values_equal(gone, rule):
			return true
	return false

## Rules naming a column that no longer exists are dead:
## core remove_column already dropped them from
## editor_meta, but the live copy here wrote them back on
## the next save, reviving the rule if the name was
## recreated. A core rename outside this screen updated
## editor_meta first, so adopt that before pruning what
## is still stale (hand-edited schema/meta).
static func _prune_cond_rules(ed) -> void:
	if ed.cond_rules.is_empty() or not ed.table: return
	var stale := false
	for rule in ed.cond_rules:
		if not (rule is Dictionary) \
				or not ed.table.has_column(str(rule.get("column", ""))):
			stale = true
			break
	if not stale: return
	var meta_rules = ed._table_editor_meta().get("cond_rules", null)
	if meta_rules is Array \
			and not DatumTable._values_equal(meta_rules, ed.cond_rules):
		# Adopting meta wholesale must not revive a rule the
		# user explicitly deleted (see _adopt_meta_cond_rules).
		ed.cond_rules = DatumTable._deep_copy(meta_rules).filter(
			func(rule): return not _cond_rule_deleted(ed, rule))
	ed.cond_rules = ed.cond_rules.filter(func(rule):
		return rule is Dictionary \
			and ed.table.has_column(str(rule.get("column", ""))))

static func _invalid_set(ed) -> Dictionary:
	# Table identity + row/column counts ride along, like the
	# curve-points cache: rows appended in code/Inspector without
	# a changed signal must not serve the stale set.
	var key := "%d|%d|%d|%d" % [ed.table.get_instance_id(),
		ed._data_version, ed.table.rows.size(), ed.table.columns.size()]
	if ed._invalid_cache_key != key:
		ed._invalid_cache = {}
		for rid in ed.table.invalid_row_ids(): ed._invalid_cache[str(rid)] = true
		ed._invalid_cache_key = key
	return ed._invalid_cache

## Duplicate cells in unique_rows columns: {column: {row_id: tooltip}}.
## Computed over ALL rows (a duplicate on another page still tints
## the shown cell), cached on data version + table identity like
## _invalid_set. The column scan runs every call so a table with
## no unique_rows column pays no row scan at all, and the cache
## key carries the unique columns' signature + row/column counts:
## a flag stubbed straight into the column dict (Inspector/code,
## no changed signal) must not serve the stale empty map.
static func _duplicate_cells(ed) -> Dictionary:
	if not ed.table: return {}
	var cols: Array = []
	var sig: Array = []
	var seen_names := {}
	for c in ed.table.columns:
		if not (c is Dictionary): continue
		# Mirror the core's duplicate scan exactly (validate /
		# refusal): first column of a name wins, so a corrupt
		# duplicate definition neither double-tints nor enforces
		# a flag the mutation actions cannot see, and empty-named
		# columns are skipped (no action can address them).
		var cname := DatumTable._name_text(c.get("name", ""))
		if cname.is_empty() or seen_names.has(cname): continue
		seen_names[cname] = true
		if not DatumTable._flag(c, "unique_rows"): continue
		# The effective default once per column, not per missing
		# cell (_cell_view would re-coerce it for every such row).
		var dview = DatumTable._default_view(c)
		cols.append([c, dview])
		# Everything coerce/_cell_view read for this column: name,
		# type, element type, enum options, effective default.
		sig.append("%s|%s|%s|%s|%s" % [
			DatumTable._name_text(c.get("name", "")),
			DatumTable._name_text(c.get("type", "")),
			DatumTable.element_type_of(c),
			DatumTable._semantic_key(c.get("options", [])
				if c.get("options", []) is Array else []),
			DatumTable._semantic_key(dview)])
	if cols.is_empty():
		ed._dup_cache = {}
		ed._dup_cache_table = ed.table
		ed._dup_cache_version = ed._data_version
		ed._dup_cache_key = ""
		return ed._dup_cache
	var key := "%d|%d|%s" % [ed.table.rows.size(), ed.table.columns.size(),
		"\n".join(sig)]
	if ed._dup_cache_table == ed.table and ed._dup_cache_version == ed._data_version \
			and ed._dup_cache_key == key:
		return ed._dup_cache
	var out: Dictionary = {}
	for entry in cols:
		var c: Dictionary = entry[0]
		var dview = entry[1]
		var cn := DatumTable._name_text(c.get("name", ""))
		# The core's exactness plan: a stored value that is
		# already exactly what coerce() would return skips the
		# coerce round-trip (a result Dictionary per cell made
		# a 10k-row scan ~360ms, paid on every cell edit via
		# counterpart refresh). Drafts still go through coerce,
		# so equality is coerced/semantic either way (draft
		# "12" duplicates 12) and tint can never disagree with
		# the core's refusal.
		var plan := DatumTable._exact_plan(c)
		var kind := int(plan[0])
		# One pass grouping by semantic key: per-cell rescans of
		# the column would make a 10k-row tint quadratic.
		var groups: Dictionary = {}  # canonical value -> [row_id]
		for r in ed.table.rows:
			if not (r is Dictionary): continue
			# _cell_view with the default precomputed above:
			# stored cell if present, else the column default.
			# A corrupt row (values not a Dictionary) does NOT
			# read as all-defaults here: the core scan excludes
			# it rather than phantom-duplicating every default.
			var vals = r.get("values", {})
			if not (vals is Dictionary): continue
			var v = (vals as Dictionary)[cn] \
				if (vals as Dictionary).has(cn) else dview
			var exact := false
			if kind == 3 and v is int:
				exact = true  # float column: coerce only widens
				v = float(v)
			elif kind != 0:
				exact = DatumTable._exact_kind_value(v, kind,
					plan[1], plan[2])
			var coerced: Variant = v
			if not exact:
				var res := DatumTable.coerce(v, c)
				if not res.ok: continue
				coerced = res.value
			# Uncoercible cells (above) and empty values do not
			# participate; arrays compare whole. A coercible
			# value that breaks another rule (over max) does.
			if DatumTable._is_empty_value(coerced): continue
			# Key by the canonical value itself, like the
			# core unique scan: a semantic-key string per
			# cell was the tint scan's other half on
			# struct/array columns.
			var k: Variant = coerced
			var raw_id = r.get("id", "")
			var rid: String = raw_id if raw_id is String \
				else DatumTable._name_text(raw_id)
			if groups.has(k): (groups[k] as Array).append(rid)
			else: groups[k] = [rid]
		var by_row: Dictionary = {}
		for k in groups:
			var ids: Array = groups[k]
			if ids.size() < 2: continue
			for rid in ids:
				# Same-id rows share one map entry like they
				# share one panel key; first tooltip wins.
				if not by_row.has(rid):
					by_row[rid] = ed._dup_tooltip(str(rid), ids)
		if not by_row.is_empty(): out[cn] = by_row
	ed._dup_cache = out
	ed._dup_cache_table = ed.table
	ed._dup_cache_version = ed._data_version
	ed._dup_cache_key = key
	return ed._dup_cache

## The display text worth a Full-value tooltip, or "":
## text-like cells past a comfortable cell width, and
## array/composite summaries the grid ellipsizes. Short
## values stay tooltip-free so hovering the sheet is quiet.
static func _long_value_tip(ed, c: Dictionary, v: Variant) -> String:
	var text := ""
	# Array/composite summaries ellipsize in place, so
	# they earn the tooltip sooner than a text field the
	# user can scroll.
	var limit := 48
	if v is String:
		text = v
	elif str(c.get("type", "")) == "array" or ed._is_composite(c):
		text = ed._array_summary_text(c, v)
		limit = 32
	if text.length() >= limit or text.contains("\n"):
		return text
	return ""

## Outlier cells per numeric column, from the core's Tukey
## distribution (the Statistics dialog's own numbers): column
## -> {row_id: tooltip}. Cached on data version + shape like
## the duplicate map; empty (and uncomputed) while the toggle
## is off, so the default grid pays nothing for the feature.
static func _outlier_cells(ed) -> Dictionary:
	if not ed.highlight_outliers or not ed.table:
		return {}
	var key := "%d|%d" % [ed.table.rows.size(), ed.table.columns.size()]
	if ed._outlier_cache_table == ed.table \
			and ed._outlier_cache_version == ed._data_version \
			and ed._outlier_cache_key == key:
		return ed._outlier_cache
	var out: Dictionary = {}
	for c in ed.table.columns:
		if not (c is Dictionary): continue
		if str(c.get("type", "")) not in ["int", "float"]: continue
		var cn := str(c.get("name", ""))
		if out.has(cn): continue  # first definition wins
		var dist = ed.table.numeric_distribution(cn)
		if not bool(dist.get("ok", false)): continue
		var by_row: Dictionary = {}
		for o in dist.outliers:
			var rid := str(o.id)
			if by_row.has(rid): continue
			by_row[rid] = "⚠ Outlier: %s = %s (%s the %s fence %s; column Statistics lists every outlier)" % [
				cn, DatumTable.value_to_text(o.value),
				"above" if str(o.side) == "high" else "below",
				"Q3 + 1.5·IQR" if str(o.side) == "high"
					else "Q1 − 1.5·IQR",
				ed._fmt_stat(float(o.fence), false, true)]
		if not by_row.is_empty():
			out[cn] = by_row
	ed._outlier_cache = out
	ed._outlier_cache_table = ed.table
	ed._outlier_cache_version = ed._data_version
	ed._outlier_cache_key = key
	return ed._outlier_cache

## Analyze -> Highlight outliers: view-only conditional
## formatting. The status names the count (or why there is
## nothing to tint) so turning it on never looks like a no-op.
static func set_highlight_outliers(ed, on: bool) -> void:
	# View toggle, still a door: tinting over a refused cell
	# would rebuild the grid and its success line would bury
	# the refusal.
	if ed.has_method("_commit_refused") and ed._commit_refused():
		return
	ed.highlight_outliers = on
	ed._sync_menus()
	var had_pending = ed._pending_focus_set or not ed._pending_focus_pos.is_empty()
	ed.refresh()
	if not had_pending:
		ed._restore_lost_focus()
	if not on:
		ed._say("Outlier highlighting off.")
		return
	var cells = ed._outlier_cells()
	var total := 0
	for cn in cells:
		total += (cells[cn] as Dictionary).size()
	var numeric := 0
	for c in ed.table.columns:
		if c is Dictionary and str(c.get("type", "")) in ["int", "float"]:
			numeric += 1
	if numeric == 0:
		ed._say("No numeric (int/float) columns to highlight outliers in.")
	elif total == 0:
		ed._say("No outliers: every numeric cell sits inside its Tukey fence.")
	else:
		ed._say("Highlighting %d outlier %s in %d numeric %s — warning edge; hover a cell for its fence." % [
			total, ed._plural(total, "cell", "cells"), cells.size(), ed._plural(cells.size(), "column", "columns")])

static func set_invalid_only(ed, on: bool) -> void:
	if ed.has_method("_commit_refused") and ed._commit_refused():
		return
	ed.invalid_only = on
	ed._sync_menus()
	ed.page = 0
	var had_pending = ed._pending_focus_set or not ed._pending_focus_pos.is_empty()
	ed.refresh()
	if not had_pending:
		ed._restore_lost_focus()
	if on:
		ed._say("Showing %d invalid %s — fix them here, then turn Invalid only off." % [ed._invalid_set().size(), ed._plural(ed._invalid_set().size(), "row", "rows")])

static func _clear_view_filters(ed) -> bool:
	if ed.search_timer: ed.search_timer.stop()
	var had: bool = (ed.search and ed.search.text.strip_edges() != "") \
		or not ed.filter_conditions.is_empty() or ed.invalid_only
	if ed.search: ed.search.text = ""
	ed.filter_conditions.clear()
	ed.invalid_only = false
	ed._sync_filter_btn()
	return had

## A new row the current view hides looks like the add failed.
## Clear the view (and report that) rather than lose the row.
static func _ensure_visible(ed, rid: String) -> bool:
	for r in ed._filtered_rows():
		if r is Dictionary and str(r.get("id", "")) == rid:
			ed._follow_row(rid)
			return false
	var cleared = ed._clear_view_filters()
	ed._follow_row(rid)
	return cleared
