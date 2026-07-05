# KQL Query Performance Patterns

## The golden rule: filter early, project late

Every row that passes a `where` clause must be processed by subsequent operators. Filtering removes rows from the pipeline as early as possible. Projecting removes columns — do it last so earlier operators have access to all columns.

```kql
// Bad — project removes columns before where can use them
TableName
| project TimeGenerated, Level, Message
| where Level == "Error"    -- can't use columns that were dropped

// Good
TableName
| where Level == "Error"
| project TimeGenerated, Message
```

## Always filter TimeGenerated first on large tables

`TimeGenerated` is the primary partition key in Log Analytics. Filtering it first lets the engine skip entire time shards.

```kql
// Always do this first on any big table
| where TimeGenerated > ago(24h)
```

Use `between` for bounded ranges:
```kql
| where TimeGenerated between (datetime(2026-05-01) .. datetime(2026-05-07))
```

## String matching: has vs contains

| Operator | Index used | Notes |
|----------|-----------|-------|
| `has` | Yes (term index) | Whole-word match, fast |
| `has_any(list)` | Yes | Any of the terms |
| `startswith` | Yes | Prefix match |
| `contains` | No | Substring scan, slow on large tables |
| `matches regex` | No | Always slow — use only when necessary |

```kql
// Slow
| where Message contains "timeout"

// Fast — "timeout" is a complete word here
| where Message has "timeout"

// Fast — multiple terms
| where Message has_any ("timeout", "connection refused", "429")
```

## Case sensitivity

`==` is case-sensitive and uses indexes. `=~` is case-insensitive but slower.

```kql
// Slower — case-insensitive
| where Computer =~ "MYSERVER"

// Faster — if casing is predictable
| where Computer == "myserver"

// Best — normalise at query time once
| extend ComputerLower = tolower(Computer)
| where ComputerLower == "myserver"
```

## Avoid row-level function calls in where clauses when possible

Functions applied to every row before filtering defeat index optimisation.

```kql
// Slow — tostring() runs on every row
| where tostring(ResultCode) == "500"

// Fast — compare native type
| where ResultCode == 500
```

## Use materialize() for repeated subqueries

If the same subquery appears more than once (e.g. as both the left and right side of a join, or in a union), wrap it in `materialize()` to compute it once.

```kql
let slowReqs = materialize(
    AppRequests
    | where TimeGenerated > ago(1h)
    | where DurationMs > 1000
);
slowReqs
| summarize count() by Name
| join kind=inner (slowReqs | summarize p95 = percentile(DurationMs, 95) by Name) on Name
```

## Reduce join fan-out with pre-aggregation

Joining two large raw tables is expensive. Aggregate first, then join the smaller result sets.

```kql
// Expensive — join on raw rows
AppRequests | join AppDependencies on OperationId

// Better — summarise requests first
let reqSummary = AppRequests
    | where TimeGenerated > ago(1h)
    | summarize RequestCount = count(), AvgDuration = avg(DurationMs) by OperationId;
reqSummary
| join kind=inner (
    AppDependencies
    | where TimeGenerated > ago(1h)
    | summarize DepCount = count() by OperationId
) on OperationId
```

## Use top instead of order by + take

`top N by col` is a single optimised operation. `order by` sorts the entire result set first.

```kql
// Less efficient
| order by DurationMs desc
| take 20

// More efficient
| top 20 by DurationMs desc
```

## Limit `distinct` and `dcount` on high-cardinality columns

`distinct` materialises all unique values. `dcount` is an approximation but much cheaper.

```kql
// Exact but expensive on millions of rows
| distinct UserId

// Approximate but fast
| summarize ApproxUniqueUsers = dcount(UserId)

// Exact count when you need it
| summarize ExactUsers = dcountif(UserId, isnotempty(UserId))
```

## Avoid unnecessary parse_json on every row

Parse JSON once with `extend`, not inside every subsequent expression.

```kql
// Bad — parses on every reference
| where tostring(parse_json(Properties).errorCode) == "404"
| extend status = tostring(parse_json(Properties).status)

// Good — parse once
| extend p = parse_json(Properties)
| where tostring(p.errorCode) == "404"
| extend status = tostring(p.status)
```

## Bin time correctly for chart queries

Use `bin()` to align timestamps to fixed buckets. Without it, `summarize by TimeGenerated` produces one row per unique millisecond.

```kql
| summarize count() by bin(TimeGenerated, 5m)   // 5-minute buckets
| render timechart
```

Fill gaps in time series with `make-series`:
```kql
AppRequests
| where TimeGenerated > ago(6h)
| make-series RequestCount = count() default=0
    on TimeGenerated step 5m
| render timechart
```

## Sampling awareness for Application Insights

If adaptive sampling is enabled, Application Insights only ingests a fraction of telemetry. The `itemCount` column holds the multiplier.

```kql
AppRequests
| where TimeGenerated > ago(1h)
| summarize ActualCount = sum(itemCount) by bin(TimeGenerated, 5m)
// Do NOT use count() — it counts sampled rows, not actual events
```

## Query cost checklist

Before running a query on a large workspace:

- [ ] `TimeGenerated` filtered first
- [ ] Most selective `where` clause is first
- [ ] `has` used instead of `contains` for string matching
- [ ] `project` is last
- [ ] `join` inputs are pre-aggregated or pre-filtered
- [ ] `materialize()` used if any subquery appears twice
- [ ] `top N` used instead of `order by` + `take`
- [ ] `itemCount` used in Application Insights aggregations
