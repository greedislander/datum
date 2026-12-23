class_name DatumIO
extends RefCounted
## File IO / serialization helpers: import-byte decoding
## (UTF-32/16/8, Windows-1252) and atomic file/resource
## writes. DatumTable's same-name statics delegate here.
## Runtime-safe, no editor dependencies, no DatumTable
## references.

## Decode CSV/JSON file bytes the way Windows tools actually write them.
## FileAccess.get_as_text() assumes UTF-8: an Excel "Unicode text" / Notepad
## UTF-16 export would fail import with a misleading "first column must be
## id", and an Excel ANSI (Windows-1252) export would import as silent
## mojibake (every accented byte becoming U+FFFD) with ok=true — the open
## table replaced by corrupted text and nothing naming the loss. {ok, text,
## encoding, error}: UTF-32/16 (BOM, or the NUL pattern when the BOM is
## missing), UTF-8 (BOM optional, strictly validated), else Windows-1256
## when the high bytes spell Arabic words (an Excel ANSI export from an
## Arabic Windows), else Windows-1252 — named in `encoding` so the caller
## can say what it decoded. A file that is mostly valid UTF-8 with isolated
## invalid or truncated sequences is refused by name instead of being
## mojibake-decoded whole as Windows-1252. Truncated UTF-16/32 (odd byte,
## unpaired surrogate, bad scalar) is refused instead of silently
## dropping/replacing characters. An embedded NUL character is refused by
## name in every encoding: Godot's decoders truncate at it, so the text
## after it would otherwise vanish with ok=true (a stray NUL in a CSV/JSON
## would silently shorten the imported table).
static func decode_import_bytes(bytes: PackedByteArray) -> Dictionary:
	var n := bytes.size()
	if n >= 4 and bytes[0] == 0xFF and bytes[1] == 0xFE \
			and bytes[2] == 0 and bytes[3] == 0:
		return _decode_utf32(bytes.slice(4), false)
	if n >= 4 and bytes[0] == 0 and bytes[1] == 0 \
			and bytes[2] == 0xFE and bytes[3] == 0xFF:
		return _decode_utf32(bytes.slice(4), true)
	if n >= 2 and bytes[0] == 0xFF and bytes[1] == 0xFE:
		return _decode_utf16(bytes.slice(2), false)
	if n >= 2 and bytes[0] == 0xFE and bytes[1] == 0xFF:
		return _decode_utf16(bytes.slice(2), true)
	if n >= 3 and bytes[0] == 0xEF and bytes[1] == 0xBB \
			and bytes[2] == 0xBF:
		bytes = bytes.slice(3)
		n = bytes.size()
		if bytes.has(0):
			return _nul_refusal("UTF-8")
		if _is_valid_utf8(bytes):
			return {"ok": true, "encoding": "UTF-8",
				"text": bytes.get_string_from_utf8(), "error": ""}
		return {"ok": false, "encoding": "UTF-8", "text": "",
			"error": "File has a UTF-8 BOM but is not valid UTF-8 (truncated or corrupt?)"}
	# BOM-less UTF-32: every unit is a valid scalar, so its
	# high byte is zero on one side only (LE byte 3, BE
	# byte 0) and the next byte is at most 0x10. Counting
	# only BMP units (high two bytes zero) missed a file
	# whose first characters are mostly non-BMP (emoji ids
	# right after the header) and refused it misnamed
	# Windows-1252. Checked before UTF-16: UTF-16 units
	# viewed as UTF-32 put a nonzero byte in the high
	# position. A truncated tail still routes here so the
	# refusal names UTF-32. The floor is 12 bytes (3
	# characters): a tiny "id\n" export refused as
	# NUL-bearing UTF-8 before.
	# Tiny header-only files below the sample floors below:
	# two ASCII units are the same endian evidence the
	# UTF-16 rule accepts at 6+ bytes, so a BOM-less
	# UTF-16/32 "id" (no trailing newline) decodes by name
	# instead of refusing as NUL-bearing UTF-8.
	if n == 8 and _is_ascii_unit(bytes[0]) and bytes[1] == 0 \
			and bytes[2] == 0 and bytes[3] == 0 \
			and _is_ascii_unit(bytes[4]) and bytes[5] == 0 \
			and bytes[6] == 0 and bytes[7] == 0:
		return _decode_utf32(bytes, false)
	if n == 8 and bytes[0] == 0 and bytes[1] == 0 \
			and bytes[2] == 0 and _is_ascii_unit(bytes[3]) \
			and bytes[4] == 0 and bytes[5] == 0 \
			and bytes[6] == 0 and _is_ascii_unit(bytes[7]):
		return _decode_utf32(bytes, true)
	if n == 4 and _is_ascii_unit(bytes[0]) and bytes[1] == 0 \
			and _is_ascii_unit(bytes[2]) and bytes[3] == 0:
		return _decode_utf16(bytes, false)
	if n == 4 and bytes[0] == 0 and _is_ascii_unit(bytes[1]) \
			and bytes[2] == 0 and _is_ascii_unit(bytes[3]):
		return _decode_utf16(bytes, true)
	var sample := mini(n, 512)
	if sample >= 12:
		var units := sample / 4
		var le_units := 0
		var be_units := 0
		for u in units:
			var b0 := bytes[4 * u]
			var b1 := bytes[4 * u + 1]
			var b2 := bytes[4 * u + 2]
			var b3 := bytes[4 * u + 3]
			if b3 == 0 and b2 <= 0x10 \
					and (b0 != 0 or b1 != 0 or b2 != 0):
				le_units += 1
			if b0 == 0 and b1 <= 0x10 \
					and (b1 != 0 or b2 != 0 or b3 != 0):
				be_units += 1
		if le_units >= units - units / 8 and be_units < le_units:
			return _decode_utf32(bytes, false)
		if be_units >= units - units / 8 and le_units < be_units:
			return _decode_utf32(bytes, true)
	# BOM-less UTF-16: ASCII text (every CSV/JSON header)
	# puts a NUL in every second byte, on one side only.
	# The old majority rule missed a header followed
	# immediately by BMP text (Chinese ids: the header's
	# few NULs are the only ones in the sample) and refused
	# it misnamed Windows-1252; a NUL-bearing file is
	# refused below anyway, so a clear one-sided NUL
	# pattern is enough to try the decode, whose own
	# validation still refuses garbage by name. The floor
	# is 6 bytes (3 characters), like UTF-32 above.
	# NUL counts alone flip on U+xx00-heavy text (一 is
	# U+4E00: its LE bytes put NULs on the even side, so a
	# header plus 一-heavy ids decoded as UTF-16BE
	# mojibake with ok=true, and BE text flipped to LE).
	# Two ASCII units at the start (id, {", #d) decide the
	# endian outright; failing that, structural units
	# (, \n " : { } [ ] # with a zero high byte) outrank
	# the NUL counts — the wrong endian only produces
	# them from U+xx00 characters whose xx is structural.
	if sample >= 6:
		var even_nul := 0
		var odd_nul := 0
		for i in sample:
			if bytes[i] == 0:
				if i % 2 == 0: even_nul += 1
				else: odd_nul += 1
		if _is_ascii_unit(bytes[0]) and bytes[1] == 0 \
				and _is_ascii_unit(bytes[2]) \
				and bytes[3] == 0:
			return _decode_utf16(bytes, false)
		if bytes[0] == 0 and _is_ascii_unit(bytes[1]) \
				and bytes[2] == 0 \
				and _is_ascii_unit(bytes[3]):
			return _decode_utf16(bytes, true)
		var le_struct := 0
		var be_struct := 0
		for u in sample / 2:
			var b0 := bytes[2 * u]
			var b1 := bytes[2 * u + 1]
			if b1 == 0 and _is_structural_unit(b0):
				le_struct += 1
			if b0 == 0 and _is_structural_unit(b1):
				be_struct += 1
		if even_nul + odd_nul >= 3 and le_struct >= 2 \
				and le_struct > be_struct:
			return _decode_utf16(bytes, false)
		if even_nul + odd_nul >= 3 and be_struct >= 2 \
				and be_struct > le_struct:
			return _decode_utf16(bytes, true)
		if odd_nul >= 3 and even_nul * 4 <= odd_nul:
			return _decode_utf16(bytes, false)
		if even_nul >= 3 and odd_nul * 4 <= even_nul:
			return _decode_utf16(bytes, true)
	var utf8 := _is_valid_utf8(bytes)
	if bytes.has(0):
		return _nul_refusal("UTF-8" if utf8 else "Windows-1252")
	if utf8:
		return {"ok": true, "encoding": "UTF-8",
			"text": bytes.get_string_from_utf8(), "error": ""}
	# Not valid UTF-8. Three different files hide here:
	# (a) mostly-valid UTF-8 with isolated damage (a truncated
	#     tail, a stray invalid byte): refuse by name — the
	#     old whole-file Windows-1252 decode turned every
	#     Arabic letter into mojibake with ok=true;
	# (b) Windows-1256 Arabic (Excel ANSI on Arabic Windows):
	#     decode as Arabic, named in `encoding`;
	# (c) genuine Windows-1252 Western text: decode as before.
	var judged := _judge_invalid_utf8(bytes)
	if bool(judged.corrupt_utf8):
		return {"ok": false, "encoding": "UTF-8", "text": "",
			"error": "File is mostly UTF-8 but holds %s; refusing to import it as mojibake — re-export it as clean UTF-8" % str(judged.why)}
	if bool(judged.arabic_1256):
		return {"ok": true, "encoding": "Windows-1256",
			"text": _decode_windows_1256(bytes), "error": ""}
	# Double-byte CJK (Shift-JIS / GBK / EUC-KR, an Excel
	# ANSI export from a Japanese/Chinese/Korean Windows)
	# decoded byte-by-byte as Windows-1252 mojibake under
	# ok=true — the table replaced by corrupted text with
	# nothing naming it, like Arabic before the 1256 judge.
	# Datum does not decode DBCS, so refuse by name. The
	# judge needs several clean lead/trail pairs and almost
	# no isolated high bytes: Western accents sit isolated
	# between ASCII letters and never pair up this way.
	if _looks_like_dbcs_cjk(bytes):
		return {"ok": false, "encoding": "Shift-JIS/GBK/EUC-KR",
			"text": "",
			"error": "File looks like Shift-JIS / GBK / EUC-KR (double-byte CJK text), which Datum does not decode; refusing to import it as mojibake — re-export it as UTF-8"}
	# Bytes undefined in Windows-1252 (Arabic letters in
	# 1256, judged above) decoded to C1 control characters
	# under ok=true — corrupt or another encoding, never
	# Western text. Refuse by name instead of mojibake.
	for bad in [0x81, 0x8D, 0x8F, 0x90, 0x9D]:
		if bytes.has(bad):
			return {"ok": false, "encoding": "Windows-1252",
				"text": "",
				"error": "File holds byte 0x%02X, which is undefined in Windows-1252 (corrupt, or another encoding?); refusing to import it as control characters — re-export it as UTF-8" % bad}
	return {"ok": true, "encoding": "Windows-1252",
		"text": _decode_windows_1252(bytes), "error": ""}

## True when the high bytes form several double-byte CJK
## pairs (lead 0x81-0xFE, trail 0x40-0xFE except 0x7F —
## the Shift-JIS/GBK/EUC-KR union) with almost no isolated
## high bytes. Delimiters/newlines are below 0x40, so a
## trail byte never eats CSV structure.
static func _looks_like_dbcs_cjk(bytes: PackedByteArray) -> bool:
	var pairs := 0
	var strong := 0
	var isolated := 0
	var i := 0
	while i < bytes.size():
		var b := bytes[i]
		if b < 0x80:
			i += 1
		elif b <= 0xFE and i + 1 < bytes.size() \
				and bytes[i + 1] >= 0x40 \
				and bytes[i + 1] <= 0xFE \
				and bytes[i + 1] != 0x7F:
			pairs += 1
			# A lead or trail below 0xA1 is DBCS-only:
			# Windows-1256 Arabic letters and Western
			# accents all sit at 0xA1+, so an Arabic or
			# French file can never pair up "strong" and
			# be refused as CJK. (The both-high GB2312 /
			# EUC-KR subset stays ambiguous with Arabic
			# and keeps the old decode.)
			if b < 0xA1 or bytes[i + 1] < 0xA1:
				strong += 1
			i += 2
		else:
			isolated += 1
			i += 1
	return pairs >= 3 and strong >= 2 \
		and isolated * 4 <= pairs

## Judge bytes that are not valid UTF-8: {corrupt_utf8, why,
## arabic_1256}. Corrupt UTF-8 = real multibyte sequences
## carry almost all the high bytes and only isolated damage
## breaks validity (a truncated sequence at EOF counts
## double: a cut-off export is exactly that shape).
## Windows-1256 Arabic = high bytes run in word-length runs
## of Arabic-letter bytes; Western Windows-1252 accents sit
## isolated between ASCII letters, so runs separate them
## where single bytes cannot (é is 0xE9 in both encodings).
static func _judge_invalid_utf8(bytes: PackedByteArray) -> Dictionary:
	var n := bytes.size()
	var valid_high := 0
	var invalid_high := 0
	var truncated_tail := false
	var i := 0
	while i < n:
		var b := bytes[i]
		if b < 0x80:
			i += 1
			continue
		var need := 0
		var cp := 0
		var min_cp := 0
		if b >= 0xC2 and b <= 0xDF:
			need = 1; cp = b & 0x1F; min_cp = 0x80
		elif b >= 0xE0 and b <= 0xEF:
			need = 2; cp = b & 0x0F; min_cp = 0x800
		elif b >= 0xF0 and b <= 0xF4:
			need = 3; cp = b & 0x07; min_cp = 0x10000
		if need == 0:
			invalid_high += 1
			i += 1
			continue
		if i + need >= n:
			# Incomplete sequence: damage only when what is
			# present is a plausible prefix (continuations).
			var prefix := true
			for k in range(1, n - i):
				if bytes[i + k] < 0x80 or bytes[i + k] > 0xBF:
					prefix = false
			if prefix:
				truncated_tail = true
			invalid_high += n - i
			break
		var ok_seq := true
		for k in range(1, need + 1):
			var cb := bytes[i + k]
			if cb < 0x80 or cb > 0xBF:
				ok_seq = false
				break
			cp = (cp << 6) | (cb & 0x3F)
		if ok_seq and (cp < min_cp or cp > 0x10FFFF \
				or (cp >= 0xD800 and cp <= 0xDFFF)):
			ok_seq = false
		if ok_seq:
			valid_high += need + 1
			i += need + 1
		else:
			invalid_high += 1
			i += 1
	# At least two real sequences (valid_high >= 4): one
	# accidental sequence in short Windows-1256 Arabic
	# (يد، = ED CF A1, where CF A1 parses as UTF-8) must
	# not condemn the file as corrupt UTF-8.
	var corrupt := valid_high >= 4 and invalid_high > 0 \
		and invalid_high * 4 <= valid_high + 4
	# Arabic runs: consecutive high bytes, at least two of
	# them Arabic-letter bytes in Windows-1256 (0xC1-0xDA,
	# 0xDC-0xDF, 0xE1, 0xE3-0xE6, 0xEC, 0xED and the
	# diacritics 0xF0-0xF3/0xF5/0xF6/0xF8/0xFA; 0xA1/0xBA/
	# 0xBF are ، ؛ ؟). Bytes undefined in Windows-1252 but
	# Arabic letters in 1256 (0x81 پ, 0x8D چ, 0x8F ژ,
	# 0x90 گ, 0x9D ڭ) count wherever they sit.
	var arabic := false
	var run_arabic := 0
	var strong_single := 0
	for j in n + 1:
		var b := bytes[j] if j < n else 0
		if b >= 0x80:
			if b in [0x81, 0x8D, 0x8F, 0x90, 0x9D]:
				strong_single += 1
			if (b >= 0xC1 and b <= 0xDA) \
					or (b >= 0xDC and b <= 0xDF) \
					or b in [0xA1, 0xBA, 0xBF, 0xC0, 0xE1,
						0xE3, 0xE4, 0xE5, 0xE6, 0xEC, 0xED,
						0xF0, 0xF1, 0xF2, 0xF3, 0xF5, 0xF6,
						0xF8, 0xFA]:
				run_arabic += 1
		else:
			if run_arabic >= 2:
				arabic = true
			run_arabic = 0
	if strong_single >= 2:
		arabic = true
	if truncated_tail and invalid_high <= 3 \
			and (valid_high >= 4 \
				or (valid_high >= 2 and not arabic)):
		corrupt = true
	return {"corrupt_utf8": corrupt,
		"why": "a truncated UTF-8 sequence at the end" \
			if truncated_tail else \
			"isolated invalid UTF-8 bytes",
		"arabic_1256": arabic and not corrupt}

## ASCII byte a CSV/JSON file can start with (printable or
## whitespace), for the BOM-less UTF-16 endian decision.
static func _is_ascii_unit(b: int) -> bool:
	return b == 9 or b == 10 or b == 13 \
		or (b >= 32 and b <= 126)

## Structural CSV/JSON byte (comma, newline, quote, colon,
## braces, brackets, schema '#'), same decision.
static func _is_structural_unit(b: int) -> bool:
	return b in [9, 10, 13, 34, 35, 44, 58, 91, 93, 123, 125]

static func _nul_refusal(label: String) -> Dictionary:
	return {"ok": false, "encoding": label, "text": "",
		"error": "%s file contains an embedded NUL character (binary or corrupt?); refusing to import silently truncated text" % label}

static func _decode_utf16(bytes: PackedByteArray,
		big_endian: bool) -> Dictionary:
	var label := "UTF-16BE" if big_endian else "UTF-16LE"
	if bytes.size() % 2 != 0:
		return {"ok": false, "encoding": label, "text": "",
			"error": "%s file has an odd byte count (truncated?)" % label}
	# Validate in one pass over the bytes (building a
	# PackedInt32Array of units first, then walking it again,
	# would iterate twice per character on every Excel
	# "Unicode text" import).
	var count := bytes.size() / 2
	var i := 0
	while i < count:
		var u := (bytes[2 * i] << 8) | bytes[2 * i + 1] \
			if big_endian else bytes[2 * i] | (bytes[2 * i + 1] << 8)
		if u == 0:
			return _nul_refusal(label)
		if u >= 0xD800 and u <= 0xDBFF:
			if i + 1 >= count:
				return {"ok": false, "encoding": label, "text": "",
					"error": "%s file has an unpaired surrogate (truncated or corrupt?)" % label}
			var u2 := (bytes[2 * i + 2] << 8) | bytes[2 * i + 3] \
				if big_endian \
				else bytes[2 * i + 2] | (bytes[2 * i + 3] << 8)
			if u2 < 0xDC00 or u2 > 0xDFFF:
				return {"ok": false, "encoding": label, "text": "",
					"error": "%s file has an unpaired surrogate (truncated or corrupt?)" % label}
			i += 2
		elif u >= 0xDC00 and u <= 0xDFFF:
			return {"ok": false, "encoding": label, "text": "",
				"error": "%s file has an unpaired surrogate (truncated or corrupt?)" % label}
		else:
			i += 1
	var le := bytes
	if big_endian:
		le = PackedByteArray()
		le.resize(bytes.size())
		for j in count:
			le[2 * j] = bytes[2 * j + 1]
			le[2 * j + 1] = bytes[2 * j]
	# get_string_from_utf16 reads little-endian (every platform
	# Godot ships on); BE was byte-swapped above.
	return {"ok": true, "encoding": label,
		"text": le.get_string_from_utf16(), "error": ""}

static func _decode_utf32(bytes: PackedByteArray,
		big_endian: bool) -> Dictionary:
	var label := "UTF-32BE" if big_endian else "UTF-32LE"
	if bytes.size() % 4 != 0:
		return {"ok": false, "encoding": label, "text": "",
			"error": "%s file size is not a multiple of 4 (truncated?)" % label}
	# Little-endian input is already the decoder's layout:
	# validate in place instead of copying every unit into a
	# second buffer (the copy was pure overhead on the common
	# Windows UTF-32 shape). Only BE pays the byte-swap.
	var le := bytes
	if big_endian:
		le = PackedByteArray()
		le.resize(bytes.size())
	for j in range(0, bytes.size(), 4):
		var u: int
		if big_endian:
			u = (bytes[j] << 24) | (bytes[j + 1] << 16) \
				| (bytes[j + 2] << 8) | bytes[j + 3]
		else:
			u = bytes[j] | (bytes[j + 1] << 8) \
				| (bytes[j + 2] << 16) | (bytes[j + 3] << 24)
		if u == 0:
			return _nul_refusal(label)
		if u > 0x10FFFF or (u >= 0xD800 and u <= 0xDFFF):
			return {"ok": false, "encoding": label, "text": "",
				"error": "%s file holds an invalid code point (corrupt?)" % label}
		if big_endian:
			le[j] = u & 0xFF
			le[j + 1] = (u >> 8) & 0xFF
			le[j + 2] = (u >> 16) & 0xFF
			le[j + 3] = (u >> 24) & 0xFF
	return {"ok": true, "encoding": label,
		"text": le.get_string_from_utf32(), "error": ""}

## Strict UTF-8: overlong forms, surrogates, scalars past
## U+10FFFF and truncated sequences are all invalid (Godot's
## decoder would replace them with U+FFFD without a word).
## The ASCII runs between high bytes are skipped natively:
## get_string_from_ascii maps each byte to the same code
## point (Latin-1), so a regex finds the next high byte in
## C++ instead of a GDScript iteration per byte — the manual
## walk cost ~95 ms per MB of plain ASCII sheet/CSV, the
## common import, and ~2x the regex walk even when a high
## byte sits in every line (shared VM, ratios only). Only
## the sequences at high bytes are judged in GDScript, by
## the same strict rules. An embedded NUL truncates the
## ASCII view, so NUL-bearing bytes (and any length
## mismatch) take the manual walk below unchanged.
static var _utf8_high_re: RegEx
static func _is_valid_utf8(bytes: PackedByteArray) -> bool:
	# Dense high bytes invert the trade: one RegEx search
	# call per sequence cost ~3x the manual walk on
	# Chinese-dense text (~0.6-1 s per MB). Sample the
	# first 8 KB of a large input and walk manually when
	# more than an eighth of it is high bytes; the strict
	# rules judged are identical either way.
	if bytes.size() > 16384:
		var sample := 8192
		var high := 0
		for i in sample:
			if bytes[i] >= 0x80:
				high += 1
		if high * 8 > sample:
			return _is_valid_utf8_manual(bytes)
	# No bytes.has(0) pre-scan: the ASCII view truncates at an
	# embedded NUL, so its length alone routes NUL-bearing
	# bytes to the manual walk below.
	if _utf8_high_re == null:
		_utf8_high_re = RegEx.new()
		if _utf8_high_re.compile("[\\x80-\\xFF]") != OK:
			_utf8_high_re = null
	if _utf8_high_re != null:
		var ascii := bytes.get_string_from_ascii()
		if ascii.length() == bytes.size():
			return _is_valid_utf8_high(bytes, ascii)
	return _is_valid_utf8_manual(bytes)

static func _is_valid_utf8_manual(bytes: PackedByteArray) -> bool:
	var i := 0
	var n := bytes.size()
	while i < n:
		var b := bytes[i]
		if b < 0x80:
			i += 1
			continue
		var need := 0
		var cp := 0
		var min_cp := 0
		if b >= 0xC2 and b <= 0xDF:
			need = 1; cp = b & 0x1F; min_cp = 0x80
		elif b >= 0xE0 and b <= 0xEF:
			need = 2; cp = b & 0x0F; min_cp = 0x800
		elif b >= 0xF0 and b <= 0xF4:
			need = 3; cp = b & 0x07; min_cp = 0x10000
		else:
			return false
		if i + need >= n:
			return false
		for k in range(1, need + 1):
			var cb := bytes[i + k]
			if cb < 0x80 or cb > 0xBF:
				return false
			cp = (cp << 6) | (cb & 0x3F)
		if cp < min_cp or cp > 0x10FFFF \
				or (cp >= 0xD800 and cp <= 0xDFFF):
			return false
		i += need + 1
	return true

## _is_valid_utf8 over the high-byte sequences only; `ascii`
## is the Latin-1 view of `bytes` (same length, no NUL), so a
## regex match offset is the byte offset.
static func _is_valid_utf8_high(bytes: PackedByteArray,
		ascii: String) -> bool:
	var n := bytes.size()
	var pos := 0
	while true:
		var m := _utf8_high_re.search(ascii, pos)
		if m == null:
			return true
		var i := m.get_start()
		var b := bytes[i]
		var need := 0
		var cp := 0
		var min_cp := 0
		if b >= 0xC2 and b <= 0xDF:
			need = 1; cp = b & 0x1F; min_cp = 0x80
		elif b >= 0xE0 and b <= 0xEF:
			need = 2; cp = b & 0x0F; min_cp = 0x800
		elif b >= 0xF0 and b <= 0xF4:
			need = 3; cp = b & 0x07; min_cp = 0x10000
		else:
			return false
		if i + need >= n:
			return false
		for k in range(1, need + 1):
			var cb := bytes[i + k]
			if cb < 0x80 or cb > 0xBF:
				return false
			cp = (cp << 6) | (cb & 0x3F)
		if cp < min_cp or cp > 0x10FFFF \
				or (cp >= 0xD800 and cp <= 0xDFFF):
			return false
		pos = i + need + 1
	return true

const _CP1252_HIGH := [0x20AC, 0x0081, 0x201A, 0x0192, 0x201E,
	0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039,
	0x0152, 0x008D, 0x017D, 0x008F, 0x0090, 0x2018, 0x2019,
	0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122,
	0x0161, 0x203A, 0x0153, 0x009D, 0x017E, 0x0178]

## The Latin-1 view of the bytes is already the Windows-1252
## decode except for 0x80-0x9F, so one native conversion plus
## a replace per special code actually present replaces the
## per-byte GDScript walk (which built a part per high byte:
## ~0.65 s on a 1 MB smart-quote-dense file, ~50 ms even with
## one accent per 100 bytes; shared VM, ratios only). An
## embedded NUL truncates the view and takes the walk below.
static var _cp1252_special_re: RegEx
static func _decode_windows_1252(bytes: PackedByteArray) -> String:
	var text := bytes.get_string_from_ascii()
	if text.length() == bytes.size():
		if _cp1252_special_re == null:
			_cp1252_special_re = RegEx.new()
			if _cp1252_special_re.compile("[\\x80-\\x9F]") != OK:
				_cp1252_special_re = null
		if _cp1252_special_re != null:
			if _cp1252_special_re.search(text) == null:
				return text
			for k in 32:
				var code := 0x80 + k
				if _CP1252_HIGH[k] != code \
						and text.contains(char(code)):
					text = text.replace(char(code),
						char(_CP1252_HIGH[k]))
			return text
	var parts: Array = []
	var run_start := 0
	for i in bytes.size():
		var b := bytes[i]
		if b < 0x80:
			continue
		if i > run_start:
			parts.append(bytes.slice(run_start, i) \
				.get_string_from_ascii())
		parts.append(char(_CP1252_HIGH[b - 0x80] \
			if b < 0xA0 else b))
		run_start = i + 1
	if bytes.size() > run_start:
		parts.append(bytes.slice(run_start).get_string_from_ascii())
	return "".join(parts)

## Windows-1256 high bytes (0x80-0xFF) as code points.
const _CP1256_HIGH := [
	0x20AC, 0x067E, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021,
	0x02C6, 0x2030, 0x0679, 0x2039, 0x0152, 0x0686, 0x0698, 0x0688,
	0x06AF, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
	0x06A9, 0x2122, 0x0691, 0x203A, 0x0153, 0x200C, 0x200D, 0x06BA,
	0x00A0, 0x060C, 0x00A2, 0x00A3, 0x00A4, 0x00A5, 0x00A6, 0x00A7,
	0x00A8, 0x00A9, 0x06BE, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x00AF,
	0x00B0, 0x00B1, 0x00B2, 0x00B3, 0x00B4, 0x00B5, 0x00B6, 0x00B7,
	0x00B8, 0x00B9, 0x061B, 0x00BB, 0x00BC, 0x00BD, 0x00BE, 0x061F,
	0x06C1, 0x0621, 0x0622, 0x0623, 0x0624, 0x0625, 0x0626, 0x0627,
	0x0628, 0x0629, 0x062A, 0x062B, 0x062C, 0x062D, 0x062E, 0x062F,
	0x0630, 0x0631, 0x0632, 0x0633, 0x0634, 0x0635, 0x0636, 0x00D7,
	0x0637, 0x0638, 0x0639, 0x063A, 0x0640, 0x0641, 0x0642, 0x0643,
	0x00E0, 0x0644, 0x00E2, 0x0645, 0x0646, 0x0647, 0x0648, 0x00E7,
	0x00E8, 0x00E9, 0x00EA, 0x00EB, 0x0649, 0x064A, 0x00EE, 0x00EF,
	0x064B, 0x064C, 0x064D, 0x064E, 0x00F4, 0x064F, 0x0650, 0x00F7,
	0x0651, 0x00F9, 0x0652, 0x00FB, 0x00FC, 0x200E, 0x200F, 0x06D2,
]

## Decode Windows-1256 (Arabic Windows ANSI): ASCII bytes
## are themselves, high bytes map through _CP1256_HIGH.
## Same run-joining shape as the Windows-1252 walk.
static func _decode_windows_1256(bytes: PackedByteArray) -> String:
	var parts: Array = []
	var run_start := 0
	for i in bytes.size():
		var b := bytes[i]
		if b < 0x80:
			continue
		if i > run_start:
			parts.append(bytes.slice(run_start, i) \
				.get_string_from_ascii())
		parts.append(char(_CP1256_HIGH[b - 0x80]))
		run_start = i + 1
	if bytes.size() > run_start:
		parts.append(bytes.slice(run_start).get_string_from_ascii())
	return "".join(parts)

## Structural check of a .datum payload (var_to_bytes output)
## BEFORE bytes_to_var() sees it: "" when the encoding is a
## single well-formed Variant tree this format can hold, else
## why not. The checksum only proves the bytes are the ones
## the writer hashed — a crafted or corrupt-but-rehashed
## payload reached the engine decoder raw, which answered
## with ERROR spam (truncated string/array, invalid UTF-8,
## an Object encoding's ERR_UNAUTHORIZED, a 5000-deep nest's
## per-level "too deep" cascade) and a misleading "payload is
## not a table object" for every shape. Walking the encoding
## here bounds every declared length/count by the bytes
## actually present (so no count can size an allocation past
## the payload), caps nesting, refuses the types to_binary()
## itself refuses (Object/Callable/Signal/RID — decoded only
## to be refused by name afterwards), and requires the tree
## to consume the payload exactly. Canonical-form checks
## (bool spelling, padding, typed-class spelling) stay with
## the caller's re-encode comparison after a safe decode.
static func _binary_payload_issue(bytes: PackedByteArray) -> String:
	var n := bytes.size()
	if n == 0:
		return "payload is empty"
	var pos := 0
	# Open containers on explicit stacks (children remaining
	# and depth per level, innermost cached in locals): the
	# walk itself cannot recurse as deep as the payload
	# claims to nest, and the common scalar pays no stack
	# array access. Branch order is value frequency in a
	# table payload: strings, containers, numbers first.
	var stack_rem: Array = []
	var stack_depth: Array = []
	var remaining := 1
	var depth := 0
	while true:
		if remaining == 0:
			if stack_rem.is_empty():
				break
			remaining = int(stack_rem.pop_back())
			depth = int(stack_depth.pop_back())
			continue
		remaining -= 1
		if pos + 4 > n:
			return "payload is truncated (a value header runs past the end)"
		var type := bytes[pos]
		if bytes[pos + 1] != 0:
			return "payload holds an unknown Variant type %d" \
				% (type | (bytes[pos + 1] << 8))
		var flags := bytes[pos + 2] | (bytes[pos + 3] << 8)
		pos += 4
		if type == 4 or type == 21:  # String / StringName
			if pos + 4 > n:
				return "payload is truncated (a string runs past the end)"
			var length := bytes.decode_u32(pos)
			pos += 4
			if length > n - pos:
				return "payload is truncated (a string runs past the end)"
			var end := pos + length
			if length > 512:
				var nul := bytes.find(0, pos)
				if nul >= 0 and nul < end:
					return _binary_string_issue(-2)
				if not _is_valid_utf8(bytes.slice(pos, end)):
					return _binary_string_issue(-3)
			else:
				var i := pos
				while i < end:
					var b := bytes[i]
					if b == 0:
						return _binary_string_issue(-2)
					if b < 0x80:
						i += 1
						continue
					var code := _binary_utf8_seq(bytes, i, end)
					if code < 0:
						return _binary_string_issue(-3)
					i += code
			pos = end + ((4 - (length & 3)) & 3)
			if pos > n:
				return "payload is truncated (a string runs past the end)"
		elif type == 27 or type == 28:  # Dictionary / Array
			if flags != 0:
				var typed := _binary_typed_issue(bytes, pos, n,
					type, flags)
				if typed[0] != "":
					return str(typed[0])
				pos = int(typed[1])
			if pos + 4 > n:
				return "payload is truncated (a container count runs past the end)"
			var count := bytes.decode_u32(pos)
			pos += 4
			if count & 0x80000000:
				return "payload holds a shared-reference container, which the binary format cannot store"
			if depth > 128:
				return "payload is nested too deep for the binary format"
			if type == 27:
				if count > (n - pos) / 8:
					return "payload is truncated (a Dictionary claims %d entries, more than fit)" % count
				count *= 2
			elif count > (n - pos) / 4:
				return "payload is truncated (an Array claims %d entries, more than fit)" % count
			if count > 0:
				stack_rem.append(remaining)
				stack_depth.append(depth)
				remaining = count
				depth += 1
		elif type == 2 or type == 3:  # int / float
			if flags & ~1:
				return "payload holds %s with unsupported encoding flags %d" \
					% [type_string(type), flags]
			pos += 8 if flags & 1 else 4
			if pos > n:
				return "payload is truncated (a number runs past the end)"
		elif type == 1:  # bool
			if pos + 4 > n:
				return "payload is truncated (a bool runs past the end)"
			pos += 4
		elif type == 0:  # nil
			pass
		elif type >= 5 and type <= 20:
			# Vector/Rect/Transform/Plane/Quaternion/AABB/
			# Basis/Projection/Color: fixed float/int runs.
			if flags != 0:
				return "payload holds %s with unsupported encoding flags %d" \
					% [type_string(type), flags]
			pos += [8, 8, 16, 16, 12, 12, 24, 16, 16, 16,
				16, 24, 36, 48, 64, 16][type - 5]
			if pos > n:
				return "payload is truncated (%s runs past the end)" \
					% type_string(type)
		elif type == 22:  # NodePath
			if flags != 0:
				return "payload holds a NodePath with unsupported encoding flags %d" % flags
			if pos + 12 > n:
				return "payload is truncated (a NodePath runs past the end)"
			var names := (bytes.decode_u32(pos) & 0x7FFFFFFF) \
				+ bytes.decode_u32(pos + 4)
			pos += 12
			if names > (n - pos) / 4:
				return "payload is truncated (a NodePath names more parts than fit)"
			for i in names:
				var end := _binary_raw_string_end(bytes, pos, n)
				if end < 0:
					return _binary_string_issue(end)
				pos = end
		elif type >= 23 and type <= 26:
			# RID / Object / Callable / Signal
			return "payload holds %s %s, which the binary format cannot store" \
				% ["an" if type == 24 else "a", type_string(type)]
		elif type >= 29 and type <= 38:
			# Packed*Array: count, then fixed-stride data
			# (PackedStringArray holds raw strings instead).
			if flags != 0:
				return "payload holds %s with unsupported encoding flags %d" \
					% [type_string(type), flags]
			if pos + 4 > n:
				return "payload is truncated (%s count runs past the end)" \
					% type_string(type)
			var count := bytes.decode_u32(pos)
			pos += 4
			if type == 34:  # PackedStringArray
				if count > (n - pos) / 4:
					return "payload is truncated (a PackedStringArray claims %d entries, more than fit)" % count
				for i in count:
					var end := _binary_raw_string_end(
						bytes, pos, n, true)
					if end < 0:
						return _binary_string_issue(end)
					pos = end
			else:
				var stride: int = [1, 4, 8, 4, 8, 0, 8, 12,
					16, 16][type - 29]
				if count > (n - pos) / stride:
					return "payload is truncated (%s claims %d entries, more than fit)" \
						% [type_string(type), count]
				pos += count * stride
				if type == 29:  # PackedByteArray pads to 4
					pos += (4 - (count & 3)) & 3
				if pos > n:
					return "payload is truncated (%s runs past the end)" \
						% type_string(type)
		else:
			return "payload holds an unknown Variant type %d" % type
	if pos != n:
		return "payload holds trailing bytes after the table object"
	return ""

## Typed-container header after an Array/Dictionary tag:
## [issue, new_pos]. Flag 1/4 = builtin element/key/value
## type follows as a u32, flag 2/8 = object class name as a
## raw string; both spellings for one side, or any other
## flag, is an encoding var_to_bytes never emits.
static func _binary_typed_issue(bytes: PackedByteArray,
		pos: int, n: int, type: int, flags: int) -> Array:
	var sides := [[1, 2]] if type == 28 else [[1, 2], [4, 8]]
	var known := 0
	for side in sides:
		known |= int(side[0]) | int(side[1])
	if flags & ~known:
		return ["payload holds %s with unsupported encoding flags %d" \
			% [type_string(type), flags], pos]
	for side in sides:
		if flags & int(side[0]) and flags & int(side[1]):
			return ["payload holds %s with conflicting typed-encoding flags %d" \
				% [type_string(type), flags], pos]
		if flags & int(side[0]):
			if pos + 4 > n:
				return ["payload is truncated (typed %s header runs past the end)" \
					% type_string(type), pos]
			var elem := bytes.decode_u32(pos)
			pos += 4
			if elem > 38:
				return ["payload holds typed %s of unknown Variant type %d" \
					% [type_string(type), elem], pos]
		elif flags & int(side[1]):
			var end := _binary_raw_string_end(bytes, pos, n)
			if end < 0:
				return [_binary_string_issue(end), pos]
			pos = end
	return ["", pos]

## End offset (past padding) of the raw string at pos —
## u32 byte length, UTF-8 bytes, zero padding to 4 — or
## -1 truncated / -2 embedded NUL / -3 invalid UTF-8. The
## engine decoder replaces a NUL or invalid sequence with
## U+FFFD amid Unicode error spam, so both are judged here;
## a long string takes the native-scan validator instead of
## the per-byte walk.
static func _binary_raw_string_end(bytes: PackedByteArray,
		pos: int, n: int, terminated := false) -> int:
	if pos + 4 > n:
		return -1
	var length := bytes.decode_u32(pos)
	pos += 4
	if length > n - pos:
		return -1
	var end := pos + length
	# PackedStringArray entries are C strings: the length
	# counts a terminating NUL the other raw strings lack.
	var text_end := end
	if terminated:
		if length == 0 or bytes[end - 1] != 0:
			return -3
		text_end = end - 1
	if length > 512:
		var nul := bytes.find(0, pos)
		if nul >= 0 and nul < text_end:
			return -2
		if not _is_valid_utf8(bytes.slice(pos, text_end)):
			return -3
	else:
		var i := pos
		while i < text_end:
			var b := bytes[i]
			if b == 0:
				return -2
			if b < 0x80:
				i += 1
				continue
			var code := _binary_utf8_seq(bytes, i, text_end)
			if code < 0:
				return -3
			i += code
	end += (4 - (length & 3)) & 3
	return end if end <= n else -1

## Byte length of the UTF-8 sequence starting at i (a high
## byte), strictly judged (overlong, surrogate and past-
## U+10FFFF forms refused), or -1. Shared by the payload
## string walks above.
static func _binary_utf8_seq(bytes: PackedByteArray,
		i: int, end: int) -> int:
	var b := bytes[i]
	var need := 0
	var cp := 0
	var min_cp := 0
	if b >= 0xC2 and b <= 0xDF:
		need = 1; cp = b & 0x1F; min_cp = 0x80
	elif b >= 0xE0 and b <= 0xEF:
		need = 2; cp = b & 0x0F; min_cp = 0x800
	elif b >= 0xF0 and b <= 0xF4:
		need = 3; cp = b & 0x07; min_cp = 0x10000
	else:
		return -1
	if i + need >= end:
		return -1
	for k in range(1, need + 1):
		var cb := bytes[i + k]
		if cb < 0x80 or cb > 0xBF:
			return -1
		cp = (cp << 6) | (cb & 0x3F)
	if cp < min_cp or cp > 0x10FFFF \
			or (cp >= 0xD800 and cp <= 0xDFFF):
		return -1
	return need + 1

static func _binary_string_issue(code: int) -> String:
	match code:
		-2:
			return "payload holds a string with an embedded NUL character, which the binary format cannot store"
		-3:
			return "payload holds a string that is not valid UTF-8"
		_:
			return "payload is truncated (a string runs past the end)"

## Atomic file replacement for saves/exports: write a sibling
## temp file, then rename it over the destination, so a crash
## or power loss mid-write leaves the previous file whole
## instead of a truncated only copy. A read-only destination
## is refused up front (rename would otherwise silently
## replace it and drop the read-only flag — version-control
## checkouts rely on that refusal), and a symlinked
## destination is written through in place (rename would
## replace the link itself, not its target). The temp file
## takes the destination's permissions before it holds any
## content: the rename otherwise reset a 0600 table to the
## umask default (world/group-readable) and dropped a 0755
## file's execute bits on every save. If the rename itself
## fails (locked file), fall back to the in-place write so
## the save still lands or fails with its real error.
## Temp sibling name for `path` with the given suffix. A
## legal destination name near the 255-byte component
## limit (a 246-byte .datum, a multibyte .tres) left no
## room for "." + name + suffix: the temp open failed
## with ENAMETOOLONG, a new file could not be saved at
## all, and an existing one silently fell back to the
## non-atomic in-place write. Past a safe length the
## stem is dropped — the suffix still identifies the
## temp, and a kept extension (ResourceSaver needs it
## to pick the format) still rides along when it fits.
static func _atomic_temp_name(path: String,
		keep_extension: bool, suffix: String) -> String:
	var tmp := "." + path.get_file() + ".datum-tmp-" + suffix
	if keep_extension:
		tmp += "." + path.get_extension()
	if tmp.to_utf8_buffer().size() > 200:
		tmp = ".datum-tmp-" + suffix
		var ext := path.get_extension()
		if keep_extension and ext != "" \
				and ext.to_utf8_buffer().size() <= 32:
			tmp += "." + ext
	return tmp

static func _atomic_temp_path(path: String,
		keep_extension: bool) -> String:
	var dir := path.get_base_dir()
	var tmp := _atomic_temp_name(path, keep_extension,
		str(OS.get_process_id()))
	return dir + "/" + tmp if dir != "" else tmp

## The temp file actually written: the predictable name above
## plus an unpredictable suffix, and a candidate that already
## exists (a planted symlink, a stale temp) is never opened —
## opening it would write through the link to its target, and
## the rename would then replace the destination with the
## link itself. "" when every candidate collided.
## Where the temp file lives. Inside a project (res://)
## it must NOT sit beside the destination: a temp carrying
## .tres/.res is a resource to the editor, which scans it
## mid-save (empty probe file = Parse Error in Output on
## every save), lists it in the FileSystem dock, and a
## leftover reads as a second table with a temp name.
## .godot/ is the editor's own cache — never scanned,
## never listed — and is on the same volume, so the
## rename stays atomic. Outside res:// (user://, absolute)
## the sibling temp is invisible to the editor already.
static func _atomic_temp_dir(path: String) -> String:
	if path.begins_with("res://"):
		var cache := "res://.godot/datum-tmp"
		if DirAccess.make_dir_recursive_absolute(cache) == OK \
				or DirAccess.dir_exists_absolute(cache):
			return cache
	return path.get_base_dir()

static func _atomic_temp_unused(path: String,
		keep_extension: bool) -> String:
	var dir := _atomic_temp_dir(path)
	for attempt in 8:
		var tmp := _atomic_temp_name(path, keep_extension,
			str(OS.get_process_id()) + "-" \
			+ str(Time.get_ticks_usec()) + "-" + str(randi()))
		var candidate := dir + "/" + tmp if dir != "" else tmp
		if FileAccess.file_exists(candidate):
			continue
		var probe_dir := DirAccess.open(
			dir if dir != "" else ".")
		if probe_dir != null and probe_dir.is_link(tmp):
			continue
		return candidate
	return ""

## True when path exists but is not a regular file, a
## directory or a link: a FIFO, a Unix socket, a device.
## FileAccess.file_exists() answers false for those (it
## judges regular files), so every door read a pipe at the
## destination as "no file yet" and the atomic rename
## silently replaced the pipe/socket node with a regular
## file under success — and a symlink to one (or to
## /dev/null) reached the in-place writer / ResourceSaver
## for a generic error and engine ERROR spam, where a link
## to a directory or a read-only file is refused by name.
## A listed name that is none of regular/dir/link is the
## portable tell (Godot exposes no file-type bits); a
## dangling link is a link, judged by its target, and a
## missing name is simply missing. The listed entry is
## matched by identity key, so a case/unicode spelling of
## the pipe is the same pipe on the filesystems that fold
## it, while a regular twin under another spelling (the
## sibling-collision refusal's case) is not special.
static func _is_special_file(path: String) -> bool:
	if path.is_empty() or FileAccess.file_exists(path) \
			or DirAccess.dir_exists_absolute(path):
		return false
	var base_dir := path.get_base_dir()
	var name := path.get_file()
	if name.is_empty():
		return false
	var dir := DirAccess.open(base_dir if base_dir != "" else ".")
	if dir == null:
		return false
	dir.include_hidden = true
	if dir.is_link(name):
		return false
	var want := DatumText._identity_key(name)
	for entry in dir.get_files():
		if DatumText._identity_key(entry) != want:
			continue
		var listed := base_dir + "/" + entry \
			if base_dir != "" else entry
		return not FileAccess.file_exists(listed) \
			and not DirAccess.dir_exists_absolute(listed) \
			and not dir.is_link(entry)
	return false

## 0 = replace atomically, 1 = write in place (symlink),
## else the Error to return without touching the file.
static func _atomic_dest_state(path: String) -> int:
	# The link check comes before file_exists: a dangling
	# symlink (target not created yet) reads as "no file",
	# so the rename silently replaced the link itself with a
	# regular file and the target path never got the save.
	var base_dir := path.get_base_dir()
	var dir := DirAccess.open(base_dir if base_dir != "" else ".")
	if dir and dir.is_link(path.get_file()):
		# Judge the link's target before writing through
		# it: a link to a read-only file, a directory, a
		# missing folder or itself (loop) reached
		# ResourceSaver, which spammed an engine ERROR
		# ("Cannot save file") beside the named refusal,
		# while a plain read-only/missing destination is
		# refused cleanly below. Resolve the chain (a
		# dangling link to a creatable file still writes
		# through, as before) and apply the same checks
		# to where the bytes would actually land.
		var target_path := path
		var seen := {}
		var resolved := false
		for hop in 16:
			var bd := target_path.get_base_dir()
			var d := DirAccess.open(bd if bd != "" else ".")
			if d == null \
					or not d.is_link(target_path.get_file()):
				resolved = true
				break
			if seen.has(target_path):
				return ERR_FILE_CANT_OPEN
			seen[target_path] = true
			var target := d.read_link(target_path.get_file())
			if target == "":
				return ERR_FILE_CANT_OPEN
			target_path = target \
				if target.is_absolute_path() \
					or target.contains("://") \
				else (bd + "/" + target if bd != "" else target)
			target_path = target_path.simplify_path()
		if not resolved:
			return ERR_FILE_CANT_OPEN
		if DirAccess.dir_exists_absolute(target_path):
			return ERR_FILE_CANT_OPEN
		# A link to a pipe/socket/device (/dev/null counts):
		# file_exists reads it as a dangling link to a
		# creatable file, so the in-place write reached
		# FileAccess/ResourceSaver and failed generically
		# with engine ERROR spam. Refuse like a link to a
		# directory; _write_path_issue names it.
		if _is_special_file(target_path):
			return ERR_FILE_CANT_OPEN
		if FileAccess.file_exists(target_path):
			var tperms := FileAccess.get_unix_permissions(
				target_path)
			if tperms != 0 and tperms & 146 == 0:
				return ERR_FILE_NO_PERMISSION
			var tprobe := FileAccess.open(
				target_path, FileAccess.READ_WRITE)
			if tprobe == null:
				return FileAccess.get_open_error()
			tprobe.close()
			return 1
		var parent := target_path.get_base_dir()
		if parent != "" \
				and not DirAccess.dir_exists_absolute(parent):
			return ERR_FILE_NOT_FOUND
		return 1
	if DirAccess.dir_exists_absolute(path):
		return ERR_FILE_CANT_OPEN
	# A pipe/socket/device at the destination is not "no
	# file yet": the temp-then-rename replaced the node
	# itself with a regular file under success.
	if _is_special_file(path):
		return ERR_FILE_CANT_OPEN
	if not FileAccess.file_exists(path):
		return 0
	var perms := FileAccess.get_unix_permissions(path)
	if perms != 0 and perms & 146 == 0:  # 146 = 0o222, any write bit
		return ERR_FILE_NO_PERMISSION
	var probe := FileAccess.open(path, FileAccess.READ_WRITE)
	if probe == null:
		return FileAccess.get_open_error()
	probe.close()
	# A hard-linked sibling is the same file under another
	# name: rename would break the link (see
	# _has_hardlinked_sibling), so write in place.
	if _has_hardlinked_sibling(path):
		return 1
	return 0

## True when another name in the same folder is the same
## file (a hard link): the temp-then-rename would replace
## this name with a fresh inode and silently break the
## link, leaving the other name holding the old rows under
## success. Such a destination is written in place, like a
## symlink. Only same-size siblings pay the equivalence
## test. A hard link from another folder cannot be seen
## from the folder alone (the engine exposes no link
## count), so a pair any door already discovered through
## DatumText._same_file is remembered and honoured here too;
## a never-seen cross-folder link can still be broken by
## a rename, which no Godot API can detect.
static func _has_hardlinked_sibling(path: String) -> bool:
	if DatumText._known_same_file_alias(path):
		return true
	var base_dir := path.get_base_dir()
	var dir := DirAccess.open(base_dir if base_dir != "" else ".")
	if dir == null:
		return false
	dir.include_hidden = true
	var size := FileAccess.get_size(path)
	for name in dir.get_files():
		if name == path.get_file():
			continue
		var sibling := base_dir + "/" + name \
			if base_dir != "" else name
		# get_size on a pipe/socket sibling (or a link to
		# one) spams an engine ERROR on every save beside
		# it; only a regular file can be a hard link.
		if FileAccess.file_exists(sibling) \
				and FileAccess.get_size(sibling) == size \
				and DatumText._same_file(sibling, path):
			return true
	return false

## Carry the destination's extended attributes onto the temp file before the
## rename: permissions already ride across, but user.* tags/metadata a user
## set on the table (Finder tags on macOS, user.* on Linux) would be dropped
## on every save. System namespaces stay behind — security labels and
## quarantine describe the old bytes, not the new file — so on Linux only
## user.* copies, and com.apple.quarantine never does.
static func _copy_extended_attributes(src: String,
		dst: String) -> void:
	if not FileAccess.file_exists(src):
		return
	for attr in FileAccess.get_extended_attributes_list(src):
		var name := str(attr)
		if name == "com.apple.quarantine":
			continue
		if OS.get_name() == "Linux" \
				and not name.begins_with("user."):
			continue
		var value := FileAccess.get_extended_attribute(src, name)
		if value != null:
			FileAccess.set_extended_attribute(dst, name, value)

## Permissions the temp file must carry so the rename does
## not change the destination's mode; 0 when there is no
## destination yet or the platform reports none (Windows).
static func _atomic_dest_permissions(path: String) -> int:
	return FileAccess.get_unix_permissions(path) \
		if FileAccess.file_exists(path) else 0

static func _write_text_atomic(path: String, text: String) -> Error:
	return _write_bytes_atomic(path, text.to_utf8_buffer())

## store_buffer's result was ignored everywhere below: a
## short write (disk full, quota, size limit) renamed the
## truncated temp over the good destination and returned
## OK — the save "succeeded" and the only copy was partial.
## False when the bytes did not all land.
static func _store_all(f: FileAccess,
		bytes: PackedByteArray) -> bool:
	return f.store_buffer(bytes) and f.get_error() == OK

## _write_text_atomic for binary payloads (.datum): same
## temp-then-rename, symlink and read-only rules.
static func _write_bytes_atomic(path: String,
		bytes: PackedByteArray) -> Error:
	if DatumText._scheme_issue(path, true) != "":
		return ERR_INVALID_PARAMETER
	if _path_component_too_long(path):
		return ERR_INVALID_PARAMETER
	var state := _atomic_dest_state(path)
	if state > 1:
		return state as Error
	if state == 1:
		var direct := FileAccess.open(path, FileAccess.WRITE)
		if direct == null:
			return FileAccess.get_open_error()
		var direct_ok := _store_all(direct, bytes)
		direct.close()
		return OK if direct_ok else ERR_FILE_CANT_WRITE
	var perms := _atomic_dest_permissions(path)
	var tmp := _atomic_temp_unused(path, false)
	var f := FileAccess.open(tmp, FileAccess.WRITE) \
		if tmp != "" else null
	if f != null and perms != 0:
		FileAccess.set_unix_permissions(tmp, perms)
	if f != null:
		_copy_extended_attributes(path, tmp)
	if f == null:
		# Temp cannot be created (read-only directory holding a
		# writable file): the old in-place write is the only
		# route, and only when a destination already exists.
		# tmp == "" means every candidate collided and no open
		# was attempted, so get_open_error() would report a
		# stale earlier result — possibly OK with no file
		# written.
		if not FileAccess.file_exists(path):
			return ERR_FILE_CANT_OPEN if tmp == "" \
				else FileAccess.get_open_error()
		var direct2 := FileAccess.open(path, FileAccess.WRITE)
		if direct2 == null:
			return FileAccess.get_open_error()
		var direct2_ok := _store_all(direct2, bytes)
		direct2.close()
		return OK if direct2_ok else ERR_FILE_CANT_WRITE
	if not _store_all(f, bytes):
		# The temp is partial; the destination is still whole.
		# Never rename it over, and never fall back in place
		# (the same full disk would truncate the good file).
		f.close()
		DirAccess.remove_absolute(tmp)
		return ERR_FILE_CANT_WRITE
	f.close()
	if DirAccess.rename_absolute(tmp, path) == OK:
		return OK
	# Rename can fail on Windows while Excel/antivirus holds
	# the destination. Keep the complete temp until the
	# in-place fallback has succeeded: deleting it first and
	# then truncating the destination could lose both copies.
	var fallback := FileAccess.open(path, FileAccess.WRITE)
	if fallback == null:
		var open_err := FileAccess.get_open_error()
		DirAccess.remove_absolute(tmp)
		return open_err
	var fallback_ok := _store_all(fallback, bytes)
	fallback.close()
	DirAccess.remove_absolute(tmp)
	return OK if fallback_ok else ERR_FILE_CANT_WRITE

## True when a path component past the scheme is longer
## than the 255-byte component limit (ext4/NTFS/APFS):
## such a destination cannot exist, and attempting it
## only drew engine ERROR spam (an over-long Arabic
## .tres name reached the in-place fallback saver).
## Refuse before touching the filesystem instead.
static func _path_component_too_long(path: String) -> bool:
	var rest := path
	var scheme_at := rest.find("://")
	if scheme_at >= 0:
		rest = rest.substr(scheme_at + 3)
	for seg in rest.split("/"):
		if seg.to_utf8_buffer().size() > 255:
			return true
	return false

## A component Windows cannot create or names differently: reserved device
## stems (CON.tres / aux.datum / COM1.xlsx, any extension, any case), the
## characters < >: " | ? * and controls, and a trailing dot/space
## ("dir./x.tres" and "dir /x.tres" are "dir" there, forking the identity
## from the spelling every other door uses). Every write door landed these
## happily on Linux/macOS under success, then the same project failed with a
## generic engine error (or wrote the alias) on a user's Windows machine —
## the refusal names the component on every platform, like the 255-byte
## component limit beside it. "" when usable.
static func _windows_name_issue(path: String) -> String:
	var rest := path.replace("\\", "/")
	var scheme_at := rest.find("://")
	if scheme_at >= 0:
		rest = rest.substr(scheme_at + 3)
	elif rest.length() > 1 and rest[1] == ":":
		rest = rest.substr(2)  # the drive colon is not a name
	for seg_v in rest.split("/"):
		var seg := str(seg_v)
		if seg in ["", ".", ".."]:
			continue
		var bad := seg.ends_with(".") or seg.ends_with(" ")
		if not bad:
			for i in seg.length():
				var ch := seg[i]
				if ch in '<>:"|?*' or seg.unicode_at(i) < 32 \
						or seg.unicode_at(i) == 127:
					bad = true
					break
		if not bad:
			var stem := seg.split(".")[0].to_upper()
			bad = stem in ["CON", "PRN", "AUX", "NUL",
				"COM1", "COM2", "COM3", "COM4", "COM5", "COM6",
				"COM7", "COM8", "COM9", "LPT1", "LPT2", "LPT3",
				"LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9",
				"COM\u00b9", "COM\u00b2", "COM\u00b3",
				"LPT\u00b9", "LPT\u00b2", "LPT\u00b3"]
		if bad:
			return "file name %s is not usable on Windows; nothing written" % seg
	return ""

## A new component that differs from an existing sibling only by case or
## unicode composition ("items.tres" beside "Items.tres", café-NFD beside
## café-NFC) is a second file on Linux and the SAME file on Windows /
## default macOS: landing it under success meant the project then overwrote
## one table with the other (or failed to check out) on a user's machine,
## and the runtime cache forked the two spellings here. Refuse creating the
## twin by name, like the Windows-name and translation-locale refusals;
## writing the exact existing spelling stays allowed, so a pair that already
## exists can still be saved while it is renamed apart. Every component is
## judged (a fresh "Data/" folder beside "data/" collides the same way);
## below a component that does not exist yet nothing can collide.
static func _sibling_collision_issue(path: String) -> String:
	var rest := path.replace("\\", "/")
	var prefix := ""
	var scheme_at := rest.find("://")
	if scheme_at >= 0:
		prefix = rest.left(scheme_at + 3)
		rest = rest.substr(scheme_at + 3)
	elif rest.begins_with("/"):
		prefix = "/"
		rest = rest.substr(1)
	elif rest.length() > 1 and rest[1] == ":":
		prefix = rest.left(2) + "/"
		rest = rest.substr(2).trim_prefix("/")
	for seg_v in rest.split("/"):
		var seg := str(seg_v)
		if seg in ["", ".", ".."]:
			continue
		var parent := prefix if prefix != "" else "."
		var d := DirAccess.open(parent)
		if d == null:
			return ""
		d.include_hidden = true
		var exact := false
		var twin := ""
		d.list_dir_begin()
		var entry := d.get_next()
		while entry != "":
			if entry == seg:
				exact = true
			elif twin == "" and DatumText._identity_key(entry) \
					== DatumText._identity_key(seg):
				twin = entry
			entry = d.get_next()
		d.list_dir_end()
		if not exact and twin != "":
			return "file name %s would collide with existing %s on a case-insensitive or unicode-normalizing filesystem; nothing written" \
				% [seg, twin]
		prefix = prefix + seg if prefix == "" \
			or prefix.ends_with("/") else prefix + "/" + seg
		if not DirAccess.dir_exists_absolute(prefix):
			return ""
	return ""

## Why a write to path cannot land, judged before any
## mkdir/write attempt: "" when it can. A component past
## 255 bytes and a parent component that is a file both
## reached make_dir_recursive / the atomic writer before,
## drawing engine ERROR spam beside a generic "error
## 12/20/31" (save_translations nested under a file,
## save_binary into an over-long folder), where
## save_table_file already refused a long name by name.
## include_self judges path itself as a directory (the
## translations output dir); a file destination may itself
## be an existing file to overwrite.
static func _write_path_issue(path: String,
		include_self: bool = false) -> String:
	var scheme_issue := DatumText._scheme_issue(path, true)
	if scheme_issue != "":
		return scheme_issue
	if _path_component_too_long(path):
		return "file name too long: " + path
	var windows_issue := _windows_name_issue(path)
	if windows_issue != "":
		return windows_issue
	var collision_issue := _sibling_collision_issue(path)
	if collision_issue != "":
		return collision_issue
	if not include_self and DirAccess.dir_exists_absolute(path):
		# Destination itself is a folder ("items.tres" made
		# by hand): the atomic writer reached FileAccess and
		# every door reported a generic "error 12", where
		# save_translations already named its locale-file
		# directory. Name it before any write attempt.
		return "a directory sits at %s; nothing written" % path
	if _is_special_file(path) \
			or (not FileAccess.file_exists(path) \
				and not DirAccess.dir_exists_absolute(path) \
				and _is_special_file(
					DatumText._canonical_file_path(path))):
		# A pipe/socket/device at the destination (or, with
		# include_self, where the output folder should be),
		# directly or through a symlink to one (/dev/null
		# counts): file_exists reads it as missing, so the
		# rename replaced the node under success, or the
		# in-place write failed generically with engine
		# ERROR spam. Name it.
		return "a special file (pipe/socket/device) sits at %s; nothing written" % path
	var dir := path if include_self else path.get_base_dir()
	while dir != "" and dir != "res://" and dir != "user://" \
			and dir != "/":
		if not DirAccess.dir_exists_absolute(dir) \
				and not FileAccess.file_exists(dir) \
				and (_is_special_file(dir) or _is_special_file(
					DatumText._canonical_file_path(dir))):
			return "a special file (pipe/socket/device) sits at %s; nothing written" % dir
		if FileAccess.file_exists(dir) \
				and not DirAccess.dir_exists_absolute(dir):
			return "a file sits at %s; nothing written" % dir
		var parent := dir.get_base_dir()
		if parent == dir:
			break
		dir = parent
	return ""

static func _save_resource_atomic(res: Resource,
		path: String) -> Error:
	if DatumText._scheme_issue(path, true) != "":
		return ERR_INVALID_PARAMETER
	if _path_component_too_long(path):
		return ERR_INVALID_PARAMETER
	if not path.get_extension().to_lower() in ["tres", "res", "translation"]:
		return ResourceSaver.save(res, path)
	var state := _atomic_dest_state(path)
	if state > 1:
		return state as Error
	if state == 1:
		return ResourceSaver.save(res, path)
	var perms := _atomic_dest_permissions(path)
	var tmp := _atomic_temp_unused(path, true)
	# Probe temp creation first: if the directory refuses it
	# (read-only dir, writable file) fall back in place; if the
	# saver itself then fails, do not — in-place would truncate
	# the good file and fail the same way.
	var probe_tmp := FileAccess.open(tmp, FileAccess.WRITE) \
		if tmp != "" else null
	if probe_tmp == null:
		if FileAccess.file_exists(path):
			return ResourceSaver.save(res, path)
		# tmp == "": no open attempted; see _write_bytes_atomic.
		return ERR_FILE_CANT_OPEN if tmp == "" \
			else FileAccess.get_open_error()
	probe_tmp.close()
	if perms != 0:
		FileAccess.set_unix_permissions(tmp, perms)
	var err := ResourceSaver.save(res, tmp)
	if err != OK:
		DirAccess.remove_absolute(tmp)
		return err
	_copy_extended_attributes(path, tmp)
	if DirAccess.rename_absolute(tmp, path) == OK:
		return OK
	var save_err := ResourceSaver.save(res, path)
	DirAccess.remove_absolute(tmp)
	return save_err

## _save_resource_atomic for a Translation (.translation
## keeps its extension on the temp file, like .tres/.res).
static func _save_translation_atomic(tr: Translation,
		path: String) -> Error:
	return _save_resource_atomic(tr, path)
