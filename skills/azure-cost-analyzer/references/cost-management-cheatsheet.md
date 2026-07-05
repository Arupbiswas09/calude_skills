# Cost Management CLI & API Cheatsheet

## Key concepts

| Term | Meaning |
|------|---------|
| **Actual cost** | Real charges incurred (pay-as-you-go + RI fee amortized over reservation period) |
| **Amortized cost** | RI/Savings Plan upfront cost spread evenly across the commitment period — better for showback |
| **Forecast** | Projected spend for the rest of the billing period |
| **Meter** | The unit Azure charges for (e.g. `Compute Hours`, `GB Stored`) |
| **Charge type** | `Usage`, `Purchase`, `Refund`, `Tax`, `Adjustment` |
| **Billing period** | Calendar month for most offer types |
| **Invoice section** | Subdivision of a billing account for cost separation |

## Scopes

Cost Management queries must target a scope. Use the most specific scope available:

```
/providers/Microsoft.Billing/billingAccounts/{billingAccountId}                       ← Enterprise Agreement root
/providers/Microsoft.Billing/billingAccounts/{billingAccountId}/departments/{deptId}  ← EA department
/providers/Microsoft.Management/managementGroups/{mgId}                               ← management group
/subscriptions/{subId}                                                                 ← subscription
/subscriptions/{subId}/resourceGroups/{rgName}                                        ← resource group
```

## Query timeframes

| Value | Period |
|-------|--------|
| `MonthToDate` | 1st of current month → today |
| `BillingMonthToDate` | Billing cycle start → today |
| `TheLastMonth` | Previous complete calendar month |
| `TheLastBillingMonth` | Previous complete billing month |
| `Last7Days` | Rolling 7 days |
| `Last30Days` | Rolling 30 days |
| `Custom` | Requires `--time-period-start` and `--time-period-end` |

## Grouping dimensions

Common `--dataset-grouping` dimension names:

| Dimension name | Groups by |
|---------------|-----------|
| `ResourceGroupName` | Resource group |
| `ResourceId` | Individual resource |
| `ServiceName` | Azure service category (e.g. "Virtual Machines") |
| `ServiceFamily` | Broader category (e.g. "Compute") |
| `MeterCategory` | Billing meter category |
| `MeterSubCategory` | Billing meter sub-category |
| `Location` | Azure region |
| `SubscriptionId` | Subscription (for management group scope) |
| `BillingPeriod` | Billing month |
| `InvoiceId` | Invoice |
| `ChargeType` | Usage / Purchase / Refund |
| `PublisherType` | `Azure` or `Marketplace` |

For tag grouping use `"type":"TagKey","name":"<tagKey>"` instead of `"type":"Dimension"`.

## Query examples

### Cost by service, last 30 days

```bash
az costmanagement query \
  --scope "/subscriptions/{subId}" \
  --type ActualCost \
  --dataset-granularity None \
  --dataset-aggregation '{"totalCost":{"name":"Cost","function":"Sum"}}' \
  --dataset-grouping '[{"type":"Dimension","name":"ServiceName"}]' \
  --timeframe Last30Days \
  --query "sort_by(properties.rows, &[0])" \
  --output table
```

### Daily spend for a specific month

```bash
az costmanagement query \
  --scope "/subscriptions/{subId}" \
  --type ActualCost \
  --dataset-granularity Daily \
  --dataset-aggregation '{"totalCost":{"name":"Cost","function":"Sum"}}' \
  --timeframe Custom \
  --time-period-start "2026-04-01" \
  --time-period-end   "2026-04-30"
```

### Amortized cost by team tag

```bash
az costmanagement query \
  --scope "/subscriptions/{subId}" \
  --type AmortizedCost \
  --dataset-granularity Monthly \
  --dataset-aggregation '{"totalCost":{"name":"Cost","function":"Sum"}}' \
  --dataset-grouping '[{"type":"TagKey","name":"team"}]' \
  --timeframe Last30Days
```

### Top 20 most expensive resources

```bash
az costmanagement query \
  --scope "/subscriptions/{subId}" \
  --type ActualCost \
  --dataset-granularity None \
  --dataset-aggregation '{"totalCost":{"name":"Cost","function":"Sum"}}' \
  --dataset-grouping '[{"type":"Dimension","name":"ResourceId"}]' \
  --timeframe Last30Days \
  --query "sort_by(properties.rows, &[0])[-20:]" \
  --output table
```

### Multi-subscription (management group scope)

```bash
az costmanagement query \
  --scope "/providers/Microsoft.Management/managementGroups/{mgId}" \
  --type ActualCost \
  --dataset-granularity Monthly \
  --dataset-aggregation '{"totalCost":{"name":"Cost","function":"Sum"}}' \
  --dataset-grouping '[{"type":"Dimension","name":"SubscriptionId"},{"type":"Dimension","name":"ServiceName"}]' \
  --timeframe TheLastMonth
```

## Budgets

```bash
# Create budget with forecast alert
az consumption budget create \
  --budget-name "sub-monthly" \
  --scope "/subscriptions/{subId}" \
  --amount 10000 \
  --time-grain Monthly \
  --time-period-start "2026-05-01" \
  --time-period-end   "2027-04-30" \
  --notifications '{
    "Actual80": {
      "enabled": true, "operator": "GreaterThan", "threshold": 80,
      "thresholdType": "Actual", "contactEmails": ["ops@contoso.com"]
    },
    "Actual100": {
      "enabled": true, "operator": "GreaterThan", "threshold": 100,
      "thresholdType": "Actual", "contactEmails": ["ops@contoso.com","finance@contoso.com"]
    },
    "Forecast110": {
      "enabled": true, "operator": "GreaterThan", "threshold": 110,
      "thresholdType": "Forecasted", "contactEmails": ["ops@contoso.com"]
    }
  }'

# List budgets with current spend
az consumption budget list \
  --scope "/subscriptions/{subId}" \
  --query "[].{Name:name, Budget:amount, Spent:currentSpend.amount, Forecast:forecastSpend.amount}" \
  --output table

# Update budget amount
az consumption budget create \
  --budget-name "sub-monthly" \
  --scope "/subscriptions/{subId}" \
  --amount 12000 \
  --time-grain Monthly \
  --time-period-start "2026-05-01" \
  --time-period-end   "2027-04-30"

# Delete budget
az consumption budget delete \
  --budget-name "sub-monthly" \
  --scope "/subscriptions/{subId}"
```

## Cost exports

```bash
# Create recurring monthly export (CSV to blob)
az costmanagement export create \
  --name "monthly-amortized" \
  --scope "/subscriptions/{subId}" \
  --type AmortizedCost \
  --dataset-type AmortizedCost \
  --recurrence Monthly \
  --recurrence-period from="2026-05-01" to="2027-04-30" \
  --schedule-status Active \
  --storage-account-id "/subscriptions/{subId}/resourceGroups/rg-finops/providers/Microsoft.Storage/storageAccounts/stfinops" \
  --storage-container "cost-data" \
  --storage-directory "monthly/amortized"

# Run export immediately
az costmanagement export run \
  --name "monthly-amortized" \
  --scope "/subscriptions/{subId}"

# List exports and their last run time
az costmanagement export list \
  --scope "/subscriptions/{subId}" \
  --query "[].{Name:name, Status:properties.schedule.status, LastRun:properties.lastDeliveryDate}"

# Delete export
az costmanagement export delete \
  --name "monthly-amortized" \
  --scope "/subscriptions/{subId}"
```

## Usage details (raw billing data)

```bash
# Download usage details for last month (EA accounts only via REST; MCA use exports)
az consumption usage list \
  --billing-period-name "202604" \
  --query "[].{Date:date, Resource:instanceName, Service:consumedService, Quantity:quantity, Cost:pretaxCost}" \
  --output table

# Usage for a specific resource group
az consumption usage list \
  --start-date "2026-04-01" --end-date "2026-04-30" \
  --query "[?resourceGroup=='myRG'].{Resource:instanceName, Meter:meterDetails.meterName, Cost:pretaxCost}"
```

## Azure Resource Graph cost queries

Resource Graph doesn't have cost data directly, but is essential for identifying candidate resources to clean up:

```bash
# All resources with no tags
az graph query -q "
Resources
| where isnull(tags) or tags == '{}'
| project name, type, resourceGroup, subscriptionId
| summarize count() by resourceGroup
| order by count_ desc"

# All disks by SKU and size
az graph query -q "
Resources
| where type == 'microsoft.compute/disks'
| project name, resourceGroup, diskSizeGb=properties.diskSizeGB, sku=sku.name, state=properties.diskState
| order by diskSizeGb desc"

# VMs by SKU across subscriptions
az graph query -q "
Resources
| where type == 'microsoft.compute/virtualmachines'
| summarize count() by tostring(properties.hardwareProfile.vmSize)
| order by count_ desc"

# Public IPs not associated with anything
az graph query -q "
Resources
| where type == 'microsoft.network/publicipaddresses'
| where isnull(properties.ipConfiguration)
| project name, resourceGroup, sku=sku.name, subscriptionId"
```

## Pricing calculator queries

```bash
# List available VM SKU prices in a region
az vm list-skus --location eastus --resource-type virtualMachines \
  --query "[?restrictions==[]].{Name:name, Family:family}" --output table

# Retail prices via REST (no CLI command — use the Retail Prices API)
# GET https://prices.azure.com/api/retail/prices?api-version=2023-01-01-preview
#   &$filter=serviceName eq 'Virtual Machines' and armRegionName eq 'eastus'
#            and skuName eq 'D2s v3' and priceType eq 'Consumption'

# curl example
curl -s "https://prices.azure.com/api/retail/prices?api-version=2023-01-01-preview&\$filter=serviceName eq 'Virtual Machines' and armRegionName eq 'eastus' and contains(skuName,'D2s v3') and priceType eq 'Consumption'" \
  | python3 -c "import json,sys; [print(r['skuName'], r['retailPrice']) for r in json.load(sys.stdin)['Items']]"
```

## Reservations

```bash
# List all reservations (cross-subscription)
az reservations reservation list-all \
  --query "[].{Name:displayName, SKU:sku.name, Scope:properties.appliedScopeType, Expires:properties.expiryDate, Util:properties.utilization.trend}" \
  --output table

# Reservations expiring within 90 days
NINETY=$(date -u -d '+90 days' '+%Y-%m-%dT%H:%M:%SZ')
az reservations reservation list-all \
  --query "[?properties.expiryDate<'$NINETY'].{Name:displayName, SKU:sku.name, Expires:properties.expiryDate}"

# Underutilized reservations (< 100% utilisation over last 7 days)
az reservations reservation list-all \
  --query "[?properties.utilization.trend=='DecreasingUtilization' || properties.utilization.aggregates[0].value < \`100\`].{Name:displayName, SKU:sku.name, Util:properties.utilization.aggregates[0].value}"
```
