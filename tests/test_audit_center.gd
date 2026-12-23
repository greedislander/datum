extends SceneTree
## Project Data Audit Center checks (DatumAuditCenter +
## DatumEditorAuditCenter panel).
## Run in a throwaway Godot 4.8 project holding
## addons/datum and this file under tests/:
##   godot --headless --path . --import
##   godot --headless --path . -s res://tests/test_audit_center.gd
## Exits non-zero when a check fails.
var fails := 0
var checks := 0

func check(cond: bool, name: String) -> void:
	checks += 1
	print(("PASS " if cond else "FAIL ") + name)
	if not cond:
		fails += 1

const DIR := "user://audit_center_test"
const ITEMS := DIR + "/items.tres"
const ENEMIES := DIR + "/enemies.tres"

func _clean_dir() -> void:
	var dir := DirAccess.open(DIR)
	if dir != null:
		dir.list_dir_begin()
		var entry := dir.get_next()
		while entry != "":
			if entry != "." and entry != "..":
				DirAccess.remove_absolute(DIR + "/" + entry)
			entry = dir.get_next()
		dir.list_dir_end()
	DirAccess.make_dir_recursive_absolute(DIR)

func _make_fixtures() -> void:
	_clean_dir()
	var items := DatumTable.new()
	items.table_name = "Items"
	items.add_column("name", "string", true)
	items.add_column("icon", "texture")
	items.add_row("sword", {"name": "Sword",
		"icon": "res://audit_missing_icon.png"})
	items.add_row("shield", {"name": "Shield", "icon": ""})
	items.add_row("potion", {"name": "Potion", "icon": ""})
	check(ResourceSaver.save(items, ITEMS) == OK,
		"fixture items saved")

	var enemies := DatumTable.new()
	enemies.table_name = "Enemies"
	enemies.add_column("hp", "int")
	enemies.add_column("drop", "ref", false, [],
		"string", ITEMS)
	enemies.add_column("drops", "array(ref)", false, [],
		"ref", ITEMS)
	enemies.add_column("loot", "struct(item:ref)")
	var fields: Array = enemies.columns[3]["fields"]
	fields[0]["ref_table"] = ITEMS
	# Schema problem: min above max.
	enemies.add_column("level", "int")
	enemies.columns[4]["min"] = 5
	enemies.columns[4]["max"] = 1
	enemies.add_row("goblin", {"hp": 10, "drop": "sword",
		"drops": ["shield"], "loot": {"item": "sword"},
		"level": 3})
	enemies.add_row("orc", {"hp": 30, "drop": "mithril",
		"drops": [], "loot": {"item": ""}, "level": 3})
	check(ResourceSaver.save(enemies, ENEMIES) == OK,
		"fixture enemies saved")
	Datum.clear_cache()
	DatumTable.clear_ref_table_cache()

func _init() -> void:
	_make_fixtures()

	# --- Unified folder report over validate_folder ---
	var report := DatumAuditCenter.audit_folder(DIR)
	check(int(report.summary.table_count) == 2,
		"audit sees both tables: " + str(report.summary))
	check(not bool(report.ok),
		"audit with problems is not ok")
	check(int(report.summary.broken_ref_count) >= 1,
		"broken ref counted: " + str(report.summary))
	check(int(report.summary.missing_resource_count) >= 1,
		"missing resource counted")
	check(int(report.summary.schema_issue_count) >= 1,
		"schema issue counted")
	check(int(report.summary.dependency_edge_count) >= 3,
		"graph edges for drop/drops/loot.item: "
		+ str(report.graph.edges))
	check(str(report.text).contains("Project data audit"),
		"report text present")
	check(int(report.validate_folder.table_count) == 2,
		"validate_folder result folded in")

	# Every issue navigates: table always, row/column
	# where the problem is tied to one.
	var navigable := true
	var broken: Dictionary = {}
	var missing_res: Dictionary = {}
	var schema_issue: Dictionary = {}
	for issue in report.issues:
		if str(issue.table) == "" \
				or not issue.has("navigation") \
				or str(issue.navigation.table) == "":
			navigable = false
		if str(issue.category) == "broken_ref" \
				and broken.is_empty():
			broken = issue
		if str(issue.category) == "missing_resource" \
				and missing_res.is_empty():
			missing_res = issue
		if str(issue.category) == "schema" \
				and schema_issue.is_empty():
			schema_issue = issue
	check(navigable, "every issue carries navigation")
	check(str(broken.row) == "orc"
		and str(broken.column) == "drop"
		and str(broken.table).ends_with("enemies.tres"),
		"broken ref navigates to orc/drop: " + str(broken))
	check(str(missing_res.row) == "sword"
		and str(missing_res.column) == "icon"
		and str(missing_res.target).contains(
			"audit_missing_icon"),
		"missing resource navigates to sword/icon: "
		+ str(missing_res))
	check(str(schema_issue.column) == "level",
		"schema issue names its column: "
		+ str(schema_issue))
	check(DatumAuditCenter.issues_in_category(
		report, "broken_ref").size()
		== int(report.summary.broken_ref_count),
		"category filter matches summary")

	# --- Dependencies before delete / structure change ---
	var deps := DatumAuditCenter.table_dependencies(
		report, ITEMS)
	check(bool(deps.ok) and not bool(deps.safe_to_delete),
		"items not safe to delete: " + str(deps.text))
	check(deps.depended_by.size() >= 3,
		"depended_by lists drop/drops/loot.item")
	check(deps.direct_dependents.size() == 1,
		"one direct dependent table")
	var by_name := DatumAuditCenter.table_dependencies(
		report, "Items")
	check(bool(by_name.ok)
		and str(by_name.table.id) == str(deps.table.id),
		"dependencies resolve by unique table name")
	var enemy_deps := DatumAuditCenter.table_dependencies(
		report, ENEMIES)
	check(enemy_deps.direct_dependencies.size() == 1
		and enemy_deps.transitive_dependencies.size() == 1,
		"enemies depends on items (direct + transitive)")
	check(not bool(DatumAuditCenter.table_dependencies(
		report, "res://nope.tres").ok),
		"unknown table refused by name")
	var impact := DatumAuditCenter.column_impact(
		report, ENEMIES, "drop")
	check(bool(impact.ok)
		and int(impact.reference_count) >= 2
		and not impact.warnings.is_empty(),
		"column impact counts drop references: "
		+ str(impact.text))

	# --- Row-delete warning ---
	var sword := DatumAuditCenter.row_delete_warning(
		report, ITEMS, "sword")
	check(bool(sword.ok) and bool(sword.exists)
		and not bool(sword.safe_to_delete)
		and int(sword.usage_count) >= 2,
		"sword used by drop + loot.item: "
		+ str(sword.text))
	var shield := DatumAuditCenter.row_delete_warning(
		report, ITEMS, "SHIELD")
	check(not bool(shield.safe_to_delete)
		and int(shield.usage_count) >= 1,
		"shield used via array(ref), case-insensitive")
	var potion := DatumAuditCenter.row_delete_warning(
		report, ITEMS, "potion")
	check(bool(potion.safe_to_delete)
		and int(potion.usage_count) == 0,
		"potion unused, safe to delete")
	var ghost := DatumAuditCenter.row_delete_warning(
		report, ITEMS, "mithril")
	check(not bool(ghost.ok) and not bool(ghost.exists)
		and int(ghost.usage_count) >= 1,
		"dangling id reports its usages, exists=false")

	# --- In-memory audit (unsaved tables) ---
	var loose := DatumTable.new()
	loose.table_name = "Loose"
	loose.add_column("icon", "texture")
	loose.add_row("a", {"icon": "res://gone.png"})
	var mem := DatumAuditCenter.audit_tables([loose])
	check(int(mem.summary.missing_resource_count) == 1
		and str(mem.issues[0].table) == "Loose"
		and str(mem.issues[0].row) == "a",
		"audit_tables judges unsaved table: "
		+ str(mem.issues))
	check(not bool(DatumAuditCenter.audit_folder(
		DIR + "/does_not_exist").ok),
		"missing folder is not a vacuous pass")
	check(not bool(DatumAuditCenter.audit_folder(
		DIR, {"recursiv": false}).ok),
		"unknown option refused by name")

	# --- Dependency cycle warns, self-ref row delete ---
	DirAccess.make_dir_recursive_absolute(DIR + "_extra")
	var a_path := DIR + "_extra/cycle_a.tres"
	var b_path := DIR + "_extra/cycle_b.tres"
	var cycle_a := DatumTable.new()
	cycle_a.table_name = "CycleA"
	cycle_a.add_column("other", "ref", false, [],
		"string", b_path)
	cycle_a.add_row("a1", {"other": "b1"})
	var cycle_b := DatumTable.new()
	cycle_b.table_name = "CycleB"
	cycle_b.add_column("other", "ref", false, [],
		"string", a_path)
	cycle_b.add_row("b1", {"other": "a1"})
	ResourceSaver.save(cycle_a, a_path)
	ResourceSaver.save(cycle_b, b_path)
	Datum.clear_cache()
	DatumTable.clear_ref_table_cache()
	var cycle := DatumAuditCenter.audit_tables(
		[cycle_a, cycle_b])
	check(int(cycle.summary.cycle_count) == 1
		and int(cycle.summary.warning_count) >= 1
		and bool(cycle.ok),
		"cycle is a warning, audit still ok: "
		+ str(cycle.issues))
	var cats_path := DIR + "_extra/categories.tres"
	var cats := DatumTable.new()
	cats.table_name = "Categories"
	cats.add_column("parent", "ref", false, [],
		"string", cats_path)
	cats.add_row("root", {"parent": ""})
	cats.add_row("child", {"parent": "root"})
	cats.add_row("loop", {"parent": "loop"})
	ResourceSaver.save(cats, cats_path)
	Datum.clear_cache()
	DatumTable.clear_ref_table_cache()
	var cats_report := DatumAuditCenter.audit_tables([cats])
	check(bool(DatumAuditCenter.row_delete_warning(
		cats_report, cats_path, "loop").safe_to_delete),
		"row referencing only itself is safe to delete")
	check(not bool(DatumAuditCenter.row_delete_warning(
		cats_report, cats_path, "root").safe_to_delete),
		"root used by child is not safe to delete")

	# --- Editor panel: clickable issue list ---
	var panel := DatumEditorAuditCenter.new()
	root.add_child(panel)
	panel.set_report(report)
	check(panel.issue_count() == report.issues.size(),
		"panel lists every issue")
	var navigated: Array = []
	panel.navigation_requested.connect(
		func(issue): navigated.append(issue))
	check(panel.select_issue(0) and navigated.size() == 1
		and str(navigated[0].table) != "",
		"clicking an issue requests navigation")
	check(panel.set_filter("broken_ref")
		and panel.issue_count()
			== int(report.summary.broken_ref_count),
		"panel filter narrows to broken refs")
	check(not panel.set_filter("nonsense"),
		"panel refuses unknown filter")
	panel.set_filter("")
	var rescanned := panel.scan_folder(DIR)
	check(panel.issue_count() == rescanned.issues.size()
		and panel.get_report() == rescanned,
		"panel scan_folder rescans and shows the report")
	panel.queue_free()

	# --- Re-scan + diff after a fix ---
	var enemies := Datum.table(ENEMIES)
	check(enemies != null, "enemies reloads for the fix")
	for r in enemies.rows:
		if str(r.id) == "orc":
			r.values["drop"] = "potion"
	check(ResourceSaver.save(enemies, ENEMIES) == OK,
		"fix saved")
	Datum.clear_cache()
	DatumTable.clear_ref_table_cache()
	var again := DatumAuditCenter.rescan_folder(DIR, report)
	check(int(again.diff.resolved_count) >= 1
		and int(again.diff.added_count) == 0,
		"diff: broken ref resolved, nothing added: "
		+ str(again.diff.text))
	check(int(again.report.summary.broken_ref_count) == 0,
		"rescan shows no broken refs")
	var self_diff := DatumAuditCenter.diff_reports(
		again.report, again.report)
	check(int(self_diff.added_count) == 0
		and int(self_diff.resolved_count) == 0
		and int(self_diff.unchanged_count)
			== again.report.issues.size(),
		"diff of a report with itself is all unchanged")

	print("CHECKS=%d FAILS=%d" % [checks, fails])
	quit(1 if fails > 0 else 0)
