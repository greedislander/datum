@tool
class_name DatumQuery
extends RefCounted
## Fluent query builder over a DatumTable — the readable front action
## for the filtering / sorting / grouping game code otherwise
## hand-rolls over all_rows():
##
## var rows := DatumQuery.from_table(weapons) \
## .where("damage", ">=", 10) \
## .where("rarity", "in", ["rare", "epic"]) \
## .order_by("damage", true) \
## .limit(5) \
## .all()
##
## Table-based only: load with Datum.table(path) first,
## then DatumQuery.from_table(table). A query is a reusable value:
## builder calls mutate and return the same query, terminals
## (all / first / count / ids / aggregate / values) may be
## called repeatedly and never consume it. reset() clears the
## builder, keeping the table.
##
## Rows are the usual row Dictionaries (missing cells read as
## the column default, "id" always present). "id" is a valid
## column everywhere a column is named.
##
## Errors never crash and never silently half-apply: an unknown
## column / operator, a bad Callable, a negative limit, an
## illegal combination (group_by + select / join_ref /
## distinct) is refused BY NAME in errors(), and every terminal
## then returns its empty result ([] / {} / 0). Column checks
## are live, so a column added to the table after building
## clears its error; structural errors (unknown operator…)
## stay until reset().
##
## Condition values are coerced to the column type, exactly
## as DatumTable.query_rows / find_rows coerce theirs:
## where("flag", "=", "true"), where("rarity", "=", "Rare"),
## where("tint", "=", "#ff0000") and where("pos", "=",
## "(1, 2)") match the typed cells, and in-list elements /
## an array-contains needle coerce the same way. A value
## coerce refuses is refused BY NAME in errors() and every
## terminal returns its empty result, exactly like
## query_rows — it never silently matches nothing (or only
## a draft cell spelled that way), and one bad candidate
## in an in / not_in list refuses the whole query instead
## of matching the rest. An empty in / not_in list and an
## empty contains needle are refused by name too, like
## query_rows; the one exception is an array column whose
## element type reads "" as a real element (array(string)
## and kin), where contains "" matches that element in
## both doors. Ordering
## strings uses natural order (item2 < item10), bools
## false < true. A null cell only equals null; ordering /
## contains against null is false.
## Sorting is stable: equal rows keep table order in both
## directions; nulls sort first ascending, last descending.

const OPS := ["=", "!=", ">", ">=", "<", "<=", "contains", "in",
	"not_in", "empty", "not_empty"]
const _OP_ALIASES := {"eq": "=", "==": "=", "ne": "!=", "<>": "!=",
	"gt": ">", "gte": ">=", "lt": "<", "lte": "<="}
const AGGREGATES := ["count", "sum", "avg", "min", "max"]

var _table: DatumTable = null
var _conditions: Array = []  # {kind, column, op, value} / {kind, callable, label}
var _order: Array = []       # {column, descending}
var _limit := -1
var _offset := 0
var _select: Array = []
var _distinct_col := ""
var _group_col := ""
var _joins: Array = []       # {column, other, prefix}
var _errors: Array = []      # structural, builder-time
var _terminal_errors: Array = []  # last aggregate()/values() call
var _terminal_columns := {}  # terminal error -> column it blamed

func _init(table: Variant = null) -> void:
	if table == null:
		return
	if table is DatumTable:
		_table = table
	else:
		_add_error("DatumQuery: expected a DatumTable, got %s" % _describe(table))

## Start a query over a table. A null / non-DatumTable argument
## yields a query whose errors() names the problem and whose
## terminals return empty results.
static func from_table(table: Variant) -> DatumQuery:
	var query := DatumQuery.new()
	if table is DatumTable:
		query._table = table
	elif table == null:
		query._add_error("DatumQuery: table is null (load it first, e.g. Datum.table(path))")
	else:
		query._add_error("DatumQuery: expected a DatumTable, got %s" % _describe(table))
	return query

func table() -> DatumTable:
	return _table

## Clear every builder clause, keeping the table (and clearing
## structural errors).
func reset() -> DatumQuery:
	_conditions.clear()
	_order.clear()
	_limit = -1
	_offset = 0
	_select.clear()
	_distinct_col = ""
	_group_col = ""
	_joins.clear()
	_errors.clear()
	_clear_terminal_errors()
	return self

func _to_string() -> String:
	var label := _table.table_name if _table != null else "<no table>"
	return "DatumQuery(%s, %d %s)" % [label, _conditions.size(), DatumText.plural(_conditions.size(), "condition", "conditions")]

## Builder state as plain data (callables reduced to labels),
## for editor tooling / debugging.
func describe() -> Dictionary:
	var conditions: Array = []
	for cond in _conditions:
		if cond.kind == "callable":
			conditions.append({"kind": "callable", "label": cond.label})
		else:
			conditions.append({"kind": "where", "column": cond.column,
				"op": cond.op, "value": _copy_value(cond.value)})
	var joins: Array = []
	for join in _joins:
		joins.append({"column": join.column, "prefix": join.prefix,
			"other_table": (join.other as DatumTable).table_name \
				if join.other is DatumTable else ""})
	return {"table": _table.table_name if _table != null else "",
		"conditions": conditions, "order": _order.duplicate(true),
		"limit": _limit, "offset": _offset,
		"select": _select.duplicate(), "distinct": _distinct_col,
		"group_by": _group_col, "joins": joins, "errors": errors()}

# --- Errors ---------------------------------------------------------

static func _describe(v: Variant) -> String:
	if v == null:
		return "null"
	if v is Array or v is Dictionary or DatumTable._is_packed_array(v):
		# str() of a huge/cyclic container builds the whole
		# text (or spams recursion errors) for an 80-char line;
		# a packed cell did the same through the scalar path.
		return "%s with %d entries" % [type_string(typeof(v)),
			v.size()]
	# Truncate before replace(): replacing newlines in a
	# megabyte string candidate copied it whole for 80 chars.
	var text := str(v)
	if text.length() > 80:
		text = text.substr(0, 77) + "..."
	text = text.replace("\n", " ")
	return "%s (%s)" % [text, type_string(typeof(v))]

func _add_error(message: String) -> void:
	if not _errors.has(message):
		_errors.append(message)

func _column_known(column: String) -> bool:
	return column == "id" \
		or (_table != null and _table.has_column(column))

func _column_error(column: String, what: String) -> String:
	if _table == null:
		return ""  # the missing table is already the named error
	if column == "":
		return "DatumQuery: %s names an empty column" % what
	if _column_known(column):
		return ""
	return "DatumQuery: unknown column '%s' in %s (columns: %s)" % [
		column, what, ", ".join(_table.column_names())]

## The column a where() condition judges against, live:
## the real column, or the synthetic string column
## query_rows builds for "id" when no id column exists
## (so where("id", "=", 5) reads "5", like query_rows).
## {} when the column is unknown (that error is named
## separately) or there is no table.
func _where_column(column: String) -> Dictionary:
	if _table == null:
		return {}
	var col := _table._live_column(column)
	if col.is_empty() and column == "id":
		return {"name": "id", "type": "string",
			"required": true, "options": [], "default": ""}
	return col

## True when a NaN hides anywhere in a where() value:
## a bare float, a Vector/Color component, or nested
## in an Array/Dictionary (keys included). Bounded —
## where() already refused values past the depth cap.
static func _has_nan(value: Variant,
		depth: int = 0) -> bool:
	if depth > 64:
		return false
	if value is float:
		return is_nan(value)
	if value is Vector2:
		return is_nan(value.x) or is_nan(value.y)
	if value is Vector3:
		return is_nan(value.x) or is_nan(value.y) \
			or is_nan(value.z)
	if value is Vector4:
		return is_nan(value.x) or is_nan(value.y) \
			or is_nan(value.z) or is_nan(value.w)
	if value is Color:
		return is_nan(value.r) or is_nan(value.g) \
			or is_nan(value.b) or is_nan(value.a)
	if value is Array:
		for item in value:
			if _has_nan(item, depth + 1):
				return true
		return false
	if value is Dictionary:
		for key in value:
			if _has_nan(key, depth + 1) \
					or _has_nan(value[key],
						depth + 1):
				return true
		return false
	return false

## True when a value coerce refuses still compares
## exactly as itself against this column, so refusing it
## would break a working read instead of naming a typo:
## a float bound past int64 on an int column
## (where("n", "<", 9223372036854775808.0) is the exact
## numeric compare), a Dictionary against a struct /
## curve / gradient / random_range column, an Array
## against an array column, a Color/Vector against its
## own type. Everything else coerce refuses — "abc" on
## an int column, an out-of-options enum string, a
## scalar against an array column — is the silent-drop
## typo query_rows refuses, and refuses here too.
## A NaN anywhere in the value never compares exactly
## as itself (NaN != NaN, every ordering false), so it
## is not comparable either: where("score", "=", NAN)
## silently matched nothing, "!=" matched every row
## and one NaN candidate in an in-list dropped out
## while the rest matched, where query_rows refuses
## the same condition by name. INF stays comparable:
## it orders exactly (where("hp", "<", INF) is a
## working bound).
func _value_comparable(value: Variant,
		col: Dictionary) -> bool:
	if _has_nan(value):
		return false
	match DatumTable._name_text(col.get("type", "")):
		"int", "float":
			return value is int or value is float
		"array":
			return value is Array
		"struct", "curve", "gradient", "random_range":
			return value is Dictionary
		"color":
			return value is Color
		"vector2":
			return value is Vector2
		"vector3":
			return value is Vector3
	return false

## Why this where() value cannot run, "" when it can — the query_rows
## compile rules, judged live against the table as it is now (a column
## added/retyped after building re-judges, like the column checks). A value
## coerce refuses would otherwise keep its raw reading here, so
## where("damage", "=", "abc") would silently match nothing (or only a draft
## cell spelled "abc") with errors() empty, while query_rows refuses the
## same condition by name; one bad in-list candidate would likewise drop out
## and the rest match. The whole query refuses instead. contains "" is
## refused in both doors on every column except an array whose element type
## reads "" as a real element; contains on a dictionary column (struct /
## curve / gradient / random_range) stays the DatumQuery key-presence read, ""
## key included in the refusal.
func _where_value_error(cond: Dictionary) -> String:
	var column := str(cond.get("column", ""))
	var op := str(cond.get("op", ""))
	var value: Variant = cond.get("value")
	if op in ["empty", "not_empty"]:
		return ""
	var col := _where_column(column)
	if col.is_empty():
		return ""  # unknown column / no table: named already
	var type := DatumTable._name_text(col.get("type", ""))
	var at := "DatumQuery: where('%s', '%s', ...)" % [column, op]
	if op == "contains":
		if type == "array":
			if value == null:
				return ""  # null element, like query_rows
			var ecol := DatumTable.element_column(col)
			var eres := DatumTable.coerce(value, ecol)
			if not eres.ok \
					and not _value_comparable(value, ecol):
				return at + " needle %s cannot be read as the element type: %s (query_rows refuses it too)" % [_describe(value), str(eres.error)]
			return ""
		if type in ["string", "stringname", "enum",
				"ref", "texture", "scene", "resource"]:
			if value == null or value is Array \
					or value is Dictionary \
					or DatumTable._is_packed_array(value) \
					or value is Object:
				return at + " needs a non-empty text value (query_rows refuses it too)"
			if DatumTable._name_text(value).is_empty():
				return at + " needs a non-empty text value (an empty needle matches every text cell; query_rows refuses it)"
			return ""
		if type in ["struct", "curve", "gradient",
				"random_range"]:
			if (value is String or value is StringName) \
					and str(value).is_empty():
				return at + " needs a non-empty key (an empty needle is refused, like query_rows)"
			if _has_nan(value):
				# A NaN key is never present (NaN
				# != NaN), so this silently
				# matched nothing, like the
				# comparison NaN above.
				return at + " needle %s is NaN, which is never a key in a dictionary cell; check for invalid math" % _describe(value)
			return ""
		return at + " is not supported on column type %s (contains works on text, array and dictionary columns; query_rows refuses it too)" % type
	if op in ["in", "not_in"]:
		if not (value is Array):
			return ""  # structural error already named it
		for i in (value as Array).size():
			var item: Variant = (value as Array)[i]
			if item == null:
				continue  # the null cell, like query_rows
			var ires := DatumTable.coerce(item, col)
			if not ires.ok \
					and not _value_comparable(item, col):
				return at + " candidate %d (%s) cannot be read as the column type: %s (query_rows refuses it too)" % [i, _describe(item), str(ires.error)]
		return ""
	if value == null:
		return ""  # judges the null cell itself
	var res := DatumTable.coerce(value, col)
	if not res.ok and not _value_comparable(value, col):
		return at + " value %s cannot be read as the column type: %s (query_rows refuses it too)" % [_describe(value), str(res.error)]
	return ""

## The condition value read as the column value it
## means, coerced live against the table as it is now
## (a column added after building coerces then, like
## the live column checks) — the query_rows /
## find_rows rule. Null stays null (it judges the
## null cell itself). A value coerce refuses reaches
## here only when it still compares exactly as itself
## (_value_comparable); the rest were named in
## errors() by _where_value_error and never run.
func _coerced_where_value(cond: Dictionary) -> Variant:
	var value: Variant = cond.get("value")
	var op := str(cond.get("op", ""))
	if _table == null or op in ["empty", "not_empty"] \
			or value == null:
		return value
	var column := str(cond.get("column", ""))
	var col := _where_column(column)
	if col.is_empty():
		return value
	var type := DatumTable._name_text(col.get("type", ""))
	if op == "contains":
		if type == "array":
			var eres := DatumTable.coerce(value,
				DatumTable.element_column(col))
			return eres.value if eres.ok else value
		if type in ["string", "stringname", "enum",
				"ref", "texture", "scene", "resource"]:
			# query_rows reads the needle as text:
			# contains 5 searches for "5".
			return DatumTable._name_text(value)
		return value
	if op in ["in", "not_in"]:
		if not (value is Array):
			return value
		var coerced: Array = []
		for item in value:
			if item == null:
				coerced.append(null)
				continue
			var ires := DatumTable.coerce(item, col)
			coerced.append(ires.value if ires.ok
				else item)
		return coerced
	var res := DatumTable.coerce(value, col)
	return res.value if res.ok else value

## Live validation: column references and clause combinations,
## re-checked against the table as it is now.
func _live_errors() -> Array:
	var out: Array = []
	if _table == null and _errors.is_empty():
		out.append("DatumQuery: no table (use DatumQuery.from_table(table))")
	for cond in _conditions:
		if cond.kind == "where":
			var err := _column_error(str(cond.column), "where()")
			if err != "" and not out.has(err):
				out.append(err)
			else:
				# Un-coercible values (and contains
				# "") refuse by name, like
				# query_rows, instead of silently
				# matching nothing / the rest of
				# the list — checked live, so a
				# column added/retyped later
				# re-judges.
				var msg := _where_value_error(cond)
				if msg != "" and not out.has(msg):
					out.append(msg)
		elif cond.kind == "callable" \
				and not (cond.callable as Callable).is_valid():
			# The predicate's object was freed after building:
			# calling it spammed SCRIPT ERRORs and the terminal
			# returned [] with errors() empty. Name it live,
			# like an unknown column.
			var err := "DatumQuery: where_callable(%s) is no longer valid (its object was freed)" % str(cond.label)
			if not out.has(err):
				out.append(err)
	for spec in _order:
		var err := _column_error(str(spec.column), "order_by()")
		if err != "" and not out.has(err):
			out.append(err)
	for column in _select:
		var err := _column_error(str(column), "select()")
		if err != "" and not out.has(err):
			out.append(err)
	if _distinct_col != "":
		var err := _column_error(_distinct_col, "distinct()")
		if err != "" and not out.has(err):
			out.append(err)
	if _group_col != "":
		var err := _column_error(_group_col, "group_by()")
		if err != "" and not out.has(err):
			out.append(err)
		if not _select.is_empty():
			out.append("DatumQuery: select() cannot combine with group_by('%s')" % _group_col)
		if not _joins.is_empty():
			out.append("DatumQuery: join_ref() cannot combine with group_by('%s')" % _group_col)
		if _distinct_col != "":
			out.append("DatumQuery: distinct('%s') cannot combine with group_by('%s')" % [_distinct_col, _group_col])
		# Group rows order by the group column or keep
		# first-appearance order; an order key naming
		# any other column was silently ignored, so
		# group_by("g").order_by_desc("hp") looked
		# sorted and was not. Refuse it like the other
		# illegal grouping combinations.
		for spec in _order:
			if str(spec.column) != _group_col:
				var omsg := "DatumQuery: order_by('%s') cannot combine with group_by('%s'); group rows order by the group column only" % [str(spec.column), _group_col]
				if not out.has(omsg):
					out.append(omsg)
	for join in _joins:
		var err := _column_error(str(join.column), "join_ref()")
		if err != "" and not out.has(err):
			out.append(err)
		elif err == "" and _table != null:
			# join_ref resolves a ref column. On any
			# other type it silently left-joined
			# garbage (hp_id "10" with null fields;
			# an array(ref) cell dropped to "").
			# Judged live, like the column check, so
			# adding/retyping the column re-judges.
			var jcol := _where_column(str(join.column))
			var jtype := DatumTable._name_text(
				jcol.get("type", ""))
			if jtype != "ref":
				var jmsg := "DatumQuery: join_ref('%s', ...) needs a ref column, but '%s' is %s; only a ref cell names a row in the other table" % [str(join.column), str(join.column), jtype]
				if not out.has(jmsg):
					out.append(jmsg)
	# Joined fields land in the same row Dictionary as base
	# columns: a base material_name column was silently
	# overwritten by join_ref("material")'s material_name, and
	# two joins could overwrite each other the same way. Name
	# the collision instead (select() narrowing the base
	# columns out of the output makes it legal again).
	if _table != null and not _joins.is_empty():
		var taken := {"id": true}
		var base_names: Array = _select if not _select.is_empty() \
			else _table.column_names()
		for column in base_names:
			taken[str(column)] = true
		for join in _joins:
			var other: DatumTable = join.other
			var prefix := str(join.prefix)
			var fields: Array = ["id"] + other.column_names()
			for field in fields:
				var out_name := prefix + str(field)
				if taken.has(out_name):
					var msg := "DatumQuery: join_ref('%s', ...) field '%s' would overwrite the existing '%s' field; pass a different prefix" % [str(join.column), out_name, out_name]
					if not out.has(msg):
						out.append(msg)
				taken[out_name] = true
	return out

## Terminal errors describe the last terminal call against the
## query/table as they were then. A builder call changes the
## query, so it clears them; a column added to the table
## clears a terminal error that blamed that column (column
## checks are live everywhere else, so is_valid() must not
## keep failing on a column that now exists).
func _clear_terminal_errors() -> void:
	_terminal_errors.clear()
	_terminal_columns.clear()

func _add_terminal_error(message: String, column: String = "") -> void:
	if not _terminal_errors.has(message):
		_terminal_errors.append(message)
	if column != "":
		_terminal_columns[message] = column

## Every reason this query would refuse to run, by name.
## Empty means the query is runnable.
func errors() -> Array:
	if not _terminal_columns.is_empty():
		var kept: Array = []
		for err in _terminal_errors:
			var blamed := str(_terminal_columns.get(err, ""))
			if blamed != "" and _column_known(blamed):
				_terminal_columns.erase(err)
			else:
				kept.append(err)
		_terminal_errors = kept
	var out: Array = _errors.duplicate()
	for err in _live_errors() + _terminal_errors:
		if not out.has(err):
			out.append(err)
	return out

func is_valid() -> bool:
	return errors().is_empty()

func has_errors() -> bool:
	return not errors().is_empty()

# --- Builder ----------------------------------------------------------

## Keep rows where column <op> value. Ops: = != > >= < <=
## contains in, plus not_in / empty / not_empty and the aliases
## eq ne gt gte lt lte == <>. "contains" is substring for text
## cells (case-sensitive), membership for array cells, key
## presence for dictionary cells. "in" / "not_in" take a
## non-empty Array of candidates. Values coerce to the
## column type like query_rows (see the header). Conditions
## AND together, in call order.
## Condition values are copied in and out: an Array/Dictionary
## candidate list the caller (or a describe() reader) later
## mutates must not silently change what the query matches.
const _MAX_VALUE_DEPTH := 64

## Depth cap plus a container-visit budget: ancestors/depth
## alone do not bound a shared-substructure DAG (a = [b, b],
## b = [c, c], ...), whose paths double per level — a 22-node
## where() value took ~12 s here and duplicate(true) then
## expanded it again. Only containers consume budget, so a
## flat candidate list of any size stays legal; a value past
## the budget is refused by name like a cyclic one.
static func _too_deep(v: Variant, depth: int,
		budget: Array = []) -> bool:
	if depth > _MAX_VALUE_DEPTH:
		return true
	if not (v is Array or v is Dictionary):
		return false
	if budget.is_empty():
		budget = [8192]
	if int(budget[0]) <= 0:
		return true
	budget[0] = int(budget[0]) - 1
	if v is Array:
		for item in v:
			if _too_deep(item, depth + 1, budget):
				return true
	else:
		var keys: Array = (v as Dictionary).keys()
		var vals: Array = (v as Dictionary).values()
		for i in keys.size():
			if _too_deep(keys[i], depth + 1, budget) \
					or _too_deep(vals[i], depth + 1, budget):
				return true
	return false

static func _copy_value(v: Variant) -> Variant:
	return v.duplicate(true) if v is Array or v is Dictionary else v

func where(column: String, op: String, value: Variant = null) -> DatumQuery:
	_clear_terminal_errors()
	# Case and surrounding space are ignored, like
	# query_rows' compile_query, aggregate funcs and
	# pivot agg: where("hp", "EQ", 10) refused here
	# while the same op matched through query_rows.
	var normalized := op.strip_edges().to_lower()
	var canonical := str(_OP_ALIASES.get(normalized,
		normalized))
	if not OPS.has(canonical):
		_add_error("DatumQuery: unknown operator '%s' in where('%s', ...) (use %s)" % [op, column, ", ".join(OPS)])
		return self
	if (canonical == "in" or canonical == "not_in") \
			and not (value is Array):
		_add_error("DatumQuery: where('%s', '%s', ...) needs an Array of candidates, got %s" % [column, op, _describe(value)])
		return self
	if (canonical == "in" or canonical == "not_in") \
			and (value as Array).is_empty():
		# query_rows refuses an empty list by name:
		# in [] matched nothing and not_in []
		# everything, silently, here.
		_add_error("DatumQuery: where('%s', '%s', ...) needs a non-empty Array of candidates (an empty list is refused, like query_rows)" % [column, op])
		return self
	if (canonical == "empty" or canonical == "not_empty") \
			and value != null:
		# The value would otherwise be silently ignored, so where("s",
		# "empty", "zzz") would match empty cells.
		_add_error("DatumQuery: where('%s', '%s') takes no value, got %s" % [column, op, _describe(value)])
		return self
	if _too_deep(value, 0):
		# duplicate(true) on a cyclic / very deep value spams
		# engine "Max recursion" ERRORs and stores a truncated
		# copy that matches nothing, not even itself.
		_add_error("DatumQuery: where('%s', '%s', ...) value is nested too deep (over %d levels, cyclic, or shared substructure past the copy budget)" % [column, op, _MAX_VALUE_DEPTH])
		return self
	_conditions.append({"kind": "where", "column": column,
		"op": canonical, "value": _copy_value(value)})
	return self

## Keep rows where predicate(row) is truthy. The predicate gets
## its own copy of the row Dictionary (mutating it edits
## nothing) and must take exactly one argument. A predicate
## that script-errors reads back as null, i.e. falsy: that row
## is excluded, the query does not crash. label names the
## predicate in describe() / error messages.
func where_callable(predicate: Callable, label: String = "") -> DatumQuery:
	_clear_terminal_errors()
	var shown := label if label != "" else "predicate"
	if not predicate.is_valid():
		_add_error("DatumQuery: where_callable(%s) is not a valid Callable" % shown)
		return self
	if predicate.get_argument_count() != 1:
		_add_error("DatumQuery: where_callable(%s) must take exactly 1 argument (it takes %d); wrap it: func(row): return mine(row)" % [shown, predicate.get_argument_count()])
		return self
	_conditions.append({"kind": "callable", "callable": predicate,
		"label": shown})
	return self

## Sort by a column; call again for tie-break keys. Stable in
## both directions. With group_by(), ordering by the group
## column sorts the groups; other keys are ignored there.
func order_by(column: String, descending: bool = false) -> DatumQuery:
	_clear_terminal_errors()
	_order.append({"column": column, "descending": descending})
	return self

func order_by_desc(column: String) -> DatumQuery:
	return order_by(column, true)

## At most n rows (0 is a legal empty result). Applies to
## all() / first() / ids() and to group rows; count() and
## aggregate() always see every matching row.
func limit(n: int) -> DatumQuery:
	_clear_terminal_errors()
	if n < 0:
		_add_error("DatumQuery: limit(%d) is negative" % n)
		return self
	_limit = n
	return self

## Skip the first n rows (after ordering).
func offset(n: int) -> DatumQuery:
	_clear_terminal_errors()
	if n < 0:
		_add_error("DatumQuery: offset(%d) is negative" % n)
		return self
	_offset = n
	return self

## One 1-based page of per_page rows: page(2, 20) is exactly
## offset(20).limit(20), without the off-by-one arithmetic at
## every call site. Both numbers must be >= 1; an invalid page
## is refused by name and leaves offset / limit untouched (no
## half-applied window). For the rows plus total / has_next
## metadata in one call, see paginate().
func page(page_number: int, per_page: int) -> DatumQuery:
	_clear_terminal_errors()
	if page_number < 1 or per_page < 1:
		_add_error("DatumQuery: page(%d, %d) needs page_number >= 1 and per_page >= 1" % [page_number, per_page])
		return self
	if page_number - 1 > 9223372036854775807 / per_page:
		_add_error("DatumQuery: page(%d, %d) window overflows the exact integer range" % [page_number, per_page])
		return self
	_offset = (page_number - 1) * per_page
	_limit = per_page
	return self

## Project only these columns (plus "id", always present).
## select([]) clears the projection back to every column.
## Joined fields are always included. For the distinct VALUES
## of a column, see values().
func select(columns: Array) -> DatumQuery:
	_clear_terminal_errors()
	var clean: Array = []
	for column in columns:
		if not (column is String or column is StringName):
			_add_error("DatumQuery: select() entry %s is not a column name" % _describe(column))
			return self
		if not clean.has(str(column)):
			clean.append(str(column))
	_select = clean
	return self

## Keep only the first row per distinct value of a column
## (after where / order, before limit / offset). To get the
## values themselves, use values(column).
func distinct(column: String) -> DatumQuery:
	_clear_terminal_errors()
	if column == "":
		# "" is the internal "no distinct" sentinel; accepting it
		# here silently dropped the clause instead of naming it,
		# unlike where("") which is a live error.
		_add_error("DatumQuery: distinct() names an empty column")
		return self
	_distinct_col = column
	return self

## Group matching rows by a column. all() then returns group
## rows {<column>: value, count: int, ids: [...]} and
## aggregate(spec) adds sum / avg / min / max per group.
## Groups keep first-appearance order unless ordered by the
## group column; limit / offset apply to groups in all().
func group_by(column: String) -> DatumQuery:
	_clear_terminal_errors()
	if column == "":
		_add_error("DatumQuery: group_by() names an empty column")
		return self
	_group_col = column
	return self

## Resolve a ref column against another table: each output row
## gains <prefix>id and <prefix><field> for every column of the
## other table. prefix defaults to "<column>_". An empty or
## dangling ref keeps <prefix>id as the stored id ("" when
## empty) with every other joined field null — a left join,
## rows are never dropped. Filtering / ordering still speak
## base-table columns only.
func join_ref(column: String, other_table: Variant,
		prefix: String = "") -> DatumQuery:
	_clear_terminal_errors()
	if not (other_table is DatumTable):
		_add_error("DatumQuery: join_ref('%s', ...) needs the other DatumTable, got %s" % [column, _describe(other_table)])
		return self
	var shown_prefix := prefix if prefix != "" else column + "_"
	if shown_prefix.contains(".") or shown_prefix.contains(" ") \
			or shown_prefix.strip_edges() != shown_prefix:
		_add_error("DatumQuery: join_ref('%s', ...) prefix '%s' must be a plain field prefix (no dots or spaces)" % [column, prefix])
		return self
	for join in _joins:
		if str(join.prefix) == shown_prefix:
			_add_error("DatumQuery: join_ref('%s', ...) prefix '%s' is already used by join_ref('%s', ...)" % [column, shown_prefix, str(join.column)])
			return self
	_joins.append({"column": column, "other": other_table,
		"prefix": shown_prefix})
	return self

# --- Comparison core ----------------------------------------------------

static func _is_number(v: Variant) -> bool:
	return (v is int or v is float) and not (v is float and is_nan(v))

## The numeric value of v (int/float), or null when v is not
## a number / clean numeric string. Allocation-free form of
## _as_number for the per-row comparison hot paths: the
## Dictionary form cost two allocations per compared row.
static func _number_value(v: Variant) -> Variant:
	if v is int:
		return v
	if v is float:
		return v if is_finite(v) else null
	if v is String or v is StringName:
		var parsed := _as_number(v)
		return parsed.value if bool(parsed.ok) else null
	return null

## {ok, value} when v is a number or a clean numeric string.
static func _as_number(v: Variant) -> Dictionary:
	if v is int:
		return {"ok": true, "value": v}
	if v is float:
		return {"ok": is_finite(v), "value": v}
	if v is String or v is StringName:
		var text := str(v).strip_edges()
		if text.is_valid_int():
			# to_int() wraps past int64 ("9223372036854775808"
			# read as int64-min and matched that cell); int text
			# outside int64 is not a number for comparison.
			var digits := text.trim_prefix("+").trim_prefix("-") \
				.lstrip("0")
			if digits.length() > 19 or (digits.length() == 19
					and digits > ("9223372036854775808"
						if text.begins_with("-")
						else "9223372036854775807")):
				return {"ok": false, "value": null}
			return {"ok": true, "value": text.to_int()}
		if text.is_valid_float():
			# _parse_float_text, not to_float: "1e999" spammed
			# an engine "Exponent too high" WARNING on every
			# comparison (and "1e-999" flushed to 0.0); both
			# are simply not numbers here, like the XLSX action.
			var parsed := DatumTable._parse_float_text(text)
			return {"ok": bool(parsed.ok),
				"value": float(parsed.value)}
	return {"ok": false, "value": null}

static func _compare_numbers(a: Variant, b: Variant) -> int:
	# DatumTable's exact compare, not a float fallback: the old
	# float(a) == float(b) tail called int64-max equal to
	# 9223372036854775808.0 (and int64-min+1 equal to -2^63),
	# so where("n", "=", 2^63) matched the max row and
	# max_of kept it over the larger float. Callers here
	# only pass finite numbers (NaN/inf are judged before),
	# where the exact compare agrees with the old one
	# everywhere except that boundary band.
	return DatumTable._compare_numeric(a, b)

## Bucket key for dict-entry pairing, this module's
## equality: numbers and numeric strings share a bucket
## (1 == 1.0 == "1" == "01"), other strings bucket by
## length + prefix, so pairing a wide dict is a hash lookup
## per entry instead of a linear scan (a reversed 3,000-key
## dict took ~22 s to compare equal). Equal keys always
## share a bucket; collisions only cost a verified
## candidate. "" = no bucket (containers, packed, Objects):
## those stay candidates for every entry.
static func _scalar_bucket(v: Variant) -> String:
	if v is String or v is StringName:
		var text := str(v)
		# Only a digit/sign/dot/space start can spell a
		# number; parsing every struct field name as a
		# number dominated dict pairing.
		if not text.is_empty() and text[0] in "0123456789+-. \t":
			var num := _number_value(v)
			if num != null:
				return DatumValue._number_bucket(num)
		return "s:" + text if text.length() <= 48 \
			else "str:%d:%s" % [text.length(),
				text.substr(0, 48)]
	if v is int or v is float:
		return DatumValue._number_bucket(v)
	return DatumValue._scalar_bucket(v)

## Semantic equality: numeric-aware when one side is a real
## number, exact text for two strings, deep for arrays / dicts.
## Container pairs carry the same state DatumValue equality does
## (ancestor pairs equal coinductively, proven pairs remembered
## only when the proof used no ancestor assumption, a pair
## budget): without it a cyclic cell against a cyclic value
## recursed to the depth cap and fell through to the engine's
## recursive == (Max recursion ERROR), and a shared-
## substructure DAG pair re-proved itself once per path.
static func _values_equal(a: Variant, b: Variant, depth: int = 0,
		state: Dictionary = {}) -> bool:
	if a == null or b == null:
		return a == null and b == null
	if (a is float and is_inf(a)) or (b is float and is_inf(b)):
		# _as_number refuses non-finite, so INF never equalled
		# itself; an infinity equals only the same infinity.
		return a is float and b is float and a == b
	if _is_number(a) or _is_number(b):
		var na := _number_value(a)
		var nb := _number_value(b)
		return na != null and nb != null \
			and _compare_numbers(na, nb) == 0
	if (a is String or a is StringName) \
			and (b is String or b is StringName):
		return str(a) == str(b)
	if (a is Array and b is Array) \
			or (a is Dictionary and b is Dictionary):
		if a.size() != b.size():
			return false
		state = DatumValue._equal_state(state)
		for pair in state.pairs:
			if is_same(pair[0], a) and is_same(pair[1], b):
				state.taint = int(state.taint) + 1
				return true
		# Proven pairs indexed by fingerprint bucket (see
		# DatumValue._pair_bucket): the linear scan made an
		# array of 4,000 subarrays quadratic.
		var proven_bucket := DatumValue._pair_bucket(a) + "#" \
			+ DatumValue._pair_bucket(b)
		for pair in (state.proven as Dictionary).get(
				proven_bucket, []):
			if is_same(pair[0], a) and is_same(pair[1], b):
				return true
		# Proven-unequal pairs remembered under the same
		# no-assumption rule (as DatumValue): candidate
		# trials must not re-prove a failing pair per entry.
		# The pair budget is 100k: at 10k a legit
		# 12,000-subarray cell compared unequal.
		for pair in (state.failed as Dictionary).get(
				proven_bucket, []):
			if is_same(pair[0], a) and is_same(pair[1], b):
				return false
		if depth >= 256 or int(state.left) <= 0:
			state.capped = int(state.capped) + 1
			return false
		state.left = int(state.left) - 1
		var taint_before := int(state.taint)
		var capped_before := int(state.capped)
		(state.pairs as Array).append([a, b])
		var eq := true
		if a is Array:
			for i in a.size():
				if not _values_equal(a[i], b[i], depth + 1, state):
					eq = false
					break
		else:
			eq = _dict_values_equal(a, b, depth, state)
		(state.pairs as Array).remove_at(
			(state.pairs as Array).size() - 1)
		if int(state.taint) == taint_before \
				and int(state.capped) == capped_before:
			DatumValue._pair_index_store(state.proven if eq
				else state.failed, proven_bucket, [a, b])
		return eq
	if typeof(a) != typeof(b):
		return false
	return a == b

## Dictionary half of _values_equal (same size already checked).
static func _dict_values_equal(a: Dictionary, b: Dictionary,
		depth: int, state: Dictionary) -> bool:
	# Keys match with the same numeric-aware equality as
	# values: {1: "x"} equals {1.0: "x"} and {"1": "x"},
	# like 1 = 1.0 = "1" everywhere else in the query.
	# That equality is not transitive (1 = "01" and
	# 1 = "1", but "01" != "1" as two strings), so a
	# greedy first-fit pairing can spend the only partner
	# of a later key: {1: "x", "01": "x"} vs
	# {1: "x", "1": "x"} read unequal both ways. Greedy
	# first (the common same-order case stays linear);
	# when it fails, a bipartite matching decides.
	# By index throughout: hashing a container key to
	# look it up prints a recursive_hash engine ERROR.
	var a_keys: Array = (a as Dictionary).keys()
	var a_vals: Array = (a as Dictionary).values()
	var b_keys: Array = (b as Dictionary).keys()
	var b_vals: Array = (b as Dictionary).values()
	# Partner candidates by key bucket (see _scalar_bucket):
	# scanning every b entry per a entry was quadratic on
	# wide dicts, in the greedy pass and again building the
	# matching adjacency. Unbucketed b keys stay candidates
	# for every entry; an unbucketed a key scans all of b.
	var index := {}
	var unbucketed: Array = []
	for j in b_keys.size():
		var bucket := _scalar_bucket(b_keys[j])
		if bucket == "":
			unbucketed.append(j)
		elif index.has(bucket):
			(index[bucket] as Array).append(j)
		else:
			index[bucket] = [j]
	var candidates_of := func(i: int) -> Array:
		var bucket := _scalar_bucket(a_keys[i])
		return index.get(bucket, []) + unbucketed \
			if bucket != "" else range(b_keys.size())
	var used: Array = []
	used.resize(b_keys.size())
	var greedy := true
	for i in a_keys.size():
		var found := false
		for j in candidates_of.call(i):
			if not used[j] \
					and _values_equal(a_keys[i], b_keys[j],
						depth + 1, state) \
					and _values_equal(a_vals[i], b_vals[j],
						depth + 1, state):
				used[j] = true
				found = true
				break
		if not found:
			greedy = false
			break
	if greedy:
		return true
	var adj: Array = []
	for i in a_keys.size():
		var partners: Array = []
		for j in candidates_of.call(i):
			if _values_equal(a_keys[i], b_keys[j], depth + 1, state) \
					and _values_equal(a_vals[i], b_vals[j],
						depth + 1, state):
				partners.append(j)
		if partners.is_empty():
			return false
		adj.append(partners)
	var match_to_a: Array = []
	match_to_a.resize(b_keys.size())
	match_to_a.fill(-1)
	for i in a_keys.size():
		var seen: Array = []
		seen.resize(b_keys.size())
		if not _dict_match_augment(i, adj, match_to_a, seen):
			return false
	return true

## One augmenting-path step of the dict key matching above
## (Kuhn's algorithm): claim a partner for a-entry i,
## reassigning an earlier entry when its partner is the
## only one i can take. Polynomial, unlike backtracking.
static func _dict_match_augment(i: int, adj: Array,
		match_to_a: Array, seen: Array) -> bool:
	for j in adj[i]:
		if seen[j]:
			continue
		seen[j] = true
		if int(match_to_a[j]) < 0 or _dict_match_augment(
				int(match_to_a[j]), adj, match_to_a, seen):
			match_to_a[j] = i
			return true
	return false

## [min, max] of a min/max Dictionary as a random range
## reads it, or null when coerce refuses it (inverted,
## non-finite or non-numeric bound). Canonical numeric
## bounds skip the coerce Dictionary per comparison —
## sorting a range column compares every pair through here.
static func _range_bounds(v: Dictionary) -> Variant:
	var lo: Variant = v.get("min")
	var hi: Variant = v.get("max")
	if (lo is int or lo is float) and (hi is int or hi is float):
		if (lo is float and not is_finite(lo)) \
				or (hi is float and not is_finite(hi)) \
				or _compare_numbers(lo, hi) > 0:
			return null
		return [lo, hi]
	var res := DatumTable.coerce(v, {"type": "random_range"})
	return [res.value["min"], res.value["max"]] if res.ok else null

## -1 / 0 / 1, or null when the pair has no honest order
## (nulls, NaN, incomparable types). Array pairs carry the
## equality state (ancestor pairs compare equal, proven
## pairs remembered bucket-indexed, a pair budget): a
## shared-substructure DAG pair otherwise recursed once
## per path until the budget ran out and read incomparable,
## and at the old 10k budget a legit 12,000-subarray cell
## had no order at all.
static func _compare(a: Variant, b: Variant, depth: int = 0,
		state: Dictionary = {}) -> Variant:
	if a == null or b == null:
		return null
	if (a is float and is_inf(a)) or (b is float and is_inf(b)):
		# _as_number refuses non-finite, so INF had no order
		# at all: where v > 5 missed it, -INF sorted after +5
		# by text fallback, and min_of() read INF.
		if a is float and b is float and is_inf(a) and is_inf(b):
			return 0 if a == b else (-1 if a < b else 1)
		if a is float and is_inf(a):
			return (1 if a > 0.0 else -1) \
				if _number_value(b) != null else null
		return (-1 if b > 0.0 else 1) \
			if _number_value(a) != null else null
	if _is_number(a) or _is_number(b):
		var na := _number_value(a)
		var nb := _number_value(b)
		if na != null and nb != null:
			return _compare_numbers(na, nb)
		return null
	if (a is String or a is StringName) \
			and (b is String or b is StringName):
		# Equal text first: naturalnocasecmp_to is not
		# reflexive for dot-only strings ("." vs "." reads
		# 1), so where(name, ">", ".") matched the "." row
		# and where(name, "<=", ".") dropped it.
		if str(a) == str(b): return 0
		var c := str(a).naturalnocasecmp_to(str(b))
		return c if c != 0 else str(a).casecmp_to(str(b))
	if a is bool and b is bool:
		return int(a) - int(b)
	if a is Vector2 and b is Vector2:
		var cx := _compare(a.x, b.x)
		return cx if cx != 0 else _compare(a.y, b.y)
	if a is Vector3 and b is Vector3:
		var cx := _compare(a.x, b.x)
		if cx != 0:
			return cx
		var cy := _compare(a.y, b.y)
		return cy if cy != 0 else _compare(a.z, b.z)
	if a is Color and b is Color:
		for pair in [[a.r, b.r], [a.g, b.g], [a.b, b.b], [a.a, b.a]]:
			var c := _compare(pair[0], pair[1])
			if c != 0:
				return c
		return 0
	if a is Dictionary and b is Dictionary \
			and a.size() == 2 and b.size() == 2 \
			and a.has("min") and a.has("max") \
			and b.has("min") and b.has("max"):
		# Random-range cells order by min, then max — the
		# structural entry order below sorts keys, so "max"
		# decided first and order_by / where > / min_of
		# ranked 2..3 before 0..9 while sorted_rows and
		# query_rows (DatumTable._compare_values, same shape
		# guard) rank by min. A range coerce refuses
		# (inverted, NaN bound) falls through to the
		# structural order, exactly as the table does.
		var ra := _range_bounds(a)
		var rb := _range_bounds(b)
		if ra != null and rb != null:
			var cmin: Variant = _compare(ra[0], rb[0])
			return cmin if int(cmin) != 0 \
				else _compare(ra[1], rb[1])
	if (a is Array and b is Array
			or a is Dictionary and b is Dictionary) \
			and depth < 128:
		if state.is_empty():
			state = {"pairs": [], "proven": {},
				"left": 100000, "taint": 0}
		for pair in state.pairs:
			if is_same(pair[0], a) and is_same(pair[1], b):
				state.taint = int(state.taint) + 1
				return 0
		var proven_bucket := DatumValue._pair_bucket(a) + "#" \
			+ DatumValue._pair_bucket(b)
		for pair in (state.proven as Dictionary).get(
				proven_bucket, []):
			if is_same(pair[0], a) and is_same(pair[1], b):
				return 0
		if int(state.left) <= 0:
			return null
		state.left = int(state.left) - 1
		var taint_before := int(state.taint)
		(state.pairs as Array).append([a, b])
		var result: Variant = -1 if a.size() < b.size() \
			else (1 if a.size() > b.size() else 0)
		if a is Array:
			for i in mini(a.size(), b.size()):
				var c: Variant = _compare(a[i], b[i],
					depth + 1, state)
				if c == null:
					result = null
					break
				if c != 0:
					result = c
					break
		else:
			# Struct/dict cells order structurally:
			# no dict order at all meant where("s", ">", ...)
			# matched nothing while compile_query's gt action
			# matched, and order_by fell to bounded text
			# (-10 after -2). Entries sort by key (value as
			# tiebreak, so 1/1.0 keys canonicalize), then
			# compare pair by pair; an incomparable key or
			# value is null, like every other pair here.
			var a_entries := _dict_entries(a, depth, state)
			var b_entries := _dict_entries(b, depth, state)
			if a_entries == null or b_entries == null:
				result = null
			else:
				for i in mini(a_entries.size(),
						b_entries.size()):
					var ck: Variant = _compare(
						a_entries[i][0], b_entries[i][0],
						depth + 1, state)
					var cv: Variant = _compare(
						a_entries[i][1], b_entries[i][1],
						depth + 1, state) \
						if ck != null and int(ck) == 0 \
						else ck
					if cv == null:
						result = null
						break
					if int(cv) != 0:
						result = cv
						break
		(state.pairs as Array).remove_at(
			(state.pairs as Array).size() - 1)
		if result != null and int(result) == 0 \
				and int(state.taint) == taint_before:
			DatumValue._pair_index_store(state.proven,
				proven_bucket, [a, b])
		return result
	return null

## [key, value] entries sorted by key then value, or null
## when two keys/values have no honest order. By index,
## never a[k]: hashing a cyclic container key errors.
static func _dict_entries(d: Dictionary, depth: int,
		state: Dictionary) -> Variant:
	var keys: Array = d.keys()
	var vals: Array = d.values()
	var entries: Array = []
	for i in keys.size():
		entries.append([keys[i], vals[i]])
	# Already key-ordered (the struct shape): one adjacent
	# scan instead of a sort_custom per comparison.
	var ordered := true
	for i in range(1, entries.size()):
		var ck0: Variant = _compare(entries[i - 1][0],
			entries[i][0], depth + 1, state)
		if ck0 == null:
			return null
		if int(ck0) > 0:
			ordered = false
			break
		if int(ck0) == 0:
			var cv0: Variant = _compare(entries[i - 1][1],
				entries[i][1], depth + 1, state)
			if cv0 == null:
				return null
			if int(cv0) > 0:
				ordered = false
				break
	if ordered:
		return entries
	var bad := [false]
	entries.sort_custom(func(x: Array, y: Array) -> bool:
		var ck: Variant = _compare(x[0], y[0], depth + 1, state)
		if ck == null:
			bad[0] = true
			return false
		if int(ck) != 0:
			return int(ck) < 0
		var cv: Variant = _compare(x[1], y[1], depth + 1, state)
		if cv == null:
			bad[0] = true
			return false
		return int(cv) < 0)
	return null if bad[0] else entries

## Total order for sorting: nulls first, then _compare, then a
## stable type rank + text for incomparable pairs. NaN is
## incomparable for where() (ordered ops against it are
## false, like null) but sorted_rows orders it before
## every number (_compare_numeric), so order_by must too:
## the text fallback put NaN last ascending and
## first descending, and a NaN component/field/element
## did the same to vector/struct/array cells.
static func _sort_compare(a: Variant, b: Variant) -> int:
	# Hot shapes first: sorting 20k int cells
	# ran _compare -> _number_value x2 ->
	# DatumTable._compare_numeric per comparison. These
	# agree with _compare exactly, NaN-first included;
	# int/float mixes keep the exact-compare path.
	if a is int and b is int:
		return -1 if a < b else (1 if a > b else 0)
	if a is float and b is float:
		if is_nan(a) or is_nan(b):
			return 0 if is_nan(a) and is_nan(b) \
				else (-1 if is_nan(a) else 1)
		return -1 if a < b else (1 if a > b else 0)
	if (a is String or a is StringName) \
			and (b is String or b is StringName):
		if str(a) == str(b): return 0  # dot-only text, see _compare
		var c := str(a).naturalnocasecmp_to(str(b))
		return c if c != 0 else str(a).casecmp_to(str(b))
	if a is bool and b is bool:
		return int(a) - int(b)
	if a == null or b == null:
		return 0 if a == null and b == null \
			else (-1 if a == null else 1)
	var c: Variant = _compare(a, b)
	if c != null:
		return int(c)
	var nan_c := _sort_compare_nan(a, b)
	if nan_c != null:
		return int(nan_c)
	# Incomparable pair: the table's own total order, so
	# order_by and sorted_rows can never disagree. The
	# old rank + bounded-text fallback here ranked an
	# array cell by its text ("[1, 2]" before "[true]"),
	# where sorted_rows compares element-wise by type
	# rank (null < bool < number < string), and gave
	# Dictionary its own rank below Vector/Color drafts
	# the table ranks beside it. Numeric-aware pairs
	# ("12" vs 5) never reach this: _compare decides
	# them above. _compare_values is cycle/budget
	# guarded and its text tail is bounded, like the
	# fallback it replaces.
	return DatumTable._compare_values(a, b)

## NaN placement for _sort_compare, or null when neither
## side carries one (the rank/text fallback then decides
## as before). Structural for vector/color/array/dict
## pairs so a NaN component orders like sorted_rows'
## _compare_values, without touching _compare itself:
## where() ordering against NaN stays false.
static func _sort_compare_nan(a: Variant,
		b: Variant) -> Variant:
	var a_nan := a is float and is_nan(a)
	var b_nan := b is float and is_nan(b)
	if a_nan or b_nan:
		if a_nan and b_nan:
			return 0
		var other: Variant = b if a_nan else a
		if other is int or other is float \
				or _number_value(other) != null:
			return -1 if a_nan else 1
		return null
	if not (DatumTable._contains_nan(a)
			or DatumTable._contains_nan(b)):
		return null
	if a is Vector2 and b is Vector2:
		var cx := _sort_compare(a.x, b.x)
		return cx if cx != 0 else _sort_compare(a.y, b.y)
	if a is Vector3 and b is Vector3:
		var cx := _sort_compare(a.x, b.x)
		if cx != 0: return cx
		var cy := _sort_compare(a.y, b.y)
		return cy if cy != 0 else _sort_compare(a.z, b.z)
	if a is Color and b is Color:
		for pair in [[a.r, b.r], [a.g, b.g],
				[a.b, b.b], [a.a, b.a]]:
			var cc := _sort_compare(pair[0], pair[1])
			if cc != 0: return cc
		return 0
	if a is Array and b is Array:
		if a.size() != b.size():
			return -1 if a.size() < b.size() else 1
		for i in a.size():
			var cc := _sort_compare(a[i], b[i])
			if cc != 0: return cc
		return 0
	if a is Dictionary and b is Dictionary:
		var a_entries: Variant = _dict_entries(a, 0, {})
		var b_entries: Variant = _dict_entries(b, 0, {})
		if a_entries == null or b_entries == null:
			return null
		if a_entries.size() != b_entries.size():
			return -1 if a_entries.size() \
				< b_entries.size() else 1
		for i in a_entries.size():
			var ck := _sort_compare(
				a_entries[i][0], b_entries[i][0])
			if ck != 0: return ck
			var cv := _sort_compare(
				a_entries[i][1], b_entries[i][1])
			if cv != 0: return cv
		return 0
	return null

## The table's own emptiness (DatumTable._is_empty_value), so
## where(empty) / aggregate count(column) agree with
## query_rows, column_stats and required validation:
## whitespace-only text and a cleared curve/gradient cell
## are empty, not filled.
static func _is_empty_cell(v: Variant) -> bool:
	return DatumTable._is_empty_value(v)

static func _truthy(v: Variant) -> bool:
	if v is bool: return v
	if v is int or v is float: return v != 0
	if v is String or v is StringName: return not str(v).is_empty()
	if v is Array or v is Dictionary: return not v.is_empty()
	return v != null

## Candidate index for a long where(in/not_in) list, built
## once per terminal instead of scanning every candidate
## for every row (2k rows x 2k candidates was ~36 s;
## compile_query already keyed its list). Equality here is
## not transitive around numeric strings (1 = "01" and
## 1 = "1", but "01" != "1"), so the index keeps three
## actions: num_cand (number and numeric-string candidates,
## consulted for number cells), num_real (real-number
## candidates only, consulted for numeric-string cells),
## and scalar (_key of string/bool/null/vector/color/inf
## candidates, exact-text for strings). NaN candidates
## never match and are dropped. Container/packed/Object
## candidates stay a scan list — only a container cell can
## equal them, and it scans just those.
static func _in_index(candidates: Array) -> Dictionary:
	var num_cand := {}
	var num_real := {}
	var scalar := {}
	var unindexed: Array = []
	for cand in candidates:
		if cand is int or (cand is float and is_finite(cand)):
			var bucket := DatumValue._number_bucket(cand)
			num_cand[bucket] = true
			num_real[bucket] = true
		elif cand is String or cand is StringName:
			var num := _number_value(cand)
			if num != null:
				num_cand[DatumValue._number_bucket(num)] = true
			scalar[_key(cand)] = true
		elif cand is Array or cand is Dictionary \
				or DatumTable._is_packed_array(cand) \
				or cand is Object:
			unindexed.append(cand)
		elif cand is float:
			if is_inf(cand):
				scalar[_key(cand)] = true
		else:
			scalar[_key(cand)] = true
	return {"num_cand": num_cand, "num_real": num_real,
		"scalar": scalar, "unindexed": unindexed}

static func _in_lookup(index: Dictionary, cell: Variant) -> bool:
	if cell is int or (cell is float and is_finite(cell)):
		return (index.num_cand as Dictionary).has(
			DatumValue._number_bucket(cell))
	if cell is String or cell is StringName:
		if (index.scalar as Dictionary).has(_key(cell)):
			return true
		var num := _number_value(cell)
		return num != null and (index.num_real as Dictionary) \
			.has(DatumValue._number_bucket(num))
	if cell is Array or cell is Dictionary \
			or DatumTable._is_packed_array(cell) \
			or cell is Object:
		for cand in index.unindexed:
			if _values_equal(cell, cand):
				return true
		return false
	if cell is float:
		return is_inf(cell) \
			and (index.scalar as Dictionary).has(_key(cell))
	return (index.scalar as Dictionary).has(_key(cell))

## True when the cell already reads as its column value
## (DatumTable._match_value's fast paths; kind is the
## _group_column_match kind, -1 = raw "id"/unknown), so
## canonicalizing it would return the same reading.
## Typed cells — the overwhelmingly common case — skip
## the coerce call.
static func _exact_kind(cell: Variant, kind: int) -> bool:
	match kind:
		-1: return true
		1: return cell is int
		2: return (cell is float and is_finite(cell)) \
			or (cell is int \
				and cell >= -9007199254740992 \
				and cell <= 9007199254740992)
			# _match_value converts an int cell in a float
			# column to float; past 2^53 that conversion
			# rounds (9007199254740993 -> ...992.0), so the
			# int is not the reading query_rows/find_rows/
			# sorted_rows/group_rows/column_stats use, and
			# calling it exact split one float value into
			# two distinct/group keys and flipped eq/gt.
		3: return cell is bool
		4: return cell is String
		5: return cell is Color
		6: return cell is Vector2
		7: return cell is Vector3
		8: return cell is String \
			and (cell as String).strip_edges() == cell
		9: return cell is StringName
		10: return cell is Dictionary \
			and (cell as Dictionary).size() == 2 \
			and (cell as Dictionary).get("min") is float \
			and (cell as Dictionary).get("max") is float
	return false

## A cell read as the column value it means, via the
## _group_column_match triple distinct/group keying uses
## (empty column = raw: "id" and unknown columns). Already
## exact container cells skip the coerce copy via the plan.
func _canonical_cell(cell: Variant, match: Array) -> Variant:
	if match.is_empty() \
			or (match[0] as Dictionary).is_empty():
		return cell
	if int(match[1]) > 0:
		return DatumTable._match_value(cell, match[0],
			int(match[1]))
	var plan: Array = match[2]
	if int(plan[0]) == 10 and cell is Array \
			and DatumTable._exact_array(cell, plan):
		return cell
	return DatumTable._match_value(cell, match[0], 0)

## True when the canonical reading decides nothing the
## raw reading did not (typed cells: canon is the cell),
## so _matches skips the second comparison — re-running
## contains() on the same string doubled its scan cost.
static func _same_reading(canon: Variant,
		cell: Variant) -> bool:
	if typeof(canon) != typeof(cell):
		return false
	if canon is Array or canon is Dictionary:
		return is_same(canon, cell)
	return canon == cell

## One where() condition against one cell. The cell reads
## both raw and as the column value it means (match is the
## _group_column_match triple): a draft "true"/1/"yes" in
## a bool column, "#ff0000" in a color column, " iron " in
## a ref column or "5;6" in an array column matches the
## typed value, as query_rows / find_rows / distinct /
## group_by already read it — where() alone compared the
## stored shape, so those rows were invisible to it. The
## comparison value arrives already coerced to the column
## type (_coerced_where_value, the query_rows rule), and
## the cell canonicalizes only when the raw reading does
## not already decide, so typed cells pay no coerce.
func _matches(cell: Variant, op: String, value: Variant,
		in_index: Dictionary = {},
		match: Array = []) -> bool:
	# A stored null only equals null (the query_rows /
	# find_rows rule): canonicalizing it first read it as
	# the empty value of a string/array/ref column, so
	# name = "" matched the null row and name != "" dropped
	# it, while every other type kept it apart. A missing
	# cell never reaches here as null — it reads as its
	# column default before matching.
	if cell == null:
		match op:
			"=": return value == null
			"!=": return value != null
			"in": return _in(cell, value, in_index)
			"not_in": return not _in(cell, value, in_index)
			"empty": return true
			"not_empty": return false
			_: return false
	# Hot shape: same-type numbers compare directly
	# (NaN float comparisons are false / != true,
	# exactly the _values_equal / _compare verdicts);
	# int/float mixes keep the exact-compare path. The
	# canonical reading of a numeric cell against a
	# same-type numeric value never flips these.
	if (cell is int and value is int) \
			or (cell is float and value is float):
		match op:
			"=": return cell == value
			"!=": return cell != value
			">": return cell > value
			">=": return cell >= value
			"<": return cell < value
			"<=": return cell <= value
	var kind := int(match[1]) if match.size() > 1 else -1
	match op:
		"=":
			if _values_equal(cell, value):
				return true
			if _exact_kind(cell, kind):
				return false
			var canon: Variant = _canonical_cell(cell, match)
			return not _same_reading(canon, cell) \
				and _values_equal(canon, value)
		"!=":
			return not _matches(cell, "=", value,
				in_index, match)
		">", ">=", "<", "<=":
			# A ref/path draft (" oak ") is comparable raw —
			# both sides are strings — so the incomparable
			# fallback below never canonicalized it: the cell
			# was == "oak" and < "oak" at once, and gte
			# dropped a row eq kept (query_rows and order_by
			# already read the stripped ref). Canonicalize
			# that kind up front; other drafts only differ
			# from raw where raw is incomparable or already
			# reads as the value it means (numeric text).
			# A big int draft in a float column is the same
			# shape: comparable raw, but _match_value rounds
			# it to the float it means past 2^53, so raw
			# gt/lt disagreed with eq and with query_rows.
			# Enum cells order by option rank on their
			# canonical reading ("EPIC" is epic, mythic
			# drafts after every option): text order made
			# rarity > "rare" match nothing. A non-text
			# side falls through to the general compare.
			var ranks: Dictionary = match[3] \
				if match.size() > 3 and match[3] is Dictionary \
				else {}
			var c: Variant = DatumTable._enum_order_compare(
				_canonical_cell(cell, match), value, ranks) \
				if not ranks.is_empty() else null
			if c == null:
				# A container draft is comparable raw
				# too - ["1", 2] < ["iron"] as text -
				# so the raw reading decided and split
				# rows whose canonical cells are one
				# value ([1, 2] from ["1", 2], "1;2"
				# and [1, 2] ordered differently against
				# an un-coercible container value).
				# Canonicalize container cells up front,
				# as contains() already does; order_by /
				# distinct / group_by read them that way.
				var container := kind == 0 \
					and match.size() > 0 \
					and not (match[0] as Dictionary).is_empty()
				c = _compare(
					_canonical_cell(cell, match), value) \
					if (kind == 8 or container \
						or (kind == 2 and cell is int)) \
						and not _exact_kind(cell, kind) \
					else _compare(cell, value)
			if c == null and not _exact_kind(cell, kind):
				var canon: Variant = _canonical_cell(
					cell, match)
				if not _same_reading(canon, cell):
					c = _compare(canon, value)
			if c == null:
				return false
			match op:
				">": return int(c) > 0
				">=": return int(c) >= 0
				"<": return int(c) < 0
				"<=": return int(c) <= 0
		"contains":
			if kind == 0 and match.size() > 0 \
					and not (match[0] as Dictionary).is_empty():
				# Container column (array/struct): membership
				# in the value the draft cell means, never a
				# substring of its shorthand text — "fir" is
				# not in "fire;ice", "fire" is. An un-coercible
				# draft stays text and matches nothing here.
				var ccanon: Variant = _canonical_cell(cell, match)
				return (ccanon is Array or ccanon is Dictionary) \
					and _contains(ccanon, value)
			if _contains(cell, value):
				return true
			if _exact_kind(cell, kind):
				return false
			var canon: Variant = _canonical_cell(cell, match)
			return not _same_reading(canon, cell) \
				and _contains(canon, value)
		"in", "not_in":
			var found := _in(cell, value, in_index)
			if not found and not _exact_kind(cell, kind):
				var canon: Variant = _canonical_cell(
					cell, match)
				found = not _same_reading(canon, cell) \
					and _in(canon, value, in_index)
			return found if op == "in" else not found
		"empty":
			return _is_empty_cell(cell)
		"not_empty":
			return not _is_empty_cell(cell)
	return false

func _in(cell: Variant, value: Variant,
		in_index: Dictionary) -> bool:
	if not in_index.is_empty():
		return _in_lookup(in_index, cell)
	for candidate in value:
		if _values_equal(cell, candidate):
			return true
	return false

func _contains(cell: Variant, value: Variant) -> bool:
	if (cell is String or cell is StringName) \
			and (value is String or value is StringName):
		return str(cell).contains(str(value))
	if cell is Array:
		for item in cell:
			if _values_equal(item, value):
				return true
		return false
	if cell is Dictionary:
		# Hash probes only for small scalar candidates,
		# and the text-spelling probe only for numbers:
		# cell.has(str(value)) stringified a huge
		# Array/packed candidate once per row (25 s for
		# 50 rows), and for bool/null/inf/NaN it matched
		# the text keys "true"/"<null>"/"inf"/"nan" that
		# equality itself refuses. The key loop below
		# decides everything the probes skip.
		if value == null or value is bool or value is int \
				or value is float or value is Vector2 \
				or value is Vector3 or value is Color \
				or ((value is String
				or value is StringName)
				and str(value).length() <= 1024):
			if cell.has(value):
				return true
			if (value is int or (value is float
					and is_finite(value))) \
					and cell.has(str(value)):
				return true
		# Numeric keys by any numeric spelling, like
		# equality: {1: "x"} contains "1" and 1.0.
		for key in cell:
			if _values_equal(key, value):
				return true
		return false
	return false

## Dedupe / group key with the same semantics as equality.
## Every part is length-prefixed and floats ride at full
## precision (var_to_str, not str): a plain join let
## ["a,str:b"] forge ["a", "b"], {1: "x"} forge {"1": "x"},
## and 0.3 merge with 0.30000000000000004 because both print
## as "0.3" — distinct/group then silently merged rows.
static func _key(v: Variant, depth: int = 0,
		state: Dictionary = {}) -> String:
	if v == null:
		return "null"
	if v is bool:
		return "bool:true" if v else "bool:false"
	if v is int:
		return "num:%d" % v
	if v is float:
		if is_nan(v):
			return "num:nan"
		if v == floor(v) and absf(v) < 9223372036854775808.0:
			return "num:%d" % int(v)
		return "num:%s" % var_to_str(v)
	if v is String or v is StringName:
		var text := str(v)
		# A huge text cell keyed verbatim copied itself into
		# every distinct/group key (and the Dictionary hash
		# of it); digest past a few KB, length kept so the
		# digest form cannot be forged by a short string.
		if text.length() > 4096:
			return "str:%d:sha256:%s" % [text.length(),
				text.sha256_text()]
		return "str:%d:%s" % [text.length(), text]
	if v is Vector2:
		return "vec2:%s,%s" % [var_to_str(v.x), var_to_str(v.y)]
	if v is Vector3:
		return "vec3:%s,%s,%s" % [var_to_str(v.x),
			var_to_str(v.y), var_to_str(v.z)]
	if v is Color:
		return "color:%s,%s,%s,%s" % [var_to_str(v.r),
			var_to_str(v.g), var_to_str(v.b), var_to_str(v.a)]
	if DatumTable._is_packed_array(v):
		# var_to_str built a megabyte key for a packed cell
		# (12 MB / 1.7 s at 4 MB of bytes); digest the bytes
		# instead, type and size kept apart.
		return "packed%d:%d:%s" % [typeof(v), v.size(),
			DatumTable._packed_digest(v)]
	if v is Array or v is Dictionary:
		# Ancestors + a shared-substructure budget, like
		# _semantic_key: the old depth cap fell through to
		# var_to_str, so a cyclic cell printed a recursion
		# ERROR and keyed by a kilobyte expansion, and a
		# shared-substructure DAG expanded once per path.
		# The budget counts container objects met AGAIN,
		# not distinct containers: counting every
		# container merged two 3,000-struct cells differing
		# only in the tail into one distinct/group key.
		# Past the budget/depth the marker is size-tagged.
		if state.is_empty():
			state = {"ancestors": [], "left": 4096,
				"visited": {}}
		for anc in state.ancestors:
			if is_same(v, anc):
				return "%s:circular:%d" % [
					"arr" if v is Array else "dict", v.size()]
		if depth >= 256:
			return "%s:truncated:%d" % [
				"arr" if v is Array else "dict", v.size()]
		if DatumValue._seen_before(state.visited, v):
			if int(state.left) <= 0:
				return "%s:truncated:%d" % [
					"arr" if v is Array else "dict", v.size()]
			state.left = int(state.left) - 1
		(state.ancestors as Array).append(v)
		var parts: Array = []
		if v is Array:
			for item in v:
				var part := _key(item, depth + 1, state)
				parts.append("%d:%s" % [part.length(), part])
			(state.ancestors as Array).remove_at(
				(state.ancestors as Array).size() - 1)
			return "arr:%d:[%s]" % [v.size(), ",".join(parts)]
		# By index, never v[k]: hashing a container key that
		# turned cyclic after insertion prints a
		# recursive_hash ERROR (or script-errors on lookup).
		var d_keys: Array = (v as Dictionary).keys()
		var d_vals: Array = (v as Dictionary).values()
		for i in d_keys.size():
			var part := _key(d_keys[i], depth + 1, state) + "=" \
				+ _key(d_vals[i], depth + 1, state)
			parts.append("%d:%s" % [part.length(), part])
		(state.ancestors as Array).remove_at(
			(state.ancestors as Array).size() - 1)
		parts.sort()
		return "dict:%d:{%s}" % [v.size(), ",".join(parts)]
	return "%s:%s" % [type_string(typeof(v)), var_to_str(v)]

# --- Execution ------------------------------------------------------------

## Matching stored rows as {entries, views} — entries are
## [raw row, materialized-or-null] in table order, where
## applied, distinct/order/limit/offset/select/join/group
## not yet. {} when the query has errors. limit_entries
## >= 0 stops the scan once that many rows match (first /
## limit / exists without order or distinct must not pay
## for — or invoke predicates on — the whole table).
## Filter on the stored rows and materialize only matches:
## all_rows() deep-copies every row up front, which made a
## selective where()/count() over 50k rows pay for 50k row
## Dictionaries to return a handful. A condition cell reads
## exactly as _row_dict would present it (stored value, else
## the column default view; "id" is the row id text), and a
## callable condition materializes its row on demand.
## count()/exists()/ids()/all()/first() ride the entries
## directly when no order/distinct forces materialization
## (count() deep-copied every matching row).
func _filter_entries(limit_entries: int = -1) -> Dictionary:
	if not errors().is_empty():
		return {}
	var views := _table._column_views()
	var view_names: Array = views[0]
	var view_defaults: Array = views[1]
	# Condition fields resolved once into parallel arrays: the row loop
	# would otherwise re-read kind/column/op/value out of each condition
	# Dictionary (and allocate an empty materialized Dictionary) for every
	# row.
	var cond_kinds: Array = []
	var cond_columns: Array = []
	var cond_ops: Array = []
	var cond_values: Array = []
	var cond_defaults: Array = []
	var cond_callables: Array = []
	var cond_matches: Array = []
	var in_indexes: Array = []
	for cond in _conditions:
		cond_kinds.append(str(cond.kind))
		cond_columns.append(str(cond.get("column", "")))
		cond_ops.append(str(cond.get("op", "")))
		cond_values.append(_coerced_where_value(cond)
			if cond.kind == "where"
			else cond.get("value"))
		cond_callables.append(cond.get("callable"))
		# Draft-cell canonicalization triple, resolved once
		# per condition (see _matches); callable conditions
		# and "id" read raw.
		cond_matches.append(_group_column_match(
			str(cond.get("column", "")))
			if cond.kind == "where" else [])
		var at := view_names.find(str(cond.get("column", "")))
		cond_defaults.append(view_defaults[at] \
			if at >= 0 else null)
		if cond.kind == "where" \
				and str(cond.op) in ["in", "not_in"] \
				and cond_values[cond_values.size() - 1] \
					is Array \
				and (cond_values[cond_values.size() - 1]
					as Array).size() > 8:
			in_indexes.append(_in_index(
				cond_values[cond_values.size() - 1]))
		else:
			in_indexes.append({})
	var entries: Array = []
	# Snapshot: a where_callable predicate that adds/removes
	# rows while it runs shifted the live Array under the
	# iterator and silently skipped rows. Every row present
	# at the call is judged exactly once.
	for r in _table.rows.duplicate():
		if not (r is Dictionary):
			continue
		# A corrupt (non-Dictionary) values payload is
		# excluded, like every stats API: reading it as
		# all-defaults invented a phantom row.
		if DatumTable._values_corrupt(r):
			continue
		var vals: Variant = (r as Dictionary).get("values", {})
		var materialized: Variant = null
		var ok := true
		for ci in cond_kinds.size():
			if cond_kinds[ci] == "callable":
				if materialized == null:
					materialized = _table._row_dict(r, views)
				var verdict: Variant = \
					(cond_callables[ci] as Callable) \
					.call((materialized as Dictionary) \
						.duplicate(true))
				if not _truthy(verdict):
					ok = false
					break
			else:
				var column: String = cond_columns[ci]
				var cell: Variant
				if column == "id":
					cell = DatumTable._name_text(
						(r as Dictionary).get("id", ""))
				elif vals is Dictionary \
						and (vals as Dictionary).has(column):
					cell = (vals as Dictionary)[column]
				else:
					cell = cond_defaults[ci]
				if not _matches(cell, cond_ops[ci],
						cond_values[ci], in_indexes[ci],
						cond_matches[ci]):
					ok = false
					break
		if ok:
			entries.append([r, materialized])
			if limit_entries >= 0 \
					and entries.size() >= limit_entries:
				break
	return {"entries": entries, "views": views}

## How many entries a windowed terminal must scan for:
## offset + limit, capped at the table size without ever
## overflowing int64; -1 when there is no limit.
func _entries_wanted() -> int:
	if _limit < 0:
		return -1
	var rows_total := _table.rows.size() if _table else 0
	if _limit >= rows_total or _offset >= rows_total:
		return rows_total
	return mini(rows_total, _offset + _limit)

func _entry_row(entry: Array, views: Array) -> Dictionary:
	return entry[1] if entry[1] is Dictionary \
		and not (entry[1] as Dictionary).is_empty() \
		else _table._row_dict(entry[0], views)

## One cell of a filter entry exactly as the
## materialized row reads it (stored raw, else the
## column default view; "id" is the row id), without
## building the row Dictionary.
func _entry_cell(entry: Array, views: Array,
		column: String) -> Variant:
	var r: Dictionary = entry[0]
	if column == "id":
		return DatumTable._name_text(r.get("id", ""))
	var vals: Variant = r.get("values", {})
	if vals is Dictionary and (vals as Dictionary).has(column):
		return (vals as Dictionary)[column]
	var at := (views[0] as Array).find(column)
	return (views[1] as Array)[at] if at >= 0 else null

## [column Dictionary, _match_kind, _exact_plan, enum
## option ranks] for distinct/group keying; an empty
## column Dictionary keys raw: "id" (row ids are text,
## "05" is not the 5 id) and an unknown column. Container
## columns (array/struct/curve/gradient) carry kind 0 with
## their exact plan, so draft cells key by the value they
## mean, like scalar drafts. Ranks are {} except on an
## enum column, where ordered reads (where > / order_by /
## min/max) rank by option order, not spelling.
func _group_column_match(column: String) -> Array:
	if column == "id" or _table == null:
		return [{}, 0, [0, null, null], {}]
	var col := _table._live_column(column)
	if col.is_empty():
		return [{}, 0, [0, null, null], {}]
	return [col, DatumTable._match_kind(col),
		DatumTable._exact_plan(col),
		DatumTable._enum_option_ranks(col)]

## Distinct/group key for one entry's cell, as
## [dictionary, key] into the caller's scalar/other pair,
## read as the column value it means (as group_stats/pivot
## key): a draft "5" in an int column joins the 5 group
## instead of forming its own, a draft "#ff0000" the red
## group, and a draft ["5"] / "5;6" in an array(int)
## column (or a struct/gradient draft) the canonical
## container's group — keying containers by stored shape
## split those into one group per spelling while
## group_stats merged them. Canonical scalars and
## Color/Vector/Array values key by themselves (a hash
## lookup, not a built key string per row); un-coercible
## drafts and Dictionary cells keep semantic _key strings
## in the other dictionary, so they cannot collide with a
## scalar spelling them. Two stored strings stay
## text-distinct ("01" is not "1" in a string column).
## The third element is the canonical value itself, the
## representative values()/group_by hand back (as
## group_rows/group_stats/pivot do): returning the first
## row's raw draft gave [9223372036854775807, "5"] for a
## float column whose groups are 2^63.0 and 5.0, and
## re-reading the cell for it canonicalized twice.
func _group_key(entry: Array, views: Array,
		column: String, match: Array,
		by_scalar: Dictionary, by_other: Dictionary) -> Array:
	var cell: Variant = _entry_cell(entry, views, column)
	if (match[0] as Dictionary).is_empty():
		# "id" / unknown column: raw, as before.
		if cell is bool or cell is int or cell is float \
				or cell is String or cell is StringName:
			return [by_scalar, DatumTable._scalar_key(cell), cell]
		return [by_other, _key(cell), cell]
	# Typed scalar cells (the stored shape) key inline:
	# _canonical_keyed + _scalar_key were two helper calls
	# plus a result Array for every row of a distinct /
	# group / values scan, only to hand the cell back.
	# Each branch returns exactly the [dictionary, key,
	# value] the general path below produces for that
	# cell — enum only in-options (an out-of-options
	# draft keys semantically in by_other), a float
	# column's int cell canonicalising to that float with
	# _scalar_key's integral-float key (past 2^53 the
	# rounded float, at 2^63 the float itself). Drafts
	# and containers keep the general path.
	var plan: Array = match[2]
	match int(plan[0]):
		1, 5:
			if cell is String and (int(plan[0]) == 1
					or (plan[1] as Dictionary).is_empty()
					or (plan[1] as Dictionary).has(cell)):
				return [by_scalar, cell, cell]
		2:
			if cell is int:
				return [by_scalar, cell, cell]
		3:
			if cell is float and is_finite(cell):
				var fkey: Variant = int(cell) \
					if cell == floor(cell) \
						and cell >= -9223372036854775808.0 \
						and cell < 9223372036854775808.0 \
					else cell
				return [by_scalar, fkey, cell]
			if cell is int:
				var fv := float(cell)
				var ikey: Variant = int(fv) \
					if fv < 9223372036854775808.0 else fv
				return [by_scalar, ikey, fv]
		4:
			if cell is bool:
				return [by_scalar, cell, cell]
		11:
			if cell is StringName:
				return [by_scalar, cell, cell]
	var canon := DatumTable._canonical_keyed(cell, match[0],
		match[2])
	var v: Variant = canon[0]
	if v is bool or v is int or v is float \
			or v is String or v is StringName:
		return [by_scalar, DatumTable._scalar_key(v), v]
	if bool(canon[1]) and (v is Color or v is Vector2 \
			or v is Vector3 or v is Array
			or v is Dictionary):
		return [by_other, v, v]
	return [by_other, _key(v), v]

## Entries in order_by order. A single key whose cells
## are all one kind (int / float / bool / string /
## Vector2 / Vector3 / Color / random_range —
## the typed-column shape) sorts through DatumTable's native
## decorated sort, whose order is exactly _sort_compare's
## for those kinds (natural string order, NaN before the
## numbers, equals in table order both directions); the
## GDScript comparator lambda cost ~1 s on 20k string
## rows where the native key sort costs a fraction.
## Mixed/draft/container cells and multi-key orders keep
## the _sort_compare comparator. Sort keys read as the
## column value they mean (_canonical_cell), like
## sorted_rows: a "true"/1 bool draft sorts with the
## trues and a "#ff0000" color draft with the reds,
## where raw keys interleaved them by stored type.
func _ordered_entries(entries: Array, views: Array) -> Array:
	if _order.size() == 1 and not entries.is_empty():
		var column := str(_order[0].column)
		var match := _group_column_match(column)
		var kind := -1
		var decorated: Array = []
		var homogeneous := true
		var mkind := int(match[1])
		for i in entries.size():
			var raw_cell: Variant = _entry_cell(
				entries[i], views, column)
			var cell: Variant = raw_cell \
				if _exact_kind(raw_cell, mkind) \
				else _canonical_cell(raw_cell, match)
			var k := 0 if cell is int \
				else 1 if cell is float \
				else 2 if cell is bool \
				else 3 if cell is String \
					or cell is StringName \
				else 4 if cell is Vector2 \
				else 5 if cell is Vector3 \
				else 6 if cell is Color \
				else 7 if DatumTable._range_sort_key(cell) else -1
			if k < 0 or (kind >= 0 and k != kind):
				homogeneous = false
				break
			kind = k
			decorated.append([cell, i, entries[i]])
		if homogeneous:
			DatumTable._sort_decorated(decorated,
				not bool(_order[0].descending), match[3])
			return decorated.map(
				func(d: Array) -> Variant: return d[2])
	var decorated2: Array = []
	var descending: Array = []
	var matches: Array = []
	for spec in _order:
		descending.append(bool(spec.descending))
		matches.append(_group_column_match(
			str(spec.column)))
	for i in entries.size():
		var keys: Array = []
		for k in _order.size():
			var raw_key: Variant = _entry_cell(
				entries[i], views,
				str(_order[k].column))
			keys.append(raw_key if _exact_kind(raw_key,
					int(matches[k][1]))
				else _canonical_cell(raw_key,
					matches[k]))
		decorated2.append([entries[i], i, keys])
	decorated2.sort_custom(func(a: Array, b: Array) -> bool:
		var akeys: Array = a[2]
		var bkeys: Array = b[2]
		for k in akeys.size():
			var ec: Variant = DatumTable._enum_order_compare(
				akeys[k], bkeys[k], matches[k][3])
			var c := int(ec) if ec != null \
				else _sort_compare(akeys[k], bkeys[k])
			if c != 0:
				return c > 0 if bool(descending[k]) else c < 0
		return int(a[1]) < int(b[1]))
	return decorated2.map(
		func(pair: Array) -> Variant: return pair[0])

## Matching filter entries: where + order + distinct
## applied, limit / offset / select / join / group not
## yet, and NO row materialization — ordered
## ids() over 20k rows deep-copied every row just to
## sort by one column and keep five. {} when the query
## has errors. Sort keys and distinct keys read the
## same cells _matched_rows() sorted by.
func _matched_entries(apply_order: bool = true) -> Dictionary:
	var filtered := _filter_entries()
	if filtered.is_empty():
		return {}
	var views: Array = filtered.views
	var entries: Array = filtered.entries
	if apply_order and not _order.is_empty():
		entries = _ordered_entries(entries, views)
	# Distinct after order, as documented: the row kept
	# per value is the ordered-first (order_by damage
	# desc + distinct rarity keeps the strongest rare),
	# not the table-first the pre-sort pass kept.
	if _distinct_col != "":
		var match := _group_column_match(_distinct_col)
		var seen_scalar := {}
		var seen_other := {}
		var kept: Array = []
		for entry in entries:
			var keyed := _group_key(entry, views,
				_distinct_col, match, seen_scalar, seen_other)
			var seen: Dictionary = keyed[0]
			if not seen.has(keyed[1]):
				seen[keyed[1]] = true
				kept.append(entry)
		entries = kept
	return {"entries": entries, "views": views}

## Matching full row dicts: where + distinct + order
## applied, limit / offset / select / join / group not
## yet. [] when the query has errors.
func _matched_rows() -> Array:
	var matched := _matched_entries()
	if matched.is_empty():
		return []
	var views: Array = matched.views
	var rows: Array = []
	for entry in matched.entries:
		rows.append(_entry_row(entry, views))
	return rows

func _window(rows: Array) -> Array:
	var start := mini(_offset, rows.size())
	var end := rows.size()
	if _limit >= 0:
		# start + _limit overflowed int64 for limit(int64-max)
		# with an offset: engine slice ERROR, empty result.
		end = rows.size() if _limit >= rows.size() - start \
			else start + _limit
	return rows.slice(start, end)

## Join plans for one terminal: per join, [column, prefix+"id", other,
## fields, prefixed fields, views, joined-row cache]. _project would
## otherwise re-derive all of it per row — a coerce() result Dictionary for
## the ref cell, get_row()'s schema scan and default views, and
## column_names() plus the prefix concatenations for the joined table — so
## joining 5,000 item rows against 500 weapons would cost ~4x the plain
## all(). Plans are built once per terminal (batch terminals pass theirs in;
## a single-row terminal builds its own) and a joined row is read once per
## distinct ref in that terminal. The cache holds a prototype: container
## fields are copied per output row, so rows stay independent, as a fresh
## get_row() per row would.
func _join_plans() -> Array:
	var plans: Array = []
	for join in _joins:
		var other: DatumTable = join.other
		var prefix := str(join.prefix)
		var fields: Array = other.column_names()
		var prefixed: Array = []
		for field in fields:
			prefixed.append(prefix + str(field))
		plans.append([str(join.column), prefix + "id", other,
			fields, prefixed, other._column_views(), {}])
	return plans

## The row id a ref cell names, exactly as resolve_ref
## reads it (DatumTable.coerce ref semantics): " 5 ", &"5", 5
## and 5.0 all name row "5", anything else names nothing.
## The typed forms spell it inline; the rest still go
## through coerce so the two can never drift.
static func _ref_id(ref: Variant) -> String:
	if ref == null:
		return ""
	if ref is String or ref is StringName:
		return str(ref).strip_edges()
	if ref is int:
		return str(ref)
	if ref is float and is_finite(ref) \
			and ref == floor(ref) \
			and absf(ref) < 9223372036854775808.0:
		return str(int(ref))
	var cres := DatumTable.coerce(ref, {"type": "ref"})
	return str(cres.value) if cres.ok else ""

func _project(row: Dictionary, plans: Array = []) -> Dictionary:
	var out := {}
	if _select.is_empty():
		out = row.duplicate()
	else:
		out["id"] = row.get("id", "")
		for column in _select:
			if str(column) != "id":
				out[column] = row.get(column)
	if plans.is_empty() and not _joins.is_empty():
		plans = _join_plans()
	for plan in plans:
		var other: DatumTable = plan[2]
		var ref_id := _ref_id(row.get(plan[0]))
		var cache: Dictionary = plan[6]
		var joined: Dictionary
		if cache.has(ref_id):
			joined = cache[ref_id]
		else:
			var raw: Dictionary = other._lookup_row_ci(ref_id) \
				if ref_id != "" else {}
			joined = other._row_dict(raw, plan[5]) \
				if not raw.is_empty() else {}
			cache[ref_id] = joined
		out[plan[1]] = str(joined.get("id", ref_id))
		var fields: Array = plan[3]
		var prefixed: Array = plan[4]
		for i in fields.size():
			var v: Variant = joined.get(fields[i], null)
			out[prefixed[i]] = DatumTable._deep_copy(v) \
				if v is Array or v is Dictionary else v
	return out

## Every matching row as a Dictionary (with "id"), after
## where / distinct / order / offset / limit / select /
## join_ref. With group_by(): group rows instead (see there).
func all() -> Array:
	_clear_terminal_errors()
	if _group_col != "":
		return _window(_group_rows([{"name": "count",
			"func": "count", "column": ""}]))
	var out: Array = []
	if _order.is_empty() and _distinct_col == "":
		# Windowed scan: a limit stops the filter (and its
		# predicates) instead of materializing every match.
		var filtered := _filter_entries(_entries_wanted())
		if filtered.is_empty():
			return out
		var plans := _join_plans()
		for entry in _window(filtered.entries):
			out.append(_project(_entry_row(entry,
				filtered.views), plans))
		return out
	var matched := _matched_entries()
	if matched.is_empty():
		return out
	var plans := _join_plans()
	for entry in _window(matched.entries):
		out.append(_project(_entry_row(entry,
			matched.views), plans))
	return out

## First matching row ({} when none). Respects order, offset
## and limit; with group_by() it is the first group row.
func first() -> Dictionary:
	if _group_col == "" and _order.is_empty() \
			and _distinct_col == "":
		_clear_terminal_errors()
		if _limit == 0:
			return {}
		var rows_total := _table.rows.size() if _table else 0
		var want := rows_total if _offset >= rows_total \
			else mini(rows_total, _offset + 1)
		var filtered := _filter_entries(want)
		if filtered.is_empty() \
				or (filtered.entries as Array).size() <= _offset:
			return {}
		return _project(_entry_row(
			filtered.entries[_offset], filtered.views))
	if _group_col != "":
		var grows := all()
		return grows[0] if not grows.is_empty() else {}
	_clear_terminal_errors()
	if _limit == 0:
		return {}
	var matched := _matched_entries()
	if matched.is_empty():
		return {}
	var window := _window(matched.entries)
	return _project(_entry_row(window[0], matched.views)) \
		if not window.is_empty() else {}

## How many rows match where / distinct — limit, offset,
## order, select and joins do not shrink it. With group_by()
## it is the number of groups.
func count() -> int:
	_clear_terminal_errors()
	if _group_col != "":
		if not errors().is_empty():
			return 0
		# all()/first() refuse group_by("count"/"ids") by name (the group
		# row's own fields would overwrite the group value);
		# count()/exists() would otherwise answer anyway, so exists() would
		# be true while first() would be {} and all() []. Every grouped
		# terminal refuses the same way; a renamed aggregate() over a
		# "count" group stays legal (it builds its own outputs).
		if _group_col == "count" or _group_col == "ids":
			_add_terminal_error(
				("DatumQuery: group_by('ids') cannot build group rows: the group row's own 'ids' field would overwrite the group value; rename the column"
				if _group_col == "ids" else
				"DatumQuery: group_by('count') cannot build group rows: the group row's own 'count' field would overwrite the group value; rename the column or use aggregate() with a renamed output"))
			return 0
		# Order cannot change how many groups exist;
		# sorting 20k rows to count 100 groups was pure
		# waste on an ordered grouped count.
		var grouped := _matched_entries(false)
		if grouped.is_empty():
			return 0
		var match := _group_column_match(_group_col)
		var seen_scalar := {}
		var seen_other := {}
		for entry in grouped.entries:
			var keyed := _group_key(entry, grouped.views,
				_group_col, match, seen_scalar, seen_other)
			(keyed[0] as Dictionary)[keyed[1]] = true
		return seen_scalar.size() + seen_other.size()
	if _distinct_col == "":
		var filtered := _filter_entries()
		return (filtered.entries as Array).size() \
			if not filtered.is_empty() else 0
	var matched := _matched_entries()
	return (matched.entries as Array).size() \
		if not matched.is_empty() else 0

func exists() -> bool:
	if _group_col == "" and _distinct_col == "":
		_clear_terminal_errors()
		var filtered := _filter_entries(1)
		return not filtered.is_empty() \
			and not (filtered.entries as Array).is_empty()
	return count() > 0

## Matching row ids, in result order (offset / limit apply).
## group_by / select / join_ref do not change the ids.
func ids() -> Array:
	_clear_terminal_errors()
	var out: Array = []
	if _order.is_empty() and _distinct_col == "":
		var filtered := _filter_entries(_entries_wanted())
		if filtered.is_empty():
			return out
		for entry in _window(filtered.entries):
			out.append(DatumTable._name_text(
				(entry[0] as Dictionary).get("id", "")))
		return out
	var matched := _matched_entries()
	if matched.is_empty():
		return out
	for entry in _window(matched.entries):
		out.append(DatumTable._name_text(
			(entry[0] as Dictionary).get("id", "")))
	return out

## Distinct values of a column among matching rows, in
## first-appearance (result) order. values() with no argument
## uses the distinct() column. Limit / offset do not apply.
func values(column: String = "") -> Array:
	_clear_terminal_errors()
	var shown := column if column != "" else _distinct_col
	if shown == "":
		_add_terminal_error("DatumQuery: values() needs a column (or distinct(column) first)")
		return []
	var err := _column_error(shown, "values()")
	if err != "":
		_add_terminal_error(err, shown)
		return []
	var matched := _matched_entries()
	if matched.is_empty():
		return []
	var match := _group_column_match(shown)
	var seen_scalar := {}
	var seen_other := {}
	var out: Array = []
	for entry in matched.entries:
		var keyed := _group_key(entry, matched.views,
			shown, match, seen_scalar, seen_other)
		var seen: Dictionary = keyed[0]
		if not seen.has(keyed[1]):
			seen[keyed[1]] = true
			var value: Variant = keyed[2]
			out.append(DatumTable._deep_copy(value)
				if value is Array or value is Dictionary
				else value)
	return out

# --- Aggregates -------------------------------------------------------------

## Parse an aggregate spec into [{name, func, column}] or name
## the problem. Spec forms per output name:
## "count" | ["sum", "damage"] | {func: "avg", column: "hp"}
## count may name a column (counts non-empty cells); sum / avg
## / min / max must.
func _parse_aggregate_spec(spec: Dictionary) -> Dictionary:
	var parsed: Array = []
	var effective: Dictionary = spec
	if effective.is_empty():
		effective = {"count": "count"}
	for output in effective:
		if not (output is String or output is StringName) \
				or str(output) == "":
			return {"ok": false,
				"error": "DatumQuery: aggregate() output name %s is not a name" % _describe(output),
				"parsed": []}
		var name := str(output)
		if _group_col != "" and (name == _group_col or name == "ids"):
			return {"ok": false,
				"error": "DatumQuery: aggregate() output '%s' collides with the group row's own '%s' field" % [name, name],
				"parsed": []}
		var entry: Variant = effective[output]
		var func_name := ""
		var column := ""
		if entry is String or entry is StringName:
			func_name = str(entry)
		elif entry is Array:
			if entry.size() < 1 or entry.size() > 2 \
					or not (entry[0] is String or entry[0] is StringName):
				return {"ok": false,
					"error": "DatumQuery: aggregate() '%s' must be [func, column], got %s" % [name, _describe(entry)],
					"parsed": []}
			func_name = str(entry[0])
			if entry.size() == 2:
				if not (entry[1] is String or entry[1] is StringName):
					return {"ok": false,
						"error": "DatumQuery: aggregate() '%s' column %s is not a column name" % [name, _describe(entry[1])],
						"parsed": []}
				column = str(entry[1])
		elif entry is Dictionary:
			for key in entry:
				if str(key) not in ["func", "agg", "column"]:
					return {"ok": false,
						"error": "DatumQuery: aggregate() '%s' has unknown key '%s' (use func/column)" % [name, str(key)],
						"parsed": []}
			for key in ["func", "agg", "column"]:
				if entry.has(key) and not (entry[key] is String
						or entry[key] is StringName):
					return {"ok": false,
						"error": "DatumQuery: aggregate() '%s' %s is not a string: %s" % [name, key, _describe(entry[key])],
						"parsed": []}
			if entry.has("func") and entry.has("agg") \
					and str(entry["func"]).to_lower() \
						!= str(entry["agg"]).to_lower():
				return {"ok": false,
					"error": "DatumQuery: aggregate() '%s' names both func '%s' and agg '%s'" % [name, str(entry["func"]), str(entry["agg"])],
					"parsed": []}
			func_name = str(entry.get("func", entry.get("agg", "")))
			column = str(entry.get("column", ""))
		else:
			return {"ok": false,
				"error": "DatumQuery: aggregate() '%s' must be \"count\", [func, column] or {func, column}, got %s" % [name, _describe(entry)],
				"parsed": []}
		# Strip like pivot agg: [" sum ", "hp"] refused
		# while pivot_rows(..., " SUM ") aggregated.
		func_name = func_name.strip_edges().to_lower()
		if not AGGREGATES.has(func_name):
			return {"ok": false,
				"error": "DatumQuery: unknown aggregate '%s' for '%s' (use %s)" % [func_name, name, ", ".join(AGGREGATES)],
				"parsed": []}
		if func_name != "count" and column == "":
			return {"ok": false,
				"error": "DatumQuery: aggregate() '%s' (%s) needs a column: [\"%s\", \"column\"]" % [name, func_name, func_name],
				"parsed": []}
		if column != "":
			var err := _column_error(column, "aggregate()")
			if err != "":
				return {"ok": false, "error": err, "parsed": []}
		parsed.append({"name": name, "func": func_name,
			"column": column})
	return {"ok": true, "error": "", "parsed": parsed}

## Exact sum of int cells as {fits, value}: sign-magnitude
## 32-bit limbs, so int64-max + 1 - 1 is int64-max again
## instead of an order-dependent overflow refusal. fits is
## false when the true sum leaves int64 (the caller then
## refuses sum by name, as before).
## The number an aggregate sum/avg reads from one
## canonical cell, or null. Numeric text counts only in a
## text column (a string column's "5" sums, as before): in
## a numeric column a coercible draft ("10" in int, "2.5"
## in float) already canonicalized to a number, so a
## remaining numeric string is an un-coercible draft
## ("2.5" in an int column) that column_stats /
## group_stats / pivot / distribution all exclude — the
## aggregate counted it, so the doors disagreed on the
## same table.
static func _agg_number(value: Variant,
		parse_text: bool) -> Variant:
	if not parse_text and (value is String
			or value is StringName):
		return null
	return _number_value(value)

static func _bigint_sum(values: Array,
		parse_text: bool = true) -> Dictionary:
	var sign := 0
	var mag: Array = []  # little-endian base-2^32 limbs
	for value in values:
		var num := _agg_number(value, parse_text)
		if not (num is int) or int(num) == 0:
			continue
		var v: int = num
		var vsign := 1 if v > 0 else -1
		var lo := v & 0xFFFFFFFF
		var hi := (v >> 32) & 0xFFFFFFFF
		var vmag: Array
		if v > 0:
			vmag = [lo, hi]
		else:
			vmag = [(4294967296 - lo) % 4294967296,
				4294967295 - hi + (1 if lo == 0 else 0)]
		while vmag.size() > 1 and int(vmag[vmag.size() - 1]) == 0:
			vmag.remove_at(vmag.size() - 1)
		if sign == 0:
			sign = vsign
			mag = vmag
			continue
		if sign == vsign:
			var carry := 0
			for i in maxi(mag.size(), vmag.size()):
				while mag.size() <= i:
					mag.append(0)
				var limb := int(mag[i]) + carry \
					+ (int(vmag[i]) if i < vmag.size() else 0)
				mag[i] = limb % 4294967296
				carry = limb / 4294967296
			if carry > 0:
				mag.append(carry)
		else:
			# Subtract the smaller magnitude from the larger.
			var cmp := 0
			if mag.size() != vmag.size():
				cmp = 1 if mag.size() > vmag.size() else -1
			else:
				for i in range(mag.size() - 1, -1, -1):
					if int(mag[i]) != int(vmag[i]):
						cmp = 1 if int(mag[i]) > int(vmag[i]) else -1
						break
			if cmp == 0:
				sign = 0
				mag = []
				continue
			var big: Array = mag if cmp > 0 else vmag
			var small: Array = vmag if cmp > 0 else mag
			if cmp < 0:
				sign = vsign
			var borrow := 0
			var out: Array = []
			for i in big.size():
				var limb := int(big[i]) - borrow \
					- (int(small[i]) if i < small.size() else 0)
				if limb < 0:
					limb += 4294967296
					borrow = 1
				else:
					borrow = 0
				out.append(limb)
			while out.size() > 1 and int(out[out.size() - 1]) == 0:
				out.remove_at(out.size() - 1)
			mag = out
	if sign == 0:
		return {"fits": true, "value": 0}
	if mag.size() > 2:
		return {"fits": false, "value": 0}
	var mlo := int(mag[0])
	var mhi := int(mag[1]) if mag.size() > 1 else 0
	if mhi > 2147483648 or (mhi == 2147483648
			and (sign > 0 or mlo != 0)):
		return {"fits": false, "value": 0}
	if mhi == 2147483648:
		return {"fits": true, "value": -9223372036854775807 - 1}
	return {"fits": true, "value": sign * (mhi * 4294967296 + mlo)}

## Scaled compensated sum of numeric cells: every value is
## divided by the peak magnitude first, so [1e308, 1e308,
## -1e308] sums to 1e308 instead of overflowing to inf (and
## its avg to -inf) purely by row order. {value, overflow}
## for sum; avg divides by seen before scaling back.
static func _scaled_sum(values: Array,
		seen: int, for_avg: bool,
		parse_text: bool = true) -> Dictionary:
	var peak := 0.0
	for value in values:
		var num := _agg_number(value, parse_text)
		if num != null:
			peak = maxf(peak, absf(float(num)))
	if peak == 0.0 or seen == 0:
		return {"value": 0.0, "overflow": false}
	var total := 0.0
	var comp := 0.0
	for value in values:
		var num := _agg_number(value, parse_text)
		if num == null:
			continue
		var term := float(num) / peak
		var next := total + term
		if absf(total) >= absf(term):
			comp += (total - next) + term
		else:
			comp += (term - next) + total
		total = next
	var scaled := total + comp
	var value := (scaled / float(seen)) * peak if for_avg \
		else scaled * peak
	return {"value": value, "overflow": not is_finite(value)}

## {value, overflow}: a sum past int64 (or past finite
## float) must not wrap silently — sum of int64-max + 1
## would read as int64-min and its avg go negative. A sum
## whose true total is in range is never refused for row
## order alone (overflow mid-stream recomputes exactly /
## scaled); only a genuinely out-of-range total is refused
## by the caller.
## Aggregate over pre-extracted cell values (one column,
## matched-row order). Materializing — deep-copying — every
## matched row just to read one column back out of each
## Dictionary would make sum_of over 20k rows pay ~2 s of
## copying for one number. Values are read straight from
## filter entries; the arithmetic is unchanged. count with
## no column counts values.size() (callers pass one
## placeholder per row there).
static func _aggregate_report(values: Array, func_name: String,
		column: String, ranks: Dictionary = {},
		parse_text: bool = true) -> Dictionary:
	if func_name == "count":
		if column == "":
			return {"value": values.size(), "overflow": false}
		var n := 0
		for value in values:
			if not _is_empty_cell(value):
				n += 1
		return {"value": n, "overflow": false}
	if func_name == "sum" or func_name == "avg":
		var total: Variant = 0
		var comp := 0.0  # Neumaier compensation (float path)
		var seen := 0
		var overflow := false
		var all_int := true
		for value in values:
			var num := _agg_number(value, parse_text)
			if num == null:
				continue
			seen += 1
			if not (num is int):
				all_int = false
			if total is int and num is int:
				var v: int = num
				if (v > 0 and total > 9223372036854775807 - v) \
						or (v < 0 and total
							< -9223372036854775807 - 1 - v):
					overflow = true
					total = float(total) + float(v)
				else:
					total += v
			else:
				# Compensated (Neumaier) float sum: plain
				# addition ate the small term in
				# [1e16, 1, -1e16] and reported sum 0 /
				# avg 0 for a true 1 / 1/3, order-dependent.
				var term := float(num)
				var next := float(total) + term
				if is_finite(next):
					if absf(float(total)) >= absf(term):
						comp += (float(total) - next) + term
					else:
						comp += (term - next) + float(total)
				total = next
				if not is_finite(float(total)):
					overflow = true
		if func_name == "avg" and seen == 0:
			return {"value": null, "overflow": false}
		if not overflow:
			var compensated: Variant = total + comp \
				if total is float else total
			if func_name == "sum":
				return {"value": compensated, "overflow": false}
			return {"value": float(compensated) / float(seen),
				"overflow": false}
		# Overflow mid-stream may still cancel back into
		# range; recompute in a form that cannot overflow
		# before refusing / reporting an infinite avg.
		if all_int:
			var exact := _bigint_sum(values, parse_text)
			if bool(exact.fits):
				if func_name == "sum":
					return {"value": exact.value,
						"overflow": false}
				return {"value": float(exact.value) / float(seen),
					"overflow": false}
			if func_name == "sum":
				return {"value": total, "overflow": true}
		var scaled := _scaled_sum(values, seen,
			func_name == "avg", parse_text)
		return {"value": scaled.value,
			"overflow": bool(scaled.overflow)}
	# min / max keep the winning cell's canonical value and type (see
	# _entry_values). Empty cells and non-finite / NaN-bearing drafts are
	# skipped, the same cells count(column) and sum/avg skip: an empty
	# string or an infinite draft would otherwise win min/max over every
	# filled cell, and a NaN first value would block later comparisons.
	var best: Variant = null
	var have := false
	for value in values:
		if _is_empty_cell(value) \
				or (value is float and not is_finite(value)) \
				or DatumTable._contains_nan(value):
			continue
		if not have:
			best = value
			have = true
			continue
		# Enum min/max by option rank (max rarity is epic,
		# not the text-last "rare"); other columns keep the
		# general compare, incomparable pairs skipped.
		var c: Variant = DatumTable._enum_order_compare(
			value, best, ranks)
		if c == null:
			c = _compare(value, best)
		if c == null:
			continue
		if (func_name == "min" and int(c) < 0) \
				or (func_name == "max" and int(c) > 0):
			best = value
	# Deep-copy a container winner: returning the stored
	# cell let mutating the aggregate result corrupt the
	# table itself.
	var winner: Variant = DatumTable._deep_copy(best) \
		if have and (best is Array or best is Dictionary) \
		else (best if have else null)
	return {"value": winner, "overflow": false}

static func _aggregate_value(values: Array, func_name: String,
		column: String, ranks: Dictionary = {}) -> Variant:
	return _aggregate_report(values, func_name, column,
		ranks).value

## One column's values across filter entries, in entry
## order, without materializing any row. Cells read as the
## column value they mean (_canonical_cell, like distinct /
## group_by keying): raw drafts made min/max return the
## draft's own type ("2.5" the string as a float max),
## ignored color/vector/array drafts as incomparable with
## the typed cells (order-dependent), and sorted a ref
## draft by its padding. An un-coercible draft stays raw.
func _entry_values(entries: Array, views: Array,
		column: String) -> Array:
	var out: Array = []
	out.resize(entries.size())
	# Column default resolved once: _entry_cell re-ran
	# views[0].find(column) for every entry.
	var at := (views[0] as Array).find(column)
	var fallback: Variant = (views[1] as Array)[at] \
		if at >= 0 else null
	var match := _group_column_match(column)
	var mkind := int(match[1])
	for i in entries.size():
		var r: Dictionary = entries[i][0]
		if column == "id":
			out[i] = DatumTable._name_text(r.get("id", ""))
			continue
		var vals: Variant = r.get("values", {})
		var cell: Variant = (vals as Dictionary)[column] \
			if vals is Dictionary \
				and (vals as Dictionary).has(column) \
			else fallback
		# An empty cell stays empty: canonicalizing a
		# null/{} struct (or null curve/gradient) filled
		# it with the type default, so count(column)
		# counted it filled and min/max could crown the
		# default, while where(empty) and column_stats
		# read it empty. A missing cell already read as
		# its column default above, so only a stored
		# empty (or an empty default) lands here.
		if _is_empty_cell(cell):
			out[i] = cell
		# Typed scalar cells read as themselves (exactly
		# _match_value's fast paths for these kinds), so
		# the _canonical_cell + _match_value call pair per
		# row of an aggregate scan is skipped. A float
		# column's int cell still converts through the
		# general path, as do drafts and containers.
		elif (mkind == 1 and cell is int) \
				or (mkind == 4 and cell is String) \
				or (mkind == 2 and cell is float
					and is_finite(cell)) \
				or (mkind == 3 and cell is bool) \
				or (mkind == 9 and cell is StringName) \
				or (mkind == 5 and cell is Color) \
				or (mkind == 6 and cell is Vector2) \
				or (mkind == 7 and cell is Vector3):
			out[i] = cell
		else:
			out[i] = _canonical_cell(cell, match)
	return out

func _group_rows(parsed: Array) -> Array:
	if not errors().is_empty():
		return []
	# The group row is {<group column>: value, outputs...,
	# ids}: grouping by "ids" overwrote the group value
	# with the row-id list, and all()'s default count
	# output did the same to a "count" group column —
	# silently, errors() empty. Refuse the losing
	# combination by name, like aggregate() output
	# collisions; count()/exists()/first() refuse the same
	# way (see count()), and a renamed aggregate over a
	# "count" group stays legal.
	if not parsed.is_empty() and _group_col == "ids":
		_add_terminal_error(
			"DatumQuery: group_by('ids') cannot build group rows: the group row's own 'ids' field would overwrite the group value; rename the column")
		return []
	for agg in parsed:
		if str(agg.name) == _group_col:
			_add_terminal_error(
				"DatumQuery: group_by('%s') cannot build group rows with a '%s' output: it would overwrite the group value; use aggregate() with a renamed output" % [_group_col, _group_col])
			return []
	# Entries, not materialized rows: grouping deep-
	# copied every matched row to read the group cell
	# and aggregate columns back out. The group value
	# is copied once per group, as the row copy did.
	# Table order inside groups, always: order_by on a
	# non-group column is ignored with group_by (as
	# documented), and ordering by the group column sorts
	# the groups below, never the ids inside them.
	var matched := _matched_entries(false)
	if matched.is_empty():
		return []
	var groups: Array = []  # {value, entries}
	var by_scalar := {}
	var by_other := {}
	var match := _group_column_match(_group_col)
	for entry in matched.entries:
		var keyed := _group_key(entry, matched.views,
			_group_col, match, by_scalar, by_other)
		var by_key: Dictionary = keyed[0]
		if not by_key.has(keyed[1]):
			by_key[keyed[1]] = groups.size()
			var value: Variant = keyed[2]
			groups.append({"value": DatumTable._deep_copy(value)
				if value is Array or value is Dictionary
				else value, "entries": []})
		groups[int(by_key[keyed[1]])].entries.append(entry)
	for spec in _order:
		if str(spec.column) == _group_col:
			var descending := bool(spec.descending)
			var decorated: Array = []
			for i in groups.size():
				decorated.append([groups[i], i])
			decorated.sort_custom(func(a: Array, b: Array) -> bool:
				var ec: Variant = DatumTable._enum_order_compare(
					a[0].value, b[0].value, match[3])
				var c := int(ec) if ec != null \
					else _sort_compare(a[0].value, b[0].value)
				if c != 0:
					return c > 0 if descending else c < 0
				return int(a[1]) < int(b[1]))
			groups = decorated.map(
				func(pair: Array) -> Variant: return pair[0])
			break
	var out: Array = []
	for group in groups:
		var row_out := {_group_col: group.value}
		for agg in parsed:
			var agg_match := _group_column_match(str(agg.column))
			var report := _aggregate_report(
				_entry_values(group.entries, matched.views,
					str(agg.column)),
				str(agg.func), str(agg.column), agg_match[3],
				int(agg_match[1]) in [0, 4, 8, 9, 11])
			if bool(report.overflow):
				_add_terminal_error(
					"DatumQuery: aggregate() '%s' sum of '%s' overflows the exact numeric range; refusing the wrapped total" % [str(agg.name), str(agg.column)])
				return []
			row_out[agg.name] = report.value
		row_out["ids"] = group.entries.map(
			func(e: Array) -> Variant: return DatumTable._name_text(
				(e[0] as Dictionary).get("id", "")))
		out.append(row_out)
	return out

## Aggregates over matching rows (limit / offset / order /
## select / join do not apply; distinct does). Without
## group_by() returns one Dictionary {output: value, ...};
## with group_by() an Array of group rows {<group column>,
## outputs..., ids}. aggregate() with no spec is just count.
## sum of no numeric cells is 0, avg / min / max of none is
## null; non-numeric cells are skipped by sum / avg. An
## invalid spec returns {} (or [] when grouped) and names the
## problem in errors(); a sum past the exact numeric range
## is refused the same way instead of wrapping.
func aggregate(spec: Dictionary = {}) -> Variant:
	_clear_terminal_errors()
	var parsed := _parse_aggregate_spec(spec)
	if not parsed.ok:
		_add_terminal_error(str(parsed.error))
		return [] if _group_col != "" else {}
	if _group_col != "":
		return _group_rows(parsed.parsed)
	if not errors().is_empty():
		return {}
	# Order cannot change an aggregate over the matching
	# rows, but with distinct() it decides which row per
	# value is kept (distinct applies after order), so an
	# ordered distinct aggregate must sort first.
	var matched := _matched_entries(_distinct_col != "")
	if matched.is_empty():
		return {}
	var out := {}
	for agg in parsed.parsed:
		var agg_match := _group_column_match(str(agg.column))
		var report := _aggregate_report(
			_entry_values(matched.entries, matched.views,
				str(agg.column)),
			str(agg.func), str(agg.column), agg_match[3],
			int(agg_match[1]) in [0, 4, 8, 9, 11])
		if bool(report.overflow):
			_add_terminal_error(
				"DatumQuery: aggregate() '%s' sum of '%s' overflows the exact numeric range; refusing the wrapped total" % [str(agg.name), str(agg.column)])
			return {}
		out[agg.name] = report.value
	return out

## One-number shortcuts over matching rows. Unknown column /
## broken query: sum_of 0, the rest null, reason in errors().
func _grouped_shortcut(column: String) -> bool:
	if _group_col == "":
		return false
	_clear_terminal_errors()
	_add_terminal_error("DatumQuery: sum_of/avg_of/min_of/max_of('%s') cannot combine with group_by('%s'); use aggregate(spec)" % [column, _group_col])
	return true

func sum_of(column: String) -> Variant:
	if _grouped_shortcut(column):
		return 0
	var result: Variant = aggregate({"value": ["sum", column]})
	return result.get("value", 0) \
		if result is Dictionary else 0

func avg_of(column: String) -> Variant:
	if _grouped_shortcut(column):
		return null
	var result: Variant = aggregate({"value": ["avg", column]})
	return result.get("value", null) \
		if result is Dictionary else null

func min_of(column: String) -> Variant:
	if _grouped_shortcut(column):
		return null
	var result: Variant = aggregate({"value": ["min", column]})
	return result.get("value", null) \
		if result is Dictionary else null

func max_of(column: String) -> Variant:
	if _grouped_shortcut(column):
		return null
	var result: Variant = aggregate({"value": ["max", column]})
	return result.get("value", null) \
		if result is Dictionary else null

# --- Reshaping, pagination and filtered picks ----------
#
# DatumTable.pick_random() always picks over the WHOLE table,
# so a filtered pool meant hand-rolling the pick over
# all_rows(). These terminals pick over the rows the query
# matches instead.
# Shared semantics, mirroring count() / aggregate(): where()
# and distinct() define the pool; limit() / offset() do NOT
# shrink it (page() / paginate() are the windowing tools);
# select() / join_ref() shape the rows handed back. group_by()
# has no single row to pick, so it is refused by name.

## True (with the reason in errors()) when a row terminal
## cannot run under group_by().
func _grouped_terminal(what: String) -> bool:
	if _group_col == "":
		return false
	_add_terminal_error("DatumQuery: %s cannot combine with group_by('%s'); drop the grouping or use aggregate(spec)" % [what, _group_col])
	return true

## One page of matching rows plus the metadata a pager UI
## needs, in one call: {rows, total, page, per_page, pages,
## has_prev, has_next}. rows honour where / distinct / order /
## select / join_ref; total counts every matching row. This
## terminal IS the window, so a builder limit() / offset() /
## page() does not shrink it. page_number is 1-based and is
## not clamped: a page past the end returns rows == [] with
## has_prev true and has_next false, so the caller sees the
## page it asked for. pages is 0 when nothing matches.
## per_page / page_number below 1, or group_by(), returns the
## same shape empty with the reason in errors().
func paginate(per_page: int, page_number: int = 1) -> Dictionary:
	_clear_terminal_errors()
	var empty := {"rows": [], "total": 0, "page": page_number,
		"per_page": per_page, "pages": 0,
		"has_prev": false, "has_next": false}
	if per_page < 1 or page_number < 1:
		_add_terminal_error("DatumQuery: paginate(%d, %d) needs per_page >= 1 and page_number >= 1" % [per_page, page_number])
		return empty
	if _grouped_terminal("paginate()"):
		return empty
	if not errors().is_empty():
		return empty
	var matched := _matched_entries()
	if matched.is_empty():
		return empty
	var total := (matched.entries as Array).size()
	# Overflow-safe ceil(total / per_page): the textbook
	# (total + per_page - 1) / per_page wrapped int64 for a
	# legal huge per_page (pages=-1, rows=[] while total>0).
	var pages := 0 if total == 0 \
		else total / per_page + (1 if total % per_page > 0 else 0)
	var rows_out: Array = []
	if page_number <= pages:
		# page_number <= pages keeps start < total, so the
		# product cannot overflow; the slice end is clamped
		# by comparison, never by start + per_page (which
		# wrapped for per_page near int64-max).
		var start := (page_number - 1) * per_page
		var end := total if per_page >= total - start \
			else start + per_page
		var plans := _join_plans()
		for entry in (matched.entries as Array) \
				.slice(start, end):
			rows_out.append(_project(_entry_row(entry,
				matched.views), plans))
	return {"rows": rows_out, "total": total, "page": page_number,
		"per_page": per_page, "pages": pages,
		"has_prev": page_number > 1,
		"has_next": page_number < pages}

## The values of one column in result order, duplicates and
## nulls kept — ids() for any column. Offset / limit apply,
## like ids(); for the DISTINCT values use values(column).
## Unknown column: [] with the reason in errors().
func pluck(column: String) -> Array:
	_clear_terminal_errors()
	var err := _column_error(column, "pluck()")
	if err != "":
		_add_terminal_error(err, column)
		return []
	if _grouped_terminal("pluck('%s')" % column):
		return []
	if _order.is_empty() and _distinct_col == "":
		# Windowed scan, as ids(): a limit stops the
		# filter instead of scanning every match.
		var filtered := _filter_entries(_entries_wanted())
		if filtered.is_empty():
			return []
		var fast_out: Array = []
		for entry in _window(filtered.entries):
			var fast_value: Variant = _entry_cell(entry,
				filtered.views, column)
			fast_out.append(DatumTable._deep_copy(fast_value)
				if fast_value is Array
					or fast_value is Dictionary
				else fast_value)
		return fast_out
	var matched := _matched_entries()
	if matched.is_empty():
		return []
	var out: Array = []
	for entry in _window(matched.entries):
		var value: Variant = _entry_cell(entry,
			matched.views, column)
		out.append(DatumTable._deep_copy(value)
			if value is Array or value is Dictionary
			else value)
	return out

## Matching rows keyed by a column's value (default "id"):
## {key: row, ...} for O(1) lookup code that would otherwise
## build this dictionary by hand. Offset / limit / select /
## join_ref apply as in all(). A later row with a duplicate
## key overwrites the earlier one. Array / Dictionary cell
## values cannot key a lookup honestly, so they are refused
## by name ({} returned, never a half-built index); null is a
## legal key. Unknown column / group_by(): {} + errors().
func index_by(column: String = "id") -> Dictionary:
	_clear_terminal_errors()
	var err := _column_error(column, "index_by()")
	if err != "":
		_add_terminal_error(err, column)
		return {}
	if _grouped_terminal("index_by('%s')" % column):
		return {}
	var matched := _matched_entries()
	if matched.is_empty():
		return {}
	var out := {}
	# Keys read as the column value they mean, like
	# distinct/group_by: raw keys split "5" and 5 in an
	# int column into two lookup keys for one value (and
	# a "5;6" array draft keyed as text where the typed
	# array beside it was refused).
	var match := _group_column_match(column)
	var plans := _join_plans()
	for entry in _window(matched.entries):
		var key: Variant = _canonical_cell(_entry_cell(entry,
			matched.views, column), match)
		if key is Array or key is Dictionary:
			_add_terminal_error("DatumQuery: index_by('%s') cannot key rows by an %s cell (row '%s')" % [column, "Array" if key is Array else "Dictionary", DatumTable._name_text((entry[0] as Dictionary).get("id", ""))])
			return {}
		out[key] = _project(_entry_row(entry,
			matched.views), plans)
	return out

## One matching row picked uniformly at random ({} when the
## pool is empty — a valid query that matches nothing is not
## an error). Pass a seeded RandomNumberGenerator for
## reproducible rolls. Limit / offset do not shrink the pool;
## select / join_ref shape the row. group_by(): {} + errors().
func pick_random(rng: RandomNumberGenerator = null) -> Dictionary:
	_clear_terminal_errors()
	if _grouped_terminal("pick_random()"):
		return {}
	# Entries, not materialized rows: picking one row
	# deep-copied the whole pool first (~1.9 s at 20k
	# rows). Only the picked row is materialized; the
	# pool order (and so a seeded roll) is unchanged.
	var matched := _matched_entries()
	if matched.is_empty() \
			or (matched.entries as Array).is_empty():
		return {}
	var pool: Array = matched.entries
	var at := rng.randi_range(0, pool.size() - 1) if rng \
		else randi_range(0, pool.size() - 1)
	return _project(_entry_row(pool[at], matched.views))

## `n` distinct matching rows picked uniformly without
## replacement, in pick order — sample(3) for "3 random
## quests from this pool" without repeats. n past the pool
## returns the whole pool shuffled; n == 0 is []; n < 0 is
## refused by name. Pool / shaping as pick_random().
func sample(n: int, rng: RandomNumberGenerator = null) -> Array:
	_clear_terminal_errors()
	if n < 0:
		_add_terminal_error("DatumQuery: sample(%d) is negative" % n)
		return []
	if _grouped_terminal("sample()"):
		return []
	var matched := _matched_entries()
	var pool: Array = matched.entries \
		if not matched.is_empty() else []
	var out: Array = []
	var want := mini(n, pool.size())
	# Partial Fisher-Yates on indices: only the first `want`
	# positions are shuffled, so sample(3) of 50k rows is O(n)
	# swaps, not a full shuffle.
	var order: Array = []
	order.resize(pool.size())
	for i in pool.size():
		order[i] = i
	var plans := _join_plans()
	for i in want:
		var j := rng.randi_range(i, pool.size() - 1) if rng \
			else randi_range(i, pool.size() - 1)
		var swap: Variant = order[i]
		order[i] = order[j]
		order[j] = swap
		out.append(_project(_entry_row(pool[int(order[i])],
			matched.views), plans))
	return out




