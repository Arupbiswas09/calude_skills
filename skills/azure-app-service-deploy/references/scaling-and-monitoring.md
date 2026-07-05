# Scaling and Monitoring

## Scaling guidance

### When to scale up vs scale out

| Symptom | Scale up | Scale out |
|---------|----------|-----------|
| High memory per instance | Yes — bigger VM | No |
| High CPU on single instance | Maybe — or scale out | Yes |
| Many concurrent requests | No | Yes — add instances |
| Slow cold start | Consider Premium | Yes — reduce cold starts |
| Hitting connection pool limits | No | Yes — more instances = more pools |
| App requires more RAM for in-process cache | Yes | No |

### SKU scaling limits

| SKU | Max instances (manual) | Autoscale | Slots |
|-----|----------------------|-----------|-------|
| F1/D1 | 1 | No | 0 |
| B1–B3 | 3 | No | 0 |
| S1–S3 | 10 | Yes | 5 |
| P1v3–P3v3 | 30 | Yes | 20 |
| P0v3 | 10 | Yes | 20 |
| EP1–EP3 (Functions) | 200 | Yes (elastic) | 3 |

### Autoscale profiles

**CPU-based (most common)**

```bash
PLAN_ID=$(az appservice plan show --name plan-myapp --resource-group myRG --query id -o tsv)

az monitor autoscale create \
  --resource-group myRG \
  --resource $PLAN_ID \
  --resource-type Microsoft.Web/serverfarms \
  --name autoscale-plan-myapp \
  --min-count 2 --max-count 10 --count 2

# Scale out: CPU > 70% for 10 min → add 1 instance
az monitor autoscale rule create \
  --resource-group myRG --autoscale-name autoscale-plan-myapp \
  --condition "CpuPercentage > 70 avg 10m" \
  --scale out 1 --cooldown 5

# Scale in: CPU < 30% for 10 min → remove 1 instance
az monitor autoscale rule create \
  --resource-group myRG --autoscale-name autoscale-plan-myapp \
  --condition "CpuPercentage < 30 avg 10m" \
  --scale in 1 --cooldown 10
```

**HTTP queue-based (better for bursty traffic)**

```bash
# Scale out: requests in queue > 100 for 5 min
az monitor autoscale rule create \
  --resource-group myRG --autoscale-name autoscale-plan-myapp \
  --condition "HttpQueueLength > 100 avg 5m" \
  --scale out 2 --cooldown 3

# Scale in: requests in queue < 10 for 10 min
az monitor autoscale rule create \
  --resource-group myRG --autoscale-name autoscale-plan-myapp \
  --condition "HttpQueueLength < 10 avg 10m" \
  --scale in 1 --cooldown 10
```

**Time-based (scheduled)**

```bash
# Add a business-hours profile: scale to 5 instances at 8am weekdays
az monitor autoscale profile create \
  --resource-group myRG --autoscale-name autoscale-plan-myapp \
  --name BusinessHours \
  --min-count 4 --max-count 10 --count 5 \
  --start "2026-01-01T08:00:00Z" --end "2030-12-31T18:00:00Z" \
  --recurrence week \
  --timezone "Eastern Standard Time" \
  --days Monday Tuesday Wednesday Thursday Friday
```

**Autoscale cooldown guidance**

- Scale-out cooldown: 3–5 minutes (short — react fast to traffic spikes)
- Scale-in cooldown: 10–15 minutes (long — avoid thrashing)

### Minimum instance count for production

Always set `minCount ≥ 2` so the app survives:
- Single instance failure
- Azure planned maintenance (rolling instance replacement)
- Health check removal of an unhealthy instance

For availability zone-redundant deployments, use `minCount ≥ 3` (one per zone).

---

## Application Insights integration

### Enable auto-instrumentation (no code changes)

```bash
# Get App Insights connection string
CONN_STR=$(az monitor app-insights component show \
  --app ai-myapp --resource-group myRG \
  --query connectionString -o tsv)

# Set on the web app
az webapp config appsettings set \
  --name myapp --resource-group myRG \
  --settings \
    APPLICATIONINSIGHTS_CONNECTION_STRING="$CONN_STR" \
    ApplicationInsightsAgent_EXTENSION_VERSION="~3" \
    XDT_MicrosoftApplicationInsights_Mode="Recommended"
```

### Key KQL queries for App Service

**Request rate and failure rate (5-minute buckets)**
```kql
AppRequests
| where TimeGenerated > ago(1h)
| where AppRoleName == "myapp"
| summarize
    Requests = sum(itemCount),
    Failures = sumif(itemCount, Success == false)
    by bin(TimeGenerated, 5m)
| extend FailureRate = round(100.0 * Failures / Requests, 1)
| render timechart
```

**Slowest operations**
```kql
AppRequests
| where TimeGenerated > ago(6h)
| where AppRoleName == "myapp"
| summarize p50=percentile(DurationMs,50), p95=percentile(DurationMs,95), Count=count()
    by Name
| order by p95 desc
| take 20
```

**Exceptions by type**
```kql
AppExceptions
| where TimeGenerated > ago(24h)
| where AppRoleName == "myapp"
| summarize Count = sum(itemCount) by OuterType, OuterMessage
| order by Count desc
| take 20
```

**Dependency failures (outbound calls)**
```kql
AppDependencies
| where TimeGenerated > ago(1h)
| where AppRoleName == "myapp" and Success == false
| project TimeGenerated, Type, Target, Name, DurationMs, ResultCode, OperationId
| order by TimeGenerated desc
```

**Instance count over time (scaling events)**
```kql
AppMetrics
| where TimeGenerated > ago(24h)
| where Name == "performanceCounters/processCount"
| summarize InstanceCount = dcount(Cloud_RoleInstance) by bin(TimeGenerated, 5m)
| render timechart
```

### Availability tests

```bash
# Create a standard (ping) test
az monitor app-insights web-test create \
  --resource-group myRG \
  --app-insights-name ai-myapp \
  --name "Homepage availability" \
  --location eastus \
  --kind ping \
  --url https://myapp.azurewebsites.net/health \
  --frequency 300 \
  --timeout 30 \
  --retry-enabled true \
  --geo-locations us-fl-mia-azr us-tx-sn1-azr eu-gb-db3-azr
```

---

## Diagnostic settings (platform logs → Log Analytics)

```bash
LAW_ID=$(az monitor log-analytics workspace show \
  --workspace-name law-myapp --resource-group myRG --query id -o tsv)

APP_ID=$(az webapp show --name myapp --resource-group myRG --query id -o tsv)

az monitor diagnostic-settings create \
  --name "send-to-law" \
  --resource $APP_ID \
  --workspace $LAW_ID \
  --logs '[
    {"category":"AppServiceHTTPLogs","enabled":true},
    {"category":"AppServiceConsoleLogs","enabled":true},
    {"category":"AppServiceAppLogs","enabled":true},
    {"category":"AppServiceAuditLogs","enabled":true},
    {"category":"AppServiceIPSecAuditLogs","enabled":true},
    {"category":"AppServicePlatformLogs","enabled":true}
  ]' \
  --metrics '[{"category":"AllMetrics","enabled":true}]'
```

**Query HTTP logs**
```kql
AppServiceHTTPLogs
| where TimeGenerated > ago(1h)
| where ScStatus >= 500
| project TimeGenerated, CsMethod, CsUriStem, ScStatus, TimeTaken, CIp
| order by TimeGenerated desc
```

**Query console logs**
```kql
AppServiceConsoleLogs
| where TimeGenerated > ago(30m)
| where ResultDescription has "error" or ResultDescription has "exception"
| project TimeGenerated, ResultDescription
| order by TimeGenerated desc
```

---

## Health check configuration

Set a health check endpoint so App Service can detect and replace unhealthy instances:

```bash
az webapp config set \
  --name myapp --resource-group myRG \
  --generic-configurations '{"healthCheckPath": "/health"}'
```

Health check behaviour:
- Probed every ~1 minute from inside the datacenter
- 2 consecutive failures → instance removed from load balancer (receives no traffic)
- 10 consecutive failures over 1 hour → instance restarted
- Does **not** affect autoscale metrics — use App Insights or platform CPU metrics for that

Recommended health endpoint response:
```json
{ "status": "healthy", "checks": { "database": "ok", "cache": "ok" } }
```
Return HTTP 200 for healthy, 503 for degraded/unhealthy.

---

## Alert rules

**High error rate**
```bash
az monitor metrics alert create \
  --name "High 5xx Rate" \
  --resource-group myRG \
  --scopes $(az webapp show --name myapp --resource-group myRG --query id -o tsv) \
  --condition "avg Http5xx > 10" \
  --window-size 5m \
  --evaluation-frequency 1m \
  --severity 2 \
  --action $(az monitor action-group show --name ops-alerts --resource-group myRG --query id -o tsv)
```

**High response time**
```bash
az monitor metrics alert create \
  --name "High Response Time" \
  --resource-group myRG \
  --scopes $(az webapp show --name myapp --resource-group myRG --query id -o tsv) \
  --condition "avg AverageResponseTime > 3" \
  --window-size 5m --evaluation-frequency 1m \
  --severity 2
```

**Instance count at max (capacity warning)**
```bash
az monitor metrics alert create \
  --name "At Max Instance Count" \
  --resource-group myRG \
  --scopes $(az appservice plan show --name plan-myapp --resource-group myRG --query id -o tsv) \
  --condition "avg CurrentNumberOfWorkers >= 10" \
  --window-size 5m --evaluation-frequency 1m \
  --severity 2
```
