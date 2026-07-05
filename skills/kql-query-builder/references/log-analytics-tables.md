# Common Log Analytics Tables

## Application Insights

| Table | Contains |
|-------|----------|
| `AppRequests` | HTTP requests (name, duration, success, result code) |
| `AppDependencies` | Outbound calls (SQL, HTTP, Service Bus, etc.) |
| `AppExceptions` | Exceptions with stack traces |
| `AppTraces` | Custom trace/log messages |
| `AppEvents` | Custom events via `trackEvent()` |
| `AppMetrics` | Custom numeric metrics |
| `AppPageViews` | Browser page views |
| `AppBrowserTimings` | Client-side page load timing |
| `AppAvailabilityResults` | Web test (ping) results |
| `AppPerformanceCounters` | CPU, memory, etc. from the SDK |

### Key columns — AppRequests

| Column | Type | Notes |
|--------|------|-------|
| `TimeGenerated` | datetime | When the request ended |
| `Name` | string | Route pattern, e.g. `GET /api/users/{id}` |
| `Url` | string | Full URL |
| `DurationMs` | real | Response time in ms |
| `Success` | bool | HTTP < 400 |
| `ResultCode` | string | HTTP status code as string |
| `OperationId` | string | Distributed trace root |
| `ParentId` | string | Parent span ID |
| `UserId` | string | Authenticated user |
| `SessionId` | string | Session identifier |
| `ClientCity` | string | GeoIP city |

## Azure Monitor / Log Analytics

| Table | Contains |
|-------|----------|
| `AzureActivity` | Control-plane operations (ARM) |
| `AzureDiagnostics` | Diagnostic logs from most Azure services |
| `AzureMetrics` | Platform metric data |
| `ResourceHealth` | Resource health events |
| `AdvisorRecommendations` | Azure Advisor suggestions |
| `AzurePolicy` | Policy compliance events |

### AzureDiagnostics — resource-specific columns

Because `AzureDiagnostics` is a catch-all, columns vary by `ResourceType`. Always filter:

```kql
AzureDiagnostics
| where ResourceType == "APPLICATIONGATEWAYS"
| where OperationName == "ApplicationGatewayAccess"
```

Common `ResourceType` values: `KEYVAULTS`, `SQLSERVERS`, `STORAGEACCOUNTS`, `APIMANAGEMENT`, `EVENTHUBS`

## Infrastructure / Agents

| Table | Contains |
|-------|----------|
| `Heartbeat` | Agent heartbeats (VM health) |
| `Perf` | Windows/Linux performance counters |
| `Event` | Windows Event Log |
| `Syslog` | Linux syslog |
| `InsightsMetrics` | Azure Monitor agent metrics |
| `VMComputer` | VM inventory |
| `VMConnection` | Network connections (Service Map) |
| `VMProcess` | Running processes |
| `ConfigurationData` | Change Tracking inventory |
| `ConfigurationChange` | Change Tracking deltas |

### Perf — common counters

```kql
Perf
| where ObjectName == "Processor" and CounterName == "% Processor Time" and InstanceName == "_Total"
| where ObjectName == "Memory" and CounterName == "Available MBytes"
| where ObjectName == "LogicalDisk" and CounterName == "% Free Space"
| where ObjectName == "Network Adapter" and CounterName == "Bytes Total/sec"
```

## Kubernetes / Container Insights

| Table | Contains |
|-------|----------|
| `KubePodInventory` | Pod state, restarts, phase |
| `KubeNodeInventory` | Node status, conditions |
| `KubeEvents` | Kubernetes events (warnings, errors) |
| `ContainerLog` | stdout/stderr from containers |
| `ContainerLogV2` | Structured container logs (newer) |
| `ContainerInventory` | Running container list |
| `InsightsMetrics` | CPU/memory per pod/container |
| `KubeServices` | Service inventory |

```kql
// OOMKilled containers
KubePodInventory
| where TimeGenerated > ago(1h)
| where ContainerStatusReason == "OOMKilled"
| project TimeGenerated, Name, Namespace, ContainerStatusReason, RestartCount

// Container CPU > 80%
InsightsMetrics
| where TimeGenerated > ago(30m)
| where Namespace == "container.azm.ms/cumulative" and Name == "cpuUsageNanoCores"
| extend Tags = parse_json(Tags)
| extend ContainerName = tostring(Tags["container.azm.ms/containerName"])
| extend LimitNanoCores = tolong(Tags["container.azm.ms/cpuLimitNanoCores"])
| extend CpuPercent = Val / LimitNanoCores * 100
| where CpuPercent > 80
```

## Security

| Table | Contains |
|-------|----------|
| `SecurityEvent` | Windows Security events (4624 logon, 4625 failed logon, etc.) |
| `SecurityAlert` | Microsoft Defender / Sentinel alerts |
| `SecurityIncident` | Sentinel incidents |
| `AuditLogs` | Entra ID (Azure AD) audit log |
| `SigninLogs` | Entra ID interactive sign-ins |
| `AADNonInteractiveUserSignInLogs` | Service principal / background sign-ins |
| `AADServicePrincipalSignInLogs` | Service principal sign-ins |
| `OfficeActivity` | Microsoft 365 activity |
| `ThreatIntelligenceIndicator` | IOC feeds |

```kql
// Failed logons by user
SecurityEvent
| where TimeGenerated > ago(1h)
| where EventID == 4625
| summarize Failures = count() by Account, Computer
| order by Failures desc

// Sentinel high-severity alerts
SecurityAlert
| where TimeGenerated > ago(24h)
| where AlertSeverity in ("High", "Medium")
| project TimeGenerated, AlertName, AlertSeverity, Entities, RemediationSteps
```

## Networking

| Table | Contains |
|-------|----------|
| `AzureNetworkAnalytics_CL` | NSG flow logs (Traffic Analytics) |
| `NetworkMonitoring` | Network Performance Monitor |
| `DnsEvents` | DNS query logs |
| `CommonSecurityLog` | CEF format from firewalls / NVAs |
| `W3CIISLog` | IIS web server logs |

## Table retention defaults

| Tier | Retention |
|------|-----------|
| Analytics (hot) | 30–730 days (configurable per table) |
| Basic Logs | 8 days query / 30 days retention |
| Archive | Up to 7 years |

Query archived data with `table | where TimeGenerated ...` — the engine routes automatically if the workspace has archive configured.
