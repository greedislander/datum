@tool
class_name DatumAuditCenter
extends RefCounted
## Project Data Audit Center: one unified report over every
## Datum table in a folder (or over tables you already hold),
## built on top of the existing doors instead of re-judging
## data a second way:
##
## - Datum.validate_folder() judges the folder on disk
##   (audit_folder), DatumTable.validation_report() judges
##   in-memory tables (audit_tables).
## - DatumRelationships builds the dependency graph
##   (scan_folder / from_tables): nodes, ref edges with
##   reference/dangling counts, cycles, unreferenced tables.
##
## On top of those, every problem becomes one navigable
## issue Dictionary:
## {key, category, severity, table, table_id, table_name,
##  table_path, row, column, target, message,
##  navigation: {table, row, column}}
## "table" is the path when the table has one (what an
## editor opens), else the graph node id. "row"/"column"
## are "" when the problem is not tied to one (a schema or
## scan problem); column may be a dotted struct path
## ("loot.item"). category is one of "broken_ref",
## "missing_resource", "schema", "validation", "scan",
## "dependency". severity is "error" or "warning" (a
## dependency cycle warns; it does not fail the audit).
##
## The report also carries ref_usages / resource_usages:
## every non-empty ref id and resource path a cell (or a
## column default a missing cell reads as) actually holds,
## with its source table/row/column. That index is what
## answers "who uses this row?" before a delete, and
## "who depends on this table?" before a delete or a
## structure change — see row_delete_warning(),
## table_dependencies() and column_impact().
##
## var report := DatumAuditCenter.audit_folder("res://data")
## print(report.text)
## var warn := DatumAuditCenter.row_delete_warning(
##     report, "res://data/items.tres", "sword")
## # Later, after fixes:
## var again := DatumAuditCenter.rescan_folder(
##     "res://data", report)
## print(again.diff.text)  # added / resolved / unchanged
##
## Limits, stated plainly: per-table issue lists inherit
## validation_report()'s 200-issue cap (the cap summary is
## kept as an issue and summary.hidden_issue_count counts
## what it stands for; summary.total_issue_count is the
## uncapped validation total plus audit-level issues).
## audit_folder judges files on disk through
## validate_folder, while the graph and the usage index
## load tables through Datum.table() — in the editor that
## is the live, possibly unsaved, object, so an unsaved
## edit can make the graph/usages newer than the judged
## issues. Issue identity for diffs is the full
## category|table|row|column|message key: rewording a
## problem counts as one resolved plus one added. An
## unsaved table referencing its own future path graphs
## as itself plus an external twin node (the graph's own
## behaviour); usages are folded back for row-delete
## checks, but table_dependencies() on the path still
## sees the twin — pass {path, table} sources, or save
## first, to keep one identity.

const CATEGORIES := ["broken_ref", "missing_resource",
	"schema", "validation", "scan", "dependency"]

## Audit every Datum table under a folder. options:
## recursive (bool, default true), locales (Array, passed
## to validate_folder; two or more folds missing
## translations in), follow_refs (bool, default true —
## graph loads ref targets outside the folder). An unknown
## option key is refused by name, like the sibling doors.
static func audit_folder(folder: String,
		options: Dictionary = {}) -> Dictionary:
	var opt_error := _options_error(options,
		["recursive", "locales", "follow_refs"])
	if opt_error != "":
		return _empty_report(folder, opt_error)
	var recursive := bool(options.get("recursive", true))
	var locales: Array = options.get("locales", []) \
		if options.get("locales", []) is Array else []
	var follow := bool(options.get("follow_refs", true))
	var base := Datum.validate_folder(folder, recursive,
		locales)
	var graph := DatumRelationships.scan_folder(folder,
		{"recursive": recursive, "follow_refs": follow})
	# Table objects for row/column names and the usage
	# index; the judged issues stay validate_folder's.
	var entries: Array = []
	var total_validation := 0
	for entry in base.tables:
		var path := str(entry.path)
		var t := Datum.table(path)
		total_validation += int(entry.issue_count)
		entries.append(_table_entry(path, t,
			str(entry.table_name), int(entry.rows),
			entry.issues, entry.invalid_rows,
			int(entry.issue_count)))
	var issues: Array = []
	for entry in entries:
		issues.append_array(_issues_for(entry))
	if str(base.error) != "":
		issues.append(_issue("scan", "error", folder, "",
			"", "", "", str(base.error)))
	_append_graph_issues(issues, graph)
	var report := _finish_report(folder, entries, issues,
		graph, base.skipped, total_validation)
	report["validate_folder"] = {
		"ok": bool(base.ok), "error": str(base.error),
		"table_count": int(base.table_count),
		"valid_tables": int(base.valid_tables),
		"invalid_tables": int(base.invalid_tables),
		"issue_count": int(base.issue_count)}
	return report

## Audit tables you already hold (unsaved editor state
## included). Each source is a DatumTable, a path String,
## or {path, table} — the DatumRelationships.from_tables
## shapes. options: follow_refs (bool, default true),
## locales (Array; two or more folds missing translations
## in per table, like validate_folder).
static func audit_tables(sources: Array,
		options: Dictionary = {}) -> Dictionary:
	var opt_error := _options_error(options,
		["follow_refs", "locales"])
	if opt_error != "":
		return _empty_report("", opt_error)
	var follow := bool(options.get("follow_refs", true))
	var locales: Array = options.get("locales", []) \
		if options.get("locales", []) is Array else []
	var graph := DatumRelationships.from_tables(sources,
		{"follow_refs": follow})
	var entries: Array = []
	var issues: Array = []
	var total_validation := 0
	var seen := {}
	for source in sources:
		var path := ""
		var t: DatumTable = null
		if source is DatumTable:
			t = source
			path = t.resource_path
		elif source is String or source is StringName:
			path = str(source)
			t = Datum.table(path)
		elif source is Dictionary:
			if source.get("path") is String \
					or source.get("path") is StringName:
				path = str(source.get("path"))
			if source.get("table") is DatumTable:
				t = source.get("table")
			if t == null and path != "":
				t = Datum.table(path)
		if t == null:
			issues.append(_issue("scan", "error", path, "",
				"", "", "",
				"Could not load table: " + path
				if path != "" else
				"Not a table source: " + str(source)))
			continue
		if seen.has(t.get_instance_id()):
			continue
		seen[t.get_instance_id()] = true
		if path == "":
			path = t.resource_path
		var validation := t.validation_report()
		var table_issues: Array = validation.issues.duplicate()
		var issue_total := int(validation.issue_count)
		if locales.size() >= 2:
			var loc := t.missing_translations(locales)
			if str(loc.error) != "":
				table_issues.append(str(loc.error))
				issue_total += 1
			for m in loc.missing:
				table_issues.append(
					"Missing %s translation: %s"
					% [m.locale, m.column
					if str(m.row) == "" else
					"%s.%s" % [m.row, m.column]])
				issue_total += 1
		total_validation += issue_total
		entries.append(_table_entry(path, t, t.table_name,
			t.row_count(), table_issues,
			validation.invalid_rows, issue_total))
	for entry in entries:
		issues.append_array(_issues_for(entry))
	_append_graph_issues(issues, graph)
	return _finish_report("", entries, issues, graph, [],
		total_validation)

## Re-audit a folder and diff against a previous report:
## {ok, report, diff, text}. diff is diff_reports()
## output; text is the diff text followed by the new
## report text, for one print / one dialog.
static func rescan_folder(folder: String,
		previous: Dictionary,
		options: Dictionary = {}) -> Dictionary:
	var report := audit_folder(folder, options)
	var diff := diff_reports(previous, report)
	return {"ok": bool(report.ok), "report": report,
		"diff": diff,
		"text": str(diff.text) + "\n" + str(report.text)}

## audit_tables() + diff, for in-memory / editor state.
static func rescan_tables(sources: Array,
		previous: Dictionary,
		options: Dictionary = {}) -> Dictionary:
	var report := audit_tables(sources, options)
	var diff := diff_reports(previous, report)
	return {"ok": bool(report.ok), "report": report,
		"diff": diff,
		"text": str(diff.text) + "\n" + str(report.text)}

## What changed between two audit reports, by issue key
## (multiset: two identical problems resolving one counts
## once). {ok, added, resolved, unchanged, added_count,
## resolved_count, unchanged_count, summary_delta, text}.
## A report without an issues Array diffs as empty.
static func diff_reports(previous: Dictionary,
		current: Dictionary) -> Dictionary:
	var old_issues: Array = previous.get("issues", []) \
		if previous.get("issues", []) is Array else []
	var new_issues: Array = current.get("issues", []) \
		if current.get("issues", []) is Array else []
	var old_counts := {}
	var old_by_key := {}
	for issue in old_issues:
		if issue is Dictionary:
			var key := _issue_key(issue)
			old_counts[key] = int(old_counts.get(key, 0)) + 1
			old_by_key[key] = issue
	var added: Array = []
	var unchanged: Array = []
	var matched := {}
	for issue in new_issues:
		if not (issue is Dictionary):
			continue
		var key := _issue_key(issue)
		if int(matched.get(key, 0)) \
				< int(old_counts.get(key, 0)):
			matched[key] = int(matched.get(key, 0)) + 1
			unchanged.append(issue)
		else:
			added.append(issue)
	var resolved: Array = []
	var spent := {}
	for issue in old_issues:
		if not (issue is Dictionary):
			continue
		var key := _issue_key(issue)
		if int(spent.get(key, 0)) \
				< int(matched.get(key, 0)):
			spent[key] = int(spent.get(key, 0)) + 1
		else:
			resolved.append(issue)
	var delta := {}
	var old_summary: Dictionary = previous.get("summary", {}) \
		if previous.get("summary", {}) is Dictionary else {}
	var new_summary: Dictionary = current.get("summary", {}) \
		if current.get("summary", {}) is Dictionary else {}
	for field in ["table_count", "row_count", "issue_count",
			"error_count", "warning_count",
			"broken_ref_count", "missing_resource_count",
			"schema_issue_count"]:
		delta[field] = int(new_summary.get(field, 0)) \
			- int(old_summary.get(field, 0))
	var lines: Array = ["Audit diff: %d added, %d resolved, %d unchanged"
		% [added.size(), resolved.size(), unchanged.size()]]
	for issue in added:
		lines.append("  + " + _issue_line(issue))
	for issue in resolved:
		lines.append("  - " + _issue_line(issue))
	return {"ok": added.is_empty(), "added": added,
		"resolved": resolved, "unchanged": unchanged,
		"added_count": added.size(),
		"resolved_count": resolved.size(),
		"unchanged_count": unchanged.size(),
		"summary_delta": delta, "text": "\n".join(lines)}

## Who depends on a table, and what it depends on — the
## check to run before deleting the table or changing its
## structure (row ids other tables point at). table_ref
## matches a graph node id, a table path, or a unique
## table name. Self-references are listed apart and do
## not block deletion. {ok, error, table, depends_on,
## depended_by, self_references, direct_dependents,
## transitive_dependents, direct_dependencies,
## transitive_dependencies, safe_to_delete, warnings,
## text}; edge entries are the graph's own edge
## Dictionaries. ok=false only when the table is unknown
## or the name is ambiguous.
static func table_dependencies(report: Dictionary,
		table_ref: String) -> Dictionary:
	var found := _find_node(report, table_ref)
	if str(found.error) != "":
		return {"ok": false, "error": str(found.error),
			"table": {}, "depends_on": [],
			"depended_by": [], "self_references": [],
			"direct_dependents": [],
			"transitive_dependents": [],
			"direct_dependencies": [],
			"transitive_dependencies": [],
			"safe_to_delete": false, "warnings": [],
			"text": str(found.error)}
	var node: Dictionary = found.node
	var node_id := str(node.id)
	var graph: Dictionary = report.get("graph", {}) \
		if report.get("graph", {}) is Dictionary else {}
	var depends_on: Array = []
	var depended_by: Array = []
	var self_refs: Array = []
	for edge in graph.get("edges", []):
		if not (edge is Dictionary):
			continue
		if str(edge.from) == node_id \
				and str(edge.to) == node_id:
			self_refs.append(edge)
		elif str(edge.from) == node_id:
			depends_on.append(edge)
		elif str(edge.to) == node_id:
			depended_by.append(edge)
	var direct_dependents := _edge_ends(depended_by, "from")
	var direct_dependencies := _edge_ends(depends_on, "to")
	var transitive_dependents := _reachable(graph,
		node_id, false)
	var transitive_dependencies := _reachable(graph,
		node_id, true)
	var warnings: Array = []
	for edge in depended_by:
		warnings.append(
			"%s.%s references this table (%d references)"
			% [str(edge.from_name), str(edge.column),
			int(edge.references)])
	if bool(node.missing):
		warnings.append(
			"This table could not be loaded; references "
			+ "to it are already broken")
	var safe := depended_by.is_empty()
	var lines: Array = ["Dependencies of %s (%s):"
		% [str(node.name), node_id]]
	lines.append("  Depends on: %s" % (", ".join(
		direct_dependencies) if not direct_dependencies
		.is_empty() else "nothing"))
	lines.append("  Depended on by: %s" % (", ".join(
		direct_dependents) if not direct_dependents
		.is_empty() else "nothing"))
	lines.append("  Safe to delete: %s"
		% ("yes" if safe else "no"))
	for warning in warnings:
		lines.append("  ! " + str(warning))
	return {"ok": true, "error": "", "table": node,
		"depends_on": depends_on,
		"depended_by": depended_by,
		"self_references": self_refs,
		"direct_dependents": direct_dependents,
		"transitive_dependents": transitive_dependents,
		"direct_dependencies": direct_dependencies,
		"transitive_dependencies": transitive_dependencies,
		"safe_to_delete": safe, "warnings": warnings,
		"text": "\n".join(lines)}

## What one column points at — the check before deleting,
## renaming or retyping it. Outgoing ref edges whose
## column is this column (struct paths included), plus
## every recorded usage from it. {ok, error, table,
## column, edges, usages, reference_count, warnings,
## text}.
static func column_impact(report: Dictionary,
		table_ref: String, column: String) -> Dictionary:
	var found := _find_node(report, table_ref)
	if str(found.error) != "":
		return {"ok": false, "error": str(found.error),
			"table": {}, "column": column, "edges": [],
			"usages": [], "reference_count": 0,
			"warnings": [], "text": str(found.error)}
	var node: Dictionary = found.node
	var node_id := str(node.id)
	var graph: Dictionary = report.get("graph", {}) \
		if report.get("graph", {}) is Dictionary else {}
	var edges: Array = []
	var references := 0
	for edge in graph.get("edges", []):
		if edge is Dictionary \
				and str(edge.from) == node_id \
				and (str(edge.column) == column
				or str(edge.column).begins_with(
					column + ".")):
			edges.append(edge)
			references += int(edge.references)
	var usages: Array = []
	for usage in report.get("ref_usages", []):
		if usage is Dictionary \
				and str(usage.from_table_id) == node_id \
				and (str(usage.column) == column
				or str(usage.column).begins_with(
					column + ".")):
			usages.append(usage)
	var warnings: Array = []
	if not edges.is_empty():
		warnings.append(
			"Column %s holds %d references to other tables; "
			% [column, references]
			+ "deleting or retyping it drops them")
	var lines: Array = ["Column %s.%s: %d outgoing ref %s, %d references"
		% [str(node.name), column, edges.size(),
		"edge" if edges.size() == 1 else "edges",
		references]]
	for warning in warnings:
		lines.append("  ! " + str(warning))
	return {"ok": true, "error": "", "table": node,
		"column": column, "edges": edges,
		"usages": usages, "reference_count": references,
		"warnings": warnings, "text": "\n".join(lines)}

## Is this row used anywhere? The warning to show before
## deleting it. Usages are matched case-insensitively
## (row ids are case-insensitive keys); a row referencing
## only itself does not block its own deletion. {ok,
## error, table, row, exists, safe_to_delete, used_by,
## usage_count, warning, text}. ok=false when the table
## is unknown/ambiguous or the row is not in the audited
## table (a dangling id other tables point at is still
## reported in used_by, with exists=false).
static func row_delete_warning(report: Dictionary,
		table_ref: String, row_id: String) -> Dictionary:
	var found := _find_node(report, table_ref)
	if str(found.error) != "":
		return {"ok": false, "error": str(found.error),
			"table": {}, "row": row_id, "exists": false,
			"safe_to_delete": false, "used_by": [],
			"usage_count": 0, "warning": str(found.error),
			"text": str(found.error)}
	var node: Dictionary = found.node
	var node_id := str(node.id)
	var exists := false
	for entry in report.get("tables", []):
		if entry is Dictionary \
				and (str(entry.id) == node_id
				or (str(entry.path) == ""
				and str(entry.name) == str(node.name))):
			for rid in entry.get("row_ids", []):
				if str(rid).to_lower() \
						== row_id.to_lower():
					exists = true
			break
	# The unsaved-table twin (see _finish_report): the
	# audited entry may carry a name: id while the query
	# resolved to the loaded file's node, or the reverse.
	var alias_ids := {node_id: true}
	for entry in report.get("tables", []):
		if entry is Dictionary \
				and str(entry.path) == "" \
				and str(entry.name) == str(node.name):
			alias_ids[str(entry.id)] = true
	var used_by: Array = []
	var blocking: Array = []
	for usage in report.get("ref_usages", []):
		if not (usage is Dictionary):
			continue
		if not alias_ids.has(str(usage.target_table_id)) \
				or str(usage.target_row).to_lower() \
				!= row_id.to_lower():
			continue
		used_by.append(usage)
		var self_only := alias_ids.has(
				str(usage.from_table_id)) \
			and str(usage.row).to_lower() \
				== row_id.to_lower()
		if not self_only:
			blocking.append(usage)
	var safe := exists and blocking.is_empty()
	var warning := ""
	if not exists:
		warning = "Row '%s' is not in %s" \
			% [row_id, str(node.name)]
		if not used_by.is_empty():
			warning += "; %d references already dangle to it" \
				% used_by.size()
	elif not blocking.is_empty():
		warning = "Row '%s' is used by %d %s; deleting it breaks them" \
			% [row_id, blocking.size(),
			"reference" if blocking.size() == 1
			else "references"]
	var lines: Array = []
	if warning != "":
		lines.append(warning)
	else:
		lines.append("Row '%s' in %s is not referenced; safe to delete"
			% [row_id, str(node.name)])
	for usage in used_by:
		lines.append("  - %s row '%s', column %s"
			% [str(usage.from_table_name),
			str(usage.row) if str(usage.row) != ""
			else "(column default)",
			str(usage.column)])
	return {"ok": exists, "error": "" if exists else warning,
		"table": node, "row": row_id, "exists": exists,
		"safe_to_delete": safe, "used_by": used_by,
		"usage_count": used_by.size(),
		"warning": warning, "text": "\n".join(lines)}

## Convenience: audit a folder, then answer
## table_dependencies() from that fresh report. The
## report rides along under "report".
static func dependencies_in_folder(folder: String,
		table_ref: String,
		options: Dictionary = {}) -> Dictionary:
	var report := audit_folder(folder, options)
	var out := table_dependencies(report, table_ref)
	out["report"] = report
	return out

## Convenience: audit a folder, then answer
## row_delete_warning() from that fresh report.
static func row_delete_warning_in_folder(folder: String,
		table_ref: String, row_id: String,
		options: Dictionary = {}) -> Dictionary:
	var report := audit_folder(folder, options)
	var out := row_delete_warning(report, table_ref, row_id)
	out["report"] = report
	return out

## Issues of one category, in report order.
static func issues_in_category(report: Dictionary,
		category: String) -> Array:
	var out: Array = []
	for issue in report.get("issues", []):
		if issue is Dictionary \
				and str(issue.category) == category:
			out.append(issue)
	return out

## Human/CI text for a report (also report.text).
static func to_text(report: Dictionary) -> String:
	var summary: Dictionary = report.get("summary", {}) \
		if report.get("summary", {}) is Dictionary else {}
	var lines: Array = []
	lines.append("Project data audit: %d %s, %d rows, %d %s (%d errors, %d warnings)"
		% [int(summary.get("table_count", 0)),
		"table" if int(summary.get("table_count", 0)) == 1
		else "tables",
		int(summary.get("row_count", 0)),
		int(summary.get("issue_count", 0)),
		"issue" if int(summary.get("issue_count", 0)) == 1
		else "issues",
		int(summary.get("error_count", 0)),
		int(summary.get("warning_count", 0))])
	lines.append("Broken refs: %d, missing resources: %d, schema issues: %d, dependency edges: %d"
		% [int(summary.get("broken_ref_count", 0)),
		int(summary.get("missing_resource_count", 0)),
		int(summary.get("schema_issue_count", 0)),
		int(summary.get("dependency_edge_count", 0))])
	for entry in report.get("tables", []):
		if entry is Dictionary:
			lines.append("%s: %s (%d rows, %d %s)"
				% [str(entry.path) if str(entry.path) != ""
				else str(entry.name),
				"OK" if bool(entry.valid) else "INVALID",
				int(entry.rows), int(entry.issue_count),
				"issue" if int(entry.issue_count) == 1
				else "issues"])
	for issue in report.get("issues", []):
		if issue is Dictionary:
			lines.append("  - " + _issue_line(issue))
	return "\n".join(lines)

# --- Internals --------------------------------------------

static func _options_error(options: Dictionary,
		allowed: Array) -> String:
	for key in options:
		if not (key is String or key is StringName) \
				or str(key) not in allowed:
			return "Unknown audit option '%s' (use %s)" \
				% [str(key), ", ".join(allowed)]
	for key in ["recursive", "follow_refs"]:
		if options.has(key) \
				and not (options[key] is bool):
			return "Audit option '%s' must be a bool" % key
	if options.has("locales") \
			and not (options["locales"] is Array):
		return "Audit option 'locales' must be an Array"
	return ""

static func _empty_report(folder: String,
		error: String) -> Dictionary:
	var issues: Array = [_issue("scan", "error", folder,
		"", "", "", "", error)]
	var graph := {"ok": false, "error": error,
		"issues": [error], "nodes": [], "edges": [],
		"cycles": [], "cycles_truncated": false,
		"self_referencing": [], "unreferenced": []}
	var report := _finish_report(folder, [], issues,
		graph, [], 0)
	report["error"] = error
	return report

## One audited table, pre-issue-parse. The live table
## object rides in "_table" for the usage index and is
## stripped before the report is returned.
static func _table_entry(path: String, t: DatumTable,
		table_name: String, rows: int, raw_issues: Array,
		invalid_rows: Array,
		issue_total: int) -> Dictionary:
	var col_names: Array = []
	var row_ids: Array = []
	var columns := 0
	if t != null:
		col_names = t.column_names()
		row_ids = t.row_ids()
		columns = t.column_count()
		if table_name == "":
			table_name = t.table_name
	return {"id": "", "path": path, "name": table_name,
		"rows": rows, "columns": columns,
		"row_ids": row_ids, "column_names": col_names,
		"valid": issue_total == 0,
		"issue_count": issue_total,
		"invalid_rows": invalid_rows.duplicate(),
		"_raw_issues": raw_issues.duplicate(),
		"_table": t}

static func _finish_report(folder: String,
		entries: Array, issues: Array, graph: Dictionary,
		skipped: Array,
		total_validation: int) -> Dictionary:
	# Adopt graph node ids so issues, usages and
	# dependency queries all name a table the same way.
	for entry in entries:
		entry["id"] = _node_id_for(graph, entry)
	for issue in issues:
		if str(issue.table_id) == "":
			for entry in entries:
				var by_path := str(entry.path) != "" \
					and str(entry.path) \
					== str(issue.table_path)
				# Unsaved tables have no path; their
				# issues name the table itself. With two
				# unsaved tables sharing a name the first
				# wins here — give them paths (save) or
				# distinct names to tell them apart.
				var by_name := str(entry.path) == "" \
					and str(entry.name) \
					== str(issue.table_name) \
					and str(issue.table) \
					== str(entry.name)
				if by_path or by_name:
					issue["table_id"] = str(entry.id)
					break
		issue["key"] = ""
		issue["key"] = _issue_key(issue)
	var ref_usages := _collect_ref_usages(entries, graph)
	# An unsaved table whose ref column points at its own
	# future path graphs as two nodes: itself (name:…) and
	# the loaded file (external twin). A usage from the
	# table to that twin is a self-reference, so point it
	# back at the audited entry or row-delete checks see
	# a stranger using the row.
	for usage in ref_usages:
		if str(usage.target_table_id) \
				== str(usage.from_table_id):
			continue
		for node in graph.get("nodes", []):
			if node is Dictionary \
					and str(node.id) \
					== str(usage.target_table_id) \
					and bool(node.external) \
					and str(node.name) \
					== str(usage.from_table_name):
				usage["target_table_id"] = \
					str(usage.from_table_id)
				break
	var resource_usages := _collect_resource_usages(entries)
	var tables: Array = []
	var row_total := 0
	var valid_tables := 0
	for entry in entries:
		row_total += int(entry.rows)
		if bool(entry.valid):
			valid_tables += 1
		var clean: Dictionary = entry.duplicate()
		clean.erase("_raw_issues")
		clean.erase("_table")
		tables.append(clean)
	var by_category := {}
	var by_table := {}
	var errors := 0
	var warnings := 0
	var hidden := 0
	for issue in issues:
		var category := str(issue.category)
		by_category[category] = int(
			by_category.get(category, 0)) + 1
		var table_key := str(issue.table_id) \
			if str(issue.table_id) != "" \
			else str(issue.table)
		if table_key != "":
			by_table[table_key] = int(
				by_table.get(table_key, 0)) + 1
		if str(issue.severity) == "warning":
			warnings += 1
		else:
			errors += 1
		hidden += _cap_hidden(str(issue.message))
	var listed_validation := 0
	for entry in entries:
		listed_validation += (entry._raw_issues as Array).size()
	var summary := {
		"table_count": entries.size(),
		"valid_tables": valid_tables,
		"invalid_tables": entries.size() - valid_tables,
		"row_count": row_total,
		"issue_count": issues.size(),
		"error_count": errors,
		"warning_count": warnings,
		"total_issue_count": total_validation
			+ issues.size() - listed_validation,
		"hidden_issue_count": hidden,
		"broken_ref_count": int(
			by_category.get("broken_ref", 0)),
		"missing_resource_count": int(
			by_category.get("missing_resource", 0)),
		"schema_issue_count": int(
			by_category.get("schema", 0)),
		"dependency_edge_count":
			(graph.get("edges", []) as Array).size(),
		"dependency_node_count":
			(graph.get("nodes", []) as Array).size(),
		"cycle_count":
			(graph.get("cycles", []) as Array).size(),
		"ref_usage_count": ref_usages.size(),
		"resource_usage_count": resource_usages.size(),
		"by_category": by_category,
		"by_table": by_table}
	var report := {"ok": errors == 0
			and not entries.is_empty(),
		"error": "", "folder": folder,
		"tables": tables, "issues": issues,
		"graph": graph, "skipped": skipped.duplicate(),
		"ref_usages": ref_usages,
		"resource_usages": resource_usages,
		"summary": summary, "text": ""}
	if entries.is_empty() and errors == 0:
		report["ok"] = false
	report["text"] = to_text(report)
	return report

static func _node_id_for(graph: Dictionary,
		entry: Dictionary) -> String:
	var path := str(entry.path)
	var norm := DatumRelationships._normalize_path(path) \
		if path != "" else ""
	for node in graph.get("nodes", []):
		if not (node is Dictionary) \
				or bool(node.missing):
			continue
		if norm != "" and (str(node.id) == norm
				or DatumRelationships._normalize_path(
					str(node.path)) == norm):
			return str(node.id)
	for node in graph.get("nodes", []):
		if node is Dictionary and not bool(node.missing) \
				and str(node.path) == "" \
				and str(node.name) == str(entry.name):
			return str(node.id)
	return norm if norm != "" else "name:" + str(entry.name)

static func _issue(category: String, severity: String,
		table: String, table_id: String,
		table_name: String, row: String, column: String,
		message: String, target: String = "") -> Dictionary:
	var issue := {"key": "", "category": category,
		"severity": severity, "table": table,
		"table_id": table_id, "table_name": table_name,
		"table_path": table if table.contains("://")
			or table.begins_with("/") else "",
		"row": row, "column": column, "target": target,
		"message": message,
		"navigation": {"table": table, "row": row,
			"column": column}}
	issue["key"] = _issue_key(issue)
	return issue

static func _issue_key(issue: Dictionary) -> String:
	if str(issue.get("key", "")) != "":
		return str(issue.key)
	return "|".join([str(issue.get("category", "")),
		str(issue.get("table_id", ""))
			if str(issue.get("table_id", "")) != ""
			else str(issue.get("table", "")),
		str(issue.get("row", "")),
		str(issue.get("column", "")),
		str(issue.get("message", ""))])

static func _issue_line(issue: Dictionary) -> String:
	var where := str(issue.table_name)
	if where == "":
		where = str(issue.table)
	if str(issue.row) != "":
		where += " row '" + str(issue.row) + "'"
	if str(issue.column) != "":
		where += ", column " + str(issue.column)
	return "[%s] %s: %s" % [str(issue.category), where,
		str(issue.message)]

## Issues past validation_report's cap, from its summary
## line ("…and N more issues (M total)").
static func _cap_hidden(message: String) -> int:
	if not message.begins_with("…and ") \
			or not message.ends_with(" total)"):
		return 0
	var mid := message.find(" more issues (")
	if mid < 0:
		return 0
	var hidden_text := message.substr(5, mid - 5)
	return int(hidden_text) if hidden_text.is_valid_int() \
		else 0

## Parse one table's raw validation strings into navigable
## issues. Row/column attribution is verified against the
## table's actual row ids and column names where they are
## known, so a row id containing ", damage: " cannot steal
## another column's issue (the validation_report rule).
static func _issues_for(entry: Dictionary) -> Array:
	var out: Array = []
	var table_ref := str(entry.path) \
		if str(entry.path) != "" else str(entry.name)
	for raw in entry._raw_issues:
		var message := str(raw)
		var parsed := _parse_issue(message, entry)
		out.append(_issue(str(parsed.category), "error",
			table_ref, str(entry.id), str(entry.name),
			str(parsed.row), str(parsed.column), message,
			str(parsed.target)))
	return out

static func _parse_issue(message: String,
		entry: Dictionary) -> Dictionary:
	var row := ""
	var column := ""
	var target := ""
	var col_names: Array = entry.column_names
	var row_ids: Array = entry.row_ids
	if message.begins_with("Missing ") \
			and message.contains(" translation: "):
		var rest := message.substr(
			message.find(" translation: ") + 14)
		for rid in row_ids:
			if rest.begins_with(str(rid) + "."):
				row = str(rid)
				column = rest.substr(str(rid).length() + 1)
				break
		if column == "":
			column = rest
	elif message.begins_with("Row "):
		var rest := message.substr(4)
		# "Row <id>, <column>: ..." — longest column name
		# first, row id verified when ids are known.
		var sorted_cols := col_names.duplicate()
		sorted_cols.sort_custom(func(a, b):
			return str(a).length() > str(b).length())
		for cn in sorted_cols:
			var marker := ", " + str(cn) + ": "
			var pos := rest.find(marker)
			while pos >= 0:
				var candidate := rest.left(pos)
				if row_ids.is_empty() \
						or candidate in row_ids:
					row = candidate
					column = str(cn)
					break
				pos = rest.find(marker, pos + 1)
			if column != "":
				break
		if row == "":
			for suffix in [": required ", ": missing value for ",
					": unknown column "]:
				var pos := rest.find(suffix)
				if pos > 0:
					var candidate := rest.left(pos)
					if row_ids.is_empty() \
							or candidate in row_ids:
						row = candidate
						var tail := rest.substr(
							pos + suffix.length())
						column = tail.replace(
							" is empty", "")
						break
		if row == "":
			var colon := rest.find(": ")
			if colon > 0:
				var candidate := rest.left(colon)
				if row_ids.is_empty() \
						or candidate in row_ids:
					row = candidate
	elif message.begins_with("Column "):
		var rest := message.substr(7)
		for cn in col_names:
			if rest.begins_with(str(cn) + ":") \
					or rest.begins_with(str(cn) + " "):
				column = str(cn)
				break
		if column == "":
			var colon := rest.find(":")
			column = rest.left(colon) if colon > 0 else rest
		# "Column loot: struct field item: ..." navigates
		# to the dotted path the graph edges use.
		var field_at := message.find(": struct field ")
		if field_at >= 0 and column != "":
			var tail := message.substr(field_at + 15)
			var field_end := tail.find(":")
			if field_end > 0:
				column += "." + tail.left(field_end)
	elif message.begins_with("Duplicate column name: "):
		column = message.substr(23)
	elif message.begins_with("Duplicate row id: "):
		row = message.substr(18)
	# Target: the ref table / resource the issue names.
	for marker in ["ref table not found: ",
			"ref table is not a Datum table: ",
			"resource not found: ",
			"resource could not be loaded: ",
			"resource path must start with res:// : "]:
		var pos := message.find(marker)
		if pos >= 0:
			target = message.substr(
				pos + marker.length()).strip_edges()
			break
	if target == "" and message.contains("no row '"):
		var start := message.find("no row '") + 8
		var end := message.find("' in ", start)
		if end > start:
			target = message.substr(end + 5).strip_edges()
	return {"row": row, "column": column,
		"target": target,
		"category": _classify(message)}

static func _classify(message: String) -> String:
	var lower := message.to_lower()
	if lower.contains("no row '") \
			or lower.contains("ref table not found") \
			or lower.contains("ref table is not a datum") \
			or lower.contains("has no ref_table") \
			or lower.contains("ref column has no") \
			or lower.contains("ref field has no"):
		return "broken_ref"
	if lower.contains("resource not found") \
			or lower.contains("resource could not be loaded") \
			or lower.contains("wrong file type for") \
			or lower.contains("resource path must start"):
		return "missing_resource"
	if message.begins_with("Column ") \
			or message.begins_with("Duplicate column") \
			or message.begins_with("editor_meta") \
			or lower.contains("stored columns is not") \
			or lower.contains("stored rows is not") \
			or lower.contains("stored table_name is not") \
			or lower.contains("stored editor_meta is not"):
		return "schema"
	return "validation"

## Graph-level problems validation does not already name
## per table: cycles (warning), an incomplete scan, a
## duplicate/ambiguous listing. "Ref target not loadable"
## and "no ref_table" stay out — validate() names those
## on the exact column, and repeating them here would
## double-count one broken ref.
static func _append_graph_issues(issues: Array,
		graph: Dictionary) -> void:
	for cycle in graph.get("cycles", []):
		if cycle is Array and not cycle.is_empty():
			var names: Array = []
			for node_id in cycle:
				names.append(_node_name(graph,
					str(node_id)))
			issues.append(_issue("dependency", "warning",
				str(cycle[0]), str(cycle[0]),
				_node_name(graph, str(cycle[0])), "", "",
				"Dependency cycle: " + " -> ".join(names)
				+ " -> " + str(names[0])))
	if bool(graph.get("cycles_truncated", false)):
		issues.append(_issue("dependency", "warning", "",
			"", "", "", "",
			"More dependency cycles exist than listed "
			+ "(dense ref graph)"))
	for raw in graph.get("issues", []):
		var message := str(raw)
		if message.begins_with("Ref target not loadable") \
				or message.contains("has no ref_table"):
			continue
		var severity := "error" \
			if message.begins_with("Scan incomplete") \
			or message.begins_with("Could not load") \
			else "warning"
		issues.append(_issue("dependency", severity, "",
			"", "", "", "", message))

static func _node_name(graph: Dictionary,
		node_id: String) -> String:
	for node in graph.get("nodes", []):
		if node is Dictionary \
				and str(node.id) == node_id:
			return str(node.name)
	return node_id

## Every non-empty ref id a cell holds, with its source.
## Extraction mirrors DatumRelationships._make_edge:
## coerce through the column, a missing cell reads as the
## column default, and a non-empty default counts once
## when no missing cell already read it. The target node
## comes from the matching graph edge, so alias-spelled
## ref_tables resolve the same way the graph resolved
## them.
static func _collect_ref_usages(entries: Array,
		graph: Dictionary) -> Array:
	var edge_target := {}
	for edge in graph.get("edges", []):
		if edge is Dictionary:
			edge_target[str(edge.from) + "|" \
				+ str(edge.column) + "|" \
				+ str(edge.kind)] = str(edge.to)
	var usages: Array = []
	for entry in entries:
		var t: DatumTable = entry._table
		if t == null:
			continue
		for col in t.columns:
			if not (col is Dictionary):
				continue
			var col_name := str(col.get("name", ""))
			for ref in DatumRelationships._column_refs(col):
				var target_id := str(edge_target.get(
					str(entry.id) + "|" + str(ref.column)
					+ "|" + str(ref.kind), ""))
				var missing_cells := 0
				for r in t.rows:
					if not (r is Dictionary):
						continue
					var vals = r.get("values", {})
					if not (vals is Dictionary):
						continue
					var raw: Variant
					if vals.has(col_name):
						raw = vals[col_name]
					else:
						missing_cells += 1
						raw = DatumTable._default_view(col)
					var coerced := DatumTable.coerce(raw, col)
					if not coerced.ok:
						continue
					var ids: Array = []
					DatumRelationships._cell_ref_ids(
						coerced.value, ref.path, ids)
					for rid in ids:
						if str(rid) == "":
							continue
						usages.append(_usage(entry, ref,
							target_id, str(r.get("id", "")),
							str(rid), false))
				if missing_cells == 0:
					var default_ids: Array = []
					DatumRelationships._cell_ref_ids(
						DatumTable._default_view(col),
						ref.path, default_ids)
					for rid in default_ids:
						if str(rid) != "":
							usages.append(_usage(entry,
								ref, target_id, "",
								str(rid), true))
	return usages

static func _usage(entry: Dictionary, ref: Dictionary,
		target_id: String, row: String, target_row: String,
		is_default: bool) -> Dictionary:
	return {"from_table": str(entry.path)
			if str(entry.path) != "" else str(entry.id),
		"from_table_id": str(entry.id),
		"from_table_name": str(entry.name),
		"row": row, "column": str(ref.column),
		"kind": str(ref.kind),
		"ref_table": str(ref.ref_table),
		"target_table_id": target_id,
		"target_row": target_row,
		"is_default": is_default}

## Every resource path a texture/scene/resource cell (or
## array element) holds, with its source. Struct fields
## cannot hold resources, so columns and array elements
## are the whole shape.
static func _collect_resource_usages(
		entries: Array) -> Array:
	var usages: Array = []
	for entry in entries:
		var t: DatumTable = entry._table
		if t == null:
			continue
		for col in t.columns:
			if not (col is Dictionary):
				continue
			var col_name := str(col.get("name", ""))
			var type := str(col.get("type", ""))
			var is_array := type == "array" \
				and DatumTable.element_type_of(col) \
				in DatumTable.RESOURCE_EXTS
			if type not in DatumTable.RESOURCE_EXTS \
					and not is_array:
				continue
			for r in t.rows:
				if not (r is Dictionary):
					continue
				var vals = r.get("values", {})
				if not (vals is Dictionary) \
						or not vals.has(col_name):
					continue
				var coerced := DatumTable.coerce(
					vals[col_name], col)
				if not coerced.ok:
					continue
				var paths: Array = []
				if coerced.value is Array:
					paths = coerced.value
				elif str(coerced.value) != "":
					paths = [coerced.value]
				for path in paths:
					if str(path).strip_edges() == "":
						continue
					usages.append({
						"from_table": str(entry.path)
							if str(entry.path) != ""
							else str(entry.id),
						"from_table_id": str(entry.id),
						"from_table_name": str(entry.name),
						"row": str(r.get("id", "")),
						"column": col_name,
						"type": DatumTable.element_type_of(col)
							if is_array else type,
						"resource": str(path),
						"exists": ResourceLoader.exists(
							str(path))
							or FileAccess.file_exists(
								str(path))})
	return usages

static func _find_node(report: Dictionary,
		table_ref: String) -> Dictionary:
	var graph: Dictionary = report.get("graph", {}) \
		if report.get("graph", {}) is Dictionary else {}
	var nodes: Array = graph.get("nodes", [])
	var norm := DatumRelationships._normalize_path(table_ref)
	var by_name: Array = []
	for node in nodes:
		if not (node is Dictionary):
			continue
		if str(node.id) == table_ref \
				or (norm != "" and (str(node.id) == norm
				or DatumRelationships._normalize_path(
					str(node.path)) == norm)):
			return {"node": node, "error": ""}
		if str(node.name) == table_ref:
			by_name.append(node)
	# Audited tables the graph could not node (a load
	# failure) still answer by path/name from tables[].
	if by_name.size() == 1:
		return {"node": by_name[0], "error": ""}
	if by_name.size() > 1:
		var ids: Array = []
		for node in by_name:
			ids.append(str(node.id))
		return {"node": {}, "error":
			"Table name '%s' is ambiguous (%s); use a path"
			% [table_ref, ", ".join(ids)]}
	for entry in report.get("tables", []):
		if entry is Dictionary \
				and (str(entry.path) == table_ref
				or str(entry.name) == table_ref):
			return {"node": {"id": str(entry.id),
				"name": str(entry.name),
				"path": str(entry.path),
				"rows": int(entry.rows),
				"columns": int(entry.columns),
				"external": false, "missing": false},
				"error": ""}
	return {"node": {}, "error":
		"No such table in this audit: " + table_ref}

static func _edge_ends(edges: Array, field: String) -> Array:
	var out: Array = []
	for edge in edges:
		if str(edge[field]) not in out:
			out.append(str(edge[field]))
	out.sort()
	return out

## Transitive neighbours: forward follows depends-on
## edges, backward follows depended-on-by edges. The
## start node is excluded even on a cycle back to it.
static func _reachable(graph: Dictionary,
		start: String, forward: bool) -> Array:
	var adjacency := {}
	for edge in graph.get("edges", []):
		if not (edge is Dictionary):
			continue
		var from_id := str(edge.from) if forward \
			else str(edge.to)
		var to_id := str(edge.to) if forward \
			else str(edge.from)
		if not adjacency.has(from_id):
			adjacency[from_id] = []
		if to_id not in adjacency[from_id]:
			adjacency[from_id].append(to_id)
	var seen := {start: true}
	var queue: Array = [start]
	var out: Array = []
	while not queue.is_empty():
		var current := str(queue.pop_front())
		for next_id in adjacency.get(current, []):
			if not seen.has(str(next_id)):
				seen[str(next_id)] = true
				out.append(str(next_id))
				queue.append(str(next_id))
	out.sort()
	return out
