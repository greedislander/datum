extends SceneTree
## Headless CI gate: validate every Datum table in the given
## folders/files and exit 0 (all valid) or 1 (any issue, a
## missing folder, no tables found, or bad usage).
##
## godot --headless --path . \
## -s res://addons/datum/datum_ci_check.gd -- \
## res://data [--locales en,ar] [--no-recursive]
##
## Each argument after -- is a folder (scanned recursively for
## .tres/.res/.datum Datum; other resources are reported skipped,
## never loaded) or a single table file. --locales folds
## missing <field>_<locale> translations into the issues.
## Ref cells are cross-checked against their target tables, so
## a dangling reference fails the run with the file holding it.
## Run `godot --headless --path . --import` once first on a
## fresh checkout so the project (and this addon's classes) are
## scanned, exactly as for any headless script run.
const Runtime := preload("datum_runtime.gd")

func _init() -> void:
	var paths: Array = []
	var locales: Array = []
	var locales_given := false
	var recursive := true
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var arg := str(args[i])
		if arg == "--no-recursive":
			recursive = false
		elif arg == "--locales" and i + 1 < args.size():
			locales_given = true
			i += 1
			for loc in str(args[i]).split(","):
				if loc.strip_edges() != "":
					locales.append(loc.strip_edges())
		elif arg.begins_with("--locales="):
			locales_given = true
			for loc in arg.substr(10).split(","):
				if loc.strip_edges() != "":
					locales.append(loc.strip_edges())
		elif arg.begins_with("--"):
			printerr("datum_ci_check: unknown option " + arg)
			quit(1)
			return
		else:
			paths.append(arg)
		i += 1
	# --locales= / --locales with no value would otherwise parse to zero
	# locales and silently skip the translation check, exiting 0 — a CI gate
	# green on a check that never ran.
	if locales_given and locales.is_empty():
		printerr("datum_ci_check: --locales needs at least one "
			+ "locale, e.g. --locales en,ar")
		quit(1)
		return
	# A flag swallowed as a locale (--locales
	# en,--no-recursive) left recursion on and checked a
	# locale no column can carry, exiting 0 on a folder
	# with no locale columns. No locale starts with --.
	for loc in locales:
		if str(loc).begins_with("--"):
			printerr("datum_ci_check: --locales value looks "
				+ "like an option: " + str(loc))
			quit(1)
			return
	if paths.is_empty():
		printerr("Usage: godot --headless --path . "
			+ "-s res://addons/datum/datum_ci_check.gd -- "
			+ "<folder-or-table> [...] [--locales en,ar] "
			+ "[--no-recursive]")
		quit(1)
		return
	var ok := true
	for path in paths:
		var report: Dictionary = Runtime.validate_folder(
			str(path), recursive, locales)
		print(report.text)
		if not report.ok:
			ok = false
	quit(0 if ok else 1)
