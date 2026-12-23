@tool
extends EditorPlugin
## Registers the Datum main screen + the DatumRowRef inspector picker.
## Double-clicking a DatumTable resource opens it in the main screen
## (unsaved edits in another table are never silently discarded).
var editor: Control
var inspector: EditorInspectorPlugin
var _palette_registered := false
var _save_guard: Node
var _datum_active := false

## Ctrl+S guard: _input runs in reverse tree order, so
## another addon's main screen enabled after Datum hears
## the chord first — and a hidden screen can still carry
## visible=true (its dock parent is what hides), so its
## _input happily saved its file / let Godot save the 3D
## scene while the user was inside Datum. No move_child
## inside Datum's own dock can fix that: the dock holds
## only Datum. This guard sits as the LAST child of the
## editor root window while Datum is the active screen,
## so it hears Ctrl+S before every other screen and
## forwards it to Datum alone; while Datum is not active
## it does not process input at all, so nothing is stolen
## from 2D/3D/Script/other addons.
class SaveGuard:
	extends Node
	var editor_ref: Control
	func _input(event: InputEvent) -> void:
		if is_instance_valid(editor_ref) \
				and editor_ref.has_method("_handle_save_chord") \
				and bool(editor_ref.call("_handle_save_chord", event)):
			get_viewport().set_input_as_handled()

## Godot gives plugins no main-screen tab order API (the
## Datum tab appends after the built-in screens and cannot
## be dragged), so quick access comes from the editor
## command palette instead: Ctrl+Shift+P anywhere in the
## editor, type "Datum". Commands are removed on exit so
## disabling the plugin leaves no dead entries behind.
const _PALETTE_KEYS := ["datum/open_datum",
	"datum/new_table", "datum/table_browser"]

func _register_palette_commands() -> void:
	if _palette_registered:
		return
	var interface := get_editor_interface()
	if interface == null:
		return
	var palette := interface.get_command_palette()
	if palette == null:
		return
	palette.add_command("Datum: Open Datum",
		_PALETTE_KEYS[0], _palette_open_datum)
	palette.add_command("Datum: New Table",
		_PALETTE_KEYS[1], _palette_new_table)
	palette.add_command("Datum: Table Browser (All Tables)",
		_PALETTE_KEYS[2], _palette_table_browser)
	_palette_registered = true

func _unregister_palette_commands() -> void:
	if not _palette_registered:
		return
	_palette_registered = false
	var interface := get_editor_interface()
	if interface == null:
		return
	var palette := interface.get_command_palette()
	if palette == null:
		return
	for key in _PALETTE_KEYS:
		palette.remove_command(key)

func _palette_open_datum() -> void:
	var interface := get_editor_interface()
	if interface != null:
		interface.set_main_screen_editor("Datum")

func _palette_new_table() -> void:
	_palette_open_datum()
	# Same unsaved-changes guard as File > New table:
	# opening the dialog directly would let Create
	# discard a dirty table with no prompt.
	if is_instance_valid(editor) \
			and editor.has_method("_confirm_discard") \
			and editor.has_method("_open_new_table_dialog"):
		editor.call_deferred("_confirm_discard",
			Callable(editor, "_open_new_table_dialog"))

func _palette_table_browser() -> void:
	_palette_open_datum()
	if is_instance_valid(editor) \
			and editor.has_method("show_table_browser"):
		editor.call_deferred("show_table_browser")

func _enter_tree() -> void:
	var fresh_editor := not is_instance_valid(editor)
	if fresh_editor:
		editor = preload("datum_editor.gd").new()
		editor.name = "Datum"
		get_editor_interface().get_editor_main_screen().add_child(editor)
	elif editor.get_parent() == null:
		# Orphaned externally (removed from the main screen but
		# not freed): the early return this replaces left the
		# plugin registered with no screen at all. Re-add it,
		# hidden like a fresh screen.
		get_editor_interface().get_editor_main_screen().add_child(editor)
		fresh_editor = true
	if not is_instance_valid(inspector):
		inspector = preload("datum_inspector.gd").new()
		add_inspector_plugin(inspector)
	# Only a fresh screen starts hidden: partial re-entry (the
	# inspector was freed externally) must not hide the screen
	# the user is looking at.
	if fresh_editor:
		_make_visible(false)
	_register_palette_commands()
	# Godot 4.8 dock system: _make_visible(true) is not
	# called when the Datum workspace is selected (only
	# the initial false arrives), so main_screen_changed
	# is the reliable active-screen signal for the guard.
	if not main_screen_changed.is_connected(_on_main_screen_changed):
		main_screen_changed.connect(_on_main_screen_changed)
	_install_save_guard.call_deferred()

func _install_save_guard() -> void:
	if is_instance_valid(_save_guard):
		_set_datum_active(_datum_active)
		return
	if get_tree() == null or get_tree().root == null:
		return
	_save_guard = SaveGuard.new()
	_save_guard.name = "DatumSaveGuard"
	(_save_guard as SaveGuard).editor_ref = editor
	_save_guard.set_process_input(false)
	get_tree().root.add_child(_save_guard)
	_set_datum_active(_datum_active)
	# Session restore can reopen the editor already on
	# Datum before any main_screen_changed fires.
	for i in 10:
		await get_tree().process_frame
		if not is_instance_valid(_save_guard) \
				or not is_instance_valid(editor):
			return
	if editor.is_visible_in_tree():
		_set_datum_active(true)

func _on_main_screen_changed(screen_name: String) -> void:
	_set_datum_active(screen_name == "Datum")

func _set_datum_active(active: bool) -> void:
	_datum_active = active
	if not is_instance_valid(_save_guard):
		return
	(_save_guard as SaveGuard).editor_ref = editor
	_save_guard.set_process_input(active)
	if active and _save_guard.get_parent() != null:
		# Last root child hears _input first; re-assert on
		# every activation in case another addon added its
		# own late node since Datum was last shown.
		_save_guard.get_parent().move_child(_save_guard, -1)

## A typed-but-uncommitted cell is an unsaved change that the
## dirty flag does not know about yet; every dirty check below
## commits it first, or Ctrl+S / disable / open-other silently
## lost the typed edit (the editor's own discard dialog already
## commits for exactly this reason).
## True when the typed cell landed (or nothing was
## pending). A refused typed edit is unsaved work the
## dirty flag never saw: treating it as landed closed
## the editor / disabled the plugin over it silently.
func _commit_editor() -> bool:
	return _commit_editor_of(editor)

## Static so the refused-edit rule is testable without an
## EditorPlugin instance (virtual outside the editor).
static func _commit_editor_of(ed) -> bool:
	if is_instance_valid(ed) \
			and ed.has_method("_commit_focused_door"):
		return bool(ed.call("_commit_focused_door"))
	if is_instance_valid(ed) and ed.has_method("_commit_focused"):
		ed.call("_commit_focused")
	return true

## Save a dirty table that has a path. True when nothing needed
## saving or the save landed; false when unsaved changes remain
## (never saved, or the save failed) so callers can say so
## instead of dropping them silently.
func _save_dirty() -> bool:
	return _save_dirty_of(editor)

static func _save_dirty_of(editor) -> bool:
	if not is_instance_valid(editor):
		return true
	# The landing blank behind the table browser is dirty by
	# construction (never saved) but is not a table the user
	# opened or made — _confirm_discard already exempts it.
	# Without the same exemption here, quitting the editor or
	# disabling the plugin on a fresh project printed an ERROR
	# that unsaved changes "will be lost" though there were none.
	if editor.get("_has_open_table") == false:
		return true
	if not _commit_editor_of(editor):
		return false  # refused typed edit: not saved, not clean
	if not bool(editor.get("dirty")):
		return true
	if str(editor.get("path")) == "" or not editor.has_method("save_table"):
		return false
	editor.call("save_table")
	return not bool(editor.get("dirty"))

func _exit_tree() -> void:
	_unregister_palette_commands()
	if main_screen_changed.is_connected(_on_main_screen_changed):
		main_screen_changed.disconnect(_on_main_screen_changed)
	_datum_active = false
	if is_instance_valid(_save_guard):
		# queue_free, not remove+free: on editor shutdown
		# _exit_tree runs while the root is busy removing
		# children and remove_child errors (measured).
		_save_guard.set_process_input(false)
		_save_guard.queue_free()
	_save_guard = null
	# is_instance_valid, not truthiness: a freed inspector must not
	# abort _exit_tree before the editor screen is freed below.
	if is_instance_valid(inspector):
		remove_inspector_plugin(inspector)
	inspector = null
	if is_instance_valid(editor):
		# Disabling the plugin frees the editor: a dirty table
		# with a path is saved first (same rule as
		# _save_external_data), not silently dropped with the
		# main screen. When the save cannot land, the editor's
		# own status line dies with it, so report to Output.
		var path := str(editor.get("path"))
		if not _save_dirty():
			push_error("Datum: unsaved changes to %s could not be saved before the plugin was disabled and will be lost"
				% (path if path != "" else "a never-saved table"))
		# Free now, not queue_free: re-enabling the plugin in the same
		# frame must not leave two "Datum" main screens behind.
		if editor.get_parent():
			editor.get_parent().remove_child(editor)
		editor.free()
	editor = null

func _has_main_screen() -> bool:
	return true

## Closing the editor with a dirty never-saved table would otherwise lose it
## silently: no status meant no prompt, and _save_external_data cannot save
## a table with no path. Report it so Godot asks first. The message names
## the Cancel route honestly — confirming the close cannot save a
## never-saved table (there is no path to write), so the save has to happen
## in Datum before closing. A dirty table WITH a path keeps its autosave:
## try it here, and only report when the write actually failed, so the
## prompt never fires for work that saves itself. Scene closes are not
## Datum's: the table is not part of any scene, so those calls return empty.
func _get_unsaved_status(for_scene: String) -> String:
	return _unsaved_status_of(editor, for_scene)

static func _unsaved_status_of(editor, for_scene: String) -> String:
	if for_scene != "":
		return ""
	if not is_instance_valid(editor):
		return ""
	if editor.get("_has_open_table") == false:
		return ""  # landing blank: nothing the user made
	if not _commit_editor_of(editor):
		# A typed cell counts as unsaved — and a refused one counts double:
		# dirty would never flip, so the close would otherwise proceed over
		# it without a word.
		return "Datum has a typed cell edit that was refused and is not saved. Cancel, then fix it in Datum before closing."
	if not bool(editor.get("dirty")):
		return ""
	var table: Variant = editor.get("table")
	var tname := str(table.get("table_name")) \
		if table is Object else "Datum table"
	var path := str(editor.get("path"))
	if path == "":
		return "Datum table '%s' has never been saved and will be lost if the editor closes now. Cancel, then save it in Datum (Ctrl+S) before closing." % tname
	if _save_dirty_of(editor):
		return ""  # autosaved, like _save_external_data
	return "Datum table '%s' (%s) has unsaved changes that could not be written. Cancel, then fix the save in Datum before closing." % [tname, path]

## Ctrl+S / Save All in the editor also saves a dirty table that
## already has a path. A never-saved table is left alone here:
## save_table() would pop its Save-As dialog unprompted.
func _save_external_data() -> void:
	# Path first: a never-saved table keeps its typed cell in the
	# editor without a surprise Save-As dialog. With a path,
	# _save_dirty commits the typed cell before checking dirty.
	if is_instance_valid(editor) and str(editor.get("path")) != "" \
			and not _save_dirty():
		push_warning("Datum: could not save the dirty table at %s; unsaved changes remain in the Datum screen"
			% str(editor.get("path")))

func _make_visible(v: bool) -> void:
	_set_datum_active(v)
	if is_instance_valid(editor):
		editor.visible = v
		# Showing the screen lands keyboard focus on it (browser search /
		# edited cell / next step), like Godot's own main screens — it would
		# otherwise stay in whichever dock held it, so typing would go
		# there.
		if v and editor.has_method("_on_screen_shown"):
			editor.call("_on_screen_shown")

func _get_plugin_name() -> String:
	return "Datum"

func _get_plugin_icon() -> Texture2D:
	var interface := get_editor_interface()
	if interface == null:
		return null  # asked before _enter_tree / during shutdown
	var theme := interface.get_editor_theme()
	if theme == null:
		return null
	if theme.has_icon("Spreadsheet", "EditorIcons"):
		return theme.get_icon("Spreadsheet", "EditorIcons")
	if theme.has_icon("FileList", "EditorIcons"):
		return theme.get_icon("FileList", "EditorIcons")
	return null

func _handles(object: Object) -> bool:
	return object is DatumTable

## Compared through _deep_copy's bounded form, never raw ==:
## a cyclic corrupt cell made columns/rows == print engine
## "Max recursion reached" ERRORs (and a shared-substructure
## DAG compare expands exponentially), while both sides here
## carry "<circular>"/"<truncated>" placeholders and compare
## cleanly in bounded time.
static func _same_contents(a: Variant, b: Variant) -> bool:
	# editor_meta rides along: it carries the lock and the
	# conditional-format rules, so tables differing only
	# there are not the same contents — calling them equal
	# kept the stale lock/rules on open, or dropped an
	# in-memory meta edit on the reload-from-disk path.
	return a is DatumTable and b is DatumTable \
		and DatumTable._deep_copy((a as DatumTable).columns) \
			== DatumTable._deep_copy((b as DatumTable).columns) \
		and DatumTable._deep_copy((a as DatumTable).rows) \
			== DatumTable._deep_copy((b as DatumTable).rows) \
		and DatumTable._deep_copy((a as DatumTable).editor_meta) \
			== DatumTable._deep_copy((b as DatumTable).editor_meta) \
		and (a as DatumTable).table_name == (b as DatumTable).table_name

## Hand the resource object itself to the editor (unsaved, or
## carrying in-memory changes the file does not have). Reset
## per-table state first — a stale undo stack from the previous
## table would overwrite this one on Ctrl+Z — and mark dirty:
## the object differs from disk by definition here.
func _adopt_table(table: DatumTable) -> void:
	# The editor's own hand-over restores widths AND the
	# table's lock / conditional rules (editor_meta or the
	# saved path), like open_table. Restoring widths only
	# here opened a locked table unlocked, and its next save
	# wrote the lock away.
	if editor.has_method("adopt_table"):
		editor.call("adopt_table", table)
		return
	if editor.has_method("_reset_state"):
		editor.call("_reset_state")
	editor.set("table", table)
	editor.set("path", table.resource_path)
	if editor.has_method("_restore_widths"):
		editor.call("_restore_widths")
	if editor.has_method("_restore_table_prefs"):
		editor.call("_restore_table_prefs")
	editor.set("dirty", true)
	if editor.has_method("refresh"):
		editor.call("refresh")

func _edit(object: Object) -> void:
	if not is_instance_valid(editor) or not (object is DatumTable):
		return
	_commit_editor()  # a typed cell counts as unsaved below
	var table := object as DatumTable
	# Already editing this exact table: reloading would reset undo
	# history and clear the dirty flag over unsaved edits. The same
	# file through a different resource instance (Save As does not
	# adopt the path into the edited object) is the same table too —
	# unless its contents differ and nothing here is unsaved, which
	# means the file changed outside the editor (git pull, another
	# tool): then fall through and reload instead of showing stale
	# rows as if they were the file.
	if editor.get("table") == table:
		_make_visible(true)
		return
	if table.resource_path != "" and str(editor.get("path")) == table.resource_path:
		if _same_contents(editor.get("table"), table) \
				or bool(editor.get("dirty")):
			_make_visible(true)
			return
	var open_it := func() -> void:
		if not is_instance_valid(editor):
			return
		if table.resource_path == "" or not editor.has_method("open_table"):
			_adopt_table(table)
		else:
			# Reloading from disk is only safe when the object matches the
			# file. An in-memory-modified resource (columns/rows edited in
			# the Inspector, another tool, a DatumRowRef's table) would
			# otherwise lose those changes silently here; a deleted file
			# would likewise leave the object unopenable. Adopt the object
			# (dirty) in both cases; a clean object still gets the fresh
			# disk copy, so external file changes are seen.
			var disk: Variant = null
			if not (table.resource_path.begins_with("res://") \
					or table.resource_path.begins_with("user://")) \
					or FileAccess.file_exists(table.resource_path):
				disk = ResourceLoader.load(table.resource_path, "",
					ResourceLoader.CACHE_MODE_IGNORE)
			if disk is DatumTable and _same_contents(table, disk):
				editor.call("open_table", table.resource_path)
			else:
				_adopt_table(table)
		_make_visible(true)
	# Reuse the editor's own unsaved-changes confirmation when present;
	# without it, keep editing the current table rather than lose work.
	if bool(editor.get("dirty")) and editor.has_method("_confirm_discard"):
		editor.call("_confirm_discard", open_it)
		_make_visible(true)
	elif bool(editor.get("dirty")):
		_make_visible(true)
	else:
		open_it.call()

