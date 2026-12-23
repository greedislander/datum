@tool
class_name DatumBuildProfile
extends Resource
## A saved data-build recipe: which source tables (and
## composite stacks) ship, where the built .datum files land,
## and how they are organized there. DatumBuildPipeline
## executes it; datum_build_cli.gd runs it headless / in CI.
##
## Save one as a .tres next to your data, e.g.
## res://data/build_profile.tres, and edit it in the
## Inspector. Building never modifies the profile or any
## source table: outputs are fresh .datum files written
## transactionally (staging + rollback, see the pipeline).
##
## composites entries are Dictionaries:
##   {"name": "weapons_runtime",
##    "sources": ["res://data/weapons.tres",
##                "res://data/weapons_dlc.tres"]}
## Sources are base first, overlays after, exactly like
## DatumTable.composite_rows(). An entry may also carry
## "output" (a file name or relative path under output_dir,
## .datum appended when missing) to override the name.

enum Layout {
	## Every output directly in output_dir.
	FLAT = 0,
	## Outputs mirror each source's folder relative to
	## source_root (composites use their first source).
	## A source outside source_root is refused by name.
	MIRROR = 1,
	## Tables under tables/, composites under composites/.
	GROUPED = 2,
}

@export var profile_name: String = "Datum Build"
## Folder the built .datum files (and the manifest) land in.
## Created when missing. May be res://, user:// or absolute.
@export_dir var output_dir: String = "res://data/build"
## Source table files (.tres / .res / .datum) to ship, one
## built .datum each, named after the source file.
@export var table_paths: PackedStringArray = []
## Composite stacks to materialize into single runtime
## tables: [{name, sources: [...], output: optional}].
@export var composites: Array = []
@export var layout: Layout = Layout.FLAT
## Root the MIRROR layout measures source folders against.
@export_dir var source_root: String = ""
## When on (default), a datum_build_manifest.json listing
## every built file (path, bytes, rows, SHA-256) is written
## with the outputs, in the same transaction.
@export var write_manifest: bool = true
@export var manifest_name: String = "datum_build_manifest.json"
## Delete files a previous build's manifest listed that this
## build no longer produces. Only manifest-listed files
## inside output_dir are ever removed, as part of the same
## transaction (a failed build restores them). Files the
## manifest does not name are never touched.
@export var clean_stale: bool = false
## Clear editor_meta on the built copies (editor-only state
## such as locks and conditional rules stays out of the
## shipped data). Source tables keep theirs.
@export var strip_editor_meta: bool = true
## Two or more locales (["en", "ar"]) fold
## missing_translations() into the pre-build validation,
## exactly like the CI gate's --locales. Empty = no check.
@export var locales: PackedStringArray = []

## Structural issues with the recipe itself (no file is
## loaded): empty output_dir, no tables and no composites,
## a malformed composite entry, MIRROR without source_root,
## a manifest name that is not a plain .json file name.
## The pipeline runs this first and refuses to build on any
## issue; file-level problems (missing/invalid tables,
## output collisions) are the pipeline's own report.
func profile_issues() -> Array:
	var issues: Array = []
	if output_dir.strip_edges().is_empty():
		issues.append("output_dir is empty")
	if table_paths.is_empty() and composites.is_empty():
		issues.append("profile names no tables and no composites; "
			+ "there is nothing to build")
	for i in table_paths.size():
		if str(table_paths[i]).strip_edges().is_empty():
			issues.append("table_paths[%d] is empty" % i)
	for i in composites.size():
		var entry = composites[i]
		if not (entry is Dictionary):
			issues.append("composites[%d] is not a Dictionary "
				+ "{name, sources}" % i)
			continue
		var name := str((entry as Dictionary).get("name", "")).strip_edges()
		if name.is_empty():
			issues.append("composites[%d] has no name" % i)
		var sources = (entry as Dictionary).get("sources", [])
		if not (sources is Array) and not (sources is PackedStringArray):
			issues.append("composite '%s': sources is not an Array "
				+ "of table paths" % name)
		elif (sources as Array).size() < 2 if sources is Array \
				else (sources as PackedStringArray).size() < 2:
			issues.append("composite '%s' needs at least two source "
				+ "tables (base + overlay); a single table belongs "
				+ "in table_paths" % name)
		else:
			for s in sources:
				if str(s).strip_edges().is_empty():
					issues.append("composite '%s' has an empty "
						+ "source path" % name)
	if layout == Layout.MIRROR and source_root.strip_edges().is_empty():
		issues.append("layout is MIRROR but source_root is empty")
	if write_manifest:
		var m := manifest_name.strip_edges()
		if m.is_empty() or m.contains("/") or m.contains("\\") \
				or m.get_extension().to_lower() != "json":
			issues.append("manifest_name must be a plain .json file "
				+ "name, got: " + manifest_name)
	if locales.size() == 1:
		issues.append("locales needs at least two locales for the "
			+ "missing-translation check, got one: " + str(locales[0]))
	return issues

## A detached copy with the same recipe, so a caller (the
## CLI's --output / --locales overrides) can adjust it
## without mutating the saved profile resource.
func detached_copy() -> DatumBuildProfile:
	var copy := DatumBuildProfile.new()
	copy.profile_name = profile_name
	copy.output_dir = output_dir
	copy.table_paths = table_paths.duplicate()
	copy.composites = composites.duplicate(true)
	copy.layout = layout
	copy.source_root = source_root
	copy.write_manifest = write_manifest
	copy.manifest_name = manifest_name
	copy.clean_stale = clean_stale
	copy.strip_editor_meta = strip_editor_meta
	copy.locales = locales.duplicate()
	return copy
