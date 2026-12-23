extends SceneTree
var fails := 0
func check(c: bool, n: String) -> void:
	print(("PASS " if c else "FAIL ") + n)
	if not c: fails += 1
func _init() -> void:
	_run.call_deferred()
func _run() -> void:
	DirAccess.make_dir_recursive_absolute("res://data")
	var t := DatumTable.new()
	t.table_name = "Weapons"
	t.add_column("name", "string", true)
	t.add_column("damage", "int")
	t.add_row("sword", {"name": "Sword", "damage": 10})
	t.add_row("axe", {"name": "Axe", "damage": 14})
	check(ResourceSaver.save(t, "res://data/weapons.tres") == OK, "fixture saved")
	var patch := DatumTable.new()
	patch.table_name = "WeaponsPatch"
	patch.add_column("name", "string", true)
	patch.add_column("damage", "int")
	patch.add_row("sword", {"name": "Sword+", "damage": 12})
	ResourceSaver.save(patch, "res://data/weapons_patch.tres")
	var ed = load("res://addons/datum/datum_editor.gd").new()
	root.add_child(ed)
	await process_frame
	await process_frame
	ed.open_table("res://data/weapons.tres")
	await process_frame
	check(ed.path == "res://data/weapons.tres", "open_table path")
	check(ed.analyze_menu.get_popup().get_item_index(94) >= 0, "analyze composite item")
	check(ed.analyze_menu.get_popup().get_item_index(98) >= 0, "analyze codegen item")
	check(ed.export_menu.get_popup().get_item_index(94) >= 0, "export translation item")
	ed.open_composite_studio()
	await process_frame
	check(ed._tools11["composite_dialog"].visible, "composite dialog visible")
	check(ed._tools11["composite_panel"].grid_row_count() == 2, "composite grid rows")
	ed._tools11["composite_dialog"].hide()
	ed.open_audit_center()
	await process_frame
	check(ed._tools11["audit_dialog"].visible, "audit dialog visible")
	ed._tools11["audit_dialog"].hide()
	ed.open_goto_dialog()
	await process_frame
	check(ed._tools11["goto_list"].item_count > 0, "goto entries")
	ed._tools11["goto_dialog"].hide()
	ed.open_build_dialog()
	await process_frame
	check(ed._tools11["build_dialog"].visible, "build dialog visible")
	ed._tools11["build_dialog"].hide()
	ed.open_codegen_check()
	await process_frame
	check(ed._tools11["codegen_dialog"].visible, "codegen dialog visible")
	ed._tools11["codegen_dialog"].hide()
	ed.open_translation_io_dialog()
	await process_frame
	check(ed._tools11["translation_dialog"].visible, "translation dialog visible")
	ed._tools11["translation_dialog"].hide()
	# jump within table
	var Tools = load("res://addons/datum/datum_editor_tools.gd")
	Tools.jump_to(ed, "res://data/weapons.tres", "axe", "damage")
	await process_frame
	check(ed._focused_rid == "axe", "jump row focused: " + str(ed._focused_rid))
	# save guard: external change blocks save
	var f := FileAccess.open("res://data/weapons.tres", FileAccess.READ)
	var bytes := f.get_buffer(f.get_length()); f.close()
	var f2 := FileAccess.open("res://data/weapons.tres", FileAccess.WRITE)
	f2.store_buffer(bytes); f2.store_string("\n# external\n"); f2.close()
	check(ed.save_table() == false, "guard blocks save on external change")
	await process_frame
	# clean save path: re-open (re-baseline) then save works
	ed.open_table("res://data/weapons.tres")
	await process_frame
	check(ed.save_table() == true, "save works after reopen")
	print("WIRING DONE fails=", fails)
	quit(1 if fails else 0)
