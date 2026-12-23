@tool
extends RefCounted
const EditorTheme := preload("datum_editor_theme.gd")
## Grid cell chrome: the id header cell, per-column
## minimum widths, the shared cell styleboxes and the
## look-kind priority (invalid > conditional > outlier >
## selected > focused > hover > zebra), row hover tint,
## in-place row/cell restyling after edits, compact-density
## cell heights, the empty-state guidance holder, the
## sheet-extension column and the panel wrapper every
## grid cell rides in. Static — the editor state these
## read (table, selection, focus/hover row, stylebox
## cache, panel maps, column widths, density) and the
## editor helpers they call back into ride on the host
## passed by datum_editor.gd's same-name wrappers. Colours
## come from the editor's live theme palette only.

static func _header(ed, t: String) -> void:
	var l := Label.new(); l.text = t
	l.add_theme_font_size_override("font_size", ed._ui_font_size())
	l.add_theme_color_override("font_color", ed._pal().id_text)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.tooltip_text = "Row id — the key code looks rows up by. Click a row's id to rename it."
	ed.grid.add_child(_wrap(ed, l, 0, false, "", "", 132))

## Explicit minimum widths keep GridContainer layout from
## re-measuring every nested cell control on attach
## (measured ~2x faster refresh) and give numeric/bool
## columns a sensible narrow start. Array columns hold a
## one-line summary, not the element editor.
static func _col_min_width(ed, c: Dictionary) -> float:
	var base_w := 142.0
	match str(c.get("type", "string")):
		"int", "float": base_w = 88.0
		"bool": base_w = 76.0  # checkbox + "false" label
		"color": base_w = 76.0
		"enum", "ref", "stringname", "random_range":
			base_w = 122.0
		"vector2", "vector3": base_w = 152.0
		"array", "struct", "curve", "gradient":
			base_w = 190.0
	# The header must fit its own name: an int column named
	# "damage" started at 88px and read "da" beside the
	# menu arrow. Measure the header text (display alias
	# when set) plus menu/grip/padding, capped so a very
	# long name still truncates instead of hogging the grid.
	var alias: String = ed.column_display_name(c)
	var head := alias if alias != "" \
		else str(c.get("name", ""))
	var font: Font = ed.get_theme_font("font", "Button")
	if font and head != "":
		var head_w: float = font.get_string_size(head,
			HORIZONTAL_ALIGNMENT_LEFT, -1.0,
			ed._ui_font_size()).x + ed._scaled(84.0)
		base_w = maxf(base_w, minf(head_w, ed._scaled(240.0)))
	return base_w

## Shared styleboxes: one StyleBoxFlat per cell meant tens of
## thousands of resources on big tables for a handful of looks.
## Solid derived fills: header band, zebra cells, editor-highlight
## selection, subtler focused row, invalid = error-color left
## edge + faint error fill. Cache cleared on every theme apply.
static func _stylebox_for(ed, kind: String) -> StyleBoxFlat:
	# Cell padding is the roomier 8/3; the
	# Compact-rows toggle still drops vertical padding.
	# The cache key carries it so a toggle never
	# serves the other density's box.
	var metrics: Dictionary = ed._style_metrics()
	var cache_key: String = kind \
		+ ("|compact" if ed.compact_rows else "")
	if not ed._styleboxes.has(cache_key):
		var pal: Dictionary = ed._pal()
		var sb := StyleBoxFlat.new()
		sb.content_margin_left = ed._scaled(
			float(metrics.cell_pad_x))
		sb.content_margin_right = ed._scaled(
			float(metrics.cell_pad_x))
		sb.content_margin_top = 0.0 if ed.compact_rows \
			else ed._scaled(float(metrics.cell_pad_y))
		sb.content_margin_bottom = 0.0 if ed.compact_rows \
			else ed._scaled(float(metrics.cell_pad_y))
		sb.set_corner_radius_all(0)
		if kind.begins_with("cond_") or "_cond_" in kind:
			# Conditional formatting: editor warning/error/accent
			# edge + faint fill, same language as invalid/outlier.
			var role := kind.split("_cond_")[1] if "_cond_" in kind \
				else kind.trim_prefix("cond_").split("_")[0]
			var role_color: Color = pal.error if role == "error" \
				else pal.accent if role == "accent" else pal.warning
			var cond_fill: Color = pal.surface.blend(Color(role_color, 0.16))
			if kind.ends_with("_selected"):
				sb.bg_color = pal.selected.lerp(cond_fill, 0.45)
			elif kind.ends_with("_focused"):
				sb.bg_color = pal.focused.lerp(cond_fill, 0.45)
			elif kind.begins_with("band_even"):
				sb.bg_color = pal.band_even.lerp(cond_fill, 0.55)
			elif kind.begins_with("band"):
				sb.bg_color = pal.band.lerp(cond_fill, 0.55)
			else:
				sb.bg_color = cond_fill
			sb.border_color = role_color
			sb.border_width_left = ed._scaled_int(3.0)
			sb.border_width_right = 1
			sb.border_width_bottom = 1
			sb.content_margin_left = ed._scaled(maxf(float(metrics.cell_pad_x) - 2.0, 2.0))
			ed._styleboxes[cache_key] = sb
			return sb
		# Every cell draws its right/bottom hairline; kinds
		# with a colored left edge keep that color on all
		# sides (one border_color per StyleBoxFlat).
		sb.border_color = pal.hairline
		sb.border_width_right = 1
		sb.border_width_bottom = 1
		match kind:
			"invalid", "invalid_selected", "invalid_focused":
				sb.bg_color = pal.invalid if kind == "invalid" \
					else pal.selected.lerp(pal.invalid, 0.45) \
					if kind == "invalid_selected" \
					else pal.focused.lerp(pal.invalid, 0.45)
				sb.border_color = pal.invalid_edge
				sb.border_width_left = ed._scaled_int(3.0)
				sb.content_margin_left = ed._scaled(maxf(float(metrics.cell_pad_x) - 2.0, 2.0))
			"outlier", "outlier_selected", "outlier_focused":
				# Warning edge + faint warning fill, same visual
				# language as invalid's red edge one severity down.
				sb.bg_color = pal.outlier if kind == "outlier" \
					else pal.selected.lerp(pal.outlier, 0.45) \
					if kind == "outlier_selected" \
					else pal.focused.lerp(pal.outlier, 0.45)
				sb.border_color = pal.outlier_edge
				sb.border_width_left = ed._scaled_int(3.0)
				sb.content_margin_left = ed._scaled(maxf(float(metrics.cell_pad_x) - 2.0, 2.0))
			"band_outlier", "band_even_outlier":
				sb.bg_color = (pal.band if kind == "band_outlier" \
					else pal.band_even).lerp(pal.outlier, 0.55)
				sb.border_color = pal.outlier_edge
				sb.border_width_left = ed._scaled_int(3.0)
			"header":
				sb.bg_color = pal.header
				sb.border_color = pal.border
				sb.border_width_bottom = 1
				sb.content_margin_top = ed._scaled(
					float(metrics.header_pad_y))
				sb.content_margin_bottom = ed._scaled(
					float(metrics.header_pad_y))
			"ed.selected": sb.bg_color = pal.selected
			"focused": sb.bg_color = pal.focused
			"hover": sb.bg_color = pal.hover
			"even": sb.bg_color = pal.cell_even
			"band": sb.bg_color = pal.band
			"band_even": sb.bg_color = pal.band_even
			"band_invalid":
				sb.bg_color = pal.band.lerp(pal.invalid, 0.55)
				sb.border_color = pal.invalid_edge
				sb.border_width_left = ed._scaled_int(3.0)
			"band_even_invalid":
				sb.bg_color = pal.band_even.lerp(pal.invalid, 0.55)
				sb.border_color = pal.invalid_edge
				sb.border_width_left = ed._scaled_int(3.0)
			_: sb.bg_color = pal.cell
		ed._styleboxes[cache_key] = sb
	return ed._styleboxes[cache_key]

## Cell look priority: invalid edge always shows; selection tint
## beats focused-row tint beats zebra.
static func _cell_kind(ed, invalid: bool, rid_known: bool, rid: String,
		base: String, outlier: bool = false,
		cond_role: String = "") -> String:
	# Invalid (a broken rule) always beats outlier (a suspicious
	# value): the red edge is the one that must be fixed.
	if invalid:
		if rid_known and ed.selected.has(rid): return "invalid_selected"
		if rid_known and ed._has_focused_row and ed._focused_rid == rid:
			return "invalid_focused"
		return "invalid"
	if cond_role != "":
		if rid_known and ed.selected.has(rid):
			return "cond_" + cond_role + "_selected"
		if rid_known and ed._has_focused_row and ed._focused_rid == rid:
			return "cond_" + cond_role + "_focused"
		return "cond_" + cond_role
	if outlier:
		if rid_known and ed.selected.has(rid): return "outlier_selected"
		if rid_known and ed._has_focused_row and ed._focused_rid == rid:
			return "outlier_focused"
		return "outlier"
	if rid_known and ed.selected.has(rid): return "ed.selected"
	if rid_known and ed._has_focused_row and ed._focused_rid == rid:
		return "focused"
	# Hover is the weakest tint: it must never mask selection,
	# focus, or an invalid/outlier/conditional edge above.
	if rid_known and ed._has_hover_row and ed._hover_rid == rid:
		return "hover"
	return base

## Mouse hover over a grid row tints the whole row in place
## (spreadsheet row tracking; the focused cell alone was hard
## to follow across a wide sheet). Entered-only wiring plus a
## clear when the pointer leaves the grid scroll: exited on
## every cell flickered when crossing cells of the same row.
static func _set_hover_row(ed, rid: String, has: bool = true) -> void:
	if has == ed._has_hover_row and (not has or rid == ed._hover_rid):
		return
	var old_rid: String = ed._hover_rid
	var had: bool = ed._has_hover_row
	ed._hover_rid = rid if has else ""
	ed._has_hover_row = has
	if had and (not has or old_rid != rid):
		_refresh_row_style(ed, old_rid)
	if has:
		_refresh_row_style(ed, rid)

static func _wire_hover(ed, ctrl: Control, rid: String) -> void:
	ctrl.mouse_entered.connect(func(): _set_hover_row(ed, rid))
	for child in ctrl.get_children():
		if child is Control:
			_wire_hover(ed, child, rid)

## A row's panels share one look: invalid cell > selected > focused
## row > zebra. Recomputed in place so selection/focus changes do
## not need a grid rebuild (which would drop keyboard focus).
static func _refresh_row_style(ed, rid: String) -> void:
	for panel in ed._row_panels.get(rid, []):
		if not is_instance_valid(panel): continue
		var kind := _cell_kind(ed, bool(panel.get_meta("datum_invalid", false)),
			true, rid, str(panel.get_meta("datum_base", "odd")),
			bool(panel.get_meta("datum_outlier", false)),
			str(panel.get_meta("datum_cond", "")))
		panel.set_meta("datum_kind", kind)
		# Hover/selection restyle must not strip the frozen
		# id panel's right edge while scrolled sideways.
		panel.add_theme_stylebox_override("panel",
			ed._frozen_stylebox(kind) if ed._frozen_edge_on
				and bool(panel.get_meta("datum_id", false))
			else _stylebox_for(ed, kind))

## Successful cell edits skip the full refresh (it would destroy the
## control being edited), which left a fixed cell tinted red until
## some unrelated rebuild. Re-check just that cell — and, for a
## unique_rows column, its duplicate counterparts: fixing one of
## a pair must untint the other row too, and an external edit
## creating a pair must tint it, neither with a rebuild (focus
## would drop). Counterparts come from the pre-edit map as well
## as the new one: a fixed duplicate is exactly the row that
## left the map.
static func _refresh_cell_style(ed, rid: String, cn: String) -> void:
	if not ed.table: return
	var targets := {rid: true}
	for other in (ed._dup_cache.get(cn, {}) as Dictionary).keys():
		targets[str(other)] = true
	var dup: Dictionary = ed._duplicate_cells()
	for other in (dup.get(cn, {}) as Dictionary).keys():
		targets[str(other)] = true
	for target in targets:
		_apply_cell_style(ed, str(target), cn, dup)

static func _apply_cell_style(ed, rid: String, cn: String, dup: Dictionary) -> void:
	var panel: PanelContainer = ed._cell_panels.get(rid + "\n" + cn)
	if not panel or not is_instance_valid(panel): return
	var c: Dictionary = ed.table.get_column(cn)
	if c.is_empty() or not ed.table.has_row(rid): return
	# _cell_view (via _raw_cell), not get_row(): a missing cell
	# reads as the column default, but get_row skips ""-named
	# defaults — an empty-name column's valid default cell
	# tinted red here while the grid build showed it clean.
	var v = ed.table._raw_cell(rid, c)
	var res := DatumTable.coerce(v, c)
	var issue: String = str(res.error) if not res.ok else DatumTable.cell_issue(c, res.value)
	var dup_tip := str((dup.get(cn, {}) as Dictionary).get(rid, ""))
	var outlier_tip := str((ed._outlier_cells().get(cn, {}) as Dictionary).get(rid, ""))
	var cond: Dictionary = ed._cond_for(cn, v)
	var cond_role := str(cond.get("role", "")) if not cond.is_empty() else ""
	var cond_tip: String = "Conditional formatting: " + ed._cond_rule_text(cond) \
		if not cond.is_empty() else ""
	panel.set_meta("datum_invalid", issue != "" or dup_tip != "")
	panel.set_meta("datum_outlier", outlier_tip != "")
	panel.set_meta("datum_cond", cond_role)
	panel.tooltip_text = ed._cell_tip(issue, dup_tip, outlier_tip, cond_tip,
		ed._long_value_tip(c, v))
	_refresh_row_style(ed, rid)
	if ed._row_editor_has and ed._row_editor_rid == rid \
			and ed._row_editor_panels.has(cn):
		var band: PanelContainer = ed._row_editor_panels[cn]
		if is_instance_valid(band):
			var base := str(band.get_meta("datum_base", "band"))
			band.add_theme_stylebox_override("panel", _stylebox_for(ed, 
				base + "_invalid" if issue != "" or dup_tip != ""
				else base + "_cond_" + cond_role if cond_role != ""
				else base + "_outlier" if outlier_tip != "" else base))
			band.tooltip_text = ed._cell_tip(issue, dup_tip, outlier_tip, cond_tip,
				ed._long_value_tip(c, v))

## Dense rows (the Compact-rows
## toggle): cell editors carry a 26px minimum height
## (comfortable rows); cap those minimums so the 25px band is
## real, not just the panel asking. Taller custom editors
## (curve/gradient strips) keep their height.
static func _compact_cell_heights(ed, ctrl: Control) -> void:
	if ctrl.custom_minimum_size.y > ed._scaled(21.0) \
			and ctrl.custom_minimum_size.y \
				<= ed._scaled(28.0):
		ctrl.custom_minimum_size.y = ed._scaled(21.0)
	# Theme minimums (LineEdit/MenuButton ~24-26px at the
	# editor font) ignore a smaller custom minimum; two
	# points off the cell font is what really lowers them.
	if ctrl is Label or ctrl is Button or ctrl is LineEdit:
		var fs := ctrl.get_theme_font_size("font_size",
			ctrl.get_class())
		if fs > 10:
			ctrl.add_theme_font_size_override("font_size", fs - 2)
	# The derived theme's cell/button boxes carry vertical
	# padding that alone holds rows at ~28px; trim a copy of
	# each state box (colors untouched, still theme-live).
	if ctrl is Button or ctrl is LineEdit:
		for state in ["normal", "hover", "pressed", "focus",
				"disabled", "hover_pressed", "read_only"]:
			if ctrl.has_theme_stylebox(state, ctrl.get_class()):
				var sb := ctrl.get_theme_stylebox(state,
					ctrl.get_class()).duplicate() as StyleBox
				if sb:
					# The trim runs before the cell joins
					# the tree, so the lookup can land on
					# the editor's native inset field box
					# and every dense cell grew a bordered
					# box the flat grid never had. Resting
					# states stay transparent;
					# focus/hover keep their tint.
					if state in ["normal", "read_only"] \
							and sb is StyleBoxFlat:
						(sb as StyleBoxFlat).bg_color = \
							Color(0, 0, 0, 0)
						(sb as StyleBoxFlat).set_border_width_all(0)
					sb.content_margin_top = minf(
						sb.content_margin_top, ed._scaled(1.0))
					sb.content_margin_bottom = minf(
						sb.content_margin_bottom, ed._scaled(1.0))
					ctrl.add_theme_stylebox_override(state, sb)
	for child in ctrl.get_children():
		if child is Control:
			_compact_cell_heights(ed, child)

## Empty-state guidance sits in grid column 0, but its
## content (label + CTA button) must not floor that
## column's width: on an empty table it would make the id
## column refuse to shrink and resize would read as broken.
## The box rides in a zero-minimum-width clipped holder
## (height still drives the row), so column widths stay the
## headers'/cells' business alone.
static func _guidance_panel(ed, box: Control, row_index: int) -> PanelContainer:
	# The guidance lives in the grid's first cell but reads
	# across the empty sheet beside it: clipping holder/panel
	# to the id column cut "No rows match the current view…"
	# off mid-word at docked width. Nothing else occupies
	# that grid row, so the box may overhang it.
	var holder := Control.new()
	holder.clip_contents = false
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := box.get_combined_minimum_size()
	holder.custom_minimum_size = Vector2(0, m.y)
	box.position = Vector2.ZERO
	box.size = Vector2(maxf(m.x, ed._scaled(380.0)), m.y)
	holder.add_child(box)
	var panel := _wrap(ed, holder, row_index, false)
	panel.clip_contents = false
	return panel

## Sheet extension: one empty expanding column after the
## ops column. When saved/frozen widths sum narrower than
## the pane (the state after shrinking a column), the
## leftover would otherwise be a dead dark block right of
## Page, cut off from the sheet. Excel-style instead:
## bands + hairlines continue to the pane edge, data widths
## untouched, last column never giant. Ratio is near-zero
## so auto columns keep their shares; only truly leftover
## width lands here, and it collapses to 0 (horizontal
## scroll) when columns overflow.
static func _sheet_extension(ed, row_index: int) -> PanelContainer:
	var blank := Control.new()
	blank.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := _wrap(ed, blank, row_index, false)
	panel.set_meta("datum_sheet_ext", true)
	# Empty sheet right of the data acts like the filler
	# below it: click clears focus, double-click adds a
	# row (header band only clears — it is not a row).
	# It was mouse-ignore, so the widest empty area on a
	# narrow table was the one dead spot on the sheet.
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.gui_input.connect(func(event):
		ed._on_empty_sheet_input(event, panel, row_index > 0))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = 0.01
	panel.custom_minimum_size.x = 0.0
	EditorTheme._cap_width(panel, -1.0)
	return panel

static func _wrap(ed, ctrl: Control, row_index: int, invalid: bool, issue: String = "", col_name: String = "", min_w: float = 0, rid: String = "", tooltip_override: String = "", rid_known: bool = false, fixed_w: bool = false, outlier: bool = false, cond_role: String = "") -> PanelContainer:
	var panel := PanelContainer.new()
	var base := "header" if row_index == 0 else "even" if row_index % 2 == 0 else "odd"
	panel.set_meta("datum_base", base)
	panel.set_meta("datum_invalid", invalid)
	panel.set_meta("datum_outlier", outlier)
	panel.set_meta("datum_cond", cond_role)
	# Current look kind, kept in step by _refresh_row_style:
	# _apply_frozen_id needs it to swap the id panels between
	# the plain and frozen-edge boxes without a rebuild.
	panel.set_meta("datum_kind", _cell_kind(ed, invalid, rid_known,
		rid, base, outlier, cond_role))
	# The empty-id row is a real row: "" alone cannot tell it from
	# header/guidance panels, so rid_known carries that — it would otherwise
	# lose its selected/focused tint on every rebuild and regain it on the
	# next in-place row-style refresh.
	var kind := _cell_kind(ed, invalid, rid_known, rid, base, outlier, cond_role)
	if tooltip_override != "":
		# Caller composed the full text (cell issue and/or a
		# unique_rows duplicate); the prefix below would garble it.
		panel.tooltip_text = tooltip_override
	elif invalid:
		panel.tooltip_text = "Invalid value: " + issue if issue != "" else "Invalid value — run Validate for details"
	var panel_sb := _stylebox_for(ed, kind)
	if row_index == 0 and col_name != "":
		panel.set_meta("datum_col_header", true)
		# Column header: no right content margin, so the
		# resize grip's right edge lands exactly on the
		# column boundary hairline (one drag area).
		panel_sb = panel_sb.duplicate() as StyleBoxFlat
		panel_sb.content_margin_right = 0.0
	panel.add_theme_stylebox_override("panel", panel_sb)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Uniform rows (~30px; header taller for name+type):
	# the panel spans the full row band and its control centers.
	ctrl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Row/header heights are 32/41; the
	# Compact-rows toggle caps them at 25/34.
	var metrics: Dictionary = ed._style_metrics()
	var row_h := float(metrics.row_h)
	var header_h := float(metrics.header_h)
	if ed.compact_rows:
		row_h = minf(row_h, 25.0)
		header_h = minf(header_h, 28.0)
	panel.custom_minimum_size.y = ed._scaled(header_h) \
		if row_index == 0 else ed._scaled(row_h)
	if row_index > 0 and ed.compact_rows:
		_compact_cell_heights(ed, ctrl)
	if fixed_w and min_w > 0:
		# Chrome column (row select/menu): exactly its minimum, never a
		# share of the leftover — it would otherwise expand like a data
		# column and strand its checkbox+menu centered in 200px+ of empty
		# band while data columns squeezed.
		panel.custom_minimum_size.x = min_w
		EditorTheme._cap_width(panel, min_w)
		panel.size_flags_horizontal = Control.SIZE_FILL
	elif col_name != "" and ed._col_widths.has(col_name):
		panel.custom_minimum_size.x = float(ed._col_widths[col_name])
		EditorTheme._cap_width(panel, float(ed._col_widths[col_name]))
		panel.size_flags_horizontal = Control.SIZE_FILL
	else:
		# Columns share leftover width in proportion to their
		# minimums, so the grid fills the screen like a sheet
		# instead of stopping mid-window.
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.size_flags_stretch_ratio = maxf(min_w, 60.0) / 100.0
		if min_w > 0:
			panel.custom_minimum_size.x = min_w
	panel.add_child(ctrl)
	return panel
