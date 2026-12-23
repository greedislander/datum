@tool
class_name DatumSaveGuard
extends RefCounted
## External-change guard for one open table file.
##
## The editor takes a snapshot when it opens a table (and
## again after every save it makes itself). Before the next
## save it checks the file on disk against that snapshot.
## If somebody else changed the file in between — another
## editor, a sync tool, a git checkout — saving blindly
## would throw their change away, so the check answers
## with plain data the editor can turn into a dialog:
##
##   var guard := DatumSaveGuard.new()
##   guard.watch(path)                  # on open
##   var verdict := guard.check(path)   # before save
##   if verdict.decision == "ask":
##       # show verdict.message with verdict.choices:
##       # reload / overwrite / save_as / cancel
##   # after a save the editor made itself:
##   guard.note_saved(path)
##
## The comparison is mtime + size + SHA-256 of the bytes.
## The hash is the judge: a touch that only moved the
## mtime (same bytes) is not an external change, and a
## same-size, same-second edit still is. Nothing here
## reads or writes the table itself; reload / overwrite /
## save-as stay the editor's job, this only decides and
## names the choices. resolve() validates a picked choice
## against the verdict so a stale dialog cannot invent an
## action the check never offered.

const CHOICE_RELOAD := "reload"
const CHOICE_OVERWRITE := "overwrite"
const CHOICE_SAVE_AS := "save_as"
const CHOICE_CANCEL := "cancel"

# path -> snapshot Dictionary taken at open / last save.
var _baselines: Dictionary = {}


## Fingerprint of the file as it is right now:
## {ok, path, exists, size, modified, hash, error}.
## A missing file is a normal answer (exists=false), not
## an error; ok=false only when the path is unusable or
## the file exists but cannot be read.
static func snapshot(path: String) -> Dictionary:
	var out := {"ok": true, "path": path, "exists": false,
		"size": -1, "modified": 0, "hash": "", "error": ""}
	if path.strip_edges().is_empty():
		out.ok = false
		out.error = "No file path to check"
		return out
	if DirAccess.dir_exists_absolute(path):
		out.ok = false
		out.error = "A folder sits at %s; it is not a table file" % path
		return out
	if not FileAccess.file_exists(path):
		return out
	out.exists = true
	out.modified = int(FileAccess.get_modified_time(path))
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		out.ok = false
		out.error = "Cannot read %s (error %d)" % [
			path, FileAccess.get_open_error()]
		return out
	out.size = int(f.get_length())
	var ctx := HashingContext.new()
	if ctx.start(HashingContext.HASH_SHA256) != OK:
		f.close()
		out.ok = false
		out.error = "Cannot hash %s" % path
		return out
	while not f.eof_reached():
		var chunk := f.get_buffer(65536)
		if chunk.is_empty():
			break
		ctx.update(chunk)
	f.close()
	out.hash = ctx.finish().hex_encode()
	return out


## Compare the file on disk with a baseline snapshot.
## Returns {ok, path, state, changed, touched, reasons,
## baseline, current, decision, choices, message}.
## state: unchanged / changed / deleted / created /
## missing (never existed) / unknown (no baseline).
## decision: "save" when saving is safe, "ask" when the
## user must pick from choices first.
static func check_against(path: String,
		baseline: Dictionary) -> Dictionary:
	var current := snapshot(path)
	var out := {"ok": bool(current.ok), "path": path,
		"state": "unknown", "changed": false, "touched": false,
		"reasons": [], "baseline": baseline.duplicate(),
		"current": current, "decision": "ask",
		"choices": [], "message": ""}
	if not current.ok:
		out.message = str(current.error)
		out.choices = _choices([CHOICE_SAVE_AS, CHOICE_CANCEL])
		return out
	if baseline.is_empty() or not baseline.has("exists"):
		# No open/last-save snapshot: we cannot tell our own
		# last write from somebody else's, so an existing
		# file is never silently overwritten.
		if current.exists:
			out.state = "unknown"
			out.changed = true
			out.reasons = ["no_baseline"]
			out.message = "%s already exists and this editor " \
				% path + "has no snapshot of it from open or " \
				+ "last save. Reload it, overwrite it, or " \
				+ "save under another name."
			out.choices = _choices([CHOICE_RELOAD,
				CHOICE_OVERWRITE, CHOICE_SAVE_AS, CHOICE_CANCEL])
		else:
			out.state = "missing"
			out.decision = "save"
			out.message = "Nothing on disk yet; safe to save."
		return out
	if not bool(baseline.exists) and not current.exists:
		out.state = "missing"
		out.decision = "save"
		out.message = "Nothing on disk yet; safe to save."
		return out
	if not bool(baseline.exists) and current.exists:
		out.state = "created"
		out.changed = true
		out.reasons = ["created"]
		out.message = "%s appeared on disk after this table " \
			% path + "was opened. Saving would replace it."
		out.choices = _choices([CHOICE_RELOAD,
			CHOICE_OVERWRITE, CHOICE_SAVE_AS, CHOICE_CANCEL])
		return out
	if bool(baseline.exists) and not current.exists:
		out.state = "deleted"
		out.changed = true
		out.reasons = ["deleted"]
		out.message = "%s was deleted or moved after this " \
			% path + "table was opened. Save to recreate it, " \
			+ "or save under another name."
		out.choices = _choices([CHOICE_OVERWRITE,
			CHOICE_SAVE_AS, CHOICE_CANCEL])
		return out
	# Both exist. Hash decides; mtime/size only explain.
	var reasons: Array = []
	if int(baseline.get("modified", 0)) != int(current.modified):
		reasons.append("mtime")
	if int(baseline.get("size", -1)) != int(current.size):
		reasons.append("size")
	var base_hash := str(baseline.get("hash", ""))
	if base_hash != "" and base_hash != str(current.hash):
		reasons.append("hash")
	out.reasons = reasons
	if reasons.has("hash") or (base_hash == "" \
			and not reasons.is_empty()):
		# Without a baseline hash, mtime/size movement is
		# all we have, so it counts as a change.
		out.state = "changed"
		out.changed = true
		out.message = "%s changed on disk after this table " \
			% path + "was opened or last saved (%s). Reload " \
			% ", ".join(reasons) \
			+ "the disk version, overwrite it with this one, " \
			+ "or save under another name."
		out.choices = _choices([CHOICE_RELOAD,
			CHOICE_OVERWRITE, CHOICE_SAVE_AS, CHOICE_CANCEL])
		return out
	out.state = "unchanged"
	out.touched = reasons.has("mtime")
	out.decision = "save"
	out.message = "Only the timestamp moved; the bytes are " \
		+ "the same. Safe to save." if out.touched \
		else "Unchanged on disk; safe to save."
	return out


## Validate a dialog pick against a check verdict.
## {ok, action, path, error}; action is one of the
## CHOICE_* ids, or "save" when the verdict needed no ask
## and the pick was "" / "save".
static func resolve(verdict: Dictionary,
		choice: String) -> Dictionary:
	var path := str(verdict.get("path", ""))
	if str(verdict.get("decision", "")) == "save" \
			and (choice == "" or choice == "save"):
		return {"ok": true, "action": "save", "path": path,
			"error": ""}
	for entry in verdict.get("choices", []):
		if entry is Dictionary \
				and str(entry.get("id", "")) == choice:
			return {"ok": true, "action": choice,
				"path": path, "error": ""}
	return {"ok": false, "action": "", "path": path,
		"error": "'%s' is not one of the choices for %s" % [
			choice, path]}


static func _choices(ids: Array) -> Array:
	var labels := {
		CHOICE_RELOAD: "Reload from disk",
		CHOICE_OVERWRITE: "Overwrite disk file",
		CHOICE_SAVE_AS: "Save as…",
		CHOICE_CANCEL: "Cancel",
	}
	var out: Array = []
	for id in ids:
		out.append({"id": str(id),
			"label": str(labels.get(id, id)),
			# Reload throws the in-editor edits away and
			# overwrite throws the disk change away; a
			# dialog should not make either the default.
			"destructive": str(id) in [CHOICE_RELOAD,
				CHOICE_OVERWRITE]})
	return out


# ------------------------------------------------ instance use

## Take the baseline for a path (call on open). Returns
## the snapshot; a missing file is a fine baseline.
func watch(path: String) -> Dictionary:
	var snap := snapshot(path)
	_baselines[path] = snap
	return snap


## Baseline taken for path, {} when never watched.
func baseline_for(path: String) -> Dictionary:
	var snap: Variant = _baselines.get(path, {})
	return (snap as Dictionary).duplicate() \
		if snap is Dictionary else {}


## check_against() with the watched baseline.
func check(path: String) -> Dictionary:
	return check_against(path, baseline_for(path))


## Re-baseline after a save this editor made itself, so
## its own write is not reported as an external change.
func note_saved(path: String) -> Dictionary:
	return watch(path)


## Stop tracking a path (table closed).
func forget(path: String) -> void:
	_baselines.erase(path)
