class_name DatumCurve
extends RefCounted
## Curve easing/evaluation primitives: easing-name
## canonicalization and refusal text, the easing remap,
## Catmull-Rom segment value, sorted-point evaluation and
## bracket search. DatumTable's same-name statics delegate
## here. Runtime-safe, no editor dependencies, no DatumTable
## references (DatumText/DatumValue primitives only).

## Same value as DatumTable.CURVE_EASINGS (kept there
## as public API); the module-structure suite asserts they match.
const CURVE_EASINGS := ["linear","step","ease_in","ease_out","ease_in_out","cubic_in","cubic_out","cubic_in_out","smoothstep","smootherstep","catmull_rom"]

## Canonical easing name, or "" when the name is not one curve
## reads accept. Spelling is forgiving — case, spaces and hyphens
## fold ("Ease-Out", "catmull rom"), "" reads as the linear
## default, and quad_in/quad_out/quad_in_out, cubic (=
## cubic_in_out), hold/constant (= step) and catmull/spline (=
## catmull_rom) are aliases. A
## non-string (null, a number, …) is not an easing.
static func curve_easing_name(easing: Variant) -> String:
	if not (easing is String or easing is StringName): return ""
	var n := str(easing).strip_edges().to_lower() \
		.replace("-", "_").replace(" ", "_")
	while n.contains("__"): n = n.replace("__", "_")
	match n:
		"", "linear": return "linear"
		"step", "hold", "constant": return "step"
		"ease_in", "quad_in": return "ease_in"
		"ease_out", "quad_out": return "ease_out"
		"ease_in_out", "quad_in_out": return "ease_in_out"
		"catmull", "spline": return "catmull_rom"
		"cubic": return "cubic_in_out"
	if n in CURVE_EASINGS: return n
	return ""

## How an easing name is refused, naming every accepted name so a
## typo ("easein") is fixable from the message alone.
static func _curve_easing_error(easing: Variant) -> String:
	return "Unknown curve easing: %s (use one of: %s)" % [
		DatumText._bounded_text(easing), ", ".join(CURVE_EASINGS)]

## Remap the bracket fraction t (0..1) through an easing. Every
## result stays in 0..1, so the weighted-sum lerp downstream
## keeps its no-overflow property at huge values. catmull_rom is
## not a remap (it bends the value, using the neighbours) and
## reads back t itself here.
static func _curve_ease(easing: String, t: float) -> float:
	match easing:
		"step": return 0.0 if t < 1.0 else 1.0
		"ease_in": return t * t
		"ease_out": return 1.0 - (1.0 - t) * (1.0 - t)
		"ease_in_out":
			return 2.0 * t * t if t < 0.5 \
				else 1.0 - 2.0 * (1.0 - t) * (1.0 - t)
		"cubic_in": return t * t * t
		"cubic_out": return 1.0 - pow(1.0 - t, 3.0)
		"cubic_in_out":
			return 4.0 * t * t * t if t < 0.5 \
				else 1.0 - 4.0 * pow(1.0 - t, 3.0)
		"smoothstep": return t * t * (3.0 - 2.0 * t)
		"smootherstep":
			return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)
	return t  # linear (and catmull_rom's reported fraction)

## Catmull-Rom spline value between points[li] and points[li + 1]
## at fraction t, through the neighbouring points (points are
## already collapsed to one per key by _curve_points, so a
## shadowed duplicate cannot bend the spline; the end points
## repeat past the authored range, so the first/last segment
## still eases). Tangents are non-uniform finite differences —
## (next - prev) value over (next - prev) key span, scaled to
## this segment's width — so uneven thresholds (xp 0/100/300/
## 600) bend with the authored slope trend instead of assuming
## rows are equally spaced; uniform keys give the classic
## spline exactly. The spline can overshoot the bracketing
## values (a plateau between two ramps dips/rises past it);
## that is the authored shape, not a clamp. Values are scaled
## by their largest magnitude before the polynomial, whose
## coefficients leave 0..1, so +-1e308 points stay finite
## instead of inf - inf. Key spans enter only as ratios of
## halved differences (width / neighbour span, in 0..1), so
## +-1e308 keys cannot overflow them either; a span that
## collapses to one double past 2^53 reads tangent 0 there
## (t is already 0 on such a segment).
static func _curve_catmull_value(points: Array, li: int,
		t: float) -> float:
	var p1: Dictionary = points[li]
	var p2: Dictionary = points[li + 1]
	var p0: Dictionary = points[li - 1] if li > 0 else p1
	var p3: Dictionary = points[li + 2] \
		if li + 2 < points.size() else p2
	var v0 := float(p0.value)
	var v1 := float(p1.value)
	var v2 := float(p2.value)
	var v3 := float(p3.value)
	var scale := maxf(maxf(absf(v0), absf(v1)),
		maxf(absf(v2), absf(v3)))
	if scale == 0.0: return 0.0
	v0 /= scale; v1 /= scale; v2 /= scale; v3 /= scale
	var k1 := float(p1.key) * 0.5
	var k2 := float(p2.key) * 0.5
	var width := k2 - k1
	# A repeated end point mirrors this segment's width, so its
	# tangent ratio is exactly 1/2 (the old end behaviour).
	var span1 := k2 - float(p0.key) * 0.5
	var span2 := float(p3.key) * 0.5 - k1
	var r1 := 0.5 if li == 0 else \
		(width / span1 if span1 > 0.0 else 0.0)
	var r2 := 0.5 if li + 2 >= points.size() else \
		(width / span2 if span2 > 0.0 else 0.0)
	var m1 := (v2 - v0) * r1
	var m2 := (v3 - v1) * r2
	var t2 := t * t
	var t3 := t2 * t
	return scale * ((2.0 * t3 - 3.0 * t2 + 1.0) * v1
		+ (t3 - 2.0 * t2 + t) * m1
		+ (-2.0 * t3 + 3.0 * t2) * v2
		+ (t3 - t2) * m2)

## Evaluate sorted points at x: {value, clamped, lower, upper, t,
## eased_t} with lower/upper the internal point Dictionaries ({}
## on the clamped side). t is the raw fraction between the
## bracketing keys (0 clamped low / at the lower key, 1 clamped
## high / at the top key); eased_t is t through the easing (t
## itself for catmull_rom). value is null on a bracket-only read
## (has_value false), where t/eased_t still report the position.
static func _curve_evaluate(points: Array, has_value: bool,
		xv: Variant, easing: String) -> Dictionary:
	var li := _curve_lower_index(points, xv)
	var lower: Dictionary = points[li] if li >= 0 else {}
	var upper: Dictionary = points[li + 1] \
		if li + 1 < points.size() else {}
	var clamped := ""
	var t := 0.0
	var value: Variant = null
	if li < 0:
		clamped = "low"
		# Clamp from the last duplicate of the smallest key, so
		# the clamp meets the exact-key read with no jump.
		var ci := 0
		while ci + 1 < points.size() and DatumValue._compare_numeric(
				points[ci + 1].key, points[0].key) == 0:
			ci += 1
		upper = points[ci]
		if has_value: value = float(upper.value)
	elif upper.is_empty():
		if DatumValue._compare_numeric(lower.key, xv) < 0:
			clamped = "high"
		t = 1.0
		if has_value: value = float(lower.value)
	else:
		var k0 := float(lower.key)
		var k1 := float(upper.key)
		# Halved differences: k1 - k0 overflows for keys near
		# +-1e308. Distinct keys past 2^53 can still collapse to
		# one double (dk 0) — read the lower point there. The
		# weighted-sum lerp cannot overflow past the larger end
		# magnitude, unlike v0 + (v1 - v0) * t at +-1e308.
		var dk := k1 * 0.5 - k0 * 0.5
		t = 0.0 if dk == 0.0 else clampf(
			(float(xv) * 0.5 - k0 * 0.5) / dk, 0.0, 1.0)
		if has_value:
			if t == 0.0:
				# Every easing is 0 at t=0, so the value is the
				# lower point itself — return it bit-exactly
				# instead of the catmull polynomial's scaled
				# form, whose scale/unscale rounding moved the
				# authored value at an exact key (53/1000 random
				# exact-key reads differed).
				value = float(lower.value)
			elif t == 1.0:
				# Fraction rounded up to the upper key (x a
				# hair below it): same exactness at that end.
				value = float(upper.value)
			elif easing == "catmull_rom":
				value = _curve_catmull_value(points, li, t)
			else:
				var e := _curve_ease(easing, t)
				value = float(lower.value) * (1.0 - e) \
					+ float(upper.value) * e
	return {"value": value, "clamped": clamped, "lower": lower,
		"upper": upper, "t": t,
		"eased_t": _curve_ease(easing, t)}

## Index of the last point with key <= x, or -1 when x is below
## the smallest key. Points are sorted; duplicate keys resolve
## to the last of them in table order.
static func _curve_lower_index(points: Array, x: Variant) -> int:
	var lo := 0
	var hi := points.size()  # first key > x sits in [lo, hi]
	while lo < hi:
		var mid := (lo + hi) / 2
		if DatumValue._compare_numeric(points[mid].key, x) <= 0:
			lo = mid + 1
		else:
			hi = mid
	return lo - 1

static func _curve_point_view(p: Dictionary) -> Dictionary:
	if p.is_empty():
		return {}
	return {"id": p.id, "key": p.key, "value": p.value}
