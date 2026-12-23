@tool
extends RefCounted
const EditorText := preload("datum_editor_text.gd")
## Editor preferences: the per-project metadata the
## editor remembers between sessions (column widths by
## table path, merge sources, locked tables, conditional
## rules, Quick Actions recents, browser recents/sort/
## view, freeze-id, compact rows, last file folder, page
## size) and the column-width stash/restore that rides
## on it. Static — the state lives on the editor host
## passed by datum_editor.gd's same-name wrappers, which
## stay the doors every caller already uses. Loading
## validates what it reads (metadata is hand-editable):
## unknown sort/view values and out-of-range widths are
## dropped or clamped rather than trusted.

static func _load_editor_prefs(ed) -> void:
	if not Engine.is_editor_hint(): return
	var ei = Engine.get_singleton("EditorInterface")
	if not ei or not ei.has_method("get_editor_settings"): return
	var settings = ei.get_editor_settings()
	if not settings or not settings.has_method("get_project_metadata"): return
	# Hand-editable metadata is validated entry by entry: a junk
	# merge-source value would otherwise script-error on every menu/toolbar
	# refresh. Per-path keys canonicalize on load: metadata saved under a
	# variant spelling (linked folder, "//", absolute) of a table must apply
	# to the table, not sit beside its canonical entry as a second identity.
	# On conflict the canonical spelling's entry wins (widths merge per
	# column; a lock under either spelling locks).
	var widths = settings.get_project_metadata("datum", "col_widths", {})
	if widths is Dictionary:
		ed._widths_by_path = {}
		for k in widths:
			if k is String and widths[k] is Dictionary:
				var canon := EditorText._canonical_table_path(k)
				if canon == "":
					continue
				var entry: Dictionary = DatumTable._deep_copy(widths[k])
				if ed._widths_by_path.has(canon):
					var kept: Dictionary = ed._widths_by_path[canon]
					for cn in entry:
						if k == canon or not kept.has(cn):
							kept[cn] = entry[cn]
				else:
					ed._widths_by_path[canon] = entry
	var sources = settings.get_project_metadata("datum", "merge_sources", {})
	if sources is Dictionary:
		ed._merge_source_by_path = {}
		for k in sources:
			if k is String and sources[k] is Dictionary:
				var canon := EditorText._canonical_table_path(k)
				if canon != "" and (k == canon \
						or not ed._merge_source_by_path.has(canon)):
					ed._merge_source_by_path[canon] = \
						DatumTable._deep_copy(sources[k])
	var locks = settings.get_project_metadata("datum", "locked_tables", {})
	if locks is Dictionary:
		ed._locked_by_path = {}
		for k in locks:
			if k is String and locks[k] is bool:
				var canon := EditorText._canonical_table_path(k)
				if canon != "":
					ed._locked_by_path[canon] = locks[k] \
						or bool(ed._locked_by_path.get(canon, false))
	var rules = settings.get_project_metadata("datum", "cond_rules", {})
	if rules is Dictionary:
		ed._cond_rules_by_path = {}
		for k in rules:
			if k is String and rules[k] is Array:
				var canon := EditorText._canonical_table_path(k)
				if canon != "" and (k == canon \
						or not ed._cond_rules_by_path.has(canon)):
					ed._cond_rules_by_path[canon] = \
						DatumTable._deep_copy(rules[k])
	var recent = settings.get_project_metadata("datum", "palette_recent", [])
	if recent is Array:
		ed._palette_recent = []
		for k in recent:
			if k is String and str(k) != "" \
					and not ed._palette_recent.has(str(k)):
				ed._palette_recent.append(str(k))
		ed._palette_recent = ed._palette_recent.slice(0, ed.PALETTE_RECENT_MAX)
	var browser_recent = settings.get_project_metadata(
		"datum", "browser_recent", [])
	if browser_recent is Array:
		ed._browser_recent_paths = []
		for rp in browser_recent:
			if rp is String and str(rp) != "":
				var canon := EditorText._canonical_table_path(str(rp))
				if canon != "" \
						and not ed._browser_recent_paths.has(canon):
					ed._browser_recent_paths.append(canon)
		ed._browser_recent_paths = \
			ed._browser_recent_paths.slice(0, 12)
	# Only a string sort is read: str() on a hand-edited
	# container/cyclic metadata value ERROR-spammed load.
	var browser_sort_v = settings.get_project_metadata(
		"datum", "browser_sort", "recent")
	var browser_sort := str(browser_sort_v) \
		if browser_sort_v is String \
		or browser_sort_v is StringName else "recent"
	# Every order the Sort by menu / list headers offer:
	# path_* and cols_asc were missing, so those two
	# choices silently reset to Recent on the next launch.
	if browser_sort in ["recent", "name_asc", "name_desc",
			"path_asc", "path_desc",
			"rows_desc", "rows_asc", "cols_desc", "cols_asc",
			"modified_desc", "modified_asc"]:
		ed._browser_sort = browser_sort
	# One view (the row list); a persisted Cards choice
	# lands on the list.
	ed._browser_view_mode = "list"
	ed._sync_browser_controls()
	var freeze_v = settings.get_project_metadata(
		"datum", "freeze_id", true)
	ed.freeze_id = freeze_v if freeze_v is bool else true
	var compact_v = settings.get_project_metadata(
		"datum", "compact_rows", false)
	ed.compact_rows = compact_v if compact_v is bool else false
	var dir_v = settings.get_project_metadata(
		"datum", "last_file_dir", "")
	ed._last_import_dir = dir_v if dir_v is String else ""
	var ps_v = settings.get_project_metadata("datum", "page_size", ed.page_size)
	var ps: int = int(ps_v) if ps_v is int \
		or (ps_v is float and is_finite(ps_v)) \
		else ed.page_size
	if ps in [50, 100, 250] and ed.pager_size_pick:
		ed.page_size = ps
		ed.pager_size_pick.selected = [50, 100, 250].find(ps)

static func _save_editor_prefs(ed) -> void:
	if not Engine.is_editor_hint(): return
	var ei = Engine.get_singleton("EditorInterface")
	if not ei or not ei.has_method("get_editor_settings"): return
	var settings = ei.get_editor_settings()
	if not settings or not settings.has_method("set_project_metadata"): return
	settings.set_project_metadata("datum", "col_widths", ed._widths_by_path)
	settings.set_project_metadata("datum", "merge_sources", ed._merge_source_by_path)
	settings.set_project_metadata("datum", "locked_tables", ed._locked_by_path)
	settings.set_project_metadata("datum", "cond_rules", ed._cond_rules_by_path)
	settings.set_project_metadata("datum", "page_size", ed.page_size)
	settings.set_project_metadata("datum", "palette_recent", ed._palette_recent)
	settings.set_project_metadata("datum", "browser_recent", ed._browser_recent_paths)
	settings.set_project_metadata("datum", "browser_sort", ed._browser_sort)
	settings.set_project_metadata("datum", "browser_view", ed._browser_view_mode)
	settings.set_project_metadata("datum", "freeze_id", ed.freeze_id)
	settings.set_project_metadata("datum", "compact_rows", ed.compact_rows)
	settings.set_project_metadata("datum", "last_file_dir", ed._last_import_dir)

static func _stash_widths(ed) -> void:
	if ed.path != "":
		ed._widths_by_path[ed.path] = ed._col_widths.duplicate()
		ed._save_editor_prefs()

static func _restore_widths(ed) -> void:
	var saved = ed._widths_by_path.get(ed.path, {}) if ed.path != "" else {}
	ed._col_widths = {}
	if saved is Dictionary:
		# Editor metadata is hand-editable: a stored 99999 / -50 / "wide"
		# width would otherwise pin a column off-screen (or error int() on a
		# Dictionary). Keep only numbers inside the drag range, clamped like
		# the drag itself — the whole range the app can store (the 90px
		# cycle preset and a wide auto column dragged past 640px included):
		# clamping to 96..640 would silently rewrite both on reopen.
		for cn in saved:
			var w = saved[cn]
			# Clamp as float first: int(INF) / int(1e30)
			# overflowed before clampi ever saw the value.
			# Non-string keys name no column and drop.
			if (cn is String or cn is StringName) \
					and (w is int or w is float) \
					and float(w) > 0.0:
				ed._col_widths[str(cn)] = \
					int(round(clampf(float(w),
						64.0, 2048.0)))
