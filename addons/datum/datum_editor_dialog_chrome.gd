@tool
extends RefCounted
## Dialog chrome: the native-theme dialog styling, the
## appear animation (dialog content fade/settle, menu
## slide), the in-content heading row with its ? help
## button, heading drag-to-move, and report-label sizing.
## Static — the editor host, the heading/help/close/body
## and tween dictionaries (mutated in place), the heading
## drag state (read/written through get/set callables,
## since it is reassigned), and the palette / help-label /
## all-dialogs lookups are passed explicitly by
## datum_editor.gd's same-name wrappers. Theme derivation
## itself stays in datum_editor_theme.gd. Native editor theme
## only — dialogs keep the editor's own window chrome, so
## no transparent window ever composites.

const EditorTheme := preload("datum_editor_theme.gd")
const DIALOG_APPEAR_SEC := 0.20
const DIALOG_CLOSE_SEC := DIALOG_APPEAR_SEC  # exact reverse timing
const DIALOG_APPEAR_FROM := 0.05
const DIALOG_CORNER_RADIUS := 5.0
const DIALOG_RESIZE_SEC := 0.16
const MENU_APPEAR_SEC := 0.12
const MENU_APPEAR_RISE := 6.0


## Dialogs are children of this screen, so the grid's derived
## theme (flat transparent toolbar buttons, borderless cell
## fields) leaked into every dialog window: the confirm
## button was bare text, a disabled confirm (Add Column with
## no name yet) was faint text with no box at all, and fields
## had no visible box. Dialogs get the native source theme
## instead — the editor's own raised buttons and field boxes,
## live in dark/light/custom themes — re-applied here so an
## editor theme change reaches already-built dialogs.
## The window title alone is not a visible title everywhere
## (undecorated/native windows), so each dialog
## also carries an in-content heading that follows its title.
static func _style_dialogs(host: Control,
		_theme_source_override: Theme, pal_fn: Callable,
		style_help_label: Callable, get_all_dialogs: Callable,
		confirm_save_btn: Button, cancel_dialogs: Array,
		unresizable_dialogs: Array,
		_appear_tweens: Dictionary, _dialog_headings: Dictionary,
		_dialog_head_rows: Dictionary, _dialog_help_btns: Dictionary,
		_dialog_close_btns: Dictionary,
		_dialog_bodies: Dictionary, get_drag: Callable,
		set_drag: Callable) -> void:
	var src := EditorTheme._source_theme(_theme_source_override)
	# A copied source theme
	var pal: Dictionary = pal_fn.call()
	# Dialogs carry the one interface geometry
	# (field padding/radius, panel padding, button
	# separation) like the main screen; the sharp
	# outer panel below never rounds.
	var metrics := EditorTheme._style_metrics()
	var pad := float(metrics.pad_factor)
	# Form/confirm dialogs are the custom in-editor window:
	# borderless, opaque, sharp square corners (radius 0,
	# no shadow, never transparent) with internal title +
	# close X — no OS title bar, and no black corner/flash
	# because nothing rounded or transparent composites.
	# Report dialogs (Help/Validation/...) and FileDialogs
	# keep native chrome (resizable / OS picker).
	var sharp_ids := {}
	for d in cancel_dialogs + unresizable_dialogs:
		if d != null and is_instance_valid(d):
			sharp_ids[(d as Window).get_instance_id()] = true
	# A copied source theme (never mutate the editor's;
	# Theme.duplicate() on the editor theme returns null, so
	# _copy_theme copies item by item) carrying our field /
	# button / popup styling inside the dialog. File dialogs
	# keep the fully native theme + OS chrome.
	var dlg_theme := EditorTheme._copy_theme(src) if src else null
	if dlg_theme:
		var native_panel := EditorTheme._src_stylebox(
			_theme_source_override, "panel", "AcceptDialog")
		# Report dialogs keep the native panel; sharp form
		# dialogs override it per-dialog below (radius 0).
		if native_panel:
			for type in ["AcceptDialog", "ConfirmationDialog"]:
				dlg_theme.set_stylebox("panel", type,
					native_panel.duplicate())
			# Embedded subwindows draw these instead of
			# "panel" — native embedded border (title bar
			# included), exactly as the editor draws it.
			for item in ["embedded_border",
					"embedded_unfocused_border"]:
				var emb := EditorTheme._src_stylebox(
				_theme_source_override, item, "Window")
				if emb:
					dlg_theme.set_stylebox(item, "Window",
						emb.duplicate())
		# Dropdowns inside a dialog keep the copied source
		# theme PopupMenu verbatim — Godot own menu, no
		# custom slab (same rule as the menu bar).
		# Fields inside dialogs are dark inset boxes with a
		# quiet grey focus border, like grid cells — the
		# copied native theme drew the blue accent outline
		# on every focused dialog field, search box and
		# item list, the one look the grid had shed.
		var field_margins := Vector4(
			EditorTheme._scaled(float(metrics.field_pad_x)),
			EditorTheme._scaled(float(metrics.field_pad_y)),
			EditorTheme._scaled(float(metrics.field_pad_x)),
			EditorTheme._scaled(float(metrics.field_pad_y)))
		for type in ["LineEdit", "TextEdit", "SpinBox"]:
			dlg_theme.set_stylebox("normal", type,
				EditorTheme._inset_field(pal, false,
					EditorTheme._button_radius(_theme_source_override), field_margins))
			dlg_theme.set_stylebox("focus", type,
				EditorTheme._inset_field(pal, true,
					EditorTheme._button_radius(_theme_source_override), field_margins))
			dlg_theme.set_stylebox("read_only", type,
				EditorTheme._inset_field(pal, false,
					EditorTheme._button_radius(_theme_source_override), field_margins))
		# Dropdowns are fields, not raised buttons:
		# the copied native OptionButton slab sat
		# lighter than the Name/Default insets beside
		# it. Same inset box; hover/focus brighten
		# the border like a focused field.
		dlg_theme.set_stylebox("normal", "OptionButton",
			EditorTheme._inset_field(pal, false,
				EditorTheme._button_radius(
					_theme_source_override), field_margins))
		for state in ["hover", "pressed",
				"hover_pressed", "focus"]:
			dlg_theme.set_stylebox(state, "OptionButton",
				EditorTheme._inset_field(pal, true,
					EditorTheme._button_radius(
						_theme_source_override),
					field_margins))
		var dlg_focus := EditorTheme._flat(Color(0, 0, 0, 0),
			(pal.border as Color).lerp(
				Color(pal.text, 1.0), 0.38),
			1, EditorTheme._button_radius(_theme_source_override), field_margins)
		for type in ["Button", "MenuButton",
				"CheckBox", "ItemList", "Tree",
				"RichTextLabel"]:
			dlg_theme.set_stylebox("focus", type,
				dlg_focus.duplicate())
		# Selected list rows: palette selection tint with
		# a hairline edge — native selected_focus outlined
		# the pick in blue.
		var sel_box := EditorTheme._flat(pal.selected, pal.dialog_border,
			1, EditorTheme._button_radius(_theme_source_override), field_margins)
		for type in ["ItemList", "Tree"]:
			for item in ["selected", "selected_focus",
					"cursor", "cursor_unfocused"]:
				dlg_theme.set_stylebox(item, type,
					sel_box.duplicate())
	style_help_label.call()
	for d in get_all_dialogs.call():
		if d == null or not is_instance_valid(d):
			continue
		var dlg := d as Window
		dlg.theme = dlg_theme if dlg is AcceptDialog \
			and not dlg is FileDialog and dlg_theme else src
		# Never force a native OS window: embedding
		# follows the editor's own subwindow setting, so
		# single-window editors get the embedded dialog
		# (no OS frame to flash black) and multi-window
		# editors keep their chosen behaviour.
		dlg.force_native = false
		if dlg is AcceptDialog and not dlg is FileDialog:
			var sharp := sharp_ids.has(dlg.get_instance_id())
			dlg.borderless = sharp
			# Sharp form dialogs carry a light 5px corner
			# radius on the panel border. The window
			# stays opaque: a transparent embedded
			# subwindow composites its cut corners as
			# black pixels (measured), and a transparent
			# native window risks the old black-corner
			# frame on Windows. Instead the clear colour
			# is matched to the dialog surface for the
			# whole showing (see _wire_dialog_appear),
			# so corner pixels are dialog-coloured and
			# the rounded border reads cleanly.
			dlg.transparent = false
			dlg.transparent_bg = false
			if sharp:
				dlg.set_meta("datum_sharp_chrome", true)
				var margins := Vector4(
					EditorTheme._scaled(16.0 * pad),
					EditorTheme._scaled(12.0 * pad),
					EditorTheme._scaled(16.0 * pad),
					EditorTheme._scaled(12.0 * pad))
				# Clean visible edge on Windows: 2px border
				# stepped well away from the surface. A drop
				# shadow cannot escape an embedded/native
				# dialog window (clipped to its rect), and a
				# transparent margin risks black corners on
				# Windows, so the edge carries separation.
				# The window panel itself is transparent:
				# a rounded stylebox there leaves its cut
				# corners to the viewport clear colour /
				# black embedded composite (measured both).
				# Two background layers inside the dialog
				# carry the look instead (see
				# _ensure_dialog_bg): page colour square
				# behind, rounded dialog panel over it.
				var panel := EditorTheme._flat(
					Color(0, 0, 0, 0), Color(0, 0, 0, 0),
					0, 0, margins)
				dlg.add_theme_stylebox_override("panel", panel)
				# Embedded subwindows draw these instead of
				# "panel": same rounded opaque panel, so the
				# embedded editor and a native Windows
				# window present identically.
				for item in ["embedded_border",
						"embedded_unfocused_border"]:
					dlg.add_theme_stylebox_override(item,
						panel.duplicate())
			elif dlg.has_meta("datum_sharp_chrome"):
				dlg.remove_meta("datum_sharp_chrome")
		if dlg is AcceptDialog and not dlg is FileDialog:
			# Footer pair sits together (Cancel beside the
			# primary action), not stranded at opposite ends
			# of a wide dialog by the theme separation.
			dlg.add_theme_constant_override(
				"buttons_separation",
				EditorTheme._scaled_int(
					8.0 * float(metrics.sep_factor)))
		if dlg is AcceptDialog and not dlg is FileDialog:
			_wire_dialog_appear(host, dlg as AcceptDialog, _appear_tweens, pal_fn)
		if dlg is AcceptDialog:
			_ensure_dialog_heading(host, dlg as AcceptDialog,
				_theme_source_override, pal_fn, _dialog_headings,
				_dialog_head_rows, _dialog_help_btns,
				_dialog_close_btns,
				_dialog_bodies, get_drag, set_drag)
			# After heading: heading wraps custom
			# children into its content VBox, and the
			# background layers must stay direct
			# top-level children of the window.
			if sharp_ids.has(dlg.get_instance_id()):
				_ensure_dialog_bg(dlg as AcceptDialog, pal)
			var ok := (dlg as AcceptDialog).get_ok_button()
			ok.custom_minimum_size.x = maxf(
				ok.custom_minimum_size.x, EditorTheme._scaled(96.0))
			# Primary action carries the theme accent;
			# Cancel stays the quiet native button.
			var acc: Color = pal.accent
			var on_acc := EditorTheme._on_accent(acc)
			var rad := EditorTheme._button_radius(
				_theme_source_override)
			var bm := EditorTheme._scaled_margins(
				Vector4(14, 6, 14, 6))
			ok.add_theme_stylebox_override("normal",
				EditorTheme._flat(acc, Color(0, 0, 0, 0), 0, rad, bm))
			ok.add_theme_stylebox_override("hover",
				EditorTheme._flat(acc.lightened(0.05),
					Color(0, 0, 0, 0), 0, rad, bm))
			ok.add_theme_stylebox_override("pressed",
				EditorTheme._flat(acc.darkened(0.07),
					Color(0, 0, 0, 0), 0, rad, bm))
			ok.add_theme_stylebox_override("disabled",
				EditorTheme._flat(Color(acc, 0.35),
					Color(0, 0, 0, 0), 0, rad, bm))
			for item in ["font_color", "font_hover_color",
					"font_pressed_color", "font_focus_color"]:
				ok.add_theme_color_override(item, on_acc)
			ok.add_theme_color_override("font_disabled_color",
				Color(on_acc, 0.55))
			if dlg is ConfirmationDialog:
				var cancel := (dlg as ConfirmationDialog) \
					.get_cancel_button()
				cancel.custom_minimum_size.x = maxf(
					cancel.custom_minimum_size.x, EditorTheme._scaled(96.0))
	if confirm_save_btn != null \
			and is_instance_valid(confirm_save_btn):
		confirm_save_btn.custom_minimum_size.x = maxf(
			confirm_save_btn.custom_minimum_size.x,
			EditorTheme._scaled(96.0))
	# Apply/form dialogs offer Cancel beside the primary
	# action, not Esc only. Report dialogs keep their single
	# Close; ConfirmationDialogs already have a cancel.
	for d in cancel_dialogs:
		if d == null or not is_instance_valid(d):
			continue
		var dlg := d as AcceptDialog
		# Form dialogs size to their content; resizable
		# only added minimize/maximize buttons to the
		# native title bar. Unresizable leaves the single
		# close X Unreal's small windows carry. Report
		# dialogs (Help, Validation, merge preview...)
		# stay resizable — their content earns it.
		dlg.unresizable = true
		if dlg.has_meta("datum_cancel_added"):
			continue
		dlg.set_meta("datum_cancel_added", true)
		var cancel := dlg.add_cancel_button("Cancel")
		cancel.custom_minimum_size.x = EditorTheme._scaled(96.0)
	for d in unresizable_dialogs:
		if d != null and is_instance_valid(d):
			(d as AcceptDialog).unresizable = true
	# AcceptDialog's internal footer spacers expand between buttons too,
	# stranding Cancel/OK at opposite ends of a wide dialog. Left spacer
	# expands, right spacer shrinks: the pair sits together at the right
	# edge, where Godot's and Unreal's dialogs put the primary action
	# (centered would read as a web form, and the eye would have to search
	# for Fetch on a wide dialog).
	for d in get_all_dialogs.call():
		if d == null or not is_instance_valid(d) \
				or not d is AcceptDialog or d is FileDialog:
			continue
		var ok_btn := (d as AcceptDialog).get_ok_button()
		var footer := ok_btn.get_parent() if ok_btn else null
		if not footer is HBoxContainer:
			continue
		var kids := footer.get_children()
		for i in kids.size():
			var kid := kids[i] as Control
			if kid == null or kid is Button:
				continue
			if i == 0:
				kid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			elif i == kids.size() - 1:
				kid.size_flags_horizontal = Control.SIZE_FILL
				kid.custom_minimum_size.x = 0.0
			else:
				kid.size_flags_horizontal = Control.SIZE_FILL
				kid.custom_minimum_size.x = EditorTheme._scaled(8.0)

	# Close wiring last: cancel buttons were added
	# above, so every close path can be wired once.
	for d in get_all_dialogs.call():
		if d != null and is_instance_valid(d) \
				and d is AcceptDialog:
			_wire_dialog_close(d as AcceptDialog, set_drag)

## Background layers for sharp form dialogs: a square
## page-coloured panel filling the window, with the
## rounded dialog panel (surface + 2px edge + 5px
## radius) over it. Corner pixels are page colour —
## what is actually behind the dialog — never black,
## in embedded and native windows alike. Both layers
## ignore the mouse and sit behind content and footer.
static func _ensure_dialog_bg(dlg: AcceptDialog,
		pal: Dictionary) -> void:
	var square := dlg.get_node_or_null("DialogBgSquare") as Panel
	if square == null:
		square = Panel.new()
		square.name = "DialogBgSquare"
		square.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dlg.add_child(square)
		dlg.move_child(square, 0)
	var rounded := dlg.get_node_or_null("DialogBgRounded") as Panel
	if rounded == null:
		rounded = Panel.new()
		rounded.name = "DialogBgRounded"
		rounded.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dlg.add_child(rounded)
		dlg.move_child(rounded, 1)
	for layer in [square, rounded]:
		# Behind content/footer in canvas order.
		layer.z_index = -1
		# Top-level: AcceptDialog's internal container
		# would otherwise stack the layers as content
		# rows and grow the window by their height.
		layer.top_level = true
		layer.set_anchors_preset(Control.PRESET_FULL_RECT)
		layer.offset_left = 0
		layer.offset_top = 0
		layer.offset_right = 0
		layer.offset_bottom = 0
	square.add_theme_stylebox_override("panel",
		EditorTheme._flat(pal.surface, Color(0, 0, 0, 0), 0, 0,
			Vector4.ZERO))
	rounded.add_theme_stylebox_override("panel",
		EditorTheme._flat(pal.dialog, pal.dialog_border, 2,
			EditorTheme._scaled_int(DIALOG_CORNER_RADIUS),
			Vector4.ZERO))

## Unreal-feel appear animation, black-flash-safe by
## construction: the window stays native and opaque (see
## _style_dialogs), only the content inside it fades and
## settles from a hair under full scale. The first frame
## the OS presents is the native panel + title bar with
## the content at alpha 0 — panel colour, never black,
## and nothing transparent ever composites.


static func _wire_dialog_appear(host: Control,
		dlg: AcceptDialog, _appear_tweens: Dictionary,
		pal_fn: Callable) -> void:
	if dlg.has_meta("datum_appear_wired"):
		return
	dlg.set_meta("datum_appear_wired", true)
	# No appear fade/scale: the old animation set the
	# content alpha to 0 in about_to_popup and tweened
	# it back from the host screen. On Windows the
	# first presented frame was that empty/black frame,
	# and when the modal native window stalled the host
	# tween the dialog hung half-faded.
	# Removing the fade was not enough on Windows: a
	# native window is presented by the OS before Godot
	# has drawn into it, and that first frame is the
	# window's unpainted (black) surface / the viewport
	# clear colour — neither is the dialog. So the
	# dialog is presented off-screen for its first two
	# frames and moved to its real position only once
	# drawn, and the clear colour is matched to the
	# dialog surface meanwhile, so even a frame that
	# does land on screen is dialog-coloured, never
	# black. No title bar is involved either way
	# (borderless, see _style_dialogs).
	dlg.about_to_popup.connect(func():
		# A re-pop during the close fade is a reopen, not
		# a close that happens to pass through popup:
		# kill the close tween or it faded the new
		# showing to invisible and hid it anyway. The
		# popup generation lets the close callback tell
		# its showing from this one.
		dlg.set_meta("datum_popup_gen",
			int(dlg.get_meta("datum_popup_gen", 0)) + 1)
		var was_closing := dlg.has_meta("datum_closing")
		_stop_close(dlg)
		if was_closing:
			dlg.remove_meta("datum_closing")
			dlg.gui_disable_input = false
			(func():
				if is_instance_valid(dlg) and dlg.visible:
					_animate_dialog_in(host, dlg,
						dlg.position,
						_appear_tweens)).call_deferred()
		# Arm the fade BEFORE the first presented frame:
		# arming it after the off-screen frames meant a
		# first open whose deferred move missed the
		# compositor presented fully opaque, then jumped
		# off-screen and back — read as no animation at
		# all, while the second open animated. The panel
		# stays opaque dialog colour; only content fades.
		if dlg.has_meta("datum_closed_faded"):
			dlg.remove_meta("datum_closed_faded")
		dlg.transparent_bg = false
		for bg_name in ["DialogBgRounded", "DialogBgSquare"]:
			var bg := dlg.get_node_or_null(bg_name) as Control
			if bg != null:
				bg.modulate.a = 1.0
		for t in _dialog_appear_targets(dlg):
			(t as Control).modulate.a = DIALOG_APPEAR_FROM
		var pal: Dictionary = pal_fn.call()
		if not dlg.has_meta("datum_clear_saved"):
			dlg.set_meta("datum_clear_saved",
				RenderingServer.get_default_clear_color())
		RenderingServer.set_default_clear_color(pal.dialog))
	# A form dialog that grows in place (More options,
	# a type's extra rows, pinned help, an error line)
	# kept its top-left and pushed Cancel/OK past the
	# bottom of the editor window. Growing pulls it
	# back inside; dragging may still hang it over.
	# The resize itself animates (see _on_dialog_resized):
	# reset_size snapped the window taller/shorter and
	# the fit clamp then yanked it up in the same frame,
	# which read as the dialog jumping/lagging.
	dlg.size_changed.connect(
		func(): _on_dialog_resized(host, dlg, _appear_tweens))
	dlg.visibility_changed.connect(func():
		if dlg.visible:
			dlg.set_meta("datum_show_gen",
				int(dlg.get_meta("datum_show_gen", 0)) + 1)
			_stop_close(dlg)
			if dlg.has_meta("datum_closing"):
				dlg.remove_meta("datum_closing")
			dlg.gui_disable_input = false
			_present_dialog(host, dlg, _appear_tweens)
		else:
			_stop_appear(dlg, _appear_tweens)
			if dlg.has_meta("datum_size_anim"):
				dlg.remove_meta("datum_size_anim")
			dlg.set_meta("datum_visual_size", dlg.size)
			dlg.set_meta("datum_last_size", dlg.size)
			if dlg.has_meta("datum_anchor_centre"):
				dlg.remove_meta("datum_anchor_centre")
			if not dlg.has_meta("datum_closed_faded"):
				_reset_dialog_appear(dlg)
			_restore_clear_color(dlg))

## Move the just-shown dialog off-screen, let it draw
## there for two frames, then put it where popup chose.
## The captured position is the popup position (centered
## or ratio), so placement behaviour is unchanged — only
## the unpainted first frames happen where nobody sees
## them. If the dialog hides meanwhile, nothing moves.
static func _present_dialog(host: Control,
		dlg: AcceptDialog, _appear_tweens: Dictionary) -> void:
	# Always recapture: hide+reshow inside the present frames would
	# otherwise keep the FIRST showing's target, so the dialog would land
	# back at the stale position. The finish coroutine already running
	# re-reads the generation and waits for the new showing instead.
	var already := dlg.has_meta("datum_presenting")
	dlg.set_meta("datum_presenting", true)
	var target := dlg.position
	dlg.set_meta("datum_present_target", target)
	var gen := int(dlg.get_meta("datum_show_gen", 0))
	dlg.set_meta("datum_present_gen", gen)
	# Deferred: popup positioning runs AFTER the show
	# (measured — a move inside visibility_changed is
	# overwritten by the popup's own placement before it
	# returns). The deferred move lands in the same
	# frame, before the first draw, so the unpainted
	# frames still happen off-screen.
	_move_offscreen.call_deferred(dlg, target, gen)
	if not already:
		_finish_present.call_deferred(
			host, dlg, _appear_tweens)

static func _move_offscreen(dlg: AcceptDialog,
		target: Vector2i, gen: int = -1) -> void:
	if not is_instance_valid(dlg) or not dlg.visible \
			or not dlg.has_meta("datum_presenting") \
			or (gen >= 0 and gen != int(
				dlg.get_meta("datum_present_gen", -1))):
		return
	if dlg.is_embedded():
		dlg.position = Vector2i(-dlg.size.x - 64,
			-dlg.size.y - 64)
	else:
		var screen := DisplayServer.window_get_current_screen(
			dlg.get_window_id())
		var origin := DisplayServer.screen_get_position(screen)
		dlg.position = Vector2i(target.x,
			origin.y - dlg.size.y - 128)

static func _finish_present(host: Control,
		dlg: AcceptDialog, _appear_tweens: Dictionary) -> void:
	# Two frames: the first draws the content, the second
	# presents it; moving after one could still race the
	# OS compositor on a slow first paint. A reshow
	# during those frames restarts the wait for ITS
	# target, never the stale one.
	while true:
		var gen := int(dlg.get_meta("datum_present_gen", 0))
		for i in 2:
			await host.get_tree().process_frame
			if not is_instance_valid(dlg):
				return
		if gen == int(dlg.get_meta("datum_present_gen", 0)):
			break
	dlg.remove_meta("datum_presenting")
	if not dlg.visible:
		_restore_clear_color(dlg)
		return
	var target: Vector2i = dlg.get_meta("datum_present_target",
		dlg.position)
	# Appear animation, Windows-like but black-flash-safe:
	# the window is already drawn (off-screen frames
	# above), so it lands a hair low with its content
	# part-faded and settles up into place. The panel
	# itself is opaque dialog colour on every frame;
	# only content alpha and window position move. The
	# tween is bound to the dialog, so hiding it can
	# never leave a half-faded window behind.
	var rise := EditorTheme._scaled_int(8.0)
	dlg.position = target + Vector2i(0, rise)
	_fit_dialog_on_screen(dlg)
	_animate_dialog_in(host, dlg, target, _appear_tweens)
	# The matched clear colour stays for the whole
	# showing (restored on hide): with rounded corners
	# the cut corner pixels are the clear colour, and
	# restoring early put a black dot in each corner
	# against a light editor. Dialog-coloured corners
	# read as the panel itself, never black.

## Smooth, centre-anchored in-place resize for form
## dialogs. reset_size (More options, per-type rows,
## pinned help, an error line, starting-column rows)
## snaps the window to its new height; keeping the
## top-left pinned made the centre drift and the footer
## jump the full delta, which read as lag. Now the
## centre stays put: a shrink tweens size and position
## together around it, a grow (whose size the contents'
## minimum forces instantly — an embedded dialog cannot
## sit below its content, measured) lands at the
## centre-anchored position in the same frame, with no
## whole-content dimming. Sections that tween their own
## height cap/minimum (More options, the starting-column
## scroll area) mark datum_content_resize and every step
## here just re-anchors the centre, so the window
## travels smoothly instead of snapping. Report dialogs
## stay native/resizable and are never animated (a hand
## resize must not fight a tween).
static func _on_dialog_resized(host: Control,
		dlg: AcceptDialog, _appear_tweens: Dictionary) -> void:
	var new_size := dlg.size
	if dlg.has_meta("datum_presenting") or not dlg.visible \
			or not dlg.unresizable:
		dlg.set_meta("datum_last_size", new_size)
		dlg.set_meta("datum_visual_size", new_size)
		_fit_dialog_on_screen(dlg)
		return
	if dlg.has_meta("datum_size_anim") \
			and new_size == dlg.get_meta("datum_size_expected",
				Vector2i.ZERO):
		return  # our own tween step
	var from: Vector2i = dlg.get_meta("datum_visual_size",
		dlg.get_meta("datum_last_size", new_size))
	# Fractional anchor centre, kept across steps:
	# re-deriving it from the rounded integer position
	# each 1px tween step rounded the same way every
	# time and the centre crept ~5px per row added.
	# A position far from the anchor's prediction means
	# the user dragged (or re-popped) the dialog, so
	# the anchor recaptures from where it actually is.
	var centre := Vector2(dlg.position) + Vector2(from) * 0.5
	if dlg.has_meta("datum_anchor_centre"):
		var kept: Vector2 = dlg.get_meta("datum_anchor_centre")
		if (Vector2(dlg.position)
				- (kept - Vector2(from) * 0.5)).length() <= 1.5:
			centre = kept
	dlg.set_meta("datum_anchor_centre", centre)
	dlg.set_meta("datum_last_size", new_size)
	if from == new_size:
		_fit_dialog_on_screen(dlg)
		return
	_stop_appear(dlg, _appear_tweens)
	if dlg.has_meta("datum_content_resize") \
			or new_size.x >= from.x and new_size.y >= from.y:
		# Grow, or a content-driven step: size is already
		# forced, so anchor the centre now. No fade — the
		# old grow dimmed the whole dialog on every
		# + Add column click, which itself read as lag.
		dlg.remove_meta("datum_size_anim")
		dlg.set_meta("datum_visual_size", new_size)
		dlg.position = _anchored_pos(dlg, centre, new_size)
		return
	# Shrink: put the window back to the size it had a
	# frame ago and tween size + centre-anchored
	# position together.
	dlg.set_meta("datum_size_anim", true)
	dlg.set_meta("datum_size_expected", from)
	dlg.size = from
	var tw := dlg.create_tween()
	tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_method(_apply_size_step.bind(dlg, centre),
		Vector2(from), Vector2(new_size), DIALOG_RESIZE_SEC)
	_appear_tweens[dlg.get_instance_id()] = tw
	dlg.set_meta("datum_fade_tween", tw)
	tw.finished.connect(func():
		_appear_tweens.erase(dlg.get_instance_id())
		if is_instance_valid(dlg):
			dlg.remove_meta("datum_size_anim")
			dlg.set_meta("datum_visual_size", dlg.size)
			dlg.set_meta("datum_last_size", dlg.size)
			_fit_dialog_on_screen(dlg))

static func _apply_size_step(size: Vector2,
		dlg: AcceptDialog, centre: Vector2) -> void:
	if not is_instance_valid(dlg):
		return
	var step := Vector2i(size.round())
	dlg.set_meta("datum_size_expected", step)
	dlg.set_meta("datum_visual_size", step)
	dlg.size = step
	dlg.position = _anchored_pos(dlg, centre, step)

## Top-left that keeps [centre] at [size], clamped
## inside the usable rect so a dialog grown near an
## edge still lands fully on screen.
static func _anchored_pos(dlg: AcceptDialog,
		centre: Vector2, size: Vector2i) -> Vector2i:
	var pos := Vector2i(
		int(round(centre.x - size.x / 2.0)),
		int(round(centre.y - size.y / 2.0)))
	var usable := _dialog_usable_rect(dlg)
	if usable.size.x <= 0 or usable.size.y <= 0:
		return pos
	return Vector2i(
		clampi(pos.x, usable.position.x,
			maxi(usable.position.x,
				usable.position.x + usable.size.x - size.x)),
		clampi(pos.y, usable.position.y,
			maxi(usable.position.y,
				usable.position.y + usable.size.y - size.y)))

static func _restore_clear_color(dlg: AcceptDialog) -> void:
	if dlg.has_meta("datum_clear_saved"):
		RenderingServer.set_default_clear_color(
			dlg.get_meta("datum_clear_saved"))
		dlg.remove_meta("datum_clear_saved")

static func _dialog_appear_targets(dlg: AcceptDialog) -> Array:
	var targets: Array = []
	for c in dlg.get_children():
		if c is Control and c.name != "DialogBgSquare" \
				and c.name != "DialogBgRounded":
			targets.append(c)
			break
	# Footer buttons are internal children; reach them
	# through the OK button's parent so the whole dialog
	# fades as one, extra buttons included.
	var ok := dlg.get_ok_button()
	var footer := ok.get_parent() if ok else null
	if footer:
		for c in footer.get_children():
			if c is Button:
				targets.append(c)
	return targets

static func _reset_dialog_appear(dlg: AcceptDialog) -> void:
	for t in _dialog_appear_targets(dlg):
		(t as Control).modulate.a = 1.0
		(t as Control).scale = Vector2.ONE

static func _animate_dialog_in(host: Control,
		dlg: AcceptDialog, target: Vector2i,
		_appear_tweens: Dictionary) -> void:
	_stop_appear(dlg, _appear_tweens)
	_stop_close(dlg)
	var targets := _dialog_appear_targets(dlg)
	for t in targets:
		(t as Control).modulate.a = DIALOG_APPEAR_FROM
	# Bound to the dialog itself: a modal window can
	# stall the host screen's tweens, and hiding the
	# dialog kills this tween with it — the old
	# host-bound fade hung half-transparent on Windows.
	var tw := dlg.create_tween()
	tw.set_parallel(true)
	# Quint ease-out: fast first step off the panel
	# colour, long soft landing — no stiff linear
	# middle, no abrupt stop at full opacity.
	tw.set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	for t in targets:
		tw.tween_property(t, "modulate:a", 1.0,
			DIALOG_APPEAR_SEC)
	tw.tween_property(dlg, "position", target,
		DIALOG_APPEAR_SEC)
	_appear_tweens[dlg.get_instance_id()] = tw
	dlg.set_meta("datum_fade_tween", tw)
	tw.finished.connect(func():
		_appear_tweens.erase(dlg.get_instance_id())
		if is_instance_valid(dlg):
			_reset_dialog_appear(dlg))
	_drive_tween(host, dlg, tw)

## Advance [tw] by real frame time, capped. A plain
## tween consumes wall-clock delta: on a first open
## the theme/style first-build and first paint stall
## a frame for longer than the whole fade, so the
## tween completed before the compositor ever
## presented an intermediate alpha — first open
## showed no animation, second open animated. But a
## fixed 1/60 step per frame stretched the fade to
## double length whenever the editor ran under
## 60fps, which read as lag / stopping mid-way on
## close. Real delta capped at 1/30 keeps the fade
## its true length at any frame rate while a stall
## still cannot eat it whole.
static func _drive_tween(host: Control, dlg: AcceptDialog,
		tw: Tween) -> void:
	tw.pause()
	var tree := host.get_tree() if host != null \
			and is_instance_valid(host) else dlg.get_tree()
	if tree == null:
		tw.play()
		return
	# A paused tween reports is_running() == false, so
	# completion is tracked by its finished signal.
	var done := [false]
	tw.finished.connect(func(): done[0] = true)
	var last := Time.get_ticks_msec()
	while not done[0] and tw.is_valid():
		await tree.process_frame
		if not is_instance_valid(dlg) or not tw.is_valid():
			return
		if not dlg.visible and not dlg.has_meta("datum_closing"):
			return
		var now := Time.get_ticks_msec()
		var step := clampf(float(now - last) / 1000.0,
			1.0 / 240.0, 1.0 / 30.0)
		last = now
		tw.custom_step(step)

static func _stop_appear(win: Window,
		_appear_tweens: Dictionary) -> void:
	var tw: Tween = _appear_tweens.get(win.get_instance_id())
	if tw and tw.is_valid():
		tw.kill()
	_appear_tweens.erase(win.get_instance_id())


## Kill a running close fade (reopen supersedes it).
static func _stop_close(dlg: AcceptDialog) -> void:
	if dlg.has_meta("datum_close_tween"):
		var tw: Tween = dlg.get_meta("datum_close_tween")
		if tw and tw.is_valid():
			tw.kill()
		dlg.remove_meta("datum_close_tween")

## Menus: slide only (see the var note — a PopupMenu is a
## transparent window, fading it risks the black composite
## this whole design avoids). Offset before the window is
## presented, then CubicOut into the exact spot Godot
## chose; the menu is fully painted on every frame.
static func _wire_menu_appear(host: Control,
		pop: PopupMenu, _appear_tweens: Dictionary) -> void:
	if pop == null or pop.has_meta("datum_appear_wired"):
		return
	pop.set_meta("datum_appear_wired", true)
	pop.about_to_popup.connect(
		_animate_menu_in.bind(host, pop, _appear_tweens))
	pop.visibility_changed.connect(func():
		if not pop.visible:
			_stop_appear(pop, _appear_tweens))

static func _animate_menu_in(host: Control,
		pop: PopupMenu, _appear_tweens: Dictionary) -> void:
	if pop.has_meta("datum_skip_appear"):
		# Hover-switching along the menu bar lands the new
		# menu at its final position in the same frame the
		# old one hides: no slide, no gap, no flash.
		pop.remove_meta("datum_skip_appear")
		return
	if not host.is_inside_tree():
		return
	_stop_appear(pop, _appear_tweens)
	# about_to_popup fires BEFORE Godot positions the menu
	# under its button, so the final y is not known yet — but
	# the offset survives that positioning (measured: final y
	# lands exactly rise px low). Offset immediately, then
	# tween home from wherever it landed.
	var rise := int(round(EditorTheme._scaled(MENU_APPEAR_RISE)))
	pop.position.y += rise
	_menu_slide_home.call_deferred(host, pop, rise,
		_appear_tweens)

static func _menu_slide_home(host: Control,
		pop: PopupMenu, rise: int,
		_appear_tweens: Dictionary) -> void:
	if not is_instance_valid(pop) or not pop.visible:
		return
	var tw := host.create_tween()
	tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(pop, "position:y",
		pop.position.y - rise, MENU_APPEAR_SEC)
	_appear_tweens[pop.get_instance_id()] = tw
	tw.finished.connect(func():
		_appear_tweens.erase(pop.get_instance_id()))

static func _ensure_dialog_heading(host: Control,
		dlg: AcceptDialog, _theme_source_override: Theme,
		pal_fn: Callable, _dialog_headings: Dictionary,
		_dialog_head_rows: Dictionary, _dialog_help_btns: Dictionary,
		_dialog_close_btns: Dictionary,
		_dialog_bodies: Dictionary, get_drag: Callable,
		set_drag: Callable) -> void:
	var key := dlg.get_instance_id()
	var heading: Label = _dialog_headings.get(key)
	if heading == null or not is_instance_valid(heading):
		# AcceptDialog does not stack custom children — each
		# gets the same rect — so the heading goes inside the
		# dialog's one content container, wrapping the content
		# in a VBox first when it is not already a VBox.
		var customs: Array = []
		for c in dlg.get_children():
			if c is Control:
				customs.append(c)
		var content: VBoxContainer
		if customs.size() == 1 \
				and customs[0] is VBoxContainer:
			content = customs[0]
		else:
			content = VBoxContainer.new()
			content.name = "DialogContent"
			dlg.add_child(content)
			for c in customs:
				(c as Control).reparent(content)
				(c as Control).size_flags_vertical = \
					Control.SIZE_EXPAND_FILL
		if content.get_theme_constant("separation") \
				< EditorTheme._scaled_int(6.0):
			content.add_theme_constant_override("separation",
				EditorTheme._scaled_int(6.0))
		# Heading row: title left, a small ? at the right edge
		# carrying the explanation (hover it), instead of a helper
		# paragraph in the dialog body.
		var head_row := HBoxContainer.new()
		head_row.name = "DialogHeadingRow"
		content.add_child(head_row)
		content.move_child(head_row, 0)
		# Datum identity: a slim accent tick like a
		# table column marker beside the title, in the
		# editor theme's own accent colour.
		var tick := Panel.new()
		tick.name = "DialogAccentTick"
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tick.custom_minimum_size = Vector2(
			EditorTheme._scaled(3.0), EditorTheme._scaled(18.0))
		tick.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head_row.add_child(tick)
		heading = Label.new()
		heading.name = "DialogHeading"
		# _sync_dialog_heading fills the title when no
		# title bar is seen (borderless sharp); behind a
		# separate native title bar it stays the expanding
		# spacer that pushes ? to the right.
		heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		heading.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		# Long titles (a long table/column/row name) wrap
		# inside the dialog instead of widening it past
		# the form; the tooltip keeps the full title.
		heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		# An autowrap label with no minimum width reports
		# a one-letter-per-line minimum height (283px for
		# "Filter Rows") and inflates every dialog.
		heading.custom_minimum_size.x = EditorTheme._scaled(240.0)
		head_row.add_child(heading)
		var help_btn := Button.new()
		help_btn.name = "DialogHelp"
		# The editor's own Help glyph when present (a bare
		# bold "?" read as a warning); plain "?" only as the
		# outside-editor fallback. Subtle at rest, a soft
		# pill on hover (styled in _ensure_dialog_heading).
		if host.has_theme_icon("Help", "EditorIcons"):
			help_btn.icon = host.get_theme_icon(
				"Help", "EditorIcons")
		else:
			help_btn.text = "?"
		help_btn.flat = false  # flat buttons paint no hover pill
		# Click pins the help inside the dialog (below):
		# hover-only text is unreadable when long, and
		# unreachable by keyboard/touch. Focusable so Tab
		# can reach it like any other dialog control.
		help_btn.mouse_default_cursor_shape = Control.CURSOR_HELP
		help_btn.pressed.connect(func():
			var label := content.get_node_or_null(
				"DialogHelpText") as Label
			if label:
				label.visible = not label.visible
				if dlg.visible:
					dlg.reset_size())
		help_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		help_btn.custom_minimum_size = Vector2(
			EditorTheme._scaled(22.0), EditorTheme._scaled(22.0))
		head_row.add_child(help_btn)
		_dialog_help_btns[key] = help_btn
		# Pinned-help line under the heading, hidden until
		# the ? is clicked; _sync_dialog_heading keeps its
		# text current (per-type hints change live).
		var help_label := Label.new()
		help_label.name = "DialogHelpText"
		help_label.visible = false
		help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		help_label.custom_minimum_size.x = EditorTheme._scaled(320.0)
		content.add_child(help_label)
		content.move_child(help_label, 1)
		# Own close X, hidden while the native title bar
		# provides one; same cancel path as Esc / Cancel.
		var close_btn := Button.new()
		close_btn.name = "DialogClose"
		close_btn.visible = false  # native title bar has the X
		close_btn.flat = false  # flat buttons paint no hover pill
		close_btn.focus_mode = Control.FOCUS_NONE
		close_btn.tooltip_text = "Close (Esc)"
		close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		close_btn.custom_minimum_size = Vector2(
			EditorTheme._scaled(24.0), EditorTheme._scaled(24.0))
		if host.has_theme_icon("GuiClose", "EditorIcons"):
			close_btn.icon = host.get_theme_icon(
				"GuiClose", "EditorIcons")
		else:
			close_btn.text = "×"
		close_btn.pressed.connect(
			func(): _close_dialog(dlg, set_drag))
		head_row.add_child(close_btn)
		_dialog_close_btns[key] = close_btn
		# Drag-to-move by the heading row. The ?/X buttons
		# sit above the row and keep their own clicks.
		head_row.mouse_filter = Control.MOUSE_FILTER_STOP
		heading.mouse_filter = Control.MOUSE_FILTER_STOP
		head_row.gui_input.connect(func(event):
			_dialog_heading_input(dlg, event, get_drag, set_drag))
		heading.gui_input.connect(func(event):
			_dialog_heading_input(dlg, event, get_drag, set_drag))
		var sep := HSeparator.new()
		sep.name = "DialogHeadingSep"
		sep.visible = false
		content.add_child(sep)
		content.move_child(sep, 1)
		_dialog_headings[key] = heading
		_dialog_head_rows[key] = head_row
		dlg.about_to_popup.connect(_sync_dialog_heading.bind(
			dlg, _dialog_headings, _dialog_head_rows,
			_dialog_help_btns, _dialog_bodies,
			_dialog_close_btns))
	_sync_dialog_heading(dlg, _dialog_headings,
		_dialog_head_rows, _dialog_help_btns, _dialog_bodies,
		_dialog_close_btns)
	# Title-sized in the native theme's own title size and
	# the palette text color (both live, nothing hardcoded).
	var src := EditorTheme._source_theme(_theme_source_override)
	var size_px := EditorTheme._ui_font_size(_theme_source_override) + 3
	if src != null and src.has_font_size(
			"title_font_size", "Window"):
		size_px = maxi(src.get_font_size(
			"title_font_size", "Window"), size_px)
	heading.add_theme_font_size_override("font_size", size_px)
	heading.add_theme_color_override("font_color",
		(pal_fn.call() as Dictionary).text)
	var head_row2: HBoxContainer = _dialog_head_rows.get(key)
	if head_row2 != null and is_instance_valid(head_row2):
		head_row2.add_theme_constant_override("separation",
			EditorTheme._scaled_int(9.0))
		var tick2 := head_row2.get_node_or_null(
			"DialogAccentTick") as Panel
		if tick2 != null:
			tick2.add_theme_stylebox_override("panel",
				EditorTheme._flat(
					(pal_fn.call() as Dictionary).accent,
					Color(0, 0, 0, 0), 0, 2, Vector4.ZERO))
	var help_btn: Button = _dialog_help_btns.get(key)
	if help_btn != null and is_instance_valid(help_btn):
		var pal: Dictionary = pal_fn.call()
		help_btn.add_theme_color_override("font_color", pal.faint)
		help_btn.add_theme_color_override(
			"font_hover_color", pal.text)
		help_btn.add_theme_color_override(
			"icon_normal_color", pal.faint)
		help_btn.add_theme_color_override(
			"icon_hover_color", pal.text)
		help_btn.add_theme_font_size_override("font_size",
			maxi(EditorTheme._ui_font_size(_theme_source_override) - 1, 10))
		# Soft round pill on hover, nothing at rest.
		var pill := EditorTheme._scaled_int(11.0)
		help_btn.add_theme_stylebox_override("normal",
			EditorTheme._flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0,
				pill, EditorTheme._scaled_margins(Vector4(2, 2, 2, 2))))
		help_btn.add_theme_stylebox_override("hover",
			EditorTheme._flat(pal.hover, Color(0, 0, 0, 0), 0,
				pill, EditorTheme._scaled_margins(Vector4(2, 2, 2, 2))))
		help_btn.add_theme_stylebox_override("pressed",
			EditorTheme._flat(pal.pressed, Color(0, 0, 0, 0), 0,
				pill, EditorTheme._scaled_margins(Vector4(2, 2, 2, 2))))
	var close_btn: Button = _dialog_close_btns.get(key)
	if close_btn != null and is_instance_valid(close_btn):
		var cpal: Dictionary = pal_fn.call()
		var cpill := EditorTheme._scaled_int(11.0)
		close_btn.add_theme_stylebox_override("normal",
			EditorTheme._flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0,
				cpill, EditorTheme._scaled_margins(Vector4(2, 2, 2, 2))))
		close_btn.add_theme_stylebox_override("hover",
			EditorTheme._flat(cpal.hover, Color(0, 0, 0, 0), 0,
				cpill, EditorTheme._scaled_margins(Vector4(2, 2, 2, 2))))
		close_btn.add_theme_stylebox_override("pressed",
			EditorTheme._flat(cpal.pressed, Color(0, 0, 0, 0), 0,
				cpill, EditorTheme._scaled_margins(Vector4(2, 2, 2, 2))))
		close_btn.add_theme_color_override(
			"font_color", (pal_fn.call() as Dictionary).muted)
		close_btn.add_theme_color_override(
			"font_hover_color", (pal_fn.call() as Dictionary).text)
		close_btn.add_theme_color_override(
			"icon_normal_color", (pal_fn.call() as Dictionary).muted)
		close_btn.add_theme_color_override(
			"icon_hover_color", (pal_fn.call() as Dictionary).text)

## Heading text follows the window title (Add/Insert/Edit
## Column, Validation Report/Extension Actions…), synced on
## about_to_popup since titles are set right before popping.
## A dialog_text body would render above the heading (the
## internal label comes first), so it moves into a body
## label under the heading instead.
## The explanation a dialog's ? carries. Static text is
## set once by the builder; dynamic text (Add Column's
## per-type hint) re-sets it as the form changes.
static func _dialog_help(dlg: AcceptDialog, text: String,
		_dialog_headings: Dictionary,
		_dialog_head_rows: Dictionary, _dialog_help_btns: Dictionary,
		_dialog_bodies: Dictionary,
		_dialog_close_btns: Dictionary = {}) -> void:
	if dlg == null:
		return
	dlg.set_meta("datum_help_text", text)
	_sync_dialog_heading(dlg, _dialog_headings,
		_dialog_head_rows, _dialog_help_btns, _dialog_bodies,
		_dialog_close_btns if _dialog_close_btns else {})

## The heading X: the Esc/Cancel path with a short fade
## out first, then hide + canceled, so per-dialog cancel
## landings run unchanged once the dialog is gone.
static func _close_dialog(dlg: AcceptDialog,
		set_drag: Callable) -> void:
	set_drag.call({})
	_animate_dialog_out(dlg, func(): dlg.canceled.emit())

## Fade/settle out, then hide and run [done] (the
## canceled signal for the heading X, so per-dialog
## cancel landings run unchanged, just after the fade).
## Content only — the panel stays opaque dialog colour,
## so no transparent frame ever composites. A dialog
## already hidden, or a second close mid-fade, finishes
## immediately. Esc/Cancel keep the native instant hide
## (AcceptDialog owns that path and apply handlers rely
## on it); this covers the dialog's own close control.
static func _animate_dialog_out(dlg: AcceptDialog,
		done: Callable = Callable()) -> void:
	if dlg == null or not is_instance_valid(dlg) \
			or not dlg.visible \
			or dlg.has_meta("datum_closing"):
		if dlg != null and is_instance_valid(dlg) \
				and dlg.visible \
				and not dlg.has_meta("datum_closing"):
			dlg.hide()
		if done.is_valid() and (dlg == null
				or not is_instance_valid(dlg)
				or not dlg.has_meta("datum_closing")):
			done.call()
		return
	dlg.set_meta("datum_closing", true)
	# Closing inside the appear's 200ms left both tweens
	# driving alpha/position, and the appear's finish
	# snapped content back to full opacity mid-close —
	# text flashing back after the panel had melted.
	if dlg.has_meta("datum_fade_tween"):
		var old_tw: Tween = dlg.get_meta("datum_fade_tween")
		if old_tw and old_tw.is_valid():
			old_tw.kill()
	dlg.gui_disable_input = true
	var gen := int(dlg.get_meta("datum_show_gen", 0))
	var popup_gen := int(dlg.get_meta("datum_popup_gen", 0))
	var home := dlg.position
	var tw := dlg.create_tween()
	tw.set_parallel(true)
	# Same duration as the appear and the same 8px travelled back down, but
	# quad ease-out, not the appear's quint: quint close drops alpha fast
	# then leaves a near-invisible ghost for the last ~90ms, which reads as
	# slower than the appear and blocks the next dialog. Quad keeps moving
	# every frame to true zero. Every layer fades together — content,
	# rounded panel AND the page-colour square behind them. The square would
	# otherwise stay opaque while the rest would melt over it, so whatever
	# was behind the dialog (the empty-state icon) would stay masked by a
	# background-coloured frame until hide() would pop it into view.
	# transparent_bg for the close lets the embedded/native window composite
	# what is actually behind, revealed gradually as the layers fade;
	# about_to_popup restores opaque so the appear keeps its black-flash
	# protection.
	dlg.transparent_bg = true
	tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	for t in _dialog_appear_targets(dlg):
		tw.tween_property(t, "modulate:a",
			0.0, DIALOG_CLOSE_SEC)
	for bg_name in ["DialogBgRounded", "DialogBgSquare"]:
		var bg := dlg.get_node_or_null(bg_name) as Control
		if bg != null:
			tw.tween_property(bg, "modulate:a", 0.0,
				DIALOG_CLOSE_SEC)
	tw.tween_property(dlg, "position",
		home + Vector2i(0, EditorTheme._scaled_int(8.0)),
		DIALOG_CLOSE_SEC)
	dlg.set_meta("datum_close_tween", tw)
	tw.chain().tween_callback(func():
		if not is_instance_valid(dlg):
			return
		dlg.remove_meta("datum_close_tween")
		dlg.remove_meta("datum_closing")
		dlg.gui_disable_input = false
		# A handler that re-popped this dialog during
		# the fade wins: never hide the new showing,
		# and never emit the superseded cancel.
		if int(dlg.get_meta("datum_show_gen", 0)) != gen \
				or int(dlg.get_meta(
					"datum_popup_gen", 0)) != popup_gen:
			return
		if true:
			# No alpha/position reset here: resetting in
			# the same frame as hide() let a native
			# window present one last full-opacity frame
			# at the home position — a flash at the end
			# of the fade. The dialog stays faded while
			# hidden; about_to_popup re-arms it.
			dlg.set_meta("datum_closed_faded", true)
			dlg.hide()
		if done.is_valid():
			done.call())
	_drive_tween(null, dlg, tw)

## Every close path animates, not just the heading X: OK
## (dialog_hide_on_ok off, confirmed drives the fade then
## hide), Cancel (the button's internal hide+canceled is
## replaced by fade, then canceled), and Esc
## (dialog_close_on_escape off, window_input drives the
## same path as the X). Confirmed/canceled handlers run
## unchanged; the dialog hides one short fade later. Wired
## once, after cancel buttons exist.
static func _wire_dialog_close(dlg: AcceptDialog,
		set_drag: Callable) -> void:
	if dlg == null or dlg is FileDialog \
			or dlg.has_meta("datum_close_wired"):
		return
	dlg.set_meta("datum_close_wired", true)
	# Form dialogs already run dialog_hide_on_ok=false:
	# their apply handler validates and hides manually
	# (animated at those hide sites), or keeps the
	# dialog open on an error / while fetching. Only
	# dialogs that hid themselves on OK get the
	# confirmed-driven fade here.
	if dlg.dialog_hide_on_ok:
		dlg.dialog_hide_on_ok = false
		dlg.confirmed.connect(func():
			_animate_dialog_out(dlg))
	dlg.dialog_close_on_escape = false
	dlg.canceled.connect(func():
		_animate_dialog_out(dlg))
	dlg.window_input.connect(func(event):
		if event is InputEventKey and event.pressed \
				and not event.echo \
				and not (event as InputEventKey).ctrl_pressed \
				and not (event as InputEventKey).alt_pressed \
				and not (event as InputEventKey).shift_pressed \
				and not (event as InputEventKey).meta_pressed \
				and (event as InputEventKey).keycode \
					== KEY_ESCAPE and dlg.visible:
			_close_dialog(dlg, set_drag))
	var cancel: Button = null
	if dlg is ConfirmationDialog:
		cancel = (dlg as ConfirmationDialog).get_cancel_button()
	else:
		for c in dlg.get_ok_button().get_parent().get_children():
			if c is Button and c != dlg.get_ok_button():
				cancel = c as Button
				break
	if cancel != null:
		for conn in cancel.pressed.get_connections():
			cancel.pressed.disconnect(conn.callable)
		cancel.pressed.connect(func():
			_close_dialog(dlg, set_drag))

## Drag a dialog by its heading. event positions
## are window-local: the grab point inside the window stays
## fixed, so each motion moves the window by (local - grab);
## that holds for native windows and embedded subwindows
## alike, with no screen-coordinate conversion.
static func _dialog_heading_input(dlg: AcceptDialog,
		event: InputEvent, get_drag: Callable,
		set_drag: Callable) -> void:
	if event is InputEventMouseButton \
			and event.button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			set_drag.call({"dlg": dlg,
				"grab": mb.global_position})
		elif (get_drag.call() as Dictionary).get("dlg") == dlg:
			set_drag.call({})
	elif event is InputEventMouseMotion \
			and (get_drag.call() as Dictionary).get("dlg") == dlg \
			and (event as InputEventMouseMotion).button_mask \
				& MOUSE_BUTTON_MASK_LEFT:
		var mm := event as InputEventMouseMotion
		var delta := mm.global_position \
			- ((get_drag.call() as Dictionary).grab as Vector2)
		if delta != Vector2.ZERO:
			# Borderless sharp dialogs have no OS title bar
			# to rescue them: an unbounded heading drag
			# could park the whole window off-screen with
			# only Esc as a way back. Keep the heading
			# strip inside the usable rect (see clamp).
			dlg.position = _clamp_dialog_pos(
				dlg.position + Vector2i(delta), dlg.size,
				_dialog_usable_rect(dlg))

## The rect a dragged dialog must stay reachable in: the
## screen's usable area for a native window, the editor
## viewport for an embedded subwindow. An empty rect (no
## display yet) means no clamp.
static func _dialog_usable_rect(dlg: AcceptDialog) -> Rect2i:
	if dlg.is_embedded():
		# dlg.get_viewport() is the dialog's OWN viewport
		# (its size), which clamped a grown dialog to the
		# top-left corner; the parent control's viewport
		# is the editor window the dialog floats in.
		var parent := dlg.get_parent() as Control
		var vp := parent.get_viewport() if parent else null
		return Rect2i(Vector2i.ZERO, Vector2i(vp.get_visible_rect().size)) \
			if vp else Rect2i()
	var screen := DisplayServer.window_get_current_screen(
		dlg.get_window_id())
	return DisplayServer.screen_get_usable_rect(screen)

## Keep a dragged dialog grabbable: its top edge (the
## heading strip) stays inside the usable rect and at
## least a hand's width of it stays on each side, so the
## heading can always be grabbed again. The body may
## hang past the bottom/sides like a native window's.
static func _clamp_dialog_pos(pos: Vector2i, size: Vector2i,
		usable: Rect2i) -> Vector2i:
	if usable.size.x <= 0 or usable.size.y <= 0:
		return pos
	var keep := mini(EditorTheme._scaled_int(96.0),
		maxi(size.x, 1))
	return Vector2i(
		clampi(pos.x, usable.position.x - size.x + keep,
			usable.position.x + usable.size.x - keep),
		clampi(pos.y, usable.position.y,
			usable.position.y + usable.size.y
			- EditorTheme._scaled_int(32.0)))

## Pull a grown form dialog back inside the usable rect:
## whole dialog when it fits, top-left corner when it is
## bigger than the rect (heading + first fields stay
## reachable). Only unresizable form dialogs — a report
## dialog the user sized by hand is left where it is.
static func _fit_dialog_on_screen(dlg: AcceptDialog) -> void:
	# While presenting off-screen (first frames), a size
	# change must not clamp the dialog back on screen
	# before it has drawn — that is the black frame
	# returning through the side door.
	if not dlg.visible or not dlg.unresizable \
			or dlg.has_meta("datum_presenting"):
		return
	var usable := _dialog_usable_rect(dlg)
	if usable.size.x <= 0 or usable.size.y <= 0:
		return
	var pos := dlg.position
	pos.x = clampi(pos.x, usable.position.x,
		maxi(usable.position.x,
			usable.position.x + usable.size.x - dlg.size.x))
	pos.y = clampi(pos.y, usable.position.y,
		maxi(usable.position.y,
			usable.position.y + usable.size.y - dlg.size.y))
	if pos != dlg.position:
		dlg.position = pos

## True when no title bar will actually be seen. Measured
## in the real editor, both ways a report dialog can open
## DO show one: embedded (single-window mode) Godot draws
## its embedded title bar with title + X, and a separate
## native window gets the OS title bar. Only the sharp
## borderless form dialogs have none, in either mode.
## (A titleless Statistics screenshot from a headless X
## capture was the capture box having no window manager
## to draw the native title bar — not the dialog.) So the
## internal heading is the title exactly when the window
## is borderless; showing it for embedded reports doubled
## the title and the X under Godot's own embedded bar.
## FileDialogs keep their native picker layout untouched.
static func _dialog_needs_own_title(dlg: AcceptDialog) -> bool:
	return dlg.borderless and not dlg is FileDialog

## Widest line of [text] in the label's own live font:
## the measure every wrap-width below is built from, so a
## short sentence opens a short window at any editor font
## size or display scale instead of a fixed-width box with
## a dead strip down its right side.
static func _label_text_width(label: Label,
		text: String) -> float:
	var font := label.get_theme_font("font", "Label")
	var font_size := label.get_theme_font_size(
		"font_size", "Label")
	var widest := 0.0
	for line in text.split("\n"):
		widest = maxf(widest, font.get_string_size(line,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
	return widest

static func _sync_dialog_heading(dlg: AcceptDialog,
		_dialog_headings: Dictionary,
		_dialog_head_rows: Dictionary, _dialog_help_btns: Dictionary,
		_dialog_bodies: Dictionary,
		_dialog_close_btns: Dictionary = {}) -> void:
	var key := dlg.get_instance_id()
	var own_title := _dialog_needs_own_title(dlg)
	var heading: Label = _dialog_headings.get(key)
	if heading != null and is_instance_valid(heading):
		# Borderless (sharp): the internal title is the
		# title. Otherwise the embedded/OS title bar
		# carries it and the label is only the spacer
		# pushing ? right — never twice.
		heading.text = dlg.title if own_title else ""
		heading.tooltip_text = dlg.title
		heading.visible = true
		# Measured title, capped so a long name wraps in the form
		# instead of widening it; a fixed 240 floor would widen
		# every narrow dialog whose title (or native-title
		# spacer) needs less.
		heading.custom_minimum_size.x = clampf(
			_label_text_width(heading, heading.text),
			EditorTheme._scaled(160.0),
			EditorTheme._scaled(240.0))
	var help_btn: Button = _dialog_help_btns.get(key)
	var help_text := str(dlg.get_meta("datum_help_text", "")) \
		if dlg.has_meta("datum_help_text") else ""
	if help_btn != null and is_instance_valid(help_btn):
		help_btn.visible = help_text != ""
		help_btn.tooltip_text = help_text
		var content := help_btn.get_parent().get_parent() \
				if help_btn.get_parent() else null
		var help_label := content.get_node_or_null(
			"DialogHelpText") as Label if content else null
		if help_label:
			help_label.text = help_text
			if help_text == "":
				help_label.visible = false
			else:
				# Pinned help wraps at the dialog's own
				# content width, measured from its
				# siblings: a fixed 320 widened narrow
				# forms (Rename) and left a dead strip
				# plus extra lines in wide ones.
				var content_w: float = content.custom_minimum_size.x
				for sib in content.get_children():
					var ctrl := sib as Control
					if ctrl == null or ctrl == help_label \
							or not ctrl.visible:
						continue
					content_w = maxf(content_w,
						ctrl.get_combined_minimum_size().x)
				help_label.custom_minimum_size.x = minf(
					maxf(_label_text_width(help_label,
						help_text),
						EditorTheme._scaled(280.0)),
					maxf(content_w,
						EditorTheme._scaled(280.0)))
	var close_btn: Button = _dialog_close_btns.get(key)
	if close_btn != null and is_instance_valid(close_btn):
		# The X rides with the title: where no title bar
		# is seen there is no native X either.
		close_btn.visible = own_title
	# Heading row shows for the own title/close, or for
	# ? help on a native dialog; otherwise it was a dead
	# blank strip doubling the title band.
	var head_row: Control = _dialog_head_rows.get(key)
	if head_row != null and is_instance_valid(head_row):
		head_row.visible = own_title or help_text != ""
		var content := head_row.get_parent()
		if content:
			var sep := content.get_node_or_null(
				"DialogHeadingSep") as Control
			if sep:
				sep.visible = own_title
	if dlg.dialog_text != "":
		var body: Label = _dialog_bodies.get(key)
		if body == null or not is_instance_valid(body):
			body = Label.new()
			body.name = "DialogBody"
			body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			# Pre-measure floor: at zero width the autowrap
			# minimum height is one word per line, and the
			# popup can size from that before the measured
			# width below lands.
			body.custom_minimum_size.x = \
				EditorTheme._scaled(440.0)
			var body_row: Control = _dialog_head_rows.get(key)
			var content := body_row.get_parent() \
				if body_row != null \
				and is_instance_valid(body_row) else null
			if content != null:
				content.add_child(body)
				content.move_child(body, 2)
			else:
				dlg.add_child(body)
			_dialog_bodies[key] = body
		body.text = dlg.dialog_text
		# Measured body, floored for the footer buttons
		# and capped so a long path wraps: a fixed 440
		# opened every short confirm ("Clear all 3
		# rows…?") with a dead strip on the right.
		body.custom_minimum_size.x = clampf(
			_label_text_width(body, body.text),
			EditorTheme._scaled(320.0),
			EditorTheme._scaled(440.0))
		dlg.dialog_text = ""

## Refit the dialog a control lives in when its content
## changed while it is open (history cleared, a report
## re-run shorter): the window kept its old size and the
## shrunken report floated over dead space under Close.
## No-op before popup — the opener refits and centres.
static func _refit_visible_dialog(ctrl: Control) -> void:
	var n: Node = ctrl.get_parent()
	while n != null:
		if n is AcceptDialog:
			if (n as AcceptDialog).visible:
				(n as AcceptDialog).reset_size()
			return
		n = n.get_parent()

## Size a report label to its text: a valid table is one
## line and must not open a fixed 560x360 empty box, while a
## long issue list grows to a cap and scrolls from there.
## Measured from the label's own rendered content, not a
## font estimate: the theme font-size item can differ from
## the size the editor actually renders at, the estimate
## counted the trailing newline as an extra row and
## double-counted wrapped rows against its own padding —
## together they left a tall dead strip under the Mermaid
## text in the Relationship Graph (and under every other
## report). get_content_width/height are the layout the
## user will see, at the width the label will get.
static func _size_report(label: RichTextLabel, text: String,
		max_width: float = 0.0) -> void:
	if label.text != text:
		label.text = text
	var pad := EditorTheme._scaled(24.0)
	var cap := max_width if max_width > 0.0 \
		else EditorTheme._scaled(640.0)
	# Widen to the cap first so autowrap does not fold a
	# long line before its true width is measured; then
	# measure height at the width the label will keep, so
	# the wrapping counted is the wrapping shown.
	label.size = Vector2(cap, label.size.y)
	var widest := float(label.get_content_width())
	var width := clampf(widest + pad,
		minf(EditorTheme._scaled(420.0), cap), cap)
	label.size = Vector2(width, label.size.y)
	var vpad := 0.0
	var sb := label.get_theme_stylebox(
		"normal", "RichTextLabel")
	if sb != null:
		vpad = sb.content_margin_top \
			+ sb.content_margin_bottom
	label.custom_minimum_size = Vector2(width, clampf(
		float(label.get_content_height()) + vpad
			+ EditorTheme._scaled(12.0),
		EditorTheme._scaled(34.0), EditorTheme._scaled(360.0)))
	_refit_visible_dialog(label)
