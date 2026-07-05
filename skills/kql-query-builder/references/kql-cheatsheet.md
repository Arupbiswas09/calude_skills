# KQL Quick Reference

## Tabular operators (most used)

| Operator | Purpose | Example |
|----------|---------|---------|
| `where` | Filter rows | `\| where Level == "Error"` |
| `project` | Select / rename columns | `\| project TimeGenerated, Message` |
| `extend` | Add computed column | `\| extend DurationSec = DurationMs / 1000.0` |
| `summarize` | Aggregate | `\| summarize count() by bin(TimeGenerated, 1h)` |
| `order by` | Sort | `\| order by TimeGenerated desc` |
| `top` | Sort + limit | `\| top 10 by DurationMs desc` |
| `take` | Limit rows (no sort) | `\| take 100` |
| `distinct` | Deduplicate | `\| distinct Computer` |
| `join` | Join two tables | `\| join kind=inner OtherTable on $left.Id == $right.Id` |
| `union` | Stack tables | `\| union Table1, Table2` |
| `parse` | Extract from string | `\| parse Url with * "/api/" endpoint "?" *` |
| `mv-expand` | Explode array/bag | `\| mv-expand Tags` |
| `render` | Hint for chart type | `\| render timechart` |

## Scalar functions

### String
```kql
has          // indexed substring search (faster)
contains     // non-indexed substring search
startswith / endswith
matches regex
split(col, ",")
strcat(a, "-", b)
toupper() / tolower()
trim(" ", col)
extract(@"pattern", 1, col)
parse_json(col)
tostring(col)
```

### Datetime
```kql
ago(1h)                          // relative to now
now()
bin(TimeGenerated, 5m)           // floor to bucket
startofday(TimeGenerated)
datetime_diff("hour", t1, t2)
format_datetime(t, "yyyy-MM-dd")
```

### Numeric
```kql
round(x, 2)
abs(x)
log(x) / log2(x) / log10(x)
pow(x, 2)
toint(col) / toreal(col) / tolong(col)
```

### Aggregation
```kql
count()
countif(condition)
sum(col)
avg(col)
min(col) / max(col)
percentile(col, 95)
percentiles(col, 50, 90, 95, 99)
stdev(col)
make_list(col)         // collect into array
make_set(col)          // collect unique values
dcount(col)            // distinct count (approximate)
dcountif(col, cond)
arg_max(sortCol, *)    // row where sortCol is max
arg_min(sortCol, *)
```

## Conditional expressions
```kql
iff(condition, trueVal, falseVal)
case(cond1, val1, cond2, val2, else_val)
coalesce(a, b, c)      // first non-null
iif(...)               // alias for iff
```

## Let statements and functions
```kql
let threshold = 500;
let errorTypes = dynamic(["Error", "Critical"]);
let slowRequests = AppRequests | where DurationMs > threshold;
slowRequests | take 10

// Tabular function
let getErrors = (table:(TimeGenerated:datetime, Level:string)) {
    table | where Level == "Error"
};
```

## Multi-resource / cross-workspace queries
```kql
// Cross-workspace
union workspace("workspace-a").AppRequests, workspace("workspace-b").AppRequests

// Cross-resource Application Insights
union app("app-insights-a").requests, app("app-insights-b").requests

// Fuzzy union (skips tables that don't exist)
union isfuzzy=true AppRequests, requests
```

## Useful snippets

**Parse JSON column**
```kql
| extend parsed = parse_json(Properties)
| extend errorCode = tostring(parsed.errorCode)
```

**Bucket by time**
```kql
| summarize count() by bin(TimeGenerated, 15m)
| render timechart
```

**Top N per group**
```kql
| summarize arg_max(TimeGenerated, *) by Computer
```

**Running total**
```kql
| order by TimeGenerated asc
| extend RunningTotal = row_cumsum(Count)
```

**Correlation ID join**
```kql
let traceId = "abc-123";
AppRequests
| where OperationId == traceId
| join kind=leftouter AppDependencies on OperationId
| project TimeGenerated, Name, DependencyType, Target, DurationMs
```
