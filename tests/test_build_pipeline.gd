extends SceneTree
## Datum build pipeline: profile resource, full
## validation before writing, bulk .datum export, composite
## materialization, ref remapping, manifest + sizes, and
## multi-file staging/rollback (a failure mid-commit
## restores every previous output and removes new ones).
## Run in a throwaway project holding addons/datum (import
## first): godot --headless --path . --import, then
## godot --headless --path . -s res://tests/test_build_pipeline.gd
## Exits non-zero if a check fails.
var fails := 0
var checks := 0

func check(cond: bool, name: String) -> void:
	checks += 1
	print(("PASS " if cond else "FAIL ") + name)
	if not cond:
		fails += 1

const ROOT := "user://datum_build_test"
const SRC := ROOT + "/src"
const OUT := ROOT + "/out"

func _wipe(path: String) -> void:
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
			_wipe(child)
		else:
			DirAccess.remove_absolute(child)
	DirAccess.remove_absolute(path)

func _save_table(table: DatumTable, path: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	check(ResourceSaver.save(table, path) == OK, "save " + path)

func _bytes(path: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(path)

func _no_staging_left(dir: String) -> bool:
	var d := DirAccess.open(dir)
	if d == null:
		return true
	d.include_hidden = true
	d.list_dir_begin()
	var entry := d.get_next()
	var clean := true
	while entry != "":
		if entry.begins_with(".datum-build-"):
			clean = false
		entry = d.get_next()
	d.list_dir_end()
	return clean

func _items() -> DatumTable:
	var t := DatumTable.new()
	t.table_name = "Items"
	t.add_column("name", "string", true)
	t.add_row("iron", {"name": "Iron"})
	t.add_row("oak", {"name": "Oak"})
	return t

func _weapons(damage: int) -> DatumTable:
	var t := DatumTable.new()
	t.table_name = "Weapons"
	t.add_column("name", "string", true)
	t.add_column("damage", "int")
	t.add_column("material", "ref", false, [], "string",
		SRC + "/items.tres")
	t.add_row("axe", {"name": "Axe", "damage": damage,
		"material": "iron"})
	t.add_row("bow", {"name": "Bow", "damage": 7,
		"material": "oak"})
	t.editor_meta = {"locked": true}
	return t

func _patch() -> DatumTable:
	var t := DatumTable.new()
	t.table_name = "Weapons Patch"
	t.add_column("name", "string", true)
	t.add_column("damage", "int")
	t.add_column("material", "ref", false, [], "string",
		SRC + "/items.tres")
	t.add_row("axe", {"damage": 20})
	t.clear_cell("axe", "name")
	t.clear_cell("axe", "material")
	t.add_row("spear", {"name": "Spear", "damage": 11,
		"material": "oak"})
	return t

func _profile() -> DatumBuildProfile:
	var p := DatumBuildProfile.new()
	p.profile_name = "Test Build"
	p.output_dir = OUT
	p.table_paths = PackedStringArray(
		[SRC + "/items.tres", SRC + "/weapons.tres"])
	p.composites = [{"name": "weapons_runtime",
		"sources": [SRC + "/weapons.tres", SRC + "/patch.tres"]}]
	return p

func _init() -> void:
	_wipe(ROOT)
	_save_table(_items(), SRC + "/items.tres")
	_save_table(_weapons(18), SRC + "/weapons.tres")
	_save_table(_patch(), SRC + "/patch.tres")
	var src_md5 := {}
	for f in ["items.tres", "weapons.tres", "patch.tres"]:
		src_md5[f] = FileAccess.get_md5(SRC + "/" + f)

	# --- profile resource round-trip ---
	var profile := _profile()
	check(ResourceSaver.save(profile, ROOT + "/profile.tres") == OK,
		"save profile resource")
	var loaded = ResourceLoader.load(ROOT + "/profile.tres", "",
		ResourceLoader.CACHE_MODE_IGNORE)
	check(loaded is DatumBuildProfile
		and (loaded as DatumBuildProfile).table_paths.size() == 2
		and (loaded as DatumBuildProfile).composites.size() == 1
		and (loaded as DatumBuildProfile).profile_issues().is_empty(),
		"profile reloads with tables + composite")

	# --- dry run validates and sizes, writes nothing ---
	var dry := DatumBuildPipeline.build(profile, {"dry_run": true})
	check(bool(dry["ok"]) and not bool(dry["committed"])
		and int(dry["file_count"]) == 4
		and int(dry["total_bytes"]) > 0
		and not DirAccess.dir_exists_absolute(OUT),
		"dry run ok, 4 files sized, output dir not created: "
		+ str(dry["errors"]))

	# --- real build ---
	var report := DatumBuildPipeline.build(profile)
	check(bool(report["ok"]) and bool(report["committed"]),
		"build commits: " + str(report["errors"]))
	for f in report["files"]:
		check(FileAccess.file_exists(str(f["output"]))
			and FileAccess.get_size(str(f["output"]))
				== int(f["bytes"]),
			"reported size matches disk: " + str(f["relative"]))
	check(_no_staging_left(OUT), "no staging/backup left after build")
	for f in src_md5:
		check(FileAccess.get_md5(SRC + "/" + str(f)) == src_md5[f],
			"source untouched: " + str(f))

	var built_weapons = DatumTable.load_binary(
		OUT + "/weapons.datum")["table"]
	check(built_weapons != null
		and built_weapons.get_cell("axe", "damage") == 18
		and built_weapons.editor_meta.is_empty(),
		"built weapons: values kept, editor_meta stripped")
	var ref_target := ""
	for c in (built_weapons.columns if built_weapons else []):
		if str(c.get("name", "")) == "material":
			ref_target = str(c.get("ref_table", ""))
	check(ref_target == OUT + "/items.datum",
		"ref remapped to built .datum: " + ref_target)
	check(built_weapons != null
		and built_weapons.validate().is_empty(),
		"built weapons validate clean against built items")

	var runtime = DatumTable.load_binary(
		OUT + "/weapons_runtime.datum")["table"]
	check(runtime != null
		and runtime.get_cell("axe", "damage") == 20
		and runtime.get_cell("axe", "name") == "Axe"
		and runtime.get_cell("axe", "material") == "iron"
		and runtime.get_cell("spear", "damage") == 11
		and runtime.row_count() == 3,
		"composite materialized: overlay wins per stored cell, "
		+ "base cells stand, new row added")
	check(runtime != null and runtime.validate().is_empty(),
		"materialized composite validates")

	var manifest = JSON.parse_string(FileAccess.get_file_as_string(
		OUT + "/datum_build_manifest.json"))
	check(manifest is Dictionary
		and (manifest["files"] as Array).size() == 3,
		"manifest lists the 3 built tables")

	# --- validation failure writes nothing ---
	var bad := DatumTable.new()
	bad.table_name = "Bad"
	bad.add_column("name", "string", true)
	bad.add_row("x", {"name": ""})
	_save_table(bad, SRC + "/bad.tres")
	DirAccess.make_dir_recursive_absolute(ROOT + "/out_bad")
	var sentinel := FileAccess.open(ROOT + "/out_bad/keep.txt",
		FileAccess.WRITE)
	sentinel.store_string("keep me")
	sentinel.close()
	var bad_profile := _profile()
	bad_profile.output_dir = ROOT + "/out_bad"
	bad_profile.table_paths.append(SRC + "/bad.tres")
	var bad_report := DatumBuildPipeline.build(bad_profile)
	check(not bool(bad_report["ok"])
		and not (bad_report["errors"] as Array).is_empty()
		and FileAccess.get_file_as_string(
			ROOT + "/out_bad/keep.txt") == "keep me"
		and not FileAccess.file_exists(
			ROOT + "/out_bad/items.datum"),
		"invalid source fails validation, output untouched: "
		+ str(bad_report["errors"]))

	# --- output collision + output-over-source refused ---
	_save_table(_items(), SRC + "/a/items.tres")
	_save_table(_items(), SRC + "/b/items.tres")
	var collide := DatumBuildProfile.new()
	collide.output_dir = ROOT + "/out_collide"
	collide.table_paths = PackedStringArray(
		[SRC + "/a/items.tres", SRC + "/b/items.tres"])
	var collide_report := DatumBuildPipeline.build(collide)
	check(not bool(collide_report["ok"])
		and not DirAccess.dir_exists_absolute(ROOT + "/out_collide"),
		"flat basename collision refused before writing")
	var grouped := collide.detached_copy()
	grouped.layout = DatumBuildProfile.Layout.GROUPED
	grouped.table_paths = PackedStringArray([SRC + "/items.tres"])
	grouped.composites = [{"name": "weapons_runtime",
		"sources": [SRC + "/weapons.tres", SRC + "/patch.tres"]}]
	var grouped_report := DatumBuildPipeline.validate(grouped)
	var relatives: Array = []
	for f in grouped_report["files"]:
		relatives.append(str(f["relative"]))
	check(bool(grouped_report["ok"]) or relatives.has("tables/items.datum"),
		"grouped layout organizes tables/ + composites/: "
		+ str(relatives))
	check(relatives.has("tables/items.datum")
		and relatives.has("composites/weapons_runtime.datum"),
		"grouped relative paths exact")

	var mirror := DatumBuildProfile.new()
	mirror.output_dir = ROOT + "/out_mirror"
	mirror.layout = DatumBuildProfile.Layout.MIRROR
	mirror.source_root = SRC
	mirror.table_paths = PackedStringArray(
		[SRC + "/a/items.tres", SRC + "/weapons.tres"])
	var mirror_report := DatumBuildPipeline.validate(mirror)
	var mirror_relatives: Array = []
	for f in mirror_report["files"]:
		mirror_relatives.append(str(f["relative"]))
	check(mirror_relatives.has("a/items.datum")
		and mirror_relatives.has("weapons.datum"),
		"mirror layout keeps source folders: "
		+ str(mirror_relatives))

	var self_src := _items()
	check(self_src.save_binary(SRC + "/self.datum") == "",
		"save .datum source")
	var self_profile := DatumBuildProfile.new()
	self_profile.output_dir = SRC
	self_profile.table_paths = PackedStringArray([SRC + "/self.datum"])
	var self_before := _bytes(SRC + "/self.datum")
	var self_report := DatumBuildPipeline.build(self_profile)
	check(not bool(self_report["ok"])
		and _bytes(SRC + "/self.datum") == self_before,
		"output overwriting its own source refused")

	# --- rollback: failure after every file committed ---
	var v1 := {}
	for f in ["items.datum", "weapons.datum",
			"weapons_runtime.datum", "datum_build_manifest.json"]:
		v1[f] = _bytes(OUT + "/" + f)
	_save_table(_weapons(99), SRC + "/weapons.tres")
	var extra := DatumTable.new()
	extra.table_name = "Extra"
	extra.add_column("name", "string", true)
	extra.add_row("e1", {"name": "Extra One"})
	_save_table(extra, SRC + "/extra.tres")
	var extended_profile := _profile()
	extended_profile.table_paths.append(SRC + "/extra.tres")
	# items, weapons, extra, composite, manifest = 5 commits,
	# then the injected failure forces a full rollback.
	var rolled := DatumBuildPipeline.build(extended_profile,
		{"_fail_after_commits": 5})
	check(not bool(rolled["ok"]) and bool(rolled["rolled_back"])
		and not bool(rolled["committed"]),
		"mid-commit failure reports rollback")
	for f in v1:
		check(_bytes(OUT + "/" + str(f)) == v1[f],
			"rollback restored byte-identical: " + str(f))
	check(not FileAccess.file_exists(OUT + "/extra.datum"),
		"rollback removed the newly added output")
	check(_no_staging_left(OUT), "no staging/backup left after rollback")

	# Same build without the injected failure lands whole.
	var rebuilt := DatumBuildPipeline.build(extended_profile)
	var rebuilt_weapons = DatumTable.load_binary(
		OUT + "/weapons.datum")["table"]
	check(bool(rebuilt["ok"]) and rebuilt_weapons != null
		and rebuilt_weapons.get_cell("axe", "damage") == 99
		and FileAccess.file_exists(OUT + "/extra.datum"),
		"rebuild after rollback lands the new data")

	# --- clean_stale removes only manifest-listed outputs ---
	var v3_profile := _profile()
	v3_profile.clean_stale = true
	var v3 := DatumBuildPipeline.build(v3_profile)
	check(bool(v3["ok"])
		and (v3["stale_removed"] as Array).has("extra.datum")
		and not FileAccess.file_exists(OUT + "/extra.datum")
		and FileAccess.file_exists(OUT + "/items.datum"),
		"clean_stale removed extra.datum only: "
		+ str(v3["errors"]))

	print("test_build_pipeline: %d checks, %d fails"
		% [checks, fails])
	quit(1 if fails > 0 else 0)
