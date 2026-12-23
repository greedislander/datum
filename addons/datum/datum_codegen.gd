class_name DatumCodegen
extends RefCounted
## Schema -> typed GDScript row class codegen.
## var res := DatumCodegen.generate_to_file(table, "res://data/weapons_row.gd")
## # then, in game code:
## var sword: WeaponsRow = WeaponsRow.from_table(table, "sword")
## print(sword.damage, " ", sword.rarity_name())
## One class per table: typed field per column, an enum per enum column
## (stored value stays the option string in the table / to_dictionary()),
## an Id enum of the row ids (WeaponsRow.Id.SWORD, with ID_VALUES,
## id_value()/id_from_value() and from_id(table, Id.SWORD); omitted
## with a warning when the table has no rows or duplicate/empty ids),
## from_row(Dictionary) (flat get_row form, or a raw stored
## {"id": …, "values": {…}} row) / from_table / all_from_table
## (all typed to return the row class / Array[row class], so
## `var sword := WeaponsRow.from_table(…)` infers WeaponsRow;
## only a class_name that is a @GlobalScope enum name — Key,
## Error, … — returns untyped, as `-> Key` would name the
## native enum), pick_random_from_table (typed mirror of
## DatumTable.pick_random, null on an empty table),
## query_from_table(table,
## conditions) (typed mirror of DatumTable.query_rows, in/not_in
## included: {ok, error, rows} with rows as Array[row class],
## ok=false naming the bad condition), to_dictionary() /
## to_numeric_dictionary() (int/float columns only),
## load_<column>() for texture/scene/resource path columns, and
## resolve_<column>() for ref columns (array-of-ref included).
## generate_row_id_enum_source/_to_file emit just the ids as their own
## class (WeaponsId.Id.SWORD) for code that only needs the constants.
## Array columns become typed Array[T] fields (array-of-enum included).
## stringname columns (and array elements) become StringName fields;
## random_range columns become Dictionary fields ({"min": float,
## "max": float}, the stored form) with a roll_<column>(rng) helper
## returning a uniform float in [min, max] (NAN if the field was
## hand-set to an invalid range). Column categories are editor
## grouping only and do not appear in the generated class; the
## table's editor_meta Dictionary is editor state and is
## likewise not emitted.
## Nested arrays (element_type "array" + inner_type, deeper via an
## "element" spec Dictionary or inner_type as a spec Dictionary)
## become Array[Array] fields whose inner arrays are real typed
## Array[T] values built by the generated coerce helper —
## Array[Array[T]] itself is a GDScript parse error ("Nested typed
## collections are not supported", verified 4.7.2 + 4.8), so the
## outer field cannot spell the inner type. Array-of-enum nested
## the same way keeps its enum + <column>_names() (Array[Array] of
## option strings). Struct columns (type "struct", fields =
## [{name, type, options?, …}]) become a typed inner class per
## struct column (StatsValue for column "stats"; array-of-struct
## is Array[StatsValue]) with typed fields, its own enums,
## from_dictionary()/to_dictionary() and sample/roll/load/resolve
## helpers for its fields; struct fields may themselves be arrays
## (nested included), structs, enums, curves, gradients and
## random ranges. Core stores ref, array(scalar/enum/ref), curve,
## gradient and one nested struct level as struct fields; deeper
## shapes still generate, with the superset warning below. Weird struct field names ("max hp", "class",
## "café") are sanitized to valid identifiers for the field while
## the exact name stays the Dictionary key. Curve columns store
## {"points": [[x, y], …]} and gradient columns {"stops":
## [[offset, "#hex"], …]}; both become Dictionary fields (the
## stored form, points/stops sorted; a curve's non-linear
## "easing" rides along, absent = linear) with
## sample_<column>(x) (the cell's easing bends the fraction —
## ease_in/smoothstep/catmull_rom/…, flat past the ends, NAN
## for an invalid hand-set field) / sample_<column>(t) -> Color
## (transparent black when invalid). Empty points/stops is the
## cleared cell (samples NAN/transparent); duplicate x/offset
## and unknown easings are refused, like DatumTable.coerce.
## Array-of-curve/gradient/random_range get
## sample_/roll_<column>(index, …). Core bounds nesting at one
## extra level with a scalar inner type and struct fields at
## scalar/ref/array(scalar/enum/ref)/curve/gradient/one nested
## struct; codegen also generates deeper shapes, with a warning
## (and a header note) that DatumTable core does not store them. REGENERATION: after changing
## struct fields, a nested element type, or a curve/gradient
## column, regenerate the row class — an old generated file keeps
## the old shape (and samples curves linearly) and silently
## defaults the new parts.
## Generated files carry a marker comment; generate_to_file refuses to
## overwrite a file without it, or to reuse a class_name that already
## lives at a different path. A class_name hiding an autoload
## singleton or a foreign global script class is refused up front
## (it would not parse); enum names avoid autoloads the same way
## they avoid global classes. A class_name override equal to a
## generated helper's local ("out", "row", "table", …) is refused
## the same way — the typed returns would name the local.

# Generated files carry this marker; the overwrite guards
# only replace files that carry it.
const MARKER := "# Generated by Datum (datum_codegen.gd)"
const TABLE_MARKER := "# Datum-Table: "
const SOURCE_MARKER := "# Datum-Source: "
const RESERVED := ["and","as","assert","await","break","breakpoint","class","class_name",
	"const","continue","elif","else","enum","extends","false","for","func","if","in","is",
	"match","namespace","not","null","or","pass","preload","return","self","setget","signal",
	"static","super","tool","trait","true","var","void","while","yield",
	# Built-in type names: shadowing them as a field/enum/class name breaks
	# parsing/typing (verified: var AABB / enum Color / class_name Vector4i).
	"AABB","Array","Basis","bool","Callable","Color","Dictionary","float","int","Node",
	"NodePath","Object","PackedByteArray","PackedColorArray","PackedFloat32Array",
	"PackedFloat64Array","PackedInt32Array","PackedInt64Array","PackedScene",
	"PackedStringArray","PackedVector2Array","PackedVector3Array","PackedVector4Array",
	"Plane","Projection","Quaternion","Rect2","Rect2i","RefCounted","Resource","RID",
	"Signal","String","StringName","Texture2D","Transform2D","Transform3D","Variant",
	"Vector2","Vector2i","Vector3","Vector3i","Vector4","Vector4i",
	# Addon globals + ResourceLoader: generated code references them, so a
	# field/enum/class with one of these names shadows the real thing.
	"DatumTable","Datum","DatumRowRef","DatumCodegen","ResourceLoader"]
# @GlobalScope enum type names: not ClassDB classes, so the
# ClassDB check misses them, but `enum Key` / `var key: Key`
# resolves the annotation to the native enum and does not parse
# (column "key", "error", "side", "key_location", …). Only the
# enum-type position breaks — a field or class_name with one of
# these names parses — so they seed the enum-name planner only.
const GLOBAL_ENUMS := ["ClockDirection","Corner","Error","EulerOrder",
	"HorizontalAlignment","InlineAlignment","JoyAxis","JoyButton","Key",
	"KeyLocation","KeyModifierMask","MethodFlags","MIDIMessage",
	"MouseButton","MouseButtonMask","Orientation","PropertyHint",
	"PropertyUsageFlags","Side","VerticalAlignment"]
const ELEMENT_TYPES := ["string","stringname","int","float","bool","enum","color","vector2","vector3","texture","scene","resource","ref","array","struct","curve","gradient","random_range"]
# Types codegen handles through the recursive spec path (nested
# arrays, structs, curves, gradients) instead of the flat scalar
# path. A column is "new" when its type is one of these, or it is
# an array whose element kind is one of these / random_range.
const SPEC_TYPES := ["struct","curve","gradient"]
const SPEC_ELEMENT_TYPES := ["array","struct","curve","gradient","random_range"]
const SCALAR_TYPES := ["string","stringname","int","float","bool","color","vector2","vector3","texture","scene","resource","ref","random_range"]
const MAX_SPEC_DEPTH := 8
const MAX_SPEC_NODES := 512
const BASE_HELPERS := ["from_row","from_table","all_from_table","from_rows","to_dictionary","to_numeric_dictionary","_init",
	"pick_random_from_table",
	"query_from_table"]
# Field names that would collide with the generated API or a native
# RefCounted member (var from_row + static func from_row does not parse;
# var script / var script_changed / var property_list_changed redefine
# a native property/signal). Renamed with a trailing "_".
const FIELD_RESERVED := ["from_row","from_table","all_from_table","from_rows","to_dictionary","to_numeric_dictionary","_init","_to_string","script","script_changed","property_list_changed","_",
	"pick_random_from_table",
	"query_from_table"]
# Locals/parameters of the generated helpers whose return type is
# the row class (or Array[row class]): a class_name override equal
# to one of these ("out", "row", "table", …) makes `-> out` name
# the local, and the generated file does not parse ("Local
# variable \"out\" cannot be used as a type"). The derived name
# (…Row) never hits this; refuse the override up front, like "id".
const GENERATED_LOCALS := ["row","r","src","key","raw_id","table","row_id","v",
	"out","rows","conditions","res","rng","weight_column","count"]
static var _session_paths := {}  # class_name -> path generated this session
static var _session_owners := {}  # class+kind -> [instance_id, source_path]

## "Weapons" -> "WeaponsRow", "armory items" -> "ArmoryItemsRow".
static func class_name_for_table(table: DatumTable) -> String:
	var base := _pascal(str(table.table_name) if table else "")
	if base.is_empty(): base = "Table"
	if base[0].is_valid_int(): base = "Table" + base
	if not base.ends_with("Row"): base += "Row"
	return base

## Suggested save path for the editor dialog: res://data/weapons_row.gd
static func default_path_for(table: DatumTable) -> String:
	return "res://data/" + class_name_for_table(table).to_snake_case() + ".gd"

## "Weapons" -> "WeaponsId" (standalone row-id enum class).
static func id_class_name_for_table(table: DatumTable) -> String:
	var base := _pascal(str(table.table_name) if table else "")
	if base.is_empty(): base = "Table"
	if base[0].is_valid_int(): base = "Table" + base
	if not base.ends_with("Id"): base += "Id"
	# A table named "Id" would emit class_name Id holding enum Id;
	# int(Id) inside then names the class, not the enum, and the
	# generated file does not parse. IdId.Id keeps the API shape.
	if base == "Id": base = "IdId"
	return base

## Suggested save path: res://data/weapons_id.gd
static func default_id_path_for(table: DatumTable) -> String:
	return "res://data/" + id_class_name_for_table(table).to_snake_case() + ".gd"

## Plan the row-id enum: {ok, error, members, values}. Member names
## are sanitized like enum options (iron-sword -> IRON_SWORD, 2nd ->
## VALUE_2ND, non-ASCII ids -> VALUE, VALUE_2, …); values keep the
## exact ids, in table order. Empty/duplicate ids cannot be an enum
## and are refused here (the row class then omits Id with a warning;
## the standalone generator fails).
static func _row_id_plan(table: DatumTable) -> Dictionary:
	var members: Array = []
	var values: Array = []
	var seen := {}
	var used_members := {}
	for r in table.rows:
		if not (r is Dictionary):
			return {"ok": false, "error": "Row entry is not an object: " + DatumTable._bounded_text(r),
				"members": [], "values": []}
		if not (r.get("id", "") is String
				or r.get("id", "") is StringName):
			return {"ok": false, "error": "Row id is not a string: " + DatumTable._bounded_text(r.get("id", "")),
				"members": [], "values": []}
		var rid := str(r.get("id", ""))
		if rid.strip_edges().is_empty():
			return {"ok": false, "error": "Row with empty id cannot be in the Id enum",
				"members": [], "values": []}
		if seen.has(DatumText._identity_key(rid)):
			var first_id := str(seen[DatumText._identity_key(rid)])
			return {"ok": false, "error":
				"Duplicate row id cannot be in the Id enum: " + rid
				if first_id == rid else
				"Row id '%s' differs only by case or unicode composition from '%s'; "
				% [rid, first_id]
				+ "ids are case-insensitive keys and cannot "
				+ "both be in the Id enum",
				"members": [], "values": []}
		seen[DatumText._identity_key(rid)] = rid
		var member := _unique(_member_name(rid), used_members)
		used_members[member] = true
		members.append(member)
		values.append(rid)
	if values.is_empty():
		return {"ok": false, "error": "Table has no rows; nothing to put in the Id enum",
			"members": [], "values": []}
	return {"ok": true, "error": "", "members": members, "values": values}

## Returns {ok, error, source, class_name}. p_class_name overrides the
## derived name and must be a valid, non-reserved identifier.
static func generate_source(table: DatumTable, p_class_name: String = "") -> Dictionary:
	if table == null: return _fail("No table")
	var cls := p_class_name.strip_edges()
	if cls.is_empty():
		cls = class_name_for_table(table)
	elif not cls.is_valid_identifier() or cls == "_" or RESERVED.has(cls) or ClassDB.class_exists(cls):
		# class_name DatumTable / Node2D / JSON hides a global/native class and
		# the generated file does not parse; "_" is a valid identifier but
		# not a valid class_name either. Refuse up front instead.
		return _fail("Invalid class name (reserved or already a Godot/addon class): " + cls)
	if cls == "id":
		# class_name id holding `var id` does not parse (id != ""
		# names the class, not the field); the derived name never
		# is "id" (…Row), so only an override can hit this.
		return _fail("Invalid class name: id would collide with the generated row id field; pick another name")
	if GENERATED_LOCALS.has(cls):
		return _fail("Invalid class name: %s would collide with a generated helper's local variable; pick another name" % cls)
	var blocker := _class_name_blocker(cls, table, "row class")
	if blocker != "": return _fail(blocker)
	# --- validate schema, plan field/enum/helper names ---
	var warnings: Array = []
	if p_class_name.strip_edges().is_empty() \
			and not str(table.table_name).strip_edges().is_empty() \
			and _pascal(str(table.table_name)).is_empty():
		# A table name with no ASCII letters/digits (e.g.
		# Arabic) derives the generic TableRow; every such
		# table would collide on that one class name.
		warnings.append("Table name '%s' has no ASCII letters; class named %s (pass a class name to pick another)"
			% [str(table.table_name), cls])
	if GLOBAL_ENUMS.has(cls):
		warnings.append("Class name %s is a Godot global enum; row helpers return untyped (pick another class name for typed returns)" % cls)
	var fields: Array = []  # {name,type,field,default,options,enum_name,members}
	var seen_cols := {}
	var used_fields := {"id": true, cls: true}
	for c in table.columns:
		# Corrupt schema entries must fail with a message, not a script
		# error (c.get on a String) or invented data (iterating
		# options="abc" yields enum options a/b/c; options=5 yields
		# "0".."4" in GDScript).
		if not (c is Dictionary):
			return _fail("Column entry is not an object: " + DatumTable._bounded_text(c))
		if not (c.get("name", "") is String or c.get("name", "") is StringName) \
				or not (c.get("type", "string") is String
					or c.get("type", "string") is StringName):
			return _fail("Column name/type must be strings: %s / %s" % [DatumTable._bounded_text(c.get("name", "")), DatumTable._bounded_text(c.get("type", ""))])
		var cname := str(c.get("name", ""))
		var type := str(c.get("type", "string"))
		if cname.strip_edges().is_empty(): return _fail("Column with empty name")
		if not cname.is_valid_identifier(): return _fail("Column name is not a valid identifier: " + cname)
		if DatumText._identity_key(cname) == "id": return _fail("Column '%s' conflicts with the row id; rename the column" % cname)
		if seen_cols.has(DatumText._identity_key(cname)): return _fail("Duplicate column name: " + cname)
		seen_cols[DatumText._identity_key(cname)] = true
		# Nested array / struct / curve / gradient columns go
		# through the recursive spec path. It is schema-driven
		# (the column Dictionary is the whole input), so it does
		# not depend on DatumTable knowing the new types yet; when
		# the core does know them, its coerce cross-checks the
		# default and its canonical form wins.
		var type_norm := type.strip_edges().to_lower()
		var element_norm := DatumTable.element_type_of(c) if type_norm == "array" else ""
		if SPEC_TYPES.has(type_norm) or (type_norm == "array" and (
				SPEC_ELEMENT_TYPES.has(element_norm)
				or c.get("element_type") is Dictionary
				or c.get("element") is Dictionary)):
			# Top-level column types are exact spellings in
			# core (validate() flags "Struct"/"CURVE"/"Array"
			# unknown; only element/struct-field types
			# normalise). The spec parser normalises, so the
			# schema sailed through to the coerce cross-check
			# and failed there as a misleading "bad default".
			if type != type_norm:
				return _fail("Column %s: unknown type %s" % [cname, type])
			var sres := _parse_spec(c, "Column " + cname, 0, [])
			if not sres.ok: return _fail(str(sres.error))
			var spec: Dictionary = sres.spec
			var core_issue := _spec_core_issue(spec, c)
			if core_issue != "":
				warnings.append("Column %s: %s — DatumTable core does not store this shape; the generated class works from_row()/to_dictionary() but table validate() will flag the column"
					% [cname, core_issue])
			elif DatumTable.TYPES.has(type_norm) and (type_norm != "array"
					or DatumTable.ELEMENT_TYPES.has(element_norm)):
				var raw_def: Variant = c.get("default", spec.default)
				var cres := DatumTable.coerce(raw_def, c)
				if not cres.ok:
					return _fail("Column %s: bad default: %s" % [cname, cres.error])
				var nres := _normalize_value(spec, cres.value, true)
				if not nres.ok:
					return _fail("Column %s: default in a form codegen cannot emit: %s"
						% [cname, nres.error])
				spec.default = nres.value
			if not _is_finite_value(spec.default):
				return _fail("Column %s: default is not finite" % cname)
			# Same unresolvable-ref warning as the flat path,
			# for every ref inside the spec tree (struct field,
			# nested array, array-of-struct): their resolve_*
			# helpers would silently return {} forever.
			var spec_refs: Array = []
			_collect_spec_refs(spec, "Column " + cname, spec_refs)
			for ref_entry in spec_refs:
				if not _ref_resolvable(str(ref_entry[1])):
					warnings.append("%s: ref_table '%s' is not a res:// or uid:// path Datum can resolve (relative, user:// and .tres/.res/.datum paths also work); resolve will find nothing"
						% [str(ref_entry[0]), str(ref_entry[1])])
			var sfield := cname
			if RESERVED.has(sfield) or FIELD_RESERVED.has(sfield) \
					or used_fields.has(sfield) or ClassDB.class_exists(sfield):
				sfield = _unique(sfield + "_", used_fields)
			used_fields[sfield] = true
			fields.append({"name": cname, "type": type_norm,
				"element_type": element_norm, "field": sfield,
				"default": spec.default, "options": [],
				"enum_name": "", "members": [], "ref_table": "",
				"spec": spec, "is_new": true,
				"superset_note": core_issue})
			continue
		if not DatumTable.TYPES.has(type): return _fail("Column %s: unknown type %s" % [cname, type])
		if type == "array" and not (c.get("element_type", "string") is String
				or c.get("element_type", "string") is StringName):
			return _fail("Column %s: element_type is not a string: %s" % [cname, DatumTable._bounded_text(c.get("element_type"))])
		# Normalize like the core (element_type_of strips/lowers):
		# a hand-edited " Int " element type works in DatumTable, so
		# codegen must not refuse the same schema as unknown.
		var element_type := DatumTable.element_type_of(c) if type == "array" else ""
		if type == "array" and not ELEMENT_TYPES.has(element_type):
			return _fail("Column %s: unknown element type %s" % [cname, element_type])
		var options: Array = []
		if type == "enum" or (type == "array" and element_type == "enum"):
			if not (c.get("options", []) is Array):
				return _fail("Column %s: enum options are not an array: %s" % [cname, DatumTable._bounded_text(c.get("options"))])
			for o in c.get("options", []):
				if not (o is String or o is StringName):
					return _fail("Column %s: enum option is not a string: %s" % [cname, DatumTable._bounded_text(o)])
				options.append(str(o))
			if options.is_empty(): return _fail("Column %s: enum has no options" % cname)
			var seen_opts := {}
			for o in options:
				if seen_opts.has(DatumText._decomposed(o)): return _fail("Column %s: duplicate enum option %s" % [cname, o])
				seen_opts[DatumText._decomposed(o)] = true
		var raw_default: Variant = c.get("default", [] if type == "array" else DatumTable.default_for(type, options))
		if type == "enum" and raw_default is String and raw_default == "" and not options.is_empty():
			raw_default = options[0]
		var dres := DatumTable.coerce(raw_default, c)
		if not dres.ok: return _fail("Column %s: bad default: %s" % [cname, dres.error])
		if not _is_finite_value(dres.value):
			return _fail("Column %s: default is not finite" % cname)
		if c.has("ref_table") and not (c["ref_table"] is String
				or c["ref_table"] is StringName):
			return _fail("Column %s: ref_table is not a string: %s" % [cname, DatumTable._bounded_text(c["ref_table"])])
		var ref_table := str(c.get("ref_table", "")).strip_edges()
		if (type == "ref" or (type == "array" and element_type == "ref")) and ref_table.is_empty():
			# Without a target there is no resolve_<column>() to generate;
			# failing loudly beats a class silently missing the helper.
			return _fail("Column %s: ref column has no ref_table; set the target table first" % cname)
		if (type == "ref" or (type == "array" and element_type == "ref")) \
				and not _ref_resolvable(ref_table):
			# resolve_<column>() would silently return {} forever.
			# Relative / user:// / absolute paths DO resolve through
			# Datum, so warning on those (as a plain res:// /
			# uid:// prefix check did) cried wolf; res://../… escapes
			# the project and never resolves, yet passed that check.
			warnings.append("Column %s: ref_table '%s' is not a res:// or uid:// path Datum can resolve (relative, user:// and .tres/.res/.datum paths also work); resolve will find nothing" % [cname, ref_table])
		var field := cname
		if RESERVED.has(field) or FIELD_RESERVED.has(field) or used_fields.has(field) \
				or ClassDB.class_exists(field):
			# var JSON / var Sprite2D shadows a native class: parse error.
			field = _unique(field + "_", used_fields)
		used_fields[field] = true
		fields.append({"name": cname, "type": type, "element_type": element_type, "field": field,
			"default": dres.value, "options": options, "enum_name": "", "members": [],
			"ref_table": ref_table})
	# Enum type names must not collide with fields, the class, each other,
	# or a built-in/addon type the generated code itself uses (a column
	# named "color" would otherwise emit `enum Color`, breaking every
	# Color-typed field; "Datum" would shadow the resolve helper).
	var used_enums := {cls: true}
	for r in RESERVED: used_enums[r] = true
	for r in GLOBAL_ENUMS: used_enums[r] = true
	# A registered global script class breaks the same way (enum
	# column "weapons_row" in another table emitted `enum
	# WeaponsRow`, and `var weapons_row: WeaponsRow` resolved to
	# the global class, not the inner enum). "Id" is the one
	# exception: the row-id enum keeps its name (WeaponsRow.Id is
	# the API) and its helpers take int instead — see id_plan.
	var global_classes := {}
	for entry in ProjectSettings.get_global_class_list():
		global_classes[str(entry.get("class", ""))] = true
	for g in global_classes:
		if g != "Id": used_enums[g] = true
	# An autoload singleton breaks it too, and is far more common:
	# enum column "game_state" in a project with a GameState
	# autoload emitted `enum GameState`, and the field annotation
	# resolved to the autoload script — unparseable. "Id" keeps
	# the exception above (helpers take int).
	var autoloads := _autoload_names()
	for a in autoloads:
		if a != "Id": used_enums[a] = true
	for f in fields: used_enums[str(f.field)] = true
	# Nested/struct/curve/gradient type names (inner classes and
	# nested enums) share the enum planner's set, so they cannot
	# collide with a column enum, a field, a global class or an
	# autoload; struct fields plan inside their inner scope.
	for f in fields:
		if f.get("is_new", false):
			_plan_spec_types(f.spec, used_enums, global_classes,
				autoloads, str(f.field))
	for f in fields:
		if not _is_enum(f): continue
		var ename := _pascal(str(f.name))
		if ename.is_empty() or ename[0].is_valid_int(): ename = "Value" + ename
		if used_enums.has(ename) or ClassDB.class_exists(ename) \
				or (ename == "Id" and (global_classes.has("Id") \
					or autoloads.has("Id"))):
			ename = _unique(ename + "Kind", used_enums)
		used_enums[ename] = true
		f.enum_name = ename
		var used_members := {}
		for o in f.options:
			var member := _member_name(str(o))
			member = _unique(member, used_members)
			used_members[member] = true
			(f.members as Array).append(member)
	# Helper / const names avoid fields, each other, and the class
	# itself: class_name ID_VALUES holding `const ID_VALUES` does
	# not parse (ID_VALUES[i] names the class), so a class named
	# like a generated const renames the const (ID_VALUES_2).
	var used_helpers := {cls: true}
	for h in BASE_HELPERS: used_helpers[h] = true
	for f in fields: used_helpers[str(f.field)] = true
	var table_const := _unique("TABLE_NAME", used_helpers); used_helpers[table_const] = true
	var cols_const := _unique("COLUMN_NAMES", used_helpers); used_helpers[cols_const] = true
	if table_const != "TABLE_NAME":
		warnings.append("TABLE_NAME const is named %s (name collision with class %s)" % [table_const, cls])
	if cols_const != "COLUMN_NAMES":
		warnings.append("COLUMN_NAMES const is named %s (name collision with class %s)" % [cols_const, cls])
	var type_helpers := {}  # column type -> private coercion helper name
	for f in fields:
		if f.get("is_new", false):
			_plan_field_api(f.spec, str(f.field), used_helpers, type_helpers)
			_plan_spec_helpers(f.spec, used_helpers, type_helpers,
				str(f.field))
			f.parse_helper = f.spec.parse_helper
			continue
		if _is_enum(f):
			f.values_const = _unique(str(f.field).to_snake_case().to_upper() + "_VALUES", used_helpers)
			used_helpers[f.values_const] = true
			f.element_helper = _unique("_parse_" + str(f.field) + ("_element" if f.type == "array" else ""), used_helpers)
			used_helpers[f.element_helper] = true
			f.name_helper = _unique(str(f.field) + ("_names" if f.type == "array" else "_name"), used_helpers)
			used_helpers[f.name_helper] = true
		if f.type == "array":
			f.parse_helper = _unique("_parse_" + str(f.field), used_helpers)
			used_helpers[f.parse_helper] = true
			if not _is_enum(f):
				if not type_helpers.has(f.element_type):
					type_helpers[f.element_type] = _unique("_datum_" + str(f.element_type), used_helpers)
					used_helpers[type_helpers[f.element_type]] = true
				f.element_helper = type_helpers[f.element_type]
		elif f.type == "enum":
			f.parse_helper = f.element_helper
		else:
			if not type_helpers.has(f.type):
				type_helpers[f.type] = _unique("_datum_" + str(f.type), used_helpers)
				used_helpers[type_helpers[f.type]] = true
			f.parse_helper = type_helpers[f.type]
		if f.type in ["texture", "scene", "resource"] or (f.type == "array" and f.element_type in ["texture", "scene", "resource"]):
			f.load_helper = _unique("load_" + str(f.field), used_helpers)
			used_helpers[f.load_helper] = true
		if f.type == "ref" or (f.type == "array" and f.element_type == "ref"):
			f.resolve_helper = _unique("resolve_" + str(f.field), used_helpers)
			used_helpers[f.resolve_helper] = true
		if f.type == "random_range":
			f.roll_helper = _unique("roll_" + str(f.field), used_helpers)
			used_helpers[f.roll_helper] = true
	# Row-id enum (Id.SWORD). Names avoid fields, column enums, the
	# class and reserved words like every other generated name; a
	# table whose ids cannot be an enum still gets its row class,
	# minus Id, with the reason in warnings (and a comment in source).
	var id_plan := {}
	var plan := _row_id_plan(table)
	if plan.ok:
		var id_enum := _unique("Id", used_enums)
		used_enums[id_enum] = true
		# With a global class or autoload named Id, `v: Id`
		# inside the file resolves to it and does not parse; the
		# enum keeps its name and the helpers take int (an Id
		# value still passes, and WeaponsRow.Id.X still works
		# outside).
		id_plan = {"enum_name": id_enum, "members": plan.members,
			"values": plan.values,
			"id_type": "int" if id_enum == "Id" and (global_classes.has("Id") \
				or autoloads.has("Id")) else id_enum}
		if id_plan.id_type == "int":
			warnings.append("A global class or autoload named Id exists; id helpers take int (Id values still pass)")
		if id_enum != "Id":
			warnings.append("Id enum is named %s (name collision); use %s.%s" % [id_enum, cls, id_enum])
		id_plan.values_const = _unique("ID_VALUES", used_helpers)
		if str(id_plan.values_const) != "ID_VALUES":
			warnings.append("ID_VALUES const is named %s (name collision with class %s)" % [id_plan.values_const, cls])
		used_helpers[id_plan.values_const] = true
		id_plan.value_helper = _unique("id_value", used_helpers)
		used_helpers[id_plan.value_helper] = true
		id_plan.from_value_helper = _unique("id_from_value", used_helpers)
		used_helpers[id_plan.from_value_helper] = true
		id_plan.from_id_helper = _unique("from_id", used_helpers)
		used_helpers[id_plan.from_id_helper] = true
	else:
		warnings.append("Id enum omitted: " + str(plan.error))
	return {"ok": true, "error": "", "class_name": cls, "warnings": warnings,
		"source": _emit(table, cls, fields, table_const, cols_const, id_plan)}

## Standalone row-id enum class: WeaponsId.Id.SWORD, VALUES (exact
## ids in table order), value_of(Id) -> String, from_value(String)
## -> int (the Id value, or -1), has_value(), all_values().
## Unlike the row class this fails when ids cannot be an enum —
## the enum is the whole point of the file.
static func generate_row_id_enum_source(table: DatumTable,
		p_class_name: String = "") -> Dictionary:
	if table == null: return _fail("No table")
	var cls := p_class_name.strip_edges()
	if cls.is_empty():
		cls = id_class_name_for_table(table)
	elif not cls.is_valid_identifier() or cls == "_" or RESERVED.has(cls) or ClassDB.class_exists(cls):
		return _fail("Invalid class name (reserved or already a Godot/addon class): " + cls)
	if cls == "Id" or cls == "VALUES":
		# class_name Id holding enum Id does not parse (int(Id)
		# names the class), and class_name VALUES holding
		# `const VALUES` does not either (VALUES[i] names the
		# class); the derived name avoids both (…Id).
		return _fail("Invalid class name: %s would collide with the generated %s; pick another name"
			% [cls, "Id enum" if cls == "Id" else "VALUES const"])
	var blocker := _class_name_blocker(cls, table, "row id enum")
	if blocker != "": return _fail(blocker)
	var plan := _row_id_plan(table)
	if not plan.ok: return _fail(str(plan.error))
	# A global class or autoload named Id makes `v: Id` resolve
	# to it and the file does not parse; keep enum Id, type
	# value_of as int.
	var global_id := _autoload_names().has("Id")
	for entry in ProjectSettings.get_global_class_list():
		if str(entry.get("class", "")) == "Id": global_id = true
	var lines: Array = []
	lines.append(MARKER + " - do not edit; regenerate from the Datum editor (row class Id enum).")
	lines.append(TABLE_MARKER + _gd_string(str(table.table_name)))
	lines.append(SOURCE_MARKER + _gd_string(table.resource_path))
	lines.append("# Table: %s   Row ids: %d" % [
		_comment_safe(str(table.table_name)), (plan.values as Array).size()])
	if global_id:
		lines.append("# Note: a global class or autoload named Id exists, so value_of() takes int (Id values still pass).")
	lines.append("class_name " + cls)
	lines.append("extends RefCounted")
	lines.append("## Row ids of the '%s' Datum table as a typed enum." % _comment_safe(str(table.table_name)))
	lines.append("##   var weapon: %s.Id = %s.Id.%s" % [cls, cls, plan.members[0]])
	lines.append("##   var row = Datum.row(path, %s.value_of(weapon))" % cls)
	lines.append("")
	lines.append_array(_wrapped(plan.members, "enum Id { ", " }"))
	lines.append("")
	lines.append("## Exact row ids, in table order; VALUES[int(Id.X)] is X's id.")
	lines.append_array(_wrapped(
		(plan.values as Array).map(func(v): return _gd_string(str(v))),
		"const VALUES := [", "]"))
	lines.append("")
	lines.append("static func value_of(v: %s) -> String:" % ("int" if global_id else "Id"))
	lines.append("\tvar i := int(v)")
	lines.append("\treturn VALUES[i] if i >= 0 and i < VALUES.size() else \"\"")
	lines.append("")
	lines.append("## The Id value for an exact row id, or -1 when absent.")
	lines.append("static func from_value(row_id: String) -> int:")
	lines.append("\treturn VALUES.find(row_id)")
	lines.append("")
	lines.append("static func has_value(row_id: String) -> bool:")
	lines.append("\treturn VALUES.has(row_id)")
	lines.append("")
	lines.append("static func all_values() -> Array[String]:")
	lines.append("\tvar out: Array[String] = []")
	lines.append("\tfor v in VALUES: out.append(str(v))")
	lines.append("\treturn out")
	return {"ok": true, "error": "", "class_name": cls,
		"warnings": ["A global class or autoload named Id exists; value_of() takes int (Id values still pass)"] if global_id else [],
		"source": "\n".join(lines) + "\n"}

## Generate the standalone row-id enum and write it to a res:// .gd
## path, with the same overwrite protections as the row class.
static func generate_row_id_enum_to_file(table: DatumTable, path: String,
		p_class_name: String = "") -> Dictionary:
	return _write_generated(table,
		generate_row_id_enum_source(table, p_class_name), path)

## Generate and write to a res:// .gd path. Returns
## {ok, error, source, class_name, path}.
static func generate_to_file(table: DatumTable, path: String, p_class_name: String = "") -> Dictionary:
	return _write_generated(table, generate_source(table, p_class_name), path)

static func _write_generated(table: DatumTable, res: Dictionary, path: String) -> Dictionary:
	path = path.strip_edges()  # pasted/dialog paths often carry spaces
	res["path"] = path  # String key, not StringName (dot assignment)
	if not res.ok: return res
	if path.contains("\\") or path.contains("\n") or path.contains("\r") or path.contains("\t"):
		res.ok = false; res.error = "Path must be a res:// .gd file: " + path; return res
	path = path.simplify_path()
	res["path"] = path  # String key, not StringName (dot assignment)
	# simplify_path keeps a leading ../ (res://../x.gd), which would
	# write outside the project; refuse any remaining .. segment.
	if not path.begins_with("res://") or not path.ends_with(".gd") \
			or path.get_file().get_basename().is_empty() \
			or path.trim_prefix("res://").split("/").has(".."):
		res.ok = false; res.error = "Path must be a res:// .gd file inside the project: " + path; return res
	# Lexical containment is not containment: a symlinked
	# directory (or a symlinked destination file) inside
	# res:// wrote straight outside the project, the exact
	# escape the ".." refusal above exists to prevent.
	# Resolve every existing component and require the real
	# destination to stay under the real project root.
	var escape := _symlink_escape(path)
	if escape != "":
		res.ok = false; res.error = escape; return res
	# Same write preflight as every other door: a
	# directory sitting at the .gd destination, a file
	# where a parent folder must go, or a component past
	# 255 bytes reached make_dir_recursive / the atomic
	# writer here and reported a generic "error 12"
	# (with engine ERROR spam for the long folder),
	# where save/export already named the blocker.
	var write_issue := DatumIO._write_path_issue(path)
	if write_issue != "":
		res.ok = false; res.error = write_issue; return res
	# A read-only destination (a version-control checkout)
	# is refused by the atomic writer, and a new file in a
	# read-only folder cannot land either; both reached it
	# and reported a generic "Cannot write (error 10/12)".
	# Name the blocker up front, like the preflight above.
	# An existing writable file in a read-only folder still
	# regenerates in place, so only a missing destination
	# judges the folder. Permissions 0 = platform reports
	# none (Windows); the write-error mapping below still
	# names a refusal there.
	if FileAccess.file_exists(path):
		var dest_perms := FileAccess.get_unix_permissions(path)
		if dest_perms != 0 and dest_perms & 146 == 0:
			res.ok = false
			res.error = "existing file is not writable (read-only): %s; nothing written" % path
			return res
	else:
		var ancestor := path.get_base_dir()
		while ancestor != "" and ancestor != "res://" \
				and not DirAccess.dir_exists_absolute(ancestor):
			var parent := ancestor.get_base_dir()
			if parent == ancestor:
				break
			ancestor = parent
		if DirAccess.dir_exists_absolute(ancestor):
			var dir_perms := FileAccess.get_unix_permissions(
				ancestor)
			if dir_perms != 0 and dir_perms & 146 == 0:
				res.ok = false
				res.error = "folder is not writable (read-only): %s; nothing written" % ancestor
				return res
	var cls := str(res.class_name)
	# class_name already registered / generated elsewhere?
	for entry in ProjectSettings.get_global_class_list():
		if str(entry.get("class", "")) == cls and str(entry.get("path", "")) != path \
				and FileAccess.file_exists(str(entry.get("path", ""))):
			res.ok = false
			res.error = "Class %s already exists at %s; pick another table/class name or regenerate that file" % [cls, entry.path]
			return res
	if _session_paths.has(cls) and str(_session_paths[cls]) != path \
			and FileAccess.file_exists(str(_session_paths[cls])) \
			and _class_name_in(FileAccess.get_file_as_string(
				str(_session_paths[cls]))) == cls:
		# The class_name_in check matters: after the generated
		# file was deleted and another class generated at that
		# path, the stale session entry blocked regenerating
		# this class anywhere else for the rest of the session.
		res.ok = false
		res.error = "Class %s was already generated at %s this session" % [cls, _session_paths[cls]]
		return res
	if FileAccess.file_exists(path):
		var existing := FileAccess.get_file_as_string(path)
		# The marker must be the first line: a user file that merely
		# mentions it in a comment is not ours to overwrite.
		if not _has_generated_marker(existing):
			res.ok = false
			res.error = "Refusing to overwrite non-generated file: " + path
			return res
		# Same class + same table is not enough: the row class and the
		# standalone id enum are different generated files, and picking the
		# same path/class for both would otherwise silently replace one with
		# the other.
		var existing_kind := _generated_kind(existing)
		var new_kind := _generated_kind(str(res.source))
		if existing_kind != "" and new_kind != "" \
				and existing_kind != new_kind:
			res.ok = false
			res.error = "%s already holds the generated %s; refusing to overwrite it with the %s (delete the file or pick another path)" % [path, existing_kind, new_kind]
			return res
		var existing_cls := _class_name_in(existing)
		if existing_cls != "" and existing_cls != cls:
			res.ok = false
			res.error = "%s already holds generated class %s; refusing to replace it with %s" % [path, existing_cls, cls]
			return res
		var existing_table := _table_name_in(existing)
		if existing_table != "" and existing_table != str(table.table_name):
			res.ok = false
			res.error = "%s already holds the generated class for table '%s'; refusing to overwrite it with table '%s' (delete the file or pick another path)" % [path, existing_table, table.table_name]
			return res
		var existing_source := _source_in(existing)
		if existing_source != "" and table.resource_path != "" \
				and existing_source != table.resource_path:
			res.ok = false
			res.error = "%s already holds the generated class for table '%s' at %s; refusing to overwrite it with the same-named table at %s (delete the file or pick another path)" % [path, existing_table, existing_source, table.resource_path]
			return res
		# Unsaved same-name tables carry no source path; the
		# session owner still tells two live table objects
		# apart, so the second cannot replace the first.
		var owner_key := cls + "|" + new_kind
		if _session_owners.has(owner_key):
			var owner: Array = _session_owners[owner_key]
			if int(owner[0]) != table.get_instance_id() \
					and not (str(owner[1]) != "" \
						and str(owner[1]) == table.resource_path):
				res.ok = false
				res.error = "%s already holds the generated class for another table named '%s' generated this session; refusing to overwrite it (delete the file or pick another path)" % [path, table.table_name]
				return res
	var dir := path.get_base_dir()
	if DirAccess.make_dir_recursive_absolute(dir) != OK and not DirAccess.dir_exists_absolute(dir):
		res.ok = false; res.error = "Cannot create directory: " + dir; return res
	var werr := DatumTable._write_text_atomic(path, str(res.source))
	if werr != OK:
		res.ok = false
		res.error = "existing file is not writable (read-only): %s; nothing written" % path \
			if werr == ERR_FILE_NO_PERMISSION \
			else "Cannot write " + path + " (error " + str(werr) + ")"
		return res
	_session_paths[cls] = path
	_session_owners[cls + "|" + _generated_kind(str(res.source))] = \
		[table.get_instance_id(), table.resource_path]
	return res

## "" when path's real location stays inside the project,
## else the refusal naming where it really resolves. A link
## that stays inside res:// is fine; only escaping counts.
static func _symlink_escape(path: String) -> String:
	var root := _real_path(
		ProjectSettings.globalize_path("res://"))
	var dest := _real_path(
		ProjectSettings.globalize_path(path))
	if root == "" or dest == "":
		return "Refusing to write %s: its real path could not be resolved (symbolic link loop?)" % path
	var root_cmp := root.to_lower() \
		if OS.get_name() in ["Windows", "macOS"] else root
	var dest_cmp := dest.to_lower() \
		if OS.get_name() in ["Windows", "macOS"] else dest
	if root_cmp == "/" or dest_cmp == root_cmp \
			or dest_cmp.begins_with(root_cmp + "/"):
		return ""
	return "Refusing to write %s: it resolves through a symbolic link to %s, outside the project (res://)" % [path, dest]

## Real path with every symlink component resolved;
## DatumText._real_path is the shared implementation (the
## file-door guards resolve through it too).
static func _real_path(abs_path: String) -> String:
	return DatumText._real_path(abs_path)

## Can Datum.row() ever load this ref_table? Mirrors its key
## canonicalization: relative paths resolve against res://, scheme
## case/backslashes/short forms normalize, user:// and absolute
## paths load; unknown schemes, a malformed "uid:…" and paths
## climbing above res:// never do.
static func _ref_resolvable(ref_table: String) -> bool:
	var lower := ref_table.to_lower()
	if lower.begins_with("uid:") and not lower.begins_with("uid://"):
		return false
	var key := Datum._key(ref_table)
	if key.is_empty() or Datum._escapes_project(key):
		return false
	var scheme_end := key.find("://")
	if scheme_end > 0 and not key.left(scheme_end) in ["res", "user", "uid"]:
		return false
	# A table is .tres/.res, or .datum through the binary path
	# (Datum.table speaks it, so a .datum ref resolves);
	# "not a path" or an extensionless "data/items" can never
	# load as one (uid:// carries no extension and is exempt).
	if not key.begins_with("uid://") \
			and not key.get_extension().to_lower() \
				in ["tres", "res", DatumTable.BINARY_EXTENSION]:
		return false
	return true

## Every ref inside a spec tree as [label, ref_table] pairs, so
## generate_source can warn on unresolvable targets at any
## nesting (struct fields, nested arrays, array-of-struct).
static func _collect_spec_refs(spec: Dictionary, label: String,
		out: Array) -> void:
	match str(spec.kind):
		"ref":
			out.append([label, str(spec.get("ref_table", ""))])
		"array":
			_collect_spec_refs(spec.element, label, out)
		"struct":
			for fs in spec.fields:
				_collect_spec_refs(fs,
					"%s field %s" % [label, str(fs.name)], out)

## Autoload singleton names: generated enum/class names must not
## hide one (`enum GameState` / `class_name GameState` with a
## GameState autoload does not parse).
static func _autoload_names() -> Dictionary:
	var out := {}
	for prop in ProjectSettings.get_property_list():
		var pname := str(prop.get("name", ""))
		if pname.begins_with("autoload/"):
			out[pname.trim_prefix("autoload/")] = true
	return out

## Why cls cannot be generated for this table/kind, or ""
## when it can. An autoload of the same name, or a global
## script class that is hand-written / generated for
## another table / the other generated kind, makes
## `class_name cls` unparseable in the project — checking
## only the path side would let generate_source emit the
## broken source and the editor would learn only after the
## file dialog. Regenerating the owning table's own class
## stays allowed; a stale registration whose file is gone
## does not block.
static func _class_name_blocker(cls: String, table: DatumTable,
		kind: String) -> String:
	if _autoload_names().has(cls):
		return "Class name %s is an autoload singleton; rename the table or the autoload, or pick another class name" % cls
	for entry in ProjectSettings.get_global_class_list():
		if str(entry.get("class", "")) != cls:
			continue
		var path := str(entry.get("path", ""))
		if path == "" or not FileAccess.file_exists(path):
			# A stale registration does not block, but it must
			# not hide a later live entry for the same class
			# either (duplicate registrations in a hand-edited
			# project.godot): keep checking the rest.
			continue
		var existing := FileAccess.get_file_as_string(path)
		if not _has_generated_marker(existing):
			return "Class %s already exists at %s and is not generated; pick another table/class name" % [cls, path]
		var existing_kind := _generated_kind(existing)
		if existing_kind != "" and existing_kind != kind:
			return "Class %s at %s is the generated %s; pick another table/class name" % [cls, path, existing_kind]
		var existing_table := _table_name_in(existing)
		if existing_table != "" and existing_table != str(table.table_name):
			return "Class %s at %s was generated for table '%s'; pick another table/class name" % [cls, path, existing_table]
		# Same table name is not the same table: base/dlc
		# "Weapons" tables share the derived class, and the
		# file door already refuses the second by source
		# path — but generate_source emitted its duplicate
		# class_name source under ok=true, a file that does
		# not parse in the project. Mirror the file door:
		# block only when both source paths are known and
		# differ (an unsaved table still regenerates).
		var existing_source := _source_in(existing)
		if existing_source != "" and table.resource_path != "" \
				and existing_source != table.resource_path:
			return "Class %s at %s was generated for table '%s' at %s; pick another table/class name" % [cls, path, existing_table, existing_source]
	return ""

static func _has_generated_marker(source: String) -> bool:
	var head := source.trim_prefix("\ufeff")
	return head.begins_with(MARKER)

static func _fail(msg: String) -> Dictionary:
	return {"ok": false, "error": msg, "source": "", "class_name": "",
		"warnings": []}

static func _unique(name: String, used: Dictionary) -> String:
	if not used.has(name): return name
	# Remember the next suffix per base name (under a key no
	# identifier can spell): rescanning from _2 per collision
	# was quadratic — 3000 Arabic row ids (all VALUE) took
	# ~7 s, 8000 over half a minute.
	var counter_key := name + "\u0001next"
	var i := int(used.get(counter_key, 2))
	while used.has(name + "_" + str(i)): i += 1
	used[counter_key] = i + 1
	return name + "_" + str(i)

static func _pascal(s: String) -> String:
	var parts: Array = []
	for i in s.length():
		var ch := s[i]
		parts.append(ch if (ch >= "a" and ch <= "z")
			or (ch >= "A" and ch <= "Z")
			or (ch >= "0" and ch <= "9") or ch == "_" else " ")
	return "".join(parts).to_pascal_case()

static func _member_name(option: String) -> String:
	var m := option.to_snake_case().to_upper()
	# to_snake_case keeps some punctuation; strip anything not [A-Z0-9_].
	var parts: Array = []
	for i in m.length():
		var ch := m[i]
		parts.append(ch if ch == "_" or (ch >= "A" and ch <= "Z")
			or (ch >= "0" and ch <= "9") else "_")
	var out := "".join(parts)
	while out.contains("__"): out = out.replace("__", "_")
	out = out.strip_edges().trim_prefix("_").trim_suffix("_")
	if out.is_empty(): out = "VALUE"
	if out[0].is_valid_int():
		# "2nd" snake-cases to 2_ND; VALUE_2ND reads better than VALUE_2_ND.
		var i := 0
		while i < out.length() and out[i].is_valid_int(): i += 1
		if i < out.length() and out[i] == "_": out = out.left(i) + out.substr(i + 1)
		out = "VALUE_" + out
	return out

static func _is_finite_value(v: Variant) -> bool:
	if v is float: return is_finite(v)
	if v is Color: return is_finite(v.r) and is_finite(v.g) and is_finite(v.b) and is_finite(v.a)
	if v is Vector2: return is_finite(v.x) and is_finite(v.y)
	if v is Vector3: return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)
	if v is Array:
		for item in v:
			if not _is_finite_value(item): return false
	if v is Dictionary:  # random_range / curve / gradient / struct
		for k in v:
			if not _is_finite_value(v[k]): return false
	return true

static func _is_enum(f: Dictionary) -> bool:
	return f.type == "enum" or (f.type == "array" and f.element_type == "enum")

## --- Recursive spec path: nested arrays, structs, curves,
## gradients. A spec is {kind, options, element, fields, default,
## ref_table, hint, …planning names…}; default is the normalized
## stored form. Parsing is schema-driven from the column/field
## Dictionary alone, so codegen does not depend on DatumTable's
## type registry (generate_source cross-checks the default
## through DatumTable.coerce).
static func _parse_spec(col: Dictionary, ctx: String, depth: int,
		inherited_options: Array, budget: Array = [],
		struct_field: bool = false) -> Dictionary:
	if budget.is_empty(): budget = [MAX_SPEC_NODES]
	budget[0] = int(budget[0]) - 1
	if int(budget[0]) < 0:
		return {"ok": false, "error": "%s: schema too large (over %d nested types)" % [ctx, MAX_SPEC_NODES]}
	if depth > MAX_SPEC_DEPTH:
		return {"ok": false, "error": "%s: nested deeper than %d levels" % [ctx, MAX_SPEC_DEPTH]}
	var raw_type: Variant = col.get("type", "string")
	if not (raw_type is String or raw_type is StringName):
		return {"ok": false, "error": "%s: type is not a string: %s" % [ctx, DatumTable._bounded_text(raw_type)]}
	var kind := str(raw_type).strip_edges().to_lower()
	var spec := {"kind": kind, "options": [], "element": {}, "fields": [],
		"default": null, "ref_table": "", "hint": "", "name": "", "field": ""}
	if SCALAR_TYPES.has(kind):
		if kind == "ref":
			if col.has("ref_table") and not (col["ref_table"] is String or col["ref_table"] is StringName):
				return {"ok": false, "error": "%s: ref_table is not a string: %s" % [ctx, DatumTable._bounded_text(col["ref_table"])]}
			spec.ref_table = str(col.get("ref_table", "")).strip_edges()
			if str(spec.ref_table).is_empty():
				return {"ok": false, "error": "%s: ref has no ref_table; set the target table first" % ctx}
	elif kind == "enum":
		var raw_opts: Variant = col.get("options", inherited_options)
		if not (raw_opts is Array):
			return {"ok": false, "error": "%s: enum options are not an array: %s" % [ctx, DatumTable._bounded_text(raw_opts)]}
		var seen_opts := {}
		for o in raw_opts:
			if not (o is String or o is StringName):
				return {"ok": false, "error": "%s: enum option is not a string: %s" % [ctx, DatumTable._bounded_text(o)]}
			if seen_opts.has(DatumText._decomposed(str(o))):
				return {"ok": false, "error": "%s: duplicate enum option %s" % [ctx, str(o)]}
			seen_opts[DatumText._decomposed(str(o))] = true
			(spec.options as Array).append(str(o))
		if (spec.options as Array).is_empty():
			return {"ok": false, "error": "%s: enum has no options" % ctx}
	elif kind == "array":
		var ecol := {}
		if col.get("element") is Dictionary:
			ecol = (col["element"] as Dictionary).duplicate()
		elif col.get("element_type") is Dictionary:
			ecol = (col["element_type"] as Dictionary).duplicate()
		else:
			var raw_et: Variant = col.get("element_type", "string")
			if not (raw_et is String or raw_et is StringName):
				return {"ok": false, "error": "%s: element_type is not a string: %s" % [ctx, DatumTable._bounded_text(raw_et)]}
			var et := str(raw_et).strip_edges().to_lower()
			if et == "array":
				var inner: Variant = col.get("inner_type",
					col.get("inner_element_type", col.get("inner", null)))
				if inner == null:
					return {"ok": false, "error": "%s: nested array needs inner_type (the inner element type)" % ctx}
				if inner is Dictionary:
					ecol = (inner as Dictionary).duplicate()
				elif inner is String or inner is StringName:
					ecol = {"type": "array", "element_type": str(inner)}
					if col.has("inner_inner_type"):
						ecol["inner_type"] = col["inner_inner_type"]
				else:
					return {"ok": false, "error": "%s: inner_type is not a string: %s" % [ctx, DatumTable._bounded_text(inner)]}
			elif et == "struct":
				ecol = {"type": "struct", "fields": col.get("fields",
					col.get("element_fields", col.get("struct_fields", null)))}
			else:
				ecol = {"type": et}
		# Options / ref target / struct fields written on the
		# outer column belong to the element (array<array<enum>>
		# carries its options on the column, like array<enum>).
		for k in ["options", "ref_table", "fields"]:
			if not ecol.has(k) and col.has(k) and not (k == "fields" and ecol.get("type") == "array" and ecol.has("element")):
				if k != "fields" or str(ecol.get("type", "")) in ["struct", "array"]:
					ecol[k] = col[k]
		var pass_opts: Array = col["options"] if col.get("options") is Array else inherited_options
		var eres := _parse_spec(ecol, ctx + " element", depth + 1, pass_opts, budget)
		if not eres.ok: return eres
		spec.element = eres.spec
		# Only a struct field's array(scalar/enum/ref) takes the
		# flat ";" text form (see _spec_array_text_ok); a nested
		# array's inner text stays JSON-only, like core.
		var ekind := str(spec.element.kind)
		spec.text_ok = struct_field \
			and (SCALAR_TYPES.has(ekind) or ekind == "enum")
	elif kind == "struct":
		var raw_fields: Variant = col.get("fields", col.get("struct_fields", null))
		if not (raw_fields is Array):
			return {"ok": false, "error": "%s: struct needs a fields array of {name, type, …}" % ctx}
		if (raw_fields as Array).is_empty():
			return {"ok": false, "error": "%s: struct has no fields" % ctx}
		var seen_names := {}
		for entry in raw_fields:
			if not (entry is Dictionary):
				return {"ok": false, "error": "%s: struct field entry is not an object: %s" % [ctx, DatumTable._bounded_text(entry)]}
			var raw_name: Variant = (entry as Dictionary).get("name", "")
			if not (raw_name is String or raw_name is StringName) \
					or str(raw_name).strip_edges().is_empty():
				return {"ok": false, "error": "%s: struct field with empty/non-string name: %s" % [ctx, DatumTable._bounded_text(raw_name)]}
			var fname := str(raw_name)
			if seen_names.has(fname):
				return {"ok": false, "error": "%s: duplicate struct field name: %s" % [ctx, fname]}
			seen_names[fname] = true
			var fres := _parse_spec(entry, "%s field %s" % [ctx, fname],
				depth + 1, [], budget, true)
			if not fres.ok: return fres
			fres.spec.name = fname
			(spec.fields as Array).append(fres.spec)
	elif kind == "curve" or kind == "gradient":
		pass
	else:
		return {"ok": false, "error": "%s: unknown type %s" % [ctx, kind]}
	var raw_default: Variant = col["default"] if col.has("default") else _type_default(spec)
	var nres := _normalize_value(spec, raw_default, true)
	if not nres.ok:
		return {"ok": false, "error": "%s: bad default: %s" % [ctx, nres.error]}
	spec.default = nres.value
	return {"ok": true, "error": "", "spec": spec}

static func _type_default(spec: Dictionary) -> Variant:
	match str(spec.kind):
		"array": return []
		"struct":
			var out := {}
			for fs in spec.fields: out[fs.name] = fs.default
			return out
		"curve": return {"points": [[0.0, 0.0], [1.0, 1.0]]}
		"gradient": return {"stops": [[0.0, "#000000"], [1.0, "#ffffff"]]}
		_: return DatumTable.default_for(str(spec.kind), spec.options)

## Normalize a stored-form value against a spec (schema defaults
## and the core-coerce cross-check). Strict: one bad element /
## field / unknown struct key fails the whole value, like a bad
## array-of-enum default. Generated from_row helpers are the
## tolerant mirror (good parts kept, bad parts defaulted).
static func _normalize_value(spec: Dictionary, v: Variant,
		strict: bool) -> Dictionary:
	var kind := str(spec.kind)
	if kind in ["array", "struct", "curve", "gradient"] and (v == null
			or ((v is String or v is StringName)
				and str(v).strip_edges().is_empty())):
		# DatumTable.coerce reads null/"" as the type default.
		return {"ok": true, "error": "", "value": _type_default(spec)}
	if SCALAR_TYPES.has(kind) or kind == "enum":
		var res := DatumTable.coerce(v, {"type": kind, "options": spec.options})
		if not res.ok: return {"ok": false, "error": str(res.error), "value": null}
		return {"ok": true, "error": "", "value": res.value}
	if kind == "array":
		var items: Variant = _array_items(v,
			_spec_leaf_kind(spec) != "float", _spec_array_text_ok(spec))
		if items == null:
			return {"ok": false, "error": "not an array: " + DatumTable._bounded_text(v), "value": null}
		var out: Array = []
		for i in (items as Array).size():
			var eres := _normalize_value(spec.element, items[i], strict)
			if not eres.ok:
				return {"ok": false, "error": "element %d: %s" % [i, eres.error], "value": null}
			out.append(eres.value)
		return {"ok": true, "error": "", "value": out}
	if kind == "struct":
		if v is String or v is StringName:
			# Duplicate-key / \u0000 guard, like coerce:
			# a superset-shape default (no coerce cross-
			# check) normalized last-wins / U+FFFD into
			# the generated class under ok=true.
			var dup_err := DatumTable._duplicate_key_error(
				str(v).strip_edges(), "struct")
			if dup_err != "":
				return {"ok": false, "error": dup_err, "value": null}
			var guarded := DatumTable._guard_json_exponents(str(v).strip_edges())
			if not (guarded[1] as Array).is_empty():
				return {"ok": false, "error": DatumTable._json_exponent_error(str(guarded[1][0])), "value": null}
			var json := JSON.new()
			if json.parse(str(guarded[0])) != OK \
					or not (json.data is Dictionary):
				return {"ok": false, "error": "not a struct object: " + DatumTable._bounded_text(v), "value": null}
			v = json.data
		if not (v is Dictionary):
			return {"ok": false, "error": "not a struct object: " + DatumTable._bounded_text(v), "value": null}
		var by_name := {}
		for fs in spec.fields: by_name[fs.name] = fs
		var out := {}
		for k in v:
			if not (k is String or k is StringName):
				return {"ok": false, "error": "struct key is not a string: " + DatumTable._bounded_text(k), "value": null}
			if not by_name.has(str(k)):
				if strict:
					return {"ok": false, "error": "unknown struct field: " + str(k), "value": null}
				continue
			var fres := _normalize_value(by_name[str(k)], v[k], strict)
			if not fres.ok:
				return {"ok": false, "error": "field %s: %s" % [str(k), fres.error], "value": null}
			out[str(k)] = fres.value
		for fs in spec.fields:
			if not out.has(fs.name):
				out[fs.name] = (fs.default as Variant).duplicate(true) \
					if fs.default is Array or fs.default is Dictionary else fs.default
		return {"ok": true, "error": "", "value": out}
	if kind == "curve": return _normalize_curve(v)
	if kind == "gradient": return _normalize_gradient(v)
	return {"ok": false, "error": "unknown type " + kind, "value": null}

## Does this array spec take the flat text form ("a;b", a lone
## "hello") DatumTable.coerce accepts for a plain array column?
## A struct field's array(scalar/enum/ref) is a core shape
## stored exactly like one, so its default and its from_row
## form must read the same text; array-of-struct / curve /
## nested-array inner text stays JSON-only, like core.
## _parse_spec stamps text_ok from the struct-field context.
static func _spec_array_text_ok(spec: Dictionary) -> bool:
	return bool(spec.get("text_ok", false))

## Array form of a value (Array / packed / JSON text, plus the
## flat ";" text form when allow_text), or null. The big-int
## guard mirrors DatumTable.coerce: an unquoted JSON int past 2^53
## would parse as a rounded double.
static func _array_items(v: Variant, guard_big: bool,
		allow_text: bool) -> Variant:
	if v is Array: return v
	if DatumTable._is_packed_array(v): return Array(v)
	if v is String or v is StringName:
		var s := str(v).strip_edges()
		if s.begins_with("["):
			if guard_big and not DatumTable._big_json_ints(s).is_empty():
				return null
			# Duplicate-key / \u0000 guard, like coerce
			# (gated on the spellings that can trip it).
			if (s.contains("{") or s.contains("\\u")) \
					and DatumTable._duplicate_key_error(s, "array") != "":
				return null
			var guarded := DatumTable._guard_json_exponents(s)
			if not (guarded[1] as Array).is_empty():
				return null
			var json := JSON.new()
			if json.parse(str(guarded[0])) == OK and json.data is Array:
				return json.data
			return null
		if allow_text:
			if s.is_empty(): return []
			return Array(s.split(";")).map(
				func(x): return str(x).strip_edges())
	return null

static func _spec_has_int(spec: Dictionary) -> bool:
	if str(spec.kind) == "int": return true
	if str(spec.kind) == "array": return _spec_has_int(spec.element)
	if str(spec.kind) == "struct":
		for fs in spec.fields:
			if _spec_has_int(fs): return true
	return false

static func _spec_leaf_kind(spec: Dictionary) -> String:
	var s := spec
	while str(s.kind) == "array": s = s.element
	return str(s.kind)

static func _is_number(v: Variant) -> bool:
	return (v is int or v is float) and not (v is bool) \
		and (not (v is float) or is_finite(v))

## {"points": [[x, y], …], "easing": name?} (bare point array /
## Vector2 points / {x, y} points / JSON text also accepted),
## points sorted by x, easing canonical (absent/"linear"
## canonicalizes away, "cubic" reads cubic_in_out). Mirrors
## DatumTable curve coerce exactly — duplicate x and unknown
## easings refused by name, empty points is the legal cleared
## cell — by delegating to it, so the two cannot drift.
static func _normalize_curve(v: Variant) -> Dictionary:
	var res := DatumTable.coerce(v, {"type": "curve"})
	if not res.ok:
		return {"ok": false, "error": str(res.error), "value": null}
	return {"ok": true, "error": "", "value": res.value}

## One finite coordinate from a number or numeric text, [ok, float]
## (DatumTable curve/gradient coerce accepts both).
static func _coord(v: Variant) -> Array:
	if v is int: return [true, float(v)]
	if v is float: return [is_finite(v), v]
	if v is String or v is StringName:
		var res := DatumTable.coerce(str(v), {"type": "float"})
		return [res.ok, float(res.value) if res.ok else 0.0]
	return [false, 0.0]

## {"stops": [[offset, "#hex"], …]} (bare stop array / Color or
## named-color stops / JSON text also accepted), stops sorted by
## offset in 0..1, colors normalized to lowercase #rrggbb
## (#rrggbbaa when alpha < 1). Mirrors DatumTable gradient coerce:
## duplicate offset and out-of-range offset/color refused, empty
## stops is the legal cleared cell.
static func _normalize_gradient(v: Variant) -> Dictionary:
	var raw: Variant = v
	if raw is String or raw is StringName:
		var dup_err := DatumTable._duplicate_key_error(
			str(raw).strip_edges(), "gradient")
		if dup_err != "":
			return {"ok": false, "error": dup_err, "value": null}
		var guarded := DatumTable._guard_json_exponents(str(raw).strip_edges())
		if not (guarded[1] as Array).is_empty():
			return {"ok": false, "error": DatumTable._json_exponent_error(str(guarded[1][0])), "value": null}
		var json := JSON.new()
		if json.parse(str(guarded[0])) != OK:
			return {"ok": false, "error": "not a gradient: " + DatumTable._bounded_text(v), "value": null}
		raw = json.data
	if raw is Dictionary:
		for k in raw:
			if str(k) != "stops":
				return {"ok": false, "error": "gradient has unknown key %s (use stops)" % DatumTable._bounded_text(k), "value": null}
	var stops: Variant = raw.get("stops") if raw is Dictionary else raw
	if not (stops is Array):
		return {"ok": false, "error": "gradient stops is not an array: " + DatumTable._bounded_text(stops), "value": null}
	var out: Array = []
	for i in (stops as Array).size():
		var p: Variant = stops[i]
		if not (p is Array) or (p as Array).size() != 2:
			return {"ok": false, "error": "gradient stop %d is not an [offset, color] pair: %s" % [i, DatumTable._bounded_text(p)], "value": null}
		var co := _coord(p[0])
		if not co[0] or float(co[1]) < 0.0 or float(co[1]) > 1.0:
			return {"ok": false, "error": "gradient stop %d offset is not in 0..1: %s" % [i, DatumTable._bounded_text(p[0])], "value": null}
		var hex := _color_hex(p[1])
		if hex == "":
			return {"ok": false, "error": "gradient stop %d color is not a color in 0..1: %s" % [i, DatumTable._bounded_text(p[1])], "value": null}
		out.append([float(co[1]), hex])
	out.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	for i in range(1, out.size()):
		if float(out[i][0]) == float(out[i - 1][0]):
			return {"ok": false, "error": "gradient has duplicate offset %s" % str(out[i][0]), "value": null}
	return {"ok": true, "error": "", "value": {"stops": out}}

static func _color_hex(v: Variant) -> String:
	var res := DatumTable.coerce(v, {"type": "color"})
	if not res.ok: return ""
	var c: Color = res.value
	if c.r < 0.0 or c.r > 1.0 or c.g < 0.0 or c.g > 1.0 \
			or c.b < 0.0 or c.b > 1.0 or c.a < 0.0 or c.a > 1.0:
		return ""
	return "#" + c.to_html(c.a < 1.0)

## Struct field name -> valid identifier ("max hp" -> max_hp,
## "café" -> caf, "2nd" -> value_2nd, "⚔" -> value). The exact
## name stays the Dictionary key; only the field is sanitized.
static func _sanitize_field(name: String) -> String:
	var parts: Array = []
	for i in name.length():
		var ch := name[i]
		parts.append(ch if (ch >= "a" and ch <= "z")
			or (ch >= "A" and ch <= "Z")
			or (ch >= "0" and ch <= "9") or ch == "_" else "_")
	var out := "".join(parts)
	while out.contains("__"): out = out.replace("__", "_")
	out = out.trim_prefix("_").trim_suffix("_")
	if out.is_empty(): out = "value"
	if out[0].is_valid_int(): out = "value_" + out
	return out

## Comment-only rendering of a spec. Struct field names are arbitrary text
## ("max hp", café), so they go through _comment_safe here: a field name
## carrying a newline would otherwise break out of the field-note comment
## and make the generated file unparseable.
static func _spec_text(spec: Dictionary) -> String:
	match str(spec.kind):
		"array": return "array<%s>" % _spec_text(spec.element)
		"struct":
			var parts: Array = []
			for fs in spec.fields:
				if parts.size() >= 6:
					parts.append("…")
					break
				parts.append("%s:%s" % [_comment_safe(str(fs.name)),
					_spec_text(fs)])
			return "struct<%s>" % ", ".join(parts)
		_: return str(spec.kind)

static func _spec_gd_type(spec: Dictionary) -> String:
	match str(spec.kind):
		"array":
			var e: Dictionary = spec.element
			# Array[Array[T]] does not parse; the inner arrays
			# are typed at runtime by the coerce helper.
			if str(e.kind) == "array": return "Array[Array]"
			return "Array[%s]" % _spec_gd_type(e)
		"struct": return str(spec.inner_name)
		"enum": return str(spec.enum_name)
		"curve", "gradient": return "Dictionary"
		_: return _scalar_gd_type(str(spec.kind))

## Stored-form literal for a normalized spec value.
static func _spec_stored_literal(spec: Dictionary, v: Variant) -> String:
	match str(spec.kind):
		"enum":
			return _gd_string(str(v))
		"array":
			var items: Array = []
			for item in v:
				items.append(_spec_stored_literal(spec.element, item))
			return "\n".join(_wrapped(items, "[", "]"))
		"struct":
			var pairs: Array = []
			for fs in spec.fields:
				pairs.append("%s: %s" % [_gd_string(str(fs.name)),
					_spec_stored_literal(fs, (v as Dictionary).get(fs.name, fs.default))])
			return "\n".join(_wrapped(pairs, "{", "}"))
		"curve":
			var pts: Array = []
			for p in (v as Dictionary).get("points", []):
				pts.append("[%s, %s]" % [_float_literal(float(p[0])),
					_float_literal(float(p[1]))])
			var easing := str((v as Dictionary).get("easing", ""))
			if easing != "" and easing != "linear":
				return "{\"points\": %s, \"easing\": %s}" % [
					"\n".join(_wrapped(pts, "[", "]")),
					_gd_string(easing)]
			return "{\"points\": %s}" % "\n".join(_wrapped(pts, "[", "]"))
		"gradient":
			var stops: Array = []
			for p in (v as Dictionary).get("stops", []):
				stops.append("[%s, %s]" % [_float_literal(float(p[0])),
					_gd_string(str(p[1]))])
			return "{\"stops\": %s}" % "\n".join(_wrapped(stops, "[", "]"))
		_:
			return _value_literal(str(spec.kind), v, spec)

## Expression for a normalized spec value as the typed field
## value / parse-helper fallback (struct values are instances,
## enum values are enum members, arrays are stored literals the
## parse helper rebuilds typed).
static func _spec_value_expr(spec: Dictionary, v: Variant) -> String:
	if str(spec.kind) == "struct":
		return str(spec.inner_name) + ".new()"
	if str(spec.kind) == "enum":
		var idx: int = (spec.options as Array).find(str(v))
		return "%s.%s" % [spec.enum_name, spec.members[maxi(idx, 0)]]
	if str(spec.kind) == "array":
		# Through the parse helper: a stored literal like
		# [{"item": …}] cannot convert to Array[DropValue], and
		# nested inner arrays must be built typed.
		return "%s(%s, [])" % [spec.parse_helper,
			_spec_stored_literal(spec, v)]
	return _spec_stored_literal(spec, v)

static func _spec_default_expr(spec: Dictionary) -> String:
	return _spec_value_expr(spec, spec.default)

## Why this spec is beyond what DatumTable core stores ("" when it
## is a core shape). Core bounds nesting at one extra level
## with a scalar inner type; struct fields are scalar (ref
## included), array(scalar/enum/ref), curve, gradient, or one nested
## struct (identifier names, {name, type, options?,
## element_type?, ref_table?, fields?} only, 64 max per level);
## and curve/gradient/random_range are not array elements.
## Codegen still generates the superset — from_row /
## to_dictionary work — but warns, since table validate() will
## flag such a column.
static func _spec_core_issue(spec: Dictionary, col: Dictionary) -> String:
	if not DatumTable.TYPES.has("struct"):
		return ""
	if col.get("element") is Dictionary \
			or col.get("element_type") is Dictionary \
			or col.get("inner_type") is Dictionary \
			or col.has("inner_inner_type"):
		return "spec-Dictionary element form (core columns spell element_type/inner_type as strings)"
	var kind := str(spec.kind)
	if kind == "curve" or kind == "gradient":
		return ""
	var struct_spec: Dictionary = {}
	if kind == "struct":
		struct_spec = spec
	elif kind == "array":
		var elem: Dictionary = spec.element
		if str(elem.kind) == "struct":
			struct_spec = elem
		elif str(elem.kind) == "array":
			var inner_kind := str(elem.element.kind)
			var scalars: Array = DatumTable.ELEMENT_TYPES.duplicate()
			scalars.erase("array"); scalars.erase("struct")
			if not scalars.has(inner_kind):
				return "nested array inner type %s (core nesting is one level with a scalar inner type)" % inner_kind
			return ""
		else:
			return "array element type %s (core elements are scalar, array or struct)" % str(elem.kind)
	if struct_spec.is_empty():
		return ""
	return _struct_core_issue(struct_spec, col.get("fields", []), 0)

## _spec_core_issue's struct walk: one struct level's fields
## against the core field set, recursing into the one nested
## struct level. raw_fields aligns with spec.fields by index
## when the schema carried it in core spelling.
static func _struct_core_issue(struct_spec: Dictionary,
		raw_fields: Variant, depth: int) -> String:
	var table_script: Script = DatumTable
	var constants: Dictionary = table_script.get_script_constant_map()
	var field_types: Array = constants.get(&"STRUCT_FIELD_TYPES",
		["string", "stringname", "int", "float", "bool", "enum",
			"color", "vector2", "vector3"])
	var element_types: Array = constants.get(
		&"STRUCT_ARRAY_ELEMENT_TYPES", field_types + ["ref"])
	if (struct_spec.fields as Array).size() > 64:
		return "struct with %d fields (core limit 64)" % (struct_spec.fields as Array).size()
	var seen_lower := {}
	for i in (struct_spec.fields as Array).size():
		var fs: Dictionary = struct_spec.fields[i]
		var fname := str(fs.name)
		if not fname.is_valid_identifier():
			return "struct field name '%s' is not an identifier" % fname
		if seen_lower.has(DatumText._identity_key(fname)):
			return "struct fields duplicate ignoring case: %s" % fname
		seen_lower[DatumText._identity_key(fname)] = true
		var raw: Dictionary = {}
		if raw_fields is Array and i < (raw_fields as Array).size() \
				and raw_fields[i] is Dictionary:
			raw = raw_fields[i]
		var fkind := str(fs.kind)
		var allowed_keys: Array = ["name", "type"]
		if fkind == "enum":
			allowed_keys.append("options")
		elif fkind == "ref":
			allowed_keys.append("ref_table")
		elif fkind == "array":
			allowed_keys.append_array(
				["element_type", "options", "ref_table"])
		elif fkind == "struct":
			allowed_keys.append("fields")
		for k in raw:
			if str(k) == "default":
				return "struct field %s key 'default' (core fields do not store per-field defaults)" % fname
			if str(k) not in allowed_keys:
				return "struct field %s key '%s' (core fields are {name, type, options, element_type, ref_table, fields})" % [fname, str(k)]
		if field_types.has(fkind) or fkind in ["curve", "gradient"]:
			continue
		if fkind == "array":
			var ekind := str(fs.element.kind)
			if not element_types.has(ekind):
				return "struct field %s array element type %s (core struct array fields hold scalar/enum/ref elements only)" % [fname, ekind]
			if ekind != "enum" and raw.get("options") is Array \
					and not (raw["options"] as Array).is_empty():
				return "struct field %s key 'options' (core options only apply to enum fields)" % fname
			if ekind != "ref" and raw.has("ref_table"):
				return "struct field %s key 'ref_table' (core ref_table only applies to ref / array(ref) fields)" % fname
			continue
		if fkind == "struct":
			if depth >= 1:
				return "struct field %s type struct (core nested struct is one level only)" % fname
			var sub := _struct_core_issue(fs, raw.get("fields", []),
				depth + 1)
			if sub != "":
				return "struct field %s: %s" % [fname, sub]
			continue
		return "struct field %s type %s (core struct fields are scalar/ref, array(scalar/enum/ref), curve, gradient, or one nested struct)" % [fname, fkind]
	return ""

## Plan enum / inner-class type names for a spec tree in one
## scope. used_types is the scope's type-name set (row scope:
## the enum planner's set, so an inner class and a column enum
## cannot both be StatsValue; struct scope: the inner class's
## own set, seeded here with its fields and API names).
static func _plan_spec_types(spec: Dictionary, used_types: Dictionary,
		global_classes: Dictionary, autoloads: Dictionary,
		hint: String) -> void:
	spec.hint = hint
	match str(spec.kind):
		"enum":
			var ename := _pascal(hint)
			if ename.is_empty() or ename[0].is_valid_int():
				ename = "Value" + ename
			if used_types.has(ename) or ClassDB.class_exists(ename):
				ename = _unique(ename + "Kind", used_types)
			used_types[ename] = true
			spec.enum_name = ename
			spec.members = []
			var used_members := {}
			for o in spec.options:
				var member := _unique(_member_name(str(o)), used_members)
				used_members[member] = true
				(spec.members as Array).append(member)
		"array":
			_plan_spec_types(spec.element, used_types,
				global_classes, autoloads, hint)
		"struct":
			var base := _pascal(hint)
			if base.is_empty() or base[0].is_valid_int():
				base = "Value" + base
			var inner := base + "Value"
			if used_types.has(inner) or ClassDB.class_exists(inner):
				inner = _unique(inner, used_types)
			used_types[inner] = true
			spec.inner_name = inner
			spec.want_inner_name = base + "Value"
			# Inner scope: fields, enums, sub-structs and helpers
			# all share it. Seeded like the row scope (reserved /
			# global / autoload names break annotations the same
			# way inside an inner class) plus the inner API.
			var scope := {inner: true}
			for r in RESERVED: scope[r] = true
			for r in GLOBAL_ENUMS: scope[r] = true
			for g in global_classes: scope[g] = true
			for a in autoloads: scope[a] = true
			for api in ["from_dictionary", "to_dictionary", "_datum_copy",
					"_to_string", "_init", "script", "script_changed",
					"property_list_changed"]:
				scope[api] = true
			spec.scope_used = scope
			var used_fields := {inner: true}
			for fs in spec.fields:
				var field := _sanitize_field(str(fs.name))
				if RESERVED.has(field) or scope.has(field) \
						or used_fields.has(field) \
						or ClassDB.class_exists(field):
					field = _unique(field + "_", used_fields)
				used_fields[field] = true
				scope[field] = true
				fs.field = field
			for fs in spec.fields:
				_plan_spec_types(fs, scope, global_classes,
					autoloads, str(fs.field))

## Plan parse/stored/API helper names for a spec tree in one
## scope. used is the scope's helper-name set; shared dedups the
## per-scope scalar/curve/gradient/items helpers (row scope:
## the existing type_helpers dict, so _datum_int is shared with
## flat columns). path is the field-based name stem.
static func _plan_spec_helpers(spec: Dictionary, used: Dictionary,
		shared: Dictionary, path: String) -> void:
	match str(spec.kind):
		"array":
			spec.parse_helper = _unique("_parse_" + path, used)
			used[spec.parse_helper] = true
			spec.stored_helper = _unique("_stored_" + path, used)
			used[spec.stored_helper] = true
			if not shared.has("array_items"):
				shared["array_items"] = _unique("_datum_array_items", used)
				used[shared["array_items"]] = true
			spec.items_helper = shared["array_items"]
			_plan_spec_helpers(spec.element, used, shared, path + "_element")
		"struct":
			spec.parse_helper = _unique("_parse_" + path, used)
			used[spec.parse_helper] = true
			var inner_shared := {}
			for fs in spec.fields:
				_plan_field_api(fs, str(fs.field), spec.scope_used, inner_shared)
				_plan_spec_helpers(fs, spec.scope_used, inner_shared,
					str(fs.field))
		"enum":
			spec.values_const = _unique(
				str(spec.hint).to_snake_case().to_upper() + "_VALUES", used)
			used[spec.values_const] = true
			spec.parse_helper = _unique("_parse_" + path, used)
			used[spec.parse_helper] = true
		"curve", "gradient":
			var kind := str(spec.kind)
			if not shared.has(kind):
				shared[kind] = _unique("_datum_" + kind, used)
				used[shared[kind]] = true
			spec.parse_helper = shared[kind]
		_:
			var kind := str(spec.kind)
			if not shared.has(kind):
				shared[kind] = _unique("_datum_" + kind, used)
				used[shared[kind]] = true
			spec.parse_helper = shared[kind]

## API helpers hanging off one field/column spec: sample_ for
## curve/gradient (index form for array elements), roll_ for
## random ranges, <field>_names for nested enums, load_/resolve_
## for path/ref fields (struct fields; flat columns keep their
## existing planning). Names land on the spec.
static func _plan_field_api(spec: Dictionary, field: String,
		used: Dictionary, shared: Dictionary) -> void:
	var kind := str(spec.kind)
	var elem_kind := str(spec.element.kind) if kind == "array" else ""
	if kind in ["curve", "gradient"] or elem_kind in ["curve", "gradient"]:
		var sample_kind := kind if kind in ["curve", "gradient"] else elem_kind
		spec.sample_helper = _unique("sample_" + field, used)
		used[spec.sample_helper] = true
		var core_key := "sample_" + sample_kind
		if not shared.has(core_key):
			shared[core_key] = _unique("_datum_sample_" + sample_kind, used)
			used[shared[core_key]] = true
		spec.sample_core = shared[core_key]
		spec.sample_kind = sample_kind
		# The sample core normalizes through the curve/gradient
		# helper; make sure that helper is planned in this scope.
		if not shared.has(sample_kind):
			shared[sample_kind] = _unique("_datum_" + sample_kind, used)
			used[shared[sample_kind]] = true
		spec.sample_normalize = shared[sample_kind]
	if kind == "random_range" or elem_kind == "random_range":
		spec.roll_helper = _unique("roll_" + field, used)
		used[spec.roll_helper] = true
	if kind == "enum":
		spec.name_helper = _unique(field + "_name", used)
		used[spec.name_helper] = true
	elif kind == "array" and elem_kind == "enum":
		spec.name_helper = _unique(field + "_names", used)
		used[spec.name_helper] = true
	elif kind == "array" and _spec_leaf_kind(spec) == "enum" \
			and str(spec.element.kind) == "array":
		spec.name_helper = _unique(field + "_names", used)
		used[spec.name_helper] = true
	if kind in ["texture", "scene", "resource"] \
			or (kind == "array" and elem_kind in ["texture", "scene", "resource"]) \
			or (kind == "array" and elem_kind == "array"
				and _spec_leaf_kind(spec) in ["texture", "scene", "resource"]):
		spec.load_helper = _unique("load_" + field, used)
		used[spec.load_helper] = true
	if kind == "ref" or (kind == "array" and elem_kind == "ref") \
			or (kind == "array" and elem_kind == "array"
				and _spec_leaf_kind(spec) == "ref"):
		spec.resolve_helper = _unique("resolve_" + field, used)
		used[spec.resolve_helper] = true

## Struct specs whose inner class lives in this scope (a struct
## column, or a struct element at any array depth; struct fields
## of a struct live inside that struct's class instead).
static func _collect_scope_structs(spec: Dictionary, out: Array) -> void:
	if str(spec.kind) == "struct":
		out.append(spec)
	elif str(spec.kind) == "array":
		_collect_scope_structs(spec.element, out)

## Which generated file this is, from the marker line's suffix:
## "row class", "row id enum", or "" when unrecognized (old or
## hand-marked files keep the old overwrite behaviour).
static func _generated_kind(source: String) -> String:
	var first := source.trim_prefix("\ufeff").get_slice("\n", 0)
	# The marker suffixes the generators actually write;
	# the old probe strings matched nothing, so this guard
	# never fired and kind was always "".
	if first.contains("(Generate Row Class)"): return "row class"
	if first.contains("(row class Id enum)"): return "row id enum"
	return ""

## Table name recorded by TABLE_MARKER, "" for files generated before it
## existed (those keep the old overwrite behaviour).
static func _table_name_in(source: String) -> String:
	# Only the header comment block counts; the same text later in the
	# file (a string literal, a comment) is not an owner line.
	for line in source.split("\n"):
		var t := line.strip_edges()
		if t.begins_with(TABLE_MARKER) \
				or t.begins_with(TABLE_MARKER):
			var name_text := t.trim_prefix(TABLE_MARKER) \
				.trim_prefix(TABLE_MARKER).strip_edges()
			# A \u0000 / unpaired-surrogate escape parses
			# to the U+FFFD spelling: a table actually
			# named that way then read as this file's
			# owner and could overwrite it. The raw
			# marker text matches no table name a
			# generated marker could record, so the
			# overwrite guards refuse by name instead.
			if name_text.contains("\\u") and DatumTable._duplicate_key_error(name_text, "table name") != "":
				return name_text
			var parsed: Variant = JSON.parse_string(str(DatumTable._guard_json_exponents(name_text)[0]))
			return str(parsed) if parsed is String else ""
		if t != "" and not t.begins_with("#"):
			break
	return ""

## Source table path recorded by SOURCE_MARKER, "" when the
## table was unsaved or the file predates the marker. Two
## different tables can share a table_name (base/dlc
## "Weapons"); the name alone let the second silently
## replace the first table's generated class.
static func _source_in(source: String) -> String:
	for line in source.split("\n"):
		var t := line.strip_edges()
		if t.begins_with(SOURCE_MARKER):
			var text := t.trim_prefix(SOURCE_MARKER).strip_edges()
			var parsed: Variant = JSON.parse_string(
				str(DatumTable._guard_json_exponents(text)[0]))
			return str(parsed) if parsed is String else ""
		if t != "" and not t.begins_with("#"):
			break
	return ""

static func _class_name_in(source: String) -> String:
	# class_name sits in the header block of a generated file; a later
	# "class_name ..." inside a string/comment must not be read as it.
	# The header may legitimately carry @tool / extends before it (a
	# user adding @tool to a generated file, or extends-first order)
	# and a tab after the keyword — reading only "class_name " as the
	# very first code line missed those, so generate_to_file silently
	# overwrote a different class's file. Scan the header lines only:
	# blank, comment, @tool/@icon, extends, then class_name.
	for line in source.split("\n"):
		var t := line.strip_edges()
		if t == "" or t.begins_with("#") or t.begins_with("@tool") \
				or t.begins_with("@icon") or t.begins_with("extends ") \
				or t.begins_with("extends\t"):
			continue
		if t.begins_with("class_name ") or t.begins_with("class_name\t"):
			var rest := t.trim_prefix("class_name").strip_edges()
			var name := ""
			for i in rest.length():
				var ch := rest[i]
				if ch == " " or ch == "\t" or ch == "#":
					break
				name += ch
			return name
		break
	return ""

static func _gd_type(f: Dictionary) -> String:
	if f.get("is_new", false):
		return _spec_gd_type(f.spec)
	if f.type == "array":
		return "Array[%s]" % (str(f.enum_name) if _is_enum(f) else _scalar_gd_type(str(f.element_type)))
	return _scalar_gd_type(str(f.type)) if f.type != "enum" else str(f.enum_name)

static func _scalar_gd_type(type: String) -> String:
	match type:
		"int": return "int"
		"float": return "float"
		"bool": return "bool"
		"color": return "Color"
		"vector2": return "Vector2"
		"vector3": return "Vector3"
		"stringname": return "StringName"
		"random_range": return "Dictionary"  # {"min": float, "max": float}
		_: return "String"  # string + texture/scene/resource paths

static func _literal(f: Dictionary) -> String:
	if f.get("is_new", false):
		return _spec_value_expr(f.spec, f.default)
	if f.type == "array":
		var items: Array = []
		for item in f.default: items.append(_value_literal(str(f.element_type), item, f))
		# Wrapped like the enum/const lines: a 5000-element
		# default otherwise emits a ~58KB single line (three
		# copies: field, stored default, fallback).
		return "\n".join(_wrapped(items, "[", "]"))
	return _value_literal(str(f.type), f.default, f)

## Default in stored form, for from_row's row.get(name, …): an enum default
## must go in as its option string, not the enum int — coerce reads int 0 as
## the option "0", so a missing field whose options contain "0"/"1" would
## otherwise come back as that option instead of the column default
## (array-of-enum likewise, element by element).
static func _stored_literal(f: Dictionary) -> String:
	if f.get("is_new", false):
		return _spec_stored_literal(f.spec, f.default)
	if f.type == "enum":
		return _gd_string(str(f.default))
	if f.type == "array" and f.element_type == "enum":
		var items: Array = []
		for item in f.default: items.append(_gd_string(str(item)))
		return "\n".join(_wrapped(items, "[", "]"))
	return _literal(f)

## Vector/Color defaults are spelled component-wise through
## _float_literal, not var_to_str: var_to_str drops the sign of
## -0.0 components (Vector2(-0.0, 0) -> "Vector2(0, 0)"), so the
## generated default silently differed from the column default.
static func _value_literal(type: String, v: Variant, f: Dictionary) -> String:
	match type:
		"enum":
			var idx: int = (f.options as Array).find(str(v))
			return "%s.%s" % [f.enum_name, f.members[maxi(idx, 0)]]
		"int": return str(int(v))
		"float": return _float_literal(float(v))
		"bool": return "true" if bool(v) else "false"
		"color":
			var c := v as Color
			return "Color(%s, %s, %s, %s)" % [_float_literal(c.r),
				_float_literal(c.g), _float_literal(c.b), _float_literal(c.a)]
		"vector2":
			var v2 := v as Vector2
			return "Vector2(%s, %s)" % [_float_literal(v2.x), _float_literal(v2.y)]
		"vector3":
			var v3 := v as Vector3
			return "Vector3(%s, %s, %s)" % [_float_literal(v3.x),
				_float_literal(v3.y), _float_literal(v3.z)]
		"stringname":
			return "&" + _gd_string(str(v))
		"random_range":
			var d := v as Dictionary
			return "{\"min\": %s, \"max\": %s}" % [
				_float_literal(float(d.get("min", 0.0))),
				_float_literal(float(d.get("max", 1.0)))]
		_: return _gd_string(str(v))

## Literal/expression that evaluates to the exact same double.
## var_to_str alone silently changes values like 123456789.123456789,
## and Godot's decimal parser cannot spell every double (denormals
## flush to 0 as literals), so inexact-decimal defaults fall back to
## an exact mantissa * 2^e expression instead of a changed value.
static func _float_literal(v: float) -> String:
	if v == 0.0:
		# signf(-0.0) is 0 in Godot, hence 1.0 / v. A bare -0.0
		# literal must not be emitted: GDScript's constant pool
		# dedups -0.0/0.0 (equal, same hash), so the first zero
		# literal in the file flips every other zero default's
		# sign (a -0.0 column turned a +0.0 column negative, in
		# scalar, array and Vector/Color component positions).
		# A runtime parse is not pooled and keeps both signs.
		return "\"-0.0\".to_float()" if 1.0 / v < 0.0 else "0.0"
	# DatumTable's text form is verified to parse back exactly (decimal
	# when possible). When it had to use hex float, a GDScript literal
	# cannot spell it, so emit the exact binary value as an
	# expression: mantissa (<= 2^53, exact) scaled by a power of two.
	var text := DatumTable.value_to_text(v)
	if not text.contains("0x"):
		return text
	var bytes := PackedByteArray(); bytes.resize(8); bytes.encode_double(0, v)
	var bits: int = bytes.decode_u64(0)
	var exp := int((bits >> 52) & 0x7ff)
	var frac: int = bits & ((1 << 52) - 1)
	var mant: int = frac if exp == 0 else frac + (1 << 52)
	var e2: int = -1074 if exp == 0 else exp - 1075
	return "%sfloat(%d) * pow(2.0, %d)" % ["-" if bits < 0 else "", mant, e2]

## GDScript string literal for arbitrary user text (row ids, enum
## options, defaults, table names, ref paths). JSON.stringify
## alone leaves the invisible bidi controls (U+200E/200F,
## U+202A-202E, U+2066-2069) literal, and the GDScript parser
## rejects any file containing them ("Invisible text direction
## control character present") — a row id pasted from a chat or
## spreadsheet with an embedded U+202E made generate_source
## report ok while emitting a file that does not parse. Escape
## them as \uXXXX (still valid JSON, so the table-name marker
## parses back to the exact name; the literal evaluates to the
## exact string).
static func _gd_string(s: String) -> String:
	var out := JSON.stringify(s)
	for cp in [0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D,
			0x202E, 0x2066, 0x2067, 0x2068, 0x2069]:
		out = out.replace(String.chr(cp), "\\u%04x" % cp)
	return out

static func _comment_safe(s: String) -> String:
	# Bidi controls break the parser even inside comments, so
	# they are blanked like newlines (the exact text stays in
	# the _gd_string literals beside the comment).
	var out := s.replace("\n", " ").replace("\r", " ") \
		.replace(String.chr(0x2028), " ") \
		.replace(String.chr(0x2029), " ")
	for cp in [0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D,
			0x202E, 0x2066, 0x2067, 0x2068, 0x2069]:
		out = out.replace(String.chr(cp), " ")
	return out

## One line when short; wrapped one chunk per line when a big table
## would otherwise emit a multi-kilobyte enum/const line.
static func _wrapped(items: Array, prefix: String, suffix: String) -> Array:
	var joined := ", ".join(items)
	if prefix.length() + joined.length() + suffix.length() <= 110:
		return [prefix + joined + suffix]
	var out: Array = [prefix]
	var chunk := ""
	for item in items:
		var piece := str(item)
		if chunk != "" and chunk.length() + 2 + piece.length() > 100:
			out.append("\t" + chunk + ",")
			chunk = piece
		else:
			chunk = piece if chunk == "" else chunk + ", " + piece
	if chunk != "": out.append("\t" + chunk)
	out.append(suffix)
	return out

## --- Generated-code emit for the spec path. Every function
## takes the scope indent ("" row class, "\t" inner class, …) so
## the same code emits at any nesting depth.
static func _ind(lines: Array, indent: String) -> Array:
	if indent == "": return lines
	return lines.map(func(l): return indent + str(l) if str(l) != "" else l)

static func _enum_helper_lines(fn: String, enum_name: String,
		values_const: String, indent: String) -> Array:
	return _ind(["static func %s(v: Variant, fallback: %s) -> %s:" % [fn, enum_name, enum_name],
		"\tvar res := DatumTable.coerce(v, {\"type\": \"enum\", \"options\": %s})" % values_const,
		"\tif not res.ok: return fallback",
		"\tvar idx := %s.find(res.value)" % values_const,
		"\treturn idx as %s if idx >= 0 else fallback" % enum_name], indent)

## Enum specs whose enum lives in this scope (nested-array enums
## included; struct fields' enums live in the inner class).
static func _collect_scope_enums(spec: Dictionary, out: Array) -> void:
	if str(spec.kind) == "enum":
		out.append(spec)
	elif str(spec.kind) == "array":
		_collect_scope_enums(spec.element, out)

## [struct spec, effective default Dictionary] pairs for this
## scope: a struct field's effective default comes from the
## enclosing value, an array element's is its field defaults.
static func _collect_struct_pairs(spec: Dictionary,
		effective: Variant, out: Array) -> void:
	if str(spec.kind) == "struct":
		out.append([spec, effective if effective is Dictionary else spec.default])
	elif str(spec.kind) == "array":
		_collect_struct_pairs(spec.element, spec.element.default, out)

## Field initializer for an effective default value.
static func _field_decl_expr(spec: Dictionary, effective: Variant) -> String:
	return _spec_value_expr(spec, effective)

## Stored-form conversion expression for a typed value. The expr is a field
## or an array item, and hand-set values reach here: a struct field/element
## set to null (object-typed vars are nullable) would otherwise script-error
## to_dictionary() and lose the whole Dictionary; a nested enum element
## holding its option string (inner arrays are untyped, so [["rare"]]
## assigns fine) would read int("rare") == 0 and silently store the first
## option. Guard both; null struct stores {} (from_dictionary({}) is the
## defaults, so the round trip stays sane).
static func _stored_expr(spec: Dictionary, expr: String,
		untyped_item: bool = false) -> String:
	match str(spec.kind):
		"enum":
			return "(%s[int(%s)] if (%s is int or (%s is float and is_finite(%s))) and int(%s) >= 0 and int(%s) < %s.size() else (str(%s) if %s.has(str(%s)) else \"\"))" \
				% [spec.values_const, expr, expr, expr, expr, expr, expr,
					spec.values_const, expr, spec.values_const, expr]
		"array":
			return "%s(%s)" % [spec.stored_helper, expr]
		"struct":
			if not untyped_item:
				# Typed field: only null can be wrong, and
				# `self.stats is Dictionary` does not parse.
				return "(%s.to_dictionary() if %s != null else {})" \
					% [expr, expr]
			# Inner arrays are untyped, so an element can also be
			# the stored Dictionary itself ([[{"hp": 1}]]) or junk;
			# only a real instance gets to_dictionary().
			return "(%s.to_dictionary() if %s is %s else (%s.duplicate(true) if %s is Dictionary else {}))" \
				% [expr, expr, spec.inner_name, expr, expr]
		"curve", "gradient", "random_range":
			return "(%s.duplicate(true) if %s is Dictionary else {})" \
				% [expr, expr]
		_:
			return expr

## Generated mirror of _array_items: allow_text is the flat
## ";" form (struct-field array(scalar/enum/ref), like a plain
## array column); "" is the cleared cell for every array kind,
## like DatumTable.coerce, never the column default.
static func _array_items_lines(fn: String, indent: String) -> Array:
	return _ind(["static func %s(v: Variant, guard_big: bool, allow_text: bool) -> Variant:" % fn,
		"\tif v is Array: return v",
		"\tif v is PackedStringArray or v is PackedInt32Array or v is PackedInt64Array or v is PackedFloat32Array or v is PackedFloat64Array or v is PackedByteArray or v is PackedColorArray or v is PackedVector2Array or v is PackedVector3Array or v is PackedVector4Array: return Array(v)",
		"\tif v is String or v is StringName:",
		"\t\tvar s := str(v).strip_edges()",
		"\t\tif s.is_empty(): return []",
		"\t\tif s.begins_with(\"[\"):",
		"\t\t\tif guard_big and not DatumTable._big_json_ints(s).is_empty(): return null",
		"\t\t\tif (s.contains(\"{\") or s.contains(\"\\\\u\")) and DatumTable._duplicate_key_error(s, \"array\") != \"\": return null",
		"\t\t\tvar json := JSON.new()",
		"\t\t\tvar guarded := DatumTable._guard_json_exponents(s)",
		"\t\t\tif not (guarded[1] as Array).is_empty(): return null",
		"\t\t\tif json.parse(str(guarded[0])) == OK and json.data is Array: return json.data",
		"\t\t\treturn null",
		"\t\tif allow_text: return Array(s.split(\";\")).map(func(x): return str(x).strip_edges())",
		"\treturn null"], indent)

static func _curve_lines(fn: String, indent: String) -> Array:
	return _ind(["## Normalize a curve value to {\"points\": [[x, y], …]} sorted",
		"## by x, plus \"easing\" when non-linear (empty points is the",
		"## cleared cell), or the fallback when invalid (duplicate x /",
		"## unknown easing refused, like DatumTable.coerce).",
		"static func %s(v: Variant, fallback: Dictionary) -> Dictionary:" % fn,
		"\tif v == null or ((v is String or v is StringName) and str(v).strip_edges().is_empty()): return fallback.duplicate(true)",
		"\tvar res := DatumTable.coerce(v, {\"type\": \"curve\"})",
		"\treturn res.value if res.ok else fallback.duplicate(true)"], indent)

static func _gradient_lines(fn: String, indent: String) -> Array:
	return _ind(["## Normalize a gradient value to {\"stops\": [[offset, \"#hex\"], …]}",
		"## sorted by offset in 0..1 (empty stops is the cleared cell),",
		"## or the fallback when invalid (duplicate offset refused).",
		"static func %s(v: Variant, fallback: Dictionary) -> Dictionary:" % fn,
		"\tvar raw: Variant = v",
		"\tif raw is String or raw is StringName:",
		"\t\tif DatumTable._duplicate_key_error(str(raw).strip_edges(), \"gradient\") != \"\": return fallback.duplicate(true)",
		"\t\tvar json := JSON.new()",
		"\t\tvar guarded := DatumTable._guard_json_exponents(str(raw).strip_edges())",
		"\t\tif not (guarded[1] as Array).is_empty(): return fallback.duplicate(true)",
		"\t\tif json.parse(str(guarded[0])) != OK: return fallback.duplicate(true)",
		"\t\traw = json.data",
		"\tif raw is Dictionary:",
		"\t\tfor k in raw:",
		"\t\t\tif str(k) != \"stops\": return fallback.duplicate(true)",
		"\tvar stops: Variant = raw.get(\"stops\") if raw is Dictionary else raw",
		"\tif not (stops is Array): return fallback.duplicate(true)",
		"\tvar out: Array = []",
		"\tfor i in stops.size():",
		"\t\tvar p: Variant = stops[i]",
		"\t\tif not (p is Array) or p.size() != 2: return fallback.duplicate(true)",
		"\t\tvar offset: float",
		"\t\tif p[0] is int: offset = float(p[0])",
		"\t\telif p[0] is float and is_finite(p[0]): offset = p[0]",
		"\t\telif p[0] is String or p[0] is StringName:",
		"\t\t\tvar ores := DatumTable.coerce(str(p[0]), {\"type\": \"float\"})",
		"\t\t\tif not ores.ok: return fallback.duplicate(true)",
		"\t\t\toffset = float(ores.value)",
		"\t\telse: return fallback.duplicate(true)",
		"\t\tif offset < 0.0 or offset > 1.0: return fallback.duplicate(true)",
		"\t\tvar cres := DatumTable.coerce(p[1], {\"type\": \"color\"})",
		"\t\tif not cres.ok: return fallback.duplicate(true)",
		"\t\tvar c: Color = cres.value",
		"\t\tif c.r < 0.0 or c.r > 1.0 or c.g < 0.0 or c.g > 1.0 or c.b < 0.0 or c.b > 1.0 or c.a < 0.0 or c.a > 1.0: return fallback.duplicate(true)",
		"\t\tout.append([offset, \"#\" + c.to_html(c.a < 1.0)])",
		"\tout.sort_custom(func(a, b): return float(a[0]) < float(b[0]))",
		"\tfor i in range(1, out.size()):",
		"\t\tif float(out[i][0]) == float(out[i - 1][0]): return fallback.duplicate(true)",
		"\treturn {\"stops\": out}"], indent)

static func _sample_curve_lines(fn: String, normalize_fn: String,
		indent: String) -> Array:
	# DatumTable.sample_curve_cell is the one easing implementation
	# (cell easing, catmull_rom included); normalize_fn is kept
	# in the signature for the shared-helper planner.
	return _ind(["static func %s(v: Variant, x: float) -> float:" % fn,
		"\treturn DatumTable.sample_curve_cell(v, x)"], indent)

static func _sample_gradient_lines(fn: String, normalize_fn: String,
		indent: String) -> Array:
	return _ind(["static func %s(v: Variant, t: float) -> Color:" % fn,
		"\tif not is_finite(t): return Color(0, 0, 0, 0)",
		"\tt = clampf(t, 0.0, 1.0)",
		"\tvar stops: Array = %s(v, {\"stops\": []})[\"stops\"]" % normalize_fn,
		"\tif stops.is_empty(): return Color(0, 0, 0, 0)",
		"\tvar i := -1",
		"\tfor j in stops.size():",
		"\t\tif float(stops[j][0]) <= t: i = j",
		"\t\telse: break",
		"\tif i < 0: return Color.html(str(stops[0][1]))",
		"\tif i == stops.size() - 1 or float(stops[i][0]) == t: return Color.html(str(stops[i][1]))",
		"\tvar t0 := float(stops[i][0])",
		"\tvar t1 := float(stops[i + 1][0])",
		"\treturn Color.html(str(stops[i][1])).lerp(Color.html(str(stops[i + 1][1])), (t - t0) / (t1 - t0))"], indent)

## Parse + stored + shared helpers for one spec tree in a scope.
## emitted dedups shared helpers (_datum_int, _datum_curve, …) across
## the scope; struct fields' helpers live in the inner class.
static func _emit_spec_helpers(spec: Dictionary, indent: String,
		emitted: Dictionary) -> Array:
	var lines: Array = []
	if spec.has("sample_core") and not emitted.has(spec.sample_core):
		emitted[spec.sample_core] = true
		lines.append("")
		if str(spec.get("sample_kind", "")) == "gradient":
			lines.append_array(_sample_gradient_lines(
				str(spec.sample_core), str(spec.sample_normalize), indent))
		else:
			lines.append_array(_sample_curve_lines(
				str(spec.sample_core), str(spec.sample_normalize), indent))
	match str(spec.kind):
		"array":
			var gd := _spec_gd_type(spec)
			lines.append("")
			lines.append_array(_ind([
				"static func %s(v: Variant, fallback: %s) -> %s:" % [spec.parse_helper, gd, gd],
				"\tvar items: Variant = %s(v, %s, %s)" % [spec.items_helper,
					"false" if _spec_leaf_kind(spec) == "float" else "true",
					"true" if _spec_array_text_ok(spec) else "false"],
				"\tif items == null: items = fallback",
				"\tvar out: %s = []" % gd,
				"\tfor item in items: out.append(%s(item, %s))" % [
					spec.element.parse_helper,
					_spec_default_expr(spec.element)],
				"\treturn out"], indent))
			lines.append("")
			# Variant, not the typed gd: a nested field's inner
			# arrays are untyped (row.grid = [[9, 8]] assigns, the
			# inner literal is a plain Array), so a typed
			# Array[int] parameter script-errored to_dictionary()
			# / <field>_names() on the natural hand assignment and
			# lost the whole Dictionary. Non-array groups store [].
			lines.append_array(_ind([
				"static func %s(v: Variant) -> Array:" % spec.stored_helper,
				"\tvar out: Array = []",
				"\tif not (v is Array): return out",
				"\tfor item in v: out.append(%s)" % _stored_expr(spec.element, "item", true),
				"\treturn out"], indent))
			if not emitted.has(spec.items_helper):
				emitted[spec.items_helper] = true
				lines.append("")
				lines.append_array(_array_items_lines(
					str(spec.items_helper), indent))
			lines.append_array(_emit_spec_helpers(spec.element, indent, emitted))
		"struct":
			lines.append("")
			var struct_lines := [
				"static func %s(v: Variant, fallback: %s) -> %s:" % [
					spec.parse_helper, spec.inner_name, spec.inner_name],
				"\tif v is Dictionary: return %s.from_dictionary(v)" % spec.inner_name,
				"\tif v is %s: return v._datum_copy()" % spec.inner_name,
				"\tif v is String or v is StringName:"]
			if _spec_has_int(spec):
				struct_lines.append("\t\tif not DatumTable._big_json_ints(str(v)).is_empty(): return fallback._datum_copy()")
			struct_lines.append_array([
				"\t\tif DatumTable._duplicate_key_error(str(v), \"struct\") != \"\": return fallback._datum_copy()",
				"\t\tvar json := JSON.new()",
				"\t\tvar guarded := DatumTable._guard_json_exponents(str(v).strip_edges())",
				"\t\tif (guarded[1] as Array).is_empty() and json.parse(str(guarded[0])) == OK and json.data is Dictionary:",
				"\t\t\treturn %s.from_dictionary(json.data)" % spec.inner_name,
				"\treturn fallback._datum_copy()"])
			lines.append_array(_ind(struct_lines, indent))
		"enum":
			lines.append("")
			lines.append_array(_enum_helper_lines(str(spec.parse_helper),
				str(spec.enum_name), str(spec.values_const), indent))
		"curve", "gradient":
			if not emitted.has(spec.parse_helper):
				emitted[spec.parse_helper] = true
				lines.append("")
				lines.append_array(_curve_lines(str(spec.parse_helper), indent)
					if str(spec.kind) == "curve"
					else _gradient_lines(str(spec.parse_helper), indent))
		_:
			if not emitted.has(spec.parse_helper):
				emitted[spec.parse_helper] = true
				lines.append("")
				lines.append_array(_ind(_helper_lines(
					str(spec.kind), str(spec.parse_helper)), indent))
	return lines

## API helpers for one field/column spec (see _plan_field_api).
static func _emit_field_api(spec: Dictionary, field: String,
		indent: String) -> Array:
	var lines: Array = []
	var kind := str(spec.kind)
	var elem: Dictionary = spec.element if kind == "array" else {}
	var elem_kind := str(elem.kind) if kind == "array" else ""
	if spec.has("name_helper"):
		lines.append("")
		if kind == "enum":
			lines.append_array(_ind([
				"## Stored option string for the %s field." % field,
				"func %s() -> String:" % spec.name_helper,
				"\tvar i := int(self.%s)" % field,
				"\treturn %s[i] if i >= 0 and i < %s.size() else \"\"" % [spec.values_const, spec.values_const]], indent))
		elif elem_kind == "enum":
			lines.append_array(_ind([
				"## Stored option strings for the %s field." % field,
				"func %s() -> Array[String]:" % spec.name_helper,
				"\tvar out: Array[String] = []",
				"\tfor v in self.%s:" % field,
				"\t\tvar i := int(v)",
				"\t\tout.append(%s[i] if i >= 0 and i < %s.size() else \"\")" % [elem.values_const, elem.values_const],
				"\treturn out"], indent))
		else:
			lines.append_array(_ind([
				"## Stored option strings for the %s field (nested arrays)." % field,
				"func %s() -> Array[Array]:" % spec.name_helper,
				"\treturn %s(self.%s)" % [spec.stored_helper, field]], indent))
	if spec.has("sample_helper"):
		lines.append("")
		if kind == "curve":
			lines.append_array(_ind([
				"## Sample the %s curve at x (its easing bends the fraction," % field,
				"## flat past the ends; NAN when hand-set invalid).",
				"func %s(x: float) -> float:" % spec.sample_helper,
				"\treturn %s(self.%s, x)" % [spec.sample_core, field]], indent))
		elif kind == "gradient":
			lines.append_array(_ind([
				"## Sample the %s gradient at t (transparent black when" % field,
				"## the field was hand-set to an invalid gradient).",
				"func %s(t: float) -> Color:" % spec.sample_helper,
				"\treturn %s(self.%s, t)" % [spec.sample_core, field]], indent))
		elif elem_kind == "curve":
			lines.append_array(_ind([
				"## Sample the curve at %s[index] at x (NAN out of range" % field,
				"## or invalid).",
				"func %s(index: int, x: float) -> float:" % spec.sample_helper,
				"\treturn %s(self.%s[index], x) if index >= 0 and index < self.%s.size() else NAN" % [spec.sample_core, field, field]], indent))
		else:
			lines.append_array(_ind([
				"## Sample the gradient at %s[index] at t (transparent" % field,
				"## black out of range or invalid).",
				"func %s(index: int, t: float) -> Color:" % spec.sample_helper,
				"\treturn %s(self.%s[index], t) if index >= 0 and index < self.%s.size() else Color(0, 0, 0, 0)" % [spec.sample_core, field, field]], indent))
	if spec.has("roll_helper"):
		lines.append("")
		if kind == "random_range":
			lines.append_array(_ind([
				"## Uniform float in %s's [min, max] (NAN if the" % field,
				"## field was hand-set to an invalid range). Pass a seeded",
				"## RandomNumberGenerator for reproducibility.",
				"func %s(rng: RandomNumberGenerator = null) -> float:" % spec.roll_helper,
				"\treturn DatumTable.roll_random_range(self.%s, rng)" % field], indent))
		else:
			lines.append_array(_ind([
				"## Uniform float in %s[index]'s [min, max] (NAN out of" % field,
				"## range or invalid).",
				"func %s(index: int, rng: RandomNumberGenerator = null) -> float:" % spec.roll_helper,
				"\treturn DatumTable.roll_random_range(self.%s[index], rng) if index >= 0 and index < self.%s.size() else NAN" % [field, field]], indent))
	if spec.has("load_helper"):
		var ptype := _spec_leaf_kind(spec) if kind == "array" else kind
		var ret := "Texture2D" if ptype == "texture" else ("PackedScene" if ptype == "scene" else "Resource")
		lines.append("")
		if kind == "array" and elem_kind == "array":
			lines.append_array(_ind([
				"## Load the nested %s paths in %s (null entries when" % [ptype, field],
				"## empty/missing; inner arrays are Array[%s])." % ret,
				"func %s() -> Array[Array]:" % spec.load_helper,
				"\tvar out: Array[Array] = []",
				"\tfor group in self.%s:" % field,
				"\t\tvar loaded: Array[%s] = []" % ret,
				"\t\tfor p in group:",
				"\t\t\tvar path := str(p).strip_edges()",
				"\t\t\tloaded.append(load(DatumTable._normalize_resource_path(path)) as %s if path != \"\" and DatumTable._resource_exists(path) else null)" % ret,
				"\t\tout.append(loaded)",
				"\treturn out"], indent))
		elif kind == "array":
			lines.append_array(_ind([
				"## Load the %s paths in %s (null entries when empty/missing)." % [ptype, field],
				"func %s() -> Array[%s]:" % [spec.load_helper, ret],
				"\tvar out: Array[%s] = []" % ret,
				"\tfor p in self.%s:" % field,
				"\t\tvar path := p.strip_edges()",
				"\t\tout.append(load(DatumTable._normalize_resource_path(path)) as %s if path != \"\" and DatumTable._resource_exists(path) else null)" % ret,
				"\treturn out"], indent))
		else:
			lines.append_array(_ind([
				"## Load the %s path in %s (null when empty/missing)." % [ptype, field],
				"func %s() -> %s:" % [spec.load_helper, ret],
				"\tvar path := self.%s.strip_edges()" % field,
				"\treturn load(DatumTable._normalize_resource_path(path)) as %s if path != \"\" and DatumTable._resource_exists(path) else null" % ret], indent))
	if spec.has("resolve_helper"):
		var leaf := spec
		while str(leaf.kind) == "array": leaf = leaf.element
		var ref_table := str(leaf.ref_table)
		lines.append("")
		if kind == "array" and elem_kind == "array":
			lines.append_array(_ind([
				"## Referenced rows from %s ({} entries when empty/missing;" % _comment_safe(ref_table),
				"## inner arrays are Array[Dictionary]).",
				"func %s() -> Array[Array]:" % spec.resolve_helper,
				"\tvar out: Array[Array] = []",
				"\tfor group in self.%s:" % field,
				"\t\tvar resolved: Array[Dictionary] = []",
				"\t\tfor ref_id in group:",
				"\t\t\tvar clean_id := str(ref_id).strip_edges()",
				"\t\t\tresolved.append(Datum.row(%s, clean_id) if clean_id != \"\" else {})" % _gd_string(ref_table),
				"\t\tout.append(resolved)",
				"\treturn out"], indent))
		elif kind == "array":
			lines.append_array(_ind([
				"## Referenced rows from %s ({} entries when empty/missing)." % _comment_safe(ref_table),
				"func %s() -> Array[Dictionary]:" % spec.resolve_helper,
				"\tvar out: Array[Dictionary] = []",
				"\tfor ref_id in self.%s:" % field,
				"\t\tvar clean_id := ref_id.strip_edges()",
				"\t\tout.append(Datum.row(%s, clean_id) if clean_id != \"\" else {})" % _gd_string(ref_table),
				"\treturn out"], indent))
		else:
			lines.append_array(_ind([
				"## Referenced row from %s ({} when empty/missing)." % _comment_safe(ref_table),
				"func %s() -> Dictionary:" % spec.resolve_helper,
				"\tvar clean_id := self.%s.strip_edges()" % field,
				"\treturn Datum.row(%s, clean_id) if clean_id != \"\" else {}" % _gd_string(ref_table)], indent))
	return lines

## One typed inner class per struct spec. effective is the
## default Dictionary this class's new() must produce (column
## default merged over field defaults).
static func _emit_inner_class(spec: Dictionary, effective: Dictionary,
		indent: String) -> Array:
	var inner := str(spec.inner_name)
	var lines: Array = [indent + "class " + inner + ":",
		indent + "\textends RefCounted",
		indent + "\t## Struct value (%s). %s.new() is the column default;" % [
			_comment_safe(_spec_text(spec)), inner],
		indent + "\t## from_dictionary()/to_dictionary() use the stored form."]
	var enums: Array = []
	for fs in spec.fields:
		_collect_scope_enums(fs, enums)
	for es in enums:
		lines.append("")
		lines.append_array(_ind(_wrapped(es.members,
			"enum %s { " % es.enum_name, " }"), indent + "\t"))
		lines.append_array(_ind(_wrapped(
			(es.options as Array).map(func(o): return _gd_string(str(o))),
			"const %s := [" % es.values_const, "]"), indent + "\t"))
	var pairs: Array = []
	for fs in spec.fields:
		_collect_struct_pairs(fs, effective.get(fs.name, fs.default), pairs)
	for pair in pairs:
		lines.append("")
		lines.append_array(_emit_inner_class(pair[0], pair[1], indent + "\t"))
	lines.append("")
	for fs in spec.fields:
		var note := ""
		if fs.has("sample_helper"):
			note = "  # %s; use %s()" % [_spec_text(fs), fs.sample_helper]
		elif fs.has("load_helper"):
			note = "  # %s path; use %s()" % [_spec_text(fs), fs.load_helper]
		elif str(fs.kind) == "array" and str(fs.element.kind) == "array":
			note = "  # %s; inner arrays are typed Array[%s]" % [
				_spec_text(fs), _spec_gd_type(fs.element.element) \
					if str(fs.element.element.kind) != "array" else "Array"]
		lines.append("%s\tvar %s: %s = %s%s" % [indent, fs.field,
			_spec_gd_type(fs),
			_field_decl_expr(fs, effective.get(fs.name, fs.default)), note])
	lines.append("")
	lines.append(indent + "\t## Build from the stored Dictionary form; missing or")
	lines.append(indent + "\t## unconvertible fields fall back to their defaults.")
	lines.append(indent + "\tstatic func from_dictionary(d: Dictionary) -> " + inner + ":")
	lines.append(indent + "\t\tvar out = " + inner + ".new()")
	for fs in spec.fields:
		var eff: Variant = effective.get(fs.name, fs.default)
		lines.append("%s\t\tout.%s = %s(d.get(%s, %s), %s)" % [indent,
			fs.field, fs.parse_helper, _gd_string(str(fs.name)),
			_spec_stored_literal(fs, eff), _spec_value_expr(fs, eff)])
	lines.append(indent + "\t\treturn out")
	lines.append("")
	lines.append(indent + "\t## Back to the stored Dictionary form.")
	lines.append(indent + "\tfunc to_dictionary() -> Dictionary:")
	var dpairs: Array = []
	for fs in spec.fields:
		var expr := "self.%s()" % fs.name_helper if fs.has("name_helper") \
			else _stored_expr(fs, "self." + str(fs.field))
		dpairs.append("%s: %s" % [_gd_string(str(fs.name)), expr])
	var one_line := indent + "\t\treturn {" + ", ".join(dpairs) + "}"
	if one_line.length() <= 110:
		lines.append(one_line)
	else:
		lines.append(indent + "\t\treturn {")
		for pair in dpairs:
			lines.append(indent + "\t\t\t" + str(pair) + ",")
		lines.append(indent + "\t\t}")
	lines.append("")
	lines.append(indent + "\tfunc _datum_copy() -> " + inner + ":")
	lines.append(indent + "\t\tvar out = " + inner + ".new()")
	for fs in spec.fields:
		var copy_expr: String
		match str(fs.kind):
			"array":
				copy_expr = "%s(self.%s, [])" % [fs.parse_helper, fs.field]
			"struct":
				# A null hand-set sub-struct crashed _datum_copy()
				# (reached via the parse helper on an instance);
				# copy as a fresh default, like from_dictionary({}).
				copy_expr = "(self.%s._datum_copy() if self.%s != null else %s.new())" \
					% [fs.field, fs.field, fs.inner_name]
			"curve", "gradient", "random_range":
				copy_expr = "self.%s.duplicate(true)" % fs.field
			_:
				copy_expr = "self.%s" % fs.field
		lines.append("%s\t\tout.%s = %s" % [indent, fs.field, copy_expr])
	lines.append(indent + "\t\treturn out")
	lines.append("")
	lines.append(indent + "\tfunc _to_string() -> String:")
	lines.append(indent + "\t\treturn \"%s(%%s)\" %% str(to_dictionary())" % inner)
	for fs in spec.fields:
		lines.append_array(_emit_field_api(fs, str(fs.field), indent + "\t"))
	var emitted := {}
	for fs in spec.fields:
		lines.append_array(_emit_spec_helpers(fs, indent + "\t", emitted))
	return lines

## Header notes for a new-kind column: renamed inner class /
## helpers and sanitized struct field names, like the existing
## renamed field/enum/helper notes.
static func _spec_notes(f: Dictionary) -> Array:
	var notes: Array = []
	var spec: Dictionary = f.spec
	if str(f.get("superset_note", "")) != "":
		notes.append("# Note: column '%s' is beyond DatumTable core storage (%s);"
			% [f.name, _comment_safe(str(f.superset_note))])
		notes.append("# from_row()/to_dictionary() work, table validate() flags it.")
	var pairs: Array = []
	_collect_struct_pairs(spec, spec.default, pairs)
	for pair in pairs:
		if str(pair[0].inner_name) != str(pair[0].want_inner_name):
			notes.append("# Note: column '%s' struct class is '%s' (name collision)."
				% [f.name, pair[0].inner_name])
	# Renamed public helpers at every scope (the column, struct
	# fields, nested structs): sample_power() becoming
	# sample_power_2() inside a struct class was the one rename
	# with no note, so the documented helper simply was not
	# there under its name.
	var helper_notes: Array = []
	_collect_helper_notes(spec, str(f.field),
		"column '%s'" % _comment_safe(str(f.name)), helper_notes)
	notes.append_array(helper_notes.slice(0, 8))
	if helper_notes.size() > 8:
		notes.append("# Note: …and %d more renamed helpers." % (helper_notes.size() - 8))
	var renamed: Array = []
	_collect_renamed_fields(spec, renamed)
	for r in renamed.slice(0, 8):
		notes.append("# Note: struct field '%s' is field '%s' (sanitized/reserved name); the Dictionary key stays '%s'."
			% [_comment_safe(str(r[0])), r[1],
				_comment_safe(str(r[0]))])
	if renamed.size() > 8:
		notes.append("# Note: …and %d more renamed struct fields." % (renamed.size() - 8))
	return notes

## Renamed-helper notes for one spec node and, recursively, its
## struct fields (each inner class is its own scope, planned by
## _plan_field_api against that scope's fields).
static func _collect_helper_notes(spec: Dictionary, field: String,
		label: String, out: Array) -> void:
	for key_want in [["sample_helper", "sample_"], ["roll_helper", "roll_"],
			["load_helper", "load_"], ["resolve_helper", "resolve_"]]:
		if spec.has(key_want[0]) and str(spec[key_want[0]]) != key_want[1] + field:
			out.append("# Note: %s %s helper is %s() (name collision)."
				% [label, key_want[1].trim_suffix("_"), spec[key_want[0]]])
	if spec.has("name_helper") and str(spec.name_helper) not in [field + "_name", field + "_names"]:
		out.append("# Note: %s name helper is %s() (name collision)."
			% [label, spec.name_helper])
	if spec.has("values_const"):
		var want_values := str(spec.get("hint", field)).to_snake_case().to_upper() + "_VALUES"
		if str(spec.values_const) != want_values:
			out.append("# Note: %s values const is '%s' (name collision)."
				% [label, spec.values_const])
	if str(spec.kind) == "struct":
		for fs in spec.fields:
			_collect_helper_notes(fs, str(fs.field),
				"%s struct field '%s'" % [label, _comment_safe(str(fs.name))], out)
	elif str(spec.kind) == "array":
		var elem: Dictionary = spec.element
		if str(elem.kind) == "struct":
			for fs in elem.fields:
				_collect_helper_notes(fs, str(fs.field),
					"%s struct field '%s'" % [label, _comment_safe(str(fs.name))], out)
		elif str(elem.kind) == "array" and str(elem.element.kind) == "struct":
			for fs in elem.element.fields:
				_collect_helper_notes(fs, str(fs.field),
					"%s struct field '%s'" % [label, _comment_safe(str(fs.name))], out)

static func _collect_renamed_fields(spec: Dictionary, out: Array) -> void:
	if str(spec.kind) == "struct":
		for fs in spec.fields:
			if str(fs.field) != str(fs.name):
				out.append([str(fs.name), str(fs.field)])
			_collect_renamed_fields(fs, out)
	elif str(spec.kind) == "array":
		_collect_renamed_fields(spec.element, out)

static func _emit(table: DatumTable, cls: String, fields: Array,
		table_const: String, cols_const: String, id_plan: Dictionary) -> String:
	# Typed self returns, except when cls is a @GlobalScope enum
	# name: `-> Key` inside class_name Key names the native enum
	# (int), so returning a row/null does not parse. Those keep
	# the old untyped signatures, noted in the header.
	var typed := not GLOBAL_ENUMS.has(cls)
	var ret_self := " -> " + cls if typed else ""
	var ret_arr_self := " -> Array[%s]" % cls if typed else " -> Array"
	var out_decl := "\tvar out: Array[%s] = []" % cls if typed else "\tvar out := []"
	var lines: Array = []
	lines.append(MARKER + " - do not edit; regenerate from the Datum editor (Generate Row Class).")
	# Machine-readable owner line: generate_to_file refuses to overwrite a
	# class generated for a different table (two tables can derive the
	# same class name + default path, e.g. non-ASCII table names).
	lines.append(TABLE_MARKER + _gd_string(str(table.table_name)))
	lines.append(SOURCE_MARKER + _gd_string(table.resource_path))
	var colspecs: Array = []
	for f in fields:
		if f.get("is_new", false):
			colspecs.append("%s:%s" % [f.name, _spec_text(f.spec)])
		else:
			colspecs.append("%s:array<%s>" % [f.name, f.element_type] if f.type == "array" else "%s:%s" % [f.name, f.type])
	# Cap the header comment: a 200-column table otherwise opens
	# with a multi-kilobyte comment line (COLUMN_NAMES below still
	# lists every column, wrapped).
	var cols_text := "(none)"
	if not colspecs.is_empty():
		cols_text = ""
		var shown := 0
		for spec in colspecs:
			if shown > 0 and cols_text.length() + 2 + str(spec).length() > 140:
				break
			cols_text = str(spec) if shown == 0 else cols_text + ", " + str(spec)
			shown += 1
		if shown < colspecs.size():
			cols_text += ", … (+%d more)" % (colspecs.size() - shown)
	lines.append("# Table: %s   Columns: %s" % [_comment_safe(str(table.table_name)),
		_comment_safe(cols_text)])
	if table_const != "TABLE_NAME":
		lines.append("# Note: TABLE_NAME const is '%s' (name collision)." % table_const)
	if cols_const != "COLUMN_NAMES":
		lines.append("# Note: COLUMN_NAMES const is '%s' (name collision)." % cols_const)
	for f in fields:
		if f.field != f.name:
			lines.append("# Note: column '%s' is field '%s' (reserved/colliding name)." % [f.name, f.field])
		# Renamed helpers/enums are just as surprising as renamed
		# fields (rarity_name() becoming rarity_name_2()); say so.
		if _is_enum(f):
			var want_enum := _pascal(str(f.name))
			if want_enum.is_empty() or want_enum[0].is_valid_int(): want_enum = "Value" + want_enum
			if str(f.enum_name) != want_enum:
				lines.append("# Note: column '%s' enum is '%s' (name collision)." % [f.name, f.enum_name])
			var want_name := str(f.field) + ("_names" if f.type == "array" else "_name")
			if str(f.name_helper) != want_name:
				lines.append("# Note: column '%s' name helper is %s() (name collision)." % [f.name, f.name_helper])
			var want_values := str(f.field).to_snake_case().to_upper() + "_VALUES"
			if str(f.values_const) != want_values:
				lines.append("# Note: column '%s' values const is '%s' (name collision)." % [f.name, f.values_const])
		if f.has("load_helper") and str(f.load_helper) != "load_" + str(f.field):
			lines.append("# Note: column '%s' load helper is %s() (name collision)." % [f.name, f.load_helper])
		if f.has("resolve_helper") and str(f.resolve_helper) != "resolve_" + str(f.field):
			lines.append("# Note: column '%s' resolve helper is %s() (name collision)." % [f.name, f.resolve_helper])
		if f.has("roll_helper") and str(f.roll_helper) != "roll_" + str(f.field):
			lines.append("# Note: column '%s' roll helper is %s() (name collision)." % [f.name, f.roll_helper])
		if f.get("is_new", false):
			lines.append_array(_spec_notes(f))
	if fields.any(func(f): return f.get("is_new", false)):
		lines.append("# Note: nested/struct/curve/gradient columns — regenerate this")
		lines.append("# file after changing struct fields, nested element types, or")
		lines.append("# curve/gradient shape; an old file keeps the old shape.")
	if not typed:
		lines.append("# Note: class name '%s' is a Godot global enum, so row helpers return untyped." % cls)
	if not id_plan.is_empty():
		if str(id_plan.enum_name) != "Id":
			lines.append("# Note: row-id enum is '%s' (name collision)." % id_plan.enum_name)
		if str(id_plan.get("id_type", "")) == "int":
			lines.append("# Note: a global class or autoload named Id exists, so id helpers take int (Id values still pass).")
		if str(id_plan.values_const) != "ID_VALUES":
			lines.append("# Note: ID_VALUES const is '%s' (name collision)." % id_plan.values_const)
		for pair in [["value_helper", "id_value"], ["from_value_helper", "id_from_value"],
				["from_id_helper", "from_id"]]:
			if str(id_plan[pair[0]]) != pair[1]:
				lines.append("# Note: %s() is %s() (name collision)." % [pair[1], id_plan[pair[0]]])
	lines.append("class_name " + cls)
	lines.append("extends RefCounted")
	lines.append("## Typed row of the '%s' Datum table." % _comment_safe(str(table.table_name)))
	lines.append("##   var row: %s = %s.from_table(table, \"<row_id>\")" % [cls, cls])
	lines.append("##   var all := %s.all_from_table(table)" % cls)
	lines.append("")
	lines.append("const %s := %s" % [table_const, _gd_string(str(table.table_name))])
	lines.append_array(_wrapped(
		fields.map(func(f): return _gd_string(str(f.name))),
		"const %s := [" % cols_const, "]"))
	if id_plan.is_empty():
		lines.append("")
		lines.append("# No Id enum: the table has no rows, or duplicate/empty row ids.")
	else:
		lines.append("")
		lines.append("## Row ids, in table order. Regenerate after adding/renaming rows.")
		lines.append_array(_wrapped(id_plan.members,
			"enum %s { " % id_plan.enum_name, " }"))
		lines.append_array(_wrapped(
			(id_plan.values as Array).map(func(v): return _gd_string(str(v))),
			"const %s := [" % id_plan.values_const, "]"))
	for f in fields:
		if not _is_enum(f): continue
		lines.append("")
		lines.append_array(_wrapped(f.members, "enum %s { " % f.enum_name, " }"))
		lines.append_array(_wrapped(
			(f.options as Array).map(func(o): return _gd_string(str(o))),
			"const %s := [" % f.values_const, "]"))
	# Nested-array enums and struct inner classes live at row
	# scope, before the fields that use them as types.
	for f in fields:
		if not f.get("is_new", false): continue
		var scope_enums: Array = []
		_collect_scope_enums(f.spec, scope_enums)
		for es in scope_enums:
			lines.append("")
			lines.append_array(_wrapped(es.members,
				"enum %s { " % es.enum_name, " }"))
			lines.append_array(_wrapped(
				(es.options as Array).map(func(o): return _gd_string(str(o))),
				"const %s := [" % es.values_const, "]"))
		var struct_pairs: Array = []
		_collect_struct_pairs(f.spec, f.spec.default, struct_pairs)
		for pair in struct_pairs:
			lines.append("")
			lines.append_array(_emit_inner_class(pair[0], pair[1], ""))
	lines.append("")
	lines.append("var id: String = \"\"")
	for f in fields:
		var note := ""
		var decl_expr := _literal(f)
		if f.get("is_new", false):
			decl_expr = _field_decl_expr(f.spec, f.default)
			var spec: Dictionary = f.spec
			if spec.has("sample_helper"):
				note = "  # %s; use %s()" % [_spec_text(spec), spec.sample_helper]
			elif str(spec.kind) == "array" and str(spec.element.kind) == "array":
				note = "  # %s; inner arrays are typed Array[%s]" % [
					_spec_text(spec),
					_spec_gd_type(spec.element.element) \
						if str(spec.element.element.kind) != "array" else "Array"]
			elif str(spec.kind) == "struct":
				note = "  # struct; %s.new() is the column default" % spec.inner_name
			else:
				note = "  # %s" % _spec_text(spec)
		elif f.has("load_helper"):
			var ptype: String = f.element_type if f.type == "array" else f.type
			note = "  # %s path%s; use %s()" % [ptype, "s" if f.type == "array" else "", f.load_helper]
		elif f.has("roll_helper"):
			note = "  # random range {min, max}; use %s(rng)" % f.roll_helper
		# Display alias (e.g. Arabic) rides as a field comment:
		# the field name stays the code identifier.
		var alias := table.column_display_alias(str(f.name)) \
			if table.has_method("column_display_alias") else ""
		if alias != "":
			note += ("; " if note != "" else "  # ") \
				+ "display name: " + _comment_safe(alias)
		lines.append("var %s: %s = %s%s" % [f.field, _gd_type(f), decl_expr, note])
	lines.append("")
	lines.append("## Build from a row Dictionary (DatumTable.get_row / Datum.row).")
	lines.append("## Missing or unconvertible values fall back to the column default;")
	lines.append("## unknown enum strings fall back to the enum default.")
	# A raw stored row ({"id": …, "values": {…}}, e.g. table.rows[0] passed
	# by mistake) would otherwise read as all-defaults silently; merge its
	# values under the flat keys (flat wins). Skipped when a column is
	# itself named "values" — then the key is that column.
	var has_values_col := fields.any(func(f): return str(f.name) == "values")
	lines.append("## A raw stored row ({\"id\": …, \"values\": {…}}) is also accepted;")
	lines.append("## flat keys win over the nested values.")
	lines.append("static func from_row(row: Dictionary)%s:" % ret_self)
	lines.append("\tvar r = new()")
	lines.append("\tvar src := row")
	# A column named "values" would otherwise disable the raw unwrap
	# entirely, so a stored row would read as all defaults even when that
	# column is an int. Unwrap only the exact stored shape {id, values}
	# then; a flat row with other columns keeps its values cell.
	if has_values_col:
		lines.append("\tif row.get(\"values\") is Dictionary and row.size() <= 2 and row.has(\"id\"):")
	else:
		lines.append("\tif row.get(\"values\") is Dictionary:")
	lines.append("\t\tsrc = (row[\"values\"] as Dictionary).duplicate()")
	lines.append("\t\tfor key in row:")
	lines.append("\t\t\tif key != \"values\": src[key] = row[key]")
	lines.append("\tvar raw_id: Variant = src.get(\"id\", \"\")")
	# Integral float ids read as their int text, like find_rows /
	# from_json (a JSON round-trip turns id 5 into 5.0).
	lines.append("\tif raw_id is float and is_finite(raw_id) and raw_id == floor(raw_id) \\")
	lines.append("\t\t\tand absf(raw_id) < 9007199254740992.0:")
	lines.append("\t\tr.id = str(int(raw_id))")
	lines.append("\telif raw_id is String or raw_id is StringName or raw_id is int:")
	lines.append("\t\tr.id = str(raw_id)")
	for f in fields:
		lines.append("\tr.%s = %s(src.get(%s, %s), %s)" % [f.field, f.parse_helper,
			_gd_string(str(f.name)), _stored_literal(f), _literal(f)])
	lines.append("\treturn r")
	lines.append("")
	lines.append("## Typed row by id, or null if the table/row does not exist.")
	lines.append("static func from_table(table: DatumTable, row_id: String)%s:" % ret_self)
	lines.append("\tif table == null or not table.has_row(row_id): return null")
	lines.append("\treturn from_row(table.get_row(row_id))")
	if not id_plan.is_empty():
		lines.append("")
		lines.append("## Typed row by Id enum value, or null if the row is gone.")
		lines.append("static func %s(table: DatumTable, v: %s)%s:" % [
			id_plan.from_id_helper, id_plan.id_type, ret_self])
		lines.append("\tvar row_id := %s(v)" % id_plan.value_helper)
		lines.append("\treturn from_table(table, row_id) if row_id != \"\" else null")
		lines.append("")
		lines.append("## Exact row id for an Id value (\"\" when out of range).")
		lines.append("static func %s(v: %s) -> String:" % [
			id_plan.value_helper, id_plan.id_type])
		lines.append("\tvar i := int(v)")
		lines.append("\treturn %s[i] if i >= 0 and i < %s.size() else \"\"" % [
			id_plan.values_const, id_plan.values_const])
		lines.append("")
		lines.append("## The Id value for an exact row id, or -1 when absent.")
		lines.append("static func %s(row_id: String) -> int:" % id_plan.from_value_helper)
		lines.append("\treturn %s.find(row_id)" % id_plan.values_const)
	lines.append("")
	lines.append("## Every row, in table order, as typed row objects.")
	lines.append("static func all_from_table(table: DatumTable)%s:" % ret_arr_self)
	lines.append(out_decl)
	lines.append("\tif table == null: return out")
	lines.append("\tfor row in table.all_rows(): out.append(from_row(row))")
	lines.append("\treturn out")
	lines.append("")
	lines.append("## Typed rows from row Dictionaries; non-Dictionary entries are skipped.")
	lines.append("static func from_rows(rows: Array)%s:" % ret_arr_self)
	lines.append(out_decl)
	lines.append("\tfor row in rows:")
	lines.append("\t\tif row is Dictionary: out.append(from_row(row))")
	lines.append("\treturn out")
	lines.append("")
	lines.append("## Rows matching every query condition ({column, op, value};")
	lines.append("## ops eq ne gt gte lt lte contains in not_in empty not_empty),")
	lines.append("## as typed rows. {ok, error, rows}: ok=false names the bad")
	lines.append("## condition (DatumTable.query_rows semantics).")
	lines.append("static func query_from_table(table: DatumTable, conditions: Array) -> Dictionary:")
	lines.append(out_decl)
	lines.append("\tif table == null: return {\"ok\": false, \"error\": \"No table\", \"rows\": out}")
	lines.append("\tvar res := table.query_rows(conditions)")
	lines.append("\tif not res.ok: return {\"ok\": false, \"error\": res.error, \"rows\": out}")
	lines.append("\tfor row in res.rows: out.append(from_row(row))")
	lines.append("\treturn {\"ok\": true, \"error\": \"\", \"rows\": out}")
	lines.append("")
	lines.append("## One row picked uniformly at random, or null on an empty/null table.")
	lines.append("static func pick_random_from_table(table: DatumTable, rng: RandomNumberGenerator = null)%s:" % ret_self)
	lines.append("\tif table == null: return null")
	lines.append("\tvar row := table.pick_random(rng)")
	lines.append("\treturn from_row(row) if not row.is_empty() else null")
	lines.append("")
	lines.append("## Back to the stored Dictionary form (enum fields as option strings).")
	lines.append("func to_dictionary() -> Dictionary:")
	# self.<field> in every instance helper: a column named like a
	# helper local ("out" above all) otherwise shadows the field —
	# array load/resolve helpers did not parse, enum names read [].
	var pairs := ["\"id\": self.id"]
	for f in fields:
		if f.get("is_new", false):
			var expr := "self.%s()" % f.spec.name_helper if f.spec.has("name_helper") \
				else _stored_expr(f.spec, "self." + str(f.field))
			pairs.append("%s: %s" % [_gd_string(str(f.name)), expr])
		elif _is_enum(f): pairs.append("%s: self.%s()" % [_gd_string(str(f.name)), f.name_helper])
		elif f.type == "array" or f.type == "random_range": pairs.append("%s: self.%s.duplicate()" % [_gd_string(str(f.name)), f.field])
		else: pairs.append("%s: self.%s" % [_gd_string(str(f.name)), f.field])
	var one_line := "\treturn {" + ", ".join(pairs) + "}"
	if one_line.length() <= 110:
		lines.append(one_line)
	else:
		# Many-column tables: one pair per line instead of a
		# multi-kilobyte return line.
		lines.append("\treturn {")
		for pair in pairs:
			lines.append("\t\t" + str(pair) + ",")
		lines.append("\t}")
	# get_row_as_dictionary(numeric_only) parity (MIT competitor):
	# stat-block/save code wants just the numbers. Scalar int/float
	# columns only — id, text, enum (stored string), bool and
	# arrays are not numeric values.
	lines.append("")
	lines.append("## Only the int/float columns, as a Dictionary (stat blocks,")
	lines.append("## save files); id, text, enum, bool and array columns excluded.")
	lines.append("func to_numeric_dictionary() -> Dictionary:")
	var npairs: Array = []
	for f in fields:
		if f.type == "int" or f.type == "float":
			npairs.append("%s: self.%s" % [_gd_string(str(f.name)), f.field])
	var n_one_line := "\treturn {" + ", ".join(npairs) + "}"
	if n_one_line.length() <= 110:
		lines.append(n_one_line)
	else:
		lines.append("\treturn {")
		for pair in npairs:
			lines.append("\t\t" + str(pair) + ",")
		lines.append("\t}")
	lines.append("")
	lines.append("func _to_string() -> String:")
	lines.append("\treturn \"%s(%%s)\" %% (self.id if self.id != \"\" else \"(no id)\")" % cls)
	for f in fields:
		if not _is_enum(f): continue
		lines.append("")
		if f.type == "array":
			lines.append("## Stored option strings for the %s field." % f.field)
			lines.append("func %s() -> Array[String]:" % f.name_helper)
			lines.append("\tvar out: Array[String] = []")
			lines.append("\tfor v in self.%s:" % f.field)
			lines.append("\t\tvar i := int(v)")
			lines.append("\t\tout.append(%s[i] if i >= 0 and i < %s.size() else \"\")" % [f.values_const, f.values_const])
			lines.append("\treturn out")
		else:
			lines.append("## Stored option string for the %s field." % f.field)
			lines.append("func %s() -> String:" % f.name_helper)
			lines.append("\tvar i := int(self.%s)" % f.field)
			lines.append("\treturn %s[i] if i >= 0 and i < %s.size() else \"\"" % [f.values_const, f.values_const])
	for f in fields:
		if not f.has("load_helper"): continue
		var ptype: String = f.element_type if f.type == "array" else f.type
		var ret := "Texture2D" if ptype == "texture" else ("PackedScene" if ptype == "scene" else "Resource")
		lines.append("")
		if f.type == "array":
			lines.append("## Load the %s paths in %s (null entries when empty/missing)." % [ptype, f.field])
			lines.append("func %s() -> Array[%s]:" % [f.load_helper, ret])
			lines.append("\tvar out: Array[%s] = []" % ret)
			lines.append("\tfor p in self.%s:" % f.field)
			lines.append("\t\tvar path := p.strip_edges()")
			lines.append("\t\tout.append(load(DatumTable._normalize_resource_path(path)) as %s if path != \"\" and DatumTable._resource_exists(path) else null)" % ret)
			lines.append("\treturn out")
		else:
			lines.append("## Load the %s path in %s (null when empty/missing)." % [ptype, f.field])
			lines.append("func %s() -> %s:" % [f.load_helper, ret])
			# Strip like DatumTable.resource_value: a hand-set field may
			# carry the spaces validation would have stripped.
			lines.append("\tvar path := self.%s.strip_edges()" % f.field)
			lines.append("\treturn load(DatumTable._normalize_resource_path(path)) as %s if path != \"\" and DatumTable._resource_exists(path) else null" % ret)
	for f in fields:
		if not f.has("resolve_helper"): continue
		lines.append("")
		if f.type == "array":
			lines.append("## Referenced rows from %s ({} entries when empty/missing)." % _comment_safe(str(f.ref_table)))
			lines.append("func %s() -> Array[Dictionary]:" % f.resolve_helper)
			lines.append("\tvar out: Array[Dictionary] = []")
			lines.append("\tfor ref_id in self.%s:" % f.field)
			lines.append("\t\tvar clean_id := ref_id.strip_edges()")
			lines.append("\t\tout.append(Datum.row(%s, clean_id) if clean_id != \"\" else {})"
				% _gd_string(str(f.ref_table)))
			lines.append("\treturn out")
		else:
			lines.append("## Referenced row from %s ({} when empty/missing)." % _comment_safe(str(f.ref_table)))
			lines.append("func %s() -> Dictionary:" % f.resolve_helper)
			lines.append("\tvar clean_id := self.%s.strip_edges()" % f.field)
			lines.append("\treturn Datum.row(%s, clean_id) if clean_id != \"\" else {}"
				% _gd_string(str(f.ref_table)))
	for f in fields:
		if not f.has("roll_helper"): continue
		lines.append("")
		lines.append("## Uniform float in %s's [min, max] (NAN if the" % f.field)
		lines.append("## field was hand-set to an invalid range). Pass a seeded")
		lines.append("## RandomNumberGenerator for reproducibility.")
		lines.append("func %s(rng: RandomNumberGenerator = null) -> float:" % f.roll_helper)
		lines.append("\treturn DatumTable.roll_random_range(self.%s, rng)" % f.field)
	for f in fields:
		if f.get("is_new", false):
			lines.append_array(_emit_field_api(f.spec, str(f.field), ""))
	# Private coercion helpers, only the ones this schema needs.
	var emitted := {}
	for f in fields:
		if f.get("is_new", false):
			lines.append_array(_emit_spec_helpers(f.spec, "", emitted))
			continue
		if _is_enum(f) and not emitted.has(f.element_helper):
			emitted[f.element_helper] = true
			lines.append("")
			lines.append("static func %s(v: Variant, fallback: %s) -> %s:" % [f.element_helper, f.enum_name, f.enum_name])
			# Delegate to DatumTable.coerce like the scalar helpers:
			# the stored form is the option string, so int 1 means
			# the option "1" (or unconvertible), never options[1];
			# null/array/dict/color/vector are refused, not read as
			# option text ("<null>", "[]", …).
			lines.append("\tvar res := DatumTable.coerce(v, {\"type\": \"enum\", \"options\": %s})" % f.values_const)
			lines.append("\tif not res.ok: return fallback")
			# Index lookup, not a match with one branch per option:
			# GDScript compile time is superlinear in match branches
			# (400 options ~3s, 2000 ~99s to parse the generated
			# file, freezing every editor import), while find() on
			# the VALUES const is exact — coerce already guarantees
			# res.value is one of the options, in enum order.
			lines.append("\tvar idx := %s.find(res.value)" % f.values_const)
			lines.append("\treturn idx as %s if idx >= 0 else fallback" % f.enum_name)
		if f.type == "array":
			lines.append("")
			lines.append_array(_array_helper_lines(f))
		elif f.type != "enum" and not emitted.has(f.parse_helper):
			emitted[f.parse_helper] = true
			lines.append("")
			lines.append_array(_helper_lines(str(f.type), str(f.parse_helper)))
		if f.type == "array" and not _is_enum(f) and not emitted.has(f.element_helper):
			emitted[f.element_helper] = true
			lines.append("")
			lines.append_array(_helper_lines(str(f.element_type), str(f.element_helper)))
	return "\n".join(lines) + "\n"

static func _array_helper_lines(f: Dictionary) -> Array:
	var gd := _gd_type(f)
	var elem_default := _value_literal(str(f.element_type),
		DatumTable.default_for(str(f.element_type), f.options), f)
	# Enum options come from the VALUES const, not an inline copy:
	# a 2000-option array-of-enum otherwise repeats every option
	# on one multi-kilobyte helper line.
	var opts := str(f.values_const) if _is_enum(f) else "[]"
	# The fallback JSON re-read below must not resurrect what
	# coerce refused for exactness: an unquoted int past 2^53
	# parses as a rounded double ("[9007199254740993]" became
	# 9007199254740992), where coerce refuses the whole value
	# and asks for it quoted. Float elements are exempt in
	# coerce (doubles by intent), so they are exempt here too.
	var big_guard := "" if str(f.element_type) == "float" else \
		"\t\t\t\tif not DatumTable._big_json_ints(s).is_empty(): return fallback.duplicate()"
	return ["static func %s(v: Variant, fallback: %s) -> %s:" % [f.parse_helper, gd, gd],
		"\tif v == null: return fallback.duplicate()",
		"\tvar items: Array",
		"\tif v is Array: items = v",
		"\telif v is PackedStringArray or v is PackedInt32Array or v is PackedInt64Array or v is PackedFloat32Array or v is PackedFloat64Array or v is PackedByteArray or v is PackedColorArray or v is PackedVector2Array or v is PackedVector3Array or v is PackedVector4Array: items = Array(v)",
		"\telif v is String or v is StringName:",
		"\t\tvar res := DatumTable.coerce(v, {\"name\": %s, \"type\": \"array\", \"element_type\": %s, \"options\": %s})"
			% [_gd_string(str(f.name)), _gd_string(str(f.element_type)), opts],
		"\t\tif res.ok: items = res.value",
		# Coerce refuses the whole array for one bad element, but the Array
		# form above keeps good elements and defaults bad ones; the string
		# form ("1;x", "[1,\"x\"]") would otherwise lose the whole value to
		# the column default instead. Re-read the raw items and let the
		# element helper decide, exactly like the Array form. Unparseable
		# text still falls back whole.
		"\t\telse:",
		"\t\t\tvar s := str(v).strip_edges()",
		"\t\t\tif s.begins_with(\"[\"):",
		"\t\t\t\tif (s.contains(\"{\") or s.contains(\"\\\\u\")) and DatumTable._duplicate_key_error(s, \"array\") != \"\": return fallback.duplicate()",
		big_guard,
		"\t\t\t\tvar json := JSON.new()",
		"\t\t\t\tvar guarded := DatumTable._guard_json_exponents(s)",
		"\t\t\t\tif not (guarded[1] as Array).is_empty(): return fallback.duplicate()",
		"\t\t\t\tif json.parse(str(guarded[0])) != OK or not (json.data is Array): return fallback.duplicate()",
		"\t\t\t\titems = json.data",
		"\t\t\telse: items = Array(s.split(\";\")).map(func(x): return str(x).strip_edges())",
		"\telse: return fallback.duplicate()",
		"\tvar out: %s = []" % gd,
		"\tfor item in items: out.append(%s(item, %s))" % [f.element_helper, elem_default],
		"\treturn out"]

static func _helper_lines(type: String, fn: String) -> Array:
	match type:
		"int", "bool", "float", "color", "vector2", "vector3", "string", "stringname", "random_range", "texture", "scene", "resource", "ref":
			# Delegate to DatumTable.coerce so generated parsing can never
			# drift from the table's own semantics (named/hex colors,
			# color()/array/dict forms, hex-float text, underflow
			# refusal, packed/object refusal...). The hand-written
			# int/bool copies this replaced stringified their input,
			# so from_row({"n": NodePath("5")}) read 5 where coerce
			# refuses a NodePath outright.
			var gd := _scalar_gd_type(type)
			return ["static func %s(v: Variant, fallback: %s) -> %s:" % [fn, gd, gd],
				"\tif v == null: return fallback",
				"\tvar res := DatumTable.coerce(v, {\"type\": %s})" % _gd_string(type),
				"\treturn res.value if res.ok else fallback"]
		_:
			return []  # unknown type; generate_source refuses these first
