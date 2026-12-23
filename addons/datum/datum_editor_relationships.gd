@tool
extends RefCounted
## Relationship Graph dialog (Analyze menu): the
## optional datum_relationships.gd module door, the
## copyable list / Mermaid report text, and the dialog
## build/open (canvas graph when datum_graph_view.gd is
## present, list-only otherwise). Static — the editor
## state it reads or replaces (table, path, the dialog
## controls, the shown text) and the editor actions it
## calls back into (module doors, edge builders, dialog
## help, buttons, sizing) ride on the host passed by
## datum_editor.gd's same-name wrappers. Native editor
## theme only — plain controls, no colours of its own.

## Edges/text from datum_relationships.gd when the build carries
## it. {found, edges, text, mermaid}; found=false (absent
## module, no known action, or an empty answer) = compute
## inline, which reads the same schema either way.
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

static func _module_relationships(ed) -> Dictionary:
	var inst = ed._module_instance(ed.RELATIONSHIPS_MODULE_PATH,
		ed._relationships_script_override)
	if not inst:
		return {"found": false, "edges": [], "text": "",
			"mermaid": ""}
	var args := {0: [], 1: [ed.table], 2: [ed.table, ed.path],
		-1: [ed.table, ed.path]}
	if inst.has_method("from_tables"):
		# DatumRelationships graph action: the open table (unsaved
		# state wins over its file) plus project tables that
		# point here, so incoming edges ride the same graph.
		var sources: Array = [{"path": ed.path, "table": ed.table}]
		if ed.path != "":
			for cand in ed._scan_referrers().get("candidates", []):
				sources.append({"path": str(cand.get("path", "")),
					"table": cand.get("table")})
		var graph: Variant = inst.call("from_tables", sources)
		if graph is Dictionary \
				and str(graph.get("error", "")) == "":
			var gedges: Array = []
			for raw in graph.get("edges", []):
				var edge = ed._normalize_relationship_edge(raw)
				if not edge.is_empty():
					gedges.append(edge)
			var gtext := ""
			var gmermaid := ""
			if inst.has_method("to_text"):
				gtext = str(inst.call("to_text", graph))
			if inst.has_method("to_mermaid"):
				gmermaid = str(inst.call("to_mermaid", graph))
			return {"found": true, "edges": gedges,
				"text": gtext, "mermaid": gmermaid}
	var res = ed._call_module_door(inst,
		["relationships_for", "collect_relationships",
			"relationship_graph", "graph_for", "relationships",
			"collect", "scan_project", "scan"], args)
	var edges: Array = []
	var text := ""
	var mermaid := ""
	if res.found:
		var value: Variant = res.value
		var raw_edges: Array = []
		if value is Array:
			raw_edges = value
		elif value is Dictionary:
			var d := value as Dictionary
			for k in ["edges", "relationships", "links"]:
				if d.get(k) is Array:
					raw_edges = d[k]
					break
			text = ed._first_text(d, ["text", "report", "list"])
			mermaid = ed._first_text(d, ["mermaid", "mermaid_text"])
		elif value is String or value is StringName:
			text = str(value)
		for raw in raw_edges:
			var edge = ed._normalize_relationship_edge(raw)
			if not edge.is_empty():
				edges.append(edge)
	if mermaid == "":
		var mres = ed._call_module_door(inst,
			["mermaid_for", "to_mermaid", "mermaid_text",
				"mermaid"], args)
		if mres.found and (mres.value is String
				or mres.value is StringName):
			mermaid = str(mres.value)
	return {"found": res.found and (not edges.is_empty()
			or text != "" or mermaid != ""),
		"edges": edges, "text": text, "mermaid": mermaid}

## Copyable relationship list for the open table (module
## answer when datum_relationships.gd is present, inline
## outgoing edges otherwise; the dialog adds incoming).
static func relationship_report_text(ed) -> String:
	var mod = ed._module_relationships()
	if mod.found and str(mod.text) != "":
		return str(mod.text) if str(mod.text).ends_with("\n") \
			else str(mod.text) + "\n"
	var edges: Array = mod.edges if mod.found \
		else ed._outgoing_relationship_edges()
	return ed._relationship_list_text(edges, [])

## Mermaid flowchart of the same edges, for docs/diagrams.
static func relationship_mermaid_text(ed) -> String:
	var mod = ed._module_relationships()
	if mod.found and str(mod.mermaid) != "":
		return str(mod.mermaid) \
			if str(mod.mermaid).ends_with("\n") \
			else str(mod.mermaid) + "\n"
	var edges: Array = mod.edges if mod.found \
		else ed._outgoing_relationship_edges()
	return ed._relationship_mermaid(edges)

static func _build_relationship_dialog(ed) -> void:
	ed.relationship_dialog = AcceptDialog.new()
	ed.relationship_dialog.title = "Relationship Graph"
	ed.relationship_dialog.ok_button_text = "Close"
	var v := VBoxContainer.new()
	ed.relationship_dialog.add_child(v)
	ed._dialog_help(ed.relationship_dialog,
		"Ref columns point at other tables. Read-only; copy as list or Mermaid.")
	# Canvas graph (datum_graph_view.gd) above the copyable list;
	# absent module = list-only dialog, as before.
	var graph_script = ed._module_script(ed.GRAPH_VIEW_MODULE_PATH, null)
	if graph_script and graph_script.can_instantiate():
		ed.relationship_graph_view = graph_script.new()
		if ed.relationship_graph_view:
			ed.relationship_graph_view.custom_minimum_size = Vector2(
				ed._scaled(560.0), ed._scaled(300.0))
			v.add_child(ed.relationship_graph_view)
	ed.relationship_label = RichTextLabel.new()
	ed.relationship_label.bbcode_enabled = false
	ed.relationship_label.selection_enabled = true
	ed.relationship_label.custom_minimum_size = Vector2(
		ed._scaled(560.0), ed._scaled(120.0))  # sized to content on open
	v.add_child(ed.relationship_label)
	var btns := HBoxContainer.new()
	v.add_child(btns)
	# Two copy buttons, one clipboard: copying the Mermaid must un-claim
	# "Copied ✓" on the list button (and the other way round) — both would
	# otherwise claim success while the clipboard would hold only the last
	# one copied.
	ed.relationship_copy_btn = ed._btn("Copy list", func():
		_copy_rel(ed, ed.relationship_copy_btn,
			ed.relationship_mermaid_btn, "Copy Mermaid",
			ed._rel_shown_text),
		"Copy the relationship list above as text")
	btns.add_child(ed.relationship_copy_btn)
	ed.relationship_mermaid_btn = ed._btn("Copy Mermaid", func():
		_copy_rel(ed, ed.relationship_mermaid_btn,
			ed.relationship_copy_btn, "Copy list",
			ed._rel_shown_mermaid),
		"Copy a Mermaid flowchart of these relationships (paste into docs/issues)")
	btns.add_child(ed.relationship_mermaid_btn)
	ed.add_child(ed.relationship_dialog)

static func _copy_rel(ed, btn: Button, other: Button,
		other_text: String, text: String) -> void:
	if other:
		other.text = other_text
	if not ed._clipboard_ok():
		btn.text = "Clipboard unavailable"
		return
	DisplayServer.clipboard_set(text)
	btn.text = "Copied ✓"

static func _open_relationship_dialog(ed) -> void:
	if _commit_refused(ed): return
	if ed.relationship_copy_btn:
		ed.relationship_copy_btn.text = "Copy list"
	if ed.relationship_mermaid_btn:
		ed.relationship_mermaid_btn.text = "Copy Mermaid"
	var mod = ed._module_relationships()
	var shown_edges: Array = []
	if mod.found:
		shown_edges = mod.edges
		ed._rel_shown_text = str(mod.text) if str(mod.text) != "" \
			else ed._relationship_list_text(mod.edges, [])
		if not ed._rel_shown_text.ends_with("\n"):
			ed._rel_shown_text += "\n"
		ed._rel_shown_mermaid = str(mod.mermaid) \
			if str(mod.mermaid) != "" \
			else ed._relationship_mermaid(mod.edges)
	else:
		var all_edges: Array = ed._outgoing_relationship_edges()
		var incoming = ed._incoming_relationship_edges()
		all_edges.append_array(incoming.edges)
		var notes: Array = []
		if ed.path == "":
			notes.append("incoming edges need a saved table file — Save first, then reopen to see project tables pointing here")
		notes.append_array(incoming.notes)
		if bool(incoming.incomplete):
			notes.append("project scan was capped; incoming edges may be incomplete")
		shown_edges = all_edges
		ed._rel_shown_text = ed._relationship_list_text(all_edges,
			notes)
		ed._rel_shown_mermaid = ed._relationship_mermaid(all_edges)
	if ed.relationship_label:
		# Display without the copy texts' trailing newline:
		# it rendered as a blank last line under the
		# Mermaid (the clipboard copies keep theirs).
		ed.relationship_label.text = (ed._rel_shown_text \
			+ "\nMermaid:\n" + ed._rel_shown_mermaid) \
			.strip_edges(false, true)
		ed._size_report(ed.relationship_label, ed.relationship_label.text)
	if ed.relationship_graph_view and ed.relationship_graph_view.has_method("set_graph"):
		var gnodes: Array = []
		var seen := {}
		var gedges: Array = []
		for e in shown_edges:
			# Identity by path: same-named tables in different
			# folders are two nodes, never a self-loop.
			var keys := {}
			for side in ["from", "to"]:
				var label := str(e.get(side + "_table", ""))
				var pth := str(e.get(side + "_path", ""))
				var key := pth if pth != "" else label
				keys[side] = key
				if label != "" and not seen.has(key):
					seen[key] = true
					gnodes.append({"id": key, "label": label,
						"sub": "this table" if pth != "" and pth == ed.path
							else pth})
			var ge: Dictionary = e.duplicate()
			ge["from"] = keys["from"]
			ge["to"] = keys["to"]
			gedges.append(ge)
		if gnodes.is_empty():
			gnodes.append({"id": ed._this_table_label(),
				"label": ed._this_table_label(), "sub": "no ref columns"})
		ed.relationship_graph_view.call("set_graph", gnodes, gedges)
		# Canvas measured from the graph it will draw:
		# count tiers gave two side-by-side tables a tall
		# empty canvas and three stacked ones a short
		# fit-shrunk one, at a fixed 560px wide whatever
		# the labels measured. The list matches the
		# canvas width only when the canvas dictates it;
		# list-only, the measured report width stands.
		var bounds: Rect2 = \
			ed.relationship_graph_view.graph_bounds()
		ed.relationship_graph_view.custom_minimum_size = \
			Vector2(clampf(bounds.size.x
					+ ed._scaled(48.0),
					ed._scaled(480.0),
					ed._scaled(720.0)),
				clampf(bounds.size.y
					+ ed._scaled(48.0),
					ed._scaled(140.0),
					ed._scaled(320.0)))
		if ed.relationship_label:
			# Re-measure the list at the canvas width so
			# its height matches the wrapping it will do.
			ed._size_report(ed.relationship_label,
				ed.relationship_label.text,
				ed.relationship_graph_view
					.custom_minimum_size.x)
			ed.relationship_label.custom_minimum_size.x = \
				ed.relationship_graph_view \
					.custom_minimum_size.x
	ed.relationship_dialog.reset_size()
	ed.relationship_dialog.popup_centered()
	if ed.relationship_graph_view and ed.relationship_graph_view.has_method("fit"):
		ed.relationship_graph_view.call_deferred("fit")
	ed.relationship_label.grab_focus.call_deferred()
