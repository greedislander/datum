class_name DatumTranslationIO
extends RefCounted
## Godot Translation CSV and gettext PO/POT import/export for
## Datum tables. The table stays the only source of truth:
## there is no separate message catalog and no translator
## workflow state stored anywhere — a CSV/PO file is a view
## of the table that can be sent out, translated, and merged
## back. The existing column-per-locale layout is the model,
## unchanged:
##
##   name_en, name_ar          string columns, one per locale
##   name_context              optional string column: the
##                             gettext msgctxt for the field
##   name_plural1_en,          optional string columns: plural
##   name_plural1_ar, ...      form 1, 2, ... per locale
##   name_plural2_ar           (form 0 is name_<locale> itself)
##
## A field is plural when any <field>_plural<N>_<locale>
## column exists. Arabic needs forms up to plural5_ar
## (nplurals=6); English only plural1_en. Importing a file
## that carries a form the table has no column for creates
## that column (options.create_missing_columns, default
## true), so a translator's extra Arabic forms are never
## dropped for want of schema.
##
## Message keys are DatumTable.translation_key(row, field)
## — the same keys to_translations()/register_translations()
## already export — so CSV keys, PO msgids and runtime
## tr(key) / tr_n(key, key + ".plural", n, context) all name
## the same cell. The PO msgid is therefore the stable key,
## not the source sentence: editing the English text does
## not orphan every translation, and two rows with identical
## English stay two entries. The source text rides in the
## extracted comment (#.) where Poedit shows it, and the
## row/field in the reference comment (#:).
##
## Old translations are preserved both ways:
## - Export with options.existing_text (the previous CSV/PO
##   file) fills a blank table cell from the old file, and
##   entries whose row/field/context left the table are kept
##   — as obsolete #~ entries in PO, as trailing rows in
##   CSV — instead of vanishing. The table wins wherever it
##   has text.
## - Import never lets a blank msgstr/cell clear a filled
##   table cell, and options.overwrite=false makes import
##   fill blanks only. Obsolete PO entries are never
##   imported; fuzzy entries are skipped unless
##   options.include_fuzzy (the fuzzy flag itself is read
##   from the file, never stored in the table).
##
## CSV shape: the default is Datum's extended translation
## CSV — header "keys,context,form,en,ar", one row per
## entry per plural form — because Godot's own translation
## CSV (header "keys,en,ar") has nowhere to put a context
## or a plural form. options.godot_csv=true writes the
## plain Godot shape instead (plural forms as extra
## "<key>.plural" / "<key>.plural2" rows, contexts dropped
## and counted in the report) for Project Settings >
## Internationalization. Import accepts both shapes and
## tells them apart by the header.
##
## Every function returns a report Dictionary {ok, error,
## ..., issues, issue_count, text} like the core exporters:
## error refuses the whole call, issues name what was
## skipped/kept and flip ok. Runtime-safe, no editor
## dependencies. Static only.

const PLURAL_SUFFIX := ".plural"

## gettext Plural-Forms per language (the part before "_"):
## [nplurals, expression]. Only well-established rules are
## listed; anything else falls back to the common
## two-form "n != 1" rule, and a PO file's own header wins
## on import (its nplurals decides how many forms import
## reads). The expression is written into exported PO
## headers for gettext tools and Godot's PO importer; this
## module never evaluates it.
const _PLURAL_FORMS := {
	"ar": [6, "(n==0 ? 0 : n==1 ? 1 : n==2 ? 2 : n%100>=3 && n%100<=10 ? 3 : n%100>=11 ? 4 : 5)"],
	"be": [3, "(n%10==1 && n%100!=11 ? 0 : n%10>=2 && n%10<=4 && (n%100<10 || n%100>=20) ? 1 : 2)"],
	"bg": [2, "(n != 1)"],
	"ca": [2, "(n != 1)"],
	"cs": [3, "(n==1 ? 0 : n>=2 && n<=4 ? 1 : 2)"],
	"cy": [4, "(n==1 ? 0 : n==2 ? 1 : n!=8 && n!=11 ? 2 : 3)"],
	"da": [2, "(n != 1)"],
	"de": [2, "(n != 1)"],
	"el": [2, "(n != 1)"],
	"en": [2, "(n != 1)"],
	"es": [2, "(n != 1)"],
	"et": [2, "(n != 1)"],
	"fa": [2, "(n > 1)"],
	"fi": [2, "(n != 1)"],
	"fr": [2, "(n > 1)"],
	"ga": [5, "(n==1 ? 0 : n==2 ? 1 : n<7 ? 2 : n<11 ? 3 : 4)"],
	"he": [2, "(n != 1)"],
	"hi": [2, "(n != 1)"],
	"hr": [3, "(n%10==1 && n%100!=11 ? 0 : n%10>=2 && n%10<=4 && (n%100<10 || n%100>=20) ? 1 : 2)"],
	"hu": [2, "(n != 1)"],
	"id": [1, "0"],
	"it": [2, "(n != 1)"],
	"ja": [1, "0"],
	"ko": [1, "0"],
	"lt": [3, "(n%10==1 && n%100!=11 ? 0 : n%10>=2 && (n%100<10 || n%100>=20) ? 1 : 2)"],
	"lv": [3, "(n%10==1 && n%100!=11 ? 0 : n != 0 ? 1 : 2)"],
	"ms": [1, "0"],
	"nl": [2, "(n != 1)"],
	"no": [2, "(n != 1)"],
	"pl": [3, "(n==1 ? 0 : n%10>=2 && n%10<=4 && (n%100<10 || n%100>=20) ? 1 : 2)"],
	"pt": [2, "(n != 1)"],
	"ro": [3, "(n==1 ? 0 : n==0 || (n%100>0 && n%100<20) ? 1 : 2)"],
	"ru": [3, "(n%10==1 && n%100!=11 ? 0 : n%10>=2 && n%10<=4 && (n%100<10 || n%100>=20) ? 1 : 2)"],
	"sk": [3, "(n==1 ? 0 : n>=2 && n<=4 ? 1 : 2)"],
	"sl": [4, "(n%100==1 ? 0 : n%100==2 ? 1 : n%100==3 || n%100==4 ? 2 : 3)"],
	"sr": [3, "(n%10==1 && n%100!=11 ? 0 : n%10>=2 && n%10<=4 && (n%100<10 || n%100>=20) ? 1 : 2)"],
	"sv": [2, "(n != 1)"],
	"th": [1, "0"],
	"tr": [2, "(n > 1)"],
	"uk": [3, "(n%10==1 && n%100!=11 ? 0 : n%10>=2 && n%10<=4 && (n%100<10 || n%100>=20) ? 1 : 2)"],
	"vi": [1, "0"],
	"zh": [1, "0"],
}

## Plural-Forms rule for a locale: {nplurals, expression,
## header} where header is the full "nplurals=..; plural=..;"
## value a PO file carries. Regional locales use their
## language's rule (ar_EG is Arabic's six forms).
static func plural_forms_for(locale: String) -> Dictionary:
	var lang := DatumTable._canonical_locale(
		locale.strip_edges()).split("_")[0].to_lower()
	var rule: Array = _PLURAL_FORMS.get(lang, [2, "(n != 1)"])
	return {"nplurals": int(rule[0]),
		"expression": str(rule[1]),
		"header": "nplurals=%d; plural=%s;" % [int(rule[0]), str(rule[1])]}

static func nplurals_for(locale: String) -> int:
	return int(plural_forms_for(locale).nplurals)

## --- shared option / report plumbing ---------------------

static func _check_options(options: Dictionary,
		allowed: Array) -> String:
	for k in options.keys():
		if str(k) not in allowed:
			return "Unknown translation IO option: " + str(k)
	return ""

## [ok, value_or_error]
static func _bool_option(options: Dictionary, key: String,
		fallback: bool) -> Array:
	if not options.has(key):
		return [true, fallback]
	if not (options[key] is bool):
		return [false, "Option %s must be a bool: %s" % [key,
			DatumText._bounded_text(options[key])]]
	return [true, bool(options[key])]

## [ok, value_or_error]
static func _string_option(options: Dictionary, key: String,
		fallback: String) -> Array:
	if not options.has(key):
		return [true, fallback]
	if not (options[key] is String
			or options[key] is StringName):
		return [false, "Option %s must be a string: %s" % [key,
			DatumText._bounded_text(options[key])]]
	return [true, str(options[key])]

## key_prefix option: null/absent = table_name (the core
## default), "" = no prefix. Returns [ok, prefix_or_error].
static func _key_prefix(table: DatumTable,
		options: Dictionary) -> Array:
	if not options.has("key_prefix") \
			or options["key_prefix"] == null:
		return [true, table.table_name.strip_edges()]
	var v = options["key_prefix"]
	if not (v is String or v is StringName):
		return [false, "Option key_prefix must be a string: "
			+ DatumText._bounded_text(v)]
	return [true, str(v).strip_edges()]

static func _finish(out: Dictionary, issues: Array,
		summary: String) -> Dictionary:
	out["issue_count"] = issues.size()
	out["issues"] = issues.slice(0, 50)
	if issues.size() > 50:
		(out["issues"] as Array).append(
			"... and %d more" % (issues.size() - 50))
	out["ok"] = str(out.get("error", "")) == "" \
		and issues.is_empty()
	out["text"] = summary
	if not issues.is_empty():
		out["text"] = summary + "; %d %s, first: %s" % [
			issues.size(),
			DatumText.plural(issues.size(), "issue", "issues"),
			str(issues[0])]
	return out

static func _refuse(out: Dictionary, error: String) -> Dictionary:
	out["ok"] = false
	out["error"] = error
	out["text"] = error
	return out

## "<field>_plural<N>" -> [field, N], [] for anything else.
## N starts at 1: form 0 is the plain <field>_<locale>
## column, so a literal name_plural0_en stays its own field.
static func _plural_field_parts(field: String) -> Array:
	var at := field.rfind("_plural")
	if at <= 0:
		return []
	var digits := field.substr(at + 7)
	if digits.is_empty() or digits[0] == "0":
		return []
	for ch in digits:
		if ch < "0" or ch > "9":
			return []
	return [field.substr(0, at), int(digits)]

static func _column_for(field: String, form: int,
		locale: String) -> String:
	var loc := locale.replace("-", "_")
	if form <= 0:
		return field + "_" + loc
	return "%s_plural%d_%s" % [field, form, loc]

## The column actually stored under a name, matched by the
## identity rule every reader uses (case/NFC-insensitive),
## or "" — set_cell writes under the name it is handed, so
## importing into Name_ar through "name_ar" would fork the
## cell into a second key validate() then flags.
static func _actual_column(table: DatumTable,
		col_name: String) -> String:
	var want := DatumText._identity_key(col_name)
	for existing in table.column_names():
		if DatumText._identity_key(str(existing)) == want:
			return str(existing)
	return ""

static func _cell_text(table: DatumTable, row_id: String,
		col_name: String) -> String:
	var v = table.get_cell(row_id, col_name, "")
	return str(v) if (v is String or v is StringName) else ""

## --- table -> entries ------------------------------------

## The entries every exporter writes: one per row x localized
## field, in row order. Returns {ok, error, locales,
## source_locale, fields, entries, entry_count, issues,
## issue_count, text}; an entry is {key, row, field, context,
## source, source_plural, plural, forms} with forms mapping
## each locale to its form texts ([singular, plural1, ...],
## blank where the table has no text). Options:
## {source_locale: String (default the first locale; added
## to locales when missing, so PO comments can show the
## source), key_prefix, include_empty: bool (keep entries
## blank in every locale; default skips them like
## to_translations does)}. Only stored string cells count —
## a column default is not a translation.
static func entries_from_table(table: DatumTable,
		locales: Array, options: Dictionary = {}) -> Dictionary:
	var out := {"ok": false, "error": "", "locales": [],
		"source_locale": "", "fields": [], "entries": [],
		"entry_count": 0, "issues": [], "issue_count": 0,
		"text": ""}
	if table == null:
		return _refuse(out, "entries_from_table needs a DatumTable")
	var bad := _check_options(options,
		["source_locale", "key_prefix", "include_empty"])
	if bad != "":
		return _refuse(out, bad)
	var locale_issue := DatumTable._locales_issue(locales)
	if locale_issue != "":
		return _refuse(out, locale_issue)
	var clean := DatumTable._clean_locales(locales)
	if clean.is_empty():
		return _refuse(out,
			"entries_from_table needs at least one locale")
	var source_r := _string_option(options, "source_locale",
		str(clean[0]))
	if not bool(source_r[0]):
		return _refuse(out, str(source_r[1]))
	var source := DatumTable._canonical_locale(
		str(source_r[1]).strip_edges())
	if source == "":
		source = str(clean[0])
	if source not in clean:
		clean.push_front(source)
	var include_r := _bool_option(options, "include_empty", false)
	if not bool(include_r[0]):
		return _refuse(out, str(include_r[1]))
	var include_empty := bool(include_r[1])
	var prefix_r := _key_prefix(table, options)
	if not bool(prefix_r[0]):
		return _refuse(out, str(prefix_r[1]))
	var prefix := str(prefix_r[1])
	out["locales"] = clean
	out["source_locale"] = source
	var issues: Array = []
	var raw_fields := table._locale_fields(clean, issues)
	# Split base fields from their plural-form fields. A
	# <base>_plural<N> field only counts as a form when the
	# base field itself has locale columns; a lone
	# bonus_plural1_en is a field in its own right.
	var fields := {}
	var plural_cols := {}  # field -> {form: {locale: column}}
	for field in raw_fields.keys():
		var parts := _plural_field_parts(str(field))
		if not parts.is_empty() and raw_fields.has(str(parts[0])):
			var base := str(parts[0])
			if not plural_cols.has(base):
				plural_cols[base] = {}
			(plural_cols[base] as Dictionary)[int(parts[1])] = \
				raw_fields[field]
		else:
			fields[field] = raw_fields[field]
	var field_names: Array = fields.keys()
	field_names.sort()
	out["fields"] = field_names
	if field_names.is_empty():
		return _refuse(out,
			"No <field>_<locale> string columns for locales %s"
			% ", ".join(clean))
	# Context columns: <field>_context string columns.
	var context_cols := {}
	for field in field_names:
		var actual := _actual_column(table,
			str(field) + "_context")
		if actual != "" and DatumText._name_text(
				table.get_column(actual).get("type", "")) == "string":
			context_cols[field] = actual
	var entries: Array = []
	var seen_ids := {}
	var skipped := 0
	for r in table.rows:
		if not (r is Dictionary) \
				or not ((r as Dictionary).get("values") is Dictionary):
			skipped += 1
			continue
		var rid := DatumText._name_text(
			(r as Dictionary).get("id", ""))
		if rid.strip_edges().is_empty():
			issues.append(
				"Row id is empty; skipped in translation export")
			skipped += 1
			continue
		if seen_ids.has(rid):
			issues.append("Duplicate row id %s: its translation keys overwrite the first row's" % rid)
		seen_ids[rid] = true
		var vals: Dictionary = (r as Dictionary)["values"]
		for field in field_names:
			var cols: Dictionary = fields[field]
			var forms := {}
			var any_text := false
			for loc in clean:
				var texts: Array = []
				var form_cols := {0: str(cols.get(loc, ""))}
				var pcols: Dictionary = plural_cols.get(field, {})
				for form in pcols.keys():
					var by_loc: Dictionary = pcols[form]
					if by_loc.has(loc):
						form_cols[int(form)] = str(by_loc[loc])
				var top := 0
				for form in form_cols.keys():
					top = maxi(top, int(form))
				for form in top + 1:
					var cname := str(form_cols.get(form, ""))
					var text := ""
					if cname != "" and vals.has(cname):
						var v = vals[cname]
						if v == null:
							pass
						elif v is String or v is StringName:
							text = str(v)
						else:
							issues.append("Row %s, %s: not a string (%s); skipped in translation export"
								% [rid, cname,
									DatumText._bounded_text(v)])
					if text.strip_edges() != "":
						any_text = true
					texts.append(text)
				forms[loc] = texts
			var context := ""
			if context_cols.has(field):
				var cv = vals.get(str(context_cols[field]))
				if cv is String or cv is StringName:
					context = str(cv)
				elif cv != null:
					issues.append("Row %s, %s: not a string (%s); context skipped in translation export"
						% [rid, str(context_cols[field]),
							DatumText._bounded_text(cv)])
			if not any_text and not include_empty:
				continue
			var source_forms: Array = forms.get(source, [""])
			entries.append({
				"key": table.translation_key(rid, str(field), prefix),
				"row": rid, "field": str(field),
				"context": context,
				"source": str(source_forms[0])
					if not source_forms.is_empty() else "",
				"source_plural": str(source_forms[1])
					if source_forms.size() > 1 else "",
				"plural": plural_cols.has(field),
				"forms": forms})
	if skipped > 0:
		issues.append("%d corrupt %s skipped in translation export"
			% [skipped, DatumText.plural(skipped, "row", "rows")])
	out["entries"] = entries
	out["entry_count"] = entries.size()
	return _finish(out, issues,
		"%d %s for %s" % [entries.size(),
			DatumText.plural(entries.size(), "entry", "entries"),
			", ".join(clean)])

## Source locale for a PO/POT export when the caller did not
## name one: English when the table has English columns (the
## usual source), else the export locale itself.
static func _detect_source(table: DatumTable,
		locale: String) -> String:
	if locale == "en":
		return "en"
	var fields := table._locale_fields(["en"])
	for field in fields.keys():
		var parts := _plural_field_parts(str(field))
		if parts.is_empty() or not fields.has(str(parts[0])):
			return "en"
	return locale

## --- CSV -------------------------------------------------

## How many form rows an entry writes in CSV: one for a plain
## entry; for a plural entry, enough for the neediest locale
## (Arabic's six) and for every form the table already holds,
## so a translator can fill forms the table has no column
## for yet and import creates those columns.
static func _csv_form_rows(entry: Dictionary,
		locales: Array) -> int:
	var rows := 1
	var forms: Dictionary = entry.get("forms", {})
	for loc in locales:
		rows = maxi(rows, (forms.get(loc, []) as Array).size())
		if bool(entry.get("plural", false)):
			rows = maxi(rows, nplurals_for(str(loc)))
	return rows

static func _form_key(key: String, form: int) -> String:
	if form <= 0:
		return key
	if form == 1:
		return key + PLURAL_SUFFIX
	return key + PLURAL_SUFFIX + str(form)

## Inverse of _form_key for the plain Godot CSV shape:
## [base_key, form]. A key that merely ends in ".plural"
## with no digits is form 1; ".plural0" is not a form row
## (form 0 is the bare key) and stays a literal key.
static func _split_form_key(key: String) -> Array:
	var at := key.rfind(PLURAL_SUFFIX)
	if at <= 0:
		return [key, 0]
	var tail := key.substr(at + PLURAL_SUFFIX.length())
	if tail == "":
		return [key.substr(0, at), 1]
	if tail[0] == "0":
		return [key, 0]
	for ch in tail:
		if ch < "0" or ch > "9":
			return [key, 0]
	return [key.substr(0, at), int(tail)]

## Export a translation CSV. Options: source_locale,
## key_prefix, include_empty, godot_csv (plain Godot shape,
## contexts dropped and counted), existing_text (previous
## CSV to preserve from). Returns the entries report plus
## {text, godot_csv, filled_from_existing, preserved_rows,
## dropped_contexts}.
static func export_csv(table: DatumTable, locales: Array,
		options: Dictionary = {}) -> Dictionary:
	var bad := _check_options(options, ["source_locale",
		"key_prefix", "include_empty", "godot_csv",
		"existing_text"])
	var out := {"ok": false, "error": "", "text": "",
		"godot_csv": false, "filled_from_existing": 0,
		"preserved_rows": 0, "dropped_contexts": 0,
		"issues": [], "issue_count": 0}
	if bad != "":
		return _refuse(out, bad)
	var godot_r := _bool_option(options, "godot_csv", false)
	if not bool(godot_r[0]):
		return _refuse(out, str(godot_r[1]))
	var existing_r := _string_option(options, "existing_text", "")
	if not bool(existing_r[0]):
		return _refuse(out, str(existing_r[1]))
	var sub := {}
	for k in ["source_locale", "key_prefix", "include_empty"]:
		if options.has(k):
			sub[k] = options[k]
	var report := entries_from_table(table, locales, sub)
	for k in report.keys():
		out[k] = report[k]
	out["text"] = ""
	if str(report.error) != "":
		out["ok"] = false
		out["error"] = str(report.error)
		out["text"] = str(report.error)
		return out
	var clean: Array = report.locales
	var godot_csv := bool(godot_r[1])
	out["godot_csv"] = godot_csv
	var issues: Array = []
	for issue in report.issues:
		if not str(issue).begins_with("... and "):
			issues.append(issue)
	var entries: Array = (report.entries as Array).duplicate(true)
	# Preserve from the previous file: fill blank cells, keep
	# rows whose entry left the table.
	var preserved: Array = []
	var filled := 0
	var existing_text := str(existing_r[1])
	if existing_text.strip_edges() != "":
		var old := parse_csv(existing_text)
		if str(old.error) != "":
			issues.append("existing_text is not a translation CSV (%s); nothing preserved from it" % str(old.error))
		else:
			var by_id := {}
			for e in entries:
				by_id[str(e.key) + "\n" + str(e.context)] = e
			var old_cells := {}
			for row in old.rows:
				old_cells[str(row.key) + "\n" + str(row.context)
					+ "\n" + str(row.form)] = row
			for e in entries:
				var form_rows := _csv_form_rows(e, clean)
				for form in form_rows:
					var old_row = old_cells.get(str(e.key) + "\n"
						+ str(e.context) + "\n" + str(form))
					if old_row == null:
						continue
					for loc in clean:
						var old_text := str(
							(old_row.texts as Dictionary).get(loc, ""))
						if old_text.strip_edges() == "":
							continue
						var texts: Array = (e.forms as Dictionary).get(loc, [])
						while texts.size() <= form:
							texts.append("")
						if str(texts[form]).strip_edges() == "":
							texts[form] = old_text
							filled += 1
						(e.forms as Dictionary)[loc] = texts
			var kept_ids := {}
			for row in old.rows:
				var id := str(row.key) + "\n" + str(row.context)
				if by_id.has(id):
					continue
				var has_text := false
				for loc in (row.texts as Dictionary).keys():
					if str(row.texts[loc]).strip_edges() != "":
						has_text = true
				if has_text:
					preserved.append(row)
					kept_ids[id] = true
	out["filled_from_existing"] = filled
	out["preserved_rows"] = preserved.size()
	var lines: Array = []
	var dropped := 0
	if godot_csv:
		var header: Array = ["keys"]
		header.append_array(clean)
		lines.append(DatumCsv._csv_line(header))
		for e in entries:
			if str(e.context) != "":
				dropped += 1
			for form in _csv_form_rows(e, clean):
				var cells: Array = [_form_key(str(e.key), form)]
				for loc in clean:
					var texts: Array = (e.forms as Dictionary).get(loc, [])
					cells.append(str(texts[form])
						if form < texts.size() else "")
				lines.append(DatumCsv._csv_line(cells))
		for row in preserved:
			if str(row.context) != "":
				dropped += 1
			var cells: Array = [_form_key(str(row.key),
				int(row.form))]
			for loc in clean:
				cells.append(str(
					(row.texts as Dictionary).get(loc, "")))
			lines.append(DatumCsv._csv_line(cells))
	else:
		var header: Array = ["keys", "context", "form"]
		header.append_array(clean)
		lines.append(DatumCsv._csv_line(header))
		for e in entries:
			for form in _csv_form_rows(e, clean):
				var cells: Array = [str(e.key), str(e.context),
					str(form)]
				for loc in clean:
					var texts: Array = (e.forms as Dictionary).get(loc, [])
					cells.append(str(texts[form])
						if form < texts.size() else "")
				lines.append(DatumCsv._csv_line(cells))
		for row in preserved:
			var cells: Array = [str(row.key), str(row.context),
				str(row.form)]
			for loc in clean:
				cells.append(str(
					(row.texts as Dictionary).get(loc, "")))
			lines.append(DatumCsv._csv_line(cells))
	out["dropped_contexts"] = dropped
	if dropped > 0:
		issues.append("%d %s dropped: Godot's translation CSV has no context column; export without godot_csv to keep them"
			% [dropped, DatumText.plural(dropped, "context", "contexts")])
	var summary := "CSV: %d %s for %s" % [entries.size(),
		DatumText.plural(entries.size(), "entry", "entries"),
		", ".join(clean)]
	if filled > 0:
		summary += "; %d blank %s filled from the existing file" % [
			filled, DatumText.plural(filled, "cell", "cells")]
	if preserved.size() > 0:
		summary += "; %d old %s preserved" % [preserved.size(),
			DatumText.plural(preserved.size(), "row", "rows")]
	var done := _finish(out, issues, summary)
	done["text"] = "\n".join(lines) + "\n"
	done["summary"] = summary
	return done

## Parse a translation CSV in either shape. Returns {ok,
## error, extended, locales, rows, issues, issue_count,
## text}; a row is {key, context, form, texts} with texts
## mapping canonical locale -> cell text. The header decides
## the shape: "keys,context,form,<locales>" is extended,
## "keys,<locales>" is Godot's, with ".plural" key suffixes
## read back as plural forms.
static func parse_csv(text: String) -> Dictionary:
	var out := {"ok": false, "error": "", "extended": false,
		"locales": [], "rows": [], "issues": [],
		"issue_count": 0, "text": ""}
	var parsed := DatumCsv._parse_csv(text)
	if str(parsed.error) != "":
		return _refuse(out, "Translation CSV: " + str(parsed.error))
	var rows: Array = parsed.rows
	var lines: Array = parsed.lines
	# Drop blank records (a trailing newline makes none, but
	# a translator's spreadsheet may leave empty rows).
	var records: Array = []
	var record_lines: Array = []
	for i in rows.size():
		var row: Array = rows[i]
		var blank := true
		for cell in row:
			if str(cell).strip_edges() != "":
				blank = false
		if not blank:
			records.append(row)
			record_lines.append(int(lines[i]) if i < lines.size() else i + 1)
	if records.is_empty():
		return _refuse(out, "Translation CSV is empty")
	var header: Array = records[0]
	if header.is_empty() \
			or str(header[0]).strip_edges().to_lower() != "keys":
		return _refuse(out,
			"Translation CSV header must start with 'keys', got '%s'"
			% (str(header[0]) if not header.is_empty() else ""))
	var extended := header.size() >= 4 \
		and str(header[1]).strip_edges().to_lower() == "context" \
		and str(header[2]).strip_edges().to_lower() == "form"
	out["extended"] = extended
	var first_locale := 3 if extended else 1
	if header.size() <= first_locale:
		return _refuse(out,
			"Translation CSV header names no locale column")
	var locales: Array = []
	var seen_locales := {}
	var issues: Array = []
	for i in range(first_locale, header.size()):
		var raw := str(header[i]).strip_edges()
		if raw == "":
			return _refuse(out,
				"Translation CSV header has a blank locale column")
		var canon := DatumTable._canonical_locale(raw)
		if seen_locales.has(canon):
			issues.append("Locale column %s repeats %s; first column kept" % [raw, canon])
			locales.append("")
		else:
			seen_locales[canon] = true
			locales.append(canon)
	var clean_locales: Array = []
	for loc in locales:
		if str(loc) != "":
			clean_locales.append(loc)
	out["locales"] = clean_locales
	var out_rows: Array = []
	var seen_rows := {}
	for r in range(1, records.size()):
		var row: Array = records[r]
		var line_no := int(record_lines[r])
		var key := str(row[0]) if not row.is_empty() else ""
		if key.strip_edges() == "":
			issues.append("Line %d: blank key; row skipped" % line_no)
			continue
		var context := ""
		var form := 0
		if extended:
			context = str(row[1]) if row.size() > 1 else ""
			var form_text := str(row[2]).strip_edges() \
				if row.size() > 2 else ""
			if not form_text.is_valid_int() or int(form_text) < 0:
				issues.append("Line %d: form '%s' is not a non-negative integer; row skipped" % [line_no, form_text])
				continue
			form = int(form_text)
		else:
			var split := _split_form_key(key)
			key = str(split[0])
			form = int(split[1])
		if row.size() > header.size():
			issues.append("Line %d: %d cells for %d header columns; extra cells ignored" % [line_no, row.size(), header.size()])
		var texts := {}
		for i in locales.size():
			var loc := str(locales[i])
			if loc == "":
				continue
			var at := first_locale + i
			texts[loc] = str(row[at]) if at < row.size() else ""
		var id := key + "\n" + context + "\n" + str(form)
		if seen_rows.has(id):
			issues.append("Line %d: duplicate row for key %s form %d; first row kept" % [line_no, key, form])
			continue
		seen_rows[id] = true
		out_rows.append({"key": key, "context": context,
			"form": form, "texts": texts})
	out["rows"] = out_rows
	return _finish(out, issues, "%d %s for %s" % [out_rows.size(),
		DatumText.plural(out_rows.size(), "row", "rows"),
		", ".join(clean_locales)])

## --- import (shared by CSV and PO) -----------------------

## Key -> [row_id, field], [] when the key cannot name a
## cell of this table (wrong prefix, wrong segment count).
## Segments were %-escaped by translation_key, so a plain
## split on "." is exact.
static func _resolve_key(key: String, prefix: String) -> Array:
	var segments := key.split(".")
	var parts: Array = []
	for seg in segments:
		parts.append(str(seg).replace("%2E", ".")
			.replace("%25", "%"))
	if prefix != "":
		if parts.size() != 3 or str(parts[0]) != prefix:
			return []
		return [str(parts[1]), str(parts[2])]
	if parts.size() != 2:
		return []
	return [str(parts[0]), str(parts[1])]

## Apply parsed rows ({key, context, form, texts}) to the
## table. Options: key_prefix, create_missing_columns
## (default true), create_missing_rows (default false — a
## key for a deleted row is an orphan, reported, not a
## resurrection), overwrite (default true; false fills blank
## cells only). A blank incoming text never clears a filled
## cell either way.
static func _apply_import(table: DatumTable, rows: Array,
		options: Dictionary, kind: String) -> Dictionary:
	var out := {"ok": false, "error": "", "updated": 0,
		"unchanged": 0, "preserved_blank": 0,
		"kept_existing": 0, "orphans": [],
		"created_columns": [], "created_rows": [],
		"issues": [], "issue_count": 0, "text": ""}
	if table == null:
		return _refuse(out, "Import needs a DatumTable")
	var bad := _check_options(options, ["key_prefix",
		"create_missing_columns", "create_missing_rows",
		"overwrite", "locale", "include_fuzzy"])
	if bad != "":
		return _refuse(out, bad)
	var create_cols_r := _bool_option(options,
		"create_missing_columns", true)
	var create_rows_r := _bool_option(options,
		"create_missing_rows", false)
	var overwrite_r := _bool_option(options, "overwrite", true)
	for r in [create_cols_r, create_rows_r, overwrite_r]:
		if not bool(r[0]):
			return _refuse(out, str(r[1]))
	var create_cols := bool(create_cols_r[1])
	var create_rows := bool(create_rows_r[1])
	var overwrite := bool(overwrite_r[1])
	var prefix_r := _key_prefix(table, options)
	if not bool(prefix_r[0]):
		return _refuse(out, str(prefix_r[1]))
	var prefix := str(prefix_r[1])
	var issues: Array = []
	var orphans: Array = []
	var row_ids := {}
	for rid in table.row_ids():
		row_ids[str(rid)] = true
	var updated := 0
	var unchanged := 0
	var preserved_blank := 0
	var kept_existing := 0
	for row in rows:
		var key := str(row.key)
		var resolved := _resolve_key(key, prefix)
		if resolved.is_empty():
			orphans.append(key)
			issues.append("Key %s does not name a cell of table %s; skipped" % [key, table.table_name])
			continue
		var rid := str(resolved[0])
		var field := str(resolved[1])
		if not row_ids.has(rid):
			if create_rows:
				var add_err := table.add_row(rid)
				if add_err != "":
					orphans.append(key)
					issues.append("Key %s: could not create row %s (%s); skipped" % [key, rid, add_err])
					continue
				row_ids[rid] = true
				(out["created_rows"] as Array).append(rid)
			else:
				orphans.append(key)
				issues.append("Key %s: no row %s in table %s; skipped (create_missing_rows resurrects it)" % [key, rid, table.table_name])
				continue
		# Context first: it is part of the entry's identity,
		# and a blank incoming context never clears one.
		var context := str(row.get("context", ""))
		if context.strip_edges() != "":
			var ctx_col := _ensure_column(table,
				field + "_context", create_cols, out, issues)
			if ctx_col != "":
				var cur_ctx := _cell_text(table, rid, ctx_col)
				if cur_ctx == context:
					unchanged += 1
				elif cur_ctx.strip_edges() != "" and not overwrite:
					kept_existing += 1
				else:
					var ctx_err := table.set_cell(rid, ctx_col, context)
					if ctx_err != "":
						issues.append("Key %s: context not stored (%s)" % [key, ctx_err])
					else:
						updated += 1
		var form := int(row.get("form", 0))
		var texts: Dictionary = row.get("texts", {})
		for loc in texts.keys():
			var incoming := str(texts[loc])
			var wanted := _column_for(field, form, str(loc))
			var actual := _actual_column(table, wanted)
			var current := _cell_text(table, rid, actual) \
				if actual != "" else ""
			if incoming.strip_edges() == "":
				if current.strip_edges() != "":
					preserved_blank += 1
				continue
			if actual == "":
				actual = _ensure_column(table, wanted,
					create_cols, out, issues)
				if actual == "":
					orphans.append(key)
					continue
				current = _cell_text(table, rid, actual)
			if current == incoming:
				unchanged += 1
			elif current.strip_edges() != "" and not overwrite:
				kept_existing += 1
			else:
				var err := table.set_cell(rid, actual, incoming)
				if err != "":
					issues.append("Key %s, %s: not stored (%s)" % [key, actual, err])
				else:
					updated += 1
	out["updated"] = updated
	out["unchanged"] = unchanged
	out["preserved_blank"] = preserved_blank
	out["kept_existing"] = kept_existing
	out["orphans"] = orphans
	var summary := "%s import: %d updated, %d unchanged" % [
		kind, updated, unchanged]
	if preserved_blank > 0:
		summary += ", %d filled %s kept over blank incoming text" % [
			preserved_blank,
			DatumText.plural(preserved_blank, "cell", "cells")]
	if kept_existing > 0:
		summary += ", %d existing %s kept (overwrite off)" % [
			kept_existing,
			DatumText.plural(kept_existing, "cell", "cells")]
	if not (out["created_columns"] as Array).is_empty():
		summary += ", created columns %s" % ", ".join(
			out["created_columns"])
	if not orphans.is_empty():
		summary += ", %d orphan %s" % [orphans.size(),
			DatumText.plural(orphans.size(), "key", "keys")]
	return _finish(out, issues, summary)

## The stored column for a wanted name, creating it as a
## string column when allowed. "" (with an issue named) when
## it cannot exist: creation off, a non-string column already
## owns the name, or add_column refuses the name.
static func _ensure_column(table: DatumTable, wanted: String,
		create: bool, out: Dictionary, issues: Array) -> String:
	var actual := _actual_column(table, wanted)
	if actual != "":
		var type := DatumText._name_text(
			table.get_column(actual).get("type", ""))
		if type != "string":
			issues.append("Column %s is %s, not string; translation not stored there" % [actual, type])
			return ""
		return actual
	if not create:
		issues.append("No column %s and create_missing_columns is off; translation skipped" % wanted)
		return ""
	var err := table.add_column(wanted, "string")
	if err != "":
		issues.append("Could not create column %s (%s); translation skipped" % [wanted, err])
		return ""
	(out["created_columns"] as Array).append(wanted)
	return wanted

## Import a translation CSV (either shape) into the table.
## Same options and report as _apply_import, plus
## {locales, extended} from the file.
static func import_csv(table: DatumTable, text: String,
		options: Dictionary = {}) -> Dictionary:
	var parsed := parse_csv(text)
	if str(parsed.error) != "":
		var out := {"ok": false, "error": str(parsed.error),
			"locales": [], "extended": false, "updated": 0,
			"unchanged": 0, "preserved_blank": 0,
			"kept_existing": 0, "orphans": [],
			"created_columns": [], "created_rows": [],
			"issues": [], "issue_count": 0,
			"text": str(parsed.error)}
		return out
	var out := _apply_import(table, parsed.rows, options, "CSV")
	out["locales"] = parsed.locales
	out["extended"] = bool(parsed.extended)
	if not (parsed.issues as Array).is_empty() \
			and str(out.error) == "":
		# Parse issues (duplicate rows, junk forms) mean part
		# of the file never reached the table: name them in
		# the import report too, not only in parse_csv's.
		var merged: Array = []
		for issue in parsed.issues:
			if not str(issue).begins_with("... and "):
				merged.append(issue)
		for issue in out.issues:
			if not str(issue).begins_with("... and "):
				merged.append(issue)
		var summary := str(out.text).split("; ")[0]
		out = _finish(out, merged, summary)
	return out

## --- PO / POT --------------------------------------------

static func _po_escape(s: String) -> String:
	return s.replace("\\", "\\\\").replace("\"", "\\\"") \
		.replace("\n", "\\n").replace("\r", "\\r") \
		.replace("\t", "\\t")

static func _po_unescape(s: String) -> String:
	var out := ""
	var i := 0
	while i < s.length():
		var ch := s[i]
		if ch == "\\" and i + 1 < s.length():
			var next := s[i + 1]
			match next:
				"n": out += "\n"
				"r": out += "\r"
				"t": out += "\t"
				"\"": out += "\""
				"\\": out += "\\"
				_: out += next
			i += 2
		else:
			out += ch
			i += 1
	return out

## The string literal on a PO line, unescaped, or null when
## the line carries none.
static func _po_literal(line: String) -> Variant:
	var first := line.find("\"")
	var last := line.rfind("\"")
	if first < 0 or last <= first:
		return null
	return _po_unescape(line.substr(first + 1, last - first - 1))

## Parse a PO/POT file. Returns {ok, error, header, language,
## plural_forms {nplurals, expression}, entries, obsolete,
## issues, issue_count, text}. An entry is {key, context,
## plural_key, plural, forms, flags, comments}; the header
## entry (msgid "") becomes header/language/plural_forms and
## is not in entries. Obsolete (#~) entries parse into
## obsolete, never entries. Multiline strings, msgctxt,
## msgid_plural and msgstr[n] are read; previous-msgid (#|)
## lines are ignored.
static func _po_new_entry(is_obsolete: bool) -> Dictionary:
	return {"key": "", "context": "", "plural_key": "",
		"plural": false, "forms": [], "flags": [],
		"comments": [], "obsolete": is_obsolete,
		"has_msgid": false}

## Finish the entry under construction in state {cur, target}:
## header entries fill out, obsolete go to obsolete, live
## entries to entries (first of a duplicate key+context wins).
static func _po_flush(state: Dictionary, out: Dictionary,
		entries: Array, obsolete: Array, seen: Dictionary,
		issues: Array) -> void:
	var cur: Dictionary = state.get("cur", {})
	state["cur"] = {}
	state["target"] = ""
	if cur.is_empty() or not bool(cur.get("has_msgid", false)):
		return
	var entry := cur.duplicate(true)
	entry.erase("has_msgid")
	if bool(entry.get("obsolete", false)):
		obsolete.append(entry)
		return
	if str(entry.key) == "":
		var header := {}
		var forms: Array = entry.forms
		if not forms.is_empty():
			for hline in str(forms[0]).split("\n"):
				var colon := str(hline).find(":")
				if colon > 0:
					header[str(hline).substr(0, colon).strip_edges()] = \
						str(hline).substr(colon + 1).strip_edges()
		out["header"] = header
		out["language"] = DatumTable._canonical_locale(
			str(header.get("Language", "")).strip_edges())
		var nplurals := 0
		var expression := ""
		for part in str(header.get("Plural-Forms", "")).split(";"):
			var piece := str(part).strip_edges()
			if piece.begins_with("nplurals="):
				var num := piece.substr(9).strip_edges()
				nplurals = int(num) if num.is_valid_int() else 0
			elif piece.begins_with("plural="):
				expression = piece.substr(7).strip_edges()
		out["plural_forms"] = {"nplurals": nplurals,
			"expression": expression}
		return
	var id := str(entry.context) + "\n" + str(entry.key)
	if seen.has(id):
		issues.append("Duplicate PO entry for key %s%s; first entry kept" % [str(entry.key),
			"" if str(entry.context) == "" else " (context %s)" % str(entry.context)])
		return
	seen[id] = true
	entries.append(entry)

static func parse_po(text: String) -> Dictionary:
	var out := {"ok": false, "error": "", "header": {},
		"language": "", "plural_forms": {"nplurals": 0,
			"expression": ""},
		"entries": [], "obsolete": [], "issues": [],
		"issue_count": 0, "text": ""}
	var issues: Array = []
	var entries: Array = []
	var obsolete: Array = []
	var seen := {}
	var state := {"cur": {}, "target": ""}
	var body := text.trim_prefix("\ufeff")
	var lines := body.split("\n")
	for i in lines.size():
		var line := str(lines[i]).trim_suffix("\r").strip_edges()
		var is_obsolete := false
		if line.begins_with("#~"):
			is_obsolete = true
			line = line.substr(2).strip_edges()
			if line.begins_with("|") or line == "":
				continue
		if line == "":
			_po_flush(state, out, entries, obsolete, seen, issues)
			continue
		if line.begins_with("#"):
			var cur0: Dictionary = state.cur
			if not cur0.is_empty() \
					and bool(cur0.get("has_msgid", false)):
				_po_flush(state, out, entries, obsolete, seen, issues)
			if (state.cur as Dictionary).is_empty():
				state["cur"] = _po_new_entry(false)
			var cur: Dictionary = state.cur
			if line.begins_with("#."):
				(cur.comments as Array).append(
					line.substr(2).strip_edges())
			elif line.begins_with("#,"):
				for flag in line.substr(2).split(","):
					var f := str(flag).strip_edges()
					if f != "":
						(cur.flags as Array).append(f)
			continue
		var directive := ""
		var rest := line
		for word in ["msgctxt", "msgid_plural", "msgid", "msgstr"]:
			if line == word or line.begins_with(word + " ") \
					or line.begins_with(word + "["):
				directive = word
				rest = line.substr(word.length()).strip_edges()
				break
		if directive == "" and not line.begins_with("\""):
			issues.append("Line %d: not PO syntax, ignored: %s" % [
				i + 1, DatumText._bounded_text(line)])
			continue
		var cur1: Dictionary = state.cur
		if directive in ["msgctxt", "msgid"] \
				and not cur1.is_empty() \
				and bool(cur1.get("has_msgid", false)):
			_po_flush(state, out, entries, obsolete, seen, issues)
		elif is_obsolete and not cur1.is_empty() \
				and not bool(cur1.get("obsolete", false)) \
				and bool(cur1.get("has_msgid", false)):
			_po_flush(state, out, entries, obsolete, seen, issues)
		if (state.cur as Dictionary).is_empty():
			state["cur"] = _po_new_entry(is_obsolete)
		elif is_obsolete:
			(state.cur as Dictionary)["obsolete"] = true
		var cur: Dictionary = state.cur
		var form_index := 0
		if directive == "msgstr" and rest.begins_with("["):
			var close := rest.find("]")
			var num := rest.substr(1, close - 1) if close > 1 else ""
			if not num.is_valid_int() or int(num) < 0:
				issues.append("Line %d: bad msgstr index '%s'; entry kept as form 0" % [i + 1, num])
			else:
				form_index = int(num)
			if close >= 0:
				rest = rest.substr(close + 1).strip_edges()
		var literal = _po_literal(rest if directive != "" else line)
		if literal == null:
			issues.append("Line %d: missing string literal, ignored: %s" % [
				i + 1, DatumText._bounded_text(line)])
			continue
		var value := str(literal)
		match directive:
			"msgctxt":
				cur["context"] = value
				state["target"] = "context"
			"msgid":
				cur["key"] = value
				cur["has_msgid"] = true
				state["target"] = "key"
			"msgid_plural":
				cur["plural_key"] = value
				cur["plural"] = true
				state["target"] = "plural_key"
			"msgstr":
				var forms: Array = cur.forms
				while forms.size() <= form_index:
					forms.append("")
				forms[form_index] = value
				cur["forms"] = forms
				state["target"] = "form:" + str(form_index)
			"":
				var target := str(state.target)
				if target == "context":
					cur["context"] = str(cur.context) + value
				elif target == "key":
					cur["key"] = str(cur.key) + value
				elif target == "plural_key":
					cur["plural_key"] = str(cur.plural_key) + value
				elif target.begins_with("form:"):
					var at := int(target.substr(5))
					var forms2: Array = cur.forms
					while forms2.size() <= at:
						forms2.append("")
					forms2[at] = str(forms2[at]) + value
					cur["forms"] = forms2
				else:
					issues.append("Line %d: string with no directive, ignored" % (i + 1))
	_po_flush(state, out, entries, obsolete, seen, issues)
	out["entries"] = entries
	out["obsolete"] = obsolete
	return _finish(out, issues, "%d %s, %d obsolete" % [
		entries.size(),
		DatumText.plural(entries.size(), "entry", "entries"),
		obsolete.size()])


static func _po_block(key: String, context: String,
		plural: bool, forms: Array, comments: Array,
		reference: String, obsolete: bool) -> String:
	var lines: Array = []
	if not obsolete:
		for comment in comments:
			for piece in str(comment).split("\n"):
				lines.append("#. " + str(piece)
					if str(piece) != "" else "#.")
		if reference != "":
			lines.append("#: " + reference)
	var mark := "#~ " if obsolete else ""
	if context != "":
		lines.append(mark + "msgctxt \"" + _po_escape(context) + "\"")
	lines.append(mark + "msgid \"" + _po_escape(key) + "\"")
	if plural:
		lines.append(mark + "msgid_plural \""
			+ _po_escape(key + PLURAL_SUFFIX) + "\"")
		var count := maxi(forms.size(), 1)
		for n in count:
			lines.append(mark + "msgstr[%d] \"%s\"" % [n,
				_po_escape(str(forms[n]) if n < forms.size() else "")])
	else:
		lines.append(mark + "msgstr \""
			+ _po_escape(str(forms[0]) if not forms.is_empty() else "")
			+ "\"")
	return "\n".join(lines)

static func _po_header(table_name: String, locale: String,
		pot: bool, options: Dictionary) -> String:
	var fields: Array = []
	fields.append("Project-Id-Version: Datum %s" % table_name)
	var creation := str(options.get("creation_date", ""))
	var revision := str(options.get("revision_date", ""))
	if creation != "":
		fields.append("POT-Creation-Date: " + creation)
	if revision != "":
		fields.append("PO-Revision-Date: " + revision)
	fields.append("Language: " + ("" if pot else locale))
	fields.append("MIME-Version: 1.0")
	fields.append("Content-Type: text/plain; charset=UTF-8")
	fields.append("Content-Transfer-Encoding: 8bit")
	if pot:
		fields.append("Plural-Forms: nplurals=INTEGER; plural=EXPRESSION;")
	else:
		fields.append("Plural-Forms: "
			+ str(plural_forms_for(locale).header))
	fields.append("X-Generator: Datum")
	var escaped := ""
	for f in fields:
		escaped += _po_escape(str(f)) + "\\n"
	return "msgid \"\"\nmsgstr \"" + escaped + "\""

## Export one locale as a PO file. Options: source_locale
## (default English when the table has it, else the locale),
## key_prefix, include_empty, existing_text (previous PO to
## preserve from: blank cells filled, vanished entries kept
## as obsolete #~), creation_date/revision_date (written to
## the header verbatim when given; omitted otherwise so the
## output is deterministic). Returns the entries report
## plus {text, locale, filled_from_existing,
## preserved_obsolete}.
static func export_po(table: DatumTable, locale: String,
		options: Dictionary = {}) -> Dictionary:
	return _export_po(table, locale, options, false)

## Export the POT template: every entry with empty msgstr,
## no Language, placeholder Plural-Forms. A plural entry
## carries msgstr[0]/msgstr[1] as gettext templates do; the
## real form count arrives with each locale's PO. Options
## as export_po minus the locale (source_locale defaults to
## English when present, else the first locale column found
## is required — pass source_locale for a table with no
## English).
static func export_pot(table: DatumTable,
		options: Dictionary = {}) -> Dictionary:
	var source := str(options.get("source_locale", ""))
	if source == "" and table != null:
		source = _detect_source(table, "")
		if source == "":
			source = "en"
	return _export_po(table, source, options, true)

static func _export_po(table: DatumTable, locale: String,
		options: Dictionary, pot: bool) -> Dictionary:
	var out := {"ok": false, "error": "", "text": "",
		"locale": "", "filled_from_existing": 0,
		"preserved_obsolete": 0, "issues": [],
		"issue_count": 0}
	var bad := _check_options(options, ["source_locale",
		"key_prefix", "include_empty", "existing_text",
		"creation_date", "revision_date"])
	if bad != "":
		return _refuse(out, bad)
	if table == null:
		return _refuse(out, "PO export needs a DatumTable")
	var canon := DatumTable._canonical_locale(locale.strip_edges())
	if canon == "":
		return _refuse(out, "PO export needs a locale")
	out["locale"] = canon
	var existing_r := _string_option(options, "existing_text", "")
	if not bool(existing_r[0]):
		return _refuse(out, str(existing_r[1]))
	var source := str(options.get("source_locale", ""))
	if source == "":
		source = _detect_source(table, canon)
	var sub := {"source_locale": source}
	for k in ["key_prefix", "include_empty"]:
		if options.has(k):
			sub[k] = options[k]
	var locales: Array = [canon] if pot or source == canon \
		else [source, canon]
	var report := entries_from_table(table, locales, sub)
	for k in report.keys():
		if k not in ["text"]:
			out[k] = report[k]
	out["locale"] = canon
	if str(report.error) != "":
		out["ok"] = false
		out["error"] = str(report.error)
		out["text"] = str(report.error)
		return out
	var issues: Array = []
	for issue in report.issues:
		if not str(issue).begins_with("... and "):
			issues.append(issue)
	var entries: Array = (report.entries as Array).duplicate(true)
	var filled := 0
	var preserved: Array = []
	var existing_text := str(existing_r[1])
	if existing_text.strip_edges() != "":
		var old := parse_po(existing_text)
		var by_id := {}
		for e in entries:
			by_id[str(e.context) + "\n" + str(e.key)] = e
		var matched := {}
		for old_entry in (old.entries as Array) + (old.obsolete as Array):
			var id := str(old_entry.context) + "\n" + str(old_entry.key)
			if not by_id.has(id):
				if _po_has_text(old_entry):
					preserved.append(old_entry)
				continue
			matched[id] = true
			if pot:
				continue
			var e: Dictionary = by_id[id]
			var texts: Array = (e.forms as Dictionary).get(canon, [])
			var old_forms: Array = old_entry.forms
			for form in old_forms.size():
				if str(old_forms[form]).strip_edges() == "":
					continue
				while texts.size() <= form:
					texts.append("")
				if str(texts[form]).strip_edges() == "":
					texts[form] = str(old_forms[form])
					filled += 1
			(e.forms as Dictionary)[canon] = texts
			# The table entry lost its plural columns but the
			# old file still holds plural forms: keep them as
			# an obsolete copy rather than dropping the work.
			if not bool(e.plural) and old_forms.size() > 1:
				var extra := false
				for form in range(1, old_forms.size()):
					if str(old_forms[form]).strip_edges() != "":
						extra = true
				if extra:
					preserved.append(old_entry)
	out["filled_from_existing"] = filled
	out["preserved_obsolete"] = preserved.size()
	var blocks: Array = [_po_header(table.table_name, canon,
		pot, options)]
	for e in entries:
		var comments: Array = []
		if str(e.source) != "":
			comments.append("Source (%s): %s" % [
				str(report.source_locale), str(e.source)])
		if bool(e.plural) and str(e.source_plural) != "":
			comments.append("Source plural (%s): %s" % [
				str(report.source_locale), str(e.source_plural)])
		var forms: Array = []
		if pot:
			forms = ["", ""] if bool(e.plural) else [""]
		else:
			var texts: Array = (e.forms as Dictionary).get(canon, [])
			var count := texts.size()
			if bool(e.plural):
				count = maxi(count, nplurals_for(canon))
			count = maxi(count, 1)
			for form in count:
				forms.append(str(texts[form])
					if form < texts.size() else "")
		blocks.append(_po_block(str(e.key), str(e.context),
			bool(e.plural), forms, comments,
			"%s.%s" % [str(e.row), str(e.field)], false))
	for old_entry in preserved:
		blocks.append(_po_block(str(old_entry.key),
			str(old_entry.context), bool(old_entry.plural),
			old_entry.forms, [], "", true))
	var kind := "POT" if pot else "PO " + canon
	var summary := "%s: %d %s" % [kind, entries.size(),
		DatumText.plural(entries.size(), "entry", "entries")]
	if filled > 0:
		summary += "; %d blank %s filled from the existing file" % [
			filled, DatumText.plural(filled, "cell", "cells")]
	if preserved.size() > 0:
		summary += "; %d old %s preserved as obsolete" % [
			preserved.size(),
			DatumText.plural(preserved.size(), "entry", "entries")]
	var done := _finish(out, issues, summary)
	done["text"] = "\n\n".join(blocks) + "\n"
	done["summary"] = summary
	return done

static func _po_has_text(entry: Dictionary) -> bool:
	for form in entry.forms:
		if str(form).strip_edges() != "":
			return true
	return false

## Import a PO file into the table. The locale comes from
## options.locale or the file's Language header; a POT (no
## Language) is refused by name. Options as _apply_import
## plus include_fuzzy (default false: fuzzy entries are the
## translator's "check me" pile and stay out until a human
## clears the flag). Report adds {locale, skipped_fuzzy,
## ignored_obsolete}.
static func import_po(table: DatumTable, text: String,
		options: Dictionary = {}) -> Dictionary:
	var out := {"ok": false, "error": "", "locale": "",
		"skipped_fuzzy": 0, "ignored_obsolete": 0,
		"updated": 0, "unchanged": 0, "preserved_blank": 0,
		"kept_existing": 0, "orphans": [],
		"created_columns": [], "created_rows": [],
		"issues": [], "issue_count": 0, "text": ""}
	var bad := _check_options(options, ["key_prefix",
		"create_missing_columns", "create_missing_rows",
		"overwrite", "locale", "include_fuzzy"])
	if bad != "":
		return _refuse(out, bad)
	var fuzzy_r := _bool_option(options, "include_fuzzy", false)
	if not bool(fuzzy_r[0]):
		return _refuse(out, str(fuzzy_r[1]))
	var parsed := parse_po(text)
	var locale := DatumTable._canonical_locale(
		str(options.get("locale", "")).strip_edges())
	if locale == "":
		locale = str(parsed.language)
	if locale == "":
		return _refuse(out,
			"PO file has no Language header (a POT template?); pass options.locale to import it as that locale")
	out["locale"] = locale
	out["ignored_obsolete"] = (parsed.obsolete as Array).size()
	var rows: Array = []
	var skipped_fuzzy := 0
	for entry in parsed.entries:
		if "fuzzy" in (entry.flags as Array) \
				and not bool(fuzzy_r[1]):
			skipped_fuzzy += 1
			continue
		var forms: Array = entry.forms
		if forms.is_empty():
			forms = [""]
		for form in forms.size():
			rows.append({"key": str(entry.key),
				"context": str(entry.context), "form": form,
				"texts": {locale: str(forms[form])}})
	out["skipped_fuzzy"] = skipped_fuzzy
	var applied := _apply_import(table, rows, options, "PO")
	for k in applied.keys():
		out[k] = applied[k]
	out["locale"] = locale
	out["skipped_fuzzy"] = skipped_fuzzy
	out["ignored_obsolete"] = (parsed.obsolete as Array).size()
	if str(out.error) == "" and (
			not (parsed.issues as Array).is_empty()
			or skipped_fuzzy > 0):
		var merged: Array = []
		for issue in parsed.issues:
			if not str(issue).begins_with("... and "):
				merged.append(issue)
		for issue in applied.issues:
			if not str(issue).begins_with("... and "):
				merged.append(issue)
		if skipped_fuzzy > 0:
			merged.append("%d fuzzy %s skipped; clear the flag or pass include_fuzzy" % [
				skipped_fuzzy,
				DatumText.plural(skipped_fuzzy, "entry", "entries")])
		var summary := str(applied.text).split("; ")[0]
		out = _finish(out, merged, summary)
	return out

## --- file wrappers ---------------------------------------
## Text in/out above is the real API (testable, editor- and
## runtime-safe); these only move it to disk. Writes go to a
## sibling temp file renamed over the target, like every
## save in the core, so a crash mid-write cannot leave a
## truncated PO a translator then works from.

static func _write_text(path: String, text: String) -> String:
	var clean := DatumText._clean_path(path)
	if clean == "":
		return "No file path given"
	var dir := clean.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		var mk := DirAccess.make_dir_recursive_absolute(dir)
		if mk != OK:
			return "Could not create directory %s (error %d)" % [dir, mk]
	var tmp := clean + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return "Could not write %s (error %d)" % [
			tmp, FileAccess.get_open_error()]
	f.store_string(text)
	f.close()
	var renamed := DirAccess.rename_absolute(tmp, clean)
	if renamed != OK:
		DirAccess.remove_absolute(tmp)
		return "Could not move %s to %s (error %d)" % [
			tmp, clean, renamed]
	return ""

static func _read_text(path: String) -> Array:
	var clean := DatumText._clean_path(path)
	if clean == "" or not FileAccess.file_exists(clean):
		return [false, "File not found: " + path]
	var f := FileAccess.open(clean, FileAccess.READ)
	if f == null:
		return [false, "Could not read %s (error %d)" % [
			clean, FileAccess.get_open_error()]]
	var text := f.get_as_text()
	f.close()
	return [true, text]

static func export_csv_file(table: DatumTable, path: String,
		locales: Array, options: Dictionary = {}) -> Dictionary:
	var out := export_csv(table, locales, options)
	out["path"] = DatumText._clean_path(path)
	if str(out.error) != "":
		return out
	var err := _write_text(path, str(out.text))
	if err != "":
		out["ok"] = false
		out["error"] = err
		out["summary"] = err
	return out

static func export_po_file(table: DatumTable, path: String,
		locale: String, options: Dictionary = {}) -> Dictionary:
	var out := export_po(table, locale, options)
	out["path"] = DatumText._clean_path(path)
	if str(out.error) != "":
		return out
	var err := _write_text(path, str(out.text))
	if err != "":
		out["ok"] = false
		out["error"] = err
		out["summary"] = err
	return out

static func export_pot_file(table: DatumTable, path: String,
		options: Dictionary = {}) -> Dictionary:
	var out := export_pot(table, options)
	out["path"] = DatumText._clean_path(path)
	if str(out.error) != "":
		return out
	var err := _write_text(path, str(out.text))
	if err != "":
		out["ok"] = false
		out["error"] = err
		out["summary"] = err
	return out

static func import_csv_file(table: DatumTable, path: String,
		options: Dictionary = {}) -> Dictionary:
	var read := _read_text(path)
	if not bool(read[0]):
		return {"ok": false, "error": str(read[1]),
			"path": DatumText._clean_path(path),
			"issues": [], "issue_count": 0,
			"text": str(read[1])}
	var out := import_csv(table, str(read[1]), options)
	out["path"] = DatumText._clean_path(path)
	return out

static func import_po_file(table: DatumTable, path: String,
		options: Dictionary = {}) -> Dictionary:
	var read := _read_text(path)
	if not bool(read[0]):
		return {"ok": false, "error": str(read[1]),
			"path": DatumText._clean_path(path),
			"issues": [], "issue_count": 0,
			"text": str(read[1])}
	var out := import_po(table, str(read[1]), options)
	out["path"] = DatumText._clean_path(path)
	return out
