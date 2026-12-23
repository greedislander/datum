class_name DatumValue
extends RefCounted
## Value primitives: the bounded, exact deep copy that
## survives cyclic/corrupt values, and the exact numeric
## compare plus type-safe equality. DatumTable's same-name
## statics delegate here. Runtime-safe, no editor
## dependencies, no DatumTable references.

## Deep copy that never hits duplicate(true)'s engine ERROR on a
## cyclic/deep corrupt value (get_row/duplicate_table on a
## hand-edited cyclic cell printed "Max recursion reached" and
## returned a silently truncated expansion). Cycles read as
## "<circular>" and nesting past 128 as "<nested>", the same
## placeholders _json_value exports; acyclic data copies exactly
## (typed arrays keep their type while their elements are
## scalars, as duplicate(true) kept it).
##
## The default (bounded) copy's budget counts SHARED-
## substructure revisits, not distinct containers:
## ancestors only stop cycles, so a shared-substructure DAG
## cell (a = [b, b], b = [c, c], ...) re-copied its shared
## nodes once per path and get_row / undo snapshots hung
## exponentially on a 25-node corrupt value — but counting
## every expanding container also truncated legit data: a
## 3,000-struct array cell (each struct holding an array)
## read back with "<truncated>" strings past ~2,000 structs
## in get_row/all_rows/query results. Distinct containers
## are proportional to the input and copy free; a container
## object met again (verified is_same within a fingerprint
## bucket) spends from the shared budget, so a DAG still
## truncates instead of hanging. Only containers that
## actually expand (hold a nested container) are tracked —
## scalar-only containers duplicate in one step. An explicit
## budget ([remaining], diff reports pass one) keeps the old
## meaning: it caps total expanding containers, so a report
## stays small however legit the cell is.
static func _deep_copy(v: Variant, ancestors: Array = [],
		depth: int = 0, budget: Array = [],
		state: Dictionary = {}) -> Variant:
	# Packed arrays pass by reference in Godot: returning one
	# as-is let callers mutate the table (and duplicate_table
	# shared cells with the original).
	if typeof(v) in [TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY,
			TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY,
			TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY,
			TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY,
			TYPE_PACKED_COLOR_ARRAY, TYPE_PACKED_VECTOR4_ARRAY]:
		return v.duplicate()
	if not (v is Array or v is Dictionary): return v
	for anc in ancestors:
		if is_same(v, anc): return "<circular>"
	if depth >= 128: return "<nested>"
	if state.is_empty():
		if budget.is_empty():
			state = {"mode": "shared", "visited": {},
				"shared_left": 4096 + 8 * (v as Array).size()
					if v is Array else 4096
					+ 8 * (v as Dictionary).size()}
		else:
			state = {"mode": "explicit"}
	var mode := str(state.mode)
	# Dictionary keys/values once, shared by the memo bucket
	# and the copy below: _visited_bucket fetched its own
	# pair, so every row/values Dictionary paid two keys()
	# plus two values() allocations per exact copy (undo
	# snapshots, duplicate_table).
	var dict_keys: Array = []
	var dict_vals: Array = []
	if v is Dictionary:
		dict_keys = (v as Dictionary).keys()
		dict_vals = (v as Dictionary).values()
	var memo_bucket := ""
	if mode == "exact":
		# Bucket by kind+size only: the fingerprint bucket
		# (first entries' key=value strings, several
		# allocations) was built for every container of a
		# big table — duplicate_table paid it ~15,000 times
		# on 5,000 rows — just to shortlist memo candidates
		# that are verified is_same anyway. The ring still
		# bounds each bucket, so a shared node met after a
		# flood of same-size containers re-copies exactly
		# as it did after a flood of same-fingerprint ones.
		memo_bucket = "d%d" % dict_keys.size() \
			if v is Dictionary else "a%d" % (v as Array).size()
		var memo_hit: Variant = _memo_lookup(state, v,
			memo_bucket)
		if memo_hit != null: return memo_hit
	var out: Variant
	if v is Array:
		var nested: Array = []
		for i in (v as Array).size():
			if v[i] is Array or v[i] is Dictionary: nested.append(i)
		if nested.is_empty():
			out = (v as Array).duplicate(false)
			if mode == "exact":
				_memo_store(state, v, out, memo_bucket)
			return out
		if not _copy_gate(state, budget, v): return "<truncated>"
		var aout: Array
		if (v as Array).is_typed():
			# A placeholder String cannot land in a typed
			# Array[Array] slot (engine ERROR, old element
			# kept); nested typed arrays copy untyped.
			aout = []
			aout.append_array(v)
		else:
			aout = (v as Array).duplicate(false)
		ancestors.append(v)
		for i in nested:
			aout[i] = _deep_copy(aout[i], ancestors, depth + 1,
				budget, state)
		ancestors.remove_at(ancestors.size() - 1)
		out = aout
	else:
		var keys: Array = dict_keys
		var vals: Array = dict_vals
		var nested_vals: Array = []
		var has_container_key := false
		for i in keys.size():
			if keys[i] is Array or keys[i] is Dictionary:
				has_container_key = true
			if vals[i] is Array or vals[i] is Dictionary:
				nested_vals.append(i)
		if nested_vals.is_empty() and not has_container_key:
			out = (v as Dictionary).duplicate(false)
			if mode == "exact":
				_memo_store(state, v, out, memo_bucket)
			return out
		if not _copy_gate(state, budget, v): return "<truncated>"
		ancestors.append(v)
		if not has_container_key \
				and not (v as Dictionary).is_typed():
			# Fast path: engine duplicate carries every
			# scalar entry; only nested values recurse.
			# Rebuilding the Dictionary entry by entry in
			# GDScript was ~10x duplicate() and sat under
			# get_row/all_rows/find/query/sorted_rows/
			# duplicate_table/undo snapshots. A typed
			# Dictionary takes the rebuild below instead:
			# duplicate kept the type, so assigning a
			# "<circular>" placeholder into a Dictionary-typed
			# slot SCRIPT ERRORed and the whole copy read back
			# null (typed arrays already copy untyped for the
			# same reason).
			var dout: Dictionary = (v as Dictionary).duplicate(false)
			for i in nested_vals:
				dout[keys[i]] = _deep_copy(vals[i], ancestors,
					depth + 1, budget, state)
			out = dout
		else:
			var dout := {}
			for i in keys.size():
				# Keys/values by index, never v[key]: hashing a
				# cyclic container key prints a recursive_hash
				# engine ERROR.
				var k = keys[i]
				var nk = _deep_copy(k, ancestors, depth + 1,
					budget, state) \
					if k is Array or k is Dictionary else k
				dout[nk] = _deep_copy(vals[i], ancestors,
					depth + 1, budget, state)
			out = dout
		ancestors.remove_at(ancestors.size() - 1)
	if mode == "exact":
		_memo_store(state, v, out, memo_bucket)
	return out

## One expanding container's budget gate. Explicit budget:
## every expanding container spends it (diff reports).
## Shared budget: only a container object met again spends
## it. Exact: never spends. False = "<truncated>".
static func _copy_gate(state: Dictionary, budget: Array,
		v: Variant) -> bool:
	match str(state.mode):
		"explicit":
			if int(budget[0]) <= 0: return false
			budget[0] = int(budget[0]) - 1
			return true
		"shared":
			if _seen_before(state.visited, v):
				if int(state.shared_left) <= 0: return false
				state.shared_left = int(state.shared_left) - 1
			return true
	return true

## True when this exact container object was already met in
## the traversal (recorded otherwise). Candidates share a
## fingerprint bucket and are verified is_same. The bucket
## is a ring of the most recent 32 recordings:
## past the old 256 cap it stopped recording and read
## every further container as seen, so distinct-but-
## identical structs spent the shared-substructure budget
## and a 10,000-identical-struct cell truncated in
## get_row / merged in distinct keys. Distinct containers
## are proportional to the input and must stay free; a
## true shared DAG's nodes are recorded when first met
## and its revisits are found in the ring (eviction needs
## 32 same-bucket recordings between revisits, and a
## re-expansion re-records its own nodes, so it stays
## linear in the distinct subgraph).
const _BUCKET_RING := 32

static func _seen_before(visited: Dictionary,
		v: Variant) -> bool:
	var bucket := _visited_bucket(v)
	var seen: Array = visited.get(bucket, [])
	for other in seen:
		if is_same(other, v): return true
	seen.append(v)
	if seen.size() > _BUCKET_RING: seen.pop_front()
	visited[bucket] = seen
	return false

## Store a proven/failed container pair in its bucket ring:
## identical-shape pairs all share one bucket, and an
## unbounded bucket list made every lookup scan every
## earlier pair — equality of 10,000 identical structs
## was quadratic and hung. Evicting the oldest
## keeps recent shared pairs (the DAG case) remembered.
static func _pair_index_store(index: Dictionary,
		bucket: String, pair: Array) -> void:
	var entries: Array = index.get(bucket, [])
	entries.append(pair)
	if entries.size() > _BUCKET_RING: entries.pop_front()
	index[bucket] = entries

## Fingerprint for visited/memo buckets: arrays by size +
## first/middle/last element, dicts by size + the first
## two entries' key/value buckets — a struct dict's scalar
## fields discriminate it from its siblings (size + first
## key alone bucketed every struct together). Only a lookup
## hint; hits are verified is_same.
static func _visited_bucket(v: Variant) -> String:
	if v is Array:
		return _pair_bucket(v)
	return _dict_bucket((v as Dictionary).keys(),
		(v as Dictionary).values())

static func _dict_bucket(keys: Array, vals: Array) -> String:
	var out := "d%d" % keys.size()
	for i in mini(2, keys.size()):
		out += "|" + _elem_bucket(keys[i], 0) \
			+ "=" + _elem_bucket(vals[i], 0)
	return out

static func _memo_lookup(state: Dictionary,
		v: Variant, bucket: String = "") -> Variant:
	var entries: Array = (state.memo as Dictionary).get(
		bucket if bucket != "" else _visited_bucket(v), [])
	for entry in entries:
		if is_same(entry[0], v): return entry[1]
	return null

static func _memo_store(state: Dictionary, v: Variant,
		copy: Variant, bucket: String = "") -> void:
	var memo: Dictionary = state.memo
	if bucket == "":
		bucket = _visited_bucket(v)
	var entries: Array = memo.get(bucket, [])
	entries.append([v, copy])
	# Ring, like _seen_before: a shared node met after a
	# flood of identical-shape distinct containers must
	# still be memoized, or its revisits re-expand.
	if entries.size() > _BUCKET_RING: entries.pop_front()
	memo[bucket] = entries

## Exact deep copy for the actions that must not lose data:
## duplicate_table, editor_meta get/set, and the editor's undo
## snapshots. The bounded copy's shared budget can still bite
## legit data whose containers repeat one shape past the
## bucket cap, and an undo snapshot truncating the live table
## is data loss. Here nothing truncates for size: cycles and
## >128-deep nesting still read as the "<circular>"/"<nested>"
## placeholders (schema nesting is at most ~5 deep, so only
## corrupt data can reach them), and shared substructure is
## copied once and shared in the copy — the old exact copy
## re-expanded a shared DAG once per path, so duplicate_table
## on a 20-level DAG cell took ~40 s; preserving the
## sharing is also the exact reading of the stored value.
static func _deep_copy_exact(v: Variant) -> Variant:
	return _deep_copy(v, [], 0, [], {"mode": "exact",
		"memo": {}})

## Exact int/float comparison (sign of a - b). float(int64) rounds
## past 2^53, so float(a) == float(b) called 9007199254740993 equal
## to 9007199254740992.0 — find_rows matched the wrong row and a
## max=2^53 bound let 2^53+1 through. NaN sorts before everything.
static func _compare_numeric(a: Variant, b: Variant) -> int:
	if a is int and b is int:
		return -1 if a < b else (1 if a > b else 0)
	if a is float and b is float:
		if is_nan(a) or is_nan(b):
			return 0 if is_nan(a) and is_nan(b) else (-1 if is_nan(a) else 1)
		return -1 if a < b else (1 if a > b else 0)
	# One int, one float: compare the float against the int without
	# converting the int. int(f) is exact for f in [-2^63, 2^63);
	# outside that range the float is past every int64.
	var f: float = a if a is float else b
	var i: int = b if a is float else a
	var flip := 1 if a is float else -1
	if is_nan(f): return -flip
	if f >= 9223372036854775808.0: return flip
	if f < -9223372036854775808.0: return -flip
	var fi := int(f)  # truncates toward zero
	if fi != i:
		# Truncation can hide the order only when fi == i (handled
		# below): f in (-1, 0) gives fi 0 > i -1 and f > -1. Correct.
		return flip * (-1 if fi < i else 1)
	if f == float(fi): return 0
	return flip * (1 if f > float(fi) else -1)

## Bucket key for dict-entry pairing / pair indexing: equal
## scalars (this module's equality: 1 == 1.0, String ==
## StringName) share a bucket, so pairing a wide dict is a
## hash lookup per entry instead of a linear scan per entry
## (a reversed 3,000-key dict took ~13 s to compare equal).
## Collisions are harmless — candidates are still verified
## with _values_equal — so long strings bucket by length +
## prefix. "" means no bucket (containers, packed arrays,
## Objects): those pair by the old linear scan, over the
## unbucketed entries only.
static func _scalar_bucket(v: Variant) -> String:
	if v == null: return "null"
	if v is bool: return "bool:1" if v else "bool:0"
	if v is int or v is float: return _number_bucket(v)
	if v is String or v is StringName:
		var text := DatumText._decomposed(str(v))
		return "s:" + text if text.length() <= 48 \
			else "str:%d:%s" % [text.length(), text.substr(0, 48)]
	if v is Vector2 or v is Vector2i or v is Vector3 \
			or v is Vector3i or v is Vector4 or v is Vector4i \
			or v is Color or v is Rect2 or v is Rect2i \
			or v is Plane or v is Quaternion or v is AABB \
			or v is Basis or v is Transform2D \
			or v is Transform3D or v is Projection:
		return "%d:%s" % [typeof(v), var_to_str(v)]
	return ""

## Bucket for an int/float: integral floats bucket with the
## equal int; NaN buckets with NaN (equal here), infinities
## by sign.
static func _number_bucket(v: Variant) -> String:
	if v is int: return "num:%d" % v
	if is_nan(v): return "num:nan"
	if is_inf(v): return "num:inf" if v > 0.0 else "num:-inf"
	if v == floor(v) and absf(v) < 9223372036854775808.0:
		return "num:%d" % int(v)
	return "num:%s" % var_to_str(v)

## Fingerprint bucket for a container pair in the proven
## index: size plus first/middle/last element buckets
## (dicts: size plus first key). Only ever a lookup hint —
## hits are verified with is_same — so it needs to be
## deterministic for the same objects, not injective; the
## old linear scan over every proven pair made an array of
## 4,000 subarrays quadratic (~7 s).
static func _pair_bucket(v: Variant, depth: int = 0) -> String:
	if v is Array:
		var size: int = (v as Array).size()
		if size == 0: return "a0"
		if size == 1:
			return "a1|" + _elem_bucket(v[0], depth)
		if size == 2:
			return "a2|" + _elem_bucket(v[0], depth) \
				+ "|" + _elem_bucket(v[1], depth)
		var parts: Array = ["a%d" % size]
		for at in [0, size / 2, size - 1]:
			parts.append(_elem_bucket(v[at], depth))
		return "|".join(parts)
	# First entry key=value, not key alone: every struct
	# dict bucketed as d2|str:2:hp, so proven pairs of
	# distinct structs shared one bucket list.
	var keys: Array = (v as Dictionary).keys()
	if keys.is_empty(): return "d0"
	var vals: Array = (v as Dictionary).values()
	return "d%d|%s=%s" % [keys.size(),
		_elem_bucket(keys[0], depth),
		_elem_bucket(vals[0], depth)]

static func _elem_bucket(v: Variant, depth: int) -> String:
	var bucket := _scalar_bucket(v)
	if bucket != "": return bucket
	if (v is Array or v is Dictionary) and depth < 3:
		return _pair_bucket(v, depth + 1)
	return "c%d:%d" % [typeof(v),
		v.size() if v is Array or v is Dictionary else 0]

## Type-safe equality: GDScript `==` script-errors on mismatched types (bool
## vs int, String vs int, Array vs String), so never compare raw stored
## values against a query value directly. Container pairs already being
## compared (or proven equal) are remembered in state: a wide cyclic pair (a
## = [a, a, ...] vs b = [b, b, ...]) would otherwise recurse once per
## element per level — 20-wide would hang sorted/diff compares outright —
## and a shared-substructure DAG would re-prove the same pair exponentially
## often. A pair met again on its own comparison path is equal (the
## coinductive reading: identical cyclic shapes match), and a container-pair
## budget bounds corrupt shapes that are merely huge (100k pairs: at 10k a
## legit 12,000-subarray cell would compare unequal). Proven-unequal pairs
## are remembered too, under the same no-assumption rule, so Dictionary
## candidate trials do not re-prove a failing pair per entry. A pair is only
## remembered as proven when its proof never used that ancestor assumption
## (state.taint counts assumption hits): a Dictionary candidate trial that
## assumed an ancestor pair and then failed on a leaf would otherwise leave
## the sub-pair "proven", and the next entry would match on the poisoned
## proof — diff_table would call unequal cyclic cells identical. The depth
## cap matches the copy/JSON bound (128): at a cap of 8, two identical
## 12-deep values would compare unequal — find_rows would miss the row and
## diff would report a change — while DatumQuery equality matches them, so the
## actions would disagree about the same data. Normalize an equality state
## in place. Internal callers use the current bucket-indexed shape; delegate
## callers may still hand over the legacy shape ({pairs: [], proven: [],
## left: N}). Converting that shape here keeps the delegate contract working
## instead of script-erroring on a cast, and fills the newer counters.
static func _equal_state(state: Dictionary) -> Dictionary:
	if state.is_empty():
		return {"pairs": [], "proven": {}, "failed": {},
			"left": 100000, "taint": 0, "capped": 0}
	if not (state.get("pairs") is Array):
		state["pairs"] = []
	for field in ["proven", "failed"]:
		var index: Variant = state.get(field)
		if index is Array:
			var converted := {}
			for pair in index:
				if pair is Array and (pair as Array).size() >= 2 \
						and (pair[0] is Array or pair[0] is Dictionary) \
						and (pair[1] is Array or pair[1] is Dictionary):
					var bucket := _pair_bucket(pair[0]) + "#" \
						+ _pair_bucket(pair[1])
					if converted.has(bucket):
						(converted[bucket] as Array).append(pair)
					else:
						converted[bucket] = [pair]
			state[field] = converted
		elif not (index is Dictionary):
			state[field] = {}
	if not (state.get("left") is int or state.get("left") is float):
		state["left"] = 100000
	for field in ["taint", "capped"]:
		if not (state.get(field) is int or state.get(field) is float):
			state[field] = 0
	return state


## Exact stored-form equality: -0.0 differs from 0.0, int 5
## from float 5.0 and from draft text "5", String from
## StringName. _values_equal is semantic (all those equal),
## which made set_cell(-0.0) over +0.0 a false-success no-op.
static func _exact_equal(a: Variant, b: Variant, depth: int = 0) -> bool:
	if typeof(a) != typeof(b): return false
	if a is float:
		return a == b and (a != 0.0 or (1.0 / a < 0.0) == (1.0 / b < 0.0))
	if a is Color:
		return _exact_equal(a.r, b.r) and _exact_equal(a.g, b.g) \
			and _exact_equal(a.b, b.b) and _exact_equal(a.a, b.a)
	if a is Vector2:
		return _exact_equal(a.x, b.x) and _exact_equal(a.y, b.y)
	if a is Vector3:
		return _exact_equal(a.x, b.x) and _exact_equal(a.y, b.y) \
			and _exact_equal(a.z, b.z)
	if depth >= 128: return false
	if a is Array:
		if a.size() != b.size(): return false
		for i in a.size():
			if not _exact_equal(a[i], b[i], depth + 1): return false
		return true
	if a is Dictionary:
		if a.size() != b.size(): return false
		var b_keys: Array = (b as Dictionary).keys()
		var b_vals: Array = (b as Dictionary).values()
		var used: Array = []
		used.resize(b_keys.size())
		for k in (a as Dictionary).keys():
			var found := false
			for j in b_keys.size():
				if not used[j] and _exact_equal(k, b_keys[j], depth + 1) \
						and _exact_equal(a[k], b_vals[j], depth + 1):
					used[j] = true
					found = true
					break
			if not found: return false
		return true
	return a == b

static func _values_equal(a: Variant, b: Variant, depth: int = 0,
		state: Dictionary = {}) -> bool:
	if a == null or b == null: return a == null and b == null
	if (a is int or a is float) and (b is int or b is float):
		return _compare_numeric(a, b) == 0
	if (a is String or a is StringName) and (b is String or b is StringName):
		# Canonically equivalent spellings are one value
		# (café-NFC == café-NFD), like _semantic_key.
		return DatumText._decomposed(str(a)) \
			== DatumText._decomposed(str(b))
	if typeof(a) != typeof(b): return false
	if a is Array or a is Dictionary:
		if a.size() != b.size(): return false
		state = _equal_state(state)
		for pair in state.pairs:
			if is_same(pair[0], a) and is_same(pair[1], b):
				state.taint = int(state.taint) + 1
				return true
		var proven_bucket := _pair_bucket(a) + "#" + _pair_bucket(b)
		for pair in (state.proven as Dictionary).get(
				proven_bucket, []):
			if is_same(pair[0], a) and is_same(pair[1], b): return true
		for pair in (state.failed as Dictionary).get(
				proven_bucket, []):
			if is_same(pair[0], a) and is_same(pair[1], b): return false
		if depth >= 128 or int(state.left) <= 0:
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
			# By index, never a[k]/b.has(k) on a container key:
			# hashing a cyclic key prints a recursive_hash ERROR.
			var a_keys: Array = (a as Dictionary).keys()
			var a_vals: Array = (a as Dictionary).values()
			var b_keys: Array = (b as Dictionary).keys()
			var b_vals: Array = (b as Dictionary).values()
			var used: Array = []
			used.resize(b_keys.size())
			# Partner candidates by key bucket (see
			# _scalar_bucket): scanning every b entry per a
			# entry was quadratic on wide dicts. Unbucketed
			# b keys (containers/packed/Objects) stay
			# candidates for every entry; an unbucketed a
			# key scans all of b, as before.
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
			for i in a_keys.size():
				var k = a_keys[i]
				var at := -1
				# Partner needs key AND value: 1 and 1.0 are
				# distinct Dictionary keys but equal here, so
				# {1: "x", 1.0: "y"} vs {1.0: "y", 1: "x"}
				# spent key 1's partner on the 1.0 entry, hit
				# the value mismatch, and read unequal (DatumQuery
				# equality already paired this way). Equality
				# here is an equivalence, so first-fit on the
				# pair cannot strand a later entry.
				var bucket := _scalar_bucket(k)
				var candidates: Array = index.get(bucket, []) \
					+ unbucketed if bucket != "" \
					else range(b_keys.size())
				for j in candidates:
					if not used[j] and _values_equal(k, b_keys[j],
							depth + 1, state) \
							and _values_equal(a_vals[i], b_vals[j],
							depth + 1, state):
						at = j
						break
				if at < 0:
					eq = false
					break
				used[at] = true
		(state.pairs as Array).remove_at((state.pairs as Array).size() - 1)
		if int(state.taint) == taint_before \
				and int(state.capped) == capped_before:
			_pair_index_store(state.proven if eq
				else state.failed, proven_bucket, [a, b])
		return eq
	return a == b
