class_name DatumCsv
extends RefCounted
## CSV text primitives: one-line CSV encoding, the
## schema-line peel, and the exact CSV parser (split-based
## fast path with char-parser fallback). DatumTable's same-name
## statics delegate here. Runtime-safe, no editor
## dependencies, no DatumTable references.

## Same value as DatumTable.CSV_SCHEMA_PREFIX (kept there
## as public API); the module-structure suite asserts they match.
const CSV_SCHEMA_PREFIX := "#datum-schema:v1:"

static func _csv_line(cells: Array) -> String:
	var out := []
	for cell in cells:
		var s := str(cell)
		# Whitespace-edge cells quote too: unquoted, Excel and
		# other readers trim them, and a row id " sword "
		# re-imported trimmed with an issue instead of exact.
		# Edge characters only: s != s.strip_edges() copied
		# the whole cell to ask about its two ends (a huge
		# text cell paid a full extra copy per export).
		if s.contains(",") or s.contains('"') or s.contains("\n") \
				or s.contains("\r") or s.contains("\t") \
				or (not s.is_empty()
					and (s[0].strip_edges() == ""
						or s[s.length() - 1].strip_edges() == "")):
			s = '"' + s.replace('"','""') + '"'
		out.append(s)
	return ",".join(out)

## Excel's delimiter directive: a first line "sep=;" (or
## "sep=\t", "sep=|", quoted "\"sep=,\"") declares the
## delimiter for the rest of the file. European Excel and
## several exporters write it; unpeeled, the whole import
## refused with "first column must be 'id'; got 'sep='".
## [] when probe's first line is not directive-shaped, else
## [delimiter, next_at, issue]: issue names a directive with
## no usable delimiter ("sep=", "sep=;;", "sep=\"") instead
## of letting it fall through to the header error. A longer
## first line ("sep=abc", "sep=;name;hp") is data, not a
## directive, and stays for the header check to judge.
static func _sep_directive(probe: String) -> Array:
	var nl := probe.find("\n")
	var cr := probe.find("\r")
	var line_end := probe.length()
	var next_at := probe.length()
	if cr >= 0 and (nl < 0 or cr < nl):
		line_end = cr
		next_at = cr + 1
		if next_at < probe.length() \
				and probe[next_at] == "\n":
			next_at += 1
	elif nl >= 0:
		line_end = nl
		next_at = nl + 1
	# Trailing spaces only: a tab delimiter sits at the very
	# end of "sep=\t" and strip_edges would eat it.
	var line := probe.left(line_end)
	while line.ends_with(" "):
		line = line.left(line.length() - 1)
	if line.length() >= 2 and line.begins_with('"') \
			and line.ends_with('"'):
		line = line.substr(1, line.length() - 2) \
			.replace('""', '"')
	if not line.to_lower().begins_with("sep="):
		return []
	var rest := line.substr(4)
	if rest == "\\t":
		return ["\t", next_at, ""]
	if rest.length() == 1 and rest != '"':
		return [rest, next_at, ""]
	if rest.length() <= 2:
		return ["", next_at, "CSV sep= directive names no " \
			+ "usable delimiter ('%s'); expected one " \
			% line + "character, like sep=; or sep=,"]
	return []

## Split off the optional schema line (see to_csv):
## [schema_text, body, has_schema, version_issue, delimiter,
## sep_issue, extra_lines]. delimiter/sep_issue carry an
## Excel sep= directive peeled before (or instead of) the
## schema line; extra_lines counts the sep/blank lines peeled
## ahead of the schema so issue line numbers stay file lines.
## has_schema
## separates a present-but-empty schema line (named on import)
## from no schema line at all. A schema line from a newer
## format version ("#datum-schema:v2:…") peels too, with
## version_issue naming it and no schema text: unpeeled, its
## JSON quotes reached the CSV reader and the whole import
## refused with a cryptic closing-quote error, where a corrupt
## v1 schema line imports from the header with the loss named.
## True when an id header line sits ahead in probe, past
## blank / sep= / schema / #-comment lines: leading comment
## lines (pandas/R/tool exports write "# exported by …"
## above the header) only peel when a real header follows,
## so a file whose first header cell is literally "#…" (an
## index column) still reaches the header check untouched.
## Bounded scan; a comment block past the bound simply
## keeps the old refusal.
static func _id_header_ahead(probe: String) -> bool:
	var at := 0
	var titles := 0
	for _n in 1000:
		if at >= probe.length():
			return false
		var nl := probe.find("\n", at)
		var cr := probe.find("\r", at)
		var line_end := probe.length()
		var next_at := probe.length()
		if cr >= 0 and (nl < 0 or cr < nl):
			line_end = cr
			next_at = cr + 1
			if next_at < probe.length() \
					and probe[next_at] == "\n":
				next_at += 1
		elif nl >= 0:
			line_end = nl
			next_at = nl + 1
		var line := probe.substr(at, line_end - at) \
			.strip_edges()
		at = next_at
		if line == "" or line.begins_with("#") \
				or line.to_lower().begins_with("sep="):
			continue
		var first := line
		for delim in [",", ";", "\t", "|"]:
			var cut := first.find(delim)
			if cut >= 0:
				first = first.left(cut)
		first = first.strip_edges().trim_prefix("\"") \
			.trim_suffix("\"").strip_edges()
		var lower := first.to_lower()
		if lower in ["id", "_id", "name", "row name", "row_name",
				"---", ""]:
			return true
		var colon := lower.find(":")
		if colon > 0 and lower.left(colon).strip_edges() \
				in ["id", "_id", "name", "row name", "row_name"] \
				and lower.substr(colon + 1).strip_edges() \
				in ["string", "stringname"]:
			return true
		# A report title line (no delimiter at all) above
		# the header: keep scanning, bounded, so comments
		# above a title still peel (the title itself is
		# judged by _csv_title_preamble next round).
		if titles < 10 and not line.contains(",") \
				and not line.contains(";") \
				and not line.contains("\t") \
				and not line.contains("|"):
			titles += 1
			continue
		return false
	return false

## Report preamble above the header: title / generated-on
## lines a reporting tool writes before the real table
## ("Weapons Report", "Generated 2026-01-01", then
## "id,hp"). Refusing the whole import over the title
## lost every row. [] unless an id header with a
## delimiter follows within a bounded scan and every
## title line is a single cell under that delimiter (no
## delimiter in it, or one fully-quoted cell) — a data
## row before the header ("a,5") carries the delimiter
## and keeps the old refusal. #-comment and blank lines
## between title and header ride along, counted.
## [chars, title_count, total_lines, first_title,
## comment_count] when it peels.
static func _csv_title_preamble(probe: String,
		forced_delim: String) -> Array:
	var at := 0
	var titles: Array = []
	var total := 0
	var comments := 0
	for _n in 25:
		if at >= probe.length():
			return []
		var nl := probe.find("\n", at)
		var cr := probe.find("\r", at)
		var line_end := probe.length()
		var next_at := probe.length()
		if cr >= 0 and (nl < 0 or cr < nl):
			line_end = cr
			next_at = cr + 1
			if next_at < probe.length() \
					and probe[next_at] == "\n":
				next_at += 1
		elif nl >= 0:
			line_end = nl
			next_at = nl + 1
		var line := probe.substr(at, line_end - at) \
			.strip_edges()
		var line_at := at
		at = next_at
		total += 1
		if line == "":
			continue
		if line.begins_with("#datum-schema:"):
			return []
		if line.begins_with("#"):
			comments += 1
			continue
		if line.to_lower().begins_with("sep="):
			return []
		# Header? First delimiter decides the first cell.
		var delim := forced_delim
		var cut := -1
		if delim != "":
			cut = line.find(delim)
		else:
			for d in [",", ";", "\t", "|"]:
				var hit := line.find(d)
				if hit >= 0 and (cut < 0 or hit < cut):
					cut = hit
					delim = d
		if cut >= 0:
			var first := line.left(cut).strip_edges() \
				.trim_prefix("\"").trim_suffix("\"") \
				.strip_edges()
			var lower := first.to_lower()
			var is_header: bool = lower in ["id", "_id",
				"row name", "row_name", "---", ""] \
				or first == "Name"
			if not is_header:
				var colon := lower.find(":")
				is_header = colon > 0 \
					and lower.left(colon).strip_edges() \
						in ["id", "_id", "row name", "row_name"] \
					and lower.substr(colon + 1) \
						.strip_edges() \
						in ["string", "stringname"]
			if is_header:
				if titles.is_empty() or titles.size() > 10:
					return []
				for t in titles:
					var title := str(t)
					var quoted: bool = title.length() >= 2 \
						and title.begins_with("\"") \
						and title.ends_with("\"")
					if not quoted and title.contains(delim):
						return []
				return [line_at, titles.size(), total - 1,
					str(titles[0]), comments]
		titles.append(line)
		if titles.size() > 10:
			return []
	return []

## A Markdown (GFM) table pasted/imported as CSV text:
## "| id | hp |" + "|---|---|" + data rows. Pipe-delimiter
## detection read the outer pipes as empty first/last
## columns (the real id column then "conflicted" and
## every row was dropped), and the no-outer-pipe shape
## imported the separator as a fake data row id='---'.
## [] unless line 2 is a separator row (--- / :---: cells,
## same count as the header); then [csv_text,
## trailing_lines]: cells trimmed of Markdown padding,
## \| unescaped, re-quoted as plain CSV, a blank line
## where the separator sat so issue row numbers stay
## file lines. The table block ends at the first blank
## or pipe-less line; non-blank lines after it (prose
## around a README table) are counted for the caller to
## name, never parsed as rows.
static func _markdown_table(text: String) -> Array:
	var lines := text.replace("\r\n", "\n") \
		.replace("\r", "\n").split("\n")
	if lines.size() < 2:
		return []
	# A reStructuredText grid table (+---+ borders, an
	# +===+ border under the header) read as pipe CSV:
	# the borders imported as fake rows and every real
	# cell shifted. Convert it like the Markdown shape.
	var rst := _rst_grid_table(lines)
	if not rst.is_empty():
		return rst
	if not str(lines[0]).contains("|"):
		return []
	var header := _markdown_cells(str(lines[0]))
	# An Org-mode table separates with |----+----| (one
	# cell of dashes and pluses to the pipe split) and
	# repeats that hline between row groups; pipe
	# detection dropped every row over an empty id.
	var org := _org_hline(str(lines[1]))
	var separator := _markdown_cells(str(lines[1]))
	if header.is_empty():
		return []
	if not org:
		if separator.size() != header.size():
			return []
		for cell in separator:
			var s := str(cell).strip_edges()
			if s.begins_with(":"):
				s = s.substr(1)
			if s.ends_with(":"):
				s = s.left(s.length() - 1)
			if s.is_empty() or s.replace("-", "") != "":
				return []
	var out: Array = [_csv_line(header), ""]
	var at := 2
	var hlines := 0
	while at < lines.size():
		var line := str(lines[at])
		if line.strip_edges() == "" \
				or not line.contains("|"):
			break
		if org and _org_hline(line):
			hlines += 1
			out.append("")
			at += 1
			continue
		out.append(_csv_line(_markdown_cells(line)))
		at += 1
	var trailing := 0
	for i in range(at, lines.size()):
		if str(lines[i]).strip_edges() != "":
			trailing += 1
	return ["\n".join(out) + "\n", trailing,
		"Org-mode" if org else "Markdown", hlines]

## An Org-mode hline: |----+----| — pipes at the ends,
## only dashes and pluses between, at least one plus
## (a Markdown |---|---| separator carries no plus).
static func _org_hline(line: String) -> bool:
	var s := line.strip_edges()
	if s.length() < 3 or not s.begins_with("|") \
			or not s.contains("+") \
			or not s.contains("-"):
		return false
	for ch in s:
		if ch not in ["|", "-", "+"]:
			return false
	return true

## A reStructuredText grid table as [csv_text,
## trailing_lines, "reStructuredText grid", 0], [] when
## the first line is not a +---+ border or no +===+
## header border follows the first row group. A row
## group spanning several | lines is one row whose
## cells join with a space; blank lines stay in the
## output so issue row numbers stay file lines.
static func _rst_grid_table(lines: Array) -> Array:
	var first := str(lines[0]).strip_edges()
	if first.length() < 3 or not first.begins_with("+") \
			or not first.ends_with("+"):
		return []
	for ch in first:
		if ch not in ["+", "-", "="]:
			return []
	var groups: Array = []  # [cells, file_line]
	var header_at := -1
	var at := 1
	var current: Array = []
	var current_line := 0
	while at < lines.size():
		var line := str(lines[at]).strip_edges()
		var is_border := line.length() >= 3 \
			and line.begins_with("+") \
			and line.ends_with("+")
		if is_border:
			for ch in line:
				if ch not in ["+", "-", "="]:
					is_border = false
					break
		if is_border:
			if not current.is_empty():
				groups.append([current, current_line])
				current = []
			if line.contains("=") and header_at < 0:
				header_at = groups.size() - 1
			at += 1
			continue
		if not line.begins_with("|"):
			break
		var cells := _markdown_cells(line)
		if current.is_empty():
			current = cells
			current_line = at
		else:
			for ci in mini(current.size(), cells.size()):
				var extra := str(cells[ci]).strip_edges()
				if extra != "":
					current[ci] = (str(current[ci]) \
						+ " " + extra).strip_edges()
		at += 1
	if not current.is_empty():
		groups.append([current, current_line])
	if header_at != 0 or groups.size() < 2:
		return []
	var out: Array = []
	for gi in groups.size():
		while out.size() < int(groups[gi][1]):
			out.append("")
		out.append(_csv_line(groups[gi][0]))
	var trailing := 0
	for i in range(at, lines.size()):
		if str(lines[i]).strip_edges() != "":
			trailing += 1
	return ["\n".join(out) + "\n", trailing,
		"reStructuredText grid", 0]

## One Markdown row's cells: split on unescaped pipes,
## \| reads as a literal pipe, the empty cells outside
## the outer pipes drop, padding spaces trim.
static func _markdown_cells(line: String) -> Array:
	var cells: Array = []
	var cell := ""
	var i := 0
	while i < line.length():
		var ch := line[i]
		if ch == "\\" and i + 1 < line.length() \
				and line[i + 1] == "|":
			cell += "|"
			i += 2
			continue
		if ch == "|":
			cells.append(cell)
			cell = ""
			i += 1
			continue
		cell += ch
		i += 1
	cells.append(cell)
	var stripped := line.strip_edges()
	if stripped.begins_with("|") and not cells.is_empty():
		cells.pop_front()
	if stripped.ends_with("|") \
			and not stripped.ends_with("\\|") \
			and not cells.is_empty():
		cells.pop_back()
	for ci in cells.size():
		cells[ci] = str(cells[ci]).strip_edges()
	return cells

## An HTML table (Excel/Sheets "save as web page", a
## wiki table copied as source) imported as CSV text
## refused whole: the header reached the id check as
## '<table><tr><th>id'. [] unless a <table> is present;
## then [csv_text, issue]: first table only (later ones
## counted), tags stripped, <br> a line break, entities
## decoded, a colspan/rowspan cell keeps its top-left
## value with empties beside/below it like a merged
## XLSX range, each loss counted in the issue.
static func _html_table(text: String) -> Array:
	var lower := text.to_lower()
	var table_at := lower.find("<table")
	if table_at < 0:
		return []
	# The first table's span, nested tables counted.
	var depth := 0
	var at := table_at
	var table_end := text.length()
	var nested := 0
	while at < text.length():
		var open_at := lower.find("<table", at)
		var close_at := lower.find("</table", at)
		if close_at < 0:
			break
		if open_at >= 0 and open_at < close_at:
			depth += 1
			if depth > 1:
				nested += 1
			at = open_at + 6
			continue
		depth -= 1
		at = close_at + 7
		if depth <= 0:
			table_end = close_at
			break
	var extra_tables := 0
	var scan := table_end
	while true:
		var more := lower.find("<table", scan)
		if more < 0:
			break
		extra_tables += 1
		scan = more + 6
	var inner := text.substr(table_at,
		table_end - table_at)
	inner = _html_strip_blocks(inner, "script")
	inner = _html_strip_blocks(inner, "style")
	var rows: Array = []
	var merged := 0
	var pending := {}  # column -> rowspan rows left
	var row_cells: Array = []
	var in_row := false
	var cell_text := ""
	var in_cell := false
	var cell_span := [1, 1]
	var caption := ""
	var in_caption := false
	var i := 0
	while i < inner.length():
		var lt := inner.find("<", i)
		if lt < 0:
			if in_cell:
				cell_text += inner.substr(i)
			elif in_caption:
				caption += inner.substr(i)
			break
		if lt > i:
			if in_cell:
				cell_text += inner.substr(i, lt - i)
			elif in_caption:
				caption += inner.substr(i, lt - i)
		var gt := inner.find(">", lt)
		if gt < 0:
			break
		var tag := inner.substr(lt + 1, gt - lt - 1) \
			.strip_edges()
		i = gt + 1
		var closing := tag.begins_with("/")
		var name := tag.trim_prefix("/") \
			.get_slice(" ", 0).get_slice("\t", 0) \
			.trim_suffix("/").to_lower()
		if name == "caption":
			in_caption = not closing
			continue
		if name == "tr" and not closing:
			if in_cell:
				_html_close_cell(row_cells, cell_text,
					cell_span, pending)
				in_cell = false
			if in_row and not row_cells.is_empty():
				rows.append(_html_finish_row(
					row_cells, pending))
			row_cells = []
			in_row = true
			continue
		if name == "tr" and closing:
			if in_cell:
				_html_close_cell(row_cells, cell_text,
					cell_span, pending)
				in_cell = false
			if in_row and not row_cells.is_empty():
				rows.append(_html_finish_row(
					row_cells, pending))
			row_cells = []
			in_row = false
			continue
		if name in ["td", "th"] and not closing:
			if in_cell:
				_html_close_cell(row_cells, cell_text,
					cell_span, pending)
			if not in_row:
				in_row = true
				row_cells = []
			in_cell = true
			cell_text = ""
			cell_span = [_html_attr_int(tag, "colspan"),
				_html_attr_int(tag, "rowspan")]
			if cell_span[0] > 1 or cell_span[1] > 1:
				merged += 1
			continue
		if name in ["td", "th"] and closing:
			if in_cell:
				_html_close_cell(row_cells, cell_text,
					cell_span, pending)
				in_cell = false
			continue
		if in_cell and name == "br":
			cell_text += "\n"
		elif in_cell and name in ["p", "div", "li"] \
				and closing:
			cell_text += "\n"
	if in_cell:
		_html_close_cell(row_cells, cell_text,
			cell_span, pending)
	if in_row and not row_cells.is_empty():
		rows.append(_html_finish_row(row_cells, pending))
	var notes: Array = []
	if caption.strip_edges() != "":
		notes.append("caption '%s' ignored" \
			% _html_cell_text(caption).left(60))
	if merged > 0:
		notes.append("%d merged (colspan/rowspan) %s " \
			% [merged, "cell" if merged == 1 else "cells"] \
			+ "read as their top-left value only")
	if nested > 0:
		notes.append("%d nested table(s) flattened to text" \
			% nested)
	if extra_tables > 0:
		notes.append("%d further table(s) ignored" \
			% extra_tables)
	var issue := "HTML table read as CSV"
	if not notes.is_empty():
		issue += " (" + "; ".join(notes) + ")"
	if rows.is_empty():
		return ["id\n", issue + "; the table held no rows"]
	var out: Array = []
	for row in rows:
		out.append(_csv_line(row))
	return ["\n".join(out) + "\n", issue]

static func _html_strip_blocks(html: String,
		name: String) -> String:
	var out := html
	while true:
		var lower := out.to_lower()
		var open_at := lower.find("<" + name)
		if open_at < 0:
			return out
		var close_at := lower.find("</" + name, open_at)
		if close_at < 0:
			return out.left(open_at)
		var gt := out.find(">", close_at)
		out = out.left(open_at) \
			+ (out.substr(gt + 1) if gt >= 0 else "")
	return out

static func _html_attr_int(tag: String,
		attr: String) -> int:
	var lower := tag.to_lower()
	var at := lower.find(attr)
	if at < 0:
		return 1
	var rest := tag.substr(at + attr.length()) \
		.strip_edges()
	if not rest.begins_with("="):
		return 1
	rest = rest.substr(1).strip_edges() \
		.trim_prefix('"').trim_prefix("'")
	var digits := ""
	for i in rest.length():
		if rest[i] >= "0" and rest[i] <= "9":
			digits += rest[i]
		else:
			break
	return clampi(digits.to_int(), 1, 1024) \
		if digits != "" else 1

## Append one finished cell, honouring rowspan columns
## still occupied from above (they read empty, like a
## merged XLSX range's covered cells).
static func _html_close_cell(row_cells: Array,
		cell_text: String, cell_span: Array,
		pending: Dictionary) -> void:
	while int(pending.get(row_cells.size(), 0)) > 0:
		row_cells.append("")
	var col := row_cells.size()
	row_cells.append(_html_cell_text(cell_text))
	for c in range(1, int(cell_span[0])):
		row_cells.append("")
	if int(cell_span[1]) > 1:
		for c in int(cell_span[0]):
			# _html_finish_row ticks every pending span
			# once per row, this row included.
			pending[col + c] = int(cell_span[1])

static func _html_finish_row(row_cells: Array,
		pending: Dictionary) -> Array:
	var width := row_cells.size()
	for col in pending.keys():
		if int(pending[col]) > 0:
			width = maxi(width, int(col) + 1)
	while row_cells.size() < width:
		row_cells.append("")
	for col in pending.keys():
		if int(pending[col]) > 0:
			pending[col] = int(pending[col]) - 1
	return row_cells

static func _html_cell_text(raw: String) -> String:
	var s := raw.xml_unescape()
	var named := {"nbsp": " ", "copy": "©", "reg": "®",
		"trade": "™", "hellip": "…", "mdash": "—",
		"ndash": "–", "lsquo": "‘", "rsquo": "’",
		"ldquo": "“", "rdquo": "”", "laquo": "«",
		"raquo": "»", "deg": "°", "plusmn": "±",
		"times": "×", "divide": "÷", "euro": "€",
		"pound": "£", "yen": "¥", "cent": "¢",
		"eacute": "é", "egrave": "è", "agrave": "à",
		"ccedil": "ç", "uuml": "ü", "ouml": "ö",
		"auml": "ä", "szlig": "ß", "ntilde": "ñ",
		"check": "✓", "cross": "✗"}
	for key in named.keys():
		s = s.replace("&" + str(key) + ";",
			str(named[key]))
	# Collapse layout whitespace; <br>/<p> breaks stay.
	var lines: Array = []
	for line in s.split("\n"):
		var words := str(line).replace("\t", " ") \
			.split(" ", false)
		lines.append(" ".join(words))
	while not lines.is_empty() \
			and str(lines[0]) == "":
		lines.pop_front()
	while not lines.is_empty() \
			and str(lines[lines.size() - 1]) == "":
		lines.pop_back()
	return "\n".join(lines)

## Legacy spreadsheet interchange files Excel/LibreOffice
## still save: SYLK (.slk, "ID;PWXL" then C;X..;Y..;K..
## cell records), DIF (.dif, TABLE/VECTORS/TUPLES/DATA
## header triples then BOT cell pairs) and SpreadsheetML
## 2003 XML (.xml, <Workbook><Worksheet><Table><Row><Cell>
## <Data>). Handed to the CSV door a SYLK file imported
## as garbage rows (id='C', id='E', the real cells lost
## in extra-cell issues), a DIF file refused on its
## 'TABLE' first line, and SpreadsheetML fell into the
## HTML-table reader (its <Table> matches "<table") and
## refused as a table with no rows. Convert all three to
## plain CSV here, like the HTML/Markdown shapes, with
## every loss counted in the issue; a shaped-but-broken
## file refuses by name instead of importing garbage.
## [] when not shaped like one, else [csv_text, issue]
## or ["", error].

static func _legacy_sheet_shaped(text: String) -> bool:
	var body := text.trim_prefix("\ufeff").strip_edges()
	if body.begins_with("<"):
		return body.contains(
			"urn:schemas-microsoft-com:office:spreadsheet") \
			or (body.contains("<Workbook") \
				and body.contains("<Worksheet") \
				and body.contains("<Table"))
	var lines := body.replace("\r\n", "\n") \
		.replace("\r", "\n").split("\n")
	if lines.is_empty():
		return false
	var first := str(lines[0]).strip_edges()
	if first == "TABLE":
		if lines.size() < 3:
			return false
		var pair := str(lines[1]).strip_edges().split(",")
		if pair.size() != 2 \
				or not str(pair[0]).strip_edges() \
					.is_valid_int() \
				or not str(pair[1]).strip_edges() \
					.is_valid_int():
			return false
		for line in lines:
			if str(line).strip_edges() in \
					["VECTORS", "TUPLES", "DATA"]:
				return true
		return false
	if first.begins_with("ID;P"):
		# A semicolon CSV whose id header is "ID" must not
		# convert: SYLK's ID record names its program
		# (ID;PWXL, ID;PCALCO;…), its second record is a
		# one/two-letter record (P;/F;/B;/C;…) and real C;
		# cell records carrying X/Y/K fields follow.
		if lines.size() < 2:
			return false
		var second := str(lines[1]).strip_edges()
		var semi := second.find(";")
		if semi < 1 or semi > 2:
			return false
		for line in lines:
			var s := str(line).strip_edges()
			if s.begins_with("C;") and (";X" in s \
					or ";Y" in s or ";K" in s):
				return true
	return false

static func _legacy_sheet_table(text: String) -> Array:
	if not _legacy_sheet_shaped(text):
		return []
	var body := text.trim_prefix("\ufeff").strip_edges()
	if body.begins_with("<"):
		return _spreadsheetml_table(body)
	var first := body.get_slice("\n", 0).strip_edges()
	if first == "TABLE":
		return _dif_table(body)
	return _sylk_table(body)

## Sparse grid {"y,x": text} (1-based) as CSV: leading
## fully-empty rows/columns drop (counted), trailing
## empties trim, holes stay empty cells. A grid past the
## cell cap refuses by name rather than allocating it.
static func _legacy_grid_csv(cells: Dictionary,
		label: String, notes: Array) -> Array:
	var min_x := 0
	var min_y := 0
	var max_x := 0
	var max_y := 0
	for key in cells.keys():
		if str(cells[key]) == "":
			continue
		var yx := str(key).split(",")
		var y := int(yx[0])
		var x := int(yx[1])
		if min_x == 0 or x < min_x:
			min_x = x
		if min_y == 0 or y < min_y:
			min_y = y
		max_x = maxi(max_x, x)
		max_y = maxi(max_y, y)
	if max_x == 0:
		return ["", "%s held no cell values; nothing " \
			% label + "to import"]
	if max_x > 100000 or max_y > 100000 \
			or (max_x - min_x + 1) * (max_y - min_y + 1) \
				> 4000000:
		return ["", "%s grid reaches column %d, row %d, " \
			% [label, max_x, max_y] \
			+ "past the import cell limit; refusing " \
			+ "rather than allocating it"]
	if min_y > 1:
		notes.append("%d leading empty %s dropped" \
			% [min_y - 1, "row" if min_y == 2 else "rows"])
	if min_x > 1:
		notes.append("%d leading empty %s dropped" \
			% [min_x - 1,
				"column" if min_x == 2 else "columns"])
	var out: Array = []
	var blank_rows := 0
	for y in range(min_y, max_y + 1):
		var row: Array = []
		var any := false
		for x in range(min_x, max_x + 1):
			var cell := str(cells.get(
				"%d,%d" % [y, x], ""))
			if cell != "":
				any = true
			row.append(cell)
		# A fully blank row inside the grid (an ss:Index
		# jump, a sparse SYLK gap) is spacing, not a row
		# with an empty id.
		if not any and y > min_y:
			blank_rows += 1
			continue
		out.append(_csv_line(row))
	if blank_rows > 0:
		notes.append("%d blank %s skipped" \
			% [blank_rows,
				"row" if blank_rows == 1 else "rows"])
	var issue := "%s read as CSV" % label
	if not notes.is_empty():
		issue += " (" + "; ".join(notes) + ")"
	return ["\n".join(out) + "\n", issue]

## One SYLK record's fields, split on ';' outside quotes
## (a quoted K value may carry ';' itself).
static func _sylk_fields(line: String) -> Array:
	var fields: Array = []
	var field := ""
	var in_quote := false
	var i := 0
	while i < line.length():
		var ch := line[i]
		if ch == "\"":
			in_quote = not in_quote
			field += ch
			i += 1
			continue
		if ch == ";" and not in_quote:
			fields.append(field)
			field = ""
			i += 1
			continue
		field += ch
		i += 1
	fields.append(field)
	return fields

## A SYLK K value as cell text: quoted strings unescape
## ("" a quote, ;; a semicolon), bare TRUE/FALSE read as
## booleans, an error value (#DIV/0! …) imports empty
## like an XLSX error cell. [text, is_error].
static func _sylk_value(raw: String) -> Array:
	var s := raw.strip_edges()
	if s.length() >= 2 and s.begins_with("\"") \
			and s.ends_with("\""):
		var inner := s.substr(1, s.length() - 2)
		var out := ""
		var i := 0
		while i < inner.length():
			if inner.substr(i, 2) == "\"\"":
				out += "\""
				i += 2
			elif inner.substr(i, 2) == ";;":
				out += ";"
				i += 2
			else:
				out += inner[i]
				i += 1
		return [out, false]
	if s in ["TRUE", "FALSE"]:
		return [s.to_lower(), false]
	if s.begins_with("#"):
		return ["", true]
	return [s, false]

static func _sylk_table(text: String) -> Array:
	var lines := text.replace("\r\n", "\n") \
		.replace("\r", "\n").split("\n")
	var cells := {}
	var prev_x := 0
	var prev_y := 0
	var duplicates := 0
	var errors := 0
	var formula_cached := 0
	var formula_nocache := 0
	for line in lines:
		var s := str(line).strip_edges()
		if not s.begins_with("C;"):
			continue
		var x := 0
		var y := 0
		var value := ""
		var has_value := false
		var has_formula := false
		for field in _sylk_fields(s):
			var f := str(field)
			if f.length() < 2:
				continue
			var tag := f[0]
			var rest := f.substr(1)
			if tag == "X" and rest.strip_edges() \
					.is_valid_int():
				x = int(rest)
			elif tag == "Y" and rest.strip_edges() \
					.is_valid_int():
				y = int(rest)
			elif tag == "K":
				var judged := _sylk_value(rest)
				value = str(judged[0])
				if bool(judged[1]):
					errors += 1
				has_value = true
			elif tag == "E":
				has_formula = true
		# X/Y are optional in SYLK: an omitted X is the
		# next column, an omitted Y the same row.
		if x <= 0:
			x = prev_x + 1
		if y <= 0:
			y = maxi(prev_y, 1)
		prev_x = x
		prev_y = y
		if has_formula:
			if has_value:
				formula_cached += 1
			else:
				formula_nocache += 1
		if not has_value and not has_formula:
			continue
		var key := "%d,%d" % [y, x]
		if cells.has(key):
			duplicates += 1
		cells[key] = value
	var notes: Array = []
	if duplicates > 0:
		notes.append("%d duplicate cell %s (last value kept)" \
			% [duplicates,
				"record" if duplicates == 1 else "records"])
	if errors > 0:
		notes.append("%d error %s imported empty" \
			% [errors, "cell" if errors == 1 else "cells"])
	if formula_cached > 0:
		notes.append("%d formula %s read as the cached value" \
			% [formula_cached,
				"cell" if formula_cached == 1 else "cells"])
	if formula_nocache > 0:
		notes.append("%d formula %s had no cached value; " \
			% [formula_nocache,
				"cell" if formula_nocache == 1 else "cells"] \
			+ "imported empty")
	return _legacy_grid_csv(cells, "SYLK spreadsheet", notes)

static func _dif_table(text: String) -> Array:
	var lines := text.replace("\r\n", "\n") \
		.replace("\r", "\n").split("\n")
	# Header sections are triples (name, "vector,value",
	# quoted string) up to DATA; a malformed triple in a
	# DIF-shaped file refuses by name with its line.
	var at := 0
	var saw_data := false
	while at < lines.size():
		var name := str(lines[at]).strip_edges()
		if name == "":
			at += 1
			continue
		if at + 2 >= lines.size():
			return ["", "DIF header section '%s' at line %d " \
				% [name, at + 1] + "is truncated"]
		var pair := str(lines[at + 1]).strip_edges() \
			.split(",")
		if pair.size() != 2 \
				or not str(pair[0]).strip_edges() \
					.is_valid_int():
			return ["", "DIF header section '%s' at line %d " \
				% [name, at + 1] \
				+ "has no numeric vector line"]
		at += 3
		if name == "DATA":
			saw_data = true
			break
	if not saw_data:
		return ["", "DIF file holds no DATA section; " \
			+ "nothing to import"]
	var cells := {}
	var row := 0
	var col := 0
	var in_row := false
	var saw_eod := false
	var empties := 0
	while at < lines.size():
		var pair_line := str(lines[at]).strip_edges()
		if pair_line == "":
			at += 1
			continue
		if at + 1 >= lines.size():
			return ["", "DIF cell at line %d is truncated " \
				% (at + 1) + "(no value line)"]
		var pair := pair_line.split(",")
		var value_line := str(lines[at + 1])
		if pair.size() != 2 \
				or not str(pair[0]).strip_edges() \
					.is_valid_int():
			return ["", "DIF cell at line %d is not a " \
				% (at + 1) + "'type,value' pair"]
		var kind := int(pair[0])
		var marker := value_line.strip_edges()
		at += 2
		if kind == -1:
			if marker == "BOT":
				row += 1
				col = 0
				in_row = true
				continue
			if marker == "EOD":
				saw_eod = true
				break
			return ["", "DIF special marker '%s' is not " \
				% marker.left(40) + "BOT/EOD"]
		if not in_row:
			return ["", "DIF cell before the first BOT " \
				+ "row marker"]
		col += 1
		var value := ""
		if kind == 1:
			value = marker
			if value.length() >= 2 \
					and value.begins_with("\"") \
					and value.ends_with("\""):
				value = value.substr(1, value.length() - 2) \
					.replace("\"\"", "\"")
		elif kind == 0:
			if marker == "V":
				value = str(pair[1]).strip_edges()
			elif marker in ["TRUE", "FALSE"]:
				value = marker.to_lower()
			elif marker in ["NA", "ERROR"]:
				empties += 1
			else:
				return ["", "DIF numeric cell marker '%s' " \
					% marker.left(40) \
					+ "is not V/TRUE/FALSE/NA/ERROR"]
		else:
			return ["", "DIF cell type %d is not read " % kind \
				+ "(expected -1, 0 or 1)"]
		cells["%d,%d" % [row, col]] = value
	var notes: Array = []
	if empties > 0:
		notes.append("%d NA/error %s imported empty" \
			% [empties, "cell" if empties == 1 else "cells"])
	if not saw_eod and row > 0:
		notes.append("no EOD end marker")
	return _legacy_grid_csv(cells, "DIF spreadsheet", notes)

static func _spreadsheetml_table(text: String) -> Array:
	if text.to_lower().contains("<!entity"):
		return ["", "SpreadsheetML with <!ENTITY " \
			+ "declarations is not read; expand the " \
			+ "entities or convert the file to CSV"]
	var parser := XMLParser.new()
	if parser.open_buffer(text.to_utf8_buffer()) != OK:
		return ["", "SpreadsheetML could not be parsed"]
	var cells := {}
	var notes: Array = []
	var worksheets := 0
	var sheet_name := ""
	var in_sheet := false
	var in_table := false
	var tables_seen := 0
	var row := 0
	var col := 0
	var in_row := false
	var in_cell := false
	var cell_col := 0
	var cell_formula := false
	var cell_merge := 0
	var cell_across := 0
	var in_data := false
	var data_type := ""
	var data_text := ""
	var cell_value := ""
	var cell_has_value := false
	var merged := 0
	var errors := 0
	var formula_cached := 0
	var formula_nocache := 0
	while parser.read() == OK:
		var kind := parser.get_node_type()
		if kind == XMLParser.NODE_TEXT \
				or kind == XMLParser.NODE_CDATA:
			if in_data:
				data_text += parser.get_node_data() \
					if kind == XMLParser.NODE_TEXT \
					else parser.get_node_name()
			continue
		if kind != XMLParser.NODE_ELEMENT \
				and kind != XMLParser.NODE_ELEMENT_END:
			continue
		var raw_name := parser.get_node_name()
		var name := raw_name.get_slice(":", \
			raw_name.get_slice_count(":") - 1)
		var closing := kind == XMLParser.NODE_ELEMENT_END
		var attrs := {}
		if not closing:
			for ai in parser.get_attribute_count():
				var an := parser.get_attribute_name(ai)
				attrs[an.get_slice(":", \
					an.get_slice_count(":") - 1)] = \
					parser.get_attribute_value(ai)
		if name == "Worksheet" and not closing:
			worksheets += 1
			in_sheet = worksheets == 1
			if in_sheet:
				sheet_name = str(attrs.get("Name", ""))
			continue
		if name == "Worksheet" and closing:
			in_sheet = false
			continue
		if not in_sheet:
			continue
		if name == "Table" and not closing:
			tables_seen += 1
			in_table = tables_seen == 1
			continue
		if name == "Table" and closing:
			in_table = false
			continue
		if not in_table:
			continue
		if name == "Row" and not closing:
			var idx := int(str(attrs.get("Index", "0")))
			row = idx if idx > 0 else row + 1
			col = 0
			in_row = true
			if parser.is_empty():
				in_row = false
			continue
		if name == "Row" and closing:
			in_row = false
			continue
		if name == "Cell" and not closing and in_row:
			var cidx := int(str(attrs.get("Index", "0")))
			cell_col = cidx if cidx > 0 else col + 1
			col = cell_col
			cell_formula = attrs.has("Formula")
			cell_across = int(str(attrs.get(
				"MergeAcross", "0")))
			cell_merge = cell_across + int(str(attrs.get(
				"MergeDown", "0")))
			cell_value = ""
			cell_has_value = false
			in_cell = true
			if parser.is_empty():
				in_cell = false
				if cell_merge > 0:
					merged += 1
				if cell_formula:
					formula_nocache += 1
					cells["%d,%d" % [row, cell_col]] = ""
				col = cell_col + cell_across
			continue
		if name == "Data" and not closing and in_cell:
			data_type = str(attrs.get("Type", "String"))
			data_text = ""
			in_data = true
			if parser.is_empty():
				in_data = false
				cell_value = ""
				cell_has_value = true
			continue
		if name == "Data" and closing and in_data:
			in_data = false
			cell_has_value = true
			if data_type == "Boolean":
				cell_value = "true" \
					if data_text.strip_edges() in ["1", "true"] \
					else "false"
			elif data_type == "Error":
				cell_value = ""
				errors += 1
			else:
				cell_value = data_text
			continue
		if name == "Cell" and closing and in_cell:
			in_cell = false
			if cell_merge > 0:
				merged += 1
			if cell_formula:
				if cell_has_value:
					formula_cached += 1
				else:
					formula_nocache += 1
			if cell_has_value or cell_formula:
				cells["%d,%d" % [row, cell_col]] = cell_value
			# MergeAcross covered columns are not written
			# as cells; the next cell sits past them.
			col = cell_col + cell_across
			continue
	if tables_seen == 0:
		return ["", "SpreadsheetML workbook holds no " \
			+ "worksheet table; nothing to import"]
	if sheet_name != "":
		notes.append("sheet '%s'" % sheet_name.left(60))
	if worksheets > 1:
		notes.append("%d further %s ignored" \
			% [worksheets - 1,
				"worksheet" if worksheets == 2 \
				else "worksheets"])
	if tables_seen > 1:
		notes.append("%d further table(s) ignored" \
			% (tables_seen - 1))
	if merged > 0:
		notes.append("%d merged %s read as the top-left " \
			% [merged, "cell" if merged == 1 else "cells"] \
			+ "value only")
	if errors > 0:
		notes.append("%d error %s imported empty" \
			% [errors, "cell" if errors == 1 else "cells"])
	if formula_cached > 0:
		notes.append("%d formula %s read as the cached value" \
			% [formula_cached,
				"cell" if formula_cached == 1 else "cells"])
	if formula_nocache > 0:
		notes.append("%d formula %s had no cached value; " \
			% [formula_nocache,
				"cell" if formula_nocache == 1 else "cells"] \
			+ "imported empty")
	return _legacy_grid_csv(cells,
		"SpreadsheetML workbook", notes)

static func _peel_csv_schema(text: String) -> Array:
	var body := text.trim_prefix("\ufeff")
	var rest := body
	var schema_text := ""
	var has_schema := false
	var version_issue := ""
	var sep_delim := ""
	var sep_issue := ""
	var extra_lines := 0
	var comment_lines := 0
	var title_lines := 0
	var first_title := ""
	var markdown_issue := ""
	var comments_ok := -1  # -1 unknown, 0 no, 1 peel
	# Blank lines / leading spaces before the schema line (a hand-edited
	# export, an editor that prepends a blank line) would otherwise leave
	# the schema JSON to the CSV reader, refusing the whole import with a
	# cryptic closing-quote error, where a blank line before a plain header
	# imports fine. A duplicated schema line (paste accident) would do the
	# same. Peel every leading schema line; the first wins and a duplicate
	# is named. The blank-line skip only commits when a schema line actually
	# follows, so a plain file reaches the parser byte-identical.
	while true:
		var probe := rest
		var blanks := 0
		while true:
			var i := 0
			while i < probe.length() \
					and probe[i] in [" ", "\t"]:
				i += 1
			if i < probe.length() \
					and probe[i] in ["\r", "\n"]:
				var skip := i + 1
				if probe[i] == "\r" \
						and skip < probe.length() \
						and probe[skip] == "\n":
					skip += 1
				probe = probe.substr(skip)
				blanks += 1
				continue
			probe = probe.substr(i)
			break
		# A sep= directive ahead of the schema line (or with
		# no schema at all) peels here; one after the schema
		# line peels in _parse_csv. The declared delimiter
		# wins over header sniffing: "sep=;" with a comma in
		# a header label is still a semicolon file.
		var sep := _sep_directive(probe)
		if not sep.is_empty():
			extra_lines += blanks + 1
			rest = probe.substr(int(sep[1]))
			if str(sep[2]) != "":
				sep_issue = str(sep[2])
				break
			if sep_delim != "" and sep_delim != str(sep[0]):
				sep_issue = "CSV has conflicting sep= " \
					+ "directives; refusing to guess " \
					+ "which delimiter the file uses"
				break
			if sep_delim == str(sep[0]):
				var dup_sep := "CSV has a duplicate sep= " \
					+ "directive; the first was used"
				version_issue = dup_sep \
					if version_issue == "" \
					else version_issue + "; " + dup_sep
			sep_delim = str(sep[0])
			continue
		var marker := "#datum-schema:v"
		if not probe.begins_with("#"):
			# A legacy spreadsheet file (SYLK / DIF /
			# SpreadsheetML) converts to plain CSV here,
			# before the HTML reader can claim
			# SpreadsheetML's <Table>; a shaped-but-broken
			# one refuses by name through sep_issue, the
			# peel's refusal channel.
			var legacy := _legacy_sheet_table(probe)
			if not legacy.is_empty():
				if str(legacy[0]) == "":
					sep_issue = str(legacy[1])
					break
				extra_lines += blanks
				rest = str(legacy[0])
				markdown_issue = str(legacy[1])
				break
			# An HTML table converts to plain CSV here;
			# see _html_table. Gated on a leading '<' so
			# ordinary CSV never pays the scan.
			if probe.begins_with("<"):
				var html := _html_table(probe)
				if not html.is_empty():
					extra_lines += blanks
					rest = str(html[0])
					markdown_issue = str(html[1])
					break
			# A Markdown table (separator row under the
			# header) converts to plain CSV here; see
			# _markdown_table. Named like every other
			# foreign shape this peel rewrites.
			var md := _markdown_table(probe)
			if not md.is_empty():
				extra_lines += blanks
				rest = str(md[0])
				markdown_issue = "%s table read " \
					% (str(md[2]) if md.size() > 2
						else "Markdown") \
					+ "as CSV (separator row dropped)"
				if md.size() > 3 and int(md[3]) > 0:
					markdown_issue += "; %d separator " \
						% int(md[3]) \
						+ "line(s) between row groups " \
						+ "dropped"
				if int(md[1]) > 0:
					markdown_issue += "; %d %s after " \
						% [int(md[1]),
							"line" if int(md[1]) == 1
							else "lines"] \
						+ "the table ignored"
				break
			# Report title lines above the header peel
			# like #-comments (named, counted); the scan
			# only fires when a real id header follows
			# and every title is a single cell.
			var title := _csv_title_preamble(probe, sep_delim)
			if not title.is_empty():
				if first_title == "":
					first_title = str(title[3])
				title_lines += int(title[1])
				comment_lines += int(title[4])
				extra_lines += blanks + int(title[2])
				rest = probe.substr(int(title[0]))
				continue
		if probe.begins_with("#") \
				and not probe.begins_with(marker):
			# Leading #-comment lines from foreign exporters
			# refused the whole import ("first column must
			# be 'id'; got '# exported by tool'"). Peel them
			# (named, counted for line numbers) only when a
			# real id header follows; a #-first header or a
			# comment with no header behind it is untouched.
			if comments_ok < 0:
				comments_ok = 1 if _id_header_ahead(probe) \
					else 0
			if comments_ok == 0:
				break
			var cnl := probe.find("\n")
			var ccr := probe.find("\r")
			var cnext := probe.length()
			if ccr >= 0 and (cnl < 0 or ccr < cnl):
				cnext = ccr + 1
				if cnext < probe.length() \
						and probe[cnext] == "\n":
					cnext += 1
			elif cnl >= 0:
				cnext = cnl + 1
			comment_lines += 1
			extra_lines += blanks + 1
			rest = probe.substr(cnext)
			continue
		if not probe.begins_with(marker):
			break
		var i := marker.length()
		while i < probe.length() \
				and probe[i] >= "0" and probe[i] <= "9":
			i += 1
		if i == marker.length() or i >= probe.length() \
				or probe[i] != ":":
			break
		var prefix := probe.left(i + 1)
		var version := probe.substr(marker.length(),
			i - marker.length())
		# A lone-\r file (old Mac line endings) has no "\n":
		# peeling only on "\n" swallowed the whole table
		# into the schema text and imported an empty body.
		var nl := probe.find("\n")
		var cr := probe.find("\r")
		var line_end := probe.length()
		var next_at := probe.length()
		if cr >= 0 and (nl < 0 or cr < nl):
			line_end = cr
			next_at = cr + 1
			if next_at < probe.length() \
					and probe[next_at] == "\n":
				next_at += 1
		elif nl >= 0:
			line_end = nl
			next_at = nl + 1
		if not has_schema:
			has_schema = true
			if version == "1":
				schema_text = probe.left(line_end) \
					.trim_prefix(prefix).strip_edges()
			else:
				version_issue = "CSV schema line is " \
					+ "format v%s, " % version \
					+ "which this build cannot read; " \
					+ "imported from the header only " \
					+ "(constraints not carried)"
		else:
			var dup_issue := "CSV has a duplicate schema " \
				+ "line; the first schema line was used " \
				+ "and the duplicate ignored"
			version_issue = dup_issue \
				if version_issue == "" \
				else version_issue + "; " + dup_issue
		extra_lines += blanks
		rest = probe.substr(next_at)
	var comment_issue := ""
	if title_lines > 0:
		var shown := first_title
		if shown.length() > 60:
			shown = shown.left(57) + "..."
		comment_issue = "%d leading title %s skipped " \
				% [title_lines,
					"line" if title_lines == 1 else "lines"] \
			+ "before the CSV header (first: '" + shown + "')"
	if comment_lines > 0:
		var c_issue := "%d leading comment %s (starting " \
			% [comment_lines,
				"line" if comment_lines == 1 else "lines"] \
			+ "with '#') skipped before the CSV header"
		comment_issue = c_issue if comment_issue == "" \
			else comment_issue + "; " + c_issue
	if markdown_issue != "":
		comment_issue = markdown_issue \
			if comment_issue == "" \
			else comment_issue + "; " + markdown_issue
	if not has_schema and sep_delim == "" and sep_issue == "" \
			and comment_lines == 0 and title_lines == 0 \
			and markdown_issue == "":
		return ["", body, false, "", "", "", 0, ""]
	return [schema_text, rest, has_schema, version_issue,
		sep_delim, sep_issue, extra_lines, comment_issue]

## Rows of cells; a schema line from to_csv is skipped, so this reads the
## addon's own export (it would otherwise return [] for it: the schema
## JSON's quotes would open a quoted cell that would swallow the file).
## Malformed quoting returns the rows parsed so far; from_csv reports the
## error.
static func parse_csv(text: String) -> Array:
	var peeled := _peel_csv_schema(text)
	if str(peeled[5]) != "":
		return []
	return _parse_csv(str(peeled[1]), str(peeled[4])).rows

## {rows, lines, error}; lines[i] is the 1-based file line rows[i] starts on
## (blank lines and multiline quoted cells would otherwise shift every later
## issue's row number). error set on an unterminated quoted cell (which
## would otherwise silently swallow the rest of the file into one cell) or
## junk after a closing quote. A quote is only special at the start of a
## cell; bare quotes inside a cell (say "hi", 12" pipe) are data and are
## kept, not stripped. Literal runs are sliced out of the input instead of
## concatenated char by char: cell += ch is quadratic on a huge cell (200k
## chars took ~3.2 s).
static func _parse_csv(text: String,
		forced_delim: String = "") -> Dictionary:
	# A sep= directive at the top of the body (after a peeled
	# schema line, or a body handed here directly) declares
	# the delimiter; it must not reach the header check.
	var body := text.trim_prefix("\ufeff")
	var probe := body
	var blanks := 0
	while true:
		var i := 0
		while i < probe.length() and probe[i] in [" ", "\t"]:
			i += 1
		if i < probe.length() and probe[i] in ["\r", "\n"]:
			var skip := i + 1
			if probe[i] == "\r" and skip < probe.length() \
					and probe[skip] == "\n":
				skip += 1
			probe = probe.substr(skip)
			blanks += 1
			continue
		probe = probe.substr(i)
		break
	var sep := _sep_directive(probe)
	var consumed := 0
	if not sep.is_empty():
		if str(sep[2]) != "":
			return {"rows": [], "lines": [],
				"error": str(sep[2]), "delimiter": ","}
		if forced_delim != "" and forced_delim != str(sep[0]):
			return {"rows": [], "lines": [],
				"error": "CSV has conflicting sep= " \
					+ "directives; refusing to guess " \
					+ "which delimiter the file uses",
				"delimiter": forced_delim}
		forced_delim = str(sep[0])
		body = probe.substr(int(sep[1]))
		consumed = blanks + 1
	var delim := forced_delim if forced_delim != "" \
		else _detect_delimiter(body)
	var fast = _parse_csv_fast_tracked(body, delim)
	if fast != null:
		var fast_lines: Array = fast[1]
		if consumed > 0:
			for li in fast_lines.size():
				fast_lines[li] = int(fast_lines[li]) + consumed
		return {"rows": fast[0], "lines": fast_lines,
			"error": "", "delimiter": delim}
	var slow := _parse_csv_slow(body, delim)
	if consumed > 0:
		var slow_lines: Array = slow.get("lines", [])
		for li in slow_lines.size():
			slow_lines[li] = int(slow_lines[li]) + consumed
	slow["delimiter"] = delim
	return slow

## European Excel writes semicolon CSV, spreadsheets paste
## tab-separated text. A tab in the header line wins over
## commas and semicolons: a TSV label may itself carry a
## comma ("Damage, total"), and letting that comma pick
## the delimiter merged the first two header cells and
## refused the whole import. Without tabs, a comma
## anywhere in the header keeps comma parsing exact
## (array shorthand cells use ; as data there); a header
## with semicolons and no comma is European Excel.
## Counts only outside quotes on the first non-blank
## RECORD: a lone-\r file has no "\n" to split on (the old
## split judged the whole file as the header, so a tab in
## a data cell re-delimited a comma file as TSV and the
## import refused its own header), and a quoted header
## label may itself span lines (the tab/semicolon after
## it sits on a later physical line than the label's
## comma). A quote is special only at a cell start, like
## the parser below: a bare quote mid-cell is data and
## must not hide the delimiters after it.
static func _detect_delimiter(text: String) -> String:
	var body := text.trim_prefix("\ufeff")
	var commas := 0
	var semis := 0
	var tabs := 0
	var pipes := 0
	var quoted := false
	var at_cell_start := true
	var record_has_text := false
	var i := 0
	while i < body.length():
		var ch := body[i]
		if quoted:
			if ch == '"':
				if i + 1 < body.length() \
						and body[i + 1] == '"':
					i += 1
				else:
					quoted = false
			i += 1
			continue
		if ch == "\n" or ch == "\r":
			if record_has_text:
				break
			commas = 0
			semis = 0
			tabs = 0
			pipes = 0
			at_cell_start = true
			# CRLF is one record break, not a blank record.
			if ch == "\r" and i + 1 < body.length() \
					and body[i + 1] == "\n":
				i += 1
			i += 1
			continue
		if ch != " " and ch != "\t":
			record_has_text = true
		if ch == '"' and at_cell_start:
			quoted = true
			at_cell_start = false
		elif ch == ",":
			commas += 1
			at_cell_start = true
		elif ch == ";":
			semis += 1
			at_cell_start = true
		elif ch == "\t":
			tabs += 1
			at_cell_start = true
		elif ch == "|":
			pipes += 1
			at_cell_start = true
		else:
			at_cell_start = false
		i += 1
	if tabs > 0:
		return "\t"
	if commas > 0:
		return ","
	if semis > 0:
		return ";"
	# Pipe-delimited exports (a common spreadsheet/database
	# shape) refused whole: the header reached the id check
	# as one cell 'id|hp|name'. Only when no comma/semicolon
	# competes — a comma file's enum options carry pipes as
	# data in the header itself.
	if pipes > 0:
		return "|"
	return ","

## Split-based parse for the common shapes (no quoted cell spans
## a line, no bare quotes, no lone \r): native split() per line
## and per cell instead of a GDScript iteration per character
## (~260 ms -> ~95 ms on a 10k-row export). A quoted cell that
## spans commas (an array/struct cell) is reassembled from its
## pieces joined once, scanning only the quote positions: the
## old buf += piece plus a substr/replace closed-check per
## piece was quadratic in the cell's comma count (one 20k-item
## string-array cell took ~12 s; a 10k-row array-column import
## paid it per row). Returns null on anything it does not model
## exactly — multiline quoted cells, bare quotes in unquoted
## cells, junk after a closing quote, unterminated quotes,
## lone-\r separators — and the caller falls back to the exact
## char parser, errors included.
static var _lone_cr_re: RegEx
## Rows only (the long-standing internal shape the fuzz
## suites compare against the char parser).
static func _parse_csv_fast(text: String,
		delim: String = ",") -> Variant:
	var tracked = _parse_csv_fast_tracked(text, delim)
	return null if tracked == null else tracked[0]

## [rows, lines] or null; see _parse_csv_fast's contract in
## the comment above _parse_csv.
static func _parse_csv_fast_tracked(text: String,
		delim: String = ",") -> Variant:
	var body := text.trim_prefix("\ufeff")
	# Lone-\r check by regex lookahead: the old
	# replace("\r\n", "") copied the whole CRLF file just to
	# ask whether a stray \r remained.
	if body.contains("\r"):
		if _lone_cr_re == null:
			_lone_cr_re = RegEx.new()
			if _lone_cr_re.compile("\r(?!\n)") != OK:
				_lone_cr_re = null
		if _lone_cr_re != null:
			if _lone_cr_re.search(body) != null:
				return null
		elif body.replace("\r\n", "").contains("\r"):
			return null
	var lines := body.split("\n")
	var rows_out := []
	var lines_out := []
	for li in lines.size():
		var line := lines[li]
		var last := li == lines.size() - 1
		if line.ends_with("\r"): line = line.left(line.length() - 1)
		if last and line == "":
			continue
		var cells: Array = []
		if not line.contains('"'):
			cells = Array(line.split(delim))
		else:
			var pieces := line.split(delim)
			var i := 0
			while i < pieces.size():
				var piece := pieces[i]
				if piece.begins_with('"'):
					if _csv_cell_closed(piece):
						# The common quoted cell (no comma
						# inside): one native check, done.
						cells.append(_csv_unquote(piece))
						i += 1
						continue
					# Spans commas: walk quote positions only.
					# A quote pair is an escape; a lone quote
					# closes the cell and is legal only as the
					# last character of a piece (the comma
					# after it is the delimiter) — anywhere
					# else is junk the char parser must judge.
					# Quote pairs never straddle a piece: the
					# comma that split them would sit between
					# the two quotes in the raw text.
					var cell_pieces: Array = [piece]
					var scan_from := 1
					var closed := false
					while not closed:
						var p: String = \
							cell_pieces[cell_pieces.size() - 1]
						var pos := p.find('"', scan_from)
						while pos >= 0:
							if pos + 1 < p.length() \
									and p[pos + 1] == '"':
								pos = p.find('"', pos + 2)
							elif pos == p.length() - 1:
								closed = true
								break
							else:
								return null
						if closed:
							break
						i += 1
						if i >= pieces.size(): return null
						cell_pieces.append(pieces[i])
						scan_from = 0
					cells.append(_csv_unquote(
						delim.join(cell_pieces)))
				elif piece.contains('"'):
					return null
				else:
					cells.append(piece)
				i += 1
		if last:
			# Unterminated final line: the char parser appends
			# it when the final cell is non-empty or a comma
			# preceded it (a spaces-only final line is a row,
			# a lone \"\" empty quoted cell is not; the same
			# line newline-terminated is skipped as blank).
			if cells.size() > 1 or str(cells[cells.size() - 1]) != "":
				rows_out.append(cells)
				lines_out.append(li + 1)
		elif cells.size() > 1 or str(cells[0]).strip_edges() != "":
			rows_out.append(cells)
			lines_out.append(li + 1)
	return [rows_out, lines_out]

## A complete quoted cell's value; the "" unescape copy is
## skipped when there is no escape to undo.
static func _csv_unquote(buf: String) -> String:
	var inner := buf.substr(1, buf.length() - 2)
	return inner.replace('""', '"') if inner.contains('""') \
		else inner

## Is buf a complete quoted cell ("..." with "" escapes only)?
## Quote positions only: the substr+replace form copied the
## cell twice per quoted cell on every import.
static func _csv_cell_closed(buf: String) -> bool:
	if buf.length() < 2 or not buf.ends_with('"'): return false
	var pos := buf.find('"', 1)
	while pos >= 0 and pos < buf.length() - 1:
		if buf[pos + 1] != '"': return false
		pos = buf.find('"', pos + 2)
	return pos == buf.length() - 1

static func _parse_csv_slow(text: String,
		delim: String = ",") -> Dictionary:
	text = text.trim_prefix("\ufeff")  # Excel writes a UTF-8 BOM
	var rows_out := []; var lines_out := []
	var row := []; var parts: Array = []
	var line_no := 1; var row_line := 1
	var quoted := false; var after_quote := false; var cell_started := false
	var seg := -1  # start of the current literal run in text, -1 = none
	var i := 0; var n := text.length()
	while i < n:
		var ch := text[i]
		if quoted:
			if ch == "\n": line_no += 1
			if ch == '"':
				if seg >= 0 and i > seg: parts.append(text.substr(seg, i - seg))
				seg = -1
				if i + 1 < n and text[i+1] == '"':
					parts.append('"'); i += 2; seg = i; continue
				quoted = false; after_quote = true; i += 1; continue
			if seg < 0: seg = i
			i += 1; continue
		if ch == delim or ch == "\n" or ch == "\r":
			if seg >= 0 and i > seg: parts.append(text.substr(seg, i - seg))
			seg = -1
			row.append("".join(parts)); parts = []
			after_quote = false; cell_started = false
			if ch == delim:
				i += 1; continue
			if ch == "\r" and i + 1 < n and text[i+1] == "\n": i += 1
			i += 1
			line_no += 1
			if row.size() > 1 or str(row[0]).strip_edges() != "":
				rows_out.append(row); lines_out.append(row_line)
			row = []; row_line = line_no
			continue
		if after_quote:
			return {"rows": rows_out, "lines": lines_out,
				"error": "CSV has characters after a closing quote"}
		if ch == '"' and not cell_started:
			quoted = true; cell_started = true; i += 1; continue
		if seg < 0: seg = i
		cell_started = true; i += 1
	if quoted:
		return {"rows": rows_out, "lines": lines_out,
			"error": "CSV has an unterminated quoted cell"}
	if seg >= 0 and n > seg: parts.append(text.substr(seg, n - seg))
	var cell := "".join(parts)
	if cell != "" or row.size() > 0:
		row.append(cell); rows_out.append(row)
		lines_out.append(row_line)
	return {"rows": rows_out, "lines": lines_out, "error": ""}
