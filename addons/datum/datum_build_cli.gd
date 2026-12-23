extends SceneTree
## Headless data build: validate every source, then ship
## runtime .datum files transactionally (staging + rollback
## — a failed build leaves the output folder untouched).
## Exit 0 when the build landed (or validated, with
## --validate-only / --dry-run), 1 on any issue or bad usage.
##
## From a saved profile:
## godot --headless --path . \
##   -s res://addons/datum/datum_build_cli.gd -- \
##   --profile res://data/build_profile.tres
##
## Ad hoc, tables and/or folders plus an output folder:
## godot --headless --path . \
##   -s res://addons/datum/datum_build_cli.gd -- \
##   res://data --output res://data/build \
##   [--composite weapons=res://data/weapons.tres,res://data/weapons_dlc.tres]
##
## Options (both forms; they override the profile):
##   --output <dir>        output folder
##   --layout flat|mirror|grouped
##   --source-root <dir>   root for the mirror layout
##   --locales en,ar       missing-translation check
##   --composite name=base,overlay[,overlay...]  (repeatable)
##   --no-recursive        folder arguments: top level only
##   --clean-stale         remove previous-manifest files
##                         this build no longer produces
##   --no-manifest         skip datum_build_manifest.json
##   --keep-editor-meta    do not strip editor_meta
##   --validate-only       validate + report sizes, write
##                         nothing (same as --dry-run)
##   --json                print the report as JSON
## Run `godot --headless --path . --import` once first on a
## fresh checkout, exactly as for datum_ci_check.gd.
const Profile := preload("datum_build_profile.gd")
const Pipeline := preload("datum_build_pipeline.gd")
const Runtime := preload("datum_runtime.gd")

func _init() -> void:
	var profile_path := ""
	var paths: Array = []
	var composites: Array = []
	var overrides := {}
	var recursive := true
	var dry_run := false
	var as_json := false
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var arg := str(args[i])
		var value := ""
		if arg.contains("=") and arg.begins_with("--"):
			value = arg.substr(arg.find("=") + 1)
			arg = arg.substr(0, arg.find("="))
		match arg:
			"--profile", "--output", "--layout", "--source-root", \
					"--locales", "--composite":
				if value == "":
					if i + 1 >= args.size() \
							or str(args[i + 1]).begins_with("--"):
						_usage(arg + " needs a value")
						return
					i += 1
					value = str(args[i])
				match arg:
					"--profile": profile_path = value
					"--output": overrides["output_dir"] = value
					"--layout": overrides["layout"] = value
					"--source-root": overrides["source_root"] = value
					"--locales": overrides["locales"] = value
					"--composite":
						var eq := value.find("=")
						if eq <= 0:
							_usage("--composite needs "
								+ "name=base,overlay")
							return
						var sources: Array = []
						for s in value.substr(eq + 1).split(","):
							if s.strip_edges() != "":
								sources.append(s.strip_edges())
						composites.append({
							"name": value.left(eq).strip_edges(),
							"sources": sources})
			"--no-recursive": recursive = false
			"--validate-only", "--dry-run": dry_run = true
			"--json": as_json = true
			"--clean-stale": overrides["clean_stale"] = true
			"--no-manifest": overrides["write_manifest"] = false
			"--keep-editor-meta":
				overrides["strip_editor_meta"] = false
			_:
				if arg.begins_with("--"):
					_usage("unknown option " + arg)
					return
				paths.append(arg)
		i += 1

	var profile: DatumBuildProfile = null
	if profile_path != "":
		var loaded := ResourceLoader.load(profile_path, "",
			ResourceLoader.CACHE_MODE_IGNORE)
		if not (loaded is DatumBuildProfile):
			printerr("datum_build_cli: not a DatumBuildProfile: "
				+ profile_path)
			quit(1)
			return
		# Overrides adjust a detached copy; the saved
		# profile resource is never mutated by a CLI run.
		profile = (loaded as DatumBuildProfile).detached_copy()
	else:
		profile = Profile.new()
		profile.profile_name = "CLI build"

	# Positional folders/tables add to the profile's tables.
	# Folders scan like the CI gate: Datum tables in,
	# other resources named as skipped, never loaded.
	var skipped_notes: Array = []
	for path in paths:
		var p := str(path)
		if DirAccess.dir_exists_absolute(p):
			var found: Array = []
			var skipped: Array = []
			Runtime._scan_tables(p, recursive, 0, found, skipped)
			found.sort()
			for f in found:
				profile.table_paths.append(str(f))
			for s in skipped:
				skipped_notes.append("%s: skipped (%s)"
					% [s["path"], s["reason"]])
			if found.is_empty():
				printerr("datum_build_cli: no Datum tables in "
					+ p)
				quit(1)
				return
		else:
			profile.table_paths.append(p)
	for entry in composites:
		profile.composites.append(entry)

	if overrides.has("output_dir"):
		profile.output_dir = str(overrides["output_dir"])
	if overrides.has("source_root"):
		profile.source_root = str(overrides["source_root"])
	if overrides.has("clean_stale"):
		profile.clean_stale = true
	if overrides.has("write_manifest"):
		profile.write_manifest = false
	if overrides.has("strip_editor_meta"):
		profile.strip_editor_meta = false
	if overrides.has("layout"):
		match str(overrides["layout"]).to_lower():
			"flat": profile.layout = Profile.Layout.FLAT
			"mirror": profile.layout = Profile.Layout.MIRROR
			"grouped": profile.layout = Profile.Layout.GROUPED
			_:
				_usage("--layout must be flat, mirror or grouped")
				return
	if overrides.has("locales"):
		var locales := PackedStringArray()
		for loc in str(overrides["locales"]).split(","):
			if loc.strip_edges() != "":
				locales.append(loc.strip_edges())
		if locales.is_empty():
			_usage("--locales needs at least one locale, "
				+ "e.g. --locales en,ar")
			return
		profile.locales = locales
	if profile_path == "" and not overrides.has("output_dir"):
		_usage("ad-hoc builds need --output <dir> "
			+ "(or use --profile)")
		return
	if profile.table_paths.is_empty() and profile.composites.is_empty():
		_usage("nothing to build: give table/folder paths, "
			+ "--composite, or --profile")
		return

	var report := Pipeline.build(profile, {"dry_run": dry_run})
	for note in skipped_notes:
		(report["warnings"] as Array).append(note)
	if as_json:
		print(JSON.stringify(report, "\t"))
	else:
		print(report["text"])
		for note in skipped_notes:
			print("  " + note)
	quit(0 if bool(report["ok"]) else 1)

func _usage(why: String) -> void:
	printerr("datum_build_cli: " + why)
	printerr("Usage: godot --headless --path . "
		+ "-s res://addons/datum/datum_build_cli.gd -- "
		+ "--profile <profile.tres> | <folder-or-table> [...] "
		+ "--output <dir> [--composite name=base,overlay] "
		+ "[--layout flat|mirror|grouped] [--locales en,ar] "
		+ "[--clean-stale] [--validate-only] [--json]")
	quit(1)
