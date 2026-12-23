class_name DatumBuildPipeline
extends RefCounted
## Data build pipeline: validate every source in a
## DatumBuildProfile, then ship runtime .datum files —
## one per table, plus each composite stack materialized
## into a single table — in one recoverable multi-file
## write. Source tables and the profile are never modified:
## sources load beside the runtime cache, all work happens
## on detached copies, and ref columns pointing at another
## built table are remapped to its built .datum on the copy.
##
## Multi-file safety: every output is encoded and staged
## first (a hidden staging folder inside output_dir), then
## committed file by file; each replaced file's previous
## version is moved aside into a hidden backup folder, not
## copied, so it comes back byte- and inode-identical. Any
## failure mid-commit rolls the whole set back: new files
## are removed, replaced and stale-deleted files are moved
## back, folders the build created are removed when empty,
## and staging/backup are cleaned up. A build either lands
## completely or leaves output_dir exactly as it was.
## (A power loss mid-commit can still leave the hidden
## staging/backup folders behind; the previous outputs are
## in the backup folder under their relative paths.)
##
## Both entry points return one report Dictionary:
## {ok, error, errors, warnings, profile_name, output_dir,
##  dry_run, committed, rolled_back, file_count,
##  total_bytes, files: [{kind, name, sources, output,
##  relative, bytes, rows, columns, sha256}],
##  stale_removed: [relative...], validation: {table_count,
##  issue_count, tables: [{path, rows, valid, issues}]},
##  duration_ms, text}
## ok means validated (and, for build(), committed, unless
## dry_run). files[].bytes is the exact encoded size, known
## before anything is written.

## Validate + plan only: loads and validates every source,
## materializes composites, encodes every output in memory
## and reports exact sizes. Writes nothing.
static func validate(profile: DatumBuildProfile) -> Dictionary:
	var report := _new_report(profile, true)
	_prepare(profile, report)
	_finish_report(report)
	return report

## Validate, then write. options: {"dry_run": bool}.
## "_fail_after_commits" / "_fail_after_staged" (int) are
## test hooks that inject a failure after that many files
## so rollback can be proven; they are not for production.
static func build(profile: DatumBuildProfile,
		options: Dictionary = {}) -> Dictionary:
	var started := Time.get_ticks_msec()
	var report := _new_report(profile,
		bool(options.get("dry_run", false)))
	var entries := _prepare(profile, report)
	if not (report["errors"] as Array).is_empty():
		_finish_report(report)
		report["duration_ms"] = Time.get_ticks_msec() - started
		return report
	if bool(report["dry_run"]):
		report["ok"] = true
		_finish_report(report)
		report["duration_ms"] = Time.get_ticks_msec() - started
		return report
	_commit(entries, report, options)
	_finish_report(report)
	report["duration_ms"] = Time.get_ticks_msec() - started
	return report

static func _new_report(profile: DatumBuildProfile,
		dry_run: bool) -> Dictionary:
	return {
		"ok": false, "error": "", "errors": [], "warnings": [],
		"profile_name": str(profile.profile_name) if profile else "",
		"output_dir": "", "dry_run": dry_run,
		"committed": false, "rolled_back": false,
		"file_count": 0, "total_bytes": 0, "files": [],
		"stale_removed": [],
		"validation": {"table_count": 0, "issue_count": 0,
			"tables": []},
		"duration_ms": 0, "text": "",
	}

static func _finish_report(report: Dictionary) -> void:
	var errors: Array = report["errors"]
	if not errors.is_empty():
		report["ok"] = false
		report["error"] = str(errors[0])
	var lines: Array = []
	var verb := "validated" if bool(report["dry_run"]) \
		else ("built" if bool(report["committed"]) else "build failed")
	lines.append("Datum build '%s': %s — %d file(s), %d bytes -> %s"
		% [report["profile_name"], verb, report["file_count"],
			report["total_bytes"], report["output_dir"]])
	for f in report["files"]:
		lines.append("  %s (%s, %d rows, %d bytes) <- %s"
			% [f["relative"], f["kind"], f["rows"], f["bytes"],
				", ".join(f["sources"])])
	for rel in report["stale_removed"]:
		lines.append("  removed stale: " + str(rel))
	for w in report["warnings"]:
		lines.append("  warning: " + str(w))
	for e in errors:
		lines.append("  error: " + str(e))
	if bool(report["rolled_back"]):
		lines.append("  rolled back: output folder restored "
			+ "to its pre-build state")
	report["text"] = "\n".join(lines)

## Load, validate, materialize and encode everything.
## Returns planned entries (with bytes); report carries the
## public file list and every error found. Nothing written.
static func _prepare(profile: DatumBuildProfile,
		report: Dictionary) -> Array:
	var errors: Array = report["errors"]
	var warnings: Array = report["warnings"]
	if profile == null:
		errors.append("No build profile")
		return []
	for issue in profile.profile_issues():
		errors.append(str(issue))
	var output_dir := DatumText._clean_path(profile.output_dir)
	while output_dir.ends_with("/") and output_dir != "res://" \
			and output_dir != "user://" and output_dir != "/":
		output_dir = output_dir.left(output_dir.length() - 1)
	report["output_dir"] = output_dir
	if DatumText._escapes_project(output_dir):
		errors.append("output_dir escapes the project: " + output_dir)
	var dir_issue := DatumIO._write_path_issue(output_dir, true)
	if dir_issue != "":
		errors.append("output_dir " + dir_issue)
	if not errors.is_empty():
		return []

	# --- jobs: one per table, one per composite ---
	var jobs: Array = []  # {kind, name, sources, relative}
	var seen_sources := {}
	for raw in profile.table_paths:
		var src := DatumText._clean_path(str(raw))
		var canon := DatumText._canonical_file_path(src)
		if seen_sources.has(canon):
			errors.append("Duplicate source table: " + src)
			continue
		seen_sources[canon] = true
		jobs.append({"kind": "table",
			"name": src.get_file().get_basename(),
			"sources": [src], "output_override": ""})
	for entry in profile.composites:
		var e: Dictionary = entry
		var sources: Array = []
		for s in e.get("sources", []):
			sources.append(DatumText._clean_path(str(s)))
		jobs.append({"kind": "composite",
			"name": str(e.get("name", "")).strip_edges(),
			"sources": sources,
			"output_override": str(e.get("output", "")).strip_edges()})

	# --- load + validate every unique source once ---
	# A composite overlay is sparse by design: cleared cells
	# mean "the base stands", so required/missing-value
	# issues on an overlay-only source are not build errors
	# — the materialized composite is validated whole below
	# and catches a row that is still incomplete there.
	# Every other issue (types, rules, dangling refs) on the
	# overlay still fails. Bases and standalone tables
	# validate in full. Locales check standalone tables and
	# materialized composites, not composite sources.
	var full_sources := {}
	var locale_sources := {}
	for job in jobs:
		if job["kind"] == "table":
			var canon0 := DatumText._canonical_file_path(
				str(job["sources"][0]))
			full_sources[canon0] = true
			locale_sources[canon0] = true
		elif not (job["sources"] as Array).is_empty():
			full_sources[DatumText._canonical_file_path(
				str(job["sources"][0]))] = true
	var loaded := {}  # canonical -> DatumTable or null
	var validation: Dictionary = report["validation"]
	for job in jobs:
		for src in job["sources"]:
			var canon := DatumText._canonical_file_path(str(src))
			if loaded.has(canon):
				continue
			var table := _load_source(str(src), errors)
			loaded[canon] = table
			var sparse := not full_sources.has(canon)
			var entry := {"path": str(src),
				"rows": table.row_count() if table else 0,
				"valid": false, "issues": [],
				"sparse_overlay": sparse}
			if table:
				var issues: Array = table.validate()
				if sparse:
					issues = issues.filter(
						func(issue): return not _is_sparse_issue(
							str(issue)))
				if profile.locales.size() >= 2 \
						and locale_sources.has(canon):
					var loc := table.missing_translations(
						Array(profile.locales))
					if str(loc.get("error", "")) != "":
						issues.append(str(loc["error"]))
					for m in loc.get("missing", []):
						issues.append("Missing %s translation: %s"
							% [m["locale"],
								m["column"] if str(m["row"]) == ""
								else "%s.%s" % [m["row"], m["column"]]])
				entry["issues"] = issues
				entry["valid"] = issues.is_empty()
				for issue in issues:
					errors.append("%s: %s" % [src, issue])
				validation["issue_count"] = \
					int(validation["issue_count"]) + issues.size()
			(validation["tables"] as Array).append(entry)
	validation["table_count"] = (validation["tables"] as Array).size()

	# --- output paths, collisions, destination state ---
	var source_canons := {}
	for canon in loaded:
		source_canons[canon] = true
	var by_relative := {}
	for job in jobs:
		var relative := _relative_output(profile, job, errors)
		job["relative"] = relative
		if relative == "":
			continue
		var key := DatumText._identity_key(relative)
		if by_relative.has(key):
			errors.append(("Outputs collide: '%s' and '%s' both "
				+ "write %s (rename one, or use the MIRROR/GROUPED "
				+ "layout)") % [by_relative[key], job["name"], relative])
		else:
			by_relative[key] = job["name"]
		job["output"] = output_dir + "/" + relative
		if source_canons.has(
				DatumText._canonical_file_path(str(job["output"]))):
			errors.append("Output would overwrite its own source: "
				+ str(job["output"]))
		_check_destination(output_dir, relative, errors)
	if profile.write_manifest:
		var mkey := DatumText._identity_key(
			profile.manifest_name.strip_edges())
		if by_relative.has(mkey):
			errors.append("Manifest name collides with a built "
				+ "table: " + profile.manifest_name)
	if not errors.is_empty():
		return []

	# --- runtime copies, ref remap, encode ---
	var ref_map := {}  # canonical source -> built output path
	for job in jobs:
		if job["kind"] == "table":
			ref_map[DatumText._canonical_file_path(
				str(job["sources"][0]))] = str(job["output"])
	var entries: Array = []
	for job in jobs:
		var runtime: DatumTable = null
		if job["kind"] == "table":
			var src_table: DatumTable = loaded[
				DatumText._canonical_file_path(str(job["sources"][0]))]
			runtime = src_table.duplicate_table(
				str(src_table.table_name))
		else:
			var stack: Array = []
			for src in job["sources"]:
				stack.append(loaded[
					DatumText._canonical_file_path(str(src))])
			runtime = _materialize_composite(
				str(job["name"]), stack, errors,
				job["sources"])
			if runtime:
				for issue in runtime.validate():
					errors.append("composite '%s': %s"
						% [job["name"], issue])
				if profile.locales.size() >= 2:
					var loc := runtime.missing_translations(
						Array(profile.locales))
					if str(loc.get("error", "")) != "":
						errors.append("composite '%s': %s"
							% [job["name"], str(loc["error"])])
					for m in loc.get("missing", []):
						errors.append("composite '%s': missing "
							% job["name"] + "%s translation: %s"
							% [m["locale"],
								m["column"] if str(m["row"]) == ""
								else "%s.%s" % [m["row"],
									m["column"]]])
		if runtime == null:
			continue
		if profile.strip_editor_meta:
			runtime.editor_meta = {}
		_remap_refs(runtime.columns, ref_map,
			str(job["relative"]), warnings)
		var made := runtime.to_binary()
		if not bool(made.get("ok", false)):
			errors.append("%s: %s" % [job["relative"],
				str(made.get("error", "could not encode"))])
			continue
		entries.append(_entry(job, made["bytes"],
			runtime.row_count(), runtime.columns.size()))
	if not errors.is_empty():
		return []

	if profile.write_manifest:
		var manifest := {
			"format": "datum-build-manifest", "version": 1,
			"profile": str(profile.profile_name),
			"files": [],
		}
		for e in entries:
			(manifest["files"] as Array).append({
				"path": e["relative"], "kind": e["kind"],
				"sources": e["sources"], "bytes": e["bytes"],
				"rows": e["rows"], "sha256": e["sha256"]})
		var mjob := {"kind": "manifest",
			"name": profile.manifest_name.strip_edges(),
			"sources": [],
			"relative": profile.manifest_name.strip_edges(),
			"output": output_dir + "/"
				+ profile.manifest_name.strip_edges()}
		entries.append(_entry(mjob,
			(JSON.stringify(manifest, "\t") + "\n").to_utf8_buffer(),
			0, 0))

	# --- stale outputs from the previous manifest ---
	var stale: Array = []
	if profile.clean_stale:
		stale = _stale_outputs(profile, output_dir, entries,
			source_canons, errors)
		if not errors.is_empty():
			return []
	report["stale_removed"] = stale.duplicate()

	for e in entries:
		(report["files"] as Array).append({
			"kind": e["kind"], "name": e["name"],
			"sources": e["sources"], "output": e["output"],
			"relative": e["relative"], "bytes": e["bytes"],
			"rows": e["rows"], "columns": e["columns"],
			"sha256": e["sha256"]})
		report["total_bytes"] = int(report["total_bytes"]) \
			+ int(e["bytes"])
	report["file_count"] = entries.size()
	# Stale deletions ride along as pseudo-entries so the
	# commit journal covers them in the same transaction.
	for rel in stale:
		entries.append({"kind": "stale", "name": str(rel),
			"sources": [], "relative": str(rel),
			"output": output_dir + "/" + str(rel),
			"bytes": 0, "rows": 0, "columns": 0, "sha256": "",
			"data": PackedByteArray()})
	return entries

static func _entry(job: Dictionary, data: PackedByteArray,
		rows: int, columns: int) -> Dictionary:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return {"kind": job["kind"], "name": job["name"],
		"sources": (job["sources"] as Array).duplicate(),
		"relative": job["relative"], "output": job["output"],
		"bytes": data.size(), "rows": rows, "columns": columns,
		"sha256": ctx.finish().hex_encode(), "data": data}

## The two validate() shapes a sparse overlay produces by
## design (a cleared cell reads as the column default on
## its own table). Anything else an overlay breaks —
## including a stored empty required value the materialized
## composite then carries — is judged on the composite.
static var _sparse_re: RegEx
static func _is_sparse_issue(issue: String) -> bool:
	if _sparse_re == null:
		_sparse_re = RegEx.new()
		_sparse_re.compile(
			"^Row .*: (required .+ is empty|missing value for .+)$")
	return _sparse_re.search(issue) != null

static func _load_source(path: String, errors: Array) -> DatumTable:
	var ext := path.get_extension().to_lower()
	if ext not in ["tres", "res", "datum"]:
		errors.append("Source is not a Datum table file "
			+ "(.tres/.res/.datum): " + path)
		return null
	if DatumText._escapes_project(path):
		errors.append("Source escapes the project: " + path)
		return null
	var scheme_issue := DatumText._scheme_issue(path)
	if scheme_issue != "":
		errors.append(scheme_issue)
		return null
	if not FileAccess.file_exists(path):
		errors.append("Source table not found: " + path)
		return null
	if ext == "datum":
		var res := DatumTable.load_binary(path)
		if res.get("table") == null:
			errors.append("%s: %s" % [path, str(res.get("error", ""))])
			return null
		return res["table"]
	# Beside the cache, like validate_folder: the file as it
	# stands on disk, never an unsaved in-memory copy, and
	# the cached table (if any) is left untouched.
	var res := ResourceLoader.load(path, "",
		ResourceLoader.CACHE_MODE_IGNORE)
	if not (res is DatumTable):
		errors.append("Not a Datum table: " + path)
		return null
	return res

static func _relative_output(profile: DatumBuildProfile,
		job: Dictionary, errors: Array) -> String:
	var override := str(job.get("output_override", ""))
	if override != "":
		var rel := override.replace("\\", "/").simplify_path()
		if rel.begins_with("/") or rel.contains("://") \
				or rel == ".." or rel.begins_with("../"):
			errors.append(("composite '%s': output must be a "
				+ "relative path inside output_dir, got: %s")
				% [job["name"], override])
			return ""
		if rel.get_extension().to_lower() != "datum":
			rel += ".datum"
		return rel
	var file_name := str(job["name"]) + ".datum" \
		if job["kind"] == "composite" \
		else str(job["sources"][0]).get_file().get_basename() \
			+ ".datum"
	match profile.layout:
		DatumBuildProfile.Layout.GROUPED:
			return ("composites/" if job["kind"] == "composite"
				else "tables/") + file_name
		DatumBuildProfile.Layout.MIRROR:
			var root := DatumText._clean_path(profile.source_root)
			var src := str(job["sources"][0])
			var canon_src := DatumText._canonical_file_path(src)
			var canon_root := DatumText._canonical_file_path(root)
			var prefix := canon_root.rstrip("/") + "/"
			if not canon_src.begins_with(prefix):
				errors.append(("'%s': source %s is outside "
					+ "source_root %s (MIRROR layout)")
					% [job["name"], src, root])
				return ""
			var rel_dir := canon_src.substr(prefix.length()) \
				.get_base_dir()
			return (rel_dir + "/" if rel_dir != "" else "") \
				+ file_name
		_:
			return file_name

## A destination the commit cannot safely replace is named
## before anything is written: a folder or special file in
## the way, a symlink (rename would replace the link, not
## its target), a read-only file, a symlinked parent folder
## inside output_dir, a Windows-illegal name.
static func _check_destination(output_dir: String,
		relative: String, errors: Array) -> void:
	var dest := output_dir + "/" + relative
	if relative.split("/")[0].begins_with(".datum-build-"):
		errors.append("Output name is reserved for build "
			+ "staging: " + relative)
		return
	var issue := DatumIO._write_path_issue(dest)
	if issue != "":
		errors.append(issue)
		return
	var parent := output_dir
	for seg in relative.split("/").slice(0, -1):
		parent += "/" + seg
		var d := DirAccess.open(parent.get_base_dir())
		if d and d.is_link(parent.get_file()):
			errors.append("Output folder is a symlink; refusing "
				+ "to build through it: " + parent)
			return
	var dir := DirAccess.open(dest.get_base_dir())
	if dir and dir.is_link(dest.get_file()):
		errors.append("Output is a symlink; refusing to replace "
			+ "the link: " + dest)
		return
	if FileAccess.file_exists(dest):
		var perms := FileAccess.get_unix_permissions(dest)
		if perms != 0 and perms & 146 == 0:
			errors.append("Output is read-only: " + dest)

## Composite stack -> one runtime table. Schema is the
## union of columns (first spelling, latest definition,
## like composite defaults); rows are composite_rows().
## A column whose structural type changes across the stack
## cannot be one runtime column and is refused by name —
## the composite view tolerates it, a shipped table cannot.
static func _materialize_composite(name: String, stack: Array,
		errors: Array, source_paths: Array = []) -> DatumTable:
	var columns: Array = []
	var index_by_key := {}
	var signature_by_key := {}
	for t in stack:
		for c in (t as DatumTable).columns:
			if not (c is Dictionary):
				continue
			var col_name := str((c as Dictionary).get("name", ""))
			if col_name == "":
				continue
			var key := DatumText._identity_key(col_name)
			var signature := "%s|%s|%s|%s" % [
				str(c.get("type", "")), str(c.get("element_type", "")),
				str(c.get("inner_type", "")),
				JSON.stringify(c.get("fields", []))]
			if signature_by_key.has(key) \
					and str(signature_by_key[key]) != signature:
				errors.append(("composite '%s': column '%s' changes "
					+ "type across the stack (%s); a materialized "
					+ "table needs one type — align the schemas")
					% [name, col_name, signature])
				return null
			signature_by_key[key] = signature
			var copy: Dictionary = (c as Dictionary).duplicate(true)
			if index_by_key.has(key):
				copy["name"] = columns[int(index_by_key[key])]["name"]
				columns[int(index_by_key[key])] = copy
			else:
				index_by_key[key] = columns.size()
				columns.append(copy)
	var table := DatumTable.new()
	table.table_name = name
	table.columns = columns
	var rows: Array = []
	for row in DatumTable.composite_rows(stack):
		var values: Dictionary = (row as Dictionary).duplicate(true)
		var rid := str(values.get("id", ""))
		values.erase("id")
		rows.append({"id": rid, "values": values})
	table.rows = rows
	table.editor_meta = {"datum_build": {"kind": "composite",
		"sources": source_paths.duplicate()}}
	return table

## Point ref columns at the built .datum of their target
## when that target is part of this build. A ref to a table
## outside the build keeps its source path and is warned
## about once: the shipped data still depends on that file.
static func _remap_refs(node: Variant, ref_map: Dictionary,
		relative: String, warnings: Array) -> void:
	if node is Dictionary:
		var d: Dictionary = node
		if d.has("ref_table") and str(d["ref_table"]) != "":
			var target := DatumText._clean_path(str(d["ref_table"]))
			var canon := DatumText._canonical_file_path(target)
			if ref_map.has(canon):
				d["ref_table"] = ref_map[canon]
			else:
				var note := ("%s: ref target %s is not part of "
					+ "this build; the built table still points "
					+ "at the source file") % [relative, target]
				if note not in warnings:
					warnings.append(note)
		for k in d:
			_remap_refs(d[k], ref_map, relative, warnings)
	elif node is Array:
		for item in node:
			_remap_refs(item, ref_map, relative, warnings)

static func _stale_outputs(profile: DatumBuildProfile,
		output_dir: String, entries: Array,
		source_canons: Dictionary, errors: Array) -> Array:
	if not profile.write_manifest:
		errors.append("clean_stale needs write_manifest: the "
			+ "previous manifest is what names stale files")
		return []
	var manifest_path := output_dir + "/" \
		+ profile.manifest_name.strip_edges()
	if not FileAccess.file_exists(manifest_path):
		return []
	var parsed = JSON.parse_string(
		FileAccess.get_file_as_string(manifest_path))
	if not (parsed is Dictionary) \
			or str((parsed as Dictionary).get("format", "")) \
				!= "datum-build-manifest":
		errors.append("clean_stale: previous manifest is "
			+ "unreadable, refusing to guess what is stale: "
			+ manifest_path)
		return []
	var current := {}
	for e in entries:
		current[DatumText._identity_key(str(e["relative"]))] = true
	var stale: Array = []
	for f in (parsed as Dictionary).get("files", []):
		if not (f is Dictionary):
			continue
		var rel := str((f as Dictionary).get("path", "")) \
			.replace("\\", "/").simplify_path()
		if rel == "" or rel.begins_with("/") or rel.contains("://") \
				or rel == ".." or rel.begins_with("../") \
				or current.has(DatumText._identity_key(rel)):
			continue
		var dest := output_dir + "/" + rel
		if source_canons.has(DatumText._canonical_file_path(dest)):
			continue  # never delete a source, manifest or not
		if FileAccess.file_exists(dest):
			var dir := DirAccess.open(dest.get_base_dir())
			if dir and dir.is_link(dest.get_file()):
				continue
			stale.append(rel)
	return stale

## Stage everything, then commit with a rollback journal.
static func _commit(entries: Array, report: Dictionary,
		options: Dictionary) -> void:
	var errors: Array = report["errors"]
	var output_dir := str(report["output_dir"])
	var created_dirs: Array = []
	if not _ensure_dir(output_dir, created_dirs):
		errors.append("Could not create output_dir: " + output_dir)
		return
	var stamp := "%d-%d-%d" % [OS.get_process_id(),
		Time.get_ticks_usec(), randi()]
	var staging := output_dir + "/.datum-build-staging-" + stamp
	var backup := output_dir + "/.datum-build-backup-" + stamp
	if DirAccess.dir_exists_absolute(staging) \
			or DirAccess.dir_exists_absolute(backup) \
			or not _ensure_dir(staging, []) \
			or not _ensure_dir(backup, []):
		errors.append("Could not create build staging in "
			+ output_dir)
		_remove_tree(staging)
		_remove_tree(backup)
		_remove_created_dirs(created_dirs)
		return

	# Stage + verify every file before touching an output.
	var staged_count := 0
	var fail_staged := int(options.get("_fail_after_staged", -1))
	for e in entries:
		if e["kind"] == "stale":
			continue
		var staged_path := staging + "/" + str(e["relative"])
		if not _ensure_dir(staged_path.get_base_dir(), []) \
				or DatumIO._write_bytes_atomic(staged_path,
					e["data"]) != OK:
			errors.append("Could not stage " + str(e["relative"]))
			break
		if str(e["relative"]).get_extension().to_lower() == "datum":
			var check := DatumTable.from_binary(
				FileAccess.get_file_as_bytes(staged_path))
			if check.get("table") == null:
				errors.append("Staged %s does not decode: %s"
					% [e["relative"], str(check.get("error", ""))])
				break
		staged_count += 1
		if fail_staged >= 0 and staged_count >= fail_staged:
			errors.append(("Injected failure after staging %d "
				+ "file(s) (test hook)") % staged_count)
			break
	if not errors.is_empty():
		_remove_tree(staging)
		_remove_tree(backup)
		_remove_created_dirs(created_dirs)
		report["rolled_back"] = true
		return

	# Commit: move each previous version aside, move the
	# staged file in. Journal every step for rollback.
	var journal: Array = []  # {dest, backup, placed, relative}
	var committed_count := 0
	var fail_commits := int(options.get("_fail_after_commits", -1))
	for e in entries:
		var dest := str(e["output"])
		var slot := backup + ("/stale/" if e["kind"] == "stale"
			else "/entries/") + str(e["relative"])
		var record := {"dest": dest, "backup": "",
			"placed": false, "relative": str(e["relative"])}
		journal.append(record)
		if e["kind"] != "stale" \
				and not _ensure_dir(dest.get_base_dir(),
					created_dirs):
			errors.append("Could not create folder for " + dest)
			break
		if FileAccess.file_exists(dest):
			if not _ensure_dir(slot.get_base_dir(), []) \
					or DirAccess.rename_absolute(dest, slot) != OK:
				errors.append("Could not move previous output "
					+ "aside: " + dest)
				break
			record["backup"] = slot
		if e["kind"] == "stale":
			record["placed"] = true  # deletion is the placement
		else:
			var staged_path := staging + "/" + str(e["relative"])
			if DirAccess.rename_absolute(staged_path, dest) != OK:
				errors.append("Could not move built file into "
					+ "place: " + dest)
				break
			record["placed"] = true
		committed_count += 1
		if fail_commits >= 0 and committed_count >= fail_commits:
			errors.append(("Injected failure after committing %d "
				+ "file(s) (test hook)") % committed_count)
			break

	if not errors.is_empty():
		# Roll back in reverse: remove what was placed, move
		# every previous version (and stale deletion) back.
		for i in range(journal.size() - 1, -1, -1):
			var record: Dictionary = journal[i]
			if bool(record["placed"]) \
					and FileAccess.file_exists(str(record["dest"])):
				DirAccess.remove_absolute(str(record["dest"]))
			if str(record["backup"]) != "":
				_ensure_dir(str(record["dest"]).get_base_dir(), [])
				DirAccess.rename_absolute(str(record["backup"]),
					str(record["dest"]))
		_remove_tree(staging)
		_remove_tree(backup)
		_remove_created_dirs(created_dirs)
		report["rolled_back"] = true
		return

	_remove_tree(staging)
	_remove_tree(backup)
	report["committed"] = true
	report["ok"] = true

## Create dir and any missing ancestors; record the ones
## this call created (deepest last) for rollback.
static func _ensure_dir(dir: String, created: Array) -> bool:
	if dir == "" or DirAccess.dir_exists_absolute(dir):
		return true
	var missing: Array = []
	var cur := dir
	while cur != "" and cur != "res://" and cur != "user://" \
			and cur != "/" \
			and not DirAccess.dir_exists_absolute(cur):
		missing.append(cur)
		var parent := cur.get_base_dir()
		if parent == cur:
			break
		cur = parent
	if DirAccess.make_dir_recursive_absolute(dir) != OK \
			and not DirAccess.dir_exists_absolute(dir):
		return false
	for i in range(missing.size() - 1, -1, -1):
		created.append(missing[i])
	return true

static func _remove_created_dirs(created: Array) -> void:
	# Deepest first; only folders still empty are removed,
	# so anything a user dropped in meanwhile survives.
	var sorted := created.duplicate()
	sorted.sort_custom(func(a, b):
		return str(a).length() > str(b).length())
	for dir in sorted:
		var d := DirAccess.open(str(dir))
		if d == null:
			continue
		d.include_hidden = true
		var empty := true
		d.list_dir_begin()
		var entry := d.get_next()
		while entry != "":
			if entry != "." and entry != "..":
				empty = false
				break
			entry = d.get_next()
		d.list_dir_end()
		if empty:
			DirAccess.remove_absolute(str(dir))

## Recursive delete, only ever for this build's own
## staging/backup folders (marker-checked).
static func _remove_tree(path: String) -> void:
	if not path.contains("/.datum-build-"):
		return
	var d := DirAccess.open(path)
	if d == null:
		return
	d.include_hidden = true
	var names: Array = []
	d.list_dir_begin()
	var entry := d.get_next()
	while entry != "":
		if entry != "." and entry != "..":
			names.append(entry)
		entry = d.get_next()
	d.list_dir_end()
	for name in names:
		var child := path + "/" + str(name)
		if d.dir_exists(str(name)) and not d.is_link(str(name)):
			_remove_tree(child)
		else:
			DirAccess.remove_absolute(child)
	DirAccess.remove_absolute(path)
