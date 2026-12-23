class_name DatumFormula
extends RefCounted
## Formula scanning helpers: the apply_formula pre-flight
## scans — ternary detection, variable-position words,
## Expression name binding, numeric-literal
## tokenizing/range refusal, and the int64-overflow shadow
## check. DatumTable's same-name statics delegate here.
## Runtime-safe, no editor dependencies, no DatumTable
## references.

## Recorder the overflow shadow calls instead of every
## numeric builtin: those bound or convert
## the final value, so a wrapped intermediate
## (min(n * 4, 5) at n = 2^62 stored 0, clamp stored 0,
## mini(1e30, 5) stored int64-min) lands back under the
## shadow's magnitude floor and the final comparison
## cannot see it. Each call site carries a judge mask
## (see _formula_overflow_check): an argument is judged
## when it was int-typed in the real execute (a shadow
## value past int64 then means the int arithmetic
## already wrapped) or when the call itself converts to
## int (mini/clampi/signi/int() of a huge float wraps
## the conversion). A float-typed argument to min/max/
## clamp/float() is never judged: min(1e30, 5) and
## min(float(n) * 4, 5) are legit. The threshold sits a
## hair past 2^63: float(int64 max) itself rounds to
## 2^63, so that spelling must stay legal.
class _ShadowRecorder:
	extends RefCounted
	var overflow := false
	var flags: Array = []  # per call site: judged-arg mask

	func _judge(v: Variant, site: int, arg_index: int) -> void:
		if site < 0 or site >= flags.size():
			return
		if int(flags[site]) & (1 << arg_index) == 0:
			return
		if v == null or v is bool:
			return
		if v is int or v is float:
			var f := float(v)
			if f > 9223372036854775808.0 * 1.000000000001 \
					or f < -9223372036854775808.0 \
						* 1.000000000001:
				overflow = true

	func smin(a: Variant, b: Variant, site: int = -1) -> float:
		_judge(a, site, 0)
		_judge(b, site, 1)
		return minf(float(a), float(b))

	func smax(a: Variant, b: Variant, site: int = -1) -> float:
		_judge(a, site, 0)
		_judge(b, site, 1)
		return maxf(float(a), float(b))

	func sclamp(v: Variant, lo: Variant, hi: Variant,
			site: int = -1) -> float:
		_judge(v, site, 0)
		_judge(lo, site, 1)
		_judge(hi, site, 2)
		return clampf(float(v), float(lo), float(hi))

	func swrap(v: Variant, lo: Variant, hi: Variant,
			site: int = -1) -> float:
		_judge(v, site, 0)
		_judge(lo, site, 1)
		_judge(hi, site, 2)
		return wrapf(float(v), float(lo), float(hi))

	# Expression has no trunc() builtin (it fails as a
	# self call), so int()/trunc() respell to this.
	func strunc(v: Variant, site: int = -1) -> float:
		_judge(v, site, 0)
		var f := float(v)
		return signf(f) * floorf(absf(f))

	func sabs(v: Variant, site: int = -1) -> float:
		_judge(v, site, 0)
		return absf(float(v))

	func ssign(v: Variant, site: int = -1) -> float:
		_judge(v, site, 0)
		return signf(float(v))

	func sfloor(v: Variant, site: int = -1) -> float:
		_judge(v, site, 0)
		return floorf(float(v))

	func sround(v: Variant, site: int = -1) -> float:
		_judge(v, site, 0)
		return roundf(float(v))

	func sceil(v: Variant, site: int = -1) -> float:
		_judge(v, site, 0)
		return ceilf(float(v))

	func ssnapped(v: Variant, step: Variant,
			site: int = -1) -> float:
		_judge(v, site, 0)
		_judge(step, site, 1)
		return snappedf(float(v), float(step))

	func sfloat(v: Variant, site: int = -1) -> float:
		_judge(v, site, 0)
		return float(v)

	func spow(a: Variant, b: Variant, site: int = -1) -> float:
		_judge(a, site, 0)
		_judge(b, site, 1)
		return pow(float(a), float(b))

	func ssqrt(v: Variant, site: int = -1) -> float:
		_judge(v, site, 0)
		return sqrt(float(v))

	func sexp(v: Variant, site: int = -1) -> float:
		_judge(v, site, 0)
		return exp(float(v))

	func slog(v: Variant, site: int = -1) -> float:
		_judge(v, site, 0)
		return log(float(v))

	func sfmod(a: Variant, b: Variant, site: int = -1) -> float:
		_judge(a, site, 0)
		_judge(b, site, 1)
		return fmod(float(a), float(b))

	func sfposmod(a: Variant, b: Variant,
			site: int = -1) -> float:
		_judge(a, site, 0)
		_judge(b, site, 1)
		return fposmod(float(a), float(b))

	# Judge-only probe for arithmetic inside a leaf
	# (arr[n * 4] read arr[0] through the wrapped index,
	# [n * 4][0] stored the wrap): returns 0 so the leaf
	# placeholder it is added to keeps its own value.
	func sjudge(v: Variant, site: int = -1) -> float:
		_judge(v, site, 0)
		return 0.0

## GDScript type constants Expression cannot parse: it only
## knows the constructors, so "Color.RED", "Vector2.ZERO"
## and c.lerp(Color.BLUE, 0.5) refused "Expected '('"
## where GDScript reads them fine. Every named Color
## (Color.ORANGE, Color.REBECCA_PURPLE, ...), the
## Vector constants (the type system's own default
## spellings among them), the AXIS_* indexes and the
## IDENTITY / FLIP_* / PLANE_* constants rewrite to
## constructor form
## before parsing. String literals are untouched, a type
## name that is also a column is left alone (the column
## check then refuses it by name), and an unknown
## constant keeps refusing at parse.
const _TYPE_CONSTANTS := {
	"Color.ALICE_BLUE": "Color(240/255.0, 248/255.0, 1, 1)",
	"Color.ANTIQUE_WHITE": "Color(250/255.0, 235/255.0, 215/255.0, 1)",
	"Color.AQUA": "Color(0, 1, 1, 1)",
	"Color.AQUAMARINE": "Color(127/255.0, 1, 212/255.0, 1)",
	"Color.AZURE": "Color(240/255.0, 1, 1, 1)",
	"Color.BEIGE": "Color(245/255.0, 245/255.0, 220/255.0, 1)",
	"Color.BISQUE": "Color(1, 228/255.0, 196/255.0, 1)",
	"Color.BLACK": "Color(0, 0, 0, 1)",
	"Color.BLANCHED_ALMOND": "Color(1, 235/255.0, 205/255.0, 1)",
	"Color.BLUE": "Color(0, 0, 1, 1)",
	"Color.BLUE_VIOLET": "Color(138/255.0, 43/255.0, 226/255.0, 1)",
	"Color.BROWN": "Color(165/255.0, 42/255.0, 42/255.0, 1)",
	"Color.BURLYWOOD": "Color(222/255.0, 184/255.0, 135/255.0, 1)",
	"Color.CADET_BLUE": "Color(95/255.0, 158/255.0, 160/255.0, 1)",
	"Color.CHARTREUSE": "Color(127/255.0, 1, 0, 1)",
	"Color.CHOCOLATE": "Color(210/255.0, 105/255.0, 30/255.0, 1)",
	"Color.CORAL": "Color(1, 127/255.0, 80/255.0, 1)",
	"Color.CORNFLOWER_BLUE": "Color(100/255.0, 149/255.0, 237/255.0, 1)",
	"Color.CORNSILK": "Color(1, 248/255.0, 220/255.0, 1)",
	"Color.CRIMSON": "Color(220/255.0, 20/255.0, 60/255.0, 1)",
	"Color.CYAN": "Color(0, 1, 1, 1)",
	"Color.DARK_BLUE": "Color(0, 0, 139/255.0, 1)",
	"Color.DARK_CYAN": "Color(0, 139/255.0, 139/255.0, 1)",
	"Color.DARK_GOLDENROD": "Color(184/255.0, 134/255.0, 11/255.0, 1)",
	"Color.DARK_GRAY": "Color(169/255.0, 169/255.0, 169/255.0, 1)",
	"Color.DARK_GREEN": "Color(0, 100/255.0, 0, 1)",
	"Color.DARK_KHAKI": "Color(189/255.0, 183/255.0, 107/255.0, 1)",
	"Color.DARK_MAGENTA": "Color(139/255.0, 0, 139/255.0, 1)",
	"Color.DARK_OLIVE_GREEN": "Color(85/255.0, 107/255.0, 47/255.0, 1)",
	"Color.DARK_ORANGE": "Color(1, 140/255.0, 0, 1)",
	"Color.DARK_ORCHID": "Color(153/255.0, 50/255.0, 204/255.0, 1)",
	"Color.DARK_RED": "Color(139/255.0, 0, 0, 1)",
	"Color.DARK_SALMON": "Color(233/255.0, 150/255.0, 122/255.0, 1)",
	"Color.DARK_SEA_GREEN": "Color(143/255.0, 188/255.0, 143/255.0, 1)",
	"Color.DARK_SLATE_BLUE": "Color(72/255.0, 61/255.0, 139/255.0, 1)",
	"Color.DARK_SLATE_GRAY": "Color(47/255.0, 79/255.0, 79/255.0, 1)",
	"Color.DARK_TURQUOISE": "Color(0, 206/255.0, 209/255.0, 1)",
	"Color.DARK_VIOLET": "Color(148/255.0, 0, 211/255.0, 1)",
	"Color.DEEP_PINK": "Color(1, 20/255.0, 147/255.0, 1)",
	"Color.DEEP_SKY_BLUE": "Color(0, 191/255.0, 1, 1)",
	"Color.DIM_GRAY": "Color(105/255.0, 105/255.0, 105/255.0, 1)",
	"Color.DODGER_BLUE": "Color(30/255.0, 144/255.0, 1, 1)",
	"Color.FIREBRICK": "Color(178/255.0, 34/255.0, 34/255.0, 1)",
	"Color.FLORAL_WHITE": "Color(1, 250/255.0, 240/255.0, 1)",
	"Color.FOREST_GREEN": "Color(34/255.0, 139/255.0, 34/255.0, 1)",
	"Color.FUCHSIA": "Color(1, 0, 1, 1)",
	"Color.GAINSBORO": "Color(220/255.0, 220/255.0, 220/255.0, 1)",
	"Color.GHOST_WHITE": "Color(248/255.0, 248/255.0, 1, 1)",
	"Color.GOLD": "Color(1, 215/255.0, 0, 1)",
	"Color.GOLDENROD": "Color(218/255.0, 165/255.0, 32/255.0, 1)",
	"Color.GRAY": "Color(190/255.0, 190/255.0, 190/255.0, 1)",
	"Color.GREEN": "Color(0, 1, 0, 1)",
	"Color.GREEN_YELLOW": "Color(173/255.0, 1, 47/255.0, 1)",
	"Color.HONEYDEW": "Color(240/255.0, 1, 240/255.0, 1)",
	"Color.HOT_PINK": "Color(1, 105/255.0, 180/255.0, 1)",
	"Color.INDIAN_RED": "Color(205/255.0, 92/255.0, 92/255.0, 1)",
	"Color.INDIGO": "Color(75/255.0, 0, 130/255.0, 1)",
	"Color.IVORY": "Color(1, 1, 240/255.0, 1)",
	"Color.KHAKI": "Color(240/255.0, 230/255.0, 140/255.0, 1)",
	"Color.LAVENDER": "Color(230/255.0, 230/255.0, 250/255.0, 1)",
	"Color.LAVENDER_BLUSH": "Color(1, 240/255.0, 245/255.0, 1)",
	"Color.LAWN_GREEN": "Color(124/255.0, 252/255.0, 0, 1)",
	"Color.LEMON_CHIFFON": "Color(1, 250/255.0, 205/255.0, 1)",
	"Color.LIGHT_BLUE": "Color(173/255.0, 216/255.0, 230/255.0, 1)",
	"Color.LIGHT_CORAL": "Color(240/255.0, 128/255.0, 128/255.0, 1)",
	"Color.LIGHT_CYAN": "Color(224/255.0, 1, 1, 1)",
	"Color.LIGHT_GOLDENROD": "Color(250/255.0, 250/255.0, 210/255.0, 1)",
	"Color.LIGHT_GRAY": "Color(211/255.0, 211/255.0, 211/255.0, 1)",
	"Color.LIGHT_GREEN": "Color(144/255.0, 238/255.0, 144/255.0, 1)",
	"Color.LIGHT_PINK": "Color(1, 182/255.0, 193/255.0, 1)",
	"Color.LIGHT_SALMON": "Color(1, 160/255.0, 122/255.0, 1)",
	"Color.LIGHT_SEA_GREEN": "Color(32/255.0, 178/255.0, 170/255.0, 1)",
	"Color.LIGHT_SKY_BLUE": "Color(135/255.0, 206/255.0, 250/255.0, 1)",
	"Color.LIGHT_SLATE_GRAY": "Color(119/255.0, 136/255.0, 153/255.0, 1)",
	"Color.LIGHT_STEEL_BLUE": "Color(176/255.0, 196/255.0, 222/255.0, 1)",
	"Color.LIGHT_YELLOW": "Color(1, 1, 224/255.0, 1)",
	"Color.LIME": "Color(0, 1, 0, 1)",
	"Color.LIME_GREEN": "Color(50/255.0, 205/255.0, 50/255.0, 1)",
	"Color.LINEN": "Color(250/255.0, 240/255.0, 230/255.0, 1)",
	"Color.MAGENTA": "Color(1, 0, 1, 1)",
	"Color.MAROON": "Color(176/255.0, 48/255.0, 96/255.0, 1)",
	"Color.MEDIUM_AQUAMARINE": "Color(102/255.0, 205/255.0, 170/255.0, 1)",
	"Color.MEDIUM_BLUE": "Color(0, 0, 205/255.0, 1)",
	"Color.MEDIUM_ORCHID": "Color(186/255.0, 85/255.0, 211/255.0, 1)",
	"Color.MEDIUM_PURPLE": "Color(147/255.0, 112/255.0, 219/255.0, 1)",
	"Color.MEDIUM_SEA_GREEN": "Color(60/255.0, 179/255.0, 113/255.0, 1)",
	"Color.MEDIUM_SLATE_BLUE": "Color(123/255.0, 104/255.0, 238/255.0, 1)",
	"Color.MEDIUM_SPRING_GREEN": "Color(0, 250/255.0, 154/255.0, 1)",
	"Color.MEDIUM_TURQUOISE": "Color(72/255.0, 209/255.0, 204/255.0, 1)",
	"Color.MEDIUM_VIOLET_RED": "Color(199/255.0, 21/255.0, 133/255.0, 1)",
	"Color.MIDNIGHT_BLUE": "Color(25/255.0, 25/255.0, 112/255.0, 1)",
	"Color.MINT_CREAM": "Color(245/255.0, 1, 250/255.0, 1)",
	"Color.MISTY_ROSE": "Color(1, 228/255.0, 225/255.0, 1)",
	"Color.MOCCASIN": "Color(1, 228/255.0, 181/255.0, 1)",
	"Color.NAVAJO_WHITE": "Color(1, 222/255.0, 173/255.0, 1)",
	"Color.NAVY_BLUE": "Color(0, 0, 128/255.0, 1)",
	"Color.OLD_LACE": "Color(253/255.0, 245/255.0, 230/255.0, 1)",
	"Color.OLIVE": "Color(128/255.0, 128/255.0, 0, 1)",
	"Color.OLIVE_DRAB": "Color(107/255.0, 142/255.0, 35/255.0, 1)",
	"Color.ORANGE": "Color(1, 165/255.0, 0, 1)",
	"Color.ORANGE_RED": "Color(1, 69/255.0, 0, 1)",
	"Color.ORCHID": "Color(218/255.0, 112/255.0, 214/255.0, 1)",
	"Color.PALE_GOLDENROD": "Color(238/255.0, 232/255.0, 170/255.0, 1)",
	"Color.PALE_GREEN": "Color(152/255.0, 251/255.0, 152/255.0, 1)",
	"Color.PALE_TURQUOISE": "Color(175/255.0, 238/255.0, 238/255.0, 1)",
	"Color.PALE_VIOLET_RED": "Color(219/255.0, 112/255.0, 147/255.0, 1)",
	"Color.PAPAYA_WHIP": "Color(1, 239/255.0, 213/255.0, 1)",
	"Color.PEACH_PUFF": "Color(1, 218/255.0, 185/255.0, 1)",
	"Color.PERU": "Color(205/255.0, 133/255.0, 63/255.0, 1)",
	"Color.PINK": "Color(1, 192/255.0, 203/255.0, 1)",
	"Color.PLUM": "Color(221/255.0, 160/255.0, 221/255.0, 1)",
	"Color.POWDER_BLUE": "Color(176/255.0, 224/255.0, 230/255.0, 1)",
	"Color.PURPLE": "Color(160/255.0, 32/255.0, 240/255.0, 1)",
	"Color.REBECCA_PURPLE": "Color(102/255.0, 51/255.0, 153/255.0, 1)",
	"Color.RED": "Color(1, 0, 0, 1)",
	"Color.ROSY_BROWN": "Color(188/255.0, 143/255.0, 143/255.0, 1)",
	"Color.ROYAL_BLUE": "Color(65/255.0, 105/255.0, 225/255.0, 1)",
	"Color.SADDLE_BROWN": "Color(139/255.0, 69/255.0, 19/255.0, 1)",
	"Color.SALMON": "Color(250/255.0, 128/255.0, 114/255.0, 1)",
	"Color.SANDY_BROWN": "Color(244/255.0, 164/255.0, 96/255.0, 1)",
	"Color.SEA_GREEN": "Color(46/255.0, 139/255.0, 87/255.0, 1)",
	"Color.SEASHELL": "Color(1, 245/255.0, 238/255.0, 1)",
	"Color.SIENNA": "Color(160/255.0, 82/255.0, 45/255.0, 1)",
	"Color.SILVER": "Color(192/255.0, 192/255.0, 192/255.0, 1)",
	"Color.SKY_BLUE": "Color(135/255.0, 206/255.0, 235/255.0, 1)",
	"Color.SLATE_BLUE": "Color(106/255.0, 90/255.0, 205/255.0, 1)",
	"Color.SLATE_GRAY": "Color(112/255.0, 128/255.0, 144/255.0, 1)",
	"Color.SNOW": "Color(1, 250/255.0, 250/255.0, 1)",
	"Color.SPRING_GREEN": "Color(0, 1, 127/255.0, 1)",
	"Color.STEEL_BLUE": "Color(70/255.0, 130/255.0, 180/255.0, 1)",
	"Color.TAN": "Color(210/255.0, 180/255.0, 140/255.0, 1)",
	"Color.TEAL": "Color(0, 128/255.0, 128/255.0, 1)",
	"Color.THISTLE": "Color(216/255.0, 191/255.0, 216/255.0, 1)",
	"Color.TOMATO": "Color(1, 99/255.0, 71/255.0, 1)",
	"Color.TRANSPARENT": "Color(1, 1, 1, 0)",
	"Color.TURQUOISE": "Color(64/255.0, 224/255.0, 208/255.0, 1)",
	"Color.VIOLET": "Color(238/255.0, 130/255.0, 238/255.0, 1)",
	"Color.WEB_GRAY": "Color(128/255.0, 128/255.0, 128/255.0, 1)",
	"Color.WEB_GREEN": "Color(0, 128/255.0, 0, 1)",
	"Color.WEB_MAROON": "Color(128/255.0, 0, 0, 1)",
	"Color.WEB_PURPLE": "Color(128/255.0, 0, 128/255.0, 1)",
	"Color.WHEAT": "Color(245/255.0, 222/255.0, 179/255.0, 1)",
	"Color.WHITE": "Color(1, 1, 1, 1)",
	"Color.WHITE_SMOKE": "Color(245/255.0, 245/255.0, 245/255.0, 1)",
	"Color.YELLOW": "Color(1, 1, 0, 1)",
	"Color.YELLOW_GREEN": "Color(154/255.0, 205/255.0, 50/255.0, 1)",
	"Vector2.ZERO": "Vector2(0, 0)",
	"Vector2.ONE": "Vector2(1, 1)",
	"Vector2.UP": "Vector2(0, -1)",
	"Vector2.DOWN": "Vector2(0, 1)",
	"Vector2.LEFT": "Vector2(-1, 0)",
	"Vector2.RIGHT": "Vector2(1, 0)",
	"Vector2.AXIS_X": "0",
	"Vector2.AXIS_Y": "1",
	"Vector3.ZERO": "Vector3(0, 0, 0)",
	"Vector3.ONE": "Vector3(1, 1, 1)",
	"Vector3.UP": "Vector3(0, 1, 0)",
	"Vector3.DOWN": "Vector3(0, -1, 0)",
	"Vector3.LEFT": "Vector3(-1, 0, 0)",
	"Vector3.RIGHT": "Vector3(1, 0, 0)",
	"Vector3.FORWARD": "Vector3(0, 0, -1)",
	"Vector3.BACK": "Vector3(0, 0, 1)",
	"Vector3.AXIS_X": "0",
	"Vector3.AXIS_Y": "1",
	"Vector3.AXIS_Z": "2",
	"Vector2i.ZERO": "Vector2i(0, 0)",
	"Vector2i.ONE": "Vector2i(1, 1)",
	"Vector2i.UP": "Vector2i(0, -1)",
	"Vector2i.DOWN": "Vector2i(0, 1)",
	"Vector2i.LEFT": "Vector2i(-1, 0)",
	"Vector2i.RIGHT": "Vector2i(1, 0)",
	"Vector3i.ZERO": "Vector3i(0, 0, 0)",
	"Vector3i.ONE": "Vector3i(1, 1, 1)",
	"Vector3i.UP": "Vector3i(0, 1, 0)",
	"Vector3i.DOWN": "Vector3i(0, -1, 0)",
	"Vector3i.LEFT": "Vector3i(-1, 0, 0)",
	"Vector3i.RIGHT": "Vector3i(1, 0, 0)",
	"Vector3i.FORWARD": "Vector3i(0, 0, -1)",
	"Vector3i.BACK": "Vector3i(0, 0, 1)",
	"Vector4.ZERO": "Vector4(0, 0, 0, 0)",
	"Vector4.ONE": "Vector4(1, 1, 1, 1)",
	"Vector4i.ZERO": "Vector4i(0, 0, 0, 0)",
	"Vector4i.ONE": "Vector4i(1, 1, 1, 1)",
	"Vector4.AXIS_X": "0",
	"Vector4.AXIS_Y": "1",
	"Vector4.AXIS_Z": "2",
	"Vector4.AXIS_W": "3",
	"Vector2i.AXIS_X": "0",
	"Vector2i.AXIS_Y": "1",
	"Vector3i.AXIS_X": "0",
	"Vector3i.AXIS_Y": "1",
	"Vector3i.AXIS_Z": "2",
	"Vector4i.AXIS_X": "0",
	"Vector4i.AXIS_Y": "1",
	"Vector4i.AXIS_Z": "2",
	"Vector4i.AXIS_W": "3",
	"Basis.IDENTITY": "Basis()",
	"Basis.FLIP_X": "Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1))",
	"Basis.FLIP_Y": "Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, 1))",
	"Basis.FLIP_Z": "Basis(Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1))",
	"Transform2D.IDENTITY": "Transform2D()",
	"Transform2D.FLIP_X": "Transform2D(Vector2(-1, 0), Vector2(0, 1), Vector2(0, 0))",
	"Transform2D.FLIP_Y": "Transform2D(Vector2(1, 0), Vector2(0, -1), Vector2(0, 0))",
	"Transform3D.IDENTITY": "Transform3D()",
	"Transform3D.FLIP_X": "Transform3D(Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)), Vector3(0, 0, 0))",
	"Transform3D.FLIP_Y": "Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, 1)), Vector3(0, 0, 0))",
	"Transform3D.FLIP_Z": "Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1)), Vector3(0, 0, 0))",
	"Quaternion.IDENTITY": "Quaternion(0, 0, 0, 1)",
	"Plane.PLANE_YZ": "Plane(Vector3(1, 0, 0), 0)",
	"Plane.PLANE_XZ": "Plane(Vector3(0, 1, 0), 0)",
	"Plane.PLANE_XY": "Plane(Vector3(0, 0, 1), 0)",
	"Projection.IDENTITY": "Projection()",
}

static func _formula_type_constants(text: String,
		col_name_set: Dictionary) -> String:
	var out := ""
	var i := 0
	var n := text.length()
	while i < n:
		var ch := text[i]
		if ch == "\"" or ch == "'":
			var quote := ch
			var j := i + 1
			while j < n:
				if text[j] == "\\": j += 1
				elif text[j] == quote: break
				j += 1
			j = mini(j + 1, n)
			out += text.substr(i, j - i)
			i = j
			continue
		if ch.is_valid_identifier() and not ch.is_valid_int():
			var j := i
			while j < n and (text[j].is_valid_identifier() \
					or text[j].is_valid_int()):
				j += 1
			var word := text.substr(i, j - i)
			# Property position (x.Color.RED) is not the type.
			var before := out.length() - 1
			while before >= 0 and out[before] \
					in " \t\r\n\u000b\u000c":
				before -= 1
			var is_property := before >= 0 and out[before] == "."
			var k := j
			while k < n and text[k] in " \t\r\n\u000b\u000c":
				k += 1
			if not is_property and not col_name_set.has(word) \
					and k < n and text[k] == ".":
				var m := k + 1
				while m < n and text[m] \
						in " \t\r\n\u000b\u000c":
					m += 1
				var e := m
				while e < n and (text[e].is_valid_identifier() \
						or text[e].is_valid_int()):
					e += 1
				var key := word + "." + text.substr(m, e - m)
				if _TYPE_CONSTANTS.has(key):
					out += str(_TYPE_CONSTANTS[key])
					i = e
					continue
			out += word
			i = j
			continue
		out += ch
		i += 1
	return out

## GDScript static type methods Expression cannot
## parse either: Color.html("#ff8000"),
## Color.from_hsv(...), String.num(...),
## Vector2.from_angle(...), Basis.from_euler(...)
## all refused "Expected '('" where GDScript reads
## them fine, beside the working type constants.
## They rewrite to guard calls (the _DivGuard object
## apply_formula already routes len()/division
## through), whose methods judge the degenerate
## spellings by name instead of storing the engine
## fallback: Color.html("zz") stored black with an
## engine ERROR, Color.from_rgba8(999, -5, 0)
## stored (3.9, -0.02, 0), String.num(NAN) stored
## the text "nan", String.num_int64(255, 1) stored
## "" with an engine ERROR, String.humanize_size(-5)
## stored "16.00 EiB", Basis.from_euler(v, 99)
## stored identity with an engine ERROR and
## Basis.looking_at(ZERO) the same. char(65) is the
## same story among the globals (len() already
## routes to the guard): it refused "unknown name"
## where GDScript reads it, and char(0) is an engine
## error there, so the guard judges the code.
## String literals are untouched, a type name that
## is also a column is left alone (the column check
## then refuses it by name), an unknown static
## keeps refusing at parse, and a static named
## without its call keeps refusing too.
const _TYPE_STATICS := {
	"Color.html": "color_html",
	"Color.html_is_valid": "color_html_is_valid",
	"Color.from_string": "color_from_string",
	"Color.from_hsv": "color_from_hsv",
	"Color.from_ok_hsl": "color_from_ok_hsl",
	"Color.from_rgba8": "color_from_rgba8",
	"String.num": "string_num",
	"String.num_int64": "string_num_int64",
	"String.num_uint64": "string_num_uint64",
	"String.num_scientific": "string_num_scientific",
	"String.humanize_size": "string_humanize_size",
	"String.chr": "string_chr",
	"Vector2.from_angle": "vector2_from_angle",
	"Basis.from_euler": "basis_from_euler",
	"Basis.looking_at": "basis_looking_at",
	"Basis.from_scale": "basis_from_scale",
	"Quaternion.from_euler": "quaternion_from_euler",
	"Projection.create_perspective":
		"projection_create_perspective",
	"Projection.create_orthogonal":
		"projection_create_orthogonal",
	"Projection.create_frustum":
		"projection_create_frustum",
	"Projection.create_depth_correction":
		"projection_create_depth_correction",
	"Projection.create_orthogonal_aspect":
		"projection_create_orthogonal_aspect",
	"Projection.create_frustum_aspect":
		"projection_create_frustum_aspect",
	"Projection.create_fit_aabb":
		"projection_create_fit_aabb",
	"Projection.create_light_atlas_rect":
		"projection_create_light_atlas_rect",
	"Projection.create_perspective_hmd":
		"projection_create_perspective_hmd",
	"Projection.create_for_hmd":
		"projection_create_for_hmd",
}

static func _formula_type_statics(text: String,
		col_name_set: Dictionary,
		guard_name: String) -> Dictionary:
	var out := ""
	var found := false
	var i := 0
	var n := text.length()
	while i < n:
		var ch := text[i]
		if ch == "\"" or ch == "'":
			var quote := ch
			var j := i + 1
			while j < n:
				if text[j] == "\\": j += 1
				elif text[j] == quote: break
				j += 1
			j = mini(j + 1, n)
			out += text.substr(i, j - i)
			i = j
			continue
		if ch.is_valid_identifier() and not ch.is_valid_int():
			var j := i
			while j < n and (text[j].is_valid_identifier()
					or text[j].is_valid_int()):
				j += 1
			var word := text.substr(i, j - i)
			var before := out.length() - 1
			while before >= 0 and out[before] \
					in " \t\r\n\u000b\u000c":
				before -= 1
			var is_property := before >= 0 and out[before] == "."
			var k := j
			while k < n and text[k] in " \t\r\n\u000b\u000c":
				k += 1
			if not is_property \
					and not col_name_set.has(word):
				if word == "char" and k < n \
						and text[k] == "(":
					out += guard_name + ".char_of"
					found = true
					i = j
					continue
				if k < n and text[k] == ".":
					var m := k + 1
					while m < n and text[m] \
							in " \t\r\n\u000b\u000c":
						m += 1
					var e := m
					while e < n \
							and (text[e].is_valid_identifier()
							or text[e].is_valid_int()):
						e += 1
					var key := word + "." \
						+ text.substr(m, e - m)
					var q := e
					while q < n and text[q] \
							in " \t\r\n\u000b\u000c":
						q += 1
					if _TYPE_STATICS.has(key) \
							and q < n and text[q] == "(":
						out += guard_name + "." \
							+ str(_TYPE_STATICS[key])
						found = true
						i = e
						continue
			out += word
			i = j
			continue
		out += ch
		i += 1
	return {"text": out, "has_statics": found}

## Void / side-effect globals a formula must never
## run: print/push_error/seed and friends return
## nothing, so str(seed(1)) stored the text
## "<null>" (the str site is dropped around the
## impure seed, so nothing judged it) and
## [print("x"), hp][1] stored hp while printing
## three times (conversion judging, the real
## execute and the overflow leaf each ran it),
## push_error spamming engine ERRORs the same way
## and seed/randomize silently reseeding the
## game's RNG. weakref() stored "<WeakRef#...>"
## object text through str(). They refuse by name
## before anything executes; a method spelling
## (x.print()) and string literals are untouched.
const _VOID_FUNCS := ["print", "prints", "printt",
	"printraw", "printerr", "push_error",
	"push_warning", "seed", "randomize", "weakref"]

static func _formula_void_call(text: String) -> String:
	var i := 0
	var n := text.length()
	while i < n:
		var ch := text[i]
		if ch == "\"" or ch == "'":
			var quote := ch
			var j := i + 1
			while j < n:
				if text[j] == "\\": j += 1
				elif text[j] == quote: break
				j += 1
			j = mini(j + 1, n)
			i = j
			continue
		if not (ch.is_valid_identifier()
				and not ch.is_valid_int()):
			i += 1
			continue
		var j := i
		while j < n and (text[j].is_valid_identifier()
				or text[j].is_valid_int()):
			j += 1
		var word := text.substr(i, j - i)
		var before := i - 1
		while before >= 0 and text[before] \
				in " \t\r\n\u000b\u000c":
			before -= 1
		var after := j
		while after < n and text[after] \
				in " \t\r\n\u000b\u000c":
			after += 1
		if word in _VOID_FUNCS and after < n \
				and text[after] == "(" \
				and not (before >= 0 \
				and text[before] == "."):
			return word
		i = j
	return ""

## GDScript spellings Expression cannot parse (or the
## trailing-junk guard misreads): bitwise not
## ("flags & ~MASK", "~hp") and a signed exponent
## ("2.0 ** -level", "hp ** -1") both refused "Expected
## expression / Unexpected two consecutive operators"
## where GDScript reads them fine; a StringName literal
## (&"Alpha") refused "Expected expression"; and a
## float literal ending in '.' ("5. + hp") refused as
## junk after a member-access dot while "hp + 5."
## stored and "5. hp" silently dropped the hp; an
## underscore digit separator ("1_000 + hp",
## "0xFF_FF") refused outright while the plain
## spelling stored; a NodePath literal (^"a/b")
## refused "Expected expression" beside the working
## &"x"; and a Lua-style dict ("{k = hp}") refused
## "Expected '='" while {"k": hp} stored.
## Rewrite before parsing, like the type constants:
## ~x is (-1 ^ (x)) with x the whole unary/power
## operand (~hp ** 2 is ~(hp ** 2), as in GDScript),
## a ** sign gains parentheses around its unary
## operand (2 ** -2 ** 2 is 2 ** (-(2 ** 2))),
## &"x" is StringName("x"), ^"x" is NodePath("x"),
## 5. is 5.0, a valid underscore separator is
## dropped (1_000 is 1000; a misplaced one — 1__000,
## 0x_FF, 1._5, 1e_3 — keeps refusing, as GDScript
## refuses it), and {k = v} is {StringName("k"): v}
## with StringName keys, as GDScript builds it
## (mixed {"a": 1, b = 2} keeps refusing, as
## GDScript refuses mixing styles). A non-int
## ~ operand still refuses at execute (int ^
## float/string is invalid operands, as ~ is in
## GDScript). String literals are untouched; a shape
## the operand scan cannot bound is left alone and
## keeps today's parse refusal.
static func _formula_gdscript_operators(text: String,
		depth: int = 0) -> String:
	if depth > 64:
		return text
	var out := ""
	var i := 0
	var n := text.length()
	while i < n:
		var ch := text[i]
		if ch == "\"" or ch == "'":
			var j := i + 1
			while j < n:
				if text[j] == "\\": j += 1
				elif text[j] == ch: break
				j += 1
			j = mini(j + 1, n)
			out += text.substr(i, j - i)
			i = j
			continue
		if ch in "&^" and i + 1 < n and text[i + 1] in "\"'":
			# &"x" / ^"x" is a StringName / NodePath
			# literal only where a value is expected;
			# after a value it is the bitwise operator
			# (hp & "x" / hp ^ "x" keep refusing).
			var prev := i - 1
			while prev >= 0 and text[prev] \
					in " \t\r\n\u000b\u000c":
				prev -= 1
			var prev_ch := text[prev] if prev >= 0 else ""
			var prev_word := ""
			if prev >= 0 and (prev_ch.is_valid_identifier()
					or prev_ch.is_valid_int()):
				var w := prev
				while w >= 0 and (text[w] \
						.is_valid_identifier()
						or text[w].is_valid_int()):
					w -= 1
				prev_word = text.substr(w + 1, prev - w)
			if prev_ch == "" or prev_word in ["and", "or",
					"not", "in", "is"] or not (prev_ch \
					.is_valid_identifier()
					or prev_ch.is_valid_int()
					or prev_ch in ")]}&\"'"):
				var quote := text[i + 1]
				var j := i + 2
				while j < n:
					if text[j] == "\\": j += 1
					elif text[j] == quote: break
					j += 1
				j = mini(j + 1, n)
				out += ("StringName(" if ch == "&" \
					else "NodePath(") \
					+ text.substr(i + 1, j - i - 1) + ")"
				i = j
				continue
		if ch == "{":
			var lua := _formula_lua_dict(text, i, depth)
			if not lua.is_empty():
				out += str(lua[1])
				i = int(lua[0])
				continue
		if ch.is_valid_int() or (ch == "." and i + 1 < n
				and text[i + 1].is_valid_int()):
			# One number token in value position: a
			# decimal integer directly followed by '.'
			# and then an operator/closer/separator (or
			# the end, or a space) is the float literal
			# 5. — respell 5.0 so every later scan reads
			# one number token; a valid underscore digit
			# separator (1_000, 0xFF_FF, .5_5) is dropped
			# the same way. 5.5, 5.e3 and 5.foo keep
			# their spelling (the last keeps refusing),
			# and a misplaced underscore is left for the
			# literal scan to refuse by name.
			var prev := i - 1
			while prev >= 0 and text[prev] \
					in " \t\r\n\u000b\u000c":
				prev -= 1
			var prev_ch := text[prev] if prev >= 0 else ""
			var prev_word := ""
			if prev >= 0 and (prev_ch.is_valid_identifier()
					or prev_ch.is_valid_int()):
				var w := prev
				while w >= 0 and (text[w] \
						.is_valid_identifier()
						or text[w].is_valid_int()):
					w -= 1
				prev_word = text.substr(w + 1, prev - w)
			if prev_ch == "" or prev_word in ["and", "or",
					"not", "in", "is"] or not (prev_ch \
					.is_valid_identifier()
					or prev_ch.is_valid_int()
					or prev_ch == "."):
				var tok := _formula_number_rewrite(text, i)
				if not tok.is_empty():
					out += str(tok[1])
					i = int(tok[0])
					continue
		if ch == "~":
			var end := _formula_unary_operand_end(text, i + 1)
			if end > i + 1:
				out += "(-1 ^ (" + _formula_gdscript_operators(
					_formula_strip_unary_plus(
						text.substr(i + 1, end - i - 1)),
					depth + 1) + "))"
				i = end
				continue
		if ch == "*" and i + 1 < n and text[i + 1] == "*":
			var j := i + 2
			while j < n and text[j] \
					in " \t\r\n\u000b\u000c":
				j += 1
			if j < n and text[j] in "+-":
				var end := _formula_unary_operand_end(text, j)
				if end > j:
					out += "** (" \
						+ _formula_gdscript_operators(
							_formula_strip_unary_plus(
								text.substr(j, end - j)),
							depth + 1) + ")"
					i = end
					continue
			out += "**"
			i += 2
			continue
		out += ch
		i += 1
	return out

## [end, respelled] for the number token at `start`,
## [] when no token starts there. The respelling drops
## valid underscore separators and spells a trailing
## dot out (1_0. is 10.0); a token with a misplaced
## underscore (adjacent, after 0x/0b, after '.' or
## after the exponent marker/sign — the placements
## GDScript itself refuses) respells to itself, so
## the literal scan refuses it by name.
static func _formula_number_rewrite(text: String,
		start: int) -> Array:
	var n := text.length()
	var i := start
	var hex := false
	if text[i] == "0" and i + 1 < n and text[i + 1] in "xXbB":
		hex = text[i + 1] in "xX"
		i += 2
		var digits_start := i
		while i < n and ((hex and text[i] \
				.is_valid_hex_number())
				or (not hex and text[i] in "01")
				or text[i] == "_"):
			i += 1
		if i == digits_start:
			return []
	else:
		if text[i] == ".":
			i += 1
		while i < n and (text[i].is_valid_int()
				or text[i] == "_"):
			i += 1
		if text[start] != "." and i < n and text[i] == ".":
			var after := text[i + 1] if i + 1 < n else ""
			if after != "" and (after.is_valid_int()
					or after in "eE_"):
				i += 1
				while i < n and (text[i].is_valid_int()
						or text[i] == "_"):
					i += 1
			elif after == "" or not (after \
					.is_valid_identifier()
					or after == "."):
				# Trailing-dot float: 5. + hp.
				i += 1
		if i < n and text[i] in "eE":
			var j := i + 1
			if j < n and text[j] in "+-":
				j += 1
			if j < n and (text[j].is_valid_int()
					or text[j] == "_"):
				i = j
				while i < n and (text[i].is_valid_int()
						or text[i] == "_"):
					i += 1
	var token := text.substr(start, i - start)
	if token.contains("_"):
		for k in range(1, token.length()):
			if token[k] != "_":
				continue
			var before := token[k - 1]
			if before in "_.+-" or (k == 2
					and token[0] == "0"
					and before in "xXbB") \
					or (not hex and before in "eE"
					and token.substr(0, 2) \
						.to_lower() not in ["0x", "0b"]):
				return [i, token]
	var spelled := token.replace("_", "")
	if spelled.ends_with("."):
		spelled += "0"
	return [i, spelled]

## [end, respelled] for a Lua-style dict at `start`
## ({k = v, x = 2}), [] when the brace is not one:
## every top-level entry must be an identifier key
## (not a GDScript keyword) with a single '=', as
## GDScript requires — a colon entry, a mixed style
## or a non-identifier key leaves the text alone and
## keeps today's parse refusal. Keys respell to
## StringName("k"), the key GDScript builds; values
## recurse so nested spellings rewrite too.
static func _formula_lua_dict(text: String,
		start: int, depth: int) -> Array:
	var n := text.length()
	var level := 0
	var i := start
	var close := -1
	while i < n:
		var ch := text[i]
		if ch in "\"'":
			i += 1
			while i < n:
				if text[i] == "\\": i += 1
				elif text[i] == ch: break
				i += 1
		elif ch in "([{":
			level += 1
		elif ch in ")]}":
			level -= 1
			if level == 0:
				if ch != "}":
					return []
				close = i
				break
			if level < 0:
				return []
		i += 1
	if close < 0:
		return []
	var inner := text.substr(start + 1, close - start - 1)
	var entries: Array = []
	level = 0
	var seg := 0
	i = 0
	while i <= inner.length():
		if i == inner.length() \
				or (inner[i] == "," and level == 0):
			entries.append(inner.substr(seg, i - seg))
			seg = i + 1
		elif inner[i] in "\"'":
			var quote := inner[i]
			i += 1
			while i < inner.length():
				if inner[i] == "\\": i += 1
				elif inner[i] == quote: break
				i += 1
		elif inner[i] in "([{":
			level += 1
		elif inner[i] in ")]}":
			level -= 1
		i += 1
	var parts: Array = []
	for e in entries:
		var entry := str(e).strip_edges()
		if entry.is_empty():
			continue
		var j := 0
		while j < entry.length() and (entry[j] \
				.is_valid_identifier()
				or entry[j].is_valid_int()):
			j += 1
		var key := entry.substr(0, j)
		if key.is_empty() or key[0].is_valid_int() \
				or key in ["and", "as", "assert",
					"await", "break", "class",
					"class_name", "const", "continue",
					"elif", "else", "enum", "extends",
					"false", "for", "func", "if", "in",
					"is", "not", "null", "or", "pass",
					"return", "self", "signal", "static",
					"super", "trait", "true", "var",
					"void", "while"]:
			return []
		while j < entry.length() and entry[j] \
				in " \t\r\n\u000b\u000c":
			j += 1
		if j >= entry.length() or entry[j] != "=" \
				or (j + 1 < entry.length()
				and entry[j + 1] == "="):
			return []
		var value := entry.substr(j + 1).strip_edges()
		if value.is_empty():
			return []
		parts.append("StringName(\"" + key + "\"): " \
			+ _formula_gdscript_operators(value,
				depth + 1))
	if parts.is_empty():
		return []
	return [close + 1, "{" + ", ".join(parts) + "}"]

## Expression has no unary + either ("(+2)" does not
## parse), so a + sign the rewrite parenthesizes is
## dropped: the operand keeps its type and value, and
## a non-numeric operand still refuses at execute.
static func _formula_strip_unary_plus(text: String) -> String:
	var i := 0
	while i < text.length():
		while i < text.length() \
				and text[i] in " \t\r\n\u000b\u000c":
			i += 1
		if i < text.length() and text[i] == "+":
			i += 1
			continue
		break
	return text.substr(i)

## End index (exclusive) of the unary operand starting
## at or after `pos`: signs, a primary with its postfix
## chain (.prop / [index] / (call)), and the ** chain
## after it — the span GDScript's ~ and a ** sign bind.
## -1 when no operand can be bounded there.
static func _formula_unary_operand_end(text: String,
		pos: int) -> int:
	var n := text.length()
	var i := pos
	while i < n and text[i] in " \t\r\n\u000b\u000c":
		i += 1
	if i >= n:
		return -1
	if text[i] in "+-~":
		return _formula_unary_operand_end(text, i + 1)
	var end := _formula_primary_end(text, i)
	if end < 0:
		return -1
	while true:
		var j := end
		while j < n and text[j] in " \t\r\n\u000b\u000c":
			j += 1
		if j + 1 < n and text[j] == "*" and text[j + 1] == "*":
			var k := j + 2
			while k < n and text[k] \
					in " \t\r\n\u000b\u000c":
				k += 1
			var exp_end := -1
			if k < n and text[k] in "+-~":
				exp_end = _formula_unary_operand_end(text, k)
			else:
				exp_end = _formula_primary_end(text, k)
			if exp_end < 0:
				return end
			end = exp_end
			continue
		break
	return end

## End index (exclusive) of one primary plus postfix
## chain starting at `pos`, or -1.
static func _formula_primary_end(text: String,
		pos: int) -> int:
	var n := text.length()
	var i := pos
	while i < n and text[i] in " \t\r\n\u000b\u000c":
		i += 1
	if i >= n:
		return -1
	var ch := text[i]
	var end := -1
	if ch == "\"" or ch == "'":
		var j := i + 1
		while j < n:
			if text[j] == "\\": j += 1
			elif text[j] == ch: break
			j += 1
		end = mini(j + 1, n)
	elif ch in "([{":
		end = _shadow_span_end(text, i)
	elif ch.is_valid_int() or (ch == "." and i + 1 < n
			and text[i + 1].is_valid_int()):
		for tok in _formula_number_tokens(text):
			if int(tok.start) == i:
				end = int(tok.end)
				break
		if end < 0:
			end = i + 1
			while end < n and (text[end].is_valid_int()
					or text[end].is_valid_identifier()):
				end += 1
	elif ch.is_valid_identifier():
		end = i
		while end < n and (text[end].is_valid_identifier()
				or text[end].is_valid_int()):
			end += 1
	if end < 0:
		return -1
	while true:
		var j := end
		while j < n and text[j] in " \t\r\n\u000b\u000c":
			j += 1
		if j < n and text[j] == "." and j + 1 < n \
				and text[j + 1].is_valid_identifier() \
				and not text[j + 1].is_valid_int():
			var k := j + 1
			while k < n and (text[k].is_valid_identifier()
					or text[k].is_valid_int()):
				k += 1
			end = k
			continue
		if j < n and text[j] in "[(":
			var span := _shadow_span_end(text, j)
			if span < 0:
				return end
			end = span
			continue
		break
	return end

## True when the formula uses if/else outside a string literal.
## Godot's Expression accepts the ternary shape but evaluates only
## its first branch, so apply_formula refuses it instead of
## silently writing the wrong value to every row.
## Why this formula nests too deep, "" when it does not.
## The overflow shadow parser recurses once per bracket
## level through a dozen precedence functions, so a
## formula nested ~150 brackets deep ("((((…hp…))))",
## abs(abs(…)), right-nested "hp + (hp + (…))") blew the
## GDScript stack: SCRIPT ERROR stack overflow plus
## engine stack-underflow spam, and the shadow guard
## died mid-parse while apply_formula still stored the
## result as a success. The 2000-character cap does not
## bound depth (150 parens is 302 characters). Refuse
## past 64 bracket levels by name, like DatumQuery's
## deep-value cap; brackets inside string literals do
## not count. Checked after the ~ / signed-** rewrite,
## whose added parentheses nest too.
static func _formula_nesting_issue(text: String) -> String:
	var depth := 0
	var i := 0
	while i < text.length():
		var ch := text[i]
		if ch == "\"" or ch == "'":
			var quote := ch
			i += 1
			while i < text.length():
				if text[i] == "\\": i += 1
				elif text[i] == quote: break
				i += 1
			i += 1
			continue
		if ch == "(" or ch == "[" or ch == "{":
			depth += 1
			if depth > 64:
				return "Formula nests brackets more than 64 levels deep; simplify it (split the calculation across columns)"
		elif ch == ")" or ch == "]" or ch == "}":
			depth = maxi(0, depth - 1)
		i += 1
	return ""

static func _formula_has_ternary(text: String) -> bool:
	var i := 0
	while i < text.length():
		var ch := text[i]
		if ch == "\"" or ch == "'":
			var quote := ch
			i += 1
			while i < text.length():
				if text[i] == "\\": i += 1
				elif text[i] == quote: break
				i += 1
			i += 1
			continue
		if ch.is_valid_identifier() and not ch.is_valid_int():
			var j := i
			while j < text.length() and (text[j].is_valid_identifier() \
					or text[j].is_valid_int()):
				j += 1
			var word := text.substr(i, j - i)
			if word == "if" or word == "else" or word == "elif":
				return true
			i = j
			continue
		i += 1
	return false

## Words in variable position outside string literals: not a
## property after ".", not a function call before "(", not a
## dictionary key before a lone "=". apply_formula checks these
## against the column names (see _formula_name_binds).
static func _formula_words(text: String) -> Array:
	var words: Array = []
	# Numeric literals are not words: scanning char by char
	# invented "x7fffffffffffffff" / "b111" / "e5" out of
	# 0x… / 0b… / 1e5, and the overflow shadow then refused
	# to judge any formula containing one ("n + 0x1" wrapped
	# int64-max silently). Skip whole number tokens.
	var numbers := {}
	for tok in _formula_number_tokens(text):
		numbers[int(tok.start)] = int(tok.end)
	var i := 0
	while i < text.length():
		if numbers.has(i):
			i = int(numbers[i])
			continue
		var ch := text[i]
		if ch == "\"" or ch == "'":
			var quote := ch
			i += 1
			while i < text.length():
				if text[i] == "\\": i += 1
				elif text[i] == quote: break
				i += 1
			i += 1
			continue
		if ch.is_valid_identifier() and not ch.is_valid_int():
			var j := i
			while j < text.length() and (text[j].is_valid_identifier() \
					or text[j].is_valid_int()):
				j += 1
			var word := text.substr(i, j - i)
			var before := i - 1
			while before >= 0 and text[before] in " \t\r\n\u000b\u000c": before -= 1
			var after := j
			while after < text.length() and text[after] in " \t\r\n\u000b\u000c":
				after += 1
			var is_property := before >= 0 and text[before] == "."
			var is_call := after < text.length() and text[after] == "("
			var is_key := after < text.length() and text[after] == "=" \
				and not (after + 1 < text.length()
					and text[after + 1] == "=")
			if not is_property and not is_call and not is_key \
					and not words.has(word):
				words.append(word)
			i = j
			continue
		i += 1
	return words

## Can Expression actually bind this name as an input variable?
## Column names are only required to be identifiers, so a column
## can be named PI / true / null / self / pow / and / if: the
## formula then silently reads the constant/literal (PI + 1 with
## a PI column of 41 wrote 4), fails with a misleading parse or
## operand error, or hits the ternary refusal. Probe with a
## sentinel instead of keeping a keyword/function list: the name
## binds only when a reference in expression position returns
## the input untouched.
static func _formula_name_binds(name: String) -> bool:
	var expr := Expression.new()
	if expr.parse(name + " + 0", PackedStringArray([name])) != OK:
		return false
	var v: Variant = expr.execute([987654321], null, false)
	return not expr.has_execute_failed() and v is int \
		and int(v) == 987654321

## Numeric literal tokens in a formula, outside string literals
## and identifiers: [{start, end, kind, text, int_part, frac,
## exp}] with kind int/float/hex/bin. Shared by the literal
## range scan and the overflow shadow, so both tokenize alike.
static func _formula_number_tokens(text: String) -> Array:
	var tokens: Array = []
	var i := 0
	var n := text.length()
	while i < n:
		var ch := text[i]
		if ch == "\"" or ch == "'":
			var quote := ch
			i += 1
			while i < n:
				if text[i] == "\\": i += 1
				elif text[i] == quote: break
				i += 1
			i += 1
			continue
		if ch.is_valid_identifier() and not ch.is_valid_int():
			i += 1
			while i < n and (text[i].is_valid_identifier()
					or text[i].is_valid_int()):
				i += 1
			continue
		var starts_number := ch.is_valid_int() \
			or (ch == "." and i + 1 < n and text[i + 1].is_valid_int())
		if not starts_number:
			i += 1
			continue
		var start := i
		var kind := "int"
		var int_part := ""
		var frac_part := ""
		var exp_part := ""
		if ch == "0" and i + 1 < n and text[i + 1] in "xX":
			kind = "hex"
			i += 2
			while i < n and (text[i].is_valid_hex_number()
					or text[i] == "_"):
				i += 1
		elif ch == "0" and i + 1 < n and text[i + 1] in "bB":
			kind = "bin"
			i += 2
			while i < n and (text[i] in "01" or text[i] == "_"):
				i += 1
		else:
			var int_start := i
			while i < n and (text[i].is_valid_int()
					or text[i] == "_"):
				i += 1
			int_part = text.substr(int_start, i - int_start)
			if i < n and text[i] == "." and i + 1 < n \
					and (text[i + 1].is_valid_int()
					or text[i + 1] in "eE_"):
				kind = "float"
				i += 1
				var frac_start := i
				while i < n and (text[i].is_valid_int()
						or text[i] == "_"):
					i += 1
				frac_part = text.substr(frac_start, i - frac_start)
			if i < n and text[i] in "eE":
				var j := i + 1
				if j < n and text[j] in "+-": j += 1
				if j < n and (text[j].is_valid_int()
						or text[j] == "_"):
					kind = "float"
					var exp_start := i
					i = j
					while i < n and (text[i].is_valid_int()
							or text[i] == "_"):
						i += 1
					exp_part = text.substr(exp_start, i - exp_start)
		tokens.append({"start": start, "end": i, "kind": kind,
			"text": text.substr(start, i - start),
			"int_part": int_part, "frac": frac_part, "exp": exp_part})
	return tokens

## True when the token at `start` is directly unary-negated
## (-9223372036854775808 is int64 min, the one spelling of it;
## a binary minus before the same digits wraps instead).
static func _formula_unary_negated(text: String, start: int) -> bool:
	var i := start - 1
	while i >= 0 and text[i] in " \t\r\n\u000b\u000c": i -= 1
	if i < 0 or text[i] != "-": return false
	i -= 1
	while i >= 0 and text[i] in " \t\r\n\u000b\u000c": i -= 1
	return i < 0 or text[i] in "(,+-*/%<>=!&|^?:["

## Refusal for a numeric literal Expression would silently
## wrap, clamp, flush or engine-warn on, "" when every literal
## is in range. Int literals past int64 max read back wrapped
## (9223372036854775808 -> int64 min) or clamped with an engine
## ERROR (0xFFFFFFFFFFFFFFFF -> max); float literals past the
## double range become inf/0/NaN, the subnormal band flushes
## to 0, a long compensating mantissa (0.000...1e200) misreads
## as 0, and |exponent| past 400 engine-WARNINGs — the same
## traps the JSON exponent guard names on import. String
## literals are not numbers and never trip this.
static func _formula_literal_issue(text: String) -> String:
	for tok in _formula_number_tokens(text):
		var token := str(tok.text)
		var shown := token if token.length() <= 48 \
			else token.substr(0, 45) + "..."
		# Valid underscore digit separators were dropped by
		# the GDScript-spelling rewrite (1_000 is 1000), so
		# an underscore still here is misplaced — adjacent,
		# after 0x/0b, after '.' or after the exponent
		# marker — which GDScript itself refuses; Expression
		# would silently truncate the literal at it.
		if token.contains("_"):
			return "Formula number %s: misplaced underscore in a numeric literal (GDScript refuses it too); separators go between digits" % shown
		match str(tok.kind):
			"hex":
				var digits := token.substr(2).replace("_", "") \
					.to_lower().lstrip("0")
				if digits.length() > 16 or (digits.length() == 16
						and digits > "7fffffffffffffff"):
					return "Formula number %s is past the 64-bit integer range; it would clamp silently — write a smaller value" % shown
			"bin":
				var digits := token.substr(2).replace("_", "") \
					.lstrip("0")
				if digits.length() > 63:
					return "Formula number %s is past the 64-bit integer range; it would clamp silently — write a smaller value" % shown
			"int":
				var digits := token.replace("_", "").lstrip("0")
				if digits.length() > 19 or (digits.length() == 19
						and digits > "9223372036854775807"):
					if digits == "9223372036854775808" \
							and _formula_unary_negated(text,
								int(tok.start)):
						continue
					return "Formula number %s is past the 64-bit integer range; it would wrap silently — write it as a float or a smaller value" % shown
			"float":
				var exp_text := str(tok.exp)
				var exp_val := 0
				if exp_text != "":
					var exp_digits := exp_text.substr(1) \
						.trim_prefix("-").trim_prefix("+") \
						.lstrip("0")
					if exp_digits.length() > 9:
						exp_val = -1000000000 \
							if exp_text.contains("-") else 1000000000
					else:
						exp_val = exp_text.substr(1).to_int()
				var digits := (str(tok.int_part) + str(tok.frac)) \
					.replace("_", "")
				var first_sig := -1
				for k in digits.length():
					if digits[k] >= "1" and digits[k] <= "9":
						first_sig = k
						break
				if absi(exp_val) > 400:
					return "Formula number %s is outside the finite float range (overflow/underflow); respell it in range" % shown
				if first_sig < 0:
					# 0e309 is NaN in Expression, not 0.
					if exp_val > 308:
						return "Formula number %s is outside the finite float range (overflow/underflow); respell it in range" % shown
					continue
				# to_float is the same strtod Expression uses,
				# and |exponent| <= 400 keeps the probe itself
				# warning-free: inf/NaN/flushed-0 here is exactly
				# the wrong value the formula would store.
				var probe := token.replace("_", "").to_float()
				if is_nan(probe) or is_inf(probe) or probe == 0.0:
					return "Formula number %s is outside the finite float range (overflow/underflow); it would become inf or 0 silently — respell it in range" % shown
	return ""

## True when a formula's int arithmetic wrapped past 64 bits (i + 1 at int64
## max stores int64 min, i * i stores a negative, min(n * 4, 5.0) stores the
## wrapped 0 — adjust_numeric refuses the same overflow, a formula would
## silently write it). Expression int arithmetic wraps like GDScript's and
## the wrapped value is plausible, so re-execute a float shadow — int inputs
## as floats and int literals respelled as floats, so constant arithmetic
## (9223372036854775807 + 1, which the input-only shadow would re-wrap
## identically) is judged too — and compare: a legit result agrees with its
## shadow to rounding (i - 1 at int64 max differs by 2), a wrapped one is a
## whole 2^64 turn away. The AST is also exact-evaluated for taint (see
## _exact_eval), so a wrap observed by a comparison, logic/bitwise op, a
## bounding or converting call (min/clamp/sign/str at the exact boundary),
## or a container/string/index capture is refused in every shape, while a
## cancellation back into range and legit near-boundary values write. The
## shadow is generated from a parsed AST, not respelled text: min/max fold
## to nested binary recorder calls (an 8-argument recorder would let a
## 9-argument min escape judging entirely), shifts become a * pow(2.0,
## fmod(b, 64.0)) / floor(a / pow(...)) (the engine masks the count mod 64;
## a negative operand or count fails the real execute, so the shadow only
## judges shapes that already ran), and every call goes through the recorder
## with a per-site judge mask computed from the argument types on this row —
## a float anywhere would otherwise disable judging wholesale, so min(n * 4,
## 5.0), clamp(n * 4, 0.0, 5.0), mini(1e30, 5) and signi(1e30) would all
## store wrapped values while their int spellings refuse. The 2^62 floor
## keeps float rounding of near-limit inputs (and cancellation like (i - j)
## * big) from refusing legit small results in the backstop comparison. A
## refusal writes nothing, like every bulk edit. Deep copy of a cell value
## for judgement evaluations that must not mutate the shared inputs
## (containers and packed arrays; depth-capped so a cyclic draft cannot
## recurse forever).
static func _deep_copy_value(v: Variant,
		depth: int = 0) -> Variant:
	if depth > 64:
		return v
	if v is Array:
		var out: Array = []
		out.resize(v.size())
		for i in v.size():
			out[i] = _deep_copy_value(v[i], depth + 1)
		return out
	if v is Dictionary:
		var out := {}
		for key in v:
			out[_deep_copy_value(key, depth + 1)] = \
				_deep_copy_value(v[key], depth + 1)
		return out
	if _danger_is_packed(v):
		return v.duplicate()
	return v

static func _formula_int_overflow(expr: Expression, text: String,
		names: Array, inputs: Array, result: Variant) -> bool:
	return _formula_overflow_check(
		_formula_overflow_prepare(text, names), inputs, result)

## Call respellings for the shadow: every numeric call
## becomes a recorder method (float form, judge mask by
## site). A call not in this map unshadows the formula.
const _SHADOW_CALLS := {
	"abs": "sabs", "absi": "sabs",
	"min": "smin", "mini": "smin",
	"max": "smax", "maxi": "smax",
	"clamp": "sclamp", "clampi": "sclamp",
	"wrapi": "swrap", "wrapf": "swrap",
	"signi": "ssign", "sign": "ssign",
	"floori": "sfloor", "floor": "sfloor",
	"roundi": "sround", "round": "sround",
	"ceili": "sceil", "ceil": "sceil",
	"snappedi": "ssnapped", "snapped": "ssnapped",
	"int": "strunc", "trunc": "strunc", "float": "sfloat",
	"pow": "spow", "sqrt": "ssqrt", "exp": "sexp",
	"log": "slog", "fmod": "sfmod", "fposmod": "sfposmod",
}
## Calls that convert their arguments to int: a huge
## float argument wraps the conversion itself
## (mini(1e30, 5) stored int64-min, signi(1e30) stored
## -1), so their arguments are always judged. Every
## other call judges only int-typed arguments, where a
## shadow value past int64 proves an upstream wrap.
const _SHADOW_INT_CALLS := ["absi", "mini", "maxi",
	"clampi", "wrapi", "signi", "floori", "roundi",
	"ceili", "snappedi", "int"]

## The row-independent half of the overflow shadow: shape
## scan, AST parse, shadow generation and the shadow
## Expression parse. apply_formula prepares once and
## checks per row — preparing per row re-tokenized and
## re-parsed for every one of thousands of rows.
## {ok: false} = this formula shape is never shadowed.
static func _formula_overflow_prepare(text: String,
		names: Array) -> Dictionary:
	# An impure call (mutator / random) is never
	# shadowed: leaf evaluation re-ran it after the real
	# execute, so arr.pop_at(0) * 4 popped 0 for real and
	# 2^62 for the shadow and false-refused a legit 0,
	# and arr.pick_random() * 4 judged a different pick
	# than the one stored. Unshadowed, like comparisons.
	if _formula_impure_call(text, false) != "":
		return {"ok": false}
	# No shape pre-scan: the AST parser below is
	# the gate — it must consume the whole formula as
	# arithmetic over numbers, bare names, shadow calls
	# and opaque leaves (index / property / method /
	# literal / constant primaries, evaluated per row).
	# The old scan unshadowed every formula touching a
	# container cell, so arr[0] * 4, st.hp * 4,
	# arr.size() * n and TAU + n * 4 all stored the
	# wrapped value while n * 4 refused. Comparisons,
	# logic and bitwise ops parse too (see
	# _shadow_parse_expr): they observe a wrap.
	# Number tokens with their shadow spelling: int
	# literals respell as floats (executed as-is, constant
	# int arithmetic wraps in the shadow too and the
	# comparison sees two identical wrong values).
	var numbers := {}
	for tok in _formula_number_tokens(text):
		var shadow := str(tok.text)
		if str(tok.kind) != "float":
			var digits := str(tok.text).replace("_", "")
			var value := 0
			if str(tok.kind) == "hex":
				var hex_digits := digits.substr(2).lstrip("0")
				# 16 digits up to 0x7fff... is int64-max
				# itself and hex_to_int spells it exactly;
				# refusing to respell past 15 digits
				# unshadowed the widest legal literal
				# ("0x7fffffffffffffff + 1" wrapped
				# silently). Past that the literal scan
				# already refused, so unshadowed here is
				# unreachable.
				if hex_digits.length() > 16 \
						or (hex_digits.length() == 16
						and hex_digits > "7fffffffffffffff"):
					return {"ok": false}
				value = hex_digits.hex_to_int() \
					if hex_digits != "" else 0
				shadow = str(value) + ".0"
			elif str(tok.kind) == "bin":
				var bin_digits := digits.substr(2).lstrip("0")
				# 63 ones is int64-max; same bypass as hex.
				if bin_digits.length() > 63:
					return {"ok": false}
				value = bin_digits.bin_to_int() \
					if bin_digits != "" else 0
				shadow = str(value) + ".0"
			else:
				# Decimal may be 9223372036854775808 (the
				# unary-negated int64-min spelling); keep
				# its digits, the respelled float text is
				# exact 2^63.
				digits = digits.lstrip("0")
				if digits == "": digits = "0"
				shadow = digits + ".0"
		numbers[int(tok.start)] = {"end": int(tok.end),
			"kind": str(tok.kind), "shadow": shadow}
	var state := {"text": text, "pos": 0,
		"numbers": numbers, "ok": true, "names": names,
		"leaves": [], "bare": [], "judge_missed": false}
	var ast: Variant = _shadow_parse_expr(state)
	_shadow_skip_ws(state)
	if not bool(state.ok) or int(state.pos) != text.length() \
			or not (ast is Dictionary):
		return {"ok": false}
	var recorder_name := "__datum_shadow"
	while names.has(recorder_name):
		recorder_name += "_"
	var leaf_names: Array = []
	for i in (state.leaves as Array).size():
		var leaf_name := "__datum_leaf%d" % i
		while names.has(leaf_name) \
				or leaf_names.has(leaf_name):
			leaf_name += "_"
		leaf_names.append(leaf_name)
	var sites: Array = []
	var shadow_text := _shadow_gen(ast, recorder_name,
		sites, leaf_names)
	var shadow_expr := Expression.new()
	var shadow_names := names.duplicate()
	shadow_names.append_array(leaf_names)
	shadow_names.append(recorder_name)
	if shadow_expr.parse(shadow_text,
			PackedStringArray(shadow_names)) != OK:
		return {"ok": false}
	var leaf_exprs: Array = []
	for leaf_text in state.leaves:
		var leaf_expr := Expression.new()
		if leaf_expr.parse(str(leaf_text),
				PackedStringArray(names)) != OK:
			return {"ok": false}
		leaf_exprs.append(leaf_expr)
	var bare_at: Array = []
	for bare_name in state.bare:
		var at := names.find(str(bare_name))
		if at >= 0 and not bare_at.has(at):
			bare_at.append(at)
	return {"ok": true, "expr": shadow_expr, "ast": ast,
		"copy_inputs": _formula_impure_call(text, true)
			!= "",
		"exact_only": not bool(state.judge_missed),
		"safe_limit": _exact_safe_limit(ast),
		"bare_at": bare_at, "sites": sites,
		"names": names.duplicate(),
		"leaf_exprs": leaf_exprs,
		"recorder": _ShadowRecorder.new(),
		"flags_cache": {}}

## Per-row half: leaves evaluate exactly against this row's inputs, the AST
## is exact-evaluated for taint (see _exact_eval: a wrapped int observed by
## a comparison / logic / bitwise op / call / container is refused, a
## cancellation back into range is not), then the prepared float shadow
## executes as a backstop with the judge mask for this row's argument types.
## Bare names of any type are judged: a string/array name beside str(n + 1)
## would otherwise unshadow the whole formula and store the wrap.
static func _formula_overflow_check(prepared: Dictionary,
		inputs: Array, result: Variant) -> bool:
	if not bool(prepared.get("ok", false)): return false
	var leaf_values: Array = []
	var leaf_types: Array = []
	var leaf_raw: Array = []
	var leaf_failed := false
	for leaf_expr in prepared.leaf_exprs:
		# A leaf holding an ambiguous mutator
		# ([tags.insert(0, 'z'), tags][1]) re-runs
		# after the real execute; on the shared
		# inputs it inserted into the very array
		# the result aliases, so the stored cell
		# gained the element two more times. Judge
		# such leaves on a deep copy.
		var leaf_inputs := inputs
		if bool(prepared.get("copy_inputs", false)):
			leaf_inputs = []
			for v in inputs:
				leaf_inputs.append(_deep_copy_value(v))
		var lv: Variant = (leaf_expr as Expression) \
			.execute(leaf_inputs, null, false)
		if (leaf_expr as Expression).has_execute_failed():
			lv = null
			leaf_failed = true
		leaf_raw.append(lv)
		if lv is int:
			leaf_values.append(float(lv))
			leaf_types.append("int")
		elif lv is float:
			leaf_values.append(lv)
			leaf_types.append("float")
		else:
			leaf_values.append(0.0)
			leaf_types.append("other")
	if float(prepared.get("safe_limit", -1.0)) >= 0.0:
		# Magnitude bound (see _exact_safe_limit):
		# every intermediate provably stays under
		# 2^62 for inputs this size, so neither the
		# exact evaluator nor the shadow can find a
		# wrap. The common small-value formula pays
		# neither walk.
		var magnitude := 0.0
		for v in inputs + leaf_raw:
			if v is int or v is float:
				# maxf swallows a NaN operand
				# (maxf(0, NAN) is 0), so a draft
				# NaN cell read as magnitude 0 and
				# this shortcut skipped the exact
				# judge: int(score) at score=NaN
				# stored int64-min. NaN is past
				# every safe limit, like INF.
				if v is float and is_nan(v):
					magnitude = INF
				else:
					magnitude = maxf(magnitude,
						absf(float(v)))
			elif v is bool:
				magnitude = maxf(magnitude, 1.0)
			elif v is String or v is StringName:
				var clean := _clean_numeric_text(
					str(v))
				if clean != "":
					magnitude = maxf(magnitude,
						absf(clean.to_float()))
		if is_nan(magnitude):
			magnitude = INF
		if magnitude <= float(prepared.safe_limit):
			return false
	var exact := _exact_eval(prepared.ast,
		prepared.names, inputs, leaf_raw)
	if bool(exact[3]) or bool(exact[2]):
		return true
	if bool(prepared.get("exact_only", false)) \
			and not leaf_failed:
		# Every judge segment parsed, so the exact
		# evaluator saw all the arithmetic there is;
		# the float shadow would only repeat it.
		return false
	var shadow_inputs: Array = []
	for v in inputs:
		if v is int or v is float:
			shadow_inputs.append(float(v))
		elif v is bool:
			shadow_inputs.append(1.0 if v else 0.0)
		elif v is String or v is StringName:
			var clean := _clean_numeric_text(str(v))
			shadow_inputs.append(clean.to_float() \
				if clean != "" else 0.0)
		else:
			shadow_inputs.append(0.0)
	shadow_inputs.append_array(leaf_values)
	var names: Array = prepared.names
	# Judge masks depend only on the argument TYPES on
	# this row, which repeat across rows: cache by type
	# signature instead of re-walking every site AST
	# per row (the walk dominated apply_formula at 20k).
	var sig := ""
	for at in prepared.bare_at:
		var bv: Variant = inputs[int(at)]
		sig += "i" if bv is int else "f" if bv is float \
			else "o"
	for lt in leaf_types:
		sig += str(lt)[0]
	var cache: Dictionary = prepared.flags_cache
	var flags: Array
	if cache.has(sig):
		flags = cache[sig]
	else:
		flags = []
		for site in prepared.sites:
			var mask := 0
			var args: Array = site.args
			for i in args.size():
				if bool(site.always) or _shadow_ast_type(
						args[i], names, inputs,
						leaf_types) == "int":
					mask |= 1 << i
			flags.append(mask)
		cache[sig] = flags
	var recorder: _ShadowRecorder = prepared.recorder
	recorder.flags = flags
	recorder.overflow = false
	shadow_inputs.append(recorder)
	var shadow_expr: Expression = prepared.expr
	var shadow: Variant = shadow_expr.execute(shadow_inputs, null, false)
	if recorder.overflow:
		return true
	if not (result is int or result is float):
		return false
	if shadow_expr.has_execute_failed() or not (shadow is float) \
			or not is_finite(shadow):
		return false
	return absf(shadow) >= 4611686018427387904.0 \
		and absf(shadow - float(result)) \
			> maxf(4096.0, absf(shadow) * 1e-12)

## The stripped text when it is a clean decimal number
## (the spelling float() and int() read alike: "0x10"
## and "1_000" convert differently per action, so they
## stay unshadowed), "" otherwise.
static func _clean_numeric_text(text: String) -> String:
	var s := text.strip_edges()
	var i := 0
	if i < s.length() and s[i] in "+-":
		i += 1
	var digits := 0
	while i < s.length() and s[i].is_valid_int():
		i += 1
		digits += 1
	if i < s.length() and s[i] == ".":
		i += 1
		while i < s.length() and s[i].is_valid_int():
			i += 1
			digits += 1
	if digits == 0:
		return ""
	if i < s.length() and s[i] in "eE":
		i += 1
		if i < s.length() and s[i] in "+-":
			i += 1
		var exp_digits := 0
		while i < s.length() and s[i].is_valid_int():
			i += 1
			exp_digits += 1
		if exp_digits == 0:
			return ""
	return s if i == s.length() else ""

## Largest input magnitude whose every intermediate
## provably stays under 2^62 (no wrap, no conversion
## overflow is possible), -1 when even zero inputs
## can overflow (constant arithmetic at the edge).
## Bound evaluation is monotone in the input
## magnitude, so binary search it once at prepare;
## per row only the input magnitude is measured.
static func _exact_safe_limit(ast: Dictionary) -> float:
	var threshold := 4611686018427387904.0
	if _exact_bound(ast, 0.0) >= threshold:
		return -1.0
	if _exact_bound(ast, 9223372036854775808.0) \
			< threshold:
		return INF
	var lo := 0.0
	var hi := 9223372036854775808.0
	for i in 80:
		var mid := (lo + hi) * 0.5
		if _exact_bound(ast, mid) < threshold:
			lo = mid
		else:
			hi = mid
	return lo

## Upper bound on |exact value| of every
## subexpression, given every name/leaf magnitude
## is at most m. Children bounds always count, so
## an observed operand (sign(n + 1)) is bounded too.
static func _exact_bound(node: Dictionary,
		m: float) -> float:
	match str(node.kind):
		"num":
			return 9223372036854775808.0 \
				if bool(node.get("big", false)) \
				else absf(float(node.value))
		"name":
			return m
		"leaf":
			var bound := m
			for judge in node.get("judge", []):
				bound = maxf(bound,
					_exact_bound(judge, m))
			return bound
		"unary":
			var inner := _exact_bound(node.args[0], m)
			return maxf(inner, 1.0) \
				if str(node.op) in ["not", "!"] \
				else inner
		"op":
			var op := str(node.op)
			var l := _exact_bound(node.args[0], m)
			var r := _exact_bound(node.args[1], m)
			var bound := maxf(l, r)
			match op:
				"+", "-":
					bound = maxf(bound, l + r)
				"*":
					bound = maxf(bound, l * r)
				"/":
					bound = INF if r == 0.0 \
						else maxf(bound, l / r)
				"**":
					bound = maxf(bound, pow(l, r))
				"<<":
					# No 63 cap on the count: 1 << 64
					# wrapped the count mod 64 and
					# stored 1, so a count that can
					# reach 64 must force the exact
					# walk, whose shadow is the true
					# (huge) product.
					bound = maxf(bound, l * pow(2.0, r))
				">>":
					# The result is bounded by l, but
					# a count past 63 wraps mod 64
					# (256 >> 64 stored 256): force
					# the exact walk whenever the
					# count can reach 64. A name count
					# caps the safe limit just under
					# 64, so small counts still skip.
					if r >= 64.0:
						bound = INF
				"&", "|", "^":
					bound = maxf(bound,
						bound * 2.0 + 2.0)
				"==", "!=", "<", ">", "<=", ">=", "in", "and", "or":
					bound = maxf(bound, 1.0)
			return bound
		"call":
			var arg_bounds: Array = []
			var bound := 0.0
			for arg in node.args:
				var ab := _exact_bound(arg, m)
				arg_bounds.append(ab)
				bound = maxf(bound, ab)
			var result := bound
			match str(node.name):
				"sign", "signi":
					result = 1.0
				"sqrt":
					result = sqrt(bound)
				"exp":
					result = exp(bound)
				"pow":
					result = pow(arg_bounds[0],
						arg_bounds[1])
				"snapped", "snappedi":
					result = arg_bounds[0] \
						+ arg_bounds[1]
				"wrapi", "wrapf":
					result = maxf(arg_bounds[1],
						arg_bounds[2])
				"fmod", "fposmod":
					result = arg_bounds[1]
			return maxf(bound, result)
	return m

## Exact taint evaluation of the shadow AST:
## [value, shadow, tainted, bad]. value is what the
## real execute computed (int arithmetic wraps),
## shadow is the float approximation of the exact
## mathematical value, tainted means the two disagree
## past float rounding — the stored int is a wrapped
## lie (n + 1 at int64-max: shadow 2^63, value
## int64-min) — and bad means a tainted value was
## OBSERVED: compared, logic/bitwise/shift/divided,
## passed to a call, or captured by a container /
## string / index (the leaf judge probes). Plain
## + - * and unary minus can cancel taint back into
## range (n + n - n at 2^62, -(n + 1) at int64-max),
## exactly as the float-shadow final comparison
## already allowed at the root; observation cannot.
## This is what the recorder threshold alone could
## not say: float(int64-max) and float(int64-max + 1)
## are both 2^63, so min(n, 5) and min(n + 1, 5) had
## identical judge values — here the first arg is
## untainted (shadow and value agree to rounding)
## and the second is tainted. Legit neighbours
## (min(n - 1, 5), clamp(n, 0, 5), sign(n), str(n),
## [n], (n - 1) > 0) stay untainted and write.
static func _exact_tainted(shadow: float,
		wrapped: int) -> bool:
	if is_nan(shadow):
		return false
	if is_inf(shadow):
		return true
	return absf(shadow - float(wrapped)) \
		> maxf(4096.0, absf(shadow) * 1e-12)

static func _exact_truthy(v: Variant) -> bool:
	if v is bool: return v
	if v is int or v is float: return v != 0
	if v is String or v is StringName:
		return not str(v).is_empty()
	if v is Array or v is Dictionary:
		return not v.is_empty()
	return v != null

## [ok, value, conversion_overflow] for an int-call
## argument: a float at/past 2^63 (float(int64-max)
## itself) wraps the conversion to int64-min, so
## mini(float(n), 5) at int64-max is an overflow
## escape, while mini(n, 5) with the int itself is
## legit. A clean integer string parses exactly.
static func _exact_to_int(v: Variant) -> Array:
	if v is int:
		return [true, v, false]
	if v is bool:
		return [true, 1 if v else 0, false]
	if v is float:
		if not is_finite(v) \
				or v >= 9223372036854775808.0 \
				or v < -9223372036854775808.0:
			return [true, 0, true]
		return [true, int(v), false]
	if v is String or v is StringName:
		var clean := _clean_numeric_text(str(v))
		if clean == "":
			return [false, 0, false]
		if clean.contains(".") or clean.contains("e") \
				or clean.contains("E"):
			return _exact_to_int(clean.to_float())
		var digits := clean.trim_prefix("+") \
			.trim_prefix("-").lstrip("0")
		var limit := "9223372036854775808" \
			if clean.begins_with("-") \
			else "9223372036854775807"
		if digits.length() > 19 or (digits.length() == 19
				and digits > limit):
			return [true, 0, true]
		return [true, clean.to_int(), false]
	return [false, 0, false]

static func _exact_to_float(v: Variant) -> Array:
	if v is int or v is float:
		return [true, float(v)]
	if v is bool:
		return [true, 1.0 if v else 0.0]
	if v is String or v is StringName:
		var clean := _clean_numeric_text(str(v))
		if clean != "":
			return [true, clean.to_float()]
	return [false, 0.0]

static func _exact_compare(op: String, l: Variant,
		r: Variant) -> bool:
	if (l is int or l is float) \
			and (r is int or r is float):
		match op:
			"==": return l == r
			"!=": return l != r
			">": return l > r
			">=": return l >= r
			"<": return l < r
			"<=": return l <= r
	if (l is String or l is StringName) \
			and (r is String or r is StringName):
		var ls := str(l)
		var rs := str(r)
		match op:
			"==": return ls == rs
			"!=": return ls != rs
			">": return ls > rs
			">=": return ls >= rs
			"<": return ls < rs
			"<=": return ls <= rs
	if l is bool and r is bool:
		return _exact_compare(op, 1 if l else 0,
			1 if r else 0)
	if op in ["==", "!="] and typeof(l) == typeof(r) \
			and (l == null or l is Vector2
			or l is Vector3 or l is Color):
		return (l == r) if op == "==" else (l != r)
	return op == "!="

static func _exact_in(l: Variant, r: Variant) -> bool:
	if r is String or r is StringName:
		return (l is String or l is StringName) \
			and str(r).contains(str(l))
	if r is Array:
		for item in r:
			if _exact_compare("==", l, item):
				return true
		return false
	if r is Dictionary:
		return (l is int or l is float or l is bool
			or l is String or l is StringName
			or l is Vector2 or l is Vector3
			or l is Color) and r.has(l)
	return false

static func _exact_eval(node: Dictionary, names: Array,
		inputs: Array, leaf_raw: Array) -> Array:
	match str(node.kind):
		"num":
			var big := bool(node.get("big", false))
			return [node.value,
				9223372036854775808.0 if big
					else float(node.value),
				big, false]
		"name":
			var at := names.find(str(node.name))
			if at < 0 or at >= inputs.size():
				return [null, 0.0, false, false]
			var v: Variant = inputs[at]
			return [v, float(v) if v is int or v is float
				else 0.0, false, false]
		"leaf":
			var li := int(node.index)
			var lv: Variant = leaf_raw[li] \
				if li >= 0 and li < leaf_raw.size() \
				else null
			var bad := false
			for judge in node.get("judge", []):
				var je := _exact_eval(judge, names,
					inputs, leaf_raw)
				if bool(je[2]) or bool(je[3]):
					bad = true
			return [lv, float(lv) if lv is int
				or lv is float else 0.0, false, bad]
		"unary":
			var inner := _exact_eval(node.args[0],
				names, inputs, leaf_raw)
			var op := str(node.op)
			if op in ["not", "!"]:
				return [not _exact_truthy(inner[0]), 0.0,
					false, bool(inner[3])
						or bool(inner[2])]
			if op == "+":
				return inner
			# Unary minus can cancel taint: -(n + 1)
			# at int64-max is exactly int64-min.
			if inner[0] is int:
				var wrapped: int = -int(inner[0])
				var shadow := -float(inner[1])
				return [wrapped, shadow,
					_exact_tainted(shadow, wrapped),
					bool(inner[3])]
			if inner[0] is float:
				return [-float(inner[0]),
					-float(inner[1]), false,
					bool(inner[3]) or bool(inner[2])]
			return [null, 0.0, false,
				bool(inner[3]) or bool(inner[2])]
		"op":
			return _exact_eval_op(node, names, inputs,
				leaf_raw)
		"call":
			return _exact_eval_call(node, names, inputs,
				leaf_raw)
	return [null, 0.0, false, false]

static func _exact_eval_op(node: Dictionary,
		names: Array, inputs: Array,
		leaf_raw: Array) -> Array:
	var op := str(node.op)
	var l := _exact_eval(node.args[0], names, inputs,
		leaf_raw)
	var r := _exact_eval(node.args[1], names, inputs,
		leaf_raw)
	var bad := bool(l[3]) or bool(r[3])
	var tainted_arg := bool(l[2]) or bool(r[2])
	if op in ["==", "!=", "<", ">", "<=", ">="]:
		return [_exact_compare(op, l[0], r[0]), 0.0,
			false, bad or tainted_arg]
	if op == "in":
		return [_exact_in(l[0], r[0]), 0.0, false,
			bad or tainted_arg]
	if op in ["and", "or"]:
		var lv := _exact_truthy(l[0])
		var rv := _exact_truthy(r[0])
		return [(lv and rv) if op == "and"
			else (lv or rv), 0.0, false,
			bad or tainted_arg]
	if op in ["&", "|", "^"]:
		if l[0] is int and r[0] is int:
			var bv: int = int(l[0]) & int(r[0]) \
				if op == "&" else int(l[0]) | int(r[0]) \
				if op == "|" else int(l[0]) ^ int(r[0])
			return [bv, float(bv), false,
				bad or tainted_arg]
		return [null, 0.0, false, bad or tainted_arg]
	if op in ["<<", ">>"]:
		# A negative shifted value executes through the
		# guard (GDScript shifts it fine); a negative
		# count refuses there by name, so it never
		# really executed.
		if l[0] is int and r[0] is int \
				and int(r[0]) >= 0:
			# Expression masks the count mod 64, so
			# 1 << 64 stored 1 and 256 >> 64 stored
			# 256. The shadow is the mathematical
			# result (huge for <<, 0 for >> past 63),
			# so the wrap taints like any other;
			# 0 << 64 / 0 >> 64 stay exact.
			var count := int(r[0])
			# A masked count is a wrong value already
			# observed, not a taint plain + can cancel:
			# (256 >> 64) + 1 stored 257 because the
			# shadow diff sat under the taint
			# tolerance. Zero shifted by anything is
			# still exactly zero.
			var masked := count >= 64 and int(l[0]) != 0
			if op == "<<":
				var wrapped: int = int(l[0]) \
					<< (count & 63)
				var shadow := float(l[1]) \
					* pow(2.0, float(count))
				return [wrapped, shadow,
					_exact_tainted(shadow, wrapped),
					bad or tainted_arg or masked]
			var shifted: int = int(l[0]) >> (count & 63)
			return [shifted,
				0.0 if count >= 64 else float(shifted),
				count >= 64 and shifted != 0,
				bad or tainted_arg or masked]
		return [null, 0.0, false, bad or tainted_arg]
	if op == "**":
		# x ** 0 is 1 whatever x wrapped to.
		if (r[0] is int or r[0] is float) \
				and float(r[0]) == 0.0 \
				and (l[0] is int or l[0] is float):
			return [1 if l[0] is int and r[0] is int
				else 1.0, 1.0, false, bad]
		if l[0] is int and r[0] is int \
				and int(r[0]) >= 0:
			var wrapped := 1
			var base := int(l[0])
			var exp_left := int(r[0])
			while exp_left > 0:
				if exp_left & 1:
					wrapped = wrapped * base
				exp_left >>= 1
				if exp_left > 0:
					base = base * base
			var shadow := pow(float(l[1]), float(r[1]))
			return [wrapped, shadow,
				_exact_tainted(shadow, wrapped),
				bad or tainted_arg]
		if (l[0] is int or l[0] is float) \
				and (r[0] is int or r[0] is float):
			var fv := pow(float(l[0]), float(r[0]))
			return [fv, fv, false, bad or tainted_arg]
		return [null, 0.0, false, bad or tainted_arg]
	if op in ["+", "-", "*"]:
		if l[0] is int and r[0] is int:
			var wrapped: int = int(l[0]) + int(r[0]) \
				if op == "+" else int(l[0]) - int(r[0]) \
				if op == "-" else int(l[0]) * int(r[0])
			var shadow := float(l[1]) + float(r[1]) \
				if op == "+" else float(l[1]) \
					- float(r[1]) if op == "-" \
				else float(l[1]) * float(r[1])
			return [wrapped, shadow,
				_exact_tainted(shadow, wrapped), bad]
		if (l[0] is int or l[0] is float) \
				and (r[0] is int or r[0] is float):
			# (n + 1) + 0.0 observes the wrap as a
			# float; float(n) + 1 does not.
			var fv := float(l[0]) + float(r[0]) \
				if op == "+" else float(l[0]) \
					- float(r[0]) if op == "-" \
				else float(l[0]) * float(r[0])
			return [fv, fv, false, bad or tainted_arg]
		# String/array concat and the like: the
		# operands ride leaf judges; a directly
		# tainted operand here was captured by it.
		return [null, 0.0, false, bad or tainted_arg]
	if op in ["/", "%"]:
		if l[0] is int and r[0] is int:
			if int(r[0]) == 0:
				return [null, 0.0, false, bad]
			if int(l[0]) == -9223372036854775807 - 1 \
					and int(r[0]) == -1:
				return [int(l[0]),
					9223372036854775808.0, true,
					true]
			var wrapped: int = int(l[0]) / int(r[0]) \
				if op == "/" else int(l[0]) % int(r[0])
			return [wrapped, float(wrapped), false,
				bad or tainted_arg]
		if (l[0] is int or l[0] is float) \
				and (r[0] is int or r[0] is float):
			var fv := float(l[0]) / float(r[0]) \
				if op == "/" else fmod(float(l[0]),
					float(r[0]))
			return [fv, fv, false, bad or tainted_arg]
		# "%" formatting captures its operand too.
		return [null, 0.0, false, bad or tainted_arg]
	return [null, 0.0, false, bad or tainted_arg]

static func _exact_eval_call(node: Dictionary,
		names: Array, inputs: Array,
		leaf_raw: Array) -> Array:
	var call_name := str(node.name)
	var args: Array = []
	var bad := false
	var tainted_arg := false
	for arg in node.args:
		var ev := _exact_eval(arg, names, inputs,
			leaf_raw)
		args.append(ev)
		bad = bad or bool(ev[3])
		tainted_arg = tainted_arg or bool(ev[2])
	# pow(x, 0) is 1 whatever x wrapped to, like **.
	if call_name == "pow" and args.size() == 2 \
			and (args[1][0] is int or args[1][0] is float) \
			and float(args[1][0]) == 0.0:
		tainted_arg = bool(args[1][2])
	if tainted_arg:
		bad = true
	if call_name in _SHADOW_INT_CALLS:
		return _exact_eval_int_call(call_name, args, bad)
	# Float / polymorphic calls.
	var vals: Array = []
	for ev in args:
		if ev[0] is int or ev[0] is float:
			vals.append(ev[0])
		elif call_name in ["float", "trunc"] \
				and bool(_exact_to_float(ev[0])[0]):
			vals.append(float(_exact_to_float(ev[0])[1]))
		else:
			return [null, 0.0, false, bad]
	match call_name:
		"float":
			var fv := float(vals[0]) \
				if vals[0] is float else float(args[0][1])
			return [fv, fv, false, bad]
		"trunc":
			var tv := signf(float(vals[0])) \
				* floorf(absf(float(vals[0])))
			return [tv, tv, false, bad]
		"abs":
			if vals[0] is int:
				var wrapped := absi(int(vals[0]))
				var shadow := absf(float(args[0][1]))
				return [wrapped, shadow,
					_exact_tainted(shadow, wrapped),
					bad]
			var av := absf(float(vals[0]))
			return [av, av, false, bad]
		"min", "max":
			var mv: Variant = vals[0]
			for v in vals:
				mv = min(mv, v) if call_name == "min" \
					else max(mv, v)
			return [mv, float(mv), false, bad]
		"clamp":
			var cv: Variant = clamp(vals[0], vals[1],
				vals[2])
			return [cv, float(cv), false, bad]
		"sign":
			if vals[0] is int:
				var sv := signi(int(vals[0]))
				return [sv, float(sv), false, bad]
			var sf := signf(float(vals[0]))
			return [sf, sf, false, bad]
		"floor", "round", "ceil":
			var rv := floorf(float(vals[0])) \
				if call_name == "floor" \
				else roundf(float(vals[0])) \
				if call_name == "round" \
				else ceilf(float(vals[0]))
			return [rv, rv, false, bad]
		"snapped":
			if vals[0] is int and vals[1] is int:
				var wrapped := snapped(int(vals[0]),
					int(vals[1]))
				var shadow := snappedf(
					float(args[0][1]),
					float(args[1][1]))
				return [wrapped, shadow,
					_exact_tainted(shadow, wrapped),
					bad]
			var nv := snappedf(float(vals[0]),
				float(vals[1]))
			return [nv, nv, false, bad]
		"wrapf":
			var wv := wrapf(float(vals[0]),
				float(vals[1]), float(vals[2]))
			return [wv, wv, false, bad]
		"pow":
			var pv := pow(float(vals[0]), float(vals[1]))
			return [pv, pv, false, bad]
		"sqrt":
			var qv := sqrt(float(vals[0]))
			return [qv, qv, false, bad]
		"exp":
			var ev2 := exp(float(vals[0]))
			return [ev2, ev2, false, bad]
		"log":
			var lv2 := log(float(vals[0]))
			return [lv2, lv2, false, bad]
		"fmod":
			var fv2 := fmod(float(vals[0]),
				float(vals[1]))
			return [fv2, fv2, false, bad]
		"fposmod":
			var fp := fposmod(float(vals[0]),
				float(vals[1]))
			return [fp, fp, false, bad]
	return [null, 0.0, false, bad]

static func _exact_eval_int_call(call_name: String,
		args: Array, bad: bool) -> Array:
	# floori/roundi/ceili/int/snappedi convert the
	# rounded result, so range-check that, not the
	# raw argument.
	if call_name in ["floori", "roundi", "ceili",
			"int", "snappedi"]:
		# int(int64-max) / floori(int64-max) are the
		# identity; their float spelling is 2^63 and
		# must not read as a conversion overflow.
		if call_name != "snappedi" \
				and args[0][0] is int:
			var iv0 := int(args[0][0])
			return [iv0, float(iv0), false, bad]
		var fv := _exact_to_float(args[0][0])
		if not bool(fv[0]):
			return [null, 0.0, false, bad]
		var rounded := float(fv[1])
		if call_name == "floori":
			rounded = floorf(rounded)
		elif call_name == "roundi":
			rounded = roundf(rounded)
		elif call_name == "ceili":
			rounded = ceilf(rounded)
		elif call_name == "int":
			rounded = signf(rounded) \
				* floorf(absf(rounded))
		elif call_name == "snappedi":
			var step := _exact_to_float(args[1][0])
			if not bool(step[0]):
				return [null, 0.0, false, bad]
			rounded = snappedf(rounded, float(step[1]))
		if not is_finite(rounded) \
				or rounded >= 9223372036854775808.0 \
				or rounded < -9223372036854775808.0:
			# int("9223372036854775807") is exact
			# even though its float spelling is
			# 2^63; the string path knows better.
			var exact_str := _exact_to_int(args[0][0])
			if call_name == "int" \
					and bool(exact_str[0]) \
					and not bool(exact_str[2]) \
					and (args[0][0] is String
					or args[0][0] is StringName):
				var sv := int(exact_str[1])
				return [sv, float(sv), false, bad]
			return [0, rounded, true, true]
		var iv := int(rounded)
		return [iv, float(iv), false, bad]
	var ints: Array = []
	for ev in args:
		var conv := _exact_to_int(ev[0])
		if not bool(conv[0]):
			return [null, 0.0, false, bad]
		if bool(conv[2]):
			bad = true
		ints.append(int(conv[1]))
	match call_name:
		"absi":
			var wrapped := absi(ints[0])
			var shadow := absf(float(args[0][1])) \
				if args[0][0] is int \
				else float(wrapped)
			return [wrapped, shadow,
				_exact_tainted(shadow, wrapped), bad]
		"mini":
			var mv := mini(ints[0], ints[1])
			return [mv, float(mv), false, bad]
		"maxi":
			var xv := maxi(ints[0], ints[1])
			return [xv, float(xv), false, bad]
		"clampi":
			var cv := clampi(ints[0], ints[1], ints[2])
			return [cv, float(cv), false, bad]
		"wrapi":
			if ints[2] <= ints[1]:
				return [null, 0.0, false, bad]
			var wv := wrapi(ints[0], ints[1], ints[2])
			return [wv, float(wv), false, bad]
		"signi":
			var sv := signi(ints[0])
			return [sv, float(sv), false, bad]
	return [null, 0.0, false, bad]

## Argument/result type of an AST node on this row:
## "int" / "float" / "other" (bool, string, container —
## those only reach arithmetic through a conversion
## call, whose own return type is known).
static func _shadow_ast_type(node: Dictionary, names: Array,
		inputs: Array, leaf_types: Array = []) -> String:
	match str(node.kind):
		"leaf":
			var li := int(node.index)
			return str(leaf_types[li]) \
				if li >= 0 and li < leaf_types.size() \
				else "other"
		"num":
			return str(node.type)
		"name":
			var at := names.find(str(node.name))
			if at < 0 or at >= inputs.size():
				return "other"
			var v: Variant = inputs[at]
			if v is int: return "int"
			if v is float: return "float"
			return "other"
		"unary":
			if str(node.op) in ["not", "!"]:
				return "other"
			return _shadow_ast_type(node.args[0], names, inputs, leaf_types)
		"op":
			if str(node.op) in ["<<", ">>"]:
				return "int"
			if str(node.op) in ["==", "!=", "<", ">",
					"<=", ">=", "in", "and", "or",
					"&&", "||"]:
				return "other"
			var lt := _shadow_ast_type(node.args[0], names, inputs, leaf_types)
			var rt := _shadow_ast_type(node.args[1], names, inputs, leaf_types)
			if lt == "int" and rt == "int":
				return "int"
			if lt == "float" or rt == "float":
				return "float"
			return "other"
		"call":
			var call_name := str(node.name)
			if call_name in _SHADOW_INT_CALLS:
				return "int"
			if call_name in ["abs", "min", "max", "clamp"]:
				var any_float := false
				for arg in node.args:
					var t := _shadow_ast_type(arg, names, inputs, leaf_types)
					if t == "float":
						any_float = true
					elif t != "int":
						return "other"
				return "float" if any_float else "int"
			return "float"
	return "other"

## Shadow text for an AST node; appends one site per
## recorder call ({args, always}) in generation order.
static func _shadow_gen(node: Dictionary,
		recorder_name: String, sites: Array,
		leaf_names: Array = []) -> String:
	match str(node.kind):
		"leaf":
			var out := str(leaf_names[int(node.index)])
			for judge_arg in node.get("judge", []):
				var site := sites.size()
				sites.append({"args": [judge_arg],
					"always": false})
				out = "(%s + %s.sjudge(%s, %d))" % [out,
					recorder_name,
					_shadow_gen(judge_arg, recorder_name,
						sites, leaf_names), site]
			return out
		"num":
			return str(node.shadow)
		"name":
			return str(node.name)
		"unary":
			var inner := _shadow_gen(node.args[0],
				recorder_name, sites, leaf_names)
			if str(node.op) == "-":
				return "(0.0 - %s)" % inner
			if str(node.op) in ["not", "!"]:
				return "((%s) * 0.0)" % inner
			return "(%s)" % inner
		"op":
			var op := str(node.op)
			if op in ["<<", ">>"]:
				var lhs := _shadow_gen(node.args[0],
					recorder_name, sites, leaf_names)
				var rhs := _shadow_gen(node.args[1],
					recorder_name, sites, leaf_names)
				# The count itself can wrap (1 << (n * 4)
				# read the masked wrapped count): judge
				# an int-typed count like any call arg.
				var site := sites.size()
				sites.append({"args": [node.args[1]],
					"always": false})
				var scale := "pow(2.0, %s.sfmod(%s, 64.0, %d))" \
					% [recorder_name, rhs, site]
				return "((%s) * %s)" % [lhs, scale] \
					if op == "<<" \
					else "floor((%s) / %s)" % [lhs, scale]
			var lhs2 := _shadow_gen(node.args[0],
				recorder_name, sites, leaf_names)
			var rhs2 := _shadow_gen(node.args[1],
				recorder_name, sites, leaf_names)
			if op in ["&", "|", "^", "==", "!=", "<",
					">", "<=", ">=", "in", "and",
					"or", "&&", "||"]:
				# Observation point: the exact evaluator
				# judges taint here; the float shadow
				# only needs both sides evaluated (for
				# recorder calls inside them) and a
				# numeric placeholder out.
				return "(((%s) * 0.0) + ((%s) * 0.0))" \
					% [lhs2, rhs2]
			return "((%s) %s (%s))" % [lhs2, op, rhs2]
		"call":
			var call_name := str(node.name)
			var method := str(_SHADOW_CALLS[call_name])
			var arg_texts: Array = []
			for arg in node.args:
				arg_texts.append(_shadow_gen(arg,
					recorder_name, sites, leaf_names))
			if call_name in ["min", "max"] \
					and node.args.size() > 2:
				# Fold to nested binary calls: Expression
				# min/max are variadic without bound, and
				# a fixed-arity recorder let the tail
				# arguments escape judging.
				var folded_args: Array = [node.args[0],
					node.args[1]]
				var site0 := sites.size()
				sites.append({"args": folded_args.duplicate(),
					"always": false})
				var out := "%s.%s(%s, %s, %d)" % [
					recorder_name, method, arg_texts[0],
					arg_texts[1], site0]
				for i in range(2, node.args.size()):
					var prev := {"kind": "call",
						"name": call_name,
						"args": folded_args.duplicate()}
					var site := sites.size()
					sites.append({"args": [prev, node.args[i]],
						"always": false})
					out = "%s.%s(%s, %s, %d)" % [
						recorder_name, method, out,
						arg_texts[i], site]
					folded_args.append(node.args[i])
				return out
			var site := sites.size()
			sites.append({"args": node.args,
				"always": call_name in _SHADOW_INT_CALLS})
			return "%s.%s(%s, %d)" % [recorder_name, method,
				", ".join(arg_texts), site]
	return "0.0"

# --- Shadow AST parser (expression subset) ---
# Anything outside the subset sets state.ok false and
# the formula stays unshadowed, exactly as the old
# shape scan left it.

static func _shadow_skip_ws(state: Dictionary) -> void:
	var text: String = state.text
	while int(state.pos) < text.length() \
			and text[int(state.pos)] in " \t\r\n\u000b\u000c":
		state.pos = int(state.pos) + 1

static func _shadow_peek(state: Dictionary) -> String:
	_shadow_skip_ws(state)
	var text: String = state.text
	return text[int(state.pos)] \
		if int(state.pos) < text.length() else ""

## Consume a word operator (and/or/not/in) at the
## cursor, word-boundary checked so a column named
## "inside" / "note" is never split.
static func _shadow_take_word(state: Dictionary,
		word: String) -> bool:
	_shadow_skip_ws(state)
	var text: String = state.text
	var pos := int(state.pos)
	if text.substr(pos, word.length()) != word:
		return false
	var after := pos + word.length()
	if after < text.length() and (text[after] \
			.is_valid_identifier()
			or text[after].is_valid_int()):
		return false
	state.pos = after
	return true

static func _shadow_take(state: Dictionary,
		token: String) -> bool:
	_shadow_skip_ws(state)
	var text: String = state.text
	var pos := int(state.pos)
	if text.substr(pos, token.length()) != token:
		return false
	# A lone & / | is bitwise; && / || are logic and
	# belong to their own levels.
	if token in ["&", "|"] and pos + 1 < text.length() \
			and text[pos + 1] == token:
		return false
	state.pos = pos + token.length()
	return true

## Full expression entry: comparisons, logic and bitwise ops would otherwise
## stop the parse short and leave the formula unshadowed, so (n * 2) > 0, (n
## + 1) & 1 and (n + 1 > 0) and true would store the wrapped value while n +
## 1 alone refuses. Precedence mirrors Expression: or < and < not <
## comparison/in < | < ^ < & < shift < add < mul < unary < **.
static func _shadow_parse_expr(state: Dictionary) -> Variant:
	var left: Variant = _shadow_parse_and(state)
	while bool(state.ok):
		var op := ""
		if _shadow_take_word(state, "or"):
			op = "or"
		elif _shadow_take(state, "||"):
			op = "or"
		else:
			break
		var right: Variant = _shadow_parse_and(state)
		if not bool(state.ok):
			return null
		left = {"kind": "op", "op": op,
			"args": [left, right]}
	return left

static func _shadow_parse_and(state: Dictionary) -> Variant:
	var left: Variant = _shadow_parse_not(state)
	while bool(state.ok):
		if _shadow_take_word(state, "and") \
				or _shadow_take(state, "&&"):
			var right: Variant = _shadow_parse_not(state)
			if not bool(state.ok):
				return null
			left = {"kind": "op", "op": "and",
				"args": [left, right]}
		else:
			break
	return left

static func _shadow_parse_not(state: Dictionary) -> Variant:
	if _shadow_take_word(state, "not"):
		var inner: Variant = _shadow_parse_not(state)
		if not bool(state.ok):
			return null
		return {"kind": "unary", "op": "not",
			"args": [inner]}
	return _shadow_parse_comparison(state)

static func _shadow_parse_comparison(
		state: Dictionary) -> Variant:
	var left: Variant = _shadow_parse_bitor(state)
	while bool(state.ok):
		var op := ""
		for cand in ["==", "!=", ">=", "<=", ">", "<"]:
			if _shadow_take(state, cand):
				op = cand
				break
		if op == "" and _shadow_take_word(state, "in"):
			op = "in"
		var negate := false
		if op == "":
			# "x not in y" is one comparison operator;
			# shadow it as not (x in y), the form the
			# guard rewrite executes.
			var save := int(state.pos)
			if _shadow_take_word(state, "not") \
					and _shadow_take_word(state, "in"):
				op = "in"
				negate = true
			else:
				state.pos = save
		if op == "":
			break
		var right: Variant = _shadow_parse_bitor(state)
		if not bool(state.ok):
			return null
		left = {"kind": "op", "op": op,
			"args": [left, right]}
		if negate:
			left = {"kind": "unary", "op": "not",
				"args": [left]}
	return left

static func _shadow_parse_bitor(state: Dictionary) -> Variant:
	var left: Variant = _shadow_parse_bitxor(state)
	while bool(state.ok) and _shadow_take(state, "|"):
		var right: Variant = _shadow_parse_bitxor(state)
		if not bool(state.ok):
			return null
		left = {"kind": "op", "op": "|",
			"args": [left, right]}
	return left

static func _shadow_parse_bitxor(state: Dictionary) -> Variant:
	var left: Variant = _shadow_parse_bitand(state)
	while bool(state.ok) and _shadow_take(state, "^"):
		var right: Variant = _shadow_parse_bitand(state)
		if not bool(state.ok):
			return null
		left = {"kind": "op", "op": "^",
			"args": [left, right]}
	return left

static func _shadow_parse_bitand(state: Dictionary) -> Variant:
	var left: Variant = _shadow_parse_shift(state)
	while bool(state.ok) and _shadow_take(state, "&"):
		var right: Variant = _shadow_parse_shift(state)
		if not bool(state.ok):
			return null
		left = {"kind": "op", "op": "&",
			"args": [left, right]}
	return left

static func _shadow_parse_shift(state: Dictionary) -> Variant:
	var left: Variant = _shadow_parse_add(state)
	while bool(state.ok):
		_shadow_skip_ws(state)
		var text: String = state.text
		var pos := int(state.pos)
		if pos + 1 < text.length() \
				and text.substr(pos, 2) in ["<<", ">>"]:
			var op := text.substr(pos, 2)
			state.pos = pos + 2
			var right: Variant = _shadow_parse_add(state)
			if not bool(state.ok):
				return null
			left = {"kind": "op", "op": op,
				"args": [left, right]}
		else:
			break
	return left

static func _shadow_parse_add(state: Dictionary) -> Variant:
	var left: Variant = _shadow_parse_mul(state)
	while bool(state.ok):
		var ch := _shadow_peek(state)
		if ch in ["+", "-"]:
			state.pos = int(state.pos) + 1
			var right: Variant = _shadow_parse_mul(state)
			if not bool(state.ok):
				return null
			left = {"kind": "op", "op": ch,
				"args": [left, right]}
		else:
			break
	return left

static func _shadow_parse_mul(state: Dictionary) -> Variant:
	var left: Variant = _shadow_parse_unary(state)
	while bool(state.ok):
		_shadow_skip_ws(state)
		var text: String = state.text
		var pos := int(state.pos)
		if pos >= text.length():
			break
		var ch := text[pos]
		if ch == "*" and pos + 1 < text.length() \
				and text[pos + 1] == "*":
			break  # ** binds in _shadow_parse_pow
		if ch in ["*", "/", "%"]:
			state.pos = pos + 1
			var right: Variant = _shadow_parse_unary(state)
			if not bool(state.ok):
				return null
			left = {"kind": "op", "op": ch,
				"args": [left, right]}
		else:
			break
	return left

static func _shadow_parse_pow(state: Dictionary) -> Variant:
	# ** binds tighter than unary minus on its left and
	# associates left in Expression (-n ** 2 is -(n ** 2),
	# 2 ** 3 ** 2 is 64): parsing it right-assoc over a
	# unary operand shadowed -n ** 2 as (-n) ** 2 and
	# false-refused the legit -2^62 at n = 2^31.
	var left: Variant = _shadow_parse_primary(state)
	if not bool(state.ok):
		return null
	while true:
		_shadow_skip_ws(state)
		var text: String = state.text
		var pos := int(state.pos)
		if pos + 1 >= text.length() \
				or text.substr(pos, 2) != "**":
			break
		state.pos = pos + 2
		var right: Variant = _shadow_parse_primary(state)
		if not bool(state.ok):
			return null
		left = {"kind": "op", "op": "**",
			"args": [left, right]}
	return left

static func _shadow_parse_unary(state: Dictionary) -> Variant:
	var ch := _shadow_peek(state)
	if ch == "!" and not _shadow_take(state, "!="):
		state.pos = int(state.pos) + 1
		var negated: Variant = _shadow_parse_unary(state)
		if not bool(state.ok):
			return null
		return {"kind": "unary", "op": "!",
			"args": [negated]}
	if ch in ["+", "-"]:
		state.pos = int(state.pos) + 1
		var inner: Variant = _shadow_parse_unary(state)
		if not bool(state.ok):
			return null
		return {"kind": "unary", "op": ch, "args": [inner]}
	return _shadow_parse_pow(state)

## End index (exclusive) of the balanced bracket span
## starting at `pos` (text[pos] in "([{", strings
## respected), or -1 when unbalanced / mismatched.
static func _shadow_span_end(text: String, pos: int) -> int:
	var stack: Array = []
	var i := pos
	while i < text.length():
		var ch := text[i]
		if ch == "\"" or ch == "'":
			var quote := ch
			i += 1
			while i < text.length():
				if text[i] == "\\": i += 1
				elif text[i] == quote: break
				i += 1
			i += 1
			continue
		if ch in "([{":
			stack.append(ch)
		elif ch in ")]}":
			if stack.is_empty():
				return -1
			var open_ch := str(stack[stack.size() - 1])
			if (open_ch == "(" and ch != ")") \
					or (open_ch == "[" and ch != "]") \
					or (open_ch == "{" and ch != "}"):
				return -1
			stack.remove_at(stack.size() - 1)
			if stack.is_empty():
				return i + 1
		i += 1
	return -1

## Top-level comma segments of text[from..to] as
## [start, end] pairs (brackets/strings respected).
static func _shadow_segments(text: String, from: int,
		to: int) -> Array:
	var out: Array = []
	var depth := 0
	var seg_start := from
	var i := from
	while i < to:
		var ch := text[i]
		if ch == "\"" or ch == "'":
			var quote := ch
			i += 1
			while i < to:
				if text[i] == "\\": i += 1
				elif text[i] == quote: break
				i += 1
		elif ch in "([{":
			depth += 1
		elif ch in ")]}":
			depth -= 1
		elif ch == "," and depth == 0:
			out.append([seg_start, i])
			seg_start = i + 1
		i += 1
	out.append([seg_start, to])
	return out

## Arithmetic AST for exactly text[from..to], or null
## when the segment is not plain arithmetic (a string,
## a comparison, a dict key...). Used for the judge
## probes inside a leaf: index expressions, call
## arguments and literal elements.
static func _shadow_parse_segment(state: Dictionary,
		from: int, to: int) -> Variant:
	var sub := {"text": state.text, "pos": from,
		"numbers": state.numbers, "ok": true,
		"names": state.names, "leaves": state.leaves,
		"bare": state.bare,
		"judge_missed": bool(state.get("judge_missed",
			false))}
	var ast: Variant = _shadow_parse_expr(sub)
	_shadow_skip_ws(sub)
	if bool(sub.judge_missed):
		state["judge_missed"] = true
	if not bool(sub.ok) or int(sub.pos) != to \
			or not (ast is Dictionary):
		return null
	return ast

## Judge-probe ASTs inside a leaf span: every index
## bracket's content, every call's arguments, and
## literal elements / dict values that parse as plain
## arithmetic. arr[n * 4], [n * 4][0] and
## {"k": n * 4}.k wrapped inside the leaf, where the
## leaf's own evaluated value looked plausible.
static func _shadow_leaf_judges(state: Dictionary,
		from: int, to: int) -> Array:
	var text: String = state.text
	var judges: Array = []
	var i := from
	while i < to:
		var ch := text[i]
		if ch == "\"" or ch == "'":
			var quote := ch
			i += 1
			while i < to:
				if text[i] == "\\": i += 1
				elif text[i] == quote: break
				i += 1
			i += 1
			continue
		if ch in "([{":
			var span_end := _shadow_span_end(text, i)
			if span_end < 0 or span_end > to:
				break
			for seg in _shadow_segments(text, i + 1,
					span_end - 1):
				var seg_from := int(seg[0])
				var seg_to := int(seg[1])
				# Dict element "k": value / slice
				# [a:b] — judge both halves ({n + 1: 5}
				# wrapped its key); a bare segment
				# judges whole.
				if ch in "[{":
					var depth := 0
					var j := seg_from
					while j < seg_to:
						var cj := text[j]
						if cj == "\"" or cj == "'":
							var q := cj
							j += 1
							while j < seg_to:
								if text[j] == "\\": j += 1
								elif text[j] == q: break
								j += 1
						elif cj in "([{":
							depth += 1
						elif cj in ")]}":
							depth -= 1
						elif cj == ":" and depth == 0:
							var key_from := seg_from
							var key_to := j
							while key_from < key_to \
									and text[key_from] \
									in " \t\r\n\u000b\u000c":
								key_from += 1
							while key_to > key_from \
									and text[key_to - 1] \
									in " \t\r\n\u000b\u000c":
								key_to -= 1
							if key_from < key_to:
								var key_ast: Variant = \
									_shadow_parse_segment(
										state, key_from,
										key_to)
								if key_ast is Dictionary:
									judges.append(key_ast)
								else:
									state["judge_missed"] \
										= true
							seg_from = j + 1
							break
						j += 1
				while seg_from < seg_to and text[seg_from] \
						in " \t\r\n\u000b\u000c":
					seg_from += 1
				while seg_to > seg_from and text[seg_to - 1] \
						in " \t\r\n\u000b\u000c":
					seg_to -= 1
				if seg_from >= seg_to:
					continue
				var ast: Variant = _shadow_parse_segment(
					state, seg_from, seg_to)
				if ast is Dictionary:
					judges.append(ast)
				else:
					# An unparseable segment may
					# hide arithmetic the exact
					# evaluator never sees: keep
					# the float-shadow backstop.
					state["judge_missed"] = true
			i = span_end
			continue
		i += 1
	return judges

## Register text[from..to] as an opaque leaf and return
## its AST node. The leaf evaluates exactly per row;
## arithmetic inside it rides judge probes.
static func _shadow_make_leaf(state: Dictionary,
		from: int, to: int) -> Dictionary:
	var leaves: Array = state.leaves
	leaves.append(str(state.text).substr(from, to - from))
	return {"kind": "leaf", "index": leaves.size() - 1,
		"judge": _shadow_leaf_judges(state, from, to)}

## Consume a postfix chain (.prop, .method(...), [...])
## starting at state.pos; returns the end position, or
## -1 when there is no postfix / it is malformed.
static func _shadow_postfix_end(state: Dictionary) -> int:
	var text: String = state.text
	var pos := int(state.pos)
	var end := -1
	while true:
		var save := pos
		while pos < text.length() \
				and text[pos] in " \t\r\n\u000b\u000c":
			pos += 1
		if pos < text.length() and text[pos] == "[":
			var span_end := _shadow_span_end(text, pos)
			if span_end < 0:
				return -1
			pos = span_end
			end = pos
			continue
		if pos < text.length() and text[pos] == "." \
				and pos + 1 < text.length() \
				and text[pos + 1].is_valid_identifier() \
				and not text[pos + 1].is_valid_int():
			pos += 1
			while pos < text.length() \
					and (text[pos].is_valid_identifier()
					or text[pos].is_valid_int()):
				pos += 1
			end = pos
			var call_at := pos
			while call_at < text.length() \
					and text[call_at] in " \t\r\n\u000b\u000c":
				call_at += 1
			if call_at < text.length() \
					and text[call_at] == "(":
				var span_end2 := _shadow_span_end(
					text, call_at)
				if span_end2 < 0:
					return -1
				pos = span_end2
				end = pos
			continue
		pos = save
		break
	if end >= 0:
		state.pos = end
	return end

static func _shadow_parse_primary(state: Dictionary) -> Variant:
	_shadow_skip_ws(state)
	var text: String = state.text
	var pos := int(state.pos)
	if pos >= text.length():
		state.ok = false
		return null
	var numbers: Dictionary = state.numbers
	if numbers.has(pos):
		var tok: Dictionary = numbers[pos]
		state.pos = int(tok.end)
		if _shadow_postfix_end(state) >= 0:
			state.ok = false
			return null
		# Exact value for the taint evaluator: the
		# shadow spelling is the exact decimal (int
		# literals respelled digits + ".0"), except
		# 9223372036854775808 — only legal unary-
		# negated as int64-min — which rides as
		# "big" with the wrapped value.
		var shadow_text := str(tok.shadow)
		var num_value: Variant
		var big := false
		if str(tok.kind) == "float":
			num_value = shadow_text.to_float()
		elif shadow_text == "9223372036854775808.0":
			num_value = -9223372036854775807 - 1
			big = true
		else:
			num_value = shadow_text.trim_suffix(".0") \
				.to_int()
		return {"kind": "num",
			"type": "float" if str(tok.kind) == "float"
				else "int",
			"shadow": shadow_text,
			"value": num_value, "big": big}
	var ch := text[pos]
	if ch == "(":
		state.pos = pos + 1
		var inner: Variant = _shadow_parse_expr(state)
		if bool(state.ok) and _shadow_peek(state) == ")":
			state.pos = int(state.pos) + 1
			if _shadow_postfix_end(state) >= 0:
				# (arr)[0] / ({"k": n}).k: the whole
				# span is a leaf; its interior rides
				# the judge probes.
				return _shadow_make_leaf(state, pos,
					int(state.pos))
			return inner
		# Not plain arithmetic inside (a comparison, a
		# string...): the parenthesised span is a leaf
		# when it stands as a primary, e.g.
		# [5, 0][int(n > 1)] + m * 4.
		var span_end := _shadow_span_end(text, pos)
		if span_end < 0:
			state.ok = false
			return null
		state.ok = true
		state.pos = span_end
		_shadow_postfix_end(state)
		return _shadow_make_leaf(state, pos, int(state.pos))
	if ch == "\"" or ch == "'":
		var i := pos + 1
		while i < text.length():
			if text[i] == "\\": i += 1
			elif text[i] == ch: break
			i += 1
		if i >= text.length():
			state.ok = false
			return null
		state.pos = i + 1
		_shadow_postfix_end(state)
		return _shadow_make_leaf(state, pos, int(state.pos))
	if ch in "[{":
		var span_end := _shadow_span_end(text, pos)
		if span_end < 0:
			state.ok = false
			return null
		state.pos = span_end
		_shadow_postfix_end(state)
		return _shadow_make_leaf(state, pos, int(state.pos))
	if ch.is_valid_identifier() and not ch.is_valid_int():
		var j := pos
		while j < text.length() \
				and (text[j].is_valid_identifier()
				or text[j].is_valid_int()):
			j += 1
		var word := text.substr(pos, j - pos)
		state.pos = j
		if _shadow_peek(state) == "(":
			if _SHADOW_CALLS.has(word):
				state.pos = int(state.pos) + 1
				var args: Array = []
				if _shadow_peek(state) != ")":
					while true:
						var arg: Variant = \
							_shadow_parse_expr(state)
						if not bool(state.ok):
							return null
						args.append(arg)
						if _shadow_peek(state) == ",":
							state.pos = int(state.pos) + 1
							continue
						break
				if _shadow_peek(state) != ")":
					state.ok = false
					return null
				state.pos = int(state.pos) + 1
				# Arity the real execute already
				# enforced; a mismatch only unshadows.
				var want := -1
				if word in ["clamp", "clampi", "wrapi",
						"wrapf"]:
					want = 3
				elif word in ["snapped", "snappedi", "pow",
						"fmod", "fposmod", "mini",
						"maxi"]:
					want = 2
				elif word in ["min", "max"]:
					want = -2  # at least 2
				else:
					want = 1
				if (want >= 0 and args.size() != want) \
						or (want == -2 and args.size() < 2):
					state.ok = false
					return null
				if _shadow_postfix_end(state) >= 0:
					return _shadow_make_leaf(state, pos,
						int(state.pos))
				return {"kind": "call", "name": word,
					"args": args}
			# Unknown call (str(), typeof(), a builtin
			# outside the recorder map): opaque leaf,
			# arguments ride judge probes.
			var call_end := _shadow_span_end(text,
				int(state.pos))
			if call_end < 0:
				state.ok = false
				return null
			state.pos = call_end
			_shadow_postfix_end(state)
			return _shadow_make_leaf(state, pos,
				int(state.pos))
		if _shadow_postfix_end(state) >= 0:
			return _shadow_make_leaf(state, pos,
				int(state.pos))
		if (state.names as Array).has(word):
			(state.bare as Array).append(word)
			return {"kind": "name", "name": word}
		# A constant (PI / TAU / true / null) or an
		# unknown name the real execute already judged:
		# leaf, so TAU + n * 4 is shadowed like n * 4.
		return _shadow_make_leaf(state, pos, j)
	state.ok = false
	return null

## String -> number conversion sites in a formula,
## prepared once: [{kind, exprs, span}] where kind is
## int/float (validate the converted text's spelling)
## or builtin (mini/clampi/... of a huge numeric string
## engine-ERRORs inside the conversion attempt).
## Expression's int() clamps int("999...") to int64-max
## with an engine ERROR, reads int("0x10") as 10,
## int("1e30") as 130, int("12abc") as 12 and
## float("inf") / float("abc") as 0 — all stored
## silently, where coerce() refuses the same spellings
## by name. Sites sort shortest-span first so an inner
## conversion is judged before an outer argument is
## evaluated to learn its text.
static func _formula_conversion_prepare(text: String,
		names: Array, types: Dictionary = {}) -> Array:
	var sites: Array = []
	var i := 0
	var n := text.length()
	while i < n:
		var ch := text[i]
		if ch == "\"" or ch == "'":
			var quote := ch
			i += 1
			while i < n:
				if text[i] == "\\": i += 1
				elif text[i] == quote: break
				i += 1
			i += 1
			continue
		if not (ch.is_valid_identifier()
				and not ch.is_valid_int()):
			i += 1
			continue
		var j := i
		while j < n and (text[j].is_valid_identifier()
				or text[j].is_valid_int()):
			j += 1
		var word := text.substr(i, j - i)
		var before := i - 1
		while before >= 0 and text[before] \
				in " \t\r\n\u000b\u000c":
			before -= 1
		var is_property := before >= 0 and text[before] == "."
		var after := j
		while after < n and text[after] \
				in " \t\r\n\u000b\u000c":
			after += 1
		if after < n and text[after] == "(":
			var span_end := _shadow_span_end(text, after)
			if span_end > 0:
				if is_property and word in _DANGER_METHODS:
					var recv2 := _conversion_receiver(
						text, before)
					if recv2[0] >= 0:
						var dargs: Array = [text.substr(
							int(recv2[0]),
							int(recv2[1]) - int(recv2[0]))]
						for seg in _shadow_segments(text,
								after + 1, span_end - 1):
							dargs.append(text.substr(
								int(seg[0]),
								int(seg[1]) - int(seg[0])))
						# "s.repeat()" segments to one empty
						# arg; a zero-arg call has none.
						if dargs.size() == 2 and str(
								dargs[1]).strip_edges() == "":
							dargs.resize(1)
						sites.append({
							"kind": "danger:format_method"
							if word == "format"
							else "danger:" + word,
							"args": dargs,
							"at": int(recv2[0]),
							"span": span_end - int(recv2[0])})
				elif is_property and word in ["to_int",
						"to_float"]:
					var recv := _conversion_receiver(
						text, before)
					if recv[0] >= 0:
						sites.append({
							"kind": "int" if word == "to_int"
								else "float",
							"args": [text.substr(
								int(recv[0]),
								int(recv[1])
									- int(recv[0]))],
							"span": span_end - int(recv[0])})
				elif not is_property and word in ["posmod",
						"type_string", "error_string",
						"Array", "bytes_to_var",
						"bytes_to_var_with_objects",
						"str_to_var", "var_to_bytes",
						"var_to_bytes_with_objects",
						"var_to_str", "instance_from_id",
						"type_convert", "hash",
					# Domain-clamped math: asin/acos past
					# +-1 and acosh below 1 silently clamp
					# to a bound, wrap with inverted bounds
					# stores the value unwrapped, and a
					# snapped step of 0 or less stores a
					# truncated/identity value, and a
					# pingpong length of 0 or less stores
					# 0 or a mirrored value - all
					# plausible-looking, none the answer.
					"asin", "acos", "acosh",
					"wrap", "wrapf", "wrapi",
					"snapped", "snappedi", "snappedf",
					"pingpong",
					# A negative move/rotate delta moves
					# away from the target, a negative
					# fposmod divisor returns a negative
					# "positive" modulo, and an empty
					# inverse_lerp/remap input range
					# stores +-inf/NaN (silently as text
					# through str()).
					"move_toward", "rotate_toward",
					"fposmod", "inverse_lerp",
					"remap",
					# atan2(0, 0) has no angle and
					# stores 0, smoothstep with
					# inverted/equal edges stores a
					# plausible 0.5/0, and a NaN
					# lerp/cubic/bezier weight
					# stores NaN components that
					# str() then writes as text.
					"atan2", "smoothstep", "lerp",
					"lerpf", "cubic_interpolate",
					"cubic_interpolate_angle",
					"bezier_interpolate",
					"bezier_derivative",
					# nearest_po2 past 2^62 (or NaN/INF)
					# wraps to int64-min, ease(x, NAN)
					# stores 0, a Quaternion/Basis axis
					# that is not normalized (or a
					# scaled/reflected Basis cast to
					# Quaternion) stores the identity
					# with an engine ERROR, and the
					# packed/int-vector constructors
					# wrap out-of-range elements the
					# typed append doors refuse.
					"nearest_po2", "ease",
					# step_decimals(NAN/INF/0) stored 0,
					# the same plausible answer a whole
					# step gives, beside the refused
					# snapped step of 0 or less.
					"step_decimals",
					# Plane() with a zero normal (or
					# collinear points) stored a
					# degenerate plane, and str() was
					# the text door every null/NaN/inf
					# leak walked through ("<null>",
					# "nan", "(inf, inf)").
					"Quaternion", "Basis", "Plane", "str",
					"PackedByteArray",
					"PackedInt32Array",
					"PackedFloat32Array",
					"Vector2i", "Vector3i", "Vector4i",
					"Rect2i"]:
					var pargs: Array = []
					for seg in _shadow_segments(text,
							after + 1, span_end - 1):
						pargs.append(text.substr(
							int(seg[0]),
							int(seg[1]) - int(seg[0])))
					sites.append({"kind": "danger:" + word,
						"args": pargs, "at": i,
						"span": span_end - i})
				elif not is_property and word in ["min",
						"max", "clamp", "clampf", "clampi",
						"minf", "maxf", "sign", "signf"]:
					# A NaN operand is silently ignored
					# unless it comes first (min(5, NAN)
					# stored 5, clamp(5, 0, NAN) stored
					# 5, sign(NAN) stored 0, while
					# min(NAN, 5) refused as non-finite):
					# judge the arguments per row like
					# posmod, so invalid math refuses by
					# name in every position.
					var nargs: Array = []
					for seg in _shadow_segments(text,
							after + 1, span_end - 1):
						nargs.append(text.substr(
							int(seg[0]),
							int(seg[1]) - int(seg[0])))
					sites.append({
						"kind": "danger:nan:" + word,
						"args": nargs,
						"span": span_end - i})
					if word == "clampi":
						# clampi also keeps its builtin site: a
						# huge numeric string argument logs an
						# engine ERROR inside the int conversion.
						sites.append({"kind": "builtin",
							"args": nargs,
							"span": span_end - i})
				elif not is_property and word in ["int",
						"float"]:
					sites.append({"kind": word,
						"args": [text.substr(after + 1,
							span_end - after - 2)],
						"span": span_end - i})
				elif not is_property and word \
						in _SHADOW_INT_CALLS:
					var arg_texts: Array = []
					for seg in _shadow_segments(text,
							after + 1, span_end - 1):
						arg_texts.append(text.substr(
							int(seg[0]),
							int(seg[1]) - int(seg[0])))
					sites.append({"kind": "builtin",
						"args": arg_texts,
						"span": span_end - i})
		i = j
	# %-format sites: "%10000000d" % 5 and
	# "%*d" % [10000000, 5] built the padded string
	# before the result cap, like repeat(100M) did. Every
	# % operator is a site (the LHS may be a cell holding
	# the format text); a numeric modulo judges clean
	# because its LHS is not a string.
	sites.append_array(_formula_format_sites(text))
	# Concatenation sites: (s + s) nested or chained
	# doubled a cell past every cap before the result
	# cap saw it (depth-8 doubling of a 10k cell built
	# 2.56M chars; a 31-term chain of a 50k cell built
	# 1.55M), and repeat+repeat did the same with two
	# individually-legal halves. Pairwise sites judge
	# each +; chain sites judge a same-depth a+b+c+...
	# sum the pairwise sites under-count. Only operands
	# that could hold text/an array become sites, so
	# plain numeric addition pays nothing per row.
	sites.append_array(_formula_concat_sites(text, types))
	# Quaternion * Vector3 (and the mirrored spelling)
	# with a non-normalized quaternion logged an engine
	# ERROR and stored the unrotated vector; the
	# operator has no call site, so judge the * itself
	# when an operand could hold a quaternion.
	sites.append_array(_formula_quat_mul_sites(text))
	# Repeated append_array growth: every site is judged
	# against the pre-execute state, so arr.append_array
	# (arr) written 22 times judged 2+2 twenty-two times
	# and then doubled the input copy 22 times in the
	# real execute (8.4M elements). Each append_array
	# site carries the call count (and whether a resize
	# site could seed it at the cap) so judgement bounds
	# the worst-case doubling, not the first step.
	var append_calls := 0
	var has_resize := false
	for site in sites:
		if str(site.kind) == "danger:append_array":
			append_calls += 1
		elif str(site.kind) == "danger:resize":
			has_resize = true
	for site in sites:
		if str(site.kind) == "danger:append_array":
			site["growth"] = append_calls
			site["seeded"] = has_resize
	# Impure calls inside a judged site: the
	# site pre-evaluates its receiver/arguments and the
	# real execute evaluates them again, so a mutating
	# or random subexpression could pass judgement with
	# one value and execute with another —
	# s.repeat(arr.pop_at(0)) judged 1 and built 20M
	# chars, posmod(arr.pop_at(0), arr.pop_at(0)) is
	# the engine-crash spelling behind a safe first
	# pair. Refuse by name instead of evaluating twice.
	# erase/merge return a value on some receivers
	# (String/Dictionary erase, Rect2 merge) and nothing
	# on others (Array erase, Dictionary merge), so the
	# void spelling cannot be named by method alone the
	# way _VOID_METHODS names append/sort. Mark the
	# erase/merge sites that sit inside a str() call:
	# their handler judges the receiver it already
	# evaluates, without running the mutating call in
	# judgement (a Dictionary erase judged that way
	# would flip its bool on the real execute, which
	# shares the judgement inputs). Outside str() the
	# mutation idiom ([tags.erase('x'), tags][1]) and
	# the value receivers keep working.
	var str_ranges: Array = []
	for site in sites:
		if str(site.kind) == "danger:str" \
				and site.has("at"):
			str_ranges.append([int(site.at),
				int(site.at) + int(site.span)])
	# insert/resize on an array return an Error code,
	# not the array: bare or directly inside str()
	# they stored 0 / "0" and the mutation was lost.
	# The idiom ([tags.insert(0, 'z'), tags][1]) keeps
	# working, so only the bare spelling (the whole
	# formula, parentheses aside) and the direct
	# str() argument are marked.
	for site in sites:
		if str(site.kind) in ["danger:insert",
				"danger:resize"] and site.has("at"):
			var outside := text.substr(0, int(site.at)) \
				+ text.substr(int(site.at)
					+ int(site.span))
			if outside.strip_edges().replace("(", "") \
					.replace(")", "").strip_edges() \
					== "":
				site["bare"] = true
	if not str_ranges.is_empty():
		for site in sites:
			if str(site.kind) in ["danger:erase",
					"danger:merge"] and site.has("at"):
				for r in str_ranges:
					if int(site.at) >= int(r[0]) \
							and int(site.at) \
							+ int(site.span) \
							<= int(r[1]):
						site["in_str"] = true
						break
	# A resize idiom anywhere inside str() that grows
	# a plain array pads it with nulls, and the str
	# site itself is dropped around the mutating call,
	# so str([tags.resize(4), tags][1]) stored
	# '["x", "y", <null>, <null>]' text. Mark every
	# resize site inside a str() range; its handler
	# judges the receiver/size it already evaluates
	# (shrinking, and packed/typed receivers that pad
	# with a default, keep storing).
	if not str_ranges.is_empty():
		for site in sites:
			if str(site.kind) == "danger:resize" \
					and site.has("at"):
				for r in str_ranges:
					if int(site.at) >= int(r[0]) \
							and int(site.at) \
								+ int(site.span) \
								<= int(r[1]):
						site["in_str_any"] = true
						break
	if not str_ranges.is_empty():
		for site in sites:
			if str(site.kind) in ["danger:insert",
					"danger:resize"] \
					and site.has("at"):
				for r in str_ranges:
					# Direct argument only: between
					# the str( and the call there is
					# nothing but space/parentheses,
					# so the idiom inside str() is
					# not marked.
					var between := text.substr(
						int(r[0]) + 4,
						int(site.at) - int(r[0]) - 4)
					if int(site.at) >= int(r[0]) \
							and int(site.at) \
								+ int(site.span) \
								<= int(r[1]) \
							and between \
								.strip_edges() \
								.replace("(", "") \
								.strip_edges() \
								== "":
						site["in_str"] = true
						break
	var kept_sites: Array = []
	for site in sites:
		var impure_found := ""
		for arg_text in site.args:
			var impure := _formula_impure_call(
				str(arg_text), true)
			if impure != "":
				impure_found = impure
				break
		if impure_found != "":
			# A concatenation operand that mutates is
			# not refused (arr.pop_at(0) + 1 was legal
			# before concat sites existed); its size
			# simply cannot be judged without running
			# it twice, so the site is dropped. The
			# growth such a call can seed is bounded
			# by its own judged site where it has one.
			if str(site.kind) in ["danger:concat",
						"danger:concat_chain",
						"danger:quat_mul"]:
				continue
			if str(site.kind) == "danger:str" \
					and impure_found \
						not in _VOID_METHODS:
				continue
			site["kind"] = "impure:" + impure_found
		kept_sites.append(site)
	sites = kept_sites
	sites.sort_custom(func(a: Dictionary,
			b: Dictionary) -> bool:
		return int(a.span) < int(b.span))
	for site in sites:
		var exprs: Array = []
		for arg_text in site.args:
			var expr := Expression.new()
			exprs.append(expr if expr.parse(
				str(arg_text).strip_edges(),
				PackedStringArray(names)) == OK else null)
		site["exprs"] = exprs
	return sites

## Could this operand hold text or an array (so a +
## beside it could allocate)? Bare names judge by
## column type; literals, indexing and known
## text/array-producing calls always could. Anything
## else (numeric literal/column/builtin) cannot, and
## its + stays unjudged and free per row.
static func _concat_operand_maybe(operand: String,
		types: Dictionary) -> bool:
	var t := operand.strip_edges()
	if t.is_empty():
		return false
	if t[0] == "\"" or t[0] == "'" or t[0] == "[":
		return true
	for word in _formula_words(t):
		if str(types.get(str(word), "")) in ["string",
				"stringname", "enum", "ref", "array",
				"struct", "texture", "scene", "resource",
				"curve", "gradient", "random_range"]:
			return true
	for marker in [".repeat(", ".join(", ".indent(",
			".lpad(", ".rpad(", ".pad_zeros(",
			".pad_decimals(", ".replace(", ".substr(",
			".left(", ".right(", ".erase(", ".insert(",
			".slice(", ".duplicate(", ".hex_encode(",
			".get_string_from_utf8(", ".format(",
			".to_upper(", ".to_lower(", ".capitalize(",
			".strip_edges(", ".dedent(", ".c_escape(",
			".json_escape(",
			".uri_encode(", ".xml_escape(", "str(",
			"String(", "var_to_str(", "type_string(",
			"Packed", "Array("]:
		if t.contains(marker):
			return true
	return t.contains("[") and not t.begins_with("{")

## One judged site per + with a text/array-capable
## operand, plus one per same-depth chain of 3+
## operands (a + b + c: pairwise sites see a+b and
## b+c, never the sum the execute builds).
static func _formula_concat_sites(text: String,
		types: Dictionary) -> Array:
	var sites: Array = []
	var plus_at: Array = []  # [index, depth]
	var depth := 0
	var i := 0
	var n := text.length()
	while i < n:
		var ch := text[i]
		if ch == "\"" or ch == "'":
			var quote := ch
			i += 1
			while i < n:
				if text[i] == "\\": i += 1
				elif text[i] == quote: break
				i += 1
			i += 1
			continue
		if ch in "([{":
			depth += 1
		elif ch in ")]}":
			depth = maxi(0, depth - 1)
		elif ch == "+":
			plus_at.append([i, depth])
		i += 1
	for entry in plus_at:
		var at := int(entry[0])
		var lhs := _conversion_receiver(text, at)
		var rhs_end := _format_rhs_end(text, at + 1)
		if lhs[0] < 0 or rhs_end <= at + 1:
			continue
		var lhs_text := text.substr(int(lhs[0]),
			int(lhs[1]) - int(lhs[0]))
		var rhs_text := text.substr(at + 1,
			rhs_end - at - 1)
		if _concat_operand_maybe(lhs_text, types) \
				or _concat_operand_maybe(rhs_text, types):
			sites.append({"kind": "danger:concat",
				"args": [lhs_text, rhs_text],
				"span": rhs_end - int(lhs[0])})
	# Chains: consecutive + at one depth with no comma
	# or comparison between them form one sum.
	var chain: Array = []
	var flush := func() -> void:
		if chain.size() < 2:
			return
		var first_at := int(chain[0][0])
		var last_at := int(chain[chain.size() - 1][0])
		var lhs := _conversion_receiver(text, first_at)
		var rhs_end := _format_rhs_end(text, last_at + 1)
		if lhs[0] < 0 or rhs_end <= last_at + 1:
			return
		var operands: Array = [text.substr(int(lhs[0]),
			int(lhs[1]) - int(lhs[0]))]
		for k in range(chain.size() - 1):
			operands.append(text.substr(
				int(chain[k][0]) + 1,
				int(chain[k + 1][0])
					- int(chain[k][0]) - 1))
		operands.append(text.substr(last_at + 1,
			rhs_end - last_at - 1))
		var maybe := false
		for operand in operands:
			if _concat_operand_maybe(str(operand), types):
				maybe = true
				break
		if maybe:
			sites.append({"kind": "danger:concat_chain",
				"args": operands,
				"span": rhs_end - int(lhs[0])})
	for entry in plus_at:
		if not chain.is_empty():
			var prev_at := int(chain[chain.size() - 1][0])
			var between := text.substr(prev_at + 1,
				int(entry[0]) - prev_at - 1)
			if int(entry[1]) != int(chain[0][1]) \
					or between.contains(",") \
					or between.contains("==") \
					or between.contains("!=") \
					or between.contains("<") \
					or between.contains(">"):
				flush.call()
				chain = []
		chain.append(entry)
	flush.call()
	return sites

## Could this operand hold a Quaternion (so a * beside
## it could be the rotation operator)? No column type
## holds one, so a quaternion is always built inside
## the formula: the constructor, a rotation-quaternion
## getter, or a slerp/inverse/normalized chain.
static func _quat_operand_maybe(operand: String) -> bool:
	for marker in ["Quaternion", "quaternion",
			".slerp(", ".slerpni(", ".inverse()",
			".normalized()"]:
		if operand.contains(marker):
			return true
	return false

## One judged site per * with a quaternion-capable
## operand (never **, which is power): args are the
## two operand primaries. The handler only refuses an
## actual non-normalized Quaternion beside a Vector3,
## so a Basis/Transform chain that merely shares a
## marker judges clean.
static func _formula_quat_mul_sites(text: String) -> Array:
	var sites: Array = []
	var i := 0
	var n := text.length()
	while i < n:
		var ch := text[i]
		if ch == "\"" or ch == "'":
			var quote := ch
			i += 1
			while i < n:
				if text[i] == "\\": i += 1
				elif text[i] == quote: break
				i += 1
			i += 1
			continue
		if ch == "*" and not (i + 1 < n
				and text[i + 1] == "*") \
				and not (i > 0 and text[i - 1] == "*"):
			var lhs := _conversion_receiver(text, i)
			var rhs_end := _format_rhs_end(text, i + 1)
			if lhs[0] >= 0 and rhs_end > i + 1:
				var lhs_text := text.substr(int(lhs[0]),
					int(lhs[1]) - int(lhs[0]))
				var rhs_text := text.substr(i + 1,
					rhs_end - i - 1)
				if _quat_operand_maybe(lhs_text) \
						or _quat_operand_maybe(rhs_text):
					sites.append({
						"kind": "danger:quat_mul",
						"args": [lhs_text, rhs_text],
						"span": rhs_end - int(lhs[0])})
		i += 1
	return sites

## [start, end] of the receiver primary ending just
## before the "." at `dot`, or [-1, -1].
static func _conversion_receiver(text: String,
		dot: int) -> Array:
	var end := dot
	while end > 0 and text[end - 1] \
			in " \t\r\n\u000b\u000c":
		end -= 1
	var pos := end
	while pos > 0:
		var ch := text[pos - 1]
		if ch in ")]}":
			var open_ch := "(" if ch == ")" \
				else "[" if ch == "]" else "{"
			var depth := 0
			var k := pos - 1
			var found := -1
			while k >= 0:
				if text[k] == ch:
					depth += 1
				elif text[k] == open_ch:
					depth -= 1
					if depth == 0:
						found = k
						break
				k -= 1
			if found < 0:
				return [-1, -1]
			pos = found
			# A call/index receiver keeps its head name:
			# s.to_utf8_buffer().resize(-1) and arr[0].resize(-1) would
			# otherwise extract "()" / "[0]", which would never evaluate, so
			# the site would be silently unjudged and the fallback would
			# store. Consume the identifier before the bracket; the dot-link
			# step below then continues over ".name". A plain parenthesised
			# receiver has no identifier there and is untouched.
			while pos > 0 and (text[pos - 1] \
					.is_valid_identifier()
					or text[pos - 1].is_valid_int()):
				pos -= 1
		elif ch == "\"" or ch == "'":
			var k := pos - 2
			while k >= 0 and text[k] != ch:
				k -= 1
			if k < 0:
				return [-1, -1]
			pos = k
		elif ch.is_valid_identifier() or ch.is_valid_int():
			while pos > 0 and (text[pos - 1] \
					.is_valid_identifier()
					or text[pos - 1].is_valid_int()):
				pos -= 1
		else:
			break
		# Continue over a ".name" / bracket link.
		var link := pos
		while link > 0 and text[link - 1] \
				in " \t\r\n\u000b\u000c":
			link -= 1
		if link > 0 and text[link - 1] == ".":
			pos = link - 1
			while pos > 0 and text[pos - 1] \
					in " \t\r\n\u000b\u000c":
				pos -= 1
			continue
		break
	return [pos, end] if pos < end else [-1, -1]

## Mutating / random method calls: evaluating one twice
## (judgement, then the real execute) can give two
## different values. push_back/push_front and the
## PackedByteArray encode_* family were missing here:
## [tags.push_back('z'), tags][1] stored three z's (the
## str judgement, the real execute and the overflow
## leaf each pushed into the shared input array).
## erase/insert/resize are ambiguous
## (pure on String, mutating on Array/Dictionary), so
## they only count inside a judged site, where a named
## refusal beats a bypass; the overflow shadow keeps
## judging formulas that use them on text.
const _IMPURE_METHODS := ["append", "append_array",
	"assign", "clear", "encode_double", "encode_float",
	"encode_half", "encode_s16", "encode_s32",
	"encode_s64", "encode_s8", "encode_u16",
	"encode_u32", "encode_u64", "encode_u8",
	"encode_var", "fill", "get_or_add",
	"make_read_only", "merge", "pick_random", "pop_at",
	"pop_back", "pop_front", "push_back", "push_front",
	"remove_at", "reverse", "set", "shuffle", "sort",
	"sort_custom"]
const _IMPURE_AMBIGUOUS := ["erase", "insert", "resize"]
## Impure methods that return nothing: str() of one
## stored the text "<null>". The str site is normally
## dropped around a mutating call (str(tags.pop_at(0))
## stores the popped value), but a void call has no
## value to write, so that spelling refuses by name.
## erase/merge are absent: both return a value on
## some receivers (String/Dictionary erase, Rect2
## merge) and nothing on others (Array erase,
## Dictionary merge), so they cannot be named here;
## their danger handlers refuse the void receiver
## when the call sits inside str() instead.
const _VOID_METHODS := ["append", "append_array",
	"assign", "clear", "encode_double", "encode_float",
	"encode_half", "encode_s16", "encode_s32",
	"encode_s64", "encode_s8", "encode_u16",
	"encode_u32", "encode_u64", "encode_u8",
	"encode_var", "fill", "make_read_only",
	"push_back", "push_front", "remove_at", "reverse",
	"set", "shuffle", "sort", "sort_custom"]
const _IMPURE_FUNCS := ["rand_from_seed", "randf",
	"randf_range", "randfn", "randi", "randi_range",
	"seed"]

## Name of the first impure call in text, "" when pure.
static func _formula_impure_call(text: String,
		ambiguous: bool) -> String:
	var i := 0
	var n := text.length()
	while i < n:
		var ch := text[i]
		if ch == "\"" or ch == "'":
			var quote := ch
			i += 1
			while i < n:
				if text[i] == "\\": i += 1
				elif text[i] == quote: break
				i += 1
			i += 1
			continue
		if not (ch.is_valid_identifier()
				and not ch.is_valid_int()):
			i += 1
			continue
		var j := i
		while j < n and (text[j].is_valid_identifier()
				or text[j].is_valid_int()):
			j += 1
		var word := text.substr(i, j - i)
		var before := i - 1
		while before >= 0 and text[before] \
				in " \t\r\n\u000b\u000c":
			before -= 1
		var after := j
		while after < n and text[after] \
				in " \t\r\n\u000b\u000c":
			after += 1
		if after < n and text[after] == "(":
			if before >= 0 and text[before] == ".":
				if word in _IMPURE_METHODS \
						or (ambiguous and word \
							in _IMPURE_AMBIGUOUS):
					return word
			elif word in _IMPURE_FUNCS:
				return word
		i = j
	return ""

## End index (exclusive) of the primary starting at or
## after `from` (literal / name / call / bracket span,
## plus any postfix chain), or -1.
static func _format_rhs_end(text: String,
		from: int) -> int:
	var n := text.length()
	var i := from
	while i < n and text[i] in " \t\r\n\u000b\u000c":
		i += 1
	if i >= n:
		return -1
	var ch := text[i]
	if ch in "+-":
		return _format_rhs_end(text, i + 1)
	if ch == "\"" or ch == "'":
		i += 1
		while i < n:
			if text[i] == "\\": i += 1
			elif text[i] == ch: break
			i += 1
		if i >= n:
			return -1
		i += 1
	elif ch in "([{":
		i = _shadow_span_end(text, i)
		if i < 0:
			return -1
	elif ch.is_valid_identifier() \
			or ch.is_valid_int() or ch == ".":
		while i < n and (text[i].is_valid_identifier()
				or text[i].is_valid_int()
				or text[i] == "."):
			# Stop a trailing "." that is not a
			# property link ("5.to_int" keeps its dot,
			# "n.5" is junk the parser names).
			if text[i] == "." and not (i + 1 < n
					and (text[i + 1] \
						.is_valid_identifier()
						or text[i + 1] \
							.is_valid_int())):
				break
			i += 1
	else:
		return -1
	# Postfix chain: [index] / .name / .name(args).
	while true:
		var save := i
		while i < n and text[i] in " \t\r\n\u000b\u000c":
			i += 1
		if i < n and text[i] == "[":
			var span_end := _shadow_span_end(text, i)
			if span_end < 0:
				return -1
			i = span_end
			continue
		if i < n and text[i] == "(":
			var span_end2 := _shadow_span_end(text, i)
			if span_end2 < 0:
				return -1
			i = span_end2
			continue
		if i < n and text[i] == "." and i + 1 < n \
				and text[i + 1].is_valid_identifier() \
				and not text[i + 1].is_valid_int():
			i += 1
			while i < n and (text[i] \
					.is_valid_identifier()
					or text[i].is_valid_int()):
				i += 1
			continue
		i = save
		break
	return i

## One judged site per % operator outside string
## literals: args are [LHS primary, RHS primary].
static func _formula_format_sites(text: String) -> Array:
	var sites: Array = []
	var i := 0
	var n := text.length()
	while i < n:
		var ch := text[i]
		if ch == "\"" or ch == "'":
			var quote := ch
			i += 1
			while i < n:
				if text[i] == "\\": i += 1
				elif text[i] == quote: break
				i += 1
			i += 1
			continue
		if ch == "%":
			var lhs := _conversion_receiver(text, i)
			var rhs_end := _format_rhs_end(text, i + 1)
			if lhs[0] >= 0 and rhs_end > i + 1:
				sites.append({"kind": "danger:format",
					"args": [text.substr(int(lhs[0]),
							int(lhs[1]) - int(lhs[0])),
						text.substr(i + 1,
							rhs_end - i - 1)],
					"span": rhs_end - int(lhs[0])})
		i += 1
	return sites

## Why converting this text with int()/float() would
## silently clamp, garble or engine-noise, "" when the
## spelling is clean and in range (the same spellings
## coerce() accepts for int/float cells).
static func _conversion_text_issue(raw: String,
		kind: String) -> String:
	var shown := raw if raw.length() <= 40 \
		else raw.substr(0, 37) + "..."
	if kind == "int":
		var t := raw.strip_edges()
		var digits := t.trim_prefix("+").trim_prefix("-")
		var clean := not digits.is_empty()
		for k in digits.length():
			if not digits[k].is_valid_int():
				clean = false
				break
		if not clean:
			return "int(\"%s\") does not read as a whole number; Expression would silently store a truncated value — fix the text or convert it as a float" % shown
		var mag := digits.lstrip("0")
		if mag.length() > 19 or (mag.length() == 19
				and mag > ("9223372036854775808"
					if t.begins_with("-")
					else "9223372036854775807")):
			return "int(\"%s\") is past the 64-bit integer range; it would clamp silently — write a smaller value" % shown
		return ""
	var clean_text := _clean_numeric_text(raw)
	if clean_text == "":
		return "float(\"%s\") does not read as a number; Expression would silently store 0 — fix the text" % shown
	# Magnitude without probing to_float (the probe
	# itself engine-WARNINGs past the exponent band).
	var mantissa := clean_text
	var exp_val := 0
	var e_at := maxi(mantissa.find("e"),
		mantissa.find("E"))
	if e_at >= 0:
		var exp_text := mantissa.substr(e_at + 1)
		mantissa = mantissa.substr(0, e_at)
		var exp_digits := exp_text.trim_prefix("+") \
			.trim_prefix("-").lstrip("0")
		exp_val = 1000000 if exp_digits.length() > 6 \
			else exp_text.to_int()
		if absi(exp_val) > 400:
			return "float(\"%s\") is outside the finite float range; it would become inf or 0 silently — respell it in range" % shown
	var int_digits := mantissa.trim_prefix("+") \
		.trim_prefix("-").split(".")[0].lstrip("0")
	var frac_digits := ""
	if mantissa.contains("."):
		frac_digits = mantissa.split(".")[1]
	var magnitude := 0
	if not int_digits.is_empty():
		magnitude = int_digits.length() - 1 + exp_val
	else:
		var zeros := 0
		while zeros < frac_digits.length() \
				and frac_digits[zeros] == "0":
			zeros += 1
		if zeros >= frac_digits.length():
			return ""  # exact zero, any exponent in band
		magnitude = -zeros - 1 + exp_val
	if magnitude > 308 or magnitude < -323:
		return "float(\"%s\") is outside the finite float range; it would become inf or 0 silently — respell it in range" % shown
	return ""

## Method calls whose bad arguments do not fail the
## Expression execute: Godot prints an engine ERROR and
## hands back a fallback ("" / 0 / the Error code 31),
## which then stored as if it were the answer —
## "ab".erase(-1) stored "", arr.resize(-1) stored 31,
## "ab".unicode_at(9) stored 0, posmod(5, 0) stored 0,
## [].pick_random() stored null. Worse, posmod at
## int64-min / -1 aborts the whole engine process
## (verified: exit 134), and repeat/lpad/pad_zeros/
## resize with a huge count allocate hundreds of MB
## before the result-size cap ever sees the value.
## These sites are judged per row before the real
## execute, exactly like the conversion sites: inner
## sites (smaller span) judge first, so evaluating an
## outer site's receiver/arguments cannot re-trigger
## the crash or the allocation it is checking for.
const _DANGER_METHODS := ["repeat", "erase",
	"unicode_at", "resize", "slice", "pick_random",
	"lpad", "rpad", "pad_zeros", "pad_decimals",
	# hex_to_int/bin_to_int clamp or garble to
	# 0, PackedByteArray decode_* out of bounds stores
	# 0, Array get/pop_at/remove_at/insert/front/back
	# out of bounds store null/31, String insert outside
	# the text drops or clamps, replace/join expansion
	# allocates past the result cap like repeat did.
	"hex_to_int", "bin_to_int", "get", "insert",
	"pop_at", "remove_at", "front", "back", "replace",
	"join", "append_array", "min", "max", "hex_decode",
	# Method clamp/sign bypassed the function-spelling
	# NaN + inverted-bounds guards (v.clamp(inverted)
	# stored a bound, Vector2(NAN, 1).sign() stored 0).
	"clamp", "sign", "snapped",
	# Method move_toward with a negative delta moves
	# away from the target; limit_length(-1) flips
	# the vector and limit_length(NAN) keeps it.
	"move_toward", "limit_length",
	# bounce/reflect/slide with a non-normalized normal
	# stored (0, 0) with an engine ERROR.
	"bounce", "reflect", "slide",
	# angle_to/signed_angle_to with a zero vector
	# stores 0 (the axis-less signed angle stores the
	# unsigned one), inverse/affine_inverse of a
	# singular Basis/Transform or a non-normalized
	# Quaternion stores a plausible fallback with an
	# engine ERROR, Quaternion/Plane normalized() of
	# a zero value stores NaN / a zero normal, and
	# Quaternion slerp with a non-normalized end
	# stores the start with an engine ERROR.
	"angle_to", "signed_angle_to", "inverse",
	"affine_inverse", "normalized", "slerp",
	# project onto a zero vector stores NaN, a Plane
	# with a non-normalized normal projects/measures
	# to the wrong place, rotated/rotated_local with a
	# non-normalized axis and looking_at its own origin
	# (or a zero/colinear up) store the unrotated value
	# with an engine error, slerpni and Basis.slerp
	# bypassed the slerp guard, snappedf/snappedi
	# method spellings bypassed the snapped step guard,
	# Transform inverse() of a scaled/singular basis
	# silently stores a non-inverse (it assumes an
	# orthonormal basis; affine_inverse is the general
	# one), orthonormalized/get_rotation_quaternion of
	# a singular Basis store a zero/identity fallback,
	# and Quaternion angle_to/get_angle/get_axis of a
	# non-normalized quaternion store pi / a non-unit
	# axis.
	"project", "rotated", "rotated_local",
	"looking_at", "slerpni", "snappedf", "snappedi",
	"orthonormalized", "get_rotation_quaternion",
	"get_angle", "get_axis", "distance_to",
	# Zero-direction angle()/angle_to_point()/
	# direction_to() store 0 / the zero vector, and
	# NaN weights/angles/components leak through
	# lerp/cubic/bezier/interpolate_with/rotated and
	# the component-wise abs/floor/ceil/round and
	# Color darkened/lightened/blend/inverted calls
	# as "nan" text through str() (a direct vector
	# cell refuses non-finite, the text door did not);
	# Color(NAN, ..).to_html() silently stores black.
	"angle", "angle_to_point", "direction_to",
	"lerp", "cubic_interpolate", "bezier_interpolate",
	"interpolate_with", "darkened", "lightened",
	"blend", "inverted", "abs", "floor", "ceil",
	"round", "to_html",
	# grow past zero stored a negative size, and the
	# Color integer-packing doors stored a plausible
	# black/alpha-only value for a non-finite color,
	# exactly like to_html did.
	"grow", "grow_individual", "grow_side",
	"to_rgba32", "to_argb32", "to_abgr32", "to_rgba64",
	# Escape/encode calls double their input when the escape
	# character itself is escaped (json_escape/c_escape of a
	# quote or backslash, hex_encode of bytes), so a chain of
	# them grew a one-character cell exponentially past every
	# cap before the result-size check saw it.
	"json_escape", "c_escape", "hex_encode",
	"indent", "decompress", "decompress_dynamic",
	"compress", "get_string_from_utf8",
	"get_string_from_utf16", "get_string_from_utf32",
	"to_ascii_buffer", "encode_u8", "encode_s8",
	"encode_u16", "encode_s16", "encode_half",
	"encode_u32", "encode_s32", "encode_float",
	"encode_u64", "encode_s64", "encode_double",
	"format", "hash", "duplicate", "set", "append",
	"push_back", "push_front", "fill", "assign",
	# get_area/get_volume of a negative size stored a
	# negative (or, two negatives, positive) measure.
	# pop_back/pop_front on an empty array and
	# get_or_add of a missing key with no (or a null /
	# non-finite) default return null/NaN, which str()
	# then wrote as "<null>"/"nan" text — the str site
	# is dropped around mutating calls, so these judge
	# their own receiver. Rect2/Rect2i/AABB merge /
	# encloses / intersects / has_point with a
	# negative size log an engine ERROR and store a
	# plausible answer, intersection stores a zero
	# rect, and expand/has_point of a NaN point store
	# the unchanged rect / true.
	"pop_back", "pop_front", "get_or_add",
	"merge", "encloses", "intersects", "intersection",
	"has_point", "expand", "get_area", "get_volume",
	# get_slice with a negative index or an empty delimiter stored ""
	# (get_slice_count("") stored 0, get_slicec with a negative codepoint
	# stored the whole text): a Python-trained user writing get_slice("/",
	# -1) for the last part got empty text with no error.
	"get_slice", "get_slice_count", "get_slicec",
	# split_floats("") would store only the first number and a non-numeric
	# part would store 0.0, beside the refused float("a"); substr(-1) /
	# substr(0, -2) would store empty text where a Python-trained user reads
	# from the end / drops from the end.
	"split_floats", "substr",
	# The scalar-bounds clamp spellings bypassed the
	# clamp guard (pos.clampf(5.0, 2.0) stored the
	# bound (5, 5), clampf(NAN, 2.0) stored (2, 2));
	# count("")/countn("") stored 0 beside the
	# refused get_slice_count(""); Array.find with a
	# negative from stored -1 where the String and
	# packed spellings read it from the end.
	"clampf", "clampi", "count", "countn", "find",
	# The rest of the empty-needle family stored the
	# same silent answer count("") did: find("") /
	# rfind("") stored -1, contains("") stored false
	# (where query contains "" refuses and Python
	# reads True), replace("", x) stored the text
	# unchanged. A needle column that came up empty
	# for a row pinned that row to a plausible wrong
	# answer with no error.
	"findn", "rfind", "rfindn", "contains",
	"containsn", "replacen",
	"encode_var", "decode_u8", "decode_s8", "decode_u16",
	"decode_s16", "decode_half", "decode_u32",
	"decode_s32", "decode_float", "decode_u64",
	"decode_s64", "decode_double", "decode_var",
	"decode_var_size",
	# AABB.get_endpoint outside 0..7 stored the origin
	# corner, Basis/Quaternion.get_euler with an order
	# outside 0..5 stored (0, 0, 0) beside the refused
	# Basis.from_euler order, and PackedByteArray
	# to_*_array of a byte count that is not a whole
	# number of elements stored [] - all with engine
	# ERRORs, all as success.
	"get_endpoint", "get_euler", "to_int32_array",
	"to_int64_array", "to_float32_array",
	"to_float64_array", "to_vector2_array",
	"to_vector3_array", "to_vector4_array",
	"to_color_array"]
const _BYTE_ARRAY_ELEM_SIZES := {
	"to_int32_array": 4, "to_int64_array": 8,
	"to_float32_array": 4, "to_float64_array": 8,
	"to_vector2_array": 8, "to_vector3_array": 12,
	"to_vector4_array": 16, "to_color_array": 16}
const _DECODE_SIZES := {"decode_u8": 1, "decode_s8": 1,
	"decode_u16": 2, "decode_s16": 2, "decode_half": 2,
	"decode_u32": 4, "decode_s32": 4,
	"decode_float": 4, "decode_u64": 8,
	"decode_s64": 8, "decode_double": 8,
	"decode_var": 1, "decode_var_size": 1}
## Intermediate allocation cap for one call: the final
## result cap is 100000, but a subexpression may
## legitimately build more than it keeps
## (s.repeat(50000).length()); a million is generous
## headroom without the 100M-element stall.
const _DANGER_ALLOC_CAP := 1000000

## int value of a numeric argument, clamped far past
## every cap instead of wrapping int(1e30); null when
## the value is not a finite number (the real execute
## then fails by name on its own).
static func _danger_int(v: Variant) -> Variant:
	if v is int:
		return v
	if v is float and is_finite(v):
		if v > 4.0e18: return 4000000000000000000
		if v < -4.0e18: return -4000000000000000000
		return int(v)
	return null

static func _danger_is_packed(v: Variant) -> bool:
	return typeof(v) in [TYPE_PACKED_BYTE_ARRAY,
		TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY,
		TYPE_PACKED_FLOAT32_ARRAY,
		TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY,
		TYPE_PACKED_VECTOR2_ARRAY,
		TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_COLOR_ARRAY,
		TYPE_PACKED_VECTOR4_ARRAY]

## A NaN hiding in a component counts like a scalar NaN:
## clamp(v, Vector2(NAN, 0), ...) stored the cell
## unchanged and Vector2(NAN, 1).sign() stored (0, 1),
## where the scalar spellings refuse by name.
static func _has_nan(v: Variant) -> bool:
	if v is float:
		return is_nan(v)
	if v is Vector2:
		return is_nan(v.x) or is_nan(v.y)
	if v is Vector3:
		return is_nan(v.x) or is_nan(v.y) or is_nan(v.z)
	if v is Vector4:
		return is_nan(v.x) or is_nan(v.y) or is_nan(v.z) \
			or is_nan(v.w)
	if v is Color:
		return is_nan(v.r) or is_nan(v.g) or is_nan(v.b) \
			or is_nan(v.a)
	if v is Quaternion:
		return is_nan(v.x) or is_nan(v.y) or is_nan(v.z) \
			or is_nan(v.w)
	if v is Plane:
		return _has_nan(v.normal) or is_nan(v.d)
	return false

static func _nan_issue(call_name: String, vals: Array) -> String:
	for v in vals:
		if _has_nan(v):
			return "%s() got a NaN argument; Expression would silently ignore it and store a plausible-looking result — check for invalid math (sqrt of a negative, 0.0 / 0.0)" % call_name
	return ""

## Why writing this value as text must not execute, ""
## when it writes cleanly: a null anywhere inside
## writes "<null>" and a non-finite component writes
## "nan"/"inf" — the text door every producing call
## was guarded against one by one (intersects_ray
## missing, {}.get() missing, Vector2 / 0, NAN + 1).
## A literal string "nan" is text the user wrote and
## passes. Iterative with a visit budget, so a cyclic
## or shared-DAG value terminates.
static func _text_leak_issue(v: Variant,
		what: String, null_text: String = "<null>") -> String:
	var stack: Array = [v]
	var budget := 100000
	while not stack.is_empty():
		budget -= 1
		if budget < 0:
			return ""
		var cur: Variant = stack.pop_back()
		if cur == null:
			return "%s would store \"%s\" text; the value is null (a missing key, a ray that hit nothing) - check it before writing it as text" % [what, null_text]
		if cur is float and not is_finite(cur):
			return "%s would store \"%s\" text; the value is not finite - check for invalid math (sqrt of a negative, 0.0 / 0.0)" % [what, "nan" if is_nan(cur) else "inf"]
		if cur is Vector2 or cur is Vector3 \
				or cur is Vector4 or cur is Color \
				or cur is Quaternion:
			var comps: Array = [cur.x, cur.y] \
				if cur is Vector2 else \
				[cur.x, cur.y, cur.z] \
				if cur is Vector3 else \
				[cur.x, cur.y, cur.z, cur.w] \
				if cur is Vector4 or cur is Quaternion \
				else [cur.r, cur.g, cur.b, cur.a]
			for c in comps:
				stack.append(c)
		elif cur is Plane:
			stack.append(cur.normal)
			stack.append(cur.d)
		elif cur is Rect2:
			stack.append(cur.position)
			stack.append(cur.size)
		elif cur is AABB:
			stack.append(cur.position)
			stack.append(cur.size)
		elif cur is Basis:
			stack.append_array([cur.x, cur.y, cur.z])
		elif cur is Transform2D:
			stack.append_array([cur.x, cur.y, cur.origin])
		elif cur is Transform3D:
			stack.append(cur.basis)
			stack.append(cur.origin)
		elif cur is Array:
			for item in cur:
				stack.append(item)
		elif cur is Dictionary:
			for key in cur:
				stack.append(key)
				stack.append(cur[key])
		elif typeof(cur) in [TYPE_PACKED_FLOAT32_ARRAY,
				TYPE_PACKED_FLOAT64_ARRAY,
				TYPE_PACKED_VECTOR2_ARRAY,
				TYPE_PACKED_VECTOR3_ARRAY,
				TYPE_PACKED_VECTOR4_ARRAY,
				TYPE_PACKED_COLOR_ARRAY]:
			for item in cur:
				stack.append(item)
	return ""

## Why this Rect2/Rect2i/AABB must not enter a
## merge/encloses/intersects/intersection/has_point/
## expand call, "" when its size is usable: a
## negative size logs "size is negative, this is not
## supported" and the method stores a plausible
## answer anyway (encloses of a negative rect stored
## true, merge stored a smaller rect), and a
## non-finite size compares false everywhere.
static func _rect_size_issue(v: Variant,
		kind: String) -> String:
	var comps: Array = []
	if v is Rect2 or v is Rect2i:
		comps = [v.size.x, v.size.y]
	elif v is AABB:
		comps = [v.size.x, v.size.y, v.size.z]
	else:
		return ""
	for c in comps:
		if c is float and not is_finite(c):
			return "%s() size %s is not finite; Expression would silently store a plausible-looking result - check the size" % [kind, str(v.size)]
		if float(c) < 0.0:
			return "%s() size %s is negative, which Godot does not support here; Expression would store a plausible-looking result with an engine error - call abs() on it first" % [kind, str(v.size)]
	return ""

## Inverted clamp bounds are undefined and the spellings
## disagree (clamp(10, 20, 5) stored 5, clampf/clampi
## stored 20, v.clamp(...) stored a bound, c.clamp(...)
## a mixed bound): a typo'd clamp(hp, 100, 0) pinned
## every row to a bound with no error. Refuse by name,
## per row, function and method spelling alike.
static func _clamp_bounds_issue(call_name: String,
		lo: Variant, hi: Variant) -> String:
	var inverted := false
	if (lo is int or lo is float) \
			and (hi is int or hi is float):
		inverted = lo > hi if lo is int \
			and hi is int else float(lo) > float(hi)
	elif typeof(lo) == typeof(hi) and lo is Vector2:
		inverted = lo.x > hi.x or lo.y > hi.y
	elif typeof(lo) == typeof(hi) and lo is Vector3:
		inverted = lo.x > hi.x or lo.y > hi.y \
			or lo.z > hi.z
	elif typeof(lo) == typeof(hi) and lo is Vector4:
		inverted = lo.x > hi.x or lo.y > hi.y \
			or lo.z > hi.z or lo.w > hi.w
	elif typeof(lo) == typeof(hi) and lo is Vector2i:
		inverted = lo.x > hi.x or lo.y > hi.y
	elif typeof(lo) == typeof(hi) and lo is Vector3i:
		inverted = lo.x > hi.x or lo.y > hi.y \
			or lo.z > hi.z
	elif typeof(lo) == typeof(hi) and lo is Vector4i:
		inverted = lo.x > hi.x or lo.y > hi.y \
			or lo.z > hi.z or lo.w > hi.w
	elif typeof(lo) == typeof(hi) and lo is Color:
		inverted = lo.r > hi.r or lo.g > hi.g \
			or lo.b > hi.b or lo.a > hi.a
	if inverted:
		return "%s() bounds are inverted (min %s is past max %s); Expression would silently store a bound — swap them" % [call_name, str(lo), str(hi)]
	return ""

## Text search window outside the text: a negative
## from reads from the end inside the text (find("l",
## -1) starts at the last character), but past the
## start it silently stored -1 / 0 (find("l", -99),
## count("l", -99) on a 5-character name), rfind from
## at/past the end stored -1 where the Array spelling
## clamps and finds it (name.rfind("a", 5) on "Alpha"
## stored -1, tags.rfind("x", 99) found x), and
## count's to is an end position (0 = whole text), so
## a negative or inverted to stored 0. A from/to
## column that drifted out of range pinned the row to
## a plausible not-found. find/count from at/past the
## end keep storing (-1 / 0 is the true answer, like
## Array.find), as do rfind's -1 whole-text sentinel
## and every in-text from-end spelling.
static func _search_window_issue(kind: String,
		recv: Variant, args: Array) -> String:
	if not (recv is String or recv is StringName) \
			or args.size() < 2:
		return ""
	var text_len := str(recv).length()
	var from_at = _danger_int(args[1])
	if from_at == null:
		return ""
	var from_i := int(from_at)
	# count's from does not read from the end at all:
	# every negative from stored 0, even -1.
	if kind in ["count", "countn"] and from_i < 0:
		return "%s() from %d is negative; Expression would silently store 0 - a negative from does not read from the end here, use 0 or more" % [kind, from_i]
	if from_i < -maxi(text_len, 1):
		return "%s() from %d starts before this %d-character text; Expression would silently store %s - check the position" % [kind, from_i, text_len, "0" if kind in ["count", "countn"] else "-1"]
	if kind in ["rfind", "rfindn"] and text_len > 0 \
			and from_i >= text_len:
		return "%s() from %d is at or past the end of this %d-character text; Expression would silently store -1 where the array spelling clamps and finds it - use a from inside the text, or -1 for the whole text" % [kind, from_i, text_len]
	if kind in ["count", "countn"] and args.size() >= 3:
		var to_at = _danger_int(args[2])
		if to_at == null:
			return ""
		var to_i := int(to_at)
		if to_i < 0:
			return "%s() to %d is negative; Expression would silently store 0 - to is an end position, and 0 means the whole text" % [kind, to_i]
		if to_i != 0 and from_i > to_i:
			return "%s() window from %d to %d is inverted; Expression would silently store 0 - swap them, or pass to as 0 for the whole text" % [kind, from_i, to_i]
	return ""

## Why this danger site must not execute, "" when it is
## safe (or not the shape it names — wrong receiver /
## argument types fail the real execute by name).
## vals[0] is the receiver, except posmod whose vals
## are its two arguments.
static func _danger_issue(kind: String,
		vals: Array, growth: int = 1,
		seeded: bool = false,
		in_str: bool = false,
		bare: bool = false,
		in_str_any: bool = false) -> String:
	if kind.begins_with("nan:"):
		var nan_msg := _nan_issue(kind.substr(4), vals)
		if nan_msg != "":
			return nan_msg
		if kind.substr(4) in ["clamp", "clampf", "clampi"] \
				and vals.size() == 3:
			return _clamp_bounds_issue(kind.substr(4),
				vals[1], vals[2])
		return ""
	if kind == "str":
		for v in vals:
			var leak := _text_leak_issue(v, "str()")
			if leak != "":
				return leak
		return ""
	if kind == "quat_mul":
		if vals.size() != 2:
			return ""
		for pair in [[vals[0], vals[1]],
				[vals[1], vals[0]]]:
			if pair[0] is Quaternion \
					and pair[1] is Vector3 \
					and not (pair[0] as Quaternion) \
						.is_normalized():
				return "quaternion %s is not normalized; rotating a vector with it would store the unrotated vector with an engine error - normalize it first" % str(pair[0])
		return ""
	if kind == "Plane":
		# Plane(normal, d), Plane(normal, point) and
		# Plane(a, b, c): a zero normal (collinear
		# points included) is a degenerate plane every
		# later distance/project call refuses or
		# mis-measures. A non-unit normal is a defined
		# Godot value (normalized() fixes it) and stores.
		var normal := Vector3.ZERO
		var has_normal := false
		if vals.size() == 2 and vals[0] is Vector3 \
				and (vals[1] is int or vals[1] is float):
			normal = vals[0]
			has_normal = true
			if vals[1] is float and not is_finite(vals[1]):
				return "Plane() distance is not finite; Expression would silently store a degenerate plane - check the distance"
		elif vals.size() == 2 and vals[0] is Vector3 \
				and vals[1] is Vector3:
			normal = vals[0]
			has_normal = true
			if _has_nan(vals[1]):
				return "Plane() point %s is not finite; Expression would silently store a degenerate plane - check the point" % str(vals[1])
		elif vals.size() == 3 and vals[0] is Vector3 \
				and vals[1] is Vector3 \
				and vals[2] is Vector3:
			normal = (vals[1] - vals[0]).cross(
				vals[2] - vals[0])
			has_normal = true
		if has_normal and (_has_nan(normal)
				or normal.length_squared() == 0.0):
			return "Plane() normal %s is zero or not finite; the points are collinear or the normal is missing, and Expression would silently store a degenerate plane - pass a real normal" % str(normal)
		return ""
	if kind == "atan2":
		if vals.size() != 2:
			return ""
		var nan_msg := _nan_issue("atan2", vals)
		if nan_msg != "":
			return nan_msg
		if (vals[0] is int or vals[0] is float) \
				and (vals[1] is int or vals[1] is float) \
				and float(vals[0]) == 0.0 \
				and float(vals[1]) == 0.0:
			return "atan2(0, 0) has no angle; Expression would silently store 0 - check both components"
		return ""
	if kind == "smoothstep":
		if vals.size() != 3:
			return ""
		var nan_msg2 := _nan_issue("smoothstep", vals)
		if nan_msg2 != "":
			return nan_msg2
		if (vals[0] is int or vals[0] is float) \
				and (vals[1] is int or vals[1] is float) \
				and float(vals[0]) >= float(vals[1]):
			return "smoothstep() edges %s..%s are inverted or equal; Expression would silently store a plausible-looking result - give the range a width" % [str(vals[0]), str(vals[1])]
		return ""
	if kind in ["lerp", "lerpf"]:
		if vals.size() != 3:
			return ""
		return _nan_issue(kind, vals)
	if kind in ["cubic_interpolate",
			"cubic_interpolate_angle",
			"bezier_interpolate", "bezier_derivative"]:
		if vals.size() < 5:
			return ""
		return _nan_issue(kind, vals)
	if kind == "posmod":
		if vals.size() != 2:
			return ""
		var a = _danger_int(vals[0])
		var b = _danger_int(vals[1])
		if a == null or b == null:
			return ""
		if int(b) == 0:
			return "posmod(x, 0) is undefined; Expression would store 0 with an engine error — use a non-zero divisor"
		if int(a) == -9223372036854775807 - 1 \
				and int(b) == -1:
			return "posmod(-9223372036854775808, -1) crashes the engine; the mathematical result is 0 — write 0, or guard the divisor"
		if int(b) < 0:
			return "posmod(x, %d) would store a negative result; posmod is the positive modulo — use a positive divisor" % int(b)
		return ""
	if kind in ["asin", "acos"]:
		if vals.size() != 1 \
				or not (vals[0] is int or vals[0] is float):
			return ""
		if float(vals[0]) < -1.0 or float(vals[0]) > 1.0:
			return "%s(%s) is outside -1..1; Expression would silently clamp it to a bound - clamp the argument first" % [kind, str(vals[0])]
		return ""
	if kind == "acosh":
		if vals.size() != 1 \
				or not (vals[0] is int or vals[0] is float):
			return ""
		if float(vals[0]) < 1.0:
			return "acosh(%s) is below 1; Expression would silently store 0 - check the argument" % str(vals[0])
		return ""
	if kind in ["wrap", "wrapf", "wrapi"]:
		if vals.size() != 3 \
				or not (vals[1] is int or vals[1] is float) \
				or not (vals[2] is int or vals[2] is float):
			return ""
		var inverted: bool = vals[1] > vals[2] \
			if vals[1] is int and vals[2] is int \
			else float(vals[1]) > float(vals[2])
		if inverted:
			return "%s() bounds are inverted (min %s is past max %s); Expression would silently store the value unwrapped - swap them" % [kind, str(vals[1]), str(vals[2])]
		# Equal bounds are a zero-width range: every
		# value collapsed to that bound (wrapi(hp, 2, 2)
		# stored 2 whatever hp held), beside the refused
		# pingpong length 0 and empty inverse_lerp range.
		# clamp with equal bounds stays legal - a single
		# point is what clamp means there.
		if float(vals[1]) == float(vals[2]):
			return "%s() bounds are equal (min and max are both %s); the range is empty and Expression would silently store that bound for every value - widen them" % [kind, str(vals[1])]
		# Integer wrap past the int64 edge wraps the
		# engine's own intermediate: wrapi(10, 0,
		# 9223372036854775807) stored
		# -9223372036854775799, outside its own bounds,
		# while wrapi(-5, 0, max) stored max - 5
		# correctly. Judge the three overflow points
		# (range, value - min, remainder + range)
		# exactly, so the spellings that compute
		# correctly keep storing. wrapf is float math
		# and stays unjudged here.
		if kind in ["wrap", "wrapi"] \
				and vals[0] is int and vals[1] is int \
				and vals[2] is int:
			var wv: int = vals[0]
			var wlo: int = vals[1]
			var whi: int = vals[2]
			var imax := 9223372036854775807
			if wlo < 0 and whi > imax + wlo:
				return "%s() bounds %s..%s are wider than the 64-bit integer range; Expression would silently store a value outside them - narrow the bounds" % [kind, str(wlo), str(whi)]
			var wrange := whi - wlo
			if wrange > 0:
				if (wlo < 0 and wv > imax + wlo) \
						or (wlo > 0 and wv \
							< -imax - 1 + wlo):
					return "%s() value %s is too far from the bounds %s..%s to wrap in 64 bits; Expression would silently store a value outside them - narrow the bounds" % [kind, str(wv), str(wlo), str(whi)]
				var wrem := (wv - wlo) % wrange
				if wrem > 0 and wrem > imax - wrange:
					return "%s() bounds %s..%s reach the 64-bit integer edge; Expression would silently store a value outside them - narrow the bounds" % [kind, str(wlo), str(whi)]
		return ""
	if kind in ["snapped", "snappedi", "snappedf"]:
		# Function vals are [value, step]; the method
		# spelling (pos.snapped(step)) is [receiver, step]
		# - the step is vals[1] either way.
		if vals.size() != 2:
			return ""
		var step: Variant = vals[1]
		var bad_step := false
		if step is int or step is float:
			bad_step = not (float(step) > 0.0)
		elif step is Vector2:
			bad_step = not (step.x > 0.0 and step.y > 0.0)
		elif step is Vector3:
			bad_step = not (step.x > 0.0 and step.y > 0.0
				and step.z > 0.0)
		elif step is Vector4:
			bad_step = not (step.x > 0.0 and step.y > 0.0
				and step.z > 0.0 and step.w > 0.0)
		if bad_step:
			return "%s() step %s is not above 0; Expression would silently store a truncated or unchanged value - use a positive step" % [kind, str(step)]
		return ""
	if kind == "step_decimals":
		if vals.size() != 1 \
				or not (vals[0] is int
				or vals[0] is float):
			return ""
		if (vals[0] is float and not is_finite(vals[0])) \
				or float(vals[0]) == 0.0:
			return "step_decimals(%s) is not a usable step; Expression would silently store 0 - pass the step size, like 0.01" % str(vals[0])
		return ""
	if kind == "pingpong":
		if vals.size() != 2 \
				or not (vals[1] is int or vals[1] is float):
			return ""
		if is_nan(float(vals[1])) or float(vals[1]) <= 0.0:
			return "pingpong() length %s is not above 0; Expression would silently store 0 or a mirrored value - use a positive length" % str(vals[1])
		return ""
	if kind in ["move_toward", "rotate_toward"]:
		# Function vals are [from, to, delta]; the
		# method spelling is [receiver, to, delta] -
		# the delta is vals[2] either way. A delta is
		# a distance: negative moves away from the
		# target, NaN stores NaN / the unchanged cell.
		if vals.size() != 3 \
				or not (vals[2] is int or vals[2] is float):
			return ""
		if not (vals[0] is int or vals[0] is float
				or vals[0] is Vector2
				or vals[0] is Vector3):
			return ""
		if is_nan(float(vals[2])) or float(vals[2]) < 0.0:
			return "%s() delta %s is negative or NaN; Expression would silently move away from the target - use a delta of 0 or more" % [kind, str(vals[2])]
		return ""
	if kind == "fposmod":
		if vals.size() != 2 \
				or not (vals[1] is int or vals[1] is float):
			return ""
		if is_nan(float(vals[1])) or float(vals[1]) <= 0.0:
			return "fposmod(x, %s) would store a negative result or NaN; fposmod is the positive modulo — use a positive divisor" % str(vals[1])
		return ""
	if kind in ["inverse_lerp", "remap"]:
		# The input range is vals[0..1] for
		# inverse_lerp(from, to, weight) and vals[1..2]
		# for remap(value, istart, istop, ...). An
		# empty range divides by zero: +-inf / NaN,
		# silently "-inf" text through str(). A
		# reversed range is fine and stores.
		var lo_at := 0 if kind == "inverse_lerp" else 1
		if vals.size() != (3 if kind == "inverse_lerp" else 5) \
				or not (vals[lo_at] is int
					or vals[lo_at] is float) \
				or not (vals[lo_at + 1] is int
					or vals[lo_at + 1] is float):
			return ""
		var lo := float(vals[lo_at])
		var hi := float(vals[lo_at + 1])
		if is_nan(lo) or is_nan(hi) or lo == hi:
			return "%s() input range %s..%s is empty; Expression would silently store infinity or NaN - give the range a width" % [kind, str(vals[lo_at]), str(vals[lo_at + 1])]
		return ""
	if kind == "nearest_po2":
		if vals.size() != 1 \
				or not (vals[0] is int or vals[0] is float):
			return ""
		if vals[0] is float and not is_finite(vals[0]):
			return "nearest_po2(%s) is not a finite number; Expression would silently store -9223372036854775808 - check the argument" % str(vals[0])
		# Int-exact: float(2^62 + 1) rounds back to
		# 2^62, so a float comparison would miss it.
		if (vals[0] is int
				and vals[0] > 4611686018427387904) \
				or (vals[0] is float
				and vals[0] > 4611686018427387904.0):
			return "nearest_po2(%s) is past 2^62; the next power of two does not fit in 64 bits and Expression would silently store a negative value - use a smaller value" % str(vals[0])
		return ""
	if kind == "ease":
		if vals.size() != 2 \
				or not (vals[1] is int or vals[1] is float):
			return ""
		if vals[1] is float and is_nan(vals[1]):
			return "ease() curve is NaN; Expression would silently store 0 - check for invalid math (sqrt of a negative, 0.0 / 0.0)"
		return ""
	if kind in ["Quaternion", "Basis"]:
		# (axis, angle): the axis must be normalized,
		# else the engine errors and stores identity.
		if vals.size() == 2 and vals[0] is Vector3 \
				and (vals[1] is int or vals[1] is float):
			if _has_nan(vals[0]) \
					or (vals[1] is float and is_nan(vals[1])) \
					or not (vals[0] as Vector3).is_normalized():
				return "%s() axis %s is not normalized; Expression would store the identity with an engine error - pass a normalized axis" % [kind, str(vals[0])]
			return ""
		# Quaternion(arc_from, arc_to): a zero end has
		# no direction to rotate from/to.
		if kind == "Quaternion" and vals.size() == 2 \
				and vals[0] is Vector3 and vals[1] is Vector3:
			if _has_nan(vals[0]) or _has_nan(vals[1]) \
					or (vals[0] as Vector3).length_squared() == 0.0 \
					or (vals[1] as Vector3).length_squared() == 0.0:
				return "Quaternion() arc ends %s -> %s include a zero vector; Expression would silently store a plausible rotation - pass two directions" % [str(vals[0]), str(vals[1])]
			return ""
		# Quaternion(basis): only a pure rotation casts;
		# a scaled/reflected basis errors to identity.
		if kind == "Quaternion" and vals.size() == 1 \
				and vals[0] is Basis:
			var b: Basis = vals[0]
			if not (is_equal_approx(b.x.length(), 1.0)
					and is_equal_approx(b.y.length(), 1.0)
					and is_equal_approx(b.z.length(), 1.0)
					and is_zero_approx(b.x.dot(b.y))
					and is_zero_approx(b.x.dot(b.z))
					and is_zero_approx(b.y.dot(b.z))
					and is_equal_approx(b.determinant(), 1.0)):
				return "Quaternion() basis %s is not a pure rotation; Expression would store the identity with an engine error - orthonormalize it first" % str(b)
			return ""
		return ""
	if kind in ["PackedByteArray", "PackedInt32Array",
			"PackedFloat32Array"]:
		if vals.size() != 1:
			return ""
		var lo := 0.0
		var hi := 255.0
		var what := "byte (0-255)"
		if kind == "PackedInt32Array":
			lo = -2147483648.0
			hi = 2147483647.0
			what = "32-bit int"
		elif kind == "PackedFloat32Array":
			lo = -3.4028235e38
			hi = 3.4028235e38
			what = "32-bit float"
		var items: Array = []
		if vals[0] is Array:
			items = vals[0]
		elif _danger_is_packed(vals[0]):
			for el in vals[0]:
				items.append(el)
		else:
			return ""
		for el in items:
			if el is int or el is float:
				if (el is float and is_nan(el)) \
						or float(el) < lo or float(el) > hi:
					return "%s() element %s is outside the %s range; Expression would silently wrap it - convert the value first" % [kind, str(el), what]
		return ""
	if kind in ["Vector2i", "Vector3i", "Vector4i",
			"Rect2i"]:
		# Components are 32-bit ints: a wider component
		# wraps (3000000000 stored -1294967296), from
		# scalar arguments or a float vector/rect alike.
		var comps: Array = []
		for v in vals:
			if v is int or v is float:
				comps.append(v)
			elif v is Vector2:
				comps.append_array([v.x, v.y])
			elif v is Vector3:
				comps.append_array([v.x, v.y, v.z])
			elif v is Vector4:
				comps.append_array([v.x, v.y, v.z, v.w])
			elif v is Rect2:
				comps.append_array([v.position.x,
					v.position.y, v.size.x, v.size.y])
			elif v is Vector2i:
				comps.append_array([v.x, v.y])
			elif v is Rect2i:
				comps.append_array([v.position.x,
					v.position.y, v.size.x, v.size.y])
		for c in comps:
			if (c is float and not is_finite(c)) \
					or float(c) < -2147483648.0 \
					or float(c) > 2147483647.0:
				return "%s() component %s is outside the 32-bit int range; Expression would silently wrap it - use a smaller value" % [kind, str(c)]
		return ""
	if kind == "format":
		return _format_issue(vals)
	if kind == "type_string":
		if vals.size() != 1:
			return ""
		var tv = _danger_int(vals[0])
		if tv == null:
			return ""
		if int(tv) < 0 or int(tv) > 38:
			return "type_string(%d) is outside the Variant type range 0-38; Expression would store \"<invalid type>\" with an engine error — check the type constant" % int(tv)
		return ""
	if kind == "error_string":
		if vals.size() != 1:
			return ""
		var ev = _danger_int(vals[0])
		if ev == null:
			return ""
		if int(ev) < 0 or int(ev) > 48:
			return "error_string(%d) is outside the Error code range 0-48; Expression would silently store \"(invalid error code)\" - check the code" % int(ev)
		return ""
	if kind == "Array":
		# Array(from, type, class_name, script) builds a
		# typed array: an element that does not convert
		# (or a type outside the Variant range) logged
		# an engine ERROR and stored [], and a float
		# element truncated into an int slot, beside
		# the refused typed append/insert doors.
		if vals.size() != 4:
			return ""
		var want_type = _danger_int(vals[1])
		if want_type == null:
			return ""
		if int(want_type) < 0 or int(want_type) > 38:
			return "Array() element type %d is outside the Variant type range 0-38; Expression would store an empty array with an engine error - check the type constant" % int(want_type)
		if int(want_type) == TYPE_NIL:
			return ""
		if not (vals[0] is Array
				or _danger_is_packed(vals[0])):
			return ""
		for at in vals[0].size():
			var el: Variant = vals[0][at]
			if not _value_fits_type(el, int(want_type)):
				return "Array() element %d (%s) does not fit the %s element type; Expression would store an empty array with an engine error, or silently convert it - convert the elements first" % [at, type_string(typeof(el)), type_string(int(want_type))]
		return ""
	if kind in ["bytes_to_var",
			"bytes_to_var_with_objects"]:
		if vals.size() != 1 \
				or typeof(vals[0]) != TYPE_PACKED_BYTE_ARRAY:
			return ""
		return _variant_bytes_issue(vals[0], 0, true, kind)
	if kind == "str_to_var":
		if vals.size() != 1 or not (vals[0] is String
				or vals[0] is StringName):
			return ""
		return _str_to_var_issue(str(vals[0]))
	if kind in ["var_to_bytes",
			"var_to_bytes_with_objects", "var_to_str"]:
		if vals.size() != 1:
			return ""
		if kind == "var_to_str":
			# var_to_str(NAN) stored the text "nan",
			# var_to_str(null) "null", nested too —
			# the str() text door under another name.
			var leak := _text_leak_issue(vals[0],
				"var_to_str()", "null")
			if leak != "":
				return leak
		return _serialize_issue(kind, vals[0])
	if kind == "hash" and vals.size() == 1:
		# Global hash(v) and v.hash() share this shape:
		# vals[0] is the value either way. A cyclic or
		# deep cell printed "Max recursion reached" and
		# stored the truncated hash.
		return _cyclic_issue("hash", vals[0])
	if kind == "instance_from_id":
		return "instance_from_id() would fetch a live object by id (or store a null object with an engine error for a bad id); a formula must not reach objects"
	if kind == "type_convert":
		if vals.size() != 2:
			return ""
		var target = _danger_int(vals[1])
		if target == null:
			return ""
		if int(target) < 0 or int(target) > 38:
			return "type_convert() target type %d is outside the Variant type range 0-38; Expression would silently store the value unchanged — check the type constant" % int(target)
		if int(target) == TYPE_INT and vals[0] is float:
			# int(NAN) / int(1e30) refuse as out of
			# range; type_convert stored int64-min.
			if not is_finite(vals[0]) \
					or vals[0] >= 9223372036854775808.0 \
					or vals[0] < -9223372036854775808.0:
				return "type_convert() of %s to int is outside the 64-bit range; Expression would silently store -9223372036854775808 - check the value" % str(vals[0])
		if vals[0] is String or vals[0] is StringName:
			if int(target) == TYPE_INT:
				return _conversion_text_issue(
					str(vals[0]), "int")
			if int(target) == TYPE_FLOAT:
				return _conversion_text_issue(
					str(vals[0]), "float")
			if int(target) == TYPE_BOOL \
					and str(vals[0]) not in ["", "true"]:
				return "type_convert() of this text to bool would store true (even \"false\" converts to true); compare the text instead"
		return ""
	if kind == "concat" or kind == "concat_chain":
		var total := 0
		var seen_text := false
		var seen_array := false
		for v in vals:
			if v is String or v is StringName:
				seen_text = true
				total += str(v).length()
			elif v is Array or _danger_is_packed(v):
				seen_array = true
				total += v.size()
			if total > _DANGER_ALLOC_CAP:
				return "this concatenation would build over %d characters/elements before any result cap; concatenate fewer or shorter parts" % _DANGER_ALLOC_CAP
		# Mixed text+array fails the real execute by name;
		# a lone huge operand is its own site's problem.
		if seen_text and seen_array:
			return ""
		return ""
	if vals.is_empty():
		return ""
	var recv: Variant = vals[0]
	var args: Array = vals.slice(1)
	var is_text := recv is String or recv is StringName
	match kind:
		"repeat":
			if not is_text or args.size() != 1:
				return ""
			var count = _danger_int(args[0])
			if count == null:
				return ""
			if int(count) < 0:
				return "repeat(%d) would store empty text with an engine error; the count must be 0 or more" % int(count)
			var len_text := str(recv).length()
			if len_text > 0 and int(count) \
					> _DANGER_ALLOC_CAP / len_text:
				return "repeat(%d) would build over %d characters before any result cap; repeat fewer times" % [int(count), _DANGER_ALLOC_CAP]
		"erase":
			if in_str and recv is Array:
				return "erase() on an array returns nothing; str() would store \"<null>\" text - write the array itself, or erase in a separate step"
			if not is_text or args.size() < 1 \
					or args.size() > 2:
				return ""
			var pos = _danger_int(args[0])
			if pos != null and int(pos) < 0:
				return "erase(%d) would store empty text with an engine error; the position must be 0 or more" % int(pos)
			if args.size() == 2:
				var chars = _danger_int(args[1])
				if chars != null and int(chars) < 0:
					return "erase(pos, %d) would store empty text with an engine error; the character count must be 0 or more" % int(chars)
		"unicode_at":
			if not is_text or args.size() != 1:
				return ""
			var idx = _danger_int(args[0])
			if idx == null:
				return ""
			if int(idx) < 0 or int(idx) >= str(recv).length():
				return "unicode_at(%d) is outside this %d-character text; Expression would store 0 with an engine error — check the index" % [int(idx), str(recv).length()]
		"resize":
			if not (recv is Array \
					or _danger_is_packed(recv)) \
					or args.size() != 1:
				return ""
			if bare or in_str:
				return "resize() on an array returns an Error code, not the array; it would store 0 and the resize would be lost - return the array itself, as in [tags.resize(3), tags][1]"
			var size = _danger_int(args[0])
			if size == null:
				return ""
			if int(size) < 0:
				return "resize(%d) would store the Error code 31 with an engine error; the size must be 0 or more" % int(size)
			if int(size) > _DANGER_ALLOC_CAP:
				return "resize(%d) would allocate over %d elements before any result cap; resize smaller" % [int(size), _DANGER_ALLOC_CAP]
			if in_str_any and recv is Array \
					and int(size) > recv.size() \
					and not ((recv as Array).is_typed() \
						and (recv as Array) \
							.get_typed_builtin() \
							!= TYPE_NIL):
				return "resize(%d) inside str() grows this %d-element array with nulls; str() would store \"<null>\" text - resize in a separate step, or fill the new elements first" % [int(size), recv.size()]
		"slice":
			if not (recv is Array \
					or _danger_is_packed(recv)) \
					or args.is_empty() or args.size() > 4:
				return ""
			var begin = _danger_int(args[0])
			var end = _danger_int(args[1]) \
				if args.size() >= 2 else null
			var step = _danger_int(args[2]) \
				if args.size() >= 3 else 1
			if begin == null \
					or (args.size() >= 2 and end == null) \
					or step == null:
				return ""
			if int(step) == 0:
				return "slice step 0 would store an empty array with an engine error; use a non-zero step"
			# Bounds resolve against the receiver the way
			# the engine does: a negative bound counts
			# from the end (begin clamps at 0, end does
			# not), begin at/past the end is a legal
			# empty slice with a positive step, and an
			# empty array never errors. Judging raw
			# bounds refused slice(-1, 0, -1) and let
			# slice(1, 0) / slice(0, -1, -1) store []
			# with an engine ERROR.
			var recv_size: int = recv.size()
			if recv_size == 0:
				return ""
			var b: int = maxi(int(begin) + recv_size, 0) \
				if int(begin) < 0 else int(begin)
			var e: int = recv_size
			if args.size() >= 2:
				e = int(end) + recv_size \
					if int(end) < 0 else int(end)
			if int(step) > 0 and b < recv_size and b > e:
				return "slice bounds are decreasing with a positive step; Expression would store an empty array with an engine error — swap the bounds or use a negative step"
			if int(step) < 0 and mini(b, recv_size - 1) < e:
				return "slice with a negative step needs begin after end; Expression would store an empty array with an engine error — swap the bounds or use a positive step"
		"limit_length":
			if args.size() != 1 \
					or not (recv is Vector2
						or recv is Vector3) \
					or not (args[0] is int
						or args[0] is float):
				return ""
			if is_nan(float(args[0])) \
					or float(args[0]) < 0.0:
				return "limit_length(%s) would silently flip or keep the vector; the length must be 0 or more" % str(args[0])
		"bounce", "reflect", "slide":
			if args.size() != 1:
				return ""
			var normal: Variant = args[0]
			if (recv is Vector2 and normal is Vector2) \
					or (recv is Vector3 \
						and normal is Vector3):
				if not normal.is_normalized():
					return "%s() normal %s is not normalized; Expression would store the zero vector with an engine error — pass a normalized normal" % [kind, str(normal)]
		"angle_to", "signed_angle_to":
			var other: Variant = args[0] if args.size() >= 1 else null
			if recv is Quaternion and other is Quaternion:
				if not (recv as Quaternion).is_normalized() \
						or not (other as Quaternion).is_normalized():
					return "angle_to() quaternion %s -> %s is not normalized; Expression would silently store pi - normalize both first" % [str(recv), str(other)]
			elif (recv is Vector2 and other is Vector2) \
					or (recv is Vector3 and other is Vector3):
				if _has_nan(recv) or _has_nan(other) \
						or recv.length_squared() == 0.0 \
						or other.length_squared() == 0.0:
					return "%s() with a zero vector has no angle; Expression would silently store 0 - check both directions" % kind
				if kind == "signed_angle_to" \
						and args.size() >= 2 \
						and args[1] is Vector3 \
						and (_has_nan(args[1])
							or (args[1] as Vector3).length_squared() == 0.0):
					return "signed_angle_to() axis %s is not a direction; Expression would silently store the unsigned angle - pass a non-zero axis" % str(args[1])
		"inverse":
			if recv is Basis and args.is_empty():
				if (recv as Basis).determinant() == 0.0:
					return "inverse() of a singular Basis (determinant 0) has no inverse; Expression would store a plausible fallback with an engine error - check the scale"
			elif recv is Quaternion and args.is_empty():
				if not (recv as Quaternion).is_normalized():
					return "inverse() of quaternion %s, which is not normalized; Expression would store the identity with an engine error - normalize it first" % str(recv)
			elif recv is Transform2D and args.is_empty():
				var t2 := recv as Transform2D
				if not (absf(t2.x.length_squared() - 1.0) <= 0.00001
						and absf(t2.y.length_squared() - 1.0) <= 0.00001
						and absf(t2.x.dot(t2.y)) <= 0.00001):
					return "inverse() of a Transform2D whose basis is not orthonormal (scaled or singular) silently stores a non-inverse; use affine_inverse() for a scaled transform"
			elif recv is Transform3D and args.is_empty():
				var b3 := (recv as Transform3D).basis
				if not (absf(b3.x.length_squared() - 1.0) <= 0.00001
						and absf(b3.y.length_squared() - 1.0) <= 0.00001
						and absf(b3.z.length_squared() - 1.0) <= 0.00001
						and absf(b3.x.dot(b3.y)) <= 0.00001
						and absf(b3.x.dot(b3.z)) <= 0.00001
						and absf(b3.y.dot(b3.z)) <= 0.00001):
					return "inverse() of a Transform3D whose basis is not orthonormal (scaled or singular) silently stores a non-inverse; use affine_inverse() for a scaled transform"
		"affine_inverse":
			if recv is Transform2D and args.is_empty():
				if (recv as Transform2D).determinant() == 0.0:
					return "affine_inverse() of a singular Transform2D (determinant 0) has no inverse; Expression would store the transform itself with an engine error - check the scale"
			elif recv is Transform3D and args.is_empty():
				if (recv as Transform3D).basis.determinant() == 0.0:
					return "affine_inverse() of a singular Transform3D (determinant 0) has no inverse; Expression would store a plausible fallback with an engine error - check the scale"
		"normalized":
			if recv is Quaternion and args.is_empty():
				if (recv as Quaternion).length_squared() == 0.0:
					return "normalized() of the zero quaternion; Expression would silently store NaN components - check the quaternion"
			elif recv is Plane and args.is_empty():
				if (recv as Plane).normal.length_squared() == 0.0:
					return "normalized() of a plane with a zero normal; Expression would silently store a zero normal and distance 0 - check the plane"
			elif (recv is Vector2 or recv is Vector3 \
					or recv is Vector4) and args.is_empty():
				if _has_nan(recv) \
						or recv.length_squared() == 0.0 \
						or not is_finite(recv.length_squared()):
					return "normalized() of %s has no direction; Expression would silently store the zero vector with an engine warning - check the vector" % str(recv)
		"slerp", "slerpni":
			if args.size() == 2 and _has_nan(args[1]) \
					and (recv is Quaternion
					or recv is Basis or recv is Vector3):
				return "%s() weight is NaN; Expression would silently store NaN components - check the weight" % kind
			if recv is Quaternion and args.size() == 2 \
					and args[0] is Quaternion:
				if not (recv as Quaternion).is_normalized() \
						or not (args[0] as Quaternion).is_normalized():
					return "%s() quaternion %s -> %s is not normalized; Expression would store the start with an engine error - normalize both first" % [kind, str(recv), str(args[0])]
			elif recv is Basis and args.size() == 2 \
					and args[0] is Basis:
				var det_a := (recv as Basis).determinant()
				var det_b := (args[0] as Basis).determinant()
				if det_a == 0.0 or is_nan(det_a) \
						or det_b == 0.0 or is_nan(det_b):
					return "slerp() with a singular Basis (determinant 0) has no rotation to interpolate; Expression would store a plausible fallback with an engine error - check the scale"
		"project":
			if args.size() == 1:
				if (recv is Vector2 and args[0] is Vector2) \
						or (recv is Vector3 and args[0] is Vector3):
					if _has_nan(args[0]) \
							or args[0].length_squared() == 0.0:
						return "project() onto %s has no direction; Expression would silently store NaN components - check the target vector" % str(args[0])
				elif recv is Plane and args[0] is Vector3:
					if not (recv as Plane).normal.is_normalized():
						return "project() on a plane whose normal %s is not normalized would silently store the wrong point; normalize the plane first" % str((recv as Plane).normal)
		"distance_to":
			if recv is Plane and args.size() == 1 \
					and args[0] is Vector3:
				if not (recv as Plane).normal.is_normalized():
					return "distance_to() on a plane whose normal %s is not normalized would silently store a scaled distance; normalize the plane first" % str((recv as Plane).normal)
		"rotated", "rotated_local":
			if recv is Vector2 and args.size() == 1 \
					and _has_nan(args[0]):
				return "rotated() angle is NaN; Expression would silently store NaN components - check the angle"
			if args.size() == 2 and _has_nan(args[1]) \
					and (recv is Vector3 or recv is Basis
				or recv is Transform3D):
				return "%s() angle is NaN; Expression would silently store NaN components - check the angle" % kind
			if args.size() == 2 and args[0] is Vector3 \
					and (recv is Vector3 or recv is Basis
						or recv is Transform3D):
				if not (args[0] as Vector3).is_normalized():
					return "%s() axis %s is not normalized; Expression would store the unrotated value with an engine error - pass a normalized axis" % [kind, str(args[0])]
		"looking_at":
			if recv is Transform3D and args.size() >= 1 \
					and args[0] is Vector3:
				var origin := (recv as Transform3D).origin
				var target := args[0] as Vector3
				var up := Vector3.UP
				if args.size() >= 2 and args[1] is Vector3:
					up = args[1]
				if _has_nan(target) or target == origin:
					return "looking_at() target %s is the transform origin; Expression would store the unrotated transform with an engine error - aim at a different point" % str(target)
				if _has_nan(up) or up.length_squared() == 0.0:
					return "looking_at() up vector %s is not a direction; Expression would store the unrotated transform with an engine error - pass a non-zero up" % str(up)
				if (target - origin).cross(up).length_squared() == 0.0:
					return "looking_at() up %s is colinear with the view direction; the roll around the view axis is undefined and Expression would silently pick an arbitrary one - pass a different up" % str(up)
		"orthonormalized":
			var obasis: Basis
			var has_obasis := false
			if recv is Basis and args.is_empty():
				obasis = recv
				has_obasis = true
			elif recv is Transform3D and args.is_empty():
				obasis = (recv as Transform3D).basis
				has_obasis = true
			if has_obasis:
				var odet := obasis.determinant()
				if odet == 0.0 or is_nan(odet):
					return "orthonormalized() of a singular Basis (determinant 0) cannot be orthonormal; Expression would silently store a zero basis - check the scale"
		"get_rotation_quaternion":
			if recv is Basis and args.is_empty():
				var gdet := (recv as Basis).determinant()
				if gdet == 0.0 or is_nan(gdet):
					return "get_rotation_quaternion() of a singular Basis (determinant 0) has no rotation; Expression would store the identity with an engine error - check the scale"
		"get_angle", "get_axis":
			if recv is Quaternion and args.is_empty():
				if not (recv as Quaternion).is_normalized():
					return "%s() of quaternion %s, which is not normalized; Expression would silently store pi / a non-unit axis - normalize it first" % [kind, str(recv)]
		"angle":
			if recv is Vector2 and args.is_empty():
				if _has_nan(recv) \
						or (recv as Vector2).length_squared() == 0.0:
					return "angle() of the zero vector has no direction; Expression would silently store 0 - check the vector"
		"angle_to_point":
			if recv is Vector2 and args.size() == 1 \
					and args[0] is Vector2:
				if _has_nan(recv) or _has_nan(args[0]) \
						or recv == args[0]:
					return "angle_to_point() to the same point has no direction; Expression would silently store 0 - aim at a different point"
		"direction_to":
			if (recv is Vector2 and args.size() == 1 \
					and args[0] is Vector2) \
					or (recv is Vector3 and args.size() == 1 \
					and args[0] is Vector3):
				if _has_nan(recv) or _has_nan(args[0]) \
						or recv == args[0]:
					return "direction_to() the same point has no direction; Expression would silently store the zero vector - aim at a different point"
		"lerp", "cubic_interpolate", "bezier_interpolate", \
				"interpolate_with", "darkened", \
				"lightened", "blend", "inverted", \
				"abs", "floor", "ceil", "round", "to_html", \
				"to_rgba32", "to_argb32", "to_abgr32", \
				"to_rgba64":
			if recv is Vector2 or recv is Vector3 \
					or recv is Vector4 or recv is Color \
					or recv is float or recv is Transform2D \
					or recv is Transform3D:
				var nan_msg := _nan_issue(kind, vals)
				if nan_msg != "":
					return nan_msg
				if kind in ["darkened", "lightened"] \
						and recv is Color \
						and args.size() == 1 \
						and (args[0] is int
						or args[0] is float) \
						and (float(args[0]) < 0.0
						or float(args[0]) > 1.0):
					# The amount is a 0..1 blend toward
					# black/white: past 1 stored negative
					# or >1 components, below 0 moved the
					# color the opposite way (darkened(-1)
					# stored white), all silently.
					return "%s(%s) amount is outside 0..1; Expression would silently store a color past black/white, or move it the opposite way - clamp the amount to 0..1" % [kind, str(args[0])]
				if kind in ["to_html", "to_rgba32",
						"to_argb32", "to_abgr32",
						"to_rgba64"] and recv is Color \
						and (not is_finite(recv.r)
						or not is_finite(recv.g)
						or not is_finite(recv.b)
						or not is_finite(recv.a)):
					return "%s() of a non-finite color would silently store black or white; check the color" % kind
				if kind in ["abs", "floor", "ceil", "round"]:
					var mag: float = recv * recv if recv is float \
							else (recv.length_squared() \
							if recv is Vector2 or recv is Vector3 \
							or recv is Vector4 else 0.0)
					if not is_finite(mag):
						return "%s() of %s is not finite; Expression would silently store inf/NaN components - check the value" % [kind, str(recv)]
		"grow", "grow_individual", "grow_side":
			# Shrinking with a negative amount is a
			# defined use; growing past zero stored a
			# negative size (and a negative area /
			# volume downstream).
			var size: Array = []
			if recv is Rect2 or recv is Rect2i:
				size = [float(recv.size.x),
					float(recv.size.y)]
			elif recv is AABB:
				size = [recv.size.x, recv.size.y,
					recv.size.z]
			else:
				return ""
			for a in args:
				if a is float and not is_finite(a):
					return "%s() amount is not finite; Expression would silently store a NaN/inf size - check the amount" % kind
			if kind == "grow" and args.size() == 1 \
					and (args[0] is int
					or args[0] is float):
				for d in size.size():
					size[d] += 2.0 * float(args[0])
			elif kind == "grow_individual" \
					and args.size() == 4 \
					and size.size() == 2:
				for a in args:
					if not (a is int or a is float):
						return ""
				size[0] += float(args[0]) + float(args[2])
				size[1] += float(args[1]) + float(args[3])
			elif kind == "grow_side" and args.size() == 2 \
					and size.size() == 2 \
					and (args[1] is int
					or args[1] is float):
				var side = _danger_int(args[0])
				if side == null or int(side) < 0 \
						or int(side) > 3:
					return ""
				size[int(side) % 2] += float(args[1])
			else:
				return ""
			for d in size.size():
				if size[d] < 0.0:
					return "%s() would store a negative size %s; shrink by less than the size, or check the amount" % [kind, str(size)]
		"pick_random":
			if recv is Array and args.is_empty() \
					and (recv as Array).is_empty():
				return "pick_random() on an empty array would store null with an engine error; check the array is not empty first"
		"lpad", "rpad", "pad_zeros", "pad_decimals":
			if not is_text or args.is_empty():
				return ""
			var width = _danger_int(args[0])
			if kind == "pad_decimals" and width != null \
					and int(width) < 0:
				return "pad_decimals(%d) would silently truncate the decimals away; the count must be 0 or more" % int(width)
			if kind != "pad_decimals" and width != null \
					and int(width) < 0:
				return "%s(%d) would silently store the text unchanged; the width must be 0 or more" % [kind, int(width)]
			if width != null \
					and int(width) > _DANGER_ALLOC_CAP:
				return "%s(%d) would build over %d characters before any result cap; pad to a smaller width" % [kind, int(width), _DANGER_ALLOC_CAP]
		"hex_to_int", "bin_to_int":
			if not is_text or not args.is_empty():
				return ""
			return _radix_issue(str(recv), kind)
		"get":
			if not (recv is Array \
					or _danger_is_packed(recv)) \
					or args.size() != 1:
				return ""
			var idx = _danger_int(args[0])
			if idx == null:
				return ""
			if int(idx) < 0 or int(idx) >= recv.size():
				return "get(%d) is outside this %d-element array; Expression would store null with an engine error — check the index" % [int(idx), recv.size()]
		"insert":
			if args.size() != 2:
				return ""
			var pos = _danger_int(args[0])
			if pos == null:
				return ""
			if is_text:
				if int(pos) < 0 or int(pos) \
						> str(recv).length():
					return "insert(%d) is outside this %d-character text; Expression would silently drop or clamp the insertion — check the position" % [int(pos), str(recv).length()]
			elif recv is Array \
					or _danger_is_packed(recv):
				if bare or in_str:
					return "insert() on an array returns an Error code, not the array; it would store 0 and the insertion would be lost - return the array itself, as in [tags.insert(0, 'z'), tags][1]"
				var at := int(pos)
				if at < 0:
					at += recv.size()
				if at < 0 or at > recv.size():
					return "insert(%d) is outside this %d-element array; Expression would store the Error code 31 with an engine error — check the position" % [int(pos), recv.size()]
				return _typed_value_issue(recv, args[1],
					"insert")
		"pop_at", "remove_at":
			if not (recv is Array \
					or _danger_is_packed(recv)) \
					or args.size() != 1:
				return ""
			var at2 = _danger_int(args[0])
			if at2 == null:
				return ""
			var calc := int(at2)
			if calc < 0:
				calc += recv.size()
			if calc < 0 or calc >= recv.size():
				return "%s(%d) is outside this %d-element array; Expression would store null with an engine error — check the index" % [kind, int(at2), recv.size()]
		"front", "back":
			if recv is Array and args.is_empty() \
					and (recv as Array).is_empty():
				return "%s() on an empty array would store null with an engine error; check the array is not empty first" % kind
		"pop_back", "pop_front":
			if recv is Array and args.is_empty() \
					and (recv as Array).is_empty():
				return "%s() on an empty array would store null (\"<null>\" as text through str()); check the array is not empty first" % kind
		"get_or_add":
			if recv is Dictionary and args.size() >= 1 \
					and args.size() <= 2:
				var effective: Variant = \
					recv[args[0]] if recv.has(args[0]) \
					else (args[1] if args.size() == 2 \
						else null)
				if effective == null:
					return "get_or_add() would return null (the key is missing and there is no non-null default, or the stored value is null), storing \"<null>\" as text through str(); pass a default value"
				if _text_leak_issue(effective,
						"get_or_add()") != "":
					return "get_or_add() would return a non-finite value, storing \"nan\"/\"inf\" as text through str(); check the stored value or the default"
		"merge", "encloses", "intersects", \
				"intersection", "has_point", "expand", \
				"get_area", "get_volume":
			# A negative size is a defined value only
			# as abs() input; these methods log an
			# engine ERROR on it and store a plausible
			# answer. A NaN/inf point expands to the
			# unchanged rect and has_point(NaN) is
			# true. Dictionary merge returns nothing,
			# so inside str() it stored "<null>" text.
			if kind == "merge" and in_str \
					and recv is Dictionary:
				return "merge() on a dictionary returns nothing; str() would store \"<null>\" text - use merged() for the combined dictionary"
			if recv is Rect2 or recv is Rect2i \
					or recv is AABB:
				var bad := _rect_size_issue(recv, kind)
				if bad != "":
					return bad
				if args.size() == 1:
					if args[0] is Rect2 \
							or args[0] is Rect2i \
							or args[0] is AABB:
						return _rect_size_issue(
							args[0], kind)
					if (args[0] is Vector2 \
							or args[0] is Vector3) \
							and _text_leak_issue(
								args[0],
								kind + "()") != "":
						return "%s() point %s is not finite; Expression would silently store a plausible-looking result - check the point" % [kind, str(args[0])]
		"get_slice", "get_slice_count", "get_slicec":
			if not is_text:
				return ""
			if kind == "get_slicec":
				if args.size() != 2:
					return ""
				var code = _danger_int(args[0])
				if code != null and (int(code) < 0 \
						or int(code) > 1114111):
					return "get_slicec(%d) is not a character code; Expression would silently store the whole text or empty text - pass a code like 47 for '/'" % int(code)
			else:
				if args.size() != (1 if kind \
						== "get_slice_count" else 2):
					return ""
				if not (args[0] is String \
						or args[0] is StringName):
					return ""
				if str(args[0]).is_empty():
					return "%s() with an empty delimiter would silently store %s; pass the delimiter text" % [kind, "0" if kind == "get_slice_count" else "empty text"]
			if kind != "get_slice_count":
				var slice_at = _danger_int(args[1])
				if slice_at != null \
						and int(slice_at) < 0:
					return "%s() index %d would silently store empty text; indexes count from 0 - use get_slice_count() - 1 for the last part" % [kind, int(slice_at)]
		"split_floats":
			if not is_text or args.size() < 1 \
					or args.size() > 2:
				return ""
			if not (args[0] is String
					or args[0] is StringName):
				return ""
			var delim := str(args[0])
			if delim.is_empty():
				return "split_floats() with an empty delimiter would silently store only the first number; pass the delimiter text"
			var allow_empty := true
			if args.size() == 2 and args[1] is bool:
				allow_empty = bool(args[1])
			if str(recv).is_empty():
				return ""
			for part in str(recv).split(delim, allow_empty):
				if _conversion_text_issue(part,
						"float") != "":
					var shown_part := part \
						if part.length() <= 40 \
						else part.substr(0, 37) + "..."
					return "split_floats() part \"%s\" does not read as a number; Expression would silently store 0.0 for it - fix the text" % shown_part
		"substr":
			if not is_text or args.size() < 1 \
					or args.size() > 2:
				return ""
			var from_at = _danger_int(args[0])
			if from_at != null and int(from_at) < 0:
				return "substr(%d) would silently store empty text; positions count from 0 - use length() %d for the last characters" % [int(from_at), int(from_at)]
			if args.size() == 2:
				var take = _danger_int(args[1])
				if take != null and int(take) < -1:
					return "substr(pos, %d) would silently store empty text; the length is -1 for the rest of the text, or 0 or more" % int(take)
		"get_endpoint":
			if not (recv is AABB) or args.size() != 1:
				return ""
			var corner = _danger_int(args[0])
			if corner == null:
				return ""
			if int(corner) < 0 or int(corner) > 7:
				return "get_endpoint(%d) is outside the 8 corners (0..7); Expression would store the origin corner with an engine error - check the index" % int(corner)
		"get_euler":
			if not (recv is Basis or recv is Quaternion) \
					or args.size() > 1:
				return ""
			if args.size() == 1:
				var order = _danger_int(args[0])
				if order == null:
					return ""
				if int(order) < 0 or int(order) > 5:
					return "get_euler(%d) order is outside 0..5; Expression would store (0, 0, 0) with an engine error - pass an order like 2 (YXZ)" % int(order)
		"to_int32_array", "to_int64_array", \
				"to_float32_array", "to_float64_array", \
				"to_vector2_array", "to_vector3_array", \
				"to_vector4_array", "to_color_array":
			if typeof(recv) != TYPE_PACKED_BYTE_ARRAY \
					or not args.is_empty():
				return ""
			var elem := int(_BYTE_ARRAY_ELEM_SIZES[kind])
			if recv.size() % elem != 0:
				return "%s() on %d bytes is not a whole number of %d-byte elements; Expression would store an empty array with an engine error - check the byte count" % [kind, recv.size(), elem]
		"replace", "replacen":
			if not is_text or args.size() != 2 \
					or not (args[0] is String
						or args[0] is StringName) \
					or not (args[1] is String
						or args[1] is StringName):
				return ""
			var from_text := str(args[0])
			var to_text := str(args[1])
			if from_text.is_empty():
				return "%s() with empty text to replace would silently store the text unchanged; pass the text to replace" % kind
			if to_text.length() <= from_text.length():
				return ""
			var hits := str(recv).count(from_text)
			var grown := str(recv).length() + hits \
				* (to_text.length() - from_text.length())
			if grown > _DANGER_ALLOC_CAP:
				return "replace() would build %d characters before any result cap; replace with shorter text or fewer matches" % grown
		"join":
			if not is_text or args.size() != 1 \
					or not (args[0] is Array
						or args[0] \
							is PackedStringArray):
				return ""
			var parts: Array = args[0] \
				if args[0] is Array \
				else Array(args[0])
			for part in parts:
				# ','.join([null]) stored "<null>",
				# join([NAN]) "nan" — the str() text
				# door through the parts list.
				var leak := _text_leak_issue(part,
					"join()")
				if leak != "":
					return leak
			var total := maxi(0, parts.size() - 1) \
				* str(recv).length()
			for part in parts:
				# Nested parts stringify in full:
				# join([[big, big]]) built 1.6M chars
				# while a flat 16-per-element estimate
				# judged it tiny.
				total += _join_part_size(part, 0)
				if total > _DANGER_ALLOC_CAP:
					return "join() would build over %d characters before any result cap; join fewer or shorter parts" % _DANGER_ALLOC_CAP
		"append_array":
			if not (recv is Array \
						or _danger_is_packed(recv)) \
					or args.size() != 1 \
					or not (args[0] is Array \
						or _danger_is_packed(args[0])):
				return ""
			var worst: int = recv.size() + args[0].size()
			if seeded:
				worst = maxi(worst, _DANGER_ALLOC_CAP / 2)
			for _step in maxi(0, growth - 1):
				worst *= 2
				if worst > _DANGER_ALLOC_CAP:
					break
			if worst > _DANGER_ALLOC_CAP:
				return "append_array() here could grow the array past %d elements before any result cap (repeated append_array calls can double it each time); append fewer or smaller arrays" % _DANGER_ALLOC_CAP
		"clamp", "clampf", "clampi":
			# v.clamp(lo, hi) / c.clamp(lo, hi) and the
			# scalar-bounds v.clampf(lo, hi) /
			# v.clampi(lo, hi): the same NaN +
			# inverted-bounds judgement as the function
			# spelling. A scalar receiver fails the real
			# execute by name, unjudged here.
			if args.size() == 2 and (recv is Vector2 \
					or recv is Vector3 or recv is Vector4 \
					or recv is Vector2i or recv is Vector3i \
					or recv is Vector4i or recv is Color):
				var nan_msg := _nan_issue(kind, vals)
				if nan_msg != "":
					return nan_msg
				return _clamp_bounds_issue(kind,
					args[0], args[1])
		"count", "countn", "findn", "rfind", "rfindn", \
				"contains", "containsn":
			# name.count("") stored 0 beside the refused
			# get_slice_count(""), name.find("") stored
			# -1 and name.contains("") stored false; an
			# Array receiver counts/finds empty elements
			# legitimately, so only text judges.
			if is_text and not args.is_empty() \
					and (args[0] is String \
					or args[0] is StringName) \
					and str(args[0]).is_empty():
				return "%s() with an empty needle would silently store a plausible-looking answer; pass the text to look for" % kind
			if kind in ["count", "countn", "findn",
					"rfind", "rfindn"]:
				return _search_window_issue(kind,
					recv, args)
		"find":
			if is_text and not args.is_empty() \
					and (args[0] is String \
					or args[0] is StringName) \
					and str(args[0]).is_empty():
				return "find() with an empty needle would silently store -1; pass the text to look for"
			# tags.find('y', -1) stored -1: Array.find
			# reads a negative from as past the end,
			# where String.find and the packed find read
			# it from the end and find the value.
			if recv is Array and args.size() == 2:
				var from_at = _danger_int(args[1])
				if from_at != null and int(from_at) < 0:
					return "find(value, %d) on an array would silently store -1; a negative from does not read from the end here - use rfind() or a from of 0 or more" % int(from_at)
			if is_text:
				return _search_window_issue(kind,
					recv, args)
		"sign":
			if args.is_empty() and (recv is Vector2 \
					or recv is Vector3 or recv is Vector4):
				return _nan_issue("sign", vals)
		"min", "max":
			# v.min(other) with a NaN component stored a
			# NaN vector the coerce then refused unnamed;
			# name it like the scalar min/max guard.
			if args.size() == 1 and (recv is Vector2 \
					or recv is Vector3 or recv is Vector4 \
					or recv is Color):
				return _nan_issue(kind, vals)
			if (recv is Array or _danger_is_packed(recv)) \
					and args.is_empty():
				if recv.size() == 0:
					return "%s() on an empty array would store null with an engine error; check the array is not empty first" % kind
				# A NaN element is silently skipped
				# unless it comes first ([5.0, NAN]
				# .min() stored 5), like the global
				# min/max NaN operand.
				for el in recv:
					if el is float and is_nan(el):
						return "%s() on an array holding NaN would silently ignore it and store a plausible-looking result — check for invalid math (sqrt of a negative, 0.0 / 0.0)" % kind
		"hex_decode":
			if not is_text or not args.is_empty():
				return ""
			var hex_text := str(recv)
			var hex_ok := hex_text.length() % 2 == 0
			if hex_ok:
				for k in hex_text.length():
					if not hex_text[k] \
							.is_valid_hex_number():
						hex_ok = false
						break
			if not hex_ok:
				return "hex_decode() on this text is not even-length hexadecimal; Expression would store an empty buffer with an engine error — fix the text"
		"json_escape", "c_escape":
			if not is_text or not args.is_empty():
				return ""
			# Every quote/backslash (and, for c_escape, the
			# usual control spellings) gains an escape
			# character, so the output is the input plus one
			# per escapable character — the doubling a chain
			# of these calls compounds. Judged per site, an
			# inner escape is bounded before the next site
			# evaluates it as its receiver.
			var text2 := str(recv)
			var grown2 := text2.length() \
				+ text2.count("\"") + text2.count("\\")
			if kind == "c_escape":
				grown2 += text2.count("'") \
					+ text2.count("\n") + text2.count("\r") \
					+ text2.count("\t")
			if grown2 > _DANGER_ALLOC_CAP:
				return "%s() would build over %d characters before any result cap; escape shorter text" % [kind, _DANGER_ALLOC_CAP]
		"hex_encode":
			if typeof(recv) != TYPE_PACKED_BYTE_ARRAY \
					or not args.is_empty():
				return ""
			if (recv as PackedByteArray).size() \
					> _DANGER_ALLOC_CAP / 2:
				return "hex_encode() would build over %d characters before any result cap; encode fewer bytes" % _DANGER_ALLOC_CAP
		"indent":
			if not is_text or args.size() != 1 \
					or not (args[0] is String \
						or args[0] is StringName):
				return ""
			var lines := str(recv).count("\n") + 1
			if str(recv).length() + lines \
					* str(args[0]).length() \
					> _DANGER_ALLOC_CAP:
				return "indent() would build over %d characters before any result cap (the prefix repeats on every line); indent with a shorter prefix" % _DANGER_ALLOC_CAP
		"decompress", "decompress_dynamic":
			if typeof(recv) != TYPE_PACKED_BYTE_ARRAY \
					or args.size() > 2:
				return ""
			# Defaults are judged too: both default to
			# FastLZ mode 0 (dynamic FastLZ is
			# unsupported and errors), and
			# decompress_dynamic() declares an
			# unlimited cap.
			var declared = _danger_int(args[0]) \
				if args.size() >= 1 else -1
			var mode = _danger_int(args[1]) \
				if args.size() >= 2 else 0
			if declared == null or mode == null:
				return ""
			if int(declared) <= 0 \
					or int(declared) > _DANGER_ALLOC_CAP:
				return "%s(%d, ...) declares an output size outside 1-%d bytes; Expression would allocate it or store an empty buffer with an engine error — declare the real size" % [kind, int(declared), _DANGER_ALLOC_CAP]
			if kind == "decompress" \
					and (int(mode) < 0 or int(mode) > 4):
				return "decompress() mode %d is not a compression mode (0-4); Expression would store an empty buffer with an engine error" % int(mode)
			if kind == "decompress_dynamic" \
					and int(mode) not in [1, 3, 4]:
				return "decompress_dynamic() mode %d is unsupported (only DEFLATE 1, GZIP 3 and Brotli 4 decompress dynamically); Expression would store an empty buffer with an engine error" % int(mode)
			if kind == "decompress_dynamic" \
					and int(mode) == 4:
				return "decompress_dynamic() with Brotli (mode 4) cannot be judged safely: truncated Brotli hangs the engine in an error loop, and Brotli has no framing to validate first — use decompress(exact_size, 4) instead"
			return _decompress_issue(kind, recv,
				int(declared), int(mode))
		"compress":
			if typeof(recv) != TYPE_PACKED_BYTE_ARRAY \
					or args.size() > 1:
				return ""
			var cmode = _danger_int(args[0]) \
				if args.size() == 1 else 0
			if cmode != null and (int(cmode) < 0
					or int(cmode) > 4):
				return "compress() mode %d is not a compression mode (0-4); Expression would store an empty buffer with an engine error" % int(cmode)
			if cmode != null and int(cmode) == 4:
				return "compress(4) cannot compress: Brotli is decompression-only in the engine, so Expression would store an empty buffer with engine errors — compress with mode 0-3 instead"
		"format_method":
			if not is_text or args.is_empty() \
					or args.size() > 2:
				return ""
			var fmt_leak := _text_leak_issue(args[0],
				"format()")
			if fmt_leak != "":
				return fmt_leak
			var placeholder := str(args[1]) \
				if args.size() == 2 \
				and (args[1] is String
				or args[1] is StringName) else "{_}"
			var missing := _format_missing_issue(
				str(recv), args[0], placeholder)
			if missing != "":
				return missing
			return _format_expansion_issue(str(recv),
				args[0], placeholder)
		"duplicate":
			if not (recv is Array
					or recv is Dictionary
					or _danger_is_packed(recv)) \
					or args.size() > 1:
				return ""
			return _cyclic_issue("duplicate", recv)
		"set":
			if args.size() != 2:
				return ""
			if recv is Array or _danger_is_packed(recv):
				var at3 = _danger_int(args[0])
				if at3 == null:
					return ""
				if int(at3) < 0 \
						or int(at3) >= recv.size():
					return "set(%d, ...) is outside this %d-element array; Expression would store null with an engine error — check the index" % [int(at3), recv.size()]
				return _typed_value_issue(recv, args[1],
					"set")
			if recv is Dictionary:
				return _typed_dict_issue(recv, args[0],
					args[1], "set")
		"append", "push_back", "push_front", "fill":
			if not (recv is Array
					or _danger_is_packed(recv)) \
					or args.size() != 1:
				return ""
			return _typed_value_issue(recv, args[0], kind)
		"assign":
			if not (recv is Array
					or _danger_is_packed(recv)) \
					or args.size() != 1 \
					or not (args[0] is Array
					or _danger_is_packed(args[0])):
				return ""
			if args[0].size() > _DANGER_ALLOC_CAP:
				return "assign() of %d elements would build past the %d-element intermediate cap; assign fewer elements" % [args[0].size(), _DANGER_ALLOC_CAP]
			for item in args[0]:
				var item_issue := _typed_value_issue(
					recv, item, "assign")
				if item_issue != "":
					return item_issue
		"get_string_from_utf16", "get_string_from_utf32":
			if typeof(recv) != TYPE_PACKED_BYTE_ARRAY \
					or not args.is_empty():
				return ""
			var raw: PackedByteArray = recv
			var unit := 2 if kind.ends_with("16") else 4
			if raw.size() % unit != 0:
				return "%s() on %d bytes is not whole %s text; Expression would store replacement characters with an engine error — check the bytes" % [kind, raw.size(), "UTF-16" if unit == 2 else "UTF-32"]
			var at := 0
			while at < raw.size():
				var cp := raw.decode_u16(at) if unit == 2 \
					else raw.decode_u32(at)
				if cp == 0 or (unit == 4 and (cp > 0x10ffff
						or (cp >= 0xd800 and cp <= 0xdfff))):
					return "%s() on these bytes is not valid %s text; Expression would store replacement characters with an engine error — check the bytes" % [kind, "UTF-16" if unit == 2 else "UTF-32"]
				if unit == 2 and cp >= 0xd800 \
						and cp <= 0xdbff:
					if at + 4 > raw.size():
						return "get_string_from_utf16() ends in an unpaired surrogate; Expression would store replacement characters with an engine error — check the bytes"
					var lo := raw.decode_u16(at + 2)
					if lo < 0xdc00 or lo > 0xdfff:
						return "get_string_from_utf16() holds an unpaired surrogate; Expression would store replacement characters with an engine error — check the bytes"
					at += 2
				elif unit == 2 and cp >= 0xdc00 \
						and cp <= 0xdfff:
					return "get_string_from_utf16() holds an unpaired surrogate; Expression would store replacement characters with an engine error — check the bytes"
				at += unit
		"to_ascii_buffer":
			if not is_text or not args.is_empty():
				return ""
			var text := str(recv)
			for k in text.length():
				if text.unicode_at(k) > 127:
					return "to_ascii_buffer() on text with non-ASCII characters would store spaces with an engine error; use to_utf8_buffer() for this text"
		"get_string_from_utf8":
			if typeof(recv) != TYPE_PACKED_BYTE_ARRAY \
					or not args.is_empty():
				return ""
			if (recv as PackedByteArray).has(0) \
					or not DatumIO._is_valid_utf8(recv):
				return "get_string_from_utf8() on these bytes is not valid UTF-8 text; Expression would store replacement characters with an engine error — check the bytes"
		_:
			if kind.begins_with("encode_"):
				if typeof(recv) \
						!= TYPE_PACKED_BYTE_ARRAY \
						or args.is_empty():
					return ""
				var off2 = _danger_int(args[0])
				if off2 == null:
					return ""
				var need2 := 0
				if kind == "encode_var":
					if args.size() < 2:
						return ""
					# Judging the size with var_to_bytes
					# itself error-spammed on cyclic
					# values and stored -1 for objects.
					var enc_issue := _serialize_issue(
						"encode_var", args[1])
					if enc_issue != "":
						return enc_issue
					need2 = var_to_bytes(args[1]).size()
				elif _DECODE_SIZES.has(
						"decode" + kind.substr(6)):
					need2 = int(_DECODE_SIZES[
						"decode" + kind.substr(6)])
				else:
					return ""
				if int(off2) < 0 or int(off2) + need2 \
						> (recv as PackedByteArray) \
							.size():
					return "%s(%d, ...) does not fit in this %d-byte buffer; Expression would store null/-1 with an engine error — check the offset" % [kind, int(off2), (recv as PackedByteArray).size()]
				return ""
			if _DECODE_SIZES.has(kind):
				if typeof(recv) \
						!= TYPE_PACKED_BYTE_ARRAY \
						or args.is_empty():
					return ""
				var off = _danger_int(args[0])
				if off == null:
					return ""
				var need := int(_DECODE_SIZES[kind])
				if int(off) < 0 or int(off) + need \
						> (recv as PackedByteArray) \
							.size():
					return "%s(%d) is outside this %d-byte buffer; Expression would store 0 with an engine error — check the offset" % [kind, int(off), (recv as PackedByteArray).size()]
				if kind in ["decode_var", "decode_var_size"]:
					return _variant_bytes_issue(recv,
						int(off), false, kind)
	return ""

## Why hash()/duplicate() on this value must not
## execute, "" when it is small, shallow and
## object-free. A cyclic cell printed "Max recursion
## reached" and stored the truncated hash/copy; a
## shared DAG expands per occurrence, so the walk
## carries the same budget as serialization.
static func _cyclic_issue(kind: String,
		v: Variant) -> String:
	var state := {"budget": _DANGER_ALLOC_CAP,
		"issue": ""}
	_serialize_walk(state, v, 0)
	if str(state.issue) == "":
		return ""
	return "%s() %s; Expression would store a truncated result with an engine error — use a smaller, plain value" % [kind, str(state.issue)]

## Why putting this value into this typed/packed
## array must not execute, "" when it fits cleanly.
## An incompatible value printed an engine ERROR and
## stored null / the Error code 31 (append("x") into
## an int array), a float silently truncated into an
## int array, and 300 wrapped to 44 in a byte array.
static func _typed_value_issue(recv: Variant,
		value: Variant, kind: String) -> String:
	var want := -1
	var want_name := ""
	if recv is Array:
		if not (recv as Array).is_typed():
			return ""
		want = (recv as Array).get_typed_builtin()
		if want == TYPE_NIL:
			if value is Object or value == null:
				return ""
			return "%s() would put a plain value into this object-typed array; Expression would store null with an engine error — convert the value first" % kind
		want_name = type_string(want)
	else:
		match typeof(recv):
			TYPE_PACKED_BYTE_ARRAY:
				want = TYPE_INT
				want_name = "byte (0-255)"
				if not _int_in_range(value, 0, 255):
					return _typed_mismatch(kind,
						value, want_name)
				return ""
			TYPE_PACKED_INT32_ARRAY:
				want = TYPE_INT
				want_name = "32-bit int"
				if not _int_in_range(value,
						-2147483648, 2147483647):
					return _typed_mismatch(kind,
						value, want_name)
				return ""
			TYPE_PACKED_INT64_ARRAY:
				want = TYPE_INT
				want_name = "int"
			TYPE_PACKED_FLOAT32_ARRAY, \
					TYPE_PACKED_FLOAT64_ARRAY:
				want = TYPE_FLOAT
				want_name = "float"
			TYPE_PACKED_STRING_ARRAY:
				want = TYPE_STRING
				want_name = "String"
			TYPE_PACKED_VECTOR2_ARRAY:
				want = TYPE_VECTOR2
				want_name = "Vector2"
			TYPE_PACKED_VECTOR3_ARRAY:
				want = TYPE_VECTOR3
				want_name = "Vector3"
			TYPE_PACKED_VECTOR4_ARRAY:
				want = TYPE_VECTOR4
				want_name = "Vector4"
			TYPE_PACKED_COLOR_ARRAY:
				want = TYPE_COLOR
				want_name = "Color"
			_:
				return ""
	if _value_fits_type(value, want):
		return ""
	return _typed_mismatch(kind, value, want_name)

static func _typed_mismatch(kind: String,
		value: Variant, want_name: String) -> String:
	return "%s() would put a %s into this %s array; Expression would store null or the Error code 31 with an engine error, or silently convert it — convert the value first" % [kind, type_string(typeof(value)), want_name]

static func _int_in_range(value: Variant,
		lo: int, hi: int) -> bool:
	if value is int:
		return value >= lo and value <= hi
	if value is float and is_finite(value) \
			and value == floor(value):
		return value >= float(lo) and value <= float(hi)
	return false

## Clean fit only: a float truncating into an int
## slot or an int stringifying into a String slot is
## the silent conversion being refused, not a fit.
static func _value_fits_type(value: Variant,
		want: int) -> bool:
	match want:
		TYPE_INT:
			return value is int or (value is float
				and is_finite(value)
				and value == floor(value)
				and absf(value) < 9.223372036854776e18)
		TYPE_FLOAT:
			return value is int or value is float
		TYPE_BOOL:
			return value is bool
		TYPE_STRING, TYPE_STRING_NAME:
			return value is String \
				or value is StringName
		TYPE_NODE_PATH:
			return value is NodePath \
				or value is String \
				or value is StringName
		TYPE_OBJECT:
			return value is Object or value == null
	return typeof(value) == want

## Typed-dictionary set(): same mismatch family.
static func _typed_dict_issue(recv: Dictionary,
		key: Variant, value: Variant,
		kind: String) -> String:
	if not recv.is_typed():
		return ""
	var key_type := recv.get_typed_key_builtin()
	if key_type != TYPE_NIL \
			and not _value_fits_type(key, key_type):
		return "%s() would use a %s key in this %s-keyed dictionary; Expression would store null with an engine error — convert the key first" % [kind, type_string(typeof(key)), type_string(key_type)]
	var value_type := recv.get_typed_value_builtin()
	if value_type != TYPE_NIL \
			and not _value_fits_type(value, value_type):
		return "%s() would put a %s into this %s-valued dictionary; Expression would store null with an engine error — convert the value first" % [kind, type_string(typeof(value)), type_string(value_type)]
	return ""

## Why this String.format() placeholder has no value,
## "" when every placeholder resolves. A typo'd key
## ("{name} has {hp} hp".format({"name": name}))
## stored the literal "{hp}" text, and an index past
## the array stored "{2}" — the placeholder leak the
## str() null/NaN guards refuse under another name.
## Only identifier/index keys are judged; literal
## braces with other text inside stay literal.
static func _format_missing_issue(pattern: String,
		values: Variant, placeholder: String) -> String:
	if not (values is Dictionary or values is Array):
		return ""
	var split_at := placeholder.find("_")
	if split_at < 0:
		return ""
	var pre := placeholder.substr(0, split_at)
	var post := placeholder.substr(split_at + 1)
	if pre.is_empty() and post.is_empty():
		return ""
	var at := 0
	while at < pattern.length():
		var open_at := pattern.find(pre, at) \
			if not pre.is_empty() else at
		if open_at < 0:
			break
		var key_start := open_at + pre.length()
		var close_at := pattern.find(post, key_start) \
			if not post.is_empty() else key_start
		if close_at < 0:
			break
		var key := pattern.substr(key_start,
			close_at - key_start)
		if key.is_valid_identifier() \
				or key.is_valid_int():
			var found := false
			if values is Dictionary:
				var dict: Dictionary = values
				found = dict.has(key) \
					or dict.has(StringName(key)) \
					or (key.is_valid_int() \
					and dict.has(key.to_int()))
			elif key.is_valid_int():
				var idx := key.to_int()
				found = idx >= 0 \
					and idx < (values as Array).size()
			if not found:
				return "format() has no value for the placeholder %s%s%s; Expression would silently store it as literal text - check the key" % [pre, key, post]
		at = close_at + maxi(1, post.length())
	return ""

## Why this String.format() would allocate past the
## cap, "" when the expansion is bounded. A pattern
## repeating one placeholder ("{x}" x1000 with a
## 2000-character value) built megabytes before any
## result cap, like replace()/join() did.
static func _format_expansion_size(pattern: String,
		values: Variant, placeholder: String) -> int:
	if not (values is Dictionary or values is Array):
		return 0
	var split_at := placeholder.find("_")
	if split_at < 0:
		return 0
	var pre := placeholder.substr(0, split_at)
	var post := placeholder.substr(split_at + 1)
	if pre.is_empty() and post.is_empty():
		return 0
	var total := pattern.length()
	var at := 0
	while at < pattern.length():
		var open_at := pattern.find(pre, at) \
			if not pre.is_empty() else at
		if open_at < 0:
			break
		var key_start := open_at + pre.length()
		var close_at := pattern.find(post, key_start) \
			if not post.is_empty() else key_start
		if close_at < 0:
			break
		var key := pattern.substr(key_start,
			close_at - key_start)
		var found := false
		var replacement: Variant = null
		if values is Dictionary:
			if (values as Dictionary).has(key):
				found = true
				replacement = values[key]
		elif key.is_valid_int():
			var idx := key.to_int()
			if idx >= 0 and idx < (values as Array).size():
				found = true
				replacement = values[idx]
		if found:
			total += _join_part_size(replacement, 0)
			if total > _DANGER_ALLOC_CAP:
				return _DANGER_ALLOC_CAP + 1
		at = close_at + maxi(1, post.length())
	return total

static func _format_expansion_issue(pattern: String,
		values: Variant, placeholder: String) -> String:
	if _format_expansion_size(pattern, values,
			placeholder) > _DANGER_ALLOC_CAP:
		return "format() would build over %d characters before any result cap (a repeated placeholder expands its value every time); format fewer or shorter values" % _DANGER_ALLOC_CAP
	return ""

## --- decompress corrupt-data judgement ---
## Corrupt or truncated compressed data stored an
## empty buffer (silently for FastLZ/ZSTD, with an
## engine ERROR for DEFLATE/GZIP/Brotli), a truncated
## FastLZ stream stored its partial prefix, trailing
## bytes were silently ignored (DEFLATE/GZIP/Brotli)
## or emptied the result (FastLZ/ZSTD), a wrong
## declared size stored empty or a truncated prefix,
## and decompress_dynamic on trailing DEFLATE/GZIP
## bytes or truncated Brotli hung the engine in an
## error-spam loop. Probing the engine to judge is
## therefore not an option for the dynamic spellings,
## so FastLZ and DEFLATE/GZIP are decoded by pure
## parsers here (exact consumption, checksum, real
## output size, output capped before it is built).
## ZSTD frames are parsed structurally (frame/block
## bounds, content size, window cap, exact end) and
## then probed once: a corrupt ZSTD payload returns
## empty silently, never hangs, and the probe result
## size proves the payload. Brotli has no framing to
## parse and no pure decoder is feasible, so exact
## decompress() is probed once (corrupt data prints
## one engine ERROR during judgement, then the
## formula is refused and never executes; trailing
## bytes after a Brotli stream remain silently
## ignored by the engine), while dynamic Brotli is
## refused outright above because probing it hangs.
## FastLZ/ZSTD carry no checksum in these spellings,
## so a flipped literal byte is inherent to the
## format and cannot be judged by anyone.
static func _decompress_issue(kind: String,
		bytes: PackedByteArray, declared: int,
		mode: int) -> String:
	if bytes.is_empty():
		return "%s() on an empty buffer; Expression would store an empty buffer with an engine error — check the bytes" % kind
	if bytes.size() > 2 * _DANGER_ALLOC_CAP + 65536:
		return "%s() on %d compressed bytes is past the %d-byte intermediate cap; decompress smaller data" % [kind, bytes.size(), _DANGER_ALLOC_CAP]
	var decoded := {}
	match mode:
		0:
			decoded = _fastlz_decode(bytes)
		1:
			decoded = _zlib_decode(bytes)
		3:
			decoded = _gzip_decode(bytes)
		2:
			return _zstd_issue(bytes, declared)
		4:
			var probe := bytes.decompress(declared, 4)
			if probe.size() == declared:
				return ""
			if probe.size() > 0:
				return "decompress() declares %d bytes but this Brotli data holds %d; declare the real size" % [declared, probe.size()]
			return "decompress() on this Brotli data is corrupt, truncated, or declares the wrong size (%d); Expression would store an empty buffer with an engine error — check the bytes and declared size" % declared
	if str(decoded.get("issue", "")) != "":
		return "%s() %s; Expression would store an empty or partial buffer — check the bytes" % [kind, str(decoded.issue)]
	var actual: int = (decoded.out as PackedByteArray).size()
	if kind == "decompress_dynamic":
		if actual > declared:
			return "decompress_dynamic() cap %d is smaller than the %d bytes this data holds; Expression would store an empty buffer with an engine error — raise the cap" % [declared, actual]
		return ""
	if actual == declared:
		return ""
	# The FastLZ compressor pads inputs under 16 bytes
	# to a 16-byte literal run of zero bytes; declaring
	# the real (smaller) size is the valid roundtrip.
	if mode == 0 and bool(decoded.get("pad_ok", false)) \
			and actual == 16 and declared < 16:
		var tail_ok := true
		for i in range(declared, 16):
			if int((decoded.out as PackedByteArray)[i]) != 0:
				tail_ok = false
		if tail_ok:
			return ""
	return "decompress() declares %d bytes but this data holds %d; Expression would store an empty or truncated buffer — declare the real size" % [declared, actual]

## Pure FastLZ decode: {out, issue, pad_ok}. Level
## comes from the first byte's top bits (1 or 2; a
## higher level read garbage bytes in the engine).
## Level 2 length extensions loop while the extra
## byte is 255; level 1 takes a single extra byte.
static func _fastlz_decode(
		bytes: PackedByteArray) -> Dictionary:
	var level := (int(bytes[0]) >> 5) + 1
	if level > 2:
		return {"issue": "on FastLZ data with an invalid level byte (%d), which reads garbage bytes in the engine" % int(bytes[0])}
	var out := PackedByteArray()
	var ip := 1
	var ctrl := int(bytes[0]) & 31
	var runs := 0
	var only_literal := true
	while true:
		runs += 1
		if ctrl >= 32:
			only_literal = false
			var length := ctrl >> 5
			var distance := (ctrl & 31) << 8
			if length == 7:
				if ip >= bytes.size():
					return {"issue": "on truncated FastLZ data"}
				var extra := int(bytes[ip])
				ip += 1
				length += extra
				if level == 2:
					while extra == 255:
						if ip >= bytes.size():
							return {"issue": "on truncated FastLZ data"}
						extra = int(bytes[ip])
						ip += 1
						length += extra
			if ip >= bytes.size():
				return {"issue": "on truncated FastLZ data"}
			distance += int(bytes[ip]) + 1
			ip += 1
			if distance > out.size():
				return {"issue": "on corrupt FastLZ data (a match reaches before the start of the output)"}
			if out.size() + length + 2 \
					> _DANGER_ALLOC_CAP:
				return {"issue": "would build over %d bytes" % _DANGER_ALLOC_CAP}
			var from := out.size() - distance
			for i in length + 2:
				out.append(out[from + i])
		else:
			var length := ctrl + 1
			if ip + length > bytes.size():
				return {"issue": "on truncated FastLZ data"}
			if out.size() + length > _DANGER_ALLOC_CAP:
				return {"issue": "would build over %d bytes" % _DANGER_ALLOC_CAP}
			out.append_array(bytes.slice(ip, ip + length))
			ip += length
		if ip >= bytes.size():
			break
		ctrl = int(bytes[ip])
		ip += 1
	return {"out": out, "issue": "",
		"pad_ok": only_literal and runs == 1}

## ZSTD: structural frame parse, then one probe.
static func _zstd_issue(bytes: PackedByteArray,
		declared: int) -> String:
	var pos := 0
	var frames := 0
	var total_fcs := 0
	var all_fcs := true
	while pos < bytes.size():
		if pos + 4 > bytes.size():
			return "decompress() on truncated ZSTD data; Expression would store an empty buffer — check the bytes"
		var magic := bytes.decode_u32(pos)
		if magic >= 0x184d2a50 and magic <= 0x184d2a5f:
			if pos + 8 > bytes.size():
				return "decompress() on truncated ZSTD data; Expression would store an empty buffer — check the bytes"
			var skip := bytes.decode_u32(pos + 4)
			pos += 8
			if skip > bytes.size() - pos:
				return "decompress() on truncated ZSTD data; Expression would store an empty buffer — check the bytes"
			pos += skip
			continue
		if magic != 0xfd2fb528:
			return "decompress() on data that is not a ZSTD frame; Expression would store an empty buffer — check the bytes and mode"
		if pos + 5 > bytes.size():
			return "decompress() on truncated ZSTD data; Expression would store an empty buffer — check the bytes"
		var fhd := int(bytes[pos + 4])
		pos += 5
		if fhd & 0x08:
			return "decompress() on corrupt ZSTD data (reserved frame-header bit set); Expression would store an empty buffer — check the bytes"
		var fcs_flag := fhd >> 6
		var single := (fhd >> 5) & 1
		var checksum := (fhd >> 2) & 1
		var dict_size: int = [0, 1, 2, 4][fhd & 3]
		var window := 0
		if single == 0:
			if pos >= bytes.size():
				return "decompress() on truncated ZSTD data; Expression would store an empty buffer — check the bytes"
			var wd := int(bytes[pos])
			pos += 1
			var window_log := 10 + (wd >> 3)
			if window_log > 23:
				return "decompress() on ZSTD data declaring a window over 8 MB, which cannot be judged safely; Expression would allocate it — recompress with a smaller window"
			window = (1 << window_log) \
				+ ((1 << window_log) / 8) * (wd & 7)
		if pos + dict_size > bytes.size():
			return "decompress() on truncated ZSTD data; Expression would store an empty buffer — check the bytes"
		pos += dict_size
		var fcs_size := 0
		if fcs_flag == 0:
			fcs_size = 1 if single == 1 else 0
		elif fcs_flag == 1:
			fcs_size = 2
		elif fcs_flag == 2:
			fcs_size = 4
		else:
			fcs_size = 8
		if pos + fcs_size > bytes.size():
			return "decompress() on truncated ZSTD data; Expression would store an empty buffer — check the bytes"
		if fcs_size > 0:
			var fcs := 0
			for i in fcs_size:
				fcs |= int(bytes[pos + i]) << (8 * i)
			if fcs_flag == 1:
				fcs += 256
			total_fcs += fcs
			if fcs < 0 or total_fcs < 0 \
					or total_fcs > _DANGER_ALLOC_CAP:
				return "decompress() on ZSTD data holding over %d bytes; Expression would allocate past the intermediate cap — decompress smaller data" % _DANGER_ALLOC_CAP
			if single == 1:
				window = fcs
		else:
			all_fcs = false
		pos += fcs_size
		var block_max := 131072
		if window > 0:
			block_max = mini(window, block_max)
		while true:
			if pos + 3 > bytes.size():
				return "decompress() on truncated ZSTD data; Expression would store an empty buffer — check the bytes"
			var header := int(bytes[pos]) \
				| (int(bytes[pos + 1]) << 8) \
				| (int(bytes[pos + 2]) << 16)
			pos += 3
			var last := header & 1
			var block_type := (header >> 1) & 3
			var block_size := header >> 3
			if block_type == 3:
				return "decompress() on corrupt ZSTD data (reserved block type); Expression would store an empty buffer — check the bytes"
			if block_size > block_max:
				return "decompress() on corrupt ZSTD data (a block larger than the window allows); Expression would store an empty buffer — check the bytes"
			var stored := 1 if block_type == 1 \
				else block_size
			if pos + stored > bytes.size():
				return "decompress() on truncated ZSTD data; Expression would store an empty buffer — check the bytes"
			pos += stored
			if last == 1:
				break
		if checksum == 1:
			if pos + 4 > bytes.size():
				return "decompress() on truncated ZSTD data; Expression would store an empty buffer — check the bytes"
			pos += 4
		frames += 1
	if frames == 0:
		return "decompress() on ZSTD data holding no frame; Expression would store an empty buffer — check the bytes"
	if all_fcs and total_fcs != declared:
		return "decompress() declares %d bytes but this ZSTD data holds %d; declare the real size" % [declared, total_fcs]
	var probe := bytes.decompress(declared, 2)
	if probe.size() == declared:
		return ""
	if probe.size() > 0:
		return "decompress() declares %d bytes but this ZSTD data holds %d; declare the real size" % [declared, probe.size()]
	return "decompress() on corrupt ZSTD data; Expression would store an empty buffer — check the bytes"

## Pure zlib (DEFLATE mode 1) decode: header check,
## inflate, Adler-32, exact consumption.
static func _zlib_decode(
		bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 6:
		return {"issue": "on truncated DEFLATE data"}
	var cmf := int(bytes[0])
	var flg := int(bytes[1])
	if (cmf * 256 + flg) % 31 != 0 or (cmf & 15) != 8 \
			or (cmf >> 4) > 7:
		return {"issue": "on data that is not a zlib stream"}
	if flg & 0x20:
		return {"issue": "on zlib data needing a preset dictionary, which the engine cannot supply"}
	var inflated := _inflate(bytes, 2)
	if str(inflated.issue) != "":
		return inflated
	var end_pos: int = inflated.end_pos
	if end_pos + 4 != bytes.size():
		return {"issue": "on DEFLATE data with trailing or missing bytes after the stream"}
	var stored_adler := 0
	for i in 4:
		stored_adler = (stored_adler << 8) \
			| int(bytes[end_pos + i])
	if stored_adler != _adler32(inflated.out):
		return {"issue": "on corrupt DEFLATE data (checksum mismatch)"}
	return {"out": inflated.out, "issue": ""}

## Pure gzip (mode 3) decode: header fields, inflate,
## CRC-32 + input size, exact consumption (a second
## member is trailing data the engine would ignore
## or hang on dynamically).
static func _gzip_decode(
		bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 18:
		return {"issue": "on truncated GZIP data"}
	if int(bytes[0]) != 0x1f or int(bytes[1]) != 0x8b \
			or int(bytes[2]) != 8:
		return {"issue": "on data that is not a GZIP stream"}
	var flg := int(bytes[3])
	if flg & 0xe0:
		return {"issue": "on corrupt GZIP data (reserved header flags set)"}
	var pos := 10
	if flg & 0x04:  # FEXTRA
		if pos + 2 > bytes.size():
			return {"issue": "on truncated GZIP data"}
		var xlen := int(bytes[pos]) \
			| (int(bytes[pos + 1]) << 8)
		pos += 2 + xlen
		if pos > bytes.size():
			return {"issue": "on truncated GZIP data"}
	for flag in [0x08, 0x10]:  # FNAME, FCOMMENT
		if flg & flag:
			while pos < bytes.size() \
					and int(bytes[pos]) != 0:
				pos += 1
			if pos >= bytes.size():
				return {"issue": "on truncated GZIP data"}
			pos += 1
	if flg & 0x02:  # FHCRC
		if pos + 2 > bytes.size():
			return {"issue": "on truncated GZIP data"}
		var stored := int(bytes[pos]) \
			| (int(bytes[pos + 1]) << 8)
		if stored != (_crc32(bytes.slice(0, pos)) & 0xffff):
			return {"issue": "on corrupt GZIP data (header checksum mismatch)"}
		pos += 2
	var inflated := _inflate(bytes, pos)
	if str(inflated.issue) != "":
		return inflated
	var end_pos: int = inflated.end_pos
	if end_pos + 8 != bytes.size():
		return {"issue": "on GZIP data with trailing or missing bytes after the stream"}
	var stored_crc := bytes.decode_u32(end_pos)
	var stored_size := bytes.decode_u32(end_pos + 4)
	if stored_crc != _crc32(inflated.out) \
			or stored_size != (inflated.out as PackedByteArray).size() % 4294967296:
		return {"issue": "on corrupt GZIP data (checksum mismatch)"}
	return {"out": inflated.out, "issue": ""}

static func _adler32(data: PackedByteArray) -> int:
	var a := 1
	var b := 0
	for i in data.size():
		a += int(data[i])
		b += a
		if i % 4096 == 4095:
			a %= 65521
			b %= 65521
	return ((b % 65521) << 16) | (a % 65521)

static func _crc32(data: PackedByteArray) -> int:
	var table: Array = []
	table.resize(256)
	for n in 256:
		var c := n
		for _k in 8:
			c = (c >> 1) ^ (0xedb88320 if c & 1 else 0)
		table[n] = c
	var crc := 0xffffffff
	for i in data.size():
		crc = int(table[(crc ^ int(data[i])) & 0xff]) \
			^ (crc >> 8)
	return crc ^ 0xffffffff

## Pure DEFLATE inflate from `start`, output capped:
## {out, end_pos, issue}. end_pos is the first byte
## after the final block.
static func _inflate(bytes: PackedByteArray,
		start: int) -> Dictionary:
	var state := {"b": bytes, "pos": start,
		"bitbuf": 0, "bitcnt": 0, "issue": "",
		"out": PackedByteArray()}
	while true:
		var bfinal := _inf_bits(state, 1)
		var btype := _inf_bits(state, 2)
		if str(state.issue) != "":
			return {"issue": str(state.issue)}
		if btype == 0:
			_inf_align(state)
			var stream_pos: int = int(state.pos) \
				- (int(state.bitcnt) >> 3)
			if stream_pos + 4 > bytes.size():
				return {"issue": "on truncated DEFLATE data"}
			var length := int(bytes[stream_pos]) \
				| (int(bytes[stream_pos + 1]) << 8)
			var nlength := int(bytes[stream_pos + 2]) \
				| (int(bytes[stream_pos + 3]) << 8)
			if length != (nlength ^ 0xffff):
				return {"issue": "on corrupt DEFLATE data (stored block length check)"}
			stream_pos += 4
			if stream_pos + length > bytes.size():
				return {"issue": "on truncated DEFLATE data"}
			if (state.out as PackedByteArray).size() \
					+ length > _DANGER_ALLOC_CAP:
				return {"issue": "would build over %d bytes" % _DANGER_ALLOC_CAP}
			var stored_out: PackedByteArray = state.out
			stored_out.append_array(bytes.slice(
				stream_pos, stream_pos + length))
			state.out = stored_out
			state.pos = stream_pos + length
			state.bitbuf = 0
			state.bitcnt = 0
		elif btype == 1 or btype == 2:
			var tables := _inf_tables(state, btype)
			if str(state.issue) != "":
				return {"issue": str(state.issue)}
			_inf_block(state, tables[0], tables[1])
			if str(state.issue) != "":
				return {"issue": str(state.issue)}
		else:
			return {"issue": "on corrupt DEFLATE data (reserved block type)"}
		if bfinal == 1:
			break
	var end_pos: int = int(state.pos) \
		- (int(state.bitcnt) >> 3)
	return {"out": state.out, "end_pos": end_pos,
		"issue": ""}

static func _inf_bits(state: Dictionary, count: int) -> int:
	while int(state.bitcnt) < count:
		if int(state.pos) >= (state.b as PackedByteArray).size():
			state.issue = "on truncated DEFLATE data"
			return 0
		state.bitbuf = int(state.bitbuf) \
			| (int((state.b as PackedByteArray)[
				int(state.pos)]) << int(state.bitcnt))
		state.pos = int(state.pos) + 1
		state.bitcnt = int(state.bitcnt) + 8
	var value := int(state.bitbuf) & ((1 << count) - 1)
	state.bitbuf = int(state.bitbuf) >> count
	state.bitcnt = int(state.bitcnt) - count
	return value

static func _inf_align(state: Dictionary) -> void:
	var drop := int(state.bitcnt) % 8
	state.bitbuf = int(state.bitbuf) >> drop
	state.bitcnt = int(state.bitcnt) - drop

## Canonical Huffman table from code lengths, or {}
## with state.issue set (oversubscribed, or
## incomplete past the single-code allowance).
static func _inf_huffman(state: Dictionary,
		lengths: Array) -> Dictionary:
	var counts: Array = []
	counts.resize(16)
	counts.fill(0)
	var total := 0
	for length in lengths:
		if int(length) < 0 or int(length) > 15:
			state.issue = "on corrupt DEFLATE data (bad code length)"
			return {}
		counts[int(length)] = int(counts[int(length)]) + 1
		if int(length) > 0:
			total += 1
	counts[0] = 0
	var left := 1
	for len in range(1, 16):
		left <<= 1
		left -= int(counts[len])
		if left < 0:
			state.issue = "on corrupt DEFLATE data (oversubscribed Huffman code)"
			return {}
	if left > 0 and total != 1:
		state.issue = "on corrupt DEFLATE data (incomplete Huffman code)"
		return {}
	var offsets: Array = []
	offsets.resize(16)
	offsets.fill(0)
	for len in range(1, 15):
		offsets[len + 1] = int(offsets[len]) \
			+ int(counts[len])
	var symbols: Array = []
	symbols.resize(total)
	for symbol in lengths.size():
		var length := int(lengths[symbol])
		if length > 0:
			symbols[int(offsets[length])] = symbol
			offsets[length] = int(offsets[length]) + 1
	return {"counts": counts, "symbols": symbols}

static func _inf_symbol(state: Dictionary,
		table: Dictionary) -> int:
	if (table.symbols as Array).is_empty():
		state.issue = "on corrupt DEFLATE data (missing Huffman code)"
		return -1
	var code := 0
	var first := 0
	var index := 0
	for len in range(1, 16):
		code |= _inf_bits(state, 1)
		if str(state.issue) != "":
			return -1
		var count := int((table.counts as Array)[len])
		if code - first < count:
			return int((table.symbols as Array)[
				index + code - first])
		index += count
		first = (first + count) << 1
		code <<= 1
	state.issue = "on corrupt DEFLATE data (invalid Huffman code)"
	return -1

## [lit_table, dist_table] for a fixed (1) or
## dynamic (2) block.
static func _inf_tables(state: Dictionary,
		btype: int) -> Array:
	if btype == 1:
		var lit_lengths: Array = []
		for symbol in 288:
			lit_lengths.append(8 if symbol < 144
				else 9 if symbol < 256
				else 7 if symbol < 280 else 8)
		var dist_lengths: Array = []
		dist_lengths.resize(32)
		dist_lengths.fill(5)
		return [_inf_huffman(state, lit_lengths),
			_inf_huffman(state, dist_lengths)]
	var hlit := _inf_bits(state, 5) + 257
	var hdist := _inf_bits(state, 5) + 1
	var hclen := _inf_bits(state, 4) + 4
	if str(state.issue) != "":
		return [{}, {}]
	if hlit > 286 or hdist > 30:
		state.issue = "on corrupt DEFLATE data (too many Huffman codes)"
		return [{}, {}]
	var order := [16, 17, 18, 0, 8, 7, 9, 6, 10, 5,
		11, 4, 12, 3, 13, 2, 14, 1, 15]
	var clen_lengths: Array = []
	clen_lengths.resize(19)
	clen_lengths.fill(0)
	for i in hclen:
		clen_lengths[order[i]] = _inf_bits(state, 3)
	if str(state.issue) != "":
		return [{}, {}]
	var clen_table := _inf_huffman(state, clen_lengths)
	if str(state.issue) != "":
		return [{}, {}]
	var lengths: Array = []
	while lengths.size() < hlit + hdist:
		var symbol := _inf_symbol(state, clen_table)
		if str(state.issue) != "":
			return [{}, {}]
		if symbol < 16:
			lengths.append(symbol)
		elif symbol == 16:
			if lengths.is_empty():
				state.issue = "on corrupt DEFLATE data (repeat with no previous length)"
				return [{}, {}]
			var repeat := 3 + _inf_bits(state, 2)
			if lengths.size() + repeat > hlit + hdist:
				state.issue = "on corrupt DEFLATE data (too many code lengths)"
				return [{}, {}]
			for _i in repeat:
				lengths.append(lengths[lengths.size() - 1])
		elif symbol == 17 or symbol == 18:
			var repeat2 := (3 + _inf_bits(state, 3)) \
				if symbol == 17 \
				else (11 + _inf_bits(state, 7))
			if lengths.size() + repeat2 > hlit + hdist:
				state.issue = "on corrupt DEFLATE data (too many code lengths)"
				return [{}, {}]
			for _i in repeat2:
				lengths.append(0)
		else:
			state.issue = "on corrupt DEFLATE data (bad code-length symbol)"
			return [{}, {}]
	if int(lengths[256]) == 0:
		state.issue = "on corrupt DEFLATE data (no end-of-block code)"
		return [{}, {}]
	return [_inf_huffman(state, lengths.slice(0, hlit)),
		_inf_huffman(state, lengths.slice(hlit))]

const _INF_LENGTH_BASE := [3, 4, 5, 6, 7, 8, 9, 10,
	11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59,
	67, 83, 99, 115, 131, 163, 195, 227, 258]
const _INF_LENGTH_EXTRA := [0, 0, 0, 0, 0, 0, 0, 0,
	1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4,
	5, 5, 5, 5, 0]
const _INF_DIST_BASE := [1, 2, 3, 4, 5, 7, 9, 13, 17,
	25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769,
	1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289,
	16385, 24577]
const _INF_DIST_EXTRA := [0, 0, 0, 0, 1, 1, 2, 2, 3,
	3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10,
	11, 11, 12, 12, 13, 13]

static func _inf_block(state: Dictionary,
		lit_table: Dictionary,
		dist_table: Dictionary) -> void:
	var out: PackedByteArray = state.out
	while true:
		var symbol := _inf_symbol(state, lit_table)
		if str(state.issue) != "":
			return
		if symbol < 256:
			if out.size() + 1 > _DANGER_ALLOC_CAP:
				state.issue = "would build over %d bytes" % _DANGER_ALLOC_CAP
				return
			out.append(symbol)
		elif symbol == 256:
			state.out = out
			return
		elif symbol <= 285:
			var length_index := symbol - 257
			var length: int = _INF_LENGTH_BASE[length_index] \
				+ _inf_bits(state,
					_INF_LENGTH_EXTRA[length_index])
			var dist_symbol := _inf_symbol(state,
				dist_table)
			if str(state.issue) != "":
				return
			if dist_symbol > 29:
				state.issue = "on corrupt DEFLATE data (invalid distance code)"
				return
			var distance: int = _INF_DIST_BASE[dist_symbol] \
				+ _inf_bits(state,
					_INF_DIST_EXTRA[dist_symbol])
			if str(state.issue) != "":
				return
			if distance > out.size():
				state.issue = "on corrupt DEFLATE data (a match reaches before the start of the output)"
				return
			if out.size() + length > _DANGER_ALLOC_CAP:
				state.issue = "would build over %d bytes" % _DANGER_ALLOC_CAP
				return
			var from := out.size() - distance
			for i in length:
				out.append(out[from + i])
		else:
			state.issue = "on corrupt DEFLATE data (invalid length code)"
			return

## --- bytes_to_var / str_to_var corrupt-input judgement ---
## bytes_to_var on corrupt/truncated bytes prints engine
## ERRORs and stores null; trailing bytes are silently
## ignored; an object header either errors (plain) or
## instantiates (with_objects), and str_to_var("Object
## (Node,...)") instantiates a live Node from cell text,
## while corrupt text silently stores null and trailing
## junk is dropped ("1 2" stored 1). Probing with the
## real decode would trigger exactly those errors and
## instantiations during judgement, so both spellings
## are validated by pure parsers here: exact consumption,
## depth/element caps, no objects. decode_var shares
## the byte validator at its offset (trailing allowed).
const _VB_FIXED := {5: 8, 6: 8, 7: 16, 8: 16, 9: 12,
	10: 12, 11: 24, 12: 16, 13: 16, 14: 16, 15: 16,
	16: 24, 17: 36, 18: 48, 19: 64, 20: 16}
const _VB_PACKED_SIZE := {29: 1, 30: 4, 31: 8, 32: 4,
	33: 8, 35: 8, 36: 12, 37: 16, 38: 16}

static func _variant_bytes_issue(bytes: PackedByteArray,
		start: int, exact: bool, label: String) -> String:
	if start < 0 or start >= bytes.size():
		return "%s() on %s is empty or truncated; Expression would store null with an engine error — check the bytes" % [label, "an empty buffer" if bytes.is_empty() else "this buffer"]
	var state := {"pos": start,
		"budget": _DANGER_ALLOC_CAP, "issue": ""}
	_vb_value(bytes, state, 0)
	if str(state.issue) != "":
		return "%s() %s; Expression would store null with an engine error — check the bytes" % [label, str(state.issue)]
	if exact and int(state.pos) != bytes.size():
		return "%s() has %d trailing %s after the value, which Expression would silently ignore; pass exactly one encoded value" % [label, bytes.size() - int(state.pos), DatumText.plural(bytes.size() - int(state.pos), "byte", "bytes")]
	return ""

static func _vb_fail(state: Dictionary, why: String) -> void:
	if str(state.issue) == "":
		state.issue = why

static func _vb_need(bytes: PackedByteArray,
		state: Dictionary, count: int) -> bool:
	if int(state.pos) + count > bytes.size():
		_vb_fail(state, "is truncated")
		return false
	return true

static func _vb_u32(bytes: PackedByteArray,
		state: Dictionary) -> int:
	if not _vb_need(bytes, state, 4):
		return 0
	var v := bytes.decode_u32(int(state.pos))
	state.pos = int(state.pos) + 4
	return v

## PackedStringArray entries are C strings: the length
## counts a trailing NUL the plain string form omits.
static func _vb_string(bytes: PackedByteArray,
		state: Dictionary, cstring: bool = false) -> void:
	var length := _vb_u32(bytes, state)
	if str(state.issue) != "":
		return
	var padded := (length + 3) & ~3
	if length > int(state.budget) \
			or int(state.pos) + padded > bytes.size():
		_vb_fail(state, "declares a %d-byte string that does not fit" % length)
		return
	state.budget = int(state.budget) - length
	var raw := bytes.slice(int(state.pos),
		int(state.pos) + length)
	if cstring:
		if length < 1 or raw[length - 1] != 0:
			_vb_fail(state, "holds a corrupt packed string")
			return
		raw = raw.slice(0, length - 1)
	if raw.has(0) or not DatumIO._is_valid_utf8(raw):
		_vb_fail(state, "holds text that is not valid UTF-8")
		return
	state.pos = int(state.pos) + padded

static func _vb_typed_info(bytes: PackedByteArray,
		state: Dictionary, builtin: bool) -> void:
	if builtin:
		var t := _vb_u32(bytes, state)
		if str(state.issue) == "" and (t < 0 or t > 38):
			_vb_fail(state, "declares an invalid element type")
		elif t == TYPE_OBJECT:
			_vb_fail(state, "is typed for objects, which a formula must not decode")
	else:
		_vb_fail(state, "is typed for a class, which a formula must not decode")

static func _vb_value(bytes: PackedByteArray,
		state: Dictionary, depth: int) -> void:
	if str(state.issue) != "":
		return
	if depth > 64:
		_vb_fail(state, "is nested over 64 levels deep")
		return
	state.budget = int(state.budget) - 1
	if int(state.budget) < 0:
		_vb_fail(state, "would build over %d elements/characters" % _DANGER_ALLOC_CAP)
		return
	var header := _vb_u32(bytes, state)
	if str(state.issue) != "":
		return
	var type := header & 0xff
	var flags := header >> 16
	if type > 38 or (header >> 8) & 0xff != 0:
		_vb_fail(state, "starts with a corrupt type header")
		return
	match type:
		TYPE_NIL:
			if flags != 0:
				_vb_fail(state, "has a corrupt null header")
		TYPE_BOOL:
			var v := _vb_u32(bytes, state)
			if flags != 0 or (str(state.issue) == "" \
					and v not in [0, 1]):
				_vb_fail(state, "holds a corrupt boolean")
		TYPE_INT, TYPE_FLOAT:
			if flags not in [0, 1]:
				_vb_fail(state, "has a corrupt number header")
				return
			if _vb_need(bytes, state, 8 if flags == 1 else 4):
				state.pos = int(state.pos) \
					+ (8 if flags == 1 else 4)
		TYPE_STRING, TYPE_STRING_NAME:
			if flags != 0:
				_vb_fail(state, "has a corrupt text header")
				return
			_vb_string(bytes, state)
		TYPE_NODE_PATH:
			if flags != 0 or not _vb_need(bytes, state, 12):
				_vb_fail(state, "has a corrupt NodePath header")
				return
			var names := _vb_u32(bytes, state)
			var subs := _vb_u32(bytes, state)
			var absolute := _vb_u32(bytes, state)
			if names & 0x80000000 == 0 or subs < 0 \
					or subs > _DANGER_ALLOC_CAP \
					or absolute not in [0, 1]:
				_vb_fail(state, "has a corrupt NodePath header")
				return
			var total := (names & 0x7fffffff) + subs
			if total > int(state.budget):
				_vb_fail(state, "would build over %d elements/characters" % _DANGER_ALLOC_CAP)
				return
			state.budget = int(state.budget) - total
			for _i in total:
				_vb_string(bytes, state)
				if str(state.issue) != "":
					return
		TYPE_RID:
			if flags != 0:
				_vb_fail(state, "has a corrupt RID header")
				return
			if _vb_need(bytes, state, 8):
				state.pos = int(state.pos) + 8
		TYPE_OBJECT:
			_vb_fail(state, "encodes an object, which a formula must not decode")
		TYPE_CALLABLE:
			if flags != 0:
				_vb_fail(state, "has a corrupt Callable header")
		TYPE_SIGNAL:
			if flags != 0 or not _vb_need(bytes, state, 12):
				_vb_fail(state, "has a corrupt Signal header")
				return
			for k in 12:
				if bytes[int(state.pos) + k] != 0:
					_vb_fail(state, "encodes a signal on an object, which a formula must not decode")
					return
			state.pos = int(state.pos) + 12
		TYPE_DICTIONARY:
			if flags & ~0xf != 0 or flags & 0x3 == 0x3 \
					or flags & 0xc == 0xc:
				_vb_fail(state, "has a corrupt dictionary header")
				return
			if flags & 0x1: _vb_typed_info(bytes, state, true)
			if flags & 0x2: _vb_typed_info(bytes, state, false)
			if flags & 0x4: _vb_typed_info(bytes, state, true)
			if flags & 0x8: _vb_typed_info(bytes, state, false)
			var count := _vb_u32(bytes, state)
			if str(state.issue) != "":
				return
			if count > int(state.budget) / 2 \
					or count > (bytes.size() \
						- int(state.pos)) / 8:
				_vb_fail(state, "declares %d pairs that do not fit" % count)
				return
			for _i in count:
				_vb_value(bytes, state, depth + 1)
				_vb_value(bytes, state, depth + 1)
				if str(state.issue) != "":
					return
		TYPE_ARRAY:
			if flags not in [0, 1, 2]:
				_vb_fail(state, "has a corrupt array header")
				return
			if flags == 1: _vb_typed_info(bytes, state, true)
			if flags == 2: _vb_typed_info(bytes, state, false)
			var count2 := _vb_u32(bytes, state)
			if str(state.issue) != "":
				return
			if count2 > int(state.budget) \
					or count2 > (bytes.size() \
						- int(state.pos)) / 4:
				_vb_fail(state, "declares %d elements that do not fit" % count2)
				return
			for _i in count2:
				_vb_value(bytes, state, depth + 1)
				if str(state.issue) != "":
					return
		_:
			if _VB_FIXED.has(type):
				if flags != 0:
					_vb_fail(state, "has a corrupt value header")
					return
				var size := int(_VB_FIXED[type])
				if _vb_need(bytes, state, size):
					state.pos = int(state.pos) + size
			elif type == TYPE_PACKED_STRING_ARRAY:
				if flags != 0:
					_vb_fail(state, "has a corrupt packed-array header")
					return
				var count3 := _vb_u32(bytes, state)
				if str(state.issue) != "":
					return
				if count3 > int(state.budget):
					_vb_fail(state, "would build over %d elements/characters" % _DANGER_ALLOC_CAP)
					return
				state.budget = int(state.budget) - count3
				for _i in count3:
					_vb_string(bytes, state, true)
					if str(state.issue) != "":
						return
			elif _VB_PACKED_SIZE.has(type):
				if flags != 0:
					_vb_fail(state, "has a corrupt packed-array header")
					return
				var count4 := _vb_u32(bytes, state)
				if str(state.issue) != "":
					return
				var elem := int(_VB_PACKED_SIZE[type])
				if count4 > int(state.budget) \
						or count4 > (bytes.size() \
							- int(state.pos)) / elem:
					_vb_fail(state, "declares %d elements that do not fit" % count4)
					return
				state.budget = int(state.budget) - count4
				# Packed data pads to a 4-byte boundary.
				var padded := (count4 * elem + 3) & ~3
				if int(state.pos) + padded > bytes.size():
					_vb_fail(state, "is truncated")
					return
				state.pos = int(state.pos) + padded
			else:
				_vb_fail(state, "starts with a corrupt type header")

## Why this text is not exactly one clean variant literal
## for str_to_var(), "" when it is. Grammar mirrors what
## var_to_str() emits (plus spacing / trailing commas):
## null/true/false/inf/nan, numbers in range, quoted
## text with real escapes, &"name", arrays, dictionaries,
## fixed-arity builtin constructors, Packed*Array(...)
## varargs and Array[T]([...]) / Dictionary[K,V]({...}).
## Object(...) is refused by name: it instantiates.
const _SV_CONSTRUCTORS := {"Vector2": 2, "Vector2i": 2,
	"Vector3": 3, "Vector3i": 3, "Vector4": 4,
	"Vector4i": 4, "Rect2": 4, "Rect2i": 4,
	"Transform2D": 6, "Plane": 4, "Quaternion": 4,
	"AABB": 6, "Basis": 9, "Transform3D": 12,
	"Projection": 16, "Color": 4}
const _SV_PACKED := ["PackedByteArray",
	"PackedInt32Array", "PackedInt64Array",
	"PackedFloat32Array", "PackedFloat64Array",
	"PackedStringArray", "PackedVector2Array",
	"PackedVector3Array", "PackedColorArray",
	"PackedVector4Array"]

static func _str_to_var_issue(raw: String) -> String:
	if raw.length() > _DANGER_ALLOC_CAP:
		return "str_to_var() on %d characters would build past the %d-element intermediate cap; parse smaller text" % [raw.length(), _DANGER_ALLOC_CAP]
	var state := {"text": raw, "pos": 0,
		"budget": _DANGER_ALLOC_CAP, "issue": ""}
	_sv_value(state, 0)
	_sv_ws(state)
	if str(state.issue) != "":
		return "str_to_var() %s; Expression would silently store null or a truncated value — check the text" % str(state.issue)
	if int(state.pos) != raw.length():
		return "str_to_var() has trailing text after the value, which Expression would silently ignore; pass exactly one value"
	return ""

static func _sv_fail(state: Dictionary, why: String) -> void:
	if str(state.issue) == "":
		state.issue = why

static func _sv_ws(state: Dictionary) -> void:
	var text: String = state.text
	while int(state.pos) < text.length() \
			and text[int(state.pos)] in " \t\r\n":
		state.pos = int(state.pos) + 1

static func _sv_peek(state: Dictionary) -> String:
	_sv_ws(state)
	var text: String = state.text
	return text[int(state.pos)] \
		if int(state.pos) < text.length() else ""

static func _sv_expect(state: Dictionary, ch: String) -> bool:
	if _sv_peek(state) != ch:
		_sv_fail(state, "does not read as one value (expected '%s')" % ch)
		return false
	state.pos = int(state.pos) + 1
	return true

static func _sv_ident(state: Dictionary) -> String:
	_sv_ws(state)
	var text: String = state.text
	var start := int(state.pos)
	if start >= text.length() \
			or not (text[start].is_valid_identifier() \
				and not text[start].is_valid_int()):
		return ""
	var i := start
	while i < text.length() \
			and (text[i].is_valid_identifier() \
				or text[i].is_valid_int()):
		i += 1
	state.pos = i
	return text.substr(start, i - start)

## One number token; int_only refuses float spellings
## (Vector2i(1.5, 2) / PackedInt32Array(1.5) truncated
## silently), range checks reuse the conversion judge.
static func _sv_number(state: Dictionary,
		int_only: bool) -> void:
	_sv_ws(state)
	var text: String = state.text
	var start := int(state.pos)
	var i := start
	if i < text.length() and text[i] == "-":
		i += 1
	var digits := 0
	while i < text.length() and text[i].is_valid_int():
		i += 1
		digits += 1
	if digits == 0:
		_sv_fail(state, "does not read as one value")
		return
	var is_float := false
	if i < text.length() and text[i] == ".":
		is_float = true
		i += 1
		while i < text.length() \
				and text[i].is_valid_int():
			i += 1
	if i < text.length() and text[i] in "eE":
		var j := i + 1
		if j < text.length() and text[j] in "+-":
			j += 1
		if j < text.length() and text[j].is_valid_int():
			is_float = true
			i = j
			while i < text.length() \
					and text[i].is_valid_int():
				i += 1
	state.pos = i
	if int_only and is_float:
		_sv_fail(state, "holds a fractional number where a whole number belongs, which would truncate silently")
		return
	var token := text.substr(start, i - start)
	var issue := _conversion_text_issue(token,
		"float" if is_float else "int")
	if issue != "":
		_sv_fail(state, "holds a number outside the storable range")

static func _sv_string(state: Dictionary) -> void:
	_sv_ws(state)
	var text: String = state.text
	if int(state.pos) >= text.length() \
			or text[int(state.pos)] != "\"":
		_sv_fail(state, "does not read as quoted text")
		return
	var i := int(state.pos) + 1
	while i < text.length():
		var ch := text[i]
		if ch == "\"":
			state.pos = i + 1
			return
		if ch == "\\":
			if i + 1 >= text.length():
				break
			var esc := text[i + 1]
			if esc in "nrtbfva\\\"'":
				i += 2
				continue
			if esc == "u" or esc == "U":
				var need := 4 if esc == "u" else 6
				var ok := i + 1 + need < text.length()
				if ok:
					for k in need:
						if not text[i + 2 + k] \
								.is_valid_hex_number():
							ok = false
							break
				if not ok:
					_sv_fail(state, "holds a broken unicode escape")
					return
				i += 2 + need
				continue
			_sv_fail(state, "holds an unknown escape '\\\\%s', which would silently drop the backslash" % esc)
			return
		i += 1
	_sv_fail(state, "holds unterminated quoted text")

static func _sv_value(state: Dictionary, depth: int) -> void:
	if str(state.issue) != "":
		return
	if depth > 64:
		_sv_fail(state, "is nested over 64 levels deep")
		return
	state.budget = int(state.budget) - 1
	if int(state.budget) < 0:
		_sv_fail(state, "would build over %d elements" % _DANGER_ALLOC_CAP)
		return
	var ch := _sv_peek(state)
	if ch == "":
		_sv_fail(state, "is empty")
		return
	if ch == "[":
		state.pos = int(state.pos) + 1
		if _sv_peek(state) == "]":
			state.pos = int(state.pos) + 1
			return
		while true:
			_sv_value(state, depth + 1)
			if str(state.issue) != "":
				return
			var sep := _sv_peek(state)
			if sep == ",":
				state.pos = int(state.pos) + 1
				if _sv_peek(state) == "]":
					state.pos = int(state.pos) + 1
					return
				continue
			if sep == "]":
				state.pos = int(state.pos) + 1
				return
			_sv_fail(state, "does not read as one value")
			return
	if ch == "{":
		state.pos = int(state.pos) + 1
		if _sv_peek(state) == "}":
			state.pos = int(state.pos) + 1
			return
		while true:
			_sv_value(state, depth + 1)
			if str(state.issue) != "" \
					or not _sv_expect(state, ":"):
				return
			_sv_value(state, depth + 1)
			if str(state.issue) != "":
				return
			var sep2 := _sv_peek(state)
			if sep2 == ",":
				state.pos = int(state.pos) + 1
				if _sv_peek(state) == "}":
					state.pos = int(state.pos) + 1
					return
				continue
			if sep2 == "}":
				state.pos = int(state.pos) + 1
				return
			_sv_fail(state, "does not read as one value")
			return
	if ch == "\"":
		_sv_string(state)
		return
	if ch == "&":
		state.pos = int(state.pos) + 1
		_sv_string(state)
		return
	if ch == "-" or ch.is_valid_int():
		# -inf is a var_to_str spelling; -nan is not.
		var text: String = state.text
		if text.substr(int(state.pos), 4) == "-inf" \
				and not (int(state.pos) + 4 < text.length() \
					and (text[int(state.pos) + 4] \
						.is_valid_identifier() \
						or text[int(state.pos) + 4] \
							.is_valid_int())):
			state.pos = int(state.pos) + 4
			return
		_sv_number(state, false)
		return
	var word := _sv_ident(state)
	match word:
		"null", "true", "false", "inf", "nan":
			return
		"Object":
			_sv_fail(state, "spells Object(...), which would instantiate a live object from text; a formula must not create objects")
			return
		"NodePath":
			if _sv_expect(state, "("):
				_sv_string(state)
				if str(state.issue) == "":
					_sv_expect(state, ")")
			return
		"RID", "Callable", "Signal":
			if _sv_expect(state, "("):
				_sv_expect(state, ")")
			return
		"Array", "Dictionary":
			if not _sv_expect(state, "["):
				return
			if _sv_ident(state) == "":
				_sv_fail(state, "does not read as a typed container")
				return
			if word == "Dictionary":
				if not _sv_expect(state, ","):
					return
				if _sv_ident(state) == "":
					_sv_fail(state, "does not read as a typed container")
					return
			if not _sv_expect(state, "]") \
					or not _sv_expect(state, "("):
				return
			_sv_value(state, depth + 1)
			if str(state.issue) == "":
				_sv_expect(state, ")")
			return
	if _SV_CONSTRUCTORS.has(word):
		var int_only := word.ends_with("i")
		if not _sv_expect(state, "("):
			return
		for k in int(_SV_CONSTRUCTORS[word]):
			if k > 0 and not _sv_expect(state, ","):
				return
			if _sv_peek(state) == "-" \
					or _sv_peek(state).is_valid_int():
				var text2: String = state.text
				if text2.substr(int(state.pos), 4) == "-inf" \
						or text2.substr(int(state.pos), 3) \
							== "inf" \
						or text2.substr(int(state.pos), 3) \
							== "nan":
					if int_only:
						_sv_fail(state, "holds a non-finite number where a whole number belongs")
						return
					state.pos = int(state.pos) \
						+ (4 if text2[int(state.pos)] == "-" else 3)
				else:
					_sv_number(state, int_only)
			else:
				_sv_fail(state, "does not read as %s(...)" % word)
				return
			if str(state.issue) != "":
				return
		_sv_expect(state, ")")
		return
	if word in _SV_PACKED:
		if not _sv_expect(state, "("):
			return
		if _sv_peek(state) == ")":
			state.pos = int(state.pos) + 1
			return
		while true:
			state.budget = int(state.budget) - 1
			if int(state.budget) < 0:
				_sv_fail(state, "would build over %d elements" % _DANGER_ALLOC_CAP)
				return
			if word == "PackedStringArray":
				_sv_string(state)
			elif word in ["PackedVector2Array",
					"PackedVector3Array",
					"PackedColorArray",
					"PackedVector4Array"]:
				# var_to_str flattens components:
				# PackedVector2Array(1, 1) is one point.
				if _sv_peek(state) == "-" \
						or _sv_peek(state).is_valid_int():
					_sv_number(state, false)
				else:
					_sv_fail(state, "does not read as %s(...)" % word)
					return
			else:
				var before := int(state.pos)
				_sv_number(state, word != "PackedFloat32Array" \
					and word != "PackedFloat64Array")
				if str(state.issue) == "" \
						and word == "PackedByteArray":
					var token: String = (state.text as String) \
						.substr(before, int(state.pos) - before) \
						.strip_edges()
					if token.to_int() < 0 \
							or token.to_int() > 255:
						_sv_fail(state, "holds a byte outside 0-255, which would wrap silently")
						return
			if str(state.issue) != "":
				return
			var sep3 := _sv_peek(state)
			if sep3 == ",":
				state.pos = int(state.pos) + 1
				continue
			if sep3 == ")":
				state.pos = int(state.pos) + 1
				return
			_sv_fail(state, "does not read as %s(...)" % word)
			return
	_sv_fail(state, "does not read as one value")

## Why serializing this value with var_to_bytes() /
## var_to_str() must not execute, "" when it is small,
## shallow and object-free. Cyclic values printed engine
## ERRORs and stored a truncated/empty result; a shared
## DAG expands per occurrence, so the walk carries a
## budget and stops instead of re-walking shared parts.
static func _serialize_issue(kind: String,
		v: Variant) -> String:
	var state := {"budget": _DANGER_ALLOC_CAP, "issue": ""}
	_serialize_walk(state, v, 0)
	if str(state.issue) == "":
		return ""
	return "%s() %s; Expression would store a truncated or empty result with an engine error — serialize a smaller, plain value" % [kind, str(state.issue)]

static func _serialize_walk(state: Dictionary,
		v: Variant, depth: int) -> void:
	if str(state.issue) != "":
		return
	if depth > 64:
		state.issue = "on a value nested over 64 levels deep (cyclic?)"
		return
	state.budget = int(state.budget) - 1
	if int(state.budget) < 0:
		state.issue = "would build over %d bytes/characters" % _DANGER_ALLOC_CAP
		return
	if v is Object:
		state.issue = "on an object, which a formula must not serialize"
		return
	if v is String or v is StringName:
		state.budget = int(state.budget) - str(v).length()
		if int(state.budget) < 0:
			state.issue = "would build over %d bytes/characters" % _DANGER_ALLOC_CAP
		return
	if _danger_is_packed(v):
		state.budget = int(state.budget) - v.size() \
			* (8 if typeof(v) == TYPE_PACKED_STRING_ARRAY else 1)
		if int(state.budget) < 0:
			state.issue = "would build over %d bytes/characters" % _DANGER_ALLOC_CAP
		elif typeof(v) == TYPE_PACKED_STRING_ARRAY:
			for item in v:
				state.budget = int(state.budget) \
					- str(item).length()
				if int(state.budget) < 0:
					state.issue = "would build over %d bytes/characters" % _DANGER_ALLOC_CAP
					return
		return
	if v is Array:
		for item in v:
			_serialize_walk(state, item, depth + 1)
			if str(state.issue) != "":
				return
		return
	if v is Dictionary:
		# By index, never v[key]: hashing a cyclic
		# container key prints a recursive_hash ERROR.
		var dkeys: Array = (v as Dictionary).keys()
		var dvals: Array = (v as Dictionary).values()
		for di in dkeys.size():
			_serialize_walk(state, dkeys[di], depth + 1)
			_serialize_walk(state, dvals[di], depth + 1)
			if str(state.issue) != "":
				return
		return

## Stringified size of one join() part, capped past
## the allocation cap; nested containers count their
## contents in full, as str() prints them. Depth-capped
## so a cyclic part judges huge instead of recursing.
static func _join_part_size(part: Variant,
		depth: int) -> int:
	if depth > 32:
		return _DANGER_ALLOC_CAP + 1
	if part is String or part is StringName:
		return str(part).length()
	if part is Array or _danger_is_packed(part):
		var total := 2
		for item in part:
			total += _join_part_size(item, depth + 1) + 2
			if total > _DANGER_ALLOC_CAP:
				return total
		return total
	if part is Dictionary:
		var total2 := 2
		for key in part:
			total2 += _join_part_size(key, depth + 1) \
				+ _join_part_size(part[key], depth + 1) + 4
			if total2 > _DANGER_ALLOC_CAP:
				return total2
		return total2
	return str(part).length()

## Why hex_to_int()/bin_to_int() on this text would
## clamp, garble or engine-noise, "" when the spelling
## is clean and in range ("ffzz".hex_to_int() stored 0
## with an ERROR, "102".bin_to_int() stored 0 silently,
## a 17-digit hex clamped to int64-max).
static func _radix_issue(raw: String,
		kind: String) -> String:
	var shown := raw if raw.length() <= 40 \
		else raw.substr(0, 37) + "..."
	var t := raw
	var negative := false
	if t.begins_with("-") or t.begins_with("+"):
		negative = t.begins_with("-")
		t = t.substr(1)
	if kind == "hex_to_int" and (t.begins_with("0x")
			or t.begins_with("0X")):
		t = t.substr(2)
	if kind == "bin_to_int" and (t.begins_with("0b")
			or t.begins_with("0B")):
		t = t.substr(2)
	var clean := not t.is_empty()
	for k in t.length():
		var ok_digit := t[k].is_valid_hex_number() \
			if kind == "hex_to_int" else t[k] in "01"
		if not ok_digit:
			clean = false
			break
	if not clean:
		return "%s() on \"%s\" does not read as a %s number; Expression would silently store 0 — fix the text" % [kind, shown, "hexadecimal" if kind == "hex_to_int" else "binary"]
	var digits := t.to_lower().lstrip("0")
	if digits.is_empty():
		return ""
	var too_big := false
	if kind == "hex_to_int":
		too_big = digits.length() > 16 \
			or (digits.length() == 16 and digits \
				> ("8000000000000000" if negative
					else "7fffffffffffffff"))
	else:
		too_big = digits.length() > 64 \
			or (digits.length() == 64 and not (negative
				and digits == "1" + "0".repeat(63)))
	if too_big:
		return "%s() on \"%s\" is past the 64-bit integer range; it would clamp silently — write a smaller value" % [kind, shown]
	return ""

## Width/precision total this %-format would allocate, capped just past the
## allocation cap (0 when the LHS is not a format string: numeric modulo).
## Star width / precision consume RHS arguments in order, exactly as the
## format itself does. A star of int64-min would otherwise wrap absi()
## negative and slip the whole width past the cap, so each star is clamped
## before it is added.
static func _format_alloc_size(vals: Array) -> int:
	if vals.size() != 2 or not (vals[0] is String
			or vals[0] is StringName):
		return 0
	var fmt := str(vals[0])
	var rhs_args: Array = vals[1] \
		if vals[1] is Array else [vals[1]]
	var arg_at := 0
	var total := 0
	var i := 0
	while i < fmt.length():
		if fmt[i] != "%":
			i += 1
			continue
		i += 1
		if i < fmt.length() and fmt[i] == "%":
			i += 1
			continue
		while i < fmt.length() and fmt[i] in "-+ 0#":
			i += 1
		for _pass in 2:
			if i < fmt.length() and fmt[i] == "*":
				i += 1
				if arg_at < rhs_args.size():
					var star = _danger_int(
						rhs_args[arg_at])
					if star != null:
						total += _DANGER_ALLOC_CAP + 1 \
							if int(star) > _DANGER_ALLOC_CAP \
							or int(star) < -_DANGER_ALLOC_CAP \
							else absi(int(star))
				arg_at += 1
			else:
				var width := 0
				while i < fmt.length() \
						and fmt[i].is_valid_int():
					width = mini(width * 10
						+ fmt[i].to_int(),
						_DANGER_ALLOC_CAP + 1)
					i += 1
				total += width
			if _pass == 0 and i < fmt.length() \
					and fmt[i] == ".":
				i += 1
				continue
			break
		if total > _DANGER_ALLOC_CAP:
			return _DANGER_ALLOC_CAP + 1
		# Conversion character consumes one argument.
		if i < fmt.length():
			i += 1
			arg_at += 1
	return total

## Why this %-format would allocate past the cap, ""
## when every width/precision is in range.
static func _format_issue(vals: Array) -> String:
	# '%s' % NAN stored "nan", '%s' % null "<null>",
	# '%d' % NAN int64-min: the same text leak as
	# str(), through the % operator. A pattern with
	# no conversion (only %%) writes none of it.
	if vals.size() == 2 and (vals[0] is String
			or vals[0] is StringName):
		var pattern := str(vals[0]).replace("%%", "")
		if pattern.contains("%"):
			var leak := _text_leak_issue(vals[1],
				"%-format")
			if leak != "":
				return leak
	if _format_alloc_size(vals) > _DANGER_ALLOC_CAP:
		return "this %%-format width/precision would build over %d characters before any result cap; format narrower" % _DANGER_ALLOC_CAP
	return ""

## Characters/elements one allocating danger site
## would build, for the shared per-formula budget in
## _formula_conversion_issue: twenty repeat(90000)
## sites in one array literal each passed the per-site
## cap and allocated 1.8M characters together. Only
## the literal-driven amplifiers are sized here
## (repeat / pad / resize / %-format / format() /
## decompress); the other kinds build from an input
## that is either already stored or the counted
## output of one of these sites, and concatenation
## has its own chain judgement. Called only after
## _danger_issue passed, so every size is in range.
static func _danger_alloc_size(kind: String,
		vals: Array) -> int:
	if kind == "format":
		return _format_alloc_size(vals)
	if vals.is_empty():
		return 0
	var recv: Variant = vals[0]
	var args: Array = vals.slice(1)
	var is_text := recv is String or recv is StringName
	match kind:
		"repeat":
			if is_text and args.size() == 1:
				var count = _danger_int(args[0])
				if count != null and int(count) > 0:
					return str(recv).length() \
						* int(count)
		"lpad", "rpad", "pad_zeros", "pad_decimals":
			if is_text and not args.is_empty():
				var width = _danger_int(args[0])
				if width != null:
					return maxi(str(recv).length(),
						int(width))
		"resize":
			if (recv is Array
					or _danger_is_packed(recv)) \
					and args.size() == 1:
				var size = _danger_int(args[0])
				if size != null and int(size) > 0:
					return int(size)
		"format_method":
			if is_text and not args.is_empty() \
					and args.size() <= 2:
				return _format_expansion_size(
					str(recv), args[0],
					str(args[1]) if args.size() == 2
					and (args[1] is String
						or args[1] is StringName)
					else "{_}")
		"decompress", "decompress_dynamic":
			if typeof(recv) == TYPE_PACKED_BYTE_ARRAY:
				var declared = _danger_int(args[0]) \
					if args.size() >= 1 else -1
				if declared != null \
						and int(declared) > 0:
					return int(declared)
	return 0

## True when a formula result's whole nested content
## (string lengths plus container sizes, shared
## sub-values counted per occurrence, as the stored
## deep copy expands them) passes the result cap.
## The old top-level check let an array of eleven
## 90k strings store 990k characters. Iterative with
## an early exit, so a cyclic or shared-DAG result
## terminates at the cap instead of recursing.
static func _result_too_large(result: Variant,
		cap: int) -> bool:
	var total := 0
	var stack: Array = [result]
	while not stack.is_empty():
		var v: Variant = stack.pop_back()
		if v is String or v is StringName:
			total += str(v).length()
		elif v is Array:
			total += (v as Array).size()
			for item in v:
				stack.append(item)
		elif v is Dictionary:
			total += (v as Dictionary).size()
			for key in v:
				stack.append(key)
				stack.append(v[key])
		elif _danger_is_packed(v):
			total += v.size()
			if typeof(v) == TYPE_PACKED_STRING_ARRAY:
				for item in v:
					total += str(item).length()
					if total > cap:
						return true
		if total > cap:
			return true
	return false

## True when the bounded deep copy of a stored cell
## introduced a "<circular>" / "<nested>" /
## "<truncated>" placeholder the stored value does
## not itself contain: a formula reading that copy
## could store the placeholder literal back as valid
## data (identity formula on a cyclic array cell
## laundered it clean). Both walks are iterative;
## the raw walk tracks visited containers so a cycle
## or shared DAG terminates.
static func _placeholder_introduced(raw: Variant,
		copy: Variant) -> bool:
	var placeholders := ["<circular>", "<nested>",
		"<truncated>"]
	var in_copy := {}
	var stack: Array = [copy]
	while not stack.is_empty():
		var v: Variant = stack.pop_back()
		if v is String and placeholders.has(v):
			in_copy[v] = true
		elif v is Array:
			for item in v:
				stack.append(item)
		elif v is Dictionary:
			for key in v:
				stack.append(key)
				stack.append(v[key])
	if in_copy.is_empty():
		return false
	var seen: Array = []
	stack = [raw]
	while not stack.is_empty():
		var v2: Variant = stack.pop_back()
		if v2 is String and in_copy.has(v2):
			in_copy.erase(v2)
			if in_copy.is_empty():
				return false
		elif v2 is Array or v2 is Dictionary:
			var known := false
			for other in seen:
				if is_same(v2, other):
					known = true
					break
			if known:
				continue
			seen.append(v2)
			if v2 is Array:
				for item in v2:
					stack.append(item)
			else:
				for key in v2:
					stack.append(key)
					stack.append(v2[key])
	return not in_copy.is_empty()

## Per-row conversion refusal, "" when every site
## converts clean text (or a non-string). Argument
## expressions evaluate against this row's inputs —
## pure Expression, and inner sites were judged first,
## so the evaluation itself cannot clamp or noise.
static func _formula_conversion_issue(sites: Array,
		inputs: Array) -> String:
	# Allocating sites share one budget: each site
	# alone under the cap still allocated past it
	# together (twenty repeat(90000) in one literal).
	var alloc_total := 0
	for site in sites:
		if str(site.kind).begins_with("impure:"):
			return "%s() cannot be used inside a checked formula call: checked calls are evaluated before the formula runs, so a mutating or random call would run twice and could pass the check with one value and execute with another — compute it in a separate step" % str(site.kind).substr(7)
		if str(site.kind).begins_with("danger:"):
			var vals: Array = []
			var evaluable := true
			for expr in site.exprs:
				if expr == null:
					evaluable = false
					break
				var dv: Variant = (expr as Expression) \
					.execute(inputs, null, false)
				if (expr as Expression) \
						.has_execute_failed():
					evaluable = false
					break
				vals.append(dv)
			if evaluable:
				var danger := _danger_issue(
					str(site.kind).substr(7), vals,
					int(site.get("growth", 1)),
					bool(site.get("seeded", false)),
					bool(site.get("in_str", false)),
					bool(site.get("bare", false)),
					bool(site.get("in_str_any", false)))
				if danger != "":
					return danger
				alloc_total += _danger_alloc_size(
					str(site.kind).substr(7), vals)
			continue
		for expr in site.exprs:
			if expr == null:
				continue
			var v: Variant = (expr as Expression) \
				.execute(inputs, null, false)
			if (expr as Expression).has_execute_failed():
				continue
			if not (v is String or v is StringName):
				continue
			if str(site.kind) == "builtin":
				# Only the huge-clean spelling logs an
				# engine ERROR inside the failed
				# conversion; other text fails by name
				# in the real execute already.
				if _conversion_text_issue(str(v),
						"int").contains("past the 64-bit"):
					var shown := str(v) \
						if str(v).length() <= 40 \
						else str(v).substr(0, 37) + "..."
					return "a numeric builtin cannot convert \"%s\" (past the 64-bit integer range); convert it with int() after fixing the text" % shown
				continue
			var issue := _conversion_text_issue(str(v),
				str(site.kind))
			if issue != "":
				return issue
	# Specific site refusals above keep priority (they
	# name the join/concat that would build it); the
	# shared budget is the aggregate fallback.
	if alloc_total > _DANGER_ALLOC_CAP:
		return "this formula's allocating calls would build over %d characters/elements together before any result cap; build fewer or shorter values" % _DANGER_ALLOC_CAP
	return ""

## Refusal for adjacent value tokens with no operator between
## them, "" when the token stream is clean. Expression parses
## the first complete expression and silently ignores the
## rest: ".5e" wrote 5.0 (the dangling exponent the scalar
## float path refuses by name), "2n" wrote 2, "1 2" / "n n" /
## "(1)(2)" / "n + 1 2" dropped everything after the first
## value, all with ok=true. Token adjacency is the tell: a
## value (number/string/name/closing bracket) directly
## followed by another value, a prefix "not", or an opening
## bracket that is not a call/index — or a "." followed by a
## number ("1..5", "1 .5") — can only be truncated junk.
## Calls (name "("), indexing (name/string/"]"/"}" "["),
## property access ("." name), dict/array separators and the
## word operators and/or/in/is stay legal; everything else
## is left for the Expression parser to judge.
static func _formula_trailing_junk(text: String) -> String:
	var numbers := {}
	for tok in _formula_number_tokens(text):
		numbers[int(tok.start)] = int(tok.end)
	var prev := ""  # value kind of previous token, "" = operator/start
	var prev_text := ""
	var depth := 0  # bracket depth: "," / ":" / ")" at depth 0
	# are trailing junk too ("1,2" wrote 1, "1)" wrote 1)
	var i := 0
	var n := text.length()
	while i < n:
		var ch := text[i]
		if ch in " \t\r\n\u000b\u000c":
			i += 1
			continue
		var kind := ""
		var token := ""
		if numbers.has(i):
			kind = "number"
			token = text.substr(i, int(numbers[i]) - i)
			i = int(numbers[i])
		elif ch == "\"" or ch == "'":
			var j := i + 1
			while j < n:
				if text[j] == "\\": j += 1
				elif text[j] == ch: break
				j += 1
			j = mini(j + 1, n)
			kind = "string"
			token = text.substr(i, j - i)
			i = j
		elif ch.is_valid_identifier() and not ch.is_valid_int():
			var j := i
			while j < n and (text[j].is_valid_identifier()
					or text[j].is_valid_int()):
				j += 1
			token = text.substr(i, j - i)
			kind = "binop" if token in ["and", "or", "in", "is"] \
				else "prefix" if token == "not" else "ident"
			i = j
		elif ch == ".":
			kind = "dot"
			token = ch
			i += 1
		elif ch in "([{":
			kind = "open" + ch
			token = ch
			i += 1
		elif ch in ")]}":
			kind = "close"
			token = ch
			i += 1
		elif ch in ",:":
			kind = "sep"
			token = ch
			i += 1
		else:
			kind = "op"
			token = ch
			i += 1
		var prev_is_value := prev in ["number", "string",
			"ident", "close"]
		# `is` after a value is the GDScript type-test
		# operator, which Expression does not support: it
		# parses the left side and silently ignores the
		# rest ("hp is float" stored hp, true into a bool
		# column). A column named `is` still reads as a
		# variable where a value is expected (prev is an
		# operator / start / dot there, never a value).
		if prev_is_value and token == "is" and kind == "binop":
			return "Formula uses 'is' after '%s', which Expression does not support; it would silently ignore it and write the left side — test the value itself instead" \
				% prev_text
		# `not in` after a value is the one comparison
		# operator GDScript spells with two words; the
		# guard rewrite executes it as not (x in y).
		# A lone `not` after a value stays junk.
		if prev_is_value and token == "not" \
				and kind == "prefix":
			var k := i
			while k < n and text[k] \
					in " \t\r\n\u000b\u000c":
				k += 1
			var e := k
			while e < n and (text[e].is_valid_identifier()
					or text[e].is_valid_int()):
				e += 1
			if text.substr(k, e - k) == "in":
				kind = "binop"
		var junk := false
		if prev_is_value and kind in ["number", "string",
				"ident", "prefix"]:
			junk = true
		elif prev_is_value and kind.begins_with("open"):
			junk = not ((kind == "open(" and prev == "ident")
				or (kind == "open[" and prev in ["ident",
					"string", "close"]))
		elif prev == "dot" and kind != "ident":
			junk = true
		elif kind in ["sep", "close"] and depth == 0:
			junk = true
		if junk:
			var shown := token if token.length() <= 24 \
				else token.substr(0, 21) + "..."
			return "Formula has '%s' directly after '%s' with no operator between them; Expression would silently ignore it and write the truncated result — add an operator or remove it" \
				% [shown, prev_text]
		if kind.begins_with("open"):
			depth += 1
		elif kind == "close" and depth > 0:
			depth -= 1
		prev = kind
		prev_text = token if token.length() <= 24 \
			else token.substr(0, 21) + "..."
	return ""
