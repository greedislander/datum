@tool
extends RefCounted
## Pure editor helpers: struct-field schema reading and
## the struct-field spec text the column dialogs edit
## ("hp:int, tags:array(int), pos:struct(x:float, y:float)").
## Static and stateless — no editor state, no controls.
## DatumTable is the only dependency (deep copy + the core's
## struct field type list).

## Struct field types: the scalars plus array /
## curve / gradient / nested struct fields. Mirrors core
## STRUCT_FIELD_TYPES when the core carries the composite
## types; until then the editor still parses/previews them and
## the core refusal names the limit on Apply.
## Enum options as dialog hint text, bounded: the
## filter/bulk/fill hints joined every option with
## str(), so a hand-edited column with a cyclic option
## ERROR-spammed and 10k options froze the dialog open.
## Display only — the editable options field keeps the
## exact text below.
static func options_hint_text(col: Dictionary) -> String:
	var opts: Array = col.get("options", []) \
		if col.get("options") is Array else []
	var parts: Array = []
	var used := 0
	for o in opts:
		var text := DatumTable._name_text(o)
		if used + text.length() > 240:
			var room := maxi(240 - used, 0)
			parts.append(text.left(room) + "… (%d options)"
				% opts.size())
			break
		parts.append(text)
		used += text.length() + 1
	return "|".join(parts)


## Enum options as the editable dialog field text:
## exact for stored strings (the unchanged-field check
## compares against this), bounded name text for a
## corrupt non-string option instead of str() on a
## container/cyclic value.
static func options_edit_text(col: Dictionary) -> String:
	var opts: Array = col.get("options", []) \
		if col.get("options") is Array else []
	return "|".join(opts.map(
		func(o): return DatumTable._name_text(o)))


static func struct_field_types() -> Array:
	var out := ["string", "stringname", "int", "float", "bool",
		"enum", "color", "vector2", "vector3",
		"array", "curve", "gradient", "struct"]
	for t in DatumTable.STRUCT_FIELD_TYPES:
		if str(t) not in out:
			out.append(str(t))
	return out

## Scalar element types an array field may hold (array(int),
## array(enum(a|b)), array(struct(...)) — one container level
## inside the field, like a column).
static func struct_field_element_types() -> Array:
	# Mirrors core STRUCT_ARRAY_ELEMENT_TYPES: scalars + ref
	# (enum rides with its options, handled in the parser).
	return ["string", "stringname", "int", "float", "bool",
		"color", "vector2", "vector3", "ref"]

## Struct fields as [{name, type, ...}, ...] whatever shape
## the schema stored; invalid entries are dropped here and
## left for validate() to name. Composite fields keep their
## element_type / inner_type / nested fields and any
## other stored key, so an Edit Column round-trip cannot
## silently strip a nested schema it did not understand.
static func struct_fields_of(c: Dictionary) -> Array:
	var raw = c.get("fields", [])
	var out: Array = []
	if raw is Dictionary:
		for k in raw:
			# _name_text, not str(): a container/cyclic
			# name or type stringified with an engine
			# recursion ERROR and a kilobyte of spec text.
			out.append({"name": DatumTable._name_text(k),
				"type": DatumTable._name_text(raw[k])
					.strip_edges().to_lower()})
	elif raw is Array:
		for f in raw:
			if f is Dictionary:
				var entry: Dictionary = DatumTable._deep_copy(f)
				entry["name"] = DatumTable._name_text(
					f.get("name", ""))
				entry["type"] = DatumTable._name_text(
					f.get("type", "string")) \
					.strip_edges().to_lower()
				if f.get("options") is Array \
						and not (f["options"] as Array).is_empty():
					entry["options"] = Array(f["options"]).map(
						func(o): return DatumTable._name_text(o))
				elif entry.has("options") and (not (
						entry["options"] is Array)
						or (entry["options"] as Array).is_empty()):
					entry.erase("options")
				if entry.type == "struct" \
						or (entry.type == "array" and str(
							entry.get("element_type", "")) == "struct"):
					entry["fields"] = struct_fields_of(entry)
				out.append(entry)
			elif f is Array and (f as Array).size() >= 2:
				out.append({"name": DatumTable._name_text(f[0]),
					"type": DatumTable._name_text(f[1])
						.strip_edges().to_lower()})
			elif f is String or f is StringName:
				var bits := str(f).split(":", false, 1)
				if bits.size() == 2:
					var parsed := parse_struct_fields(str(f))
					if parsed.ok:
						out.append_array(parsed.fields)
					else:
						out.append({"name": bits[0].strip_edges(),
							"type": bits[1].strip_edges().to_lower()})
	return out.filter(func(f): return str(f.name) != "")

## Fields back to the text the dialogs edit:
## "hp:int, tags:array(int), pos:struct(x:float, y:float)".
static func struct_fields_text(c: Dictionary) -> String:
	var parts: Array = []
	for f in struct_fields_of(c):
		parts.append("%s:%s" % [str(f.name), field_spec_text(f)])
	return ", ".join(parts)

## Percent-escaping for spec text, mirroring the core's
## type_spec encoding: enum options / ref paths may carry
## | ) , : characters, and unescaped they corrupted the
## schema on a dialog round-trip (option "a|b" came back as
## two options). Encoding % first keeps it reversible.
static func _spec_encode(text: String) -> String:
	return _encode_edge_space(text.replace("%", "%25")
		.replace("|", "%7C").replace(")", "%29")
		.replace("(", "%28").replace(",", "%2C")
		.replace(":", "%3A").replace("\n", "%0A")
		.replace("\r", "%0D"))


## The parser strips each segment, so a leading/trailing
## space or tab in an enum option / ref path was silently
## eaten on a dialog round-trip (" a" came back "a").
## Encode only the edge whitespace; inner spaces and the
## res:// spelling stay readable.
static func _encode_edge_space(text: String) -> String:
	var out := text
	while out.begins_with(" ") or out.begins_with("\t"):
		out = ("%20" if out[0] == " " else "%09") \
			+ out.substr(1)
	while out.ends_with(" ") or out.ends_with("\t"):
		out = out.substr(0, out.length() - 1) \
			+ ("%20" if out[out.length() - 1] == " " \
				else "%09")
	return out


static func _spec_decode(text: String) -> String:
	var out := ""
	var i := 0
	while i < text.length():
		if text[i] == "%" and i + 2 < text.length() \
				and text.substr(i + 1, 2).is_valid_hex_number():
			out += char(text.substr(i + 1, 2).hex_to_int())
			i += 3
		else:
			out += text[i]
			i += 1
	return out


## Ref paths keep res:// readable: escape only what breaks
## spec parsing (same set the core's type_spec uses).
static func _ref_encode(text: String) -> String:
	# "(" too: unescaped it raised the split depth, so
	# "ref(res://items (old).tres), hp:int" swallowed the
	# hp field into the path and the whole spec refused.
	return _encode_edge_space(text.replace("%", "%25")
		.replace(")", "%29").replace("(", "%28")
		.replace(",", "%2C").replace("\n", "%0A")
		.replace("\r", "%0D"))


## Enum options from spec text -> {ok, error, options}:
## empty segments and duplicates are refused by name instead
## of silently dropped/kept.
static func _parse_enum_options(fname: String,
		inside: String) -> Dictionary:
	var opts: Array = []
	for raw in inside.split("|"):
		var opt := _spec_decode(str(raw).strip_edges())
		if opt == "":
			return {"ok": false, "options": [],
				"error": "Struct field %s: enum options must not be empty, e.g. %s:enum(common|rare)." % [fname, fname]}
		if opts.has(opt):
			return {"ok": false, "options": [],
				"error": "Struct field %s: duplicate enum option '%s'." % [fname, opt]}
		opts.append(opt)
	return {"ok": true, "error": "", "options": opts}


## One field's type in spec syntax (the core's parse_type_spec
## spelling): enum(a|b), array(int), array(array(int)),
## struct(x:float), curve, gradient.
static func field_spec_text(f: Dictionary) -> String:
	var type := DatumTable._name_text(f.get("type", "string"))
	match type:
		"enum":
			var opts: Array = f.get("options", []) \
				if f.get("options") is Array else []
			return "enum(%s)" % "|".join(
				opts.map(func(o): return _spec_encode(
					DatumTable._name_text(o)))) \
				if not opts.is_empty() else "enum"
		"array":
			var elem := DatumTable._name_text(
				f.get("element_type", "string")) \
				.strip_edges().to_lower()
			if elem == "array":
				return "array(array(%s))" % DatumTable._name_text(
					f.get("inner_type", "string"))
			if elem == "struct":
				return "array(struct(%s))" % struct_fields_text(f)
			if elem == "enum":
				var eopts: Array = f.get("options", []) \
					if f.get("options") is Array else []
				return "array(enum(%s))" % "|".join(
					eopts.map(func(o): return _spec_encode(
					DatumTable._name_text(o))))
			if elem == "ref":
				var rt := DatumTable._name_text(
					f.get("ref_table", ""))
				return "array(ref(%s))" % _ref_encode(rt) if rt != "" \
					else "array(ref)"
			return "array(%s)" % elem
		"struct":
			return "struct(%s)" % struct_fields_text(f)
		"ref":
			var frt := DatumTable._name_text(
				f.get("ref_table", ""))
			return "ref(%s)" % _ref_encode(frt) if frt != "" else "ref"
		_:
			return type

## "hp:int, rarity:enum(common|rare), tags:array(int),
## falloff:curve, tint:gradient, pos:struct(x:float, y:float)"
## -> {ok, error, fields:[{name,type,options?,element_type?,
## inner_type?,fields?}]}. Names must be identifiers (they
## become dict keys code reads), unique, not "id". Composite
## field types nest in spec syntax, bounded: a
## struct inside a struct/array is one extra level, deeper
## nesting is refused by name here (the core judges finally).
static func parse_struct_fields(text: String) -> Dictionary:
	return parse_struct_fields_at(text, 0)

static func parse_struct_fields_at(text: String, depth: int) -> Dictionary:
	var fields: Array = []
	var seen := {}
	for chunk in split_top_level(text):
		var part := str(chunk).strip_edges()
		if part == "":
			continue
		var colon := top_level_colon(part)
		if colon < 0:
			return {"ok": false, "fields": [],
				"error": "Struct field '%s' must look like name:type (e.g. hp:int)." % part}
		var fname := part.substr(0, colon).strip_edges()
		var spec := part.substr(colon + 1).strip_edges()
		if not fname.is_valid_identifier() or fname == "id":
			return {"ok": false, "fields": [],
				"error": "Struct field name must be a valid identifier (not 'id'): %s" % fname}
		if seen.has(fname.to_lower()):
			return {"ok": false, "fields": [],
				"error": "Duplicate struct field: " + fname}
		var parsed := parse_field_spec(fname, spec, depth)
		if not parsed.ok:
			return {"ok": false, "fields": [],
				"error": str(parsed.error)}
		seen[fname.to_lower()] = true
		var entry: Dictionary = parsed.field
		entry["name"] = fname
		fields.append(entry)
	if fields.is_empty():
		return {"ok": false, "fields": [],
			"error": "Struct needs at least one field, e.g. hp:int, mp:int."}
	if fields.size() > 64:
		return {"ok": false, "fields": [],
			"error": "Struct has %d fields, above the 64-field limit." % fields.size()}
	return {"ok": true, "error": "", "fields": fields}

## Split on commas at parenthesis depth 0, so
## struct(x:float, y:float) stays one chunk.
static func split_top_level(text: String) -> Array:
	var chunks: Array = []
	var depth := 0
	var cur := ""
	for ch in text:
		if ch == "(":
			depth += 1
		elif ch == ")":
			depth = maxi(0, depth - 1)
		if ch == "," and depth == 0:
			chunks.append(cur)
			cur = ""
		else:
			cur += ch
	chunks.append(cur)
	return chunks

## First ":" at parenthesis depth 0 (the name:type split; a
## nested struct's own colons sit inside its parentheses).
static func top_level_colon(text: String) -> int:
	var depth := 0
	for i in text.length():
		var ch := text[i]
		if ch == "(":
			depth += 1
		elif ch == ")":
			depth = maxi(0, depth - 1)
		elif ch == ":" and depth == 0:
			return i
	return -1

## One field type spec -> {ok, error, field:{type, ...}}.
## depth counts struct nesting: the column's struct is 0, a
## struct field / array(struct) inside it is 1, deeper is
## refused instead of recursing on hostile text.
static func parse_field_spec(fname: String, spec: String,
		depth: int) -> Dictionary:
	var lower := spec.strip_edges().to_lower()
	if lower.ends_with("[]"):
		# int[] spelling of array(int), like column specs.
		return parse_field_spec(fname,
			"array(%s)" % spec.strip_edges().substr(
				0, spec.strip_edges().length() - 2), depth)
	if lower.begins_with("enum(") and lower.ends_with(")"):
		var parsed_opts := _parse_enum_options(fname,
			spec.substr(5, spec.length() - 6))
		if not parsed_opts.ok:
			return {"ok": false, "field": {},
				"error": str(parsed_opts.error)}
		return {"ok": true, "error": "",
			"field": {"type": "enum",
				"options": parsed_opts.options}}
	if lower.begins_with("array(") and lower.ends_with(")"):
		var inside := spec.substr(6, spec.length() - 7).strip_edges()
		var inner_lower := inside.to_lower()
		if inner_lower.begins_with("array(") \
				or inner_lower.begins_with("struct(") \
				or inner_lower in ["array", "struct", "curve",
					"gradient"]:
			return {"ok": false, "field": {},
				"error": "Struct field %s: array(%s) is deeper than one struct level (struct array fields hold scalar/enum/ref elements only)." % [fname, inside]}
		if inner_lower == "ref" or (inner_lower.begins_with("ref(")
				and inner_lower.ends_with(")")):
			var rt := _spec_decode(inside.substr(4,
				inside.length() - 5).strip_edges()) \
				if inner_lower != "ref" else ""
			return {"ok": true, "error": "",
				"field": {"type": "array",
					"element_type": "ref", "ref_table": rt}}
		if inner_lower.begins_with("enum(") \
				and inner_lower.ends_with(")"):
			var parsed_eopts := _parse_enum_options(fname,
				inside.substr(5, inside.length() - 6))
			if not parsed_eopts.ok:
				return {"ok": false, "field": {},
					"error": str(parsed_eopts.error)}
			return {"ok": true, "error": "",
				"field": {"type": "array",
					"element_type": "enum",
					"options": parsed_eopts.options}}
		if inner_lower not in struct_field_element_types():
			return {"ok": false, "field": {},
				"error": "Struct field %s: unknown element type '%s' (use array(%s) or array(enum(common|rare)))." % [fname, inside, "/".join(struct_field_element_types())]}
		return {"ok": true, "error": "",
			"field": {"type": "array",
				"element_type": inner_lower}}
	if lower.begins_with("struct(") and lower.ends_with(")"):
		if depth >= 1:
			return {"ok": false, "field": {},
				"error": "Struct field %s: structs nest one level only (a struct field inside a nested struct is too deep)." % fname}
		var sub := parse_struct_fields_at(
			spec.substr(7, spec.length() - 8), depth + 1)
		if not sub.ok:
			return {"ok": false, "field": {},
				"error": "Struct field %s: %s" % [fname, str(sub.error)]}
		return {"ok": true, "error": "",
			"field": {"type": "struct", "fields": sub.fields}}
	if lower.begins_with("ref(") and lower.ends_with(")"):
		var frt := _spec_decode(
			spec.substr(4, spec.length() - 5).strip_edges())
		return {"ok": true, "error": "",
			"field": {"type": "ref", "ref_table": frt}}
	if lower == "enum":
		return {"ok": false, "field": {},
			"error": "Struct field %s: enum needs options, e.g. %s:enum(common|rare)." % [fname, fname]}
	if lower in ["array", "struct"]:
		return {"ok": false, "field": {},
			"error": "Struct field %s: %s needs its inner shape, e.g. %s:%s." % [fname, lower, fname,
				"array(int)" if lower == "array"
				else "struct(x:float, y:float)"]}
	if lower not in struct_field_types():
		return {"ok": false, "field": {},
			"error": "Struct field %s: unknown type '%s' (use %s, array(int), struct(x:float))." % [fname, spec, "/".join(struct_field_types())]}
	return {"ok": true, "error": "", "field": {"type": lower}}


## Quick Actions palette ranking: score one action
## against the typed query, -1 when it does not match at all.
## Every query word must match somewhere (label first, then the
## keywords — the menu tooltip, so "excel" finds the
## XLSX actions); a word matches as a
## substring or, failing that, as a subsequence ("pvt" still
## finds Pivot). Label hits outrank keyword hits and earlier /
## word-start hits outrank mid-word ones, so the action the
## user named sorts above actions that merely mention it.
## Empty query scores 0 for everything: the palette then shows
## its curated group order untouched.
## Query words split on any whitespace, not just the
## plain space: a pasted tab/NBSP-separated query
## ("merge\tcsv" from a spreadsheet, NBSP from a web
## page) was one impossible token and matched nothing
## in the palette / Help / texture searches that promise
## whitespace-separated words.
static func _query_words(query: String) -> Array:
	var out: Array = []
	var word := ""
	for ch in query:
		var cp := ch.unicode_at(0)
		if cp == 0x20 or cp == 0x09 or cp == 0x0A or cp == 0x0D \
				or cp == 0x00A0 or cp == 0x1680 \
				or (cp >= 0x2000 and cp <= 0x200A) \
				or cp == 0x202F or cp == 0x205F or cp == 0x3000:
			if word != "":
				out.append(word)
				word = ""
		else:
			word += ch
	if word != "":
		out.append(word)
	return out

## Search-only Arabic normalization (the one copy:
## EditorText._normalize_search delegates here so the
## palette/texture/help searches fold exactly like the
## grid/Inspector/browser searches): tashkeel and
## tatweel dropped, أ إ آ ٱ as ا, ة as ه, ى as ي,
## Arabic-Indic digits as Western, pasted tab/NBSP as a
## space. Lower-cases too; idempotent.
static func _normalize_search(s: String) -> String:
	var out := ""
	for ch in s.to_lower():
		var cp := ch.unicode_at(0)
		if cp == 0x09 or cp == 0x0A or cp == 0x0D \
				or cp == 0x00A0 or cp == 0x1680 \
				or (cp >= 0x2000 and cp <= 0x200A) \
				or cp == 0x202F or cp == 0x205F or cp == 0x3000:
			out += " "  # pasted tab/NBSP reads as a space
		elif cp == 0x0640 or (cp >= 0x064B and cp <= 0x065F) \
				or cp == 0x0670 \
				or (cp >= 0x06D6 and cp <= 0x06DC) \
				or (cp >= 0x06DF and cp <= 0x06E4) \
				or cp == 0x06E7 or cp == 0x06E8 \
				or (cp >= 0x06EA and cp <= 0x06ED):
			continue  # tashkeel / tatweel
		elif cp in [0x0622, 0x0623, 0x0625, 0x0671]:
			out += "\u0627"  # أ إ آ ٱ -> ا
		elif cp == 0x0629:
			out += "\u0647"  # ة -> ه
		elif cp == 0x0649:
			out += "\u064A"  # ى -> ي
		elif cp >= 0x0660 and cp <= 0x0669:
			out += str(cp - 0x0660)
		elif cp >= 0x06F0 and cp <= 0x06F9:
			out += str(cp - 0x06F0)
		elif cp == 0x066B:
			out += "."  # Arabic decimal separator
		elif cp == 0x066C:
			continue  # Arabic thousands separator
		else:
			out += ch
	return out

static func palette_score(query: String, label: String,
		keywords: String = "") -> int:
	# Fold Arabic spelling on both sides like every other
	# search box: a column named الأسلحة was unfindable
	# here by الاسلحه while the grid search found it.
	var q := _normalize_search(query.strip_edges())
	if q == "":
		return 0
	var lab := _normalize_search(label)
	var key := _normalize_search(keywords)
	var total := 0
	for word in _query_words(q):
		var w := str(word)
		var at := lab.find(w)
		if at >= 0:
			total += 100 - mini(at, 40)
			if at == 0 or lab[at - 1] in " —-·(/":
				total += 25
			continue
		if key.find(w) >= 0:
			total += 30
			continue
		if _is_subsequence(w, lab):
			total += 15
			continue
		if _is_subsequence(w, key):
			total += 5
			continue
		return -1
	return total


## Row-search words: the search box ANDs its words like
## the Row Editor property filter and the palette — "sword
## epic" finds a row whose name says sword and whose rarity
## says epic, instead of demanding the whole phrase inside
## one cell. Lower-cased, whitespace-split, empties dropped;
## a single word is the old whole-phrase search unchanged.
static func search_words(query: String) -> Array:
	var out: Array = []
	for word in _query_words(query.to_lower()):
		out.append(str(word))
	return out


static func _is_subsequence(needle: String, hay: String) -> bool:
	var i := 0
	for ch in hay:
		if i < needle.length() and ch == needle[i]:
			i += 1
	return i >= needle.length()
