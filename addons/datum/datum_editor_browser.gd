@tool
extends RefCounted
const EditorText := preload("datum_editor_text.gd")
## Table-browser helpers: row sorting/info/tooltips,
## list-head sync, dead-control greying and keyboard focus
## moves for the start-screen browser. Static — the browser
## controls and state a helper reads are passed explicitly
## by datum_editor.gd's same-name wrappers. Native editor
## theme only.

## Cards/List tooltip for the live side (shared by the
## control sync and the empty-project restore, so the
## wording the grey-out replaced comes back verbatim).
static func _browser_view_tooltip(_browser_view_mode: String, mode: String) -> String:
	if mode == "cards":
		return "Grid of table cards — showing now" \
			if _browser_view_mode == "cards" else \
			"Grid of table cards (2-3 per row; remembered)"
	return "Full-width list: name, path, rows, columns — showing now; click a column header to sort" \
		if _browser_view_mode == "list" else \
		"Full-width list: name, path, rows, columns (remembered; column headers sort)"

## One comparator for scan facts and shown entries alike
## (same keys). Ties always fall back to name, then path,
## so every order is stable and predictable.
static func _browser_sort_less(_browser_sort: String, a: Dictionary,
		b: Dictionary) -> bool:
	var cmp := 0
	match _browser_sort:
		"name_desc":
			cmp = str(b.name).naturalnocasecmp_to(
				str(a.name))
		"path_asc":
			cmp = str(a.path).naturalnocasecmp_to(
				str(b.path))
		"path_desc":
			cmp = str(b.path).naturalnocasecmp_to(
				str(a.path))
		"rows_desc":
			cmp = int(b.rows) - int(a.rows)
		"rows_asc":
			cmp = int(a.rows) - int(b.rows)
		"cols_desc":
			cmp = int(b.cols) - int(a.cols)
		"cols_asc":
			cmp = int(a.cols) - int(b.cols)
		"modified_desc":
			cmp = int(b.get("modified", 0)) \
				- int(a.get("modified", 0))
		"modified_asc":
			cmp = int(a.get("modified", 0)) \
				- int(b.get("modified", 0))
		"name_asc":
			# Natural order: Table2 before Table10, the
			# way Explorer/Finder list numbered tables;
			# plain nocasecmp put Table10 first.
			cmp = str(a.name).naturalnocasecmp_to(
				str(b.name))
		_:  # recent: most recently opened first
			cmp = int(a.recent_at) - int(b.recent_at)
	if cmp != 0:
		return cmp < 0
	var by_name := str(a.name).naturalnocasecmp_to(
		str(b.name))
	return by_name < 0 if by_name != 0 \
		else str(a.path) < str(b.path)

## Header text/tooltip from the live sort: the active column
## carries its direction arrow, the rest name what a click
## would do. Recent (no column) leaves every header plain.
static func _sync_browser_list_heads(_browser_sort: String,
		_browser_list_head_btns: Dictionary) -> void:
	var heads := {
		"name": ["Name", "name_asc", "name_desc",
			"name A-Z", "name Z-A"],
		"path": ["Path", "path_asc", "path_desc",
			"path A-Z", "path Z-A"],
		"rows": ["Rows", "rows_asc", "rows_desc",
			"fewest rows first", "most rows first"],
		"cols": ["Columns", "cols_asc", "cols_desc",
			"fewest columns first",
			"most columns first"],
		"modified": ["Modified", "modified_asc",
			"modified_desc", "oldest first",
			"newest first"],
	}
	for kind in heads:
		var b: Button = _browser_list_head_btns.get(kind)
		if b == null:
			continue
		var spec: Array = heads[kind]
		var asc_id := str(spec[1])
		var desc_id := str(spec[2])
		# Rows/Columns lead with the big end (most first is
		# the balance-pass question); Name/Path lead A-Z.
		var first_id := desc_id \
			if kind in ["rows", "cols", "modified"] else asc_id
		var first_word := str(spec[4]) \
			if kind in ["rows", "cols", "modified"] \
			else str(spec[3])
		if _browser_sort == asc_id:
			b.text = str(spec[0]) + " ↑"
			b.tooltip_text = "Sorted by %s — click for %s" % [
				str(spec[3]), str(spec[4])]
		elif _browser_sort == desc_id:
			b.text = str(spec[0]) + " ↓"
			b.tooltip_text = "Sorted by %s — click for %s" % [
				str(spec[4]), str(spec[3])]
		else:
			b.text = str(spec[0])
			b.tooltip_text = "Sort by %s (click again to reverse; the Sort by menu above stays in sync)" % first_word

## Sort/view actions with no tables to order or lay out
## would be live clicks that change nothing visible. Grey
## them with the reason until a table exists; Refresh and
## the rail's Create/Open actions (the way out) stay live.
## The List column headers are sort actions too, so they
## grey with the same reason in an empty project.
static func _sync_browser_dead_controls(_browser_search: Control,
		_browser_sort: String, _browser_sort_pick: OptionButton,
		_browser_view_mode: String, _browser_view_cards_btn: Button,
		_browser_view_list_btn: Button, _browser_list_head_btns: Dictionary,
		_browser_infos: Array, _browser_cards: Array) -> void:
	var none := _browser_cards.is_empty() \
		and _browser_infos.is_empty()
	var actions: Array = [_browser_sort_pick,
		_browser_view_cards_btn, _browser_view_list_btn]
	for kind in _browser_list_head_btns:
		actions.append(_browser_list_head_btns[kind])
	for b in actions:
		if b == null:
			continue
		var was_focused: bool = (b as Control).has_focus()
		(b as BaseButton).disabled = none
		if none and was_focused and _browser_search:
			_browser_search.grab_focus()
	if none:
		if _browser_sort_pick:
			_browser_sort_pick.tooltip_text = \
				"No tables to sort yet — create or import one above"
		for pair in [[_browser_view_cards_btn, "Cards"],
				[_browser_view_list_btn, "List"]]:
			if pair[0]:
				(pair[0] as Button).tooltip_text = \
					"No tables yet — %s view returns with the first table (create or import one above)" % str(pair[1])
		for kind in _browser_list_head_btns:
			var head: Button = _browser_list_head_btns[kind]
			if head:
				head.tooltip_text = \
					"No tables to sort yet — create or import one above"
		return
	# Restore the wording the grey-out replaced.
	if _browser_sort_pick:
		for i in _browser_sort_pick.item_count:
			if str(_browser_sort_pick.get_item_metadata(i)) \
					== _browser_sort:
				_browser_sort_pick.tooltip_text = \
					"Order the project tables — now: %s (remembered; search combines with it)" % _browser_sort_pick.get_item_text(i)
				break
	if _browser_view_cards_btn:
		_browser_view_cards_btn.tooltip_text = \
			_browser_view_tooltip(_browser_view_mode, "cards")
	if _browser_view_list_btn:
		_browser_view_list_btn.tooltip_text = \
			_browser_view_tooltip(_browser_view_mode, "list")
	_sync_browser_list_heads(_browser_sort, _browser_list_head_btns)

## Card facts for one file, or {} when it is not a DatumTable.
## .tres files are sniffed by header first so unrelated
## resources are never loaded just to list tables.
static func _browser_table_info(_browser_recent_paths: Array, p: String) -> Dictionary:
	p = EditorText._canonical_table_path(p)
	if p.to_lower().ends_with(".tres"):
		var f := FileAccess.open(p, FileAccess.READ)
		if f == null:
			return {}
		var head := f.get_buffer(4096).get_string_from_utf8()
		if not head.contains('script_class="DatumTable"') \
				and not head.contains("datum_table.gd"):
			return {}
	var t := ResourceLoader.load(p, "",
		ResourceLoader.CACHE_MODE_IGNORE) as DatumTable
	if t == null:
		return {}
	var modified := int(FileAccess.get_modified_time(p))
	var recent_at := -1
	for i in _browser_recent_paths.size():
		if EditorText._canonical_table_path(
				str(_browser_recent_paths[i])) == p:
			recent_at = i
			break
	var shown_name := t.table_name \
		if t.table_name.strip_edges() != "" \
		else p.get_file().get_basename()
	return {
		"path": p,
		"name": shown_name,
		# Search haystack built once at scan: filtering
		# re-lowercased name+path for every card on
		# every keystroke.
		"hay": (shown_name + " " + p).to_lower(),
		"rows": t.rows.size(),
		"cols": t.columns.size(),
		"recent": recent_at >= 0,
		"recent_at": recent_at if recent_at >= 0 else 999,
		"modified": modified,
	}

## Arrow-key walk over the visible rows: Left/Right/Up/Down
## step one row, PageUp/PageDown step ten, Home/End jump to
## the first / last shown table. Hidden (filtered out) rows
## are skipped; the walk stops at the ends instead of
## wrapping somewhere surprising.
## Focus a row and keep it on screen (follow_focus covers
## Tab; explicit ensure covers arrow jumps the same frame,
## before layout settles).
static func _browser_focus_card(_browser_scroll: ScrollContainer,
		card: Control) -> void:
	card.grab_focus()
	if _browser_scroll:
		_browser_scroll.ensure_control_visible(card)

static func _browser_move_focus(_browser_scroll: ScrollContainer,
		_browser_cards: Array, card: Control, delta: int) -> void:
	var visible_cards: Array = []
	for entry in _browser_cards:
		if (entry.card as Control).visible:
			visible_cards.append(entry.card)
	var at := visible_cards.find(card)
	if at < 0:
		return
	# Clamp both ways: a step past either end (PageDown near
	# the bottom, PageUp near the top) lands on the last /
	# first row instead of staying put.
	var to := clampi(at + delta, 0, visible_cards.size() - 1)
	if to != at:
		_browser_focus_card(_browser_scroll, visible_cards[to])

## Full card/row tooltip: the visible name/path ellipsize
## on long names, so the tooltip carries name, path and
## size untruncated, plus the keys that act on it.
static func _browser_item_tip(dirty: bool, info: Dictionary,
		is_current: bool) -> String:
	var meta := "%d %s × %d %s" % [int(info.rows),
		"row" if int(info.rows) == 1 else "rows",
		int(info.cols),
		"column" if int(info.cols) == 1 else "columns"]
	if bool(info.recent) and not is_current:
		meta += " · Recent"
	if is_current:
		meta += " · Open now"
		if dirty:
			meta += " · Unsaved changes"
	if str(info.get("modified_text", "")) != "":
		meta += " · Modified " + str(info.modified_text)
	return "%s\n%s\n%s\n%s — Enter opens, arrows move, PageUp/PageDown page, Home/End jump, right-click for Reveal / Copy path / Delete" % [
		str(info.name), str(info.path), meta,
		"Back to the open table" if is_current else "Open"]
