@tool
class_name DatumExtensions
extends RefCounted
## Extension API: a static registry where game / editor code plugs
## custom validators, exporters, importers, Analyze actions and
## cell editors into Datum without forking the addon. Core
## only — nothing here touches EditorInterface, so the same
## registrations work in the editor, in a running game and in
## headless CI. The editor reads list_*() to build its Validate /
## Import / Export / Analyze menus, calls the run_*() actions, and
## asks create_cell_editor() for a custom Control per grid / Row
## Editor cell; game code may call them directly.
##
## DatumExtensions.register_validator("balance",
## func(table): return ["damage too high"] if ... else [])
## var report := DatumExtensions.run_validators(table)
## for issue in report.issues: print(issue.message)
##
## Contracts (every Callable takes exactly ONE argument; wrap
## defaults / extra state in a lambda — a bound Callable whose
## remaining argument count is 1 is fine):
## - validator: Callable(table) -> Array of issues. An issue is
## a String, or a Dictionary {message, row?, column?,
## severity?} (row_id / id and text / error are accepted as
## aliases for row / message). [] means "no issues". A bare
## String or Dictionary is accepted as one issue. Anything
## else — including null, which is also what a validator that
## script-errors mid-call returns — is reported as a named
## error for that validator, never a crash, and the remaining
## validators still run.
## - exporter: Callable(table) -> String / PackedByteArray
## content, or {ok, error, content} / {ok, error, bytes}.
## - importer: Callable(text: String) -> DatumTable, or
## {ok, error, table}. Text formats only; a binary importer
## can base64 / latin-1 its payload or read the file itself
## from a path passed as the text.
## - analyze: Callable(table) -> String report, or
## {ok, error, report} ("text" accepted for "report").
## - cell editor: register_cell_editor(name, matcher, factory).
## matcher is a column type String ("int", "color", "struct"…)
## or a predicate Callable(column) -> bool for column-specific
## editors (match on name / category / rules). factory is
## Callable(context) -> Control, or {ok, error, control};
## {ok: false, error: ""} declines that cell / surface and the
## next candidate (else the built-in editor) is used. context
## carries {name, table, row_id, column, column_name, type,
## value, in_panel, locked, commit, cancel}: commit(value)
## -> bool validates and stores through the editor (one Undo
## step; false = refused, reason in the status bar), cancel()
## -> bool discards back to the stored value. A returned
## Control may instead pull-push: get_cell_value() is read on
## Enter / focus-exit / refresh, set_cell_value(value) is
## called on cancel and when the other surface commits, and
## the signals cell_value_committed(value) /
## cell_edit_cancelled() are honoured when present. Predicate
## matches win over type matches; within each, registration
## order wins. Whole-column cells only — array elements and
## struct fields keep their built-in editors.
##
## Registration is refused (nothing is stored) with a named
## {ok: false, error: "..."} when the name is blank / has line
## breaks, the name is already taken in that kind, an exporter /
## importer extension is malformed or already claimed in that
## kind, or the Callable is invalid / does not take exactly one
## argument. Names are case-sensitive. The registry is process
## state: register from your plugin's _enter_tree (and
## unregister in _exit_tree) or an autoload's _ready; nothing is
## written into table files. clear_all() exists for tests and
## wipes every registration, including other code's. The first
## registration also hooks the scene root's tree_exiting to
## clear the registry at shutdown: on Godot 4.7.2 a lambda left
## registered at exit corrupts the heap during teardown, and
## nobody should have to remember to unregister to quit
## cleanly (unregistering in _exit_tree is still polite). One
## exception: registering from a SceneTree script's _init(),
## before the main loop exists, cannot hook anything — register
## in _initialize() instead, or clear_all() before quit().

const KINDS := ["validator", "exporter", "importer", "analyze",
	"cell_editor"]
## Findings kept in a validator report, like validate() /
## import issue lists: a validator returning 200k issues
## built 200k normalised dicts + messages (and the editor
## then rendered them all) instead of a capped report with
## the total named. issue_count stays the true total.
const _MAX_VALIDATOR_ISSUES := 200

static var _validators := {}
static var _exporters := {}
static var _importers := {}
static var _analyze_actions := {}
static var _cell_editors := {}
# Bumped whenever the cell-editor registry changes, so the
# editor can cache predicate matches per column and know when
# that cache is stale without re-running predicates per cell.
static var _cell_editor_generation := 0

static func _registry(kind: String) -> Dictionary:
	match kind:
		"validator": return _validators
		"exporter": return _exporters
		"importer": return _importers
		"analyze": return _analyze_actions
		"cell_editor": return _cell_editors
	return {}

static func _kind_label(kind: String) -> String:
	match kind:
		"validator": return "validator"
		"exporter": return "exporter"
		"importer": return "importer"
		"analyze": return "Analyze action"
		"cell_editor": return "cell editor"
	return kind

static func _fail(error: String) -> Dictionary:
	return {"ok": false, "error": error}

## True for a freed Object. `v is X` script-errors when the
## left operand is a freed instance, so every `is` check on a
## value user code handed back goes through this first.
static func _is_freed(v: Variant) -> bool:
	return typeof(v) == TYPE_OBJECT and not is_instance_valid(v)

## A registered Callable whose object was freed after
## registration: calling it script-errors ("null::method")
## and the run function aborts into {} — no ok, no error, the
## failure unnamed. Every run action checks this first and
## names the registration instead, like the freed
## where_callable in DatumQuery.
static func _callable_dead(callable: Callable) -> bool:
	return not callable.is_valid()

## A short, log-safe rendering of an unexpected return value.
static func _describe(v: Variant) -> String:
	if _is_freed(v):
		return "<freed Object>"
	if v == null: return "null"
	if v is Array or v is Dictionary \
			or DatumTable._is_packed_array(v):
		# str() of a cyclic container spammed engine
		# recursion ERRORs and built the whole expansion
		# for an 80-char line (DatumQuery._describe's rule).
		return "%s with %d entries" % [type_string(typeof(v)),
			v.size()]
	var text := str(v).replace("\n", " ")
	if text.length() > 80:
		text = text.substr(0, 77) + "..."
	return "%s (%s)" % [text, type_string(typeof(v))]

## [usable, ok] for a hook report's ok field. bool() has no
## String/Array constructor, so {"ok": "false", ...}
## script-errored inside the run action and the caller got
## {} — no ok, no error, the failure unnamed. A bool (or a
## finite number, as bool() read it) is the verdict; NAN/INF
## is a hook bug value, not a verdict (NAN != 0 read it as a
## clean success on every door), and anything else is refused
## by name at the call site.
static func _report_ok(report: Dictionary) -> Array:
	var v: Variant = report.get("ok", false)
	if _is_freed(v):
		return [false, false]
	if v is bool:
		return [true, v]
	if v is int:
		return [true, v != 0]
	if v is float and is_finite(v):
		return [true, v != 0.0]
	return [false, false]

## The failure text for a report whose ok read false: its
## error String as-is, the without-a-reason line when it
## carries none, and a named refusal for a non-String error
## (str() of a cyclic Dictionary error spammed recursion
## ERRORs and handed back its expansion as the message).
static func _report_error(report: Dictionary,
		what: String) -> String:
	var e: Variant = report.get("error", "")
	if _is_freed(e):
		return "%s reported failure with a freed Object as its error" % what
	if e is String or e is StringName:
		return str(e) if str(e) != "" else \
			"%s reported failure without a reason" % what
	if e == null:
		return "%s reported failure without a reason" % what
	return "%s reported failure with a non-String error: %s" \
		% [what, _describe(e)]

## "" when a success report's error field is usable, else the
## named refusal. The docs promise a non-String error is
## refused by name, but only the failure branch checked it:
## {ok: true, error: 42, ...} sailed through every door, so a
## hook bug that stuffed a code/object into error read as a
## clean success. A non-blank String error beside ok=true is
## the same contradiction in text form — every door dropped
## it and reported a clean success — so it is named too.
## Absent / null / blank errors stay usable.
static func _report_error_type_issue(report: Dictionary,
		what: String) -> String:
	if not report.has("error"):
		return ""
	var e: Variant = report.get("error")
	if e == null:
		return ""
	if e is String or e is StringName:
		if str(e).strip_edges() == "":
			return ""
		return "%s returned a report with ok=true and error %s; return ok=false with the error, or ok=true with error \"\"" \
			% [what, _describe(e)]
	if _is_freed(e):
		return "%s returned a report whose 'error' is a freed Object, expected a String" % what
	return "%s returned a report whose 'error' is %s, expected a String" \
		% [what, _describe(e)]

## First control/invisible code point in text, or -1. Invisible
## /bidi characters too, like row ids: a zero-width or U+202E
## name looks identical to (or visually reorders into) another
## registration in every menu and error line while keying a
## different entry. Visible text, ZWNJ/ZWJ included, stays legal.
static func _invisible_code(text: String) -> int:
	for i in text.length():
		var code := text.unicode_at(i)
		if code < 32 or code == 127 \
				or (code >= 0x80 and code <= 0x9F) \
				or code == 0xAD or code == 0x180E \
				or code == 0x200B or code == 0x200E \
				or code == 0x200F \
				or (code >= 0x202A and code <= 0x202E) \
				or (code >= 0x2060 and code <= 0x2064) \
				or (code >= 0x2066 and code <= 0x206F) \
				or code == 0xFEFF or code == 0xFFFC:
			return code
	return -1

## "" when the name is usable, else why not. Names end up in
## menus and error messages, so line breaks / control characters
## are refused rather than sanitised silently.
static func _name_issue(kind: String, name: String) -> String:
	var label := _kind_label(kind)
	if name.strip_edges() == "":
		return "Cannot register %s: name is empty" % label
	if name != name.strip_edges():
		return "Cannot register %s '%s': name has leading/trailing spaces" % [label, name]
	if name.length() > 128:
		return "Cannot register %s: name is longer than 128 characters" % label
	var code := _invisible_code(name)
	if code >= 0:
		# No raw name echo: the invisible character
		# itself would spoof the refusal line.
		return "Cannot register %s: name contains control or invisible characters (U+%04X)" % [label, code]
	return ""

## "" when the description is usable, else why not. It renders
## on one dialog line beside the name, so it gets the name's
## control/invisible refusal: a newline or U+202E description
## spoofed extra dialog lines while the name door refused the
## same text.
static func _description_issue(kind: String,
		description: String) -> String:
	var code := _invisible_code(description)
	if code >= 0:
		return "Cannot register %s: description contains control or invisible characters (U+%04X)" % [_kind_label(kind), code]
	return ""

static func _callable_issue(kind: String, name: String,
		callable: Callable, role: String = "Callable") -> String:
	var label := _kind_label(kind)
	if not callable.is_valid():
		return "Cannot register %s '%s': %s is not valid" % [label, name, role]
	if callable.get_argument_count() != 1:
		return "Cannot register %s '%s': %s must take exactly 1 argument (it takes %d); wrap it: func(x): return mine(x)" % [label, name, role, callable.get_argument_count()]
	return ""

## Normalised extension ("csv"), or "" when malformed. A leading
## dot is accepted and stripped; compound extensions such as
## "tar.gz" are allowed, empty segments are not.
static func _clean_extension(ext: String) -> String:
	var e := ext.strip_edges().to_lower()
	if e.begins_with("."):
		e = e.substr(1)
	if e == "" or e.length() > 32:
		return ""
	for segment in e.split("."):
		if segment == "":
			return ""
		for i in segment.length():
			var code := segment.unicode_at(i)
			var ok := (code >= 97 and code <= 122) \
				or (code >= 48 and code <= 57) \
				or code == 95 or code == 45  # _ -
			if not ok:
				return ""
	return e

## Clear the registry when the scene root exits (game quit /
## editor shutdown). Connected once, on first registration;
## root.tree_exiting does not fire on scene changes. Without
## this, a lambda still registered at exit crashes Godot
## 4.7.2 during teardown (verified: method Callables and 4.8
## are fine, lambdas on 4.7.2 are not, wherever they are
## stored). Retried on register/run because the main loop may
## not exist yet at first registration (SceneTree _init).
static func _ensure_shutdown_hook() -> void:
	var loop := Engine.get_main_loop()
	if not (loop is SceneTree):
		return
	var root := (loop as SceneTree).root
	if root != null and not root.tree_exiting.is_connected(clear_all):
		root.tree_exiting.connect(clear_all)

## The registered name a new one look-alike-collides with
## ("" when none): café-NFC and café-NFD render as one
## menu entry yet keyed two registrations, the spoof the
## invisible-character refusal beside this exists to
## prevent. Names stay case-sensitive (documented), so
## only canonical composition folds here.
static func _name_twin(registry: Dictionary, name: String) -> String:
	var key := DatumText._decomposed(name)
	for other in registry:
		if str(other) != name \
				and DatumText._decomposed(str(other)) == key:
			return str(other)
	return ""

static func _register(kind: String, name: String, ext: String,
		callable: Callable, description: String) -> Dictionary:
	var issue := _name_issue(kind, name)
	if issue != "":
		return _fail(issue)
	issue = _description_issue(kind, description)
	if issue != "":
		return _fail(issue)
	var registry := _registry(kind)
	if registry.has(name):
		return _fail("Cannot register %s '%s': name is already registered (unregister it first)" % [_kind_label(kind), name])
	var twin := _name_twin(registry, name)
	if twin != "":
		return _fail("Cannot register %s '%s': name differs only by unicode composition from registered '%s' (the two look identical)" % [_kind_label(kind), name, twin])
	var clean_ext := ""
	if kind == "exporter" or kind == "importer":
		clean_ext = _clean_extension(ext)
		if clean_ext == "":
			return _fail("Cannot register %s '%s': extension '%s' is not a valid file extension" % [_kind_label(kind), name, ext])
		for other in registry:
			if str(registry[other].get("extension", "")) == clean_ext:
				return _fail("Cannot register %s '%s': extension '.%s' is already claimed by %s '%s'" % [_kind_label(kind), name, clean_ext, _kind_label(kind), str(other)])
	issue = _callable_issue(kind, name, callable)
	if issue != "":
		return _fail(issue)
	_ensure_shutdown_hook()
	registry[name] = {"name": name, "kind": kind,
		"extension": clean_ext, "callable": callable,
		"description": description}
	return {"ok": true, "error": "", "name": name, "kind": kind,
		"extension": clean_ext}

static func _unregister(kind: String, name: String) -> Dictionary:
	var registry := _registry(kind)
	if not registry.has(name):
		return _fail("Cannot unregister %s '%s': no such %s is registered" % [_kind_label(kind), name, _kind_label(kind)])
	registry.erase(name)
	if kind == "cell_editor":
		_cell_editor_generation += 1
	return {"ok": true, "error": "", "name": name, "kind": kind}

static func _list(kind: String) -> Array:
	var out: Array = []
	for entry in _registry(kind).values():
		var info := {"name": entry.name, "kind": kind,
			"extension": entry.extension,
			"description": entry.description}
		if kind == "cell_editor":
			info["matcher_kind"] = entry.matcher_kind
			info["type"] = entry.type
		out.append(info)
	return out

static func _names(kind: String) -> Array:
	return _registry(kind).keys()

static func _has(kind: String, name: String) -> bool:
	return _registry(kind).has(name)

static func _callable_of(kind: String, name: String) -> Callable:
	var registry := _registry(kind)
	if not registry.has(name):
		return Callable()
	return registry[name].callable

static func _info(kind: String, name: String) -> Dictionary:
	var registry := _registry(kind)
	if not registry.has(name):
		return {}
	var entry: Dictionary = registry[name]
	var info := {"name": entry.name, "kind": kind,
		"extension": entry.extension,
		"description": entry.description}
	if kind == "cell_editor":
		info["matcher_kind"] = entry.matcher_kind
		info["type"] = entry.type
	return info

# --- Registration -------------------------------------------------

## Register a custom validator: Callable(table) -> Array of
## issue Strings / {message, row?, column?, severity?} dicts.
static func register_validator(name: String, callable: Callable,
		description: String = "") -> Dictionary:
	return _register("validator", name, "", callable, description)

## Register a custom exporter for a file extension ("yaml",
## ".yaml" and "tar.gz" spellings all normalise).
static func register_exporter(name: String, extension: String,
		callable: Callable, description: String = "") -> Dictionary:
	return _register("exporter", name, extension, callable, description)

## Register a custom importer for a file extension. An importer
## and an exporter may claim the same extension; two importers
## (or two exporters) may not.
static func register_importer(name: String, extension: String,
		callable: Callable, description: String = "") -> Dictionary:
	return _register("importer", name, extension, callable, description)

## Register a custom Analyze action: Callable(table) -> String
## report (shown copyable in the editor, printed in CI).
static func register_analyze_action(name: String,
		callable: Callable, description: String = "") -> Dictionary:
	return _register("analyze", name, "", callable, description)

## Register a custom cell editor. matcher is a column type
## String ("int", "enum", "struct"… — every type in
## DatumTable.TYPES, case-insensitive) for a type-wide editor, or
## a predicate Callable(column) -> bool for a column-specific
## one (match on the column's name / category / rules; the
## column handed over is a copy, mutating it changes nothing).
## factory is Callable(context) -> Control (see the header for
## the context and the commit/cancel + pull-push contracts).
## Predicate matches beat type matches; within each kind the
## first registered wins, so unregister to replace an editor.
static func register_cell_editor(name: String, matcher: Variant,
		factory: Callable, description: String = "") -> Dictionary:
	var issue := _name_issue("cell_editor", name)
	if issue != "":
		return _fail(issue)
	issue = _description_issue("cell_editor", description)
	if issue != "":
		return _fail(issue)
	if _cell_editors.has(name):
		return _fail("Cannot register cell editor '%s': name is already registered (unregister it first)" % name)
	var twin := _name_twin(_cell_editors, name)
	if twin != "":
		return _fail("Cannot register cell editor '%s': name differs only by unicode composition from registered '%s' (the two look identical)" % [name, twin])
	var matcher_kind := ""
	var type := ""
	var predicate := Callable()
	if _is_freed(matcher):
		return _fail("Cannot register cell editor '%s': matcher is a freed Object; pass a column type String or a Callable(column) -> bool predicate" % name)
	if matcher is String or matcher is StringName:
		matcher_kind = "type"
		type = str(matcher).strip_edges().to_lower()
		if not (type in DatumTable.TYPES):
			return _fail("Cannot register cell editor '%s': unknown column type '%s' (known types: %s; or pass a Callable(column) -> bool predicate)" % [name, str(matcher), ", ".join(DatumTable.TYPES)])
	elif matcher is Callable:
		matcher_kind = "predicate"
		predicate = matcher
		issue = _callable_issue("cell_editor", name, predicate,
			"predicate Callable(column)")
		if issue != "":
			return _fail(issue)
	else:
		return _fail("Cannot register cell editor '%s': matcher must be a column type String or a Callable(column) -> bool predicate, got %s" % [name, _describe(matcher)])
	issue = _callable_issue("cell_editor", name, factory,
		"factory Callable(context)")
	if issue != "":
		return _fail(issue)
	_ensure_shutdown_hook()
	_cell_editors[name] = {"name": name, "kind": "cell_editor",
		"extension": "", "callable": factory,
		"description": description, "matcher_kind": matcher_kind,
		"type": type, "predicate": predicate}
	_cell_editor_generation += 1
	return {"ok": true, "error": "", "name": name,
		"kind": "cell_editor", "extension": "",
		"matcher_kind": matcher_kind, "type": type}

static func unregister_validator(name: String) -> Dictionary:
	return _unregister("validator", name)

static func unregister_exporter(name: String) -> Dictionary:
	return _unregister("exporter", name)

static func unregister_importer(name: String) -> Dictionary:
	return _unregister("importer", name)

static func unregister_analyze_action(name: String) -> Dictionary:
	return _unregister("analyze", name)

static func unregister_cell_editor(name: String) -> Dictionary:
	return _unregister("cell_editor", name)

# --- Listing --------------------------------------------------------

## Metadata for every registration of one kind, in registration
## order: [{name, kind, extension, description}]. Callables are
## deliberately not included; run them through the run_* actions.
static func list_validators() -> Array: return _list("validator")
static func list_exporters() -> Array: return _list("exporter")
static func list_importers() -> Array: return _list("importer")
static func list_analyze_actions() -> Array: return _list("analyze")
## Cell editors carry matcher_kind ("type" / "predicate") and
## type ("" for predicates) on top of the common fields.
static func list_cell_editors() -> Array: return _list("cell_editor")

## Everything at once, for building menus: {validators,
## exporters, importers, analyze_actions, cell_editors}.
static func list_all() -> Dictionary:
	return {"validators": list_validators(),
		"exporters": list_exporters(),
		"importers": list_importers(),
		"analyze_actions": list_analyze_actions(),
		"cell_editors": list_cell_editors()}

static func validator_names() -> Array: return _names("validator")
static func exporter_names() -> Array: return _names("exporter")
static func importer_names() -> Array: return _names("importer")
static func analyze_action_names() -> Array: return _names("analyze")
static func cell_editor_names() -> Array: return _names("cell_editor")

static func has_validator(name: String) -> bool:
	return _has("validator", name)
static func has_exporter(name: String) -> bool:
	return _has("exporter", name)
static func has_importer(name: String) -> bool:
	return _has("importer", name)
static func has_analyze_action(name: String) -> bool:
	return _has("analyze", name)
static func has_cell_editor(name: String) -> bool:
	return _has("cell_editor", name)

static func validator_info(name: String) -> Dictionary:
	return _info("validator", name)
static func exporter_info(name: String) -> Dictionary:
	return _info("exporter", name)
static func importer_info(name: String) -> Dictionary:
	return _info("importer", name)
static func analyze_action_info(name: String) -> Dictionary:
	return _info("analyze", name)
static func cell_editor_info(name: String) -> Dictionary:
	return _info("cell_editor", name)

## The registered Callable itself (invalid Callable when the
## name is unknown), for callers that need to invoke it their
## own way. Prefer the run_* actions: they normalise returns and
## name failures instead of propagating them.
static func get_validator(name: String) -> Callable:
	return _callable_of("validator", name)
static func get_exporter(name: String) -> Callable:
	return _callable_of("exporter", name)
static func get_importer(name: String) -> Callable:
	return _callable_of("importer", name)
static func get_analyze_action(name: String) -> Callable:
	return _callable_of("analyze", name)
## The cell editor's factory Callable(context) -> Control.
static func get_cell_editor(name: String) -> Callable:
	return _callable_of("cell_editor", name)

## The exporter / importer claiming an extension, {} when none.
## Extension matching ignores case and a leading dot.
static func exporter_for_extension(extension: String) -> Dictionary:
	return _for_extension("exporter", extension)

static func importer_for_extension(extension: String) -> Dictionary:
	return _for_extension("importer", extension)

static func _for_extension(kind: String, extension: String) -> Dictionary:
	var clean := _clean_extension(extension)
	if clean == "":
		return {}
	for entry in _registry(kind).values():
		if str(entry.extension) == clean:
			return _info(kind, str(entry.name))
	return {}

static func counts() -> Dictionary:
	return {"validators": _validators.size(),
		"exporters": _exporters.size(),
		"importers": _importers.size(),
		"analyze_actions": _analyze_actions.size(),
		"cell_editors": _cell_editors.size()}

## Changes whenever a cell editor is registered / unregistered
## / cleared. The editor keys its per-column predicate-match
## cache on this; other code can use it to notice registry
## changes without polling names.
static func cell_editor_generation() -> int:
	return _cell_editor_generation

## Remove every registration of every kind. For tests and for a
## plugin shutting down its own extensions — it also removes
## registrations other code made, so prefer unregister_* in
## production code.
static func clear_all() -> Dictionary:
	var removed := _validators.size() + _exporters.size() \
		+ _importers.size() + _analyze_actions.size() \
		+ _cell_editors.size()
	_validators.clear()
	_exporters.clear()
	_importers.clear()
	_analyze_actions.clear()
	if not _cell_editors.is_empty():
		_cell_editors.clear()
		_cell_editor_generation += 1
	return {"ok": true, "error": "", "removed": removed}

static func clear_validators() -> void: _validators.clear()
static func clear_exporters() -> void: _exporters.clear()
static func clear_importers() -> void: _importers.clear()
static func clear_analyze_actions() -> void: _analyze_actions.clear()
static func clear_cell_editors() -> void:
	if not _cell_editors.is_empty():
		_cell_editors.clear()
		_cell_editor_generation += 1

# --- Running validators ---------------------------------------------

static func _table_issue(table: Variant, what: String) -> String:
	if table == null:
		return "%s: table is null" % what
	if not (table is DatumTable):
		return "%s: expected a DatumTable, got %s" % [what, _describe(table)]
	return ""

## Normalised issue, {} for a non-issue entry, or {"_error": reason} for an
## issue-shaped entry with no usable message: "" / {"message": ""} would
## otherwise become an issue reading "[name] " or "[name] Dictionary with 1
## entries", which tells the user nothing and cannot be told apart from a
## real finding.
static func _normalise_issue(validator: String,
		entry: Variant) -> Dictionary:
	if entry is String or entry is StringName:
		if str(entry).strip_edges() == "":
			return {"_error": "Validator '%s' returned an empty issue message (return [] for ok, or a message naming the problem)" % validator}
		return {"validator": validator, "message": str(entry),
			"row": "", "column": "", "severity": "error"}
	if entry is Dictionary:
		var issue: Dictionary = (entry as Dictionary).duplicate()
		var message := ""
		for key in ["message", "text", "error"]:
			if (issue.get(key) is String \
					or issue.get(key) is StringName) \
					and str(issue[key]).strip_edges() != "":
				message = str(issue[key])
				break
		if message == "":
			return {"_error": "Validator '%s' returned an issue Dictionary with no message (use {message, row?, column?, severity?})" % validator}
		issue["validator"] = validator
		issue["message"] = message
		# A present-but-non-String location would otherwise drop to ""
		# silently, so the finding would lose the row/column it named and
		# read as a table-wide issue. A usable alias still wins over a junk
		# primary; no usable spelling at all is named in errors, like the
		# empty message.
		var row := ""
		var row_seen := false
		for key in ["row", "row_id", "id"]:
			if not issue.has(key):
				continue
			row_seen = true
			if issue.get(key) is String or issue.get(key) is StringName:
				row = str(issue[key])
				row_seen = false
				break
		if row_seen:
			return {"_error": "Validator '%s' returned an issue whose row is %s, expected a String row id" % [validator, _describe(issue.get("row", issue.get("row_id", issue.get("id"))))]}
		issue["row"] = row
		if issue.has("column") \
				and not (issue.get("column") is String
				or issue.get("column") is StringName):
			return {"_error": "Validator '%s' returned an issue whose column is %s, expected a String column name" % [validator, _describe(issue.get("column"))]}
		issue["column"] = str(issue.get("column", ""))
		var severity := str(issue.get("severity", "error")) \
			if issue.get("severity") is String \
			or issue.get("severity") is StringName else "error"
		severity = severity.strip_edges().to_lower()
		issue["severity"] = severity if severity != "" else "error"
		return issue
	return {}

## Run one validator by name. Returns the same report shape as
## run_validators(), scoped to that validator.
static func run_validator(name: String, table: Variant) -> Dictionary:
	if not _validators.has(name):
		return {"ok": false,
			"error": "No validator named '%s' is registered" % name,
			"issues": [], "messages": [],
			"errors": [{"validator": name,
				"error": "No validator named '%s' is registered" % name}],
			"validators_run": [], "issue_count": 0}
	return _run_validators([name], table)

## Run every registered validator (registration order) over a
## table and aggregate: {ok, error, issues, messages, errors,
## validators_run, issue_count}. ok is true only when no issues
## were found and no validator failed. issues are normalised
## {validator, message, row, column, severity, ...} dicts;
## messages is the same findings as "[name] message" strings,
## ready to append to DatumTable.validate()'s output. A validator
## that returns the wrong type (or script-errors, which reads
## back as null) lands in errors under its own name and does
## not stop the others. With no validators registered the
## report is ok with zero issues.
static func run_validators(table: Variant) -> Dictionary:
	_ensure_shutdown_hook()
	return _run_validators(_validators.keys(), table)

static func _run_validators(names: Array, table: Variant) -> Dictionary:
	var issue := _table_issue(table, "run_validators")
	if issue != "":
		return {"ok": false, "error": issue, "issues": [],
			"messages": [], "errors": [], "validators_run": [],
			"issue_count": 0}
	var issues: Array = []
	var messages: Array = []
	var errors: Array = []
	var total_issues := 0
	var total_errors := 0
	var ran: Array = []
	# Snapshot entries up front: a validator that unregisters another (or
	# clears all) mid-run would otherwise script-error the lookup and return
	# {} — the run finishes over the set it started with.
	var snapshot: Array = []
	for name in names:
		if _validators.has(name):
			snapshot.append([name, _validators[name]])
	for pair in snapshot:
		var name: String = pair[0]
		var entry: Dictionary = pair[1]
		ran.append(name)
		if _callable_dead(entry.callable):
			total_errors += 1
			if errors.size() < _MAX_VALIDATOR_ISSUES:
				errors.append({"validator": name,
				"error": "Validator '%s' cannot run: its Callable's object was freed after registration (re-register it)" % name})
			continue
		var result: Variant = (entry.callable as Callable).call(table)
		if _is_freed(result):
			total_errors += 1
			if errors.size() < _MAX_VALIDATOR_ISSUES:
				errors.append({"validator": name,
				"error": "Validator '%s' returned a freed Object, expected an Array of issue strings/dicts ([] for ok)" % name})
			continue
		var entries: Array = []
		if result is Array:
			entries = result
		elif result is String or result is StringName \
				or result is Dictionary:
			entries = [result]
		else:
			total_errors += 1
			if errors.size() < _MAX_VALIDATOR_ISSUES:
				errors.append({"validator": name,
				"error": "Validator '%s' returned %s, expected an Array of issue strings/dicts ([] for ok)" % [name, _describe(result)]})
			continue
		for item in entries:
			var normalised := _normalise_issue(str(name), item)
			if normalised.has("_error"):
				total_errors += 1
				if errors.size() < _MAX_VALIDATOR_ISSUES:
					errors.append({"validator": name,
						"error": str(normalised["_error"])})
			elif normalised.is_empty():
				total_errors += 1
				if errors.size() < _MAX_VALIDATOR_ISSUES:
					errors.append({"validator": name,
						"error": "Validator '%s' returned a non-issue entry: %s (expected String or Dictionary)" % [name, _describe(item)]})
			else:
				total_issues += 1
				if issues.size() < _MAX_VALIDATOR_ISSUES:
					issues.append(normalised)
					messages.append("[%s] %s"
						% [name, normalised.message])
	if total_issues > issues.size():
		var summary := "…and %d more issues (%d total)" \
			% [total_issues - issues.size(), total_issues]
		issues.append({"validator": "", "message": summary,
			"row": "", "column": "", "severity": "error"})
		messages.append(summary)
	if total_errors > errors.size():
		errors.append({"validator": "",
			"error": "…and %d more validator errors (%d total)"
				% [total_errors - errors.size(), total_errors]})
	return {"ok": total_issues == 0 and total_errors == 0,
		"error": "", "issues": issues, "messages": messages,
		"errors": errors, "validators_run": ran,
		"issue_count": total_issues}

# --- Running exporters / importers ----------------------------------

## Run an exporter: {ok, error, name, extension, content,
## bytes}. content is the text form ("" for a bytes-only
## result), bytes the UTF-8 / raw form, so either consumer can
## use the result without converting.
static func run_exporter(name: String, table: Variant) -> Dictionary:
	_ensure_shutdown_hook()
	var base := {"ok": false, "error": "", "name": name,
		"extension": "", "content": "", "bytes": PackedByteArray()}
	if not _exporters.has(name):
		base.error = "No exporter named '%s' is registered" % name
		return base
	base.extension = str(_exporters[name].extension)
	var issue := _table_issue(table, "Exporter '%s'" % name)
	if issue != "":
		base.error = issue
		return base
	if _callable_dead(_exporters[name].callable):
		base.error = "Exporter '%s' cannot run: its Callable's object was freed after registration (re-register it)" % name
		return base
	var result: Variant = (_exporters[name].callable as Callable).call(table)
	if _is_freed(result):
		base.error = "Exporter '%s' returned a freed Object, expected String / PackedByteArray / {ok, error, content}" % name
		return base
	if result is Dictionary:
		var report: Dictionary = result
		var verdict := _report_ok(report)
		if not bool(verdict[0]):
			base.error = "Exporter '%s' returned a report whose 'ok' is %s, expected a bool" \
				% [name, _describe(report.get("ok"))]
			return base
		if not bool(verdict[1]):
			base.error = _report_error(report,
				"Exporter '%s'" % name)
			return base
		var error_issue := _report_error_type_issue(report,
			"Exporter '%s'" % name)
		if error_issue != "":
			base.error = error_issue
			return base
		# Present payload keys are validated, not shadowed:
		# {content: "", bytes: "hi"} exported empty under
		# ok=true (the empty content hid the junk bytes),
		# {bytes: "hi"} exported the string as text, and
		# two disagreeing payloads silently dropped one.
		# 'text' is the alias Analyze actions already accept
		# for their report, and the key this addon's own
		# to_csv_report/to_json_report carry: an exporter
		# returning {ok, text} was refused as "returned
		# null", which named neither the key it sent nor
		# the key expected.
		for key in ["content", "text"]:
			if report.has(key) and not (report[key] is String
					or report[key] is StringName):
				base.error = "Exporter '%s' returned a report whose '%s' is %s, expected a String" \
					% [name, key, _describe(report[key])]
				return base
		if report.has("bytes") \
				and not (report.bytes is PackedByteArray):
			base.error = "Exporter '%s' returned a report whose 'bytes' is %s, expected a PackedByteArray" \
				% [name, _describe(report.bytes)]
			return base
		if report.has("content") and report.has("text") \
				and str(report.content) != str(report.text):
			base.error = "Exporter '%s' returned 'content' and 'text' that disagree; return one payload" % name
			return base
		var text_payload: Variant = report.get("content",
			report.get("text", null))
		if text_payload != null and report.has("bytes") \
				and str(text_payload).to_utf8_buffer() \
					!= report.bytes:
			base.error = "Exporter '%s' returned 'content' and 'bytes' that disagree; return one payload" % name
			return base
		if text_payload == null and not report.has("bytes"):
			base.error = "Exporter '%s' returned a report with no 'content', 'text' or 'bytes' payload, expected {ok, error, content}" % name
			return base
		result = text_payload if text_payload != null \
			else report.bytes
		if _is_freed(result):
			base.error = "Exporter '%s' returned a freed Object as its content, expected String / PackedByteArray" % name
			return base
	if result is String or result is StringName:
		base.content = str(result)
		base.bytes = str(result).to_utf8_buffer()
	elif result is PackedByteArray:
		base.bytes = result
		# Content is the text form only when the bytes
		# are text: decoding binary output as UTF-8
		# spammed Unicode errors and handed back U+FFFD
		# mojibake under ok=true, indistinguishable from
		# a real text export. Bytes stay exact either way.
		var raw := result as PackedByteArray
		base.content = raw.get_string_from_utf8() \
			if not raw.has(0) and DatumIO._is_valid_utf8(raw) \
			else ""
	else:
		base.error = "Exporter '%s' returned %s, expected String / PackedByteArray / {ok, error, content}" % [name, _describe(result)]
		return base
	base.ok = true
	return base

## Run an exporter and write the result to a path. Refuses when
## the path's extension does not match the exporter's claimed
## extension (a ".yaml" exporter writing "weapons.json" is a
## bug, not a feature). Parent folders are created.
static func export_to_file(name: String, table: Variant,
		path: String) -> Dictionary:
	path = DatumText._clean_path(path)
	# Validate the path BEFORE running the exporter: its side effects would
	# otherwise execute even when the path was then refused
	# (import_from_file already checked first).
	if _exporters.has(name):
		var claimed := str(_exporters[name].extension)
		var refusal := ""
		if path.strip_edges() == "":
			refusal = "Exporter '%s': path is empty" % name
		elif DatumText._escapes_project(path):
			refusal = "Exporter '%s': path escapes the project: %s" \
				% [name, path]
		elif not path.get_file().to_lower() \
				.ends_with("." + claimed):
			refusal = "Exporter '%s' writes '.%s' files, refusing path '%s'" \
				% [name, claimed, path]
		elif DatumIO._write_path_issue(path) != "":
			refusal = "Exporter '%s': %s" \
				% [name, DatumIO._write_path_issue(path)]
		if refusal != "":
			return {"ok": false, "error": refusal,
				"name": name, "extension": claimed,
				"content": "", "bytes": PackedByteArray(),
				"path": path}
	var report := run_exporter(name, table)
	report["path"] = path
	if not report.ok:
		return report
	# Absolute/user:// paths are the documented runtime
	# doors; climbing above res:// is not (the DatumTable /
	# DatumXlsx writers refuse that spelling, this door wrote
	# through it under ok=true).
	if DatumText._escapes_project(path):
		report.ok = false
		report.error = "Exporter '%s': path escapes the project: %s" \
			% [name, path]
		return report
	# Compound extensions: "archive.tar.gz" claims "tar.gz" when
	# the exporter does, else plain "gz" decides.
	var file_name := path.get_file().to_lower()
	if not file_name.ends_with("." + str(report.extension)):
		report.ok = false
		report.error = "Exporter '%s' writes '.%s' files, refusing path '%s'" % [name, str(report.extension), path]
		return report
	var folder := path.get_base_dir()
	if folder != "":
		DirAccess.make_dir_recursive_absolute(folder)
	# Atomic like every other save/export in the addon:
	# the direct WRITE truncated the previous file first
	# and ignored store_buffer's result, so a crash or a
	# short write left a partial file reported ok=true.
	var werr := DatumTable._write_bytes_atomic(path, report.bytes)
	if werr != OK:
		report.ok = false
		report.error = "Exporter '%s': cannot open '%s' for writing (error %d)" % [name, path, werr]
		return report
	return report

## Run an importer over text: {ok, error, name, extension, table, issues}.
## Like every import door (from_csv / from_json / XLSX), the returned table
## is validated: a structurally broken table (duplicate columns/rows,
## dangling refs, rule-breaking drafts) would otherwise come back ok=true
## with nothing naming it, so a CI gate checking ok would pass on data
## validate() rejects. ok=false with the issues named and error = the first;
## the table is still handed back as a draft to fix, like from_csv.
static func run_importer(name: String, text: String) -> Dictionary:
	_ensure_shutdown_hook()
	var base := {"ok": false, "error": "", "name": name,
		"extension": "", "table": null, "issues": []}
	if not _importers.has(name):
		base.error = "No importer named '%s' is registered" % name
		return base
	base.extension = str(_importers[name].extension)
	if _callable_dead(_importers[name].callable):
		base.error = "Importer '%s' cannot run: its Callable's object was freed after registration (re-register it)" % name
		return base
	var result: Variant = (_importers[name].callable as Callable).call(text)
	if _is_freed(result):
		base.error = "Importer '%s' returned a freed Object, expected a DatumTable or {ok, error, table}" % name
		return base
	if result is Dictionary:
		var report: Dictionary = result
		var verdict := _report_ok(report)
		if not bool(verdict[0]):
			base.error = "Importer '%s' returned a report whose 'ok' is %s, expected a bool" \
				% [name, _describe(report.get("ok"))]
			return base
		if not bool(verdict[1]):
			base.error = _report_error(report,
				"Importer '%s'" % name)
			return base
		var error_issue := _report_error_type_issue(report,
			"Importer '%s'" % name)
		if error_issue != "":
			base.error = error_issue
			return base
		if not report.has("table"):
			base.error = "Importer '%s' returned a report with no 'table' payload, expected {ok, error, table}" % name
			return base
		result = report.get("table", null)
		if _is_freed(result):
			base.error = "Importer '%s' returned a freed Object as its table, expected a DatumTable" % name
			return base
	if result is DatumTable:
		base.table = result
		base.issues = (result as DatumTable).validate()
		base.ok = (base.issues as Array).is_empty()
		if not base.ok:
			base.error = str(base.issues[0])
	else:
		base.error = "Importer '%s' returned %s, expected a DatumTable or {ok, error, table}" % [name, _describe(result)]
	return base

## Read a file and run an importer over its text. Refuses when
## the path's extension does not match the importer's claim, or
## the file cannot be read. Bytes decode like every import
## action (DatumTable.decode_import_bytes): get_file_as_string
## assumed UTF-8, so a UTF-16 / Windows-1252 file reached the
## importer as U+FFFD mojibake with ok=true, and an embedded
## NUL silently truncated the text.
static func import_from_file(name: String, path: String) -> Dictionary:
	path = DatumText._clean_path(path)
	var base := {"ok": false, "error": "", "name": name,
		"extension": "", "table": null, "issues": [],
		"path": path}
	if not _importers.has(name):
		base.error = "No importer named '%s' is registered" % name
		return base
	base.extension = str(_importers[name].extension)
	if path.strip_edges() == "":
		base.error = "Importer '%s': path is empty" % name
		return base
	if DatumText._escapes_project(path):
		base.error = "Importer '%s': path escapes the project: %s" \
			% [name, path]
		return base
	var scheme_issue := DatumText._scheme_issue(path)
	if scheme_issue != "":
		base.error = "Importer '%s': %s" % [name, scheme_issue]
		return base
	if not path.get_file().to_lower().ends_with("." + str(base.extension)):
		base.error = "Importer '%s' reads '.%s' files, refusing path '%s'" % [name, str(base.extension), path]
		return base
	if DirAccess.dir_exists_absolute(path):
		base.error = "Importer '%s': a directory sits at '%s'; nothing read" % [name, path]
		return base
	if not FileAccess.file_exists(path):
		base.error = "Importer '%s': no such file '%s'" % [name, path]
		return base
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		base.error = "Importer '%s': cannot read '%s' (error %d)" % [name, path, FileAccess.get_open_error()]
		return base
	var bytes := file.get_buffer(file.get_length())
	file.close()
	var decoded := DatumTable.decode_import_bytes(bytes)
	if not decoded.ok:
		base.error = "Importer '%s': cannot import '%s': %s" \
			% [name, path, decoded.error]
		return base
	var report := run_importer(name, str(decoded.text))
	report["path"] = path
	return report

# --- Running Analyze actions -----------------------------------------

## Run one Analyze action: {ok, error, name, report}.
static func run_analyze_action(name: String,
		table: Variant) -> Dictionary:
	_ensure_shutdown_hook()
	var base := {"ok": false, "error": "", "name": name, "report": ""}
	if not _analyze_actions.has(name):
		base.error = "No Analyze action named '%s' is registered" % name
		return base
	var issue := _table_issue(table, "Analyze action '%s'" % name)
	if issue != "":
		base.error = issue
		return base
	if _callable_dead(_analyze_actions[name].callable):
		base.error = "Analyze action '%s' cannot run: its Callable's object was freed after registration (re-register it)" % name
		return base
	var result: Variant = (_analyze_actions[name].callable as Callable).call(table)
	if _is_freed(result):
		base.error = "Analyze action '%s' returned a freed Object, expected a String report or {ok, error, report}" % name
		return base
	if result is Dictionary:
		var report: Dictionary = result
		var verdict := _report_ok(report)
		if not bool(verdict[0]):
			base.error = "Analyze action '%s' returned a report whose 'ok' is %s, expected a bool" \
				% [name, _describe(report.get("ok"))]
			return base
		if not bool(verdict[1]):
			base.error = _report_error(report,
				"Analyze action '%s'" % name)
			return base
		var error_issue := _report_error_type_issue(report,
			"Analyze action '%s'" % name)
		if error_issue != "":
			base.error = error_issue
			return base
		# Present payload keys are validated, not shadowed,
		# like the exporter's content/bytes: {report: "",
		# text: "real"} reported empty under ok=true (the
		# empty report hid the text), and junk text beside a
		# good report was silently dropped.
		for key in ["report", "text"]:
			if report.has(key) and not (report[key] is String
					or report[key] is StringName):
				base.error = "Analyze action '%s' returned a report whose '%s' is %s, expected a String" % [name, key, _describe(report[key])]
				return base
		if report.has("report") and report.has("text") \
				and str(report.report) != str(report.text):
			base.error = "Analyze action '%s' returned 'report' and 'text' that disagree; return one payload" % name
			return base
		if not report.has("report") and not report.has("text"):
			base.error = "Analyze action '%s' returned a report with no 'report' or 'text' payload, expected {ok, error, report}" % name
			return base
		result = report.get("report", report.get("text", null))
		if _is_freed(result):
			base.error = "Analyze action '%s' returned a freed Object as its report, expected a String" % name
			return base
	if result is String or result is StringName:
		base.ok = true
		base.report = str(result)
	else:
		base.error = "Analyze action '%s' returned %s, expected a String report or {ok, error, report}" % [name, _describe(result)]
	return base

## Run every Analyze action (registration order):
## {ok, error, reports: [{name, ok, error, report}]}. One
## action failing does not stop the others; ok is true only
## when every action succeeded.
static func run_all_analyze_actions(table: Variant) -> Dictionary:
	var issue := _table_issue(table, "run_all_analyze_actions")
	if issue != "":
		return {"ok": false, "error": issue, "reports": []}
	var reports: Array = []
	var all_ok := true
	# Snapshot names: an action unregistering another
	# mid-run must not silently skip it under ok=true —
	# run_analyze_action names it as unregistered.
	for name in _analyze_actions.keys():
		var report := run_analyze_action(str(name), table)
		reports.append(report)
		if not report.ok:
			all_ok = false
	return {"ok": all_ok, "error": "", "reports": reports}

# --- Cell editors -----------------------------------------------------
#
# Matching and factory invocation live here (core, testable
# headless); the editor supplies the context — including the
# commit/cancel Callables that validate, snapshot for Undo and
# sync the grid <-> Row Editor surfaces — and parents the
# returned Control. Every failure is named and isolated: a
# predicate or factory that returns the wrong type (including
# null, which is also what one that script-errors mid-call
# reads back as) lands in errors under its own name and the
# next candidate, else the built-in editor, is used. Nothing
# here frees a Control that already has a parent (it belongs
# to someone else's UI); a refused orphan Node is freed so a
# broken factory cannot leak one node per cell per refresh.

## Cell editors that match a column, in precedence order
## (predicate matches first, then type matches; registration
## order within each): {ok, error, found, names, errors,
## generation}. errors holds [{name, error}] for predicates
## that returned a non-bool; those editors are skipped, the
## rest still match. ok is true only with no predicate errors.
## The predicate receives a copy of the column.
static func cell_editor_candidates(column: Variant) -> Dictionary:
	_ensure_shutdown_hook()
	var base := {"ok": false, "error": "", "found": false,
		"names": [], "errors": [],
		"generation": _cell_editor_generation}
	if _is_freed(column) or not (column is Dictionary):
		base.error = "cell_editor_candidates: expected a column Dictionary, got %s" % _describe(column)
		return base
	var col: Dictionary = column
	var raw_type: Variant = col.get("type", "")
	var type := str(raw_type).strip_edges().to_lower() \
		if raw_type is String or raw_type is StringName else ""
	var names: Array = []
	var errors: Array = []
	var snapshot: Array = []
	for name in _cell_editors:
		snapshot.append([name, _cell_editors[name]])
	for pass_kind in ["predicate", "type"]:
		for pair in snapshot:
			var name: String = pair[0]
			var entry: Dictionary = pair[1]
			if str(entry.matcher_kind) != pass_kind:
				continue
			if pass_kind == "type":
				if type != "" and str(entry.type) == type:
					names.append(str(name))
				continue
			if _callable_dead(entry.predicate):
				errors.append({"name": str(name),
					"error": "Cell editor '%s' predicate cannot run: its Callable's object was freed after registration (re-register it)" % str(name)})
				continue
			var verdict: Variant = (entry.predicate as Callable).call(
				DatumTable._deep_copy(col))
			if _is_freed(verdict):
				errors.append({"name": str(name),
					"error": "Cell editor '%s' predicate returned a freed Object, expected true/false" % str(name)})
			elif verdict is bool:
				if verdict:
					names.append(str(name))
			else:
				errors.append({"name": str(name),
					"error": "Cell editor '%s' predicate returned %s, expected true/false" % [str(name), _describe(verdict)]})
	base.names = names
	base.errors = errors
	base.found = not names.is_empty()
	base.ok = errors.is_empty()
	if not errors.is_empty():
		base.error = str(errors[0].error)
	return base

## The winning cell editor for a column (first candidate), or
## found=false when none matches: {ok, error, found, name,
## matcher_kind, type, names, errors, generation}.
static func cell_editor_for(column: Variant) -> Dictionary:
	var candidates := cell_editor_candidates(column)
	var out := {"ok": candidates.ok, "error": candidates.error,
		"found": candidates.found, "name": "",
		"matcher_kind": "", "type": "",
		"names": candidates.names, "errors": candidates.errors,
		"generation": candidates.generation}
	if candidates.found:
		var winner := str(candidates.names[0])
		out.name = winner
		if _cell_editors.has(winner):
			out.matcher_kind = str(_cell_editors[winner].matcher_kind)
			out.type = str(_cell_editors[winner].type)
	return out

## Invoke one named cell editor's factory over a context:
## {ok, error, name, control, declined, found}. ok carries an
## unparented Control ready to add to the tree. declined=true
## (factory returned {ok: false, error: ""}) means "not this
## cell / surface" — try the next candidate or the built-in
## editor, silently. Any other failure is named in error.
static func create_cell_editor_named(name: String,
		context: Variant) -> Dictionary:
	_ensure_shutdown_hook()
	var base := {"ok": false, "error": "", "name": name,
		"control": null, "declined": false, "found": false}
	if not _cell_editors.has(name):
		base.error = "No cell editor named '%s' is registered" % name
		return base
	base.found = true
	if _is_freed(context) or not (context is Dictionary):
		base.error = "Cell editor '%s': context must be a Dictionary, got %s" % [name, _describe(context)]
		return base
	# Shallow copy: the factory may annotate its context without
	# polluting the caller's; column/value arrive as copies from
	# the editor, commit/cancel are shared Callables by design.
	var ctx: Dictionary = (context as Dictionary).duplicate()
	ctx["name"] = name
	if _callable_dead(_cell_editors[name].callable):
		base.error = "Cell editor '%s' cannot run: its factory Callable's object was freed after registration (re-register it)" % name
		return base
	var result: Variant = (_cell_editors[name].callable as Callable).call(ctx)
	if _is_freed(result):
		base.error = "Cell editor '%s' returned a freed Object, expected a fresh Control" % name
		return base
	if result is Dictionary:
		var report: Dictionary = result
		if not report.has("ok"):
			base.error = "Cell editor '%s' returned a Dictionary without 'ok', expected a Control or {ok, error, control}" % name
			_free_refused(report.get("control"))
			return base
		var verdict := _report_ok(report)
		if not bool(verdict[0]):
			base.error = "Cell editor '%s' returned a report whose 'ok' is %s, expected a bool" \
				% [name, _describe(report.get("ok"))]
			_free_refused(report.get("control"))
			return base
		if not bool(verdict[1]):
			var reason: Variant = report.get("error", "")
			_free_refused(report.get("control"))
			if _is_freed(reason):
				base.error = "Cell editor '%s' reported failure with a freed Object as its error" % name
			elif (reason is String or reason is StringName) \
					and str(reason).strip_edges() == "":
				base.declined = true
			elif reason is String or reason is StringName:
				base.error = "Cell editor '%s' refused this cell: %s" % [name, str(reason)]
			else:
				base.error = "Cell editor '%s' reported failure with a non-String error: %s" % [name, _describe(reason)]
			return base
		var error_issue := _report_error_type_issue(report,
			"Cell editor '%s'" % name)
		if error_issue != "":
			base.error = error_issue
			_free_refused(report.get("control"))
			return base
		result = report.get("control", null)
		if _is_freed(result):
			base.error = "Cell editor '%s' returned a freed Object as its control, expected a fresh Control" % name
			return base
	if result is Control:
		var ctrl := result as Control
		if ctrl.is_queued_for_deletion():
			base.error = "Cell editor '%s' returned a Control that is queued for deletion" % name
			return base
		if ctrl.get_parent() != null:
			base.error = "Cell editor '%s' returned a Control that already has a parent; return a fresh, unparented Control per cell" % name
			return base
		base.ok = true
		base.control = ctrl
		return base
	_free_refused(result)
	base.error = "Cell editor '%s' returned %s, expected a Control or {ok, error, control} ({ok: false, error: \"\"} declines)" % [name, _describe(result)]
	return base

## Free a refused factory product that nobody else owns. A
## parented node is left alone; an orphan is freed so a broken
## factory does not leak a node per cell per refresh.
static func _free_refused(v: Variant) -> void:
	if not _is_freed(v) and v is Node \
			and (v as Node).get_parent() == null \
			and not (v as Node).is_queued_for_deletion():
		(v as Node).free()

## Match a column and invoke candidates in precedence order
## until one produces a Control: {ok, error, name, control,
## declined, found, errors}. A candidate that declines or
## fails falls through to the next; errors collects every
## named failure (predicate and factory) along the way, so a
## success can still report the broken editor it skipped.
## declined=true means every candidate declined (use the
## built-in editor); found=false means none matched.
static func create_cell_editor(column: Variant,
		context: Variant) -> Dictionary:
	var candidates := cell_editor_candidates(column)
	var errors: Array = (candidates.errors as Array).duplicate()
	var out := {"ok": false, "error": "", "name": "",
		"control": null, "declined": false,
		"found": candidates.found, "errors": errors}
	if not candidates.found:
		out.error = candidates.error
		return out
	var declined_count := 0
	for name_v in candidates.names:
		var made := create_cell_editor_named(str(name_v), context)
		if made.ok:
			out.ok = true
			out.name = str(name_v)
			out.control = made.control
			return out
		if made.declined:
			declined_count += 1
		elif str(made.error) != "":
			errors.append({"name": str(name_v),
				"error": str(made.error)})
	out.declined = declined_count == (candidates.names as Array).size()
	if not errors.is_empty():
		out.error = str(errors[0].error)
	return out
