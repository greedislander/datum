@tool
class_name DatumRowRef
extends Resource
## Inspector-friendly handle to one row: pick the table, then pick the row
## from a dropdown in the Inspector (no typo'd string ids).
## @export var weapon: DatumRowRef
## var dmg = weapon.resolve().damage
@export var table: DatumTable:
	set(v):
		if table == v:
			return  # same value: no changed spam / inspector rebuilds
		table = v
		emit_changed()
@export var row_id: String = "":
	set(v):
		if row_id == v:
			return
		row_id = v
		emit_changed()

func resolve() -> Dictionary:
	# Empty row_id means "no row picked", never a row whose id is "".
	# Ids are stored trimmed (add/rename/import all strip), so a
	# hand-typed " sword " in the Inspector means the sword row.
	var rid := row_id.strip_edges()
	return table.get_row(rid) if table and rid != "" else {}

## One cell of the picked row: var dmg = weapon.value("damage", 0)
func value(col_name: String, fallback: Variant = null) -> Variant:
	return table.get_cell(row_id.strip_edges(), col_name, fallback) if is_valid() else fallback

func is_valid() -> bool:
	return table != null and row_id.strip_edges() != "" \
		and table.has_row(row_id.strip_edges())

func _to_string() -> String:
	var table_label := table.table_name if table else "(no table)"
	# Show the id resolve() would use: a hand-typed " sword " is
	# the sword row, and a spaces-only id is no row at all.
	# Capped one-line: a hand-edited 5000-char name/id otherwise
	# floods every print/inspector line that shows the ref.
	var rid := row_id.strip_edges()
	return "DatumRowRef(%s/%s)" % [_bounded_label(table_label),
		_bounded_label(rid) if rid != "" else "(no row)"]

static func _bounded_label(text: String) -> String:
	var clean := text.replace("\n", " ").replace("\r", " ") \
		.replace("\t", " ")
	return clean if clean.length() <= 80 else clean.left(79) + "…"
