extends SceneTree
## .datum columnar+ZSTD round-trip and resource
## drag/drop judgement. Headless:
##   godot --headless --path . -s res://tests/test_binary_drop.gd

var fails := 0

func check(cond: bool, name: String) -> void:
	print(("PASS " if cond else "FAIL ") + name)
	if not cond:
		fails += 1

func _init() -> void:
	var lines := PackedStringArray()
	lines.append("id,name,damage,rarity,price,alive")
	for i in 2000:
		lines.append("item_%d,Item %d,%d,%s,%.2f,%s" % [
			i, i, i % 200,
			["common", "rare", "epic"][i % 3],
			i * 0.5, "true" if i % 2 else "false"])
	var made: Dictionary = DatumTable.from_csv(
		"\n".join(lines), "Perf")
	var t: DatumTable = made.get("table")
	check(t != null and t.rows.size() == 2000, "csv table")
	var bin: Dictionary = t.to_binary()
	check(bool(bin.ok), "to_binary ok: " + str(bin.error))
	check(int(bin.version) == 1, "binary version 1")
	var back: Dictionary = DatumTable.from_binary(bin.bytes)
	check(bool(back.ok), "from_binary ok: " + str(back.error))
	var t2: DatumTable = back.get("table")
	check(t2 != null and t2.rows.size() == 2000, "rows back")
	if t2 != null:
		var r: Dictionary = t2.get_row("item_1999")
		check(int(r.get("damage", -1)) == 1999 % 200,
			"int cell exact")
		check(absf(float(r.get("price", -1.0))
			- 1999 * 0.5) < 0.001, "float cell exact")
		check(str(r.get("rarity", "")) == "rare",
			"string cell exact")
	# Missing cell stays missing, extra keys survive.
	var t3 := DatumTable.new()
	t3.table_name = "Sparse"
	t3.columns = [{"name": "a", "type": "int"},
		{"name": "b", "type": "string"}]
	t3.rows = [{"id": "x", "values": {"a": 1}},
		{"id": "y", "values": {"a": 2, "b": "hi",
			"ghost": 7}, "note": "keep"}]
	var b3: Dictionary = t3.to_binary()
	var back3: Dictionary = DatumTable.from_binary(b3.bytes)
	var t4: DatumTable = back3.get("table")
	check(t4 != null, "sparse table back")
	if t4 != null:
		check(not (t4.rows[0].values as Dictionary).has("b"),
			"missing cell stays missing")
		check(int(t4.rows[1].values.get("ghost", 0)) == 7,
			"extra values key survives")
		check(str(t4.rows[1].get("note", "")) == "keep",
			"extra row key survives")
	# Corrupt file refuses by name.
	var bad: PackedByteArray = (bin.bytes as PackedByteArray).duplicate()
	bad[bad.size() - 1] = bad[bad.size() - 1] ^ 0xFF
	var refused: Dictionary = DatumTable.from_binary(bad)
	check(not bool(refused.ok) and refused.table == null,
		"corrupt file refused")
	# Drag/drop judgement the editor wiring uses.
	var col := {"name": "icon", "type": "texture"}
	check(not DatumResourceWorkflow.can_drop(
		{"type": "files", "files": ["res://x.txt"]}, col),
		"drop refuses wrong type")
	var arr_col := {"name": "icons", "type": "array",
		"element_type": "texture"}
	check(DatumResourceWorkflow.expected_kind(arr_col)
		== "texture", "array resource kind")
	print("BINARY_DROP DONE fails=", fails)
	quit(1 if fails else 0)
