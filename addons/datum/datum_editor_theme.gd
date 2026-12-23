@tool
extends RefCounted
## Theme/palette/style helpers: editor-UI readiness and
## display scale, the source editor theme and its
## colors/styleboxes, the derived palette, flat styleboxes,
## button geometry, installing the derived theme on the
## editor screen, and reapplying per-control overrides to
## the registered themed controls. Static — the editor
## state a helper reads (palette cache, source-theme
## override, themed-control registry) is passed explicitly
## by datum_editor.gd's same-name wrappers; _pal() returns
## the palette for the wrapper to cache, _apply_theme()
## returns [palette, signature] for the wrapper to store,
## and _reapply_themed_controls() returns the still-alive
## registry entries. Native editor theme only: every color
## is read live from the editor theme or composited from
## its colors, so dark, light and custom themes all match.

# Positive editor-UI readiness is cached for the process; a
# negative answer is re-probed (see _editor_ui_ready).
static var _editor_ui_ready_cached: bool = false

## True only when the editor UI is actually up and
## EditorInterface's UI getters are safe (measured: under
## `godot --headless --editor -s <MainLoop script>`
## is_editor_hint() is true but no EditorNode
## exists and get_editor_theme() segfaults). A positive answer is
## cached; a negative one is re-probed, so UI built pre-ready
## picks up the real theme via NOTIFICATION_THEME_CHANGED once it
## enters the editor tree.
static func _editor_ui_ready() -> bool:
	if _editor_ui_ready_cached:
		return true
	if not Engine.is_editor_hint():
		return false
	if not (Engine.get_main_loop() is SceneTree):
		return false
	if EditorInterface.get_editor_settings() == null:
		return false
	_editor_ui_ready_cached = true
	return true

## Editor display scale: Godot multiplies all its chrome by this,
## so our fixed geometry (row heights, button heights, font-size
## overrides) must too. 1.0 outside the editor.
static func _editor_scale() -> float:
	if not _editor_ui_ready():
		return 1.0
	var v := EditorInterface.get_editor_scale()
	if not is_finite(v) or v <= 0.0:
		return 1.0
	return clampf(v, 0.5, 4.0)

static func _scaled(value: float) -> float:
	return value * _editor_scale()

static func _scaled_int(value: float) -> int:
	return maxi(1, int(round(value * _editor_scale())))

## Control.custom_maximum_size arrived in Godot 4.7; on 4.6
## reading it is a script error that aborts the editor build.
## Route every width cap through here: set() is a silent
## no-op where the property does not exist, and the cap is a
## layout preference, never load-bearing.
static func _cap_width(c: Control, w: float) -> void:
	var cur: Variant = c.get("custom_maximum_size")
	var y := (cur as Vector2).y if cur is Vector2 else -1.0
	if not (cur is Vector2) or not is_equal_approx((cur as Vector2).x, w):
		c.set("custom_maximum_size", Vector2(w, y))

static func _cap_width_of(c: Control) -> float:
	var cur: Variant = c.get("custom_maximum_size")
	return (cur as Vector2).x if cur is Vector2 else -1.0

## Same guard for a height cap: a collapsing dialog
## section tweens its cap so the window grows/shrinks
## gradually instead of snapping; where the property
## does not exist the section simply snaps as before.
static func _cap_height(c: Control, h: float) -> void:
	var cur: Variant = c.get("custom_maximum_size")
	var x := (cur as Vector2).x if cur is Vector2 else -1.0
	c.set("custom_maximum_size", Vector2(x, h))

## Height an ItemList needs for [count] rows, measured in
## the list's own theme font (the old count * 26 estimate
## ignored both the editor font size and display scale, so
## rows clipped at large fonts and floated at small ones).
## Floor/cap are unscaled design pixels, scaled here.
static func _list_height(list: ItemList, count: int,
		floor_px: float, cap_px: float) -> float:
	var font := list.get_theme_font("font", "ItemList")
	var font_size := list.get_theme_font_size(
		"font_size", "ItemList")
	var row_h := font.get_height(font_size) + float(
		list.get_theme_constant("v_separation", "ItemList"))
	return clampf(float(maxi(count, 1)) * row_h
		+ _scaled(8.0), _scaled(floor_px), _scaled(cap_px))

## Height a scroll box needs for the rows stacked in [box],
## measured from the rows themselves (their combined
## minimums already carry the live font and scale), capped
## so a long list scrolls instead of opening a tall window.
## A fixed height left dead space under two rows and the
## same box at every editor scale.
static func _rows_height(box: Container,
		cap_px: float) -> float:
	var total := 0.0
	var shown := 0
	for child in box.get_children():
		var ctrl := child as Control
		if ctrl == null or not ctrl.visible:
			continue
		total += ctrl.get_combined_minimum_size().y
		shown += 1
	if shown > 1:
		total += float(box.get_theme_constant("separation")) \
			* float(shown - 1)
	return clampf(total + _scaled(4.0), _scaled(36.0),
		_scaled(cap_px))

## The theme every color is derived from: an injected test theme,
## else the live editor theme, else Godot's default theme
## (standalone rendering — still no baked palette).
static func _source_theme(_theme_source_override: Theme) -> Theme:
	if _theme_source_override != null:
		return _theme_source_override
	if _editor_ui_ready():
		return EditorInterface.get_editor_theme()
	return ThemeDB.get_default_theme()

static func _src_has_color(_theme_source_override: Theme,
		color_name: String, type_name: String) -> bool:
	var src := _source_theme(_theme_source_override)
	return src != null and src.has_color(color_name, type_name)

## First present [name, type] color from the source theme, else
## transparent (callers composite/fall back from there).
static func _src_color(_theme_source_override: Theme,
		pairs: Array) -> Color:
	var src := _source_theme(_theme_source_override)
	if src != null:
		for pair in pairs:
			if src.has_color(pair[0], pair[1]):
				return src.get_color(pair[0], pair[1])
	return Color(0, 0, 0, 0)

## Background of a source-theme stylebox (Button/hover,
## Tree/selected…), or transparent when absent/not flat.
static func _src_stylebox_bg(_theme_source_override: Theme,
		item: String, type_name: String) -> Color:
	var src := _source_theme(_theme_source_override)
	if src != null and src.has_stylebox(item, type_name):
		var sb := src.get_stylebox(item, type_name)
		if sb is StyleBoxFlat:
			return (sb as StyleBoxFlat).bg_color
	return Color(0, 0, 0, 0)

## A source-theme stylebox duplicated (never mutate the editor's),
## with optional slimmed content margins; null when absent.
static func _src_stylebox(_theme_source_override: Theme,
		item: String, type_name: String,
		margins: Vector4 = Vector4(-1, -1, -1, -1)) -> StyleBox:
	var src := _source_theme(_theme_source_override)
	if src == null or not src.has_stylebox(item, type_name):
		return null
	var sb := src.get_stylebox(item, type_name).duplicate() as StyleBox
	if margins.x >= 0.0:
		sb.content_margin_left = margins.x
		sb.content_margin_top = margins.y
		sb.content_margin_right = margins.z
		sb.content_margin_bottom = margins.w
	return sb

## Semantic color (error/warning/success): the editor theme's own
## when present; the default theme has none, so rotate the accent
## to that hue at the theme's saturation/value instead of baking
## a literal red/green/orange.
static func _semantic_color(_theme_source_override: Theme,
		editor_name: String, hue: float,
		accent: Color) -> Color:
	if _src_has_color(_theme_source_override, editor_name, "Editor"):
		return _src_color(_theme_source_override, [[editor_name, "Editor"]])
	return Color.from_hsv(hue, maxf(accent.s, 0.65),
		maxf(accent.v, 0.8))

static func _warn_color(pal: Dictionary) -> Color:
	return pal.error

## The editor's warning_color is tuned for small status
## icons: as dialog message text it read washed-out tan,
## barely a warning beside the saturated success/error
## notices. Keep its hue (still the theme's own warning),
## restore saturation, and hold value on the readable side
## of the surface it sits on — bright on dark themes,
## deepened on light ones. Nothing is baked: hue, surface
## and the starting color all come from the live theme.
static func _readable_warning(warning: Color,
		surface: Color) -> Color:
	var sat := clampf(maxf(warning.s * 1.7, 0.62), 0.0, 0.92)
	var val := warning.v
	if surface.get_luminance() < 0.5:
		val = clampf(maxf(val, 0.88), 0.0, 1.0)
	else:
		val = clampf(minf(val, 0.52), 0.0, 1.0)
	return Color.from_hsv(warning.h, sat, val, warning.a)

## WCAG contrast ratio (linearised luminance; the raw
## get_luminance understates dark pairs).
static func _contrast(a: Color, b: Color) -> float:
	var la := a.srgb_to_linear().get_luminance()
	var lb := b.srgb_to_linear().get_luminance()
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)

## Step [color]'s value away from [bg] (brighten on a
## dark family, deepen on a light one) until it reads at
## [target] contrast on that background. Hue and
## saturation stay the colour's own; a colour already
## readable returns untouched.
static func _ensure_contrast(color: Color, bg: Color,
		target: float, dark: bool) -> Color:
	var out := color
	for i in 96:
		if _contrast(out, bg) >= target:
			break
		var v := clampf(out.v + (0.02 if dark else -0.02),
			0.0, 1.0)
		if is_equal_approx(v, out.v):
			# Value is spent (a saturated red at full
			# value still reads under 4.5 on a dark
			# surface): ease saturation toward the
			# text side, hue untouched.
			var sat := clampf(out.s
				+ (-0.04 if dark else 0.04), 0.0, 1.0)
			if is_equal_approx(sat, out.s):
				break
			out = Color.from_hsv(out.h, sat, out.v, out.a)
		else:
			out = Color.from_hsv(out.h, out.s, v, out.a)
	return out

## Ink for text on an accent fill: whichever of white /
## near-black actually contrasts more. A raw luminance
## threshold put white on a mid-green accent (contrast
## ~2.6) where near-black reads far better.
static func _on_accent(accent: Color) -> Color:
	var dark := Color(0.08, 0.08, 0.08)
	return Color.WHITE if _contrast(Color.WHITE, accent) \
		>= _contrast(dark, accent) else dark

## Alpha text (muted / disabled) that keeps a contrast
## floor on the touched surface: starts from the
## palette's own alpha and only raises it as needed,
## capped so disabled stays quieter than muted.
static func _alpha_text(text: Color, surface: Color,
		start_alpha: float, target: float,
		cap: float) -> Color:
	var alpha := start_alpha
	for i in 32:
		var c := Color(text, alpha)
		if _contrast(surface.blend(c), surface) >= target \
				or alpha >= cap:
			return c
		alpha = minf(alpha + 0.04, cap)
	return Color(text, alpha)

## The one interface geometry, in design pixels. Project
## Tables keeps its numbers exactly (toolbar, row list, no
## shadow); the open-table page takes the roomier grid
## numbers (taller rows and column headers, wider cell and
## field padding). Corner radius is the editor's own and
## spacing factors stay at the same density, so the screen
## reads as Godot chrome in dark and light alike. Every
## number is a design pixel, scaled at the use site by the
## editor display scale like the rest of the chrome.
static func _style_metrics() -> Dictionary:
	return {
		"radius_delta": 0, "card_radius": 8,
		"list_radius": 0,
		"row_h": 28.0, "header_h": 30.0,
		"cell_pad_x": 8.0, "cell_pad_y": 3.0,
		"header_pad_y": 4.0,
		"btn_h": 28.0, "cta_h": 32.0,
		"rail_btn_h": 34.0, "rail_primary_h": 36.0,
		"card_min_w": 248.0, "card_min_h": 96.0,
		"card_fit_w": 216.0, "card_meta_font": 12,
		"card_pad_x": 14.0, "card_pad_y": 10.0,
		"card_sep": 4.0,
		"list_row_h": 52.0,
		"list_pad_x": 12.0, "list_pad_y": 8.0,
		"rail_w": 240.0,
		"pad_factor": 1.0, "sep_factor": 1.0,
		"shadow_size": 0, "shadow_offset_y": 0,
		"field_pad_x": 8.0, "field_pad_y": 4.0,
	}

## The derived palette for the clean grid + Row Editor layout,
## in Godot's own colors. Every entry is an editor
## theme color or a composite of them over the editor base color
## (the dock surface), so the screen matches Scene/FileSystem/
## Inspector in dark, light and custom themes alike. The
## wrapper caches the result; _apply_theme() and the editor's
## theme-change notification invalidate it.
static func _pal(_pal_cache: Dictionary,
		_theme_source_override: Theme) -> Dictionary:
	if not _pal_cache.is_empty():
		return _pal_cache
	# Dock surface: Editor/base_color (TabContainer/panel bg).
	# Default-theme fallback: Panel bg made opaque.
	var base := _src_color(_theme_source_override, [["base_color", "Editor"]])
	if base.a <= 0.0:
		base = Color(_src_stylebox_bg(_theme_source_override, "panel", "Panel"), 1.0)
	var mono := _src_color(_theme_source_override, [["mono_color", "Editor"],
		["font_color", "Label"]])
	# Label first: in a light custom theme Editor/font_color can
	# stay white while Godot's own labels go dark, which washed
	# muted labels (Row Type) out on the light surface.
	var text := _src_color(_theme_source_override, [["font_color", "Label"],
		["font_color", "Editor"]])
	var faint := _src_color(_theme_source_override, [["font_disabled_color", "Editor"],
		["font_disabled_color", "Button"]])
	faint.a = maxf(faint.a, 0.5)
	var accent := _src_color(_theme_source_override, [["accent_color", "Editor"],
		["selection_color", "LineEdit"]])
	if accent.a <= 0.0:
		accent = Color(text, 1.0)
	var error := _semantic_color(_theme_source_override, "error_color", 0.0, accent)
	# Inspector subsection tone for header bands; composite when
	# the source has no such color.
	var surface2 := _src_color(_theme_source_override,
		[["prop_subsection_stylebox_color", "Editor"]])
	if surface2.a <= 0.0:
		surface2 = base.blend(Color(mono, 0.06))
	# Hairlines: the editor separator color composited on base
	# (black at low alpha in both shipped themes).
	var separator := _src_color(_theme_source_override, [["separator_color", "Editor"]])
	var border := base.blend(separator) if separator.a > 0.0 \
		else base.blend(Color(mono, 0.18))
	# Screen backdrop behind the split: the editor's own
	# background (tab-bar tone), so gaps read as editor chrome.
	var bg := _src_color(_theme_source_override, [["background", "Editor"]])
	if bg.a <= 0.0:
		bg = border
	var hover := _src_stylebox_bg(_theme_source_override, "button_hover", "Tree")
	if hover.a <= 0.0:
		hover = _src_stylebox_bg(_theme_source_override, "hover", "Button")
	if hover.a <= 0.0:
		hover = base.blend(Color(mono, 0.08))
	var pressed := _src_stylebox_bg(_theme_source_override, "button_pressed", "Tree")
	if pressed.a <= 0.0:
		pressed = _src_stylebox_bg(_theme_source_override, "pressed", "Button")
	if pressed.a <= 0.0:
		pressed = base.blend(Color(accent, 0.3))
	# Selection/focus: the editor accent family itself,
	# like Godot's own Tree/List selection and the dialog
	# primary — no warm/leather hue at all. A soft accent
	# wash over base keeps text readable in dark and
	# light, and follows accent/base changes live. The
	# focused row sits one step closer to the accent
	# than a merely selected row, so focus reads first.
	var selected := base.blend(Color(accent, 0.20))
	var cell_even := base.blend(Color(mono, 0.025))
	var input_focus := _src_stylebox_bg(_theme_source_override, "focus", "LineEdit")
	if input_focus.a <= 0.0:
		input_focus = base
	# Dialog surface: the addon's own surface identity,
	# barely a step toward mono so a borderless dialog
	# separates from the page without changing colour
	# family. The edge is that same surface stepped away
	# from itself (lighter on dark themes, darker on
	# light): the plain band hairline vanished against
	# the grid and the dialog read as flat page. Still
	# 1px, still the same family — just visible.
	# A step darker than the page, never lighter:
	# base_color stepped toward the editor background
	# (the tab-bar tone behind the docks). The step is
	# small — a bigger step read too dark against the
	# grid; the 2px edge carries the
	# separation, the surface only has to differ.
	var dialog_c := base.lerp(bg, 0.12) \
		if bg.a > 0.0 \
			and bg.get_luminance() < base.get_luminance() \
		else base.darkened(0.02)
	var dialog_border := dialog_c.lightened(0.42) \
		if dialog_c.get_luminance() < 0.5 \
		else dialog_c.darkened(0.42)
	# Sidebar tone: the selected scene tab itself (the
	# Chrome-like tab at the top of the editor), read live
	# from the editor theme's TabBar stylebox — not the
	# darker strip behind the tabs. Fallbacks keep custom /
	# default themes readable: TabContainer's selected tab,
	# then the dock surface the tab merges into.
	var warning := _readable_warning(
		_semantic_color(_theme_source_override,
			"warning_color", 0.08, accent), dialog_c)
	var tab_c := _src_stylebox_bg(_theme_source_override,
		"tab_selected", "TabBar")
	if tab_c.a <= 0.0:
		tab_c = _src_stylebox_bg(_theme_source_override,
			"tab_selected", "TabContainer")
	if tab_c.a <= 0.0:
		tab_c = base
	var pal := {
		# Browser sidebar/page: sidebar = selected-tab tone
		# above; card area unchanged — dock surface stepped
		# toward the editor background, darker like Godot
		# inner pages. Live theme only.
		"chrome": Color(tab_c, 1.0),
		"page": base.blend(Color(bg, 0.55)),
		"dialog": dialog_c,
		"shadow": Color(0, 0, 0, 0.38) \
			if base.get_luminance() < 0.5 \
			else Color(0, 0, 0, 0.20),
		"dialog_border": dialog_border,
		"bg": bg,
		"surface": base,
		"surface2": surface2,
		"header": base.blend(Color(mono, 0.10)),
		"cell": base,
		"cell_even": cell_even,
		"band": base,
		"band_even": cell_even,
		"hover": base.lerp(hover, 0.55),
		"pressed": pressed,
		"border": border,
		"hairline": border,
		"text": text,
		"muted": Color(text, minf(text.a, 0.65)),
		"faint": faint,
		# Ids are plain editable text, not links: the accent
		# tint read as a clickable blue label, so the id
		# header/cells/Row Editor field use the text colour.
		"id_text": text,
		"accent": accent,
		"selected": selected,
		"focused": base.blend(Color(accent, 0.30)),
		"invalid": base.blend(Color(error, 0.16)),
		"invalid_edge": error,
		"outlier": base.blend(Color(warning, 0.16)),
		"outlier_edge": warning,
		"error": error,
		"warning": warning,
		"success": _semantic_color(_theme_source_override, "success_color", 0.36, accent),
		"input": Color(0, 0, 0, 0),
		"input_focus": input_focus,
	}
	return pal

## Dense-editor font size: one step under the source theme's
## default (editor 14 -> 13, keeping the toolbar on one row).
## The default theme's 16 is game-sized, so step further there.
static func _ui_font_size(_theme_source_override: Theme) -> int:
	var src := _source_theme(_theme_source_override)
	var dfs := src.default_font_size if src != null else 0
	if dfs <= 0:
		dfs = 14
	return maxi(11, dfs - (1 if _src_has_color(_theme_source_override, "base_color",
		"Editor") else 3))

## Design-pixel margins scaled by the editor display
## scale (stored surface/rail/page margins are design
## pixels; applying them raw shrank every band's padding
## relative to Godot's chrome at larger scales).
static func _scaled_margins(margins: Vector4) -> Vector4:
	return Vector4(_scaled(margins.x), _scaled(margins.y),
		_scaled(margins.z), _scaled(margins.w))


static func _flat(bg: Color, border: Color = Color(0, 0, 0, 0),
		bw: int = 0, radius: int = 2,
		margins: Vector4 = Vector4(-1, -1, -1, -1)) -> StyleBoxFlat:
	if margins.x < 0.0:
		margins = _scaled_margins(Vector4(8, 4, 8, 4))
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margins.x
	sb.content_margin_top = margins.y
	sb.content_margin_right = margins.z
	sb.content_margin_bottom = margins.w
	return sb

## A writable copy of the source theme. EditorTheme.duplicate()
## returns null, so dialogs silently kept the native theme and
## the elevated panel (radius/shadow/surface step) never drew —
## the New Table dialog read as transparent page. Copy every
## theme item into a fresh Theme instead; the caller swaps only
## the dialog panel boxes on the copy.
static func _copy_theme(src: Theme) -> Theme:
	if src == null:
		return null
	var th := Theme.new()
	th.default_base_scale = src.default_base_scale
	if src.default_font != null:
		th.default_font = src.default_font
	if src.default_font_size > 0:
		th.default_font_size = src.default_font_size
	for type in src.get_type_list():
		for item in src.get_color_list(type):
			th.set_color(item, type, src.get_color(item, type))
		for item in src.get_constant_list(type):
			th.set_constant(item, type, src.get_constant(item, type))
		for item in src.get_font_list(type):
			th.set_font(item, type, src.get_font(item, type))
		for item in src.get_font_size_list(type):
			th.set_font_size(item, type, src.get_font_size(item, type))
		for item in src.get_icon_list(type):
			th.set_icon(item, type, src.get_icon(item, type))
		for item in src.get_stylebox_list(type):
			th.set_stylebox(item, type, src.get_stylebox(item, type))
	return th

## Dark inset field box (Unreal Details style): a field sunk
## into the cell — bg darker than the cell surface, quiet grey
## border. Never the blue accent outline the native LineEdit
## focus box draws on hover/focus. The step down is capped:
## darkened(0.32) is a slight step on a dark surface but a
## mid-grey slab on a light one (search / Row Editor fields
## read as disabled blocks with muddy placeholder text), so
## the bg is pulled back toward the cell until the luminance
## step is the same slight sink in either family.
static func _inset_field(pal: Dictionary, focused: bool,
		radius: int, margins: Vector4) -> StyleBoxFlat:
	var bg: Color = pal.input_focus
	if bg.a <= 0.0 or bg.get_luminance() \
			>= (pal.cell as Color).get_luminance() - 0.01:
		bg = (pal.cell as Color).darkened(0.32)
	bg.a = 1.0
	var cell: Color = pal.cell
	var step := cell.get_luminance() - bg.get_luminance()
	if step > 0.11:
		bg = bg.lerp(Color(cell, 1.0), 1.0 - 0.11 / step)
	# Corner radius never exceeds the text inset, or
	# the curve clips the first placeholder character.
	radius = mini(radius, int(margins.x))
	var border: Color = (pal.border as Color).lerp(
		Color(pal.text, 1.0), 0.38 if focused else 0.16)
	return _flat(bg, border, 1, radius, margins)

## Corner radius of the editor's own buttons, for our flat
## hover/pressed boxes (4 in the editor, 3 in the default theme).
static func _button_radius(
		_theme_source_override: Theme) -> int:
	var src := _source_theme(_theme_source_override)
	var base := 2
	if src != null and src.has_stylebox("normal", "Button"):
		var sb := src.get_stylebox("normal", "Button")
		if sb is StyleBoxFlat:
			base = (sb as StyleBoxFlat).corner_radius_top_left
	# The editor's own radius, exactly: a rounder
	# control read as a pill pasted over Godot chrome
	# and clipped field text inside its curve.
	return maxi(0, base)

## Corner radius for floating surfaces (popup menus): the editor's own button radius, capped subtle —
## a step past it read as a rounded card pasted over the
## editor, and every extra pixel of curve is a bigger
## uncovered corner where transparency cannot composite.
static func _dialog_radius(_theme_source_override: Theme) -> int:
	return mini(_button_radius(_theme_source_override),
		_scaled_int(4.0))

## Content margins of the editor's buttons, vertical slimmed so
## toolbar/cell buttons stay compact.
static func _button_margins(
		_theme_source_override: Theme) -> Vector4:
	var src := _source_theme(_theme_source_override)
	if src != null and src.has_stylebox("normal", "Button"):
		var sb := src.get_stylebox("normal", "Button")
		return Vector4(sb.content_margin_left,
			minf(sb.content_margin_top, _scaled(4.0)),
			sb.content_margin_right,
			minf(sb.content_margin_bottom, _scaled(4.0)))
	return _scaled_margins(Vector4(8, 4, 8, 4))

## Copy the source theme's colors for a control type into our
## derived theme (font/icon/caret/selection…), so text and icons
## are the editor's own; items we do not copy fall through to the
## editor/default theme untouched (popup menus, dialogs,
## tooltips, separators, scrollbars stay fully native).
static func _copy_colors(_theme_source_override: Theme,
		th: Theme, type_name: String,
		items: Array) -> void:
	var src := _source_theme(_theme_source_override)
	if src == null:
		return
	for item in items:
		if src.has_color(item, type_name):
			th.set_color(item, type_name,
				src.get_color(item, type_name))

## Install the derived theme on the host control: flat toolbar/cell
## buttons (transparent at rest, editor hover/pressed tints,
## editor focus ring copied live), transparent-until-focused
## cell fields (the cell panel is the surface; focus shows the
## editor LineEdit focus box), everything else native. The
## editor re-runs this on theme change, so dark/light/custom
## follow automatically, no separate palettes. Returns
## [palette, signature] for the wrapper to store; the wrapper
## holds the applying-theme guard and re-applies the static
## themed controls afterwards.
static func _apply_theme(host: Control, _pal_cache: Dictionary,
		_theme_source_override: Theme) -> Array:
	_pal_cache.clear()
	var pal := _pal(_pal_cache, _theme_source_override)
	var metrics := _style_metrics()
	var src := _source_theme(_theme_source_override)
	var th := Theme.new()
	th.default_font_size = _ui_font_size(_theme_source_override)
	if src != null and src.default_font != null:
		th.default_font = src.default_font
	var fs := _ui_font_size(_theme_source_override)
	var radius := _button_radius(_theme_source_override)
	var margins := _button_margins(_theme_source_override)
	# Labels
	th.set_color("font_color", "Label", pal.text)
	th.set_font_size("font_size", "Label", fs)
	th.set_color("font_color", "RichTextLabel", pal.text)
	th.set_font_size("normal_font_size", "RichTextLabel", fs)
	_copy_colors(_theme_source_override, th, "RichTextLabel", ["selection_color"])
	# Buttons + menu/option buttons: flat, editor tints/ring.
	# Focus ring in quiet grey (Unreal), not the blue accent:
	# a focused cell button/checkbox read as a blue outline.
	var focus_sb := _flat(Color(0, 0, 0, 0),
		(pal.border as Color).lerp(Color(pal.text, 1.0), 0.38),
		1, radius, margins)
	for type in ["Button", "MenuButton", "OptionButton"]:
		th.set_stylebox("normal", type,
			_flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0,
				radius, margins))
		th.set_stylebox("hover", type,
			_flat(pal.hover, Color(0, 0, 0, 0), 0, radius, margins))
		th.set_stylebox("pressed", type,
			_flat(pal.pressed, Color(0, 0, 0, 0), 0, radius,
				margins))
		th.set_stylebox("hover_pressed", type,
			_flat(pal.pressed, Color(0, 0, 0, 0), 0, radius,
				margins))
		th.set_stylebox("disabled", type,
			_flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0,
				radius, margins))
		th.set_stylebox("focus", type, focus_sb.duplicate())
		_copy_colors(_theme_source_override, th, type, ["font_color", "font_hover_color",
			"font_pressed_color", "font_focus_color",
			"font_disabled_color", "font_hover_pressed_color",
			"icon_normal_color", "icon_hover_color",
			"icon_pressed_color", "icon_hover_pressed_color",
			"icon_focus_color", "icon_disabled_color"])
		if not th.has_color("font_color", type):
			th.set_color("font_color", type, pal.text)
			th.set_color("font_disabled_color", type, pal.faint)
		# Toolbar icons are monochrome EditorIcons; the source
		# theme's icon colors can stay white in a light custom
		# theme (washed-out save/undo/copy). Tint from palette.
		for icon_color in ["icon_normal_color", "icon_hover_color",
				"icon_pressed_color", "icon_hover_pressed_color",
				"icon_focus_color"]:
			th.set_color(icon_color, type, pal.text)
		th.set_color("icon_disabled_color", type, pal.faint)
		th.set_font_size("font_size", type, fs)
		if src != null and src.has_constant("h_separation", type):
			th.set_constant("h_separation", type,
				src.get_constant("h_separation", type))
	# Checkboxes: same flat treatment, native check icons/colors.
	var cb_margins := Vector4(_scaled(2.0), _scaled(2.0),
		_scaled(2.0), _scaled(2.0))
	th.set_stylebox("normal", "CheckBox",
		_flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, radius,
			cb_margins))
	th.set_stylebox("hover", "CheckBox",
		_flat(pal.hover, Color(0, 0, 0, 0), 0, radius, cb_margins))
	th.set_stylebox("pressed", "CheckBox",
		_flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, radius,
			cb_margins))
	th.set_stylebox("disabled", "CheckBox",
		_flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, radius,
			cb_margins))
	th.set_stylebox("focus", "CheckBox", focus_sb.duplicate())
	_copy_colors(_theme_source_override, th, "CheckBox", ["font_color", "font_hover_color",
		"font_pressed_color", "font_focus_color",
		"font_disabled_color", "font_hover_pressed_color"])
	if not th.has_color("font_color", "CheckBox"):
		th.set_color("font_color", "CheckBox", pal.muted)
		th.set_color("font_disabled_color", "CheckBox", pal.faint)
	th.set_font_size("font_size", "CheckBox", fs)
	# Native check glyphs: without copying them the
	# derived theme shadowed the editor's and every
	# checkbox fell through to the default theme's grey
	# filled square, which reads as disabled.
	if src != null:
		for icon_name in src.get_icon_list("CheckBox"):
			th.set_icon(icon_name, "CheckBox",
				src.get_icon(icon_name, "CheckBox"))
	# Tint from the palette like Button icons: the
	# editor's check glyphs are white masks, and the
	# source icon colours left them near-black on the
	# dark surface (invisible unchecked boxes).
	for icon_color in ["icon_normal_color",
			"icon_hover_color", "icon_pressed_color",
			"icon_hover_pressed_color",
			"icon_focus_color"]:
		th.set_color(icon_color, "CheckBox", pal.text)
	th.set_color("icon_disabled_color", "CheckBox", pal.faint)
	# Text fields: invisible box until focus (cell panel is the
	# surface), editor focus box while editing, editor text/
	# caret/selection colors.
	var field_margins := Vector4(
		_scaled(float(metrics.field_pad_x)),
		_scaled(float(metrics.field_pad_y)),
		_scaled(float(metrics.field_pad_x)),
		_scaled(float(metrics.field_pad_y)))
	var field_focus := _inset_field(pal, true, radius, field_margins)
	# Same cap _inset_field applies to the focus box,
	# so the resting/read-only field's curve never
	# clips the first glyph.
	var field_radius := mini(radius, int(field_margins.x))
	for type in ["LineEdit", "TextEdit", "SpinBox"]:
		th.set_stylebox("normal", type,
			_flat(pal.input, Color(0, 0, 0, 0), 0,
				field_radius, field_margins))
		th.set_stylebox("focus", type, field_focus.duplicate())
		th.set_stylebox("read_only", type,
			_flat(pal.input, Color(0, 0, 0, 0), 0,
				field_radius, field_margins))
		_copy_colors(_theme_source_override, th, type, ["font_color",
			"font_placeholder_color", "font_uneditable_color",
			"font_selected_color", "caret_color",
			"selection_color", "clear_button_color",
			"clear_button_color_pressed"])
		if not th.has_color("font_color", type):
			th.set_color("font_color", type, pal.text)
			th.set_color("caret_color", type, pal.accent)
			th.set_color("selection_color", type,
				Color(pal.accent, 0.45))
		# Placeholder/uneditable text sits on our inset
		# field, not the native field box the source
		# colours were tuned for: copied verbatim, the
		# search placeholder read at ~1.1 contrast on the
		# dark inset and ~3 on the light one. Derive from
		# the text colour stepped toward the inset until
		# it is quiet but legible on either surface.
		var inset_bg: Color = field_focus.bg_color
		var quiet := 0.55
		while quiet < 0.95 and _contrast(
				inset_bg.lerp(Color(pal.text, 1.0), quiet),
				inset_bg) < 3.2:
			quiet += 0.05
		th.set_color("font_placeholder_color", type,
			inset_bg.lerp(Color(pal.text, 1.0), quiet))
		th.set_color("font_uneditable_color", type,
			inset_bg.lerp(Color(pal.text, 1.0),
				minf(quiet + 0.15, 1.0)))
		th.set_font_size("font_size", type, fs)
	# Popup menus are Godot's own: copy the source theme's
	# PopupMenu items verbatim (panel/hover/separators/
	# colours/constants) instead of a custom slab — File/
	# Import must read exactly like the editor's menus.
	# Our derived theme would otherwise shadow the editor
	# theme and fall through to the default theme.
	if src != null:
		for item in src.get_stylebox_list("PopupMenu"):
			th.set_stylebox(item, "PopupMenu",
				src.get_stylebox(item, "PopupMenu").duplicate())
		for item in src.get_color_list("PopupMenu"):
			th.set_color(item, "PopupMenu",
				src.get_color(item, "PopupMenu"))
		for item in src.get_constant_list("PopupMenu"):
			th.set_constant(item, "PopupMenu",
				src.get_constant(item, "PopupMenu"))
		# Check/radio/submenu glyphs too: a checkable
		# item (Invalid only, Freeze id) drew the default
		# theme's check beside Godot's own menu surface.
		for item in src.get_icon_list("PopupMenu"):
			th.set_icon(item, "PopupMenu",
				src.get_icon(item, "PopupMenu"))
		if src.has_font_size("font_size", "PopupMenu"):
			th.set_font_size("font_size", "PopupMenu",
				src.get_font_size("font_size", "PopupMenu"))
	if not th.has_stylebox("panel", "PopupMenu"):
		th.set_stylebox("panel", "PopupMenu",
			_flat(pal.dialog, pal.dialog_border, 1, 0,
				Vector4(_scaled(6.0), _scaled(4.0),
					_scaled(6.0), _scaled(4.0))))
	if not th.has_color("font_color", "PopupMenu"):
		th.set_color("font_color", "PopupMenu", pal.text)
		th.set_color("font_hover_color", "PopupMenu", pal.text)
		th.set_color("font_disabled_color", "PopupMenu", pal.faint)
		th.set_color("font_separator_color", "PopupMenu", pal.muted)
		th.set_color("font_accelerator_color", "PopupMenu", pal.muted)
	# Panel containers default to the dock surface (cell/band
	# panels override per kind). Item lists, dialogs,
	# tooltips, separators and scrollbars are NOT overridden:
	# they inherit the editor theme exactly as Godot draws them.
	th.set_stylebox("panel", "PanelContainer",
		_flat(pal.surface, Color(0, 0, 0, 0), 0, 0,
			Vector4(0, 0, 0, 0)))
	# The grid/Row Editor split drag strip: copy the source
	# theme's own grabber so the strip reads as draggable in
	# the editor (our theme otherwise shadows it and the strip
	# was a blank band). Absent in the default theme — the
	# strip tooltip still names the drag there.
	if src != null:
		for icon_name in ["grabber", "grabber_highlight"]:
			if src.has_icon(icon_name, "SplitContainer"):
				th.set_icon(icon_name, "SplitContainer",
					src.get_icon(icon_name, "SplitContainer"))
		if src.has_constant("minimum_grab_thickness",
				"SplitContainer"):
			th.set_constant("minimum_grab_thickness",
				"SplitContainer",
				src.get_constant("minimum_grab_thickness",
					"SplitContainer"))
	host.theme = th
	return [pal, _theme_sig(pal, _theme_source_override)]

## Identity of the derived look; a theme-change notification
## whose signature is unchanged (our own writes, unrelated
## overrides) must not rebuild the grid.
static func _theme_sig(pal: Dictionary,
		_theme_source_override: Theme) -> String:
	# Every palette entry, not a sampled few: a custom
	# theme tweak touching only the separator, tab tone,
	# highlight or semantic colours changed the derived
	# look while the old signature stood still, so the
	# screen kept stale colours until something else
	# forced a rebuild.
	var keys: Array = pal.keys()
	keys.sort()
	var parts: Array = []
	for key in keys:
		parts.append("%s=%s" % [key, pal[key]])
	parts.append(str(_ui_font_size(_theme_source_override)))
	parts.append("%.3f" % _editor_scale())
	return "|".join(parts)

## Reapply per-control color/stylebox overrides after a
## theme change, dropping freed controls. Kinds: "surface"
## (data=[edge_bottom, margins]), "header2" (Row Editor
## header), "colors" (data={item: pal_key}), "search"
## (native field box), "cta" / "view_btn" / "card" (the
## caller's own stylers), "rail", "menu_btn", "list_head",
## "sheet", "grid_scroll" (sheet backdrop for the 1px grid
## rules). Returns the surviving registry.
static func _reapply_themed_controls(pal: Dictionary,
		_themed_controls: Array,
		_theme_source_override: Theme, style_cta: Callable,
		style_browser_view_btn: Callable,
		style_browser_card: Callable) -> Array:
	var metrics := _style_metrics()
	var pad := float(metrics.pad_factor)
	var alive: Array = []
	for entry in _themed_controls:
		# Browser rows rebuild often; a freed entry must be
		# dropped before the typed assignment, which errors.
		if not is_instance_valid(entry[0]):
			continue
		var ctrl: Control = entry[0]
		alive.append(entry)
		match str(entry[1]):
			"surface":
				var sb := _flat(pal.surface, pal.border, 0, 0,
					_scaled_margins(entry[2][1] * pad))
				if entry[2][0]:
					sb.border_width_bottom = 1
				else:
					sb.border_width_top = 1
				ctrl.add_theme_stylebox_override("panel", sb)
			"header2":
				var sb := _flat(pal.surface2, pal.border, 0, 0,
					_scaled_margins(entry[2] * pad))
				sb.border_width_bottom = 1
				ctrl.add_theme_stylebox_override("panel", sb)
			"colors":
				for item in entry[2]:
					# A dialog message label carries its
					# current kind (error/success/warning)
					# in meta: a success notice on an
					# error label must stay success-green
					# across a theme flip, not revert to
					# the label's build-time error red.
					var pal_key: String = entry[2][item]
					if item == "font_color" \
							and ctrl.has_meta("datum_msg_kind"):
						var kind := str(ctrl.get_meta(
							"datum_msg_kind"))
						if kind in ["error", "success",
								"warning"]:
							pal_key = kind
					ctrl.add_theme_color_override(item,
						pal[pal_key])
			"search", "search_page":
				# Search is a dark inset field like every
				# other field; copying the native LineEdit
				# boxes brought back the blue focus outline
				# the grid and dialogs had shed. The
				# Project Tables search ("search_page")
				# keeps its established 6/3 field pad
				# exactly; the open-table header search
				# takes the roomier field pad.
				var fm := Vector4(
					_scaled(6.0), _scaled(3.0),
					_scaled(6.0), _scaled(3.0)) \
					if str(entry[1]) == "search_page" \
					else Vector4(
					_scaled(float(metrics.field_pad_x)),
					_scaled(float(metrics.field_pad_y)),
					_scaled(float(metrics.field_pad_x)),
					_scaled(float(metrics.field_pad_y)))
				ctrl.add_theme_stylebox_override("normal",
					_inset_field(pal, false,
						_button_radius(_theme_source_override), fm))
				ctrl.add_theme_stylebox_override("focus",
					_inset_field(pal, true,
						_button_radius(_theme_source_override), fm))
			"cta":
				style_cta.call(ctrl as Button)
			"rail":
				# Sidebar = selected scene-tab tone from
				# the live editor theme (see _pal).
				var sb := _flat(pal.chrome, pal.border, 0, 0,
					_scaled_margins(entry[2] * pad))
				sb.border_width_right = 1
				ctrl.custom_minimum_size.x = _scaled(
					float(metrics.rail_w))
				ctrl.add_theme_stylebox_override("panel", sb)
			"rail_btn":
				# Sidebar actions: flat at rest on the chrome
				# tone, clear Godot hover/pressed boxes,
				# quiet focus ring, left-aligned text inset.
				var rm := Vector4(_scaled(10.0 * pad),
					_scaled(4.0 * pad), _scaled(10.0 * pad),
					_scaled(4.0 * pad))
				var rr := _button_radius(
					_theme_source_override)
				ctrl.add_theme_stylebox_override("normal",
					_flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0),
						0, rr, rm))
				ctrl.add_theme_stylebox_override("hover",
					_flat(pal.hover, Color(0, 0, 0, 0), 0, rr, rm))
				ctrl.add_theme_stylebox_override("pressed",
					_flat(pal.pressed, Color(0, 0, 0, 0), 0, rr, rm))
				ctrl.add_theme_stylebox_override("hover_pressed",
					_flat(pal.pressed, Color(0, 0, 0, 0), 0, rr, rm))
				ctrl.add_theme_stylebox_override("focus",
					_flat(Color(0, 0, 0, 0),
						(pal.border as Color).lerp(
							Color(pal.text, 1.0), 0.38),
						1, rr, rm))
				ctrl.add_theme_color_override("font_color", pal.text)
				ctrl.add_theme_color_override(
					"font_hover_color", pal.text)
				ctrl.add_theme_color_override(
					"font_pressed_color", pal.text)
				ctrl.add_theme_color_override(
					"font_focus_color", pal.text)
			"browser_tile":
				# Icon tile in a Project Tables row: the
				# subsection tone, editor radius, no edge.
				ctrl.add_theme_stylebox_override("panel",
					_flat(pal.surface2, Color(0, 0, 0, 0), 0,
						_button_radius(_theme_source_override),
						Vector4(0, 0, 0, 0)))
			"browser_chip", "browser_chip_open":
				# State chip beside a table name: quiet
				# pill; the open table's carries the accent
				# edge, Recent stays plain.
				var chip_sb := _flat(pal.surface2,
					pal.accent if str(entry[1]).ends_with("_open")
					else Color(0, 0, 0, 0),
					1 if str(entry[1]).ends_with("_open") else 0,
					_scaled_int(8.0),
					Vector4(_scaled(7.0), _scaled(1.0),
						_scaled(7.0), _scaled(1.0)))
				ctrl.add_theme_stylebox_override("panel", chip_sb)
			"browser_main":
				# Project Tables body: the dock surface
				# itself (FileSystem-dock tone), so the
				# row list sits in Godot's own chrome
				# instead of on a darker inner page.
				ctrl.add_theme_stylebox_override("panel",
					_flat(pal.surface, Color(0, 0, 0, 0), 0, 0,
						_scaled_margins(entry[2] * pad)))
			"page":
				# Card area: darker inner-page step.
				ctrl.add_theme_stylebox_override("panel",
					_flat(pal.page, Color(0, 0, 0, 0), 0, 0,
						_scaled_margins(entry[2] * pad)))
			"view_btn":
				style_browser_view_btn.call(ctrl as Button)
			"menu_btn":
				# Same content margins as the resting
				# button box, so the word does not shift
				# a pixel when the hover box appears.
				var mm := _button_margins(
					_theme_source_override)
				# Light hover, the way the bar always felt:
				# the palette hover tint alone, no border.
				# A lit fill plus hairline edge read heavy
				# on every word (menus, Save, Actions, Help
				# alike) — Godot's own menu bar is a quiet
				# tint, and so is this.
				ctrl.add_theme_stylebox_override("hover",
					_flat(pal.hover, Color(0, 0, 0, 0),
						0, _button_radius(_theme_source_override), mm))
				ctrl.add_theme_stylebox_override(
					"hover_pressed",
					_flat(pal.hover, Color(0, 0, 0, 0),
						0, _button_radius(_theme_source_override), mm))
				# The open menu's button stays tinted while
				# its popup is up (pressed state), one small
				# step past hover so the open menu still
				# reads — without a border or a lit slab.
				var open_tint: Color = (pal.hover as Color).lerp(
					pal.pressed, 0.45)
				ctrl.add_theme_stylebox_override("pressed",
					_flat(open_tint, Color(0, 0, 0, 0),
						0, _button_radius(_theme_source_override), mm))
				ctrl.add_theme_color_override(
					"font_hover_color", pal.text)
				ctrl.add_theme_color_override(
					"font_pressed_color", pal.text)
				ctrl.add_theme_color_override(
					"font_hover_pressed_color", pal.text)
			"list_head":
				# Flat header action: zero side margins so the
				# text sits exactly over the row values (the
				# theme button margins shifted it), hover/
				# pressed tints and focus ring from the live
				# palette, muted text like the label it was.
				var hm := Vector4(0, _scaled(2.0 * pad), 0,
					_scaled(2.0 * pad))
				ctrl.add_theme_stylebox_override("normal",
					_flat(Color(0, 0, 0, 0),
						Color(0, 0, 0, 0), 0, maxi(0, 2 + int(metrics.radius_delta)), hm))
				# Hover/pressed keep the resting radius:
				# a different radius jumps the shape.
				ctrl.add_theme_stylebox_override("hover",
					_flat(pal.hover, Color(0, 0, 0, 0),
						0, maxi(0, 2 + int(metrics.radius_delta)), hm))
				ctrl.add_theme_stylebox_override("pressed",
					_flat(pal.pressed, Color(0, 0, 0, 0),
						0, maxi(0, 2 + int(metrics.radius_delta)), hm))
				ctrl.add_theme_stylebox_override("focus",
					_flat(Color(0, 0, 0, 0),
						(pal.border as Color).lerp(
							Color(pal.text, 1.0), 0.38),
						1, maxi(0, 2 + int(metrics.radius_delta)), hm))
				ctrl.add_theme_color_override("font_color",
					pal.muted)
				ctrl.add_theme_color_override(
					"font_hover_color", pal.text)
				ctrl.add_theme_color_override(
					"font_focus_color", pal.text)
				ctrl.add_theme_color_override(
					"font_pressed_color", pal.accent)
			"list_head_margin":
				# List header margins track the rows'
				# style padding (see browser screen).
				ctrl.add_theme_constant_override(
					"margin_left", _scaled_int(
						float(metrics.list_pad_x)))
				ctrl.add_theme_constant_override(
					"margin_right", _scaled_int(
						float(metrics.list_pad_x)))
			"card":
				# Even the hovered/focused card: the
				# styler reads datum_hot itself, and
				# skipping it left the card under the
				# cursor in the old theme's colours
				# after a live switch.
				style_browser_card.call(ctrl as PanelContainer)
			"sheet":
				ctrl.add_theme_stylebox_override("panel",
					_flat(pal.cell, Color(0, 0, 0, 0), 0, 0,
						Vector4(0, 0, 0, 0)))
			"grid_scroll":
				# Sheet surface, NOT the hairline color: the
				# exposed empty area (right of the last column,
				# under the filler) is this backdrop, and the
				# near-black hairline tone turned it into a
				# black void. The 1px rules live on the cell
				# panels themselves (see _stylebox_for).
				ctrl.add_theme_stylebox_override("panel",
					_flat(pal.cell, Color(0, 0, 0, 0), 0, 0,
						Vector4(0, 0, 0, 0)))
	return alive


## Reapply registered static geometry on a theme change:
## container separations and minimum heights whose values
## were stored at build time. Kinds: "sep" (data=[constant
## name, classic px]), "btn_h" / "cta_h" / "rail_btn_h" /
## "rail_primary_h" (the style's own height), "min_h"
## (data=classic px, scaled by pad_factor). Grid cells and
## browser rows rebuild instead, so they never register
## here. Returns the surviving registry.
static func _reapply_geometry(
		_geometry_controls: Array) -> Array:
	var metrics := _style_metrics()
	var alive: Array = []
	for entry in _geometry_controls:
		if not is_instance_valid(entry[0]):
			continue
		var ctrl: Control = entry[0]
		alive.append(entry)
		match str(entry[1]):
			"sep":
				ctrl.add_theme_constant_override(
					str(entry[2][0]), _scaled_int(
						float(entry[2][1])
						* float(metrics.sep_factor)))
			"btn_h", "cta_h", "rail_btn_h", 					"rail_primary_h":
				ctrl.custom_minimum_size.y = _scaled(
					float(metrics[str(entry[1])]))
			"min_h":
				ctrl.custom_minimum_size.y = _scaled(
					float(entry[2])
					* float(metrics.pad_factor))
	return alive
