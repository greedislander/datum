extends SceneTree
## Datum small time-savers: external-change save guard
## (DatumSaveGuard), stale generated classes
## (DatumCodegenStale), Excel sheet picking
## (DatumSheetPicker) and dirty-table recovery copies
## (DatumRecovery).
## Run in a throwaway Godot 4.8 project holding
## addons/datum and this file under tests/:
##   godot --headless --path . --import
##   godot --headless --path . -s res://tests/test_time_savers.gd
## Exits non-zero when a check fails.
var fails := 0
var checks := 0

func check(cond: bool, name: String) -> void:
	checks += 1
	print(("PASS " if cond else "FAIL ") + name)
	if not cond:
		fails += 1

const DIR := "user://time_savers_test"
const REC_DIR := DIR + "/recovery"

func write_text(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func make_weapons() -> DatumTable:
	var t := DatumTable.new()
	t.table_name = "Weapons"
	t.add_column("damage", "int")
	t.add_column("rarity", "enum", false, ["common", "rare"])
	t.add_row("sword", {"damage": 10, "rarity": "common"})
	t.add_row("potion", {"damage": 0, "rarity": "rare"})
	return t

# Copy an exported workbook and add a second data sheet
# ("Armor", same cells as sheet1) the way Excel would:
# extra worksheet part + workbook entry + relationship.
func add_second_sheet(src: String, dst: String) -> bool:
	var reader := ZIPReader.new()
	if reader.open(src) != OK:
		return false
	var parts := {}
	for name in reader.get_files():
		parts[name] = reader.read_file(name)
	reader.close()
	parts["xl/worksheets/sheet9.xml"] = \
		parts["xl/worksheets/sheet1.xml"]
	var workbook := (parts["xl/workbook.xml"] as PackedByteArray) \
		.get_string_from_utf8()
	workbook = workbook.replace("</sheets>",
		"<sheet name=\"Armor\" sheetId=\"9\" r:id=\"rId9\"/></sheets>")
	parts["xl/workbook.xml"] = workbook.to_utf8_buffer()
	var rels := (parts["xl/_rels/workbook.xml.rels"] \
		as PackedByteArray).get_string_from_utf8()
	rels = rels.replace("</Relationships>",
		"<Relationship Id=\"rId9\" Type=\"http://schemas." \
		+ "openxmlformats.org/officeDocument/2006/relationships/" \
		+ "worksheet\" Target=\"worksheets/sheet9.xml\"/>" \
		+ "</Relationships>")
	parts["xl/_rels/workbook.xml.rels"] = rels.to_utf8_buffer()
	var packer := ZIPPacker.new()
	if packer.open(dst) != OK:
		return false
	for name in parts:
		packer.start_file(name)
		packer.write_file(parts[name])
		packer.close_file()
	return packer.close() == OK

func _init() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)

	# --- save guard -------------------------------------
	var guard_path := DIR + "/weapons.tres"
	write_text(guard_path, "version one\n")
	var guard := DatumSaveGuard.new()
	var snap := guard.watch(guard_path)
	check(snap.ok and snap.exists and snap.hash != ""
		and snap.size > 0, "guard snapshot has hash/size")
	var verdict := guard.check(guard_path)
	check(verdict.state == "unchanged"
		and verdict.decision == "save" and not verdict.changed,
		"guard unchanged file is safe to save")
	# Same bytes rewritten (touch): still safe.
	write_text(guard_path, "version one\n")
	verdict = guard.check(guard_path)
	check(verdict.decision == "save" and not verdict.changed,
		"guard same-bytes rewrite is not an external change")
	# Same size, different bytes: the hash catches it.
	write_text(guard_path, "version two\n")
	verdict = guard.check(guard_path)
	check(verdict.state == "changed" and verdict.changed
		and verdict.decision == "ask"
		and verdict.reasons.has("hash"),
		"guard same-size external edit asks: "
		+ str(verdict.reasons))
	var choice_ids: Array = []
	for entry in verdict.choices:
		choice_ids.append(entry.id)
	check(choice_ids == ["reload", "overwrite", "save_as",
		"cancel"], "guard choices reload/overwrite/save_as/cancel")
	check(DatumSaveGuard.resolve(verdict, "overwrite").ok,
		"guard resolve accepts an offered choice")
	check(not DatumSaveGuard.resolve(verdict, "merge").ok,
		"guard resolve refuses an invented choice")
	# Our own save re-baselines.
	guard.note_saved(guard_path)
	check(guard.check(guard_path).decision == "save",
		"guard note_saved clears the external-change ask")
	# Deleted under us.
	DirAccess.remove_absolute(guard_path)
	verdict = guard.check(guard_path)
	check(verdict.state == "deleted"
		and verdict.decision == "ask",
		"guard deleted file asks instead of recreating blindly")
	# Created after open (baseline: did not exist).
	var fresh_path := DIR + "/fresh.tres"
	guard.watch(fresh_path)
	check(guard.check(fresh_path).decision == "save",
		"guard new file with nothing on disk saves")
	write_text(fresh_path, "somebody else\n")
	verdict = guard.check(fresh_path)
	check(verdict.state == "created" and verdict.changed,
		"guard file created after open asks")
	# No baseline at all over an existing file: ask.
	verdict = DatumSaveGuard.check_against(fresh_path, {})
	check(verdict.state == "unknown"
		and verdict.decision == "ask",
		"guard without baseline never silently overwrites")

	# --- codegen stale ----------------------------------
	var table := make_weapons()
	var row_path := "res://data/weapons_row.gd"
	var id_path := "res://data/weapons_id.gd"
	DirAccess.make_dir_recursive_absolute("res://data")
	var gen := DatumCodegen.generate_to_file(table, row_path)
	check(gen.ok, "codegen row class written: " + str(gen.error))
	var stale := DatumCodegenStale.check(table, row_path)
	check(stale.ok and stale.generated and not stale.stale
		and stale.kind == "row",
		"stale fresh row class is current: " + stale.message)
	table.add_column("weight", "float")
	stale = DatumCodegenStale.check(table, row_path)
	check(stale.stale and stale.added_columns == ["weight"],
		"stale added column named: " + stale.message)
	var regen := DatumCodegenStale.regenerate(table, row_path)
	check(regen.ok and regen.regenerated,
		"stale regenerate writes through DatumCodegen")
	check(not DatumCodegenStale.check(table, row_path).stale,
		"stale row class current after regenerate")
	regen = DatumCodegenStale.regenerate(table, row_path)
	check(regen.ok and not regen.regenerated,
		"stale regenerate is a no-op when current")
	table.add_row("axe", {"damage": 14, "rarity": "rare"})
	stale = DatumCodegenStale.check(table, row_path)
	check(stale.stale and stale.added_ids == ["axe"],
		"stale added row id named: " + stale.message)
	DatumCodegenStale.regenerate(table, row_path)
	table.remove_row("potion")
	stale = DatumCodegenStale.check(table, row_path)
	check(stale.stale and stale.removed_ids == ["potion"],
		"stale removed row id named: " + stale.message)
	DatumCodegenStale.regenerate(table, row_path)
	# Type change, same column names: schema drift.
	table.change_column_type("damage", "float")
	stale = DatumCodegenStale.check(table, row_path)
	check(stale.stale and stale.reasons.has("schema_changed"),
		"stale column type change caught: " + stale.message)
	DatumCodegenStale.regenerate(table, row_path)
	# Standalone id enum.
	gen = DatumCodegen.generate_row_id_enum_to_file(table, id_path)
	check(gen.ok, "codegen id enum written: " + str(gen.error))
	stale = DatumCodegenStale.check(table, id_path)
	check(stale.generated and stale.kind == "id"
		and not stale.stale, "stale fresh id enum is current")
	table.rename_row("axe", "war_axe")
	stale = DatumCodegenStale.check(table, id_path)
	check(stale.stale and stale.added_ids == ["war_axe"]
		and stale.removed_ids == ["axe"],
		"stale renamed id named both ways: " + stale.message)
	regen = DatumCodegenStale.regenerate(table, id_path)
	check(regen.ok and regen.regenerated
		and not DatumCodegenStale.check(table, id_path).stale,
		"stale id enum regenerated current")
	DatumCodegenStale.regenerate(table, row_path)
	# Missing and hand-written files.
	var missing_path := "res://data/not_there_row.gd"
	stale = DatumCodegenStale.check(table, missing_path)
	check(stale.stale and stale.reasons.has("missing")
		and not stale.exists, "stale missing file reported")
	var hand_path := "res://data/hand_written.gd"
	write_text(hand_path, "extends RefCounted\n# mine\n")
	stale = DatumCodegenStale.check(table, hand_path)
	check(not stale.generated and not stale.ok,
		"stale hand-written file is not generated")
	regen = DatumCodegenStale.regenerate(table, hand_path)
	check(not regen.regenerated
		and FileAccess.get_file_as_string(hand_path) \
			.contains("# mine"),
		"stale regenerate never touches a hand-written file")
	# Folder scan finds this table's generated files.
	var scan := DatumCodegenStale.scan_folder(table,
		"res://data")
	check(scan.results.size() == 2
		and scan.stale_count == 0,
		"stale scan finds row+id files, both current: "
		+ str(scan.results.size()))

	# --- sheet picker -----------------------------------
	var xlsx_path := DIR + "/weapons.xlsx"
	var exported := DatumXlsx.export_table(table, xlsx_path)
	check(exported.ok, "xlsx export for picker: "
		+ str(exported.error))
	var plan := DatumSheetPicker.plan(xlsx_path)
	check(plan.ok and plan.data_sheets == ["Weapons"]
		and not plan.needs_choice
		and plan.default_sheet == "Weapons",
		"picker single sheet, schema sheet hidden: "
		+ str(plan.sheets))
	var imported := DatumSheetPicker.import_sheet(xlsx_path)
	check(imported.ok and imported.sheet == "Weapons"
		and imported.table != null
		and imported.table.has_row("sword"),
		"picker single-sheet import needs no choice")
	var multi_path := DIR + "/multi.xlsx"
	check(add_second_sheet(xlsx_path, multi_path),
		"picker fixture: second sheet added")
	plan = DatumSheetPicker.plan(multi_path)
	check(plan.ok and plan.data_sheets == ["Weapons", "Armor"]
		and plan.needs_choice,
		"picker two data sheets need a choice: "
		+ str(plan.data_sheets))
	imported = DatumSheetPicker.import_sheet(multi_path)
	check(not imported.ok and imported.needs_choice
		and imported.table == null,
		"picker multi-sheet import refuses to guess")
	imported = DatumSheetPicker.import_sheet(multi_path, "armor")
	check(imported.ok and imported.sheet == "Armor"
		and imported.sheet_index == 1
		and imported.table.has_row("sword"),
		"picker import by case-insensitive name")
	imported = DatumSheetPicker.import_sheet(multi_path, 0)
	check(imported.ok and imported.sheet == "Weapons",
		"picker import by data-sheet index")
	check(not DatumSheetPicker.resolve(plan, "Loot").ok,
		"picker unknown sheet name refused by name")
	check(not DatumSheetPicker.resolve(plan, 5).ok,
		"picker out-of-range index refused")
	check(not DatumSheetPicker.plan(DIR + "/nope.xlsx").ok,
		"picker missing workbook refused")
	var dialog := DatumSheetPicker.build_dialog(plan,
		func(_sheet): pass)
	check(dialog != null
		and (dialog.get_child(0) as ItemList).item_count == 2,
		"picker dialog lists both data sheets")
	dialog.free()

	# --- recovery ---------------------------------------
	var source_path := DIR + "/items.tres"
	write_text(source_path, "saved version\n")
	var source_mtime := int(FileAccess.get_modified_time(
		source_path))
	var dirty_table := make_weapons()
	dirty_table.set_cell("sword", "damage", 99)
	var written := DatumRecovery.write_recovery(dirty_table,
		source_path, {"dir": REC_DIR, "dirty": false})
	check(written.ok and not written.written,
		"recovery clean table writes no copy")
	written = DatumRecovery.write_recovery(dirty_table,
		source_path, {"dir": REC_DIR, "dirty": true,
			"now_unix": source_mtime + 120})
	check(written.ok and written.written
		and FileAccess.file_exists(written.path),
		"recovery dirty table copy written")
	var offer := DatumRecovery.check_recovery(source_path,
		{"dir": REC_DIR, "now_unix": source_mtime + 180})
	check(offer.has_recovery and offer.recovery_newer
		and offer.table_name == "Weapons"
		and offer.choices.size() == 3,
		"recovery newer copy offered: " + offer.message)
	var back := DatumRecovery.load_recovery(source_path,
		{"dir": REC_DIR})
	check(back.ok and back.table != null
		and int(back.table.get_cell("sword", "damage")) == 99,
		"recovery load restores the unsaved edit")
	# A copy older than the file is not offered.
	DatumRecovery.write_recovery(dirty_table, source_path,
		{"dir": REC_DIR, "dirty": true,
			"now_unix": source_mtime - 120})
	offer = DatumRecovery.check_recovery(source_path,
		{"dir": REC_DIR})
	check(offer.has_recovery and not offer.recovery_newer,
		"recovery older copy is not offered")
	# Periodic tick: interval gate + dirty gate.
	var recovery := DatumRecovery.new()
	recovery.configure(source_path, 60, REC_DIR)
	var ticked := recovery.tick(dirty_table, true,
		source_mtime + 1000)
	check(ticked.written, "recovery first dirty tick writes")
	ticked = recovery.tick(dirty_table, true,
		source_mtime + 1030)
	check(not ticked.written,
		"recovery tick inside the interval writes nothing")
	ticked = recovery.tick(dirty_table, false,
		source_mtime + 2000)
	check(not ticked.written,
		"recovery clean tick writes nothing")
	ticked = recovery.tick(dirty_table, true,
		source_mtime + 2000)
	check(ticked.written,
		"recovery tick after the interval writes again")
	# Save clears the copy; listing + prune see the rest.
	var cleared := recovery.clear_after_save()
	check(cleared.discarded
		and not DatumRecovery.check_recovery(source_path,
			{"dir": REC_DIR}).has_recovery,
		"recovery clear_after_save removes the copy")
	DatumRecovery.write_recovery(dirty_table, DIR + "/a.tres",
		{"dir": REC_DIR, "dirty": true, "now_unix": 1000})
	DatumRecovery.write_recovery(dirty_table, DIR + "/b.tres",
		{"dir": REC_DIR, "dirty": true,
			"now_unix": source_mtime + 5000})
	var listed := DatumRecovery.list_recoveries(REC_DIR)
	check(listed.entries.size() == 2
		and int(listed.entries[0].saved_unix) \
			> int(listed.entries[1].saved_unix),
		"recovery list is newest first")
	var pruned := DatumRecovery.prune(3600,
		{"dir": REC_DIR, "now_unix": source_mtime + 5000})
	check(pruned.removed == 1 and pruned.kept == 1,
		"recovery prune drops only the old copy")
	# Missing source: any copy is worth offering.
	offer = DatumRecovery.check_recovery(DIR + "/b.tres",
		{"dir": REC_DIR})
	check(offer.has_recovery and offer.recovery_newer,
		"recovery offered when the source file is gone")
	# Corrupt envelope: named, discardable, not a crash.
	var corrupt_path := DatumRecovery.recovery_path_for(
		DIR + "/c.tres", REC_DIR)
	write_text(corrupt_path, "not json at all")
	offer = DatumRecovery.check_recovery(DIR + "/c.tres",
		{"dir": REC_DIR})
	check(offer.has_recovery and not offer.ok
		and offer.error.contains("corrupt"),
		"recovery corrupt copy named: " + offer.error)
	check(DatumRecovery.discard_recovery(DIR + "/c.tres",
		{"dir": REC_DIR}).discarded,
		"recovery corrupt copy can be discarded")

	print("CHECKS=%d FAILS=%d" % [checks, fails])
	quit(1 if fails > 0 else 0)
