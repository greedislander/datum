#nullable enable
// Datum C# wrapper.
//
// The addon itself is GDScript (datum_table.gd / datum_runtime.gd);
// GDScript global classes are not C# types, so this wrapper
// loads the runtime script once and forwards each call through
// GodotObject.Call. Method names and semantics mirror the
// GDScript Datum API (snake_case -> PascalCase):
// reads return empty/false/the fallback for a missing table,
// mutators return "" on success or an error message, and
// nothing is saved until SaveTable. See docs/api-reference.md
// for the full contract of each underlying call.
//
// Setup: copy this file into your (mono/.NET) Godot project —
// anywhere, e.g. res://addons/datum/csharp/Datum.cs —
// and keep the GDScript addon at res://addons/datum/. If
// you moved the addon, set Datum.ScriptPath before the
// first call.
//
//   using Datum;
//   var sword = Datum.Row("res://data/weapons.tres", "sword");
//   long damage = Datum.CellInt(
//       "res://data/weapons.tres", "sword", "damage");
//   string err = Datum.SetCell(
//       "res://data/weapons.tres", "sword", "damage", 15);
//   if (err == "") Datum.SaveTable("res://data/weapons.tres");
//
// Rows come back as Godot.Collections.Dictionary (column name
// -> Variant, plus "id"); row lists as Godot.Collections.Array
// of those dictionaries. Typed cell helpers (CellInt and
// friends) convert or return your fallback instead of throwing
// on a missing row/column.

using System;
using Godot;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;

namespace Datum;

/// <summary>Static C# facade over the GDScript Datum runtime.</summary>
public static class Datum
{
    private static readonly object Gate = new();
    private static GodotObject? _runtime;
    private static GodotObject? _xlsx;
    private static GodotObject? _relationships;
    // Captured on the first load: changing ScriptPath after
    // that used to split the doors across two addon folders
    // (cached runtime from the old one, xlsx/relationships
    // freshly loaded from the new one). Set ScriptPath before
    // the first call, as documented; later changes are inert
    // for every door alike.
    private static string? _scriptDir;
    private static string? _runtimeFile;

    /// <summary>
    /// Path of datum_runtime.gd. Set before the first call if the
    /// addon does not live at res://addons/datum/.
    /// </summary>
    public static string ScriptPath { get; set; } =
        "res://addons/datum/datum_runtime.gd";

    // fileName null loads the runtime script itself (the file
    // ScriptPath names, captured with its folder on first load).
    private static GodotObject LoadScriptObject(string? fileName)
    {
        if (_scriptDir == null)
        {
            if (string.IsNullOrWhiteSpace(ScriptPath)
                || ScriptPath.GetFile() == "")
            {
                throw new InvalidOperationException(
                    "Datum: Datum.ScriptPath must name the " +
                    "datum_runtime.gd file, e.g. " +
                    "\"res://addons/datum/datum_runtime.gd\".");
            }
            _scriptDir = ScriptPath.GetBaseDir();
            _runtimeFile = ScriptPath.GetFile();
        }
        string dir = _scriptDir;
        string file = fileName ?? _runtimeFile!;
        string path = dir == "" ? file : dir + "/" + file;
        var script = GD.Load<Script>(path);
        if (script == null)
        {
            throw new InvalidOperationException(
                $"Datum: could not load {path}. Is the GDScript " +
                "addon installed there? Set Datum.ScriptPath " +
                "if you moved it.");
        }
        // The runtime is all static funcs; an instance is the
        // handle Call needs, and static calls work through it.
        // (GDScript's new() is reached through Call from C#.)
        return script.Call("new").AsGodotObject();
    }

    private static GodotObject Runtime()
    {
        lock (Gate)
        {
            return _runtime ??= LoadScriptObject(null);
        }
    }

    private static GodotObject Xlsx()
    {
        lock (Gate)
        {
            return _xlsx ??= LoadScriptObject("datum_xlsx.gd");
        }
    }

    private static GodotObject Relationships()
    {
        lock (Gate)
        {
            return _relationships ??=
                LoadScriptObject("datum_relationships.gd");
        }
    }

    private static Variant Call(string method,
        params Variant[] args) =>
        Runtime().Call(method, args);

    private static GDictionary Dict(Variant v) =>
        v.VariantType == Variant.Type.Dictionary
            ? v.AsGodotDictionary()
            : new GDictionary();

    private static GArray Arr(Variant v) =>
        v.VariantType == Variant.Type.Array
            ? v.AsGodotArray()
            : new GArray();

    // Null-tolerant: null becomes [], so the GDScript door
    // answers with its named error instead of this wrapper
    // throwing. Shared with DatumHandle below.
    internal static GArray StringArray(string[]? values)
    {
        var array = new GArray();
        if (values != null)
        {
            foreach (string value in values)
            {
                array.Add(value);
            }
        }
        return array;
    }

    // ------------------------------------------------------ tables

    /// <summary>The cached DatumTable resource, or null.</summary>
    public static Resource? Table(string path)
    {
        Variant v = Call("table", path);
        return v.VariantType == Variant.Type.Object
            ? v.AsGodotObject() as Resource
            : null;
    }

    /// <summary>Drop the cached copy and load the file again.</summary>
    public static Resource? ReloadTable(string path)
    {
        Variant v = Call("reload_table", path);
        return v.VariantType == Variant.Type.Object
            ? v.AsGodotObject() as Resource
            : null;
    }

    /// <summary>Write the cached table back to its file.
    /// "" on success, else the error.</summary>
    public static string SaveTable(string path) =>
        Call("save_table", path).AsString();

    /// <summary>Forget every cached table (next read reloads).</summary>
    public static void ClearCache() => Call("clear_cache");

    // -------------------------------------------------------- rows

    /// <summary>One row as a dictionary ({} when missing).</summary>
    public static GDictionary Row(string path, string rowId) =>
        Dict(Call("row", path, rowId));

    /// <summary>Every row, in table order.</summary>
    public static GArray Rows(string path) =>
        Arr(Call("rows", path));

    public static GArray RowIds(string path) =>
        Arr(Call("row_ids", path));

    public static bool HasRow(string path, string rowId) =>
        Call("has_row", path, rowId).AsBool();

    public static int RowCount(string path) =>
        (int)Call("row_count", path).AsInt64();

    public static int ColumnCount(string path) =>
        (int)Call("column_count", path).AsInt64();

    public static GArray ColumnNames(string path) =>
        Arr(Call("column_names", path));

    /// <summary>One column's schema dictionary (a copy).</summary>
    public static GDictionary GetColumn(string path,
        string column) => Dict(Call("get_column", path, column));

    public static bool HasColumn(string path, string column) =>
        Call("has_column", path, column).AsBool();

    // ------------------------------------------------------- cells

    /// <summary>One cell, or fallback when row/column is missing.</summary>
    public static Variant Cell(string path, string rowId,
        string column, Variant fallback = default) =>
        Call("cell", path, rowId, column, fallback);

    /// <summary>Cell as long; fallback when missing or not numeric.</summary>
    public static long CellInt(string path, string rowId,
        string column, long fallback = 0)
    {
        Variant v = Cell(path, rowId, column);
        if (v.VariantType == Variant.Type.Int)
            return v.AsInt64();
        if (v.VariantType == Variant.Type.Float)
        {
            // A draft float cell past int64 (or NaN/inf) cast
            // straight to long saturates silently; that is not
            // the cell's value, so read it as not numeric.
            double d = v.AsDouble();
            return double.IsFinite(d)
                && d >= -9223372036854775808.0
                && d < 9223372036854775808.0
                ? (long)d
                : fallback;
        }
        return fallback;
    }

    /// <summary>Cell as double; fallback when missing or not numeric.</summary>
    public static double CellFloat(string path, string rowId,
        string column, double fallback = 0.0)
    {
        Variant v = Cell(path, rowId, column);
        return v.VariantType switch
        {
            Variant.Type.Int => v.AsInt64(),
            Variant.Type.Float => v.AsDouble(),
            _ => fallback,
        };
    }

    /// <summary>Cell as string; fallback when missing.</summary>
    public static string CellString(string path, string rowId,
        string column, string fallback = "")
    {
        Variant v = Cell(path, rowId, column);
        return v.VariantType switch
        {
            Variant.Type.String => v.AsString(),
            Variant.Type.StringName => v.AsStringName().ToString(),
            Variant.Type.Nil => fallback,
            _ => v.ToString(),
        };
    }

    /// <summary>Cell as bool; fallback when missing or not a bool.</summary>
    public static bool CellBool(string path, string rowId,
        string column, bool fallback = false)
    {
        Variant v = Cell(path, rowId, column);
        return v.VariantType == Variant.Type.Bool
            ? v.AsBool()
            : fallback;
    }

    /// <summary>An array cell as a Godot array ([] when missing).</summary>
    public static GArray ArrayValue(string path, string rowId,
        string column) =>
        Arr(Call("array_value", path, rowId, column));

    /// <summary>The resource a texture/scene/resource cell
    /// points at, or null.</summary>
    public static Resource? ResourceValue(string path,
        string rowId, string column)
    {
        Variant v = Call("resource_value", path, rowId, column);
        return v.VariantType == Variant.Type.Object
            ? v.AsGodotObject() as Resource
            : null;
    }

    public static bool HasElement(string path, string rowId,
        string column, Variant value) =>
        Call("has_element", path, rowId, column, value).AsBool();

    /// <summary>Roll a random_range cell (NaN when missing).</summary>
    public static double RollRange(string path, string rowId,
        string column, RandomNumberGenerator? rng = null) =>
        Call("roll_range", path, rowId, column,
            rng == null ? new Variant() : Variant.From(rng))
            .AsDouble();

    // -------------------------------------------------------- refs

    /// <summary>The row a ref cell points at ({} when empty).</summary>
    public static GDictionary ResolveRef(string path,
        string rowId, string column) =>
        Dict(Call("resolve_ref", path, rowId, column));

    /// <summary>Row ids a ref column may point at.</summary>
    public static GArray RefIds(string path, string column) =>
        Arr(Call("ref_ids", path, column));

    // ------------------------------------------------------ search

    public static GArray FindRows(string path, string column,
        Variant value) =>
        Arr(Call("find_rows", path, column, value));

    public static GDictionary FindFirst(string path,
        string column, Variant value) =>
        Dict(Call("find_first", path, column, value));

    public static int CountRows(string path, string column,
        Variant value) =>
        (int)Call("count_rows", path, column, value).AsInt64();

    /// <summary>ANDed conditions, each a dictionary like
    /// {column="damage", op="gte", value=10}. Returns
    /// {ok, error, rows}.</summary>
    public static GDictionary QueryRows(string path,
        GArray conditions) =>
        Dict(Call("query_rows", path, conditions));

    public static GArray SortedRows(string path, string column,
        bool ascending = true) =>
        Arr(Call("sorted_rows", path, column, ascending));

    /// <summary>Rows whose dictionary passes predicate(row).</summary>
    public static GArray FilterRows(string path,
        Callable predicate) =>
        Arr(Call("filter_rows", path, predicate));

    public static GDictionary GroupRows(string path,
        string column) => Dict(Call("group_rows", path, column));

    public static GDictionary ColumnStats(string path,
        string column) =>
        Dict(Call("column_stats", path, column));

    // ------------------------------------------------------ random



    public static GDictionary PickRandom(string path,
        RandomNumberGenerator? rng = null) =>
        Dict(Call("pick_random", path,
            rng == null ? new Variant() : Variant.From(rng)));


    // -------------------------------------------------- validation

    /// <summary>Validation issues ([] = valid).</summary>
    public static GArray Validate(string path) =>
        Arr(Call("validate", path));

    public static GDictionary ValidationReport(string path) =>
        Dict(Call("validation_report", path));

    public static GArray InvalidRowIds(string path) =>
        Arr(Call("invalid_row_ids", path));

    /// <summary>Validate every table in a folder (CI report).</summary>
    public static GDictionary ValidateFolder(string folder,
        bool recursive = true, string[]? locales = null) =>
        Dict(Call("validate_folder", folder, recursive,
            StringArray(locales)));

    // ---------------------------------------------------- mutation
    // Mutators change the cached table only; SaveTable persists,
    // ReloadTable discards. "" means success.

    public static string SetCell(string path, string rowId,
        string column, Variant value) =>
        Call("set_cell", path, rowId, column, value).AsString();

    public static string AddRow(string path, string rowId,
        GDictionary? values = null) =>
        Call("add_row", path, rowId,
            values ?? new GDictionary()).AsString();

    public static string RemoveRow(string path, string rowId) =>
        Call("remove_row", path, rowId).AsString();

    public static string RemoveRows(string path,
        string[] rowIds) =>
        Call("remove_rows", path, StringArray(rowIds)).AsString();

    public static string RenameRow(string path, string oldId,
        string newId) =>
        Call("rename_row", path, oldId, newId).AsString();

    /// <summary>Rename a row and rewrite ref cells pointing at
    /// it in this table and each referrer table path.</summary>
    public static GDictionary RenameRowEverywhere(string path,
        string oldId, string newId, string[]? referrers = null) =>
        Dict(Call("rename_row_everywhere", path, oldId, newId,
            StringArray(referrers)));

    public static string DuplicateRow(string path, string rowId) =>
        Call("duplicate_row", path, rowId).AsString();

    public static string AddColumn(string path, string column,
        string type = "string", bool required = false,
        GArray? options = null, string elementType = "string",
        string refTable = "", bool uniqueRows = false,
        string category = "", string innerType = "",
        GArray? fields = null, string displayName = "") =>
        Call("add_column", path, column, type, required,
            options ?? new GArray(), elementType, refTable,
            uniqueRows, category, innerType,
            fields ?? new GArray(), displayName).AsString();

    public static string RenameColumn(string path,
        string oldName, string newName) =>
        Call("rename_column", path, oldName, newName).AsString();

    public static string RemoveColumn(string path,
        string column) =>
        Call("remove_column", path, column).AsString();

    public static string FillColumn(string path, string column,
        Variant value) =>
        Call("fill_column", path, column, value).AsString();

    public static string SortRowsBy(string path, string column,
        bool ascending = true) =>
        Call("sort_rows_by", path, column, ascending).AsString();

    // ---------------------------------------------- import / export

    /// <summary>CSV text (schema line included by default).</summary>
    public static string ToCsv(string path,
        bool includeSchema = true, string[]? columns = null) =>
        Call("to_csv", path, includeSchema,
            columns == null ? new Variant()
                : Variant.From(StringArray(columns))).AsString();

    public static string ToJson(string path,
        string[]? columns = null) =>
        Call("to_json", path,
            columns == null ? new Variant()
                : Variant.From(StringArray(columns))).AsString();

    public static GDictionary ToCsvReport(string path,
        bool includeSchema = true, string[]? columns = null) =>
        Dict(Call("to_csv_report", path, includeSchema,
            columns == null ? new Variant()
                : Variant.From(StringArray(columns))));

    public static GDictionary ToJsonReport(string path,
        string[]? columns = null) =>
        Dict(Call("to_json_report", path,
            columns == null ? new Variant()
                : Variant.From(StringArray(columns))));

    /// <summary>Merge CSV text into the cached table by row id.
    /// Returns {ok, error, added, updated, …}.</summary>
    public static GDictionary MergeCsv(string path, string text) =>
        Dict(Call("merge_csv", path, text));

    public static GDictionary MergeJson(string path, string text) =>
        Dict(Call("merge_json", path, text));

    /// <summary>Export a table to .xlsx (typed cells + hidden
    /// schema sheet). Returns {ok, error, issues, …}.</summary>
    public static GDictionary ExportXlsx(string tablePath,
        string xlsxPath, bool includeSchema = true)
    {
        Resource? table = Table(tablePath);
        if (table == null)
        {
            return new GDictionary
            {
                ["ok"] = false,
                ["error"] = "No such table: " + tablePath,
            };
        }
        var options = new GDictionary
        {
            ["include_schema"] = includeSchema,
        };
        return Dict(Xlsx().Call("export_table", table, xlsxPath,
            options));
    }

    /// <summary>Import an .xlsx file. Returns {ok, error,
    /// table (Resource), issues, sheet, inferred, …}; save the
    /// table yourself with ResourceSaver if you keep it.</summary>
    public static GDictionary ImportXlsx(string xlsxPath,
        string tableName = "Imported") =>
        Dict(Xlsx().Call("import_file", xlsxPath, tableName));

    /// <summary>Relationship graph over a folder of tables:
    /// {nodes, edges, cycles, …} (see datum_relationships.gd).</summary>
    public static GDictionary RelationshipGraph(string folder,
        bool recursive = true)
    {
        var options = new GDictionary
        {
            ["recursive"] = recursive,
        };
        return Dict(Relationships().Call("scan_folder", folder,
            options));
    }

    public static string RelationshipsText(GDictionary graph) =>
        Relationships().Call("to_text", graph).AsString();

    public static string RelationshipsMermaid(
        GDictionary graph) =>
        Relationships().Call("to_mermaid", graph).AsString();

    // ------------------------------------------- display aliases
    // A column may carry a human label in any language/script
    // (e.g. an Arabic header for "damage"); the identifier
    // stays the key everywhere in code.

    /// <summary>The label to show: alias when set, else the
    /// column name ("" for an unknown column).</summary>
    public static string ColumnDisplayName(string path,
        string column) =>
        Call("column_display_name", path, column).AsString();

    /// <summary>The raw alias only ("" when none).</summary>
    public static string ColumnDisplayAlias(string path,
        string column) =>
        Call("column_display_alias", path, column).AsString();

    /// <summary>Column name -> display label, every column.</summary>
    public static GDictionary ColumnDisplayNames(string path) =>
        Dict(Call("column_display_names", path));

    /// <summary>Column whose name or alias equals label.</summary>
    public static string ColumnForDisplayName(string path,
        string label) =>
        Call("column_for_display_name", path, label).AsString();

    /// <summary>Set (or, with "", clear) a column's display
    /// alias. Cached table only; SaveTable persists.</summary>
    public static string SetColumnDisplayName(string path,
        string column, string displayName) =>
        Call("set_column_display_name", path, column,
            displayName).AsString();

    public static GArray Categories(string path) =>
        Arr(Call("categories", path));

    public static string ColumnCategory(string path,
        string column) =>
        Call("column_category", path, column).AsString();

    public static GArray ColumnsInCategory(string path,
        string category) =>
        Arr(Call("columns_in_category", path, category));

    public static string SetColumnCategory(string path,
        string column, string category) =>
        Call("set_column_category", path, column, category)
            .AsString();

    // ------------------------------ localization / TranslationServer
    // String columns named <field>_<locale> (name_en, name_ar)
    // export to Godot Translation resources.

    /// <summary>Message key for one localized cell:
    /// "&lt;keyPrefix&gt;.&lt;rowId&gt;.&lt;field&gt;".</summary>
    public static string TranslationKey(string path,
        string rowId, string field,
        string? keyPrefix = null) =>
        Call("translation_key", path, rowId, field,
            keyPrefix == null ? new Variant()
                : Variant.From(keyPrefix)).AsString();

    /// <summary>Build one Translation per locale; report
    /// {ok, error, translations, messages, missing, …}.
    /// Nothing is registered.</summary>
    public static GDictionary ToTranslations(string path,
        string[] locales, GDictionary? options = null) =>
        Dict(Call("to_translations", path,
            StringArray(locales), options ?? new GDictionary()));

    /// <summary>ToTranslations plus
    /// TranslationServer.AddTranslation per locale, so
    /// TranslationServer.Translate(key) resolves in game.</summary>
    public static GDictionary RegisterTranslations(string path,
        string[] locales, GDictionary? options = null) =>
        Dict(Call("register_translations", path,
            StringArray(locales), options ?? new GDictionary()));

    /// <summary>Remove translations a RegisterTranslations
    /// call added (pass report["translations"] values as an
    /// array). Returns how many were removed.</summary>
    public static int UnregisterTranslations(GArray translations) =>
        (int)Call("unregister_translations", translations)
            .AsInt64();

    /// <summary>Write &lt;name&gt;_&lt;locale&gt;.translation
    /// files into a directory for Project Settings >
    /// Internationalization.</summary>
    public static GDictionary SaveTranslations(string path,
        string dirPath, string[] locales,
        GDictionary? options = null) =>
        Dict(Call("save_translations", path, dirPath,
            StringArray(locales), options ?? new GDictionary()));

    /// <summary>One localized cell straight from the table;
    /// locale "" = TranslationServer locale, ar_EG reads
    /// name_ar, blank falls through to fallbackLocale.</summary>
    public static string LocalizedCell(string path,
        string rowId, string field, string locale = "",
        string fallbackLocale = "") =>
        Call("localized_cell", path, rowId, field, locale,
            fallbackLocale).AsString();

    /// <summary>Missing-translation report for the
    /// column-per-locale layout.</summary>
    public static GDictionary MissingTranslations(string path,
        string[] locales) =>
        Dict(Call("missing_translations", path,
            StringArray(locales)));

    // ---------------------------------------- binary format .datum
    // Checksummed binary for shipping. Table/ReloadTable/
    // SaveTable already speak .datum paths.

    /// <summary>Load a .datum file: {ok, error, table, …};
    /// a corrupt file refuses by name. Caches the table.</summary>
    public static GDictionary LoadBinary(string path) =>
        Dict(Call("load_binary", path));

    /// <summary>Write the cached table at path to a .datum
    /// destination. "" on success.</summary>
    public static string SaveBinary(string path,
        string destPath) =>
        Call("save_binary", path, destPath).AsString();






    // ------------------------------------------------ composite

    public static GDictionary CompositeRow(GArray sources,
        string rowId) =>
        Dict(Call("composite_row", sources, rowId));

    public static GArray CompositeRows(GArray sources) =>
        Arr(Call("composite_rows", sources));

    public static GArray CompositeRowIds(GArray sources) =>
        Arr(Call("composite_row_ids", sources));

    public static Variant CompositeCell(GArray sources,
        string rowId, string column,
        Variant fallback = default) =>
        Call("composite_cell", sources, rowId, column, fallback);

    // ------------------------------------------- curve / gradient

    public static double SampleCurveCell(Variant cell, double x) =>
        Call("sample_curve_cell", cell, x).AsDouble();

    public static string CurveCellEasing(Variant cell) =>
        Call("curve_cell_easing", cell).AsString();

    public static Color SampleGradientCell(Variant cell,
        double t) =>
        Call("sample_gradient_cell", cell, t).AsColor();

    public static double SampleCurveValue(string path,
        string rowId, string column, double x) =>
        Call("sample_curve_value", path, rowId, column, x)
            .AsDouble();

    public static Color SampleGradientValue(string path,
        string rowId, string column, double t) =>
        Call("sample_gradient_value", path, rowId, column, t)
            .AsColor();

    public static GDictionary CurveRow(string path,
        string keyColumn, Variant x) =>
        Dict(Call("curve_row", path, keyColumn, x));

    public static Variant Interpolate(string path,
        string keyColumn, string valueColumn, Variant x,
        Variant fallback = default, string easing = "linear") =>
        Call("interpolate", path, keyColumn, valueColumn, x,
            fallback, easing);

    public static GDictionary CurveLookup(string path,
        string keyColumn, string valueColumn, Variant x,
        string easing = "linear") =>
        Dict(Call("curve_lookup", path, keyColumn, valueColumn,
            x, easing));

    public static GDictionary SampleCurve(string path,
        string keyColumn, string valueColumn, Variant fromX,
        Variant toX, int steps = 17, string easing = "linear") =>
        Dict(Call("sample_curve", path, keyColumn, valueColumn,
            fromX, toX, steps, easing));

    // ------------------------------------------------ editor meta

    public static GDictionary EditorMeta(string path) =>
        Dict(Call("editor_meta", path));

    public static Variant GetEditorMeta(string path, string key,
        Variant fallback = default) =>
        Call("get_editor_meta", path, key, fallback);

    public static string SetEditorMeta(string path, string key,
        Variant value) =>
        Call("set_editor_meta", path, key, value).AsString();

    public static bool EraseEditorMeta(string path, string key) =>
        Call("erase_editor_meta", path, key).AsBool();

    // ---------------------------------------------- query / stats

    public static GDictionary CompileQuery(string path,
        GArray conditions) =>
        Dict(Call("compile_query", path, conditions));

    public static bool RowMatchesQuery(string path,
        GDictionary row, GArray compiled) =>
        Call("row_matches_query", path, row, compiled).AsBool();

    /// <summary>The fluent DatumQuery builder object (GDScript);
    /// drive it with Call("where", …).Call("all") etc., or
    /// use QueryRows for plain conditions.</summary>
    public static GodotObject? Query(string path)
    {
        Variant v = Call("query", path);
        return v.VariantType == Variant.Type.Object
            ? v.AsGodotObject() : null;
    }

    public static GArray ValidateWith(string path, Callable hook) =>
        Arr(Call("validate_with", path, hook));

    /// <summary>Validate plus registered DatumExtensions
    /// custom validators.</summary>
    public static GArray ValidateAll(string path) =>
        Arr(Call("validate_all", path));

    public static GDictionary GroupStats(string path,
        string groupColumn, string valueColumn = "") =>
        Dict(Call("group_stats", path, groupColumn, valueColumn));

    public static GDictionary PivotRows(string path,
        string rowColumn, string colColumn,
        string valueColumn = "", string agg = "count") =>
        Dict(Call("pivot_rows", path, rowColumn, colColumn,
            valueColumn, agg));

    public static GDictionary NumericDistribution(string path,
        string column, double outlierK = 1.5) =>
        Dict(Call("numeric_distribution", path, column, outlierK));


    // ------------------------------------------------- mutation+

    public static GDictionary ChangeColumnType(string path,
        string column, string newType,
        Variant options = default,
        Variant elementType = default,
        Variant refTable = default,
        Variant innerType = default,
        Variant fields = default) =>
        Dict(Call("change_column_type", path, column, newType,
            options, elementType, refTable, innerType, fields));

    public static string ApplyFormula(string path,
        string[] rowIds, string column, string formula) =>
        Call("apply_formula", path, StringArray(rowIds), column,
            formula).AsString();

    public static string SetCells(string path, string[] rowIds,
        string column, Variant value) =>
        Call("set_cells", path, StringArray(rowIds), column,
            value).AsString();

    public static string AdjustNumeric(string path,
        string[] rowIds, string column, string mode,
        Variant amount) =>
        Call("adjust_numeric", path, StringArray(rowIds), column,
            mode, amount).AsString();

    public static GDictionary FindReplaceCells(string path,
        string find, string replacement, bool matchCase = false,
        bool apply = true, string[]? columns = null) =>
        Dict(Call("find_replace_cells", path, find, replacement,
            matchCase, apply, StringArray(columns)));

    public static GDictionary DuplicateRows(string path,
        string[] rowIds) =>
        Dict(Call("duplicate_rows", path, StringArray(rowIds)));

    public static string MoveRow(string path, string rowId,
        int dir) =>
        Call("move_row", path, rowId, dir).AsString();

    public static string AppendElement(string path, string rowId,
        string column, Variant value) =>
        Call("append_element", path, rowId, column, value)
            .AsString();

    public static string SetElement(string path, string rowId,
        string column, int index, Variant value) =>
        Call("set_element", path, rowId, column, index, value)
            .AsString();

    public static string RemoveElement(string path, string rowId,
        string column, int index) =>
        Call("remove_element", path, rowId, column, index)
            .AsString();

    public static string MoveElement(string path, string rowId,
        string column, int index, int dir) =>
        Call("move_element", path, rowId, column, index, dir)
            .AsString();

    public static string MoveColumn(string path, string column,
        int dir) =>
        Call("move_column", path, column, dir).AsString();

    /// <summary>An unsaved copy of the cached table.</summary>
    public static Resource? DuplicateTable(string path,
        string name = "")
    {
        Variant v = Call("duplicate_table", path, name);
        return v.VariantType == Variant.Type.Object
            ? v.AsGodotObject() as Resource : null;
    }

    // ------------------------------------------- merge / diff / migrate

    public static GDictionary GoogleSheetCsvUrl(string url) =>
        Dict(Call("google_sheet_csv_url", url));

    public static GDictionary MergeGoogleSheetCsvText(string path,
        string text) =>
        Dict(Call("merge_google_sheet_csv_text", path, text));

    public static GDictionary MergeTable(string path,
        Variant source) =>
        Dict(Call("merge_table", path, source));

    public static GDictionary DiffTable(string path,
        Variant other) =>
        Dict(Call("diff_table", path, other));

    public static GArray SchemaSnapshot(string path) =>
        Arr(Call("schema_snapshot", path));

    public static GDictionary MigrationPlan(string path,
        Variant target, GDictionary? options = null) =>
        Dict(Call("migration_plan", path, target,
            options ?? new GDictionary()));

    public static GDictionary ApplyMigration(string path,
        Variant target, GDictionary? options = null) =>
        Dict(Call("apply_migration", path, target,
            options ?? new GDictionary()));

}

/// <summary>
/// A loaded table you keep around, instead of passing its path
/// to every Datum call. Wraps the DatumTable resource and
/// forwards to its GDScript methods.
/// </summary>
public sealed class DatumHandle
{
    /// <summary>The underlying DatumTable resource.</summary>
    public Resource Resource { get; }

    public DatumHandle(Resource table) =>
        Resource = table ?? throw new ArgumentNullException(
            nameof(table));

    /// <summary>Load (cached) by path; null when missing.</summary>
    public static DatumHandle? Load(string path)
    {
        Resource? table = Datum.Table(path);
        return table == null ? null : new DatumHandle(table);
    }

    private Variant Call(string method, params Variant[] args) =>
        Resource.Call(method, args);

    public string TableName =>
        Resource.Get("table_name").AsString();

    public int RowCount =>
        (int)Call("row_count").AsInt64();

    public Godot.Collections.Array RowIds() =>
        Call("row_ids").AsGodotArray();

    public Godot.Collections.Dictionary Row(string rowId) =>
        Call("get_row", rowId).AsGodotDictionary();

    public Variant Cell(string rowId, string column,
        Variant fallback = default) =>
        Call("get_cell", rowId, column, fallback);

    public string SetCell(string rowId, string column,
        Variant value) =>
        Call("set_cell", rowId, column, value).AsString();

    public string AddRow(string rowId,
        Godot.Collections.Dictionary? values = null) =>
        Call("add_row", rowId,
            values ?? new Godot.Collections.Dictionary())
            .AsString();

    public string RemoveRow(string rowId) =>
        Call("remove_row", rowId).AsString();

    public Godot.Collections.Array Validate() =>
        Call("validate").AsGodotArray();

    public string ToCsv(bool includeSchema = true) =>
        Call("to_csv", includeSchema).AsString();

    public string ToJson() => Call("to_json").AsString();

    /// <summary>Save this handle's own table back to its
    /// path (a .datum load carries its path too).
    /// (Datum.SaveTable(path) saves the cached
    /// table instead; a handle loaded separately would
    /// silently lose its edits under a success return.)</summary>
    public string Save() =>
        Call("save_table_file").AsString();

    public string ColumnDisplayName(string column) =>
        Call("column_display_name", column).AsString();

    public string ColumnDisplayAlias(string column) =>
        Call("column_display_alias", column).AsString();

    public string SetColumnDisplayName(string column,
        string displayName) =>
        Call("set_column_display_name", column, displayName)
            .AsString();

    public string LocalizedCell(string rowId, string field,
        string locale = "", string fallbackLocale = "") =>
        Call("localized_cell", rowId, field, locale,
            fallbackLocale).AsString();

    public Godot.Collections.Dictionary MissingTranslations(
        string[] locales) =>
        Call("missing_translations",
            Datum.StringArray(locales)).AsGodotDictionary();

    public Godot.Collections.Dictionary RegisterTranslations(
        string[] locales,
        Godot.Collections.Dictionary? options = null) =>
        Call("register_translations",
            Datum.StringArray(locales),
            options ?? new Godot.Collections.Dictionary())
            .AsGodotDictionary();

    /// <summary>Write this table as a checksummed .datum
    /// file. "" on success.</summary>
    public string SaveBinary(string path) =>
        Call("save_binary", path).AsString();
}
