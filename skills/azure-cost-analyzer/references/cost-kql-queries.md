# KQL Queries for Cost and Usage Analysis

Cost data lands in Log Analytics via **Cost Management exports** or the **AzureDiagnostics** table when diagnostic settings are configured. The primary tables are:

| Table | Source | Contains |
|-------|--------|----------|
| `AzureDiagnostics` (where `ResourceProvider == "MICROSOFT.BILLING"`) | Diagnostic settings | Billing events |
| `Usage` (custom table from export) | Cost Management export → blob → LA ingestion | Detailed usage/cost rows |
| `AzureMetrics` | Platform metrics | Resource utilisation metrics |
| `Perf` | VM agents | CPU, memory, disk, network |
| `InsightsMetrics` | Azure Monitor agent | Container/VM metrics |

For most cost queries, use the **Cost Management exports** loaded into a custom Log Analytics table or query the Cost Management REST API / portal directly. The KQL queries below target the most commonly ingested tables.

---

## Cost by resource group (from exported usage table)

Assumes cost data is exported to a custom table named `AzureCostData_CL`:

```kql
AzureCostData_CL
| where TimeGenerated > ago(30d)
| where ChargeType_s == "Usage"
| summarize TotalCost = sum(todouble(CostInBillingCurrency_d))
    by ResourceGroupName_s
| order by TotalCost desc
| take 20
```

---

## Daily spend trend — current month

```kql
AzureCostData_CL
| where TimeGenerated > startofmonth(now())
| where ChargeType_s == "Usage"
| summarize DailyCost = sum(todouble(CostInBillingCurrency_d))
    by Day = bin(UsageDateTime_t, 1d)
| order by Day asc
| render timechart
```

---

## Cost by service name — last 30 days

```kql
AzureCostData_CL
| where TimeGenerated > ago(30d)
| where ChargeType_s == "Usage"
| summarize Cost = sum(todouble(CostInBillingCurrency_d))
    by ServiceName_s
| order by Cost desc
| render barchart
```

---

## Chargeback report — cost by team tag

```kql
AzureCostData_CL
| where TimeGenerated > ago(30d)
| where isnotempty(Tags_s)
| extend Tags = parse_json(Tags_s)
| extend Team = tostring(Tags["team"])
| where isnotempty(Team)
| summarize Cost = sum(todouble(CostInBillingCurrency_d))
    by Team, ServiceName_s
| order by Team asc, Cost desc
```

---

## Top 20 most expensive individual resources

```kql
AzureCostData_CL
| where TimeGenerated > ago(30d)
| where ChargeType_s == "Usage"
| summarize Cost = sum(todouble(CostInBillingCurrency_d))
    by ResourceId_s, ResourceGroupName_s, ServiceName_s
| order by Cost desc
| take 20
| project ResourceId_s, ResourceGroupName_s, ServiceName_s, MonthlyCost = round(Cost, 2)
```

---

## Month-over-month comparison

```kql
let thisMonth  = startofmonth(now());
let lastMonth  = startofmonth(now() - 30d);
let costs = AzureCostData_CL
    | where TimeGenerated >= lastMonth
    | where ChargeType_s == "Usage"
    | extend Period = iff(TimeGenerated >= thisMonth, "This Month", "Last Month")
    | summarize Cost = sum(todouble(CostInBillingCurrency_d))
        by Period, ServiceName_s;
costs
| evaluate pivot(Period, sum(Cost), ServiceName_s)
| extend Change = round(['This Month'] - ['Last Month'], 2)
| extend ChangePct = round(100.0 * Change / ['Last Month'], 1)
| order by Change desc
```

---

## Cost anomaly detection

Flag days where spend exceeds the 14-day rolling average by > 20%:

```kql
let lookback = 14d;
let dailyCost = AzureCostData_CL
    | where TimeGenerated > ago(lookback + 3d)
    | where ChargeType_s == "Usage"
    | summarize DailyCost = sum(todouble(CostInBillingCurrency_d))
        by Day = bin(TimeGenerated, 1d);
let avgCost = dailyCost
    | summarize AvgCost = avg(DailyCost);
dailyCost
| join kind=inner avgCost on $left.Day == $right.Day    // cartesian — avg applies to all
| extend AvgCost = toscalar(avgCost | summarize avg(AvgCost))
| extend Deviation = round(100.0 * (DailyCost - AvgCost) / AvgCost, 1)
| where Deviation > 20 or Deviation < -20
| project Day, DailyCost=round(DailyCost,2), AvgCost=round(AvgCost,2), DeviationPct=Deviation
| order by Day desc
```

---

## VM utilisation vs cost correlation

Correlate actual CPU utilisation with VM cost to find over-provisioned VMs:

```kql
let vmCosts = AzureCostData_CL
    | where TimeGenerated > ago(14d)
    | where ServiceName_s == "Virtual Machines"
    | summarize MonthlyCost = sum(todouble(CostInBillingCurrency_d))
        by ResourceId_s;
let vmCpu = Perf
    | where TimeGenerated > ago(14d)
    | where ObjectName == "Processor" and CounterName == "% Processor Time"
    | where InstanceName == "_Total"
    | summarize AvgCPU = avg(CounterValue) by Computer;
vmCosts
| join kind=inner (
    vmCpu
    | extend ResourceId_s = tolower(strcat("/subscriptions/", subscription_id, "/resourcegroups/", resourceGroup, "/providers/microsoft.compute/virtualmachines/", Computer))
) on ResourceId_s
| where AvgCPU < 10
| project ResourceId_s, AvgCPU=round(AvgCPU,1), MonthlyCost=round(MonthlyCost,2)
| order by MonthlyCost desc
```

---

## Untagged resource cost (tagging gap report)

```kql
AzureCostData_CL
| where TimeGenerated > ago(30d)
| where ChargeType_s == "Usage"
| extend Tags = parse_json(Tags_s)
| extend HasCostCenter = isnotempty(tostring(Tags["costCenter"]))
| summarize
    TaggedCost   = sumif(todouble(CostInBillingCurrency_d), HasCostCenter),
    UntaggedCost = sumif(todouble(CostInBillingCurrency_d), not(HasCostCenter)),
    Total        = sum(todouble(CostInBillingCurrency_d))
| extend UntaggedPct = round(100.0 * UntaggedCost / Total, 1)
| project
    TaggedCost   = round(TaggedCost, 2),
    UntaggedCost = round(UntaggedCost, 2),
    Total        = round(Total, 2),
    UntaggedPct
```

---

## Storage cost by tier

```kql
AzureCostData_CL
| where TimeGenerated > ago(30d)
| where ServiceName_s == "Storage"
| where ChargeType_s == "Usage"
| summarize Cost = sum(todouble(CostInBillingCurrency_d))
    by MeterSubCategory_s, ResourceGroupName_s
| order by Cost desc
```

---

## Marketplace vs Azure native spend

```kql
AzureCostData_CL
| where TimeGenerated > ago(30d)
| where ChargeType_s == "Usage"
| summarize Cost = sum(todouble(CostInBillingCurrency_d))
    by PublisherType_s
| render piechart
```

---

## Budget burn-rate forecast

Extrapolate current MTD spend to end of month:

```kql
let today = now();
let monthStart = startofmonth(today);
let monthEnd   = endofmonth(today);
let daysInMonth = datetime_diff("day", monthEnd, monthStart) + 1;
let daysElapsed = datetime_diff("day", today, monthStart) + 1;
AzureCostData_CL
| where TimeGenerated >= monthStart
| where ChargeType_s == "Usage"
| summarize MTDCost = sum(todouble(CostInBillingCurrency_d))
| extend DailyRate    = MTDCost / daysElapsed
| extend ForecastEOM  = round(DailyRate * daysInMonth, 2)
| extend MTDCost      = round(MTDCost, 2)
| extend DailyRate    = round(DailyRate, 2)
| project MTDCost, DailyRate, ForecastEOM, DaysElapsed = daysElapsed, DaysInMonth = daysInMonth
```

---

## Reserved Instance utilisation (via AzureDiagnostics)

```kql
AzureDiagnostics
| where ResourceProvider == "MICROSOFT.BILLING"
| where OperationName == "ReservationUsage"
| where TimeGenerated > ago(7d)
| extend ReservationId = tostring(properties_s.reservationId)
| extend UtilisationPct = todouble(properties_s.usedQuantity) / todouble(properties_s.reservedQuantity) * 100
| summarize AvgUtil = avg(UtilisationPct) by ReservationId
| where AvgUtil < 80
| order by AvgUtil asc
```

---

## Subscription spend ranking (management group scope)

```kql
AzureCostData_CL
| where TimeGenerated > ago(30d)
| where ChargeType_s == "Usage"
| summarize Cost = sum(todouble(CostInBillingCurrency_d))
    by SubscriptionId_g, SubscriptionName_s
| order by Cost desc
| extend Rank = row_number()
| project Rank, SubscriptionName_s, MonthlyCost = round(Cost, 2)
```

---

## Networking egress cost breakdown

```kql
AzureCostData_CL
| where TimeGenerated > ago(30d)
| where ServiceName_s == "Bandwidth" or MeterCategory_s == "Bandwidth"
| summarize Cost = sum(todouble(CostInBillingCurrency_d)), Quantity = sum(todouble(Quantity_d))
    by MeterSubCategory_s, MeterName_s
| order by Cost desc
| project MeterSubCategory_s, MeterName_s, CostUSD = round(Cost,2), QuantityGB = round(Quantity/1024,2)
```

---

## Azure Advisor cost recommendations (KQL from Activity Log)

```kql
AzureActivity
| where TimeGenerated > ago(7d)
| where ResourceProvider == "Microsoft.Advisor"
| where OperationName has "recommendation"
| extend RecCategory = tostring(parse_json(Properties).category)
| where RecCategory == "Cost"
| project TimeGenerated, OperationName, RecCategory,
    Resource = ResourceId,
    Impact   = tostring(parse_json(Properties).impact),
    Problem  = tostring(parse_json(Properties).shortDescription.problem)
| order by TimeGenerated desc
```

---

## Cost anomaly via time-series decomposition

Use `series_decompose_anomalies()` to detect statistical anomalies in daily spend:

```kql
AzureCostData_CL
| where TimeGenerated > ago(90d)
| where ChargeType_s == "Usage"
| summarize DailyCost = sum(todouble(CostInBillingCurrency_d))
    by Day = bin(TimeGenerated, 1d)
| order by Day asc
| summarize
    Days  = make_list(Day),
    Costs = make_list(DailyCost)
| extend anomalies = series_decompose_anomalies(Costs, 1.5)
| mv-expand Day = Days, Cost = Costs, Anomaly = anomalies
| where Anomaly != 0
| project Day = todatetime(Day), Cost = todouble(Cost), AnomalyScore = toint(Anomaly)
| order by Day desc
```

---

## Tips for querying Cost Management exports

When cost exports land in blob storage and are ingested into Log Analytics:

- **Schema** varies between export types (`ActualCost` vs `AmortizedCost`) — always check column names with `AzureCostData_CL | getschema`
- **Duplicate rows** can appear if exports overlap — deduplicate on `ResourceId_s + UsageDateTime_t + MeterName_s`
- **Currency** — all costs are in `CostInBillingCurrency_d`; use `BillingCurrencyCode_s` to show the currency symbol
- **Tags** are stored as a JSON string in `Tags_s` — always `parse_json()` before accessing tag values
- **Amortized cost** spreads RI upfront costs daily — prefer this for showback/chargeback reports
- **Actual cost** shows the real cash flow — prefer this for budget tracking and invoice reconciliation
