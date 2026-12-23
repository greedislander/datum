# Query Tools

`DatumQuery` (`addons/datum/datum_query.gd`) filters, sorts
and groups a `DatumTable`, so game code does not hand-roll
that work over `all_rows()`:

```gdscript
var table = Datum.table("res://data/weapons.tres")
var rows = DatumQuery.from_table(table) \
    .where("damage", ">=", 10) \
    .where("rarity", "in", ["rare", "epic"]) \
    .order_by("damage", true) \
    .limit(5) \
    .all()
```

Queries are table-based: load with `Datum.table(path)`
first, then `DatumQuery.from_table(table)` (or `DatumQuery.new(table)`).
A query is a reusable value — builder calls mutate and return
the same query, terminals may be called repeatedly and never
consume it, and `reset()` clears every clause while keeping
the table. Rows are the usual row Dictionaries: missing cells
read as the column default, and `"id"` is always present and
is a valid column everywhere a column is named.

## Filtering

`where(column, op, value)` conditions AND together, in call
order. Op case and surrounding space are ignored, like
`query_rows`, aggregate funcs and pivot agg:

| Op | Meaning |
|---|---|
| `=`, `!=`, `>`, `>=`, `<`, `<=` | Comparison (aliases `eq`, `ne`, `gt`, `gte`, `lt`, `lte`, `==`, `<>`) |
| `contains` | Substring for text cells (case-sensitive), membership for array cells, key presence for dictionary cells |
| `in`, `not_in` | Cell equals any / none of an Array of candidates |
| `empty`, `not_empty` | Cell is empty by the table definition: null, blank/whitespace-only text, `[]`, `{}`, or a cleared curve/gradient (takes no value) |

```gdscript
DatumQuery.from_table(table).where("tags", "contains", "sharp").all()
DatumQuery.from_table(table).where("material", "empty").ids()
DatumQuery.from_table(table).where_callable(
    func(row): return int(row.damage) % 2 == 0).all()
```

`where_callable(predicate, label = "")` keeps rows where
`predicate(row)` is truthy. The predicate receives its own
copy of the row Dictionary and must take exactly one argument.
A predicate that script-errors reads back as `null` — falsy —
so that row is excluded and the query does not crash.

Comparisons read values as the column type. `"true"` on a
bool column, `"Rare"` on an enum and `"#ff0000"` on a color
all match their value. Numbers compare as numbers, so
`12 = 12.0 = "12"` when one side is a real number, while two
strings compare as strings (`"012" != "12"`).
Ordering strings uses natural order (`item2 < item10`).
Enum cells order by option order, not spelling, in `where`,
`order_by`, aggregates and the editor grid alike.
A null cell only equals null.

A value that cannot be read as the column type is refused by
name in `errors()`, and every terminal returns its empty
result. It never silently matches nothing. The same rules
apply to `DatumTable.query_rows`, `find_rows`, `find_first`
and `count_rows`: `contains` is case-sensitive there too,
and a null query value matches only a stored null cell.

## Ordering and windows

```gdscript
DatumQuery.from_table(table) \
    .order_by("rarity")          # first key
    .order_by_desc("damage")     # tie-break key
    .offset(10)                  # skip after ordering
    .limit(5)                    # at most 5 (0 = empty result)
    .all()
```

Sorting is stable: equal rows keep table order in both
directions. Nulls sort first ascending, last descending.

## Terminals

| Terminal | Returns |
|---|---|
| `all()` | Matching row Dictionaries (group rows when grouped) |
| `first()` | First matching row, `{}` when none |
| `count()` | Matching row count — limit/offset/order/select/join do not shrink it; grouped, it is the group count |
| `exists()` | `count() > 0` |
| `ids()` | Matching row ids in result order (offset/limit apply) |
| `values(column)` | Distinct values of a column among matching rows |
| `aggregate(spec)` | Aggregates (below) |

## Select, distinct, values

```gdscript
var slim = DatumQuery.from_table(table) \
    .select(["name", "damage"]).all()   # each row: {id, name, damage}
DatumQuery.from_table(table).select([])     # clears back to every column

var first_per_rarity = DatumQuery.from_table(table) \
    .distinct("rarity").all()           # first row per rarity
var rarities = DatumQuery.from_table(table).values("rarity")
# ["rare", "common", "epic"] — first-appearance order
```

`select(columns)` projects only those columns plus `id`.
`distinct(column)` keeps the first row per distinct value
(after `where`/`order`, before `limit`/`offset`);
`values(column)` returns the distinct values themselves, and
`values()` with no argument uses the `distinct()` column.

## Grouping and aggregates

```gdscript
var by_rarity = DatumQuery.from_table(table).group_by("rarity").all()
# [{rarity: "rare", count: 3, ids: ["sword", "axe", "club"]}, ...]

var grouped: Array = DatumQuery.from_table(table).group_by("rarity") \
    .aggregate({"count": "count", "total": ["sum", "damage"],
        "avg": ["avg", "damage"], "hi": ["max", "damage"]})
# [{rarity: "rare", count: 3, total: 39, avg: 13.0, hi: 15,
#   ids: [...]}, ...]

var totals: Dictionary = DatumQuery.from_table(table).aggregate(
    {"count": "count", "total": ["sum", "damage"],
     "avg": {"func": "avg", "column": "damage"},
     "priced": ["count", "material"]})
```

An aggregate spec maps output names to `"count"`,
`[func, column]`, or `{func, column}`; funcs are `count`,
`sum`, `avg`, `min`, `max`. `count` may name a column to count
non-empty cells; the others must name one. `aggregate()` with
no spec is just `{"count": n}`. Note the `Array` / `Dictionary`
annotations above: `aggregate()` returns either shape, so
`:=` inference needs the type spelled out.

Aggregates see every matching row. Limit, offset, order,
select and join do not apply; `distinct` does.
`sum` of no numeric cells is `0`. `avg`, `min` and `max` of
none is `null`. Non-numeric cells are skipped.
One-number shortcuts: `sum_of(column)`, `avg_of(column)`,
`min_of(column)`, `max_of(column)`. Grouped queries use
`aggregate(spec)`.

Groups keep first-appearance order unless ordered by the
group column. `limit` / `offset` apply to group rows in
`all()`. `group_by` cannot combine with `select`,
`join_ref` or `distinct`, and an `order_by` key other than
the group column is refused by name.
Aggregate output names may not collide with the group
column or `ids`.

## Joining refs

`join_ref(column, other_table, prefix = "")` resolves a ref
column against another table. Each output row gains
`<prefix>id` and `<prefix><field>` for every column of the
other table; the prefix defaults to `"<column>_"`.

```gdscript
var joined = DatumQuery.from_table(weapons) \
    .where("id", "=", "sword") \
    .join_ref("material", materials) \
    .first()
# joined.material_id == "iron", joined.material_name == "Iron",
# joined.material_hardness == 8
```

It is a left join: rows are never dropped. An empty or
dangling ref keeps `<prefix>id` as the stored id (`""` when
empty) with every other joined field `null`. Filtering and
ordering still speak base-table columns only; joined fields
are always included, even under `select`. Several joins may
chain, each with its own prefix.

## Errors

A bad query does not crash or half-apply. An unknown
column or operator, a bad predicate, a negative limit/offset,
an illegal combination, or an invalid aggregate spec is
refused **by name** in `errors()`, and every terminal then
returns its empty result (`[]` / `{}` / `0` / `null`):

```gdscript
var query = DatumQuery.from_table(table).where("damge", ">", 5)
query.all()      # []
query.errors()   # ["DatumQuery: unknown column 'damge' in where() (columns: ...)"]
query.is_valid() # false
query.has_errors() # true
```

Column checks are live: adding the missing column to the table
clears its error. Structural errors (unknown operator, bad
Callable, negative limit) stay until `reset()`. A null or
non-`DatumTable` table produces a query whose `errors()` names
the problem and whose terminals return empty results.

`describe()` returns the builder state as plain data
(callables reduced to labels) for editor tooling and
debugging; `str(query)` names the table and condition count.

Sum overflow, a join field that would overwrite a column,
and an empty distinct or group-by column are also refused
by name.

## Filtered picks, pagination, reshaping

`DatumTable.pick_random()` always picks over the whole table.
The query terminals pick over the rows the query matches,
so a filtered pool is one line:

```gdscript
var quest = DatumQuery.from_table(quests) \
    .where("done", "=", false).pick_random(rng)
var three = DatumQuery.from_table(quests).sample(3, rng)
```

`where()` and `distinct()` define the pool.
`limit()` / `offset()` do not shrink it.
`select()` / `join_ref()` shape the rows handed back.
`group_by()` is refused by name: there is no single row
to pick. Pass a seeded `RandomNumberGenerator` for
reproducible picks, or omit it for the global RNG.

- `pick_random(rng = null)` — one matching row uniformly, or
  `{}` when nothing matches (not an error).
- `sample(n, rng = null)` — `n` distinct matching rows
  uniformly without replacement; `n` past the pool returns
  the whole pool shuffled, `sample(0)` is `[]`, negative is
  refused by name.

Pagination, without doing the page maths at every call site:

```gdscript
var page2 = DatumQuery.from_table(items).order_by("name") \
    .page(2, 20).all()        # exactly offset(20).limit(20)

var result: Dictionary = DatumQuery.from_table(items) \
    .order_by("name").paginate(20, 2)
# {rows: [...], total: 137, page: 2, per_page: 20, pages: 7,
#  has_prev: true, has_next: true}
```

`page(page_number, per_page)` is a 1-based builder window.
Invalid numbers are refused by name.
`paginate(per_page, page_number = 1)` is the terminal form,
with pager metadata. A builder `limit()` / `offset()` /
`page()` does not shrink it. The page is not clamped: past
the end, `rows` is `[]` and `has_next` is false.
`pages` is 0 when nothing matches.

Two more terminals, for lookup-shaped code:

```gdscript
var names = DatumQuery.from_table(items).pluck("name")
# every value in result order, duplicates/nulls kept
# (offset/limit apply, like ids(); distinct values: values())

var by_id: Dictionary = DatumQuery.from_table(items).index_by()
var by_sku: Dictionary = DatumQuery.from_table(items).index_by("sku")
# {key: row, ...}; a later duplicate key overwrites the earlier
```

`index_by()` honours `select()`, `join_ref()` and the window,
like `all()`. Array and Dictionary cell values cannot key a
lookup and are refused by name. `null` is a legal key.
