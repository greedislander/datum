class_name DatumCoerce
extends RefCounted
## Cell coercion: coerce() and its curve/gradient/struct/
## random-range/point-list arms, the type defaults, and the
## column/struct schema readers coercion needs (element/inner
## type, struct fields, schema issue checks). DatumTable's
## same-name statics delegate here. Runtime-safe, no editor
## dependencies and no DatumTable references — shared text/JSON
## primitives come from DatumText/DatumJsonGuard/DatumCurve/DatumValue.

## Same value as the host const STRUCT_FIELD_TYPES (kept there
## for its other call sites; keep the two in step).
const STRUCT_FIELD_TYPES := ["string","stringname","int","float","bool","enum","color","vector2","vector3","ref"]

## Same value as the host const STRUCT_ARRAY_ELEMENT_TYPES (kept there
## for its other call sites; keep the two in step).
const STRUCT_ARRAY_ELEMENT_TYPES := ["string","stringname","int","float","bool","enum","color","vector2","vector3","ref"]

## Same value as the host const ELEMENT_TYPES (kept there
## for its other call sites; keep the two in step).
const ELEMENT_TYPES := ["string","stringname","int","float","bool","enum","color","vector2","vector3","texture","scene","resource","ref","array","struct"]

## Integral float to text keeping -0.0's sign: str(int(-0.0))
## is "0", so an enum option / row id spelled "-0" was
## unreachable from a float and the sign silently vanished.
static func _integral_float_text(value: float) -> String:
	if value == 0.0 and 1.0 / value < 0.0: return "-0"
	return str(int(value))

## True when a nonzero double component collapsed to 0.0 in
## float32 (Color/Vector): overflow to inf already refused,
## underflow silently stored zero with ok=true.
static func _component_underflowed(src: Array, built: Array) -> bool:
	for i in src.size():
		if float(src[i]) != 0.0 and float(built[i]) == 0.0:
			return true
	return false

## Numeric text with Arabic-Indic digits (٠١٢٣٤٥٦٧٨٩, and the Extended
## Arabic-Indic ۰۱۲۳۴۵۶۷۸۹) read as the number it spells: an Arabic
## spreadsheet / keyboard paste of ٤٢ or ٣٫٥ (٫ is the Arabic decimal
## separator, ٬ the thousands separator) would otherwise refuse as "not an
## int" while the same value in Western digits imported clean. Only numeric
## coercion normalizes — string cells keep their digits verbatim. ASCII text
## (the hot path) returns untouched.
static func _normalize_numeric_text(s: String) -> String:
	var has_non_ascii := false
	for i in s.length():
		if s.unicode_at(i) > 127:
			has_non_ascii = true
			break
	if not has_non_ascii:
		return s
	var out := ""
	for i in s.length():
		var cp := s.unicode_at(i)
		if cp >= 0x660 and cp <= 0x669:
			out += char(48 + cp - 0x660)
		elif cp >= 0x6F0 and cp <= 0x6F9:
			out += char(48 + cp - 0x6F0)
		elif cp == 0x66B:  # Arabic decimal separator ٫
			out += "."
		elif cp == 0x66C:  # Arabic thousands separator ٬
			continue
		elif cp == 0x2212:  # minus sign −
			out += "-"
		elif cp >= 0xFF10 and cp <= 0xFF19:
			# Fullwidth digits (５, a Japanese/Chinese IME
			# paste) refused as "not an int" while the same
			# value in Western or Arabic-Indic digits read.
			out += char(48 + cp - 0xFF10)
		elif cp == 0xFF0D:  # fullwidth hyphen-minus －
			out += "-"
		elif cp == 0xFF0B:  # fullwidth plus ＋
			out += "+"
		elif cp == 0xFF0E:  # fullwidth full stop ．
			out += "."
		else:
			out += s[i]
	return out

## GDScript integer spellings a Godot user writes in a
## spreadsheet cell — 0xFF (flags/masks/colours), 0b1010,
## 0o17, 1_000 — are accepted here, as they are in formulas
## and in the Python/JS JSON fallback, instead of refusing
## as "not an int in 64-bit range" in a typed int column.
## {ok, value} for a radix/underscore spelling, {} when s is
## not one (the plain decimal path judges it), and
## {ok:false} when it is one but past int64, so the caller
## keeps its range refusal instead of wrapping. Underscores
## must sit between digits (1__000 / 1_ are not spellings);
## a leading-zero decimal (007) is not touched here — it
## stays the code it looks like.
static func _radix_int_text(s: String) -> Dictionary:
	var t := s
	var neg := false
	if t.begins_with("-") or t.begins_with("+"):
		neg = t.begins_with("-")
		t = t.substr(1)
	var base := 0
	var digits := ""
	var lower := t.to_lower()
	if lower.begins_with("0x"):
		base = 16
		digits = t.substr(2)
	elif lower.begins_with("0b"):
		base = 2
		digits = t.substr(2)
	elif lower.begins_with("0o"):
		base = 8
		digits = t.substr(2)
	elif t.contains("_"):
		base = 10
		digits = t
	else:
		return {}
	if digits.is_empty() or digits.begins_with("_") \
			or digits.ends_with("_") \
			or digits.contains("__"):
		return {}
	var clean := digits.replace("_", "")
	for i in clean.length():
		var cp := clean.unicode_at(i)
		var d := -1
		if cp >= 48 and cp <= 57:
			d = cp - 48
		elif cp >= 97 and cp <= 102:
			d = cp - 87
		elif cp >= 65 and cp <= 70:
			d = cp - 55
		if d < 0 or d >= base:
			return {}
	# Range by digit-string compare against the int64
	# limit in this base: accumulating the magnitude of
	# -9223372036854775808 overflows a signed int first.
	var limits := {2: ["11111111111111111111111111111111" \
			+ "1111111111111111111111111111111",
			"10000000000000000000000000000000" \
			+ "00000000000000000000000000000000"],
		8: ["777777777777777777777",
			"1000000000000000000000"],
		10: ["9223372036854775807",
			"9223372036854775808"],
		16: ["7FFFFFFFFFFFFFFF", "8000000000000000"]}
	var limit: String = limits[base][1 if neg else 0]
	var magnitude := clean.to_upper().lstrip("0")
	if magnitude.length() > limit.length() \
			or (magnitude.length() == limit.length() \
				and magnitude > limit):
		return {"ok": false, "value": 0}
	# Accumulate signed, so the int64 minimum itself
	# never needs its unrepresentable positive twin.
	var value := 0
	for i in clean.length():
		var cp := clean.unicode_at(i)
		var d := cp - 48 if cp <= 57 \
			else cp - 87 if cp >= 97 else cp - 55
		value = value * base - d if neg \
			else value * base + d
	return {"ok": true, "value": value}

## Underscore-grouped float text (1_000.5, 1e1_0) with the
## underscores removed, "" when s is not that spelling:
## every underscore must sit between two digits, so a
## stray underscore stays the refusal it was.
static func _underscore_float_text(s: String) -> String:
	if not s.contains("_"):
		return ""
	for i in s.length():
		if s[i] == "_":
			if i == 0 or i == s.length() - 1 \
					or not s[i - 1].is_valid_int() \
					or not s[i + 1].is_valid_int():
				return ""
	return s.replace("_", "")

static func element_type_of(col: Dictionary) -> String:
	return DatumText._name_text(col.get("element_type","string")).strip_edges().to_lower()

## The scalar inside a nested array (element_type="array"), ""
## when the column is not a nested array or carries none.
static func inner_type_of(col: Dictionary) -> String:
	return DatumText._name_text(col.get("inner_type","")).strip_edges().to_lower()

## A scalar element type: everything in ELEMENT_TYPES except the
## two container forms. inner_type and struct fields must be
## scalar — that is what bounds nesting at one extra level.
static func _is_scalar_element_type(t: String) -> bool:
	return ELEMENT_TYPES.has(t) and t not in ["array", "struct"]

## The column an array's elements are coerced/validated against.
## min/max/pattern/max_length are per element (for a nested array
## they ride through to the inner scalar; options/ref_table too);
## required is about the array itself, so an empty-string element
## stays legal. A struct element carries the column's fields.
static func element_column(col: Dictionary) -> Dictionary:
	var et := element_type_of(col)
	var e := {"name":col.get("name",""),"type":et,"required":false,"options":col.get("options",[])}
	if et == "array":
		var inner := inner_type_of(col)
		e["element_type"] = inner if inner != "" else "string"
	elif et == "struct":
		e["fields"] = DatumValue._deep_copy(col.get("fields", [])) \
			if col.get("fields", []) is Array else col.get("fields", [])
		e["options"] = []
		return e
	for k in ["min","max","pattern","max_length","ref_table"]:
		if col.has(k): e[k] = col[k]
	return e

## Raw struct field definitions from a column ([] when absent or
## not an array — _struct_fields_issue names that case).
static func struct_fields_of(col: Dictionary) -> Array:
	var f = col.get("fields", [])
	return f if f is Array else []

## "" when fields is a usable struct schema, else why not.
## Field definitions are {name, type, …}: a scalar
## (STRUCT_FIELD_TYPES; enum needs options), an array of
## scalars/enum/ref ({type:"array", element_type, options? for
## an enum element, ref_table? for a ref element}), a curve, a
## gradient, or — at depth 0 only — one nested struct
## ({type:"struct", fields:[…]}; its fields take the same set
## minus struct). A plain ref field carries ref_table on the
## field. Names are identifiers, unique ignoring case,
## 64 fields per struct level. Anything deeper (array of
## array/struct/curve/gradient, struct in the nested struct) or
## outside the set (bare texture/random_range field) is
## refused by name; the depth bound also stops a cyclic
## hand-edited schema from recursing forever.
static func _struct_fields_issue(fields: Variant, depth: int = 0) -> String:
	if not (fields is Array):
		return "struct fields are not an array: " + DatumText._bounded_text(fields)
	if (fields as Array).is_empty():
		return "struct needs at least one field (fields: [{name, type}, ...])"
	if (fields as Array).size() > 64:
		return "struct has %d fields, above the 64-field limit" % (fields as Array).size()
	var seen := {}
	for f in fields:
		if not (f is Dictionary):
			return "struct field is not an object: " + DatumText._bounded_text(f)
		for k in (f as Dictionary).keys():
			if not (k is String or k is StringName) \
					or str(k) not in ["name", "type", "options",
						"element_type", "ref_table", "fields",
						"inner_type"]:
				return "struct field has unknown key %s (use name, type, options, element_type, ref_table, fields)" % DatumText._bounded_text(k)
		var fname := DatumText._name_text((f as Dictionary).get("name", ""))
		if not fname.is_valid_identifier():
			return "struct field name is not a valid identifier: " + DatumText._bounded_text(fname)
		if seen.has(fname.to_lower()):
			return "duplicate struct field: " + fname
		seen[fname.to_lower()] = true
		var ftype := DatumText._name_text((f as Dictionary).get("type", "")).strip_edges().to_lower()
		var fopts = (f as Dictionary).get("options", [])
		# Keys that belong to another field shape are named, not
		# silently dropped (the dropped-rule trap validate()
		# flags at column level).
		if ftype != "array" and (f as Dictionary).has("element_type"):
			return "struct field %s: element_type only applies to array fields, not %s" % [fname, DatumText._bounded_text(ftype)]
		if ftype != "array" and (f as Dictionary).has("inner_type"):
			return "struct field %s: inner_type only applies to array fields, not %s" % [fname, DatumText._bounded_text(ftype)]
		if ftype not in ["struct", "array"] and (f as Dictionary).has("fields"):
			return "struct field %s: fields only apply to nested struct fields, not %s" % [fname, DatumText._bounded_text(ftype)]
		if ftype not in ["array", "ref"] and (f as Dictionary).has("ref_table"):
			return "struct field %s: ref_table only applies to ref / array(ref) fields, not %s" % [fname, DatumText._bounded_text(ftype)]
		if STRUCT_FIELD_TYPES.has(ftype):
			var opts_issue := _field_options_issue(fname, fopts,
				ftype == "enum")
			if opts_issue != "": return opts_issue
			if ftype == "ref" and (f as Dictionary).has("ref_table") \
					and not ((f as Dictionary)["ref_table"] is String
						or (f as Dictionary)["ref_table"] is StringName):
				return "struct field %s: ref_table is not a string: %s" % [fname, DatumText._bounded_text((f as Dictionary)["ref_table"])]
		elif ftype == "array":
			var et_raw = (f as Dictionary).get("element_type", "")
			if not (et_raw is String or et_raw is StringName) \
					or str(et_raw).strip_edges().is_empty():
				return "struct field %s: array field needs element_type (a scalar/enum/ref element type, e.g. array(string))" % fname
			var et := str(et_raw).strip_edges().to_lower()
			if (f as Dictionary).has("inner_type"):
				return "struct field %s: array(array(...)) is deeper than one struct level (struct array fields hold scalar/enum/ref elements only)" % fname
			if not STRUCT_ARRAY_ELEMENT_TYPES.has(et):
				return "struct field %s: array element type %s is not supported (struct array fields hold scalar/enum/ref elements only; array of array/struct/curve/gradient is deeper than one struct level)" % [fname, DatumText._bounded_text(et)]
			if (f as Dictionary).has("fields"):
				return "struct field %s: fields only apply to nested struct fields, not array(%s)" % [fname, et]
			var opts_issue := _field_options_issue(fname, fopts,
				et == "enum")
			if opts_issue != "": return opts_issue
			if (f as Dictionary).has("ref_table"):
				var rt = (f as Dictionary)["ref_table"]
				if et != "ref":
					return "struct field %s: ref_table only applies to ref / array(ref) fields, not array(%s)" % [fname, et]
				if not (rt is String or rt is StringName):
					return "struct field %s: ref_table is not a string: %s" % [fname, DatumText._bounded_text(rt)]
		elif ftype == "curve" or ftype == "gradient":
			var opts_issue := _field_options_issue(fname, fopts, false)
			if opts_issue != "": return opts_issue
		elif ftype == "struct":
			if depth >= 1:
				return "struct field %s: nested struct is one level only (a struct inside the nested struct is deeper than supported)" % fname
			var opts_issue := _field_options_issue(fname, fopts, false)
			if opts_issue != "": return opts_issue
			var sub_issue := _struct_fields_issue(
				(f as Dictionary).get("fields", []), depth + 1)
			if sub_issue != "":
				return "struct field %s: %s" % [fname, sub_issue]
		else:
			return "struct field %s: unknown field type %s (struct fields are scalar %s, array(scalar/enum/ref), curve, gradient, or one nested struct)" % [fname, DatumText._bounded_text(ftype), ", ".join(STRUCT_FIELD_TYPES)]
	return ""

## Enum-options shape shared by scalar enum fields and
## array(enum) fields: required and clean when wanted, absent
## (or empty) otherwise.
static func _field_options_issue(fname: String, fopts: Variant, wanted: bool) -> String:
	if wanted:
		if not (fopts is Array) or (fopts as Array).is_empty():
			return "struct field %s: enum needs options" % fname
		var seen_opts := {}
		for o in fopts:
			if not (o is String or o is StringName):
				return "struct field %s: enum option is not a string: %s" % [fname, DatumText._bounded_text(o)]
			if str(o).strip_edges().is_empty():
				return "struct field %s: enum option is empty (enum() / a blank option between | is not a choice)" % fname
			if seen_opts.has(DatumText._decomposed(str(o))):
				return "struct field %s: duplicate enum option %s" % [fname, DatumText._bounded_text(o)]
			seen_opts[DatumText._decomposed(str(o))] = true
	elif fopts is Array and not (fopts as Array).is_empty():
		return "struct field %s: options only apply to enum fields" % fname
	elif not (fopts is Array):
		return "struct field %s: options are not an array" % fname
	return ""

## Normalized field definitions (copies; enum options as
## strings, nested fields cleaned recursively). Call only when
## _struct_fields_issue(fields) == "".
static func _clean_struct_fields(fields: Array) -> Array:
	var out: Array = []
	for f in fields:
		var clean := {"name": DatumText._name_text((f as Dictionary).get("name", "")),
			"type": DatumText._name_text((f as Dictionary).get("type", "")).strip_edges().to_lower()}
		match str(clean["type"]):
			"enum":
				clean["options"] = ((f as Dictionary).get("options", []) as Array).map(
					func(o): return str(o))
			"ref":
				clean["ref_table"] = DatumText._name_text((f as Dictionary).get(
					"ref_table", "")).strip_edges()
			"array":
				var et := DatumText._name_text((f as Dictionary).get(
					"element_type", "")).strip_edges().to_lower()
				clean["element_type"] = et
				if et == "enum":
					clean["options"] = ((f as Dictionary).get("options", []) as Array).map(
						func(o): return str(o))
				elif et == "ref":
					clean["ref_table"] = DatumText._name_text((f as Dictionary).get(
						"ref_table", "")).strip_edges()
			"struct":
				clean["fields"] = _clean_struct_fields(
					(f as Dictionary).get("fields", []))
		out.append(clean)
	return out

## The column one struct field coerces/validates against: a
## scalar column, an array column (element_type/options/
## ref_table from the field), a curve/gradient column, or a
## nested struct column carrying the field's fields.
static func _field_column(field: Dictionary) -> Dictionary:
	var ftype := DatumText._name_text(field.get("type", "string")).strip_edges().to_lower()
	var col := {"name": field.get("name", ""), "type": ftype,
		"required": false,
		"options": DatumValue._deep_copy(field.get("options", []))
			if field.get("options", []) is Array else []}
	if ftype == "array":
		col["element_type"] = DatumText._name_text(field.get(
			"element_type", "string")).strip_edges().to_lower()
		if field.has("ref_table"):
			col["ref_table"] = DatumText._name_text(field.get("ref_table", ""))
	elif ftype == "ref":
		col["ref_table"] = DatumText._name_text(field.get("ref_table", ""))
	elif ftype == "struct":
		col["fields"] = DatumValue._deep_copy(field.get("fields", [])) \
			if field.get("fields", []) is Array else field.get("fields", [])
		col["options"] = []
	return col

## Canonical struct cell with every field at its type default
## (array [], curve/gradient their defaults, nested struct its
## own all-defaults cell).
static func _struct_default(fields: Array) -> Dictionary:
	var out := {}
	for f in _clean_struct_fields(fields):
		out[f["name"]] = _column_default(_field_column(f))
	return out

## Does any field (nested/array included) hold ints a JSON text
## cell could round past 2^53? _coerce_struct's big-int guard.
static func _struct_has_int_field(fields: Array) -> bool:
	for f in fields:
		if not (f is Dictionary): continue
		var ftype := DatumText._name_text((f as Dictionary).get("type", "")).strip_edges().to_lower()
		if ftype == "int": return true
		if ftype == "array" and DatumText._name_text((f as Dictionary).get(
				"element_type", "")).strip_edges().to_lower() == "int":
			return true
		if ftype == "struct" and (f as Dictionary).get("fields") is Array \
				and _struct_has_int_field((f as Dictionary)["fields"]):
			return true
	return false

## The type default for a whole column (struct/curve/gradient
## defaults need the schema, which default_for cannot see).
## Always a fresh container for container types.
static func _column_default(col: Dictionary) -> Variant:
	match DatumText._name_text(col.get("type", "string")):
		"struct":
			var fields := struct_fields_of(col)
			return _struct_default(fields) \
				if _struct_fields_issue(fields) == "" else {}
		"curve": return {"points": [[0.0, 0.0], [1.0, 1.0]]}
		"gradient":
			return {"stops": [[0.0, "#000000"], [1.0, "#ffffff"]]}
		"array": return []
	return default_for(DatumText._name_text(col.get("type", "string")),
		col.get("options", []) if col.get("options", []) is Array else [])

## "" when the column's nested/struct schema is usable, else why
## not — the one check coerce/cell_issue/validate/export share.
static func _column_schema_issue(col: Dictionary) -> String:
	var type := DatumText._name_text(col.get("type", "string"))
	if type == "struct":
		return _struct_fields_issue(col.get("fields", []))
	if type == "array":
		var et := element_type_of(col)
		if not ELEMENT_TYPES.has(et):
			return "unknown element type: " + et
		if et == "array":
			var inner := inner_type_of(col)
			if inner == "":
				return "nested array has no inner_type (one extra level only; inner_type must be a scalar element type)"
			if not _is_scalar_element_type(inner):
				return "unknown inner type: %s (nested arrays are one level only; inner_type must be a scalar element type)" % inner
		if et == "struct":
			return _struct_fields_issue(col.get("fields", []))
	return ""

static func default_for(type: String, options: Array = []) -> Variant:
	match type:
		"int": return 0
		"float": return 0.0
		"bool": return false
		"enum": return DatumText._name_text(options[0]) if options.size() > 0 else ""
		"color": return Color.WHITE
		"vector2": return Vector2.ZERO
		"vector3": return Vector3.ZERO
		"array": return []
		"stringname": return &""
		"random_range": return {"min": 0.0, "max": 1.0}
		# Struct defaults need the column's fields (_column_default);
		# the bare type default is the empty struct.
		"struct": return {}
		"curve": return {"points": [[0.0, 0.0], [1.0, 1.0]]}
		"gradient": return {"stops": [[0.0, "#000000"], [1.0, "#ffffff"]]}
		_: return ""

## "" when JSON cell text has no duplicate object keys, else
## the refusal naming the first duplicated key. Cell text
## (struct/array/curve/gradient/random_range, the CSV form)
## parsed last-wins silently: {"hp":1,"hp":999} imported as
## 999 with a green report, the same data loss from_json
## already names at the document level.
static func _duplicate_key_error(text: String, label: String) -> String:
	# Both escapes spell \u in the raw text; without it
	# neither scan can hit, and the common clean cell
	# paid three native finds per coerce for nothing
	# (guard ~1.6x faster gated, shared VM, interleaved).
	if text.contains("\\u"):
		if DatumJsonGuard._json_has_nul_escape(text):
			return "%s: \\u0000 escape is not a storable character; the parser would replace it with U+FFFD" % label
		if DatumJsonGuard._json_has_unpaired_surrogate(text):
			return "%s: unpaired surrogate escape is not a storable character; it would import as U+FFFD" % label
	var dups := DatumJsonGuard._duplicate_json_keys(text)
	if dups.is_empty(): return ""
	return "%s: duplicate key \"%s\"; the parser would keep the last value and drop the earlier ones" % [label, DatumText._bounded_text(dups[0])]

## {ok, value, error} for a random_range cell in any accepted
## form: {"min": n, "max": n} (exactly those keys; numbers or
## numeric text, as JSON tooling emits), Vector2/Vector2i
## (x = min, y = max), [min, max], "min..max" text, or the JSON
## object text to_json/value_to_text produce. Canonical value is
## {"min": float, "max": float} with min <= max, both finite.
## Empty/null refuses (unlike string's ""): an empty cell is
## "not filled yet", and inventing {0, 1} would hide it — the
## column default already covers missing cells.
static func _coerce_random_range(value: Variant) -> Dictionary:
	var bad := {"ok": false, "value": {"min": 0.0, "max": 1.0},
		"error": "not a random range: " + DatumText._bounded_text(value)}
	var lo: Variant = null
	var hi: Variant = null
	if value is Dictionary:
		var keys: Array = (value as Dictionary).keys()
		if keys.size() != 2:
			bad["error"] = "random range needs exactly min and max: " \
				+ DatumText._bounded_text(value)
			return bad
		for k in keys:
			if not (k is String or k is StringName) \
					or str(k) not in ["min", "max"]:
				bad["error"] = "random range has unknown key %s (use min and max)" \
					% DatumText._bounded_text(k)
				return bad
		lo = value.get("min"); hi = value.get("max")
	elif value is Vector2 or value is Vector2i:
		lo = value.x; hi = value.y
	elif value is Array:
		if (value as Array).size() != 2: return bad
		lo = value[0]; hi = value[1]
	elif value is String or value is StringName:
		var text := str(value).strip_edges()
		if text.is_empty():
			bad["error"] = "not a random range: (empty)"
			return bad
		if text.begins_with("{"):
			var dup_err := _duplicate_key_error(text, "random range")
			if dup_err != "":
				bad["error"] = dup_err
				return bad
			# An unquoted int past 2^53 rounds in the parser
			# before the order check below can see it:
			# {"min":9007199254740993,"max":9007199254740992}
			# collapsed to equal bounds and imported ok.
			var big := DatumJsonGuard._big_json_ints(text)
			if not big.is_empty():
				bad["error"] = "integer %s is past exact JSON number range; quote it as \"%s\"" % [big[0], big[0]]
				return bad
			var guarded := DatumJsonGuard._guard_json_exponents(text)
			if not (guarded[1] as Array).is_empty():
				bad["error"] = DatumJsonGuard._json_exponent_error(str(guarded[1][0]))
				return bad
			var json := JSON.new()
			if json.parse(str(guarded[0])) != OK \
					or not (json.data is Dictionary):
				return bad
			return _coerce_random_range(json.data)
		var at := text.find("..")
		if at < 0: return bad
		lo = text.substr(0, at).strip_edges()
		hi = text.substr(at + 2).strip_edges()
		if str(lo).contains("..") or str(hi).contains(".."):
			return bad
	else:
		return bad
	var nums: Array = []
	# The bound as written, for the order check: an int (or
	# integer text) past 2^53 rounds as a float, so comparing
	# the rounded bounds accepted min 9007199254740993 above
	# max 9007199254740992 as an equal range. Float spellings
	# keep their double (float intent, like a float column).
	var exacts: Array = []
	for bound in [lo, hi]:
		if bound is int or bound is float:
			if bound is float and not is_finite(bound):
				bad["error"] = "random range bound is not finite: " \
					+ DatumText._bounded_text(bound)
				return bad
			nums.append(float(bound))
			exacts.append(bound)
		elif bound is String or bound is StringName:
			var norm := _normalize_numeric_text(str(bound).strip_edges())
			var parsed := DatumText._parse_float_text(norm)
			if not parsed.ok:
				bad["error"] = "random range bound is not a finite number: " \
					+ DatumText._bounded_text(bound)
				return bad
			nums.append(float(parsed.value))
			exacts.append(norm.to_int() if norm.is_valid_int()
				and DatumText._int_string_in_range(norm)
				else float(parsed.value))
		else:
			bad["error"] = "random range bound is not a number: " \
				+ DatumText._bounded_text(bound)
			return bad
	if DatumValue._compare_numeric(exacts[0], exacts[1]) > 0:
		bad["error"] = "random range min %s is above max %s" \
			% [str(exacts[0]) if exacts[0] is int
				else DatumText._float_text(float(exacts[0])),
				str(exacts[1]) if exacts[1] is int
				else DatumText._float_text(float(exacts[1]))]
		return bad
	return {"ok": true, "value": {"min": nums[0], "max": nums[1]},
		"error": ""}

## {ok, value, error} for a struct cell: a Dictionary (missing
## fields take their type defaults, unknown fields are refused by
## name), its JSON object text (the CSV form), or null/"" for the
## all-defaults struct (a missing cell's reading, like "" for
## string and [] for array). Canonical value holds every field in
## schema order, each coerced to its field type.
static func _coerce_struct(value: Variant, col: Dictionary) -> Dictionary:
	var fields_issue := _struct_fields_issue(col.get("fields", []))
	if fields_issue != "":
		return {"ok": false, "value": {}, "error": fields_issue}
	var fields := _clean_struct_fields(struct_fields_of(col))
	if value == null or ((value is String or value is StringName)
			and str(value).strip_edges().is_empty()):
		return {"ok": true, "value": _struct_default(fields), "error": ""}
	if value is String or value is StringName:
		var text := str(value).strip_edges()
		# An unquoted int past 2^53 in an int field (nested /
		# array(int) included) was rounded by the JSON parser
		# before we see it; refuse like array cells.
		if _struct_has_int_field(fields):
			var big := DatumJsonGuard._big_json_ints(text)
			if not big.is_empty():
				return {"ok": false, "value": {},
					"error": "integer %s is past exact JSON number range; quote it as \"%s\"" % [big[0], big[0]]}
		var dup_err := _duplicate_key_error(text, "struct")
		if dup_err != "":
			return {"ok": false, "value": {}, "error": dup_err}
		var guarded := DatumJsonGuard._guard_json_exponents(text)
		if not (guarded[1] as Array).is_empty():
			return {"ok": false, "value": {},
				"error": DatumJsonGuard._json_exponent_error(str(guarded[1][0]))}
		var json := JSON.new()
		if json.parse(str(guarded[0])) != OK or not (json.data is Dictionary):
			return {"ok": false, "value": {},
				"error": "not a struct: " + DatumText._bounded_text(text)}
		value = json.data
	if not (value is Dictionary):
		return {"ok": false, "value": {},
			"error": "not a struct: " + DatumText._bounded_text(value)}
	var names: Array = []
	for f in fields: names.append(str(f["name"]))
	for k in (value as Dictionary).keys():
		if not (k is String or k is StringName) or str(k) not in names:
			return {"ok": false, "value": {},
				"error": "struct has unknown field %s (fields: %s)" % [DatumText._bounded_text(k), ", ".join(names)]}
	var out := {}
	for f in fields:
		var fname := str(f["name"])
		if (value as Dictionary).has(fname):
			var r := coerce((value as Dictionary)[fname], _field_column(f))
			if not r.ok:
				return {"ok": false, "value": {},
					"error": "field %s: %s" % [fname, r.error]}
			out[fname] = r.value
		else:
			out[fname] = _column_default(_field_column(f))
	return {"ok": true, "value": out, "error": ""}

## One finite coordinate from a number or numeric text, [ok, float].
static func _cell_coord(v: Variant) -> Array:
	if v is int: return [true, float(v)]
	if v is float: return [is_finite(v), v]
	if v is String or v is StringName:
		var parsed := DatumText._parse_float_text(_normalize_numeric_text(str(v)))
		return [parsed.ok, float(parsed.value)]
	return [false, 0.0]

## Shared shape of curve/gradient coerce: null/"" is the type
## default, JSON text (object or bare list) parses, a bare Array
## is the points/stops list, a Dictionary must hold the one list
## key (a curve Dictionary may also hold "easing"). Returns
## {ok, items, easing, error}; items null means "the type
## default" (null/empty input), easing is the canonical curve
## easing ("linear" when absent; "" for a gradient).
static func _coerce_point_list(value: Variant, key: String, label: String,
		allow_easing: bool = false) -> Dictionary:
	var easing := "linear" if allow_easing else ""
	if value is String or value is StringName:
		var text := str(value).strip_edges()
		if text.is_empty():
			return {"ok": true, "items": null, "easing": easing,
				"error": ""}
		var dup_err := _duplicate_key_error(text, label)
		if dup_err != "":
			return {"ok": false, "items": null, "easing": easing,
				"error": dup_err}
		var guarded := DatumJsonGuard._guard_json_exponents(text)
		if not (guarded[1] as Array).is_empty():
			return {"ok": false, "items": null, "easing": easing,
				"error": DatumJsonGuard._json_exponent_error(str(guarded[1][0]))}
		var json := JSON.new()
		if json.parse(str(guarded[0])) != OK:
			return {"ok": false, "items": null, "easing": easing,
				"error": "not a %s: %s" % [label, DatumText._bounded_text(text)]}
		value = json.data
	if value == null:
		return {"ok": true, "items": null, "easing": easing,
			"error": ""}
	if value is Array:
		return {"ok": true, "items": value, "easing": easing,
			"error": ""}
	if value is Dictionary:
		for k in (value as Dictionary).keys():
			if not (k is String or k is StringName) \
					or (str(k) != key
						and not (allow_easing and str(k) == "easing")):
				return {"ok": false, "items": null, "easing": easing,
					"error": "%s has unknown key %s (use %s)" % [label, DatumText._bounded_text(k), key + ", easing" if allow_easing else key]}
		if allow_easing and (value as Dictionary).has("easing"):
			var raw_easing = (value as Dictionary)["easing"]
			easing = DatumCurve.curve_easing_name(raw_easing)
			if easing == "":
				return {"ok": false, "items": null, "easing": "",
					"error": DatumCurve._curve_easing_error(raw_easing)}
		var items = (value as Dictionary).get(key, null)
		if items is Array:
			return {"ok": true, "items": items, "easing": easing,
				"error": ""}
		return {"ok": false, "items": null, "easing": easing,
			"error": "%s %s is not an array: %s" % [label, key, DatumText._bounded_text(items)]}
	return {"ok": false, "items": null, "easing": easing,
		"error": "not a %s: %s" % [label, DatumText._bounded_text(value)]}

## {ok, value, error} for a curve cell: {"points": [[x, y], ...]}
## sorted by x, both coordinates finite floats, plus "easing"
## when it is not linear (absent reads linear, so old cells
## canonicalize to exactly their stored form). Points may be
## [x, y] pairs, Vector2s or {"x":, "y":} objects; the list may
## arrive bare or as JSON text. Duplicate x and unknown easings
## are refused by name; empty points is the cleared cell (its
## easing rides along, so clearing points keeps the shape).
static func _coerce_curve(value: Variant) -> Dictionary:
	var listed := _coerce_point_list(value, "points", "curve", true)
	if not listed.ok:
		return {"ok": false, "value": {"points": []}, "error": listed.error}
	if listed.items == null:
		return {"ok": true, "error": "",
			"value": {"points": [[0.0, 0.0], [1.0, 1.0]]}}
	var items: Array = listed.items
	if items.size() > 10000:
		return {"ok": false, "value": {"points": []},
			"error": "curve has %d points, above the 10000-point limit" % items.size()}
	var points: Array = []
	for i in items.size():
		var item = items[i]
		var pair: Array = []
		if item is Vector2 or item is Vector2i:
			pair = [item.x, item.y]
		elif item is Array and (item as Array).size() == 2:
			pair = [item[0], item[1]]
		elif item is Dictionary and (item as Dictionary).has("x") \
				and (item as Dictionary).has("y") \
				and (item as Dictionary).size() == 2:
			pair = [(item as Dictionary)["x"], (item as Dictionary)["y"]]
		else:
			return {"ok": false, "value": {"points": []},
				"error": "curve point %d is not an [x, y] pair: %s" % [i, DatumText._bounded_text(item)]}
		var cx := _cell_coord(pair[0])
		var cy := _cell_coord(pair[1])
		if not cx[0] or not cy[0]:
			return {"ok": false, "value": {"points": []},
				"error": "curve point %d is not finite numbers: %s" % [i, DatumText._bounded_text(item)]}
		points.append([float(cx[1]), float(cy[1])])
	points.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	for i in range(1, points.size()):
		if float(points[i][0]) == float(points[i - 1][0]):
			return {"ok": false, "value": {"points": []},
				"error": "curve has duplicate x %s" % DatumText._float_text(float(points[i][0]))}
	var out := {"points": points}
	if str(listed.easing) != "linear":
		out["easing"] = str(listed.easing)
	return {"ok": true, "value": out, "error": ""}

## {ok, value, error} for a gradient cell:
## {"stops": [[offset, "#rrggbb"], ...]} sorted by offset, each
## offset finite in 0..1 and each color canonical hex (alpha
## rides as #rrggbbaa only when below 1). Stop colors may be any
## color-coerce form (hex, name, Color); components outside 0..1
## are refused instead of clamped into a different color.
## Duplicate offsets are refused; empty stops is the cleared cell.
static func _coerce_gradient(value: Variant) -> Dictionary:
	var listed := _coerce_point_list(value, "stops", "gradient")
	if not listed.ok:
		return {"ok": false, "value": {"stops": []}, "error": listed.error}
	if listed.items == null:
		return {"ok": true, "error": "",
			"value": {"stops": [[0.0, "#000000"], [1.0, "#ffffff"]]}}
	var items: Array = listed.items
	if items.size() > 10000:
		return {"ok": false, "value": {"stops": []},
			"error": "gradient has %d stops, above the 10000-stop limit" % items.size()}
	var stops: Array = []
	for i in items.size():
		var item = items[i]
		if not (item is Array and (item as Array).size() == 2):
			return {"ok": false, "value": {"stops": []},
				"error": "gradient stop %d is not an [offset, color] pair: %s" % [i, DatumText._bounded_text(item)]}
		var co := _cell_coord(item[0])
		if not co[0] or float(co[1]) < 0.0 or float(co[1]) > 1.0:
			return {"ok": false, "value": {"stops": []},
				"error": "gradient stop %d offset is not in 0..1: %s" % [i, DatumText._bounded_text(item[0])]}
		var cres := coerce(item[1], {"type": "color"})
		if not cres.ok:
			return {"ok": false, "value": {"stops": []},
				"error": "gradient stop %d: %s" % [i, cres.error]}
		var c: Color = cres.value
		if c.r < 0.0 or c.r > 1.0 or c.g < 0.0 or c.g > 1.0 \
				or c.b < 0.0 or c.b > 1.0 or c.a < 0.0 or c.a > 1.0:
			return {"ok": false, "value": {"stops": []},
				"error": "gradient stop %d color is outside 0..1: %s" % [i, DatumText._bounded_text(item[1])]}
		stops.append([float(co[1]), "#" + c.to_html(c.a < 1.0)])
	stops.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	for i in range(1, stops.size()):
		if float(stops[i][0]) == float(stops[i - 1][0]):
			return {"ok": false, "value": {"stops": []},
				"error": "gradient has duplicate offset %s" % DatumText._float_text(float(stops[i][0]))}
	return {"ok": true, "value": {"stops": stops}, "error": ""}

static func coerce(value: Variant, col: Dictionary) -> Dictionary:
	var type := DatumText._name_text(col.get("type","string"))
	match type:
		"array":
			var ecol := element_column(col)
			var schema_issue := _column_schema_issue(col)
			if schema_issue != "":
				return {"ok":false,"value":[],"error":schema_issue}
			var items: Array
			if value == null: items = []
			elif value is Array: items = value
			elif typeof(value) in [TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_COLOR_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY]:
				items = Array(value)
			elif value is String or value is StringName:
				# StringName text like every scalar branch accepts; &"[1,2]"
				# / &"1;2" would otherwise refuse as not an array.
				var s: String = str(value).strip_edges()
				if s.is_empty(): items = []
				elif s.begins_with("["):
					# Unquoted integers past 2^53 parse as rounded
					# doubles before we ever see them; refuse rather
					# than store a changed element. Float elements
					# are doubles by intent, so they are exempt.
					if str(ecol.type) != "float" and not (str(ecol.type) == "array"
							and inner_type_of(col) == "float"):
						var big := DatumJsonGuard._big_json_ints(s)
						if not big.is_empty():
							return {"ok":false,"value":[],"error":"integer %s is past exact JSON number range; quote it as \"%s\"" % [big[0], big[0]]}
					var dup_err := _duplicate_key_error(s, "array")
					if dup_err != "":
						return {"ok":false,"value":[],"error":dup_err}
					var guarded := DatumJsonGuard._guard_json_exponents(s)
					if not (guarded[1] as Array).is_empty():
						return {"ok":false,"value":[],"error":DatumJsonGuard._json_exponent_error(str(guarded[1][0]))}
					var json := JSON.new()
					if json.parse(str(guarded[0])) != OK or not (json.data is Array):
						# GDScript/Python literal spellings
						# in an array cell ([0x10, 0b10],
						# ['fire']) read like the JSON
						# fallback reads them whole-file.
						var literal: Array = DatumJsonGuard._json_literal_rewrite(s)
						if int(literal[1]) == 0 \
								or json.parse(str(literal[0])) != OK \
								or not (json.data is Array):
							return {"ok":false,"value":[],"error":"not an array: " + DatumText._bounded_text(s)}
					items = json.data
				elif str(ecol.type) in ["array", "struct"]:
					# No ";" shorthand for container elements: it
					# cannot spell inner boundaries. JSON only.
					return {"ok":false,"value":[],"error":"not an array: %s (nested/struct elements use the JSON form, e.g. [[1,2],[3]])" % DatumText._bounded_text(s)}
				else:  # shorthand: fire;ice / 1;2;3 (JSON form keeps spaces/empties)
					items = Array(s.split(";")).map(func(x): return str(x).strip_edges())
			else:
				return {"ok":false,"value":[],"error":"not an array: " + DatumText._bounded_text(value)}
			# Already-typed elements skip the per-element coerce
			# round-trip, which allocated a result Dictionary per
			# element. This covers stored Arrays and the common
			# import shapes too: JSON/shorthand text parses to
			# String elements for string/enum/ref columns, floats
			# for float columns, bools for bool columns. Exactness
			# mirrors coerce: enum elements must be in options,
			# path/ref elements already stripped (coerce strips),
			# float elements already float (an int would convert).
			var et := str(ecol.type)
			# Option set for enum elements : opts.has
			# per element made a 100k-element array<enum>
			# cell scan 1,000 options per element, the same
			# quadratic validate() shed in .
			var enum_opt_set := {}
			if et == "enum":
				var raw_opts: Array = ecol.get("options", []) \
					if ecol.get("options", []) is Array else []
				if raw_opts.size() > 16:
					for o in raw_opts:
						enum_opt_set[o] = true
			var exact := true
			for item in items:
				var ok_item: bool
				match et:
					"string": ok_item = item is String
					"stringname": ok_item = item is StringName
					"enum":
						var opts: Array = ecol.get("options", []) \
							if ecol.get("options", []) is Array else []
						ok_item = item is String and (opts.is_empty() \
							or (enum_opt_set.has(item) \
								if not enum_opt_set.is_empty() \
								else opts.has(item)))
					"texture", "scene", "resource", "ref":
						ok_item = item is String and item == item.strip_edges()
					"int": ok_item = item is int
					"float": ok_item = item is float and is_finite(item)
					"bool": ok_item = item is bool
					"color": ok_item = item is Color and is_finite(item.r) \
						and is_finite(item.g) and is_finite(item.b) and is_finite(item.a)
					"vector2": ok_item = item is Vector2 \
						and is_finite(item.x) and is_finite(item.y)
					"vector3": ok_item = item is Vector3 \
						and is_finite(item.x) and is_finite(item.y) and is_finite(item.z)
					_: ok_item = false
				if not ok_item:
					exact = false
					break
			if exact:
				# Untyped copy: duplicate()/Array(items) keep
				# Array[int] typed, and a typed stored cell
				# breaks element edits (see array_value).
				var untyped := []
				untyped.append_array(items)
				return {"ok": true, "value": untyped}
			var out := []
			for i in items.size():
				var item = items[i]
				if item == null:
					return {"ok":false,"value":[],"error":"element %d: null is not a %s" % [i, str(ecol.type)]}
				# JSON numbers arrive as float; 1.5 must not silently truncate.
				if str(ecol.type) == "int" and item is float and item != floor(item):
					return {"ok":false,"value":[],"error":"element %d: not an int: %s" % [i, DatumText._bounded_text(item)]}
				if (item is Array or item is Dictionary or DatumText._is_packed_array(item)) \
						and not (str(ecol.type) == "array"
							and (item is Array or DatumText._is_packed_array(item))) \
						and not (str(ecol.type) == "struct"
							and item is Dictionary):
					# One nested level / struct elements are data;
					# anything deeper recurses into this refusal.
					return {"ok":false,"value":[],"error":"element %d: nested arrays/objects are not supported" % i}
				if str(ecol.type) == "string" and not (item is String) \
						and not (item is Object) and not (item is StringName) \
						and (item is bool or item is int \
							or (item is float and is_finite(item)) \
							or item is Color or item is Vector2 or item is Vector3):
					# Plain scalars read as their text form. Anything
					# else (NaN, Vector4, NodePath…) goes through
					# coerce, which refuses it instead of storing
					# "nan" / "(1, 2, 3, 4)" as data.
					item = str(int(item)) if item is float and item == floor(item) and absf(item) < 9223372036854775808.0 else DatumText.value_to_text(item)
				var r := coerce(item, ecol)
				if not r.ok: return {"ok":false,"value":[],"error":"element %d: %s" % [i, r.error]}
				out.append(r.value)
			return {"ok":true,"value":out}
		"int":
			if value is int: return {"ok":true,"value":value}
			if value is float:
				if not is_finite(value) or value != floor(value) \
						or value >= 9223372036854775808.0 or value < -9223372036854775808.0:
					return {"ok":false,"value":0,"error":"not an int in 64-bit range: " + DatumText._bounded_text(value)}
				return {"ok":true,"value":int(value)}
			if not (value is String or value is StringName):
				# NodePath("5") would otherwise stringify into a valid int.
				return {"ok":false,"value":0,"error":"not an int: " + DatumText._bounded_text(value)}
			var s := str(value).strip_edges()
			var ns := _normalize_numeric_text(s)
			if ns.is_valid_int() and DatumText._int_string_in_range(ns): return {"ok":true,"value":ns.to_int()}
			var radix := _radix_int_text(ns)
			if radix.get("ok", false):
				return {"ok": true, "value": radix.value}
			return {"ok":false,"value":0,"error":"not an int in 64-bit range: " + DatumText._bounded_text(s)}
		"float":
			if value is float or value is int:
				if value is float and not is_finite(value):
					return {"ok":false,"value":0.0,"error":"not a finite number: " + DatumText._bounded_text(value)}
				return {"ok":true,"value":float(value)}
			if not (value is String or value is StringName):
				return {"ok":false,"value":0.0,"error":"not a float: " + DatumText._bounded_text(value)}
			var s := str(value).strip_edges()
			var ns := _normalize_numeric_text(s)
			var ungrouped := _underscore_float_text(ns)
			if ungrouped != "":
				ns = ungrouped
			var parsed := DatumText._parse_float_text(ns)
			if not parsed.ok:
				# A radix integer in a float column
				# (0xFF) reads as its value, like the
				# int column; past int64 it refuses
				# instead of rounding silently.
				var radix := _radix_int_text(ns)
				if radix.get("ok", false):
					return {"ok": true,
						"value": float(radix.value)}
			if parsed.ok: return {"ok":true,"value":parsed.value}
			if ns.is_valid_float() \
					and not DatumText._float_text_dangling_exponent(s):
				return {"ok":false,"value":0.0,"error":"not a finite number in double range: " + DatumText._bounded_text(s)}
			return {"ok":false,"value":0.0,"error":"not a float: " + DatumText._bounded_text(s)}
		"bool":
			if value is bool: return {"ok":true,"value":value}
			if value is int or value is float:
				if value is float and not is_finite(value):
					return {"ok":false,"value":false,"error":"not a bool: " + DatumText._bounded_text(value)}
				return {"ok":true,"value":value != 0}
			if not (value is String or value is StringName):
				return {"ok":false,"value":false,"error":"not a bool: " + DatumText._bounded_text(value)}
			var s := _normalize_numeric_text(str(value).strip_edges()).to_lower()
			# T/F beside the Y/N already read, the
			# check/cross marks spreadsheet checklists
			# use, and enabled/disabled from config
			# exports: each refused as "not a bool"
			# while its neighbours imported.
			if s in ["true","1","yes","y","on","t",
					"✓","✔","enabled"]:
				return {"ok":true,"value":true}
			if s in ["false","0","no","n","off","","f",
					"✗","✘","✕","disabled"]:
				return {"ok":true,"value":false}
			return {"ok":false,"value":false,"error":"not a bool: " + DatumText._bounded_text(s)}
		"enum":
			if value == null or value is Array or value is Dictionary \
					or DatumText._is_packed_array(value) or value is Object \
					or not (value is String or value is StringName \
						or value is bool or value is int or value is float):
				# Color/Vector4/NodePath… would otherwise stringify and
				# could match an option spelled like their text form.
				return {"ok":false,"value":"","error":"not an enum value: " + DatumText._bounded_text(value)}
			if value is float and not is_finite(value):
				return {"ok":false,"value":"","error":"not an enum value: " + DatumText._bounded_text(value)}
			if value is float and is_finite(value) and value == floor(value) and absf(value) >= 9223372036854775808.0:
				return {"ok":false,"value":"","error":"not an enum value in 64-bit range: " + DatumText._bounded_text(value)}
			# _float_text, not str(): str(0.30000000000000004)
			# is "0.3", which silently landed on that option
			# (, as stringname already spelled it).
			var s := _integral_float_text(value) if value is float and is_finite(value) and value == floor(value) and absf(value) < 9223372036854775808.0 else DatumText._float_text(value) if value is float else str(value)
			var opts: Array = col.get("options",[]) if col.get("options",[]) is Array else []
			if opts.is_empty() or opts.has(s): return {"ok":true,"value":s}
			# Forgiving input, canonical storage: a spreadsheet
			# paste / CSV import / filter value spelled "Epic"
			# or " epic " means the epic option (ids and column
			# names already match case-insensitively, bool text
			# too) — refusing it skipped pasted rows and made
			# the Filter dialog reject the obvious spelling.
			# Exact spelling wins first, so options that differ
			# only by case or padding stay distinct; a spelling
			# matching several is refused by name, never guessed.
			# Stored drafts keep their spelling and Validate
			# still flags them (see validate's exact check).
			var stripped := s.strip_edges()
			if opts.has(stripped): return {"ok":true,"value":stripped}
			var matches: Array = []
			for o in opts:
				if str(o).to_lower() == stripped.to_lower():
					matches.append(str(o))
			if matches.size() == 1:
				return {"ok":true,"value":matches[0]}
			if matches.size() > 1:
				return {"ok":false,"value":s,"error":"ambiguous enum option: %s matches %s — use the exact spelling" % [DatumText._bounded_text(s), ", ".join(matches)]}
			return {"ok":false,"value":s,"error":"not in enum options: " + DatumText._bounded_text(s) + (" (use %s)" % ", ".join(opts.map(func(o): return str(o))) if opts.size() <= 8 else "")}
		"color":
			if value is Color:
				if not (is_finite(value.r) and is_finite(value.g) and is_finite(value.b) and is_finite(value.a)):
					return {"ok":false,"value":Color.WHITE,"error":"not a finite color"}
				return {"ok":true,"value":value}
			if typeof(value) == TYPE_PACKED_COLOR_ARRAY:
				# A packed color array is not [r, g, b]: the
				# Array(value) path below read its Colors as
				# components and refused every form .
				# One color is that color; more would drop
				# data, so refuse.
				var packed: PackedColorArray = value
				if packed.size() == 1 and is_finite(packed[0].r) \
						and is_finite(packed[0].g) \
						and is_finite(packed[0].b) \
						and is_finite(packed[0].a):
					return {"ok":true,"value":packed[0]}
				return {"ok":false,"value":Color.WHITE,"error":"not a color: " + DatumText._bounded_text(value)}
			if value is Array:
				var arr := Array(value)
				if arr.size() in [3, 4] and arr.all(func(x): return (x is int or x is float) and is_finite(float(x))):
					# Components are float32: a finite double
					# past that range constructed an inf
					# component and returned ok, so add_row
					# stored inf and destroyed the input
					# (a direct Color input refuses inf).
					var built := Color(arr[0],arr[1],arr[2],arr[3] if arr.size() == 4 else 1.0)
					if _component_underflowed(arr, [built.r, built.g, built.b, built.a]):
						return {"ok":false,"value":Color.WHITE,"error":"color component too small to store: " + DatumText._bounded_text(value)}
					if is_finite(built.r) and is_finite(built.g) \
							and is_finite(built.b) and is_finite(built.a):
						return {"ok":true,"value":built}
					return {"ok":false,"value":Color.WHITE,"error":"not a finite color"}
				return {"ok":false,"value":Color.WHITE,"error":"not a color: " + DatumText._bounded_text(value)}
			if value is Dictionary:  # {"r":1,"g":0,"b":0,"a":1} from JSON tooling
				for k in (value as Dictionary).keys():
					if not (k is String or k is StringName) \
							or str(k) not in ["r", "g", "b", "a"]:
						return {"ok":false,"value":Color.WHITE,"error":"color has unknown key %s (use r, g, b, a)" % DatumText._bounded_text(k)}
				var keys := ["r","g","b"]
				if keys.all(func(k): return value.has(k) and (value[k] is int or value[k] is float) and is_finite(float(value[k]))) \
						and (not value.has("a") or ((value["a"] is int or value["a"] is float) and is_finite(float(value["a"])))):
					var built := Color(value["r"],value["g"],value["b"],value.get("a",1.0))
					if _component_underflowed([value["r"],value["g"],value["b"],value.get("a",1.0)], [built.r, built.g, built.b, built.a]):
						return {"ok":false,"value":Color.WHITE,"error":"color component too small to store: " + DatumText._bounded_text(value)}
					if is_finite(built.r) and is_finite(built.g) \
							and is_finite(built.b) and is_finite(built.a):
						return {"ok":true,"value":built}
					return {"ok":false,"value":Color.WHITE,"error":"not a finite color"}
				return {"ok":false,"value":Color.WHITE,"error":"not a color: " + DatumText._bounded_text(value)}
			if not (value is String or value is StringName):
				# An int would otherwise be html-parsed as decimal digits,
				# silently producing a nonsense color.
				return {"ok":false,"value":Color.WHITE,"error":"not a color: " + DatumText._bounded_text(value)}
			var s := str(value).strip_edges()
			if Color.html_is_valid(s): return {"ok":true,"value":Color.html(s)}
			if s.to_lower().begins_with("color(") and s.ends_with(")"):
				var parts := s.substr(6, s.length() - 7).split(",")
				var nums := []
				for p in parts:
					var parsed := DatumText._parse_float_text(_normalize_numeric_text(str(p)))
					if not parsed.ok: nums.clear(); break
					nums.append(parsed.value)
				if parts.size() in [3, 4] and nums.size() == parts.size():
					var built := Color(nums[0],nums[1],nums[2],nums[3] if nums.size() == 4 else 1.0)
					if _component_underflowed(nums, [built.r, built.g, built.b, built.a]):
						return {"ok":false,"value":Color.WHITE,"error":"color component too small to store: " + DatumText._bounded_text(s)}
					if is_finite(built.r) and is_finite(built.g) \
							and is_finite(built.b) and is_finite(built.a):
						return {"ok":true,"value":built}
					return {"ok":false,"value":Color.WHITE,"error":"not a finite color"}
				return {"ok":false,"value":Color.WHITE,"error":"not a color: " + DatumText._bounded_text(s)}
			var named := Color.from_string(s, Color(0,0,0,-1))
			if named.a >= 0.0: return {"ok":true,"value":named}
			return {"ok":false,"value":Color.WHITE,"error":"not a color: " + DatumText._bounded_text(s)}
		"vector2","vector3":
			var want := 2 if type == "vector2" else 3
			if (type=="vector2" and value is Vector2) or (type=="vector3" and value is Vector3):
				var comps: Array = [value.x, value.y] if want == 2 else [value.x, value.y, value.z]
				if not comps.all(func(x): return is_finite(x)):
					return {"ok":false,"value":default_for(type),"error":"not a finite vector"}
				return {"ok":true,"value":value}
			if value is Dictionary:  # {"x":1,"y":2} from JSON tooling
				var keys := ["x","y"] if want == 2 else ["x","y","z"]
				for k in (value as Dictionary).keys():
					if not (k is String or k is StringName) \
							or str(k) not in keys:
						return {"ok":false,"value":default_for(type),"error":"vector has unknown key %s (use %s)" % [DatumText._bounded_text(k), ", ".join(keys)]}
				if keys.all(func(k): return value.has(k)):
					value = keys.map(func(k): return value[k])
			if value is Array or typeof(value) in [TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY]:
				var arr := Array(value)
				if arr.size() == want and arr.all(func(x): return (x is int or x is float) and is_finite(float(x))):
					# Float32 components, as color above: a
					# finite double past the range built an
					# inf component and returned ok.
					var built_v: Variant = Vector2(arr[0],arr[1]) if want==2 else Vector3(arr[0],arr[1],arr[2])
					if _component_underflowed(arr, [built_v.x, built_v.y] if want == 2 else [built_v.x, built_v.y, built_v.z]):
						return {"ok":false,"value":default_for(type),"error":"vector component too small to store: " + DatumText._bounded_text(value)}
					if is_finite(built_v.x) and is_finite(built_v.y) \
							and (want == 2 or is_finite(built_v.z)):
						return {"ok":true,"value":built_v}
					return {"ok":false,"value":default_for(type),"error":"not a finite vector"}
				if arr.size() == want and arr.all(func(x): return (x is String or x is StringName) and DatumText._parse_float_text(_normalize_numeric_text(str(x))).ok):
					var sn := arr.map(func(x): return DatumText._parse_float_text(_normalize_numeric_text(str(x))).value)
					var built_s: Variant = Vector2(sn[0],sn[1]) if want==2 else Vector3(sn[0],sn[1],sn[2])
					if _component_underflowed(sn, [built_s.x, built_s.y] if want == 2 else [built_s.x, built_s.y, built_s.z]):
						return {"ok":false,"value":default_for(type),"error":"vector component too small to store: " + DatumText._bounded_text(value)}
					if is_finite(built_s.x) and is_finite(built_s.y) \
							and (want == 2 or is_finite(built_s.z)):
						return {"ok":true,"value":built_s}
					return {"ok":false,"value":default_for(type),"error":"not a finite vector"}
				return {"ok":false,"value":default_for(type),"error":"bad vector: " + DatumText._bounded_text(value)}
			if want == 2 and value is Vector2i:
				return {"ok":true,"value":Vector2(value)}
			if want == 3 and value is Vector3i:
				return {"ok":true,"value":Vector3(value)}
			if not (value is String or value is StringName):
				# NodePath("1,2") / Vector3i text would otherwise parse as a
				# vector; only real text (and Vector*i above) may.
				return {"ok":false,"value":default_for(type),"error":"bad vector: " + DatumText._bounded_text(value)}
			var parts := str(value).replace("(","").replace(")","").split(",")
			if parts.size() != want: return {"ok":false,"value":default_for(type),"error":"bad vector: " + DatumText._bounded_text(value)}
			var nums := []
			for p in parts:
				var parsed := DatumText._parse_float_text(_normalize_numeric_text(str(p)))
				if not parsed.ok:
					return {"ok":false,"value":default_for(type),"error":"bad vector: " + DatumText._bounded_text(value)}
				nums.append(parsed.value)
			var built_t: Variant = Vector2(nums[0],nums[1]) if want==2 else Vector3(nums[0],nums[1],nums[2])
			if _component_underflowed(nums, [built_t.x, built_t.y] if want == 2 else [built_t.x, built_t.y, built_t.z]):
				return {"ok":false,"value":default_for(type),"error":"vector component too small to store: " + DatumText._bounded_text(value)}
			if is_finite(built_t.x) and is_finite(built_t.y) \
					and (want == 2 or is_finite(built_t.z)):
				return {"ok":true,"value":built_t}
			return {"ok":false,"value":default_for(type),"error":"not a finite vector"}
		"texture","scene","resource","ref":
			if value is Resource:
				if type == "ref":
					# A Resource is not a row id; its path would otherwise
					# be stored and then reported as a dangling ref.
					return {"ok":false,"value":"","error":"not a ref (a Resource is not a row id): " + value.resource_path}
				if value.resource_path.is_empty():
					return {"ok":false,"value":"","error":"resource has no path (unsaved); save it first"}
				return {"ok":true,"value":value.resource_path}
			if value is Array or value is Dictionary or value is bool \
					or DatumText._is_packed_array(value) or value is Object \
					or not (value == null or value is String \
						or value is StringName or value is int or value is float):
				# str() of these would otherwise be stored as a path/row id
				# ("<Node#123>", "[\"oak\"]", "(1, 0, 0, 1)").
				return {"ok":false,"value":"","error":"not a %s: %s" % [type, DatumText._bounded_text(value)]}
			if value is float:
				if not is_finite(value) or value != floor(value) or absf(value) >= 9223372036854775808.0:
					return {"ok":false,"value":"","error":"not a %s in 64-bit range: %s" % [type, DatumText._bounded_text(value)]}
				return {"ok":true,"value":_integral_float_text(value)}
			return {"ok":true,"value":str(value).strip_edges() if value != null else ""}
		"stringname":
			# Like string, minus the textification of colors/vectors/
			# resources: a StringName is an identifier, so only text
			# and plain scalars (123 -> &"123", true -> &"true") land.
			if value == null: return {"ok":true,"value":&""}
			if value is StringName: return {"ok":true,"value":value}
			if value is String: return {"ok":true,"value":StringName(value)}
			if value is bool or value is int:
				return {"ok":true,"value":StringName(str(value))}
			if value is float and is_finite(value):
				if value == floor(value) and absf(value) < 9223372036854775808.0:
					return {"ok":true,"value":StringName(_integral_float_text(value))}
				return {"ok":true,"value":StringName(DatumText._float_text(value))}
			return {"ok":false,"value":&"","error":"not a stringname: " + DatumText._bounded_text(value)}
		"random_range":
			return _coerce_random_range(value)
		"struct":
			return _coerce_struct(value, col)
		"curve":
			return _coerce_curve(value)
		"gradient":
			return _coerce_gradient(value)
		"string":
			if value is Array or value is Dictionary or DatumText._is_packed_array(value):
				return {"ok":false,"value":"","error":"not a string: " + DatumText._bounded_text(value)}
			if value is Resource: return {"ok":true,"value":value.resource_path}
			if value is Object:
				# "<Node#123>" is not data; storing it silently was corruption.
				return {"ok":false,"value":"","error":"not a string: " + DatumText._bounded_text(value)}
			if value is Color or value is Vector2 or value is Vector3:
				return {"ok":true,"value":DatumText.value_to_text(value)}
			if value is float and not is_finite(value):
				return {"ok":false,"value":"","error":"not a string (not a finite number): " + DatumText._bounded_text(value)}
			if not (value == null or value is String or value is StringName \
					or value is bool or value is int or value is float):
				# Vector4/NodePath/Rect2… stringified into cells.
				return {"ok":false,"value":"","error":"not a string: " + DatumText._bounded_text(value)}
			if value is float and value == floor(value) and absf(value) < 9223372036854775808.0:
				return {"ok":true,"value":_integral_float_text(value)}
			# _float_text, not str(): str() rounds a double
			# to ~6 significant digits, so 0.30000000000000004
			# stored as "0.3" .
			if value is float:
				return {"ok":true,"value":DatumText._float_text(value)}
			return {"ok":true,"value":str(value) if value != null else ""}
		_:
			# Unknown type (hand-edited "Int"/"matrix") would otherwise fall
			# into the string branch, so set_cell would store text into a
			# numeric column while validate() would flag the schema.
			return {"ok":false,"value":"","error":"unknown column type: " + type}
