extends SceneTree
## Composite Studio (Datum): saved definition (base +
## ordered patch layers + inline overrides/tombstones),
## browsable resolve with per-cell provenance, editing in a
## layer (inline and patch-file), tombstone / remove
## override, layer + schema comparison, bake to
## DatumTable/.tres/.datum, and a UI smoke check.
## Run: godot --headless --path . --import
##      godot --headless --path . -s res://tests/test_composite_studio.gd
var fails := 0
var checks := 0

func check(cond: bool, name: String) -> void:
	checks += 1
	print(("PASS " if cond else "FAIL ") + name)
	if not cond: fails += 1

const DIR := "user://composite_studio_test"
const BASE := DIR + "/weapons.tres"
const PATCH := DIR + "/weapons_balance.tres"
const DEF_PATH := DIR + "/weapons_composite.tres"
const BAKED_TRES := DIR + "/weapons_baked.tres"
const BAKED_BIN := DIR + "/weapons_baked.datum"


func _make_base() -> DatumTable:
	var t := DatumTable.new()
	t.table_name = "Weapons"
	t.add_column("name", "string")
	t.add_column("damage", "int")
	t.add_column("weight", "float")
	t.add_column("rarity", "enum", false, ["common", "rare"])
	t.add_row("sword", {"name": "Sword", "damage": 10,
		"weight": 1.5, "rarity": "common"})
	t.add_row("axe", {"name": "Axe", "damage": 18,
		"weight": 2.0, "rarity": "rare"})
	t.add_row("bow", {"name": "Bow", "damage": 7,
		"weight": 0.8, "rarity": "common"})
	t.add_row("old_wand", {"name": "Old Wand", "damage": 3,
		"weight": 0.5, "rarity": "rare"})
	return t


func _make_patch() -> DatumTable:
	var t := DatumTable.new()
	t.table_name = "Weapons Balance"
	t.add_column("name", "string")
	t.add_column("damage", "int")
	t.add_column("weight", "float")
	t.add_column("rarity", "enum", false, ["common", "rare"])
	t.add_column("enchant", "string")
	# The overlay adds a column; base rows read its default.
	(t.columns[4] as Dictionary)["default"] = "none"
	# Sparse override: sword damage only.
	t.add_row("sword", {"damage": 14})
	for col in ["name", "weight", "rarity", "enchant"]:
		t.clear_cell("sword", col)
	# A row only the patch has.
	t.add_row("dlc_axe", {"name": "DLC Axe", "damage": 22,
		"weight": 2.4, "rarity": "rare", "enchant": "fire"})
	return t


func _init() -> void:
	var base := _make_base()
	var patch := _make_patch()
	check(base.save_table_file(BASE) == "", "save base")
	check(patch.save_table_file(PATCH) == "", "save patch")

	# --- definition: base + patch file + inline layer ---
	var def := DatumCompositeDefinition.new()
	def.composite_name = "Weapons Composite"
	def.base_path = BASE
	check(def.add_patch_layer(PATCH, "Balance") == 1,
		"patch layer index 1")
	var hotfix := def.add_inline_layer("Hotfix")
	check(hotfix == 2, "inline layer index 2")
	var studio := DatumCompositeStudio.new(def)
	check(studio.set_override(hotfix, "axe", "damage", 20).ok,
		"inline override axe damage")
	check(studio.set_override(hotfix, "bow", "name",
		"Longbow").ok, "inline override bow name")
	check(studio.tombstone_row(hotfix, "old_wand").ok,
		"tombstone old_wand")
	check(studio.tombstone_cell(hotfix, "sword", "weight").ok,
		"cell tombstone sword weight")
	check(def.validate_definition().is_empty(),
		"definition clean: " + str(def.validate_definition()))

	# --- resolve + provenance ---
	var view := studio.resolve()
	check(bool(view.ok), "resolve ok: " + str(view.error))
	check(view.row_ids == ["sword", "axe", "bow", "dlc_axe"],
		"row order, tombstoned excluded: " + str(view.row_ids))
	check(view.tombstoned.size() == 1
		and str(view.tombstoned[0].id) == "old_wand"
		and int(view.tombstoned[0].layer_index) == 2,
		"tombstoned list names layer")
	check(studio.cell("sword", "damage") == 14
		and str(studio.cell_source("sword", "damage").kind)
			== "patch"
		and int(studio.cell_source("sword", "damage")
			.layer_index) == 1,
		"sword damage from patch layer")
	check(studio.cell("sword", "name") == "Sword"
		and str(studio.cell_source("sword", "name").kind)
			== "base",
		"sparse patch leaves base name standing")
	check(studio.cell("sword", "enchant") == "none"
		and str(studio.cell_source("sword", "enchant").kind)
			== "default"
		and int(studio.cell_source("sword", "enchant")
			.layer_index) == 1,
		"overlay column default on base row")
	check(studio.cell("sword", "weight") == 0.0
		and str(studio.cell_source("sword", "weight").kind)
			== "tombstone",
		"cell tombstone masks base weight to default")
	check(studio.cell("axe", "damage") == 20
		and str(studio.cell_source("axe", "damage").kind)
			== "inline",
		"axe damage from inline override")
	check(studio.cell("bow", "name") == "Longbow"
		and studio.cell("bow", "damage") == 7,
		"bow renamed inline, damage from base")
	check(studio.cell("dlc_axe", "enchant") == "fire"
		and studio.cell("dlc_axe", "damage") == 22,
		"patch-only row resolves")
	check(not studio.has_row("old_wand")
		and studio.is_tombstoned("old_wand"),
		"tombstoned row hidden")
	check(studio.column_names() == ["name", "damage",
		"weight", "rarity", "enchant"],
		"union schema columns: " + str(studio.column_names()))
	check(studio.validate().is_empty(),
		"studio validate clean: " + str(studio.validate()))

	# Plain-stack agreement: studio up to the patch layer
	# must read exactly like DatumTable.composite_row.
	var plain := DatumTable.composite_row(
		studio.source_tables(), "sword")
	var upto := studio.resolve(1)
	var studio_sword: Dictionary = {}
	for row in upto.rows:
		if str(row.id) == "sword":
			studio_sword = (row.values as Dictionary).duplicate()
			studio_sword["id"] = row.id
	check(plain == studio_sword,
		"studio matches composite_row on plain stack: "
		+ str(plain) + " vs " + str(studio_sword))

	# --- definition save / load round-trip ---
	check(def.save_to(DEF_PATH) == "", "save definition")
	var loaded := DatumCompositeDefinition.load_from(DEF_PATH)
	check(bool(loaded.ok), "load definition: "
		+ str(loaded.error))
	var studio2 := DatumCompositeStudio.new(loaded.definition)
	check(studio2.cell("axe", "damage") == 20
		and studio2.is_tombstoned("old_wand")
		and studio2.cell("sword", "weight") == 0.0,
		"loaded definition resolves the same")

	# --- editing: override add/remove, case-insensitive ---
	check(studio.set_override(hotfix, "bow", "damage", 9).ok
		and studio.cell("bow", "damage") == 9,
		"set override bow damage")
	var removed := studio.remove_override(hotfix, "bow",
		"damage")
	check(bool(removed.removed)
		and str(removed.removed_from) == "inline"
		and studio.cell("bow", "damage") == 7,
		"remove inline override restores base")
	check(studio.set_override(hotfix, "SWORD", "DAMAGE",
		"15").ok and studio.cell("sword", "damage") == 15,
		"override keys case-insensitive, value coerced")
	studio.remove_override(hotfix, "sword", "damage")
	check(studio.cell("sword", "damage") == 14,
		"patch value stands again after inline removal")
	check(not studio.set_override(hotfix, "bow", "damage",
		"not a number").ok,
		"uncoercible override refused")

	# --- editing inside the patch table file ---
	var edited := studio.edit_patch_table_cell(1, "axe",
		"damage", 19)
	check(bool(edited.ok) and bool(edited.created_row)
		and bool(edited.saved),
		"sparse patch row created + saved: " + str(edited))
	check(studio.cell("axe", "damage") == 20,
		"inline override still wins over patch edit")
	studio.remove_override(hotfix, "axe", "damage")
	check(studio.cell("axe", "damage") == 19
		and str(studio.cell_source("axe", "damage").kind)
			== "patch",
		"patch-file edit shows once inline override removed")
	var patch_on_disk := Datum.reload_table(PATCH)
	check(patch_on_disk != null
		and patch_on_disk.get_cell("axe", "damage") == 19
		and not patch_on_disk.has_stored_cell("axe", "name"),
		"patch file on disk is sparse")
	var removed_patch := studio.remove_override(1, "axe",
		"damage")
	check(bool(removed_patch.removed)
		and str(removed_patch.removed_from) == "patch_table"
		and studio.cell("axe", "damage") == 18,
		"remove patch override restores base damage")
	studio.set_override(hotfix, "axe", "damage", 20)

	# --- tombstone off/on, disabled layer ---
	check(bool(studio.untombstone_row(hotfix, "old_wand")
		.removed) and studio.has_row("old_wand"),
		"untombstone restores row")
	studio.tombstone_row(hotfix, "old_wand")
	studio.set_layer_enabled(hotfix, false)
	check(studio.has_row("old_wand")
		and studio.cell("axe", "damage") == 18,
		"disabled layer skipped entirely")
	studio.set_layer_enabled(hotfix, true)
	check(not studio.has_row("old_wand")
		and studio.cell("axe", "damage") == 20,
		"re-enabled layer applies again")

	# --- compare layers / schema diff ---
	var delta1 := studio.layer_delta(1)
	check(bool(delta1.ok)
		and (delta1.diff.added_rows as Array) == ["dlc_axe"]
		and int(delta1.diff.summary.changed_cells) >= 1,
		"layer 1 delta adds dlc_axe, changes sword: "
		+ str(delta1.diff.summary))
	var schema1 := studio.schema_diff(0, 1)
	check(bool(schema1.ok)
		and (schema1.added_columns as Array).size() == 1
		and str(schema1.added_columns[0].name) == "enchant",
		"schema diff: patch adds enchant")
	var delta2 := studio.layer_delta(2)
	check(bool(delta2.ok)
		and (delta2.diff.removed_rows as Array) == ["old_wand"],
		"layer 2 delta tombstones old_wand: "
		+ str(delta2.diff.removed_rows))

	# --- bake ---
	var baked := studio.bake()
	check(bool(baked.ok), "bake ok: " + str(baked.error))
	var baked_table: DatumTable = baked.table
	check(baked_table.row_ids() == ["sword", "axe", "bow",
		"dlc_axe"] and baked_table.get_cell("sword",
		"damage") == 14
		and baked_table.get_cell("axe", "damage") == 20
		and baked_table.column_names() == studio.column_names(),
		"baked table carries composite result + union schema")
	check(baked_table.validate().is_empty(),
		"baked table validates clean: "
		+ str(baked_table.validate()))
	check(int(baked.report.row_count) == 4
		and (baked.report.dropped_unknown_cells as Array)
			.is_empty(),
		"bake report counts")
	check(studio.bake_to_file(BAKED_TRES).ok,
		"bake to .tres")
	var baked_loaded := Datum.reload_table(BAKED_TRES)
	check(baked_loaded != null
		and baked_loaded.get_cell("bow", "name") == "Longbow",
		"baked .tres loads with composite values")
	check(studio.bake_to_file(BAKED_BIN).ok, "bake to .datum")
	var bin := DatumTable.load_binary(BAKED_BIN)
	check(bool(bin.ok)
		and (bin.table as DatumTable).get_cell("axe",
			"damage") == 20,
		"baked .datum loads with composite values")
	check(not studio.bake_to_file(BASE).ok
		and not studio.bake_to_file(PATCH).ok,
		"bake refuses to overwrite its sources")

	# --- unknown override column: rides along, bake drops ---
	var def_unknown := def.duplicate_definition()
	var studio_unknown := DatumCompositeStudio.new(def_unknown)
	studio_unknown.set_override(hotfix, "bow", "glow", "bright")
	check(studio_unknown.cell("bow", "glow") == "bright"
		and (studio_unknown.resolve().unknown_columns as Array)
			== ["glow"],
		"unknown override column rides along in resolve")
	check(str(studio_unknown.validate()).contains("glow"),
		"validate names unknown override column")
	var baked_unknown := studio_unknown.bake()
	check(bool(baked_unknown.ok)
		and (baked_unknown.report.dropped_unknown_cells
			as Array).size() == 1
		and not (baked_unknown.table as DatumTable)
			.has_column("glow"),
		"bake drops unknown cells and reports them")

	# --- schema type conflict is named, not reconciled ---
	var conflict_patch := DatumTable.new()
	conflict_patch.add_column("damage", "string")
	conflict_patch.add_row("sword", {"damage": "lots"})
	var conflict_path := DIR + "/conflict.tres"
	conflict_patch.save_table_file(conflict_path)
	var studio_conflict := DatumCompositeStudio.from_paths(
		BASE, [conflict_path])
	check(str(studio_conflict.validate()).contains(
		"does not reconcile"),
		"validate names column type conflict: "
		+ str(studio_conflict.validate()))

	# --- missing source fails the whole stack ---
	var studio_missing := DatumCompositeStudio.from_paths(
		BASE, [DIR + "/no_such_patch.tres"])
	var missing_view := studio_missing.resolve()
	check(not bool(missing_view.ok)
		and str(missing_view.error).contains("no_such_patch"),
		"missing patch fails resolve, named: "
		+ str(missing_view.error))
	check(studio_missing.source_tables().is_empty(),
		"source_tables empty on broken stack")

	# --- resurrection: later layer re-adds a tombstoned row ---
	var def_re := DatumCompositeDefinition.new()
	def_re.base_path = BASE
	var kill := def_re.add_inline_layer("Kill")
	def_re.add_tombstone(kill, "bow")
	var revive := def_re.add_inline_layer("Revive")
	var studio_re := DatumCompositeStudio.new(def_re)
	studio_re.set_override(revive, "bow", "damage", 11)
	check(studio_re.has_row("bow")
		and studio_re.cell("bow", "damage") == 11
		and studio_re.cell("bow", "name") == "",
		"resurrected row starts fresh (base cells stay dead)")

	# --- editor panel smoke ---
	var panel := DatumCompositeStudioEditor.new()
	get_root().add_child(panel)
	panel.set_definition(def)
	check(panel.grid_row_count() == 4,
		"editor grid shows composite rows: "
		+ str(panel.grid_row_count()))
	panel.queue_free()

	print("checks=%d fails=%d" % [checks, fails])
	quit(1 if fails > 0 else 0)
