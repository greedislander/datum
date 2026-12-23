extends SceneTree
## Datum performance measurements: search, filter,
## load and export at 1k / 10k / 50k rows.
## Run headless in a project holding addons/datum:
##   godot --headless --path . --import
##   godot --headless --path . -s res://tests/test_performance.gd
## Prints one PERF line per measurement (best of 3 runs;
## heavy 50k steps run once),
## milliseconds). Exits non-zero only if a step fails;
## the numbers are for docs/performance.md, not a gate.

var fails := 0

func _ms(start: int) -> float:
	return (Time.get_ticks_usec() - start) / 1000.0

func _best(fn: Callable, runs: int = 3) -> float:
	var best := 1e18
	for i in runs:
		var start := Time.get_ticks_usec()
		fn.call()
		best = minf(best, _ms(start))
	return best

func _csv_text(n: int) -> String:
	var lines := PackedStringArray()
	lines.append("id,name,damage,rarity,price")
	var rarities := ["common", "rare", "epic", "legendary"]
	for i in n:
		lines.append("item_%d,Item %d,%d,%s,%.2f" % [
			i, i, i % 200, rarities[i % 4], i * 0.5])
	return "\n".join(lines)

func _init() -> void:
	DirAccess.make_dir_recursive_absolute("user://perf11")
	for n in [1000, 10000, 50000]:
		var text := _csv_text(n)
		var holder := {}
		var heavy := 1 if n >= 50000 else 3
		var import_ms := _best(func() -> void:
			holder["imported"] = DatumTable.from_csv(
				text, "Perf"), heavy)
		var imported: Dictionary = holder["imported"]
		var table: DatumTable = imported.get("table")
		if table == null or table.rows.size() != n:
			print("FAIL import ", n, " rows: ",
				imported.get("error", ""))
			fails += 1
			continue
		print("PERF rows=%d import_csv_ms=%.1f" % [n,
			import_ms])
		var search_ms := _best(func() -> void:
			holder["found"] = table.filter_rows(
				func(r: Dictionary) -> bool:
					return str(r.get("name", "")) \
						.contains("Item 99")).size())
		print("PERF rows=%d search_filter_rows_ms=%.1f hits=%d"
			% [n, search_ms, int(holder["found"])])
		var query_ms := _best(func() -> void:
			var res := table.query_rows([
				{"column": "damage", "op": "gt",
					"value": 150},
				{"column": "rarity", "op": "eq",
					"value": "epic"}])
			holder["queried"] = (res.get("rows", [])
				as Array).size())
		print("PERF rows=%d filter_query_rows_ms=%.1f hits=%d"
			% [n, query_ms, int(holder["queried"])])
		if int(holder["queried"]) == 0:
			print("FAIL query matched nothing at ", n)
			fails += 1
		var tres := "user://perf11/perf_%d.tres" % n
		var save_ms := _best(func() -> void:
			ResourceSaver.save(table, tres), heavy)
		print("PERF rows=%d save_tres_ms=%.1f bytes=%d" % [
			n, save_ms,
			FileAccess.get_file_as_bytes(tres).size()])
		var load_ms := _best(func() -> void:
			holder["loaded"] = ResourceLoader.load(tres,
				"", ResourceLoader.CACHE_MODE_IGNORE),
			heavy)
		var loaded: Resource = holder["loaded"]
		print("PERF rows=%d load_tres_ms=%.1f ok=%s" % [n,
			load_ms, str(loaded is DatumTable
				and (loaded as DatumTable).rows.size() == n)])
		var bin := "user://perf11/perf_%d.datum" % n
		var bin_save_ms := _best(func() -> void:
			table.save_binary(bin), heavy)
		var bin_load_ms := _best(func() -> void:
			holder["bin"] = DatumTable.load_binary(bin),
			heavy)
		print("PERF rows=%d save_datum_ms=%.1f load_datum_ms=%.1f bytes=%d"
			% [n, bin_save_ms, bin_load_ms,
				FileAccess.get_file_as_bytes(bin).size()])
		var csv_ms := _best(func() -> void:
			holder["csv"] = table.to_csv(), heavy)
		var csv_out: String = holder["csv"]
		print("PERF rows=%d export_csv_ms=%.1f chars=%d" % [
			n, csv_ms, csv_out.length()])
		var json_ms := _best(func() -> void:
			holder["json"] = table.to_json(), heavy)
		var json_out: String = holder["json"]
		print("PERF rows=%d export_json_ms=%.1f chars=%d" % [
			n, json_ms, json_out.length()])
		var validate_ms := _best(func() -> void:
			table.validate())
		print("PERF rows=%d validate_ms=%.1f" % [n,
			validate_ms])
	print("PERF DONE fails=", fails)
	quit(1 if fails else 0)
