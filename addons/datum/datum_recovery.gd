@tool
class_name DatumRecovery
extends RefCounted
## Crash recovery for a dirty table.
##
## While a table has unsaved edits, the editor writes a
## recovery copy under user://datum_recovery/ every so
## often. If the editor dies, the next open finds a
## recovery copy newer than the table file and can offer
## to restore it instead of losing the edits. A clean
## save (or a deliberate discard) deletes the copy, so a
## recovery offer always means "edits never reached the
## file".
##
##   var recovery := DatumRecovery.new()
##   recovery.configure(path)            # on open
##   recovery.tick(table, dirty)         # from a Timer
##   recovery.clear_after_save()         # on save
##
##   var offer := DatumRecovery.check_recovery(path)
##   if offer.recovery_newer:
##       # offer.message + offer.choices: restore/discard
##       var back := DatumRecovery.load_recovery(path)
##
## The copy is one JSON envelope per source path:
## {version, source_path, table_name, saved_unix,
## source_modified, table_json}. table_json is the
## table's own to_json() text, so restoring goes through
## DatumTable.from_json and inherits its checks. The
## filename is the source basename plus a hash of the
## full source path, so two same-named tables in
## different folders never share a recovery copy.

const DEFAULT_DIR := "user://datum_recovery"
const DEFAULT_INTERVAL_SEC := 60
const ENVELOPE_VERSION := 1

var _source_path := ""
var _dir := DEFAULT_DIR
var _interval_sec := DEFAULT_INTERVAL_SEC
var _last_write_unix := 0


## Recovery file for a source path ("" source = an
## unsaved table; pass a stable key like the table name
## through options.key at the call sites instead).
static func recovery_path_for(source_path: String,
		dir: String = DEFAULT_DIR) -> String:
	var base := source_path.get_file().get_basename()
	if base.strip_edges().is_empty():
		base = "untitled"
	# Keep the name readable but filesystem-safe; the hash
	# carries the identity, the basename is for humans
	# browsing user://.
	var safe := ""
	for i in base.length():
		var ch := base[i]
		safe += ch if ch.is_valid_identifier() \
			or ch in ["-", "."] else "_"
	return dir.path_join("%s-%s.recovery.json" % [
		safe, source_path.sha256_text().substr(0, 16)])


## Write the recovery copy now. Refuses a clean table
## (options.force overrides) — a copy of saved work would
## only produce a false restore offer later.
## options: dir, now_unix (tests), dirty, force.
## {ok, written, path, saved_unix, error, message}
static func write_recovery(table: DatumTable,
		source_path: String,
		options: Dictionary = {}) -> Dictionary:
	var dir := str(options.get("dir", DEFAULT_DIR))
	var path := recovery_path_for(source_path, dir)
	var out := {"ok": true, "written": false, "path": path,
		"saved_unix": 0, "error": "", "message": ""}
	if table == null:
		out.ok = false
		out.error = "No table to recover"
		out.message = out.error
		return out
	if not bool(options.get("dirty", true)) \
			and not bool(options.get("force", false)):
		out.message = "Table is clean; no recovery copy needed."
		return out
	var now := int(options.get("now_unix",
		int(Time.get_unix_time_from_system())))
	var envelope := {
		"version": ENVELOPE_VERSION,
		"source_path": source_path,
		"table_name": str(table.table_name),
		"saved_unix": now,
		"source_modified": int(FileAccess.get_modified_time(
			source_path)) if FileAccess.file_exists(
			source_path) else 0,
		"table_json": table.to_json(),
	}
	if DirAccess.make_dir_recursive_absolute(dir) != OK \
			and not DirAccess.dir_exists_absolute(dir):
		out.ok = false
		out.error = "Cannot create recovery folder " + dir
		out.message = out.error
		return out
	# Write beside the target, then rename over it: a crash
	# mid-write must not leave a torn envelope where the
	# last good copy was.
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		out.ok = false
		out.error = "Cannot write recovery copy %s (error %d)" \
			% [tmp, FileAccess.get_open_error()]
		out.message = out.error
		return out
	f.store_string(JSON.stringify(envelope, "\t") + "\n")
	f.close()
	if DirAccess.rename_absolute(tmp, path) != OK:
		DirAccess.remove_absolute(tmp)
		out.ok = false
		out.error = "Cannot finish recovery copy " + path
		out.message = out.error
		return out
	out.written = true
	out.saved_unix = now
	out.message = "Recovery copy written to " + path
	return out


## Is there a recovery copy worth offering for this
## source? {ok, has_recovery, recovery_newer, path,
## source_path, table_name, saved_unix, source_modified,
## age_sec, choices, error, message}. Newer means saved
## after the source file's mtime; a missing source counts
## as older than any copy. A corrupt envelope reports
## ok=false with has_recovery=true so the editor can
## offer to discard it instead of tripping over it at
## every open.
static func check_recovery(source_path: String,
		options: Dictionary = {}) -> Dictionary:
	var dir := str(options.get("dir", DEFAULT_DIR))
	var path := recovery_path_for(source_path, dir)
	var now := int(options.get("now_unix",
		int(Time.get_unix_time_from_system())))
	var out := {"ok": true, "has_recovery": false,
		"recovery_newer": false, "path": path,
		"source_path": source_path, "table_name": "",
		"saved_unix": 0,
		"source_modified": int(FileAccess.get_modified_time(
			source_path)) if FileAccess.file_exists(
			source_path) else 0,
		"age_sec": 0, "choices": [], "error": "",
		"message": "No recovery copy for " + source_path}
	if not FileAccess.file_exists(path):
		return out
	out.has_recovery = true
	var envelope := _read_envelope(path)
	if not envelope.ok:
		out.ok = false
		out.error = str(envelope.error)
		out.message = out.error
		out.choices = _choices()
		return out
	out.table_name = str(envelope.data.get("table_name", ""))
	out.saved_unix = int(envelope.data.get("saved_unix", 0))
	out.age_sec = maxi(now - out.saved_unix, 0)
	out.recovery_newer = out.saved_unix > out.source_modified
	if out.recovery_newer:
		out.message = "Unsaved edits to '%s' were recovered " \
			% out.table_name \
			+ "from %s, newer than %s. Restore them, or " \
			% [Time.get_datetime_string_from_unix_time(
				out.saved_unix), source_path] \
			+ "discard the recovery copy."
		out.choices = _choices()
	else:
		out.message = "Recovery copy for %s is older than " \
			% source_path + "the file itself; nothing to offer."
	return out


## Load the recovery copy as a table.
## {ok, table, path, saved_unix, table_name, error,
## message, issues} — issues ride along from from_json.
static func load_recovery(source_path: String,
		options: Dictionary = {}) -> Dictionary:
	var dir := str(options.get("dir", DEFAULT_DIR))
	var path := recovery_path_for(source_path, dir)
	var out := {"ok": false, "table": null, "path": path,
		"saved_unix": 0, "table_name": "", "error": "",
		"message": "", "issues": []}
	if not FileAccess.file_exists(path):
		out.error = "No recovery copy for " + source_path
		out.message = out.error
		return out
	var envelope := _read_envelope(path)
	if not envelope.ok:
		out.error = str(envelope.error)
		out.message = out.error
		return out
	out.saved_unix = int(envelope.data.get("saved_unix", 0))
	out.table_name = str(envelope.data.get("table_name", ""))
	var back := DatumTable.from_json(
		str(envelope.data.get("table_json", "")))
	out.issues = back.get("issues", [])
	if back.get("table") == null:
		out.error = str(back.get("error",
			"Recovery copy did not load"))
		out.message = out.error
		return out
	out.ok = true
	out.table = back.table
	out.message = "Recovered '%s' from %s." % [
		out.table_name, path]
	return out


## Delete the recovery copy (after a save, a restore, or
## a deliberate discard). Missing copy is fine.
static func discard_recovery(source_path: String,
		options: Dictionary = {}) -> Dictionary:
	var dir := str(options.get("dir", DEFAULT_DIR))
	var path := recovery_path_for(source_path, dir)
	var existed := FileAccess.file_exists(path)
	if existed:
		DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(path + ".tmp")
	return {"ok": true, "discarded": existed, "path": path,
		"error": "", "message": "Recovery copy discarded." \
			if existed else "No recovery copy to discard."}


## Every recovery copy in the folder, newest first:
## {ok, dir, entries: [{path, source_path, table_name,
## saved_unix, corrupt}]}. For a "recover unsaved work"
## list at startup, including tables whose source path
## the editor no longer remembers.
static func list_recoveries(
		dir: String = DEFAULT_DIR) -> Dictionary:
	var entries: Array = []
	var d := DirAccess.open(dir)
	if d != null:
		d.list_dir_begin()
		var entry := d.get_next()
		while entry != "":
			if entry.ends_with(".recovery.json"):
				var path := dir.path_join(entry)
				var envelope := _read_envelope(path)
				if envelope.ok:
					entries.append({"path": path,
						"source_path": str(envelope.data.get(
							"source_path", "")),
						"table_name": str(envelope.data.get(
							"table_name", "")),
						"saved_unix": int(envelope.data.get(
							"saved_unix", 0)),
						"corrupt": false})
				else:
					entries.append({"path": path,
						"source_path": "", "table_name": "",
						"saved_unix": 0, "corrupt": true})
			entry = d.get_next()
		d.list_dir_end()
	entries.sort_custom(func(a, b):
		return int(a.saved_unix) > int(b.saved_unix))
	return {"ok": true, "dir": dir, "entries": entries}


## Delete copies older than max_age_sec (and corrupt
## ones when options.drop_corrupt). {ok, removed, kept}.
static func prune(max_age_sec: int,
		options: Dictionary = {}) -> Dictionary:
	var dir := str(options.get("dir", DEFAULT_DIR))
	var now := int(options.get("now_unix",
		int(Time.get_unix_time_from_system())))
	var removed := 0
	var kept := 0
	for entry in list_recoveries(dir).entries:
		var too_old := now - int(entry.saved_unix) > max_age_sec
		if too_old or (bool(entry.corrupt) \
				and bool(options.get("drop_corrupt", false))):
			DirAccess.remove_absolute(str(entry.path))
			removed += 1
		else:
			kept += 1
	return {"ok": true, "removed": removed, "kept": kept}


static func _choices() -> Array:
	return [
		{"id": "restore", "label": "Restore recovered edits",
			"destructive": false},
		{"id": "discard", "label": "Discard recovery copy",
			"destructive": true},
		{"id": "keep", "label": "Decide later",
			"destructive": false},
	]


static func _read_envelope(path: String) -> Dictionary:
	# JSON.new().parse stays quiet on a corrupt copy;
	# JSON.parse_string would print an engine ERROR for a
	# case this function already names in its result.
	var json := JSON.new()
	var parsed: Variant = json.data \
		if json.parse(FileAccess.get_file_as_string(path)) == OK \
		else null
	if not (parsed is Dictionary):
		return {"ok": false, "data": {},
			"error": "Recovery copy %s is corrupt " % path \
				+ "(not a Datum recovery envelope)"}
	if int(parsed.get("version", 0)) != ENVELOPE_VERSION \
			or not (parsed.get("table_json") is String):
		return {"ok": false, "data": {},
			"error": "Recovery copy %s is corrupt " % path \
				+ "(unknown envelope version or missing table)"}
	return {"ok": true, "data": parsed, "error": ""}


# ------------------------------------------------ periodic use

## Point this instance at one open table.
func configure(source_path: String,
		interval_sec: int = DEFAULT_INTERVAL_SEC,
		dir: String = DEFAULT_DIR) -> void:
	_source_path = source_path
	_interval_sec = maxi(interval_sec, 1)
	_dir = dir
	_last_write_unix = 0


## Pure due-check, split out so the timing rule is
## testable without waiting: write only when dirty and
## the interval has passed since the last copy.
static func should_write(dirty: bool, last_write_unix: int,
		now_unix: int, interval_sec: int) -> bool:
	return dirty and now_unix - last_write_unix \
		>= maxi(interval_sec, 1)


## Call from the editor's timer (any cadence; the
## interval gate is inside). Writes at most once per
## interval while dirty; a clean table writes nothing
## and keeps the old copy until clear_after_save().
func tick(table: DatumTable, dirty: bool,
		now_unix: int = -1) -> Dictionary:
	var now := now_unix if now_unix >= 0 \
		else int(Time.get_unix_time_from_system())
	if not should_write(dirty, _last_write_unix, now,
			_interval_sec):
		return {"ok": true, "written": false,
			"path": recovery_path_for(_source_path, _dir),
			"saved_unix": _last_write_unix, "error": "",
			"message": "Not due yet." if dirty \
				else "Table is clean; nothing to recover."}
	var res := write_recovery(table, _source_path,
		{"dir": _dir, "now_unix": now, "dirty": dirty})
	if res.written:
		_last_write_unix = now
	return res


## The table reached its file: the recovery copy has
## done its job and must not offer itself next open.
func clear_after_save() -> Dictionary:
	_last_write_unix = 0
	return discard_recovery(_source_path, {"dir": _dir})
