extends SceneTree
## Datum translation IO + resource workflow checks:
## Godot Translation CSV (extended + plain) and PO/POT
## round-trips from a name_en/name_ar table, context,
## plural forms (Arabic six), old translations preserved on
## export and import, the existing to_translations system
## untouched, and DatumResourceWorkflow kind checks,
## preview metadata and drag-and-drop helpers.
## Run (import first):
##   godot --headless --path . --import
##   godot --headless --path . -s res://tests/test_translation_io.gd
## Exits non-zero when a check fails.
var fails := 0
var checks := 0

func check(cond: bool, name: String) -> void:
	checks += 1
	print(("PASS " if cond else "FAIL ") + name)
	if not cond:
		fails += 1

func make_table(with_ar: bool = true) -> DatumTable:
	var t := DatumTable.new()
	t.table_name = "Items"
	t.add_column("name_en", "string")
	t.add_column("name_context", "string")
	t.add_column("name_plural1_en", "string")
	t.add_column("desc_en", "string")
	if with_ar:
		t.add_column("name_ar", "string")
		t.add_column("name_plural1_ar", "string")
		t.add_column("desc_ar", "string")
	t.add_row("sword", {"name_en": "Sword",
		"name_context": "weapon",
		"name_plural1_en": "Swords",
		"desc_en": "A sharp blade, \"very\" sharp\nSecond line"})
	t.add_row("potion", {"name_en": "{count} potion",
		"name_plural1_en": "{count} potions",
		"desc_en": "Drink it"})
	t.add_row("apple", {"name_en": "Apple",
		"name_context": "fruit", "desc_en": "Crunchy"})
	if with_ar:
		t.set_cell("sword", "name_ar", "سيف")
		t.set_cell("sword", "name_plural1_ar", "سيوف")
		t.set_cell("sword", "desc_ar", "نصل حاد")
		t.set_cell("potion", "name_ar", "جرعة")
		t.set_cell("potion", "name_plural1_ar", "جرعتان")
	return t

func _init() -> void:
	var table := make_table()

	# --- entries: existing name_en/name_ar layout ----------
	var entries := DatumTranslationIO.entries_from_table(
		table, ["en", "ar"])
	check(entries.ok, "entries ok: " + str(entries.text))
	check(entries.fields == ["desc", "name"],
		"fields desc+name, plural/context not fields: "
		+ str(entries.fields))
	var sword_name: Dictionary = {}
	for e in entries.entries:
		if e.key == "Items.sword.name":
			sword_name = e
	check(not sword_name.is_empty(), "sword name entry exists")
	check(sword_name.context == "weapon", "context read")
	check(sword_name.plural, "plural detected from plural1 columns")
	check(sword_name.source == "Sword"
		and sword_name.source_plural == "Swords",
		"source singular/plural")
	check(sword_name.forms.ar == ["سيف", "سيوف"],
		"arabic forms 0+1: " + str(sword_name.forms.ar))
	check(DatumTranslationIO.nplurals_for("ar") == 6
		and DatumTranslationIO.nplurals_for("ar_EG") == 6
		and DatumTranslationIO.nplurals_for("en") == 2
		and DatumTranslationIO.nplurals_for("ja") == 1,
		"plural form counts ar/en/ja")

	# Existing system still works on the same table.
	var tr := table.to_translations(["en", "ar"])
	check(tr.messages.ar.get("Items.sword.name", "") == "سيف",
		"to_translations key unchanged")
	check(table.localized_cell("sword", "name", "ar") == "سيف",
		"localized_cell unchanged")

	# --- CSV extended round-trip ---------------------------
	var csv := DatumTranslationIO.export_csv(table, ["en", "ar"])
	check(csv.ok, "csv export ok: " + str(csv.summary))
	check(str(csv.text).begins_with("keys,context,form,en,ar\n"),
		"extended csv header")
	var parsed_csv := DatumTranslationIO.parse_csv(str(csv.text))
	check(parsed_csv.ok and parsed_csv.extended,
		"csv parse extended: " + str(parsed_csv.text))
	var fresh := make_table(false)
	fresh.set_cell("sword", "name_en", "Sword")
	var imported := DatumTranslationIO.import_csv(
		fresh, str(csv.text))
	check(imported.ok, "csv import ok: " + str(imported.text))
	check(fresh.get_cell("sword", "name_ar") == "سيف",
		"csv round-trip name_ar")
	check(fresh.get_cell("sword", "name_plural1_ar") == "سيوف",
		"csv round-trip plural1_ar")
	check(fresh.get_cell("sword", "name_context") == "weapon",
		"csv round-trip context")
	check(fresh.get_cell("sword", "desc_en")
		== "A sharp blade, \"very\" sharp\nSecond line",
		"csv round-trip quotes/comma/newline")
	check("name_ar" in imported.created_columns,
		"csv import created name_ar column")

	# --- CSV plain Godot shape -----------------------------
	var godot_csv := DatumTranslationIO.export_csv(
		table, ["en", "ar"], {"godot_csv": true})
	check(str(godot_csv.text).begins_with("keys,en,ar\n"),
		"godot csv header")
	check(str(godot_csv.text).contains("Items.sword.name.plural,"),
		"godot csv plural row key")
	check(int(godot_csv.dropped_contexts) == 2,
		"godot csv counts dropped contexts")
	var godot_parsed := DatumTranslationIO.parse_csv(
		str(godot_csv.text))
	check(godot_parsed.ok and not godot_parsed.extended,
		"godot csv parses as plain")
	var fresh2 := make_table(false)
	var imported2 := DatumTranslationIO.import_csv(
		fresh2, str(godot_csv.text))
	check(fresh2.get_cell("potion", "name_plural1_ar") == "جرعتان",
		"godot csv plural suffix imports to plural1 column")
	check(imported2.ok, "godot csv import ok: " + str(imported2.text))

	# --- CSV preserve old translations ---------------------
	var old_csv := "keys,context,form,en,ar\n" \
		+ "Items.apple.name,fruit,0,Apple,تفاحة\n" \
		+ "Items.ghost.name,,0,Ghost,شبح\n"
	var merged_csv := DatumTranslationIO.export_csv(
		table, ["en", "ar"], {"existing_text": old_csv})
	check(int(merged_csv.filled_from_existing) == 1,
		"csv export fills blank apple from old file")
	check(int(merged_csv.preserved_rows) == 1,
		"csv export preserves ghost row")
	check(str(merged_csv.text).contains("تفاحة")
		and str(merged_csv.text).contains("Items.ghost.name"),
		"merged csv carries preserved text")
	var merged_import := DatumTranslationIO.import_csv(
		table, str(merged_csv.text))
	check(table.get_cell("apple", "name_ar") == "تفاحة",
		"preserved apple translation lands in table")
	check("Items.ghost.name" in merged_import.orphans,
		"ghost key reported orphan, row not resurrected")
	check(not ("ghost" in table.row_ids()), "ghost row absent")

	# --- PO export -----------------------------------------
	var po := DatumTranslationIO.export_po(table, "ar")
	check(po.ok, "po export ok: " + str(po.summary))
	var po_text := str(po.text)
	check(po_text.contains("Language: ar\\n"),
		"po header language")
	check(po_text.contains("nplurals=6"),
		"po header arabic plural forms")
	check(po_text.contains("msgctxt \"weapon\""),
		"po msgctxt")
	check(po_text.contains("msgid \"Items.sword.name\""),
		"po msgid is the stable key")
	check(po_text.contains(
		"msgid_plural \"Items.sword.name.plural\""),
		"po msgid_plural")
	check(po_text.contains("msgstr[5]"),
		"po writes six arabic forms")
	check(po_text.contains("#. Source (en): Sword"),
		"po source text in extracted comment")
	var parsed_po := DatumTranslationIO.parse_po(po_text)
	check(parsed_po.ok and parsed_po.language == "ar",
		"po parse: " + str(parsed_po.text))
	check(int(parsed_po.plural_forms.nplurals) == 6,
		"po parse plural_forms header")
	var fresh3 := make_table(false)
	var po_imported := DatumTranslationIO.import_po(
		fresh3, po_text)
	check(po_imported.ok, "po import ok: " + str(po_imported.text))
	check(fresh3.get_cell("sword", "name_ar") == "سيف"
		and fresh3.get_cell("sword", "name_plural1_ar") == "سيوف"
		and fresh3.get_cell("sword", "name_context") == "weapon",
		"po round-trip name/plural/context")
	check(not fresh3.has_column("name_plural5_ar"),
		"blank arabic forms create no empty columns")

	# --- POT ------------------------------------------------
	var pot := DatumTranslationIO.export_pot(table)
	check(pot.ok, "pot export ok: " + str(pot.summary))
	check(str(pot.text).contains("Language: \\n"),
		"pot has no language")
	check(str(pot.text).contains("nplurals=INTEGER"),
		"pot placeholder plural forms")
	check(str(pot.text).contains("msgid \"Items.apple.name\"")
		and not str(pot.text).contains("تفاحة"),
		"pot carries keys, no translations")
	var pot_import := DatumTranslationIO.import_po(
		make_table(), str(pot.text))
	check(not pot_import.ok
		and str(pot_import.error).contains("no Language"),
		"pot import refused by name")

	# --- PO import: preserve, fuzzy, obsolete, orphan ------
	var incoming := "msgid \"\"\n" \
		+ "msgstr \"Language: ar\\nPlural-Forms: nplurals=6; plural=(n==0 ? 0 : n==1 ? 1 : n==2 ? 2 : n%100>=3 && n%100<=10 ? 3 : n%100>=11 ? 4 : 5);\\n\"\n\n" \
		+ "msgctxt \"weapon\"\n" \
		+ "msgid \"Items.sword.name\"\n" \
		+ "msgid_plural \"Items.sword.name.plural\"\n" \
		+ "msgstr[0] \"سيف\"\nmsgstr[1] \"سيفان\"\n" \
		+ "msgstr[2] \"سيوف قليلة\"\nmsgstr[3] \"سيوف كثيرة\"\n" \
		+ "msgstr[4] \"سيفًا\"\nmsgstr[5] \"سيوف أخرى\"\n\n" \
		+ "msgid \"Items.apple.name\"\nmsgstr \"\"\n\n" \
		+ "#, fuzzy\nmsgid \"Items.potion.name\"\n" \
		+ "msgstr \"جرعة معدلة\"\n\n" \
		+ "msgid \"Items.dragon.name\"\nmsgstr \"تنين\"\n\n" \
		+ "#~ msgid \"Items.ghost.name\"\n#~ msgstr \"شبح\"\n"
	var po_in := DatumTranslationIO.import_po(table, incoming)
	check(table.get_cell("sword", "name_plural1_ar") == "سيفان",
		"po import updates plural form 1")
	check(table.get_cell("sword", "name_plural2_ar") == "سيوف قليلة"
		and table.get_cell("sword", "name_plural5_ar") == "سيوف أخرى",
		"po import creates and fills plural2..5 columns")
	check(table.get_cell("apple", "name_ar") == "تفاحة",
		"blank msgstr does not clear existing translation")
	check(int(po_in.preserved_blank) >= 1,
		"preserved blank counted")
	check(table.get_cell("potion", "name_ar") == "جرعة",
		"fuzzy entry skipped by default")
	check(int(po_in.skipped_fuzzy) == 1
		and int(po_in.ignored_obsolete) == 1,
		"fuzzy/obsolete counted")
	check("Items.dragon.name" in po_in.orphans,
		"unknown key orphan")
	var fuzzy_in := DatumTranslationIO.import_po(table, incoming,
		{"include_fuzzy": true, "overwrite": false})
	check(table.get_cell("potion", "name_ar") == "جرعة",
		"overwrite=false keeps existing over fuzzy text")
	check(int(fuzzy_in.kept_existing) >= 1, "kept existing counted")

	# Multiline + escapes in PO strings.
	var multi := DatumTranslationIO.parse_po(
		"msgid \"Items.sword.desc\"\n"
		+ "msgstr \"سطر أول\\n\"\n\"سطر \\\"ثانٍ\\\"\"\n")
	check(multi.entries.size() == 1
		and str(multi.entries[0].forms[0])
			== "سطر أول\nسطر \"ثانٍ\"",
		"po multiline/escape parse")

	# --- PO preserve old on export -------------------------
	var old_po := "msgid \"\"\nmsgstr \"Language: ar\\n\"\n\n" \
		+ "msgid \"Items.ghost.name\"\nmsgstr \"شبح\"\n\n" \
		+ "msgid \"Items.potion.desc\"\nmsgstr \"اشربها\"\n"
	var merged_po := DatumTranslationIO.export_po(table, "ar",
		{"existing_text": old_po})
	check(int(merged_po.preserved_obsolete) == 1,
		"po export preserves ghost as obsolete")
	check(str(merged_po.text).contains(
		"#~ msgid \"Items.ghost.name\""),
		"obsolete block written")
	check(int(merged_po.filled_from_existing) == 1
		and str(merged_po.text).contains("اشربها"),
		"po export fills blank desc_ar from old file")

	# --- file wrappers -------------------------------------
	var dir := "user://datum_translation_test"
	var wrote := DatumTranslationIO.export_po_file(
		table, dir + "/items_ar.po", "ar")
	check(wrote.ok and FileAccess.file_exists(dir + "/items_ar.po"),
		"po file written: " + str(wrote.summary))
	var fresh4 := make_table(false)
	var read_back := DatumTranslationIO.import_po_file(
		fresh4, dir + "/items_ar.po")
	check(read_back.ok
		and fresh4.get_cell("sword", "name_ar") == "سيف",
		"po file round-trip")
	var wrote_csv := DatumTranslationIO.export_csv_file(
		table, dir + "/items.csv", ["en", "ar"])
	check(wrote_csv.ok
		and FileAccess.file_exists(dir + "/items.csv"),
		"csv file written")

	_resource_checks()
	print("CHECKS %d FAILS %d" % [checks, fails])
	quit(1 if fails > 0 else 0)

func _resource_checks() -> void:
	var dir := "res://test_res"
	DirAccess.make_dir_recursive_absolute(dir)
	var img := Image.create(4, 2, false, Image.FORMAT_RGBA8)
	img.fill(Color.RED)
	var tex := ImageTexture.create_from_image(img)
	ResourceSaver.save(tex, dir + "/tex.tres")
	img.save_png(ProjectSettings.globalize_path(dir + "/pic.png"))
	ResourceSaver.save(Gradient.new(), dir + "/grad.tres")
	var root_node := Node2D.new()
	root_node.name = "Root"
	var child := Node2D.new()
	child.name = "Child"
	root_node.add_child(child)
	child.owner = root_node
	var scene := PackedScene.new()
	scene.pack(root_node)
	ResourceSaver.save(scene, dir + "/scene.tscn")
	var txt := FileAccess.open(dir + "/notes.txt",
		FileAccess.WRITE)
	txt.store_string("hi")
	txt.close()

	var tex_col := {"name": "icon", "type": "texture"}
	var scene_col := {"name": "prefab", "type": "scene"}
	var gallery_col := {"name": "gallery", "type": "array",
		"element_type": "texture"}
	check(DatumResourceWorkflow.expected_kind(tex_col) == "texture"
		and DatumResourceWorkflow.expected_kind(gallery_col)
			== "texture"
		and DatumResourceWorkflow.expected_kind(
			{"name": "hp", "type": "int"}) == "",
		"expected_kind from columns")
	check(DatumResourceWorkflow.check_path(
		dir + "/tex.tres", "texture").ok, "texture path ok")
	var not_tex := DatumResourceWorkflow.check_path(
		dir + "/grad.tres", "texture")
	check(not not_tex.ok
		and str(not_tex.error).contains("not a texture"),
		"gradient tres is not a texture")
	check(DatumResourceWorkflow.check_path(
		dir + "/scene.tscn", "scene").ok, "scene path ok")
	check(not DatumResourceWorkflow.check_path(
		dir + "/tex.tres", "scene").ok, "texture is not a scene")
	check(DatumResourceWorkflow.check_path(
		dir + "/grad.tres", "resource").ok, "resource path ok")
	check(not DatumResourceWorkflow.check_path(
		dir + "/notes.txt", "texture").ok, "txt wrong type")
	check(not DatumResourceWorkflow.check_path(
		dir + "/missing.tres", "texture").ok, "missing refused")
	check(DatumResourceWorkflow.check_path("", "texture").ok,
		"empty path clears cell")
	check(DatumResourceWorkflow.check_path(
		dir + "/pic.png", "texture",
		{"load_check": false}).ok,
		"unimported png passes ext+exists without load check")

	var meta := DatumResourceWorkflow.preview_metadata(
		dir + "/tex.tres", "texture")
	check(meta.ok and meta.texture_size == Vector2i(4, 2)
		and str(meta.summary).contains("4x2"),
		"texture preview metadata: " + str(meta.summary))
	var scene_meta := DatumResourceWorkflow.preview_metadata(
		dir + "/scene.tscn", "scene")
	check(scene_meta.ok
		and scene_meta.scene_root_type == "Node2D"
		and int(scene_meta.scene_node_count) == 2,
		"scene preview metadata: " + str(scene_meta.summary))
	var png_meta := DatumResourceWorkflow.preview_metadata(
		dir + "/pic.png", "texture")
	check(png_meta.texture_size == Vector2i(4, 2),
		"unimported png preview size from pixels")
	var missing_meta := DatumResourceWorkflow.preview_metadata(
		dir + "/missing.tres", "texture")
	check(not missing_meta.ok and not missing_meta.exists
		and str(missing_meta.summary).contains("missing"),
		"missing preview still describes")

	var drag := DatumResourceWorkflow.make_drag_data(
		[dir + "/tex.tres"])
	check(DatumResourceWorkflow.paths_from_drag(drag)
		== [dir + "/tex.tres"], "drag data round-trip")
	check(DatumResourceWorkflow.can_drop(drag, tex_col),
		"can drop texture on texture column")
	check(not DatumResourceWorkflow.can_drop(
		DatumResourceWorkflow.make_drag_data(
			[dir + "/scene.tscn"]), tex_col),
		"cannot drop scene on texture column")
	check(DatumResourceWorkflow.drop_issue(
		{"type": "nodes", "nodes": []}, tex_col) != "",
		"node drag carries no file")
	var single := DatumResourceWorkflow.cell_value_from_drag(
		DatumResourceWorkflow.make_drag_data(
			[dir + "/scene.tscn"]), scene_col)
	check(single.ok and str(single.value) == dir + "/scene.tscn",
		"single drop value")
	var multi_drop := DatumResourceWorkflow.cell_value_from_drag(
		{"type": "files", "files": [dir + "/tex.tres",
			dir + "/grad.tres", dir + "/scene.tscn"]},
		gallery_col)
	check(not multi_drop.ok
		and multi_drop.value == [dir + "/tex.tres"]
		and (multi_drop.rejected as Array).size() == 2,
		"array drop keeps fitting, names rejected")
	check(DatumResourceWorkflow.drag_data_for_value("") == {},
		"empty cell drags nothing")
	var unsaved := DatumResourceWorkflow.check_value(
		Gradient.new(), "resource")
	check(not unsaved.ok
		and str(unsaved.error).contains("no file path"),
		"unsaved resource refused")
	var wrong_instance := DatumResourceWorkflow.check_value(
		load(dir + "/grad.tres"), "texture")
	check(not wrong_instance.ok, "resource instance kind checked")
	root_node.free()
