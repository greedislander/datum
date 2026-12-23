@tool
extends VBoxContainer
## Spreadsheet editor: toolbar, search, editable grid, validation status.
var table: DatumTable
var _tools11: Dictionary = {}  # Datum tools state (datum_editor_tools.gd)
var path: String = ""
var grid: GridContainer
var status: Label
var search: LineEdit
var title_label: Label
var title_edit: LineEdit  # inline rename, hidden until double-click
var open_dialog: FileDialog
var save_dialog: FileDialog
var csv_dialog: FileDialog
var csv_mode: String = ""
var col_dialog: AcceptDialog
var col_name: LineEdit
var col_type: OptionButton
var col_required: CheckBox
var col_options: LineEdit
var col_element: OptionButton
var col_unique: CheckBox
var col_unique_rows: CheckBox
var col_ref: LineEdit
var col_min: LineEdit
var col_max: LineEdit
var col_max_length: LineEdit
var col_pattern: LineEdit
var col_min_items: LineEdit
var col_default: LineEdit
var col_category: LineEdit   # stored as col["category"]
var col_display_name: LineEdit   # Arabic/any-text header alias, col["display_name"]
var loc_dialog: AcceptDialog
var loc_locales: LineEdit
var loc_report: RichTextLabel
var loc_dir_dialog: FileDialog
var loc_export_btn: Button
var col_inner: OptionButton   # nested array inner_type picker
var col_fields: LineEdit   # struct fields text (hp:int, mp:int)
var _pending_struct_fields: Array = []  # parsed fields for _on_add_column
var col_max_items: LineEdit
var col_error: Label
var col_advanced_btn: Button  # More options disclosure
var col_advanced_box: VBoxContainer  # rules, collapsed by default
var col_rows: Dictionary = {}  # field name -> labeled row control
var col_edit_target: String = ""  # column being edited (see _col_editing)
var _col_editing: bool = false  # false = adding; target may be "" (corrupt
# empty-name column), so the target string alone cannot carry this
var _col_insert_at: int = -1  # add-column position (-1 = append)
# Dialog text as opened + the exact values behind it: options like
# "a|b" / " c ", a pattern with edge spaces, or a ref path with
# spaces cannot survive the join/split/strip round-trip, so an
# unchanged field keeps the original value instead of rewriting it.
var _col_edit_options_text: String = ""
var _col_edit_options_orig: Array = []
var _col_edit_pattern_text: String = ""
var _col_edit_pattern_orig: String = ""
var _col_edit_ref_text: String = ""
var _col_edit_ref_orig: String = ""
var _col_edit_default_text: String = ""
var _col_edit_default_orig: Variant = null
var fill_dialog: AcceptDialog
var fill_edit: LineEdit
var fill_hint: Label
var fill_error: Label
var fill_target: String = ""
var help_dialog: AcceptDialog
var help_label: RichTextLabel
var help_search: LineEdit
var help_count: Label
# Quick Actions palette: every menu / toolbar / row /
# column action in one searchable list (Ctrl+Shift+K, header
# Actions button). Entries are harvested live from the actual
# menus on open, so labels, disabled/checked state and the
# actions themselves can never drift from the menus.
var palette_dialog: AcceptDialog
var palette_search: LineEdit
var palette_list: ItemList
var palette_hint: Label
var _palette_entries: Array = []  # [{group,label,keywords,disabled,checked,run}]
var _palette_shown: Array = []  # entry indexes in display order
# recently run actions (normalized keys, newest
# first) lead the empty-query list, so Ctrl+Shift+K + Enter
# repeats the last action and the everyday ones stop being a
# scroll away. Persisted in project editor metadata like the
# other prefs; in-memory only headless. Typing a query still
# ranks purely by match — recents never outrank a better hit.
var _palette_recent: Array = []
var _palette_recent_shown: int = 0  # recents in the current list
const PALETTE_RECENT_MAX := 8
const PALETTE_RECENT_SHOWN := 5
const PALETTE_PAGE := 10  # PgUp/PgDn jump, in list items
var _row_menus: Dictionary = {}  # rid -> row menu button (Shift+F10)
var _col_menus: Dictionary = {}  # column name -> header menu button
var validation_dialog: AcceptDialog
var validation_label: RichTextLabel
# File/Edit menu actions: Save/Reload/Bulk/
# Filter/Invalid-only live in menus; their dynamic text,
# disabled and checked state sync in _sync_menus().
var file_menu: MenuButton
var edit_menu: MenuButton
var import_menu: MenuButton
var export_menu: MenuButton
var analyze_menu: MenuButton
var toolbar_bar: HFlowContainer
# narrow-window toolbar: instead of wrapping to a second
# row at ~1024px (grid height lost, rare group stranded), the
# labels shorten in two steps — icon-only where the editor
# theme gave the button an icon (tooltip still names it),
# short words elsewhere, menus drop their arrow last.
# 0 = full labels, 1 = narrow, 2 = very narrow.
var _toolbar_compact: int = 0
var _menu_bar: Array = []  # top MenuButtons, hover-switch set
var _menu_open_btn: MenuButton = null
var _menu_switching := false
var _menu_switched_to: MenuButton = null
var _menu_switched_at := 0
var _applying_toolbar_labels: bool = false  # recursion guard
# Footer compaction has its own thresholds: the docked
# 1600px window already compacts the toolbar, but its
# footer fit one line with full labels — only truly
# narrow main screens (small window / wide docks) wrap it.
var _footer_compact: int = 0
# freeze id column (Unreal/spreadsheet parity): while the
# grid scrolls sideways the id header + row ids stay pinned
# at the left edge (see _apply_frozen_id). On by default —
# with no horizontal overflow it changes nothing.
var freeze_id: bool = true
var _id_panels: Array = []  # header + shown rows, rebuilt per refresh
# True while the frozen ids are actually offset (scrolled
# sideways): their panels then carry a right edge so the
# boundary columns slide under is visible, not a silent cut.
var _frozen_edge_on: bool = false
var help_btn: Button
var home_btn: Button
var actions_btn: Button
# Header title in full (name + state + path) and the
# name-and-state part alone: at narrow widths the path
# suffix sheds before the name truncates, and the
# tooltip always carries the full text (see
# _sync_header_title in datum_editor_toolbar.gd).
var _title_full_text: String = "Datum"
var _row_type_full_text: String = ""
var _title_name_text: String = "Datum"
# Header shed cache/guard: re-running the sync
# unchanged would churn layout (and, from a resize
# notification mid-sort, queue sorts recursively).
# Same inputs and shown state, no work.
var _header_sync_key: String = ""
var _header_syncing: bool = false
var _header_sync_queued: bool = false
var _header_chosen_text: String = ""
# Table browser (home/start view): a proper
# full-screen view that replaces the editor chrome — left
# rail with Create/Open actions, right side the project's
# tables as searchable row list, sortable — NOT an overlay
# panel above the grid (that was removed for ruining the
# look). Shown on landing and switchable back to via the
# header Tables button / File menu; the open table (and its
# unsaved edits) waits behind it untouched.
var browser_view: Control
var _browser_rail: PanelContainer
var _browser_main: PanelContainer
var _last_import_dir := ""
var _browser_open: bool = false
# Explicit = the user switched to the browser; a refresh
# (theme change, external edit) must not kick them out of
# it. The landing browser is not explicit: the first table
# put in front of the editor (create/open/test) replaces it.
var _browser_explicit: bool = false
var _has_open_table: bool = false
var _editor_chrome: Array = []  # head/bar/split/footer
var _browser_search: LineEdit
var _browser_grid: HFlowContainer
var _browser_scroll: ScrollContainer
var _browser_columns: int = 2
# Table ordering, persisted in project metadata
# (browser_sort): sort ids recent, name_asc, name_desc,
# path_asc, path_desc, rows_desc, rows_asc, cols_desc,
# cols_asc. Project Tables is a full-width row list.
var _browser_sort: String = "recent"
var _browser_sort_pick: OptionButton
var _browser_view_mode: String = "list"
var _browser_view_cards_btn: Button
var _browser_view_list_btn: Button
var _browser_list_box: VBoxContainer
var _browser_list_rows: VBoxContainer
var _browser_list_head_btns: Dictionary = {}  # kind -> Button
var _browser_infos: Array = []  # sorted row facts for the list
var _browser_scan_truncated: bool = false  # cap hid some tables
var _browser_scan_total: int = 0  # tables found before the cap
var _browser_empty: Label
var _browser_empty_box: CenterContainer  # centered empty state
var _browser_empty_title: Label
var _browser_empty_icon: TextureRect
var _browser_footer_total: Label
var _browser_empty_actions: HBoxContainer
var _browser_msg_margin: MarginContainer
var _browser_clear_btn: Button
var _browser_count: Label
var _browser_note: Label
var _browser_back_btn: Button
var _browser_new_btn: Button  # empty-project focus landing
var _browser_help_btn: Button  # rail ? (opens Help)
var _browser_auto_queued: bool = false  # debounced auto-update pending
var _browser_auto_count: int = 0  # auto-updates run (idle-cost proof)
var _browser_fingerprint: String = ""  # table-file names+mtimes at last scan
var _browser_fp_checks: int = 0
var _browser_fp_usec: int = 0  # last fingerprint walk cost
var _browser_sort_label: Label
var _browser_view_label: Label
var _browser_narrow_applied: bool = false
var _browser_narrow_w: float = -1.0
var _browser_cards: Array = []  # [{path,name,rows,cols,recent,recent_at,card}]
var _browser_menu: PopupMenu  # row right-click menu
var _browser_context_path: String = ""
var _browser_delete_dialog: ConfirmationDialog
var _browser_delete_path: String = ""
# Bumped on every table swap (_reset_state): deferred work
# armed for the outgoing table (a queued Ctrl+S, a Sheets
# fetch) compares it and drops instead of acting on the
# table that replaced it — table object/path alone cannot
# tell a re-adopted same table from the original showing.
var _table_gen: int = 0
var _browser_last_query: String = "\u0001"  # sentinel: first filter scrolls top
# Table identity when the browser was shown: a refresh with
# the same table behind it (theme change) stays in the
# browser; a different table presented replaces it.
var _browser_table_ref: DatumTable
var _browser_recent_paths: Array = []
# row density: compact rows fit ~20% more rows in the
# grid pane for balance passes. View-only, persisted.
var compact_rows: bool = false
var add_row_btn: Button
var add_col_btn: Button
var duplicate_btn: Button
var remove_btn: Button
# Unreal-parity toolbar/header actions: Save / Browse /
# Reimport / Copy / Paste visible beside Add/Duplicate/Remove
# (they lived only in menus), and the Row Type (generated row
# class + schema) named in the header like Unreal's top-right.
var save_btn: Button
var browse_btn: Button
var reimport_btn: Button
var copy_btn: Button
var paste_btn: Button
var validate_btn: Button
# No start panel: a blank table waits behind the browser
# and the toolbar menus (File/Import) carry New/Open/
# Import — a panel above the grid only ruined the look.
var row_type_label: Label
var undo_stack: Array = []
var redo_stack: Array = []
var undo_btn: Button
var redo_btn: Button
var replace_dialog: AcceptDialog
var replace_find: LineEdit
var replace_with: LineEdit
var replace_case: CheckBox
var replace_count_label: Label
var replace_timer: Timer
var stats_dialog: AcceptDialog
var stats_label: RichTextLabel
var stats_group_pick: OptionButton  # "(no breakdown)" + enum/bool columns
var stats_col: String = ""  # column the statistics dialog is showing
var stats_footer: Label
var _stats_footer_key: String = ""
# Footer: the per-column stats line is a
# collapsible disclosure (default closed, full text in the
# toggle's tooltip), not a permanent long line under the grid.
var stats_toggle: Button
var _stats_expanded: bool = false
# layout: grid and Row Editor share the height through a
# draggable split (~52/48) instead of the grid scroll swallowing
# every spare pixel as empty void above a 196px-capped panel.
var main_split: VSplitContainer
var grid_box: VBoxContainer
var grid_filler: Control
var _drag_line: Control  # full-height column-drag edge overlay
var _sticky_shadow: Control  # one soft strip under the stuck header
var _empty_overlay: CenterContainer
var _empty_overlay_bg: Panel
var _empty_add_btn: Button
var _empty_overlay_box: VBoxContainer
var _empty_state: Dictionary = {}
var _empty_state_key := ""
# Export selected/shown rows: scope captured when the Export menu
# item is clicked (selection wins over shown, like Copy TSV/Bulk),
# so clearing the selection behind the file dialog cannot change
# what gets written. Cleared on pick/cancel/table swap.
var _export_row_id_set: Dictionary = {}
var _export_row_count: int = 0
var _export_scope: String = ""
var _export_skipped: int = 0
var gen_mode: String = "row"  # "row" = row class, "id" = row-id enum
var clear_selected_btn: Button
var pager_size_label: Label
var pager_size_pick: OptionButton
var sort_col: String = ""
var _has_sort: bool = false  # sort_col may be "" (empty-name column)
# sort_col "id" is two targets when a real "id" column exists
# (imported/hand-edited; Validate flags it): the pinned header
# sorts by row id, the column header by its cells. This flag
# says which one the current sort claim belongs to.
var _sort_by_row_id: bool = false
var sort_asc: bool = true
var dirty: bool = false
# Dirty is "current state != saved state", tracked by identity:
# every edit mints a state id, snapshots remember the id they
# restore, save records the current id. Undoing back to the saved
# state clears dirty; undoing past a save (file holds the newer
# state) sets it again. A plain bool could express neither.
var _state_id: int = 0
var _saved_state_id: int = -1  # -1 = never saved (import/copy/new resource)
var _next_state_id: int = 0
var res_dialog: FileDialog
var res_target: Array = []  # [row_id, column_name] or [row_id, column_name, element_index]
# texture/icon dropdown grid (the Unreal comparison's
# last pending piece): clicking a texture cell (or its thumbnail)
# opens a searchable grid of the project's image textures with
# thumbnails instead of a file-picker trip for every icon.
# Browse files… inside still reaches .tres/.res textures and
# anything the scan caps out. The pick commits through the
# cell's own on_set, so plain cells, array elements and nested
# struct fields all land validated as one Undo step.
var tex_grid_dialog: AcceptDialog
var tex_grid_search: LineEdit
var tex_grid_scroll: ScrollContainer
var tex_grid_grid: GridContainer
var tex_grid_hint: Label
var tex_grid_browse_btn: Button
var _tex_grid_target: Array = []  # [rid, cn, elem_index, in_panel, focus_col]
var _tex_grid_on_set: Callable
var _tex_grid_current: String = ""
var _tex_grid_paths: Array = []  # every scanned project texture
var _tex_grid_shown: Array = []  # tile paths in order ("" = (none))
var _tex_grid_tiles: Array = []  # Buttons, parallel to _tex_grid_shown
var _tex_grid_selected: String = ""
var _tex_grid_has_selection: bool = false  # "" is a real pick ((none))
var _tex_grid_scan_note: String = ""
const TEX_GRID_COLUMNS := 6
const TEX_GRID_MAX_TILES := 240  # bound thumbnail loads; search narrows
const TEX_GRID_MAX_PATHS := 4000
const TEX_GRID_EXTS := ["png", "jpg", "jpeg", "webp", "svg",
	"bmp", "tga", "dds", "ktx"]
# File-dialog picks route through the same captured on_set when one is armed
# (texture Browse…, scene/resource cells): the legacy res_target shape
# cannot name a struct field or a nested-array element, so those picks would
# otherwise write the wrong cell. Cleared on pick and on table swap.
var _res_on_set: Callable
var _res_focus: Array = []  # same shape as _tex_grid_target
var gen_dialog: FileDialog
const Codegen := preload("datum_codegen.gd")
const Helpers := preload("datum_editor_helpers.gd")
const EditorText := preload("datum_editor_text.gd")
const EditorTools := preload("datum_editor_tools.gd")
const EditorDialogs := preload("datum_editor_dialogs.gd")
const EditorBrowser := preload("datum_editor_browser.gd")
const EditorTheme := preload("datum_editor_theme.gd")
const EditorAnalysis := preload("datum_editor_analysis.gd")
const EditorCustom := preload("datum_editor_custom.gd")
const EditorPalette := preload("datum_editor_palette.gd")
const EditorRetype := preload("datum_editor_retype.gd")
const EditorTexture := preload("datum_editor_texture.gd")
const EditorReports := preload("datum_editor_reports.gd")
const EditorAnalysisDialogs := preload(
	"datum_editor_analysis_dialogs.gd")
const EditorBulkText := preload("datum_editor_bulk_text.gd")
const EditorBalance := preload("datum_editor_balance.gd")
const EditorCurveGradient := preload(
	"datum_editor_curve_gradient.gd")
const EditorWorkspace := preload("datum_editor_workspace.gd")
const EditorColDialog := preload(
	"datum_editor_col_dialog.gd")
const EditorFilterBulk := preload(
	"datum_editor_filter_bulk.gd")
const EditorDialogChrome := preload(
	"datum_editor_dialog_chrome.gd")
const EditorColDrag := preload("datum_editor_col_drag.gd")
const EditorMenus := preload("datum_editor_menus.gd")
const EditorNewTable := preload(
	"datum_editor_new_table.gd")
const EditorRelationships := preload(
	"datum_editor_relationships.gd")
const EditorHelp := preload("datum_editor_help.gd")
const EditorBrowserScreen := preload(
	"datum_editor_browser_screen.gd")
const EditorTableIO := preload("datum_editor_table_io.gd")
const EditorRowEditor := preload("datum_editor_row_editor.gd")
const EditorRename := preload("datum_editor_rename.gd")
const EditorUndo := preload("datum_editor_undo.gd")
const EditorRowSelection := preload(
	"datum_editor_selection.gd")
const EditorColApply := preload("datum_editor_col_apply.gd")
const EditorPager := preload("datum_editor_pager.gd")
const EditorGridMenus := preload(
	"datum_editor_grid_menus.gd")
const EditorCellStyle := preload(
	"datum_editor_cell_style.gd")
const EditorDiagnostics := preload(
	"datum_editor_diagnostics.gd")
const EditorRowOps := preload(
	"datum_editor_row_ops.gd")
const EditorScalarCell := preload(
	"datum_editor_scalar_cell.gd")
const EditorKeyboard := preload(
	"datum_editor_keyboard.gd")
const EditorXlsx := preload("datum_editor_xlsx.gd")
const EditorToolbar := preload(
	"datum_editor_toolbar.gd")
var confirm_dialog: ConfirmationDialog
var clear_rows_dialog: ConfirmationDialog
const EditorPrefs := preload(
	"datum_editor_prefs.gd")
const EditorFocus := preload(
	"datum_editor_focus.gd")
# Unsaved-row indicator: rows as of the last save/open, diffed
# by id on refresh. New/changed rows carry a dot in the ops
# column (deleted rows have nothing to mark; the title * and
# Revert cover them). Only for tables with a file — a never-
# saved table is unsaved as a whole, per-row dots would lie.
var _saved_rows: Array = []
var _unsaved_cache_key: String = ""
var _unsaved_cache: Dictionary = {}
var confirm_save_btn: Button
var _pending_action: Callable
# In-content dialog title headings / body labels, keyed by
# dialog instance id (see _style_dialogs).
var _dialog_headings: Dictionary = {}
var _dialog_head_rows: Dictionary = {}
var _dialog_bodies: Dictionary = {}
var _dialog_help_btns: Dictionary = {}
var _dialog_close_btns: Dictionary = {}
var _dialog_drag: Dictionary = {}  # {dlg, grab} heading drag-to-move
# Appear animation (Unreal-style popup feel: ~0.15s
# CubicOut fade + rise). Dialogs fade/scale their CONTENT
# inside the opaque native window — the native panel and
# title bar are painted from the first presented frame, so
# there is no transparent window to flash black on Windows.
# Menus are transparent windows with no child controls to
# fade (alpha there would composite over the desktop, or
# black), so they only slide the last few px into place,
# fully painted from frame one. Tweens keyed by window
# instance.
var _appear_tweens: Dictionary = {}
var _pending_after_save: bool = false
var _save_pick_ref: DatumTable  # table Save As was popped for
var _refreshing: bool = false
var _snap_key: String = ""
var _snap_time: int = 0
# Pagination + selection + session column widths. Rendering every
# row of a big table rebuilds tens of thousands of controls per refresh
# (search keystroke, sort, undo); one page bounds that cost.
var page: int = 0
var page_size: int = 100
var selected: Dictionary = {}  # row_id -> true, survives paging/search
var _col_widths: Dictionary = {}  # column name -> px (0/absent = auto)
# The id column's width key: a tab prefix no column name
# (a GDScript identifier) can collide with.
const ID_WIDTH_KEY := "\tid"
var _focus_cells: Array = []  # per rendered row: Array of Controls/null
var _row_local: Dictionary = {}  # row_id -> index into _focus_cells
var _row_panels: Dictionary = {}  # row_id -> Array of PanelContainer
# Page-selection header + shown page, kept from the last
# refresh so selection ops sync in place (no grid rebuild).
var _page_sel_all: CheckBox
var _page_dot: Control  # unsaved-rows dot beside Page
var _page_row_ids: Array = []
var _page_row_count: int = 0
# Filtered id sequence the grid currently shows; a search
# whose result sequence is unchanged skips the rebuild.
var _shown_filtered_ids: Array = []
# Row Editor pick cache/lazy state (see _sync_row_editor_pick).
var _pick_cache_key: String = ""
var _pick_ids: Array = []
var _pick_populated: bool = false
# Stepper position cache: _sync_row_editor_nav runs on every
# focus sync, so the ids.find() is cached on (pick key, rid) —
# refocusing cells of the same row on a 20k table stays O(1).
var _nav_cache_key: String = ""
var _nav_cache_at: int = -1
var _cell_panels: Dictionary = {}  # "row_id\ncolumn" -> PanelContainer
var _focused_rid: String = ""
# Hovered grid row (mouse only, view state): its panels tint
# in place like selection/focus. _has_hover_row carries the
# empty-id row, same distinction as _has_focused_row below.
var _hover_rid: String = ""
var _has_hover_row: bool = false
# A corrupt row can have an empty id, so "" cannot double as the "nothing
# focused" sentinel: Alt+arrows on that row would otherwise claim no row was
# clicked. These flags carry the distinction.
var _has_focused_row: bool = false
var _focused_col: int = 0  # 0 = id, else column index + 1
var _focused_col_name: String = ""
var _focused_line: LineEdit  # cell editor holding uncommitted text
var _pending_focus_rid: String = ""
var _pending_focus_set: bool = false  # pending rid may legitimately be ""
var _pending_focus_col: int = 0
var _pending_focus_pos: Array = []  # [local row, col] to refocus after a page change
var _pending_focus_element: int = -1  # array element to focus after a rebuild
var _pending_focus_preserve: bool = false  # restore-only: do not scroll to it
var _prev_focus_local_row: int = -1  # focused cell's local row before a rebuild
var _suppress_focus_scroll: bool = false  # during a preserve-restore grab
var _nav_suppressed: bool = false  # refused Enter commit: stay on the cell
var _committing_focused: bool = false  # inside _commit_focused: the
# cell's own _set_cell/_array_op must not re-commit itself
var _ref_cache: Dictionary = {}  # ref_table path -> Array of ids, per refresh
var _styleboxes: Dictionary = {}
var scroll: ScrollContainer
var pager: HFlowContainer  # wraps at narrow widths (see _build)
var pager_label: Label
var pager_first: Button
var pager_prev: Button
var pager_next: Button
var pager_last: Button
var search_timer: Timer
# view + bulk tools. filter_conditions/invalid_only are view
# state (never saved, never undoable), ANDed with the search text.
var filter_conditions: Array = []  # [{column, op, value}]
var invalid_only: bool = false
# Conditional formatting, view-only: Analyze -> Highlight
# outliers tints numeric cells past the core's Tukey fence in
# the editor warning color. Off by default (zero cost, no
# clutter); rule-based formatting would need schema persistence
# in the core, this reuses numeric_distribution as-is.
var highlight_outliers: bool = false
var _outlier_cache_table: DatumTable
var _outlier_cache_version: int = -1
var _outlier_cache_key: String = ""
var _outlier_cache: Dictionary = {}  # column -> {row_id: tooltip}
# Last merged file per saved table path (the spreadsheet
# reimport loop): Import -> Re-merge last file repeats it in
# one click instead of a file-picker trip every balance pass.
# Editor metadata, like column widths; never in the .tres.
var _merge_source_by_path: Dictionary = {}
# The open table's own last merged file this session. An
# unsaved table has no path to key the record above by, so
# its merge lived nowhere: Re-merge stayed grey and the
# first save recorded nothing. Save/Save As writes this
# under the path the table lands on (see the pick door).
var _merge_source_session: Dictionary = {}
var filter_dialog: AcceptDialog
var filter_list: ItemList
var filter_col_pick: OptionButton
var filter_op_pick: OptionButton
var filter_value: LineEdit
var filter_msg: Label
var filter_remove_btn: Button
var filter_add_btn: Button
var filter_clear_all_btn: Button
var bulk_dialog: AcceptDialog
var bulk_scope_label: Label
var bulk_col_pick: OptionButton
var bulk_action_pick: OptionButton
var bulk_value: LineEdit
var bulk_msg: Label
var bulk_hint: Label
var rename_dialog: AcceptDialog
var new_table_dialog: AcceptDialog
var new_table_edit: LineEdit
var new_table_error: Label
var new_table_cols_box: VBoxContainer
var new_table_cols_titles: HBoxContainer
var new_table_col_rows: Array = []
var new_table_add_col_btn: Button
var new_table_schema_columns: Array = []
var new_table_schema_label: Label
var new_table_schema_clear: Button
var new_table_schema_dialog: FileDialog
var rename_edit: LineEdit
var rename_error: Label
var sheets_dialog: AcceptDialog
var sheets_url_edit: LineEdit
var sheets_error: Label
var sheets_http: HTTPRequest
var _sheets_dim: ColorRect  # backdrop dim while Sheets dialog is open
var sheets_fetching: bool = false
var _sheets_fetch_gen: int = 0  # invalidates a fetch on cancel/swap
# Row-id rename with reference rewriting: the row menu
# action (rename_row_dialog) and the preview/confirm dialog shown
# when other project tables reference the id being renamed.
# _rename_refs_pending holds the previewed plan between popup and
# the user's choice; it is re-verified (file hashes, divergence)
# before anything is applied, and cleared on table swap.
var rename_row_dialog: AcceptDialog
var rename_row_edit: LineEdit
var rename_row_error: Label
var rename_row_target: String = ""
var rename_refs_dialog: ConfirmationDialog
var rename_refs_label: RichTextLabel
var rename_refs_only_btn: Button
var _rename_refs_pending: Dictionary = {}
var ref_dialog: FileDialog
var _ref_pick_target: LineEdit  # field ref_dialog writes (col or retype)
# Change column type: the editor action for core
# change_column_type. The preview dry-runs the conversion on a
# copy of the table, so what it promises (converted cells,
# dropped rules, a refusal naming rows) is the core's own
# verdict, not a second implementation of the rules here.
var retype_dialog: AcceptDialog
var retype_type: OptionButton
var retype_element: OptionButton
var retype_inner: OptionButton   # nested-array inner type
var retype_fields: LineEdit   # struct fields text
var retype_options: LineEdit
var retype_ref: LineEdit
var retype_preview: Label
var retype_error: Label
var retype_rows: Dictionary = {}  # field name -> labeled row control
var retype_target: String = ""  # column being retyped
var _retype_options_text: String = ""
var _retype_options_orig: Array = []
var _retype_ref_text: String = ""
var _retype_ref_orig: String = ""
var _retype_preview_timer: Timer
var _select_anchor: String = ""  # Shift+click range-select anchor row
var _has_select_anchor: bool = false  # anchor may be an empty-id row
var compare_dialog: AcceptDialog
var compare_label: RichTextLabel
var compare_file_dialog: FileDialog
var merge_preview_dialog: ConfirmationDialog
var merge_preview_label: RichTextLabel
# A merge waiting on its preview: {label, probe, on_applied,
# on_cancelled}. probe(target_table) runs the merge on any
# table — a clone for the preview, the real one on confirm.
var _pending_merge: Dictionary = {}
var migration_dialog: ConfirmationDialog
var migration_label: RichTextLabel
var migration_file_dialog: FileDialog
var migration_lossy_check: CheckBox
var migration_invalid_check: CheckBox
# Per-candidate rename checkboxes (options.renames),
# rebuilt on every migration refresh.
var migration_rename_box: VBoxContainer
var _migration_target: Variant = null
var _migration_target_label: String = ""
var _migration_plan: Dictionary = {}
var _compare_text: String = ""
var curve_dialog: AcceptDialog
var curve_key_pick: OptionButton
var curve_value_pick: OptionButton
var curve_easing_pick: OptionButton
var curve_from: LineEdit
var curve_to: LineEdit
var curve_steps: SpinBox
var curve_graph: CurveGraph
var curve_label: RichTextLabel
var curve_msg: Label
var curve_copy_btn: Button
var curve_fit_btn: Button
var _curve_text: String = ""
# Sorted curve points for the picked columns, cached on the data
# version (see _curve_points_cached): re-sorting every row on each
# From/To keystroke made the dialog lag on big tables.
var _curve_cache_table: DatumTable
var _curve_cache_key: String = ""
var _curve_cache_res: Dictionary = {}
var pivot_dialog: AcceptDialog
var pivot_row_pick: OptionButton
var pivot_col_pick: OptionButton
var pivot_value_pick: OptionButton
var pivot_agg_pick: OptionButton
var pivot_label: RichTextLabel
var pivot_copy_btn: Button
var _pivot_text: String = ""
var _widths_by_path: Dictionary = {}  # table path -> {column: px}
var _filtered_key: String = ""
var _filtered_cache: Array = []
var _haystack_key: String = ""
var _haystacks: Array = []  # per-row search text, see _filtered_rows
var _watched_table: DatumTable
var _bulk_ids: Array = []
var _bulk_scope: String = ""
var _report_text: String = ""
var report_invalid_btn: Button
# Copy buttons inside modal dialogs: their feedback would otherwise land
# only in the status bar behind the dialog, so the click would look like it
# did nothing. The button itself confirms, and resets when its dialog next
# opens.
var validation_copy_btn: Button
var stats_copy_btn: Button
var compare_copy_btn: Button
var select_shown_btn: Button
var invert_selected_btn: Button
# --- Native Godot theme identity + Row Editor ---
# No hardcoded palette: every color/stylebox/font below is read
# live from the editor theme (EditorInterface.get_editor_theme()),
# plain controls keep
# the editor's own chrome, and the surfaces only Datum has
# (grid cells, bands, selection) composite the editor's own
# base/accent/highlight/error colors, so dark, light and custom
# editor themes all match the docks around the screen.
# Source-theme override: inject a real Theme to derive from
# instead of the editor theme (the plugin never sets this;
# standalone rendering uses it for a light theme). Set before
# entering the tree, or call _apply_theme() after setting it.
var _theme_source_override: Theme = null
# One interface, no style choice: Project Tables
# keeps its established geometry, the open-table
# page takes the roomier grid geometry (see
# datum_editor_theme.gd). Nothing about the look is
# saved in editor settings.
# Static geometry registered for theme changes:
# [control, kind, established value] (_watch_geometry).
var _geometry_controls: Array = []
var _theme_applied: bool = false
var _applying_theme: bool = false
var _theme_signature: String = ""
var _pal_cache: Dictionary = {}
# Static (non-rebuilt) themed controls re-applied on theme change:
# [control, kind, data] — grid/Row Editor contents rebuild via
# refresh() instead, so they never register here.
var _themed_controls: Array = []
var row_editor_panel: PanelContainer
var row_editor_title: Label
var row_editor_scroll: ScrollContainer
var row_editor_body: VBoxContainer
var row_editor_toggle: Button
var row_editor_dup_btn: Button
var row_editor_remove_btn: Button
# Unreal's Row Editor row dropdown + reset action.
var row_editor_pick: OptionButton
var row_editor_reset_btn: Button
# prev/next steppers flanking the row dropdown — without
# them, walking the sheet row by row means open dropdown,
# search, click, repeat (or leave for the grid).
# PageUp/PageDown in the panel step the same way.
var row_editor_prev_btn: Button
var row_editor_next_btn: Button
# Row Editor property filter (Unreal Details search):
# typing hides non-matching property bands in place — no
# rebuild, so editors/focus survive — and the query stays
# while stepping rows, so one property can be compared down
# the sheet. Cleared on table swap, never saved.
var row_editor_filter: LineEdit
# Pause-bars toggle beside the filter (Unreal Details):
# show only properties changed from their column default.
var row_editor_modified_btn: Button
var _row_editor_modified_only := false
var row_editor_filter_count: Label
var row_editor_filter_empty: HBoxContainer
var row_editor_filter_empty_label: Label
# Shown when the sheet's row is hidden by the grid view
# (search/filter): the panel keeps the row so an edit that
# leaves the view is not yanked away, but it must say so.
var row_editor_hidden_note: HBoxContainer
var row_editor_hidden_label: Label
# Spacers either side of the filter; their stretch ratios
# are rebalanced on header resize so the filter box itself
# sits at the bar's true center (equal spacers left it
# ~40px right: the title+nav group is wider than the
# actions group). See _center_row_editor_filter.
var _row_editor_filter_spacer_l: Control
var _row_editor_filter_spacer_r: Control
# [rid, col] of a stepper/dropdown focus landing that must
# NOT clear the filter (see _focus_panel_cell); explicit
# jumps to a hidden property still clear it.
var _prop_filter_keep: Array = []
# drag a column header's right edge to resize it (the
# menu's width cycle stays as the keyboard/no-drag action).
# Live-applied to the shown page, stashed like cycled widths;
# double-clicking the edge returns the column to auto.
var _col_header_panels: Dictionary = {}  # column name -> header panel
var _grid_header_panels: Array = []  # whole header row, for the sticky header
var _col_drag: Dictionary = {}  # {cn, start_x, start_w, moved, w, panels...}
var _col_drag_applying := false  # re-entrancy guard for sort re-fit
var _row_editor_rid: String = ""
var _row_editor_has: bool = false  # rid may legitimately be ""
var _row_editor_collapsed: bool = false  # user's manual collapse
# an empty table (no rows at all) auto-collapses the
# Row Editor to its header — half the screen was an empty sheet
# saying "click a row" when no row existed. The user's manual
# collapse and dragged split are separate state and survive:
# _row_editor_auto_override is the user expanding the empty
# panel anyway (cleared when a row appears / table swaps), and
# the split offset from before any collapse is restored on
# expand instead of snapping back to the default share.
var _row_editor_auto_override: bool = false
var _split_offset_saved: int = 0
var _split_offset_has_saved: bool = false
var _row_editor_cells: Dictionary = {}  # column name -> editor root
var _row_editor_editors: Array = []  # by grid column (0 = id)
var _row_editor_panels: Dictionary = {}  # column name -> band panel
var _focus_in_panel: bool = false
var _pending_focus_panel: bool = false
# Bumped on every data mutation so the invalid-row set (a validate
# pass) is cached between refreshes instead of recomputed per call.
var _data_version: int = 0
# Validate button verdict: -1 unchecked at this data version, 0 issues, 1
# valid. The green check would otherwise show before any validation ran — a
# false success.
var _validate_verdict: int = -1
var _validate_verdict_version: int = -1
var _invalid_cache_key: String = ""
var _invalid_cache: Dictionary = {}
# Duplicate cells in unique_rows columns (see _duplicate_cells),
# cached the same way; table identity rides along because a
# swapped-in table can share the data version.
var _dup_cache_table: DatumTable
var _dup_cache_version: int = -1
var _dup_cache_key: String = ""
var _dup_cache: Dictionary = {}
const FILTER_OPS := [["eq", "= equals"], ["ne", "!= not equals"],
	["gt", "> greater than"], ["gte", ">= at least"], ["lt", "< less than"],
	["lte", "<= at most"], ["contains", "contains"],
	["in", "in list (a, b, c)"], ["not_in", "not in list (a, b, c)"],
	["empty", "is empty"], ["not_empty", "is not empty"]]
const BULK_ACTIONS := ["Set value", "Add to numeric", "Multiply numeric by %",
	"Reset to column default", "Set from formula…"]
# Graph resolution for the Curve preview: denser than the report's
# sample count so step/catmull_rom shapes read as shapes, while the
# report table stays at the count the user asked for.
const CURVE_PREVIEW_STEPS := 97
# Bounds for the rename reference scan (see _scan_referrers): a
# rename must never turn into a whole-project crawl. Past a cap
# the scan reports itself incomplete instead of silently
# claiming no table references the id.
const RENAME_SCAN_MAX_ENTRIES := 30000
const RENAME_SCAN_MAX_TRES := 4000
const RENAME_SCAN_MAX_RES := 128
const RENAME_SCAN_MAX_CANDIDATES := 256
# --- Workspace tools and file persistence ---
# Lock, conditional-format rules: stored IN the table file
# (table.editor_meta["locked"] / ["cond_rules"]) when the core
# provides editor_meta, so they travel with the .tres. Tables
# without it in the file (old tables) fall back to the per-path
# project editor metadata, and the next save writes them into
# the file. Unsaved tables keep both for the session; Save As
# adopts them under the new path and into the file.
var locked: bool = false
var _meta_dirty: bool = false  # editor_meta changed since save
# Canonical editor_meta (lock + rules) as of the last
# save/open: returning to it (Lock then unlock) clears
# the meta dirty flag instead of leaving a phantom *.
var _saved_editor_meta: Dictionary = {}
var _meta_dirty_forced: bool = false  # a save failed
var _locked_by_path: Dictionary = {}
var lock_btn: Button
var _sort_view_only: bool = false  # locked sort: view order only
var cond_rules: Array = []  # [{column, op, value, role}]
# Rules explicitly removed/cleared this session: undo/redo
# restores editor_meta from a snapshot taken before the
# removal, and the meta union must not resurrect them.
# Re-adding a rule clears its tombstone; a table swap too.
var _cond_rules_deleted: Array = []
var _cond_rules_by_path: Dictionary = {}
# Duplicate rules cleaned at load, not yet told to the
# user: the rules dialog names them once, then clears.
var _cond_dupes_removed: int = 0
var cond_dialog: AcceptDialog
var cond_list: ItemList
var cond_col_pick: OptionButton
var cond_op_pick: OptionButton
var cond_value: LineEdit
var cond_role_pick: OptionButton
var cond_msg: Label
var cond_remove_btn: Button
var cond_add_btn: Button
var cond_clear_all_btn: Button
const COND_OPS := [["gt", "> greater than"], ["lt", "< less than"],
	["eq", "= equals"], ["contains", "contains"]]
const COND_ROLES := ["warning", "error", "accent"]
# Column categories (col["category"], schema dict passthrough):
# header/Row Editor show it; the filter hides other columns.
var category_filter: String = ""
var _category_filter_set: bool = false  # "" alone = uncategorized
var category_dialog: AcceptDialog
var category_pick: OptionButton
var category_msg: Label
# Session change history (never saved): capped log + dialog.
var _history: Array = []  # [{time, action, detail}]
const HISTORY_MAX := 200
var history_dialog: AcceptDialog
var history_label: RichTextLabel
var history_copy_btn: Button
var history_clear_btn: Button
# Relationship graph dialog + XLSX import/export, reached
# through the sibling modules datum_relationships.gd and
# datum_xlsx.gd. The adapters below are has_method-guarded: if a
# module is absent, the relationship list is computed inline
# from ref columns and the XLSX actions refuse by name, so the
# editor still opens and works. Overrides exist for headless
# tests.
var relationship_dialog: AcceptDialog
var relationship_label: RichTextLabel
var relationship_graph_view: Control
var relationship_copy_btn: Button
var relationship_mermaid_btn: Button
var _rel_shown_text: String = ""
var _rel_shown_mermaid: String = ""
var _xlsx_script_override: Script
var _relationships_script_override: Script
var _module_script_cache: Dictionary = {}
const XLSX_MODULE_PATH := "res://addons/datum/datum_xlsx.gd"
const RELATIONSHIPS_MODULE_PATH := "res://addons/datum/datum_relationships.gd"
const GRAPH_VIEW_MODULE_PATH := "res://addons/datum/datum_graph_view.gd"
const EXTENSION_MODULE_PATH := "res://addons/datum/datum_extension.gd"
# Custom cell editors (DatumExtensions.register_cell_editor):
# predicate matches cached per column signature + registry
# generation (cleared on refresh, so predicates re-run then, not
# per cell); failure status lines said once per distinct error
# so a broken factory on a 100-row page does not spam per cell.
var _extension_inst_cache: Object
var _focused_custom: Control  # root of the focused custom cell
var _custom_candidate_cache: Dictionary = {}
var _custom_generation_seen: int = -1
var _custom_any: bool = false  # any cell editor registered
var _custom_failure_said: Dictionary = {}
var _custom_syncing: bool = false  # inside set_cell_value()
# CSV/JSON source watch: after an import/merge this session the
# source file's mtime is polled; a change only offers a
# one-click Re-merge (footer buttons + status), never merges
# silently and never fights undo/dirty (dirty needs a 2nd click).
var _watch_file: String = ""
var _watch_kind: String = ""  # csv / json / xlsx
var _watch_mtime: int = 0
var _watch_pending: bool = false
var _watch_dirty_armed: bool = false
var _watch_timer: Timer
var _import_note: String = ""  # encoding note for the status line
var watch_remerge_btn: Button
var watch_dismiss_btn: Button
# Export-column selection (dialog checkboxes -> file dialog).
var export_cols_dialog: AcceptDialog
var export_cols_box: VBoxContainer
var export_cols_checks: Array = []  # [{name, check}]
var export_cols_count: Label
var _export_columns: Array = []
var _export_cols_json: bool = false
# Types the editor offers in its dropdowns beyond the plain
# scalar set (nested arrays ride element_type="array" +
# inner_type). _type_needs_core() refuses any of these with a
# clear message if the core does not support it, instead of
# surfacing a core unknown-type error.
const EDITOR_EXTRA_TYPES := ["stringname", "random_range",
	"struct", "curve", "gradient"]
# Curve / gradient cell editor dialogs: a working
# copy is edited (draggable points / stops) and Apply commits
# it through _set_cell as one undo step; Cancel discards.
var curve_cell_dialog: AcceptDialog
var curve_cell_graph: EditorCurveGradient.CurveCellGraph
var curve_cell_rows: VBoxContainer
var curve_cell_msg: Label
var curve_cell_apply_btn: Button
var curve_cell_easing_pick: OptionButton   # cell easing
var _curve_cell_target: Array = []  # [rid, column]
# when the dialog edits a curve/gradient nested inside
# a struct field (or array element) instead of a whole column,
# Apply hands the new value to this callable (returns committed)
# instead of _set_cell on the column. Empty = column cell.
var _curve_cell_apply: Callable
var gradient_cell_dialog: AcceptDialog
var gradient_cell_strip: EditorCurveGradient.GradientStrip
var gradient_cell_rows: VBoxContainer
var gradient_cell_msg: Label
var gradient_cell_apply_btn: Button
var _gradient_cell_target: Array = []  # [rid, column]
var _gradient_cell_apply: Callable
var _gradient_cell_stops: Array = []  # working [[offset, "#hex"], ...]

## Read-only curve graph for the Curve dialog: the sampled polyline
## (exactly DatumTable.sample_curve() output), authored row points as
## markers, grid/axes and min/max labels. Colors derive from the
## Label font color + editor accent, so it reads on dark and light
## themes alike. Pure view: it never touches the table.
class CurveGraph:
	extends Control
	# Authored markers actually drawn: past a few hundred the dots
	# overlap into a solid band on a ~640px plot, and drawing one
	# circle+arc per row of a 10k-row table cost more than the
	# curve itself. Strided evenly, first/last always drawn; the
	# report still names the true authored count.
	const MAX_DRAWN_MARKERS := 400
	var samples: Array = []  # [{x, value}] from sample_curve()
	var points: Array = []  # [{id, key, value}] authored rows
	var key_name: String = ""
	var value_name: String = ""
	var empty_text: String = ""
	# Bounds/label extremes measured once in set_curve(). They would
	# otherwise be recomputed inside to_plot() — i.e. once per sample and
	# once per authored marker, each scan O(rows): a 1k-row curve would take
	# seconds to draw, 10k would effectively hang the dialog.
	var _bounds := Rect2(0, 0, 1, 1)
	var _y_min := 0.0
	var _y_max := 0.0
	var _left_margin := 64.0
	# Authored-point extremes, reused while the same points Array
	# object is handed back (the editor's cached curve points):
	# From/To keystrokes change only the 97 samples, so rescanning
	# 10k authored points to re-measure them was the remaining
	# per-keystroke cost. Identity + size, as the core row index
	# verifies its cache; a new array always re-measures.
	var _measured_points: Array = []
	var _measured_points_size := -1
	var _points_x0 := INF
	var _points_x1 := -INF
	var _points_y0 := INF
	var _points_y1 := -INF

	func _init() -> void:
		custom_minimum_size = Vector2(EditorTheme._scaled(640.0),
			EditorTheme._scaled(240.0))
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_curve(p_samples: Array, p_points: Array,
			p_key: String, p_value: String) -> void:
		samples = p_samples
		points = p_points
		key_name = p_key
		value_name = p_value
		empty_text = ""
		_measure()
		queue_redraw()

	func clear_curve(message: String) -> void:
		samples = []
		points = []
		empty_text = message
		_bounds = Rect2(0, 0, 1, 1)
		_y_min = 0.0
		_y_max = 0.0
		_left_margin = EditorTheme._scaled(64.0)
		_measured_points = []
		_measured_points_size = -1
		queue_redraw()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()
		elif what == NOTIFICATION_THEME_CHANGED:
			# Label widths (hence the left margin) are font metrics.
			_update_left_margin()
			queue_redraw()

	## One pass over samples + authored points: data bounds (y gets
	## a little headroom so markers/overshoot are not glued to the
	## frame; a flat curve still gets a span) and the unpadded
	## y extremes the min/max labels print.
	func _measure() -> void:
		if samples.is_empty():
			_bounds = Rect2(0, 0, 1, 1)
			_y_min = 0.0
			_y_max = 0.0
			_left_margin = EditorTheme._scaled(64.0)
			return
		var x0 := INF
		var x1 := -INF
		var y0 := INF
		var y1 := -INF
		for s in samples:
			x0 = minf(x0, float(s.x)); x1 = maxf(x1, float(s.x))
			y0 = minf(y0, float(s.value)); y1 = maxf(y1, float(s.value))
		if not (is_same(points, _measured_points)
				and points.size() == _measured_points_size):
			_points_x0 = INF; _points_x1 = -INF
			_points_y0 = INF; _points_y1 = -INF
			for p in points:
				_points_x0 = minf(_points_x0, float(p.key))
				_points_x1 = maxf(_points_x1, float(p.key))
				_points_y0 = minf(_points_y0, float(p.value))
				_points_y1 = maxf(_points_y1, float(p.value))
			_measured_points = points
			_measured_points_size = points.size()
		if not points.is_empty():
			x0 = minf(x0, _points_x0); x1 = maxf(x1, _points_x1)
			y0 = minf(y0, _points_y0); y1 = maxf(y1, _points_y1)
		_y_min = y0
		_y_max = y1
		if x1 - x0 <= 0.0:
			var pad_x := maxf(1.0, absf(x0) * 0.1)
			x0 -= pad_x; x1 += pad_x
		var pad_y := (y1 - y0) * 0.08
		if pad_y <= 0.0:
			pad_y = maxf(1.0, absf(y0) * 0.1)
		_bounds = Rect2(x0, y0 - pad_y, x1 - x0,
			(y1 - y0) + pad_y * 2.0)
		_update_left_margin()

	## The fixed 64px left margin clipped wide y labels (a value
	## like -1234567890123 measures ~100px, so its label started
	## off-graph). Size the margin to the widest label instead.
	func _update_left_margin() -> void:
		_left_margin = EditorTheme._scaled(64.0)
		if samples.is_empty() or not is_inside_tree():
			return
		var font := get_theme_default_font()
		if font == null:
			return
		var fs := maxi(11, get_theme_default_font_size() - 3)
		for v in [_y_min, _y_max]:
			var tw := font.get_string_size(_num(v),
				HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			_left_margin = maxf(_left_margin,
				tw + EditorTheme._scaled(12.0))

	func data_bounds() -> Rect2:
		return _bounds

	## Pixel rect the data maps into (margins leave room for the
	## min/max labels on the left and bottom).
	func plot_rect() -> Rect2:
		var w := maxf(size.x, custom_minimum_size.x)
		var h := maxf(size.y, custom_minimum_size.y)
		var left := minf(_left_margin,
			maxf(w * 0.35, EditorTheme._scaled(64.0)))
		return Rect2(left, EditorTheme._scaled(14.0),
			maxf(w - left - EditorTheme._scaled(20.0),
				EditorTheme._scaled(10.0)),
			maxf(h - EditorTheme._scaled(46.0),
				EditorTheme._scaled(10.0)))

	func to_plot(x: float, y: float) -> Vector2:
		var b := data_bounds()
		var r := plot_rect()
		var u := (x - b.position.x) / b.size.x
		var v := (y - b.position.y) / b.size.y
		return Vector2(r.position.x + u * r.size.x,
			r.position.y + (1.0 - v) * r.size.y)

	func sample_plot_points() -> PackedVector2Array:
		var b := data_bounds()
		var r := plot_rect()
		var out := PackedVector2Array()
		for s in samples:
			var u := (float(s.x) - b.position.x) / b.size.x
			var v := (float(s.value) - b.position.y) / b.size.y
			out.append(Vector2(r.position.x + u * r.size.x,
				r.position.y + (1.0 - v) * r.size.y))
		return out

	## Every authored point in plot pixels (the data; _draw()
	## strides this down to MAX_DRAWN_MARKERS).
	func point_plot_points() -> PackedVector2Array:
		var b := data_bounds()
		var r := plot_rect()
		var out := PackedVector2Array()
		for p in points:
			var u := (float(p.key) - b.position.x) / b.size.x
			var v := (float(p.value) - b.position.y) / b.size.y
			out.append(Vector2(r.position.x + u * r.size.x,
				r.position.y + (1.0 - v) * r.size.y))
		return out

	## The markers _draw() actually paints: all of them on a
	## normal table, an even stride (first/last included) past
	## MAX_DRAWN_MARKERS, where dots would overlap anyway.
	func drawn_marker_points() -> PackedVector2Array:
		if points.size() <= MAX_DRAWN_MARKERS:
			return point_plot_points()
		var stride := int(ceil(float(points.size())
			/ float(MAX_DRAWN_MARKERS)))
		var b := data_bounds()
		var r := plot_rect()
		var out := PackedVector2Array()
		var i := 0
		while i < points.size():
			var p: Dictionary = points[i]
			var u := (float(p.key) - b.position.x) / b.size.x
			var v := (float(p.value) - b.position.y) / b.size.y
			out.append(Vector2(r.position.x + u * r.size.x,
				r.position.y + (1.0 - v) * r.size.y))
			i += stride
		if (points.size() - 1) % stride != 0:
			var last: Dictionary = points[points.size() - 1]
			out.append(to_plot(float(last.key), float(last.value)))
		return out

	static func _num(v: float) -> String:
		if not is_finite(v):
			return str(v)
		if absf(v) >= 1e15 or (v != 0.0 and absf(v) < 0.0001):
			return String.num_scientific(v)
		if v == floor(v):
			return str(int(v))
		var s := String.num(v, 4)
		while s.ends_with("0"):
			s = s.left(s.length() - 1)
		return s.trim_suffix(".")

	func _draw() -> void:
		var fg := get_theme_color("font_color", "Label")
		var accent := get_theme_color("accent_color", "Editor") \
			if has_theme_color("accent_color", "Editor") else fg
		# Authored-point markers: the editor's warning color; the
		# default theme has none, so rotate the accent's hue there.
		var marker := get_theme_color("warning_color", "Editor") \
			if has_theme_color("warning_color", "Editor") \
			else Color.from_hsv(0.08, maxf(accent.s, 0.7),
				maxf(accent.v, 0.85))
		var frame := Rect2(Vector2.ZERO, size)
		draw_rect(frame, Color(fg, 0.05))
		draw_rect(frame, Color(fg, 0.28), false, 1.0)
		var font := get_theme_default_font()
		var fs := maxi(11, get_theme_default_font_size() - 3)
		if samples.is_empty():
			if empty_text != "":
				var tw := font.get_string_size(empty_text,
					HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				draw_string(font,
					Vector2(maxf((size.x - tw) * 0.5,
					EditorTheme._scaled(8.0)), size.y * 0.5),
					empty_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
					Color(fg, 0.75))
			return
		var b := data_bounds()
		var r := plot_rect()
		# Grid + frame of the plot area.
		for i in 5:
			var gy := r.position.y + r.size.y * float(i) / 4.0
			var gx := r.position.x + r.size.x * float(i) / 4.0
			draw_line(Vector2(r.position.x, gy),
				Vector2(r.position.x + r.size.x, gy), Color(fg, 0.14), 1.0)
			draw_line(Vector2(gx, r.position.y),
				Vector2(gx, r.position.y + r.size.y), Color(fg, 0.14), 1.0)
		draw_rect(r, Color(fg, 0.4), false, 1.0)
		# Zero lines stand out when the span crosses them.
		if b.position.y < 0.0 and b.position.y + b.size.y > 0.0:
			var zy := to_plot(b.position.x, 0.0).y
			draw_line(Vector2(r.position.x, zy),
				Vector2(r.position.x + r.size.x, zy), Color(fg, 0.45), 1.0)
		if b.position.x < 0.0 and b.position.x + b.size.x > 0.0:
			var zx := to_plot(0.0, b.position.y).x
			draw_line(Vector2(zx, r.position.y),
				Vector2(zx, r.position.y + r.size.y), Color(fg, 0.45), 1.0)
		# The curve itself, then authored rows on top of it.
		var line := sample_plot_points()
		if line.size() >= 2:
			draw_polyline(line, accent, 2.0, true)
		for pos in drawn_marker_points():
			draw_circle(pos, EditorTheme._scaled(4.5), marker)
			draw_arc(pos, EditorTheme._scaled(4.5), 0.0, TAU, 24, Color(fg, 0.85), 1.2, true)
		# Min/max labels: data extremes (not the padded bounds),
		# measured once in set_curve().
		var label_col := Color(fg, 0.85)
		for pair in [[_y_max, to_plot(b.position.x, _y_max).y],
				[_y_min, to_plot(b.position.x, _y_min).y]]:
			var text := _num(float(pair[0]))
			var tw := font.get_string_size(text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string(font,
				Vector2(r.position.x - tw - EditorTheme._scaled(6.0), float(pair[1]) + fs * 0.35),
				text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, label_col)
		var x0_text := _num(b.position.x)
		var x1_text := _num(b.position.x + b.size.x)
		var bottom := r.position.y + r.size.y + fs \
			+ EditorTheme._scaled(6.0)
		draw_string(font, Vector2(r.position.x, bottom), x0_text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, fs, label_col)
		var x1_w := font.get_string_size(x1_text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font,
			Vector2(r.position.x + r.size.x - x1_w, bottom), x1_text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, fs, label_col)
		# Axis names: value top-left inside, key bottom-right.
		if value_name != "":
			draw_string(font, r.position + Vector2(EditorTheme._scaled(6.0),
					fs + EditorTheme._scaled(2.0)), value_name,
				HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(accent, 0.95))
		if key_name != "":
			var kw := font.get_string_size(key_name,
				HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string(font,
				Vector2(r.position.x + r.size.x - kw,
					r.position.y + r.size.y
					- EditorTheme._scaled(6.0)),
				key_name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, label_col)

## CurveCellGraph / GradientStrip live in
## datum_editor_curve_gradient.gd; these subclasses keep the
## names resolving here.
class CurveCellGraph:
	extends EditorCurveGradient.CurveCellGraph

class GradientStrip:
	extends EditorCurveGradient.GradientStrip

## Empty spreadsheet rows under the data: faint alternating bands
## with the grid's own column rules, so a 7-row table fills its
## pane like a sheet instead of ending in a dark void. The first
## band is a ghost row: a muted "+ Double-click to add
## a row" hint, and double-clicking the empty area adds a row —
## the spreadsheet gesture a first-time user tries before searching
## the toolbar. Single clicks pass through untouched (scrolling
## and click-away keep working); zero height once real rows fill
## the pane.
class GridFiller:
	extends Control
	# Set from the derived palette by _sync_grid_filler() before
	# first draw; transparent until then, never a baked color.
	var band_a := Color(0, 0, 0, 0)
	var band_b := Color(0, 0, 0, 0)
	var rule := Color(0, 0, 0, 0)
	var hint_color := Color(0, 0, 0, 0)
	var hint_text := ""
	var row_h := 31.0
	var first_band := 0  # parity of the first empty row
	# Frozen id column, in this filler's content coordinates:
	# while scrolled sideways the pinned ids cover everything
	# left of frozen_offset + frozen_width on screen, so the
	# ghost hint starts right of them and column rules under
	# them are not drawn (they read as stray lines inside the
	# id column). Set by _apply_frozen_id, which also redraws.
	var frozen_offset := 0.0
	var frozen_width := 0.0
	# While a column drag runs, its separator lights up
	# through the empty bands too (the header grip alone
	# left the eye to guess where the edge was below the
	# last data row). -1 = no drag.
	var drag_x := -1.0
	var drag_color := Color(0, 0, 0, 0)

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_EXPAND_FILL

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()

	func _draw() -> void:
		if size.y <= 0.0 or size.x <= 0.0:
			return
		# Unreal system: the list ends at the last row; below it
		# is one plain surface, not ghost spreadsheet cells.
		# Only the first empty band keeps a hairline so the
		# double-click-to-add hint still reads as a row door.
		draw_rect(Rect2(Vector2.ZERO, size), Color(band_a, 0.72))
		if hint_text != "" and size.y >= row_h:
			draw_line(Vector2(0, row_h - 0.5),
				Vector2(size.x, row_h - 0.5), rule, 1.0)
		# Ghost-row hint in the first empty band, theme font and
		# muted palette color only; hidden while locked (the
		# editor clears hint_text) or when no full band fits.
		if hint_text != "" and size.y >= row_h:
			var font := get_theme_default_font()
			var font_size := get_theme_default_font_size()
			if font and font_size > 0:
				draw_string(font,
					Vector2((frozen_offset + frozen_width + 10.0)
						if frozen_offset > 0.0 else 10.0,
						row_h * 0.5
						+ font.get_ascent(font_size) * 0.5),
					hint_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0,
					font_size, hint_color)
		if drag_x >= 0.0 and drag_x < size.x and not (
				frozen_offset > 0.0
				and drag_x < frozen_offset + frozen_width - 0.5):
			draw_line(Vector2(drag_x, 0),
				Vector2(drag_x, size.y), drag_color, 2.0)

	# Column rules exactly on the header/cell panels' right
	# hairline (the sibling grid above us in the same VBox):
	# the panel border occupies the last pixel inside its
	# rect, so the rule sits at right - 0.5, not past the
	# edge — the separator then runs as one line through
	# header, data rows, the last-row boundary and this
	# empty filler, with no step at the boundary.
	func rule_xs() -> Array:
		var xs: Array = []
		var parent := get_parent()
		if parent and parent.get_child_count() > 0:
			var g := parent.get_child(0)
			if g is GridContainer and (g as GridContainer).columns > 0:
				var cols := (g as GridContainer).columns
				for k in mini(cols, g.get_child_count()):
					var cell := g.get_child(k) as Control
					if cell:
						var x := cell.position.x + cell.size.x - 0.5
						# Rules of columns sliding under the pinned
						# ids would draw inside the id column's
						# ghost area; the id header's own rule (at
						# the frozen edge) stays.
						if x > 0.0 and x < size.x and not (frozen_offset > 0.0 and x < frozen_offset + frozen_width):
							xs.append(x)
		return xs

## Column-drag edge, one continuous line over the whole
## grid pane (header, every row, empty sheet below):
## the grip highlight alone lit only the header and the
## filler line only the bands under the last row, so the
## white edge read as clipped at the first data row and
## offset from the separator it was dragging. x is in
## pane coordinates, set from the header's live right
## edge on every drag motion (same frame as the layout).
class DragLine:
	extends Control
	var line_x := -1.0
	var line_color := Color(0, 0, 0, 0)
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_FULL_RECT)
	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()
	func _draw() -> void:
		if line_x >= 0.0 and line_x < size.x and size.y > 0.0:
			draw_line(Vector2(line_x, 0.0),
				Vector2(line_x, size.y), line_color, 2.0)

## One soft shadow under the whole stuck header band,
## drawn as a short vertical gradient in the grid pane
## (not in the scroll content). Per-header-panel
## StyleBox shadows stacked at every column seam — each
## panel cast sideways into its neighbour — and read as
## a heavy doubled band; a single strip cannot seam.
class StickyShadow:
	extends Control
	var shadow_color := Color(0, 0, 0, 0.22)
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false
	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()
	func _draw() -> void:
		if size.x <= 0.0 or size.y <= 0.0:
			return
		var steps := int(size.y)
		for i in steps:
			var t := float(i) / maxf(float(steps), 1.0)
			var c := shadow_color
			c.a *= (1.0 - t) * (1.0 - t)
			draw_rect(Rect2(0.0, float(i), size.x, 1.0), c)

## Unsaved-row dot, drawn — not a "●" Label. One text
## label per shown row forced a font-fallback shaping
## pass per row on every grid rebuild (measured ~20 ms
## a label headless: a 100-row page paid ~2 s of its
## refresh for dots that are usually invisible, alpha
## 0). A drawn circle costs nothing, keeps the same
## slot width, and takes the accent from the palette.
class UnsavedDot:
	extends Control
	var dot_color := Color(0, 0, 0, 0)
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()
	func _draw() -> void:
		if size.x <= 0.0 or size.y <= 0.0:
			return
		draw_circle(size * 0.5,
			minf(size.x, size.y) * 0.32, dot_color)

func _unsaved_dot() -> Control:
	var dot := UnsavedDot.new()
	dot.name = "UnsavedDot"
	dot.dot_color = _pal().accent
	var slot := _scaled(11.0)
	dot.custom_minimum_size = Vector2(slot, slot)
	return dot

func _ready() -> void:
	_build()
	_wire_browser_auto_update()
	# A blank table waits behind the browser so every action
	# has a table to act on, but the landing view is the
	# browser: choose an existing table or create one.
	new_table()
	_has_open_table = false
	show_table_browser(false)
	EditorTools.install(self)

## Theme/palette/style helpers live in datum_editor_theme.gd
## (static); these same-name wrappers pass the editor state
## they read. The palette cache
## and the source-theme override stay here: _pal() stores the
## derived palette back into _pal_cache, and _apply_theme()
## holds the applying-theme guard while the module installs
## the theme, then stores the palette/signature it returns.
func _editor_ui_ready() -> bool:
	return EditorTheme._editor_ui_ready()

func _editor_scale() -> float:
	return EditorTheme._editor_scale()

func _scaled(value: float) -> float:
	return EditorTheme._scaled(value)

func _scaled_int(value: float) -> int:
	return EditorTheme._scaled_int(value)

func _source_theme() -> Theme:
	return EditorTheme._source_theme(_theme_source_override)

func _src_has_color(color_name: String, type_name: String) -> bool:
	return EditorTheme._src_has_color(_theme_source_override,
		color_name, type_name)

func _src_color(pairs: Array) -> Color:
	return EditorTheme._src_color(_theme_source_override, pairs)

func _src_stylebox_bg(item: String, type_name: String) -> Color:
	return EditorTheme._src_stylebox_bg(_theme_source_override,
		item, type_name)

func _src_stylebox(item: String, type_name: String,
		margins: Vector4 = Vector4(-1, -1, -1, -1)) -> StyleBox:
	return EditorTheme._src_stylebox(_theme_source_override,
		item, type_name, margins)

func _semantic_color(editor_name: String, hue: float,
		accent: Color) -> Color:
	return EditorTheme._semantic_color(_theme_source_override,
		editor_name, hue, accent)

func _warn_color() -> Color:
	return EditorTheme._warn_color(_pal())

## The one interface geometry (design pixels; see
## datum_editor_theme.gd). The Edit-menu Compact rows
## toggle still densifies grid rows on top of it:
## _row_metrics folds it in for the grid.
func _style_metrics() -> Dictionary:
	return EditorTheme._style_metrics()

func _pal() -> Dictionary:
	_pal_cache = EditorTheme._pal(_pal_cache,
		_theme_source_override)
	return _pal_cache

func _ui_font_size() -> int:
	return EditorTheme._ui_font_size(_theme_source_override)

func _flat(bg: Color, border: Color = Color(0, 0, 0, 0),
		bw: int = 0, radius: int = 2,
		margins: Vector4 = Vector4(-1, -1, -1, -1)) -> StyleBoxFlat:
	return EditorTheme._flat(bg, border, bw, radius, margins)

func _button_radius() -> int:
	return EditorTheme._button_radius(
		_theme_source_override)

func _button_margins() -> Vector4:
	return EditorTheme._button_margins(
		_theme_source_override)

func _copy_colors(th: Theme, type_name: String,
		items: Array) -> void:
	EditorTheme._copy_colors(_theme_source_override, th,
		type_name, items)

func _apply_theme() -> void:
	_applying_theme = true
	var applied := EditorTheme._apply_theme(self, _pal_cache,
		_theme_source_override)
	var pal: Dictionary = applied[0]
	_pal_cache = pal
	_theme_applied = true
	_theme_signature = str(applied[1])
	_applying_theme = false
	_styleboxes.clear()
	_geometry_controls = EditorTheme._reapply_geometry(
		_geometry_controls)
	_reapply_themed_controls(pal)
	_style_dialogs()
	_sync_header_title()
	queue_redraw()


## Dialog chrome (native-theme dialog styling, appear
## animation, heading row + ? help, heading drag, report
## sizing) lives in datum_editor_dialog_chrome.gd (static);
## these wrappers pass the editor host and the heading /
## tween dictionaries it mutates in place. The heading
## drag state is reassigned, so it moves through get/set
## callables. The appear constants live in the module.
func _style_dialogs() -> void:
	EditorDialogChrome._style_dialogs(self,
		_theme_source_override, Callable(self, "_pal"),
		Callable(self, "_style_help_label"),
		Callable(self, "_all_dialogs"), confirm_save_btn,
		# Apply-forms get Cancel beside the primary action.
		[col_dialog, fill_dialog, rename_dialog, sheets_dialog,
			new_table_dialog, rename_row_dialog,
			category_dialog, export_cols_dialog,
			retype_dialog, curve_cell_dialog,
			gradient_cell_dialog],
		# Sharp too, but no added Cancel: live-apply forms
		# whose single button is Close (filter/cond/loc),
		# dialogs already carrying their own Cancel/Close
		# (replace, tex_grid, bulk — native Apply/Cancel
		# footer built in), the palette (Esc/X only), and the
		# merge/migration confirmations. Reports
		# (Help/Validation/stats/compare/...) stay native.
		[confirm_dialog, clear_rows_dialog,
			_browser_delete_dialog,
			rename_refs_dialog, filter_dialog,
			replace_dialog, cond_dialog, loc_dialog,
			palette_dialog, tex_grid_dialog, bulk_dialog,
			merge_preview_dialog, migration_dialog],
		_appear_tweens, _dialog_headings, _dialog_head_rows,
		_dialog_help_btns,
		_dialog_close_btns, _dialog_bodies,
		func(): return _dialog_drag,
		func(v: Dictionary): _dialog_drag = v)

func _wire_dialog_appear(dlg: AcceptDialog) -> void:
	EditorDialogChrome._wire_dialog_appear(self, dlg,
		_appear_tweens, func(): return _pal())

func _dialog_appear_targets(dlg: AcceptDialog) -> Array:
	return EditorDialogChrome._dialog_appear_targets(dlg)

func _reset_dialog_appear(dlg: AcceptDialog) -> void:
	EditorDialogChrome._reset_dialog_appear(dlg)

func _animate_dialog_in(dlg: AcceptDialog) -> void:
	EditorDialogChrome._animate_dialog_in(self, dlg,
		dlg.position, _appear_tweens)

func _animate_dialog_out(dlg: AcceptDialog) -> void:
	EditorDialogChrome._animate_dialog_out(dlg)

func _stop_appear(win: Window) -> void:
	EditorDialogChrome._stop_appear(win, _appear_tweens)

func _wire_menu_appear(pop: PopupMenu) -> void:
	EditorDialogChrome._wire_menu_appear(self, pop,
		_appear_tweens)

func _animate_menu_in(pop: PopupMenu) -> void:
	EditorDialogChrome._animate_menu_in(self, pop,
		_appear_tweens)

func _menu_slide_home(pop: PopupMenu, rise: int) -> void:
	EditorDialogChrome._menu_slide_home(self, pop, rise,
		_appear_tweens)

func _ensure_dialog_heading(dlg: AcceptDialog) -> void:
	EditorDialogChrome._ensure_dialog_heading(self, dlg,
		_theme_source_override, Callable(self, "_pal"),
		_dialog_headings, _dialog_head_rows, _dialog_help_btns,
		_dialog_close_btns, _dialog_bodies,
		func(): return _dialog_drag,
		func(v: Dictionary): _dialog_drag = v)

func _dialog_help(dlg: AcceptDialog, text: String) -> void:
	EditorDialogChrome._dialog_help(dlg, text,
		_dialog_headings, _dialog_head_rows, _dialog_help_btns,
		_dialog_bodies, _dialog_close_btns)

func _close_dialog(dlg: AcceptDialog) -> void:
	EditorDialogChrome._close_dialog(dlg,
		func(v: Dictionary): _dialog_drag = v)

func _dialog_heading_input(dlg: AcceptDialog,
		event: InputEvent) -> void:
	EditorDialogChrome._dialog_heading_input(dlg, event,
		func(): return _dialog_drag,
		func(v: Dictionary): _dialog_drag = v)

func _sync_dialog_heading(dlg: AcceptDialog) -> void:
	EditorDialogChrome._sync_dialog_heading(dlg,
		_dialog_headings, _dialog_head_rows, _dialog_help_btns,
		_dialog_bodies, _dialog_close_btns)

func _size_report(label: RichTextLabel, text: String,
		max_width: float = 0.0) -> void:
	EditorDialogChrome._size_report(label, text, max_width)

func _theme_sig(pal: Dictionary) -> String:
	return EditorTheme._theme_sig(pal,
		_theme_source_override)

## Register a static control whose per-control color/stylebox
## overrides must follow theme changes. Kinds: "surface"
## (data=[edge_bottom, margins]), "header2" (Row Editor header),
## "colors" (data={item: pal_key}), "search" (native field box),
## "grid_scroll" (hairline backdrop for the 1px grid rules).
## The reapply itself lives in datum_editor_theme.gd (static);
## it returns the still-alive entries for the wrapper to store.
func _watch_themed(ctrl: Control, kind: String,
		data: Variant = null) -> void:
	# Style only the new entry: reapplying the WHOLE registry
	# per registration made browser rebuilds quadratic (120
	# rows x ~5 watches, each restyling every static control
	# and every row built so far — a multi-minute freeze at
	# the 120-table cap, and auto-refresh rebuilds it on
	# every save). _apply_theme still reapplies everything
	# on a real theme change. Dead entries (rebuilt rows)
	# are pruned in bulk so the registry cannot grow without
	# bound between theme changes.
	if _themed_controls.size() > 2000:
		_themed_controls = _themed_controls.filter(
			func(e): return is_instance_valid(e[0]))
	var entry := [ctrl, kind, data]
	_themed_controls.append(entry)
	EditorTheme._reapply_themed_controls(_pal(), [entry],
		_theme_source_override,
		Callable(self, "_style_cta"),
		Callable(self, "_style_browser_view_btn"),
		Callable(self, "_style_browser_card"))

## Register static geometry a theme change must move:
## a container separation or a minimum height, stored
## at its established value. Unlike _watch_themed this does
## not reapply on registration (buttons register in
## bulk while the grid rebuilds); _apply_theme reapplies
## and prunes the whole registry.
func _watch_geometry(ctrl: Control, kind: String,
		data: Variant = null) -> void:
	if _geometry_controls.size() > 6000:
		_geometry_controls = _geometry_controls.filter(
			func(e): return is_instance_valid(e[0]))
	_geometry_controls.append([ctrl, kind, data])

## Set a container separation at its established
## value and register it for theme changes.
func _sep(ctrl: Control, classic_px: float,
		prop: String = "separation") -> void:
	ctrl.add_theme_constant_override(prop,
		_scaled_int(classic_px
			* float(_style_metrics().sep_factor)))
	_watch_geometry(ctrl, "sep", [prop, classic_px])

func _reapply_themed_controls(pal: Dictionary) -> void:
	_themed_controls = EditorTheme._reapply_themed_controls(
		pal, _themed_controls, _theme_source_override,
		Callable(self, "_style_cta"),
		Callable(self, "_style_browser_view_btn"),
		Callable(self, "_style_browser_card"))

func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and _theme_applied \
			and not _applying_theme and is_inside_tree():
		# Editor theme/accent/scale changed under us (or we just
		# entered the editor tree with fallback colors): re-derive
		# everything and repaint, preserving the edited cell.
		# Only the colours follow the editor; the one
		# interface geometry never moves.
		_pal_cache.clear()
		if _theme_sig(_pal()) != _theme_signature:
			_apply_theme()
			if status and status.text != "":
				_say(status.text)
			if grid and table:
				_preserve_focus()
				refresh()
	elif what == NOTIFICATION_VISIBILITY_CHANGED and visible:
		# Main-screen switch back to Datum (the plugin hook covers
		# _make_visible; this covers the container toggling visibility
		# itself).
		_on_screen_shown()
	elif what == NOTIFICATION_RESIZED:
		queue_redraw()
		# Header shedding queues deferred: a resize
		# storm during editor layout must coalesce to
		# one sync per frame, not recurse through
		# minimum-size updates until the queue overflows
		# (narrow main screen, docked editor).
		_sync_toolbar_compact(true)
		# A resize re-sorts the grid container, which resets
		# the frozen id panels to their column slot.
		_apply_frozen_id.call_deferred()

## The screen's own backdrop: the editor background behind every
## row of the layout, so no default-grey gaps show between panels.
func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), _pal().bg)

## A styled surface band (head / toolbar / footer / Row Editor):
## dock-surface fill, hairline edge, snug content margins.
## Registered so a theme change repaints it (the old palette
## froze these at build time — dark bands on the light editor).
func _surface_panel(edge_bottom: bool = true,
		margins: Vector4 = Vector4(10, 5, 10, 5)) -> PanelContainer:
	var panel := PanelContainer.new()
	_watch_themed(panel, "surface", [edge_bottom, margins])
	return panel

func _muted_label(text: String, size_px: int = 12) -> Label:
	var l := Label.new(); l.text = text
	l.add_theme_color_override("font_color", _pal().muted)
	l.add_theme_font_size_override("font_size",
		_scaled_int(float(size_px)))
	return l

## icon is one EditorIcons name or an Array of names tried in
## order (the editor theme has no "Undo" icon — only "Redo"
## and the RotateLeft/RotateRight pair — so a single guessed
## name silently left Undo word-only beside an icon-only Redo).
func _btn(text: String, fn: Callable, tooltip: String = "", icon: Variant = "") -> Button:
	var b := Button.new(); b.text = text; b.pressed.connect(fn)
	b.custom_minimum_size.y = _scaled(
		float(_style_metrics().btn_h))
	_watch_geometry(b, "btn_h")
	if tooltip != "": b.tooltip_text = tooltip
	var names: Array = icon if icon is Array \
		else [icon] if str(icon) != "" else []
	for icon_name in names:
		if has_theme_icon(str(icon_name), "EditorIcons"):
			b.icon = get_theme_icon(str(icon_name), "EditorIcons")
			break
	return b

## Empty-state call to action: a proper raised button, not the
## flat text style every toolbar/cell button uses (the derived
## theme makes Button normal transparent, so "+ Add Column" on
## a new table read as a label, not the next step). The raised
## boxes are the source theme's OWN Button styleboxes copied
## live (editor theme in the editor, default theme standalone)
## with roomier padding — native in dark/light/custom themes,
## zero hardcoded colors. Rebuilt with the grid on theme
## change, so no registration is needed.
func _cta_btn(text: String, fn: Callable,
		tooltip: String = "") -> Button:
	var b := _btn(text, fn, tooltip)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size.y = _scaled(
		float(_style_metrics().cta_h))
	_watch_geometry(b, "cta_h")
	_style_cta(b)
	return b

## CTA look from the live editor theme (grid CTAs rebuild
## with refresh, so no registration is needed).
func _style_cta(b: Button) -> void:
	var pad := float(_style_metrics().pad_factor)
	var margins := Vector4(_scaled(14.0 * pad),
		_scaled(6.0 * pad), _scaled(14.0 * pad),
		_scaled(6.0 * pad))
	var pal := _pal()
	var fallbacks := {
		"normal": _flat(pal.hover, Color(0, 0, 0, 0), 0,
			_button_radius(), margins),
		"hover": _flat(pal.pressed, Color(0, 0, 0, 0), 0,
			_button_radius(), margins),
		"pressed": _flat(pal.pressed, Color(0, 0, 0, 0), 0,
			_button_radius(), margins),
		"hover_pressed": _flat(pal.pressed, Color(0, 0, 0, 0), 0,
			_button_radius(), margins),
		"disabled": _flat(pal.surface, Color(0, 0, 0, 0), 0,
			_button_radius(), margins),
	}
	# The editor's own Button boxes, copied live, in
	# every family — Godot's own radius and fill, but
	# borderless: the native box's pale edge (and the
	# old focus outline, since the empty-state CTA
	# takes focus on landing) read as a stray white
	# frame around Add Column / Add Row.
	for state in fallbacks:
		var sb = _src_stylebox(state, "Button", margins)
		if sb is StyleBoxFlat:
			sb = (sb as StyleBoxFlat).duplicate()
			(sb as StyleBoxFlat).set_border_width_all(0)
			(sb as StyleBoxFlat).shadow_size = 0
		b.add_theme_stylebox_override(state,
			sb if sb != null else fallbacks[state])
	# Hover must differ from rest: the source theme's
	# Button hover differed from normal mainly by its
	# border, so stripping the border left hover ==
	# normal and the CTA gave no hover feedback at all.
	# Derive the step from the normal fill itself
	# (lighter on dark themes, darker on light), still
	# borderless. The step stays slight: every CTA —
	# top New Table, empty-state New Table / Import
	# file, Add Column — rests at the exact same
	# copied Button fill, and hover only nudges it.
	# A bigger step (0.10) plus the old focus overlay
	# made the centred buttons read far lighter than
	# the identical button in the toolbar above.
	var normal_sb := b.get_theme_stylebox("normal") \
		as StyleBoxFlat
	if normal_sb:
		var step := 0.035 if pal.surface.get_luminance() < 0.5 \
			else -0.03
		var rest_bg: Color = normal_sb.bg_color \
			if normal_sb.bg_color.a > 0.5 else pal.hover
		var hover_bg: Color = rest_bg.lightened(step)
		var press_bg: Color = rest_bg.lightened(step * 1.8)
		for state in ["hover", "hover_pressed"]:
			b.add_theme_stylebox_override(state,
				_flat(hover_bg, Color(0, 0, 0, 0), 0,
					_button_radius(), margins))
		b.add_theme_stylebox_override("pressed",
			_flat(press_bg, Color(0, 0, 0, 0), 0,
				_button_radius(), margins))
	# Focus is a translucent step, not an opaque fill
	# and not an outline. Godot draws the focus box
	# OVER normal/hover, so the old opaque pressed
	# fill masked hover completely whenever the CTA
	# held focus — and the empty-state CTA takes focus
	# on landing, so first hover after creating a
	# table showed no colour change until a dialog
	# had taken and returned focus. A translucent
	# overlay still marks keyboard landing, and the
	# hover fill underneath keeps showing through.
	# Barely-there overlay: at 0.16 the landing-focused
	# centre CTA sat visibly lighter than the same
	# button unfocused in the toolbar, which read as
	# a different colour entirely.
	var focus_overlay := Color(1, 1, 1, 0.025) \
		if pal.surface.get_luminance() < 0.5 \
		else Color(0, 0, 0, 0.02)
	b.add_theme_stylebox_override("focus",
		_flat(focus_overlay, Color(0, 0, 0, 0), 0,
			_button_radius(), margins))

## --- Toolbar menu bar (datum_editor_menus.gd) ---
## The implementation lives in datum_editor_menus.gd (static);
## these same-name wrappers pass the editor state it reads
## or replaces and the editor actions it calls back into,
## so call sites are unchanged. Menus are Godot's native
## MenuButton/PopupMenu; hovering a sibling switches while
## one menu is open, exactly like the editor's own bar.

func _menu(text: String, tooltip: String, items: Array) -> MenuButton:
	var mb := EditorMenus._menu(text, tooltip, items,
		Callable(self, "_watch_themed"),
		Callable(self, "_scaled"),
		Callable(self, "_sync_menus"))
	mb.custom_minimum_size.y = _scaled(
		float(_style_metrics().btn_h))
	_watch_geometry(mb, "btn_h")
	return mb

## Import/Export keep their own menus (whole-file actions).
func _file_menu(text: String, tooltip: String, items: Array) -> MenuButton:
	var mb := EditorMenus._file_menu(text, tooltip, items,
		Callable(self, "_watch_themed"),
		Callable(self, "_scaled"),
		Callable(self, "_sync_menus"))
	mb.custom_minimum_size.y = _scaled(
		float(_style_metrics().btn_h))
	_watch_geometry(mb, "btn_h")
	return mb

func _wire_menu_bar(menus: Array) -> void:
	EditorMenus._wire_menu_bar(self, menus,
		func(m: Array): _menu_bar = m,
		func(b: MenuButton): _menu_open_btn = b,
		func(): return _menu_open_btn,
		func(): return _menu_switching,
		Callable(self, "_set_menu_open_style"),
		Callable(self, "_menu_hover_switch"),
		Callable(self, "_menu_click_guard"))

func _menu_hover_switch(btn: MenuButton) -> void:
	EditorMenus._menu_hover_switch(btn,
		func(): return _menu_open_btn,
		func(b: MenuButton): _menu_open_btn = b,
		func(v: bool): _menu_switching = v,
		func(b: MenuButton): _menu_switched_to = b,
		func(t: int): _menu_switched_at = t)

func _set_menu_open_style(btn: MenuButton, on: bool) -> void:
	EditorMenus._set_menu_open_style(btn, on,
		Callable(self, "_scaled"), Callable(self, "_pal"),
		Callable(self, "_flat"),
		Callable(self, "_button_radius"))

func _process(_delta: float) -> void:
	EditorMenus._process(self, _delta,
		func(): return _menu_open_btn,
		func(): return _menu_bar,
		Callable(self, "_menu_hover_switch"))

func _menu_click_guard(btn: MenuButton) -> void:
	EditorMenus._menu_click_guard(btn,
		func(): return _menu_switched_to,
		func(b: MenuButton): _menu_switched_to = b,
		func(): return _menu_switched_at,
		func(b: MenuButton): _menu_open_btn = b)

func _build() -> void:
	_apply_theme()
	add_theme_constant_override("separation", 0)
	# Title band: what am I editing + search + help, on a solid
	# surface (Rename moved into the File menu with the other
	# whole-table actions).
	# One chrome surface for title + menus/toolbar:
	# two stacked bands with a hairline between read as two
	# toolbars; Unreal/Godot carry one. Rows stay separate
	# containers so header shedding and toolbar compaction
	# keep their measured widths.
	var head_panel := _surface_panel(true, Vector4(12, 4, 10, 4))
	add_child(head_panel)
	var chrome_box := VBoxContainer.new()
	chrome_box.add_theme_constant_override("separation",
		_scaled_int(2.0))
	head_panel.add_child(chrome_box)
	var head := HBoxContainer.new()
	_sep(head, 8.0)
	chrome_box.add_child(head)
	# Navigation first, far left where a back/home action
	# belongs, named for where it goes: every table in the
	# project. (After Search as "⌂ Tables" it would read as
	# a label, not the way out.)
	home_btn = _btn("← All Tables",
		func(): show_table_browser(),
		"All tables in this project — pick, create, open or import. The open table waits behind it, unsaved edits included")
	home_btn.size_flags_vertical = SIZE_SHRINK_CENTER
	head.add_child(home_btn)
	head.add_child(VSeparator.new())
	title_label = Label.new(); title_label.text = "Datum"
	title_label.size_flags_horizontal = SIZE_EXPAND_FILL
	title_label.size_flags_stretch_ratio = 3.0
	title_label.size_flags_vertical = SIZE_SHRINK_CENTER
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_label.add_theme_font_size_override("font_size",
		_ui_font_size() + _scaled_int(2.0))
	title_label.mouse_filter = MOUSE_FILTER_STOP
	title_label.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed \
				and event.double_click \
				and event.button_index == MOUSE_BUTTON_LEFT:
			title_label.accept_event()
			_begin_title_rename())
	head.add_child(title_label)
	title_edit = LineEdit.new()
	title_edit.visible = false
	title_edit.size_flags_horizontal = SIZE_EXPAND_FILL
	title_edit.size_flags_stretch_ratio = 3.0
	title_edit.size_flags_vertical = SIZE_SHRINK_CENTER
	EditorTheme._cap_width(title_edit, _scaled(340.0))
	title_edit.tooltip_text = "Table name — Enter renames (one Undo), Esc cancels"
	title_edit.text_submitted.connect(
		func(_t): _commit_title_rename())
	title_edit.gui_input.connect(func(event):
		if event is InputEventKey and event.pressed \
				and event.keycode == KEY_ESCAPE:
			title_edit.accept_event()
			_cancel_title_rename())
	title_edit.focus_exited.connect(func():
		if title_edit.visible:
			_cancel_title_rename())
	head.add_child(title_edit)
	# Row Type, Unreal-style top-right of the title band: the
	# generated row class every row follows, schema in tooltip.
	row_type_label = _muted_label("")
	row_type_label.size_flags_vertical = SIZE_SHRINK_CENTER
	row_type_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	EditorTheme._cap_width(row_type_label, _scaled(300.0))
	head.add_child(row_type_label)
	# Search shares the band with the title instead of pinning
	# 240px: at a narrow main-screen width (wide docks, small
	# window) the fixed box squeezed the title to an ellipsis
	# stub and set the whole screen's minimum width. It still
	# caps at a comfortable field width on a wide screen, and
	# the title (3:1 stretch) keeps the larger share.
	# Placeholder stays short: "Search rows… (Ctrl+F)" truncated
	# mid-chord ("Search rows... (Ctrl+") at docked width, the
	# common case. The tooltip below carries the chord.
	search = LineEdit.new(); search.placeholder_text = "Search rows…"; search.custom_minimum_size = Vector2(_scaled(150.0), _scaled(float(_style_metrics().btn_h)))
	_watch_geometry(search, "btn_h")
	EditorTheme._cap_width(search, _scaled(280.0))
	search.size_flags_horizontal = SIZE_EXPAND_FILL
	search.clear_button_enabled = true
	search.tooltip_text = "Filter rows by id or any cell value — every word must match somewhere in the row (sword epic = name + rarity) (Ctrl+F focuses here; Enter jumps to the first shown row; Esc clears selection / search / Filter / Category / view sort one layer at a time, then returns to the grid)"
	# Search keeps Godot's own inset field box (it is not a grid
	# cell), copied live from the editor LineEdit styleboxes.
	_watch_themed(search, "search")
	# Debounce: rebuilding the grid on every keystroke made typing in
	# search unusable on big tables.
	search_timer = Timer.new(); search_timer.one_shot = true; search_timer.wait_time = 0.15
	search_timer.timeout.connect(_on_search_timeout)
	add_child(search_timer)
	search.text_changed.connect(func(_t):
		# A full scan + rebuild on a big table costs far more
		# than a keystroke pause; wait longer there so typing
		# a word is one search, not one per letter.
		search_timer.wait_time = 0.35 if table \
			and table.rows.size() > 5000 else 0.15
		search_timer.start())
	search.gui_input.connect(func(event):
		if not (event is InputEventKey and event.pressed):
			return
		if event.keycode == KEY_ESCAPE and not event.ctrl_pressed \
				and not event.alt_pressed and not event.shift_pressed \
				and not event.meta_pressed and not event.echo:
			# The LineEdit eats Esc itself, so the whole Esc chain must run
			# here or clearing a Filter / Invalid only / Category view from
			# the search box is dead (only the search text and selection
			# would otherwise peel). Layers peel one at a time staying in
			# search; with nothing left, Esc leaves search back to the grid
			# cell.
			search.accept_event()
			if not _handle_escape(true):
				_leave_search()
		elif event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_DOWN] \
				and not event.ctrl_pressed and not event.alt_pressed \
				and not event.shift_pressed \
				and not event.meta_pressed and not event.echo:
			# Enter/Down in search lands on the first shown row,
			# ready to edit it.
			search.accept_event()
			_jump_from_search())
	head.add_child(search)
	actions_btn = _btn("Actions", _open_palette,
		"Find any Datum action by name (Ctrl+Shift+K) — every File / Import / Export / Edit / Analyze, toolbar, row and column action in one list; type pivot, merge, validate…", ["Tools", "GuiTabMenuHl", "Search"])
	head.add_child(actions_btn)
	help_btn = _btn("? Help", _open_help_dialog,
		"How Datum works: workflow, shortcuts, column types, runtime code", "Help")
	head.add_child(help_btn)
	# Toolbar: priority groups left to right (see the order
	# note at the groups below); menus together first.
	var bar_panel := head_panel  # merged chrome (above)
	var bar := HFlowContainer.new()
	toolbar_bar = bar
	_sep(bar, 2.0, "h_separation")
	_sep(bar, 2.0, "v_separation")
	chrome_box.add_child(bar)
	# Menu items carry explicit ids (their existing ids):
	# _sync_menus and tests key on them, so order inside a
	# menu is free to follow workflow priority. Labels stay
	# short — the explanation for each one lives in its item
	# tooltip (_sync_menus), which the Quick Actions palette
	# also searches, so a menu is a scannable list, not a
	# paragraph column.
	file_menu = _menu("File ▾",
		"Whole-table actions: table browser, new, open, save, reload, duplicate, rename", [
		["Table browser…", func(): show_table_browser(), 95],
		["-", null],
		["New table…", func(): _confirm_discard(_open_new_table_dialog), 0],
		["Open…", func(): _confirm_discard(func(): open_dialog.popup_centered_ratio(0.6)), 2],
		["-", null],
		["Save", save_table, 3],
		["Save As…", func(): _commit_then(func(): _popup_save_dialog()), 4],
		["Reload from file", reload_table, 5],
		["-", null],
		["Duplicate table", duplicate_table, 7],
		["Rename table…", _open_rename_dialog, 8],
		["Browse table file", browse_table_file, 90],
		["-", null],
		["Lock workspace", func(): set_locked(not locked), 10],
	])
	bar.add_child(file_menu)
	import_menu = _file_menu("Import ▾", "Replace this table with rows from a file (asks first if unsaved), or merge a file into it by row id", [
		["Import file…", func(): _popup_import("import_any"), 0],
		["-", null],
		["Merge file into table…", func(): _commit_then(func(): _configure_csv_dialog("merge_any", "Merge file into table", ["*.csv,*.json,*.yaml,*.yml,*.xml,*.html,*.toml,*.ini,*.cfg,*.properties,*.sql,*.lua,*.plist,*.gd,*.slk,*.dif,*.xlsx,*.ods,*.tres,*.res,*.datum ; CSV / JSON / YAML / XML / HTML / TOML / INI / SQL / Excel / ODS / Datum table"], FileDialog.FILE_MODE_OPEN_FILE, ""); csv_dialog.popup_centered_ratio(0.6)), 2],
		["Merge Google Sheet…", _open_sheets_dialog, 7],
		["-", null],
		# One action, not two names for it: a second "Reimport
		# last merged file (same as Re-merge)" item sat under
		# this one doing the identical thing (and duplicated
		# in Quick Actions). The toolbar keeps the short
		# "Reimport" word; this item's tooltip carries it as
		# a palette keyword.
		["Re-merge last file", _remerge_last, 6],
	])
	bar.add_child(import_menu)
	# Labels drop the repeated "Export" (the menu says it):
	# eleven "Export …" rows scanned as one blur. Groups:
	# whole table, part of the table, translations/code.
	# Tooltips keep the word for the Quick Actions palette.
	export_menu = _file_menu("Export ▾", "Write this table to a file for spreadsheets or tooling", [
		["CSV…", func(): _commit_then(func(): _configure_csv_dialog("export", "Export CSV file", ["*.csv ; CSV"], FileDialog.FILE_MODE_SAVE_FILE, _suggested_filename(".csv")); csv_dialog.popup_centered_ratio(0.6)), 0],
		["CSV (plain, for spreadsheets)…", func(): _commit_then(func(): _configure_csv_dialog("export_plain", "Export plain CSV file", ["*.csv ; CSV"], FileDialog.FILE_MODE_SAVE_FILE, _suggested_filename(".csv")); csv_dialog.popup_centered_ratio(0.6)), 1],
		["JSON…", func(): _commit_then(func(): _configure_csv_dialog("export_json", "Export JSON file", ["*.json ; JSON"], FileDialog.FILE_MODE_SAVE_FILE, _suggested_filename(".json")); csv_dialog.popup_centered_ratio(0.6)), 2],
		["XLSX (Excel)…", _open_xlsx_export, 91],
		["Binary (.datum)…", func(): _commit_then(func(): _configure_csv_dialog("export_datum", "Export binary table", ["*.datum ; Datum binary table"], FileDialog.FILE_MODE_SAVE_FILE, _suggested_filename(".datum")); csv_dialog.popup_centered_ratio(0.6)), 92],
		["-", null],
		["Selected/shown rows as CSV…", func(): _open_export_rows_dialog(false), 3],
		["Selected/shown rows as JSON…", func(): _open_export_rows_dialog(true), 4],
		["CSV (choose columns)…", func(): _open_export_cols_dialog(false), 7],
		["JSON (choose columns)…", func(): _open_export_cols_dialog(true), 8],
		["-", null],
		["Translations…", _open_localization_dialog, 93],
		["Translation CSV / PO…", open_translation_io_dialog, 94],
	])
	bar.add_child(export_menu)
	# Toolbar order is workflow priority, left to right:
	# menus (whole-table/edit/analyze actions together) |
	# Save + Undo/Redo (constant) | row actions (Add,
	# Duplicate, Remove, Copy, Paste) | schema + check
	# (Add Column, Validate) | rare actions (Browse,
	# Reimport, Lock — also in File/Import menus). The
	# flow container wraps at narrow widths, so overflow
	# lands on the lowest-priority group first.
	edit_menu = _menu("Edit ▾",
		"Schema, clipboard, find/replace, bulk and view tools", [
		["Add column…", func(): _open_col_dialog(), 0],
		["-", null],
		["Copy TSV", copy_rows_tsv, 2],
		["Cut TSV", cut_selected_tsv, 95],
		["Paste TSV", paste_rows_tsv, 3],
		["Find & Replace…", _open_replace_dialog, 4],
		["Bulk edit…", _open_bulk_dialog, 5],
		["-", null],
		["Filter…", _open_filter_dialog, 7],
		["Invalid only", func(): set_invalid_only(not invalid_only), 8],
		["Category filter…", _open_category_dialog, 14],
		["Freeze id column", func(): set_freeze_id(not freeze_id), 93],
		["Compact rows", func(): set_compact_rows(not compact_rows), 94],
		["-", null],
		["Group columns by category", group_columns_by_category, 15],
		["Generate Row Class (.gd)…", _on_generate_row_class, 10],
		["Schema migration…", func(): _commit_then(func(): migration_file_dialog.popup_centered_ratio(0.6)), 17],
		["-", null],
		["Clear all rows…", _open_clear_rows, 12],
	])
	# Invalid only is a view toggle: show its state as a check.
	edit_menu.get_popup().set_item_as_checkable(
		edit_menu.get_popup().get_item_index(8), true)
	for view_id in [93, 94]:
		edit_menu.get_popup().set_item_as_checkable(
			edit_menu.get_popup().get_item_index(view_id), true)
	bar.add_child(edit_menu)
	analyze_menu = _menu("Analyze ▾",
		"Read-only analysis — nothing is edited: compare with another table file, preview a curve (easing) between two numeric columns, cross-tab two columns (pivot: count/sum/avg/min/max/median/mode matrix), or map ref-column relationships between tables", [
		["Compare with table file…", func(): _commit_then(func(): compare_file_dialog.popup_centered_ratio(0.6)), 0],
		["Curve preview…", _open_curve_dialog, 2],
		["Pivot / cross-tab…", _open_pivot_dialog, 3],
		["Relationship graph…", _open_relationship_dialog, 92],
		["-", null],
		["Highlight outliers", func(): set_highlight_outliers(not highlight_outliers), 5],
		["Conditional formatting rules…", _open_cond_dialog, 6],
		["-", null],
		["Change history…", _open_history_dialog, 7],
		["-", null],
		["Composite Studio…", open_composite_studio, 94],
		["Audit Center…", open_audit_center, 95],
		["Go to table / row / column…", open_goto_dialog, 96],
		["Build data (.datum)…", open_build_dialog, 97],
		["Generated code check…", open_codegen_check, 98],
		["Extension actions…", _open_extension_dialog, 93],
	])
	analyze_menu.get_popup().set_item_as_checkable(
		analyze_menu.get_popup().get_item_index(5), true)
	bar.add_child(analyze_menu)
	# Shortcuts ride PopupMenu's own accelerator column
	# (right-aligned, muted, like Godot's menus), not
	# typed into the label where they broke the scan
	# column and the Quick Actions names.
	var accel := func(mb: MenuButton, id: int, key: int) -> void:
		var pop := mb.get_popup()
		pop.set_item_accelerator(pop.get_item_index(id), key)
	accel.call(file_menu, 3, KEY_MASK_CTRL | KEY_S)
	accel.call(file_menu, 4,
		KEY_MASK_CTRL | KEY_MASK_SHIFT | KEY_S)
	accel.call(edit_menu, 0,
		KEY_MASK_CTRL | KEY_MASK_ALT | KEY_ENTER)
	accel.call(edit_menu, 2, KEY_MASK_CTRL | KEY_C)
	accel.call(edit_menu, 95, KEY_MASK_CTRL | KEY_X)
	accel.call(edit_menu, 3, KEY_MASK_CTRL | KEY_V)
	accel.call(edit_menu, 4, KEY_MASK_CTRL | KEY_H)
	_wire_menu_bar([file_menu, import_menu, export_menu,
		edit_menu, analyze_menu])
	bar.add_child(VSeparator.new())
	save_btn = _btn("Save", save_table,
		"Save this table (Ctrl+S)", "Save")
	bar.add_child(save_btn)
	# Matched curved-arrow pair: the editor theme ships
	# RotateLeft/RotateRight (and Redo) but no Undo icon, so
	# "Undo" alone left this button word-only at every width
	# while Redo went icon-only when narrow.
	undo_btn = _btn("Undo", undo, "Undo last edit (Ctrl+Z)",
		["RotateLeft", "Undo"])
	bar.add_child(undo_btn)
	redo_btn = _btn("Redo", redo, "Redo undone edit (Ctrl+Shift+Z)",
		["RotateRight", "Redo"])
	bar.add_child(redo_btn)
	bar.add_child(VSeparator.new())
	add_row_btn = _btn("+ Add Row", add_row,
		"Add a row at the end and edit its id (Ctrl+Enter; a row's v menu inserts beside it)", "Add")
	bar.add_child(add_row_btn)
	duplicate_btn = _btn("Duplicate", _duplicate_toolbar,
		"Duplicate the selected rows, or the focused row when nothing is selected", "Duplicate")
	bar.add_child(duplicate_btn)
	remove_btn = _btn("Remove", _remove_toolbar,
		"Remove the selected rows, or the focused row when nothing is selected (undoable)", ["Remove", "GuiClose"])
	bar.add_child(remove_btn)
	copy_btn = _btn("Copy", copy_rows_tsv,
		"Copy the selected rows as TSV — or every shown row when nothing is selected (Ctrl+C); paste into a spreadsheet", "ActionCopy")
	bar.add_child(copy_btn)
	copy_btn.visible = false  # menu/shortcut only
	paste_btn = _btn("Paste", paste_rows_tsv,
		"Paste TSV rows from the clipboard, appended with duplicate ids made unique (Ctrl+V); one Undo reverts", "ActionPaste")
	bar.add_child(paste_btn)
	paste_btn.visible = false  # menu/shortcut only
	bar.add_child(VSeparator.new())
	# First-run flow is columns -> rows -> code, so Add Column
	# sits on the toolbar beside Add Row: hidden in the Edit
	# menu, a new table's first step would be invisible.
	add_col_btn = _btn("+ Add Column", func(): _open_col_dialog(),
		"Add a typed column (name, type, required, rules) — the schema every row follows (Ctrl+Alt+Enter)", "Add")
	bar.add_child(add_col_btn)
	validate_btn = _btn("Validate", func(): show_validation(),
		"Validation report: every issue, per-column counts, copyable (required, min/max, patterns, refs…)", "")
	bar.add_child(validate_btn)
	# Browse/Reimport/Lock/Copy/Paste live in the menus
	# (and Ctrl+C/Ctrl+V); their toolbar buttons stay
	# built but hidden, so state sync keeps one path.
	browse_btn = _btn("Browse", browse_table_file,
		"Show this table's file in the FileSystem dock", "FolderBrowse")
	bar.add_child(browse_btn)
	browse_btn.visible = false  # menu/shortcut only
	reimport_btn = _btn("Reimport", _remerge_last,
		"Re-merge the last merged CSV/JSON/Excel/table file into this table by row id — a preview shows added/changed cells first (Unreal's reimport, merge-shaped: unmentioned rows stay; one Undo reverts)", "Reload")
	bar.add_child(reimport_btn)
	reimport_btn.visible = false  # menu/shortcut only
	lock_btn = _btn("🔓 Lock", func(): set_locked(not locked),
		"Lock the workspace: viewing, search, sort (view order) and export keep working; every edit is refused until unlocked. The lock is saved in the table file and travels with it.")
	bar.add_child(lock_btn)
	lock_btn.visible = false  # menu/shortcut only
	# One clear hover box around every toolbar/head word
	# (File/Import/Export/Edit/Analyze menus already carry
	# it via _menu; Save/Undo/Add Row/... take the same
	# box so the whole bar answers the pointer alike).
	for band in [head, bar]:
		for child in band.get_children():
			if child is Button and not child is MenuButton:
				_watch_themed(child as Button, "menu_btn")
	# Grid over Row Editor in a draggable split (~52/48 by stretch
	# ratio, so it tracks window size): the panel gets ~40%+ of the
	# height — a typical 7-8 property row fits without scrolling —
	# and the grid pane no longer hoards every spare pixel as void.
	# Collapsing the panel hands its share back to the grid (see
	# _sync_row_editor).
	main_split = VSplitContainer.new()
	main_split.size_flags_vertical = SIZE_EXPAND_FILL
	_sep(main_split, 6.0)
	# The drag strip is a blank 6px band over the Row Editor
	# header — nothing said it drags. The tooltip names it
	# (hovering the strip, not the panes, shows it), and
	# _apply_theme copies the editor's own grabber icon in.
	main_split.tooltip_text = "Drag to resize the Row Editor (the ▾ in its header collapses it)"
	add_child(main_split)
	# The grid pane wraps the scroll so the blank-table
	# actions can center over the whole pane (below).
	var grid_pane := Control.new()
	grid_pane.size_flags_vertical = SIZE_EXPAND_FILL
	grid_pane.size_flags_stretch_ratio = 1.08
	main_split.add_child(grid_pane)
	scroll = ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	# Leaving the grid pane ends the hover row tint (entered-
	# only per cell, see _set_hover_row).
	scroll.mouse_exited.connect(func(): _set_hover_row("", false))
	# Freeze id: re-pin on every horizontal scroll step.
	scroll.get_h_scroll_bar().value_changed.connect(
		func(_v): _apply_frozen_id())
	scroll.get_v_scroll_bar().value_changed.connect(
		func(_v): _apply_sticky_header())
	# Keyboard focus must stay on screen: Down/Enter walking, Tab across
	# wide columns, Ctrl+Down and + Add Row all would otherwise land focus
	# below/right of the pane with the scroll unmoved — typing would go into
	# an invisible cell. _track_focus ensures the focused cell visible
	# instead of follow_focus: follow_focus would also fire on
	# preserve-restore after a rebuild, yanking the view back to the last
	# edited cell when a mouse user checks rows while scrolled elsewhere.
	# Sheet backdrop: exposed empty area reads as sheet, and the cell panels
	# carry their own 1px hairline rules.
	_watch_themed(scroll, "grid_scroll")
	# Clicks that land on the scroll backdrop itself
	# (gaps the cells do not cover) are click-away
	# deselect, same as the empty sheet below the rows.
	scroll.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed \
				and event.button_index == MOUSE_BUTTON_LEFT:
			_clear_grid_focus())
	grid_pane.add_child(scroll)
	# Sticky-header shadow strip: sibling over the scroll
	# (pane coordinates, so it never scrolls), positioned
	# under the header band by _apply_sticky_header.
	_sticky_shadow = StickyShadow.new()
	_sticky_shadow.set_anchors_preset(Control.PRESET_TOP_WIDE)
	grid_pane.add_child(_sticky_shadow)
	# Grid + empty-row filler: the filler stretches to the pane
	# bottom when few rows are shown (sheet, not void) and shrinks
	# to zero when real rows overflow the pane.
	grid_box = VBoxContainer.new()
	grid_box.size_flags_horizontal = SIZE_EXPAND_FILL
	grid_box.size_flags_vertical = SIZE_EXPAND_FILL
	grid_box.add_theme_constant_override("separation", 0)
	scroll.add_child(grid_box)
	grid = _new_grid()
	grid_box.add_child(grid)
	grid_filler = GridFiller.new()
	grid_filler.gui_input.connect(_on_grid_filler_input)
	_sync_grid_filler()
	grid_box.add_child(grid_filler)
	# Blank table (no columns, no rows): the two ways to
	# start, centered in the grid pane — no long message
	# pinned to the top of an empty sheet. Shown/hidden
	# by _sync_empty_overlay on every refresh.
	# Sheet-colored backdrop: without it the blank pane showed
	# the screen's darker surface tone edge to edge.
	_empty_overlay_bg = Panel.new()
	_empty_overlay_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_empty_overlay_bg.visible = false
	_empty_overlay_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_watch_themed(_empty_overlay_bg, "sheet")
	grid_pane.add_child(_empty_overlay_bg)
	_empty_overlay = CenterContainer.new()
	_empty_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_empty_overlay.visible = false
	# Clicks pass through to the ghost sheet (double-click
	# adds a row); only the CTA buttons themselves stop.
	_empty_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid_pane.add_child(_empty_overlay)
	var empty_box := VBoxContainer.new()
	empty_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_overlay_box = empty_box
	_sep(empty_box, 10.0)
	_empty_overlay.add_child(empty_box)
	_empty_add_btn = _cta_btn("+ Add Column",
		func(): _open_col_dialog(),
		"Define the first column (name, type, required, rules) (Ctrl+Alt+Enter)")
	_empty_add_btn.custom_minimum_size = Vector2(
		_scaled(240.0), _scaled(
			40.0 * float(_style_metrics().pad_factor)))
	_watch_geometry(_empty_add_btn, "min_h", 40.0)
	_watch_themed(_empty_add_btn, "cta")
	empty_box.add_child(_empty_add_btn)
	# Drag edge over scroll + empty overlay alike.
	_drag_line = DragLine.new()
	grid_pane.add_child(_drag_line)
	_build_row_editor(main_split)
	# Footer band: one slim row — counts/selection/pager, the
	# one-line status verdict, and a Stats disclosure. The old
	# three-line footer (pager + long stats + status) read as
	# clutter under an already dense grid.
	var footer_panel := _surface_panel(false, Vector4(10, 2, 10, 3))
	add_child(footer_panel)
	var footer := VBoxContainer.new()
	_sep(footer, 1.0)
	footer_panel.add_child(footer)
	# Flow, not a plain HBox: the footer's fixed buttons sum
	# to a ~700px minimum that would set the whole screen's
	# minimum width, and the one flexible child — the status
	# verdict — would be squeezed to 1px (invisible refusals)
	# before anything wrapped. Narrow screens wrap the footer
	# to two lines and the status keeps a readable minimum
	# (below).
	pager = HFlowContainer.new()
	_sep(pager, 2.0, "h_separation")
	_sep(pager, 2.0, "v_separation")
	footer.add_child(pager)
	pager_first = _btn("First", func(): set_page(0))
	pager_first.tooltip_text = "First page (Ctrl+Home)"
	pager.add_child(pager_first)
	pager_prev = _btn("Prev", func(): set_page(page - 1))
	pager_prev.tooltip_text = "Previous page (PageUp)"
	pager.add_child(pager_prev)
	pager_label = Label.new()
	pager_label.size_flags_vertical = SIZE_SHRINK_CENTER
	# Capped at its reserved width in _update_pager: a long
	# search description ellipsizes (full text in tooltip)
	# instead of shoving the footer sideways per keystroke.
	pager_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	pager.add_child(pager_label)
	pager_next = _btn("Next", func(): set_page(page + 1))
	pager_next.tooltip_text = "Next page (PageDown)"
	pager.add_child(pager_next)
	pager_last = _btn("Last", func(): set_page(_page_count(_filtered_rows().size()) - 1))
	pager_last.tooltip_text = "Last page (Ctrl+End)"
	pager.add_child(pager_last)
	pager.add_child(VSeparator.new())
	pager_size_label = _muted_label("Rows/page:")
	_watch_themed(pager_size_label, "colors",
		{"font_color": "muted"})
	pager_size_label.size_flags_vertical = SIZE_SHRINK_CENTER
	pager.add_child(pager_size_label)
	pager_size_pick = OptionButton.new()
	pager_size_pick.custom_minimum_size.y = _scaled(
		26.0 * float(_style_metrics().pad_factor))
	_watch_geometry(pager_size_pick, "min_h", 26.0)
	pager_size_pick.tooltip_text = "Rows shown per page (PageUp/PageDown move between pages; the focused row stays on screen)"
	pager_size_label.tooltip_text = pager_size_pick.tooltip_text
	for n in [50, 100, 250]: pager_size_pick.add_item(str(n))
	pager_size_pick.selected = 1
	pager_size_pick.item_selected.connect(func(i): _set_page_size([50, 100, 250][i]))
	pager.add_child(pager_size_pick)
	pager.add_child(VSeparator.new())
	select_shown_btn = _btn("Select shown", select_shown,
		"Select every row matching the search/filter (Ctrl+A)")
	pager.add_child(select_shown_btn)
	# Invert/Clear stay in the footer at zero selection,
	# disabled (like Duplicate/Remove): hiding them reflowed
	# the whole footer — status and Stats jumped sideways on
	# every first check / clear, and could wrap the footer a
	# line taller at narrow widths. _update_pager reserves a
	# two-digit count width so the count appearing does not
	# shift anything either.
	invert_selected_btn = _btn("Invert selection", invert_selection,
		"Select rows first — then Invert swaps checked/unchecked among the shown rows")
	invert_selected_btn.disabled = true
	pager.add_child(invert_selected_btn)
	clear_selected_btn = _btn("Clear selection", _clear_selection)
	clear_selected_btn.tooltip_text = "Select rows first — then Clear unchecks them (Ctrl+A selects all rows matching the search)"
	clear_selected_btn.disabled = true
	pager.add_child(clear_selected_btn)
	pager.add_child(VSeparator.new())
	# Status verdict: ONE line in the footer row, ellipsized with the full
	# text in its tooltip (long refusals/reports would otherwise wrap the
	# footer taller and shove the grid up).
	status = Label.new()
	status.size_flags_horizontal = SIZE_EXPAND_FILL
	status.size_flags_vertical = SIZE_SHRINK_CENTER
	# A verdict squeezed under ~200px reads as nothing; the
	# flow footer wraps around this minimum instead.
	status.custom_minimum_size.x = _scaled(220.0)
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	pager.add_child(status)
	# Per-column stats: collapsed by default behind this toggle;
	# the full summary rides in its tooltip, and expanding shows
	# the line under the footer row. Balance shape on demand,
	# not a permanent wall of numbers.
	watch_remerge_btn = _btn("↻ Re-merge changed file", _on_watch_remerge,
		"The watched import/merge source changed on disk. Re-merge it by row id (one Undo reverts; nothing was merged automatically).")
	watch_remerge_btn.visible = false
	pager.add_child(watch_remerge_btn)
	watch_dismiss_btn = _btn("Dismiss", _dismiss_watch_change,
		"Ignore this change to the watched source file (a later change offers Re-merge again)")
	watch_dismiss_btn.visible = false
	pager.add_child(watch_dismiss_btn)
	stats_toggle = _btn("Stats ▸", func():
		if _commit_refused(): return
		_stats_expanded = not _stats_expanded
		if _stats_expanded:
			_update_stats_footer()
		else:
			stats_footer.text = ""
			_stats_footer_key = ""
			_sync_stats_footer())
	stats_toggle.custom_minimum_size.y = _scaled(
		26.0 * float(_style_metrics().pad_factor))
	_watch_geometry(stats_toggle, "min_h", 26.0)
	stats_toggle.size_flags_vertical = SIZE_SHRINK_CENTER
	pager.add_child(stats_toggle)
	stats_footer = Label.new()
	stats_footer.add_theme_font_size_override("font_size",
		_ui_font_size())
	stats_footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stats_footer.visible = false
	footer.add_child(stats_footer)
	open_dialog = _dialog(["*.tres,*.res,*.datum ; Datum table (.tres/.res/.datum)"], func(p): open_table(p))
	save_dialog = _dialog(["*.tres,*.res,*.datum ; Datum table (.tres/.res/.datum)"], _on_save_dialog_picked)
	save_dialog.canceled.connect(_on_save_dialog_canceled)
	save_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	save_dialog.title = "Save table"
	csv_dialog = _dialog(["*.csv ; CSV"], _on_csv_picked)
	csv_dialog.canceled.connect(func():
		_reset_csv_dialog_scope()
		_restore_lost_focus.call_deferred())
	gen_dialog = _dialog(["*.gd ; GDScript row class"], _on_row_class_picked)
	gen_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	gen_dialog.title = "Generate GDScript"
	res_dialog = _dialog(["*.png,*.jpg,*.jpeg,*.webp,*.svg,*.tscn,*.scn,*.tres,*.res ; Resources"], _on_resource_picked)
	# A cancelled file pick disarms its on_set, so it can never
	# hijack a later pick armed for another cell.
	res_dialog.canceled.connect(func():
		_res_on_set = Callable()
		_res_focus = [])
	compare_file_dialog = _dialog(["*.tres,*.res,*.datum ; Datum table (.tres/.res/.datum)"], func(p): compare_with_file(p))
	migration_file_dialog = _dialog(["*.tres,*.res,*.datum ; Datum table (.tres/.res/.datum)"], func(p): _open_migration_file(p))
	# Table files live anywhere on disk (a teammate's export,
	# Downloads, another project): Open/Compare/Migration
	# pick through the OS dialog like Import (Merge picks
	# through the shared Import dialog), as the rail tooltip
	# already promised. Save As, the row class and resource
	# picks stay project-scoped — those files belong in res://.
	for pair in [[open_dialog, "Open table file"],
			[compare_file_dialog, "Compare with table file"],
			[migration_file_dialog,
				"Schema migration — pick the new table file"]]:
		var fd := pair[0] as FileDialog
		fd.title = str(pair[1])
		fd.access = FileDialog.ACCESS_FILESYSTEM
		fd.use_native_dialog = true
		# Start where the last file pick left off, like
		# Import — these opened wherever the OS last was,
		# often an unrelated folder from another app.
		fd.about_to_popup.connect(func():
			var dir := _os_dialog_start_dir()
			if dir != "":
				fd.current_dir = dir)
	confirm_dialog = ConfirmationDialog.new()
	confirm_dialog.title = "Unsaved changes"
	confirm_dialog.dialog_text = "This table has unsaved changes. Discard them?"
	confirm_dialog.ok_button_text = "Discard"
	confirm_dialog.cancel_button_text = "Keep editing"
	confirm_dialog.confirmed.connect(func():
		_pending_after_save = false
		# The pending action usually pops the NEXT dialog (New Table / Open
		# / Import). Running it now, while this confirm is still fading out
		# as the parent's exclusive child, would make Godot refuse the next
		# window: "Attempting to make child window exclusive, but the parent
		# window already has another exclusive child" Wait for the hide.
		# Capture the action + table generation now: the deferred run would
		# otherwise read _pending_action live, so a swap inside the fade
		# would let it fire the NEXT table's pending action unconfirmed.
		var discard_action := _pending_action
		var discard_gen := _table_gen
		_after_dialog_hidden(confirm_dialog, func():
			if discard_gen != _table_gen:
				return
			if discard_action.is_valid():
				discard_action.call()
			if _pending_action == discard_action:
				_pending_action = Callable()))
	# Discard-or-keep forced a dead end: saving first meant Keep
	# editing, Ctrl+S, then redoing the New/Open/Import click.
	confirm_save_btn = confirm_dialog.add_button("Save", true, "save")
	confirm_dialog.custom_action.connect(_on_confirm_save)
	confirm_dialog.canceled.connect(func():
		_pending_action = Callable()
		_pending_after_save = false)
	add_child(confirm_dialog)
	clear_rows_dialog = ConfirmationDialog.new()
	clear_rows_dialog.title = "Clear All Rows"
	clear_rows_dialog.ok_button_text = "Clear All Rows"
	clear_rows_dialog.cancel_button_text = "Keep rows"
	clear_rows_dialog.confirmed.connect(clear_all_rows)
	add_child(clear_rows_dialog)
	# Built here, not lazily on first Delete: a lazy dialog
	# missed the registry below (keyboard guard, styling,
	# cancel focus, table-swap hide) and popped raw Godot
	# chrome with Enter on the irreversible Delete.
	EditorBrowserScreen._build_delete_table_dialog(self)
	# Merge preview: the diff a merge would make, before it
	# makes it (Unreal reimport overwrites blind; ours asks
	# with the receipts). Same shape as Schema Migration's
	# dry-run: report + one primary action + Cancel.
	merge_preview_dialog = ConfirmationDialog.new()
	merge_preview_dialog.title = "Merge Preview"
	merge_preview_dialog.ok_button_text = "Merge"
	merge_preview_dialog.cancel_button_text = "Cancel"
	var mp_v := VBoxContainer.new()
	merge_preview_dialog.add_child(mp_v)
	merge_preview_label = RichTextLabel.new()
	merge_preview_label.selection_enabled = true
	merge_preview_label.custom_minimum_size = Vector2(
		_scaled(640.0), _scaled(340.0))
	mp_v.add_child(merge_preview_label)
	merge_preview_dialog.confirmed.connect(_on_merge_confirmed)
	merge_preview_dialog.canceled.connect(_on_merge_cancelled)
	add_child(merge_preview_dialog)
	_build_col_dialog()
	_build_retype_dialog()
	_build_replace_dialog()
	_build_stats_dialog()
	_build_help_dialog()
	_build_palette_dialog()
	_build_validation_dialog()
	_build_filter_dialog()
	_build_bulk_dialog()
	_build_rename_dialog()
	_build_sheets_dialog()
	_build_new_table_dialog()
	_build_rename_row_dialogs()
	_build_compare_dialog()
	_build_localization_dialog()
	_build_migration_dialog()
	_build_curve_dialog()
	_build_pivot_dialog()
	_build_cond_dialog()
	_build_category_dialog()
	_build_history_dialog()
	_build_relationship_dialog()
	_build_export_cols_dialog()
	_build_curve_cell_dialog()
	_build_gradient_cell_dialog()
	_build_texture_grid_dialog()
	_watch_timer = Timer.new()
	_watch_timer.wait_time = 2.0
	_watch_timer.timeout.connect(_check_csv_watch)
	add_child(_watch_timer)
	# Cancelling/Escaping a dialog dropped keyboard focus to
	# nothing (embedded editor windows share the viewport), so
	# the next shortcut/typing went nowhere. Land back on the
	# cell that was being edited. Apply paths queue their own
	# focus and do not emit canceled, so they are unaffected.
	# One registry (see _all_dialogs): every dialog cancels back
	# to the edited cell, except the ones with their own cancel
	# landing below / in their builders — csv (export capture),
	# the ref picker (stacks over the Add/Edit Column or Change
	# Type dialog, so its cancel returns to the field it was
	# picking for, never to the grid behind the modal), and the
	# rename-row pair (land back on the row being renamed),
	# and the delete-table confirm (lands back on its card).
	for d in _all_dialogs():
		if d and d != csv_dialog and d != ref_dialog \
				and d != rename_row_dialog \
				and d != rename_refs_dialog \
				and d != _browser_delete_dialog:
			(d as AcceptDialog).canceled.connect(
				_restore_focus_after_dialog)
	csv_dialog.canceled.connect(func():
		_clear_export_capture()
		_restore_focus_after_dialog())
	ref_dialog.canceled.connect(func():
		if _ref_pick_target and is_instance_valid(_ref_pick_target) \
				and ((col_dialog and col_dialog.visible)
				or (retype_dialog and retype_dialog.visible)):
			_ref_pick_target.grab_focus.call_deferred()
		else:
			_restore_focus_after_dialog())
	_editor_chrome = [head_panel, bar_panel, main_split,
		footer_panel]
	_style_dialogs()
	_build_browser()
	_load_editor_prefs()
	_sync_toolbar_compact()
	_sync_undo_btns()

## --- Table browser (home / start view) ---
## Godot-shaped start view: a top toolbar owns Create/Open/
## Import, search and sort; below it a full-width row list
## (icon, name, path, rows, columns, modified) chooses among
## the project's tables. It is a sibling view that replaces
## the editor chrome, never an overlay above the grid.

## Table browser screen lives in
## datum_editor_browser_screen.gd (static, host-passed);
## these wrappers keep the editor's names.
func _build_browser() -> void:
	EditorBrowserScreen._build_browser(self)

func _browser_view_btn(text: String, mode: String,
		group: ButtonGroup) -> Button:
	return EditorBrowserScreen._browser_view_btn(self, text, mode, group)

func _style_browser_view_btn(b: Button) -> void:
	EditorBrowserScreen._style_browser_view_btn(self, b)

func _sync_browser_controls() -> void:
	EditorBrowserScreen._sync_browser_controls(self)

func _browser_view_tooltip(mode: String) -> String:
	return EditorBrowser._browser_view_tooltip(_browser_view_mode, mode)

func _set_browser_view(mode: String) -> void:
	EditorBrowserScreen._set_browser_view(self, mode)

func _on_browser_sort_selected(idx: int) -> void:
	EditorBrowserScreen._on_browser_sort_selected(self, idx)

func _apply_browser_sort() -> void:
	EditorBrowserScreen._apply_browser_sort(self)

func _browser_sort_less(a: Dictionary, b: Dictionary) -> bool:
	return EditorBrowser._browser_sort_less(_browser_sort, a, b)

func _browser_list_head_btn(kind: String, text: String,
		ratio: float, min_w: float,
		align: int) -> Button:
	return EditorBrowserScreen._browser_list_head_btn(self, kind, text, ratio, min_w, align)

func _sync_browser_list_heads() -> void:
	EditorBrowser._sync_browser_list_heads(_browser_sort, _browser_list_head_btns)

func _on_browser_head_sort(kind: String) -> void:
	EditorBrowserScreen._on_browser_head_sort(self, kind)

func _sync_browser_dead_controls() -> void:
	EditorBrowserScreen._sync_browser_dead_controls(self)

func _browser_section(text: String) -> Label:
	return EditorBrowserScreen._browser_section(self, text)

func _browser_rail_btn(text: String, fn: Callable,
		tooltip: String, primary: bool = false) -> Button:
	return EditorBrowserScreen._browser_rail_btn(self, text, fn, tooltip, primary)

func _browser_landing_target() -> Control:
	return EditorBrowserScreen._browser_landing_target(self)

func show_table_browser(explicit: bool = true) -> void:
	EditorBrowserScreen.show_table_browser(self, explicit)

## Project Tables follows the project by itself — no
## Refresh button. Godot's EditorFileSystem already
## watches the disk (external add/delete/rename, saves,
## imports) and emits filesystem_changed; we only listen.
## Debounced to one rescan per burst, and only while the
## page is open (showing it always rescans), so idle
## cost is zero: no timer, no polling, nothing per frame.
func _wire_browser_auto_update() -> void:
	# Safety net for changes Godot's watcher misses (an
	# external delete while the editor stays focused emits
	# nothing — measured): while the page is open, a 2.5s
	# timer walks file NAMES+mtimes only (no loading, no
	# sniffing) and rebuilds only when that fingerprint
	# actually changed. Closed page = timer does nothing.
	var timer := Timer.new()
	timer.wait_time = 2.5
	timer.timeout.connect(_browser_fingerprint_tick)
	add_child(timer)
	timer.start()
	if not Engine.is_editor_hint():
		return
	var ei = Engine.get_singleton("EditorInterface")
	if ei == null or not ei.has_method("get_resource_filesystem"):
		return
	var efs = ei.get_resource_filesystem()
	if efs == null:
		return
	for sig in ["filesystem_changed", "resources_reimported",
			"resources_reload"]:
		if efs.has_signal(sig) and not efs.is_connected(
				sig, _on_project_files_changed):
			efs.connect(sig, _on_project_files_changed)

func _browser_fingerprint_tick() -> void:
	if not _browser_open or not is_visible_in_tree():
		return
	var t0 := Time.get_ticks_usec()
	var fp := EditorBrowserScreen._table_fingerprint(self)
	_browser_fp_usec = Time.get_ticks_usec() - t0
	_browser_fp_checks += 1
	if _browser_fingerprint != "" and fp != _browser_fingerprint:
		_on_project_files_changed()

func _on_project_files_changed(_paths = null) -> void:
	if not _browser_open or _browser_auto_queued:
		return
	_browser_auto_queued = true
	# One short debounce: a save/import burst emits several
	# signals; the list rebuilds once, ~a frame after.
	get_tree().create_timer(0.15).timeout.connect(func():
		_browser_auto_queued = false
		if _browser_open and is_inside_tree():
			_browser_auto_count += 1
			_rebuild_browser_cards())

func _show_editor() -> void:
	EditorBrowserScreen._show_editor(self)

## Back/Esc from the browser: _show_editor alone left
## keyboard focus on nothing (the search box / Back button
## that held it just hid), so typing and shortcuts went
## nowhere until a click. Land where the user left off:
## the edited cell, else the empty sheet's next step.
func _return_to_editor() -> void:
	_show_editor()
	_land_editor_focus.call_deferred()

## The Datum main screen was just shown (plugin
## _make_visible): like Godot's own screens, keyboard
## focus lands on this screen instead of staying in the
## Scene dock / Inspector behind it. A dialog already
## open (discard prompt) keeps the keyboard, and focus
## already inside this screen is never moved.
func _on_screen_shown() -> void:
	# A few frames late, not just deferred: the editor
	# itself grabs the scene TabBar after switching main
	# screens, and a same-frame landing was overwritten
	# by it (measured in the real editor: focus sat on
	# the TabBar, typing went to the scene tabs).
	_land_after_frames()

func _land_after_frames() -> void:
	await EditorBrowserScreen._land_after_frames(self)

func _land_editor_focus() -> void:
	EditorBrowserScreen._land_editor_focus(self)

func _os_dialog_start_dir() -> String:
	return EditorBrowserScreen._os_dialog_start_dir(self)

func _configure_csv_dialog(mode: String, title: String,
		filters: Array, file_mode: int,
		current_file: String) -> void:
	EditorBrowserScreen._configure_csv_dialog(self, mode, title, filters, file_mode, current_file)

func _configure_import_dialog(kind: String) -> void:
	EditorBrowserScreen._configure_import_dialog(self, kind)

func _reset_csv_dialog_scope() -> void:
	EditorBrowserScreen._reset_csv_dialog_scope(self)

func _popup_import(kind: String) -> void:
	EditorBrowserScreen._popup_import(self, kind)

func _note_browser_recent(p: String) -> void:
	EditorBrowserScreen._note_browser_recent(self, p)

func _scan_project_tables() -> Array:
	return EditorBrowserScreen._scan_project_tables(self)

func _browser_table_info(p: String) -> Dictionary:
	return EditorBrowserScreen._browser_table_info(self, p)

func _sync_browser_columns() -> void:
	EditorBrowserScreen._sync_browser_columns(self)

func _sync_browser_narrow() -> void:
	EditorBrowserScreen._sync_browser_narrow(self)

func _browser_focus_card(card: Control) -> void:
	EditorBrowser._browser_focus_card(_browser_scroll, card)

func _browser_move_focus(card: Control, delta: int) -> void:
	EditorBrowser._browser_move_focus(_browser_scroll, _browser_cards, card, delta)

func _rebuild_browser_cards() -> void:
	EditorBrowserScreen._rebuild_browser_cards(self)

func _render_browser_cards() -> void:
	EditorBrowserScreen._render_browser_cards(self)

func _browser_item_tip(info: Dictionary,
		is_current: bool) -> String:
	return EditorBrowser._browser_item_tip(dirty, info, is_current)

func _browser_card(info: Dictionary) -> PanelContainer:
	return EditorBrowserScreen._browser_card(self, info)

func _browser_list_label(text: String, ratio: float,
		min_w: float, align: HorizontalAlignment,
		head: bool = false) -> Label:
	return EditorBrowserScreen._browser_list_label(self, text, ratio, min_w, align, head)

func _browser_list_row(info: Dictionary) -> PanelContainer:
	return EditorBrowserScreen._browser_list_row(self, info)

func _wire_browser_item(ctrl: PanelContainer, p: String) -> void:
	EditorBrowserScreen._wire_browser_item(self, ctrl, p)

func _style_browser_card(card: PanelContainer) -> void:
	EditorBrowserScreen._style_browser_card(self, card)

func _open_browser_card(p: String) -> void:
	EditorBrowserScreen._open_browser_card(self, p)

func _open_browser_context(p: String, at: Vector2) -> void:
	EditorBrowserScreen._open_browser_context(self, p, at)

func _on_browser_context(id: int) -> void:
	EditorBrowserScreen._on_browser_context(self, id)

func _reveal_browser_path(p: String) -> bool:
	return EditorBrowserScreen._reveal_browser_path(self, p)

func _filter_browser_cards() -> void:
	EditorBrowserScreen._filter_browser_cards(self)

func _new_blank_table(table_name: String = "Table",
		starting_columns: Array = [],
		schema_columns: Array = []) -> void:
	EditorBrowserScreen._new_blank_table(self, table_name,
		starting_columns, schema_columns)

func _scope_empty_reason(shown: int) -> String:
	return EditorText._scope_empty_reason(table, selected, shown)

func _menu_door(pop: PopupMenu, id: int, disabled: bool,
		tip: String) -> void:
	EditorBrowserScreen._menu_door(self, pop, id, disabled, tip)

## Menu state sync (dynamic labels, disabled/checked
## state and tooltips for File/Import/Export/Edit/
## Analyze) lives in datum_editor_menus.gd (static,
## host-passed); this wrapper keeps the editor's name.
func _sync_menus(filtered: int = -1, deep: bool = false) -> void:
	EditorMenus._sync_menus(self, filtered, deep)

## Toolbar state (live actions + tooltips, compaction
## level, toolbar/footer/header labels) lives in
## datum_editor_toolbar.gd (static, host-passed); these
## wrappers keep the editor's own names.
func _sync_toolbar_state() -> void:
	EditorToolbar._sync_toolbar_state(self)

func _sync_toolbar_compact(queue_header: bool = false) -> void:
	EditorToolbar._sync_toolbar_compact(self, queue_header)

func _queue_header_sync() -> void:
	if _header_sync_queued:
		return
	_header_sync_queued = true
	_sync_header_title.call_deferred()

func _apply_toolbar_labels() -> void:
	EditorToolbar._apply_toolbar_labels(self)

func _sync_header_title() -> void:
	EditorToolbar._sync_header_title(self)

## Freeze id toggle (Edit menu / palette): view-only,
## persisted with the other editor prefs.
func set_freeze_id(on: bool) -> void:
	if _commit_refused(): return  # view toggle over a refusal buried it
	freeze_id = on
	_save_editor_prefs()
	_apply_frozen_id()
	_sync_menus()
	_say("Id column frozen — row ids stay visible while scrolling sideways (Edit → Freeze id column turns it off)." if on
		else "Id column unfrozen — it scrolls with the grid again.")

## Pin the id header + shown row ids at the scroll's left
## edge. The grid is one GridContainer in one ScrollContainer
## (splitting it for a true frozen pane would fork focus,
## widths and the filler), so the id panels are offset by
## exactly the horizontal scroll and raised above the columns
## sliding under them; their opaque theme bands cover what
## passes beneath. The container re-sorts them back to their
## slot on resize/rebuild, so resize, refresh and the scroll
## bar itself all re-apply this. Clicks, hover and focus ride
## the moved panels unchanged.
func _apply_frozen_id() -> void:
	if not scroll:
		return
	var off := float(scroll.scroll_horizontal) if freeze_id else 0.0
	_frozen_edge_on = off > 0.0
	for panel in _id_panels:
		if panel is PanelContainer and is_instance_valid(panel):
			var p := panel as PanelContainer
			p.position.x = off
			p.z_index = 5 if off > 0.0 else 0
			# Right edge while offset (see _frozen_stylebox):
			# without it columns vanished under the ids at an
			# invisible boundary. Assigned only on change —
			# this runs on every scroll step — but checked
			# per panel, since a rebuild while scrolled
			# creates fresh panels with the plain box.
			# Assign only on edge-state change (meta check):
			# get_theme_stylebox per panel per drag motion /
			# scroll step was the id column's lag. Row
			# restyles already preserve the frozen edge.
			if p in _grid_header_panels:
				continue  # sticky header owns its box
			if bool(p.get_meta("datum_frozen_edge", false)) \
					!= _frozen_edge_on:
				p.set_meta("datum_frozen_edge", _frozen_edge_on)
				var kind := str(p.get_meta("datum_kind", "odd"))
				p.add_theme_stylebox_override("panel",
					_frozen_stylebox(kind) if _frozen_edge_on
					else _stylebox_for(kind))
	_apply_sticky_header()
	# The ghost-row filler under the grid draws in content
	# coordinates and does not redraw on scroll by itself:
	# its column rules and hint slid away from the pinned
	# ids (rules drawn inside the id column's ghost area,
	# hint scrolled off). Keep it in step.
	if grid_filler:
		var id_w := (_id_panels[0] as Control).size.x \
			if not _id_panels.is_empty() \
			and is_instance_valid(_id_panels[0]) else 0.0
		if grid_filler.frozen_offset != off \
				or grid_filler.frozen_width != id_w:
			grid_filler.frozen_offset = off
			grid_filler.frozen_width = id_w
			grid_filler.queue_redraw()

## A cell kind's stylebox plus the frozen id column's right
## edge (theme border colour; an invalid/outlier id panel
## keeps its edge colour on both sides). Cached beside the
## plain boxes in _styleboxes, so a theme change — which
## clears that cache and rebuilds the grid — re-derives it.
func _frozen_stylebox(kind: String) -> StyleBoxFlat:
	var cache_key := kind + "|frozenedge" \
		+ ("|compact" if compact_rows else "")
	if not _styleboxes.has(cache_key):
		var sb := _stylebox_for(kind).duplicate() as StyleBoxFlat
		if sb.border_width_left == 0:
			sb.border_color = _pal().border
		sb.border_width_right = _scaled_int(2.0)
		_styleboxes[cache_key] = sb
	return _styleboxes[cache_key]


## Sticky header row (Unreal's Datum editor keeps its
## column headers pinned while rows scroll under them, so
## sort/resize/menu stay reachable deep in a table): the
## header panels offset by exactly the vertical scroll —
## same trick as the frozen id column, one GridContainer
## in one ScrollContainer — raised above the rows, with
## one soft shadow strip under the whole band while
## scrolled (per-panel StyleBox shadows stacked at every
## column seam and read heavy/doubled). The resize grips
## ride the header, so columns resize from anywhere in
## the table. Container sorts reset the panels to row 0,
## so scroll, resize, refresh and the grid-sort handler
## all re-apply this — a sort that went unanswered left
## the header jumped back to the top until the next
## scroll tick snapped it home.
func _apply_sticky_header() -> void:
	if not scroll or _grid_header_panels.is_empty():
		if _sticky_shadow:
			_sticky_shadow.visible = false
		return
	var off := float(scroll.scroll_vertical)
	if grid and is_instance_valid(grid):
		off -= grid.position.y
	off = maxf(off, 0.0)
	var sticky := off > 0.5
	var band_h := 0.0
	for panel in _grid_header_panels:
		if not panel is PanelContainer \
				or not is_instance_valid(panel):
			continue
		var p := panel as PanelContainer
		p.position.y = off
		band_h = maxf(band_h, p.size.y)
		var is_id := bool(p.get_meta("datum_id", false))
		p.z_index = 7 if is_id and _frozen_edge_on \
			else 6 if sticky \
			else 5 if is_id and _frozen_edge_on else 0
		if bool(p.get_meta("datum_sticky", false)) == sticky \
				and bool(p.get_meta("datum_sticky_frozen",
					false)) == _frozen_edge_on \
				and p.has_meta("datum_sticky"):
			continue
		p.set_meta("datum_sticky", sticky)
		p.set_meta("datum_sticky_frozen", _frozen_edge_on)
		var kind := str(p.get_meta("datum_kind", "header"))
		var sb := (_frozen_stylebox(kind) \
			if is_id and _frozen_edge_on \
			else _stylebox_for(kind)).duplicate() \
			as StyleBoxFlat
		if bool(p.get_meta("datum_col_header", false)):
			sb.content_margin_right = 0.0
		# No shadow on the panels themselves: the one
		# strip below carries it, seam-free.
		sb.shadow_size = 0
		p.add_theme_stylebox_override("panel", sb)
	if _sticky_shadow:
		_sticky_shadow.visible = sticky and band_h > 0.0
		if _sticky_shadow.visible:
			var strip_h := _scaled(7.0)
			_sticky_shadow.position = Vector2(0.0, band_h)
			_sticky_shadow.size = Vector2(
				_sticky_shadow.size.x, strip_h)
			var c: Color = _pal().shadow
			# Softer than a window shadow: this only has
			# to separate the band from the rows under it.
			c.a *= 0.55
			if _sticky_shadow.shadow_color != c:
				_sticky_shadow.shadow_color = c
				_sticky_shadow.queue_redraw()

## Context menu at the click point, not under the chevron:
## MenuButton.show_popup() always anchors to the button
## (the column's far end), so a right-click on the header
## name opened the menu under the arrow wherever the user
## actually pressed. PopupMenu.popup(rect) opens at the
## press, spreadsheet-style; about_to_popup still fires,
## so the chevron reveal and menu sync run as before.
func _popup_menu_at(mb: MenuButton, at: Vector2) -> void:
	# Right-click menu over a typed bad cell: the menu
	# buttons are FOCUS_NONE, so no focus-exit commit ever
	# ran and the menu opened on the old value with the
	# refusal never named (its items then guarded one by
	# one, burying the reason under a menu). Stop here.
	if _commit_refused(): return
	mb.get_popup().popup(Rect2i(Vector2i(at), Vector2i.ZERO))

## Chevron (column/row menu arrow) reveal: visible while
## the pointer is anywhere over the panel — including its
## children — or while its menu is open (or its row is
## focused). The old wiring listened only to the panel's
## own mouse_entered/exited: hovering the header name
## button never entered the panel, and opening the menu
## by right-click fired mouse_exited before the popup
## counted as visible, hiding the arrow it had just lit.
## Hover is recomputed from the pointer position on every
## enter/exit (deferred on exit, once the pointer settles
## on its next control), so child crossings cannot stick.
func _wire_chevron_reveal(panel: Control, menu: MenuButton,
		rid: String = "") -> void:
	var update := func():
		if not is_instance_valid(menu) \
				or not is_instance_valid(panel):
			return
		var hovered := panel.is_visible_in_tree() \
			and panel.get_global_rect().has_point(
				panel.get_global_mouse_position())
		var on := hovered or menu.get_popup().visible \
			or (rid != "" and _has_focused_row \
				and _focused_rid == rid)
		menu.modulate.a = 1.0 if on else 0.0
	var wire := func(ctrl: Control):
		ctrl.mouse_entered.connect(update)
		ctrl.mouse_exited.connect(
			func(): update.call_deferred())
	wire.call(panel)
	var stack: Array = panel.get_children()
	while not stack.is_empty():
		var child: Node = stack.pop_back()
		if child is Control:
			wire.call(child as Control)
		stack.append_array(child.get_children())
	menu.get_popup().about_to_popup.connect(func():
		if is_instance_valid(menu):
			menu.modulate.a = 1.0
		update.call_deferred())
	menu.get_popup().visibility_changed.connect(
		func(): update.call_deferred())

## Inline table rename from the title (double-click):
## Datum's table name is the table's own name (it drives
## the generated row class), not the file name, so it
## renames in place through rename_table — one Undo,
## empty/duplicate names refused — while the file keeps
## its path (Save As moves files). Enter commits, Esc or
## clicking away cancels.
func _begin_title_rename() -> void:
	if not table or _locked_refuse("renaming the table"):
		return
	if _commit_refused(): return
	title_edit.text = table.table_name
	title_label.visible = false
	title_edit.visible = true
	title_edit.grab_focus.call_deferred()
	title_edit.select_all.call_deferred()

func _cancel_title_rename() -> void:
	if not title_edit.visible:
		return
	title_edit.visible = false
	title_label.visible = true

func _commit_title_rename() -> void:
	# A submit queued before a table swap (or after Esc)
	# names the outgoing table; only a live editor renames.
	if not title_edit or not title_edit.visible:
		return
	var err := rename_table(title_edit.text)
	if err != "":
		_say("⚠ " + err)
		title_edit.grab_focus.call_deferred()
		title_edit.select_all.call_deferred()
		return
	title_edit.visible = false
	title_label.visible = true
	_restore_focus_after_dialog()

## Row density toggle (Edit menu / palette): view-only,
## persisted; focus is preserved across the rebuild.
func set_compact_rows(on: bool) -> void:
	if _commit_refused(): return
	compact_rows = on
	_save_editor_prefs()
	if grid and table:
		_preserve_focus()
		refresh()
	_say("Compact rows on — shorter grid rows, more of the table on screen (Edit → Compact rows turns it off)." if on
		else "Comfortable rows — the usual row height is back.")

func _duplicate_toolbar() -> void:
	if not selected.is_empty():
		duplicate_selected()
	elif _focused_row_known() and table.has_row(_focused_rid):
		duplicate_row_below(_focused_rid)
	else:
		_say("Select rows or click a row first, then Duplicate copies it.")

func _remove_toolbar() -> void:
	if not selected.is_empty():
		delete_selected()
	elif _focused_row_known() and table.has_row(_focused_rid):
		_delete_row(_focused_rid)
	else:
		_say("Select rows or click a row first, then Remove deletes it.")

func _row_type_text() -> String:
	return EditorText._row_type_text(table)

func _schema_summary() -> String:
	return EditorText._schema_summary(table)

## Browse (Unreal): reveal the table file. In the editor that is
## the FileSystem dock; standalone, the OS folder. Returns false
## (status names the missing step) on a never-saved table.
func browse_table_file() -> bool:
	if _commit_refused(): return false
	if path.is_empty():
		_say("⚠ Nothing to browse yet — Save this table first, then Browse shows its file.")
		return false
	if Engine.is_editor_hint():
		var ei = Engine.get_singleton("EditorInterface")
		if ei and ei.has_method("get_file_system_dock"):
			var dock = ei.get_file_system_dock()
			if dock and dock.has_method("navigate_to_path"):
				dock.navigate_to_path(path)
				_say("Showing %s in the FileSystem dock." % path)
				return true
	var dir := ProjectSettings.globalize_path(path.get_base_dir()) \
		if path.begins_with("res://") or path.begins_with("user://") \
		else path.get_base_dir()
	if dir != "" and OS.shell_open(dir) == OK:
		_say("Opened the folder holding %s." % path)
		return true
	_say("⚠ Could not open the folder holding %s." % path)
	return false

func _delete_row(rid: String) -> void:
	EditorRowOps._delete_row(self, rid)

## Column widths + rows/page survive table switches and editor
## restarts: per-path widths in memory, mirrored into the project's
## editor metadata when running in the editor (headless tests and
## runtime use keep the in-memory copy only).
func _load_editor_prefs() -> void:
	EditorPrefs._load_editor_prefs(self)

func _save_editor_prefs() -> void:
	EditorPrefs._save_editor_prefs(self)

func _stash_widths() -> void:
	EditorPrefs._stash_widths(self)

func _restore_widths() -> void:
	EditorPrefs._restore_widths(self)

## --- Lock, conditional rules, categories, history,
## CSV watch, export-column selection, extra types ---

func _editor_types() -> Array:
	return EditorText._editor_types()

func _editor_element_types() -> Array:
	return EditorText._editor_element_types()

## Scalar types a nested array's inner lists / a struct field
## may hold (no further nesting in this version).
func _editor_inner_types() -> Array:
	var out: Array = []
	for t in _editor_element_types():
		if str(t) not in ["array", "struct", "curve", "gradient",
				"random_range"]:
			out.append(str(t))
	return out

## Struct field types / array-field element types live in
## datum_editor_helpers.gd; wrappers keep every
## call site on the same names.
func _struct_field_types() -> Array:
	return Helpers.struct_field_types()

func _struct_field_element_types() -> Array:
	return Helpers.struct_field_element_types()

## True when the core cannot store this type: the editor
## shows/edits it as text and refuses to create it with a
## named reason instead of a core error.
func _type_needs_core(type: String) -> bool:
	return type in EDITOR_EXTRA_TYPES and type not in DatumTable.TYPES

## Same for array elements (random_range is a column type in
## the core, not an element type — creating array(random_range)
## must refuse here with the reason, not in the core). Nested
## arrays need "array" as an element type in the core.
func _element_needs_core(element: String) -> bool:
	if element == "array":
		return element not in DatumTable.ELEMENT_TYPES
	return element in EDITOR_EXTRA_TYPES \
		and element not in DatumTable.ELEMENT_TYPES

func _type_value_text(type: String, value: Variant) -> String:
	return EditorText._type_value_text(type, value)

## Text typed into a stringname/random_range cell, as the value
## handed to the core: StringName for stringname, "min..max"
## text for random_range (the core coerces its own shape).
func _extra_type_value(type: String, text: String) -> Variant:
	if type == "stringname":
		return StringName(text.strip_edges())
	return text.strip_edges()

# --- Composite types: nested array, struct, curve,
# gradient. Core shapes: nested = type "array",
# element_type "array", inner_type <scalar>; struct fields in
# col["fields"] as [{name, type}, ...] (read tolerantly: dict
# name->type, [name, type] pairs and "name:type" strings too);
# curve cell {"points": [[x, y], ...]}; gradient cell
# {"stops": [[offset, "#hex"], ...]}.

func _inner_type_of(c: Dictionary) -> String:
	return EditorText._inner_type_of(c)

func _is_nested_array(c: Dictionary) -> bool:
	return EditorText._is_nested_array(c)

func _is_array_of_struct(c: Dictionary) -> bool:
	return EditorText._is_array_of_struct(c)

func _is_composite(c: Dictionary) -> bool:
	return EditorText._is_composite(c)

func _type_label(c: Dictionary) -> String:
	return EditorText._type_label(c)

func _field_type_label(f: Dictionary) -> String:
	return EditorText._field_type_label(f)

func _field_column_dict(f: Dictionary) -> Dictionary:
	return EditorText._field_column_dict(f)

func _field_default(f: Dictionary) -> Variant:
	return EditorText._field_default(f)

## Struct-field reading / spec text / parsing live in
## datum_editor_helpers.gd; wrappers keep every
## call site on the same names.
func _struct_fields_of(c: Dictionary) -> Array:
	return Helpers.struct_fields_of(c)

func _struct_fields_text(c: Dictionary) -> String:
	return Helpers.struct_fields_text(c)

func _field_spec_text(f: Dictionary) -> String:
	return Helpers.field_spec_text(f)

func _parse_struct_fields(text: String) -> Dictionary:
	return Helpers.parse_struct_fields(text)

func _parse_struct_fields_at(text: String, depth: int) -> Dictionary:
	return Helpers.parse_struct_fields_at(text, depth)

func _split_top_level(text: String) -> Array:
	return Helpers.split_top_level(text)

func _top_level_colon(text: String) -> int:
	return Helpers.top_level_colon(text)

func _parse_field_spec(fname: String, spec: String,
		depth: int) -> Dictionary:
	return Helpers.parse_field_spec(fname, spec, depth)

func _composite_default(c: Dictionary) -> Variant:
	return EditorText._composite_default(c)

func _color_hex(col: Color) -> String:
	return EditorText._color_hex(col)

func _parse_hex_color(v: Variant) -> Variant:
	return EditorText._parse_hex_color(v)

func _curve_points_of(value: Variant) -> Array:
	return EditorText._curve_points_of(value)

func _curve_easing_of(value: Variant) -> String:
	return EditorText._curve_easing_of(value)

## The stored easing text as-is ("" when absent), for the
## unknown-name case above.
func _curve_easing_raw(value: Variant) -> String:
	return EditorCurveGradient._curve_easing_raw(value)

func _gradient_stops_of(value: Variant) -> Array:
	return EditorText._gradient_stops_of(value)

func _field_summary_text(f: Dictionary, value: Variant) -> String:
	return EditorText._field_summary_text(f, value)

func _composite_summary_text(c: Dictionary, value: Variant) -> String:
	return EditorText._composite_summary_text(c, value)

func _default_summary_text(c: Dictionary) -> String:
	return EditorText._default_summary_text(c)

## Lock gate: every mutating action asks first. Returns true when
## the action must stop (status already names the way out).
func _locked_refuse(action: String) -> bool:
	if not locked:
		return false
	_say("🔒 Workspace is locked — %s refused. Unlock (File ▾ → Unlock workspace) to edit; viewing, search, sort and export still work." % action)
	return true

func set_locked(on: bool) -> void:
	if on == locked:
		_sync_lock_ui()
		return
	if on and _commit_refused():
		return  # refused edit: do not lock over it
	locked = on
	_persist_workspace_prefs()
	_log_history("lock" if on else "unlock",
		table.table_name if table else "")
	_sync_lock_ui()
	if grid:
		refresh()
	_say("🔒 Workspace locked — viewing, search, sort (view order only) and export work; edits are refused." if on
		else "🔓 Workspace unlocked — editing enabled.")

func _sync_lock_ui() -> void:
	if lock_btn:
		# "Lock" -> "Locked" widened the button and shoved
		# Undo/Redo sideways on every toggle; reserve it.
		_reserve_count_width(lock_btn, "🔒 Locked")
		_apply_toolbar_labels()  # Lock label honours compaction
		lock_btn.tooltip_text = "Workspace is locked (view only) — click to unlock and edit again" if locked \
			else "Lock the workspace: viewing, search, sort (view order) and export keep working; every edit is refused until unlocked. The lock is saved in the table file and travels with it."
	if add_row_btn:
		add_row_btn.disabled = locked
	if add_col_btn:
		add_col_btn.disabled = locked
	_sync_toolbar_state()
	_sync_undo_btns()
	_update_title()

func _has_editor_meta() -> bool:
	return EditorText._has_editor_meta(table)

func _table_editor_meta() -> Dictionary:
	return EditorText._table_editor_meta(table)

## Write lock + rules into table.editor_meta. Returns true
## when the in-file copy actually changed. Does not touch the
## dirty flag: callers decide (a user change dirties; the save
## path writes then marks saved).
func _write_editor_meta() -> bool:
	if not _has_editor_meta():
		return false
	# Exact copy, not duplicate(true): a cyclic unknown
	# key in hand-edited editor_meta ERROR-spammed the
	# engine recursion guard on every lock/rule persist
	# (and the bounded _deep_copy comparison then never
	# matched, so persist dirtied a clean table).
	var meta: Dictionary = DatumTable._deep_copy_exact(
		_table_editor_meta())
	var before: Dictionary = DatumTable._deep_copy_exact(meta)
	meta["locked"] = locked
	meta["cond_rules"] = DatumTable._deep_copy(cond_rules)
	if DatumTable._deep_copy_exact(meta) == before:
		return false
	table.set("editor_meta", meta)
	return true

## Lock + rules follow the table: into editor_meta in the file
## (dirty until saved) and, as the old-table fallback, keyed by
## saved path in editor metadata. Unsaved tables: session only
## plus editor_meta in memory, adopted into the file on save.
## Lock + rules in canonical form (missing keys read as
## unlocked / no rules, so a table whose file never
## carried editor_meta compares equal after Lock+unlock).
func _canonical_editor_meta() -> Dictionary:
	var meta: Dictionary = DatumTable._deep_copy_exact(
		_table_editor_meta()) if _has_editor_meta() else {}
	meta["locked"] = locked
	meta["cond_rules"] = DatumTable._deep_copy(cond_rules)
	return meta

func _capture_saved_meta() -> void:
	_saved_editor_meta = _canonical_editor_meta()
	_meta_dirty_forced = false

func _persist_workspace_prefs() -> void:
	_write_editor_meta()
	_meta_dirty = _meta_dirty_forced \
		or _canonical_editor_meta() != _saved_editor_meta
	_sync_dirty()
	_update_title()
	if path.is_empty():
		return
	_locked_by_path[path] = locked
	_cond_rules_by_path[path] = DatumTable._deep_copy(cond_rules)
	_save_editor_prefs()

## File first: editor_meta keys present in the .tres win (even
## locked=false / no rules — the file is authoritative). Only
## when the file carries neither key do the per-path editor
## metadata (old tables) apply; the next save migrates them
## into the file without dirtying the just-opened table.
func _restore_table_prefs() -> void:
	var meta := _table_editor_meta()
	if meta.has("locked") or meta.has("cond_rules"):
		# Only a real bool locks: a hand-edited/imported
		# "false"/1/[] must not script-error in bool() (there is
		# no bool(String) constructor) or silently lock.
		var file_locked = meta.get("locked", false)
		locked = file_locked is bool and file_locked
		var file_rules = meta.get("cond_rules", [])
		cond_rules = DatumTable._deep_copy(file_rules) \
			if file_rules is Array else []
	else:
		var saved_locked = _locked_by_path.get(path, false) \
			if path != "" else false
		locked = saved_locked is bool and saved_locked
		var rules = _cond_rules_by_path.get(path, []) \
			if path != "" else []
		cond_rules = DatumTable._deep_copy(rules) \
			if rules is Array else []
	# Stored duplicates (saved before Add refused them)
	# clean here so the grid/dialog never carry dead
	# rules; the count rides to the dialog's one notice.
	# No persist/dirty on load: the next save writes the
	# cleaned list into the file.
	_cond_dupes_removed = _dedupe_cond_rules()
	_meta_dirty = false
	_capture_saved_meta()
	_sync_lock_ui()

## Drop exact duplicate live rules, first kept; returns
## how many went. Different rules are never touched.
func _dedupe_cond_rules() -> int:
	var kept: Array = []
	for rule in cond_rules:
		if not kept.has(rule):
			kept.append(rule)
	var removed := cond_rules.size() - kept.size()
	if removed > 0:
		cond_rules = kept
	return removed

## Make a cell editor read-only while locked (text stays
## selectable/copyable; the array summary still opens the Row
## Editor to view). Applied to grid + Row Editor cell controls.
func _apply_locked_to(ctrl: Control) -> void:
	if not locked or ctrl == null:
		return
	if ctrl is LineEdit:
		(ctrl as LineEdit).editable = false
	elif ctrl is CheckBox or ctrl is OptionButton \
			or ctrl is ColorPickerButton:
		(ctrl as BaseButton).disabled = true
	elif ctrl is Button and not ctrl.has_meta("datum_array_summary"):
		(ctrl as Button).disabled = true
	elif (ctrl is TextEdit or ctrl is SpinBox or ctrl is Range) \
			and "editable" in ctrl:
		# Custom cell editors build from plain controls; their
		# editable widgets lock like the built-in ones. (Commit
		# also refuses while locked, whatever the widget allows.)
		ctrl.set("editable", false)
	for child in ctrl.get_children():
		if child is Control:
			_apply_locked_to(child)

# --- Change history (session log) ---

func _log_history(action: String, detail: String = "") -> void:
	_history.append({"time": Time.get_time_string_from_system(),
		"action": action, "detail": detail})
	while _history.size() > HISTORY_MAX:
		_history.pop_front()
	if history_dialog and history_dialog.visible:
		_sync_history_dialog()

func history_report_text() -> String:
	return EditorText.history_report_text(_history)

func _build_history_dialog() -> void:
	history_dialog = AcceptDialog.new()
	history_dialog.title = "Change History (this session)"
	history_dialog.ok_button_text = "Close"
	var v := VBoxContainer.new()
	history_dialog.add_child(v)
	_dialog_help(history_dialog,
		"This session's edits and saves (newest last). Not saved in the file.")
	history_label = RichTextLabel.new()
	history_label.bbcode_enabled = false
	history_label.selection_enabled = true
	# Sized to the report on open (see _open_history_dialog):
	# an empty session is two lines, not a 560x320 empty box.
	history_label.custom_minimum_size = Vector2(
		_scaled(560.0), _scaled(64.0))
	v.add_child(history_label)
	var btns := HBoxContainer.new()
	v.add_child(btns)
	# Like every other report dialog: a dead clipboard must
	# say so on the button, not swallow the click silently.
	history_copy_btn = _btn("Copy report", func():
		if not _clipboard_ok():
			history_copy_btn.text = "Clipboard unavailable"
			return
		DisplayServer.clipboard_set(history_report_text())
		history_copy_btn.text = "Copied ✓",
		"Copy this session's change history as text")
	btns.add_child(history_copy_btn)
	history_clear_btn = _btn("Clear history", func():
		_history.clear()
		_sync_history_dialog())
	btns.add_child(history_clear_btn)
	add_child(history_dialog)

func _sync_history_dialog() -> void:
	EditorDialogs._sync_history_dialog(_history, history_label,
		history_clear_btn, history_copy_btn)
	if history_label:
		_size_report(history_label, history_label.text)

func _open_history_dialog() -> void:
	if _commit_refused(): return  # report on the old value buries the refusal
	EditorDialogs._open_history_dialog(_history, history_dialog, history_label,
		history_copy_btn, history_clear_btn)

func column_display_name(c: Dictionary) -> String:
	return EditorText.column_display_name(table, c)

## Optional sibling module (datum_xlsx.gd / datum_relationships.gd)
## as a Script, or null when this build does not carry it.
## Loaded once and cached; a test override wins over disk.
func _module_script(path: String, override: Script) -> Script:
	if override:
		return override
	if _module_script_cache.has(path):
		return _module_script_cache[path]
	var script: Script = null
	if ResourceLoader.exists(path):
		script = load(path) as Script
	_module_script_cache[path] = script
	return script

func _module_instance(path: String, override: Script) -> Object:
	var script := _module_script(path, override)
	if script and script.can_instantiate():
		return script.new()
	return null

func _call_module_door(inst: Object, names: Array,
		arg_variants: Dictionary) -> Dictionary:
	return EditorText._call_module_door(inst, names, arg_variants)

func _first_text(d: Dictionary, keys: Array) -> String:
	return EditorText._first_text(d, keys)

## --- Relationship graph (Analyze menu) ---

func _this_table_label() -> String:
	return EditorText._this_table_label(table, path)

func _relationship_edge(from_table: String, from_column: String,
		to_path: String, kind: String,
		referenced: int) -> Dictionary:
	return EditorText._relationship_edge(from_table, from_column, to_path, kind,
		referenced)

func _ref_ids_in(value: Variant, is_array: bool,
		into: Dictionary) -> void:
	EditorText._ref_ids_in(value, is_array, into)

func _column_ref_count(cn: String, is_array: bool) -> int:
	return EditorText._column_ref_count(table, cn, is_array)

func _struct_field_ref_count(cn: String, fname: String,
		is_array: bool, column_is_array: bool) -> int:
	return EditorText._struct_field_ref_count(table, cn, fname, is_array,
		column_is_array)

func _outgoing_relationship_edges() -> Array:
	return EditorText._outgoing_relationship_edges(table, path)

func _incoming_relationship_edges() -> Dictionary:
	return EditorText._incoming_relationship_edges(table, path)

func _normalize_relationship_edge(raw: Variant) -> Dictionary:
	return EditorText._normalize_relationship_edge(table, path, raw)

func _module_relationships() -> Dictionary:
	return EditorRelationships._module_relationships(self)

func _relationship_edge_line(e: Dictionary) -> String:
	return EditorText._relationship_edge_line(e)

func _relationship_list_text(edges: Array,
		notes: Array) -> String:
	return EditorText._relationship_list_text(table, path, edges, notes)

## Copyable relationship list for the open table (module
## answer when datum_relationships.gd is present, inline
## outgoing edges otherwise; the dialog adds incoming).
func relationship_report_text() -> String:
	return EditorRelationships.relationship_report_text(self)

func _relationship_mermaid(edges: Array) -> String:
	return EditorText._relationship_mermaid(table, path, edges)

## Mermaid flowchart of the same edges, for docs/diagrams.
func relationship_mermaid_text() -> String:
	return EditorRelationships.relationship_mermaid_text(self)

func _build_relationship_dialog() -> void:
	EditorRelationships._build_relationship_dialog(self)

func _open_relationship_dialog() -> void:
	EditorRelationships._open_relationship_dialog(self)

## --- XLSX import/export (Import/Export menus) ---
## The doors live in datum_editor_xlsx.gd (static,
## host-passed); these wrappers keep the editor's names.

func xlsx_available() -> bool:
	return EditorXlsx.xlsx_available(self)

func _xlsx_unavailable() -> String:
	return EditorXlsx._xlsx_unavailable(self)

func _open_xlsx_import() -> void:
	EditorXlsx._open_xlsx_import(self)

func _open_xlsx_export() -> void:
	EditorXlsx._open_xlsx_export(self)

func export_xlsx_to(p: String) -> Dictionary:
	return EditorXlsx.export_xlsx_to(self, p)

func _xlsx_export_result(value: Variant,
		p: String) -> Dictionary:
	return EditorXlsx._xlsx_export_result(self, value, p)

func _write_xlsx_bytes(p: String,
		bytes: PackedByteArray) -> Dictionary:
	return EditorXlsx._write_xlsx_bytes(self, p, bytes)

func import_xlsx_from(p: String,
		sheet: String = "") -> Dictionary:
	return EditorXlsx.import_xlsx_from(self, p, sheet)


# --- Workspace tools ---
# Conditional formatting, column categories, the CSV/JSON
# source watch and export-column selection live in
# datum_editor_workspace.gd (static); these wrappers keep every
# call site on the same names.

## Add one rule {column, op, value, role}; "" or the refusal.
## Persisted into table.editor_meta in the file (dirty until
## saved) with the per-path editor-metadata fallback for old
## tables; unsaved tables adopt them into the file on save.
func add_cond_rule(rule: Dictionary) -> String:
	if locked:
		return "Workspace is locked — unlock to add rules"
	var err := EditorWorkspace.add_cond_rule(table, cond_rules, rule,
		Callable(self, "_persist_workspace_prefs"), grid,
		Callable(self, "refresh"))
	if err == "" and not cond_rules.is_empty():
		# Re-adding a deleted rule un-tombstones it, or a
		# later undo would treat the live rule as deleted.
		var added: Variant = cond_rules[cond_rules.size() - 1]
		_cond_rules_deleted = _cond_rules_deleted.filter(
			func(gone): return not DatumTable._values_equal(gone, added))
	return err

func remove_cond_rule(index: int) -> bool:
	if locked:
		return false
	var gone: Variant = DatumTable._deep_copy(cond_rules[index]) \
		if index >= 0 and index < cond_rules.size() else null
	var ok := EditorWorkspace.remove_cond_rule(cond_rules, index,
		Callable(self, "_persist_workspace_prefs"), grid,
		Callable(self, "refresh"))
	if ok and gone != null and not _cond_rules_deleted.has(gone):
		_cond_rules_deleted.append(gone)
	return ok

func _cond_rule_text(rule: Dictionary) -> String:
	return EditorWorkspace._cond_rule_text(rule)

func _cond_rule_matches(rule: Dictionary, value: Variant) -> bool:
	return EditorWorkspace._cond_rule_matches(rule, value)

func _cond_for(cn: String, value: Variant) -> Dictionary:
	return EditorWorkspace._cond_for(cond_rules, cn, value)

func _build_cond_dialog() -> void:
	var built := EditorWorkspace._build_cond_dialog(self,
		Callable(self, "_dialog_help"), Callable(self, "_btn"),
		Callable(self, "_error_label"),
		Callable(self, "_sync_cond_buttons"),
		Callable(self, "remove_cond_rule"),
		Callable(self, "_sync_cond_dialog"),
		Callable(self, "_say"),
		Callable(self, "_apply_add_cond_rule"),
		func():
			if locked: return
			for rule in cond_rules:
				var gone: Variant = DatumTable._deep_copy(rule)
				if not _cond_rules_deleted.has(gone):
					_cond_rules_deleted.append(gone)
			EditorWorkspace._clear_cond_rules(cond_rules,
			Callable(self, "_persist_workspace_prefs"),
			Callable(self, "_sync_cond_dialog"), grid,
			Callable(self, "refresh"), Callable(self, "_say")),
		Callable(self, "_set_dialog_msg"))
	cond_dialog = built[0] as AcceptDialog
	cond_list = built[1] as ItemList
	cond_col_pick = built[2] as OptionButton
	cond_op_pick = built[3] as OptionButton
	cond_value = built[4] as LineEdit
	cond_role_pick = built[5] as OptionButton
	cond_msg = built[6] as Label
	cond_remove_btn = built[7] as Button
	cond_add_btn = built[8] as Button
	cond_clear_all_btn = built[9] as Button

func _sync_cond_buttons() -> void:
	EditorWorkspace._sync_cond_buttons(cond_rules, cond_list,
		cond_col_pick, cond_op_pick, cond_role_pick,
		cond_remove_btn, cond_add_btn, cond_clear_all_btn, locked)

func _sync_cond_dialog() -> void:
	EditorWorkspace._sync_cond_dialog(table, cond_rules, cond_list,
		cond_col_pick, cond_op_pick, cond_role_pick,
		cond_remove_btn, cond_add_btn, cond_clear_all_btn, locked)

func _open_cond_dialog() -> void:
	# Live duplicates can still arrive after load (undo
	# adopting meta, a hand-edited file): clean on open,
	# persist the cleaned list, and say so once in the
	# dialog instead of silently shrinking the list.
	# Locked: viewing only — the dedupe cleanup writes
	# editor_meta, so it waits for an unlocked open.
	var removed := 0 if locked else \
		_cond_dupes_removed + _dedupe_cond_rules()
	_cond_dupes_removed = 0
	if removed > 0:
		_persist_workspace_prefs()
	EditorWorkspace._open_cond_dialog(cond_dialog, cond_msg,
		cond_value, Callable(self, "_commit_focused_door"),
		Callable(self, "_sync_cond_dialog"),
		Callable(self, "_set_dialog_msg"))
	if removed > 0:
		# A cleanup success, not an error: success colour,
		# not the error label's red.
		_set_dialog_msg(cond_msg, "✓ Removed %d duplicate conditional formatting %s (the first matching rule tints the cell, so an identical copy did nothing)." % [removed, _plural(removed, "rule", "rules")], "success")

func _apply_add_cond_rule() -> void:
	EditorWorkspace._apply_add_cond_rule(cond_rules, cond_col_pick,
		cond_op_pick, cond_value, cond_role_pick, cond_msg,
		Callable(self, "add_cond_rule"),
		Callable(self, "_sync_cond_dialog"),
		Callable(self, "_say"),
		Callable(self, "_set_dialog_msg"))

func column_categories() -> Array:
	return EditorWorkspace.column_categories(table)

func _column_visible(c: Dictionary) -> bool:
	return EditorWorkspace._column_visible(c, category_filter,
		_category_filter_set)

func set_category_filter(cat: String, is_set: bool) -> void:
	EditorWorkspace.set_category_filter(self, table, grid,
		row_editor_panel, cat, is_set,
		func(c: String, s: bool):
			category_filter = c
			_category_filter_set = s,
		Callable(self, "_focused_row_known"), _focused_rid,
		Callable(self, "_preserve_focus"),
		Callable(self, "_focus_first_shown"),
		Callable(self, "refresh"),
		Callable(self, "_column_visible"),
		Callable(self, "_say"))

## Stable reorder of the schema so same-category columns sit
## together (uncategorized last). One undo step.
func group_columns_by_category() -> void:
	EditorWorkspace.group_columns_by_category(table,
		Callable(self, "_locked_refuse"),
		Callable(self, "_commit_focused_door"),
		Callable(self, "_snapshot"),
		Callable(self, "_discard_if_unchanged"),
		Callable(self, "_log_history"),
		Callable(self, "_say"), Callable(self, "refresh"))

func _build_category_dialog() -> void:
	var built := EditorWorkspace._build_category_dialog(self,
		Callable(self, "_dialog_help"),
		Callable(self, "set_category_filter"))
	category_dialog = built[0] as AcceptDialog
	category_pick = built[1] as OptionButton
	category_msg = built[2] as Label

func _open_category_dialog() -> void:
	EditorWorkspace._open_category_dialog(category_dialog,
		category_pick, category_msg, category_filter,
		_category_filter_set,
		Callable(self, "_commit_focused_door"),
		Callable(self, "column_categories"))

func _set_watch_state(file: String, kind: String, mtime: int,
		pending: bool, dirty_armed: bool) -> void:
	_watch_file = file
	_watch_kind = kind
	_watch_mtime = mtime
	_watch_pending = pending
	_watch_dirty_armed = dirty_armed

func _start_csv_watch(p: String, kind: String) -> void:
	EditorWorkspace._start_csv_watch(p, kind, _watch_timer,
		is_inside_tree(), watch_remerge_btn, watch_dismiss_btn,
		Callable(self, "_rescue_hidden_focus"),
		Callable(self, "_set_watch_state"))

func _stop_csv_watch() -> void:
	EditorWorkspace._stop_csv_watch(_watch_timer,
		watch_remerge_btn, watch_dismiss_btn,
		Callable(self, "_rescue_hidden_focus"),
		Callable(self, "_set_watch_state"))

func _sync_watch_ui() -> void:
	EditorWorkspace._sync_watch_ui(_watch_pending, _watch_file,
		watch_remerge_btn, watch_dismiss_btn,
		Callable(self, "_rescue_hidden_focus"))

## Poll (timer, 2s): a changed source only OFFERS the re-merge.
func _check_csv_watch() -> void:
	if _watch_file.is_empty() or _watch_pending:
		return
	if not FileAccess.file_exists(_watch_file):
		if _watch_mtime != -1:
			_watch_mtime = -1
			_say("⚠ Watched source file is gone: %s — Import → Merge picks a new one." % _watch_file)
		return
	var m := FileAccess.get_modified_time(_watch_file)
	if m != _watch_mtime:
		_watch_pending = true
		_watch_dirty_armed = false
		_sync_watch_ui()
		_say("↻ %s changed on disk — Re-merge (footer) merges it by row id; nothing was merged automatically.%s%s" % [
			_watch_file.get_file(),
			" This table has unsaved changes: the merge preview names them before anything merges (one Undo reverts)." if dirty else "",
			" Workspace is locked: unlock to re-merge." if locked else ""])

func _on_watch_remerge() -> void:
	if not _watch_pending:
		return
	if _commit_refused(): return  # merging on the old value buries the refusal
	if _locked_refuse("re-merging the changed file"):
		return
	# No double-click arm any more: the merge preview is
	# the ask, and it names the unsaved changes it would
	# merge over. Cancelling it restores this offer.
	var file := _watch_file
	var kind := _watch_kind
	_watch_pending = false
	_watch_dirty_armed = false
	_sync_watch_ui()
	var restore_offer := func():
		_watch_pending = true
		_sync_watch_ui()
	# A watched workbook re-merges as a workbook, never
	# through the CSV reader.
	var merged := not _merge_xlsx(file, restore_offer).is_empty() \
		if kind == "xlsx" else _merge_picked(
			file, kind == "json", restore_offer)
	if not merged:
		# Failed merge: keep the offer standing.
		_watch_pending = true
		_sync_watch_ui()

func _dismiss_watch_change() -> void:
	if _commit_refused(): return
	EditorWorkspace._dismiss_watch_change(_watch_file, _watch_kind,
		watch_remerge_btn, watch_dismiss_btn,
		Callable(self, "_rescue_hidden_focus"),
		Callable(self, "_set_watch_state"),
		Callable(self, "_say"))

func _method_arg_count(obj: Object, method: String) -> int:
	return EditorWorkspace._method_arg_count(obj, method)

func export_columns_text(is_json: bool, columns: Array) -> Dictionary:
	return EditorWorkspace.export_columns_text(table, is_json, columns)

func _build_export_cols_dialog() -> void:
	var built := EditorWorkspace._build_export_cols_dialog(self,
		Callable(self, "_dialog_help"), Callable(self, "_btn"),
		func(): return export_cols_checks,
		Callable(self, "_sync_export_cols_dialog"),
		Callable(self, "_apply_export_cols_dialog"))
	export_cols_dialog = built[0] as AcceptDialog
	export_cols_box = built[1] as VBoxContainer
	export_cols_count = built[2] as Label

func _open_export_cols_dialog(is_json: bool) -> void:
	EditorWorkspace._open_export_cols_dialog(is_json, table,
		export_cols_dialog, export_cols_box, _export_columns,
		Callable(self, "_commit_focused_door"),
		Callable(self, "_say"),
		Callable(self, "_sync_export_cols_dialog"),
		func(j: bool): _export_cols_json = j,
		func(checks: Array): export_cols_checks = checks)

func _sync_export_cols_dialog() -> void:
	EditorWorkspace._sync_export_cols_dialog(export_cols_dialog,
		export_cols_checks, export_cols_count)

func _apply_export_cols_dialog() -> void:
	EditorWorkspace._apply_export_cols_dialog(export_cols_checks,
		export_cols_dialog, _export_cols_json, csv_dialog,
		Callable(self, "_say"),
		Callable(self, "_suggested_filename"),
		func(cols: Array): _export_columns = cols,
		func(mode: String): csv_mode = mode,
		Callable(self, "_os_dialog_start_dir"),
		Callable(self, "_after_dialog_hidden"))

func _write_export_columns(p: String, is_json: bool) -> void:
	EditorWorkspace._write_export_columns(p, is_json,
		_export_columns,
		Callable(self, "export_columns_text"),
		Callable(self, "_say"),
		Callable(self, "_log_history"),
		Callable(self, "_export_note"))

func _build_rename_dialog() -> void:
	rename_dialog = AcceptDialog.new(); rename_dialog.title = "Rename Table"
	rename_dialog.dialog_hide_on_ok = false
	rename_dialog.ok_button_text = "Rename"
	var v := VBoxContainer.new(); v.custom_minimum_size.x = _scaled(340.0)
	rename_dialog.add_child(v)
	_dialog_help(rename_dialog,
		"Name drives the row class (Weapons → WeaponsRow). Regenerate it after.")
	rename_edit = LineEdit.new(); rename_edit.placeholder_text = "e.g. Weapons"
	rename_edit.tooltip_text = "New table name (drives the generated row class name)"
	rename_edit.text_changed.connect(func(_t): _sync_rename_buttons())
	v.add_child(rename_edit)
	rename_error = _error_label(); rename_error.custom_minimum_size.x = _scaled(324.0)
	v.add_child(rename_error)
	rename_edit.text_submitted.connect(func(_t): _apply_rename_dialog())
	rename_dialog.confirmed.connect(_apply_rename_dialog)
	add_child(rename_dialog)

## Merge a public Google Sheet from the editor: paste an
## anyone-with-link / published share URL, Datum fetches its
## CSV export (the only network request the editor makes, and
## only on this explicit action) and merges by row id through
## the same diff preview as a file merge. Private sheets need
## OAuth, which Datum does not do; Google's sign-in page is
## named as such instead of failing as bad CSV.
func _build_sheets_dialog() -> void:
	sheets_dialog = AcceptDialog.new()
	sheets_dialog.title = "Merge Google Sheet"
	sheets_dialog.dialog_hide_on_ok = false
	sheets_dialog.ok_button_text = "Fetch & preview merge"
	var v := VBoxContainer.new(); v.custom_minimum_size.x = _scaled(520.0)
	sheets_dialog.add_child(v)
	_dialog_help(sheets_dialog,
		"Paste an anyone-with-link or published Google Sheet URL. Datum downloads its CSV and previews the merge by row id; nothing changes until you click Merge.")
	# Visible one-liner, not only behind the ? help: a first-time user
	# pasting a private-sheet link needs the anyone-with-link rule before
	# Fetch.
	var sheets_hint := _muted_label(
		"Anyone-with-link or published sheet. Datum previews the merge by row id — nothing changes until you click Merge.", 12)
	sheets_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sheets_hint.custom_minimum_size.x = _scaled(504.0)
	v.add_child(sheets_hint)
	sheets_url_edit = LineEdit.new()
	sheets_url_edit.placeholder_text = "https://docs.google.com/spreadsheets/d/…"
	sheets_url_edit.tooltip_text = "Google Sheet share URL (anyone with the link, or published to the web). The first row must be the id header, like CSV import."
	v.add_child(sheets_url_edit)
	sheets_error = _error_label()
	sheets_error.custom_minimum_size.x = _scaled(504.0)
	v.add_child(sheets_error)
	sheets_url_edit.text_submitted.connect(func(_t): _fetch_sheets_dialog())
	sheets_dialog.confirmed.connect(_fetch_sheets_dialog)
	sheets_dialog.canceled.connect(_cancel_sheets_fetch)
	add_child(sheets_dialog)
	# Backdrop dim: the sheet behind the dialog
	# steps back so the modal reads as the one live surface
	# (Unreal's modal windows dim the editor). Top-level so
	# the screen's VBox never lays it out; colour is the
	# live palette bg at alpha, re-derived on every open.
	var dim_layer := CanvasLayer.new()
	dim_layer.layer = 10
	add_child(dim_layer)
	_sheets_dim = ColorRect.new()
	_sheets_dim.name = "SheetsDim"
	_sheets_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sheets_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_sheets_dim.visible = false
	dim_layer.add_child(_sheets_dim)
	sheets_dialog.visibility_changed.connect(func():
		if not sheets_dialog.visible and _sheets_dim:
			_sheets_dim.visible = false)
	sheets_http = HTTPRequest.new()
	sheets_http.timeout = 30.0
	# No standing request_completed connection: each fetch
	# connects one-shot bound to its generation, so a stale
	# completion (cancelled, or for the previous table) can
	# never be mistaken for the fetch now in flight.
	add_child(sheets_http)

## Sheets primary action: accent-filled like Unreal's
## default button, colours live from the editor palette
## (accent + readable ink on it), re-derived per open so
## a theme flip never strands the old accent.
func _style_sheets_primary() -> void:
	var ok := sheets_dialog.get_ok_button()
	if ok == null:
		return
	ok.set_meta("datum_primary", true)
	var pal := _pal()
	var accent: Color = pal.accent
	var ink := EditorTheme._on_accent(accent)
	var margins := _button_margins()
	var r := _button_radius()
	ok.add_theme_stylebox_override("normal",
		_flat(accent, Color(0, 0, 0, 0), 0, r, margins))
	ok.add_theme_stylebox_override("hover",
		_flat(accent.lightened(0.12), Color(0, 0, 0, 0), 0, r, margins))
	ok.add_theme_stylebox_override("pressed",
		_flat(accent.darkened(0.12), Color(0, 0, 0, 0), 0, r, margins))
	ok.add_theme_stylebox_override("hover_pressed",
		_flat(accent.darkened(0.12), Color(0, 0, 0, 0), 0, r, margins))
	ok.add_theme_stylebox_override("disabled",
		_flat(pal.surface, pal.border, 1, r, margins))
	for item in ["font_color", "font_hover_color",
			"font_pressed_color", "font_focus_color"]:
		ok.add_theme_color_override(item, ink)
	ok.add_theme_color_override("font_disabled_color", pal.muted)

func _open_sheets_dialog() -> void:
	if _locked_refuse("merging a Google Sheet"): return
	if _commit_refused(): return
	sheets_error.visible = false
	_style_sheets_primary()
	if _sheets_dim:
		# Dark theme: bg at alpha. Light theme: that washed
		# the editor out instead of dimming it, so a plain
		# dark veil at lower alpha.
		var dim_c: Color = _pal().bg
		if dim_c.get_luminance() < 0.5:
			dim_c.a = 0.55
		else:
			dim_c = Color(0, 0, 0, 0.28)
		_sheets_dim.color = dim_c
		_sheets_dim.visible = true
	sheets_dialog.reset_size()
	sheets_dialog.popup_centered()
	sheets_url_edit.grab_focus.call_deferred()
	sheets_url_edit.select_all.call_deferred()

func _sheets_fail(msg: String) -> void:
	sheets_fetching = false
	sheets_error.text = "⚠ " + msg
	sheets_error.visible = true
	sheets_dialog.get_ok_button().disabled = false
	sheets_dialog.ok_button_text = "Fetch & preview merge"

## Invalidate any Sheets fetch in flight: cancel the
## request, drop its completion, and put the dialog's
## primary button back. Called on dialog cancel and on
## every table swap — a fetch armed for the outgoing
## table must never open its merge preview on the next.
func _cancel_sheets_fetch() -> void:
	_sheets_fetch_gen += 1
	if sheets_http:
		for conn in sheets_http.request_completed.get_connections():
			sheets_http.request_completed.disconnect(conn.callable)
		if sheets_fetching:
			sheets_http.cancel_request()
	sheets_fetching = false
	if sheets_dialog:
		sheets_dialog.get_ok_button().disabled = false
		sheets_dialog.ok_button_text = "Fetch & preview merge"

func _fetch_sheets_dialog() -> void:
	if sheets_fetching: return
	var built := DatumTable.google_sheet_csv_url(sheets_url_edit.text)
	if not built.ok:
		_sheets_fail(str(built.error))
		return
	sheets_fetching = true
	_sheets_fetch_gen += 1
	var gen := _sheets_fetch_gen
	var fetch_table_gen := _table_gen
	sheets_error.visible = false
	sheets_dialog.get_ok_button().disabled = true
	sheets_dialog.ok_button_text = "Fetching…"
	sheets_http.request_completed.connect(
		_on_sheets_fetched.bind(gen, fetch_table_gen),
		CONNECT_ONE_SHOT)
	var err := sheets_http.request(str(built.url))
	if err != OK:
		_cancel_sheets_fetch()
		_sheets_fail("Could not start the download (%s). Check the URL and your connection." % error_string(err))

func _on_sheets_fetched(result: int, response_code: int,
		_headers: PackedStringArray, body: PackedByteArray,
		gen: int, fetch_table_gen: int) -> void:
	# Stale completion: cancelled, superseded, or the table
	# swapped under the fetch. Touch nothing — the dialog
	# state it would restore belongs to the new showing.
	if not sheets_fetching or gen != _sheets_fetch_gen \
			or fetch_table_gen != _table_gen:
		return
	if sheets_dialog.has_meta("datum_closing"):
		# Cancel pressed, fade still running: the fetch
		# landing inside it must not open the merge anyway.
		_cancel_sheets_fetch()
		return
	sheets_fetching = false
	sheets_dialog.get_ok_button().disabled = false
	sheets_dialog.ok_button_text = "Fetch & preview merge"
	if result != HTTPRequest.RESULT_SUCCESS:
		_sheets_fail("Download failed (result %d). Check your connection and that the sheet is shared as anyone-with-link." % result)
		return
	if response_code != 200:
		_sheets_fail("Google answered HTTP %d. Share the sheet as anyone-with-link (or publish it) and retry; private sheets need OAuth, which Datum does not do." % response_code)
		return
	var decoded := DatumTable.decode_import_bytes(body)
	if not decoded.ok:
		_sheets_fail(str(decoded.error))
		return
	var text := str(decoded.text)
	_animate_dialog_out(sheets_dialog)
	# Merge preview is the next exclusive window; wait
	# for this dialog's fade-out hide (see _after_dialog_hidden).
	# The table can still swap inside that fade, so the
	# preview re-checks the generation it was fetched for.
	_after_dialog_hidden(sheets_dialog, func():
		if fetch_table_gen != _table_gen:
			return
		_merge_with_preview("Google Sheet",
			func(target: DatumTable) -> Dictionary:
				return target.merge_google_sheet_csv_text(text),
			func(res: Dictionary):
				_log_history("merge", "Google Sheet (+%d, ~%d)" % [
					int(res.get("added", 0)),
					int(res.get("updated", 0))])))

func _sync_rename_buttons() -> void:
	EditorDialogs._sync_rename_buttons(table, rename_dialog, rename_edit,
		rename_row_dialog, rename_row_edit, rename_row_target)

func _open_rename_dialog() -> void:
	if _locked_refuse("renaming the table"): return
	if _commit_refused(): return
	rename_edit.text = table.table_name
	rename_error.visible = false
	_sync_rename_buttons()
	rename_dialog.reset_size()  # refit on open: retained size left dead space
	rename_dialog.popup_centered()
	rename_edit.grab_focus.call_deferred()  # same-frame grab can lose focus/selection in a fresh native window
	rename_edit.select_all.call_deferred()

func _apply_rename_dialog() -> void:
	var err := rename_table(rename_edit.text)
	if err != "":
		rename_error.text = "⚠ " + err
		rename_error.visible = true
		return
	_animate_dialog_out(rename_dialog)

## Row-id rename dialogs: a typed action from the row menu (the
## inline id cell and F2 reach the same flow), and the preview
## shown when project tables reference the id — exactly which
## files would be rewritten and saved, what is skipped, and
## what Undo does not cover, before anything changes.
func _build_rename_row_dialogs() -> void:
	rename_row_dialog = AcceptDialog.new()
	rename_row_dialog.title = "Rename Row Id"
	rename_row_dialog.dialog_hide_on_ok = false
	rename_row_dialog.ok_button_text = "Rename"
	var v := VBoxContainer.new(); v.custom_minimum_size.x = _scaled(380.0)
	rename_row_dialog.add_child(v)
	_dialog_help(rename_row_dialog,
		"Referencing tables are checked before anything is rewritten.")
	rename_row_edit = LineEdit.new()
	rename_row_edit.placeholder_text = "new row id"
	rename_row_edit.tooltip_text = "New row id (references in other tables are previewed before any rewrite)"
	rename_row_edit.text_changed.connect(func(_t): _sync_rename_buttons())
	v.add_child(rename_row_edit)
	rename_row_error = _error_label()
	rename_row_error.custom_minimum_size.x = _scaled(364.0)
	v.add_child(rename_row_error)
	rename_row_edit.text_submitted.connect(
		func(_t): _apply_rename_row_dialog())
	rename_row_dialog.confirmed.connect(_apply_rename_row_dialog)
	rename_row_dialog.canceled.connect(func():
		_say("Rename cancelled — nothing changed.")
		if table and table.has_row(rename_row_target):
			_queue_focus(rename_row_target, 0)
			refresh())
	add_child(rename_row_dialog)
	rename_refs_dialog = ConfirmationDialog.new()
	rename_refs_dialog.title = "Rename Row Id — Update References?"
	rename_refs_dialog.dialog_hide_on_ok = false
	rename_refs_dialog.ok_button_text = "Rewrite refs + rename"
	rename_refs_dialog.cancel_button_text = "Cancel"
	rename_refs_label = RichTextLabel.new()
	rename_refs_label.bbcode_enabled = false
	rename_refs_label.selection_enabled = true
	rename_refs_label.custom_minimum_size = Vector2(
		_scaled(520.0), _scaled(160.0))  # sized to the preview on open
	rename_refs_dialog.add_child(rename_refs_label)
	rename_refs_only_btn = rename_refs_dialog.add_button(
		"Rename only", true, "rename_only")
	rename_refs_only_btn.tooltip_text = "Rename in this table only; referencing cells keep the old id and dangle (Validate flags them)"
	rename_refs_dialog.confirmed.connect(_on_rename_refs_confirmed)
	rename_refs_dialog.custom_action.connect(
		func(action: StringName):
			if action == &"rename_only":
				_on_rename_refs_only())
	rename_refs_dialog.canceled.connect(_on_rename_refs_canceled)
	add_child(rename_refs_dialog)

func _open_rename_row_dialog(rid: String) -> void:
	if _locked_refuse("renaming a row"): return
	var resolved = _resolve_row_after_commit(rid)
	if resolved == null: return  # refused commit named itself
	rid = str(resolved)
	if not table.has_row(rid):
		_say("⚠ No such row: " + rid)
		return
	rename_row_target = rid
	rename_row_dialog.title = "Rename Row Id '%s'" % _display_id(rid)
	rename_row_edit.text = rid
	rename_row_error.visible = false
	_sync_rename_buttons()
	rename_row_dialog.reset_size()  # refit on open: retained size left dead space
	rename_row_dialog.popup_centered()
	rename_row_edit.grab_focus.call_deferred()
	rename_row_edit.select_all.call_deferred()

func _apply_rename_row_dialog() -> void:
	var err := _rename_row(rename_row_target, rename_row_edit.text, true)
	if err != "":
		rename_row_error.text = "⚠ " + err
		rename_row_error.visible = true
		rename_row_edit.grab_focus()
		rename_row_edit.select_all()
		return
	# Applied, or the references preview took over (it hides
	# this dialog itself); hiding again is a no-op.
	_animate_dialog_out(rename_row_dialog)

func _column_label(cn: String) -> String:
	return EditorText._column_label(cn, table)

## The current sort target as named to the user: "id" alone
## is ambiguous while a real "id" column exists.
func _sort_label() -> String:
	if sort_col == "id" and table != null and table.has_column("id"):
		return "id (row id)" if _sort_by_row_id else "id (column)"
	return _column_label(sort_col)

static func _display_id(id: String) -> String:
	return EditorText._display_id(id)

## Rename as one undoable edit. Returns "" or the refusal reason.
func rename_table(new_name: String) -> String:
	if _locked_refuse("renaming the table"):
		return "Workspace is locked — unlock to edit."
	new_name = new_name.strip_edges()
	if new_name.is_empty(): return "Table name is empty."
	if new_name == table.table_name:
		_say("Table is already named '%s'." % new_name)
		return ""
	# Invisible/bidi characters, a slash and an overlong
	# name are refused before anything moves (no snapshot,
	# no history): they spoof or break every place the
	# name is shown, filed or generated from.
	var name_issue := EditorDialogs._table_name_issue(new_name)
	if name_issue != "":
		return name_issue
	# Two tables with one name generate one row class
	# name and read as one table in Project Tables.
	for info in _scan_project_tables():
		if str(info.path) != path \
				and str(info.name).to_lower() \
					== new_name.to_lower():
			return "Another table in this project is already named '%s' (%s) — pick a different name." % [
				new_name, str(info.path)]
	_snapshot()
	table.table_name = new_name
	table.emit_changed()
	_log_history("rename table", new_name)
	_say("Renamed table to '%s' (Undo to revert; regenerate the row class to match)." % new_name)
	_preserve_focus()
	refresh()
	return ""

## Help tour text + dialog live in datum_editor_help.gd
## (static); these wrappers keep the editor's names.
const HELP_TEXT := EditorHelp.HELP_TEXT

func _help_bbcode() -> String:
	return EditorHelp._help_bbcode(self)

func _style_help_label() -> void:
	EditorHelp._style_help_label(self)

func _build_help_dialog() -> void:
	EditorHelp._build_help_dialog(self)

func _open_help_dialog() -> void:
	EditorHelp._open_help_dialog(self)

## Quick Actions palette: the actions live in five menus plus the
## toolbar and the row/column ▾ menus — a first-time user
## cannot find Pivot / Merge / Bulk without opening each one.
## One searchable list over the SAME actions: entries are read
## from the real PopupMenus on open (dynamic Bulk scope, Filter
## count, checked toggles, locked/disabled state included) and
## running one emits that menu's id_pressed, so the palette can
## never drift from the menus it mirrors. Plain controls only —
## the derived editor theme styles them like every other dialog.
func _build_palette_dialog() -> void:
	var built := EditorPalette._build_palette_dialog(self,
		Callable(self, "_scaled"), Callable(self, "_scaled_int"),
		Callable(self, "_muted_label"),
		Callable(self, "_sync_palette_list"),
		Callable(self, "_palette_search_key"),
		Callable(self, "_run_palette_at"))
	palette_dialog = built[0] as AcceptDialog
	palette_search = built[1] as LineEdit
	palette_list = built[2] as ItemList
	palette_hint = built[3] as Label


func _open_palette() -> void:
	EditorPalette._open_palette(palette_dialog,
		palette_search, Callable(self, "_commit_focused_door"),
		Callable(self, "_sync_menus"),
		Callable(self, "_sync_toolbar_state"),
		Callable(self, "_sync_undo_btns"),
		Callable(self, "_palette_actions"),
		func(entries: Array):
			_palette_entries = entries
			_sync_palette_list())


## Close like Esc / the window button: emit canceled so the
## shared handler lands focus back on the edited cell (a bare
## hide() skipped it and left the keyboard nowhere).
func _close_palette() -> void:
	EditorPalette._close_palette(palette_dialog)


## Harvest the actions: toolbar-only actions first (the constant
## ones), then each menu in toolbar order, then the focused
## row's and column's ▾ menus when there is a focused cell.
func _palette_actions() -> Array:
	# Row menus exist only for rendered page rows; a focused
	# row off-page (or filtered out) still gets its actions.
	if table and _focused_rid != "" and table.has_row(_focused_rid) \
			and not _row_menus.has(_focused_rid):
		_row_menus[_focused_rid] = _row_menu(_focused_rid)
	return EditorPalette._palette_actions(table, add_row_btn,
		duplicate_btn, remove_btn, row_editor_prev_btn,
		row_editor_next_btn, undo_btn, redo_btn,
		select_shown_btn, invert_selected_btn,
		clear_selected_btn, stats_toggle, search, file_menu,
		import_menu, export_menu, edit_menu, analyze_menu,
		_row_editor_has, _stats_expanded, _focused_rid,
		_focused_col, _focused_col_name, _row_menus,
		_col_menus, Callable(self, "add_row"),
		Callable(self, "_duplicate_toolbar"),
		Callable(self, "_remove_toolbar"),
		Callable(self, "show_validation"),
		Callable(self, "_step_row_editor"),
		Callable(self, "_focus_row_editor_filter"),
		Callable(self, "undo"), Callable(self, "redo"),
		Callable(self, "select_shown"),
		Callable(self, "invert_selection"),
		Callable(self, "_clear_selection"),
		func():
			_stats_expanded = not _stats_expanded
			if _stats_expanded:
				_update_stats_footer()
			else:
				if stats_footer: stats_footer.text = ""
				_stats_footer_key = ""
				_sync_stats_footer(),
		Callable(self, "_open_help_dialog"),
		Callable(self, "_focused_row_known"))


func _sync_palette_list() -> void:
	var synced := EditorPalette._sync_palette_list(
		palette_list, palette_search, palette_hint,
		_palette_entries, _palette_recent)
	if synced.size() == 2:
		_palette_shown = synced[0]
		_palette_recent_shown = int(synced[1])


func _palette_key(e: Dictionary) -> String:
	return EditorText._palette_key(e)


func _palette_strip_quoted(text: String) -> String:
	return EditorText._palette_strip_quoted(text)


func _palette_record_recent(e: Dictionary) -> void:
	_palette_recent = EditorPalette._palette_record_recent(
		_palette_recent, e)
	_save_editor_prefs()


## Keyboard from the search box (focus never has to leave it):
## Up/Down, Tab/Shift+Tab and Ctrl+P/N step (holding the key
## repeats), PgUp/PgDn jump a page of items, Enter runs,
## Esc clears a typed query first and closes on an empty
## one, Ctrl+Shift+K toggles closed outright. Selection
## skips greyed actions; stepping wraps, page jumps clamp
## at the ends. Plain Home/End stay the search box's keys.
func _palette_search_key(event: InputEvent) -> void:
	EditorPalette._palette_search_key(palette_search,
		palette_list, Callable(self, "_close_palette"),
		Callable(self, "_run_palette_at"),
		Callable(self, "_palette_move"),
		Callable(self, "_palette_jump"), event)


func _palette_move(dir: int) -> void:
	EditorPalette._palette_move(palette_list, dir)


## PgUp/PgDn: jump PALETTE_PAGE items, clamped to the ends
## (no wrap — a page jump that teleports to the other end
## reads as losing your place), landing on a runnable item.
func _palette_jump(delta: int) -> void:
	EditorPalette._palette_jump(palette_list, delta)


func _run_palette_at(list_index: int) -> void:
	EditorPalette._run_palette_at(_palette_shown,
		_palette_entries, palette_dialog,
		Callable(self, "_palette_record_recent"),
		Callable(self, "_palette_after_run"), list_index)


func _palette_after_run() -> void:
	EditorPalette._palette_after_run(self,
		Callable(self, "_any_dialog_open"),
		Callable(self, "_restore_lost_focus"))


func _build_validation_dialog() -> void:
	validation_dialog = AcceptDialog.new(); validation_dialog.title = "Validation Report"
	validation_dialog.ok_button_text = "Close"
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation",
		_scaled_int(8.0))
	validation_dialog.add_child(v)
	validation_label = RichTextLabel.new()
	validation_label.selection_enabled = true
	# Sized to the report in _size_report before each popup;
	# a fixed 560x360 made a valid table a huge empty box.
	validation_label.custom_minimum_size = Vector2(
		_scaled(420.0), _scaled(44.0))
	v.add_child(validation_label)
	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation",
		_scaled_int(8.0))
	v.add_child(btns)
	validation_copy_btn = _btn("Copy report", func():
		if not _clipboard_ok():
			validation_copy_btn.text = "Clipboard unavailable"
			return
		DisplayServer.clipboard_set(_report_text)
		validation_copy_btn.text = "Copied ✓"
		# This window also serves Extension Actions; the
		# verdict names the report actually copied.
		_say("%s copied to the clipboard." % validation_dialog.title),
		"Copy the validation report above as text")
	btns.add_child(validation_copy_btn)
	report_invalid_btn = _btn("Show invalid only", func():
		# Close the report: it covers the very rows this filters
		# to, so the click would look like it did nothing.
		_animate_dialog_out(validation_dialog)
		if not invalid_only:
			# Land on the first invalid row, ready to fix it.
			var invalid := _invalid_set()
			for r in table.rows:
				if r is Dictionary and invalid.has(str(r.get("id", ""))):
					_queue_focus(str(r.get("id", "")), 0)
					break
		set_invalid_only(not invalid_only)
		report_invalid_btn.text = "Show all rows" if invalid_only else "Show invalid only")
	btns.add_child(report_invalid_btn)
	# Closing a dialog whose refresh-behind-it freed the focused
	# cell left keyboard focus on nothing.
	validation_dialog.visibility_changed.connect(func():
		if not validation_dialog.visible: _restore_lost_focus())
	add_child(validation_dialog)

## Replacing the table (New/Open/Import) must not silently drop edits.
func _confirm_discard(action: Callable) -> void:
	if _commit_refused(): return  # refused edit is unsaved work: neither run nor ask to discard
	# The landing blank behind the browser is not a table the
	# user opened or made; opening the first card must not ask
	# to discard it.
	if not dirty or not _has_open_table:
		action.call()
		return
	_pending_action = action
	_pending_after_save = false
	# Name what is at stake: a generic "This table" left a
	# first-time user guessing which file (or never-saved
	# table) Discard would throw away.
	confirm_dialog.dialog_text = \
		"'%s' (%s) has unsaved changes. Discard them?" % [
			table.table_name if table else "Datum",
			path if path != "" else "not saved yet"]
	if confirm_save_btn:
		confirm_save_btn.text = "Save" if path != "" else "Save As…"
	confirm_dialog.reset_size()  # refit on open: retained size left dead space
	confirm_dialog.popup_centered()
	# AcceptDialog focuses its OK button — here that is
	# Discard, so a reflexive Enter threw the unsaved table
	# away. Land on Save: Enter keeps the work and proceeds.
	if confirm_save_btn:
		confirm_save_btn.grab_focus.call_deferred()

## Save from the unsaved-changes dialog, then run the pending
## New/Open/Import. A never-saved table routes through Save As and
## the pending action waits for the file pick (cancel drops it).
## Run [action] once [dlg] is actually hidden. Dialogs here
## fade out over 0.20s while still the parent window's
## exclusive child; popping the next exclusive dialog in
## that window is refused by Godot with an ERROR and the
## dialog never appears. Sequencing on the hide is the fix.
func _after_dialog_hidden(dlg: Window, action: Callable) -> void:
	# Deferred one frame even once hidden: visibility_changed
	# fires before Godot releases the parent window's
	# exclusive child (measured in the real editor — popping
	# the next dialog inside the signal still errored
	# "already has another exclusive child").
	if dlg == null or not is_instance_valid(dlg) or not dlg.visible:
		action.call_deferred()
		return
	var run := func():
		if not dlg.visible:
			action.call_deferred()
	dlg.visibility_changed.connect(run, CONNECT_ONE_SHOT)

func _on_confirm_save(action_name: StringName) -> void:
	if action_name != &"save":
		return
	_animate_dialog_out(confirm_dialog)
	# Same exclusive sequencing as Discard: Save As is the next exclusive
	# window, so it waits for this confirm to finish hiding instead of
	# erroring against it. Bound to this table/path/action: a swap inside
	# the fade would otherwise save the NEXT table (or pop Save As over it
	# and arm its pending action) unasked.
	var save_gen := _table_gen
	var save_ref := table
	var save_path := path
	var save_action := _pending_action
	_after_dialog_hidden(confirm_dialog, func():
		if save_gen != _table_gen or table != save_ref \
				or path != save_path:
			return
		if path.is_empty():
			_pending_after_save = true
			_popup_save_dialog()
			return
		if save_table() and save_action.is_valid():
			if _pending_action == save_action:
				_pending_action = Callable()
			save_action.call()
		elif _pending_action == save_action:
			_pending_action = Callable())  # save failed; nothing to resume

func _on_save_dialog_picked(p: String) -> void:
	# A pick armed for the outgoing table must not write
	# the table that replaced it (the dialog hides on
	# swap, but a queued/native pick can still land).
	if _save_pick_ref != null and _save_pick_ref != table:
		_save_pick_ref = null
		_pending_after_save = false
		_say("⚠ Save As was for the previous table — nothing was written.")
		return
	_save_pick_ref = null
	# .res is a valid resource extension too; appending .tres to it
	# ("weapons.res.tres") surprised anyone who typed it on purpose.
	var lower := p.strip_edges().to_lower()
	var old_path := path
	# The merge source describes THIS table, like the
	# widths/lock/rules save_table adopts onto the new
	# path — but it was keyed by the old path alone, so
	# Save As to a fresh name lost Re-merge, Save As over
	# another table inherited THAT table's source (one
	# click merged its file into this one), and an unsaved
	# table's merge was recorded nowhere at all. Carry
	# this table's source onto the landing path below;
	# no source erases the destination's stale record.
	var carried_source := _merge_source().duplicate()
	# Canonical identity like open_table: Save As through a
	# linked folder / "//" spelling forked the per-path
	# prefs and recents from the file's own spelling.
	path = EditorText._canonical_table_path(
		p if lower.ends_with(".tres") or lower.ends_with(".res") or lower.ends_with(".datum") else p.strip_edges() + ".tres")
	var saved := save_table()
	if not saved:
		# A failed Save As (unwritable folder) would otherwise clobber the
		# good path with the unwritten one: the title would read as saved
		# there, Ctrl+S would retry the bad path, and the pending New/Open
		# could run over a table whose save never landed. Stay on the
		# previous file (or unsaved).
		path = old_path
		_update_title()
		_say(status.text + " Still on %s — Save As… picks another file." % (
			old_path if old_path != "" else "the unsaved table"))
	else:
		_merge_source_session = carried_source
		if carried_source.is_empty():
			_merge_source_by_path.erase(path)
		else:
			_merge_source_by_path[path] = carried_source.duplicate()
		_save_editor_prefs()
		_sync_menus()
	if not _pending_after_save:
		return
	_pending_after_save = false
	if saved and _pending_action.is_valid():
		var action := _pending_action
		_pending_action = Callable()
		action.call()
	else:
		_pending_action = Callable()

func _on_save_dialog_canceled() -> void:
	_save_pick_ref = null
	if _pending_after_save:
		_pending_after_save = false
		_pending_action = Callable()
		_say("Save cancelled — still editing the unsaved table.")

## Per-table state must not leak into the next table: a stale undo
## snapshot would overwrite the newly opened table, a stale search
## would hide its rows.
func _sync_dirty() -> void:
	# editor_meta (lock/rules) edits are not undo snapshots, so
	# they carry their own flag: undoing data back to the saved
	# state must not clear an unsaved lock/rule change.
	dirty = _state_id != _saved_state_id or _meta_dirty

func _mark_saved() -> void:
	_saved_state_id = _state_id
	_meta_dirty = false
	_capture_saved_meta()
	dirty = false
	_saved_rows = DatumTable._deep_copy_exact(table.rows) if table else []
	_unsaved_cache_key = ""
	_sync_unsaved_markers()

## Row ids whose stored row differs from the last save/open
## (new or changed). Cached on state/data version; the diff is
## the same bounded deep-copy comparison undo no-op checks use,
## so corrupt/cyclic values cannot error-spam it.
func _unsaved_row_ids() -> Dictionary:
	if path.is_empty() or not table:
		return {}
	var key := "%d|%d|%d" % [_state_id, _data_version,
		table.rows.size()]
	if key == _unsaved_cache_key:
		return _unsaved_cache
	var baseline: Dictionary = {}
	for r in _saved_rows:
		if r is Dictionary:
			baseline[str(r.get("id", ""))] = r
	var out: Dictionary = {}
	for r in table.rows:
		if not (r is Dictionary): continue
		var rid := str(r.get("id", ""))
		if not baseline.has(rid) \
				or DatumTable._deep_copy_exact(r) != baseline[rid]:
			out[rid] = true
	_unsaved_cache_key = key
	_unsaved_cache = out
	return out

## Save (Ctrl+S) deliberately does not rebuild the grid, so the
## dots clear in place instead of waiting for the next refresh.
## The Page-header dot: lit while any row is unsaved,
## with the count and the save/revert doors in its
## tooltip. Alpha, not visible, so Page never shifts.
func _sync_page_dot(unsaved: Dictionary) -> void:
	if not _page_dot or not is_instance_valid(_page_dot):
		return
	var n := unsaved.size()
	_page_dot.self_modulate.a = 1.0 if n > 0 else 0.0
	_page_dot.tooltip_text = \
		"%d %s unsaved changes (the accent dot marks each changed/new row; Ctrl+S saves, File → Revert unsaved changes discards)" % [n, _plural(n, "row has", "rows have")] \
		if n > 0 else ""

func _sync_unsaved_markers() -> void:
	if not grid:
		return
	var unsaved := _unsaved_row_ids()
	_sync_page_dot(unsaved)
	for rid in _row_panels:
		var panels: Array = _row_panels[rid]
		if panels.is_empty(): continue
		var ops_panel: Control = panels[panels.size() - 1]
		if not is_instance_valid(ops_panel) \
				or ops_panel.get_child_count() == 0:
			continue
		for child in ops_panel.get_child(0).get_children():
			if child.name == "UnsavedDot":
				var is_unsaved := unsaved.has(str(rid))
				(child as Control).self_modulate.a = \
					1.0 if is_unsaved else 0.0
				(child as Control).tooltip_text = \
					"Unsaved changes in row '%s' (Ctrl+S saves; File → Revert unsaved changes discards)" % _display_id(str(rid)) \
					if is_unsaved else ""
	if _row_editor_has and row_editor_title:
		_sync_row_editor_title()

func _sync_row_editor_title() -> void:
	if not _row_editor_has:
		return
	var unsaved := _unsaved_row_ids().has(_row_editor_rid)
	# The panel keeps the focused row while search/filter
	# hides it in the grid (jumping rows per keystroke would
	# be worse) — but say so, or an empty grid over a full
	# property sheet reads as a stale panel editing a ghost.
	var view_narrowed := (search and search.text != "") \
		or not filter_conditions.is_empty() or invalid_only
	var hidden := view_narrowed and table != null \
		and table.has_row(_row_editor_rid) \
		and not _shown_filtered_ids.has(_row_editor_rid)
	row_editor_title.text = "Row Editor" \
		+ (" · hidden" if hidden else "") \
		+ (" ●" if unsaved else "")
	# The fixed 104px reserve fits "Row Editor" only: the
	# hidden/unsaved suffix ellipsized to "Row Editor · …",
	# hiding the very warning it exists to show. Grow the
	# reserve to the measured text while a suffix is on
	# (the filter-centering spacers re-balance on resize);
	# plain state keeps the old reserve exactly.
	var title_font := row_editor_title.get_theme_font(
		"font", "Label")
	var title_px := row_editor_title.get_theme_font_size(
		"font_size", "Label")
	row_editor_title.custom_minimum_size.x = maxf(
		_scaled(104.0),
		ceilf(title_font.get_string_size(
			row_editor_title.text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, title_px).x)
			# Slack: the measured 119px still ellipsized
			# at a 121px reserve in the real editor (the
			# drawn font runs wider than the measure).
			+ _scaled(18.0))
	row_editor_title.tooltip_text = "Row Editor — " + _row_editor_rid \
		+ ("\nThis row is hidden by the current search/filter — edits here still apply; clear the view (Esc) to see it in the grid." if hidden else "") \
		+ ("\nUnsaved changes in this row (Ctrl+S saves; File → Revert unsaved changes discards)" if unsaved else "")

func _reset_state() -> void:
	_table_gen += 1
	# A Sheets fetch / merge preview armed for the outgoing
	# table must not land on the next one: cancel the
	# request and drop the pending merge outright.
	_cancel_sheets_fetch()
	_pending_merge = {}
	_merge_source_session = {}
	_import_note = ""
	_browser_delete_path = ""
	if search_timer: search_timer.stop()
	_stash_widths()  # outgoing table keeps its column widths
	_select_anchor = ""
	_has_select_anchor = false
	# A pending rename-references plan names the outgoing
	# table's row/files; it must never apply to the next table.
	_rename_refs_pending = {}
	rename_row_target = ""
	# Every table-bound dialog names the outgoing table's
	# columns/rows/files in its target fields; left open across a
	# swap (plugin hand-over while a dialog is up), its Apply /
	# file pick would edit, export or save the NEW table under
	# the old table's name. That includes the file dialogs and
	# the discard confirmation, not just the AcceptDialogs.
	# Help is the one exception: it names no table, so a swap
	# must not yank it away mid-read.
	for d in _all_dialogs():
		if d and d != help_dialog and (d as Window).visible:
			(d as Window).hide()
	if replace_timer: replace_timer.stop()
	if _retype_preview_timer: _retype_preview_timer.stop()
	# Stale targets/scopes for the outgoing table must not act
	# on the next one (a pending discard action, a csv export
	# mode, an edit-column target, a captured bulk/export scope).
	_pending_action = Callable()
	_pending_after_save = false
	# The inline title rename is not a dialog, so the hide
	# loop above missed it: it stayed open over the new
	# table with the old typed name, and Enter renamed
	# the new table to it. Cancel it like a dialog.
	if title_edit and title_edit.visible:
		_cancel_title_rename()
	# Same class, the rest of the armed state: an armed
	# New Table schema, a migration target/plan, the
	# browser context menu/path, top-menu popups, hover,
	# and dialog working data all named the outgoing
	# table and survived into the next one.
	if new_table_dialog:
		_clear_new_table_schema()
	_migration_target = null
	_migration_target_label = ""
	_migration_plan = {}
	_browser_context_path = ""
	if _browser_menu and _browser_menu.visible:
		_browser_menu.hide()
	for mb in [file_menu, edit_menu, import_menu,
			export_menu, analyze_menu]:
		if mb is MenuButton and mb.get_popup() \
				and mb.get_popup().visible:
			mb.get_popup().hide()
	_menu_open_btn = null
	_menu_switching = false
	_menu_switched_to = null
	_hover_rid = ""
	_has_hover_row = false
	_pending_struct_fields = []
	_col_edit_options_text = ""
	_col_edit_options_orig = []
	_col_edit_pattern_text = ""
	_col_edit_pattern_orig = ""
	_col_edit_ref_text = ""
	_col_edit_ref_orig = ""
	_col_edit_default_text = ""
	_col_edit_default_orig = null
	_retype_options_text = ""
	_retype_options_orig = []
	_retype_ref_text = ""
	_retype_ref_orig = ""
	_gradient_cell_stops = []
	_tex_grid_current = ""
	_tex_grid_selected = ""
	_tex_grid_scan_note = ""
	_rel_shown_text = ""
	_rel_shown_mermaid = ""
	_dialog_drag = {}
	_export_cols_json = false
	csv_mode = ""
	col_edit_target = ""
	_bulk_ids = []
	_bulk_scope = ""
	_ref_pick_target = null
	_clear_export_capture()
	_report_text = ""
	_compare_text = ""
	_curve_text = ""
	_pivot_text = ""
	fill_target = ""
	retype_target = ""
	stats_col = ""
	# A peek at the previous table's empty sheet must not keep
	# the next empty table expanded. Manual collapse + split
	# are workspace preferences and carry over.
	_row_editor_auto_override = false
	_has_focused_row = false
	_pending_focus_set = false
	_col_editing = false
	_filtered_key = ""
	_curve_cache_table = null
	_curve_cache_key = ""
	_curve_cache_res = {}
	_dup_cache_table = null
	_dup_cache_version = -1
	_dup_cache_key = ""
	_dup_cache = {}
	undo_stack.clear()
	redo_stack.clear()
	_sync_undo_btns()
	# Fresh table identity, unsaved until new/open/save says otherwise
	# (import, duplicate and plugin hand-over rely on this).
	_next_state_id += 1
	_state_id = _next_state_id
	_saved_state_id = -1
	dirty = true
	sort_col = ""
	_has_sort = false
	_sort_by_row_id = false
	sort_asc = true
	filter_conditions.clear()
	invalid_only = false
	_saved_rows = []
	_unsaved_cache_key = ""
	_unsaved_cache = {}
	highlight_outliers = false
	 # per-table workspace state resets with the table;
	# open_table/save restore/adopt lock + rules for the path.
	# History is the session log and survives table swaps.
	locked = false
	cond_rules = []
	_cond_rules_deleted = []
	_meta_dirty = false
	_saved_editor_meta = {"locked": false, "cond_rules": []}
	_meta_dirty_forced = false
	_curve_cell_target = []
	_gradient_cell_target = []
	_curve_cell_apply = Callable()
	_gradient_cell_apply = Callable()
	category_filter = ""
	_category_filter_set = false
	_sort_view_only = false
	_export_columns = []
	_stop_csv_watch()
	_sync_lock_ui()
	_outlier_cache_table = null
	_outlier_cache_version = -1
	_outlier_cache_key = ""
	_outlier_cache = {}
	_data_version += 1
	_sync_filter_btn()
	res_target = []
	# A texture-grid / file pick armed for the outgoing table
	# must never write into the next one.
	_tex_grid_target = []
	_tex_grid_on_set = Callable()
	_tex_grid_paths = []
	_tex_grid_shown = []
	_tex_grid_tiles = []
	_tex_grid_has_selection = false
	_res_on_set = Callable()
	_res_focus = []
	_snap_key = ""
	page = 0
	selected.clear()
	_col_widths.clear()
	_focused_rid = ""
	_focused_col_name = ""
	_focused_line = null
	_focused_custom = null
	_custom_candidate_cache.clear()
	_focus_in_panel = false
	_pending_focus_panel = false
	_row_editor_has = false
	_row_editor_rid = ""
	# The property filter names the outgoing schema; a new
	# table must not open with half its sheet hidden. The
	# modified-only half of that filter, a refusal flag
	# armed on the outgoing table and its duplicate-rule
	# count are the same stale state: left behind, the new
	# sheet opened narrowed, its first Enter was eaten,
	# and its cond dialog claimed the old table's cleanup.
	if row_editor_filter:
		row_editor_filter.text = ""
	_row_editor_modified_only = false
	if row_editor_modified_btn:
		row_editor_modified_btn.set_pressed_no_signal(false)
	_nav_suppressed = false
	_cond_dupes_removed = 0
	_prop_filter_keep = []
	_col_drag = {}
	_row_editor_cells = {}
	_row_editor_panels = {}
	_row_editor_editors = []
	_pending_focus_rid = ""
	_pending_focus_pos = []
	_pending_focus_element = -1
	_pending_focus_preserve = false
	_col_insert_at = -1
	if search: search.text = ""

func _new_grid() -> GridContainer:
	var g := GridContainer.new(); g.size_flags_horizontal = SIZE_EXPAND_FILL
	# No separation gaps: each cell panel draws its own 1px right/bottom
	# hairline (see _stylebox_for), so no dark backdrop shows through
	# anywhere — gaps would otherwise expose the hairline-colored scroll
	# surface, and the empty area beyond the columns would read as a black
	# screen.
	g.add_theme_constant_override("h_separation", 0)
	g.add_theme_constant_override("v_separation", 0)
	return g

## Point the empty-row filler at the current palette and zebra
## parity (next row index after the shown rows), then repaint.
## Blank-table overlay: visible exactly when there is no
## schema and no data (id-only rows are data — the grid
## shows them, with its own short guidance row).
func _sync_empty_overlay() -> void:
	if not _empty_overlay:
		return
	var blank := table != null and table.columns.is_empty() \
		and table.rows.is_empty()
	# Empty-rows / no-match / category-hidden share the
	# blank table's centered treatment (the action where
	# the eye lands, under headers that stay visible for
	# resizing) instead of a small note pinned top-left
	# over ghost rows.
	var state: Dictionary = {"kind": "blank"} if blank \
		else _empty_state
	var show := not state.is_empty()
	_empty_overlay.visible = show
	if _empty_overlay_bg:
		_empty_overlay_bg.visible = blank
	if grid_box:
		grid_box.visible = not blank
	# Center below the header band when columns exist.
	var header_h := 0.0
	if not blank and show:
		for cn in _col_header_panels:
			var hp: Control = _col_header_panels[cn]
			if hp and is_instance_valid(hp) and hp.size.y > 0.0:
				header_h = hp.size.y
				break
		if header_h <= 0.0:
			header_h = _scaled(52.0)
	_empty_overlay.offset_top = header_h
	var key := "%s|%s|%s" % [str(state.get("kind", "")),
		str(state.get("label", "")), str(locked)]
	if key == _empty_state_key:
		return
	_empty_state_key = key
	if not _empty_overlay_box:
		return
	for child in _empty_overlay_box.get_children():
		_empty_overlay_box.remove_child(child)
		child.queue_free()
	_empty_add_btn = null
	if blank:
		# Two buttons floating in a void told a first-time
		# user nothing about what a table needs first, or
		# that the id key already exists. One short heading
		# and hint above the same action.
		var head := _muted_label("No columns yet", 16)
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		head.add_theme_color_override("font_color", _pal().text)
		_watch_themed(head, "colors", {"font_color": "text"})
		_empty_overlay_box.add_child(head)
		var hint := _muted_label(
			"Add a column to define the schema. "
			+ "Every table already has an id (Row Name) "
			+ "column.", 12)
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.custom_minimum_size.x = _scaled(340.0)
		hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_watch_themed(hint, "colors", {"font_color": "muted"})
		_empty_overlay_box.add_child(hint)
		_empty_add_btn = _cta_btn("+ Add Column",
			func(): _open_col_dialog(),
			"Workspace is locked — unlock to add columns" if locked else \
			"Define the first column (name, type, required, rules) (Ctrl+Alt+Enter)")
		_empty_add_btn.custom_minimum_size = Vector2(
			_scaled(240.0), _scaled(
				40.0 * float(_style_metrics().pad_factor)))
		_watch_geometry(_empty_add_btn, "min_h", 40.0)
		_empty_add_btn.disabled = locked
		_watch_themed(_empty_add_btn, "cta")
		_empty_overlay_box.add_child(_empty_add_btn)
	elif show:
		# The reason the sheet is empty is the heading of
		# this state, not a footnote: title size and text
		# colour over the CTA, same hierarchy as the blank
		# table's "No columns yet".
		var note := _muted_label(str(state.get("label", "")), 15)
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.custom_minimum_size.x = _scaled(340.0)
		note.mouse_filter = Control.MOUSE_FILTER_IGNORE
		note.add_theme_color_override("font_color", _pal().text)
		_watch_themed(note, "colors", {"font_color": "text"})
		_empty_overlay_box.add_child(note)
		var cta := _cta_btn(str(state.get("cta", "")),
			state.get("action", func(): pass),
			str(state.get("tip", "")))
		cta.custom_minimum_size = Vector2(
			_scaled(240.0), _scaled(40.0))
		cta.disabled = bool(state.get("disabled", false))
		_watch_themed(cta, "cta")
		_empty_add_btn = cta
		_empty_overlay_box.add_child(cta)

## The filler draws its column rules from header geometry,
## but a column drag lays panels out by hand and the
## GridContainer's deferred sort then redistributes the
## leftover among the expanding columns — left neighbours
## grew/shrank after the filler had drawn, so its rules
## stepped sideways at the last-row boundary while the
## data separators above had moved. Any header resize
## (sort settling, drag, window resize) redraws the filler
## from the settled geometry.
var _filler_redraw_queued := false

func _wire_filler_redraw() -> void:
	if not grid or not is_instance_valid(grid):
		return
	for k in mini(grid.columns, grid.get_child_count()):
		var panel := grid.get_child(k) as Control
		if panel and not panel.has_meta("datum_filler_wired"):
			panel.set_meta("datum_filler_wired", true)
			panel.resized.connect(_queue_filler_redraw)

func _queue_filler_redraw() -> void:
	if _filler_redraw_queued:
		return
	_filler_redraw_queued = true
	(func():
		_filler_redraw_queued = false
		if grid_filler and is_instance_valid(grid_filler):
			grid_filler.queue_redraw()).call_deferred()

func _sync_grid_filler(shown_rows: int = -1) -> void:
	if not grid_filler:
		return
	var pal := _pal()
	grid_filler.band_a = pal.cell
	grid_filler.band_b = pal.cell_even
	grid_filler.rule = pal.hairline
	grid_filler.drag_color = (pal.border as Color).lerp(
		Color(pal.text, 1.0), 0.45)
	grid_filler.hint_color = pal.muted
	# No ghost-row promise while locked: add_row would refuse.
	# Band height = the data rows' own height, so the empty
	# bands continue the sheet's rhythm from the last row
	# instead of drifting a pixel per band.
	grid_filler.row_h = _scaled(minf(float(_style_metrics().row_h), 25.0) if compact_rows else float(_style_metrics().row_h))
	if grid and is_instance_valid(grid) and grid.columns > 0 and grid.get_child_count() > grid.columns:
		var first_row := grid.get_child(grid.columns) as Control
		if first_row and first_row.size.y > 0.0:
			grid_filler.row_h = first_row.size.y
	# No ghost-row text on the sheet (it read as a stray
	# instruction floating in the data); the double-click
	# gesture itself stays, documented in Help.
	grid_filler.hint_text = ""
	grid_filler.tooltip_text = ""
	if shown_rows >= 0:
		# Header is row 0, data rows 1..N (odd = cell): the first
		# empty band continues the zebra instead of restarting it.
		grid_filler.first_band = 0 if (shown_rows + 1) % 2 == 1 else 1
	grid_filler.queue_redraw()

## Ghost row: double-click on the empty bands under the data
## adds a row (focus lands on its id, one Undo, search/filter
## cleared so it is visible — all add_row's own contract,
## locked refusal included). A single click there clears the
## focused cell (click-away deselect, like Unreal/Excel):
## the field outline and row tint go away instead of the
## last-edited cell staying lit over empty sheet. Wheel is
## not accepted, so scrolling behaves as before.
func _on_grid_filler_input(event: InputEvent) -> void:
	_on_empty_sheet_input(event, grid_filler, true)

func _on_empty_sheet_input(event: InputEvent,
		source: Control, can_add: bool) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		source.accept_event()
		if event.double_click and can_add:
			add_row()
		else:
			_clear_grid_focus()

func _clear_grid_focus() -> bool:
	return EditorFocus._clear_grid_focus(self)

func _clear_panel_focus() -> bool:
	return EditorFocus._clear_panel_focus(self)

## Small op button. Glyph text (arrows/pencil) forces a font-fallback
## shaping pass per control on systems whose font lacks the glyph —
## measured ~14 ms per button headless, which dominated grid layout
## when every row carried several. Editor theme icons avoid text
## shaping entirely; ASCII text is the fallback outside the editor.
func _icon_btn(icons: Array, fallback: String, tooltip: String) -> Button:
	var b := Button.new(); b.flat = false; b.tooltip_text = tooltip  # flat paints no hover box
	b.add_theme_color_override("font_color", _pal().muted)
	b.add_theme_color_override("font_hover_color", _pal().text)
	b.add_theme_color_override("font_disabled_color", _pal().faint)
	for icon_name in icons:
		if has_theme_icon(icon_name, "EditorIcons"):
			b.icon = get_theme_icon(icon_name, "EditorIcons")
			return b
	b.text = fallback
	return b

## Unreal's Index[0] member label for array/struct elements:
## which element am I editing, without counting rows.
func _index_label(i: int, what: String) -> Label:
	var l := _muted_label("Index[%d]" % i, 11)
	# Measured in its own font: a fixed 52 clipped
	# Index[12345] and shrank at larger editor scales.
	var idx_font := l.get_theme_font("font", "Label")
	l.custom_minimum_size.x = maxf(_scaled(52.0),
		idx_font.get_string_size(l.text,
			HORIZONTAL_ALIGNMENT_LEFT, -1,
			l.get_theme_font_size(
				"font_size", "Label")).x)
	l.size_flags_vertical = SIZE_SHRINK_CENTER
	l.tooltip_text = "%s element %d (Index[%d] in code)" % [what, i + 1, i]
	l.set_meta("datum_index_label", i)
	return l

## Duplicate-element action (Unreal's + beside trash): copy this
## element below itself instead of re-typing a near-twin.
func _dup_element_btn(tooltip: String, fn: Callable) -> Button:
	var b := _icon_btn(["Duplicate"], "Copy", tooltip)
	b.custom_minimum_size = Vector2(_scaled(26.0), _scaled(26.0))
	b.focus_mode = Control.FOCUS_NONE
	b.set_meta("datum_dup_element", true)
	b.pressed.connect(fn)
	return b

## Add-element button with the editor's own Add icon when present.
func _add_element_btn(text: String, tooltip: String) -> Button:
	var b := Button.new(); b.text = text
	b.size_flags_horizontal = SIZE_SHRINK_BEGIN
	b.custom_minimum_size.y = _scaled(26.0)
	b.tooltip_text = tooltip
	if has_theme_icon("Add", "EditorIcons"):
		b.icon = get_theme_icon("Add", "EditorIcons")
	return b

## A cell LineEdit commits on Enter / focus-exit. Actions that save, export,
## or rebuild the grid (Ctrl+S while still typing, + Row, sort…) would
## otherwise run against the OLD value: Ctrl+S would write the file without
## the typed edit and clear the dirty flag over it, and a refresh would free
## the editor with _refreshing guarding its commit, so the edit would
## vanish. Commit the focused cell first, everywhere — refresh() itself does
## it, since enumerating its callers would miss PageUp/PageDown in a cell,
## the column-width cycle and the select-page checkbox (all FOCUS_NONE /
## keyboard paths where no focus-exit commit ever fired). True when the
## typed cell landed (or nothing was pending), false when it was refused.
## The flag stays set for the ed-based doors that consume it themselves;
## _commit_focused_door is the consuming form handed to the Callable doors.
func _commit_focused() -> bool:
	if _committing_focused:
		return not _nav_suppressed
	_committing_focused = true
	var landed := _commit_focused_inner()
	_committing_focused = false
	return landed

func _commit_focused_inner() -> bool:
	# A focused custom cell editor with a pull protocol
	# (get_cell_value) commits like a typed LineEdit; a LineEdit
	# inside it is the custom editor's own widget, not a second
	# commit action.
	if _focused_custom and is_instance_valid(_focused_custom):
		if not _commit_custom_pull(_focused_custom):
			# A pull refusal outside Enter never set the
			# flag, so every action door walked past it
			# onto the old value (Save said "Saved").
			_nav_suppressed = true
			return false
		if _focused_line and is_instance_valid(_focused_line) \
				and _focused_custom.is_ancestor_of(_focused_line):
			return not _nav_suppressed
	if _focused_line and is_instance_valid(_focused_line) \
			and _focused_line.has_meta("datum_commit"):
		(_focused_line.get_meta("datum_commit") as Callable).call()
	return not _nav_suppressed

## Door form of _commit_focused for the module helpers
## that receive the commit as a Callable: same landed/
## refused answer, and the refusal flag is consumed so
## it cannot eat the next Enter, on the Callable doors too.
func _commit_focused_door() -> bool:
	var landed := _commit_focused()
	if not landed:
		_nav_suppressed = false
	return landed

## Commit the focused cell; true when it was refused.
## The refusal already named the reason and queued focus
## back on the bad cell, so the action must stop instead
## of running on the old value and overwriting the
## refusal with its own success (Save even cleared the
## dirty flag over the refused edit). The flag is
## consumed here so it cannot eat the next Enter.
func _commit_refused() -> bool:
	_commit_focused()
	if _nav_suppressed:
		_nav_suppressed = false
		return true
	return false

## Menu-door shape of the same rule: run [action] only
## when the typed cell actually landed.
func _commit_then(action: Callable) -> void:
	if not _commit_refused():
		action.call()

## Field affordance: a cell/property field is plain text
## at rest and on hover (a quiet tint only — an input box
## popping up under the pointer on every row read as
## noise), and the dark inset box appears only once the
## field is clicked into (focus), so it is obvious where
## typing lands. Never the native blue accent outline.
## Restoring removes the override, back to the
## transparent theme box.
func _wire_field_inset(ctrl: Control) -> void:
	# Grid and Row Editor alike: plain text at rest, light
	# tint on hover, inset only while editing. A permanent
	# inset on every property field made the sheet read as
	# a wall of boxes; an inset on hover was barely better.
	if not (ctrl is LineEdit or ctrl is TextEdit \
			or ctrl is SpinBox or ctrl is OptionButton):
		return
	if ctrl.has_meta("datum_field_inset"):
		return
	ctrl.set_meta("datum_field_inset", true)
	var margins := Vector4(_scaled(6.0), _scaled(3.0),
		_scaled(6.0), _scaled(3.0))
	var show := func(focused: bool) -> void:
		var sb := EditorTheme._inset_field(_pal(), focused,
			_button_radius(), margins)
		ctrl.add_theme_stylebox_override("normal", sb)
		if ctrl is TextEdit or ctrl is SpinBox \
				or ctrl is OptionButton:
			ctrl.add_theme_stylebox_override("focus", sb)
		if ctrl is OptionButton:
			ctrl.add_theme_stylebox_override("hover",
				EditorTheme._inset_field(_pal(), true,
					_button_radius(), margins))
			ctrl.add_theme_stylebox_override("pressed",
				EditorTheme._inset_field(_pal(), true,
					_button_radius(), margins))
	var hide := func() -> void:
		if not ctrl.has_focus() \
				and not ctrl.has_meta("datum_boxed_at_rest"):
			ctrl.remove_theme_stylebox_override("normal")
			# The focus-time OptionButton hover/pressed
			# insets must leave too, or the next hover
			# after editing shows the input box again.
			ctrl.remove_theme_stylebox_override("hover")
			ctrl.remove_theme_stylebox_override("pressed")
	ctrl.mouse_entered.connect(func():
		if not ctrl.has_focus() \
				and not ctrl.has_meta("datum_boxed_at_rest"):
			# Hover: borderless palette tint, same light
			# answer as the toolbar — no input box until
			# the click that starts editing.
			ctrl.add_theme_stylebox_override("normal",
				EditorTheme._flat(_pal().hover,
					Color(0, 0, 0, 0), 0,
					_button_radius(), margins)))
	ctrl.mouse_exited.connect(hide)
	ctrl.focus_entered.connect(func(): show.call(true))
	ctrl.focus_exited.connect(func():
		if ctrl.has_meta("datum_boxed_at_rest"):
			show.call(false)
		else:
			ctrl.remove_theme_stylebox_override("normal")
			ctrl.remove_theme_stylebox_override("hover")
			ctrl.remove_theme_stylebox_override("pressed"))

func _track_focus(ctrl: Control, rid: String, col: int, col_name: String,
		in_panel: bool = false) -> void:
	EditorFocus._track_focus(self, ctrl, rid, col, col_name, in_panel)

func _focused_row_known() -> bool:
	return EditorFocus._focused_row_known(self)

func _is_editing_column() -> bool:
	return EditorFocus._is_editing_column(self)

func _ensure_focus_visible(sc: ScrollContainer,
		ctrl_ref: WeakRef) -> void:
	EditorFocus._ensure_focus_visible(self, sc, ctrl_ref)

func _focus_cell_preserving_scroll(row: int, col: int) -> void:
	EditorFocus._focus_cell_preserving_scroll(self, row, col)

func _focus_panel_cell_preserving_scroll(col: int) -> void:
	EditorFocus._focus_panel_cell_preserving_scroll(self, col)

func _focus_array_element_preserving_scroll(rid: String,
		col: int, element: int, in_panel: bool = false) -> void:
	EditorFocus._focus_array_element_preserving_scroll(self, rid, col, element, in_panel)

func _queue_focus(rid: String, col: int, in_panel: bool = false) -> void:
	EditorFocus._queue_focus(self, rid, col, in_panel)

func _preserve_focus() -> void:
	EditorFocus._preserve_focus(self)

func _restore_focus_after_dialog() -> void:
	EditorFocus._restore_focus_after_dialog(self)

func _land_first_cell() -> void:
	EditorFocus._land_first_cell(self)

func _focus_first_shown(col: int) -> void:
	EditorFocus._focus_first_shown(self, col)

func _land_next_step() -> void:
	EditorFocus._land_next_step(self)

func _suggested_filename(ext: String, suffix: String = "") -> String:
	return EditorText._suggested_filename(table, ext, suffix)

func _popup_save_dialog(gen: int = -1,
		ref: DatumTable = null, for_path: String = "") -> void:
	# Bound to the table it was asked for, like the deferred save chord: the
	# retry would otherwise re-read the current table, so Save As asked over
	# a dialog that outlives a swap (Help) would pop over the NEXT table
	# whenever that dialog finally closed.
	if gen < 0:
		gen = _table_gen
		ref = table
		for_path = path
	elif gen != _table_gen or table != ref \
			or path != for_path:
		return
	# A dialog still fading out is still an exclusive
	# child: popping Save As into it fails silently
	# ("already has another exclusive child") and Ctrl+S
	# looks broken. Wait for the close to finish, then pop.
	for d in _all_dialogs():
		if d and d != save_dialog and (d as Window).visible:
			get_tree().create_timer(0.05).timeout.connect(
				func(): _popup_save_dialog(gen, ref, for_path),
				CONNECT_ONE_SHOT)
			return
	if save_dialog.visible:
		return
	_save_pick_ref = table
	if path != "":
		save_dialog.current_path = path
	else:
		save_dialog.current_file = _suggested_filename(".tres")
	save_dialog.popup_centered_ratio(0.6)

## Re-read the table's file: edits made outside this screen (git
## pull, another tool, the Inspector on a second instance) were
## invisible here, and the next Save silently overwrote them.
func reload_table() -> void:
	if _locked_refuse("reloading (it would replace the locked table)"): return
	if _commit_refused(): return
	if path.is_empty():
		_say("⚠ Nothing to reload — this table has not been saved yet.")
		return
	var p := path
	_confirm_discard(func(): open_table(p))

func _search_focused() -> bool:
	return EditorFocus._search_focused(self)

func _grid_focused() -> bool:
	return EditorFocus._grid_focused(self)

func _panel_focused() -> bool:
	return EditorFocus._panel_focused(self)

func _cell_focused() -> bool:
	return EditorFocus._cell_focused(self)

func _restore_lost_focus() -> void:
	EditorFocus._restore_lost_focus(self)

func _jump_from_search() -> void:
	EditorFocus._jump_from_search(self)

func _leave_search() -> void:
	EditorFocus._leave_search(self)

## Debounced search applying: a plain page=0 + refresh dropped
## keyboard focus to nothing when the user had already clicked a
## cell inside the debounce window (and committed half-typed text
## via refresh). Wait while a cell edit is uncommitted, then keep
## the edited row focused on whichever page the search puts it.
## Ids of a filtered row list, in order (non-object rows
## carry no id and are skipped, as everywhere else).
func _filtered_ids(rows: Array) -> Array:
	var ids: Array = []
	for r in rows:
		if r is Dictionary: ids.append(str(r.get("id", "")))
	return ids

func _on_search_timeout() -> void:
	if _cell_focused() and _focused_line and is_instance_valid(_focused_line) \
			and get_viewport().gui_get_focus_owner() == _focused_line \
			and _focused_line.has_meta("datum_original") \
			and _focused_line.text != str((_focused_line.get_meta("datum_original") as Array)[0]):
		search_timer.start()  # still typing in a cell; apply after commit
		return
	var rows := _filtered_rows()
	var target_page := 0
	var focus_action := ""  # "", "keep", "search", "first"
	if _cell_focused() and _focused_row_known() and table.has_row(_focused_rid):
		var found := -1
		for i in rows.size():
			if rows[i] is Dictionary and str(rows[i].get("id", "")) == _focused_rid:
				found = i
				break
		if found >= 0:
			target_page = found / page_size
			focus_action = "keep"
		elif rows.is_empty():
			focus_action = "search"
		else:
			focus_action = "first"
	# Same result sequence on the same page: the grid already
	# shows exactly this — rebuilding it (the multi-second
	# page rebuild on a big table) only drops focus. Pager
	# text is the only thing that can differ.
	if target_page == page \
			and _filtered_ids(rows) == _shown_filtered_ids:
		_update_pager(rows.size())
		return
	page = target_page
	if focus_action == "keep":
		_queue_focus(_focused_rid, _focused_col, _focus_in_panel)
	elif focus_action == "search":
		search.grab_focus.call_deferred()
	elif focus_action == "first":
		_focus_first_shown(0)
	refresh()

## --- Selection and paging (datum_editor_selection.gd) ---
## The implementation lives in datum_editor_selection.gd
## (static); these same-name wrappers pass the editor
## host, so call sites are unchanged.
func _sync_selection_ui() -> void:
	EditorRowSelection._sync_selection_ui(self)

func _sync_page_checkbox() -> void:
	EditorRowSelection._sync_page_checkbox(self)

func _clear_selection() -> void:
	EditorRowSelection._clear_selection(self)

func set_page(p: int) -> void:
	EditorRowSelection.set_page(self, p)

func _set_page_size(n: int) -> void:
	EditorRowSelection._set_page_size(self, n)

func toggle_select(rid: String, on: bool) -> void:
	EditorRowSelection.toggle_select(self, rid, on)

func _selection_aggregate_text() -> String:
	return EditorRowSelection._selection_aggregate_text(self)

func _toggle_focused_selection() -> void:
	EditorRowSelection._toggle_focused_selection(self)

func _extend_selection(dir: int, col: int) -> void:
	EditorRowSelection._extend_selection(self, dir, col)

func select_range(rid: String, on: bool) -> void:
	EditorRowSelection.select_range(self, rid, on)

func delete_selected() -> void:
	EditorRowSelection.delete_selected(self)

func _open_clear_rows() -> void:
	EditorRowSelection._open_clear_rows(self)

func clear_all_rows() -> void:
	EditorRowSelection.clear_all_rows(self)


# --- Filter view, invalid-only view, bulk ops ---

func _sync_filter_btn() -> void:
	_sync_menus()

## Grid diagnostics and view state live in
## datum_editor_diagnostics.gd (static, host-passed); the
## wrappers below keep the editor's names.

func _prune_filter() -> void:
	EditorDiagnostics._prune_filter(self)

func _adopt_meta_cond_rules() -> void:
	EditorDiagnostics._adopt_meta_cond_rules(self)

func _prune_cond_rules() -> void:
	EditorDiagnostics._prune_cond_rules(self)

func _invalid_set() -> Dictionary:
	return EditorDiagnostics._invalid_set(self)

func _duplicate_cells() -> Dictionary:
	return EditorDiagnostics._duplicate_cells(self)

func _dup_tooltip(rid: String, ids: Array) -> String:
	return EditorText._dup_tooltip(rid, ids)

func _cell_tip(issue: String, dup_tip: String,
		outlier_tip: String = "", cond_tip: String = "",
		long_value: String = "") -> String:
	return EditorText._cell_tip(issue, dup_tip, outlier_tip,
		cond_tip, long_value)

func _long_value_tip(c: Dictionary, v: Variant) -> String:
	return EditorDiagnostics._long_value_tip(self, c, v)

func _outlier_cells() -> Dictionary:
	return EditorDiagnostics._outlier_cells(self)

func set_highlight_outliers(on: bool) -> void:
	EditorDiagnostics.set_highlight_outliers(self, on)

func set_invalid_only(on: bool) -> void:
	EditorDiagnostics.set_invalid_only(self, on)

func _view_desc() -> String:
	return EditorText._view_desc(search, filter_conditions, invalid_only, table)

func _clear_view_filters() -> bool:
	return EditorDiagnostics._clear_view_filters(self)

func _ensure_visible(rid: String) -> bool:
	return EditorDiagnostics._ensure_visible(self, rid)

func _filter_condition_text(c: Dictionary) -> String:
	return EditorText._filter_condition_text(c, table)

# --- Filter / Bulk Edit dialogs (datum_editor_filter_bulk.gd) ---
# Static module; these wrappers keep every call site on
# the same names and store the built
# controls / captured bulk scope.

func _build_filter_dialog() -> void:
	var built := EditorFilterBulk._build_filter_dialog(self,
		FILTER_OPS, func(): return filter_conditions,
		func(p: int): page = p,
		Callable(self, "_dialog_help"),
		Callable(self, "_btn"),
		Callable(self, "_sync_filter_buttons"),
		Callable(self, "_sync_filter_value_enabled"),
		Callable(self, "_add_filter_condition"),
		Callable(self, "_sync_filter_dialog"),
		Callable(self, "refresh"),
		Callable(self, "_restore_lost_focus"))
	filter_dialog = built[0] as AcceptDialog
	filter_list = built[1] as ItemList
	filter_col_pick = built[2] as OptionButton
	filter_op_pick = built[3] as OptionButton
	filter_value = built[4] as LineEdit
	filter_msg = built[5] as Label
	filter_remove_btn = built[6] as Button
	filter_add_btn = built[7] as Button
	filter_clear_all_btn = built[8] as Button

func _sync_filter_value_enabled() -> void:
	EditorDialogs._sync_filter_value_enabled(table, filter_col_pick, filter_op_pick,
		filter_value)

func _sync_filter_buttons() -> void:
	EditorDialogs._sync_filter_buttons(filter_conditions, filter_list,
		filter_col_pick, filter_op_pick, filter_remove_btn, filter_add_btn,
		filter_clear_all_btn)

func _sync_filter_dialog() -> void:
	EditorFilterBulk._sync_filter_dialog(table,
		filter_conditions, filter_list, filter_msg,
		Callable(self, "_scaled"),
		Callable(self, "_filter_condition_text"),
		Callable(self, "_sync_filter_btn"),
		Callable(self, "_sync_filter_buttons"),
		Callable(self, "_filtered_rows"),
		Callable(self, "_view_desc"))

func _open_filter_dialog() -> void:
	EditorFilterBulk._open_filter_dialog(table, filter_dialog,
		filter_col_pick, filter_op_pick, filter_value,
		filter_msg,
		func(): return [_focused_row_known(), _focused_col,
			_focused_col_name],
		Callable(self, "_commit_focused_door"),
		Callable(self, "_prune_filter"),
		Callable(self, "_sync_filter_dialog"),
		Callable(self, "_sync_filter_value_enabled"))

func _add_filter_condition() -> void:
	EditorFilterBulk._add_filter_condition(table,
		filter_conditions, filter_col_pick, filter_op_pick,
		filter_value, filter_msg, FILTER_OPS,
		func(p: int): page = p,
		Callable(self, "_sync_filter_dialog"),
		Callable(self, "refresh"))

func _build_bulk_dialog() -> void:
	var built := EditorFilterBulk._build_bulk_dialog(self,
		BULK_ACTIONS, Callable(self, "_btn"),
		Callable(self, "_dialog_help"),
		Callable(self, "_scaled"),
		Callable(self, "_scaled_int"),
		Callable(self, "_sync_bulk_hint"),
		Callable(self, "_sync_bulk_value_enabled"),
		Callable(self, "_apply_bulk_dialog"))
	bulk_dialog = built[0] as AcceptDialog
	bulk_scope_label = built[1] as Label
	bulk_col_pick = built[2] as OptionButton
	bulk_action_pick = built[3] as OptionButton
	bulk_value = built[4] as LineEdit
	bulk_msg = built[5] as Label
	bulk_hint = built[6] as Label

func _sync_bulk_hint() -> void:
	EditorDialogs._sync_bulk_hint(table, bulk_col_pick, bulk_action_pick, bulk_hint)

func _sync_bulk_value_enabled() -> void:
	EditorFilterBulk._sync_bulk_value_enabled(table,
		bulk_col_pick, bulk_action_pick, bulk_value)

func _open_bulk_dialog() -> void:
	EditorFilterBulk._open_bulk_dialog(table, selected,
		bulk_dialog, bulk_scope_label, bulk_col_pick,
		bulk_action_pick, bulk_value, bulk_msg,
		func(): return [_focused_row_known(), _focused_col,
			_focused_col_name],
		func(ids: Array, scope: String):
			_bulk_ids = ids
			_bulk_scope = scope,
		Callable(self, "_locked_refuse"),
		Callable(self, "_commit_focused_door"),
		Callable(self, "_say"),
		Callable(self, "_filtered_rows"),
		Callable(self, "_view_desc"),
		Callable(self, "_sync_bulk_value_enabled"),
		Callable(self, "_sync_bulk_hint"))

func _apply_bulk_dialog() -> void:
	EditorFilterBulk._apply_bulk_dialog(table, _bulk_ids,
		bulk_dialog, bulk_col_pick, bulk_action_pick,
		bulk_value, bulk_msg,
		func(): return [_focused_row_known(), _focused_rid],
		Callable(self, "bulk_apply"),
		Callable(self, "_say"),
		Callable(self, "_queue_focus"),
		Callable(self, "_focus_col_for"),
		Callable(self, "_focus_first_shown"),
		Callable(self, "refresh"))


## One bulk edit as a single undo step. action indexes BULK_ACTIONS.
## {ok, error, message}; a refusal changes nothing.
func bulk_apply(ids: Array, cn: String, action: int, raw_text: String) -> Dictionary:
	if _locked_refuse("bulk editing"):
		return {"ok": false, "error": "Workspace is locked — unlock to edit.", "message": ""}
	var col := table.get_column(cn)
	if col.is_empty(): return {"ok": false, "error": "No such column: " + cn, "message": ""}
	ids = DatumTable._unique_ids(ids)  # core dedups; the message must too
	var pushed := _snapshot()
	var err := ""
	var what := ""
	match action:
		0:
			err = table.set_cells(ids, cn, raw_text)
			what = "Set %s on %d %s" % [cn, ids.size(), _plural(ids.size(), "row", "rows")]
		1, 2:
			var text := raw_text.strip_edges()
			# An integer amount stays an int: parsing "9007199254740993"
			# as a float rounded it to ...992 before adjust_numeric
			# (which is int64-exact) ever saw it.
			var amount_value: Variant
			if text.is_valid_int():
				if not DatumTable._int_string_in_range(text):
					if pushed: _discard_snapshot()
					return {"ok": false, "error": "Amount is out of 64-bit range: " + raw_text, "message": ""}
				amount_value = int(text)
			else:
				var amount := DatumTable._parse_float_text(text)
				if not amount.ok:
					if pushed: _discard_snapshot()
					return {"ok": false, "error": "Not a finite number: " + raw_text, "message": ""}
				amount_value = amount.value
			err = table.adjust_numeric(ids, cn,
				"add" if action == 1 else "multiply_percent", amount_value)
			what = "%s %s by %s on %d %s" % [
				"Adjusted" if action == 1 else "Scaled", cn, text, ids.size(), _plural(ids.size(), "row", "rows")]
		3:
			# A hand-edited column may lack "default"; reset to the
			# type default instead of refusing "not an int: <null>".
			var d = col.get("default", DatumTable.default_for(str(col.get("type", "string")),
				col.get("options", []) if col.get("options", []) is Array else []))
			err = table.set_cells(ids, cn, DatumTable._deep_copy(d) if d is Array else d)
			what = "Reset %s to its default on %d %s" % [cn, ids.size(), _plural(ids.size(), "row", "rows")]
		4:
			err = table.apply_formula(ids, cn, raw_text)
			what = "Set %s from formula on %d %s" % [cn, ids.size(), _plural(ids.size(), "row", "rows")]
		_:
			err = "Unknown bulk action"
	if err != "":
		if pushed: _discard_snapshot()
		return {"ok": false, "error": err, "message": ""}
	if _discard_if_unchanged(pushed):
		# Set-to-current, add 0, scale 0%, reset-to-default on rows
		# already at it: reporting an edit (and dirtying) for a
		# no-op made the dirty marker cry wolf.
		return {"ok": true, "error": "",
			"message": "Nothing changed — %s already matches on those rows." % cn}
	_break_sort_indicator(cn)
	_log_history("bulk edit", what)
	return {"ok": true, "error": "", "message": what + " (one Undo reverts)."}

func select_shown() -> void:
	EditorRowSelection.select_shown(self)

func invert_selection() -> void:
	EditorRowSelection.invert_selection(self)

func duplicate_selected() -> void:
	EditorRowSelection.duplicate_selected(self)


func _dialog(filters: Array, fn: Callable) -> FileDialog:
	var d := FileDialog.new(); d.access = FileDialog.ACCESS_RESOURCES
	d.filters = PackedStringArray(filters)
	# A file pick held focus in the dialog's window; handlers
	# that queue no landing of their own (export, merge,
	# import/compare failure, row-class generate) left
	# keyboard focus on nothing. Restore-if-lost runs after
	# the handler's own deferred landing and never steals
	# while another dialog is open (ref picker over the
	# column dialog, compare report, pending Open…).
	d.file_selected.connect(func(p):
		fn.call(p)
		_restore_lost_focus.call_deferred())
	add_child(d); return d

## The ref picker stacks over the Add/Edit Column or Change
## Type dialog. Both are exclusive windows: popping the
## picker as a sibling of the open dialog would fail
## ("parent window already has another exclusive child")
## and Pick… would do nothing. Parent the picker to the
## dialog it serves so it stacks as its exclusive child
## instead.
func _open_ref_picker(target: LineEdit, host: Window) -> void:
	_ref_pick_target = target
	if ref_dialog.get_parent() != host:
		ref_dialog.reparent(host)
	ref_dialog.popup_centered_ratio(0.6)

const TYPE_HINTS := {
	"string": "Free text, e.g. a display name.",
	"int": "Whole number. Optional min/max below.",
	"float": "Decimal number. Optional min/max below.",
	"bool": "Checkbox in the grid (true/false).",
	"enum": "Dropdown of fixed options, e.g. common|rare|epic.",
	"color": "Color picker in the grid.",
	"vector2": "Two numbers, typed as x, y.",
	"vector3": "Three numbers, typed as x, y, z.",
	"texture": "Image picker; stores the res:// path.",
	"scene": "Scene file picker; stores the res:// path.",
	"resource": "Any resource file picker; stores the res:// path.",
	"ref": "Row id from another table.",
	"array": "List of elements; edited item by item in the Row Editor.",
	"struct": "Named fields, e.g. hp:int, tags:array(int).",
	"curve": "[x, y] points with an easing; graph editor in the Row Editor.",
	"gradient": "Color stops [[offset, #hex], …]; stops editor in the Row Editor.",
	"stringname": "StringName, typed as plain text.",
	"random_range": "Typed as min..max, e.g. 2..5.",
}

func _field_row(parent: Container, key: String, label: String, field: Control) -> void:
	EditorDialogs._field_row(col_rows, parent, key, label, field)

func _error_label() -> Label:
	var l := Label.new()
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# An autowrap label at zero width reports a huge minimum height
	# (one word per line), which made the dialog open ~900px tall.
	l.custom_minimum_size.x = _scaled(400.0)
	l.add_theme_color_override("font_color", _warn_color())
	l.set_meta("datum_msg_kind", "error")
	# Dialogs are built once: without registering, the error
	# color froze at build time and a dark->light editor flip
	# left it reading in the old theme's red.
	_watch_themed(l, "colors", {"font_color": "error"})
	l.visible = false
	return l

## One dialog message, coloured by what it is: a cleanup
## success on an error label read as a failure in red.
## kind is a palette key (error/success/warning, or "text"
## for a plain description); the meta lets the themed
## reapply keep the kind's colour across a theme flip.
## Empty text hides the label (the error-label pattern);
## labels that stay visible (a plain description) pass
## their text as usual.
func _set_dialog_msg(label: Label, text: String,
		kind: String = "error") -> void:
	if label == null:
		return
	label.set_meta("datum_msg_kind", kind)
	label.text = text
	label.visible = text != ""
	var pal := _pal()
	label.add_theme_color_override("font_color",
		pal[kind] if kind in pal else pal.text)

# --- Add/Edit Column dialog (datum_editor_col_dialog.gd) ---
# Static module; these wrappers keep every call site on
# the same names and store the built
# controls / edit-session state.

func _build_col_dialog() -> void:
	var built := EditorColDialog._build_col_dialog(self,
		col_rows, _editor_types(), _editor_element_types(),
		_editor_inner_types(), _struct_field_types(),
		TYPE_HINTS, col_edit_target, _col_editing,
		_is_editing_column(),
		Callable(self, "_scaled_int"),
		Callable(self, "_field_row"),
		Callable(self, "_btn"),
		Callable(self, "_muted_label"),
		Callable(self, "_error_label"),
		Callable(self, "_dialog"),
		Callable(self, "_open_ref_picker"),
		Callable(self, "_sync_col_ok"),
		Callable(self, "_sync_col_dialog"),
		Callable(self, "_sync_col_default_placeholder"),
		Callable(self, "_set_col_advanced"),
		Callable(self, "_on_add_column"),
		Callable(self, "_on_fill_column"),
		func(): return _ref_pick_target,
		func(): return retype_ref,
		Callable(self, "_update_retype_preview"),
		Callable(self, "_type_needs_core"),
		Callable(self, "_element_needs_core"),
		Callable(self, "_dialog_help"))
	col_dialog = built[0] as AcceptDialog
	col_name = built[1] as LineEdit
	col_type = built[2] as OptionButton
	col_element = built[3] as OptionButton
	col_inner = built[4] as OptionButton
	col_fields = built[5] as LineEdit
	col_options = built[6] as LineEdit
	col_ref = built[7] as LineEdit
	col_default = built[8] as LineEdit
	col_required = built[9] as CheckBox
	col_advanced_btn = built[10] as Button
	col_advanced_box = built[11] as VBoxContainer
	col_unique = built[12] as CheckBox
	col_unique_rows = built[13] as CheckBox
	col_min = built[14] as LineEdit
	col_max = built[15] as LineEdit
	col_max_length = built[16] as LineEdit
	col_pattern = built[17] as LineEdit
	col_min_items = built[18] as LineEdit
	col_max_items = built[19] as LineEdit
	col_category = built[20] as LineEdit
	col_display_name = built[21] as LineEdit
	col_error = built[22] as Label
	fill_dialog = built[23] as AcceptDialog
	fill_hint = built[24] as Label
	fill_edit = built[25] as LineEdit
	fill_error = built[26] as Label
	ref_dialog = built[27] as FileDialog
	col_rows = built[28] as Dictionary

func _set_col_advanced(open: bool) -> void:
	EditorColDialog._set_col_advanced(col_advanced_box,
		col_advanced_btn, col_dialog, open)

## Why the column name blocks Add/Save, or "" when valid. Mirrors
## add_column/rename_column name rules (empty, non-identifier, reserved id,
## duplicate in any case — the edited column's own name exempt). The dialog
## would otherwise keep its primary button live over a duplicate or invalid
## name with no hint until the click refused; New Table already validates
## live, this matches it.
func _col_name_issue() -> String:
	if not col_name or not table:
		return ""
	var name := col_name.text.strip_edges()
	if name.is_empty():
		return ""  # empty already greys the button + tooltip
	if not name.is_valid_identifier():
		return "Column name must be a valid identifier: " + name
	if name.to_lower() == "id":
		return "Column '%s' conflicts with the row id; pick another name" % name
	for c in table.columns:
		if c is Dictionary:
			var existing := str(c.get("name", ""))
			if existing.to_lower() == name.to_lower() \
					and not (_is_editing_column()
						and existing == col_edit_target):
				return "Column already exists: " + name
	return ""

func _sync_col_ok() -> void:
	EditorColDialog._sync_col_ok(col_dialog, col_name, col_edit_target, _col_editing)
	if not col_dialog or not col_error:
		return
	var issue := _col_name_issue()
	if issue != "":
		col_dialog.get_ok_button().disabled = true
		col_dialog.get_ok_button().tooltip_text = issue
		col_error.text = "⚠ " + issue
		col_error.visible = true
	elif col_error.visible and col_error.text.begins_with(
			"⚠ Column"):
		# Name fixed: clear only the live name warning, not
		# an apply-time failure about another field.
		col_error.visible = false
	if col_dialog.visible:
		col_dialog.reset_size()

func _sync_col_default_placeholder() -> void:
	EditorColDialog._sync_col_default_placeholder(col_type,
		col_options, col_default, col_fields)

func _sync_col_dialog() -> void:
	EditorColDialog._sync_col_dialog(col_type, col_element,
		col_inner, col_rows, col_unique, col_unique_rows,
		col_dialog, TYPE_HINTS, _is_editing_column(),
		Callable(self, "_type_needs_core"),
		Callable(self, "_element_needs_core"),
		Callable(self, "_sync_col_ok"),
		Callable(self, "_sync_col_default_placeholder"),
		Callable(self, "_dialog_help"))

func _open_col_dialog(insert_at: int = -1) -> void:
	EditorColDialog._open_col_dialog(insert_at, col_dialog,
		col_name, col_options, col_ref, col_min, col_max,
		col_max_length, col_pattern, col_min_items,
		col_max_items, col_required, col_unique,
		col_unique_rows, col_default, col_category,
		col_display_name, col_type, col_element, col_inner,
		col_fields, col_error, _editor_inner_types(),
		Callable(self, "_locked_refuse"),
		Callable(self, "_commit_focused_door"),
		func(target: String, editing: bool, insert: int,
				default_text: String, default_orig: Variant,
				pending: Array):
			col_edit_target = target
			_col_editing = editing
			_col_insert_at = insert
			_col_edit_default_text = default_text
			_col_edit_default_orig = default_orig
			_pending_struct_fields = pending,
		Callable(self, "_set_col_advanced"),
		Callable(self, "_sync_col_dialog"))

func _open_edit_col_dialog(cn: String) -> void:
	EditorColDialog._open_edit_col_dialog(cn, table,
		col_dialog, col_name, col_type, col_element,
		col_inner, col_fields, col_required, col_unique,
		col_unique_rows, col_options, col_ref, col_min,
		col_max, col_max_length, col_pattern, col_min_items,
		col_max_items, col_category, col_display_name,
		col_default, col_error, _editor_types(),
		_editor_element_types(), _editor_inner_types(),
		Callable(self, "_locked_refuse"),
		Callable(self, "_commit_focused_door"),
		Callable(self, "_say"),
		Callable(self, "_inner_type_of"),
		Callable(self, "_struct_fields_text"),
		Callable(self, "_is_composite"),
		Callable(self, "_type_value_text"),
		func(target: String, editing: bool, insert: int,
				pending: Array, options_text: String,
				options_orig: Array, ref_text: String,
				ref_orig: String, pattern_text: String,
				pattern_orig: String, default_text: String,
				default_orig: Variant):
			col_edit_target = target
			_col_editing = editing
			_col_insert_at = insert
			_pending_struct_fields = pending
			_col_edit_options_text = options_text
			_col_edit_options_orig = options_orig
			_col_edit_ref_text = ref_text
			_col_edit_ref_orig = ref_orig
			_col_edit_pattern_text = pattern_text
			_col_edit_pattern_orig = pattern_orig
			_col_edit_default_text = default_text
			_col_edit_default_orig = default_orig,
		Callable(self, "_set_col_advanced"),
		Callable(self, "_sync_col_dialog"))

func _col_dialog_fail(msg: String) -> void:
	EditorColDialog._col_dialog_fail(col_error, col_dialog,
		msg)

func _parse_col_constraints() -> Dictionary:
	return EditorColDialog._parse_col_constraints(col_type,
		col_element, col_inner, col_min, col_max,
		col_max_length, col_pattern, col_min_items,
		col_max_items, _is_editing_column(),
		_col_edit_pattern_text, _col_edit_pattern_orig)

## New table: name first, like creating any named asset
## (Godot's New Script / New Node dialogs; Unreal picks the
## row struct before naming a Datum). Starting columns
## are optional and zero by default, so a blank table is
## still one click — the user defines the schema here or
## with + Add Column on the centered empty editor. Only
## the simple types are offered here; rules, enum options,
## refs and composite types stay in Add Column. Location
## is chosen at first Ctrl+S (Save As dialog). The dialog
## work lives in datum_editor_new_table.gd.
const NEW_TABLE_TYPES := ["string", "int", "float", "bool"]
const NEW_TABLE_MAX_COLS := 12

func new_table(table_name: String = "Table",
		starting_columns: Array = [],
		schema_columns: Array = []) -> void:
	_new_blank_table(table_name, starting_columns,
		schema_columns)

func _build_new_table_dialog() -> void:
	var built := EditorNewTable._build_new_table_dialog(self,
		Callable(self, "_dialog_help"),
		Callable(self, "_scaled_int"),
		Callable(self, "_scaled"),
		Callable(self, "_muted_label"),
		Callable(self, "_btn"),
		Callable(self, "_watch_themed"),
		Callable(self, "_error_label"),
		Callable(self, "_sync_new_table_buttons"),
		Callable(self, "_add_new_table_col_row"),
		Callable(self, "_apply_new_table_dialog"),
		Callable(self, "_pick_new_table_schema"),
		Callable(self, "_clear_new_table_schema"))
	new_table_dialog = built[0] as AcceptDialog
	new_table_edit = built[1] as LineEdit
	new_table_error = built[2] as Label
	new_table_cols_box = built[3] as VBoxContainer
	new_table_cols_titles = built[4] as HBoxContainer
	new_table_add_col_btn = built[5] as Button
	new_table_schema_label = built[7] as Label
	new_table_schema_clear = built[8] as Button
	# Schema picker stacks over the New Table dialog
	# (exclusive window), like the ref picker.
	new_table_schema_dialog = FileDialog.new()
	new_table_schema_dialog.access = \
		FileDialog.ACCESS_RESOURCES
	new_table_schema_dialog.filters = PackedStringArray(
		["*.tres,*.res,*.datum ; Datum table (.tres/.res/.datum)"])
	new_table_schema_dialog.file_selected.connect(
		_on_new_table_schema_picked)
	new_table_dialog.add_child(new_table_schema_dialog)

func _add_new_table_col_row(col_name: String = "",
		type: String = "string") -> void:
	EditorNewTable._add_new_table_col_row(
		new_table_col_rows, new_table_cols_box,
		new_table_dialog, col_name, type,
		Callable(self, "_scaled_int"),
		Callable(self, "_scaled"), Callable(self, "_btn"),
		Callable(self, "_sync_new_table_buttons"),
		Callable(self, "_apply_new_table_dialog"))

func _new_table_issue() -> String:
	return EditorNewTable._new_table_issue(
		new_table_edit, new_table_col_rows,
		not new_table_schema_columns.is_empty())

func _pick_new_table_schema() -> void:
	new_table_schema_dialog.popup_centered_ratio(0.6)

func _on_new_table_schema_picked(p: String) -> void:
	var src := _load_table_file(p)
	if src == null:
		_say("⚠ %s" % (_load_table_error
			if _load_table_error != ""
			else "Not a Datum table: " + p))
		return
	new_table_schema_columns = \
		DatumTable._deep_copy_exact(src.columns)
	if new_table_schema_label:
		new_table_schema_label.text = \
			"Schema: %s (%d %s, no rows)" % [
				p.get_file(), src.columns.size(),
				_plural(src.columns.size(),
					"column", "columns")]
		new_table_schema_label.tooltip_text = p
	if new_table_schema_clear:
		new_table_schema_clear.visible = true
	_sync_new_table_buttons()
	if new_table_dialog.visible:
		new_table_dialog.reset_size()

func _clear_new_table_schema() -> void:
	new_table_schema_columns = []
	if new_table_schema_label:
		new_table_schema_label.text = ""
	if new_table_schema_clear:
		new_table_schema_clear.visible = false
	_sync_new_table_buttons()
	if new_table_dialog.visible:
		new_table_dialog.reset_size()

func _starting_col_default(entry: Dictionary) -> Dictionary:
	return EditorNewTable._starting_col_default(entry)

func _sync_new_table_buttons() -> void:
	EditorNewTable._sync_new_table_buttons(
		new_table_dialog, new_table_error,
		new_table_cols_titles, new_table_col_rows,
		new_table_add_col_btn, new_table_edit,
		not new_table_schema_columns.is_empty())

func _open_new_table_dialog() -> void:
	_clear_new_table_schema()
	EditorNewTable._open_new_table_dialog(
		new_table_dialog, new_table_edit,
		new_table_col_rows,
		Callable(self, "_sync_new_table_buttons"))

func _apply_new_table_dialog() -> void:
	EditorNewTable._apply_new_table_dialog(
		new_table_dialog, new_table_edit,
		new_table_col_rows,
		Callable(self, "_sync_new_table_buttons"),
		Callable(self, "new_table"),
		new_table_schema_columns)


## Table file I/O lives in datum_editor_table_io.gd
## (static, host-passed); these wrappers keep the
## editor's names.
func duplicate_table() -> void:
	EditorTableIO.duplicate_table(self)

func adopt_table(t: DatumTable) -> void:
	EditorTableIO.adopt_table(self, t)

## One loader for every table file action, by content not
## extension: DATM bytes through the core binary reader
## (checksum verified, any file name), [gd_resource under
## .tres / RSRC under .res through ResourceLoader
## (CACHE_MODE_IGNORE, see open_table), and a table file
## renamed to a wrong extension refused cleanly by name
## in _load_table_error instead of engine ERROR spam.
## Merge / Compare / Migration / browser all read through
## here, so a .datum works everywhere a .tres does.
var _load_table_error: String = ""
func _load_table_file(p: String) -> DatumTable:
	return EditorTableIO._load_table_file(self, p)

func open_table(p: String) -> void:
	EditorTableIO.open_table(self, p)
	EditorTools.on_opened(self)

func save_table() -> bool:
	if not EditorTools.guard_allows_save(self):
		return false
	var saved := EditorTableIO.save_table(self)
	if saved:
		EditorTools.on_saved(self)
	return saved

## Datum tool doors (datum_editor_tools.gd): each
## opens its dialog over the grid; the main screen and
## save path are otherwise untouched.
func open_composite_studio() -> void:
	EditorTools.open_composite_studio(self)

func open_audit_center() -> void:
	EditorTools.open_audit_center(self)

func open_goto_dialog() -> void:
	EditorTools.open_goto(self)

func open_build_dialog() -> void:
	EditorTools.open_build(self)

func open_codegen_check() -> void:
	EditorTools.open_codegen_check(self)

func open_translation_io_dialog() -> void:
	EditorTools.open_translation_io(self)

func _export_note(report: Dictionary = {}) -> String:
	return EditorText._export_note(report)

func _capture_export_scope() -> Dictionary:
	return EditorTableIO._capture_export_scope(self)

func _clear_export_capture() -> void:
	EditorTableIO._clear_export_capture(self)

func export_rows_text(is_json: bool) -> Dictionary:
	return EditorTableIO.export_rows_text(self, is_json)

func _open_export_rows_dialog(is_json: bool) -> void:
	EditorTableIO._open_export_rows_dialog(self, is_json)

func _write_export_rows(p: String, is_json: bool) -> void:
	EditorTableIO._write_export_rows(self, p, is_json)

func _sniff_import_kind(p: String) -> String:
	return EditorTableIO._sniff_import_kind(self, p)

func _read_import_file(p: String) -> Dictionary:
	return EditorTableIO._read_import_file(self, p)

func _merge_picked(p: String, is_json: bool,
		on_cancelled: Callable = Callable()) -> bool:
	return EditorTableIO._merge_picked(self, p, is_json, on_cancelled)

func _merge_xlsx(p: String,
		on_cancelled: Callable = Callable()) -> Dictionary:
	return EditorTableIO._merge_xlsx(self, p, on_cancelled)

func _merge_with_preview(label: String, probe: Callable,
		on_applied: Callable,
		on_cancelled: Callable = Callable()) -> Dictionary:
	return EditorTableIO._merge_with_preview(self, label, probe, on_applied, on_cancelled)

func _merge_preview_text(res: Dictionary, diff: Dictionary,
		label: String) -> String:
	return EditorTableIO._merge_preview_text(self, res, diff, label)

func _on_merge_confirmed() -> void:
	EditorTableIO._on_merge_confirmed(self)

func _on_merge_cancelled() -> void:
	EditorTableIO._on_merge_cancelled(self)

func _record_merge_source(p: String, kind: String) -> void:
	EditorTableIO._record_merge_source(self, p, kind)

## The open table's remembered merge file: this session's
## merge wins, else the record under its saved path. The
## session half is what an unsaved table's merge (and a
## Save As that has not landed yet) reads through.
func _merge_source() -> Dictionary:
	if not _merge_source_session.is_empty():
		return _merge_source_session
	return _merge_source_by_path.get(path, {}) \
		if path != "" else {}

func _remerge_last() -> void:
	EditorTableIO._remerge_last(self)

func merge_table_file(p: String) -> Dictionary:
	return EditorTableIO.merge_table_file(self, p)

func _finish_merge(res: Dictionary, label: String, pushed: bool) -> void:
	EditorTableIO._finish_merge(self, res, label, pushed)

func export_datum(p: String) -> String:
	return EditorTableIO.export_datum(self, p)

func _on_csv_picked(p: String) -> void:
	EditorTableIO._on_csv_picked(self, p)

func _reveal_row(rid: String) -> bool:
	return EditorTableIO._reveal_row(self, rid)

## Row and column operations live in
## datum_editor_row_ops.gd (static, host-passed); the
## wrappers below keep the editor's names.

func add_row() -> void:
	EditorRowOps.add_row(self)

func _fresh_row_id() -> String:
	return EditorText._fresh_row_id(table)

func _row_position(rid: String) -> int:
	return EditorRowOps._row_position(self, rid)

func _reposition_last_row(target: int) -> void:
	EditorRowOps._reposition_last_row(self, target)

func _resolve_after_commit(rid: String) -> String:
	return EditorRowOps._resolve_after_commit(self, rid)

## Null on a refused commit, else the resolved id ("" is a
## real empty-id row, not a refusal).
func _resolve_row_after_commit(rid: String) -> Variant:
	return EditorRowOps._resolve_row(self, rid)

func insert_row_relative(rid: String, above: bool) -> void:
	EditorRowOps.insert_row_relative(self, rid, above)

func duplicate_row_below(rid: String) -> void:
	EditorRowOps.duplicate_row_below(self, rid)

func _move_row(rid: String, dir: int) -> void:
	EditorRowOps._move_row(self, rid, dir)

func _move_column(cn: String, dir: int) -> void:
	EditorRowOps._move_column(self, cn, dir)

func _guidance_label(text: String) -> Label:
	var l := Label.new(); l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Guidance sits in the id column of the grid: at 460px it
	# forced that column to ~470px on an empty table and
	# squeezed every schema column beside it. 320 still reads
	# in two lines without hijacking the layout.
	l.custom_minimum_size.x = _scaled(320.0)
	l.add_theme_color_override("font_color",
		Color(get_theme_color("font_color", "Label"), 0.55))
	return l

# --- Copy / paste rows as TSV (spreadsheet interchange)
# and Find & Replace (string cells). The work lives in
# datum_editor_bulk_text.gd (static); these wrappers keep every
# call site on the same names.

func rows_to_tsv(rows: Array) -> Dictionary:
	return EditorBulkText.rows_to_tsv(table, rows)

func _clipboard_ok() -> bool:
	return EditorBulkText._clipboard_ok(Callable(self, "_say"))

func copy_rows_tsv() -> Dictionary:
	return EditorBulkText.copy_rows_tsv(table, selected,
		Callable(self, "_commit_focused_door"),
		Callable(self, "_filtered_rows"),
		Callable(self, "_say"))

## Ctrl+X / Edit > Cut TSV: copy the selected rows, then
## delete them as one undo step. Selection-only on purpose:
## Copy with nothing selected copies every shown row, and a
## cut that silently took the whole view would be a data-loss
## trap. Refuses while locked or without a clipboard, before
## anything is deleted.
func cut_selected_tsv() -> void:
	if selected.is_empty():
		_say("Select rows first — Ctrl+X cuts the selected " \
			+ "rows (Ctrl+A selects all shown).")
		return
	if _locked_refuse("cutting rows"):
		return
	if not DisplayServer.has_feature(
			DisplayServer.FEATURE_CLIPBOARD):
		_say("⚠ Clipboard is not available in this display " \
			+ "server — rows not cut.")
		return
	var n := selected.size()
	var res := copy_rows_tsv()
	if res.is_empty():
		return  # copy named why; rows stay
	delete_selected()
	_say("Cut %d selected %s as TSV — Ctrl+V pastes them " \
		% [n, _plural(n, "row", "rows")]
		+ "back, Undo restores them in place.")

## One row as TSV regardless of the selection (row menu).
func copy_row_tsv(rid: String) -> Dictionary:
	if _commit_refused():
		return {}  # refusal is the news, not "No such row"
	return EditorBulkText.copy_row_tsv(table, rid,
		Callable(self, "_resolve_row_after_commit"),
		Callable(self, "_say"))

func _copy_rows(rows: Array, what: String) -> Dictionary:
	return EditorBulkText._copy_rows(table, rows, what,
		Callable(self, "_say"))

func paste_rows_tsv() -> void:
	EditorBulkText.paste_rows_tsv(table,
		Callable(self, "_commit_focused_door"),
		Callable(self, "_say"), Callable(self, "refresh"),
		Callable(self, "_locked_refuse"),
		Callable(self, "_snapshot"),
		Callable(self, "_discard_snapshot"),
		Callable(self, "_fresh_row_id"),
		Callable(self, "_log_history"),
		Callable(self, "_clear_view_filters"),
		Callable(self, "_follow_row"),
		Callable(self, "_queue_focus"),
		Callable(self, "_break_sort_indicator"),
		_shown_column_names())

## Column names the category filter leaves on screen.
## null = no filter (every column shown); [] = filter on
## but it hides every column (editing/deleting its last
## column leaves that state). The two must not share a
## value: positional paste read [] as "no filter" and
## mapped cells onto the hidden stored columns silently.
func _shown_column_names() -> Variant:
	if not _category_filter_set or not table:
		return null
	var out: Array = []
	for c in table.columns:
		if c is Dictionary and _column_visible(c):
			out.append(str(c.get("name", "")))
	return out

## Paste TSV rows (header-mapped or positional; see the
## module for the full contract). One undo step.
func paste_tsv_text(text: String) -> Dictionary:
	var res := EditorBulkText.paste_tsv_text(table, text,
		Callable(self, "_locked_refuse"),
		Callable(self, "_snapshot"),
		Callable(self, "_discard_snapshot"),
		Callable(self, "_fresh_row_id"),
		Callable(self, "_log_history"),
		Callable(self, "_clear_view_filters"),
		Callable(self, "_follow_row"),
		Callable(self, "_queue_focus"),
		Callable(self, "_break_sort_indicator"),
		_shown_column_names())
	return res

func _build_replace_dialog() -> void:
	var built := EditorBulkText._build_replace_dialog(self,
		Callable(self, "_dialog_help"),
		Callable(self, "_sync_replace_count"),
		Callable(self, "_apply_replace_dialog"),
		Callable(self, "_restore_lost_focus"))
	replace_dialog = built[0] as AcceptDialog
	replace_find = built[1] as LineEdit
	replace_with = built[2] as LineEdit
	replace_case = built[3] as CheckBox
	replace_count_label = built[4] as Label
	replace_timer = built[5] as Timer

func _apply_replace_dialog() -> void:
	EditorBulkText._apply_replace_dialog(table, replace_dialog,
		replace_find, replace_with, replace_case,
		replace_count_label, replace_timer,
		Callable(self, "_say"), Callable(self, "refresh"),
		Callable(self, "_locked_refuse"),
		Callable(self, "_snapshot"),
		Callable(self, "_discard_snapshot"),
		Callable(self, "_log_history"),
		Callable(self, "_break_sort_indicator_for_replace"))

func _open_replace_dialog() -> void:
	EditorBulkText._open_replace_dialog(replace_dialog,
		replace_find, replace_timer,
		Callable(self, "_locked_refuse"),
		Callable(self, "_commit_focused_door"),
		Callable(self, "_sync_replace_count"))

func _sync_replace_count() -> void:
	EditorBulkText._sync_replace_count(table, replace_dialog,
		replace_find, replace_with, replace_case,
		replace_count_label,
		Callable(self, "_locked_refuse"),
		Callable(self, "_snapshot"),
		Callable(self, "_discard_snapshot"),
		Callable(self, "_log_history"))

## Count (apply=false) or perform (apply=true) a text
## replacement in string/enum cells; one undo step.
func find_replace(find: String, replacement: String,
		match_case: bool, apply: bool) -> Dictionary:
	var res := EditorBulkText.find_replace(table, find, replacement,
		match_case, apply,
		Callable(self, "_locked_refuse"),
		Callable(self, "_snapshot"),
		Callable(self, "_discard_snapshot"),
		Callable(self, "_log_history"),
		Callable(self, "_break_sort_indicator_for_replace"))
	return res

## Find & Replace rewrites text cells — string/stringname/
## enum, arrays of those, and text nested in struct/nested
## arrays (the core's _column_has_text targets); if the
## sorted column is one of those, its stored order may no
## longer hold and the header arrow clears with the edit.
func _break_sort_indicator_for_replace() -> void:
	if not _has_sort or _sort_by_row_id:
		return
	var scol := table.get_column(sort_col)
	if not scol.is_empty() and DatumTable._column_has_text(scol):
		_break_sort_indicator(sort_col)

# --- Column statistics ---
# The dialog and footer live in datum_editor_balance.gd
# (static); these wrappers keep every call site on the
# same names.

func _build_stats_dialog() -> void:
	var built := EditorBalance._build_stats_dialog(self,
		Callable(self, "_btn"), Callable(self, "_clipboard_ok"),
		Callable(self, "_say"),
		func(): return column_stats_text(stats_col))
	stats_dialog = built[0] as AcceptDialog
	stats_group_pick = built[1] as OptionButton
	stats_label = built[2] as RichTextLabel
	stats_copy_btn = built[3] as Button

func _open_stats(cn: String) -> void:
	EditorBalance._open_stats(cn, table, stats_dialog,
		stats_group_pick, stats_label, stats_copy_btn,
		Callable(self, "_commit_focused_door"),
		func(c: String): stats_col = c,
		Callable(self, "column_stats_text"))

func _fmt_stat(v: float, as_int: bool, short: bool = false) -> String:
	return EditorText._fmt_stat(v, as_int, short)

## Analysis report builders live in datum_editor_analysis.gd
## (static); these same-name wrappers pass the editor state
## they read.
func column_stats_text(cn: String) -> String:
	return EditorAnalysis.column_stats_text(table, stats_dialog,
		stats_group_pick, stats_col, cn)

func _group_breakdown_lines(cn: String, type: String) -> Array:
	return EditorText._group_breakdown_lines(table, stats_dialog, stats_group_pick,
		stats_col, cn, type)

func _sync_stats_footer() -> void:
	EditorDialogs._sync_stats_footer(table, stats_footer, stats_toggle, _stats_expanded)

## One-line per-column summary behind the Stats disclosure.
## Cached on the data version (every edit snapshots first, which bumps it) so paging /
## searching does not recompute it; skipped on very large tables
## where a full scan per edit would cost more than it tells.
func _update_stats_footer() -> void:
	_stats_footer_key = EditorBalance._update_stats_footer(
		table, stats_footer, _data_version, _stats_footer_key,
		get_theme_color("font_color", "Label"),
		Callable(self, "_sync_stats_footer"))

# --- Curve preview (easing / stat scaling, read-only) ---

func _build_curve_dialog() -> void:
	var built := EditorAnalysisDialogs._build_curve_dialog(
		self, CurveGraph.new(), Callable(self, "_btn"),
		Callable(self, "_clipboard_ok"),
		func() -> String: return _curve_text,
		Callable(self, "_say"),
		Callable(self, "_restore_lost_focus"),
		Callable(self, "_on_curve_columns_changed"),
		Callable(self, "_run_curve"),
		Callable(self, "_fit_curve_range"))
	curve_dialog = built[0]
	curve_key_pick = built[1]
	curve_value_pick = built[2]
	curve_easing_pick = built[3]
	curve_from = built[4]
	curve_to = built[5]
	curve_steps = built[6]
	curve_graph = built[7]
	curve_label = built[8]
	curve_msg = built[9]
	curve_copy_btn = built[10]
	curve_fit_btn = built[11]

func _curve_numeric_columns() -> Array:
	return EditorText._curve_numeric_columns(table)

func _pick_metadata(pick: OptionButton) -> String:
	if not pick or pick.item_count == 0 or pick.selected < 0:
		return ""
	var meta: Variant = pick.get_item_metadata(pick.selected)
	return str(meta) if meta != null else pick.get_item_text(pick.selected)

func _fill_curve_pick(pick: OptionButton, names: Array,
		select_name: String) -> void:
	EditorDialogs._fill_curve_pick(pick, names, select_name)

func _set_curve_controls_enabled(enabled: bool) -> void:
	EditorDialogs._set_curve_controls_enabled(curve_key_pick, curve_value_pick,
		curve_easing_pick, curve_from, curve_to, curve_steps, curve_fit_btn,
		enabled)

func _open_curve_dialog() -> void:
	EditorAnalysisDialogs._open_curve_dialog(table,
		curve_dialog, curve_key_pick, curve_value_pick,
		curve_from, curve_to, curve_label, curve_msg,
		curve_graph, curve_copy_btn,
		Callable(self, "_commit_focused_door"),
		Callable(self, "_pick_metadata"),
		Callable(self, "_curve_numeric_columns"),
		Callable(self, "_set_curve_controls_enabled"),
		Callable(self, "_fill_curve_pick"),
		Callable(self, "_fit_curve_range"),
		Callable(self, "_run_curve"),
		func(text: String) -> void: _curve_text = text)

func _on_curve_columns_changed() -> void:
	EditorAnalysisDialogs._on_curve_columns_changed(
		Callable(self, "_fit_curve_range"),
		Callable(self, "_run_curve"))

## Sorted usable points for a key/value pair, cached between keystrokes.
## _curve_points() scans + sorts every row, and the preview would otherwise
## pay that three times per From/To keystroke (once here, once per
## sample_curve call) — seconds of lag on a 10k-row table. The cache key is
## the same identity the view caches use: this table object + data version
## (bumped by every editor snapshot and by the table's changed signal,
## watched here so Inspector/code edits count) + row/column counts (a direct
## rows.append() that emits nothing still misses) + the picked columns.
## Callers must not mutate the returned dict.
func _curve_points_cached(key_column: String,
		value_column: String) -> Dictionary:
	_watch_table()
	var key := "%d|%d|%d|%s|%s" % [_data_version,
		table.rows.size(), table.columns.size(),
		key_column, value_column]
	if _curve_cache_table == table and key == _curve_cache_key:
		return _curve_cache_res
	var res := table._curve_points(key_column, value_column)
	_curve_cache_table = table
	_curve_cache_key = key
	_curve_cache_res = res
	return res

func _sample_curve_points(points: Array, from_x: float,
		to_x: float, steps: int, easing: String) -> Array:
	return EditorText._sample_curve_points(points, from_x, to_x, steps, easing)

func _fit_curve_range() -> void:
	EditorAnalysisDialogs._fit_curve_range(curve_key_pick,
		curve_value_pick, curve_from, curve_to,
		Callable(self, "_pick_metadata"),
		Callable(self, "_curve_points_cached"))

func _parse_curve_x(text: String) -> Dictionary:
	return EditorAnalysis._parse_curve_x(text)

func _run_curve() -> void:
	EditorAnalysisDialogs._run_curve(curve_key_pick,
		curve_value_pick, curve_easing_pick, curve_from,
		curve_to, curve_steps, curve_graph, curve_label,
		curve_msg, curve_copy_btn,
		CurveGraph.MAX_DRAWN_MARKERS,
		Callable(self, "_pick_metadata"),
		Callable(self, "_parse_curve_x"),
		Callable(self, "_curve_preview"),
		func(text: String) -> void: _curve_text = text)

func _curve_preview(key_column: String, value_column: String,
		easing: String, from_x: float, to_x: float,
		steps: int) -> Dictionary:
	return EditorAnalysis._curve_preview(table,
		Callable(self, "_curve_points_cached"), key_column,
		value_column, easing, from_x, to_x, steps)

func curve_report_text(key_column: String, value_column: String,
		easing: String, from_x: float, to_x: float,
		steps: int) -> String:
	return EditorAnalysis.curve_report_text(table,
		Callable(self, "_curve_points_cached"), key_column,
		value_column, easing, from_x, to_x, steps)

func _curve_report_lines(key_column: String, value_column: String,
		easing: String, from_x: float, to_x: float, steps: int,
		points: Array, samples: Array, excluded: Array) -> String:
	return EditorText._curve_report_lines(key_column, value_column, easing, from_x,
		to_x, steps, points, samples, excluded)

func _curve_excluded_lines(excluded: Array) -> Array:
	return EditorText._curve_excluded_lines(excluded)

## Groups shown per axis. A near-unique string/id axis can have
## a group per row; 50x50 already scrolls, and the totals still
## cover every group (pivot_rows() in code returns all).
const PIVOT_MAX_GROUPS := 50

func _build_pivot_dialog() -> void:
	var built := EditorAnalysisDialogs._build_pivot_dialog(
		self, Callable(self, "_btn"),
		Callable(self, "_clipboard_ok"),
		func() -> String: return _pivot_text,
		Callable(self, "_say"),
		Callable(self, "_run_pivot"),
		Callable(self, "_on_pivot_value_selected"),
		Callable(self, "_on_pivot_agg_selected"))
	pivot_dialog = built[0]
	pivot_row_pick = built[1]
	pivot_col_pick = built[2]
	pivot_value_pick = built[3]
	pivot_agg_pick = built[4]
	pivot_label = built[5]
	pivot_copy_btn = built[6]

func _pivot_axis_names() -> Array:
	return EditorText._pivot_axis_names(table)

func _fill_pivot_axis_pick(pick: OptionButton, names: Array,
		select_name: String) -> void:
	EditorDialogs._fill_pivot_axis_pick(table, pick, names, select_name)

func _select_pick_metadata(pick: OptionButton, value: String) -> bool:
	return EditorText._select_pick_metadata(pick, value)

func _pivot_default_axes() -> Array:
	return EditorAnalysis._pivot_default_axes(table)
func _open_pivot_dialog() -> void:
	EditorAnalysisDialogs._open_pivot_dialog(table,
		pivot_dialog, pivot_row_pick, pivot_col_pick,
		pivot_value_pick, pivot_agg_pick,
		Callable(self, "_commit_focused_door"),
		Callable(self, "_pick_metadata"),
		Callable(self, "_pivot_axis_names"),
		Callable(self, "_pivot_default_axes"),
		Callable(self, "_fill_pivot_axis_pick"),
		Callable(self, "_curve_numeric_columns"),
		Callable(self, "_select_pick_metadata"),
		Callable(self, "_run_pivot"))

func _on_pivot_agg_selected() -> void:
	EditorAnalysisDialogs._on_pivot_agg_selected(
		pivot_agg_pick, pivot_value_pick,
		Callable(self, "_pick_metadata"),
		Callable(self, "_curve_numeric_columns"),
		Callable(self, "_select_pick_metadata"),
		Callable(self, "_run_pivot"))

func _on_pivot_value_selected() -> void:
	EditorAnalysisDialogs._on_pivot_value_selected(
		pivot_value_pick, pivot_agg_pick,
		Callable(self, "_pick_metadata"),
		Callable(self, "_select_pick_metadata"),
		Callable(self, "_run_pivot"))

func _run_pivot() -> void:
	EditorAnalysisDialogs._run_pivot(pivot_row_pick,
		pivot_col_pick, pivot_value_pick, pivot_agg_pick,
		pivot_label, pivot_dialog, pivot_copy_btn,
		Callable(self, "_pick_metadata"),
		Callable(self, "pivot_report_text"),
		Callable(self, "_size_report"),
		func(text: String) -> void: _pivot_text = text)

func _pivot_cell_text(cell: Variant) -> String:
	return EditorText._pivot_cell_text(cell)

func _pivot_label_text(label: String) -> String:
	return EditorText._pivot_label_text(label)

func pivot_report_text(row_column: String, col_column: String,
		value_column: String = "", agg: String = "count") -> String:
	return EditorAnalysis.pivot_report_text(table, row_column,
		col_column, value_column, agg)

func _on_add_column() -> void:
	EditorColApply._on_add_column(self)

func _resolve_col_default(type: String, element: String, opts: Array,
		constraints: Dictionary) -> Dictionary:
	return EditorColApply._resolve_col_default(self, type, element,
		opts, constraints)

func _apply_edit_column(opts: Array, constraints: Dictionary,
		default_value: Variant) -> void:
	EditorColApply._apply_edit_column(self, opts, constraints,
		default_value)

func _open_fill(cn: String) -> void:
	EditorColApply._open_fill(self, cn)

func _constraint_hint(col: Dictionary) -> String:
	return EditorText._constraint_hint(col)

func _on_fill_column() -> void:
	EditorColApply._on_fill_column(self)

# --- Change column type (core change_column_type action) ---

func _retype_field_row(parent: Container, key: String,
		label: String, field: Control) -> void:
	EditorDialogs._retype_field_row(retype_rows, parent, key, label, field)

func _build_retype_dialog() -> void:
	var built := EditorRetype._build_retype_dialog(self,
		_editor_types(), _editor_element_types(),
		_editor_inner_types(), _struct_field_types(),
		Callable(self, "_retype_field_row"),
		Callable(self, "_btn"),
		Callable(self, "_open_ref_picker"),
		_pal().muted, Callable(self, "_watch_themed"),
		Callable(self, "_error_label"),
		Callable(self, "_sync_retype_dialog"),
		Callable(self, "_update_retype_preview"),
		Callable(self, "_apply_retype_dialog"))
	retype_dialog = built[0] as AcceptDialog
	retype_type = built[1] as OptionButton
	retype_element = built[2] as OptionButton
	retype_inner = built[3] as OptionButton
	retype_fields = built[4] as LineEdit
	retype_options = built[5] as LineEdit
	retype_ref = built[6] as LineEdit
	retype_preview = built[7] as Label
	retype_error = built[8] as Label
	_retype_preview_timer = built[9] as Timer
	_sync_retype_dialog()

func _open_retype_dialog(cn: String) -> void:
	var opened := EditorRetype._open_retype_dialog(table,
		retype_dialog, retype_type,
		retype_element, retype_inner, retype_fields,
		retype_options, retype_ref, retype_error,
		_editor_types(), _editor_element_types(),
		_editor_inner_types(),
		Callable(self, "_locked_refuse"),
		Callable(self, "_commit_focused_door"),
		Callable(self, "_say"),
		Callable(self, "_inner_type_of"),
		Callable(self, "_struct_fields_text"),
		Callable(self, "_dialog_help"), cn)
	if opened.is_empty(): return
	retype_target = str(opened[0])
	_retype_options_text = str(opened[1])
	_retype_options_orig = opened[2]
	_retype_ref_text = str(opened[3])
	_retype_ref_orig = str(opened[4])
	_sync_retype_dialog()
	retype_dialog.reset_size()  # refit on open: retained size left dead space
	retype_dialog.popup_centered()
	retype_type.grab_focus.call_deferred()

func _sync_retype_dialog() -> void:
	EditorRetype._sync_retype_dialog(retype_dialog,
		retype_type, retype_element, retype_inner,
		retype_rows, TYPE_HINTS,
		Callable(self, "_update_retype_preview"))

func _retype_args() -> Dictionary:
	return EditorRetype._retype_args(table, retype_target,
		retype_type, retype_element, retype_inner,
		retype_fields, retype_options, retype_ref,
		_retype_options_text, _retype_options_orig,
		_retype_ref_text, _retype_ref_orig,
		Callable(self, "_parse_struct_fields"),
		Callable(self, "_inner_type_of"),
		Callable(self, "_struct_fields_of"))

func _retype_result_notes(res: Dictionary) -> String:
	return EditorText._retype_result_notes(res)

func _retype_issues_text(res: Dictionary) -> String:
	return EditorText._retype_issues_text(res)

func _update_retype_preview() -> void:
	EditorRetype._update_retype_preview(table, retype_target,
		retype_preview, retype_dialog,
		Callable(self, "_retype_args"))

func _retype_fail(msg: String) -> void:
	EditorRetype._retype_fail(retype_error, retype_dialog, msg)

func _apply_retype_dialog() -> void:
	EditorRetype._apply_retype_dialog(table, retype_target,
		retype_dialog, retype_type, retype_element,
		retype_inner, _focused_rid,
		Callable(self, "_locked_refuse"),
		Callable(self, "_type_needs_core"),
		Callable(self, "_element_needs_core"),
		Callable(self, "_retype_fail"),
		Callable(self, "_retype_args"),
		Callable(self, "_snapshot"),
		Callable(self, "_discard_snapshot"),
		Callable(self, "_update_retype_preview"),
		Callable(self, "_say"),
		Callable(self, "_focused_row_known"),
		Callable(self, "_queue_focus"),
		Callable(self, "_focus_col_for"),
		Callable(self, "_focus_first_shown"),
		Callable(self, "refresh"),
		Callable(self, "_break_sort_indicator"))

## Schema migration, localization and compare report
## dialogs live in datum_editor_reports.gd (static); these
## same-name wrappers pass the editor state they read.
## The migration target/plan and the compare text stay
## here: the module stores them back through callbacks /
## its return value at the same point they moved inline.
func _build_migration_dialog() -> void:
	var built := EditorReports._build_migration_dialog(self,
		Callable(self, "_dialog_help"),
		Callable(self, "_refresh_migration_dialog"),
		Callable(self, "_on_migration_confirmed"),
		Callable(self, "_restore_lost_focus"))
	migration_dialog = built[0]
	migration_label = built[1]
	migration_lossy_check = built[2]
	migration_invalid_check = built[3]
	migration_rename_box = built[4]

func migration_plan_for(target: Variant,
		options: Dictionary = {}) -> Dictionary:
	return EditorReports.migration_plan_for(table,
		Callable(self, "_commit_focused_door"), target, options)

func _migration_options() -> Dictionary:
	return EditorDialogs._migration_options(migration_lossy_check,
		migration_invalid_check, migration_rename_box)

func apply_migration_to(target: Variant,
		options: Dictionary = {}) -> Dictionary:
	return EditorReports.apply_migration_to(table,
		Callable(self, "_locked_refuse"),
		Callable(self, "migration_plan_for"),
		Callable(self, "_snapshot"),
		Callable(self, "_discard_snapshot"),
		Callable(self, "_discard_if_unchanged"),
		Callable(self, "_log_history"),
		Callable(self, "_migration_summary"),
		Callable(self, "refresh"), Callable(self, "_say"),
		Callable(self, "_sweep_migration_state"),
		target, options)

## The Row Editor property filter is live state keyed by
## column name too: filtering the sheet to "hp" and then
## renaming hp left the panel at 0/N ("No property
## matches 'hp'") while every other name-keyed state
## (sort/filter/cond/export/widths/targets) followed.
## Follow exact name words through a rename, drop a
## deleted column's word (the rest of the query still
## means what it meant: "hp int" -> "int"). Substring
## and type/category words are the user's search, not
## identity, and stay untouched.
func _follow_prop_filter(renames: Dictionary,
		removed: Dictionary) -> void:
	if not row_editor_filter or row_editor_filter.text == "":
		return
	var rename_by_key := {}
	for old_name in renames.keys():
		rename_by_key[EditorText._normalize_search(
			str(old_name))] = str(renames[old_name])
	var removed_keys := {}
	for cn in removed.keys():
		removed_keys[EditorText._normalize_search(str(cn))] = true
	var kept: Array = []
	var changed := false
	for word in row_editor_filter.text.split(" ", false):
		var key := EditorText._normalize_search(word)
		if removed_keys.has(key):
			changed = true
		elif rename_by_key.has(key):
			kept.append(rename_by_key[key])
			changed = true
		else:
			kept.append(word)
	if changed:
		row_editor_filter.text = " ".join(kept)

## Undo/redo twin: the snapshot carries the property
## filter that matched the schema it restores. Restore
## it only when the live filter names a column this
## step took away (undoing a rename: "health" over the
## restored hp) — restoring unconditionally would eat
## a filter typed after the edit being undone.
func _restore_prop_filter(snap_text: String,
		before_names: Dictionary) -> void:
	if not row_editor_filter or not table:
		return
	if row_editor_filter.text == snap_text:
		return
	for word in row_editor_filter.text.split(" ", false):
		var key := EditorText._normalize_search(word)
		for cn in before_names.keys():
			if EditorText._normalize_search(str(cn)) == key \
					and not table.has_column(str(cn)):
				row_editor_filter.text = snap_text
				return

## Follow a migration's renames/removals/retypes through
## every live state keyed by column name, the same sweep
## the rename/delete column doors run: without it the
## refresh pruned a renamed column's filter (view
## silently widened) and sort arrow, a retyped sorted
## column kept its arrow over rows the new type orders
## differently, and the export set, widths and
## stats/fill/retype targets kept naming dead columns.
## Returns a note for the success line.
func _sweep_migration_state(res: Dictionary) -> String:
	var renames := {}
	for r in res.get("renamed_columns", []):
		if r is Dictionary:
			renames[str(r.get("from", ""))] = str(r.get("to", ""))
	var removed := {}
	for r in res.get("removed_columns", []):
		if r is Dictionary:
			removed[str(r.get("name", ""))] = true
	var retyped := {}
	for r in res.get("retyped_columns", []):
		if r is Dictionary:
			retyped[str(r.get("name", ""))] = true
	if renames.is_empty() and removed.is_empty() \
			and retyped.is_empty():
		return ""
	var follow := func(cn: String) -> String:
		return str(renames.get(cn, cn))
	# Sort: follow a rename (rows stay sorted by it), break
	# the claim when the sorted column was retyped (values
	# converted, order under the new type unproven). A
	# removed sorted column is cleared by refresh's prune.
	if _has_sort and not _sort_by_row_id:
		sort_col = follow.call(sort_col)
		if retyped.has(sort_col):
			_break_sort_indicator(sort_col)
	var dropped_filter := 0
	var kept_filter: Array = []
	for c in filter_conditions:
		if c is Dictionary and c.get("row_id") != true:
			var cn := str(c.get("column", ""))
			if removed.has(cn):
				dropped_filter += 1
				continue
			c["column"] = follow.call(cn)
		kept_filter.append(c)
	filter_conditions = kept_filter
	_sync_filter_btn()
	var prefs_changed := false
	for rule in cond_rules:
		if rule is Dictionary:
			rule["column"] = follow.call(str(rule.get("column", "")))
	cond_rules = cond_rules.filter(func(rule): return rule is Dictionary \
		and not removed.has(str(rule.get("column", ""))))
	prefs_changed = true
	var kept_export: Array = []
	for n in _export_columns:
		if not removed.has(str(n)):
			kept_export.append(follow.call(str(n)))
	_export_columns = kept_export
	for old_name in renames.keys():
		if _col_widths.has(old_name):
			_col_widths[renames[old_name]] = _col_widths[old_name]
			_col_widths.erase(old_name)
			prefs_changed = true
	for cn in removed.keys():
		if _col_widths.has(cn):
			_col_widths.erase(cn)
			prefs_changed = true
	if prefs_changed:
		_stash_widths()
		_persist_workspace_prefs()
	stats_col = "" if removed.has(stats_col) else follow.call(stats_col)
	fill_target = "" if removed.has(fill_target) \
		else follow.call(fill_target)
	retype_target = "" if removed.has(retype_target) \
		else follow.call(retype_target)
	_focused_col_name = follow.call(_focused_col_name)
	_follow_prop_filter(renames, removed)
	var note := ""
	if dropped_filter > 0:
		note += " Filter condition%s that no longer fit%s the schema removed — check the filter before bulk edits." % [
			"s" if dropped_filter != 1 else "",
			"" if dropped_filter != 1 else "s"]
	if _category_filter_set and not table.columns.is_empty() \
			and _shown_column_names().is_empty():
		note += " The category filter now hides every column — Esc shows all columns."
	return note

func _migration_summary(plan: Dictionary) -> String:
	return EditorText._migration_summary(plan)

func migration_report_text(plan: Dictionary,
		target_label: String = "") -> String:
	return EditorText.migration_report_text(table, plan, target_label)

func _open_migration_file(p: String) -> void:
	EditorReports._open_migration_file(migration_dialog,
		migration_label, migration_lossy_check,
		migration_invalid_check,
		Callable(self, "_commit_focused_door"),
		Callable(self, "_load_table_file"),
		func() -> String: return _load_table_error,
		Callable(self, "_say"),
		func(t: DatumTable, label: String) -> void:
			_migration_target = t
			_migration_target_label = label,
		Callable(self, "_refresh_migration_dialog"), p,
		migration_rename_box)

func _refresh_migration_dialog() -> void:
	var plan: Variant = EditorReports._refresh_migration_dialog(
		table, _migration_target, _migration_target_label,
		migration_dialog, migration_label, locked,
		Callable(self, "migration_plan_for"),
		Callable(self, "_migration_options"),
		Callable(self, "migration_report_text"),
		Callable(self, "_size_report"),
		Callable(self, "_migration_summary"),
		migration_rename_box,
		Callable(self, "_refresh_migration_dialog"))
	if plan is Dictionary:
		_migration_plan = plan

func _on_migration_confirmed() -> void:
	EditorReports._on_migration_confirmed(_migration_target,
		migration_dialog,
		Callable(self, "apply_migration_to"),
		Callable(self, "_migration_options"),
		Callable(self, "_refresh_migration_dialog"))

func detected_locales() -> Array:
	return EditorReports.detected_locales(table)

func localization_report(locales: Array) -> Dictionary:
	return EditorReports.localization_report(table, locales)

func export_translations(dir_path: String,
		locales: Array) -> Dictionary:
	return EditorReports.export_translations(table,
		Callable(self, "_commit_focused_door"),
		Callable(self, "_log_history"),
		Callable(self, "_say"), dir_path, locales)

func _loc_locales() -> Array:
	return EditorReports._loc_locales(loc_locales)

func _refresh_localization() -> void:
	EditorReports._refresh_localization(loc_dialog,
		loc_locales, loc_report,
		Callable(self, "localization_report"),
		Callable(self, "_size_report"),
		Callable(self, "_scaled"), loc_export_btn)

func _open_localization_dialog() -> void:
	EditorReports._open_localization_dialog(loc_dialog,
		loc_locales, Callable(self, "_commit_focused_door"),
		Callable(self, "detected_locales"),
		Callable(self, "_refresh_localization"))

func _build_localization_dialog() -> void:
	var built := EditorReports._build_localization_dialog(
		self, Callable(self, "_dialog_help"),
		Callable(self, "_btn"),
		Callable(self, "_refresh_localization"),
		Callable(self, "export_translations"),
		Callable(self, "_loc_locales"),
		Callable(self, "localization_report"),
		Callable(self, "_restore_lost_focus"))
	loc_dialog = built[0]
	loc_locales = built[1]
	loc_report = built[2]
	loc_dir_dialog = built[3]
	loc_export_btn = built[4]

func _build_compare_dialog() -> void:
	var built := EditorReports._build_compare_dialog(self,
		Callable(self, "_btn"),
		Callable(self, "_clipboard_ok"),
		func() -> String: return _compare_text,
		Callable(self, "_say"),
		Callable(self, "_restore_lost_focus"))
	compare_dialog = built[0]
	compare_label = built[1]
	compare_copy_btn = built[2]

func compare_with_file(p: String) -> Dictionary:
	return EditorReports.compare_with_file(
		Callable(self, "_commit_focused_door"),
		Callable(self, "_load_table_file"),
		func() -> String: return _load_table_error,
		Callable(self, "_say"),
		Callable(self, "compare_with_table"), p)

func compare_with_table(other: DatumTable,
		label: String = "") -> Dictionary:
	return EditorReports.compare_with_table(table,
		compare_dialog, compare_label, compare_copy_btn,
		Callable(self, "_say"),
		Callable(self, "diff_report_text"),
		Callable(self, "_diff_summary"),
		Callable(self, "_size_report"),
		func(text: String) -> void: _compare_text = text,
		other, label)

## Section keys diff_table may report, in display order. The
## renderer is deliberately generic (unknown keys render too, see
## below) so a core shape tweak degrades to a plainer report
## instead of an empty dialog.
const DIFF_SECTIONS := [
	[["added_rows", "rows_added", "new_rows", "added"], "Added rows"],
	[["removed_rows", "rows_removed", "deleted_rows", "removed"], "Removed rows"],
	[["changed_rows", "rows_changed", "modified_rows", "changed"], "Changed rows"],
	[["added_columns", "columns_added", "new_columns"], "Added columns"],
	[["removed_columns", "columns_removed", "deleted_columns"], "Removed columns"],
	[["retyped_columns"], "Retyped columns"],
	[["modified_columns", "changed_columns", "columns_changed"], "Modified columns"],
	[["schema_diff", "schema_differences", "schema_changes", "schema"], "Schema differences"],
	[["issues", "warnings"], "Issues"],
]

func _diff_section_value(diff: Dictionary, keys: Array) -> Array:
	return EditorText._diff_section_value(diff, keys)

func _diff_entry_count(v: Variant) -> int:
	return EditorText._diff_entry_count(v)

func _diff_summary(diff: Dictionary, other_label: String) -> String:
	return EditorText._diff_summary(diff, other_label)

func diff_report_text(diff: Dictionary, other_label: String) -> String:
	return EditorText.diff_report_text(table, path, diff, other_label)

func _append_diff_section(lines: Array, title: String, v: Variant) -> bool:
	return EditorText._append_diff_section(lines, title, v)

func _diff_value_text(v: Variant, depth: int) -> String:
	return EditorText._diff_value_text(v, depth)

## Extension API (datum_extension.gd, optional module): custom
## validators run with Validate; Analyze actions listed/run
## from the Extension actions action; cell editors replace grid /
## Row Editor cell controls (see _custom_cell). Absent module
## = no-op. The instance is cached: cell creation asks it per
## cell, and every action is static registry state anyway.
func _extension_instance() -> Object:
	if _extension_inst_cache and is_instance_valid(_extension_inst_cache):
		return _extension_inst_cache
	_extension_inst_cache = _module_instance(EXTENSION_MODULE_PATH, null)
	return _extension_inst_cache

func _extension_report() -> String:
	var inst := _extension_instance()
	if not inst or not inst.has_method("run_validators"):
		return ""
	var counts: Variant = inst.call("counts") if inst.has_method("counts") else {}
	if counts is Dictionary and int(counts.get("validators", 0)) == 0:
		return ""
	var res: Variant = inst.call("run_validators", table)
	if not (res is Dictionary):
		return ""
	var lines: Array = ["Extension validators:"]
	for m in res.get("messages", []):
		lines.append("- " + str(m))
	for e in res.get("errors", []):
		lines.append("- ⚠ " + str(e))
	if lines.size() == 1:
		lines.append("- ✓ no issues")
	return "\n".join(lines) + "\n"

func _open_extension_dialog() -> void:
	if _commit_refused(): return
	var inst := _extension_instance()
	var lines: Array = ["Datum extensions (DatumExtensions registry)"]
	if not inst:
		lines.append("datum_extension.gd is not in this build.")
	else:
		var all: Variant = inst.call("list_all") if inst.has_method("list_all") else {}
		var listed := 0
		if all is Dictionary:
			for kind in all:
				for info in all[kind]:
					if info is Dictionary:
						listed += 1
						var detail := str(info.get("description", ""))
						if str(kind) == "cell_editors":
							var match_text := "type %s" % str(info.get("type", "")) \
								if str(info.get("matcher_kind", "")) == "type" \
								else "column predicate"
							detail = "(%s)%s" % [match_text,
								" " + detail if detail != "" else ""]
						lines.append("- %s: %s %s" % [str(kind),
							str(info.get("name", "")), detail])
		if listed == 0:
			lines.append("(none registered — register from code: DatumExtensions.register_validator / register_analyze_action / register_exporter / register_importer / register_cell_editor; see addons/datum/docs/extension-api.md)")
		var vrep := _extension_report()
		if vrep != "":
			lines.append("")
			lines.append(vrep.strip_edges())
		if inst.has_method("run_all_analyze_actions"):
			var acts: Variant = inst.call("run_all_analyze_actions", table)
			if acts is Dictionary:
				for r in acts.get("reports", []):
					if r is Dictionary:
						lines.append("")
						lines.append("[%s] %s" % [str(r.get("name", "")),
							str(r.get("report", r.get("error", "")))])
	_report_text = "\n".join(lines) + "\n"
	validation_label.text = _report_text
	_size_report(validation_label, _report_text)
	if validation_copy_btn:
		validation_copy_btn.text = "Copy report"
		validation_copy_btn.tooltip_text = \
			"Copy the extension report above as text"
	# Show invalid only belongs to the Validation report;
	# in this shared window it toggled the grid view from
	# behind an unrelated dialog.
	if report_invalid_btn: report_invalid_btn.visible = false
	validation_dialog.title = "Extension Actions"
	validation_dialog.reset_size()  # refit: a prior long report must not leave dead space under Close
	validation_dialog.popup_centered()
	validation_label.grab_focus.call_deferred()

func show_validation() -> void:
	if _commit_refused(): return  # a report on the old value would bury the refusal
	# Core report: totals, per-column counts, invalid-row count and
	# every issue numbered, in a selectable/copyable dialog; the
	# status line keeps the one-line verdict.
	var report := table.validation_report()
	_validate_verdict = 1 if report.valid else 0
	_validate_verdict_version = _data_version
	_sync_toolbar_state()
	_report_text = str(report.text)
	var ext := _extension_report()
	if ext != "":
		_report_text += "\n" + ext
	validation_label.text = _report_text
	_size_report(validation_label, _report_text)
	validation_dialog.title = "Validation Report"
	if validation_copy_btn:
		validation_copy_btn.text = "Copy report"
		validation_copy_btn.tooltip_text = \
			"Copy the validation report above as text"
	report_invalid_btn.visible = true
	report_invalid_btn.text = "Show all rows" if invalid_only else "Show invalid only"
	# On a clean table this action filtered to zero rows
	# and read as a broken click; grey it with the
	# verdict. Already in invalid-only view it stays
	# live: it is the way back to all rows.
	var invalid_rows := (report.invalid_rows as Array).size()
	report_invalid_btn.disabled = \
		not invalid_only and invalid_rows == 0
	report_invalid_btn.tooltip_text = \
		"Show every row again (invalid-only view is on)" if invalid_only \
		else "No invalid rows — nothing to filter to" if invalid_rows == 0 \
		else "Close this report and show only the %d invalid %s, landing on the first" % [invalid_rows, _plural(invalid_rows, "row", "rows")]
	validation_dialog.reset_size()  # refit: a prior long report must not leave dead space under Close
	validation_dialog.popup_centered()
	# Report first, not Close: so scroll/copy keys work.
	validation_label.grab_focus.call_deferred()
	_say("✓ Valid — %d %s, %d %s." % [table.rows.size(),
			_plural(table.rows.size(), "row", "rows"),
			table.columns.size(),
			_plural(table.columns.size(), "column", "columns")]
		if report.valid else "⚠ %d %s in %d %s — see the validation report." % [
			int(report.issue_count),
			_plural(int(report.issue_count), "issue", "issues"),
			(report.invalid_rows as Array).size(),
			_plural((report.invalid_rows as Array).size(), "row", "rows")])

## Real plurals in verdicts the user reads ("3 rows",
## never "3 row(s)"), matching the status line.
func _plural(n: int, one: String, many: String) -> String:
	return EditorText.plural(n, one, many)

## Status messages are color-coded so a refusal is not mistaken
## for a success at a glance. A warning buried mid-message
## ("Imported 5 rows. ⚠ Issues: …", paste/export notes) counts
## too — prefix-only coloring showed those as plain successes.
func _say(s: String) -> void:
	# Bound at the door: a long imported id / column /
	# path / pasted query rode whole into the status line,
	# its tooltip and the browser note through whichever
	# caller echoed it. The verdict and its head survive;
	# details live in their dialogs/reports.
	if s.length() > 512:
		s = s.left(511) + "…"
	# Only refusals mirror into the browser: routine status
	# from the table behind it read as stale instructions
	# over the cards.
	if _browser_open and _browser_note \
			and (s.contains("⚠") or s.contains("🔒")):
		_browser_note.text = s
		_browser_note.visible = true
		if _browser_msg_margin:
			_browser_msg_margin.visible = true
	if not status: return  # headless logic tests have no status bar
	status.text = s
	status.tooltip_text = s
	if s.contains("⚠"):
		status.add_theme_color_override("font_color", _warn_color())
	elif s.begins_with("✓"):
		status.add_theme_color_override("font_color",
			_pal().success)
	else:
		status.remove_theme_color_override("font_color")

## Cap a long issue list for the one-line status bar.
func _issues_summary(issues: Array) -> String:
	if issues.is_empty(): return "Valid."
	var shown: Array = issues.slice(0, 3)
	return "⚠ Issues: " + "; ".join(shown) + (" …and %d more (Validate lists all)." % (issues.size() - 3) if issues.size() > 3 else "")

func _update_title() -> void:
	if title_label and table:
		# A never-saved table (the sample, an import, a duplicate)
		# showed no * until first edited, so it read as already on
		# disk; say so in the title, not only in its tooltip.
		# Bounded display copies: an imported long table
		# name / path shaped thousands of chars in the
		# band and its tooltip on every refresh. The real
		# name/path ride in table/path, never this label.
		_title_name_text = _display_id(table.table_name) \
			+ (" *" if dirty else "") \
			+ ("  🔒 Locked" if locked else "")
		_title_full_text = _title_name_text \
			+ ("  —  (not saved yet)" if path.is_empty()
				else "  —  " + (path.left(139) + "…"
					if path.length() > 140 else path))
		title_label.text = _title_full_text
		# The tooltip carries the title even when the
		# band itself sheds the path.
		title_label.tooltip_text = ("%s\n%d rows × %d columns%s%s%s" % [
			_title_full_text,
			table.rows.size(), table.columns.size(),
			"\nSave asks where (.tres, .res or .datum)" if path.is_empty() else "",
			"\nUnsaved changes" if dirty else "",
			"\nDouble-click the name to rename the table"])
	if row_type_label:
		_row_type_full_text = _display_id(_row_type_text())
		row_type_label.text = _row_type_full_text
		row_type_label.tooltip_text = ("%s — the typed row class Edit → Generate Row Class (.gd)… generates; every row follows this schema:\n%s" % [
			_row_type_full_text, _schema_summary()]) if table else ""
	_sync_menus()
	_sync_toolbar_state()
	# A refresh rewrites the full title text; re-shed
	# so a narrow band keeps the name instead of
	# truncating the restored path (cache makes this
	# free when nothing moved).
	_sync_header_title()
## Rows shown by the current view, in stored order: search text AND
## filter conditions AND invalid-only. Per-value search matching
## with early exit; the old str(values_dict) built one huge string
## per row per keystroke.
##
## External edits (Inspector, another plugin, code) must invalidate
## the view caches too, not just edits made through this editor:
## every core mutation emits changed, which bumps the data version.
func _watch_table() -> void:
	if _watched_table == table: return
	if is_instance_valid(_watched_table) and _watched_table.changed.is_connected(_on_table_changed):
		_watched_table.changed.disconnect(_on_table_changed)
	_watched_table = table
	_filtered_key = ""
	if table and not table.changed.is_connected(_on_table_changed):
		table.changed.connect(_on_table_changed)

func _on_table_changed() -> void:
	_data_version += 1

## Row-id filter conditions (minted only while a real "id"
## column shadows the name, where compile_query's "id" means
## the column): the same ops/semantics compile_query gives a
## text column — exact eq, case-sensitive contains, core
## ordering for gt/lt.
func _row_id_matches(r: Dictionary, conditions: Array) -> bool:
	var rid := DatumTable._name_text(r.get("id", ""))
	for c in conditions:
		var op := str(c.get("op", "eq"))
		var value: Variant = c.get("value")
		match op:
			"empty":
				if rid != "": return false
			"not_empty":
				if rid == "": return false
			"contains":
				var needle := DatumTable._name_text(value)
				if needle == "" or not rid.contains(needle):
					return false
			"in", "not_in":
				if not (value is Array): return false
				var hit := false
				for item in value:
					if rid == DatumTable._name_text(item):
						hit = true
						break
				if hit != (op == "in"): return false
			"eq":
				if rid != DatumTable._name_text(value): return false
			"ne":
				if rid == DatumTable._name_text(value): return false
			"gt", "gte", "lt", "lte":
				var cmp := DatumTable._compare_values(rid,
					DatumTable._name_text(value))
				if op == "gt" and cmp <= 0: return false
				if op == "gte" and cmp < 0: return false
				if op == "lt" and cmp >= 0: return false
				if op == "lte" and cmp > 0: return false
			_:
				return false
	return true

func _filtered_rows() -> Array:
	_watch_table()
	# Arabic spelling variants fold on the needle exactly
	# as on the haystack (EditorText._normalize_search).
	var q := EditorText._normalize_search(
		search.text.strip_edges()) if search else ""
	# Cached: toggle_select/_update_pager ask for the count on every
	# checkbox click, and a search scan stringifies every cell of
	# every row. Callers must not mutate the returned array (none do;
	# the unfiltered case already returns table.rows itself).
	var key := "%d|%d|%s|%s|%s|%d|%d|%s|%s|%s|%s|%s" % [table.get_instance_id(), _data_version,
		q, str(filter_conditions), str(invalid_only),
		table.rows.size(), table.columns.size(),
		sort_col if _sort_view_only else "", str(sort_asc),
		str(_has_sort),
		str(_sort_view_only), str(_sort_by_row_id)]
	if key == _filtered_key:
		return _filtered_cache
	var compiled: Array = []
	# Row-id conditions (only minted while a real "id" column
	# shadows the name) cannot go to compile_query: there
	# "id" means the column. They are tested in the scan.
	var core_conditions: Array = []
	var row_id_conditions: Array = []
	for c in filter_conditions:
		if c is Dictionary and c.get("row_id") == true:
			row_id_conditions.append(c)
		else:
			core_conditions.append(c)
	if not core_conditions.is_empty():
		var probe := table.compile_query(core_conditions)
		# refresh() prunes conditions the schema edit made
		# uncompilable; a compile failure reaching here means
		# the schema changed under the view without a refresh.
		# Show no rows rather than every row: falling back to
		# no condition left bulk/select-shown scope covering
		# the whole table under a "matching filter" label.
		if not probe.ok:
			return []
		compiled = probe.compiled
	var invalid := _invalid_set() if invalid_only else {}
	if q == "" and compiled.is_empty() and row_id_conditions.is_empty() \
			and not invalid_only:
		_filtered_key = key
		_filtered_cache = _view_sorted(table.rows)
		return _filtered_cache
	# Search column names + missing-cell defaults once per scan:
	# per row they re-read the schema Dictionary and re-coerced
	# every missing cell's default (the shared default is only
	# read by the matcher, never mutated).
	var search_names: Array = []
	var search_defaults: Array = []
	var search_words := Helpers.search_words(q)
	if q != "":
		for c in table.columns:
			if c is Dictionary:
				search_names.append(str(c.get("name", "")))
				search_defaults.append(DatumTable._default_view(c))
	# Per-row search haystacks, cached on data version +
	# shape + schema names: the first search on a big
	# table builds them (one scan), later keystrokes are
	# contains() over ready text instead of re-walking
	# every cell. Any core edit bumps the data version
	# via the changed signal, so stale text cannot match.
	var haystacks: Array = []
	if q != "":
		var hkey := "%d|%d|%d|%s" % [table.get_instance_id(),
			_data_version, table.rows.size(),
			"\n".join(search_names)]
		if hkey != _haystack_key:
			_haystack_key = hkey
			_haystacks = []
			for r in table.rows:
				_haystacks.append(EditorText._search_haystack(
					r, search_names, search_defaults)
					if r is Dictionary else "")
		haystacks = _haystacks
	var out: Array = []
	for ri in table.rows.size():
		var r = table.rows[ri]
		if not (r is Dictionary): continue
		if invalid_only and not invalid.has(str(r.get("id", ""))): continue
		if not compiled.is_empty() and not table.row_matches_query(r, compiled): continue
		if not row_id_conditions.is_empty() \
				and not _row_id_matches(r, row_id_conditions): continue
		if q != "":
			var hay: String = haystacks[ri]
			var matched := true
			for word in search_words:
				if not hay.contains(str(word)):
					matched = false
					break
			if not matched: continue
		out.append(r)
	_filtered_key = key
	_filtered_cache = _view_sorted(out)
	return _filtered_cache

func _value_matches_search(v: Variant, q: String, depth: int = 0) -> bool:
	return EditorText._value_matches_search(v, q, depth)

func _row_matches_search(r: Dictionary, words: Array,
		names: Array, defaults: Array) -> bool:
	return EditorText._row_matches_search(r, words, names, defaults)

func _page_count(filtered: int) -> int:
	return EditorPager._page_count(self, filtered)

func _reserve_count_width(btn: Button, sample: String,
		exact: bool = false) -> void:
	EditorPager._reserve_count_width(self, btn, sample, exact)

func _rescue_footer_focus(btn: Button) -> void:
	EditorPager._rescue_footer_focus(self, btn)

func _rescue_hidden_focus(btn: Button) -> void:
	EditorPager._rescue_hidden_focus(self, btn)

func _focus_fallback() -> void:
	EditorPager._focus_fallback(self)

func _update_pager(filtered: int) -> void:
	EditorPager._update_pager(self, filtered)

func _column_position(cn: String) -> int:
	return EditorText._column_position(table, cn)

## Grid focus column for a column name (0 = id / no such column).
func _focus_col_for(cn: String) -> int:
	var pos := _column_position(cn)
	return pos + 1 if pos >= 0 else 0

## Grid context menus live in datum_editor_grid_menus.gd
## (static, host-passed); these wrappers keep the
## editor's names.
func _slim_header_btn(b: BaseButton) -> void:
	EditorGridMenus._slim_header_btn(self, b)

func _column_menu(cn: String) -> MenuButton:
	return EditorGridMenus._column_menu(self, cn)

func duplicate_column(cn: String) -> void:
	EditorGridMenus.duplicate_column(self, cn)

func _row_menu(rid: String, known_pos: int = -2) -> MenuButton:
	return EditorGridMenus._row_menu(self, rid, known_pos)

## Row Editor (Unreal's signature panel): the focused row as a
## details sheet under the grid — name | editor per property,
## full array editors included — while the grid stays compact.
## It shows the pending-focus row, else the focused row, else
## the first selected, else the first shown. Rebuilds are gated
## on the row id (plus refresh), so focusing or editing inside
## the panel never frees the control being edited; counterpart
## values sync in place (see _sync_counterparts).
## Rebalance the filter spacers so the filter box sits at
## the Row Editor bar's true center. One exact step: shift
## the measured center error from the right spacer to the
## left (their sum is unchanged, so nothing else moves).
## Narrow bars where a spacer would go negative just get
## as close as the fixed groups allow.
var _center_filter_queued: bool = false

## Row Editor panel lives in datum_editor_row_editor.gd
## (static, host-passed); these wrappers keep the
## editor's names.
func _queue_center_row_editor_filter() -> void:
	EditorRowEditor._queue_center_row_editor_filter(self)

func _center_row_editor_filter_deferred() -> void:
	_center_filter_queued = false
	_center_row_editor_filter()

func _center_row_editor_filter() -> void:
	EditorRowEditor._center_row_editor_filter(self)

func _build_row_editor(parent: Control = null) -> void:
	EditorRowEditor._build_row_editor(self, parent)

func _row_editor_target() -> Array:
	return EditorRowEditor._row_editor_target(self)

## Empty table (no rows at all): the sheet has nothing to
## show, so it auto-collapses. Rows hidden by search/filter
## do NOT auto-collapse — the panel jumping while typing in
## search would be worse than the empty sheet, and a row
## still exists to come back to.
func _row_editor_auto_collapsed() -> bool:
	return table != null and table.rows.is_empty() \
		and not _row_editor_auto_override

## Effective collapse: the user's manual toggle OR the
## empty-table auto-collapse.
func _row_editor_is_collapsed() -> bool:
	return _row_editor_collapsed or _row_editor_auto_collapsed()

func _sync_row_editor(force: bool = false) -> void:
	EditorRowEditor._sync_row_editor(self, force)

func _sync_row_editor_hidden_note(has: bool, rid: String,
		collapsed: bool) -> void:
	EditorRowEditor._sync_row_editor_hidden_note(self, has, rid, collapsed)

func _rebuild_row_editor(has: bool, rid: String) -> void:
	EditorRowEditor._rebuild_row_editor(self, has, rid)

func _reset_row_editor_scroll() -> void:
	EditorRowEditor._reset_row_editor_scroll(self)

func _row_editor_band(index: int, invalid: bool,
		outlier: bool = false, cond_role: String = "") -> PanelContainer:
	return EditorRowEditor._row_editor_band(self, index, invalid, outlier, cond_role)

func _row_editor_property(index: int, name: String, type_label: String,
		editor: Control, invalid: bool, tooltip: String,
		outlier: bool = false, cond_role: String = "",
		reset_rid: String = "", reset_col: String = "") -> PanelContainer:
	return EditorRowEditor._row_editor_property(self, index,
		name, type_label, editor, invalid, tooltip, outlier,
		cond_role, reset_rid, reset_col)

func _apply_row_editor_filter() -> void:
	EditorRowEditor._apply_row_editor_filter(self)

func _clear_row_editor_filter() -> void:
	EditorRowEditor._clear_row_editor_filter(self)

func _focus_row_editor_filter() -> void:
	EditorRowEditor._focus_row_editor_filter(self)

func _focus_first_filtered_property() -> void:
	EditorRowEditor._focus_first_filtered_property(self)

## Above this many rows the Row Editor dropdown holds only
## the current row at rest and populates on open: holding
## 10k-20k popup items (and re-reading/comparing them on
## every sync, incl. every checkbox toggle) was the toggle
## cost on big tables. Small tables stay fully populated.
const PICK_LAZY_ROWS := 500

func _populate_row_editor_pick() -> void:
	EditorRowEditor._populate_row_editor_pick(self)

func _sync_row_editor_pick() -> void:
	EditorRowEditor._sync_row_editor_pick(self)

func _sync_row_editor_nav() -> void:
	EditorRowEditor._sync_row_editor_nav(self)

func _step_row_editor(dir: int) -> bool:
	return EditorRowEditor._step_row_editor(self, dir)

func _select_row_in_editor(rid: String, col: int = 0) -> bool:
	return EditorRowEditor._select_row_in_editor(self, rid, col)

func _field_is_default(rid: String, col: Dictionary) -> bool:
	return EditorText._field_is_default(table, rid, col)

func _row_is_all_defaults(rid: String) -> bool:
	return EditorRowEditor._row_is_all_defaults(self, rid)

func _reset_field_to_default(rid: String, cn: String) -> bool:
	return EditorRowEditor._reset_field_to_default(self, rid, cn)

func _reset_row_to_defaults(rid: String) -> bool:
	return EditorRowEditor._reset_row_to_defaults(self, rid)

func _wire_panel_control(ctrl: Control, rid: String, col: int,
		col_name: String) -> void:
	EditorRowEditor._wire_panel_control(self, ctrl, rid, col, col_name)

func _panel_key(ctrl: Control, event: InputEventKey) -> void:
	EditorRowEditor._panel_key(self, ctrl, event)

func _focus_panel_index(at: int) -> void:
	EditorRowEditor._focus_panel_index(self, at)

func _ensure_panel_visible(ctrl: Control) -> void:
	EditorRowEditor._ensure_panel_visible(self, ctrl)

func _focus_panel_cell(col: int) -> void:
	EditorRowEditor._focus_panel_cell(self, col)

func _focus_panel_array(rid: String, col: int, element: int) -> void:
	EditorRowEditor._focus_panel_array(self, rid, col, element)

func _id_editor(rid: String, boxed: bool = false) -> LineEdit:
	return EditorRowEditor._id_editor(self, rid, boxed)

func _ops_column_width(page_text: String) -> float:
	return EditorRowEditor._ops_column_width(self, page_text)

func refresh() -> void:
	# Where the focused cell sat on the page being rebuilt:
	# if this rebuild hides its row (rename/edit out of the
	# search or filter), the landing neighbour is the row
	# that takes this place, not the first shown row. The
	# tracked line survives a rename that already updated
	# _focused_rid, so scan for it before the id lookup.
	_prev_focus_local_row = -1
	var prev_ctrl: Control = _focused_line \
		if _focused_line and is_instance_valid(_focused_line) else null
	if prev_ctrl == null and is_inside_tree():
		var owner := get_viewport().gui_get_focus_owner()
		if owner and grid and grid.is_ancestor_of(owner):
			prev_ctrl = owner
	if prev_ctrl:
		for r in _focus_cells.size():
			for c in _focus_cells[r]:
				if c is Control and (c == prev_ctrl \
						or (c as Control).is_ancestor_of(prev_ctrl)):
					_prev_focus_local_row = r
					break
			if _prev_focus_local_row >= 0:
				break
	if _browser_open and not _browser_explicit \
			and table != _browser_table_ref:
		_show_editor()
	# Every refresh already applies the current search text, so a
	# pending debounce timer is redundant — and harmful: it fired
	# after + Row / sort / page clicks, resetting to page 1 and
	# dropping the focus the action had just placed.
	if search_timer: search_timer.stop()
	# Rebuilding frees the cell editors; commit typed-but-uncommitted
	# text first or it vanishes (see _commit_focused). A refused
	# commit refreshes recursively — its original-text guard makes
	# the inner commit a no-op, so this just rebuilds twice.
	# Table swaps are safe: _reset_state nulls _focused_line before
	# the new table is assigned, so nothing writes across tables.
	_commit_focused()
	if not grid: return
	# Selection must not outlive its rows (undo, rename, delete):
	# a stale count in the status bar would promise a bulk delete
	# of rows that no longer exist.
	if not selected.is_empty():
		for rid in selected.keys():
			if not table.has_row(str(rid)): selected.erase(rid)
	# The Shift+click anchor is row identity too: deleting
	# the anchor row (or undoing its add) left it armed, so
	# a later row reusing the id silently became the anchor
	# and Shift+click selected a range from a row the user
	# never anchored. Undo carries the anchor in its
	# snapshot, so undoing the delete restores it.
	if _has_select_anchor and not table.has_row(_select_anchor):
		_select_anchor = ""
		_has_select_anchor = false
	_update_title()
	_ref_cache.clear()
	_prune_filter()
	_prune_cond_rules()
	if _has_sort and not _sort_by_row_id \
			and not table.has_column(sort_col):
		# Sorted column deleted (or its add undone). A row-id
		# sort needs no column; a real "id" column sort dies
		# with the column instead of silently becoming a
		# row-id claim over rows it never ordered.
		sort_col = ""
		_has_sort = false
		_sort_by_row_id = false
	if _focused_row_known() and _focused_col >= 1:
		# Focused column identity is (index, name); schema
		# edits under a filter-hidden focused row updated
		# neither (the queued landing never ran), so the
		# pair went stale: deleting the last column left a
		# ghost name Alt+arrows refused as "No such column",
		# and moving/duplicating a column left the index
		# pointing at a different column than the name.
		# Heal here, where every door rebuilds. A pair that
		# already agrees stays (duplicate-name columns keep
		# the exact copy clicked); a surviving name wins
		# over the index; a vanished name keeps the position
		# (renamed outside this screen, or deleted: land on
		# the neighbour now there, clamped at the end). An
		# existing empty-name column is kept: has_column("")
		# is true for it.
		var at: Variant = table.columns[_focused_col - 1] \
			if _focused_col <= table.columns.size() else null
		if at is Dictionary \
				and str(at.get("name", "")) == _focused_col_name:
			pass
		elif table.has_column(_focused_col_name):
			_focused_col = _focus_col_for(_focused_col_name)
		elif table.columns.is_empty():
			_focused_col = 0
			_focused_col_name = ""
		else:
			var pos := clampi(_focused_col - 1, 0,
				table.columns.size() - 1)
			var near: Variant = table.columns[pos]
			if near is Dictionary:
				_focused_col = pos + 1
				_focused_col_name = str(near.get("name", ""))
	_sync_filter_btn()
	_focused_line = null  # grid rebuild frees the old cell editors
	_focused_custom = null
	# Predicates re-run once per column on refresh (not per cell);
	# a registry change between refreshes also invalidates via
	# the generation key in _custom_candidates.
	_custom_candidate_cache.clear()
	var rows := _filtered_rows()
	page = clampi(page, 0, _page_count(rows.size()) - 1)
	var start := page * page_size
	var page_rows := rows.slice(start, start + page_size)
	# Build the new grid detached and swap it in: adding thousands of
	# controls to the in-tree grid relayouts on every add, and removing
	# them one by one does the same. One swap = one layout pass.
	var old_grid := grid
	var scroll_v := scroll.scroll_vertical if scroll else 0
	var scroll_h := scroll.scroll_horizontal if scroll else 0
	grid = _new_grid()
	# Category filter hides columns from the grid (focus indexes
	# still count every schema column; hidden cells are nulls).
	var visible_col_count := 0
	for c in table.columns:
		if not (c is Dictionary) or _column_visible(c):
			visible_col_count += 1
	# id + visible data + ops + sheet extension (see
	# _sheet_extension: leftover width stays sheet).
	grid.columns = visible_col_count + 2
	_focus_cells = []
	_row_menus = {}
	_col_menus = {}
	_col_header_panels = {}
	_grid_header_panels = []
	_id_panels = []
	_row_local = {}
	_row_panels = {}
	_cell_panels = {}
	var id_btn := Button.new(); id_btn.flat = false
	_slim_header_btn(id_btn)
	id_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	id_btn.focus_mode = Control.FOCUS_NONE  # like column headers: Tab stays in cells
	id_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	id_btn.text = "id (Row Name)" + ((" ↑" if sort_asc else " ↓") if _has_sort and sort_col == "id" and _sort_by_row_id else "")
	id_btn.add_theme_font_size_override("font_size", _ui_font_size())
	id_btn.add_theme_color_override("font_color", _pal().text)
	id_btn.add_theme_color_override("font_hover_color", _pal().text)
	id_btn.tooltip_text = "Row id — the key code looks rows up by (Datum.row(path, \"sword\")). Click a row's id to rename it; click here to sort by id. The id column stays pinned while scrolling sideways (Edit → Freeze id column)." + _sort_state_hint("id", true)
	id_btn.pressed.connect(func(): sort_by("id"))
	id_btn.size_flags_horizontal = SIZE_EXPAND_FILL
	id_btn.clip_text = true  # a dragged-narrow id column truncates
	id_btn.custom_minimum_size.y = _scaled(
		15.0 if compact_rows else 20.0)
	# One-line header (Unreal-shaped): name first,
	# muted type beside it on the same line, sort arrow in
	# the name text. The two-line name-over-type band cost
	# a full extra text line over every table.
	var id_titles := HBoxContainer.new()
	id_titles.add_theme_constant_override("separation",
		_scaled_int(6.0))
	id_titles.size_flags_horizontal = SIZE_EXPAND_FILL
	id_titles.size_flags_vertical = SIZE_SHRINK_CENTER
	id_btn.size_flags_horizontal = SIZE_SHRINK_BEGIN
	var id_font := id_btn.get_theme_font("font")
	if id_font:
		id_btn.custom_minimum_size.x = ceilf(
			id_font.get_string_size(id_btn.text,
				HORIZONTAL_ALIGNMENT_LEFT, -1,
				id_btn.get_theme_font_size("font_size")).x) \
			+ _scaled(4.0)
	id_titles.add_child(id_btn)
	# No muted "key" beside it: measured, it pushed the
	# ops column off the pane edge at docked width; the
	# tooltip and Row Editor already name it the key.
	var id_spacer := Control.new()
	id_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	id_spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	id_titles.add_child(id_spacer)
	var id_head := HBoxContainer.new()
	id_head.add_theme_constant_override("separation", _scaled_int(2.0))
	id_head.add_child(id_titles)
	# Excel-style: the id column resizes by its header
	# edge too (long ids clipped at a fixed 132px).
	id_head.add_child(_col_resize_grip(ID_WIDTH_KEY))
	var id_header_panel := _wrap(id_head, 0, false, "",
		ID_WIDTH_KEY, 132)
	id_header_panel.set_meta("datum_id", true)
	_wire_header_edge(id_header_panel, ID_WIDTH_KEY)
	_col_header_panels[ID_WIDTH_KEY] = id_header_panel
	_grid_header_panels.append(id_header_panel)
	_id_panels.append(id_header_panel)
	grid.add_child(id_header_panel)
	for c in table.columns:
		# A hand-edited/corrupt .tres must open (Validate explains it),
		# not script-error mid-refresh and wedge the grid swap.
		if not (c is Dictionary):
			var bad := Label.new(); bad.text = "(invalid column)"
			bad.tooltip_text = "Column entry is not an object — Validate lists it."
			grid.add_child(_wrap(bad, 0, true, "Column entry is not an object"))
			continue
		if not _column_visible(c):
			continue
		var cn := str(c.get("name", ""))
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", _scaled_int(2.0))
		# One-line header: name prominent, type muted beside
		# it, menu chevron at the right edge on hover only.
		var titles := HBoxContainer.new()
		titles.add_theme_constant_override("separation",
			_scaled_int(4.0))
		titles.size_flags_horizontal = SIZE_EXPAND_FILL
		titles.size_flags_vertical = SIZE_SHRINK_CENTER
		var l := Button.new(); l.flat = false; l.focus_mode = Control.FOCUS_NONE
		_slim_header_btn(l)
		# Flat text that sorts on click: the hand cursor is the
		# only affordance until hover recolors it.
		l.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		l.alignment = HORIZONTAL_ALIGNMENT_LEFT
		# Expand (type label lands right of the name): a
		# clip_text button at SHRINK_BEGIN reported a
		# two-letter minimum and clipped every header name.
		# Shrink to the measured name so the type sits
		# beside it (Unreal header), not stranded at the
		# column's right edge by an expanding name button;
		# the spacer after the type absorbs the slack.
		l.size_flags_horizontal = SIZE_SHRINK_BEGIN
		l.clip_text = true  # dragged-narrow columns truncate the name
		l.custom_minimum_size.y = _scaled(
			15.0 if compact_rows else 20.0)
		l.add_theme_color_override("font_color", _pal().text)
		l.add_theme_color_override("font_hover_color", _pal().text)
		var type_label: String = _type_label(c)
		var alias := column_display_name(c)
		l.text = (alias if alias != "" else _column_label(cn)) + ((" ↑" if sort_asc else " ↓") if _has_sort and sort_col == cn and not _sort_by_row_id else "")
		# Locked, the same click is a view sort — the tooltip
		# must not promise a stored reorder Undo would revert.
		l.tooltip_text = ("%s : %s%s\nClick to sort by this column (%s). Right-click for column actions.%s%s" % [
			_column_label(cn), type_label, _constraint_hint(c),
			"view order only while locked; click again for descending, a third time for stored order" if locked else "reorders the stored rows; Undo reverts",
			"\n* = required: every row must have a value." if DatumTable._flag(c, "required") else "",
			"\nDisplay alias '%s' — code, CSV/JSON and generated code keep using '%s'." % [alias, cn] if alias != "" else ""]) + _sort_state_hint(cn)
		l.pressed.connect(func(): sort_by(cn, 0, true))
		# Spreadsheet muscle memory: right-clicking a column
		# header opens its actions, same popup as the ▾ button.
		var header_menu := func(): return _col_menus.get(cn)
		l.gui_input.connect(func(event):
			if event is InputEventMouseButton and event.pressed \
					and event.button_index == MOUSE_BUTTON_RIGHT:
				var mb: MenuButton = header_menu.call()
				if mb and is_instance_valid(mb):
					l.accept_event()
					_popup_menu_at(mb, event.global_position))
		var cat := str(c.get("category", "")).strip_edges()
		var type_l := _muted_label((cn + " • " if alias != "" else "")
			+ (cat + " • " if cat != "" else "")
			+ type_label
			+ (" *" if DatumTable._flag(c, "required") else ""), 11)
		type_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		type_l.clip_text = true
		type_l.size_flags_vertical = SIZE_SHRINK_CENTER
		# Reserve the type's measured width (the spacer
		# after it would otherwise starve it to two
		# letters); the name cap below keeps name+type
		# inside the column floor.
		var type_font := type_l.get_theme_font("font")
		if type_font:
			type_l.custom_minimum_size.x = ceilf(
				type_font.get_string_size(type_l.text,
					HORIZONTAL_ALIGNMENT_LEFT, -1,
					type_l.get_theme_font_size("font_size")).x) \
				+ _scaled(6.0)
		type_l.size_flags_horizontal = SIZE_SHRINK_BEGIN
		var name_font := l.get_theme_font("font")
		if name_font:
			# Capped by the column floor: name+type mins
			# summing past it widened every column and
			# pushed the ops column off the pane edge. The
			# reserve is the type's real measured width
			# plus chevron/separations, not a fixed 76px:
			# the fixed reserve clipped the sort arrow off
			# short-type columns (damage/int showed no ↑
			# while sorted), so the one header state that
			# must be visible was the one that vanished.
			l.custom_minimum_size.x = minf(ceilf(
				name_font.get_string_size(l.text,
					HORIZONTAL_ALIGNMENT_LEFT, -1,
					l.get_theme_font_size("font_size")).x)
				+ _scaled(4.0),
				maxf(_col_min_width(c)
					- type_l.custom_minimum_size.x
					- _scaled(34.0),
					_scaled(36.0)))
		titles.add_child(l)
		titles.add_child(type_l)
		var head_spacer := Control.new()
		head_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		head_spacer.size_flags_horizontal = SIZE_EXPAND_FILL
		titles.add_child(head_spacer)
		h.add_child(titles)
		var col_menu := _column_menu(cn)
		_col_menus[cn] = col_menu
		col_menu.size_flags_vertical = SIZE_SHRINK_CENTER
		h.add_child(col_menu)
		h.add_child(_col_resize_grip(cn))
		var header_panel := _wrap(h, 0, false, "", cn,
			_col_min_width(c))
		_col_header_panels[cn] = header_panel
		_grid_header_panels.append(header_panel)
		_wire_header_edge(header_panel, cn)
		_wire_col_context(header_panel, cn)
		# Chevron at rest is noise on every column (Unreal
		# shows it on hover): fade it in while the header is
		# hovered or its menu is open. Alpha, not visible,
		# so the header never reflows; the button keeps its
		# rect, tooltip and click at rest.
		col_menu.modulate.a = 0.0
		col_menu.set_meta("datum_chevron_reveal", true)
		_wire_chevron_reveal(header_panel, col_menu)
		grid.add_child(header_panel)
	# Ops header: select/deselect the whole visible page.
	var sel_all := CheckBox.new()
	var page_selected := 0
	for r in page_rows:
		if r is Dictionary and selected.has(str(r.get("id", ""))): page_selected += 1
	# No tristate in Godot CheckBox: a partial page reads as plain
	# unchecked, so spell the count out instead. "Page", not "All":
	# beside the pager's "Select shown (N)" an "All" checkbox read
	# as selecting every matching row, but it only toggles this page.
	# "sel" matters: bare "Page (2/7)" read as page 2 of 7.
	sel_all.text = "Page" if page_selected == 0 or page_selected == page_rows.size() \
		else "Page (%d/%d)" % [page_selected, page_rows.size()]
	sel_all.focus_mode = Control.FOCUS_NONE
	sel_all.add_theme_font_size_override("font_size",
		_ui_font_size() - 1)
	sel_all.tooltip_text = \
		"Deselect all %d %s on this page (selection on other pages is kept)" % [page_rows.size(), _plural(page_rows.size(), "row", "rows")] \
		if not page_rows.is_empty() and page_selected == page_rows.size() else \
		"%d of %d %s on this page selected — click to select the whole page (Select shown / Ctrl+A selects all matching the search/filter)" % [page_selected, page_rows.size(), _plural(page_rows.size(), "row", "rows")] \
		if page_selected > 0 else \
		"Select all %d %s on this page only (Select shown / Ctrl+A selects all matching the search/filter)" % [page_rows.size(), _plural(page_rows.size(), "row", "rows")]
	sel_all.button_pressed = not page_rows.is_empty() and page_selected == page_rows.size()
	# Empty page: nothing to select (the in-place sync in
	# datum_editor_dialogs carries the same rule; this build
	# path writes the tooltip itself, so it must too).
	sel_all.disabled = page_rows.is_empty()
	if page_rows.is_empty():
		sel_all.tooltip_text = \
			"No rows on this page — clear the search/filter, or + Add Row"
	# A fixed 124px ops column would truncate
	# "Page (1/3 sel)" to "Page (1/3 se…" at 1600px (and worse
	# narrow, where the grid scrolls but the header would
	# still clip). Measure the checkbox as themed — text, box
	# icon and panel padding — and give the whole ops column
	# that width; "Page" alone keeps the 124 floor so the row
	# menu/checkbox column does not jitter.
	# Reserve the widest partial-selection text this page can
	# show: checking the first row would otherwise widen the
	# ops column (checkbox/menu shifted, scrollbar could
	# appear).
	var ops_sample := "Page (%d/%d)" % [
		maxi(page_rows.size() - 1, 0), page_rows.size()] \
		if page_rows.size() > 1 else sel_all.text
	var ops_w := _ops_column_width(ops_sample)
	_page_sel_all = sel_all
	_page_row_count = page_rows.size()
	_page_row_ids = _filtered_ids(page_rows)
	sel_all.toggled.connect(func(on):
		if _commit_refused():
			_sync_page_checkbox()  # put the box back; ids were not read
			return
		for r in page_rows:
			if not (r is Dictionary): continue
			if on: selected[str(r.get("id", ""))] = true
			else: selected.erase(str(r.get("id", "")))
		_sync_selection_ui())
	# Same unsaved-dot slot the row ops carry, so the
	# header checkbox sits exactly over the row
	# checkboxes instead of one dot-width left of them.
	var ops_head_box := HBoxContainer.new()
	ops_head_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	ops_head_box.add_theme_constant_override("separation",
		_scaled_int(2.0))
	var head_dot := _unsaved_dot()
	# The same dot the rows carry, beside Page: lit while
	# any row differs from the last save, so the mark is
	# explained where it is first noticed instead of
	# appearing unexplained next to the header. The
	# tooltip names it; _sync_unsaved_markers keeps it
	# current after edits and saves.
	head_dot.mouse_filter = Control.MOUSE_FILTER_STOP
	_page_dot = head_dot
	ops_head_box.add_child(head_dot)
	_sync_page_dot(_unsaved_row_ids())
	ops_head_box.add_child(sel_all)
	var ops_head := _wrap(ops_head_box, 0, false, "", "", ops_w)
	ops_head.size_flags_stretch_ratio = 10.0
	# Page/ops absorbs leftover width live during a
	# column drag (see _apply_col_width_live): without
	# this it was pinned at its press-time width and an
	# empty band opened right of Page until release.
	ops_head.set_meta("datum_sheet_ext", true)
	_grid_header_panels.append(ops_head)
	grid.add_child(ops_head)
	# Duplicate map over all rows, once per build (cached per
	# data version); only shown-page cells get panels, but a
	# duplicate on another page still tints the shown cell.
	var dup_cells := _duplicate_cells()
	var outlier_cells := _outlier_cells()
	var unsaved_rows := _unsaved_row_ids()
	# Row menus populate on open and read their position
	# then, so no rid -> position walk per rebuild (the
	# last page of a big table paid a full-table scan).
	var row_index := start
	for r in page_rows:
		row_index += 1
		if not (r is Dictionary):
			var bad_id_panel := _wrap(_guidance_label("(invalid row)"), row_index, true,
				"Row entry is not an object — Validate lists it.", "", 132)
			bad_id_panel.set_meta("datum_id", true)
			_id_panels.append(bad_id_panel)
			grid.add_child(bad_id_panel)
			for _ci in visible_col_count:
				grid.add_child(_wrap(Label.new(), row_index, true))
			var bad_ops := _wrap(Label.new(), row_index, true, "", "", ops_w)
			bad_ops.size_flags_stretch_ratio = 10.0
			bad_ops.set_meta("datum_sheet_ext", true)
			grid.add_child(bad_ops)
			_focus_cells.append([null])
			continue
		var rid := str(r.get("id", ""))
		var focus_row: Array = []
		var panels: Array = []
		var id_edit := _id_editor(rid)
		_apply_locked_to(id_edit)
		var local_row := _focus_cells.size()
		_row_local[rid] = local_row
		# Enter moves down like every other cell (typing a list of
		# ids); the rename's own pending-focus is queued first, so
		# the deferred move-down wins.
		_wire_nav(id_edit, local_row, 0, true)
		_track_focus(id_edit, rid, 0, "")
		focus_row.append(id_edit)
		var id_panel := _wrap(id_edit, row_index, false, "", ID_WIDTH_KEY, 132, rid, "", true)
		id_panel.set_meta("datum_id", true)
		_id_panels.append(id_panel)
		panels.append(id_panel)
		grid.add_child(id_panel)
		var col_index := 0
		for c in table.columns:
			col_index += 1
			if not (c is Dictionary):
				focus_row.append(null)
				grid.add_child(_wrap(Label.new(), row_index, true))
				continue
			if not _column_visible(c):
				focus_row.append(null)
				continue
			var cn := str(c.get("name", ""))
			# Missing cell displays the coerced default get_row
			# reads; raw null showed blank / "⚠ <null>" / unchecked
			# for a cell whose value is the default (duplicate
			# column, hand-edited .tres).
			var v = DatumTable._cell_view(r, c)
			var res := DatumTable.coerce(v, c)
			var issue: String = str(res.error) if not res.ok else DatumTable.cell_issue(c, res.value)
			var dup_tip := str((dup_cells.get(cn, {}) as Dictionary).get(rid, ""))
			var outlier_tip := str((outlier_cells.get(cn, {}) as Dictionary).get(rid, ""))
			var cond := _cond_for(cn, v)
			var cond_role := str(cond.get("role", "")) if not cond.is_empty() else ""
			var ctrl := _cell(rid, c, v)
			_apply_locked_to(ctrl)
			# Every focusable control in the cell (text, dropdown, checkbox,
			# color, resource pick, array elements) gets the same keyboard
			# flow; arrows on a checkbox would otherwise spatial-focus-jump
			# to a pager button.
			var focusables: Array = []
			_collect_focusable(ctrl, focusables)
			for fc in focusables:
				_wire_nav(fc, local_row, col_index, fc is LineEdit)
			# Every cell type is focusable in the map (dropdown, checkbox,
			# color, resource pick, first array element): pending-focus for
			# a refused enum/array edit would otherwise land on the nearest
			# text cell to the left instead.
			focus_row.append(focusables[0] if not focusables.is_empty() else null)
			_track_focus_tree(ctrl, rid, col_index, cn)
			var panel := _wrap(ctrl, row_index, issue != "" or dup_tip != "",
				issue, cn, _col_min_width(c), rid,
				_cell_tip(issue, dup_tip, outlier_tip,
					"Conditional formatting: " + _cond_rule_text(cond)
					if not cond.is_empty() else "",
					_long_value_tip(c, v)),
				true, false, outlier_tip != "", cond_role)
			panels.append(panel)
			_cell_panels[rid + "\n" + cn] = panel
			grid.add_child(panel)
		_focus_cells.append(focus_row)
		# Slim ops column: select checkbox + row menu only.
		# Insert lives in the row menu (and Ctrl+Shift+Enter).
		var ops := HBoxContainer.new()
		# Left-aligned under the Page header checkbox: centered
		# in the expanding ops band, the checkbox/menu drifted
		# to the pane edge (chevron half-clipped) on wide panes.
		ops.alignment = BoxContainer.ALIGNMENT_BEGIN
		ops.add_theme_constant_override("separation", _scaled_int(2.0))
		# Unsaved-row dot: changed/new since the last save.
		# Accent from the editor theme, like every other mark.
		var dot := _unsaved_dot()
		# Reserve the dot's slot always (alpha, not visible):
		# showing/hiding it shifted the checkbox and row menu
		# sideways on the first edit and again on save.
		var is_unsaved := unsaved_rows.has(rid)
		dot.self_modulate.a = 1.0 if is_unsaved else 0.0
		dot.tooltip_text = "Unsaved changes in row '%s' (Ctrl+S saves; File → Revert unsaved changes discards)" % _display_id(rid) \
			if is_unsaved else ""
		ops.add_child(dot)
		var sel := CheckBox.new(); sel.focus_mode = Control.FOCUS_NONE
		sel.tooltip_text = "Select row '%s' for Bulk / Duplicate / Remove / Copy TSV (Shift+click selects a range; Shift+Space toggles the focused row, Shift+Up/Down extends)" % _display_id(rid)
		sel.button_pressed = selected.has(rid)
		sel.toggled.connect(func(on):
			if Input.is_key_pressed(KEY_SHIFT) and _has_select_anchor:
				select_range(rid, on)
			else:
				toggle_select(rid, on))
		ops.add_child(sel)
		var row_menu := _row_menu(rid)
		_row_menus[rid] = row_menu
		# Same rule as the header chevron: row menu shows on
		# ops hover, on the focused row, or while open.
		var row_focused: bool = _has_focused_row \
			and _focused_rid == rid
		row_menu.modulate.a = 1.0 if row_focused else 0.0
		row_menu.set_meta("datum_chevron_reveal", true)
		ops.add_child(row_menu)
		var ops_panel := _wrap(ops, row_index, false, "", "", ops_w, rid, "", true)
		ops_panel.size_flags_stretch_ratio = 10.0
		ops_panel.set_meta("datum_sheet_ext", true)
		# Right-click here opens the row actions (same popup
		# as the ▾ button / Shift+F10). Data cells keep their
		# own right-click (text cut/copy/paste), so the ops
		# column is the row menu's mouse action.
		ops_panel.tooltip_text = \
			"Right-click for row actions (duplicate, move, delete…) — right-clicking a cell in the row does the same. Click the empty area (or press Esc) to deselect the row"
		ops_panel.gui_input.connect(func(event):
			if event is InputEventMouseButton and event.pressed \
					and event.button_index == MOUSE_BUTTON_RIGHT:
				var mb: MenuButton = _row_menus.get(rid)
				if mb and is_instance_valid(mb):
					ops_panel.accept_event()
					_popup_menu_at(mb, event.global_position)
			elif event is InputEventMouseButton and event.pressed \
					and event.button_index == MOUSE_BUTTON_LEFT:
				# Click-away that always exists: the ops
				# column stretches to the pane edge, so
				# its empty area is outside-the-rows space
				# even when data rows fill the whole pane
				# (the checkbox/menu keep their own clicks).
				ops_panel.accept_event()
				_clear_grid_focus())
		_wire_chevron_reveal(ops_panel, row_menu, rid)
		panels.append(ops_panel)
		_row_panels[rid] = panels
		for panel in panels:
			_wire_hover(panel, rid)
			if panel != ops_panel:
				_wire_row_context(panel, rid)
		grid.add_child(ops_panel)
	# A hovered row that left the page (search/page/delete)
	# must not tint a same-id row on a later page unhovered.
	if _has_hover_row and not _row_panels.has(_hover_rid):
		_hover_rid = ""
		_has_hover_row = false
	_empty_state = {}
	if not table.columns.is_empty() and visible_col_count == 0 \
			and _category_filter_set:
		# Every data column hidden: name the cause and the
		# way out centered in the pane, not pinned top-left.
		_empty_state = {"kind": "category",
			"label": "Category filter hides every data column (%s)." % (
				"'" + EditorText._cap_summary(category_filter, 80) + "'" \
				if category_filter != "" \
				else "uncategorized columns"),
			"cta": "Show all columns (Esc)",
			"tip": "Clear the category filter and show every column again (Esc does the same)",
			"action": func(): set_category_filter("", false)}
	if table.columns.is_empty():
		var col_box := VBoxContainer.new()
		col_box.add_theme_constant_override("separation",
			_scaled_int(6.0))
		col_box.add_child(_guidance_label("No columns yet."))
		var col_actions := HBoxContainer.new()
		col_actions.add_theme_constant_override("separation",
			_scaled_int(8.0))
		var add_col := _cta_btn("+ Add Column",
			func(): _open_col_dialog(),
			"Define the first column (name, type, required, rules) (Ctrl+Alt+Enter)")
		add_col.size_flags_horizontal = SIZE_SHRINK_BEGIN
		add_col.disabled = locked
		if locked:
			add_col.tooltip_text = \
				"Workspace is locked — unlock to add columns"
		col_actions.add_child(add_col)
		col_box.add_child(col_actions)
		grid.add_child(_guidance_panel(col_box, 1))
		var guide_fill := _wrap(Label.new(), 1, false)
		guide_fill.size_flags_stretch_ratio = 10.0
		guide_fill.set_meta("datum_sheet_ext", true)
		grid.add_child(guide_fill)
	if page_rows.is_empty() and _empty_state.is_empty():
		if rows.is_empty() and table.rows.size() > 0:
			_empty_state = {"kind": "nomatch",
				"label": "No rows match the current view (%s)." % _view_desc(),
				"cta": "Clear search/filter",
				"tip": "Show every row again",
				"action": func():
					_clear_view_filters(); page = 0
					_focus_first_shown(0); refresh()}
		elif not table.columns.is_empty():
			_empty_state = {"kind": "rows",
				"label": "No rows yet.",
				"cta": "+ Add Row",
				"tip": "Workspace is locked — unlock to add rows" if locked \
					else "Add the first row and edit its id (Ctrl+Enter)",
				"disabled": locked,
				"action": add_row}
		# No columns + no rows: the guidance above already says it.
	_sync_empty_overlay()
	_wire_filler_redraw()
	_refreshing = true
	if grid_box:
		grid_box.remove_child(old_grid)
		grid_box.add_child(grid)
		grid_box.move_child(grid, 0)
		_sync_grid_filler(maxi(page_rows.size(), 1))
	if scroll:
		scroll.scroll_vertical = scroll_v
		scroll.scroll_horizontal = scroll_h
	grid.resized.connect(_apply_frozen_id)
	grid.sort_children.connect(_on_grid_sorted)
	_apply_frozen_id.call_deferred()
	old_grid.queue_free()
	_refreshing = false
	_update_pager(rows.size())
	_shown_filtered_ids = _filtered_ids(rows)
	if _stats_expanded:
		_update_stats_footer()
	else:
		_sync_stats_footer()
	# Row Editor rebuilds with the grid (schema/values may have
	# changed under it); pending focus below lands back in the
	# panel when the action originated there, grid otherwise.
	_sync_row_editor(true)
	# Land focus where the last action left the user (new row's id,
	# moved row) instead of dropping it on a toolbar button.
	var had_pending := _pending_focus_set \
		or not _pending_focus_pos.is_empty()
	if _pending_focus_set:
		var target := _pending_focus_rid
		var col := _pending_focus_col
		var element := _pending_focus_element
		var in_panel := _pending_focus_panel
		var preserve := _pending_focus_preserve
		var pos: Array = _pending_focus_pos.duplicate()
		_pending_focus_rid = ""
		_pending_focus_set = false
		_pending_focus_pos = []
		_pending_focus_element = -1
		_pending_focus_panel = false
		_pending_focus_preserve = false
		# The queued row may be gone by rebuild time: preserving panel focus
		# across Delete row / Redo of a delete would queue the deleted id,
		# no landing would match, and _focused_rid would stay a ghost —
		# Shift+Space, Duplicate and F2 would then refuse "No such row"
		# while the Row Editor showed a different row. Land on the neighbour
		# at the preserved shown position (next row, or previous at the
		# end), else the Row Editor's fallback row, else clear focus. A row
		# that exists but this rebuild hid (rename or edit out of the
		# search/filter, a sort moving it to another page) would otherwise
		# keep only the focused id: the rebuild would free its cell, no
		# branch would grab anything, and Down/arrows would be dead over the
		# rows still shown. It lands below like a deleted row.
		if table and not table.has_row(target):
			var fallback := ""
			var have_fallback := false
			if not pos.is_empty() and not _page_row_ids.is_empty():
				fallback = str(_page_row_ids[clampi(
					int(pos[0]), 0, _page_row_ids.size() - 1)])
				have_fallback = true
			else:
				var fb: Array = _row_editor_target()
				if bool(fb[0]):
					fallback = str(fb[1])
					have_fallback = true
			if not have_fallback:
				_focused_rid = ""
				_has_focused_row = false
			elif in_panel and _row_editor_has \
					and _row_editor_rid == fallback:
				if preserve:
					_focus_panel_cell_preserving_scroll \
						.call_deferred(col)
				else:
					_focus_panel_cell.call_deferred(col)
			elif _row_local.has(fallback):
				if preserve:
					_focus_cell_preserving_scroll.call_deferred(
						int(_row_local[fallback]), col)
				else:
					_focus_cell.call_deferred(
						int(_row_local[fallback]), col)
			else:
				_focused_rid = fallback
				_has_focused_row = true
		elif in_panel and _row_editor_has and _row_editor_rid == target:
			if element >= 0:
				if preserve:
					_focus_array_element_preserving_scroll \
						.call_deferred(target, col, element, true)
				else:
					_focus_array_element.call_deferred(
						target, col, element, true)
			elif preserve:
				_focus_panel_cell_preserving_scroll \
					.call_deferred(col)
			else:
				_focus_panel_cell.call_deferred(col)
		elif _row_local.has(target):
			if element >= 0:
				if preserve:
					_focus_array_element_preserving_scroll \
						.call_deferred(target, col, element)
				else:
					_focus_array_element.call_deferred(
						target, col, element)
			elif preserve:
				_focus_cell_preserving_scroll.call_deferred(
					int(_row_local[target]), col)
			else:
				_focus_cell.call_deferred(int(_row_local[target]), col)
		elif _shown_filtered_ids.has(target) and not preserve:
			# Explicit landing (rename, fill, bulk) on a row
			# the view shows on another page — a sort moved
			# it there. Follow it, as move/add already do by
			# hand, instead of dropping focus on this page.
			page = _shown_filtered_ids.find(target) \
				/ maxi(page_size, 1)
			_queue_focus(target, col, in_panel)
			_pending_focus_element = element
			refresh.call_deferred()
		elif not _page_row_ids.is_empty():
			# The view hides the target (search/filter/
			# invalid-only), or a preserve-restore whose row
			# moved to another page: land on the neighbour
			# at the place the focused cell held, same
			# column. No shown rows at all falls through to
			# the empty-state rescue, keeping the hidden id
			# so clearing the view returns to it.
			var at := int(pos[0]) if not pos.is_empty() \
				else _prev_focus_local_row
			var local := clampi(at, 0, _page_row_ids.size() - 1) \
				if at >= 0 else 0
			if preserve:
				_focus_cell_preserving_scroll.call_deferred(local, col)
			else:
				_focus_cell.call_deferred(local, col)
	elif not _pending_focus_pos.is_empty():
		# Page change from inside a cell: land on the same local
		# row/column of the new page instead of dropping focus.
		# _focus_cell clears this when the deferred call runs.
		if _focus_cells.is_empty():
			_pending_focus_pos = []
			_pending_focus_preserve = false
		elif _pending_focus_preserve:
			_pending_focus_preserve = false
			_focus_cell_preserving_scroll.call_deferred(
				clampi(int(_pending_focus_pos[0]), 0, _focus_cells.size() - 1),
				int(_pending_focus_pos[1]))
		else:
			_focus_cell.call_deferred(
				clampi(int(_pending_focus_pos[0]), 0, _focus_cells.size() - 1),
				int(_pending_focus_pos[1]))
	# Same ghost, doors that never queued a landing (cut,
	# merge/reload replacing rows under the focus): a
	# focused id the table no longer has must not survive
	# a rebuild. Land on the Row Editor fallback row at
	# the same column, or clear when there is none.
	if table and _has_focused_row and not table.rows.is_empty() \
			and not table.has_row(_focused_rid):
		var fb2: Array = _row_editor_target()
		if not bool(fb2[0]):
			_focused_rid = ""
			_has_focused_row = false
		elif _focus_in_panel and _row_editor_has \
				and _row_editor_rid == str(fb2[1]):
			_focus_panel_cell_preserving_scroll \
				.call_deferred(_focused_col)
		elif _row_local.has(str(fb2[1])):
			_focus_cell_preserving_scroll.call_deferred(
				int(_row_local[str(fb2[1])]), _focused_col)
		else:
			_focused_rid = str(fb2[1])
			_has_focused_row = true
	# Doors that never queued a landing and hid/moved the
	# focused row (locked view sort resetting the page,
	# undo after the row had left the view): the rebuild
	# freed the focused cell and keyboard focus fell to
	# nothing over rows still shown. Land back on the
	# focused row when it is here (or in the panel), else
	# the neighbour at its old place — only when a cell
	# actually held focus before the rebuild, never
	# stealing from search, a dialog, the browser, or a
	# deliberate click-away.
	if not had_pending and table and _focused_row_known() \
			and table.has_row(_focused_rid) \
			and (_prev_focus_local_row >= 0 or _focus_in_panel) \
			and is_visible_in_tree() and not _browser_open \
			and not _any_dialog_open() \
			and get_viewport().gui_get_focus_owner() == null:
		if _focus_in_panel and _row_editor_has \
				and _row_editor_rid == _focused_rid:
			_focus_panel_cell_preserving_scroll \
				.call_deferred(_focused_col)
		elif _row_local.has(_focused_rid):
			_focus_cell_preserving_scroll.call_deferred(
				int(_row_local[_focused_rid]), _focused_col)
		elif not _page_row_ids.is_empty():
			_focus_cell_preserving_scroll.call_deferred(
				clampi(_prev_focus_local_row, 0,
					_page_row_ids.size() - 1) \
					if _prev_focus_local_row >= 0 else 0,
				_focused_col)
	# Empty sheet: deleting the last rows (or Clear all)
	# freed the focused cell / disabled the toolbar button
	# that held focus, leaving keyboard focus nowhere and a
	# stale focused-row id behind. Land on the empty
	# state's action instead — but never steal focus from
	# the search box or a dialog that still holds it.
	if table and table.rows.is_empty():
		_focused_rid = ""
		_has_focused_row = false
	if _focus_cells.is_empty() and _empty_overlay \
			and _empty_overlay.visible and not _browser_open \
			and _empty_add_btn and is_instance_valid(_empty_add_btn) \
			and not _empty_add_btn.disabled \
			and is_inside_tree() \
			and get_viewport().gui_get_focus_owner() == null:
		_empty_add_btn.grab_focus.call_deferred()

func _collect_focusable(ctrl: Control, out: Array) -> void:
	# Locally hidden subtrees are not focus landings: the Row
	# Editor property filter hides bands in place, and Enter/
	# Up/Down walked straight into the hidden properties.
	# Local visible only, never is_visible_in_tree: detached
	# controls being built/wired are visible and must collect.
	if not ctrl.visible:
		return
	if ctrl.focus_mode != Control.FOCUS_NONE and not (ctrl is Container):
		out.append(ctrl)
	for child in ctrl.get_children():
		if child is Control:
			_collect_focusable(child, out)

func _first_focusable(ctrl: Control) -> Control:
	var found: Array = []
	_collect_focusable(ctrl, found)
	return found[0] if not found.is_empty() else null

func _collect_line_edits(ctrl: Control, out: Array) -> void:
	if ctrl is LineEdit:
		out.append(ctrl)
	for child in ctrl.get_children():
		if child is Control:
			_collect_line_edits(child, out)

## Focus an array after a rebuild. The full element editor
## lives in the Row Editor: a panel-origin op (+ Add / move
## / remove there) lands back on the element it acted on,
## while a grid-origin op lands on the grid's one-line
## summary.
func _focus_array_element(rid: String, col: int, element: int,
		in_panel: bool = false) -> void:
	_pending_focus_pos = []
	if in_panel:
		_focus_panel_array(rid, col, element)
		return
	if _row_local.has(rid):
		_focus_cell(int(_row_local[rid]), col)

## Track focus for a cell control and any focusable children
## (array element editors, resource pick buttons).
func _track_focus_tree(ctrl: Control, rid: String, col: int, col_name: String,
		in_panel: bool = false) -> void:
	if ctrl.focus_mode != Control.FOCUS_NONE:
		_track_focus(ctrl, rid, col, col_name, in_panel)
	for child in ctrl.get_children():
		if child is Control:
			_track_focus_tree(child, rid, col, col_name, in_panel)

## After a row move, keep it on screen if it crossed a page boundary.
func _follow_row(rid: String) -> void:
	var rows := _filtered_rows()
	for i in rows.size():
		if rows[i] is Dictionary and str(rows[i].get("id", "")) == rid:
			page = i / page_size
			return

## Column width drag (header grips and edge presses,
## drag input, press-time panel cache/pins, live width
## application, grid-sort re-fit, width cycle) lives in
## datum_editor_col_drag.gd (static); these wrappers pass
## the drag state and panels it reads. _col_drag is
## reassigned on press/release, so the grip/edge
## closures and the input handler reach it through
## get/set callables; the sort re-entrancy guard too.
func _col_resize_grip(cn: String) -> VSeparator:
	return EditorColDrag._col_resize_grip(cn, ID_WIDTH_KEY,
		Callable(self, "_scaled"),
		func(): return _col_drag,
		Callable(self, "_set_grip_highlight"),
		Callable(self, "_col_grip_input"))

func _set_grip_highlight(grip: Control, on: bool) -> void:
	EditorColDrag._set_grip_highlight(grip, on,
		Callable(self, "_pal"),
		Callable(self, "_scaled_int"))

func _header_grip(panel: Control) -> Control:
	return EditorColDrag._header_grip(panel)

func _wire_header_edge(panel: PanelContainer, cn: String) -> void:
	EditorColDrag._wire_header_edge(panel, cn,
		Callable(self, "_scaled"),
		func(): return _col_drag,
		Callable(self, "_col_grip_input"))

func _col_grip_input(cn: String, grip: Control,
		event: InputEvent) -> void:
	EditorColDrag._col_grip_input(cn, grip, event,
		ID_WIDTH_KEY,
		func(): return _col_drag,
		func(drag: Dictionary): _col_drag = drag,
		_col_widths, _col_header_panels, grid_filler,
		_drag_line,
		Callable(self, "_cache_col_drag_panels"),
		Callable(self, "_set_grip_highlight"),
		Callable(self, "_stash_widths"),
		Callable(self, "_say"),
		Callable(self, "_preserve_focus"),
		Callable(self, "refresh"),
		Callable(self, "_apply_col_width_live"))

func _cache_col_drag_panels(cn: String) -> void:
	EditorColDrag._cache_col_drag_panels(cn, ID_WIDTH_KEY,
		_col_drag, _id_panels, _cell_panels,
		_col_header_panels, grid, _col_widths)

func _pin_panel_width(panel: Control, w: float) -> void:
	EditorColDrag._pin_panel_width(panel, w)

func _restore_col_drag_pins() -> void:
	EditorColDrag._restore_col_drag_pins(_col_drag)

func _on_grid_sorted() -> void:
	# A sort resets the header panels to row 0; re-pin in
	# the same frame's deferred pass, or the header jumps
	# up and only the next scroll tick brings it back.
	_apply_sticky_header.call_deferred()
	EditorColDrag._on_grid_sorted(_col_drag_applying,
		freeze_id, scroll, _id_panels, _col_drag,
		_col_header_panels,
		Callable(self, "_apply_col_width_live"),
		Callable(self, "_apply_frozen_id"))

func _apply_col_width_live(cn: String, w: float) -> void:
	EditorColDrag._apply_col_width_live(cn, w,
		func(): return _col_drag_applying,
		func(v: bool): _col_drag_applying = v,
		Callable(self, "_apply_col_width_live_inner"))

func _apply_col_width_live_inner(cn: String, w: float) -> void:
	EditorColDrag._apply_col_width_live_inner(cn, w,
		_col_header_panels, _col_drag, ID_WIDTH_KEY,
		_id_panels, _cell_panels, _col_widths, grid,
		grid_filler, Callable(self, "_apply_frozen_id"),
		_drag_line, Callable(self, "_pal"))

func _fit_col_panel(panel: Control, x: float, w: float) -> void:
	EditorColDrag._fit_col_panel(panel, x, w, grid)

func _sort_panel_inner(panel: Control) -> void:
	EditorColDrag._sort_panel_inner(panel)

func _clear_drag_line() -> void:
	EditorColDrag._clear_drag_line(grid_filler, _drag_line)

func _cycle_col_width(cn: String) -> void:
	if _commit_refused(): return
	EditorColDrag._cycle_col_width(cn, _col_widths,
		Callable(self, "_stash_widths"),
		Callable(self, "_say"),
		Callable(self, "_preserve_focus"),
		Callable(self, "refresh"))


## Cell keyboard navigation lives in
## datum_editor_keyboard.gd (static, host-passed); these
## wrappers keep the editor's names.

func _wire_cancel(le: LineEdit, original: Array) -> void:
	EditorKeyboard._wire_cancel(self, le, original)

func _wire_nav(ctrl: Control, row: int, col: int, enter_moves: bool) -> void:
	EditorKeyboard._wire_nav(self, ctrl, row, col, enter_moves)

func _cell_key(ctrl: Control, event: InputEventKey, row: int, col: int) -> bool:
	return EditorKeyboard._cell_key(self, ctrl, event, row, col)

func _last_visible_col() -> int:
	return EditorKeyboard._last_visible_col(self)

func _row_has_focusable(row: int) -> bool:
	return EditorKeyboard._row_has_focusable(self, row)

func _focus_cell(row: int, col: int, dir: int = 0) -> void:
	EditorKeyboard._focus_cell(self, row, col, dir)

## Grid cell chrome lives in datum_editor_cell_style.gd
## (static, host-passed); these wrappers keep the
## editor's names.

func _header(t: String) -> void:
	EditorCellStyle._header(self, t)

func _col_min_width(c: Dictionary) -> float:
	return EditorCellStyle._col_min_width(self, c)

func _stylebox_for(kind: String) -> StyleBoxFlat:
	return EditorCellStyle._stylebox_for(self, kind)

func _cell_kind(invalid: bool, rid_known: bool, rid: String,
		base: String, outlier: bool = false,
		cond_role: String = "") -> String:
	return EditorCellStyle._cell_kind(self, invalid,
		rid_known, rid, base, outlier, cond_role)

func _set_hover_row(rid: String, has: bool = true) -> void:
	EditorCellStyle._set_hover_row(self, rid, has)

func _wire_hover(ctrl: Control, rid: String) -> void:
	EditorCellStyle._wire_hover(self, ctrl, rid)

func _refresh_row_style(rid: String) -> void:
	EditorCellStyle._refresh_row_style(self, rid)

func _refresh_cell_style(rid: String, cn: String) -> void:
	EditorCellStyle._refresh_cell_style(self, rid, cn)

func _apply_cell_style(rid: String, cn: String,
		dup: Dictionary) -> void:
	EditorCellStyle._apply_cell_style(self, rid, cn, dup)

func _compact_cell_heights(ctrl: Control) -> void:
	EditorCellStyle._compact_cell_heights(self, ctrl)

func _guidance_panel(box: Control,
		row_index: int) -> PanelContainer:
	return EditorCellStyle._guidance_panel(self, box,
		row_index)

func _sheet_extension(row_index: int) -> PanelContainer:
	return EditorCellStyle._sheet_extension(self, row_index)

func _wrap(ctrl: Control, row_index: int, invalid: bool, issue: String = "", col_name: String = "", min_w: float = 0, rid: String = "", tooltip_override: String = "", rid_known: bool = false, fixed_w: bool = false, outlier: bool = false, cond_role: String = "") -> PanelContainer:
	return EditorCellStyle._wrap(self, ctrl, row_index,
		invalid, issue, col_name, min_w, rid,
		tooltip_override, rid_known, fixed_w, outlier,
		cond_role)

## Row-id rename lives in datum_editor_rename.gd
## (static, host-passed); these wrappers keep the
## editor's names.

func _rename_row(old_id: String, new_id: String,
		from_dialog: bool = false) -> String:
	return EditorRename._rename_row(self, old_id, new_id, from_dialog)

func _rename_refused(msg: String, old_id: String,
		from_dialog: bool) -> String:
	return EditorRename._rename_refused(self, msg, old_id, from_dialog)

func _plain_rename_row(old_id: String, new_id: String,
		note: String, from_dialog: bool) -> String:
	return EditorRename._plain_rename_row(self, old_id, new_id, note, from_dialog)

func _follow_renamed_row(old_id: String, new_id: String) -> void:
	EditorRename._follow_renamed_row(self, old_id, new_id)

static func _is_ref_column(c: Dictionary) -> bool:
	return EditorRename._is_ref_column(c)

func _ref_cells_hold(t: DatumTable, old_id: String) -> bool:
	return EditorRename._ref_cells_hold(self, t, old_id)

static func _coerced_holds(value: Variant, is_array: bool,
		old_id: String) -> bool:
	return EditorRename._coerced_holds(value, is_array, old_id)

func _table_points_here(t: DatumTable, self_key: String,
		self_uid: String = "") -> bool:
	return EditorRename._table_points_here(self, t, self_key, self_uid)

static func _contents_equal(a: DatumTable, b: DatumTable) -> bool:
	return EditorRename._contents_equal(a, b)

func _scan_referrers() -> Dictionary:
	return EditorRename._scan_referrers(self)

func _preview_copy(t: DatumTable) -> DatumTable:
	return EditorRename._preview_copy(self, t)

func _preview_rename(old_id: String, new_id: String,
		referrers: Array) -> Dictionary:
	return EditorRename._preview_rename(self, old_id, new_id, referrers)

func _rename_refs_plan(old_id: String, new_id: String) -> Dictionary:
	return EditorRename._rename_refs_plan(self, old_id, new_id)

func _rename_refs_text(plan: Dictionary) -> String:
	return EditorRename._rename_refs_text(self, plan)

func _show_rename_refs_dialog(plan: Dictionary) -> void:
	EditorRename._show_rename_refs_dialog(self, plan)

func _on_rename_refs_canceled() -> void:
	EditorRename._on_rename_refs_canceled(self)

func _on_rename_refs_only() -> void:
	EditorRename._on_rename_refs_only(self)

func _rename_refs_abort(msg: String) -> void:
	EditorRename._rename_refs_abort(self, msg)

func _on_rename_refs_confirmed() -> void:
	EditorRename._on_rename_refs_confirmed(self)

## --- Custom cell editors (extension API) ---
## The implementation lives in datum_editor_custom.gd (static);
## these same-name wrappers pass the editor state it reads
## and the editor actions it calls back into, and store back
## the scalar state it returns, so call sites are unchanged.
## A registered editor replaces the built-in control in both
## surfaces for whole-column cells; commit/cancel/pull and
## failure isolation are documented in the module.

func _say_custom_failure(error: String) -> void:
	EditorCustom._say_custom_failure(_custom_failure_said,
		Callable(self, "_say"), error)

func _report_custom_errors(errors: Array) -> void:
	EditorCustom._report_custom_errors(_custom_failure_said,
		Callable(self, "_say"), errors)

func _custom_candidates(c: Dictionary) -> Dictionary:
	var res := EditorCustom._custom_candidates(
		Callable(self, "_extension_instance"),
		_custom_candidate_cache, _custom_generation_seen,
		_custom_any, c)
	_custom_generation_seen = int(res[1])
	_custom_any = bool(res[2])
	return res[0]

func _custom_cell(rid: String, c: Dictionary, value: Variant,
		in_panel: bool) -> Control:
	var res := EditorCustom._custom_cell(table, locked,
		_custom_failure_said, _custom_candidate_cache,
		_custom_generation_seen, _custom_any,
		Callable(self, "_say"),
		Callable(self, "_extension_instance"),
		Callable(self, "_collect_focusable"),
		Callable(self, "_handle_escape"),
		Callable(self, "_commit_custom_cell"),
		Callable(self, "_cancel_custom_cell"),
		Callable(self, "_commit_custom_pull"),
		Callable(self, "_custom_focus_exited"),
		rid, c, value, in_panel)
	_custom_generation_seen = int(res[1])
	_custom_any = bool(res[2])
	return res[0]

func _wire_custom_cell(root: Control, rid: String,
		c: Dictionary, editor_name: String, in_panel: bool,
		holder: Array, holder_name: Array,
		table_ref: DatumTable) -> void:
	EditorCustom._wire_custom_cell(
		Callable(self, "_collect_focusable"),
		Callable(self, "_handle_escape"),
		Callable(self, "_commit_custom_cell"),
		Callable(self, "_cancel_custom_cell"),
		Callable(self, "_commit_custom_pull"),
		Callable(self, "_custom_focus_exited"),
		root, rid, c, editor_name, in_panel,
		holder, holder_name, table_ref)

func _custom_focus_exited(root_ref: WeakRef) -> void:
	var owner := get_viewport().gui_get_focus_owner() \
		if is_inside_tree() else null
	EditorCustom._custom_focus_exited(owner,
		Callable(self, "_commit_custom_pull"), root_ref)

func _custom_root_of(ctrl: Control) -> Control:
	return EditorCustom._custom_root_of(ctrl)

func _custom_pull_value(root: Control) -> Array:
	return EditorCustom._custom_pull_value(root)

func _custom_is_dirty(root: Control) -> bool:
	return EditorCustom._custom_is_dirty(root)

func _commit_custom_pull(root: Control,
		from_enter: bool = false) -> bool:
	var res := EditorCustom._commit_custom_pull(table,
		Callable(self, "_say"),
		Callable(self, "_commit_custom_cell"),
		root, from_enter)
	if bool(res[1]):
		_nav_suppressed = true
	return bool(res[0])

func _custom_holder_root(holder: Array) -> Array:
	return EditorCustom._custom_holder_root(holder)

## The set_cell_value re-entry guard the custom module
## raises while syncing a control (see _commit_custom_cell).
func _set_custom_syncing(on: bool) -> void:
	_custom_syncing = on

func _commit_custom_cell(holder: Array, holder_name: Array,
		table_ref: DatumTable, rid: String, cn: String,
		value: Variant) -> bool:
	return EditorCustom._commit_custom_cell(table,
		Callable(self, "_say"),
		Callable(self, "_locked_refuse"),
		Callable(self, "_clear_cell_error"),
		Callable(self, "_set_cell"), _custom_syncing,
		Callable(self, "_set_custom_syncing"),
		holder, holder_name, table_ref, rid, cn, value)

func _cancel_custom_cell(holder: Array, holder_name: Array,
		table_ref: DatumTable, rid: String, cn: String,
		explicit: bool) -> bool:
	return EditorCustom._cancel_custom_cell(table,
		Callable(self, "_say"),
		Callable(self, "_preserve_focus"),
		Callable(self, "refresh"),
		Callable(self, "_set_custom_syncing"),
		holder, holder_name, table_ref, rid, cn, explicit)

func _cell(rid: String, c: Dictionary, value: Variant,
		in_panel: bool = false) -> Control:
	var cn := str(c.get("name", ""))
	# A registered custom cell editor wins over every built-in
	# shape (scalar, array summary, composite) in both surfaces;
	# decline/failure inside _custom_cell falls back here.
	var custom := _custom_cell(rid, c, value, in_panel)
	if custom != null:
		return custom
	if _is_composite(c):
		# Nested/struct/curve/gradient: grid one-line summary,
		# Row Editor the full editor (curve/gradient via dialog).
		return _composite_cell(rid, c, value) if in_panel \
			else _array_summary(rid, c, value)
	if str(c.get("type", "string")) == "array":
		# Grid: one-line summary (rows stay ~30px however many
		# elements); Row Editor: the full element editor.
		var arr_ctrl := _array_cell(rid, c, value) if in_panel \
			else _array_summary(rid, c, value)
		_wire_resource_drop(arr_ctrl, rid, c, value)
		return arr_ctrl
	var scalar := _scalar_cell(rid, c, value, func(v, key): _set_cell(rid, cn, v, key), -1, in_panel)
	_wire_resource_drop(scalar, rid, c, value)
	return scalar

## Drag & drop for resource cells (texture/scene/resource and
## arrays of them): drop files from the FileSystem dock or a
## resource from the Inspector onto the cell, drag a filled
## cell out to another cell. Judged by DatumResourceWorkflow,
## the same rules validate() applies; a refused drop says why
## in the status line and changes nothing. Wired on the cell
## control and every descendant, since children cover the cell.
func _wire_resource_drop(ctrl: Control, rid: String,
		c: Dictionary, value: Variant) -> void:
	if DatumResourceWorkflow.expected_kind(c) == "":
		return
	var cn := str(c.get("name", ""))
	var targets: Array = [ctrl]
	var stack: Array = [ctrl]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for child in n.get_children():
			if child is Control:
				targets.append(child)
				stack.append(child)
	for t in targets:
		(t as Control).set_drag_forwarding(
			func(_at): return DatumResourceWorkflow \
				.drag_data_for_value(value),
			func(_at, data): return not locked \
				and DatumResourceWorkflow.can_drop(data, c),
			func(_at, data): _drop_resource_on_cell(rid, cn, c, data))

func _drop_resource_on_cell(rid: String, cn: String,
		c: Dictionary, data: Variant) -> void:
	if locked:
		_locked_refuse("dropping on %s.%s" % [rid, cn])
		return
	var res := DatumResourceWorkflow.cell_value_from_drag(data, c)
	if not bool(res.ok) and str(res.value) == "" \
			and not (res.value is Array \
				and not (res.value as Array).is_empty()):
		_say("⚠ %s.%s: %s" % [rid, cn, str(res.error)])
		return
	var new_value = res.value
	if DatumResourceWorkflow.is_array_column(c) \
			and new_value is Array:
		# Dropping on an array cell adds to it, like dropping
		# scenes into an array in the Inspector.
		var merged: Array = []
		var row := table.get_row(rid)
		if row != null and row.get(cn) is Array:
			merged = (row.get(cn) as Array).duplicate()
		for v in new_value:
			if v not in merged:
				merged.append(v)
		new_value = merged
	if _set_cell(rid, cn, new_value):
		_say("Dropped %s on %s.%s%s" % [
			DatumTable.value_to_text(res.value).left(60),
			rid, cn,
			" (%s)" % str(res.error) if str(res.error) != "" else ""])
		_preserve_focus()
		refresh()

func _array_summary_text(c: Dictionary, value: Variant) -> String:
	return EditorText._array_summary_text(c, value)

func _array_summary(rid: String, c: Dictionary, value: Variant) -> Button:
	var cn := str(c.get("name", ""))
	var b := Button.new()
	b.text = _array_summary_text(c, value)
	# Reads as a text cell but jumps to the Row Editor on
	# click — the hand cursor says so before the tooltip.
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.custom_minimum_size = Vector2(_scaled(40.0), _scaled(26.0))
	b.set_meta("datum_array_summary", cn)
	if b.text == "(empty)":
		b.add_theme_color_override("font_color", _pal().faint)
		b.add_theme_color_override("font_hover_color", _pal().muted)
	var count: int = (value as Array).size() if value is Array else 0
	var count_text := "%d %s" % [count, _plural(count, "item", "items")]
	match str(c.get("type", "")):
		"struct":
			count_text = "%d %s" % [_struct_fields_of(c).size(), _plural(_struct_fields_of(c).size(), "field", "fields")]
		"curve":
			count_text = "%d %s" % [_curve_points_of(value).size(), _plural(_curve_points_of(value).size(), "point", "points")]
		"gradient":
			count_text = "%d %s" % [_gradient_stops_of(value).size(), _plural(_gradient_stops_of(value).size(), "stop", "stops")]
		_:
			if _is_nested_array(c):
				count_text = "%d %s" % [count, _plural(count, "list", "lists")]
	b.tooltip_text = "%s : %s%s — %s: %s\nClick or Enter edits it in the Row Editor below." % [
		cn, _type_label(c), _constraint_hint(c), count_text, b.text]
	b.pressed.connect(func(): _open_row_editor_array(rid, cn))
	return b

## Summary click/Enter: show this row in the Row Editor (expanding
## it if collapsed) and land in its array editor.
func _open_row_editor_array(rid: String, cn: String) -> void:
	if _commit_refused(): return
	_focused_rid = rid
	_has_focused_row = true
	_focused_col = _focus_col_for(cn)
	_focused_col_name = cn
	_row_editor_collapsed = false
	_sync_row_editor(true)
	_focus_panel_array.call_deferred(rid, _focused_col, 0)

## Full array editor (Row Editor panel only): one control per
## element + move/remove, "+ Add element" below. Every edit goes through
## the table's validated element ops; a refusal keeps the old
## array and says why (required/min_items/unique/element rules).
func _array_cell(rid: String, c: Dictionary, value: Variant) -> Control:
	var cn := str(c.get("name", ""))
	var ecol := DatumTable.element_column(c)
	var arr: Array = value if value is Array else []
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", _scaled_int(2.0))
	box.size_flags_horizontal = SIZE_EXPAND_FILL
	if not (value is Array):
		# A draft scalar in an array column read as
		# "(empty)" here while the grid flagged it —
		# the stored value was invisible in the sheet.
		box.add_child(_muted_label("⚠ Not a list: "
			+ DatumTable.value_to_text(value)))
	elif arr.is_empty():
		var empty := _muted_label("(empty)")
		box.add_child(empty)
	for i in arr.size():
		var idx := i
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", _scaled_int(2.0))
		# in_panel: elements sit beside their label like every
		# other property — numeric elements right-aligned (and
		# bool elements centered) as if still in the grid.
		var ctrl := _scalar_cell(rid, ecol, arr[i],
			func(v, key): _array_op(rid, cn, func(): return table.set_element(rid, cn, idx, v), false, key), idx, true)
		ctrl.size_flags_horizontal = SIZE_EXPAND_FILL
		# Cap the element field so move/remove sit beside the
		# value instead of stranding at the sheet's far edge.
		EditorTheme._cap_width(ctrl, _scaled(340.0))
		row.add_child(_index_label(idx, cn))
		row.add_child(ctrl)
		for spec in [[["MoveUp", "ArrowUp"], "^", -1], [["MoveDown", "ArrowDown"], "v", 1]]:
			var dir := int(spec[2])
			var mv := _icon_btn(spec[0], spec[1],
				"Move %s element %d %s" % [cn, idx + 1, "up" if dir < 0 else "down"])
			mv.focus_mode = Control.FOCUS_NONE  # Tab stays editor-to-editor
			mv.custom_minimum_size = Vector2(_scaled(26.0), _scaled(26.0))
			# Moving past the end is a core no-op returning success;
			# enabled buttons still snapshotted it (dirty + empty
			# undo step) and rebuilt the grid, dropping focus.
			if (dir < 0 and idx == 0) or (dir > 0 and idx == arr.size() - 1):
				mv.disabled = true
				mv.tooltip_text = "Already the %s element" % ("first" if dir < 0 else "last")
			mv.pressed.connect(func(): _array_op(rid, cn, func(): return table.move_element(rid, cn, idx, dir), true, "", idx + dir))
			row.add_child(mv)
		var dup_el := _dup_element_btn(
			"Duplicate %s element %d below itself" % [cn, idx + 1],
			func(): _array_op(rid, cn, func():
				var cur = _current_cell_copy(rid, c)
				if not (cur is Array) or idx >= (cur as Array).size():
					return "Element %d no longer exists" % (idx + 1)
				var next: Array = DatumTable._deep_copy(cur)
				next.insert(idx + 1, DatumTable._deep_copy(next[idx])
					if next[idx] is Array or next[idx] is Dictionary
					else next[idx])
				return table.set_cell(rid, cn, next), true, "", idx + 1))
		row.add_child(dup_el)
		var del := _icon_btn(["Remove", "GuiClose"], "×",
			"Remove %s element %d" % [cn, idx + 1])
		del.custom_minimum_size = Vector2(_scaled(26.0), _scaled(26.0))
		del.focus_mode = Control.FOCUS_NONE
		del.pressed.connect(func(): _array_op(rid, cn, func(): return table.remove_element(rid, cn, idx), true, "", idx))
		row.add_child(del)
		# Element ops when needed: move/dup/remove
		# fade in on row hover or element focus, alpha only
		# so the row never reflows.
		var el_btns: Array = []
		for kid in row.get_children():
			if kid is Button:
				el_btns.append(kid)
				(kid as Button).modulate.a = 0.0
				(kid as Button).set_meta("datum_el_op", true)
		var el_state := {"hover": false, "focus": false}
		var el_sync := func():
			var a := 1.0 if el_state.hover or el_state.focus else 0.0
			for b in el_btns:
				if is_instance_valid(b):
					(b as Button).modulate.a = a
		row.mouse_entered.connect(func():
			el_state.hover = true; el_sync.call())
		row.mouse_exited.connect(func():
			el_state.hover = false; el_sync.call())
		ctrl.focus_entered.connect(func():
			el_state.focus = true; el_sync.call())
		ctrl.focus_exited.connect(func():
			el_state.focus = false; el_sync.call())
		box.add_child(row)
	# The panel's keyboard action into an (empty) array: summary
	# Enter lands here when there is no element to land on.
	var add := _add_element_btn("+ Add element",
		"Add an element (%s) to %s" % [DatumTable.element_type_of(c), cn])
	add.pressed.connect(func(): _array_op(rid, cn, func(): return table.append_element(rid, cn, _element_default(c)), true, "", arr.size()))
	box.add_child(add)
	return box

## --- Composite Row Editor editors ---
## Nested arrays and structs edit inline (one control per inner
## element / field); curve and gradient open their dialogs.
## Every edit builds the whole new cell value from the CURRENT
## stored value and commits through _set_cell (validated, one
## undo step); structural add/remove refreshes, scalar commits
## do not (focus + counterpart sync, like array elements).

func _composite_op(rid: String, cn: String, new_value: Variant,
		refresh_after: bool = true) -> bool:
	if not _set_cell(rid, cn, new_value):
		return false
	if refresh_after:
		_queue_focus(rid, _focus_col_for(cn), true)
		refresh()
	return true

func _current_cell_copy(rid: String, c: Dictionary) -> Variant:
	return EditorText._current_cell_copy(table, rid, c)

func _composite_cell(rid: String, c: Dictionary,
		value: Variant) -> Control:
	match str(c.get("type", "")):
		"struct":
			return _struct_cell(rid, c, value)
		"curve":
			return _curve_cell_panel(rid, c, value)
		"gradient":
			return _gradient_cell_panel(rid, c, value)
		_:
			return _array_struct_cell(rid, c, value) \
				if _is_array_of_struct(c) \
				else _nested_cell(rid, c, value)

func _inner_ecol(c: Dictionary, scalar_type: String) -> Dictionary:
	return EditorText._inner_ecol(c, scalar_type)

func _nested_cell(rid: String, c: Dictionary,
		value: Variant) -> Control:
	var cn := str(c.get("name", ""))
	var inner := _inner_type_of(c)
	var ecol := _inner_ecol(c, inner)
	var arr: Array = value if value is Array else []
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", _scaled_int(4.0))
	box.size_flags_horizontal = SIZE_EXPAND_FILL
	if not (value is Array):
		box.add_child(_muted_label("⚠ Not a list: "
			+ DatumTable.value_to_text(value)))
	if arr.is_empty() and value is Array:
		box.add_child(_muted_label("(empty — no inner lists)"))
	for oi in arr.size():
		var outer_idx := oi
		var inner_arr: Array = arr[oi] if arr[oi] is Array else []
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", _scaled_int(2.0))
		var head_label := _muted_label("Index[%d] · %d %s" % [
			outer_idx, inner_arr.size(), _plural(inner_arr.size(), "item", "items")])
		head_label.size_flags_horizontal = SIZE_EXPAND_FILL
		head.add_child(head_label)
		var del_list := _icon_btn(["Remove", "GuiClose"], "×",
			"Remove inner list %d from %s" % [outer_idx + 1, cn])
		del_list.custom_minimum_size = Vector2(_scaled(26.0), _scaled(26.0))
		del_list.focus_mode = Control.FOCUS_NONE
		del_list.pressed.connect(func():
			var cur = _current_cell_copy(rid, c)
			if cur is Array and outer_idx < (cur as Array).size():
				(cur as Array).remove_at(outer_idx)
				_composite_op(rid, cn, cur))
		head.add_child(del_list)
		box.add_child(head)
		if not (arr[oi] is Array):
			box.add_child(_muted_label("  ⚠ Not a list: "
				+ DatumTable.value_to_text(arr[oi])))
			continue
		for ii in inner_arr.size():
			var inner_idx := ii
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", _scaled_int(2.0))
			var indent := Control.new()
			indent.custom_minimum_size.x = _scaled(18.0)
			row.add_child(indent)
			var ctrl := _scalar_cell(rid, ecol, inner_arr[ii],
				func(v, _key):
					var cur = _current_cell_copy(rid, c)
					if cur is Array and outer_idx < (cur as Array).size() \
							and cur[outer_idx] is Array \
							and inner_idx < (cur[outer_idx] as Array).size():
						cur[outer_idx][inner_idx] = v
						_composite_op(rid, cn, cur, false),
				inner_idx, true)
			ctrl.size_flags_horizontal = SIZE_EXPAND_FILL
			EditorTheme._cap_width(ctrl, _scaled(320.0))
			row.add_child(_index_label(inner_idx,
				"%s[%d]" % [cn, outer_idx]))
			row.add_child(ctrl)
			var del := _icon_btn(["Remove", "GuiClose"], "×",
				"Remove %s[%d][%d]" % [cn, outer_idx, inner_idx])
			del.custom_minimum_size = Vector2(_scaled(26.0), _scaled(26.0))
			del.focus_mode = Control.FOCUS_NONE
			del.pressed.connect(func():
				var cur = _current_cell_copy(rid, c)
				if cur is Array and outer_idx < (cur as Array).size() \
						and cur[outer_idx] is Array \
						and inner_idx < (cur[outer_idx] as Array).size():
					(cur[outer_idx] as Array).remove_at(inner_idx)
					_composite_op(rid, cn, cur))
			row.add_child(del)
			box.add_child(row)
		var add_item := _add_element_btn("+ Add %s" % inner,
			"Add an element (%s) to inner list %d" % [inner, outer_idx])
		add_item.pressed.connect(func():
			var cur = _current_cell_copy(rid, c)
			if cur is Array and outer_idx < (cur as Array).size() \
					and cur[outer_idx] is Array:
				(cur[outer_idx] as Array).append(
					DatumTable.default_for(inner,
						ecol.options if ecol.options is Array else []))
				_composite_op(rid, cn, cur))
		box.add_child(add_item)
	var add_list := _add_element_btn("+ Add list",
		"Add an inner list of %s to %s" % [inner, cn])
	add_list.pressed.connect(func():
		var cur = _current_cell_copy(rid, c)
		if not (cur is Array):
			cur = []
		(cur as Array).append([])
		_composite_op(rid, cn, cur))
	box.add_child(add_list)
	return box

## --- Generic value editor ---
## One editor for a value of any (pseudo-)column shape, at a
## path inside the root cell: [] is the column cell itself,
## ["pos", "x"] a nested struct field, [2, "tags"] a field of
## an array element. Struct fields that are arrays / curves /
## gradients / nested structs (core) edit through the
## same sub-editors as whole columns — curve/gradient via
## their dialogs, whose Apply commits the whole root cell
## through _commit_path as one Undo step. Every commit reads
## the CURRENT stored root value first, so a stale captured
## struct can never resurrect a sibling field's old value.

func _path_label(cn: String, path: Array) -> String:
	var out := cn
	for key in path:
		out += "[%d]" % int(key) if key is int else "." + str(key)
	return out

func _value_at_path(root: Variant, path: Array) -> Variant:
	var cur: Variant = root
	for key in path:
		if key is int and cur is Array \
				and int(key) < (cur as Array).size():
			cur = cur[int(key)]
		elif cur is Dictionary and (cur as Dictionary).has(key):
			cur = cur[key]
		else:
			return null
	return cur

func _with_value_at_path(root: Variant, path: Array,
		v: Variant) -> Variant:
	if path.is_empty():
		return DatumTable._deep_copy(v)
	var key: Variant = path[0]
	var rest := path.slice(1)
	if key is int:
		var arr: Array = DatumTable._deep_copy(root) \
			if root is Array else []
		while arr.size() <= int(key):
			arr.append(null)
		arr[int(key)] = _with_value_at_path(arr[int(key)], rest, v)
		return arr
	var dict: Dictionary = DatumTable._deep_copy(root) \
		if root is Dictionary else {}
	dict[key] = _with_value_at_path(dict.get(key), rest, v)
	return dict

## Commit one nested value: rebuild the root cell around it
## and go through _composite_op (validated, one Undo step).
func _commit_path(rid: String, c: Dictionary, path: Array,
		v: Variant, refresh_after: bool) -> bool:
	var cn := str(c.get("name", ""))
	var cur = _current_cell_copy(rid, c)
	return _composite_op(rid, cn,
		_with_value_at_path(cur, path, v), refresh_after)

func _element_column_dict(pc: Dictionary) -> Dictionary:
	return EditorText._element_column_dict(pc)

func _value_default(pc: Dictionary) -> Variant:
	if str(pc.get("type", "")) in ["struct", "curve",
			"gradient", "array"]:
		return _composite_default(pc)
	return DatumTable.default_for(str(pc.get("type", "string")),
		pc.get("options", []) if pc.get("options") is Array else [])

func _value_editor(rid: String, c: Dictionary,
		pc: Dictionary, value: Variant, path: Array) -> Control:
	var type := str(pc.get("type", ""))
	if type == "struct":
		return _struct_value_editor(rid, c, pc, value, path)
	if type == "curve":
		return _curve_value_panel(rid, c, pc, value, path)
	if type == "gradient":
		return _gradient_value_panel(rid, c, pc, value, path)
	if type == "array":
		return _array_value_editor(rid, c, pc, value, path)
	if type in ["string", "stringname", "int", "float", "bool",
			"enum", "color", "vector2", "vector3", "texture",
			"scene", "resource", "ref", "random_range"]:
		var fecol := _inner_ecol(c, type)
		fecol["name"] = str(pc.get("name", ""))
		fecol["options"] = pc.get("options", []) \
			if pc.get("options") is Array else []
		fecol["ref_table"] = str(pc.get("ref_table", ""))
		var ctrl := _scalar_cell(rid, fecol, value,
			func(v, _key):
				_commit_path(rid, c, path, v, false),
			-1, true)
		ctrl.size_flags_horizontal = SIZE_EXPAND_FILL
		EditorTheme._cap_width(ctrl, _scaled(320.0))
		return ctrl
	# A field type this build does not know (hand-edited
	# schema / newer core): show it, never crash, and offer
	# no editor that would rewrite it blind.
	return _muted_label("⚠ Unknown type '%s': %s" % [
		type, DatumTable.value_to_text(value)])

func _struct_value_editor(rid: String, c: Dictionary,
		pc: Dictionary, value: Variant, path: Array) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", _scaled_int(2.0))
	box.size_flags_horizontal = SIZE_EXPAND_FILL
	if not (value is Dictionary):
		box.add_child(_muted_label("⚠ Not a struct value: "
			+ DatumTable.value_to_text(value)))
		var reset := Button.new()
		reset.text = "Reset to struct default"
		reset.size_flags_horizontal = SIZE_SHRINK_BEGIN
		reset.pressed.connect(func():
			_commit_path(rid, c, path, _composite_default(pc), true))
		box.add_child(reset)
		return box
	var indent_w := float(mini(path.size(), 3)) \
		* _scaled(18.0)
	for f in _struct_fields_of(pc):
		var fname := str(f.name)
		var fpc := _field_column_dict(f)
		var fvalue: Variant = (value as Dictionary).get(fname,
			_value_default(fpc))
		var fpath := path + [fname]
		var composite: bool = str(fpc.type) in ["struct",
			"curve", "gradient", "array"]
		var fl := _muted_label("%s : %s" % [fname,
			_field_type_label(f)])
		fl.tooltip_text = "%s : %s" % [
			_path_label(str(c.get("name", "")), fpath),
			_field_type_label(f)]
		if composite:
			var group := VBoxContainer.new()
			group.add_theme_constant_override("separation", _scaled_int(2.0))
			group.size_flags_horizontal = SIZE_EXPAND_FILL
			var head := HBoxContainer.new()
			if indent_w > 0:
				var indent := Control.new()
				indent.custom_minimum_size.x = indent_w
				head.add_child(indent)
			head.add_child(fl)
			group.add_child(head)
			var body := HBoxContainer.new()
			body.add_theme_constant_override("separation", _scaled_int(6.0))
			var body_indent := Control.new()
			body_indent.custom_minimum_size.x = indent_w \
				+ _scaled(18.0)
			body.add_child(body_indent)
			var editor := _value_editor(rid, c, fpc, fvalue, fpath)
			editor.size_flags_horizontal = SIZE_EXPAND_FILL
			body.add_child(editor)
			group.add_child(body)
			box.add_child(group)
		else:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", _scaled_int(6.0))
			if indent_w > 0:
				var indent := Control.new()
				indent.custom_minimum_size.x = indent_w
				row.add_child(indent)
			fl.custom_minimum_size.x = _scaled(110.0)
			fl.size_flags_vertical = SIZE_SHRINK_CENTER
			row.add_child(fl)
			row.add_child(_value_editor(rid, c, fpc, fvalue, fpath))
			box.add_child(row)
	return box

## Generic list editor (struct array fields, array-of-struct
## columns): one sub-editor per element + add/remove. Plain
## array columns keep _array_cell's core element ops; nested
## columns keep _nested_cell.
func _array_value_editor(rid: String, c: Dictionary,
		pc: Dictionary, value: Variant, path: Array) -> Control:
	var cn := str(c.get("name", ""))
	var epc := _element_column_dict(pc)
	var elem_label := _type_label(epc)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", _scaled_int(4.0))
	box.size_flags_horizontal = SIZE_EXPAND_FILL
	if not (value is Array):
		box.add_child(_muted_label("⚠ Not a list: "
			+ DatumTable.value_to_text(value)))
		var reset := Button.new()
		reset.text = "Reset to empty list"
		reset.size_flags_horizontal = SIZE_SHRINK_BEGIN
		reset.pressed.connect(func():
			_commit_path(rid, c, path, [], true))
		box.add_child(reset)
		return box
	var arr: Array = value
	if arr.is_empty():
		box.add_child(_muted_label("(empty)"))
	for ei in arr.size():
		var elem_idx := ei
		var epath := path + [elem_idx]
		var composite: bool = str(epc.type) in ["struct",
			"curve", "gradient", "array"]
		var del := _icon_btn(["Remove", "GuiClose"], "×",
			"Remove %s element %d" % [
				_path_label(cn, path), elem_idx + 1])
		del.custom_minimum_size = Vector2(_scaled(26.0), _scaled(26.0))
		del.focus_mode = Control.FOCUS_NONE
		del.pressed.connect(func():
			var cur = _value_at_path(
				_current_cell_copy(rid, c), path)
			if cur is Array and elem_idx < (cur as Array).size():
				var next: Array = DatumTable._deep_copy(cur)
				next.remove_at(elem_idx)
				_commit_path(rid, c, path, next, true))
		var dup := _dup_element_btn(
			"Duplicate %s element %d below itself" % [
				_path_label(cn, path), elem_idx + 1],
			func():
				var cur = _value_at_path(
					_current_cell_copy(rid, c), path)
				if cur is Array and elem_idx < (cur as Array).size():
					var next: Array = DatumTable._deep_copy(cur)
					next.insert(elem_idx + 1,
						DatumTable._deep_copy(next[elem_idx])
						if next[elem_idx] is Array
							or next[elem_idx] is Dictionary
						else next[elem_idx])
					_commit_path(rid, c, path, next, true))
		if composite:
			var head := HBoxContainer.new()
			head.add_theme_constant_override("separation", _scaled_int(2.0))
			var head_label := _muted_label("Index[%d] — %s" % [
				elem_idx, elem_label])
			head_label.set_meta("datum_index_label", elem_idx)
			head_label.size_flags_horizontal = SIZE_EXPAND_FILL
			head.add_child(head_label)
			head.add_child(dup)
			head.add_child(del)
			box.add_child(head)
			box.add_child(_value_editor(rid, c, epc,
				arr[ei], epath))
		else:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", _scaled_int(2.0))
			var editor := _value_editor(rid, c, epc,
				arr[ei], epath)
			editor.size_flags_horizontal = SIZE_EXPAND_FILL
			row.add_child(_index_label(elem_idx,
				_path_label(cn, path)))
			row.add_child(editor)
			row.add_child(dup)
			row.add_child(del)
			box.add_child(row)
	var add := _add_element_btn(
		"+ Add element" if str(epc.type) == "struct"
		else "+ Add %s" % elem_label,
		"Add an element (%s) to %s" % [elem_label, _path_label(cn, path)])
	add.pressed.connect(func():
		var cur = _value_at_path(_current_cell_copy(rid, c), path)
		var next: Array = DatumTable._deep_copy(cur) \
			if cur is Array else []
		next.append(_value_default(epc))
		_commit_path(rid, c, path, next, true))
	box.add_child(add)
	return box

func _curve_value_panel(rid: String, c: Dictionary,
		pc: Dictionary, value: Variant, path: Array) -> Control:
	var cn := str(c.get("name", ""))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", _scaled_int(2.0))
	box.size_flags_horizontal = SIZE_EXPAND_FILL
	box.add_child(_muted_label(_composite_summary_text(pc, value)))
	var edit := Button.new()
	edit.text = "Edit curve…"
	edit.size_flags_horizontal = SIZE_SHRINK_BEGIN
	edit.custom_minimum_size.y = _scaled(26.0)
	# Stays enabled while locked: the dialog opens view-only,
	# and the tooltip says so instead of promising dragging.
	edit.set_meta("datum_array_summary", cn)
	edit.tooltip_text = "View the curve (workspace locked — unlock to edit)" if locked \
		else "Open the curve editor: drag points on the graph, pick the easing, or type x/y values"
	edit.pressed.connect(func():
		if path.is_empty():
			_open_curve_cell_dialog(rid, cn)
		else:
			_open_curve_value_dialog(
				"%s.%s" % [rid, _path_label(cn, path)],
				_value_at_path(_current_cell_copy(rid, c), path),
				func(v): return _commit_path(
					rid, c, path, v, true)))
	box.add_child(edit)
	return box

func _gradient_value_panel(rid: String, c: Dictionary,
		pc: Dictionary, value: Variant, path: Array) -> Control:
	var cn := str(c.get("name", ""))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", _scaled_int(2.0))
	box.size_flags_horizontal = SIZE_EXPAND_FILL
	var strip := GradientStrip.new()
	strip.custom_minimum_size = Vector2(_scaled(280.0), _scaled(22.0))
	var strip_stops: Array = []
	for s in _gradient_stops_of(value):
		strip_stops.append([float(s[0]), _parse_hex_color(s[1])])
	strip.set_stops(strip_stops)
	box.add_child(strip)
	box.add_child(_muted_label(_composite_summary_text(pc, value)))
	var edit := Button.new()
	edit.text = "Edit gradient…"
	edit.size_flags_horizontal = SIZE_SHRINK_BEGIN
	edit.custom_minimum_size.y = _scaled(26.0)
	# Like the curve button: view-only while locked.
	edit.set_meta("datum_array_summary", cn)
	edit.tooltip_text = "View the gradient (workspace locked — unlock to edit)" if locked \
		else "Open the gradient editor: drag stops on the strip, double-click adds one, color pickers too"
	edit.pressed.connect(func():
		if path.is_empty():
			_open_gradient_cell_dialog(rid, cn)
		else:
			_open_gradient_value_dialog(
				"%s.%s" % [rid, _path_label(cn, path)],
				_value_at_path(_current_cell_copy(rid, c), path),
				func(v): return _commit_path(
					rid, c, path, v, true)))
	box.add_child(edit)
	return box

func _struct_cell(rid: String, c: Dictionary,
		value: Variant) -> Control:
	return _value_editor(rid, c, c, value, [])

## Array of structs: one struct editor per element + add/remove.
func _array_struct_cell(rid: String, c: Dictionary,
		value: Variant) -> Control:
	return _value_editor(rid, c, c, value, [])

func _curve_cell_panel(rid: String, c: Dictionary,
		value: Variant) -> Control:
	return _value_editor(rid, c, c, value, [])

func _gradient_cell_panel(rid: String, c: Dictionary,
		value: Variant) -> Control:
	return _value_editor(rid, c, c, value, [])

# --- Curve / gradient cell dialogs (datum_editor_curve_gradient.gd) ---

func _build_curve_cell_dialog() -> void:
	var built := EditorCurveGradient._build_curve_cell_dialog(
		self, Callable(self, "_dialog_help"),
		Callable(self, "_muted_label"),
		Callable(self, "_btn"),
		Callable(self, "_error_label"),
		Callable(self, "_sync_curve_cell_rows"),
		Callable(self, "_curve_cell_fail"),
		Callable(self, "_apply_curve_cell"))
	curve_cell_dialog = built[0] as AcceptDialog
	curve_cell_graph = built[1] as EditorCurveGradient.CurveCellGraph
	curve_cell_rows = built[2] as VBoxContainer
	curve_cell_msg = built[3] as Label
	curve_cell_apply_btn = built[4] as Button
	curve_cell_easing_pick = built[5] as OptionButton

func _curve_cell_fail(msg: String) -> void:
	EditorCurveGradient._curve_cell_fail(
		curve_cell_msg, curve_cell_dialog, msg)

func _open_curve_cell_dialog(rid: String, cn: String) -> void:
	var opened := EditorCurveGradient._open_curve_cell_dialog(
		table, rid, cn, Callable(self, "_commit_focused_door"),
		Callable(self, "_show_curve_cell_dialog"))
	if not opened.is_empty():
		_curve_cell_target = opened[0]
		_curve_cell_apply = opened[1]

## Curve nested in a struct field / array element: same
## dialog, Apply hands {points, easing} to apply_cb (which
## commits the whole root cell, one Undo step).
func _open_curve_value_dialog(title: String, value: Variant,
		apply_cb: Callable) -> void:
	var opened := EditorCurveGradient._open_curve_value_dialog(
		title, value, apply_cb,
		Callable(self, "_commit_focused_door"),
		Callable(self, "_show_curve_cell_dialog"))
	_curve_cell_target = opened[0]
	_curve_cell_apply = opened[1]

func _show_curve_cell_dialog(title: String,
		value: Variant) -> void:
	EditorCurveGradient._show_curve_cell_dialog(
		title, value, curve_cell_dialog, curve_cell_graph,
		curve_cell_easing_pick, curve_cell_apply_btn,
		curve_cell_msg, locked,
		Callable(self, "_sync_curve_cell_rows"))

func _sync_curve_cell_rows(rebuild: bool) -> void:
	EditorCurveGradient._sync_curve_cell_rows(
		rebuild, curve_cell_rows, curve_cell_graph,
		curve_cell_msg, locked,
		Callable(self, "_muted_label"),
		Callable(self, "_icon_btn"),
		Callable(self, "_curve_cell_fail"),
		Callable(self, "_sync_curve_cell_rows"))

## The refusal _set_cell just put in the status bar, for the
## modal dialog that covers it — guessing "(duplicate x?)"
## misnamed required-empty and row-gone refusals.
func _refusal_text(fallback: String) -> String:
	return EditorCurveGradient._refusal_text(status, fallback)

func _apply_curve_cell() -> void:
	EditorCurveGradient._apply_curve_cell(
		_curve_cell_target, _curve_cell_apply,
		curve_cell_graph, curve_cell_easing_pick,
		curve_cell_dialog,
		Callable(self, "_locked_refuse"),
		Callable(self, "_curve_cell_fail"),
		Callable(self, "_refusal_text"),
		Callable(self, "_set_cell"),
		Callable(self, "_queue_focus"),
		Callable(self, "_focus_col_for"),
		Callable(self, "refresh"),
		Callable(self, "_say"))

func _build_gradient_cell_dialog() -> void:
	var built := EditorCurveGradient._build_gradient_cell_dialog(
		self, Callable(self, "_dialog_help"),
		Callable(self, "_error_label"),
		Callable(self, "_btn"),
		Callable(self, "_on_gradient_strip_changed"),
		Callable(self, "_add_gradient_stop"),
		Callable(self, "_apply_gradient_cell"))
	gradient_cell_dialog = built[0] as AcceptDialog
	gradient_cell_strip = built[1] as EditorCurveGradient.GradientStrip
	gradient_cell_rows = built[2] as VBoxContainer
	gradient_cell_msg = built[3] as Label
	gradient_cell_apply_btn = built[4] as Button

func _gradient_cell_fail(msg: String) -> void:
	EditorCurveGradient._gradient_cell_fail(
		gradient_cell_msg, gradient_cell_dialog, msg)

func _open_gradient_cell_dialog(rid: String, cn: String) -> void:
	var opened := EditorCurveGradient._open_gradient_cell_dialog(
		table, rid, cn, Callable(self, "_commit_focused_door"),
		Callable(self, "_show_gradient_cell_dialog"))
	if not opened.is_empty():
		_gradient_cell_target = opened[0]
		_gradient_cell_apply = opened[1]

## Gradient nested in a struct field / array element: same
## dialog, Apply hands {stops} to apply_cb (one Undo step).
func _open_gradient_value_dialog(title: String,
		value: Variant, apply_cb: Callable) -> void:
	var opened := EditorCurveGradient._open_gradient_value_dialog(
		title, value, apply_cb,
		Callable(self, "_commit_focused_door"),
		Callable(self, "_show_gradient_cell_dialog"))
	_gradient_cell_target = opened[0]
	_gradient_cell_apply = opened[1]

func _show_gradient_cell_dialog(title: String,
		value: Variant) -> void:
	EditorCurveGradient._show_gradient_cell_dialog(
		title, value, gradient_cell_dialog,
		gradient_cell_strip, gradient_cell_apply_btn,
		gradient_cell_msg, gradient_cell_rows, locked,
		func(stops: Array): _gradient_cell_stops = stops,
		Callable(self, "_sync_gradient_cell_rows"))

func _on_gradient_strip_changed(rebuild_rows: bool) -> void:
	EditorCurveGradient._on_gradient_strip_changed(
		rebuild_rows, gradient_cell_strip,
		gradient_cell_msg, gradient_cell_rows,
		func(stops: Array): _gradient_cell_stops = stops,
		Callable(self, "_sync_gradient_cell_rows"))

func _sync_gradient_strip() -> void:
	EditorCurveGradient._sync_gradient_strip(
		_gradient_cell_stops, gradient_cell_strip)

func _sync_gradient_cell_rows() -> void:
	EditorCurveGradient._sync_gradient_cell_rows(
		_gradient_cell_stops, gradient_cell_rows,
		gradient_cell_msg, locked,
		Callable(self, "_muted_label"),
		Callable(self, "_icon_btn"),
		Callable(self, "_gradient_cell_fail"),
		Callable(self, "_sync_gradient_strip"),
		Callable(self, "_sync_gradient_cell_rows"))

func _add_gradient_stop() -> void:
	EditorCurveGradient._add_gradient_stop(
		_gradient_cell_stops,
		Callable(self, "_locked_refuse"),
		Callable(self, "_gradient_cell_fail"),
		Callable(self, "_sync_gradient_cell_rows"))

func _apply_gradient_cell() -> void:
	EditorCurveGradient._apply_gradient_cell(
		_gradient_cell_target, _gradient_cell_apply,
		_gradient_cell_stops, gradient_cell_dialog,
		Callable(self, "_locked_refuse"),
		Callable(self, "_gradient_cell_fail"),
		Callable(self, "_refusal_text"),
		Callable(self, "_set_cell"),
		Callable(self, "_queue_focus"),
		Callable(self, "_focus_col_for"),
		Callable(self, "refresh"),
		Callable(self, "_say"))


## Did this edit originate in the Row Editor? Focus owner first
## (a FOCUS_NONE move/remove click leaves focus where it was),
## then the tracked origin for the row the panel shows.
func _op_in_panel(rid: String) -> bool:
	return _panel_focused() or (_focus_in_panel and _row_editor_has
		and _row_editor_rid == rid)

func _array_op(rid: String, cn: String, op: Callable, refresh_after: bool, snap_key: String = "", focus_element: int = -1) -> void:
	if _locked_refuse("editing %s.%s" % [rid, cn]):
		return
	# Element move/duplicate/remove buttons are FOCUS_NONE:
	# clicking one over a typed bad cell elsewhere removed
	# the element, took an undo step, and only then did
	# refresh refuse the typed edit (flag left to eat the
	# next Enter). Commit first like every other door; the
	# element's own scalar commit rides _committing_focused
	# / its settled original, so it never re-commits itself.
	if not _committing_focused and _commit_refused():
		return
	var in_panel := _op_in_panel(rid)
	var pushed := _snapshot(snap_key)
	var err := str(op.call())
	if err != "":
		if pushed: _discard_snapshot()
		_queue_focus(rid, _focus_col_for(cn), in_panel)
		_pending_focus_element = focus_element
		_nav_suppressed = true
		_say("⚠ %s.%s: %s" % [rid, cn, err]); refresh()
	elif refresh_after:
		# A no-op op (sort already sorted, move that lands
		# where it started) is not an edit, same rule as
		# the non-refresh branch below.
		if not _discard_if_unchanged(pushed):
			_break_sort_indicator(cn)
		_queue_focus(rid, _focus_col_for(cn), in_panel)
		_pending_focus_element = focus_element
		_pending_focus_pos = []
		refresh()
	else:
		# Re-picking an element's current enum/bool/color value is
		# not an edit (same rule as _set_cell).
		if not EditorUndo._discard_if_cell_restored(
				self, pushed, rid, cn):
			_break_sort_indicator(cn)
		_update_title()
		_refresh_cell_style(rid, cn)
		_clear_cell_error(rid, cn)
		if _stats_expanded: _update_stats_footer()  # no refresh here, so footer went stale
		_sync_counterparts(rid, cn)

## Scalar cell editors + counterpart sync live in
## datum_editor_scalar_cell.gd (static, host-passed); these
## wrappers keep the editor's names.
func _sync_counterparts(rid: String, cn: String) -> void:
	EditorScalarCell._sync_counterparts(self, rid, cn)

func _sync_control_value(ctrl: Control, c: Dictionary, value: Variant) -> void:
	EditorScalarCell._sync_control_value(self, ctrl, c, value)

func _element_default(c: Dictionary) -> Variant:
	return EditorText._element_default(c)

static func _next_float_up(v: float) -> float:
	return EditorText._next_float_up(v)

static func _prev_float_down(v: float) -> float:
	return EditorText._prev_float_down(v)

func _scalar_cell(rid: String, c: Dictionary, value: Variant, on_set: Callable, elem_index: int, in_panel: bool = false) -> Control:
	return EditorScalarCell._scalar_cell(self, rid, c, value,
			on_set, elem_index, in_panel)

## --- Texture/icon dropdown grid ---
## Unreal's icon field drops down a grid of the project's
## textures; ours did a file-picker trip per icon. Plain
## controls only, so the derived editor theme styles the dialog
## like every other one (native dark/light/custom, zero
## hardcoded colors). Clicking a tile uses it at once (dropdown
## behaviour); from the search box, Up/Down move the selection
## a row at a time and Enter uses the selected tile (or the
## first match while filtering), Esc clears the search
## first and cancels back to the cell on a second press.

func _build_texture_grid_dialog() -> void:
	var built := EditorTexture._build_texture_grid_dialog(
		self, Callable(self, "_muted_label"),
		Callable(self, "_btn"),
		Callable(self, "_apply_texture_grid_selection"),
		Callable(self, "_sync_texture_grid"),
		Callable(self, "_texture_grid_search_key"),
		Callable(self, "_texture_grid_browse"))
	tex_grid_dialog = built[0] as AcceptDialog
	tex_grid_search = built[1] as LineEdit
	tex_grid_scroll = built[2] as ScrollContainer
	tex_grid_grid = built[3] as GridContainer
	tex_grid_hint = built[4] as Label
	tex_grid_browse_btn = built[5] as Button

## Focus column to land back on after a resource pick: the
## focused cell when it is this row's (nested struct/array
## editors share their column's focus), else the named column.
func _resource_focus_col(rid: String, cn: String) -> int:
	return EditorTexture._resource_focus_col(
		_has_focused_row, _focused_rid, _focused_col,
		Callable(self, "_focus_col_for"), rid, cn)

func _scan_project_textures(root_path: String = "res://") -> Dictionary:
	return EditorText._scan_project_textures(root_path)

func _texture_grid_filter(paths: Array, query: String) -> Array:
	return EditorDialogs._texture_grid_filter(paths, query)

func _open_texture_grid(rid: String, cn: String,
		elem_index: int, in_panel: bool, current: String,
		on_set: Callable) -> bool:
	var opened := EditorTexture._open_texture_grid(table,
		tex_grid_dialog, tex_grid_search,
		Callable(self, "_locked_refuse"),
		Callable(self, "_say"),
		Callable(self, "_commit_focused_door"),
		Callable(self, "_resource_focus_col"),
		rid, cn, elem_index, in_panel, current, on_set)
	if opened.is_empty(): return false
	_tex_grid_target = opened[0]
	_tex_grid_on_set = opened[1]
	_tex_grid_current = str(opened[2])
	_tex_grid_selected = str(opened[3])
	_tex_grid_has_selection = bool(opened[4])
	_tex_grid_paths = opened[5]
	_tex_grid_scan_note = str(opened[6])
	_sync_texture_grid()
	tex_grid_dialog.reset_size()  # refit on open: retained size left dead space
	tex_grid_dialog.popup_centered()
	tex_grid_search.grab_focus.call_deferred()
	# Land the scroll on the current texture, not the top of a
	# long grid the user then has to search through.
	_scroll_texture_grid_to_selected.call_deferred()
	return true

func _scroll_texture_grid_to_selected() -> void:
	EditorTexture._scroll_texture_grid_to_selected(
		tex_grid_scroll, _tex_grid_tiles, _tex_grid_shown,
		_tex_grid_selected, _tex_grid_has_selection)

func _texture_grid_selected_index() -> int:
	return EditorDialogs._texture_grid_selected_index(_tex_grid_shown,
		_tex_grid_selected, _tex_grid_has_selection)

## Rebuild the tiles for the current search text. The (none)
## tile leads while unfiltered (and answers to "none"/"clear"),
## so clearing is a pick like any other, one Undo included.
func _sync_texture_grid() -> void:
	var synced := EditorTexture._sync_texture_grid(
		tex_grid_dialog, tex_grid_search, tex_grid_grid,
		tex_grid_hint, _tex_grid_paths, _tex_grid_current,
		_tex_grid_scan_note,
		Callable(self, "_muted_label"),
		Callable(self, "_texture_grid_tile"))
	if synced.size() == 2:
		_tex_grid_shown = synced[0]
		_tex_grid_tiles = synced[1]

## One tile: thumbnail over file name over folder (duplicate
## names in different folders stay tellable apart; the full
## path is the tooltip). Plain Button + labels, so the derived
## theme owns every color; the selected tile wears the theme's
## pressed state. A texture that cannot load yet (unimported)
## shows the editor's image icon and stays pickable — the
## core validates the path, not the preview.
func _texture_grid_tile(p: String) -> Button:
	return EditorTexture._texture_grid_tile(self,
		Callable(self, "_muted_label"),
		Callable(self, "_pick_texture_grid_tile"),
		Callable(self, "_select_texture_grid"),
		_tex_grid_selected, _tex_grid_has_selection, p)

func _texture_grid_is_selected(p: String) -> bool:
	return EditorDialogs._texture_grid_is_selected(_tex_grid_selected,
		_tex_grid_has_selection, p)

func _select_texture_grid(p: String) -> void:
	_tex_grid_selected = EditorTexture._select_texture_grid(
		_tex_grid_tiles, _tex_grid_shown, p)
	_tex_grid_has_selection = true

## Move the selection from the search box (focus stays there,
## typing keeps filtering): Up/Down a grid row, PgUp/PgDn a
## page of rows, clamped at the ends.
func _move_texture_grid_selection(delta: int) -> void:
	EditorTexture._move_texture_grid_selection(
		tex_grid_scroll, _tex_grid_tiles, _tex_grid_shown,
		_tex_grid_selected, _tex_grid_has_selection,
		Callable(self, "_select_texture_grid"), delta)

func _texture_grid_search_key(event: InputEvent) -> void:
	EditorTexture._texture_grid_search_key(tex_grid_search,
		Callable(self, "_apply_texture_grid_selection"),
		Callable(self, "_close_texture_grid"),
		Callable(self, "_move_texture_grid_selection"),
		event)

## Close like Esc / the window button: emit canceled so the
## shared handler lands focus back on the edited cell.
func _close_texture_grid() -> void:
	EditorTexture._close_texture_grid(tex_grid_dialog)
	_tex_grid_target = []
	_tex_grid_on_set = Callable()
	_tex_grid_has_selection = false

func _pick_texture_grid_tile(p: String) -> void:
	EditorTexture._pick_texture_grid_tile(
		Callable(self, "_select_texture_grid"),
		Callable(self, "_apply_texture_grid_selection"), p)

## Commit the selection through the cell's own on_set: plain
## cell, array element and struct field all validate and Undo
## as one step, exactly like a file-dialog pick. While a search
## is typed and the selection is filtered out, Enter uses the
## first match instead of the hidden current value.
func _apply_texture_grid_selection() -> bool:
	return EditorTexture._apply_texture_grid_selection(
		tex_grid_dialog, tex_grid_hint, _tex_grid_target,
		_tex_grid_on_set, _tex_grid_selected,
		_tex_grid_has_selection, _tex_grid_shown,
		Callable(self, "_locked_refuse"),
		func(clear_selection: bool):
			_tex_grid_target = []
			_tex_grid_on_set = Callable()
			if clear_selection:
				_tex_grid_has_selection = false,
		Callable(self, "_apply_resource_pick"),
		tex_grid_search.text if tex_grid_search else "")

## Browse files…: hand the same target to the file dialog
## (.tres/.res textures, capped-out folders). Hiding first —
## exclusive windows cannot stack — and the pick still routes
## through the cell's on_set.
func _texture_grid_browse() -> void:
	EditorTexture._texture_grid_browse(tex_grid_dialog,
		res_dialog, _tex_grid_target, _tex_grid_on_set,
		Callable(self, "_locked_refuse"),
		func(res_on_set: Callable, res_focus: Array,
				res_target_value: Array):
			_res_on_set = res_on_set
			_res_focus = res_focus
			res_target = res_target_value
			_tex_grid_target = []
			_tex_grid_on_set = Callable()
			_tex_grid_has_selection = false,
		Callable(self, "_after_dialog_hidden"))

## Land a resource pick (grid tile or file dialog) in its cell
## and rebuild so thumbnail/filename show the new art, with
## focus back on the surface it was opened from. A refused
## pick already said why and queued its own focus; the rebuild
## here keeps that verdict and lands on the same cell.
func _apply_resource_pick(p: String, on_set: Callable,
		target: Array) -> void:
	if target.size() < 5 or not on_set.is_valid():
		return
	var rid := str(target[0])
	var in_panel := bool(target[3])
	_focus_in_panel = in_panel
	on_set.call(p, "")
	_queue_focus(rid, int(target[4]), in_panel)
	_pending_focus_element = int(target[2])
	refresh()

func _resource_drop_path(type: String, data: Variant) -> String:
	return EditorText._resource_drop_path(type, data)

func _drop_resource(type: String, data: Variant,
		on_set: Callable) -> bool:
	if _locked_refuse("dropping a resource into a cell"):
		return false
	var dropped := _resource_drop_path(type, data)
	if dropped == "":
		_say("⚠ That file does not fit a %s column." % type)
		return false
	on_set.call(dropped, "")
	_preserve_focus()
	refresh()
	return true

func _set_cell(rid: String, cn: String, v: Variant, snap_key: String = "") -> bool:
	if _locked_refuse("editing %s.%s" % [rid, cn]):
		return false
	# Cross-cell edits (bool/enum pick, resource clear,
	# composite element ops — several FOCUS_NONE) over a
	# typed bad cell elsewhere landed on the old value and
	# buried the refusal refresh raised afterwards. Commit
	# the typed cell first; its own commit is already
	# inside _commit_focused (or settled its original), so
	# this never re-commits the cell being set.
	if not _committing_focused and _commit_refused():
		return false
	# Re-picking the current enum/ref/resource value (or the same
	# color) is not an edit: snapshotting it dirtied the table and
	# added an empty undo step. Only a stored scalar equal to the
	# new one counts — a missing cell still materializes its
	# default, and a draft of another type still normalizes.
	# Exact equality, never raw == v (a corrupt draft stored
	# as another type script-errored the comparison and the
	# fixing edit was lost) and never semantic _values_equal
	# (0.0 -> -0.0 and int-draft 5 -> 5.0 read equal there,
	# so the edit/normalization was silently dropped).
	# Indexed lookup, not a linear scan per commit: every
	# enum re-pick / color set on a 20k table walked rows
	# until the edited one. _lookup_row is the core's
	# first-occurrence index — the same row the scan found.
	if snap_key == "" and not (v is Array or v is Dictionary):
		var stored_row := table._lookup_row(rid)
		if not stored_row.is_empty():
			var vals = stored_row.get("values")
			if vals is Dictionary and (vals as Dictionary).has(cn):
				var raw: Variant = (vals as Dictionary)[cn]
				if not (raw is Array or raw is Dictionary) \
					and _exact_same(raw, v):
					_update_title()
					_refresh_cell_style(rid, cn)
					_clear_cell_error(rid, cn)
					return true
	var pushed := _snapshot(snap_key)
	var err := table.set_cell(rid, cn, v)
	if err != "":
		if pushed: _discard_snapshot()
		_queue_focus(rid, _focus_col_for(cn), _op_in_panel(rid))
		_nav_suppressed = true
		_say("⚠ %s.%s: %s" % [rid, cn, err]); refresh()
		return false
	else:
		# Re-picking the current color (or a drag back to
		# its start) changed nothing: no dirty, no empty
		# undo step, no history — the array-element path
		# already discarded these, the scalar path did not.
		var unchanged := EditorUndo._discard_if_cell_restored(
				self, pushed, rid, cn) if snap_key != "" \
			else _discard_if_unchanged(pushed) \
				if v is Array or v is Dictionary else false
		if not unchanged:
			_break_sort_indicator(cn)
			if snap_key == "":
				_log_history("edit", "%s.%s = %s" % [rid, cn,
					DatumTable.value_to_text(v).left(60)])
		# No full refresh (it would destroy the control being edited,
		# e.g. an open color picker), but the dirty marker, the red
		# invalid tint, and any stale error for this cell must update.
		_update_title()
		_refresh_cell_style(rid, cn)
		_clear_cell_error(rid, cn)
		if _stats_expanded: _update_stats_footer()
		_sync_counterparts(rid, cn)
		return true

## Delete/Backspace on a non-text cell (text cells keep their
## editing keys): reset it to the column default, spreadsheet
## style. With rows selected, Delete keeps its documented
## delete-selected meaning instead (handled by the caller).
func _clear_focused_cell() -> bool:
	if _commit_refused():
		return true  # Delete over a bad typed cell: refusal stands
	# Col 0 is the id (nothing to reset); a data column may have an
	# empty name in corrupt data and still resets by that name.
	if not _focused_row_known() or _focused_col < 1 \
			or not table.has_row(_focused_rid):
		return false
	var col := table.get_column(_focused_col_name)
	if col.is_empty():
		return false
	var d = DatumTable._default_view(col)
	var row := table.get_row(_focused_rid)
	# Bounded compare: a cyclic corrupt array cell == the default
	# ERROR-spammed "Max recursion reached" on Delete.
	if row != null and _exact_same(
			DatumTable._deep_copy(row.get(_focused_col_name)),
			DatumTable._deep_copy(d)):
		_say("%s.%s is already the default (%s)." % [
			_focused_rid, _focused_col_name, _default_summary_text(col)])
		return true
	if _set_cell(_focused_rid, _focused_col_name,
			DatumTable._deep_copy(d) if d is Array else d):
		_say("Reset %s.%s to the default (%s) (Undo to revert)." % [
			_focused_rid, _focused_col_name, _default_summary_text(col)])
		# _set_cell skips the rebuild, so a checkbox/dropdown would
		# keep displaying the old value.
		_preserve_focus()
		refresh()
	return true

func _clear_cell_error(rid: String, cn: String) -> void:
	if status and status.text.begins_with("⚠ %s.%s:" % [rid, cn]):
		_say("")

func _on_resource_picked(p: String) -> void:
	# Armed on_set first: it names the exact cell (struct field,
	# nested element) res_target cannot. Legacy shape below is
	# the fallback for any pick armed without one.
	if _res_on_set.is_valid() and _res_focus.size() >= 5:
		var on_set := _res_on_set
		var target := _res_focus.duplicate()
		_res_on_set = Callable()
		_res_focus = []
		_apply_resource_pick(p, on_set, target)
		return
	if res_target.size() >= 2:
		var rid := str(res_target[0]); var cn := str(res_target[1])
		var idx := int(res_target[2]) if res_target.size() >= 3 else -1
		var in_panel := bool(res_target[3]) if res_target.size() >= 4 else false
		# _array_op/_set_cell read origin from focus, which the
		# file dialog took; restore the captured origin first.
		_focus_in_panel = in_panel
		if idx < 0:
			_set_cell(rid, cn, p)
			_queue_focus(rid, _focus_col_for(cn), in_panel)
			refresh()
		else:
			_array_op(rid, cn, func(): return table.set_element(rid, cn, idx, p), true, "", idx)

## Undo/redo snapshots live in datum_editor_undo.gd
## (static, host-passed); these wrappers keep the
## editor's names.

func _snapshot(key: String = "") -> bool:
	return EditorUndo._snapshot(self, key)

func _discard_snapshot() -> void:
	EditorUndo._discard_snapshot(self)

func _sync_undo_btns() -> void:
	EditorDialogs._sync_undo_btns(undo_stack, redo_stack, undo_btn, redo_btn, locked)

static func _exact_same(a: Variant, b: Variant) -> bool:
	return EditorUndo._exact_same(a, b)

func _state_matches_snapshot() -> bool:
	return EditorUndo._state_matches_snapshot(self)

func _discard_if_unchanged(pushed: bool) -> bool:
	return EditorUndo._discard_if_unchanged(self, pushed)

func _preserve_focus_pos() -> void:
	EditorUndo._preserve_focus_pos(self)

func undo() -> void:
	EditorUndo.undo(self)

func redo() -> void:
	EditorUndo.redo(self)

## Ctrl+Up/Down: jump to the first/last shown row (same column,
## crossing pages) — PageUp/PageDown alone made the end of a
## 10k-row table a hundred presses away.
func _jump_row_edge(last: bool) -> void:
	if _commit_refused(): return
	var ids: Array = []
	for r in _filtered_rows():
		if r is Dictionary: ids.append(str(r.get("id", "")))
	if ids.is_empty():
		_say("No rows shown to jump to.")
		return
	var rid := str(ids[ids.size() - 1] if last else ids[0])
	_follow_row(rid)
	_queue_focus(rid, _focused_col)
	refresh()

## Esc chain: cancel a pending cell edit, then clear the selection, then the
## search, then a Filter / Invalid only view, then a Category filter view.
## Returns true when a step ran. Shared by _unhandled_key_input, cell
## LineEdits and the search box, which consume Esc themselves even when
## there is no edit to cancel — from a text cell (or search) the chain would
## otherwise be unreachable. From search, layers peel staying in the search
## box (the next Esc peels the next layer, the last one leaves search — see
## _leave_search); a cell edit left behind is not cancelled from search, it
## committed on the click away already.
func _handle_escape(from_search: bool = false) -> bool:
	if not from_search and _focused_custom \
			and is_instance_valid(_focused_custom) \
			and _focused_custom.has_meta("datum_cancel") \
			and bool((_focused_custom.get_meta("datum_cancel") as Callable).call()):
		return true
	if not from_search and _focused_line \
			and is_instance_valid(_focused_line) \
			and _focused_line.has_meta("datum_cancel") \
			and bool((_focused_line.get_meta("datum_cancel") as Callable).call()):
		return true
	if not selected.is_empty():
		selected.clear()
		_preserve_focus()
		refresh()
		_say("Selection cleared.")
		if from_search:
			search.grab_focus.call_deferred()
		return true
	if search and search.text != "":
		# Stay on the row being edited instead of resetting to
		# page 1 with focus dropped by the rebuild.
		search.text = ""; search_timer.stop()
		if _focused_row_known() and table.has_row(_focused_rid):
			_follow_row(_focused_rid)
			_queue_focus(_focused_rid, _focused_col)
		else:
			page = 0
		refresh()
		_say("Search cleared.")
		if from_search:
			search.grab_focus.call_deferred()
		return true
	if not filter_conditions.is_empty() or invalid_only:
		# A Filter / Invalid only view with no search text had
		# no keyboard way out (mouse to the Filter dialog /
		# toggle only).
		_clear_view_filters()
		if _focused_row_known() and table.has_row(_focused_rid):
			_follow_row(_focused_rid)
			_queue_focus(_focused_rid, _focused_col)
		else:
			page = 0
		refresh()
		_say("Filter cleared — showing all rows.")
		if from_search:
			search.grab_focus.call_deferred()
		return true
	if _category_filter_set:
		# Columns hidden by the category filter had no Esc way
		# back at all: the chain stopped at Filter, so a grid
		# showing only id + ops (category matching nothing)
		# read as lost columns, with the Edit menu the only
		# action out. Rows never moved, so the page stays put.
		category_filter = ""
		_category_filter_set = false
		if _focused_row_known() and table.has_row(_focused_rid):
			_preserve_focus()
		elif not from_search:
			_focus_first_shown(0)
		refresh()
		_say("Category filter cleared — showing all columns.")
		if from_search:
			search.grab_focus.call_deferred()
		return true
	if _sort_view_only and _has_sort:
		# A locked (view-only) sort had no way back to stored
		# order: header clicks cycled asc/desc forever and the
		# Esc chain stopped at Category, so the view stayed
		# sorted even after unlocking.
		sort_col = ""
		_has_sort = false
		_sort_by_row_id = false
		_sort_view_only = false
		if _focused_row_known() and table.has_row(_focused_rid):
			_follow_row(_focused_rid)
			_queue_focus(_focused_rid, _focused_col)
		else:
			page = 0
		refresh()
		_say("View sort cleared — rows back in stored order.")
		if from_search:
			search.grab_focus.call_deferred()
		return true
	if _focused_row_known():
		# Last layer: the focused row itself. When rows fill the whole pane
		# there is no empty sheet to click away on, and Esc would otherwise
		# fall through doing nothing — the row stayed lit with no way to
		# deselect it (Unreal/Excel both deselect on Esc and on clicking
		# outside the rows).
		_clear_grid_focus()
		_say("Row deselected.")
		if from_search:
			search.grab_focus.call_deferred()
		return true
	return false

## F2 / row menu "Rename row id": land on the row's id cell with
## the id selected, ready to type over. Without it, renaming
## means searching the id cell with the mouse — the one edit
## every new row needs, with no keyboard path and no menu entry.
func _focus_row_id(rid: String) -> void:
	_commit_focused()
	if _nav_suppressed:
		# Refused commit (possibly from the resolve just
		# before this call): stay on the bad cell instead
		# of jumping to the id and burying the refusal.
		_nav_suppressed = false
		return
	if not table.has_row(rid):
		_say("Click a row first, then F2 renames its id.")
		return
	_focused_rid = rid
	_has_focused_row = true
	_focused_col = 0
	_focused_col_name = ""
	if _row_local.has(rid):
		_focus_cell(int(_row_local[rid]), 0)
	else:
		# Row is on another page / outside the view: follow it
		# there instead of focusing whatever row is on screen.
		var cleared := _ensure_visible(rid)
		_queue_focus(rid, 0)
		refresh()
		if cleared:
			_say("Search/filter cleared so row '%s' is visible." % rid)
	# Select the whole id so typing replaces it (Enter/click-away
	# commits the rename, Esc cancels, as with a clicked id cell).
	var owner := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if owner is LineEdit and _grid_focused():
		(owner as LineEdit).select_all.call_deferred()

## Shift+F10 / Menu: the focused row's action menu.
func _open_row_menu() -> void:
	if _commit_refused(): return  # Shift+F10 over a bad cell
	if not (_focused_row_known() and table.has_row(_focused_rid)):
		_say("Click a row first, then Shift+F10 opens its row menu.")
		return
	var mb: MenuButton = _row_menus.get(_focused_rid)
	if mb and is_instance_valid(mb):
		mb.show_popup()
	else:
		_say("Row '%s' is not on this page — search or PageUp/PageDown to it, then Shift+F10." % _focused_rid)

## Right-click on a row's cells opens its row menu, and on a
## column header panel its column menu — spreadsheet muscle
## memory. Answering only on the ops column / header name
## button would leave right-clicking the data itself (the
## obvious target) doing nothing. Text cells keep their own
## right-click (cut/copy/paste): the LineEdit accepts it
## before it can propagate to the panel.
func _wire_row_context(panel: Control, rid: String) -> void:
	panel.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed \
				and event.button_index == MOUSE_BUTTON_RIGHT:
			var mb: MenuButton = _row_menus.get(rid)
			if mb and is_instance_valid(mb):
				panel.accept_event()
				_popup_menu_at(mb, event.global_position))

func _wire_col_context(panel: Control, cn: String) -> void:
	panel.gui_input.connect(func(event):
		# Mid column-drag (left held, edge moving) a
		# right-click opened the column menu over the drag
		# and left the resize state hanging behind it.
		if not _col_drag.is_empty():
			return
		if event is InputEventMouseButton and event.pressed \
				and event.button_index == MOUSE_BUTTON_RIGHT:
			var mb: MenuButton = _col_menus.get(cn)
			if mb and is_instance_valid(mb):
				panel.accept_event()
				_popup_menu_at(mb, event.global_position))

## Ctrl+Shift+F10 / Ctrl+Menu: the focused column's menu.
func _open_col_menu() -> void:
	if _commit_refused(): return  # Ctrl+Shift+F10 over a bad cell
	if not _focused_row_known() or _focused_col < 1:
		_say("Click a data cell first, then Ctrl+Shift+F10 opens its column menu.")
		return
	var mb: MenuButton = _col_menus.get(_focused_col_name)
	if mb and is_instance_valid(mb):
		mb.show_popup()
	else:
		_say("Column '%s' is hidden by the category filter — clear it (Edit menu) to reach its menu." % _focused_col_name)

## Every dialog this screen owns, in ONE list. Three hand-kept
## copies of this list drifted apart: the keyboard guard below
## missed the conditional-format / category / history /
## export-columns / curve-cell / gradient-cell / clear-rows
## dialogs, so Ctrl+Enter / Ctrl+Z / Delete edited rows behind
## them, and the table-swap reset missed clear-rows, so its
## confirm could clear the NEXT table. New dialogs join here
## and every consumer (guard, reset, cancel focus) follows.
func _all_dialogs() -> Array:
	return [col_dialog, fill_dialog, retype_dialog, help_dialog,
		palette_dialog,
		validation_dialog, replace_dialog, stats_dialog,
		filter_dialog, bulk_dialog, rename_dialog, sheets_dialog, new_table_dialog,
		rename_row_dialog, rename_refs_dialog,
		compare_dialog, curve_dialog, pivot_dialog,
		cond_dialog, category_dialog, history_dialog,
		relationship_dialog,
		export_cols_dialog, curve_cell_dialog,
		gradient_cell_dialog, tex_grid_dialog,
		loc_dialog, loc_dir_dialog,
		confirm_dialog, clear_rows_dialog,
		_browser_delete_dialog,
		open_dialog, save_dialog, csv_dialog, res_dialog,
		gen_dialog, ref_dialog, compare_file_dialog,
		merge_preview_dialog,
		migration_dialog, migration_file_dialog,
		new_table_schema_dialog]

func _all_dialogs_closing() -> bool:
	var any_visible := false
	for d in _all_dialogs():
		if d and (d as Window).visible:
			any_visible = true
			if not (d as Window).has_meta("datum_closing"):
				return false
	return any_visible

func _any_dialog_open() -> bool:
	for d in _all_dialogs():
		if d and (d as Window).visible:
			return true
	return false

## Shortcut notes (Godot 4 editor): these run in _unhandled_key_input and
## only while this main screen is visible, so a focused LineEdit keeps its
## own Ctrl+Z/C/V text editing, and the 2D/3D/Script screens keep theirs
## (Ctrl+H script replace, Ctrl+D duplicate node — deliberately not reused
## here). Ctrl+S/A/X/C/V and Delete are the exceptions: Godot's scene
## shortcuts for them win the shortcut phase over _unhandled_key_input, so
## _input intercepts them while this screen shows. Add Column is
## Ctrl+Alt+Enter: the Ctrl+Enter = Add Row family (Ctrl+Shift+Enter inserts
## a row), with no Godot editor or LineEdit binding to steal — unlike
## Ctrl+N/O/P (scene ops) or Ctrl+Shift+C, which a user could reasonably
## expect elsewhere. Ctrl+S must save THIS table while the Datum screen is
## shown. In _unhandled_key_input it would never arrive: the Godot editor's
## own scene-save shortcut (and a focused cell LineEdit) consume it first,
## so Ctrl+S would appear broken and only File > Save would work. _input
## runs before both; the visible guard keeps other screens' Ctrl+S
## untouched, and an open dialog keeps its own keyboard. Ctrl+Shift+S is
## Save As (choose name/location again).
##
## True when the chord was Datum's to consume. Called by
## this screen's _input and by the plugin's root-level
## SaveGuard (which hears _input before any other main
## screen, so a hidden screen carrying visible=true can
## never save its file, and Godot can never save the 3D
## scene, while Datum is active). While Datum is active
## the chord is ALWAYS consumed — table view saves the
## table, Project Tables saves nothing (not the hidden
## table behind the cards, not anything else), and an
## open Datum dialog keeps it from leaking to the scene.
func _handle_save_chord(event: InputEvent) -> bool:
	# is_visible_in_tree, not visible: a hidden parent
	# screen left visible=true and Ctrl+S saved behind it.
	if not is_visible_in_tree() \
			or not (event is InputEventKey) \
			or not event.pressed or event.echo:
		return false
	var key := event as InputEventKey
	if OS.get_name() == "macOS" and key.meta_pressed \
			and not key.ctrl_pressed:
		key = key.duplicate() as InputEventKey
		key.ctrl_pressed = true
		key.meta_pressed = false
	# keycode OR physical: on a non-Latin layout (Arabic) one
	# of the two stops being KEY_S depending on the platform,
	# and Ctrl+S would silently do nothing.
	if not (key.ctrl_pressed and not key.alt_pressed \
			and not key.meta_pressed \
			and (key.physical_keycode == KEY_S \
				or key.keycode == KEY_S)):
		return false
	if _any_dialog_open():
		# A dialog mid-close-animation owns nothing: the
		# user already confirmed it away and pressed
		# Ctrl+S for the table behind it. Queue the save
		# for when the fade lands instead of swallowing it.
		# A dialog still open owns the chord either way —
		# returning unhandled let it fall through to
		# Godot's scene save / another addon's screen.
		if _all_dialogs_closing():
			# Bound to THIS table showing: the pending action
			# behind the closing dialog may switch tables or
			# open the next dialog inside the wait, and an
			# unbound timer then saved the wrong table (or
			# popped Save As over an exclusive dialog).
			var as_dialog := key.shift_pressed
			var save_gen := _table_gen
			var save_ref := table
			var save_path := path
			var save_browser := _browser_open
			get_tree().create_timer(0.25).timeout.connect(
				func(): _deferred_save_chord(as_dialog,
					save_gen, save_ref, save_path,
					save_browser, 4),
				CONNECT_ONE_SHOT)
		return true
	if _browser_open:
		# Name the table waiting behind the cards: a flat
		# "open a table" read as if the dirty table behind
		# Project Tables did not exist (or had been saved).
		if _has_open_table and table and dirty:
			_say("'%s' has unsaved changes behind Project Tables — Back (Esc) to it, then Ctrl+S saves." % table.table_name)
		elif _has_open_table and table:
			_say("'%s' is already saved — Back (Esc) to it to keep editing." % table.table_name)
		else:
			_say("Open or create a table first — nothing to save in Project Tables.")
		return true
	if key.shift_pressed:
		if not _commit_refused():
			_popup_save_dialog()
	else:
		save_table()
	return true

## The queued Ctrl+S from _handle_save_chord, once the
## closing dialog's fade should be done. Drops silently
## when the table showing changed under it (generation,
## object or path) or a fresh dialog opened meanwhile;
## a dialog still fading re-queues briefly instead of
## swallowing the save the user asked for.
func _deferred_save_chord(as_dialog: bool, save_gen: int,
		save_ref: DatumTable, save_path: String,
		save_browser: bool, tries: int) -> void:
	if save_gen != _table_gen or table != save_ref \
			or path != save_path \
			or _browser_open != save_browser:
		return
	if _any_dialog_open():
		if _all_dialogs_closing() and tries > 0:
			get_tree().create_timer(0.25).timeout.connect(
				func(): _deferred_save_chord(as_dialog,
					save_gen, save_ref, save_path,
					save_browser, tries - 1),
				CONNECT_ONE_SHOT)
		return
	if _browser_open:
		return  # pressed over the cards; nothing was armed
	if as_dialog:
		if not _commit_refused():
			_popup_save_dialog()
	else:
		save_table()

func _input(event: InputEvent) -> void:
	# Click-away deselect, before the GUI sees the press:
	# inert surfaces clear cell focus, action controls and
	# fields keep it (see EditorFocus._click_away_input).
	EditorFocus._click_away_input(self, event)
	# Esc mid-drag cancels the resize (Excel): the widths
	# from before the press come back, frozen columns
	# included, and the release that follows is a no-op.
	if not _col_drag.is_empty() and is_visible_in_tree() \
			and event is InputEventKey \
			and (event as InputEventKey).pressed \
			and not (event as InputEventKey).echo \
			and (event as InputEventKey).keycode == KEY_ESCAPE:
		_col_widths = (_col_drag.get("prev_widths", {})
			as Dictionary).duplicate()
		_col_drag = {}
		_clear_drag_line()
		DisplayServer.cursor_set_shape(
			DisplayServer.CURSOR_ARROW)
		_preserve_focus()
		refresh()
		_say("Column resize cancelled.")
		get_viewport().set_input_as_handled()
		return
	# Column-resize drags must end wherever the button is
	# released and keep tracking outside the grip: GUI capture
	# normally delivers both to the grip, but a rebuild or a
	# frozen-id offset can drop it, leaving a sticky drag.
	# Motion is idempotent with the grip's own handler.
	if not _col_drag.is_empty() and is_visible_in_tree() \
			and (event is InputEventMouseMotion
				or event is InputEventMouseButton):
		var cn := str(_col_drag.get("cn", ""))
		var panel: Control = _col_header_panels.get(cn)
		if panel and is_instance_valid(panel):
			_col_grip_input(cn, panel, event)
	if _handle_save_chord(event):
		get_viewport().set_input_as_handled()
		return
	if not is_visible_in_tree() \
			or not (event is InputEventKey) \
			or not event.pressed or event.echo:
		return
	var key := event as InputEventKey
	if OS.get_name() == "macOS" and key.meta_pressed \
			and not key.ctrl_pressed:
		key = key.duplicate() as InputEventKey
		key.ctrl_pressed = true
		key.meta_pressed = false
	if _any_dialog_open():
		return  # a modal dialog owns the keyboard
	# Ctrl+A / Ctrl+X / Delete are Godot scene shortcuts (Add
	# Child Node / Cut Node / Delete Node) and the editor's
	# shortcut phase beats _unhandled_key_input: without the
	# intercept, Ctrl+A from the toolbar would open Create New
	# Node instead of selecting rows, and Delete with rows
	# selected would ask to delete the selected scene node
	# instead of the rows. Intercept here like Ctrl+S, but
	# only when focus is not editable text: a focused
	# cell/search/Row Editor field consumes these itself
	# (select/cut/delete text), and stealing them would break
	# typing. The browser screen is covered too, so its rows
	# never trigger scene edits either.
	var focus := get_viewport().gui_get_focus_owner()
	var text_focus: bool = (focus is LineEdit \
			and (focus as LineEdit).editable) \
		or (focus is TextEdit and (focus as TextEdit).editable)
	if text_focus:
		return
	if key.ctrl_pressed and not key.shift_pressed \
			and not key.alt_pressed and not key.meta_pressed \
			and key.physical_keycode == KEY_A:
		get_viewport().set_input_as_handled()
		if _browser_open:
			_browser_landing_target().grab_focus()
			if _browser_landing_target() == _browser_search:
				_browser_search.select_all()
		else:
			select_shown()
	elif key.ctrl_pressed and not key.shift_pressed \
			and not key.alt_pressed and not key.meta_pressed \
			and key.physical_keycode == KEY_X:
		get_viewport().set_input_as_handled()
		if not _browser_open:
			cut_selected_tsv()
	elif key.ctrl_pressed and not key.shift_pressed \
			and not key.alt_pressed and not key.meta_pressed \
			and key.physical_keycode in [KEY_C, KEY_V]:
		# Same scene-shortcut family as Ctrl+A/X above: Copy /
		# Paste Node must not win over row copy/paste while
		# Datum shows (and must not paste a node over the
		# browser cards). Text focus returned earlier, so
		# cell/search text copy/paste is untouched.
		get_viewport().set_input_as_handled()
		if not _browser_open:
			if key.physical_keycode == KEY_C:
				copy_rows_tsv()
			else:
				paste_rows_tsv()
	elif not key.ctrl_pressed and not key.alt_pressed \
			and not key.meta_pressed and not key.shift_pressed \
			and key.keycode == KEY_DELETE:
		get_viewport().set_input_as_handled()
		if _browser_open:
			pass  # cards are not scene nodes; nothing to delete
		elif not selected.is_empty():
			delete_selected()
		elif not _clear_focused_cell():
			_say("Select rows first — Delete removes them; " \
				+ "with none selected it resets the focused cell.")

func _unhandled_key_input(event: InputEvent) -> void:
	# is_visible_in_tree, not visible: when another main
	# screen shows, this screen can stay visible=true under
	# a hidden parent and ate Ctrl+Z/Delete/Ctrl+Enter…
	# from the 2D/3D/Script screens (same root cause the
	# Ctrl+S chord and _input already guard against).
	if not is_visible_in_tree() or not (event is InputEventKey) or not event.pressed:
		return
	# macOS: Cmd acts as Ctrl for Datum shortcuts (labels say
	# Ctrl; both work there). Normalize once here.
	if OS.get_name() == "macOS" and event.meta_pressed \
			and not event.ctrl_pressed:
		event = event.duplicate() as InputEventKey
		event.ctrl_pressed = true
		event.meta_pressed = false
	if _any_dialog_open():
		# A modal dialog owns the keyboard. Checking only F2 would let
		# Ctrl+Z/Delete/Ctrl+Enter/Alt+arrows/Esc edit, delete and reorder
		# rows behind the dialog (and Ctrl+H stack a second exclusive
		# window).
		return
	if _browser_open:
		# The browser is showing: editor shortcuts must not edit
		# the hidden table behind it. Ctrl+F searches the rows,
		# Esc goes back.
		if event.ctrl_pressed and not event.alt_pressed \
				and not event.shift_pressed \
				and not event.meta_pressed \
				and event.physical_keycode == KEY_F \
				and not event.echo:
			_browser_landing_target().grab_focus()
			if _browser_landing_target() == _browser_search:
				_browser_search.select_all()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_ESCAPE and not event.echo \
				and not event.ctrl_pressed \
				and not event.alt_pressed \
				and not event.shift_pressed \
				and not event.meta_pressed \
				and _has_open_table:
			_return_to_editor()
			get_viewport().set_input_as_handled()
		return
	if not event.echo and not _search_focused() \
			and not event.alt_pressed \
			and not event.meta_pressed \
			and ((event.keycode == KEY_MENU \
					and not event.shift_pressed) \
			or (event.keycode == KEY_F10 and event.shift_pressed)):
		# The row/column menus are FOCUS_NONE (Tab stays in
		# cells), so Edit column / Fill / Statistics / Delete
		# column were mouse-only. Standard context-menu keys:
		# Shift+F10 / Menu = focused row's menu, Ctrl+ = the
		# focused column's.
		if event.ctrl_pressed:
			_open_col_menu()
		else:
			_open_row_menu()
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_F2 and not event.echo \
			and not event.ctrl_pressed and not event.alt_pressed \
			and not event.shift_pressed \
			and not event.meta_pressed and not _search_focused():
		# Plain F2 only, and never while a dialog owns the keyboard:
		# the grid behind a modal must not steal its keystrokes.
		if _focused_row_known() and table.has_row(_focused_rid):
			_focus_row_id(_focused_rid)
		else:
			_say("Click a row first, then F2 renames its id.")
		get_viewport().set_input_as_handled()
	elif event.ctrl_pressed and event.shift_pressed \
			and not event.alt_pressed and not event.meta_pressed \
			and event.physical_keycode == KEY_K and not event.echo:
		# Ctrl+Shift+K: Quick Actions palette. Ctrl+Shift+P is
		# Godot's command palette and the editor wins the shortcut
		# phase, so it cannot be Datum's chord; it opens Godot's
		# palette, where the Datum commands live.
		_open_palette()
		get_viewport().set_input_as_handled()
	elif event.ctrl_pressed and event.alt_pressed \
			and not event.shift_pressed and not event.meta_pressed \
			and event.physical_keycode in [KEY_ENTER, KEY_KP_ENTER] \
			and not event.echo:
		# Ctrl+Alt+Enter: Add Column (see the shortcut notes above). Works
		# from a cell and from search; the dialog commits any focused edit
		# first and refuses while locked.
		_open_col_dialog()
		get_viewport().set_input_as_handled()
	elif event.ctrl_pressed and not event.alt_pressed \
			and not event.meta_pressed:
		# Extra modifiers are not Datum chords: Ctrl+Shift+F/H/A and
		# Ctrl+Win+Z would otherwise trigger search/replace/select/undo.
		# Only the documented Shift chords (Z redo, S Save As, Enter insert,
		# D duplicate) carry Shift.
		if event.physical_keycode == KEY_Z and event.shift_pressed:
			redo(); get_viewport().set_input_as_handled()
		elif event.physical_keycode == KEY_Z:
			undo(); get_viewport().set_input_as_handled()
		elif event.physical_keycode == KEY_Y \
				and not event.shift_pressed:
			# Echo repeats, like Ctrl+Z / Ctrl+Shift+Z above:
			# holding Ctrl+Y redoes step by step.
			redo(); get_viewport().set_input_as_handled()
		elif event.physical_keycode == KEY_S and not event.echo:
			if event.shift_pressed:
				if not _commit_refused(): _popup_save_dialog()
			else:
				save_table()
			get_viewport().set_input_as_handled()
		elif event.physical_keycode == KEY_F \
				and not event.shift_pressed and not event.echo:
			if search.editable:
				search.grab_focus(); search.select_all()
			else:
				_say("No rows to search yet — + Add Row first.")
			get_viewport().set_input_as_handled()
		elif event.physical_keycode == KEY_H \
				and not event.shift_pressed and not event.echo:
			_open_replace_dialog()
			get_viewport().set_input_as_handled()
		elif event.physical_keycode == KEY_A \
				and not event.shift_pressed and not event.echo:
			# Select every row matching the search, not just this page.
			select_shown()
			get_viewport().set_input_as_handled()
		elif event.physical_keycode == KEY_C and not event.shift_pressed and not event.echo:
			# Row clipboard. A focused text cell consumes Ctrl+C/V
			# itself, so this only fires from grid/toolbar focus.
			copy_rows_tsv()
			get_viewport().set_input_as_handled()
		elif event.physical_keycode == KEY_V and not event.shift_pressed and not event.echo:
			paste_rows_tsv()
			get_viewport().set_input_as_handled()
		elif event.physical_keycode in [KEY_ENTER, KEY_KP_ENTER] and not event.echo \
				and not _search_focused():
			# Ctrl+Enter: new row at the end (focus lands on its id).
			# Ctrl+Shift+Enter: insert below the focused row instead.
			if event.shift_pressed and _focused_row_known() and table.has_row(_focused_rid):
				insert_row_relative(_focused_rid, false)
			else:
				add_row()
			get_viewport().set_input_as_handled()
		elif event.physical_keycode == KEY_D and event.shift_pressed and not event.echo \
				and not _search_focused():
			# Ctrl+D stays Godot's duplicate-node; Shift variant is ours.
			if _focused_row_known() and table.has_row(_focused_rid):
				duplicate_row_below(_focused_rid)
			else:
				_say("Click a row first, then Ctrl+Shift+D duplicates it.")
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_UP and not event.echo \
				and not event.shift_pressed \
				and not _search_focused():
			# Search box keeps its keys, like Ctrl+Left/Right
			# and Ctrl+Enter already guard: Ctrl+Up while
			# typing a search jumped the grid to row one.
			_jump_row_edge(false); get_viewport().set_input_as_handled()
		elif event.keycode == KEY_DOWN and not event.echo \
				and not event.shift_pressed \
				and not _search_focused():
			_jump_row_edge(true); get_viewport().set_input_as_handled()
		elif event.keycode in [KEY_LEFT, KEY_RIGHT] and not event.echo \
				and not event.shift_pressed and not _search_focused():
			# Horizontal twin of Ctrl+Up/Down for focus outside
			# a cell (inside one, _cell_key handles it; the
			# search box keeps its word-jump).
			if _focused_row_known() and _row_local.has(_focused_rid):
				_focus_cell(int(_row_local[_focused_rid]),
					0 if event.keycode == KEY_LEFT else 9999)
			else:
				_say("Click a row first, then Ctrl+Left/Right jumps across its columns.")
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_HOME and not event.echo \
				and not event.shift_pressed:
			# Keep the editing position across the jump (a focused
			# search box consumes Ctrl+Home itself, so this only
			# runs when focus is in the grid / on a toolbar control).
			if _grid_focused() and _focused_row_known() and _row_local.has(_focused_rid):
				_pending_focus_pos = [int(_row_local[_focused_rid]), _focused_col]
			set_page(0); get_viewport().set_input_as_handled()
		elif event.keycode == KEY_END and not event.echo \
				and not event.shift_pressed:
			if _grid_focused() and _focused_row_known() and _row_local.has(_focused_rid):
				_pending_focus_pos = [int(_row_local[_focused_rid]), _focused_col]
			set_page(_page_count(_filtered_rows().size()) - 1)
			get_viewport().set_input_as_handled()
	elif event.alt_pressed and not event.ctrl_pressed \
			and not event.shift_pressed \
			and not event.meta_pressed \
			and not _search_focused():
		# Move the focused row/column without leaving the keyboard;
		# focus follows so the chord can repeat — echo included:
		# holding Alt+Down walks the row down. Alt+arrows are not
		# consumed by LineEdit cell editors, so they reach here.
		if event.keycode == KEY_UP and _focused_row_known():
			_move_row(_focused_rid, -1); get_viewport().set_input_as_handled()
		elif event.keycode == KEY_DOWN and _focused_row_known():
			_move_row(_focused_rid, 1); get_viewport().set_input_as_handled()
		elif event.keycode == KEY_LEFT and _focused_row_known() and _focused_col >= 1:
			_move_column(_focused_col_name, -1); get_viewport().set_input_as_handled()
		elif event.keycode == KEY_RIGHT and _focused_row_known() and _focused_col >= 1:
			_move_column(_focused_col_name, 1); get_viewport().set_input_as_handled()
		elif event.keycode in [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]:
			# Silent no-op read as a broken shortcut.
			_say("Click a row first, then Alt+arrows move it." if not _focused_row_known()
				else "The id column cannot move — click a data cell, then Alt+Left/Right moves its column.")
			get_viewport().set_input_as_handled()
	elif event.keycode == KEY_PAGEDOWN \
			and not event.ctrl_pressed and not event.alt_pressed \
			and not event.shift_pressed \
			and not event.meta_pressed and not _search_focused():
		# Keep the editing position on the new page (from a text
		# cell _wire_nav already did; from a checkbox focus fell
		# to nothing).
		if _grid_focused() and _focused_row_known() and _row_local.has(_focused_rid):
			_pending_focus_pos = [int(_row_local[_focused_rid]), _focused_col]
		set_page(page + 1); get_viewport().set_input_as_handled()
	elif event.keycode == KEY_PAGEUP \
			and not event.ctrl_pressed and not event.alt_pressed \
			and not event.shift_pressed \
			and not event.meta_pressed and not _search_focused():
		if _grid_focused() and _focused_row_known() and _row_local.has(_focused_rid):
			_pending_focus_pos = [int(_row_local[_focused_rid]), _focused_col]
		set_page(page - 1); get_viewport().set_input_as_handled()
	elif not event.echo and event.keycode in [KEY_DELETE, KEY_BACKSPACE] \
			and not event.ctrl_pressed and not event.alt_pressed \
			and not event.shift_pressed \
			and not event.meta_pressed and not _search_focused():
		# Only reachable when no text field consumed the key first.
		if event.keycode == KEY_DELETE and not selected.is_empty():
			delete_selected()
			get_viewport().set_input_as_handled()
		elif _clear_focused_cell():  # known cell, even from toolbar focus
			get_viewport().set_input_as_handled()
	elif not event.echo and event.keycode == KEY_ESCAPE \
			and not event.ctrl_pressed and not event.alt_pressed \
			and not event.shift_pressed \
			and not event.meta_pressed:
		if _handle_escape():
			get_viewport().set_input_as_handled()

func _view_sorted(rows: Array) -> Array:
	return EditorText._view_sorted(table, sort_col, sort_asc, _sort_view_only, rows, _has_sort, _sort_by_row_id)

## The header arrow is a claim about the stored order. An
## edit that can break that order (add/insert/duplicate/
## move/paste rows, editing the sorted column, renaming an
## id under an id sort) clears the claim instead of leaving
## ↑ over unsorted rows; the next header click starts
## ascending again. A view-only sort re-sorts the view on
## every refresh, so its arrow stays true and is kept.
## cn names the edited column; null = row order itself.
## ("" is a real column name — the empty-name column —
## so it cannot double as the row-order sentinel.)
func _break_sort_indicator(cn: Variant = null,
		row_id: bool = false) -> void:
	# cn names a column edit; row_id=true names a row rename.
	# They break different claims while a real "id" column
	# exists: editing its cells cannot break a row-id sort,
	# and renaming a row cannot break the column's sort.
	if _has_sort and not _sort_view_only and (cn == null \
			or (str(cn) == sort_col and row_id == _sort_by_row_id)):
		sort_col = ""
		_has_sort = false
		_sort_by_row_id = false

## Header tooltip line naming the sort this column carries,
## so a view-only sort left over from a locked session does
## not read as the stored order after unlocking.
func _sort_state_hint(cn: String, row_id: bool = false) -> String:
	if not _has_sort or sort_col != cn or row_id != _sort_by_row_id:
		return ""
	return "\nSorted %s %s." % [
		"ascending" if sort_asc else "descending",
		"(view only — stored order unchanged; Esc clears it)"
		if _sort_view_only else "(stored order; Undo reverts)"]

## Reorder stored rows by row id (core comparator, stable),
## for the table whose real "id" column shadows the core's
## sort_rows_by("id"). "" = ok, like sort_rows_by.
func _sort_stored_by_row_id(ascending: bool) -> String:
	var decorated: Array = []
	for i in table.rows.size():
		var r = table.rows[i]
		decorated.append([DatumTable._name_text(r.get("id", ""))
			if r is Dictionary else "", i, r])
	DatumTable._sort_decorated(decorated, ascending, {})
	var reordered := false
	for i in decorated.size():
		if int(decorated[i][1]) != i:
			reordered = true
			break
	if not reordered:
		return ""
	table.rows = decorated.map(func(d): return d[2])
	table.rebuild_row_index()
	table.emit_changed()
	return ""

## column=true forces the real column when cn is "id" (the
## column header/menu); the pinned header's sort_by("id")
## means the row id, as it always has.
func sort_by(cn: String, dir: int = 0, column: bool = false) -> void:
	# Sorting reorders the stored rows, so it is an edit: snapshot it
	# (undoable) and mark dirty instead of changing data silently.
	# The ordering itself is the core's (DatumTable.sort_rows_by), the
	# same comparator sorted_rows uses — the editor's old ad-hoc
	# version ordered bools/colors/arrays by text form and flipped
	# equal rows when descending.
	var by_row_id := cn == "id" and not column
	if not by_row_id and not table.has_column(cn):
		_say("⚠ No such column: " + cn); return
	var same_target := _has_sort and sort_col == cn \
		and _sort_by_row_id == by_row_id
	if _commit_refused(): return  # sorting on the old value buries the refusal
	if locked:
		# Sort still works locked, as view order only: stored
		# rows are data, and reordering them is an edit.
		if dir == 0 and same_target and not sort_asc:
			# Third header click (asc -> desc -> stored order):
			# a view sort must be removable without unlocking,
			# like every database grid. Explicit menu directions
			# (dir != 0) never clear.
			sort_col = ""
			_has_sort = false
			_sort_by_row_id = false
			_sort_view_only = false
			page = 0
			_say("View sort cleared — rows back in stored order.")
			refresh()
			return
		if dir != 0:
			sort_col = cn; sort_asc = dir > 0
		elif same_target: sort_asc = not sort_asc
		else: sort_col = cn; sort_asc = true
		_has_sort = true
		_sort_by_row_id = by_row_id
		_sort_view_only = true
		page = 0
		_say("Sorted by %s %s (view only — workspace locked, stored order unchanged)." % [
			_sort_label(), "ascending" if sort_asc else "descending"])
		refresh()
		return
	_preserve_focus_pos()  # cursor stays on screen; rows move under it
	# Snapshot BEFORE clearing the view-only flag: a view
	# sort left over from a locked session is the state
	# Undo must return to. Clearing first recorded it as
	# a stored-order sort, so Undo restored the unsorted
	# stored rows under a header arrow claiming they were
	# sorted (and the shown rows followed the stored
	# order, not the arrow).
	var pushed := _snapshot()
	_sort_view_only = false
	page = 0
	if dir != 0:
		sort_col = cn; sort_asc = dir > 0
	elif same_target: sort_asc = not sort_asc
	else: sort_col = cn; sort_asc = true
	_has_sort = true
	_sort_by_row_id = by_row_id
	# Row-id sort with a real "id" column present: the core's
	# sort_rows_by("id") orders by that column, so reorder
	# the stored rows here with the core comparator.
	var err := _sort_stored_by_row_id(sort_asc) if by_row_id \
		and table.has_column("id") else table.sort_rows_by(cn, sort_asc)
	if err != "":
		if pushed: _discard_snapshot()
		_say("⚠ " + err)
	elif _discard_if_unchanged(pushed):
		# Already in that order: keep the header arrow, but a sort
		# that moved nothing must not dirty the table or bury real
		# edits under an empty undo step.
		_say("Already sorted by %s %s — nothing changed." % [_sort_label(), "ascending" if sort_asc else "descending"])
	else:
		_say("Sorted by %s %s (Undo to revert)." % [_sort_label(), "ascending" if sort_asc else "descending"])
	refresh()

func _on_generate_row_class() -> void:
	if _commit_refused(): return
	var res := Codegen.generate_source(table)
	if not res.ok:
		_say("⚠ Cannot generate row class: " + str(res.error)); return
	gen_mode = "row"
	gen_dialog.title = "Generate Row Class (.gd)"
	gen_dialog.current_path = Codegen.default_path_for(table)
	gen_dialog.popup_centered_ratio(0.6)

func _on_export_row_id_enum() -> void:
	if _commit_refused(): return
	var res := Codegen.generate_row_id_enum_source(table)
	if not res.ok:
		_say("⚠ Cannot export row id enum: " + str(res.error)); return
	gen_mode = "id"
	gen_dialog.title = "Export Row Id Enum (.gd)"
	gen_dialog.current_path = Codegen.default_id_path_for(table)
	gen_dialog.popup_centered_ratio(0.6)

func _on_row_class_picked(p: String) -> void:
	var res: Dictionary = Codegen.generate_row_id_enum_to_file(table, p) \
		if gen_mode == "id" else Codegen.generate_to_file(table, p)
	if not res.ok:
		_say("⚠ %s not generated: %s" % [
			"Row id enum" if gen_mode == "id" else "Row class", str(res.error)])
		return
	if Engine.is_editor_hint():
		var ei = Engine.get_singleton("EditorInterface")
		if ei and ei.has_method("get_resource_filesystem"):
			ei.get_resource_filesystem().scan()
	if gen_mode == "id":
		_say("Generated %s → %s   Use: var id: %s.Id = %s.Id.<ROW>  /  %s.value_of(id)"
			% [res.class_name, p, res.class_name, res.class_name, res.class_name])
	else:
		var warn := ""
		if not (res.get("warnings", []) as Array).is_empty():
			warn = "  ⚠ " + "; ".join(res.warnings)
		_say("Generated %s → %s   Use: var row: %s = %s.from_table(table, \"row_id\")  /  %s.all_from_table(table)%s"
			% [res.class_name, p, res.class_name, res.class_name, res.class_name, warn])
