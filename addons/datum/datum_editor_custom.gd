@tool
extends RefCounted
## Custom cell editors (extension API): candidate lookup with
## its predicate cache, factory invocation and failure
## isolation, control wiring (pull protocol, push signals,
## Esc-cancel, focus-exit commit), and the commit/cancel
## actions behind the factory context. Static — the editor
## state a helper reads (table, locked, the candidate cache
## and failure log) and the editor actions it calls back
## into (status line, extension instance, focus collection,
## Esc chain, cell store, refresh) are passed explicitly by
## the same-name wrapper datum_editor.gd keeps. Scalar state that moves
## (_custom_generation_seen / _custom_any, the Enter-commit
## nav suppression) returns to the wrapper to store; the
## set_cell_value re-entry guard is read at entry and set
## through a callback, so an echo commit during sync still
## sees it raised. Native editor
## theme only — factories own their control's look.

const EditorText := preload("datum_editor_text.gd")
const EditorTheme := preload("datum_editor_theme.gd")

## --- Custom cell editors (extension API) ---
## A registered editor (by column type or column predicate)
## replaces the built-in control in BOTH surfaces — grid and
## Row Editor — for whole-column cells of any type, composites
## included. The factory builds a plain Control from the
## context (native Godot theme is the factory's job, like every
## other control here: no hardcoded colors are imposed or
## needed); the editor owns everything around it:
## - commit(value): validated exactly like a built-in edit
## (coerce + column rules first, so a refusal keeps the
## custom control alive to fix; then _set_cell — snapshot
## Undo, dirty, history, counterpart sync, unique_rows).
## Re-committing the stored value is a no-op, never an empty
## Undo step. null is refused by name (clear with "" / 0 /
## []): a factory that script-errors computing its value
## reads back as null and must not silently clear the cell.
## - cancel(): back to the stored value — set_cell_value() when
## the control offers it, else a focus-preserving rebuild.
## - Pull protocol: get_cell_value() is read on Enter, on focus
## leaving the control, and by _commit_focused (refresh /
## undo / save…), but only when it differs from the value the
## control was built / last synced with. set_cell_value(v)
## syncs the counterpart surface and cancel. The signals
## cell_value_committed(value) / cell_edit_cancelled() are
## honoured when the control defines them.
## - Failure isolation: a predicate/factory that returns the
## wrong type, a parented Control, or a named refusal falls
## through to the next candidate, else the built-in editor;
## the failure is named in the status bar once per distinct
## error (not once per cell per refresh). Declining
## ({ok: false, error: ""}) is silent — e.g. a rich Row Editor
## control that declines the compact grid.
## Array elements / struct fields keep built-in editors: the
## custom editor owns the whole column cell or nothing.

## Say a custom-editor failure once per distinct error text.
static func _say_custom_failure(failure_said: Dictionary,
		say: Callable, error: String) -> void:
	if error == "" or failure_said.has(error):
		return
	failure_said[error] = true
	say.call("⚠ " + error + " Built-in editor used.")

static func _report_custom_errors(failure_said: Dictionary,
		say: Callable, errors: Array) -> void:
	for e in errors:
		if e is Dictionary:
			_say_custom_failure(failure_said, say,
				str(e.get("error", "")))

## Candidate editor names for a column, predicate matches
## cached per column signature + registry generation.
## Returns [candidates, generation_seen, any_registered] so
## the wrapper can store the two scalars back.
static func _custom_candidates(extension_instance: Callable,
		candidate_cache: Dictionary, generation_seen: int,
		any_registered: bool, c: Dictionary) -> Array:
	var inst: Object = extension_instance.call()
	if not inst or not inst.has_method("cell_editor_candidates") \
			or not inst.has_method("create_cell_editor_named"):
		return [{"names": [], "errors": []},
				generation_seen, any_registered]
	var generation := int(inst.call("cell_editor_generation")) \
		if inst.has_method("cell_editor_generation") else -1
	if generation != generation_seen:
		generation_seen = generation
		candidate_cache.clear()
		var counts: Variant = inst.call("counts") \
			if inst.has_method("counts") else {}
		any_registered = counts is Dictionary \
			and int(counts.get("cell_editors", 0)) > 0
	if not any_registered:
		# Common case (nothing registered): no per-cell
		# signature or predicate work at all.
		return [{"names": [], "errors": []},
				generation_seen, any_registered]
	var signature := var_to_str(DatumTable._deep_copy(c))
	var cached: Variant = candidate_cache.get(signature)
	if cached is Dictionary \
			and int(cached.get("generation", -2)) == generation:
		return [cached, generation_seen, any_registered]
	var res: Variant = inst.call("cell_editor_candidates", c)
	if not (res is Dictionary):
		return [{"names": [], "errors": []},
				generation_seen, any_registered]
	var entry := {"generation": generation,
		"names": res.get("names", []) if res.get("names") is Array else [],
		"errors": res.get("errors", []) if res.get("errors") is Array else []}
	candidate_cache[signature] = entry
	return [entry, generation_seen, any_registered]

## The custom Control for one cell, or null to use the
## built-in editor (no match, every candidate declined/failed,
## or the extension module is absent). Returns
## [control, generation_seen, any_registered] (see
## _custom_candidates). Context commit/cancel route through
## the editor wrappers (commit_cell / cancel_cell), so a
## factory committing later acts on live editor state.
static func _custom_cell(table: DatumTable, locked: bool,
		failure_said: Dictionary, candidate_cache: Dictionary,
		generation_seen: int, any_registered: bool,
		say: Callable, extension_instance: Callable,
		collect_focusable: Callable, handle_escape: Callable,
		commit_cell: Callable, cancel_cell: Callable,
		commit_pull: Callable, focus_exited: Callable,
		rid: String, c: Dictionary, value: Variant,
		in_panel: bool) -> Array:
	if not table:
		return [null, generation_seen, any_registered]
	var cand_res := _custom_candidates(extension_instance,
			candidate_cache, generation_seen, any_registered, c)
	generation_seen = int(cand_res[1])
	any_registered = bool(cand_res[2])
	var candidates: Dictionary = cand_res[0]
	_report_custom_errors(failure_said, say, candidates.errors)
	if (candidates.names as Array).is_empty():
		return [null, generation_seen, any_registered]
	var cn := str(c.get("name", ""))
	var table_ref := table
	# Filled in once a factory wins; commit/cancel closures read
	# them, so a context stored by the factory still names the
	# winning editor and acts on its (live) control — and is
	# refused by name once that control has been rebuilt away.
	var holder: Array = [null]
	var holder_name: Array = [""]
	var context := {
		"name": "",
		"table": table_ref,
		"row_id": rid,
		"row": table_ref.get_row(rid),
		"column": DatumTable._deep_copy(c),
		"column_name": cn,
		"type": str(c.get("type", "")),
		"value": DatumTable._deep_copy(value) \
			if value is Array or value is Dictionary else value,
		"in_panel": in_panel,
		"locked": locked,
		"commit": func(v): return commit_cell.call(
			holder, holder_name, table_ref, rid, cn, v),
		"cancel": func(): return cancel_cell.call(
			holder, holder_name, table_ref, rid, cn, true),
	}
	var inst: Object = extension_instance.call()
	for name_v in candidates.names:
		var editor_name := str(name_v)
		holder_name[0] = editor_name
		var made: Variant = inst.call("create_cell_editor_named",
			editor_name, context)
		if not (made is Dictionary):
			_say_custom_failure(failure_said, say,
				"Cell editor '%s' creation returned no report." % editor_name)
			continue
		if not bool(made.get("ok", false)):
			if not bool(made.get("declined", false)):
				_say_custom_failure(failure_said, say, str(made.get("error", "")))
			continue
		var root := made.get("control") as Control
		if root == null:
			_say_custom_failure(failure_said, say,
				"Cell editor '%s' reported ok without a Control." % editor_name)
			continue
		holder[0] = weakref(root)
		# A factory that works again earns its failure line back.
		for said in failure_said.keys():
			if str(said).contains("'%s'" % editor_name):
				failure_said.erase(said)
		_wire_custom_cell(collect_focusable, handle_escape,
			commit_cell, cancel_cell, commit_pull, focus_exited,
			root, rid, c, editor_name, in_panel,
			holder, holder_name, table_ref)
		return [root, generation_seen, any_registered]
	return [null, generation_seen, any_registered]

## Stamp identity/original on the winning control and wire the
## pull protocol, signals, Esc-cancel and focus-exit commit.
## Original is re-read after the factory ran: a factory that
## committed during construction must not leave a stale
## original that later reads as a dirty pull value.
static func _wire_custom_cell(collect_focusable: Callable,
		handle_escape: Callable, commit_cell: Callable,
		cancel_cell: Callable, commit_pull: Callable,
		focus_exited: Callable, root: Control, rid: String,
		c: Dictionary, editor_name: String, in_panel: bool,
		holder: Array, holder_name: Array,
		table_ref: DatumTable) -> void:
	var cn := str(c.get("name", ""))
	var stored: Variant = table_ref._raw_cell(rid, c)
	root.set_meta("datum_custom_editor", editor_name)
	root.set_meta("datum_custom_root", root)
	root.set_meta("datum_custom_rid", rid)
	root.set_meta("datum_custom_column", cn)
	root.set_meta("datum_custom_in_panel", in_panel)
	root.set_meta("datum_original", [DatumTable._deep_copy(stored) \
		if stored is Array or stored is Dictionary else stored])
	root.set_meta("datum_commit", func(): commit_pull.call(root))
	root.set_meta("datum_cancel", func() -> bool:
		return cancel_cell.call(holder, holder_name,
			table_ref, rid, cn, false))
	if root.tooltip_text == "":
		root.tooltip_text = "%s : %s%s — custom editor '%s'. Enter or click away commits; Esc cancels; invalid values are refused." % [
			cn, str(c.get("type", "")),
			EditorText._constraint_hint(c), editor_name]
	if root.custom_minimum_size.y < EditorTheme._scaled(26.0):
		root.custom_minimum_size.y = EditorTheme._scaled(26.0)
	if not in_panel and root.custom_minimum_size.x \
			< EditorTheme._scaled(80.0):
		root.custom_minimum_size.x = EditorTheme._scaled(80.0)
	var focusables: Array = []
	collect_focusable.call(root, focusables)
	if focusables.is_empty() and root.focus_mode == Control.FOCUS_NONE:
		# Keyboard flow must be able to land on the cell even
		# when the factory returned a display-only control.
		root.focus_mode = Control.FOCUS_ALL
		focusables.append(root)
	# Every descendant names its root, so focus tracking, Enter
	# and Esc know which custom cell they are inside — including
	# widgets the factory nested in containers.
	var stack: Array = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is Control:
			(node as Control).set_meta("datum_custom_root", root)
		for child in node.get_children():
			stack.append(child)
	for fc in focusables:
		var ctrl := fc as Control
		ctrl.gui_input.connect(func(event):
			if event is InputEventKey and event.pressed \
					and not event.echo \
					and not event.ctrl_pressed \
					and not event.alt_pressed \
					and not event.meta_pressed \
					and not event.shift_pressed \
					and event.keycode == KEY_ESCAPE:
				# Like a text cell: Esc cancels a dirty custom
				# edit, else peels the Esc chain. Accept first:
				# the chain's refresh frees this control.
				ctrl.accept_event()
				if not cancel_cell.call(holder, holder_name,
						table_ref, rid, cn, false):
					handle_escape.call())
		ctrl.focus_exited.connect(func():
			# Deferred: focus may be moving to another widget
			# inside the same custom control.
			focus_exited.call_deferred(weakref(root)))
	# Optional push signals, arity-checked so a misdeclared
	# signal cannot engine-error the connect.
	for sig in root.get_signal_list():
		if str(sig.get("name", "")) == "cell_value_committed" \
				and (sig.get("args", []) as Array).size() == 1:
			root.connect("cell_value_committed", func(v):
				commit_cell.call(holder, holder_name,
					table_ref, rid, cn, v))
		elif str(sig.get("name", "")) == "cell_edit_cancelled" \
				and (sig.get("args", []) as Array).size() == 0:
			root.connect("cell_edit_cancelled", func():
				cancel_cell.call(holder, holder_name,
					table_ref, rid, cn, true))

static func _custom_focus_exited(focus_owner: Control,
		commit_pull: Callable, root_ref: WeakRef) -> void:
	var root: Control = root_ref.get_ref()
	if root == null or not is_instance_valid(root) \
			or not root.is_inside_tree():
		return
	if focus_owner != null and (focus_owner == root
			or root.is_ancestor_of(focus_owner)):
		return  # still inside the same custom control
	commit_pull.call(root)

## The root a control belongs to, or null when it is not part
## of a custom cell editor.
static func _custom_root_of(ctrl: Control) -> Control:
	if ctrl == null or not ctrl.has_meta("datum_custom_root"):
		return null
	var root: Variant = ctrl.get_meta("datum_custom_root")
	return root as Control if root is Control \
		and is_instance_valid(root) else null

static func _custom_pull_value(root: Control) -> Array:
	# [has_pull, value]
	if root == null or not is_instance_valid(root) \
			or not root.has_method("get_cell_value"):
		return [false, null]
	var value: Variant = root.call("get_cell_value")
	if typeof(value) == TYPE_OBJECT and not is_instance_valid(value):
		return [true, null]  # freed reads as broken, like null
	return [true, value]

static func _custom_is_dirty(root: Control) -> bool:
	var pull := _custom_pull_value(root)
	if not bool(pull[0]) or pull[1] == null:
		return false
	var original: Variant = (root.get_meta("datum_original") as Array)[0] \
		if root.has_meta("datum_original") else null
	return not DatumTable._values_equal(pull[1], original)

## Commit a pull-protocol control when its value moved.
## Returns [settled, nav_suppressed]: settled is true when
## the cell is clean, committed, or has no pull protocol,
## false on a named refusal; nav_suppressed is set only for
## Enter-origin refusals so the wrapper can keep the keyboard
## on the bad cell.
static func _commit_custom_pull(table: DatumTable, say: Callable,
		commit_cell: Callable, root: Control,
		from_enter: bool = false) -> Array:
	if root == null or not is_instance_valid(root) \
			or not root.has_meta("datum_custom_editor"):
		return [true, false]
	var pull := _custom_pull_value(root)
	if not bool(pull[0]):
		return [true, false]
	if pull[1] == null:
		# A script-erroring get_cell_value reads back as null;
		# committing it would clear the cell. Name it instead.
		# (_custom_is_dirty cannot judge this: it reads null
		# as clean, so focus-exit silently swallowed it. A
		# stored null stays clean; anything else moved.)
		var original: Variant = (root.get_meta("datum_original")
			as Array)[0] if root.has_meta("datum_original") else null
		if original != null or from_enter:
			say.call("⚠ %s.%s: custom editor '%s' get_cell_value() returned null — not committed." % [
				str(root.get_meta("datum_custom_rid")),
				str(root.get_meta("datum_custom_column")),
				str(root.get_meta("datum_custom_editor"))])
			return [false, from_enter]
		return [true, false]
	if not _custom_is_dirty(root):
		return [true, false]
	var holder: Array = [weakref(root)]
	var holder_name: Array = [str(root.get_meta("datum_custom_editor"))]
	var ok: bool = commit_cell.call(holder, holder_name, table,
		str(root.get_meta("datum_custom_rid")),
		str(root.get_meta("datum_custom_column")), pull[1])
	return [ok, not ok and from_enter]

## [state, root]: "constructing" while the factory still runs
## (holder empty), "live" with the control, "stale" once the
## cell was rebuilt and the control freed. The holder carries
## a WeakRef: assigning a freed Control to a typed variable
## script-errors instead of reading as null.
static func _custom_holder_root(holder: Array) -> Array:
	if holder.is_empty() or holder[0] == null:
		return ["constructing", null]
	var root: Variant = (holder[0] as WeakRef).get_ref() \
		if holder[0] is WeakRef else null
	if root is Control and is_instance_valid(root):
		return ["live", root]
	return ["stale", null]

## The one commit action behind context.commit, the
## cell_value_committed signal and the pull protocol.
static func _commit_custom_cell(table: DatumTable, say: Callable,
		locked_refuse: Callable, clear_cell_error: Callable,
		set_cell: Callable, syncing: bool,
		set_syncing: Callable, holder: Array,
		holder_name: Array, table_ref: DatumTable, rid: String,
		cn: String, value: Variant) -> bool:
	if syncing:
		return true  # set_cell_value echo, not a user edit
	var editor_name := str(holder_name[0]) \
		if not holder_name.is_empty() else ""
	var held := _custom_holder_root(holder)
	var root: Control = held[1]
	if str(held[0]) == "stale":
		say.call("⚠ Custom editor '%s' for %s.%s is no longer active (the cell was rebuilt) — commit refused." % [editor_name, rid, cn])
		return false
	if str(held[0]) == "constructing":
		say.call("⚠ Custom editor '%s' for %s.%s tried to commit while its factory was still constructing the control — refused; commit from user interaction instead." % [editor_name, rid, cn])
		return false
	if table == null or table_ref != table \
			or not table.has_row(rid) or not table.has_column(cn):
		say.call("⚠ Custom editor '%s' for %s.%s is no longer active (table, row or column changed) — commit refused." % [editor_name, rid, cn])
		return false
	if locked_refuse.call("editing %s.%s" % [rid, cn]):
		return false
	if value == null:
		say.call("⚠ %s.%s: custom editor '%s' tried to commit null — refused (clear with an empty value for the type)." % [rid, cn, editor_name])
		return false
	if typeof(value) == TYPE_OBJECT and not is_instance_valid(value):
		# `value is X` script-errors on a freed instance; name
		# it before coerce/validation ever sees it.
		say.call("⚠ %s.%s: custom editor '%s' tried to commit a freed Object — refused." % [rid, cn, editor_name])
		return false
	var c := table.get_column(cn)
	# Validate before _set_cell so a refusal keeps the custom
	# control (and the user's in-progress state) alive to fix,
	# instead of refresh-rebuilding it away. _set_cell remains
	# the authority for the store itself (unique_rows, …).
	var res := DatumTable.coerce(value, c)
	if not res.ok:
		say.call("⚠ %s.%s: %s (custom editor '%s')" % [rid, cn, str(res.error), editor_name])
		return false
	var issue := DatumTable.cell_issue(c, res.value)
	if issue != "":
		say.call("⚠ %s.%s: %s (custom editor '%s')" % [rid, cn, issue, editor_name])
		return false
	var stored: Variant = table._raw_cell(rid, c)
	if DatumTable._values_equal(stored, res.value):
		if root != null and root.has_meta("datum_original"):
			(root.get_meta("datum_original") as Array)[0] = \
				DatumTable._deep_copy(stored) \
				if stored is Array or stored is Dictionary else stored
		clear_cell_error.call(rid, cn)
		return true  # already the stored value: no Undo step
	if not set_cell.call(rid, cn, res.value):
		return false
	# _set_cell synced the counterpart; the origin was skipped
	# there while dirty, so normalise it to the stored
	# (coerced) value now and settle its original.
	if root != null and is_instance_valid(root):
		var now: Variant = table._raw_cell(rid, c)
		if root.has_meta("datum_original"):
			(root.get_meta("datum_original") as Array)[0] = \
				DatumTable._deep_copy(now) \
				if now is Array or now is Dictionary else now
		if root.has_method("set_cell_value"):
			var pull := _custom_pull_value(root)
			if bool(pull[0]) and not DatumTable._values_equal(pull[1], now):
				set_syncing.call(true)
				root.call("set_cell_value", DatumTable._deep_copy(now) \
					if now is Array or now is Dictionary else now)
				set_syncing.call(false)
	return true

## Cancel back to the stored value. Explicit cancel (context
## or signal) always acts; Esc-cancel acts only when there is
## an uncommitted pull value to discard, so Esc on a clean
## custom cell still peels the selection/search chain.
static func _cancel_custom_cell(table: DatumTable, say: Callable,
		preserve_focus: Callable, refresh: Callable,
		set_syncing: Callable, holder: Array,
		holder_name: Array, table_ref: DatumTable, rid: String,
		cn: String, explicit: bool) -> bool:
	var editor_name := str(holder_name[0]) \
		if not holder_name.is_empty() else ""
	var held := _custom_holder_root(holder)
	var root: Control = held[1]
	if str(held[0]) == "stale":
		if explicit:
			say.call("⚠ Custom editor '%s' for %s.%s is no longer active (the cell was rebuilt) — cancel refused." % [editor_name, rid, cn])
		return false
	if table == null or table_ref != table \
			or not table.has_row(rid) or not table.has_column(cn):
		if explicit:
			say.call("⚠ Custom editor '%s' for %s.%s is no longer active (table, row or column changed) — cancel refused." % [editor_name, rid, cn])
		return false
	if root == null:
		if explicit:
			say.call("⚠ Custom editor '%s' for %s.%s tried to cancel while its factory was still constructing the control — refused." % [editor_name, rid, cn])
		return false
	var dirty := _custom_is_dirty(root)
	if not explicit and not dirty:
		return false
	var c := table.get_column(cn)
	var stored: Variant = table._raw_cell(rid, c)
	if root.has_method("set_cell_value"):
		set_syncing.call(true)
		root.call("set_cell_value", DatumTable._deep_copy(stored) \
			if stored is Array or stored is Dictionary else stored)
		set_syncing.call(false)
		if root.has_meta("datum_original"):
			(root.get_meta("datum_original") as Array)[0] = \
				DatumTable._deep_copy(stored) \
				if stored is Array or stored is Dictionary else stored
		say.call("Edit cancelled.")
		return true
	# Push-only control: its internal state cannot be rewound,
	# so rebuild both surfaces from the stored value. Settle
	# the original first or refresh's _commit_focused would
	# commit the very value being cancelled.
	if root.has_meta("datum_original"):
		var pull := _custom_pull_value(root)
		if bool(pull[0]):
			(root.get_meta("datum_original") as Array)[0] = pull[1]
	preserve_focus.call()
	refresh.call()
	say.call("Edit cancelled.")
	return true

