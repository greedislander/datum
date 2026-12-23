class_name DatumJsonGuard
extends RefCounted
## JSON numeric guards: the pre-parse scans that keep
## Godot's double-based JSON parser from silently changing
## values — big-integer tokens a double cannot spell
## exactly, exponent overflow/underflow rewriting and
## refusal, and the significant-digit limit compare.
## DatumTable's same-name statics delegate here. Runtime-safe,
## no editor dependencies, no DatumTable references.

## Integer tokens in JSON text that a double cannot spell exactly
## (abs past 2^53). Godot's JSON parser reads every number as a
## double, so an unquoted 9007199254740993 from another tool's JSON
## silently became 9007199254740992 on import; our own exports quote
## such ints (and write floats with a fraction), so a hit here is
## always foreign text whose value already changed. Returns the
## offending tokens (capped), ignoring numbers inside strings.
## A fraction/exponent spelling of the same inexact integer
## (9007199254740993e0, 9007199254740993.0,
## 9.007199254740993e15) counts too: it rounded into int
## cells/elements/fields with ok=true while the pure-int
## spelling was refused by name. The canonical sig-15
## spelling (9.99999999999999e16, the 15-significant-digit
## form Excel/%.15g emit, and its 14.1 split
## 99999999999999.9e3) counts too: the gate's split
## alternatives required 2+ integer digits or 15+ fraction
## digits, so exactly that spelling slipped through and
## an int cell stored the neighbouring double, ok=true.
## Only spellings with at most
## 16 significant digits are named — no double serializer
## emits one for the value it rounds to (that takes the
## neighbouring digits), while a 17-digit float spelling
## (1.2345678901234567e20) and exact-integer floats (1e20,
## our own 123456789012345683968.0 export) stay clean.
static var _json_str_re: RegEx
static var _json_num_re: RegEx
static var _json_decorated_gate_re: RegEx
static var _json_decorated_re: RegEx
static var _json_gate_re: RegEx
static func _big_json_ints(text: String) -> Array:
	# A candidate needs 16 consecutive digits; shorter text (the
	# common array cell, ["a1","b"]) cannot hold one, and the regex
	# scan per cell was measurable on a 10k-row import.
	if text.length() < 16: return []
	# Fast path: scan for candidate tokens (16+ digits — shorter
	# ints are always exact) with one regex; only when a pure-int
	# candidate exists, blank out string literals and rescan, so
	# digits inside strings do not count. The old path compiled
	# both regexes and blanked strings on every call: coerce()
	# calls this per array cell, which cost ~100 ms per 10k cells
	# before any element was looked at, and a 10k-row from_json
	# paid a full string-blanking pass plus a RegExMatch per
	# number token in the file. Agrees with the char scan below
	# on valid JSON; only malformed text can differ (an
	# unterminated string's digits are scanned) — the JSON parser
	# refuses such text anyway. Compile failure falls back.
	if _json_num_re == null:
		_json_str_re = RegEx.new()
		_json_num_re = RegEx.new()
		_json_decorated_gate_re = RegEx.new()
		_json_decorated_re = RegEx.new()
		_json_gate_re = RegEx.new()
		# Candidate = a pure-int token in number position (after
		# [ , or :, not followed by . e E). The old bare \d{16,}
		# also matched float fractions (3.1415926535897931), so
		# every own-export from_json with float cells paid the
		# string-blanking rescan below (~50 ms at 10k rows) to
		# find nothing. (No ^ alternative: the multiline anchor
		# made the scan ~6x slower; a bare-number text gets a
		# comma prefix below instead.) The decorated gate is
		# the same idea for fraction/exponent spellings: a
		# mantissa carrying 16+ digits in some split, so ordinary
		# float cells (1.5, 1234567.8910111213) never pay the
		# token scan; only a gate hit blanks strings and
		# evaluates each decorated token exactly.
		# The decorated gate is anchored to number position
		# and possessive: the old unanchored
		# \d{15,}[\d.]*[eE] backtracked over every partition
		# of a long digit run at every start position — a
		# 4000-digit token (or string!) took ~30 s, paid by
		# any import carrying one. A decorated token in valid
		# JSON always follows [ , or : (a bare token gets the
		# comma prefix below), so anchoring loses nothing.
		if _json_str_re.compile("\"(?:\\\\.|[^\"\\\\])*\"") != OK \
				or _json_num_re.compile(
					"[\\[,:]\\s*(-?\\d{16,}+)(?![\\d.eE])") != OK \
				or _json_decorated_gate_re.compile(
					"[\\[,:]\\s*(-?(?:\\d{15,}+[\\d.]*+[eE]"
					+ "|\\d++\\.\\d{15,}+|\\d{16,}+\\.\\d++"
					+ "|\\d{2,14}\\.\\d{2,14}[eE]"
					+ "|\\d\\.\\d{14}[eE]|\\d{14}\\.\\d[eE]))") != OK \
				or _json_decorated_re.compile(
					"[\\[,:]\\s*(-?\\d+(?:\\.\\d+)?(?:[eE][+-]?\\d+)?)") != OK \
				or _json_gate_re.compile(
					"[\\[,:]\\s*-?(?:\\d{16,}+(?![\\d.eE])"
					+ "|\\d{15,}+[\\d.]*+[eE]|\\d++\\.\\d{15,}+"
					+ "|\\d{16,}+\\.\\d++"
					+ "|\\d{2,14}\\.\\d{2,14}[eE]"
					+ "|\\d\\.\\d{14}[eE]|\\d{14}\\.\\d[eE])") != OK:
			_json_str_re = null
			_json_num_re = null
			_json_decorated_gate_re = null
			_json_decorated_re = null
			_json_gate_re = null
	if _json_num_re != null:
		var hay := text
		var fi := 0
		while fi < text.length() and text[fi] in " \t\n\r": fi += 1
		if fi < text.length() and (text[fi] == "-" \
				or (text[fi] >= "0" and text[fi] <= "9")):
			hay = "," + text
		# One combined gate scan first (the pure-int candidate
		# pattern or the decorated gate): the common clean cell
		# paid both regex scans separately, ~2.3x the gate
		# (shared VM, ratio only). A gate hit runs the exact
		# two scans below unchanged.
		if _json_gate_re.search(hay) == null:
			return []
		var found: Array = []
		var stripped := ""
		if _json_num_re.search(hay) != null:
			stripped = _json_str_re.sub(hay, "\"\"", true)
			# search() in a loop, not search_all: search_all
			# materialized a RegExMatch for every candidate
			# in the file before the cap-at-5 break could
			# run (200k 16-digit ints, the first five already
			# over the cap, still built 200k matches).
			var pos := 0
			while found.size() < 5:
				var m := _json_num_re.search(stripped, pos)
				if m == null: break
				pos = maxi(m.get_end(), m.get_start() + 1)
				var token := m.get_string(1)
				var mag := token.trim_prefix("-").lstrip("0")
				if mag.length() > 16 or (mag.length() == 16 and mag > "9007199254740992"):
					found.append(token)
		if found.size() < 5 \
				and _json_decorated_gate_re.search(hay) != null:
			if stripped.is_empty():
				stripped = _json_str_re.sub(hay, "\"\"", true)
			# Iterate the gate matches themselves (expanded
			# to the full token), not every number token in
			# the file: the decorated pattern matched each
			# of 200k ordinary numbers to judge the one
			# candidate shape among them. The gate is the
			# same shape test that decides whether this
			# scan runs at all, so no candidate is lost.
			var pos := 0
			while found.size() < 5:
				var m := _json_decorated_gate_re.search(
					stripped, pos)
				if m == null: break
				var start := m.get_start(1)
				var end := m.get_end(1)
				# The gate may stop at the exponent marker
				# or before it; extend over the rest of
				# the written token.
				if end < stripped.length() \
						and (stripped[end] == "e"
						or stripped[end] == "E"):
					end += 1
				if end > start and (stripped[end - 1] == "e"
						or stripped[end - 1] == "E"):
					if end < stripped.length() \
							and (stripped[end] == "+"
							or stripped[end] == "-"):
						end += 1
					while end < stripped.length() \
							and stripped[end] >= "0" \
							and stripped[end] <= "9":
						end += 1
				pos = maxi(end, m.get_start() + 1)
				var token := stripped.substr(start, end - start)
				if _decorated_big_int(token):
					found.append(token)
		return found
	var out: Array = []
	var i := 0
	var n := text.length()
	while i < n and out.size() < 5:
		var ch := text[i]
		if ch == '"':
			i += 1
			while i < n and text[i] != '"':
				i += 2 if text[i] == "\\" else 1
			i += 1
			continue
		if ch == "-" or (ch >= "0" and ch <= "9"):
			var start := i
			if ch == "-": i += 1
			var digits := 0
			while i < n and text[i] >= "0" and text[i] <= "9":
				i += 1; digits += 1
			var is_int_token := digits > 0
			if i < n and text[i] == ".":
				is_int_token = false
				i += 1
				while i < n and text[i] >= "0" and text[i] <= "9": i += 1
			if i < n and (text[i] == "e" or text[i] == "E"):
				is_int_token = false
				i += 1
				if i < n and (text[i] == "+" or text[i] == "-"): i += 1
				while i < n and text[i] >= "0" and text[i] <= "9": i += 1
			if is_int_token:
				var token := text.substr(start, i - start)
				var mag := token.trim_prefix("-").lstrip("0")
				if mag.length() > 16 or (mag.length() == 16 and mag > "9007199254740992"):
					out.append(token)
			continue
		i += 1
	return out

## True for a fraction/exponent token spelling an integer past
## 2^53 that no double holds exactly, with at most 16
## significant digits (see _big_json_ints). The exact integer
## digit string is rebuilt from the decimal spelling — the
## parsed double has already rounded, so it cannot judge —
## and representability is the odd part fitting 53 bits.
## Overflow-scale spellings are the exponent guard's to name.
static func _decorated_big_int(token: String) -> bool:
	if token.length() < 18: return false
	var body := token.substr(1) if token.begins_with("-") \
		or token.begins_with("+") else token
	# find both spellings: to_lower() copied the token twice
	# per candidate (this runs per numeric XLSX cell too).
	var e_at := body.find("e")
	var e_upper := body.find("E")
	if e_upper >= 0 and (e_at < 0 or e_upper < e_at):
		e_at = e_upper
	if e_at < 0 and not body.contains("."):
		return false
	var mant := body if e_at < 0 else body.left(e_at)
	var exp_val := 0
	if e_at >= 0:
		var exp_text := body.substr(e_at + 1)
		if exp_text.trim_prefix("-").trim_prefix("+") \
				.lstrip("0").length() > 3:
			return false
		exp_val = exp_text.to_int()
	var dot := mant.find(".")
	var frac_len := 0 if dot < 0 else mant.length() - dot - 1
	var digits := (mant if dot < 0 else
		mant.left(dot) + mant.substr(dot + 1)).lstrip("0")
	if digits.is_empty(): return false
	var shift := exp_val - frac_len
	# Integer digit count and significant digits without
	# building the integer string: shift >= 0 appends
	# zeros (sig is digits stripped, tz grows by shift);
	# shift < 0 needs that many trailing zeros in digits
	# and cuts them. Building int_digits (up to 309
	# chars) plus a repeat() per candidate was most of
	# the remaining cost on a file of candidate tokens.
	var int_len := digits.length() + shift
	if int_len < 16 or (shift >= 0 and int_len > 309):
		return false
	var sig_digits: String
	var tz: int
	if shift >= 0:
		sig_digits = digits.rstrip("0")
		tz = shift + digits.length() - sig_digits.length()
	else:
		if -shift >= digits.length(): return false
		# Integer spelling iff every dropped digit is
		# zero: the stripped digits end at or before
		# the cut point.
		sig_digits = digits.rstrip("0")
		if sig_digits.length() > int_len: return false
		tz = int_len - sig_digits.length()
	if sig_digits.length() > 16: return false
	if int_len == 16:
		var int_digits := sig_digits + "0".repeat(tz)
		if int_digits <= "9007199254740992":
			return false
	# Odd part in int64: the value is sig * 10^tz, so its
	# odd part is odd(sig) * 5^tz. sig has at most 16
	# digits (fits int64); strip its factors of two by
	# shifting, then multiply by 5^tz with an early exit
	# past 2^53 (5^23 alone is past it, so tz >= 23 with
	# odd(sig) >= 1 already decides). The old decimal
	# halving rebuilt a digit string per factor of two —
	# most of this function's cost on every candidate
	# token in a big import.
	var odd := sig_digits.to_int()
	while odd % 2 == 0:
		odd /= 2
	for i in tz:
		if odd > 9007199254740992 / 5:
			return true
		odd *= 5
	return odd >= 9007199254740992

## [safe_text, bad_tokens] for JSON text about to reach the
## engine parser. A raw exponent past ~500 makes Godot's parser
## print "WARNING: Exponent too high" with a backtrace into this
## file (a handled data problem looking like an addon fault) and
## misread the value (0e999 -> NaN, a compensating mantissa like
## 0.000…1e999 -> NaN instead of 1e298). Tokens with |exponent|
## past 400 are rewritten to an equivalent safe spelling: zero
## mantissa to 0/-0.0, a compensating mantissa to normalized
## d.dddde<effective>, overflow to ±1e400 (parses as inf, which
## the finite checks then refuse by name), underflow to 0/-0.0.
## bad_tokens (capped) names every number that overflows to inf
## or underflows to 0 — including |exponent| <= 400 forms like
## 1e400 / 1e-400, which parse warning-free but still change
## value — so strict callers refuse/report instead of storing
## the changed number, like _big_json_ints. That includes the
## subnormal band Godot's parser flushes to 0 (1e-310, 5e-324,
## even 2.2250738585072014e-308, and the plain-decimal spelling
## 0.000…1): the scalar float path refuses those by name, so a
## JSON cell/import must not silently store 0 for them either.
## The plain-decimal overflow twin (999…9.0 past 308 digits, no
## exponent at all) counts too: it parsed to inf and an
## editor_meta value imported as silent inf with ok=true.
## Numbers inside strings never count; a malformed number is
## left for the parser to refuse, never rewritten into a valid
## one.
static var _json_exp_tell_re: RegEx
static var _json_exp_cand_re: RegEx
static var _json_exp_re_broken := false
static var _json_zero_run := ""
static func _guard_json_exponents(text: String) -> Array:
	# Actionable tokens only: the old tell (any 3+-digit
	# exponent, a 200-zero run, a 210-digit run) fired on
	# legit scientific floats (1.5e100 in every row) and on
	# one bad token anywhere, and the fallback was a
	# GDScript char walk over the whole text (~0.4 s on a
	# 1 MB rows file, shared VM). The tell below is the
	# shapes that can actually overflow/underflow/flush/
	# warn: exponent magnitude 300+ (eff past the double
	# range, the flushed band, or the |exp| > 400 warning),
	# a 10+-digit integer part with a 3+-digit exponent
	# (99999999999e298), fraction leading zeros with a
	# 3+-digit negative exponent (0.00000001e-302), a
	# 210+-digit run (plain overflow, or 210 digits + e99),
	# and a 200-zero run (plain underflow, or a
	# compensating mantissa with a small exponent). No
	# tell: one native regex search + one substring search
	# and the text is clean. A tell runs the candidate
	# loop: one regex jumps between string literals
	# (skipped) and actionable tokens, so the rest of the
	# text is never walked in GDScript. Compile failure
	# falls back to the char scan below, same judging.
	if _json_zero_run.is_empty():
		_json_zero_run = "0".repeat(200)
	if _json_exp_tell_re == null and not _json_exp_re_broken:
		_json_exp_tell_re = RegEx.new()
		_json_exp_cand_re = RegEx.new()
		if _json_exp_tell_re.compile(
				"[0-9.][eE][+-]?0*(?:[3-9][0-9]{2}|[0-9]{4,})"
				+ "|[0-9]{10,}+(?:\\.[0-9]*+)?[eE]\\+?[0-9]{3,}"
				+ "|\\.0{2,}+[0-9]*+[eE]-[0-9]{3,}"
				+ "|[0-9]{210,}") != OK \
				or _json_exp_cand_re.compile(
				"\"(?:\\\\.|[^\"\\\\])*(?:\"|$)"
				+ "|-?[0-9]{210,}+(?:\\.[0-9]*+)?"
				+ "(?:[eE][+-]?[0-9]*+)?"
				+ "|-?[0-9]++\\.0{200,}+[0-9]*+"
				+ "(?:[eE][+-]?[0-9]*+)?"
				+ "|-?[0-9]++(?:\\.[0-9]*+)?[eE][+-]?0*"
				+ "(?:[3-9][0-9]{2}|[0-9]{4,})"
				+ "|-?[0-9]{10,}+(?:\\.[0-9]*+)?[eE]\\+?[0-9]{3,}"
				+ "|-?[0-9]++\\.0{2,}+[0-9]*+[eE]-[0-9]{3,}") != OK:
			_json_exp_tell_re = null
			_json_exp_cand_re = null
			_json_exp_re_broken = true
	if _json_exp_re_broken:
		return _guard_json_exponents_scan(text)
	if _json_exp_tell_re.search(text) == null \
			and not text.contains(_json_zero_run):
		return [text, []]
	# Few candidates (the usual one-bad-token import):
	# the tell matches locate them (expanded back to the
	# token start; zero-run tokens by native find), and
	# any inside a string are skipped by quote parity,
	# instead of matching every string literal in the
	# file (120k key strings on a 30k-row import cost
	# ~0.7 s of RegExMatch churn). Many candidates take
	# the string-skipping loop below, where parity per
	# candidate would go quadratic.
	var cand_starts: Array = []
	var seen_starts := {}
	var tell_pos := 0
	while cand_starts.size() <= 64:
		var m := _json_exp_tell_re.search(text, tell_pos)
		if m == null:
			break
		var at := _guard_token_start(text, m.get_start())
		if not seen_starts.has(at):
			seen_starts[at] = true
			cand_starts.append(at)
		tell_pos = maxi(m.get_end(), m.get_start() + 1)
	if cand_starts.size() <= 64:
		var zero_at := text.find(_json_zero_run)
		while zero_at >= 0 and cand_starts.size() <= 64:
			var at := _guard_token_start(text, zero_at)
			if not seen_starts.has(at):
				seen_starts[at] = true
				cand_starts.append(at)
			zero_at = text.find(_json_zero_run,
				zero_at + _json_zero_run.length())
	cand_starts.sort()
	if cand_starts.is_empty():
		return [text, []]
	if cand_starts.size() <= 64:
		var few_parts := PackedStringArray()
		var few_bad: Array = []
		var few_copied := 0
		var parity := 0
		var prev_at := 0
		for start in cand_starts:
			# Unescaped quotes since the last candidate
			# toggle string state; slices total the text
			# length once, however many candidates.
			var toggles := _unescaped_quotes(
				text.substr(prev_at, start - prev_at))
			if toggles < 0:
				return _guard_json_exponents_scan(text)
			parity += toggles
			prev_at = start
			if parity % 2 == 1:
				continue
			var judged := _guard_number_token(text, start)
			if str(judged[2]) != "" and few_bad.size() < 5:
				few_bad.append(str(judged[2]))
			if str(judged[1]) != "":
				few_parts.append(
					text.substr(few_copied, start - few_copied))
				few_parts.append(str(judged[1]))
				few_copied = int(judged[0])
		few_parts.append(text.substr(few_copied))
		return ["".join(few_parts), few_bad]
	if text.length() <= 262144:
		# Dense candidates in a small text: the char scan
		# beats matching every candidate/string by regex
		# (20k 1e999 tokens: ~0.4 s scan vs ~0.6 s loop,
		# shared VM). Sparse candidates in a big text
		# take the loop below, which skips the bulk.
		return _guard_json_exponents_scan(text)
	# Replacement pieces joined once: out += piece per bad
	# token was quadratic in the token count (20k 1e999
	# tokens in one array cell/import).
	var out_parts := PackedStringArray()
	var bad: Array = []
	var copied := 0
	var pos := 0
	var n := text.length()
	while pos < n:
		var m := _json_exp_cand_re.search(text, pos)
		if m == null:
			break
		var start := m.get_start()
		var match_end := m.get_end()
		if match_end <= start:
			pos = start + 1
			continue
		if text[start] == '"':
			pos = match_end
			continue
		var judged := _guard_number_token(text, start)
		var tok_end := int(judged[0])
		if str(judged[2]) != "" and bad.size() < 5:
			bad.append(str(judged[2]))
		if str(judged[1]) != "":
			out_parts.append(text.substr(copied, start - copied))
			out_parts.append(str(judged[1]))
			copied = tok_end
		pos = maxi(match_end, tok_end)
	out_parts.append(text.substr(copied))
	return ["".join(out_parts), bad]

## Token start at or before a tell match: walk back over
## the mantissa digits (and one fraction dot with a digit
## before it) and an optional minus sign.
static func _guard_token_start(text: String,
		at: int) -> int:
	var start := at
	while start > 0 and text[start - 1] >= "0" \
			and text[start - 1] <= "9":
		start -= 1
	if start > 1 and text[start - 1] == "." \
			and text[start - 2] >= "0" \
			and text[start - 2] <= "9":
		start -= 1
		while start > 0 and text[start - 1] >= "0" \
				and text[start - 1] <= "9":
			start -= 1
	if start > 0 and text[start - 1] == "-":
		start -= 1
	return start

## Unescaped quote count in a text slice, -1 when an
## escape run is too long to judge by counting (caller
## falls back to the scan). A quote preceded by an odd
## backslash run is escaped, counted by the alternating
## substring counts, each a native scan. Slices start
## right after a candidate token (digit last), so no
## escape run crosses a slice boundary.
static func _unescaped_quotes(slice: String) -> int:
	var quotes := slice.count("\"")
	if quotes == 0:
		return 0
	var escaped := 0
	var slashes := "\\\""
	var sign := 1
	while slice.contains(slashes):
		if slashes.length() > 12:
			# A long backslash run (a string of escaped backslashes):
			# the alternating counts would scan the slice once per run
			# length, and a capped scan would give up into a GDScript
			# char scan of the whole text. Walk quote positions
			# instead (native find jumps); the backslash run before
			# each quote is disjoint from the next quote's, so the
			# walk stays linear.
			var toggles := 0
			var at := slice.find("\"")
			while at >= 0:
				# Trailing-backslash run by native rstrip
				# over a doubling window (walking it in
				# GDScript was per-character again on a
				# 100k-backslash string).
				var run := 0
				var window := 64
				while true:
					var start := maxi(0, at - window)
					var seg := slice.substr(start,
						at - start)
					var trimmed := seg.rstrip("\\")
					run = seg.length() - trimmed.length()
					if not trimmed.is_empty() \
							or start == 0:
						break
					window *= 4
				if run % 2 == 0:
					toggles += 1
				at = slice.find("\"", at + 1)
			return toggles
		escaped += sign * slice.count(slashes)
		sign = -sign
		slashes = "\\" + slashes
	return quotes - escaped

## Char-scan fallback for _guard_json_exponents (regex
## compile failure only): same token judging, walking
## every character and skipping string literals by hand.
static func _guard_json_exponents_scan(text: String) -> Array:
	var out_parts := PackedStringArray()
	var bad: Array = []
	var copied := 0
	var i := 0
	var n := text.length()
	while i < n:
		var ch := text[i]
		if ch == '"':
			i += 1
			while i < n and text[i] != '"':
				i += 2 if text[i] == "\\" else 1
			i += 1
			continue
		if not (ch == "-" or (ch >= "0" and ch <= "9")):
			i += 1
			continue
		var judged := _guard_number_token(text, i)
		var tok_end := int(judged[0])
		if str(judged[2]) != "" and bad.size() < 5:
			bad.append(str(judged[2]))
		if str(judged[1]) != "":
			out_parts.append(text.substr(copied, i - copied))
			out_parts.append(str(judged[1]))
			copied = tok_end
		i = maxi(tok_end, i + 1)
	out_parts.append(text.substr(copied))
	return ["".join(out_parts), bad]

## Judge one number token at text[start]:
## [end, replacement, bad_token]; replacement "" keeps
## the written token, bad_token "" names nothing (the
## caller caps the bad list).
static func _guard_number_token(text: String,
		start: int) -> Array:
	var n := text.length()
	var i := start
	if text[i] == "-": i += 1
	var int_start := i
	while i < n and text[i] >= "0" and text[i] <= "9": i += 1
	var int_part := text.substr(int_start, i - int_start)
	var frac_part := ""
	var malformed := int_part.is_empty()
	if i < n and text[i] == ".":
		var frac_start := i + 1
		var j := frac_start
		while j < n and text[j] >= "0" and text[j] <= "9": j += 1
		if j == frac_start:
			malformed = true
		else:
			frac_part = text.substr(frac_start, j - frac_start)
			i = j
	var exp_text := ""
	if i < n and (text[i] == "e" or text[i] == "E"):
		var j := i + 1
		if j < n and (text[j] == "+" or text[j] == "-"): j += 1
		var exp_start := j
		while j < n and text[j] >= "0" and text[j] <= "9": j += 1
		if j == exp_start:
			malformed = true
		else:
			exp_text = text.substr(i + 1, j - i - 1)
			i = j
	var end := i
	if malformed or exp_text.is_empty() \
			or (int_part.length() > 1 and int_part[0] == "0") \
			or (start > 0 and text[start - 1] not in " \t\n\r[{,:") \
			or (end < n and text[end] not in " \t\n\r,]}"):
		# A malformed number (01e999, 1e999abc) is the
		# parser's to refuse — but it strtod's the exponent
		# first and warns. Name it bad so strict callers
		# refuse before the parser ever sees it.
		if exp_text.is_empty() and i < n and text[i] == "." \
				and i + 1 < n and (text[i + 1] == "e"
					or text[i + 1] == "E"):
			# "1.e999": the fraction is empty, so the exponent
			# was never read above and the token went unnamed
			# to the parser, which warns on the exponent
			# before refusing the malformed number.
			var j := i + 2
			if j < n and (text[j] == "+" or text[j] == "-"):
				j += 1
			var exp_start := j
			while j < n and text[j] >= "0" and text[j] <= "9":
				j += 1
			if j > exp_start:
				var exp_digits1 := text.substr(exp_start,
					j - exp_start).lstrip("0")
				if exp_digits1.length() > 3 \
						or (exp_digits1.length() == 3
							and exp_digits1 > "400"):
					var bad1 := text.substr(start, j - start)
					return [maxi(j, start + 1), "",
						bad1 if bad1.length() <= 48
						else bad1.substr(0, 45) + "..."]
		if not exp_text.is_empty():
			var exp_digits0 := exp_text.trim_prefix("-") \
				.trim_prefix("+").lstrip("0")
			if exp_digits0.length() > 3 or (exp_digits0.length() == 3
					and exp_digits0 > "400"):
				var bad_token := text.substr(start, end - start)
				return [maxi(end, start + 1), "",
					bad_token if bad_token.length() <= 48
					else bad_token.substr(0, 45) + "..."]
		elif not malformed \
				and not (int_part.length() > 1
					and int_part[0] == "0") \
				and (start == 0
					or text[start - 1] in " \t\n\r[{,:") \
				and (end >= n or text[end] in " \t\n\r,]}"):
			# A plain decimal can flush to 0 with no
			# exponent at all (0.000…1 past 300 zeros)
			# or overflow to inf (999…9.0 past 308
			# digits); the scalar path refuses both, so
			# name them here too instead of storing a
			# silent 0/inf. The effective exponent keeps
			# to_float() warning-free and off the common
			# path; the head of the token decides however
			# long it runs (the eff == 308 band probes
			# like the exponent path: the parser is not
			# correctly rounded there).
			var digits0 := int_part + frac_part
			var first_sig0 := -1
			for k in digits0.length() if digits0.length() > 299 else 0:
				if digits0[k] >= "1" and digits0[k] <= "9":
					first_sig0 = k
					break
			var eff0 := int_part.length() - first_sig0 - 1 \
				if first_sig0 >= 0 else 0
			var probe0 := text.substr(start,
				mini(end - start, 420)).to_float() \
				if first_sig0 >= 0 \
					and (eff0 <= -300 or eff0 >= 308) \
				else 1.0
			if probe0 == 0.0 or is_inf(probe0) \
					or is_nan(probe0):
				var bad_token0 := text.substr(start, end - start)
				var replacement0: String = \
					(("-" if text[start] == "-" else "")
					+ "1e400") if is_inf(probe0) \
					else ("-0.0" if text[start] == "-"
						else "0")
				return [maxi(end, start + 1), replacement0,
					bad_token0 if bad_token0.length() <= 48
					else bad_token0.substr(0, 45) + "..."]
		return [maxi(end, start + 1), "", ""]
	var token := text.substr(start, end - start)
	var sign := "-" if token.begins_with("-") else ""
	var exp_digits := exp_text.trim_prefix("-").trim_prefix("+").lstrip("0")
	var exp_val := 1000000000
	if exp_digits.length() <= 9:
		exp_val = exp_text.to_int()
	elif exp_text.begins_with("-"):
		exp_val = -1000000000
	var digits := int_part + frac_part
	var first_sig := -1
	for k in digits.length():
		if digits[k] >= "1" and digits[k] <= "9":
			first_sig = k
			break
	var replacement := ""
	var bad_token := ""
	if first_sig < 0:
		# 0e999 is 0 (the scalar float rule), not the NaN
		# the engine parser makes of it.
		if absi(exp_val) > 400:
			replacement = "-0.0" if sign == "-" else "0"
	else:
		var sig := digits.substr(first_sig)
		var eff := int_part.length() - first_sig - 1 + exp_val
		var overflow := eff > 308 or (eff == 308
			and _sig_above(sig, "1797693134862315807"))
		var underflow := eff < -324 or (eff == -324
			and not _sig_above(sig, "247"))
		# The subnormal band above the underflow line
		# still flushes to 0 in Godot's parser (1e-310,
		# 5e-324, 2.2250738585072014e-308) while 1e-308
		# reads back nonzero — to_float() is the same
		# strtod, so it is the ground truth the scalar
		# path already refuses by. Past |exp| 400 the
		# normalized replacement is what the parser will
		# see, so probe that spelling instead (the raw
		# token could warn).
		if not overflow and eff == 308:
			# The mirror band at the top: the sig limit
			# above is the correctly-rounded threshold,
			# but Godot's parser is not correctly rounded
			# there — 1.7976931348623158e308 (below the
			# limit) parses to inf, so the guard called
			# it clean and an editor_meta value imported
			# as silent inf with ok=true, while the
			# scalar float path refuses the same text.
			# Probe like the flushed band below.
			var probe_top := token
			if absi(exp_val) > 400:
				var mant_top := sig.left(40).rstrip("0")
				if mant_top.is_empty(): mant_top = "1"
				probe_top = sign + mant_top[0] \
					+ ("." + mant_top.substr(1)
						if mant_top.length() > 1 else "") \
					+ "e" + str(eff)
			var top_value := probe_top.to_float()
			if is_inf(top_value) or is_nan(top_value):
				overflow = true
		var flushed := false
		if not overflow and not underflow and eff <= -300:
			var probe := token
			if absi(exp_val) > 400:
				var mant0 := sig.left(40).rstrip("0")
				if mant0.is_empty(): mant0 = "1"
				probe = sign + mant0[0] \
					+ ("." + mant0.substr(1)
						if mant0.length() > 1 else "") \
					+ "e" + str(eff)
			# A long compensating mantissa in this band
			# misreads as NaN instead of 0 (0.000…1e390);
			# either way the stored value would not be
			# the written one.
			var probe_value := probe.to_float()
			flushed = probe_value == 0.0 or is_nan(probe_value)
		if overflow or underflow or flushed:
			bad_token = token if token.length() <= 48 \
				else token.substr(0, 45) + "..."
		if flushed:
			# Explicit 0: a caller that ignores bad_tokens
			# gets the value the parser would have made,
			# never a warning or a NaN.
			replacement = "-0.0" if sign == "-" else "0"
		elif absi(exp_val) > 400:
			if overflow:
				replacement = sign + "1e400"
			elif underflow:
				replacement = "-0.0" if sign == "-" else "0"
			else:
				# Trim/cap the mantissa: a 700-digit fraction
				# makes the parser warn and flush to 0 all
				# over again; 40 digits decide any double.
				var mant := sig.left(40).rstrip("0")
				if mant.is_empty(): mant = "1"
				replacement = sign + mant[0] \
					+ ("." + mant.substr(1) if mant.length() > 1 else "") \
					+ "e" + str(eff)
	return [end, replacement, bad_token]

## Is the significant-digit string sig (first digit nonzero,
## value sig[0].sig[1:]…) strictly above the same-form limit?
static func _sig_above(sig: String, limit: String) -> bool:
	var a := sig.rstrip("0")
	var b := limit.rstrip("0")
	var width := maxi(a.length(), b.length())
	return a.rpad(width, "0") > b.rpad(width, "0")

## Refusal text for a _guard_json_exponents bad token, the
## exponent twin of the big-integer message.
static func _json_exponent_error(token: String) -> String:
	return "number %s is outside the finite JSON number range (overflow/underflow); quote it as \"%s\" to keep it exact text" % [token, token]

## True when JSON text holds a real \u0000 string escape.
## Godot's parser replaces it with U+FFFD and prints a Unicode
## parsing error, so a foreign string "a\u0000b" imported as
## "a\ufffdb" with ok=true — the exact silent change the
## numeric guards exist to name. An escaped backslash before
## it ("\\u0000" in the raw text) is literal text, not a
## NUL: the backslash run before the escape decides parity.
static func _json_has_nul_escape(text: String) -> bool:
	return bool(_json_nul_replaced(text)[1])

## True when JSON text holds a real unpaired-surrogate
## escape (\ud800 without its \udc00-\udfff partner, or a
## lone low surrogate). Godot's parser refuses the whole
## document for one, so a foreign file with a single
## damaged string imported nothing under a generic "not
## a Datum JSON object".
static func _json_has_unpaired_surrogate(
		text: String) -> bool:
	return bool(_json_nul_replaced(text)[2])

## [text with real \u0000 and unpaired-surrogate escapes
## rewritten to \ufffd, had_nul, had_surrogate]: the
## value the import can store, without the parser's
## Unicode-error spam or whole-document refusal. A valid
## surrogate pair and an escaped backslash before the
## escape ("\\ud800" in the raw text is literal text)
## are left exactly as written. Callers name the loss.
static func _json_nul_replaced(text: String) -> Array:
	# Candidate escapes only: \u0000, or \udXXX / \uDXXX
	# (the surrogate range). A file escaping every
	# character as \uXXXX pays two native finds per
	# candidate, never a per-character walk.
	var parts := PackedStringArray()
	var copied := 0
	var had_nul := false
	var had_surrogate := false
	var pos := 0
	while true:
		var at := -1
		for needle in ["\\u0000", "\\ud", "\\uD"]:
			var hit := text.find(needle, pos)
			if hit >= 0 and (at < 0 or hit < at):
				at = hit
		if at < 0 or at + 6 > text.length():
			break
		var code := 0
		var hex_ok := true
		for k in range(at + 2, at + 6):
			var digit := "0123456789abcdef".find(
				text[k].to_lower())
			if digit < 0:
				hex_ok = false
				break
			code = code * 16 + digit
		if not hex_ok or (code != 0
				and (code < 0xD800 or code > 0xDFFF)):
			pos = at + 1
			continue
		# Backslash-run parity decides real vs literal:
		# an odd run before the escape's own backslash
		# means that backslash is itself escaped.
		var run := 0
		var k := at - 1
		while k >= 0 and text[k] == "\\":
			run += 1
			k -= 1
		if run % 2 != 0:
			pos = at + 1
			continue
		if code >= 0xD800 and code <= 0xDBFF \
				and at + 12 <= text.length() \
				and text.substr(at + 6, 2) == "\\u":
			# A high surrogate with a low partner right
			# behind it is one valid character.
			var low := 0
			var low_ok := true
			for j in range(at + 8, at + 12):
				var digit := "0123456789abcdef".find(
					text[j].to_lower())
				if digit < 0:
					low_ok = false
					break
				low = low * 16 + digit
			if low_ok and low >= 0xDC00 \
					and low <= 0xDFFF:
				pos = at + 12
				continue
		if code == 0:
			had_nul = true
		else:
			had_surrogate = true
		parts.append(text.substr(copied, at - copied))
		parts.append("\\ufffd")
		copied = at + 6
		pos = at + 6
	if not had_nul and not had_surrogate:
		return [text, false, false]
	parts.append(text.substr(copied))
	return ["".join(parts), had_nul, had_surrogate]

## Foreign JSON spellings Godot's parser refuses whole:
## Python's json.dump writes NaN / Infinity / -Infinity for
## non-finite floats by default, and hand-edited JSONC
## (VS Code) carries // and /* */ comments. Refusing the
## whole file over one such cell/comment lost every row.
## Rewrite outside strings only: a non-finite literal
## becomes null (the empty-cell shape import already
## names and merge already keeps), a comment becomes
## spaces (newlines kept, so error lines stay true).
## [text, nonfinite_count, comment_count]; the caller
## names both counts in its issues. A token glued to an
## identifier (NaNa, xInfinity) and an unterminated
## block comment stay untouched for the parser to refuse.
static func _json_foreign_rewrite(text: String) -> Array:
	if not text.contains("NaN") \
			and not text.contains("Infinity") \
			and not text.contains("//") \
			and not text.contains("/*"):
		return [text, 0, 0]
	var parts := PackedStringArray()
	var copied := 0
	var nonfinite := 0
	var comments := 0
	var pos := 0
	var n := text.length()
	while pos < n:
		var at := -1
		var kind := ""
		for needle in ["\"", "//", "/*", "NaN", "Infinity"]:
			var hit := text.find(needle, pos)
			if hit >= 0 and (at < 0 or hit < at):
				at = hit
				kind = needle
		if at < 0:
			break
		if kind == "\"":
			# Skip the whole string: a URL's // or a note
			# saying NaN is data, never a token.
			var scan := at + 1
			pos = n
			while scan < n:
				var close := text.find("\"", scan)
				if close < 0:
					break
				var run := 0
				var k := close - 1
				while k > at and text[k] == "\\":
					run += 1
					k -= 1
				if run % 2 == 0:
					pos = close + 1
					break
				scan = close + 1
			continue
		if kind == "//":
			var end := text.find("\n", at)
			if end < 0:
				end = n
			parts.append(text.substr(copied, at - copied))
			parts.append(" ".repeat(end - at))
			copied = end
			pos = end
			comments += 1
			continue
		if kind == "/*":
			var end := text.find("*/", at + 2)
			if end < 0:
				break
			end += 2
			parts.append(text.substr(copied, at - copied))
			var blanked := ""
			for ch in text.substr(at, end - at):
				blanked += "\n" if ch == "\n" else " "
			parts.append(blanked)
			copied = end
			pos = end
			comments += 1
			continue
		# NaN / Infinity, with an optional sign glued on.
		var start := at
		if at > 0 and text[at - 1] in ["-", "+"]:
			start = at - 1
		var before_ok := start == 0 \
			or not (text[start - 1].is_valid_identifier() \
				or text[start - 1] == "$" \
				or (text[start - 1] >= "0" \
					and text[start - 1] <= "9"))
		var after := at + kind.length()
		var after_ok := after >= n \
			or not (text[after].is_valid_identifier() \
				or text[after] == "$" \
				or (text[after] >= "0" \
					and text[after] <= "9"))
		if not before_ok or not after_ok or start < copied:
			pos = after
			continue
		parts.append(text.substr(copied, start - copied))
		parts.append("null" + " ".repeat(
			maxi(0, after - start - 4)))
		copied = after
		pos = after
		nonfinite += 1
	if nonfinite == 0 and comments == 0:
		return [text, 0, 0]
	parts.append(text.substr(copied))
	return ["".join(parts), nonfinite, comments]

## Python-repr / JS-object-literal spellings, for the
## from_json fallback when strict JSON (and JSON Lines)
## already refused: a row set copied from a Python
## console ({'id': 'a', 'alive': True, 'note': None}) or
## pasted from JS ({id: 'a', hp: +5, mp: .5}) refused
## whole over spelling alone. [text, conversions];
## [text, 0] when nothing converted or a single-quoted
## string never closes (the parser keeps its refusal).
## Only ever run on text strict JSON refused, so valid
## JSON is untouched by construction. Double-quoted
## strings copy verbatim; single-quoted strings become
## JSON strings (escapes decoded: \' \" \\ \n \x41
## \u0041, an unknown escape keeps its backslash like
## Python); True/False/None/undefined become
## true/false/null; a bare identifier followed by ':'
## after '{' or ',' is an unquoted key and quotes; a
## bare identifier anywhere else (a variable value)
## stays for the parser to refuse. Number spellings
## JSON5 allows (+5, .5, 5., 1_000, 0x10) normalize.
static func _json_literal_rewrite(text: String) -> Array:
	var parts := PackedStringArray()
	var copied := 0
	var conversions := 0
	var pos := 0
	var n := text.length()
	var prev := ""  # last non-space char emitted/copied
	while pos < n:
		var ch := text[pos]
		if ch == "\"":
			var scan := pos + 1
			var closed := false
			while scan < n:
				if text[scan] == "\\":
					scan += 2
					continue
				if text[scan] == "\"":
					closed = true
					break
				scan += 1
			if not closed:
				return [text, 0]
			prev = "\""
			pos = scan + 1
			continue
		if ch == "'":
			var decoded := _single_quoted_json(text, pos)
			if decoded.is_empty():
				return [text, 0]
			parts.append(text.substr(copied, pos - copied))
			parts.append(str(decoded[0]))
			pos = int(decoded[1])
			copied = pos
			prev = "\""
			conversions += 1
			continue
		if ch.is_valid_identifier() and not ch.is_valid_int():
			var end := pos + 1
			while end < n and (text[end].is_valid_identifier() \
					or text[end].is_valid_int() \
					or text[end] == "$"):
				end += 1
			var word := text.substr(pos, end - pos)
			var mapped := ""
			match word:
				"True": mapped = "true"
				"False": mapped = "false"
				"None", "undefined": mapped = "null"
			if mapped == "" and prev in ["{", ","]:
				var look := end
				while look < n and text[look] in [" ", "\t",
						"\n", "\r"]:
					look += 1
				if look < n and text[look] == ":":
					mapped = JSON.stringify(word)
			if mapped != "":
				parts.append(text.substr(copied, pos - copied))
				parts.append(mapped)
				copied = end
				conversions += 1
				prev = mapped[mapped.length() - 1]
			else:
				prev = word[word.length() - 1]
			pos = end
			continue
		if ch == "+" and pos + 1 < n \
				and (text[pos + 1].is_valid_int()
					or text[pos + 1] == ".") \
				and prev in ["", ":", ",", "[", "{"]:
			parts.append(text.substr(copied, pos - copied))
			copied = pos + 1
			conversions += 1
			pos += 1
			continue
		if ch == "." and pos + 1 < n \
				and text[pos + 1].is_valid_int() \
				and prev in ["", ":", ",", "[", "{", "-"]:
			parts.append(text.substr(copied, pos - copied))
			parts.append("0")
			copied = pos
			conversions += 1
			prev = "0"
			pos += 1
			continue
		if ch.is_valid_int():
			var end := pos
			while end < n and (text[end].is_valid_int() \
					or text[end] == "_"):
				end += 1
			var token := text.substr(pos, end - pos)
			var mapped := ""
			if token == "0" and end < n \
					and text[end] in ["x", "X", "b", "B",
						"o", "O"]:
				# 0b/0o beside the 0x already read:
				# GDScript/JS/Python all spell them,
				# and an array cell [0x10, 0b10]
				# converted half-way then refused.
				var radix_end := end + 1
				while radix_end < n \
						and (text[radix_end].to_lower()
							in "0123456789abcdef"
							or text[radix_end] == "_"):
					radix_end += 1
				if radix_end > end + 1:
					var radix: Dictionary = DatumCoerce \
						._radix_int_text(
							text.substr(pos,
								radix_end - pos))
					if radix.get("ok", false):
						mapped = str(radix.value)
						end = radix_end
			elif token.contains("_") \
					and not token.begins_with("_") \
					and not token.ends_with("_"):
				mapped = token.replace("_", "")
			if mapped != "":
				parts.append(text.substr(copied, pos - copied))
				parts.append(mapped)
				copied = end
				conversions += 1
				prev = mapped[mapped.length() - 1]
			else:
				prev = token[token.length() - 1]
			pos = end
			continue
		if ch not in [" ", "\t", "\n", "\r"]:
			prev = ch
		pos += 1
	if conversions == 0:
		return [text, 0]
	parts.append(text.substr(copied))
	return ["".join(parts), conversions]

## The single-quoted string at text[at] as a JSON string:
## [json_text, next_pos], [] when it never closes.
## Python/JS escapes decode; a raw double quote, newline
## or control character escapes the JSON way; an unknown
## escape keeps its backslash (Python '\d' is backslash-d).
static func _single_quoted_json(text: String,
		at: int) -> Array:
	var n := text.length()
	var out := "\""
	var pos := at + 1
	while pos < n:
		var ch := text[pos]
		if ch == "'":
			return [out + "\"", pos + 1]
		if ch == "\\" and pos + 1 < n:
			var esc := text[pos + 1]
			pos += 2
			match esc:
				"'": out += "'"
				"\"": out += "\\\""
				"\\": out += "\\\\"
				"/": out += "/"
				"b": out += "\\b"
				"f": out += "\\f"
				"n": out += "\\n"
				"r": out += "\\r"
				"t": out += "\\t"
				"x":
					var hex := text.substr(pos, 2)
					var ok2 := hex.length() == 2
					if ok2:
						for hc in hex:
							if hc.to_lower() not in \
									"0123456789abcdef":
								ok2 = false
					if ok2:
						out += "\\u00" + hex.to_lower()
						pos += 2
					else:
						out += "\\\\x"
				"u":
					var hex4 := text.substr(pos, 4)
					var ok4 := hex4.length() == 4
					if ok4:
						for hc in hex4:
							if hc.to_lower() not in \
									"0123456789abcdef":
								ok4 = false
					if ok4:
						out += "\\u" + hex4.to_lower()
						pos += 4
					else:
						out += "\\\\u"
				"\n":
					pass  # line continuation
				_:
					out += "\\\\" + esc
			continue
		if ch == "\"":
			out += "\\\""
		elif ch == "\n":
			out += "\\n"
		elif ch == "\r":
			out += "\\r"
		elif ch == "\t":
			out += "\\t"
		elif ch.unicode_at(0) < 32:
			out += "\\u%04x" % ch.unicode_at(0)
		else:
			out += ch
		pos += 1
	return []

## Duplicate object keys in JSON text (capped, key names).
## Godot's parser keeps the last value silently, so a
## hand-edited or foreign {"columns":[…],"columns":[]} — or a
## row values {"n":1,"n":2} — imported ok=true with the
## first value dropped unnamed, the exact silent-loss shape
## the numeric guards above exist to prevent. Most callers
## run this only after a successful parse (valid JSON), but
## cell-text coerce runs it before parsing, so malformed
## text must not engine-spam either: escaped keys decode
## by hand below, never JSON.parse_string (a lone-surrogate
## key printed an engine ERROR per occurrence before the
## parser could refuse the cell cleanly). The token walk
## is a byte scan for strings (a string followed by ':' is
## a key) and braces, with a stack of per-object key sets.
## Keys are told from values by the colon, not by position.
## Escaped keys compare decoded ("n" vs "\u006e" is one key
## to the parser): plain keys key the set by their raw
## UTF-8 bytes, escaped keys by their decoded form
## re-encoded. The old regex token walk built a RegExMatch
## per string/brace and was ~40% of a 10k-row from_json;
## the byte scan is ~1.7x faster on the same text (shared
## VM, ratio only).
static func _duplicate_json_keys(text: String) -> Array:
	var bytes := text.to_utf8_buffer()
	var n := bytes.size()
	var found: Array = []
	var stack: Array = []  # key Dictionary per object, null per array
	var top: Variant = null
	var i := 0
	while i < n:
		var b := bytes[i]
		if b == 34:  # '"'
			var start := i
			i += 1
			var has_escape := false
			while i < n:
				var c := bytes[i]
				if c == 34:
					break
				if c == 92:  # '\\'
					has_escape = true
					i += 1
				i += 1
			var end := i  # closing quote
			i += 1
			if top != null:
				var j := i
				while j < n and (bytes[j] == 32 or bytes[j] == 9
						or bytes[j] == 10 or bytes[j] == 13):
					j += 1
				if j < n and bytes[j] == 58:  # ':'
					var key: Variant
					if has_escape:
						key = _json_key_bytes(
							bytes.slice(start + 1, end))
					else:
						key = bytes.slice(start + 1, end)
					if (top as Dictionary).has(key):
						var key_text := (key as PackedByteArray) \
							.get_string_from_utf8()
						if not found.has(key_text):
							found.append(key_text)
							if found.size() >= 5:
								return found
					else:
						top[key] = true
		elif b == 123:  # '{'
			top = {}
			stack.append(top)
			i += 1
		elif b == 91:  # '['
			top = null
			stack.append(null)
			i += 1
		elif b == 125 or b == 93:  # '}' ']'
			if not stack.is_empty():
				stack.pop_back()
			top = stack[-1] if not stack.is_empty() else null
			i += 1
		else:
			i += 1
	return found

## Decoded UTF-8 bytes of an escaped JSON key's raw inner
## bytes, by hand: JSON.parse_string prints an engine ERROR
## on a lone-surrogate key ("\ud800"), and cell-text coerce
## runs the duplicate check before the parser gets to refuse
## such text cleanly. A lone surrogate keeps its literal
## "\ud800" spelling as its identity (the document is
## invalid JSON either way; the duplicate refusal names it
## readably). An invalid escape likewise keeps its raw
## bytes. Valid escapes decode exactly as the parser does,
## surrogate pairs included.
static func _json_key_bytes(raw: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray()
	var i := 0
	var n := raw.size()
	while i < n:
		var b := raw[i]
		if b != 92 or i + 1 >= n:  # not a backslash escape
			out.append(b)
			i += 1
			continue
		var esc := raw[i + 1]
		i += 2
		match esc:
			34: out.append(34)  # \"
			92: out.append(92)  # \\
			47: out.append(47)  # \/
			98: out.append(8)  # \b
			102: out.append(12)  # \f
			110: out.append(10)  # \n
			114: out.append(13)  # \r
			116: out.append(9)  # \t
			117:  # \uXXXX
				var code := _json_hex4(raw, i)
				if code < 0:
					out.append(92)
					out.append(117)
					continue
				i += 4
				if code >= 0xD800 and code <= 0xDBFF:
					# High surrogate: pair with a following
					# \uDC00-\uDFFF, else keep the literal.
					var low := -1
					if i + 6 <= n and raw[i] == 92 \
							and raw[i + 1] == 117:
						low = _json_hex4(raw, i + 2)
					if low >= 0xDC00 and low <= 0xDFFF:
						code = 0x10000 \
							+ ((code - 0xD800) << 10) \
							+ (low - 0xDC00)
						i += 6
						_append_utf8(out, code)
					else:
						out.append_array(
							("\\u%04x" % code).to_utf8_buffer())
				elif code >= 0xDC00 and code <= 0xDFFF:
					out.append_array(
						("\\u%04x" % code).to_utf8_buffer())
				else:
					_append_utf8(out, code)
			_:
				out.append(92)
				out.append(esc)
	return out

## Four hex digits at raw[at..at+3] as a value, -1 when
## they are not all hex (or run past the end).
static func _json_hex4(raw: PackedByteArray, at: int) -> int:
	if at + 4 > raw.size():
		return -1
	var value := 0
	for k in 4:
		var b := raw[at + k]
		var digit := -1
		if b >= 48 and b <= 57:
			digit = b - 48
		elif b >= 97 and b <= 102:
			digit = b - 87
		elif b >= 65 and b <= 70:
			digit = b - 55
		if digit < 0:
			return -1
		value = value * 16 + digit
	return value

## One Unicode scalar as UTF-8 bytes (manual: char() of a
## surrogate or NUL is not a safe route, and the caller
## only passes real scalars).
static func _append_utf8(out: PackedByteArray, code: int) -> void:
	if code < 0x80:
		out.append(code)
	elif code < 0x800:
		out.append(0xC0 | (code >> 6))
		out.append(0x80 | (code & 0x3F))
	elif code < 0x10000:
		out.append(0xE0 | (code >> 12))
		out.append(0x80 | ((code >> 6) & 0x3F))
		out.append(0x80 | (code & 0x3F))
	else:
		out.append(0xF0 | (code >> 18))
		out.append(0x80 | ((code >> 12) & 0x3F))
		out.append(0x80 | ((code >> 6) & 0x3F))
		out.append(0x80 | (code & 0x3F))

## --- Foreign YAML / XML row sets -----------------------
## A YAML data file (the shape half of game tooling
## writes: a list of row mappings, or a mapping keyed by
## row id) and an XML row set (<rows><row id="…"><hp>10
## </hp></row></rows>, attributes or child elements)
## would refuse whole with a CSV-header / "Not valid JSON"
## error that never named the format the user actually
## handed over. Both convert to the JSON row-set text
## the foreign-JSON pipeline already judges (inference,
## struct/array columns, synthesized-id and merge
## guards), and the conversion is named in the issues
## like every other foreign shape. [] when the text is
## not that shape; [json, notes] on success; ["", error]
## when it is that shape but uses a part this reader
## refuses by name (YAML anchors/aliases/tags, XML
## entities) instead of guessing.

static func _foreign_json_quote(s: String) -> String:
	return JSON.stringify(s)

## One unquoted YAML/XML scalar as JSON text. Plain typing follows the
## source format: null/bool/int/float spellings become those values, a
## leading-zero code (007) and a date stay text, .inf/.nan become the
## NaN/Infinity tokens the JSON foreign rewrite already names as empty.
## state.notes counts the spellings a user might not expect to have changed
## kind (yes/on bools, radix ints, leading-zero text).
static func _foreign_scalar_json(s: String,
		yaml_bools: bool, state: Dictionary) -> String:
	var t := s.strip_edges()
	if t == "" or t == "~" \
			or t.to_lower() == "null":
		return "null"
	var lower := t.to_lower()
	if lower == "true":
		return "true"
	if lower == "false":
		return "false"
	if yaml_bools and lower in ["yes", "on"]:
		state["word_bools"] = int(state.get(
			"word_bools", 0)) + 1
		return "true"
	if yaml_bools and lower in ["no", "off"]:
		state["word_bools"] = int(state.get(
			"word_bools", 0)) + 1
		return "false"
	if lower in [".inf", "+.inf", "infinity",
			"+infinity"]:
		return "Infinity"
	if lower == "-.inf" or lower == "-infinity":
		return "-Infinity"
	if lower == ".nan" or lower == "nan":
		return "NaN"
	var radix: Dictionary = DatumCoerce._radix_int_text(t)
	if not radix.is_empty():
		if radix.get("ok", false):
			state["radix_ints"] = int(state.get(
				"radix_ints", 0)) + 1
			return str(radix.value)
		# Past int64: keep the exact spelling as text
		# rather than rounding it through a double.
		state["big_radix"] = int(state.get(
			"big_radix", 0)) + 1
		return _foreign_json_quote(t)
	var body := t
	if body.begins_with("-") or body.begins_with("+"):
		body = body.substr(1)
	if body.is_valid_int():
		if body.length() > 1 and body.begins_with("0"):
			state["leading_zero"] = int(state.get(
				"leading_zero", 0)) + 1
			return _foreign_json_quote(t)
		# A big decimal rides raw: the JSON big-int
		# guard names the rounding (and merge refuses).
		return t.trim_prefix("+")
	if _foreign_is_float_text(t):
		return t.trim_prefix("+")
	return _foreign_json_quote(t)

static func _foreign_is_float_text(t: String) -> bool:
	var body := t
	if body.begins_with("-") or body.begins_with("+"):
		body = body.substr(1)
	if body.is_empty():
		return false
	var mant := body
	var exp := ""
	var e_at := body.to_lower().find("e")
	if e_at >= 0:
		mant = body.substr(0, e_at)
		exp = body.substr(e_at + 1)
		if exp.begins_with("-") or exp.begins_with("+"):
			exp = exp.substr(1)
		if not exp.is_valid_int() or exp.contains("_"):
			return false
	var parts := mant.split(".")
	if parts.size() > 2:
		return false
	var digits := 0
	for part in parts:
		if part == "":
			continue
		if not str(part).is_valid_int():
			return false
		digits += str(part).length()
	if digits == 0:
		return false
	# A bare integer already returned above; a float
	# spelling carries a point or an exponent, and a
	# leading-zero mantissa (007.5) is a code, not 7.5.
	if parts.size() == 1 and e_at < 0:
		return false
	var head := str(parts[0])
	if head.length() > 1 and head.begins_with("0"):
		return false
	return true

static func _foreign_notes_text(state: Dictionary) -> String:
	var notes: Array = []
	if int(state.get("word_bools", 0)) > 0:
		notes.append("%d yes/no/on/off value(s) read as bools" \
			% int(state.word_bools))
	if int(state.get("radix_ints", 0)) > 0:
		notes.append("%d 0x/0b/0o/underscore integer(s) read as numbers" \
			% int(state.radix_ints))
	if int(state.get("big_radix", 0)) > 0:
		notes.append("%d radix integer(s) past 64-bit kept as exact text" \
			% int(state.big_radix))
	if int(state.get("leading_zero", 0)) > 0:
		notes.append("%d leading-zero code(s) kept as text" \
			% int(state.leading_zero))
	if int(state.get("empty_elements", 0)) > 0:
		notes.append("%d empty element(s) read as empty" \
			% int(state.empty_elements))
	if int(state.get("ignored_root_attrs", 0)) > 0:
		notes.append("%d root attribute(s) ignored" \
			% int(state.ignored_root_attrs))
	if str(state.get("unwrapped", "")) != "":
		notes.append("rows read from the '%s' element" \
			% str(state.unwrapped))
	if int(state.get("plist", 0)) > 0:
		notes.append("plist dict/key pairs converted")
	if int(state.get("plist_data", 0)) > 0:
		notes.append("%d plist <data> value(s) kept " \
			% int(state.plist_data) + "as base64 text")
	return "; ".join(notes)

## Split a YAML mapping line into [key_text, rest], []
## when the line is not a mapping entry: the colon must
## end the key (followed by a space or end of line,
## outside quotes/flow), so a plain scalar carrying a
## colon ("http://x", "12:30") and a CSV header
## ("id,name:string") never read as mappings.
static func _yaml_key_split(line: String) -> Array:
	var s := line.strip_edges()
	if s.is_empty() or s.begins_with("- ") or s == "-":
		return []
	if s.begins_with("{") or s.begins_with("["):
		return []
	if s.begins_with("'") or s.begins_with('"'):
		var q := _yaml_quoted_at(s, 0)
		if q.is_empty():
			return []
		var rest := s.substr(int(q[1])).strip_edges()
		if not rest.begins_with(":"):
			return []
		var after := rest.substr(1)
		if after != "" and not after.begins_with(" ") \
				and not after.begins_with("\t"):
			return []
		return [s.left(int(q[1])), after.strip_edges()]
	var depth := 0
	for i in s.length():
		var ch := s[i]
		if ch in ["[", "{"]:
			depth += 1
		elif ch in ["]", "}"]:
			depth -= 1
		elif ch == ":" and depth == 0:
			if i + 1 < s.length() \
					and s[i + 1] not in [" ", "\t"]:
				continue
			var key := s.left(i).strip_edges()
			if key.is_empty() or key.contains(",") \
					or key.contains(";") \
					or key.contains("|") \
					or key.begins_with("#"):
				return []
			var after2 := s.substr(i + 1).strip_edges()
			# "name: string, hp: int" is a CSV header
			# with colon-space types, not a mapping:
			# a plain YAML scalar cannot carry ": ".
			if after2.contains(", ") \
					and after2.contains(": ") \
					and not after2.begins_with("{") \
					and not after2.begins_with("[") \
					and not after2.begins_with("'") \
					and not after2.begins_with('"'):
				return []
			return [key, after2]
	return []

## A quoted YAML scalar at s[at]: [decoded, next_index]
## or [] when unterminated. Double quotes take the YAML
## escape set; single quotes double their quote.
static func _yaml_quoted_at(s: String, at: int) -> Array:
	if at >= s.length() or s[at] not in ["'", '"']:
		return []
	var quote := s[at]
	var out := ""
	var i := at + 1
	while i < s.length():
		var ch := s[i]
		if quote == "'":
			if ch == "'":
				if i + 1 < s.length() and s[i + 1] == "'":
					out += "'"
					i += 2
					continue
				return [out, i + 1]
			out += ch
			i += 1
			continue
		if ch == '"':
			return [out, i + 1]
		if ch == "\\" and i + 1 < s.length():
			var esc := s[i + 1]
			var simple := {"0": "\ufffd", "a": "\u0007", "b": "\b",
				"t": "\t", "\t": "\t", "n": "\n",
				"v": "\u000b", "f": "\u000c", "r": "\r",
				"e": "\u001b", " ": " ", '"': '"',
				"/": "/", "\\": "\\", "N": "\u0085",
				"_": "\u00a0", "L": "\u2028",
				"P": "\u2029"}
			if simple.has(esc):
				out += str(simple[esc])
				i += 2
				continue
			if esc in ["x", "u", "U"]:
				var width := 2 if esc == "x" \
					else 4 if esc == "u" else 8
				var hex := s.substr(i + 2, width)
				if hex.length() == width \
						and hex.is_valid_hex_number():
					var cp := hex.hex_to_int()
					if cp > 0 and cp <= 0x10FFFF \
							and not (cp >= 0xD800
								and cp <= 0xDFFF):
						out += char(cp)
					else:
						out += "\ufffd"
					i += 2 + width
					continue
				return []
			return []
		out += ch
		i += 1
	return []

## Strip a trailing " #comment" outside quotes: a #
## glued to text ("C#", "a#b") is data, a spaced one
## starts the comment YAML says it does.
static func _yaml_strip_comment(s: String) -> String:
	var i := 0
	while i < s.length():
		var ch := s[i]
		if ch in ["'", '"']:
			var q := _yaml_quoted_at(s, i)
			if q.is_empty():
				return s
			i = int(q[1])
			continue
		if ch == "#" and i > 0 \
				and s[i - 1] in [" ", "\t"]:
			return s.left(i).strip_edges()
		i += 1
	return s.strip_edges()

static func _yaml_lines(text: String) -> Array:
	var raw := text.replace("\r\n", "\n") \
		.replace("\r", "\n").split("\n")
	var sig: Array = []
	for ri in raw.size():
		var line := str(raw[ri])
		var stripped := line.strip_edges()
		if stripped == "" or stripped.begins_with("#"):
			continue
		var indent := 0
		while indent < line.length() \
				and line[indent] == " ":
			indent += 1
		sig.append({"indent": indent,
			"text": _yaml_strip_comment(
				line.substr(indent)),
			"raw_idx": ri, "no": ri + 1,
			"tab": indent < line.length() \
				and line[indent] == "\t"})
	return [raw, sig]

static func _yaml_to_json(text: String) -> Array:
	var body := text.trim_prefix("\ufeff")
	var parts := _yaml_lines(body)
	var raw: Array = parts[0]
	var sig: Array = parts[1]
	# Document markers / directives ahead of the rows.
	while not sig.is_empty():
		var first := str(sig[0].text)
		if first == "---" or first.begins_with("--- "):
			if first.begins_with("--- "):
				sig[0] = {"indent": 0,
					"text": first.substr(4).strip_edges(),
					"raw_idx": sig[0].raw_idx,
					"no": sig[0].no, "tab": false}
			else:
				sig.pop_front()
			break
		if first.begins_with("%YAML"):
			sig.pop_front()
			continue
		if first.begins_with("%"):
			return ["", "YAML directive '%s' is not read; " \
				% first.get_slice(" ", 0) \
				+ "remove it or convert the file to JSON"]
		break
	if sig.is_empty():
		return []
	var head := str(sig[0].text)
	var shaped: bool = head == "-" \
		or head.begins_with("- ") \
		or not _yaml_key_split(head).is_empty()
	if not shaped:
		return []
	# A report title over a CSV header ("Weapons: Report"
	# then "id,hp") is mapping-shaped on its first line
	# only: a plain-scalar first value with a second line
	# that is neither mapping, sequence nor indented is
	# not a YAML row set, and the CSV title peel owns it.
	var head_split := _yaml_key_split(head)
	if not head_split.is_empty() and sig.size() > 1:
		var head_rest := str(head_split[1])
		var second: Dictionary = sig[1]
		if head_rest != "" \
				and not head_rest.begins_with("[") \
				and not head_rest.begins_with("{") \
				and not head_rest.begins_with("|") \
				and not head_rest.begins_with(">") \
				and int(second.indent) == 0 \
				and str(second.text) != "-" \
				and not str(second.text).begins_with("- ") \
				and _yaml_key_split(
					str(second.text)).is_empty():
			return []
	var state := {"raw": raw, "sig": sig, "i": 0,
		"error": "", "depth": 0}
	var json := _yaml_block(state,
		int(sig[0].indent))
	if str(state.error) != "":
		return ["", str(state.error)]
	if int(state.i) < sig.size():
		var left: Dictionary = sig[int(state.i)]
		if str(left.text) == "...":
			state["i"] = int(state.i) + 1
		if int(state.i) < sig.size():
			var extra: Dictionary = sig[int(state.i)]
			if bool(extra.tab):
				return ["", "YAML line %d indents with "
					% int(extra.no) + "a tab; YAML "
					+ "indentation is spaces"]
			if str(extra.text).begins_with("---"):
				return ["", "YAML holds more than one " \
					+ "document; import one document " \
					+ "at a time"]
			return ["", "YAML line %d could not be read " \
				% int(extra.no) \
				+ "as part of the row set: " \
				+ str(extra.text).left(60)]
	if not json.begins_with("[") \
			and not json.begins_with("{"):
		return []
	if json.begins_with("{"):
		# A lone mapping with scalar fields and no id
		# is one row without an id (synthesized, merge
		# refuses), not a keyed table: the foreign-JSON
		# single-row shape requires an id, so wrap it
		# as the one-element row array it spells. A
		# keyed table (every value a mapping), a wrapper
		# and an id-carrying row keep their shape.
		var parsed := JSON.new()
		if parsed.parse(json) == OK \
				and parsed.data is Dictionary:
			var root_map: Dictionary = parsed.data
			var has_id := false
			var all_maps := not root_map.is_empty()
			for k in root_map.keys():
				if str(k).to_lower() in ["id", "_id"] \
						or str(k) == "Name":
					has_id = true
				if not (root_map[k] is Dictionary):
					all_maps = false
			var wrapper := root_map.size() == 1 \
				and (root_map.values()[0] is Array
					or root_map.values()[0] is Dictionary)
			if not has_id and not all_maps and not wrapper:
				json = "[" + json + "]"
	return [json, _foreign_notes_text(state)]

static func _yaml_peek(state: Dictionary) -> Dictionary:
	var sig: Array = state.sig
	if int(state.i) >= sig.size():
		return {}
	return sig[int(state.i)]

static func _yaml_block(state: Dictionary,
		indent: int) -> String:
	if str(state.error) != "":
		return "null"
	if int(state.depth) > 64:
		state["error"] = "YAML nesting is deeper than 64 levels"
		return "null"
	var line := _yaml_peek(state)
	if line.is_empty() or int(line.indent) < indent:
		return "null"
	if bool(line.tab):
		state["error"] = "YAML line %d indents with a tab; " \
			% int(line.no) + "YAML indentation is spaces"
		return "null"
	state["depth"] = int(state.depth) + 1
	var out := ""
	var text := str(line.text)
	if text == "-" or text.begins_with("- "):
		out = _yaml_sequence(state, int(line.indent))
	elif not _yaml_key_split(text).is_empty():
		out = _yaml_mapping(state, int(line.indent))
	else:
		state["i"] = int(state.i) + 1
		out = _yaml_value(state, text, int(line.indent),
			int(line.raw_idx))
	state["depth"] = int(state.depth) - 1
	return out

static func _yaml_sequence(state: Dictionary,
		indent: int) -> String:
	var items: Array = []
	while true:
		var line := _yaml_peek(state)
		if line.is_empty() or int(line.indent) != indent:
			break
		var text := str(line.text)
		if text != "-" and not text.begins_with("- "):
			break
		if text == "-":
			state["i"] = int(state.i) + 1
			var nxt := _yaml_peek(state)
			if nxt.is_empty() \
					or int(nxt.indent) <= indent:
				items.append("null")
			else:
				items.append(_yaml_block(state,
					int(nxt.indent)))
		else:
			# Rewrite "- id: a" as a virtual line at the
			# column its content starts, so the mapping
			# lines under it (indented to that column)
			# join the same block.
			var rest := text.substr(2)
			var extra := 0
			while extra < rest.length() \
					and rest[extra] == " ":
				extra += 1
			var sig: Array = state.sig
			sig[int(state.i)] = {"indent": indent + 2 + extra,
				"text": rest.strip_edges(),
				"raw_idx": line.raw_idx, "no": line.no,
				"tab": false}
			items.append(_yaml_block(state,
				indent + 2 + extra))
		if str(state.error) != "":
			return "null"
	return "[" + ",".join(items) + "]"

static func _yaml_mapping(state: Dictionary,
		indent: int) -> String:
	var entries: Array = []
	var seen := {}
	while true:
		var line := _yaml_peek(state)
		if line.is_empty() or int(line.indent) != indent:
			break
		var split := _yaml_key_split(str(line.text))
		if split.is_empty():
			break
		var key_text := str(split[0])
		var rest := str(split[1])
		if key_text == "<<" :
			state["error"] = "YAML merge key '<<' (line %d) " \
				% int(line.no) + "is not read; expand the " \
				+ "merged mapping or convert to JSON"
			return "null"
		if key_text.begins_with("? "):
			state["error"] = "YAML complex key (line %d) " \
				% int(line.no) + "is not read"
			return "null"
		var key := key_text
		if key_text.begins_with("'") \
				or key_text.begins_with('"'):
			var q := _yaml_quoted_at(key_text, 0)
			key = str(q[0]) if not q.is_empty() else key_text
		# Duplicate keys ride into the JSON text both
		# times: the JSON duplicate-key guard names the
		# loss and merge refuses, like a JSON file.
		seen[key] = int(seen.get(key, 0)) + 1
		state["i"] = int(state.i) + 1
		var value := ""
		if rest == "":
			var nxt := _yaml_peek(state)
			if nxt.is_empty() \
					or int(nxt.indent) < indent:
				value = "null"
			elif int(nxt.indent) > indent:
				value = _yaml_block(state,
					int(nxt.indent))
			elif str(nxt.text) == "-" \
					or str(nxt.text).begins_with("- "):
				# A sequence may sit at its key's indent.
				value = _yaml_block(state, indent)
			else:
				value = "null"
		else:
			value = _yaml_value(state, rest, indent,
				int(line.raw_idx))
		if str(state.error) != "":
			return "null"
		entries.append(_foreign_json_quote(key) \
			+ ":" + value)
	return "{" + ",".join(entries) + "}"

## One YAML value written on its key/dash line: a block
## scalar, a flow collection, a quoted/plain scalar, or
## a refusal naming the YAML feature (anchor, alias,
## tag) this reader does not guess at. !!str is honoured
## (it only forces text); other tags refuse.
static func _yaml_value(state: Dictionary, rest: String,
		indent: int, raw_idx: int) -> String:
	var s := rest.strip_edges()
	if s.begins_with("&") or s.begins_with("*"):
		state["error"] = "YAML anchors/aliases ('%s') are " \
			% s.get_slice(" ", 0) + "not read; expand " \
			+ "them or convert the file to JSON"
		return "null"
	if s.begins_with("!"):
		var tag := s.get_slice(" ", 0)
		if tag in ["!!str", "!<tag:yaml.org,2002:str>"]:
			var inner := s.substr(tag.length()).strip_edges()
			var decoded := _yaml_scalar_text(state, inner)
			return _foreign_json_quote(decoded)
		state["error"] = "YAML tag '%s' is not read; " \
			% tag + "remove it or convert the file to JSON"
		return "null"
	if s.begins_with("|") or s.begins_with(">"):
		return _foreign_json_quote(
			_yaml_block_scalar(state, s, indent, raw_idx))
	if s.begins_with("[") or s.begins_with("{"):
		var joined := s
		while not _yaml_flow_closed(joined):
			var nxt := _yaml_peek(state)
			if nxt.is_empty():
				state["error"] = "YAML flow value is " \
					+ "unterminated: " + s.left(60)
				return "null"
			joined += " " + str(nxt.text)
			state["i"] = int(state.i) + 1
		var flow_state := {"s": joined, "i": 0,
			"error": ""}
		var out := _yaml_flow(state, flow_state)
		if str(flow_state.error) != "":
			state["error"] = str(flow_state.error)
			return "null"
		var tail := joined.substr(
			int(flow_state.i)).strip_edges()
		if tail != "":
			state["error"] = "YAML value has trailing " \
				+ "text after the flow collection: " \
				+ tail.left(60)
			return "null"
		return out
	if s.begins_with("'") or s.begins_with('"'):
		return _foreign_json_quote(
			_yaml_scalar_text(state, s))
	# Plain scalar, possibly folded over more-indented
	# continuation lines that are not structure.
	var plain := s
	while true:
		var nxt := _yaml_peek(state)
		if nxt.is_empty() or int(nxt.indent) <= indent:
			break
		var ntext := str(nxt.text)
		if ntext == "-" or ntext.begins_with("- ") \
				or not _yaml_key_split(ntext).is_empty():
			state["error"] = "YAML line %d is indented " \
				% int(nxt.no) + "under a scalar value; " \
				+ "check the indentation"
			return "null"
		plain += " " + ntext
		state["i"] = int(state.i) + 1
	if plain.contains(": "):
		state["error"] = "YAML plain scalar carries ': ' " \
			+ "and cannot be read: " + plain.left(60)
		return "null"
	return _foreign_scalar_json(plain, true, state)

static func _yaml_scalar_text(state: Dictionary,
		s: String) -> String:
	var t := s.strip_edges()
	if t.begins_with("'") or t.begins_with('"'):
		var q := _yaml_quoted_at(t, 0)
		if q.is_empty():
			state["error"] = "YAML quoted scalar is " \
				+ "unterminated: " + t.left(60)
			return ""
		var tail := t.substr(int(q[1])).strip_edges()
		if tail != "":
			state["error"] = "YAML quoted scalar has " \
				+ "trailing text: " + tail.left(60)
			return ""
		return str(q[0])
	return t

static func _yaml_block_scalar(state: Dictionary,
		header: String, indent: int,
		raw_idx: int) -> String:
	var folded := header.begins_with(">")
	var chomp := "clip"
	var explicit_indent := -1
	for i in range(1, header.length()):
		var ch := header[i]
		if ch == "-":
			chomp = "strip"
		elif ch == "+":
			chomp = "keep"
		elif ch >= "1" and ch <= "9":
			explicit_indent = indent + int(ch)
		elif ch in [" ", "\t"]:
			break
		else:
			state["error"] = "YAML block scalar header '" \
				+ header.left(20) + "' is not read"
			return ""
	var raw: Array = state.raw
	var collected: Array = []
	var block_indent := explicit_indent
	var ri := raw_idx + 1
	var last_raw := raw_idx
	while ri < raw.size():
		var line := str(raw[ri])
		if line.strip_edges() == "":
			collected.append("")
			ri += 1
			continue
		var li := 0
		while li < line.length() and line[li] == " ":
			li += 1
		if li <= indent:
			break
		if block_indent < 0:
			block_indent = li
		if li < block_indent:
			break
		collected.append(line.substr(block_indent))
		last_raw = ri
		ri += 1
	# Trailing blank lines belong to chomping, not to
	# whatever follows; count them, then advance the
	# significant-line pointer past everything consumed.
	var trailing := 0
	while not collected.is_empty() \
			and str(collected[collected.size() - 1]) == "":
		collected.pop_back()
		trailing += 1
	var sig: Array = state.sig
	while int(state.i) < sig.size() \
			and int(sig[int(state.i)].raw_idx) <= last_raw:
		state["i"] = int(state.i) + 1
	var body := ""
	if folded:
		var para: Array = []
		var chunks: Array = []
		for line2 in collected:
			if str(line2) == "":
				if not para.is_empty():
					chunks.append(" ".join(para))
					para = []
				chunks.append("")
			else:
				para.append(str(line2).strip_edges())
		if not para.is_empty():
			chunks.append(" ".join(para))
		body = "\n".join(chunks)
	else:
		body = "\n".join(collected)
	if chomp == "clip" and body != "":
		body += "\n"
	elif chomp == "keep":
		body += "\n" + "\n".repeat(trailing)
	return body

static func _yaml_flow_closed(s: String) -> bool:
	var depth := 0
	var i := 0
	while i < s.length():
		var ch := s[i]
		if ch in ["'", '"']:
			var q := _yaml_quoted_at(s, i)
			if q.is_empty():
				return true
			i = int(q[1])
			continue
		if ch in ["[", "{"]:
			depth += 1
		elif ch in ["]", "}"]:
			depth -= 1
			if depth <= 0:
				return true
		i += 1
	return depth <= 0

## Flow collections ([a, b], {k: v}) as JSON text.
static func _yaml_flow(state: Dictionary,
		flow: Dictionary) -> String:
	_yaml_flow_ws(flow)
	var s := str(flow.s)
	if int(flow.i) >= s.length():
		flow["error"] = "YAML flow value ends early"
		return "null"
	var ch := s[int(flow.i)]
	if ch == "[":
		flow["i"] = int(flow.i) + 1
		var items: Array = []
		while true:
			_yaml_flow_ws(flow)
			if int(flow.i) < s.length() \
					and s[int(flow.i)] == "]":
				flow["i"] = int(flow.i) + 1
				break
			items.append(_yaml_flow(state, flow))
			if str(flow.error) != "":
				return "null"
			_yaml_flow_ws(flow)
			if int(flow.i) < s.length() \
					and s[int(flow.i)] == ",":
				flow["i"] = int(flow.i) + 1
				continue
			if int(flow.i) < s.length() \
					and s[int(flow.i)] == "]":
				flow["i"] = int(flow.i) + 1
				break
			flow["error"] = "YAML flow sequence is " \
				+ "missing ',' or ']'"
			return "null"
		return "[" + ",".join(items) + "]"
	if ch == "{":
		flow["i"] = int(flow.i) + 1
		var entries: Array = []
		while true:
			_yaml_flow_ws(flow)
			if int(flow.i) < s.length() \
					and s[int(flow.i)] == "}":
				flow["i"] = int(flow.i) + 1
				break
			var key := _yaml_flow_key(state, flow)
			if str(flow.error) != "":
				return "null"
			_yaml_flow_ws(flow)
			var value := "null"
			if int(flow.i) < s.length() \
					and s[int(flow.i)] == ":":
				flow["i"] = int(flow.i) + 1
				value = _yaml_flow(state, flow)
				if str(flow.error) != "":
					return "null"
			entries.append(_foreign_json_quote(key) \
				+ ":" + value)
			_yaml_flow_ws(flow)
			if int(flow.i) < s.length() \
					and s[int(flow.i)] == ",":
				flow["i"] = int(flow.i) + 1
				continue
			if int(flow.i) < s.length() \
					and s[int(flow.i)] == "}":
				flow["i"] = int(flow.i) + 1
				break
			flow["error"] = "YAML flow mapping is " \
				+ "missing ',' or '}'"
			return "null"
		return "{" + ",".join(entries) + "}"
	if ch in ["'", '"']:
		var q := _yaml_quoted_at(s, int(flow.i))
		if q.is_empty():
			flow["error"] = "YAML flow quoted scalar is " \
				+ "unterminated"
			return "null"
		flow["i"] = int(q[1])
		return _foreign_json_quote(str(q[0]))
	# Plain flow scalar: up to , ] } (a ": " inside a
	# sequence entry starts a one-pair mapping in YAML;
	# that shape is refused rather than misread).
	var start := int(flow.i)
	var i := start
	while i < s.length() and s[i] not in [",", "]", "}"]:
		if s[i] == ":" and i + 1 < s.length() \
				and s[i + 1] in [" ", ",", "]", "}"]:
			flow["error"] = "YAML flow entry '" \
				+ s.substr(start, i - start).strip_edges() \
				+ ": …' (a mapping inside a flow " \
				+ "sequence) is not read; use {…}"
			return "null"
		i += 1
	flow["i"] = i
	var plain := s.substr(start, i - start).strip_edges()
	if plain.begins_with("&") or plain.begins_with("*") \
			or plain.begins_with("!"):
		flow["error"] = "YAML anchors/aliases/tags in " \
			+ "flow values are not read"
		return "null"
	return _foreign_scalar_json(plain, true, state)

static func _yaml_flow_ws(flow: Dictionary) -> void:
	var s := str(flow.s)
	while int(flow.i) < s.length() \
			and s[int(flow.i)] in [" ", "\t"]:
		flow["i"] = int(flow.i) + 1

static func _yaml_flow_key(state: Dictionary,
		flow: Dictionary) -> String:
	_yaml_flow_ws(flow)
	var s := str(flow.s)
	if int(flow.i) >= s.length():
		flow["error"] = "YAML flow mapping ends early"
		return ""
	var ch := s[int(flow.i)]
	if ch in ["'", '"']:
		var q := _yaml_quoted_at(s, int(flow.i))
		if q.is_empty():
			flow["error"] = "YAML flow quoted key is " \
				+ "unterminated"
			return ""
		flow["i"] = int(q[1])
		return str(q[0])
	var start := int(flow.i)
	var i := start
	while i < s.length() and s[i] not in [":", ",", "}"]:
		i += 1
	flow["i"] = i
	return s.substr(start, i - start).strip_edges()

static func _xml_local_name(name: String) -> String:
	var colon := name.rfind(":")
	return name.substr(colon + 1) if colon >= 0 else name

static func _xml_to_json(text: String) -> Array:
	var body := text.trim_prefix("\ufeff").strip_edges()
	if not body.begins_with("<"):
		return []
	var lower_head := body.left(512).to_lower()
	if lower_head.begins_with("<!doctype html") \
			or lower_head.begins_with("<html") \
			or lower_head.contains("<table"):
		return []  # the HTML-table reader owns these
	if body.to_lower().contains("<!entity"):
		return ["", "XML with <!ENTITY declarations is " \
			+ "not read; expand the entities or convert " \
			+ "the file to JSON"]
	var parser := XMLParser.new()
	if parser.open_buffer(body.to_utf8_buffer()) != OK:
		return ["", "XML could not be parsed"]
	var stack: Array = []
	var root: Dictionary = {}
	var state := {}
	while parser.read() == OK:
		var kind := parser.get_node_type()
		if kind == XMLParser.NODE_ELEMENT:
			var node := {"tag": _xml_local_name(
					parser.get_node_name()),
				"attrs": [], "children": [], "text": ""}
			for ai in parser.get_attribute_count():
				var attr_name := parser.get_attribute_name(ai)
				if attr_name == "xmlns" \
						or attr_name.begins_with("xmlns:"):
					continue
				node.attrs.append([_xml_local_name(
					attr_name),
					parser.get_attribute_value(ai)])
			if stack.is_empty():
				if not root.is_empty():
					return ["", "XML holds more than one " \
						+ "root element"]
				root = node
			else:
				stack[stack.size() - 1].children.append(node)
			if not parser.is_empty():
				stack.append(node)
		elif kind == XMLParser.NODE_ELEMENT_END:
			var name := _xml_local_name(
				parser.get_node_name())
			if stack.is_empty() \
					or str(stack[stack.size() - 1].tag) != name:
				return ["", "XML closing tag </%s> does " \
					% name + "not match its opening tag"]
			stack.pop_back()
		elif kind == XMLParser.NODE_TEXT:
			if not stack.is_empty():
				stack[stack.size() - 1].text += \
					parser.get_node_data()
		elif kind == XMLParser.NODE_CDATA:
			if not stack.is_empty():
				stack[stack.size() - 1].text += \
					parser.get_node_name()
	if not stack.is_empty():
		return ["", "XML element <%s> is never closed" \
			% str(stack[stack.size() - 1].tag)]
	if root.is_empty():
		return []
	if str(root.tag) == "plist":
		# An Apple property list: <dict> pairs a <key>
		# with the value element after it, so the
		# generic XML reader landed one synthesized row
		# whose 'dict' column held the whole table as
		# JSON text. Read the plist value itself.
		state["plist"] = 1
		if root.children.size() != 1:
			return ["", "plist holds %d values; a table " \
				% root.children.size() \
				+ "plist holds one array or dict"]
		var plist_json := _plist_json(root.children[0], state)
		if str(state.get("plist_error", "")) != "":
			return ["", str(state.plist_error)]
		if not plist_json.begins_with("[") \
				and not plist_json.begins_with("{"):
			return ["", "plist root is a single value, " \
				+ "not a row array or a dict keyed " \
				+ "by row id"]
		return [plist_json, _foreign_notes_text(state)]
	var json := _xml_root_json(root, state)
	if json == "":
		return ["", "XML root <%s> holds no row elements " \
			% str(root.tag) + "(expected repeated row " \
			+ "elements, or elements keyed by row id)"]
	return [json, _foreign_notes_text(state)]

static func _xml_root_json(root: Dictionary,
		state: Dictionary) -> String:
	var children: Array = root.children
	if not root.attrs.is_empty() \
			and not _xml_node_has_id(root):
		state["ignored_root_attrs"] = root.attrs.size()
	# One wrapper element (<data><rows><row/>…): unwrap
	# when either name says wrapper, like the JSON
	# wrapper objects.
	var wrappers := ["rows", "data", "items", "records",
		"results", "entries", "table", "root"]
	if children.size() == 1 \
			and str(root.text).strip_edges() == "" \
			and not children[0].children.is_empty() \
			and str(children[0].tag).to_lower() in wrappers:
		state["unwrapped"] = str(children[0].tag)
		var inner: Dictionary = children[0]
		if not inner.attrs.is_empty():
			state["ignored_root_attrs"] = int(state.get(
				"ignored_root_attrs", 0)) \
				+ inner.attrs.size()
		return _xml_rows_json(inner, state)
	return _xml_rows_json(root, state)

## A child tag repeated in one row is a list field; the
## same tag single in another row must wrap too, or the
## column infers as text and the list row lands as JSON
## text in a string cell.
static func _xml_collect_array_tags(node: Dictionary,
		found: Dictionary) -> void:
	var counts := {}
	for child in node.children:
		counts[str(child.tag)] = int(counts.get(
			str(child.tag), 0)) + 1
	for tag in counts.keys():
		if int(counts[tag]) > 1:
			found[tag] = true
	for child2 in node.children:
		_xml_collect_array_tags(child2, found)

static func _xml_rows_json(holder: Dictionary,
		state: Dictionary) -> String:
	var array_tags := {}
	_xml_collect_array_tags(holder, array_tags)
	state["xml_array_tags"] = array_tags
	var children: Array = holder.children
	if children.is_empty():
		# A lone row element carrying its own id.
		if _xml_node_has_id(holder):
			return "[" + _xml_node_json(holder, state) + "]"
		return ""
	# A holder carrying its own id is one row whose
	# fields are the children (<row id="a"><hp>3</hp>),
	# not a row set whose rows are those fields.
	if _xml_node_has_id(holder):
		return "[" + _xml_node_json(holder, state) + "]"
	var tags := {}
	for child in children:
		tags[str(child.tag)] = true
	if tags.size() == 1:
		var rows: Array = []
		for child in children:
			rows.append(_xml_node_json(child, state))
		return "[" + ",".join(rows) + "]"
	# Distinct tags: either one row whose fields are the
	# children (it carries an id), or a table keyed by
	# element name (<sword><hp>10</hp></sword>…).
	if _xml_node_has_id(holder):
		return "[" + _xml_node_json(holder, state) + "]"
	var keyed: Array = []
	for child in children:
		if child.children.is_empty() \
				and child.attrs.is_empty():
			return ""
		keyed.append(_foreign_json_quote(str(child.tag)) \
			+ ":" + _xml_node_json(child, state))
	return "{" + ",".join(keyed) + "}"

static func _xml_node_has_id(node: Dictionary) -> bool:
	for attr in node.attrs:
		if str(attr[0]).to_lower() in ["id", "_id"] \
				or str(attr[0]) == "Name":
			return true
	for child in node.children:
		if str(child.tag).to_lower() in ["id", "_id"] \
				or str(child.tag) == "Name":
			return true
	return false

## One element as a JSON value: leaf text typed like a
## YAML plain scalar (but yes/no stay text — XML schema
## bools are true/false), attributes and child elements
## as fields, repeated child tags as an array, stray
## text beside fields under "#text".
static func _xml_node_json(node: Dictionary,
		state: Dictionary) -> String:
	var children: Array = node.children
	var attrs: Array = node.attrs
	var text := str(node.text).strip_edges()
	if children.is_empty() and attrs.is_empty():
		if text == "":
			state["empty_elements"] = int(state.get(
				"empty_elements", 0)) + 1
			return "null"
		return _foreign_scalar_json(text, false, state)
	var entries: Array = []
	for attr in attrs:
		entries.append(_foreign_json_quote(str(attr[0])) \
			+ ":" + _foreign_scalar_json(
				str(attr[1]), false, state))
	var order: Array = []
	var groups := {}
	for child in children:
		var tag := str(child.tag)
		if not groups.has(tag):
			groups[tag] = []
			order.append(tag)
		groups[tag].append(child)
	for tag in order:
		var group: Array = groups[tag]
		if group.size() == 1 \
				and not state.get("xml_array_tags",
					{}).has(tag):
			entries.append(_foreign_json_quote(tag) \
				+ ":" + _xml_node_json(group[0], state))
		else:
			var items: Array = []
			for child2 in group:
				items.append(_xml_node_json(child2, state))
			entries.append(_foreign_json_quote(tag) \
				+ ":[" + ",".join(items) + "]")
	if text != "":
		entries.append(_foreign_json_quote("#text") \
			+ ":" + _foreign_scalar_json(text, false,
				state))
	return "{" + ",".join(entries) + "}"

## One plist element as JSON: dict key/value pairs,
## array, string/integer/real/true/false/date/data.
## A malformed pair or an unknown element names itself
## in state.plist_error instead of guessing.
static func _plist_json(node: Dictionary,
		state: Dictionary) -> String:
	var tag := str(node.tag)
	match tag:
		"dict":
			var children: Array = node.children
			if children.size() % 2 != 0:
				state["plist_error"] = "plist <dict> " \
					+ "holds a <key> with no value " \
					+ "after it"
				return ""
			var entries: Array = []
			var i := 0
			while i < children.size():
				if str(children[i].tag) != "key":
					state["plist_error"] = "plist " \
						+ "<dict> entry <%s> is not " \
						% str(children[i].tag) \
						+ "a <key>"
					return ""
				var value := _plist_json(
					children[i + 1], state)
				if str(state.get("plist_error", "")) != "":
					return ""
				entries.append(_foreign_json_quote(
					str(children[i].text)) + ":" + value)
				i += 2
			return "{" + ",".join(entries) + "}"
		"array":
			var items: Array = []
			for child in node.children:
				var item := _plist_json(child, state)
				if str(state.get("plist_error", "")) != "":
					return ""
				items.append(item)
			return "[" + ",".join(items) + "]"
		"string", "key", "date":
			return _foreign_json_quote(str(node.text))
		"data":
			state["plist_data"] = int(state.get(
				"plist_data", 0)) + 1
			return _foreign_json_quote(
				str(node.text).strip_edges()
					.replace("\n", "").replace(" ", "")
					.replace("\t", "").replace("\r", ""))
		"integer", "real":
			var text := str(node.text).strip_edges()
			var scalar := _foreign_scalar_json(
				text, false, state)
			if scalar.begins_with("\""):
				state["plist_error"] = "plist <%s> " % tag \
					+ "value '%s' is not a number" % text
				return ""
			return scalar
		"true":
			return "true"
		"false":
			return "false"
	state["plist_error"] = "plist element <%s> is not " \
		% tag + "read; convert the file to JSON"
	return ""

## --- Foreign TOML / INI / Godot .cfg row sets ----------
## A sectioned key=value file (TOML game data, an INI
## export, a Godot ConfigFile .cfg, Java .properties
## dotted keys) refused whole with a CSV-header /
## "Not valid JSON" error that never named the format.
## Sections are row ids ([sword] hp = 10), [[rows]] is
## the array-of-tables wrapper, dotted keys nest
## (sword.hp = 10, [sword] stats.hp = 5), and a root
## id = "sword" makes the whole file one row. Values
## keep their source typing (quoted text, numbers,
## bools, arrays, inline tables, Godot constructors
## like PackedStringArray/Vector2); INI plain text and
## yes/no bools read like YAML plain scalars, named in
## the notes. Duplicate keys/sections stay duplicated
## in the emitted JSON so the duplicate-key guard names
## them and merge refuses, exactly like YAML. [] when
## the text is not that shape; [json, notes] on success;
## ["", error] when it is that shape but a line cannot
## be read as written.

static func _kv_notes_text(state: Dictionary) -> String:
	var notes: Array = []
	var foreign := _foreign_notes_text(state)
	if foreign != "":
		notes.append(foreign)
	if int(state.get("bare_keys", 0)) > 0:
		notes.append("%d bare key(s) with no value read as true" \
			% int(state.bare_keys))
	if int(state.get("empty_values", 0)) > 0:
		notes.append("%d empty value(s) read as empty" \
			% int(state.empty_values))
	if int(state.get("constructors", 0)) > 0:
		notes.append("%d Godot constructor value(s) (Packed*Array/Vector/Color) read as arrays/objects" \
			% int(state.constructors))
	if int(state.get("unknown_escapes", 0)) > 0:
		notes.append("%d unknown string escape(s) kept as written" \
			% int(state.unknown_escapes))
	if str(state.get("ignored_root", "")) != "":
		notes.append("root field(s) beside the sections ignored: " \
			+ str(state.ignored_root))
	return "; ".join(notes)

## A key path ("sword.stats", '"my key".hp', 'a."b.c"')
## as segments, [] when not a key path. An INI section
## or key carrying spaces and no dot ("my sword") is
## one literal segment.
static func _kv_key_path(text: String) -> Array:
	var s := text.strip_edges()
	if s == "":
		return []
	var segments: Array = []
	var i := 0
	while i < s.length():
		while i < s.length() and s[i] in [" ", "\t"]:
			i += 1
		if i >= s.length():
			return []
		if s[i] in ["'", '"']:
			var q := _yaml_quoted_at(s, i)
			if q.is_empty():
				return []
			segments.append(str(q[0]))
			i = int(q[1])
		else:
			var start := i
			while i < s.length() and s[i] != ".":
				i += 1
			var seg := s.substr(start, i - start).strip_edges()
			if seg == "" or seg.contains("[") \
					or seg.contains("]") \
					or seg.contains("{") \
					or seg.contains("}") \
					or seg.contains("=") \
					or seg.contains(",") \
					or seg.contains(";") \
					or seg.contains("!") \
					or seg.contains("<") \
					or seg.contains(">") \
					or seg.contains("#"):
				return []
			segments.append(seg)
		while i < s.length() and s[i] in [" ", "\t"]:
			i += 1
		if i < s.length():
			if s[i] != ".":
				return []
			i += 1
			if i >= s.length():
				return []
	return segments

## Split a key=value line into [key_text, value_text],
## [] when the line carries no top-level '=' (or, inside
## a section, ':'). The key side may not carry a CSV
## delimiter, so a spreadsheet header never shapes.
static func _kv_split(line: String,
		allow_colon: bool) -> Array:
	var i := 0
	while i < line.length():
		var ch := line[i]
		if ch in ["'", '"']:
			var q := _yaml_quoted_at(line, i)
			if q.is_empty():
				return []
			i = int(q[1])
			continue
		if ch == "=":
			var key := line.substr(0, i).strip_edges()
			if key == "" or key.contains(",") \
					or key.contains(";") \
					or key.contains("\t") \
					or key.contains("|"):
				return []
			return [key, line.substr(i + 1)]
		if allow_colon and ch == ":" \
				and i + 1 < line.length() \
				and line[i + 1] in [" ", "\t"]:
			var key2 := line.substr(0, i).strip_edges()
			if key2 == "" or key2.contains(",") \
					or key2.contains(";") \
					or key2.contains("\t") \
					or key2.contains("|"):
				return []
			return [key2, line.substr(i + 1)]
		i += 1
	return []

## Does this first content line shape a key=value file?
## A section header, or a key=value whose key is a key
## path. A lone spreadsheet header cell carrying '='
## after a comma never shapes (see _kv_split).
static func _kv_shaped_head(line: String) -> bool:
	var s := line.strip_edges()
	if s.begins_with("["):
		return not _kv_section(s).is_empty()
	var split := _kv_split(s, false)
	if split.is_empty():
		return false
	return not _kv_key_path(str(split[0])).is_empty()

## A section header line as [path, is_array], [] when
## the line is not one. A trailing comment is allowed.
static func _kv_section(line: String) -> Array:
	var s := line.strip_edges()
	var is_array := s.begins_with("[[")
	var close := "]]" if is_array else "]"
	var open_len := 2 if is_array else 1
	if not s.begins_with("["):
		return []
	var end := -1
	var i := open_len
	while i < s.length():
		if s[i] in ["'", '"']:
			var q := _yaml_quoted_at(s, i)
			if q.is_empty():
				return []
			i = int(q[1])
			continue
		if s.substr(i, close.length()) == close:
			end = i
			break
		i += 1
	if end < 0:
		return []
	var tail := s.substr(end + close.length()).strip_edges()
	if tail != "" and not tail.begins_with("#") \
			and not tail.begins_with(";"):
		return []
	var path := _kv_key_path(s.substr(open_len,
		end - open_len))
	if path.is_empty():
		return []
	return [path, is_array]

static func _kv_map_node() -> Dictionary:
	return {"k": "map", "e": []}

static func _kv_find_entry(node: Dictionary,
		key: String) -> Dictionary:
	for entry in node.e:
		if str(entry[0]) == key:
			return entry[1]
	return {}

## Walk/create intermediate map nodes for path segments
## inside node. {} with state.error on a value/table
## clash. An array node walks into its last element
## (TOML [rows.stats] after [[rows]]).
static func _kv_walk(state: Dictionary,
		node: Dictionary, path: Array) -> Dictionary:
	var cur := node
	for seg in path:
		if str(cur.k) == "arr":
			if (cur.items as Array).is_empty():
				state["error"] = "TOML/INI section path '" \
					+ ".".join(path) \
					+ "' walks into an empty array table"
				return {}
			cur = cur.items[cur.items.size() - 1]
		if str(cur.k) != "map":
			state["error"] = "TOML/INI key '" + str(seg) \
				+ "' is both a value and a table"
			return {}
		var child := _kv_find_entry(cur, str(seg))
		if child.is_empty():
			child = _kv_map_node()
			(cur.e as Array).append([str(seg), child])
		elif str(child.k) == "leaf":
			state["error"] = "TOML/INI key '" + str(seg) \
				+ "' is both a value and a table; " \
				+ "rename one of them"
			return {}
		cur = child
	if str(cur.k) == "arr":
		if (cur.items as Array).is_empty():
			state["error"] = "TOML/INI section path walks " \
				+ "into an empty array table"
			return {}
		cur = cur.items[cur.items.size() - 1]
	return cur

static func _kv_node_json(node: Dictionary) -> String:
	if str(node.k) == "leaf":
		return str(node.j)
	if str(node.k) == "arr":
		var items: Array = []
		for item in node.items:
			items.append(_kv_node_json(item))
		return "[" + ",".join(items) + "]"
	var entries: Array = []
	for entry in node.e:
		entries.append(_foreign_json_quote(str(entry[0])) \
			+ ":" + _kv_node_json(entry[1]))
	return "{" + ",".join(entries) + "}"

static func _kv_to_json(text: String) -> Array:
	var body := text.trim_prefix("\ufeff")
	var raw_lines := body.split("\n")
	var sig: Array = []
	for idx in raw_lines.size():
		var line := str(raw_lines[idx]).trim_suffix("\r")
		var trimmed := line.strip_edges()
		if trimmed == "" or trimmed.begins_with("#") \
				or trimmed.begins_with(";"):
			continue
		sig.append({"text": trimmed, "no": idx + 1,
			"raw_idx": idx})
	if sig.is_empty():
		return []
	var head := str(sig[0].text)
	var head_section := _kv_section(head)
	var head_split := _kv_split(head, false)
	if head_section.is_empty() and head_split.is_empty():
		return []
	if head_section.is_empty():
		if _kv_key_path(str(head_split[0])).is_empty():
			return []
		# One lone key=value is a row only when it names
		# itself; otherwise a stray spreadsheet cell
		# carrying '=' would invent a table.
		if sig.size() == 1:
			var only := _kv_key_path(str(head_split[0]))
			if only.size() != 1 or str(only[0]).to_lower() \
					not in ["id", "_id"] \
					and str(only[0]) != "Name":
				return []
		elif _kv_section(str(sig[1].text)).is_empty() \
				and _kv_split(str(sig[1].text),
					true).is_empty() \
				and _kv_key_path(
					str(sig[1].text)).is_empty():
			return []
	var state := {"error": ""}
	var root := _kv_map_node()
	var current := root
	var defined := {}
	var li := 0
	while li < sig.size():
		var entry: Dictionary = sig[li]
		var line := str(entry.text)
		var section := _kv_section(line)
		if not section.is_empty():
			var path: Array = section[0]
			var parent := _kv_walk(state, root,
				path.slice(0, path.size() - 1))
			if parent.is_empty():
				return ["", str(state.error)]
			var last := str(path[path.size() - 1])
			if bool(section[1]):
				var arr := _kv_find_entry(parent, last)
				if arr.is_empty():
					arr = {"k": "arr", "items": []}
					(parent.e as Array).append([last, arr])
				elif str(arr.k) != "arr":
					return ["", "TOML/INI '[[" \
						+ ".".join(path) \
						+ "]]' redefines a value/table " \
						+ "as an array of tables"]
				current = _kv_map_node()
				(arr.items as Array).append(current)
			else:
				var joined := ".".join(path)
				if defined.has(joined):
					# A repeated section stays a second
					# entry: the duplicate-key guard
					# names it and merge refuses,
					# instead of silently merging.
					current = _kv_map_node()
					(parent.e as Array).append(
						[last, current])
				else:
					defined[joined] = true
					var found := _kv_find_entry(parent, last)
					if found.is_empty():
						current = _kv_map_node()
						(parent.e as Array).append(
							[last, current])
					elif str(found.k) == "map":
						current = found
					elif str(found.k) == "arr":
						current = _kv_walk(state, found, [])
						if current.is_empty():
							return ["", str(state.error)]
					else:
						return ["", "TOML/INI section '[" \
							+ joined + "]' redefines " \
							+ "a value as a table"]
			li += 1
			continue
		if line.begins_with("["):
			return ["", "TOML/INI line %d is not a readable section header: %s" \
				% [int(entry.no), line.left(60)]]
		var split := _kv_split(line, true)
		if split.is_empty():
			# A bare key (INI flag / .properties key with
			# no value) inside a shaped file.
			var bare := _kv_key_path(line)
			if bare.is_empty():
				return ["", "TOML/INI line %d could not be read as key = value: %s" \
					% [int(entry.no), line.left(60)]]
			state["bare_keys"] = int(state.get(
				"bare_keys", 0)) + 1
			var bare_parent := _kv_walk(state, current,
				bare.slice(0, bare.size() - 1))
			if bare_parent.is_empty():
				return ["", str(state.error)]
			(bare_parent.e as Array).append(
				[str(bare[bare.size() - 1]),
					{"k": "leaf", "j": "true"}])
			li += 1
			continue
		var key_path := _kv_key_path(str(split[0]))
		if key_path.is_empty():
			return ["", "TOML/INI line %d has an unreadable key: %s" \
				% [int(entry.no), str(split[0]).left(60)]]
		# Join continuation lines: an open array/inline
		# table/multiline string, or a trailing backslash
		# (.properties), owns the following raw lines.
		var value_text := str(split[1])
		var raw_idx := int(entry.raw_idx)
		while _kv_value_open(value_text) \
				or value_text.strip_edges().ends_with("\\"):
			if value_text.strip_edges().ends_with("\\") \
					and not _kv_value_open(value_text):
				value_text = value_text.strip_edges() \
					.trim_suffix("\\")
			raw_idx += 1
			if raw_idx >= raw_lines.size():
				return ["", "TOML/INI value for '%s' (line %d) is unterminated" \
					% [str(split[0]).left(40),
						int(entry.no)]]
			value_text += "\n" \
				+ str(raw_lines[raw_idx]).trim_suffix("\r")
		while li + 1 < sig.size() \
				and int(sig[li + 1].raw_idx) <= raw_idx:
			li += 1
		var flow := {"s": value_text, "i": 0, "error": "",
			"depth": 0}
		var json_value := _kv_value(state, flow, "")
		if str(flow.error) != "":
			return ["", "TOML/INI line %d: %s" \
				% [int(entry.no), str(flow.error)]]
		_kv_skip_ws(flow)
		var tail := value_text.substr(int(flow.i)).strip_edges()
		if tail != "" and not tail.begins_with("#") \
				and not tail.begins_with(";"):
			return ["", "TOML/INI line %d has trailing text after the value: %s" \
				% [int(entry.no), tail.left(60)]]
		var parent2 := _kv_walk(state, current,
			key_path.slice(0, key_path.size() - 1))
		if parent2.is_empty():
			return ["", str(state.error)]
		var leaf_key := str(key_path[key_path.size() - 1])
		var existing := _kv_find_entry(parent2, leaf_key)
		if not existing.is_empty() \
				and str(existing.k) != "leaf":
			return ["", "TOML/INI key '" + leaf_key \
				+ "' is both a table and a value; " \
				+ "rename one of them"]
		(parent2.e as Array).append([leaf_key,
			{"k": "leaf", "j": json_value}])
		li += 1
	if (root.e as Array).is_empty():
		return []
	# Root shaping, mirroring the YAML converter: an id
	# at the root is one row (sections are its struct
	# columns); sections beside root scalars are keyed
	# rows with the scalars named ignored; all-scalar
	# roots are one row without an id (synthesized,
	# merge refuses).
	var has_id := false
	var has_table := false
	var root_scalars: Array = []
	for entry2 in root.e:
		var node2: Dictionary = entry2[1]
		if str(node2.k) == "leaf":
			root_scalars.append(str(entry2[0]))
			if str(entry2[0]).to_lower() in ["id", "_id"] \
					or str(entry2[0]) == "Name":
				has_id = true
		else:
			has_table = true
	var json := ""
	if has_id or not has_table:
		json = "[" + _kv_node_json(root) + "]"
	elif not root_scalars.is_empty() \
			and not _kv_root_is_wrapper(root):
		var kept := _kv_map_node()
		for entry3 in root.e:
			if str((entry3[1] as Dictionary).k) != "leaf":
				(kept.e as Array).append(entry3)
		state["ignored_root"] = ", ".join(
			root_scalars.slice(0, 8)) \
			+ ("…" if root_scalars.size() > 8 else "")
		json = _kv_node_json(kept)
	else:
		json = _kv_node_json(root)
	return [json, _kv_notes_text(state)]

## A root holding a row array under one key (rows =
## [{…}], [[rows]]) is a wrapper: its scalar siblings
## are metadata the foreign pipeline already names.
static func _kv_root_is_wrapper(root: Dictionary) -> bool:
	for entry in root.e:
		if str((entry[1] as Dictionary).k) == "arr":
			return true
	return false

## Is this value text still open (unbalanced brackets
## or an unterminated multiline string)?
static func _kv_value_open(s: String) -> bool:
	var depth := 0
	var i := 0
	while i < s.length():
		if s.substr(i, 3) in ["\"\"\"", "'''"]:
			var close := s.find(s.substr(i, 3), i + 3)
			if close < 0:
				return true
			i = close + 3
			continue
		var ch := s[i]
		if ch in ["'", '"']:
			var q := _yaml_quoted_at(s, i)
			if q.is_empty():
				return false
			i = int(q[1])
			continue
		if ch in ["[", "{", "("]:
			depth += 1
		elif ch in ["]", "}", ")"]:
			depth -= 1
		i += 1
	return depth > 0

static func _kv_skip_ws(flow: Dictionary) -> void:
	var s := str(flow.s)
	while int(flow.i) < s.length():
		var ch := s[int(flow.i)]
		if ch in [" ", "\t", "\n", "\r"]:
			flow["i"] = int(flow.i) + 1
			continue
		if ch == "#" or ch == ";":
			var nl := s.find("\n", int(flow.i))
			if nl < 0:
				flow["i"] = s.length()
			else:
				flow["i"] = nl + 1
			continue
		break

## One TOML/INI/cfg value as JSON text. stop_chars ends
## a bare scalar inside a collection ("" at top level,
## where the bare text runs to the comment/end).
static func _kv_value(state: Dictionary,
		flow: Dictionary, stop_chars: String) -> String:
	# A #hex colour at value position is data, not the
	# comment _kv_skip_ws would eat it as.
	var ahead := int(flow.i)
	var text0 := str(flow.s)
	while ahead < text0.length() \
			and text0[ahead] in [" ", "\t"]:
		ahead += 1
	if ahead < text0.length() and text0[ahead] == "#":
		var hex_end := ahead + 1
		while hex_end < text0.length() \
				and text0[hex_end].is_valid_hex_number(false):
			hex_end += 1
		if hex_end - ahead - 1 in [3, 4, 6, 8] and (
				hex_end >= text0.length()
				or text0[hex_end] in [" ", "\t", "\n",
					",", "]", "}", ")", ";"]):
			flow["i"] = ahead
			var bare_end := hex_end
			flow["i"] = bare_end
			return _foreign_json_quote(
				text0.substr(ahead, hex_end - ahead))
	_kv_skip_ws(flow)
	var s := str(flow.s)
	if int(flow.depth) > 64:
		flow["error"] = "value nesting is deeper than 64 levels"
		return "null"
	if int(flow.i) >= s.length() \
			or (stop_chars != "" and s[int(flow.i)] \
				in stop_chars):
		if stop_chars == "":
			state["empty_values"] = int(state.get(
				"empty_values", 0)) + 1
		return "null"
	var ch := s[int(flow.i)]
	if s.substr(int(flow.i), 3) in ["\"\"\"", "'''"]:
		var marker := s.substr(int(flow.i), 3)
		var close := s.find(marker, int(flow.i) + 3)
		if close < 0:
			flow["error"] = "multiline string is unterminated"
			return "null"
		var inner := s.substr(int(flow.i) + 3,
			close - int(flow.i) - 3)
		flow["i"] = close + 3
		if inner.begins_with("\n"):
			inner = inner.substr(1)
		elif inner.begins_with("\r\n"):
			inner = inner.substr(2)
		if marker == "\"\"\"":
			inner = _kv_unescape(state, inner)
		return _foreign_json_quote(inner)
	if ch in ["'", '"']:
		var q := _kv_quoted_at(state, s, int(flow.i))
		if q.is_empty():
			flow["error"] = "quoted string is unterminated"
			return "null"
		flow["i"] = int(q[1])
		return _foreign_json_quote(str(q[0]))
	if ch == "&" or ch == "^":
		# Godot StringName / NodePath literal.
		if int(flow.i) + 1 < s.length() \
				and s[int(flow.i) + 1] in ["'", '"']:
			flow["i"] = int(flow.i) + 1
			return _kv_value(state, flow, stop_chars)
	if ch == "[":
		return _kv_array(state, flow)
	if ch == "{":
		return _kv_inline_table(state, flow)
	# Godot constructor: PackedStringArray("a"),
	# Vector2(1, 2), Color(1, 0, 0). An unknown Word(…)
	# stays plain INI text.
	var word_end := int(flow.i)
	while word_end < s.length() \
			and (s[word_end].is_valid_identifier() \
				or (s[word_end] >= "0" \
					and s[word_end] <= "9")):
		word_end += 1
	var word := s.substr(int(flow.i),
		word_end - int(flow.i))
	if word != "" and word_end < s.length() \
			and s[word_end] == "(":
		var ctor := _kv_constructor(state, flow, word,
			word_end)
		if ctor != "":
			return ctor
		if str(flow.error) != "":
			return "null"
	# Bare scalar: to the stop char, or (top level) to a
	# trailing comment. A '#hex' colour value and a ';'
	# with no space before it are data, not comments.
	var start := int(flow.i)
	var i := start
	while i < s.length():
		var c := s[i]
		if stop_chars != "" and c in stop_chars:
			break
		if c == "\n":
			break
		if c in ["#", ";"] and i > start \
				and s[i - 1] in [" ", "\t"]:
			break
		i += 1
	flow["i"] = i
	var bare := s.substr(start, i - start).strip_edges()
	return _kv_bare_json(state, bare)

static func _kv_array(state: Dictionary,
		flow: Dictionary) -> String:
	var s := str(flow.s)
	flow["i"] = int(flow.i) + 1
	flow["depth"] = int(flow.depth) + 1
	var items: Array = []
	while true:
		_kv_skip_ws(flow)
		if int(flow.i) >= s.length():
			flow["error"] = "array is unterminated"
			return "null"
		if s[int(flow.i)] == "]":
			flow["i"] = int(flow.i) + 1
			break
		items.append(_kv_value(state, flow, ",]"))
		if str(flow.error) != "":
			return "null"
		_kv_skip_ws(flow)
		if int(flow.i) < s.length() \
				and s[int(flow.i)] == ",":
			flow["i"] = int(flow.i) + 1
			continue
		if int(flow.i) < s.length() \
				and s[int(flow.i)] == "]":
			flow["i"] = int(flow.i) + 1
			break
		flow["error"] = "array is missing ',' or ']'"
		return "null"
	flow["depth"] = int(flow.depth) - 1
	return "[" + ",".join(items) + "]"

static func _kv_inline_table(state: Dictionary,
		flow: Dictionary) -> String:
	var s := str(flow.s)
	flow["i"] = int(flow.i) + 1
	flow["depth"] = int(flow.depth) + 1
	var root := _kv_map_node()
	while true:
		_kv_skip_ws(flow)
		if int(flow.i) >= s.length():
			flow["error"] = "inline table is unterminated"
			return "null"
		if s[int(flow.i)] == "}":
			flow["i"] = int(flow.i) + 1
			break
		# Key: quoted, or bare up to = / : (dotted keys
		# nest like top-level ones).
		var key_text := ""
		if s[int(flow.i)] in ["'", '"']:
			var q := _kv_quoted_at(state, s, int(flow.i))
			if q.is_empty():
				flow["error"] = "inline table key is unterminated"
				return "null"
			key_text = str(q[0])
			flow["i"] = int(q[1])
			_kv_skip_ws(flow)
			# A quoted key may still carry a dotted tail.
			if int(flow.i) < s.length() \
					and s[int(flow.i)] == ".":
				var tail_start := int(flow.i)
				while int(flow.i) < s.length() \
						and s[int(flow.i)] not in ["=", ":"]:
					flow["i"] = int(flow.i) + 1
				key_text = "\"" + key_text + "\"" \
					+ s.substr(tail_start,
						int(flow.i) - tail_start)
		else:
			var kstart := int(flow.i)
			while int(flow.i) < s.length() \
					and s[int(flow.i)] not in ["=", ":", ",", "}"]:
				flow["i"] = int(flow.i) + 1
			key_text = s.substr(kstart,
				int(flow.i) - kstart).strip_edges()
		_kv_skip_ws(flow)
		if int(flow.i) >= s.length() \
				or s[int(flow.i)] not in ["=", ":"]:
			flow["error"] = "inline table entry '" \
				+ key_text.left(40) \
				+ "' has no '=' value"
			return "null"
		flow["i"] = int(flow.i) + 1
		var value := _kv_value(state, flow, ",}")
		if str(flow.error) != "":
			return "null"
		var path := _kv_key_path(key_text)
		if path.is_empty():
			# A literal key with spaces etc. (Godot dict).
			path = [key_text]
		var parent := _kv_walk(state, root,
			path.slice(0, path.size() - 1))
		if parent.is_empty():
			flow["error"] = str(state.error)
			return "null"
		(parent.e as Array).append(
			[str(path[path.size() - 1]),
				{"k": "leaf", "j": value}])
		_kv_skip_ws(flow)
		if int(flow.i) < s.length() \
				and s[int(flow.i)] == ",":
			flow["i"] = int(flow.i) + 1
			continue
		if int(flow.i) < s.length() \
				and s[int(flow.i)] == "}":
			flow["i"] = int(flow.i) + 1
			break
		flow["error"] = "inline table is missing ',' or '}'"
		return "null"
	flow["depth"] = int(flow.depth) - 1
	return _kv_node_json(root)

## Godot constructor values from a .cfg. "" when word
## is not a known constructor (plain text then); a
## known-but-unreadable one (Basis, Transform) errors
## by name instead of guessing.
static func _kv_constructor(state: Dictionary,
		flow: Dictionary, word: String,
		paren_at: int) -> String:
	var packed := ["PackedStringArray", "PackedInt32Array",
		"PackedInt64Array", "PackedFloat32Array",
		"PackedFloat64Array", "PackedByteArray",
		"PackedVector2Array", "PackedVector3Array",
		"PackedColorArray"]
	var vectors := {"Vector2": ["x", "y"],
		"Vector2i": ["x", "y"],
		"Vector3": ["x", "y", "z"],
		"Vector3i": ["x", "y", "z"],
		"Vector4": ["x", "y", "z", "w"],
		"Vector4i": ["x", "y", "z", "w"],
		"Quaternion": ["x", "y", "z", "w"],
		"Color": ["r", "g", "b", "a"],
		"Rect2": ["x", "y", "w", "h"],
		"Rect2i": ["x", "y", "w", "h"]}
	if word in ["Basis", "Transform2D", "Transform3D",
			"Projection", "AABB", "Plane", "RID",
			"Object", "Callable", "Signal"]:
		flow["error"] = "Godot constructor '" + word \
			+ "(…)' is not read; convert it to plain " \
			+ "values or JSON"
		return ""
	if word not in packed and not vectors.has(word) \
			and word not in ["NodePath", "StringName"]:
		return ""
	var s := str(flow.s)
	flow["i"] = paren_at + 1
	flow["depth"] = int(flow.depth) + 1
	var args: Array = []
	while true:
		_kv_skip_ws(flow)
		if int(flow.i) >= s.length():
			flow["error"] = word + "(…) is unterminated"
			return "null"
		if s[int(flow.i)] == ")":
			flow["i"] = int(flow.i) + 1
			break
		args.append(_kv_value(state, flow, ",)"))
		if str(flow.error) != "":
			return "null"
		_kv_skip_ws(flow)
		if int(flow.i) < s.length() \
				and s[int(flow.i)] == ",":
			flow["i"] = int(flow.i) + 1
			continue
		if int(flow.i) < s.length() \
				and s[int(flow.i)] == ")":
			flow["i"] = int(flow.i) + 1
			break
		flow["error"] = word + "(…) is missing ',' or ')'"
		return "null"
	flow["depth"] = int(flow.depth) - 1
	state["constructors"] = int(state.get(
		"constructors", 0)) + 1
	if word in packed:
		return "[" + ",".join(args) + "]"
	if word in ["NodePath", "StringName"]:
		return args[0] if not args.is_empty() else "\"\""
	if word == "Color" and args.size() == 1:
		return str(args[0])
	var fields: Array = vectors[word]
	var entries: Array = []
	for fi in mini(fields.size(), args.size()):
		entries.append(_foreign_json_quote(
			str(fields[fi])) + ":" + str(args[fi]))
	return "{" + ",".join(entries) + "}"

## A quoted TOML/INI/cfg string at s[at]: [decoded,
## next_index] or [] when unterminated. Double quotes
## take escapes (unknown ones kept as written, counted:
## an INI "C:\path" is not an escape error); single
## quotes are literal.
static func _kv_quoted_at(state: Dictionary,
		s: String, at: int) -> Array:
	var quote := s[at]
	var i := at + 1
	var out := ""
	while i < s.length():
		var ch := s[i]
		if ch == quote:
			return [out, i + 1]
		if quote == "\"" and ch == "\\" \
				and i + 1 < s.length():
			var esc := s[i + 1]
			if esc in ["u", "U"]:
				var digits := 4 if esc == "u" else 8
				var hex := s.substr(i + 2, digits)
				if hex.length() == digits \
						and hex.is_valid_hex_number(false):
					out += char(hex.hex_to_int())
					i += 2 + digits
					continue
			var decoded := _kv_escape_char(esc)
			if decoded == "":
				state["unknown_escapes"] = int(state.get(
					"unknown_escapes", 0)) + 1
				out += "\\" + esc
			else:
				out += decoded
			i += 2
			continue
		out += ch
		i += 1
	return []

static func _kv_escape_char(esc: String) -> String:
	match esc:
		"n": return "\n"
		"t": return "\t"
		"r": return "\r"
		"b": return "\b"
		"f": return "\f"
		"e": return char(27)
		"\"": return "\""
		"'": return "'"
		"\\": return "\\"
		"/": return "/"
		"a": return char(7)
		"v": return char(11)
	return ""

static func _kv_unescape(state: Dictionary,
		s: String) -> String:
	var out := ""
	var i := 0
	while i < s.length():
		if s[i] == "\\" and i + 1 < s.length():
			var esc := s[i + 1]
			if esc in ["u", "U"]:
				var digits := 4 if esc == "u" else 8
				var hex := s.substr(i + 2, digits)
				if hex.length() == digits \
						and hex.is_valid_hex_number(false):
					out += char(hex.hex_to_int())
					i += 2 + digits
					continue
			if esc in [" ", "\t", "\n", "\r"]:
				# TOML line-ending backslash: skip the
				# whitespace run it joins over.
				i += 1
				while i < s.length() \
						and s[i] in [" ", "\t", "\n", "\r"]:
					i += 1
				continue
			var decoded := _kv_escape_char(esc)
			if decoded == "":
				state["unknown_escapes"] = int(state.get(
					"unknown_escapes", 0)) + 1
				out += "\\" + esc
			else:
				out += decoded
			i += 2
			continue
		out += s[i]
		i += 1
	return out

## One bare TOML/INI scalar as JSON text: source typing
## like YAML plain scalars (yes/no bools named), TOML
## number spellings normalized (1_000.5, 5., .5, inf),
## dates/times and plain INI text stay text.
static func _kv_bare_json(state: Dictionary,
		bare: String) -> String:
	var t := bare.strip_edges()
	if t == "":
		state["empty_values"] = int(state.get(
			"empty_values", 0)) + 1
		return "null"
	if t == "None":
		return "null"
	var lower := t.to_lower()
	if lower in ["inf", "+inf", "infinity", "+infinity"]:
		return "Infinity"
	if lower in ["-inf", "-infinity"]:
		return "-Infinity"
	if lower in ["nan", "+nan", "-nan"]:
		return "NaN"
	# A numeric-looking token: underscores are grouping,
	# a trailing/leading point is a float spelling the
	# JSON form must spell with a digit both sides.
	var probe := t
	if probe.begins_with("-") or probe.begins_with("+"):
		probe = probe.substr(1)
	if probe != "" and (probe[0].is_valid_int() \
			or probe.begins_with(".")):
		var cleaned := t.replace("_", "")
		cleaned = cleaned.replace(".e", ".0e") \
			.replace(".E", ".0E")
		if cleaned.ends_with("."):
			cleaned += "0"
		if cleaned.begins_with("."):
			cleaned = "0" + cleaned
		elif cleaned.begins_with("+.") \
				or cleaned.begins_with("-."):
			cleaned = cleaned.substr(0, 1) + "0" \
				+ cleaned.substr(1)
		return _foreign_scalar_json(cleaned, true, state)
	return _foreign_scalar_json(t, true, state)

## --- Foreign SQL INSERT row sets -----------------------
## A database dump (INSERT INTO weapons (id, hp) VALUES
## ('sword', 10), ('bow', 5);) refused whole with a
## CSV-header / "Not valid JSON" error that never named
## the format. INSERT/REPLACE row sets convert to the
## JSON row-object array the foreign pipeline already
## judges; dump scaffolding (CREATE TABLE, LOCK, SET…)
## is skipped and named, an UPDATE/SELECT source or a
## blob/function value refuses by name instead of
## guessing. [] when the text is not that shape.

static func _sql_shaped_head(text: String) -> bool:
	var s := text.trim_prefix("\ufeff").strip_edges()
	# Dump comment banners ride ahead of the statements.
	while s.begins_with("--") or s.begins_with("#") \
			or s.begins_with("/*"):
		if s.begins_with("/*"):
			var close := s.find("*/")
			if close < 0:
				return false
			s = s.substr(close + 2).strip_edges()
		else:
			var nl := s.find("\n")
			if nl < 0:
				return false
			s = s.substr(nl + 1).strip_edges()
	var word := _sql_word(s, 0).to_upper()
	if word in ["INSERT", "REPLACE"]:
		return true
	if word == "CREATE":
		var rest := s.substr(6).strip_edges()
		return _sql_word(rest, 0).to_upper() == "TABLE"
	return false

static func _sql_word(s: String, at: int) -> String:
	var i := at
	while i < s.length() and s[i] in [" ", "\t", "\n", "\r"]:
		i += 1
	var start := i
	while i < s.length() and (s[i].is_valid_identifier() \
			or (s[i] >= "0" and s[i] <= "9")):
		i += 1
	return s.substr(start, i - start)

static func _sql_notes_text(state: Dictionary) -> String:
	var notes: Array = []
	var foreign := _foreign_notes_text(state)
	if foreign != "":
		notes.append(foreign)
	if int(state.get("skipped_statements", 0)) > 0:
		notes.append("%d non-INSERT statement(s) skipped (CREATE TABLE/LOCK/SET dump scaffolding)" \
			% int(state.skipped_statements))
	if int(state.get("tail_clauses", 0)) > 0:
		notes.append("%d ON CONFLICT/ON DUPLICATE KEY/RETURNING clause(s) ignored" \
			% int(state.tail_clauses))
	if str(state.get("tables", "")) != "":
		notes.append("rows read from table(s): " \
			+ str(state.tables))
	return "; ".join(notes)

## Split SQL text into statements on ';' outside
## strings/identifiers, comments removed. A trailing
## statement without ';' still counts.
static func _sql_statements(text: String) -> Array:
	var out: Array = []
	var cur := ""
	var i := 0
	while i < text.length():
		var ch := text[i]
		if ch in ["'", '"', "`"]:
			var j := i + 1
			while j < text.length():
				if text[j] == "\\" and ch != "`":
					j += 2
					continue
				if text[j] == ch:
					if j + 1 < text.length() \
							and text[j + 1] == ch:
						j += 2
						continue
					j += 1
					break
				j += 1
			cur += text.substr(i, j - i)
			i = j
			continue
		if ch == "-" and i + 1 < text.length() \
				and text[i + 1] == "-" \
				and (i + 2 >= text.length() \
					or text[i + 2] in [" ", "\t", "\n", "\r"]):
			var nl := text.find("\n", i)
			i = text.length() if nl < 0 else nl
			cur += " "
			continue
		if ch == "#" :
			var nl2 := text.find("\n", i)
			i = text.length() if nl2 < 0 else nl2
			cur += " "
			continue
		if ch == "/" and i + 1 < text.length() \
				and text[i + 1] == "*":
			var close := text.find("*/", i + 2)
			i = text.length() if close < 0 else close + 2
			cur += " "
			continue
		if ch == ";":
			if cur.strip_edges() != "":
				out.append(cur.strip_edges())
			cur = ""
			i += 1
			continue
		cur += ch
		i += 1
	if cur.strip_edges() != "":
		out.append(cur.strip_edges())
	return out

static func _sql_skip_ws(flow: Dictionary) -> void:
	var s := str(flow.s)
	while int(flow.i) < s.length() \
			and s[int(flow.i)] in [" ", "\t", "\n", "\r"]:
		flow["i"] = int(flow.i) + 1

## An SQL identifier at the cursor (backtick/double-
## quoted/bare, dotted parts kept last: db.weapons is
## weapons), "" when none.
static func _sql_ident(flow: Dictionary) -> String:
	_sql_skip_ws(flow)
	var s := str(flow.s)
	var name := ""
	while int(flow.i) < s.length():
		var ch := s[int(flow.i)]
		if ch in ["`", '"', "["]:
			var close := "]" if ch == "[" else ch
			var end := s.find(close, int(flow.i) + 1)
			if end < 0:
				flow["error"] = "SQL identifier is unterminated"
				return ""
			name = s.substr(int(flow.i) + 1,
				end - int(flow.i) - 1)
			flow["i"] = end + 1
		else:
			var word := _sql_word(s, int(flow.i))
			if word == "":
				break
			name = word
			flow["i"] = int(flow.i) \
				+ s.substr(int(flow.i)).find(word) \
				+ word.length()
		_sql_skip_ws(flow)
		if int(flow.i) < s.length() \
				and s[int(flow.i)] == ".":
			flow["i"] = int(flow.i) + 1
			continue
		break
	return name

## One SQL value as JSON text, flow.error naming a
## value this reader refuses (blob, function call,
## subquery) instead of guessing.
static func _sql_value(state: Dictionary,
		flow: Dictionary) -> String:
	_sql_skip_ws(flow)
	var s := str(flow.s)
	if int(flow.i) >= s.length():
		flow["error"] = "SQL value is missing"
		return "null"
	var ch := s[int(flow.i)]
	if ch in ["'", '"']:
		var decoded := _sql_string(flow)
		if str(flow.error) != "":
			return "null"
		return _foreign_json_quote(decoded)
	if ch in ["x", "X", "b", "B"] \
			and int(flow.i) + 1 < s.length() \
			and s[int(flow.i) + 1] == "'":
		flow["error"] = "SQL blob/bit literal (" + ch \
			+ "'…') is not read; export it as text"
		return "null"
	var start := int(flow.i)
	var i := start
	var depth := 0
	while i < s.length():
		var c := s[i]
		if c in ["'", '"', "`"]:
			var j := i + 1
			while j < s.length() and s[j] != c:
				j += 2 if s[j] == "\\" else 1
			i = j + 1
			continue
		if c == "(":
			depth += 1
		elif c == ")":
			if depth == 0:
				break
			depth -= 1
		elif c == "," and depth == 0:
			break
		i += 1
	flow["i"] = i
	var token := s.substr(start, i - start).strip_edges()
	if token == "":
		flow["error"] = "SQL value is missing"
		return "null"
	var upper := token.to_upper()
	if upper == "NULL":
		return "null"
	if upper == "TRUE":
		return "true"
	if upper == "FALSE":
		return "false"
	if token.contains("("):
		flow["error"] = "SQL expression value '" \
			+ token.left(40) \
			+ "' is not read; export its result as a plain value"
		return "null"
	if upper.begins_with("0X"):
		flow["error"] = "SQL hex/blob literal '" \
			+ token.left(40) \
			+ "' is not read; export it as text"
		return "null"
	return _kv_bare_json(state, token)

static func _sql_string(flow: Dictionary) -> String:
	var s := str(flow.s)
	var quote := s[int(flow.i)]
	var i := int(flow.i) + 1
	var out := ""
	while i < s.length():
		var ch := s[i]
		if ch == "\\" and i + 1 < s.length():
			var esc := s[i + 1]
			var decoded := _kv_escape_char(esc)
			out += decoded if decoded != "" else esc
			i += 2
			continue
		if ch == quote:
			if i + 1 < s.length() and s[i + 1] == quote:
				out += quote
				i += 2
				continue
			flow["i"] = i + 1
			return out
		out += ch
		i += 1
	flow["error"] = "SQL string is unterminated"
	return ""

static func _sql_to_json(text: String) -> Array:
	if not _sql_shaped_head(text):
		return []
	var state := {"error": ""}
	var rows: Array = []
	var tables: Array = []
	var saw_insert := false
	for stmt in _sql_statements(
			text.trim_prefix("\ufeff")):
		var flow := {"s": str(stmt), "i": 0, "error": ""}
		var verb := _sql_word(str(stmt), 0).to_upper()
		if verb in ["CREATE", "DROP", "LOCK", "UNLOCK",
				"SET", "USE", "BEGIN", "COMMIT",
				"START", "ALTER", "PRAGMA", "VACUUM",
				"ANALYZE", "GRANT", "REVOKE"]:
			state["skipped_statements"] = int(state.get(
				"skipped_statements", 0)) + 1
			continue
		if verb not in ["INSERT", "REPLACE"]:
			return ["", "SQL " + verb \
				+ " statement is not read; import an " \
				+ "INSERT dump or convert it to CSV/JSON"]
		saw_insert = true
		flow["i"] = str(stmt).find(
			_sql_word(str(stmt), 0)) \
			+ _sql_word(str(stmt), 0).length()
		# Modifiers and the optional INTO.
		while true:
			var save := int(flow.i)
			var w := _sql_word(str(stmt), int(flow.i))
			if w.to_upper() in ["IGNORE", "LOW_PRIORITY",
					"DELAYED", "HIGH_PRIORITY", "INTO",
					"OR"]:
				flow["i"] = int(flow.i) \
					+ str(stmt).substr(int(flow.i)) \
						.find(w) + w.length()
				if w.to_upper() == "OR":
					var w2 := _sql_word(str(stmt),
						int(flow.i))
					flow["i"] = int(flow.i) \
						+ str(stmt).substr(int(flow.i)) \
							.find(w2) + w2.length()
				continue
			flow["i"] = save
			break
		var table := _sql_ident(flow)
		if str(flow.error) != "":
			return ["", str(flow.error)]
		if table == "":
			return ["", "SQL INSERT carries no table name"]
		if table not in tables:
			tables.append(table)
		_sql_skip_ws(flow)
		var columns: Array = []
		if int(flow.i) < str(stmt).length() \
				and str(stmt)[int(flow.i)] == "(":
			flow["i"] = int(flow.i) + 1
			while true:
				var col := _sql_ident(flow)
				if str(flow.error) != "":
					return ["", str(flow.error)]
				if col == "":
					return ["", "SQL INSERT column list for '" \
						+ table + "' could not be read"]
				columns.append(col)
				_sql_skip_ws(flow)
				if int(flow.i) < str(stmt).length() \
						and str(stmt)[int(flow.i)] == ",":
					flow["i"] = int(flow.i) + 1
					continue
				if int(flow.i) < str(stmt).length() \
						and str(stmt)[int(flow.i)] == ")":
					flow["i"] = int(flow.i) + 1
					break
				return ["", "SQL INSERT column list for '" \
					+ table + "' is missing ',' or ')'"]
		var mode := _sql_word(str(stmt),
			int(flow.i)).to_upper()
		if mode == "SELECT":
			return ["", "SQL INSERT … SELECT is not read; " \
				+ "export the rows as VALUES or CSV"]
		if mode == "SET":
			# MySQL INSERT … SET col = value, …
			flow["i"] = int(flow.i) \
				+ str(stmt).substr(int(flow.i)) \
					.find(_sql_word(str(stmt),
						int(flow.i))) \
				+ _sql_word(str(stmt), int(flow.i)).length()
			var entries: Array = []
			while true:
				var col2 := _sql_ident(flow)
				_sql_skip_ws(flow)
				if col2 == "" or int(flow.i) \
						>= str(stmt).length() \
						or str(stmt)[int(flow.i)] != "=":
					return ["", "SQL INSERT … SET entry could not be read"]
				flow["i"] = int(flow.i) + 1
				var val := _sql_value(state, flow)
				if str(flow.error) != "":
					return ["", str(flow.error)]
				entries.append(_foreign_json_quote(col2) \
					+ ":" + val)
				_sql_skip_ws(flow)
				if int(flow.i) < str(stmt).length() \
						and str(stmt)[int(flow.i)] == ",":
					flow["i"] = int(flow.i) + 1
					continue
				break
			rows.append("{" + ",".join(entries) + "}")
			_sql_tail(state, flow)
			if str(flow.error) != "":
				return ["", str(flow.error)]
			continue
		if mode not in ["VALUES", "VALUE"]:
			if columns.is_empty():
				return ["", "SQL INSERT into '" + table \
					+ "' carries no column list; add one " \
					+ "(INSERT INTO " + table \
					+ " (id, …) VALUES …) so columns " \
					+ "have names"]
			return ["", "SQL INSERT into '" + table \
				+ "' has no VALUES rows this reader can read"]
		if columns.is_empty():
			return ["", "SQL INSERT into '" + table \
				+ "' carries no column list; add one " \
				+ "(INSERT INTO " + table \
				+ " (id, …) VALUES …) so columns have names"]
		flow["i"] = int(flow.i) \
			+ str(stmt).substr(int(flow.i)) \
				.find(_sql_word(str(stmt), int(flow.i))) \
			+ _sql_word(str(stmt), int(flow.i)).length()
		var row_no := 0
		while true:
			_sql_skip_ws(flow)
			if int(flow.i) >= str(stmt).length() \
					or str(stmt)[int(flow.i)] != "(":
				break
			flow["i"] = int(flow.i) + 1
			row_no += 1
			var values: Array = []
			while true:
				values.append(_sql_value(state, flow))
				if str(flow.error) != "":
					return ["", str(flow.error)]
				_sql_skip_ws(flow)
				if int(flow.i) < str(stmt).length() \
						and str(stmt)[int(flow.i)] == ",":
					flow["i"] = int(flow.i) + 1
					continue
				if int(flow.i) < str(stmt).length() \
						and str(stmt)[int(flow.i)] == ")":
					flow["i"] = int(flow.i) + 1
					break
				return ["", "SQL VALUES row %d for '%s' is missing ',' or ')'" \
					% [row_no, table]]
			if values.size() != columns.size():
				return ["", "SQL VALUES row %d for '%s' carries %d values for %d columns" \
					% [row_no, table, values.size(),
						columns.size()]]
			var row_entries: Array = []
			for ci in columns.size():
				row_entries.append(_foreign_json_quote(
					str(columns[ci])) + ":" \
					+ str(values[ci]))
			rows.append("{" + ",".join(row_entries) + "}")
			_sql_skip_ws(flow)
			if int(flow.i) < str(stmt).length() \
					and str(stmt)[int(flow.i)] == ",":
				# Another row, unless the comma belongs
				# to an ON CONFLICT tail (checked by
				# the '(' test at the loop head).
				var save2 := int(flow.i)
				flow["i"] = int(flow.i) + 1
				_sql_skip_ws(flow)
				if int(flow.i) < str(stmt).length() \
						and str(stmt)[int(flow.i)] == "(":
					continue
				flow["i"] = save2
				break
			break
		if row_no == 0:
			return ["", "SQL INSERT into '" + table \
				+ "' carries no VALUES rows"]
		_sql_tail(state, flow)
		if str(flow.error) != "":
			return ["", str(flow.error)]
	if not saw_insert:
		return ["", "SQL text carries no INSERT rows; " \
			+ "import a dump with INSERT … VALUES or " \
			+ "convert it to CSV/JSON"]
	if tables.size() > 1:
		state["tables"] = ", ".join(tables)
	return ["[" + ",".join(rows) + "]",
		_sql_notes_text(state)]

## An ON CONFLICT / ON DUPLICATE KEY UPDATE /
## RETURNING tail after the rows: named ignored, the
## rows themselves already read. Any other tail is
## left for the caller to refuse via flow.error.
static func _sql_tail(state: Dictionary,
		flow: Dictionary) -> void:
	_sql_skip_ws(flow)
	var s := str(flow.s)
	if int(flow.i) >= s.length():
		return
	var word := _sql_word(s, int(flow.i)).to_upper()
	if word in ["ON", "RETURNING"]:
		state["tail_clauses"] = int(state.get(
			"tail_clauses", 0)) + 1
		flow["i"] = s.length()
		return
	flow["error"] = "SQL INSERT tail '" \
		+ s.substr(int(flow.i)).left(40) \
		+ "' is not read"

## --- Foreign Lua / GDScript table literals -------------
## A Lua data file (return { sword = {hp = 10} }, the
## shape half of game data ships in) and a GDScript
## dictionary pasted from the user's own code
## (const WEAPONS := {"sword": {"hp": 10}}) refused
## whole with a CSV-header / "Not valid JSON" error, or
## worse, the assignment line read as a TOML key and the
## whole table landed as JSON text in one synthesized
## row. Both are literal-only formats here: tables /
## dictionaries / arrays of scalars, nested; a function,
## a variable or an expression refuses by name instead
## of being guessed. Duplicate keys stay duplicated in
## the emitted JSON so the duplicate-key guard names
## them and merge refuses, exactly like YAML. [] when
## the text is not that shape (a bare multi-assignment
## key=value file stays with the TOML/INI reader);
## [json, notes, label] on success; ["", error, label]
## when it is that shape but a value cannot be read.

static func _script_shaped_head(text: String) -> bool:
	var head := text.trim_prefix("\ufeff").strip_edges()
	if head.begins_with("#!"):
		var nl := head.find("\n")
		if nl < 0:
			return false
		head = head.substr(nl + 1).strip_edges()
	# GDScript # comments above the literal; a YAML/TOML
	# comment line is followed by its own shape, which
	# the prefix checks below do not claim.
	while head.begins_with("#") or head.begins_with("--"):
		var nl2 := head.find("\n")
		if nl2 < 0:
			return false
		head = head.substr(nl2 + 1).strip_edges()
	for prefix in ["return {", "return [", "return{",
			"return[", "local ", "var ", "const ",
			"@export", "@onready", "static var ",
			"extends ", "class_name ", "@tool"]:
		if head.begins_with(prefix):
			return true
	if head.begins_with("{"):
		return true
	if head.begins_with("[") and head.length() > 1 \
			and head[1] in ["{", "\"", "'", "[", "&", "^"] \
			or (head.begins_with("[") and head.length() > 1
				and head[1] >= "0" and head[1] <= "9"):
		return true
	# NAME = { … } (Lua) — the TOML reader keeps the
	# multi-assignment inline-table shape: the parser
	# returns [] there and the caller falls through.
	var i := 0
	while i < head.length() \
			and (head[i].is_valid_identifier() \
				or (i > 0 and head[i] >= "0"
					and head[i] <= "9")):
		i += 1
	if i == 0:
		return false
	while i < head.length() and head[i] in [" ", "\t"]:
		i += 1
	if i >= head.length() or head[i] != "=" \
			or head.substr(i, 2) == "==":
		return false
	i += 1
	while i < head.length() and head[i] in [" ", "\t"]:
		i += 1
	return i < head.length() and head[i] in ["{", "["]

static func _script_notes_text(state: Dictionary) -> String:
	var notes: Array = []
	if str(state.get("var_name", "")) != "":
		notes.append("rows read from the '%s' table" \
			% str(state.var_name))
	if int(state.get("constructors", 0)) > 0:
		notes.append("%d Godot constructor value(s) " \
			% int(state.constructors) \
			+ "read as plain values")
	if int(state.get("mixed_tables", 0)) > 0:
		notes.append("%d mixed array/keyed table(s) " \
			% int(state.mixed_tables) \
			+ "read with numeric keys")
	if int(state.get("sparse_keys", 0)) > 0:
		notes.append("%d sparse numeric-key table(s) " \
			% int(state.sparse_keys) \
			+ "kept as objects")
	if int(state.get("nil_values", 0)) > 0:
		notes.append("%d nil value(s) read as empty" \
			% int(state.nil_values))
	return "; ".join(notes)

static func _script_skip(flow: Dictionary) -> void:
	var s := str(flow.s)
	while int(flow.i) < s.length():
		var ch := s[int(flow.i)]
		if ch in [" ", "\t", "\r", "\n", "\f", "\v"]:
			flow["i"] = int(flow.i) + 1
			continue
		if s.substr(int(flow.i), 2) == "--":
			# Lua comment: -- line, --[[ block ]],
			# --[==[ block ]==].
			var rest := s.substr(int(flow.i) + 2)
			if rest.begins_with("["):
				var eq := 0
				while 1 + eq < rest.length() \
						and rest[1 + eq] == "=":
					eq += 1
				if 1 + eq < rest.length() \
						and rest[1 + eq] == "[":
					var close := "]" + "=".repeat(eq) + "]"
					var end := rest.find(close, eq + 2)
					if end < 0:
						flow["error"] = "Lua block " \
							+ "comment is never closed"
						flow["i"] = s.length()
						return
					flow["i"] = int(flow.i) + 2 \
						+ end + close.length()
					continue
			var nl := s.find("\n", int(flow.i))
			flow["i"] = s.length() if nl < 0 else nl
			continue
		if ch == "#":
			var nl2 := s.find("\n", int(flow.i))
			flow["i"] = s.length() if nl2 < 0 else nl2
			continue
		break

static func _script_word(flow: Dictionary) -> String:
	_script_skip(flow)
	var s := str(flow.s)
	var start := int(flow.i)
	if start >= s.length() \
			or not s[start].is_valid_identifier():
		return ""
	var i := start + 1
	while i < s.length() and (s[i].is_valid_identifier() \
			or (s[i] >= "0" and s[i] <= "9")):
		i += 1
	flow["i"] = i
	return s.substr(start, i - start)

static func _script_to_json(text: String) -> Array:
	var body := text.trim_prefix("\ufeff")
	if body.begins_with("#!"):
		var nl := body.find("\n")
		body = "" if nl < 0 else body.substr(nl + 1)
	var flow := {"s": body, "i": 0, "error": "",
		"label": "Lua", "state": {}, "claimed": false}
	var state: Dictionary = flow.state
	var assigned := {}
	var order: Array = []
	var bare_assignments := 0
	var marked := false
	var final_json := ""
	var final_name := ""
	while true:
		_script_skip(flow)
		if str(flow.error) != "":
			return ["", str(flow.error), str(flow.label)]
		var s := str(flow.s)
		if int(flow.i) >= s.length():
			break
		if s[int(flow.i)] == ";":
			flow["i"] = int(flow.i) + 1
			continue
		var save := int(flow.i)
		var word := _script_word(flow)
		if word in ["extends", "class_name"]:
			# A whole .gd data file pasted in: the
			# header lines carry no rows.
			flow["label"] = "GDScript"
			marked = true
			var eol := s.find("\n", int(flow.i))
			flow["i"] = s.length() if eol < 0 else eol
			continue
		if word == "return":
			flow["claimed"] = true
			_script_skip(flow)
			var peek := int(flow.i)
			var name := _script_word(flow)
			if name != "" and assigned.has(name):
				final_json = str(assigned[name])
				final_name = name
			else:
				flow["i"] = peek
				final_json = _script_value(flow, 0)
				if str(flow.error) != "":
					return ["", str(flow.error),
						str(flow.label)]
			_script_skip(flow)
			if int(flow.i) < s.length() \
					and s[int(flow.i)] == ";":
				flow["i"] = int(flow.i) + 1
				_script_skip(flow)
			if int(flow.i) < s.length():
				return ["", "%s text after the returned " \
					% str(flow.label) \
					+ "table is not read; import one " \
					+ "table per file", str(flow.label)]
			break
		var is_local := word == "local"
		var is_decl := word in ["var", "const"]
		if word == "static":
			var next_word := _script_word(flow)
			if next_word in ["var", "const"]:
				is_decl = true
				word = next_word
			else:
				return []
		if int(flow.i) < s.length() \
				and s[save] == "@":
			is_decl = false
		if s[save] == "@":
			# @export / @onready / @tool before a
			# declaration.
			flow["i"] = save + 1
			var annotation := _script_word(flow)
			if annotation == "":
				return []
			flow["label"] = "GDScript"
			marked = true
			if annotation == "tool":
				continue
			# An annotation may carry (arguments).
			_script_skip(flow)
			if int(flow.i) < s.length() \
					and s[int(flow.i)] == "(":
				var depth := 0
				while int(flow.i) < s.length():
					var ch := s[int(flow.i)]
					flow["i"] = int(flow.i) + 1
					if ch == "(":
						depth += 1
					elif ch == ")":
						depth -= 1
						if depth == 0:
							break
			var decl := _script_word(flow)
			if decl in ["var", "const"]:
				is_decl = true
				word = decl
			else:
				return ["", "GDScript '@%s' line is not " \
					% annotation \
					+ "a table declaration; import " \
					+ "the table literal itself",
					"GDScript"]
		if is_local or is_decl:
			marked = true
			flow["claimed"] = true
			if is_decl:
				flow["label"] = "GDScript"
			var name2 := _script_word(flow)
			if name2 == "" or name2 == "function":
				return ["", "%s '%s' is not a table " \
					% [str(flow.label), word] \
					+ "declaration; import the table " \
					+ "literal itself", str(flow.label)]
			_script_skip(flow)
			if is_decl and int(flow.i) < s.length() \
					and s[int(flow.i)] == ":":
				# Type annotation up to the '='.
				while int(flow.i) < s.length() \
						and s[int(flow.i)] != "=" \
						and s[int(flow.i)] != "\n":
					flow["i"] = int(flow.i) + 1
			_script_skip(flow)
			if s.substr(int(flow.i), 2) == ":=":
				flow["i"] = int(flow.i) + 2
			elif int(flow.i) < s.length() \
					and s[int(flow.i)] == "=" \
					and s.substr(int(flow.i), 2) != "==":
				flow["i"] = int(flow.i) + 1
			else:
				return ["", "%s table '%s' has no literal " \
					% [str(flow.label), name2] \
					+ "value to read", str(flow.label)]
			_script_skip(flow)
			if int(flow.i) >= s.length() \
					or s[int(flow.i)] not in ["{", "["]:
				return ["", "%s table '%s' is not a literal " \
					% [str(flow.label), name2] \
					+ "table; only literal tables import",
					str(flow.label)]
			var value := _script_value(flow, 0)
			if str(flow.error) != "":
				return ["", str(flow.error), str(flow.label)]
			assigned[name2] = value
			order.append(name2)
			continue
		if word != "":
			# NAME = { … } (Lua global assignment).
			_script_skip(flow)
			if int(flow.i) < s.length() \
					and s[int(flow.i)] == "=" \
					and s.substr(int(flow.i), 2) != "==":
				flow["i"] = int(flow.i) + 1
				_script_skip(flow)
				if int(flow.i) >= s.length() \
						or s[int(flow.i)] not in ["{", "["]:
					return []
				var value2 := _script_value(flow, 0)
				if str(flow.error) != "":
					return ["", str(flow.error),
						str(flow.label)]
				assigned[word] = value2
				order.append(word)
				bare_assignments += 1
				continue
			return []
		# A bare literal.
		flow["i"] = save
		if s[save] not in ["{", "["]:
			return []
		final_json = _script_value(flow, 0)
		if str(flow.error) != "":
			# An unclaimed bare shape ({nope, [[rows]])
			# belongs to the JSON/TOML readers and
			# their errors, not to this one.
			if not bool(flow.claimed):
				return []
			return ["", str(flow.error), str(flow.label)]
		_script_skip(flow)
		if int(flow.i) < s.length() \
				and s[int(flow.i)] == ";":
			flow["i"] = int(flow.i) + 1
			_script_skip(flow)
		if int(flow.i) < s.length():
			if not bool(flow.claimed):
				return []
			return ["", "%s text after the table literal " \
				% str(flow.label) \
				+ "is not read; import one table per file",
				str(flow.label)]
		break
	if final_json == "":
		if order.is_empty():
			return []
		if order.size() > 1:
			if not marked and bare_assignments == order.size():
				return []  # TOML/INI inline tables
			return ["", "%s file holds more than one table " \
				% str(flow.label) \
				+ "(%s); import one table per file" \
				% ", ".join(order), str(flow.label)]
		final_name = str(order[0])
		final_json = str(assigned[final_name])
	if final_name != "":
		state["var_name"] = final_name
	return [final_json, _script_notes_text(state),
		str(flow.label)]

static func _script_value(flow: Dictionary,
		depth: int) -> String:
	if depth > 64:
		flow["error"] = "%s table nested deeper than 64 " \
			% str(flow.label) + "levels is not read"
		return ""
	_script_skip(flow)
	var s := str(flow.s)
	if int(flow.i) >= s.length():
		flow["error"] = "%s table ends mid-value" \
			% str(flow.label)
		return ""
	var ch := s[int(flow.i)]
	if ch == "{":
		return _script_table(flow, depth)
	if ch == "[":
		# A Lua long string [[…]] or a GDScript array.
		if s.substr(int(flow.i), 2) == "[[" \
				or _script_long_bracket_at(s, int(flow.i)) >= 0:
			var long_str := _script_string(flow)
			if str(flow.error) != "":
				return ""
			return _foreign_json_quote(long_str)
		flow["label"] = "GDScript"
		return _script_array(flow, depth)
	if ch in ["\"", "'"]:
		var quoted := _script_string(flow)
		if str(flow.error) != "":
			return ""
		return _foreign_json_quote(quoted)
	if ch in ["&", "^"] and int(flow.i) + 1 < s.length() \
			and s[int(flow.i) + 1] in ["\"", "'"]:
		flow["label"] = "GDScript"
		flow["i"] = int(flow.i) + 1
		var prefixed := _script_string(flow)
		if str(flow.error) != "":
			return ""
		return _foreign_json_quote(prefixed)
	if ch.is_valid_int() or ch == "." \
			or (ch in ["-", "+"] and int(flow.i) + 1 < s.length()
				and (s[int(flow.i) + 1].is_valid_int()
					or s[int(flow.i) + 1] == ".")):
		return _script_number(flow)
	var word := _script_word(flow)
	if word == "true":
		return "true"
	if word == "false":
		return "false"
	if word == "nil":
		var state: Dictionary = flow.state
		state["nil_values"] = int(state.get(
			"nil_values", 0)) + 1
		return "null"
	if word == "null":
		flow["label"] = "GDScript"
		return "null"
	if word == "function":
		flow["error"] = "%s function value is not read; " \
			% str(flow.label) \
			+ "only literal table values import"
		return ""
	if word != "":
		_script_skip(flow)
		if int(flow.i) < s.length() \
				and s[int(flow.i)] == "(":
			if str(flow.label) == "GDScript":
				return _script_constructor(
					flow, word, depth)
			flow["error"] = "Lua call '%s(…)' is not " % word \
				+ "read; only literal table values import"
			return ""
		flow["error"] = "%s value '%s' is a variable or " \
			% [str(flow.label), word] \
			+ "constant, not a literal; only literal " \
			+ "table values import"
		return ""
	flow["error"] = "%s value starting '%s' is not read; " \
		% [str(flow.label),
			s.substr(int(flow.i), 16).strip_edges()] \
		+ "only literal table values import"
	return ""

static func _script_long_bracket_at(s: String,
		at: int) -> int:
	# [==[ opener: returns the '=' count, -1 when the
	# bracket at `at` is not a long bracket.
	if at >= s.length() or s[at] != "[":
		return -1
	var eq := 0
	while at + 1 + eq < s.length() and s[at + 1 + eq] == "=":
		eq += 1
	if at + 1 + eq < s.length() and s[at + 1 + eq] == "[":
		return eq
	return -1

static func _script_string(flow: Dictionary) -> String:
	var s := str(flow.s)
	var at := int(flow.i)
	var eq := _script_long_bracket_at(s, at)
	if eq >= 0:
		var start := at + eq + 2
		# Lua skips one newline right after the opener.
		if s.substr(start, 2) == "\r\n":
			start += 2
		elif start < s.length() and s[start] in ["\n", "\r"]:
			start += 1
		var close := "]" + "=".repeat(eq) + "]"
		var end := s.find(close, start)
		if end < 0:
			flow["error"] = "Lua long string is never closed"
			return ""
		flow["i"] = end + close.length()
		return s.substr(start, end - start)
	var quote := s[at]
	if s.substr(at, 3) == quote.repeat(3):
		# GDScript triple-quoted string.
		flow["label"] = "GDScript"
		var start2 := at + 3
		var end2 := s.find(quote.repeat(3), start2)
		if end2 < 0:
			flow["error"] = "GDScript triple-quoted " \
				+ "string is never closed"
			return ""
		flow["i"] = end2 + 3
		return _script_unescape(flow,
			s.substr(start2, end2 - start2))
	var i := at + 1
	var raw := ""
	while i < s.length():
		var ch := s[i]
		if ch == "\\" and i + 1 < s.length():
			raw += s.substr(i, 2)
			i += 2
			continue
		if ch == quote:
			flow["i"] = i + 1
			return _script_unescape(flow, raw)
		if ch == "\n":
			break
		raw += ch
		i += 1
	flow["error"] = "%s string is never closed" \
		% str(flow.label)
	return ""

static func _script_unescape(flow: Dictionary,
		raw: String) -> String:
	if not raw.contains("\\"):
		return raw
	var out := ""
	var i := 0
	while i < raw.length():
		if raw[i] != "\\":
			out += raw[i]
			i += 1
			continue
		if i + 1 >= raw.length():
			flow["error"] = "%s string ends in a lone " \
				% str(flow.label) + "backslash"
			return ""
		var esc := raw[i + 1]
		i += 2
		match esc:
			"n": out += "\n"
			"t": out += "\t"
			"r": out += "\r"
			"b": out += "\b"
			"f": out += "\f"
			"v": out += "\v"
			"a": out += "\u0007"
			"\\": out += "\\"
			"\"": out += "\""
			"'": out += "'"
			"\n": pass  # line continuation
			"z":
				# Lua \z skips following whitespace.
				while i < raw.length() \
						and raw[i] in [" ", "\t",
							"\r", "\n"]:
					i += 1
			"x":
				var hex := raw.substr(i, 2)
				if hex.length() < 2 \
						or not hex.is_valid_hex_number():
					flow["error"] = "%s string escape " \
						% str(flow.label) \
						+ "'\\x%s' is not read" % hex
					return ""
				out += char(hex.hex_to_int())
				i += 2
			"u":
				if i < raw.length() and raw[i] == "{":
					var close := raw.find("}", i)
					if close < 0:
						flow["error"] = "Lua string " \
							+ "escape '\\u{…}' is " \
							+ "never closed"
						return ""
					var hex2 := raw.substr(
						i + 1, close - i - 1)
					if not hex2.is_valid_hex_number() \
							or hex2.hex_to_int() > 0x10FFFF:
						flow["error"] = "Lua string " \
							+ "escape '\\u{%s}' is " \
							% hex2 + "not read"
						return ""
					out += char(hex2.hex_to_int())
					i = close + 1
				else:
					var hex3 := raw.substr(i, 4)
					if hex3.length() < 4 \
							or not hex3.is_valid_hex_number():
						flow["error"] = "%s string " \
							% str(flow.label) \
							+ "escape '\\u%s' is " \
							% hex3 + "not read"
						return ""
					out += char(hex3.hex_to_int())
					i += 4
			_:
				if esc >= "0" and esc <= "9":
					# Lua decimal byte escape \ddd.
					var digits := esc
					while digits.length() < 3 \
							and i < raw.length() \
							and raw[i] >= "0" \
							and raw[i] <= "9":
						digits += raw[i]
						i += 1
					if int(digits) > 255:
						flow["error"] = "Lua string " \
							+ "escape '\\%s' is past " \
							% digits + "a byte"
						return ""
					out += char(int(digits))
				else:
					flow["error"] = "%s string escape " \
						% str(flow.label) \
						+ "'\\%s' is not read" % esc
					return ""
	return out

static func _script_number(flow: Dictionary) -> String:
	var s := str(flow.s)
	var start := int(flow.i)
	var i := start
	if s[i] in ["-", "+"]:
		i += 1
	# Radix integers (Lua hex, GDScript 0x/0b/0o).
	if s.substr(i, 2).to_lower() in ["0x", "0b", "0o"]:
		var j := i + 2
		while j < s.length() and (s[j].is_valid_hex_number() \
				or s[j] == "_"):
			j += 1
		if j < s.length() and s[j] in [".", "p", "P"]:
			flow["error"] = "%s hex float '%s' is not " \
				% [str(flow.label),
					s.substr(start, j - start + 1)] \
				+ "read; write it in decimal"
			return ""
		flow["i"] = j
		var state: Dictionary = flow.state
		return _foreign_scalar_json(
			s.substr(start, j - start), false, state)
	while i < s.length() and (s[i].is_valid_int() \
			or s[i] in [".", "_"]):
		if s[i] == "." and i + 1 < s.length() \
				and s[i + 1] == ".":
			break  # Lua concatenation, not a number
		i += 1
	if i < s.length() and s[i] in ["e", "E"]:
		var j2 := i + 1
		if j2 < s.length() and s[j2] in ["-", "+"]:
			j2 += 1
		if j2 < s.length() and s[j2].is_valid_int():
			i = j2
			while i < s.length() and s[i].is_valid_int():
				i += 1
	flow["i"] = i
	var token := s.substr(start, i - start).replace("_", "")
	var body := token.trim_prefix("-").trim_prefix("+")
	if body.is_valid_int():
		# A big decimal rides raw: the JSON big-int
		# guard names the rounding (merge refuses).
		return token.trim_prefix("+")
	if _foreign_is_float_text(token) \
			or (body.begins_with(".")
				and body.substr(1).is_valid_int()) \
			or (body.ends_with(".")
				and body.left(body.length() - 1)
					.is_valid_int()):
		var fixed := token.trim_prefix("+")
		if fixed.begins_with("."):
			fixed = "0" + fixed
		elif fixed.begins_with("-."):
			fixed = "-0" + fixed.substr(1)
		if fixed.ends_with("."):
			fixed += "0"
		return fixed
	flow["error"] = "%s number '%s' is not read" \
		% [str(flow.label), token]
	return ""

static func _script_constructor(flow: Dictionary,
		word: String, depth: int) -> String:
	# GDScript constructors read like the .cfg ones:
	# Vector2(1, 2) as {"x":1,"y":2}, Packed arrays as
	# arrays, StringName/NodePath as their text.
	var packed := ["PackedStringArray", "PackedInt32Array",
		"PackedInt64Array", "PackedFloat32Array",
		"PackedFloat64Array", "PackedByteArray",
		"PackedVector2Array", "PackedVector3Array",
		"PackedColorArray"]
	var vectors := {"Vector2": ["x", "y"],
		"Vector2i": ["x", "y"],
		"Vector3": ["x", "y", "z"],
		"Vector3i": ["x", "y", "z"],
		"Vector4": ["x", "y", "z", "w"],
		"Vector4i": ["x", "y", "z", "w"],
		"Quaternion": ["x", "y", "z", "w"],
		"Color": ["r", "g", "b", "a"],
		"Rect2": ["x", "y", "w", "h"],
		"Rect2i": ["x", "y", "w", "h"]}
	if word not in packed and not vectors.has(word) \
			and word not in ["NodePath", "StringName"]:
		flow["error"] = "GDScript call '%s(…)' is not " \
			% word \
			+ "read; only literal table values import"
		return ""
	var s := str(flow.s)
	flow["i"] = int(flow.i) + 1  # the '('
	var args: Array = []
	while true:
		_script_skip(flow)
		if int(flow.i) >= s.length():
			flow["error"] = "GDScript %s(…) is unterminated" \
				% word
			return ""
		if s[int(flow.i)] == ")":
			flow["i"] = int(flow.i) + 1
			break
		args.append(_script_value(flow, depth + 1))
		if str(flow.error) != "":
			return ""
		_script_skip(flow)
		if int(flow.i) < s.length() \
				and s[int(flow.i)] == ",":
			flow["i"] = int(flow.i) + 1
			continue
		if int(flow.i) < s.length() \
				and s[int(flow.i)] == ")":
			flow["i"] = int(flow.i) + 1
			break
		flow["error"] = "GDScript %s(…) is missing ',' " \
			% word + "or ')'"
		return ""
	var state: Dictionary = flow.state
	state["constructors"] = int(state.get(
		"constructors", 0)) + 1
	if word in packed:
		if args.size() == 1 \
				and str(args[0]).begins_with("["):
			return str(args[0])
		return "[" + ",".join(args) + "]"
	if word in ["NodePath", "StringName"]:
		return str(args[0]) if not args.is_empty() else "\"\""
	if word == "Color" and args.size() == 1:
		return str(args[0])
	var fields: Array = vectors[word]
	var entries: Array = []
	for fi in mini(fields.size(), args.size()):
		entries.append(_foreign_json_quote(
			str(fields[fi])) + ":" + str(args[fi]))
	return "{" + ",".join(entries) + "}"

static func _script_array(flow: Dictionary,
		depth: int) -> String:
	var s := str(flow.s)
	flow["i"] = int(flow.i) + 1  # the '['
	var items: Array = []
	while true:
		_script_skip(flow)
		if int(flow.i) >= s.length():
			flow["error"] = "GDScript array is never closed"
			return ""
		if s[int(flow.i)] == "]":
			flow["i"] = int(flow.i) + 1
			break
		items.append(_script_value(flow, depth + 1))
		if str(flow.error) != "":
			return ""
		_script_skip(flow)
		if int(flow.i) < s.length() \
				and s[int(flow.i)] in [",", ";"]:
			flow["i"] = int(flow.i) + 1
			continue
		if int(flow.i) < s.length() \
				and s[int(flow.i)] == "]":
			continue
		flow["error"] = "GDScript array is missing ',' " \
			+ "or ']'"
		return ""
	return "[" + ",".join(items) + "]"

static func _script_table(flow: Dictionary,
		depth: int) -> String:
	var s := str(flow.s)
	flow["i"] = int(flow.i) + 1  # the '{'
	var entries: Array = []  # [key_or_null, json]
	var positional := 0
	while true:
		_script_skip(flow)
		if str(flow.error) != "":
			return ""
		if int(flow.i) >= s.length():
			flow["error"] = "%s table is never closed" \
				% str(flow.label)
			return ""
		if s[int(flow.i)] == "}":
			flow["i"] = int(flow.i) + 1
			break
		var key: Variant = null
		var have_key := false
		var save := int(flow.i)
		var ch := s[save]
		if ch == "[" \
				and _script_long_bracket_at(s, save) < 0:
			# ["key"] = value / [1] = value (Lua).
			flow["i"] = save + 1
			_script_skip(flow)
			if int(flow.i) < s.length() \
					and s[int(flow.i)] in ["\"", "'"]:
				key = _script_string(flow)
				if str(flow.error) != "":
					return ""
			elif int(flow.i) < s.length() \
					and (s[int(flow.i)].is_valid_int()
						or s[int(flow.i)] == "-"):
				var num := _script_number(flow)
				if str(flow.error) != "":
					return ""
				key = num
			else:
				flow["error"] = "%s table key starting " \
					% str(flow.label) \
					+ "'%s' is not read; keys are " \
					% s.substr(save, 16).strip_edges() \
					+ "literal strings or numbers"
				return ""
			_script_skip(flow)
			if int(flow.i) >= s.length() \
					or s[int(flow.i)] != "]":
				flow["error"] = "%s table key is missing " \
					% str(flow.label) + "']'"
				return ""
			flow["i"] = int(flow.i) + 1
			_script_skip(flow)
			if int(flow.i) < s.length() \
					and s[int(flow.i)] == "=" \
					and s.substr(int(flow.i), 2) != "==":
				flow["i"] = int(flow.i) + 1
				have_key = true
				flow["claimed"] = true
			else:
				flow["error"] = "%s table entry '[%s]' " \
					% [str(flow.label), str(key)] \
					+ "has no '= value'"
				return ""
		elif ch.is_valid_identifier() \
				or ch in ["\"", "'", "&", "^"]:
			# NAME = / NAME : / "key" : / &"key" :
			# entry, or a positional value.
			var candidate := ""
			if ch in ["\"", "'"]:
				candidate = _script_string(flow)
				if str(flow.error) != "":
					return ""
			elif ch in ["&", "^"] \
					and save + 1 < s.length() \
					and s[save + 1] in ["\"", "'"]:
				flow["label"] = "GDScript"
				flow["i"] = save + 1
				candidate = _script_string(flow)
				if str(flow.error) != "":
					return ""
			else:
				candidate = _script_word(flow)
			_script_skip(flow)
			if int(flow.i) < s.length() \
					and s[int(flow.i)] == "=" \
					and s.substr(int(flow.i), 2) != "==" \
					and candidate not in ["true", "false",
						"nil", "null"]:
				flow["i"] = int(flow.i) + 1
				key = candidate
				have_key = true
				flow["claimed"] = true
			elif int(flow.i) < s.length() \
					and s[int(flow.i)] == ":" \
					and candidate not in ["true", "false",
						"nil", "null"]:
				flow["label"] = "GDScript"
				flow["i"] = int(flow.i) + 1
				key = candidate
				have_key = true
			else:
				flow["i"] = save
		var value := _script_value(flow, depth + 1)
		if str(flow.error) != "":
			return ""
		if have_key:
			entries.append([str(key), value])
		else:
			positional += 1
			entries.append([null, value])
		_script_skip(flow)
		if int(flow.i) < s.length() \
				and s[int(flow.i)] in [",", ";"]:
			flow["i"] = int(flow.i) + 1
			continue
		if int(flow.i) < s.length() \
				and s[int(flow.i)] == "}":
			continue
		flow["error"] = "%s table is missing ',' or '}' " \
			% str(flow.label) \
			+ "after an entry (an operator or expression " \
			+ "is not a literal value)"
		return ""
	var keyed: Array = []
	var plain: Array = []
	for entry in entries:
		if entry[0] == null:
			plain.append(str(entry[1]))
		else:
			keyed.append(entry)
	if keyed.is_empty():
		return "[" + ",".join(plain) + "]"
	var state: Dictionary = flow.state
	if plain.is_empty():
		# All-numeric keys 1..n are an array written
		# the long way; sparse ones stay an object.
		var numeric := {}
		var all_numeric := true
		for entry in keyed:
			var k := str(entry[0])
			if not k.is_valid_int() or int(k) < 1:
				all_numeric = false
				break
			numeric[int(k)] = str(entry[1])
		if all_numeric and numeric.size() == keyed.size():
			var items: Array = []
			var contiguous := true
			for n in range(1, keyed.size() + 1):
				if not numeric.has(n):
					contiguous = false
					break
				items.append(str(numeric[n]))
			if contiguous:
				return "[" + ",".join(items) + "]"
			state["sparse_keys"] = int(state.get(
				"sparse_keys", 0)) + 1
	else:
		state["mixed_tables"] = int(state.get(
			"mixed_tables", 0)) + 1
	var out: Array = []
	var pos := 0
	for entry in entries:
		if entry[0] == null:
			pos += 1
			out.append(_foreign_json_quote(str(pos)) \
				+ ":" + str(entry[1]))
		else:
			out.append(_foreign_json_quote(str(entry[0])) \
				+ ":" + str(entry[1]))
	return "{" + ",".join(out) + "}"
