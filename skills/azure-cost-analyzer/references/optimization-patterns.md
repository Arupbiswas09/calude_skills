# Optimization Patterns

## Quick wins (act within a week)

| Action | Typical saving | Effort |
|--------|---------------|--------|
| Delete unattached disks | $10–$200/disk/month | Low |
| Delete unused public IPs | $3–$7/IP/month | Low |
| Right-size or delete idle App Service Plans | $55–$500/plan/month | Low |
| Remove empty load balancers | $18/month | Low |
| Delete old snapshots | $5–$50/snapshot/month | Low |
| Auto-shutdown dev/test VMs (nights + weekends) | 60–70% of VM cost | Low |
| Enable Azure Hybrid Benefit (Windows/SQL VMs) | 40–55% of VM licence cost | Low |
| Switch dev storage to LRS from GRS | 50% of storage cost | Low |

---

## Right-sizing VMs

### Identification

```bash
# List VMs with avg CPU < 10% over 14 days (Azure Monitor metrics)
az monitor metrics list \
  --resource "/subscriptions/{subId}/resourceGroups/myRG/providers/Microsoft.Compute/virtualMachines/myVM" \
  --metric "Percentage CPU" \
  --aggregation Average \
  --start-time "$(date -u -d '-14 days' '+%Y-%m-%dT%H:%M:%SZ')" \
  --end-time "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" \
  --interval P1D \
  --query "value[0].timeseries[0].data[*].average"

# Advisor already does this — act on its recommendations first
az advisor recommendation list --category Cost \
  --query "[?contains(shortDescription.problem,'virtual machine')].{Problem:shortDescription.problem, Resource:resourceMetadata.resourceId, Impact:impact}"
```

### Right-sizing guidance

| Current CPU avg | Action |
|----------------|--------|
| < 5% | Downsize 2 sizes (e.g. D8s_v5 → D2s_v5) or deallocate |
| 5–20% | Downsize 1 size |
| 20–70% | Appropriate — monitor |
| > 70% avg or > 90% peak | Consider upsizing or scaling out |

### Burstable VMs (B-series) for low-average workloads

B-series VMs accumulate CPU credits when idle and spend them during bursts — ideal for:
- Dev/test environments
- Web servers with intermittent traffic
- Small databases with occasional heavy queries
- CI agents

Savings vs equivalent D-series: 30–50%.

```bash
# Resize a VM (must be deallocated first for some size changes)
az vm deallocate --resource-group myRG --name myVM
az vm resize --resource-group myRG --name myVM --size Standard_B2s
az vm start --resource-group myRG --name myVM

# List available sizes in the region to find the right target
az vm list-vm-resize-options --resource-group myRG --name myVM --output table
```

---

## Dev/test cost control

### Auto-shutdown (per VM)

```bash
# Shut down VM at 7pm UTC daily, notify owner
az vm auto-shutdown \
  --resource-group myRG --name myVM \
  --time 1900 \
  --email "owner@contoso.com"

# Remove auto-shutdown
az vm auto-shutdown --resource-group myRG --name myVM --off
```

### Scheduled stop/start for all VMs in a resource group (Automation)

```bash
# Create Automation account
az automation account create \
  --name auto-startstop \
  --resource-group rg-automation \
  --location eastus

# Enable system-assigned identity
az automation account update \
  --name auto-startstop --resource-group rg-automation \
  --assign-identity [system]

PRINCIPAL_ID=$(az automation account show \
  --name auto-startstop --resource-group rg-automation \
  --query identity.principalId -o tsv)

# Grant VM Contributor to dev resource groups
az role assignment create \
  --role "Virtual Machine Contributor" \
  --assignee-object-id $PRINCIPAL_ID \
  --scope "/subscriptions/{subId}/resourceGroups/rg-dev"
```

PowerShell runbook to stop all VMs in a resource group:

```powershell
# Runbook: Stop-DevVMs.ps1
param([string]$ResourceGroupName = "rg-dev")

Connect-AzAccount -Identity

$vms = Get-AzVM -ResourceGroupName $ResourceGroupName
foreach ($vm in $vms) {
    $status = (Get-AzVM -ResourceGroupName $ResourceGroupName -Name $vm.Name -Status).Statuses |
              Where-Object { $_.Code -match "PowerState" }
    if ($status.Code -ne "PowerState/deallocated") {
        Write-Output "Stopping $($vm.Name)"
        Stop-AzVM -ResourceGroupName $ResourceGroupName -Name $vm.Name -Force
    }
}
```

### DevTest Labs pricing

For Visual Studio subscribers, use a Dev/Test subscription — it provides:
- Windows Server VMs at Linux pricing (no OS licence surcharge)
- SQL Server on VMs at reduced rates
- No charge for Azure DevTest Labs service itself

---

## Storage optimisation

### Lifecycle management (blob tier transitions)

Move blobs to cooler tiers automatically based on last-modified date:

```bash
az storage account management-policy create \
  --account-name mystorageaccount \
  --resource-group myRG \
  --policy '{
    "rules": [
      {
        "name": "tiering-rule",
        "enabled": true,
        "type": "Lifecycle",
        "definition": {
          "filters": { "blobTypes": ["blockBlob"], "prefixMatch": ["logs/"] },
          "actions": {
            "baseBlob": {
              "tierToCool":    { "daysAfterModificationGreaterThan": 30 },
              "tierToArchive": { "daysAfterModificationGreaterThan": 90 },
              "delete":        { "daysAfterModificationGreaterThan": 365 }
            },
            "snapshot": {
              "delete": { "daysAfterCreationGreaterThan": 90 }
            }
          }
        }
      }
    ]
  }'
```

### Storage tier cost comparison (East US, per GB/month, approx.)

| Tier | Cost | Access cost | Use when |
|------|------|-------------|----------|
| Hot | $0.018 | Low | Frequently accessed |
| Cool | $0.01 | Medium | Accessed < once/month |
| Cold | $0.0045 | High | Accessed < once/quarter |
| Archive | $0.00099 | Very high + rehydration delay | Rarely accessed, compliance |

### Over-provisioned disks

```bash
# List all managed disks with their actual usage (requires VM to report disk metrics)
az disk list \
  --query "[].{Name:name, RG:resourceGroup, SizeGB:diskSizeGb, SKU:sku.name, State:diskState}" \
  --output table

# Downsize a disk (requires snapshot → new disk → swap)
# 1. Take snapshot
az snapshot create \
  --resource-group myRG --name myDisk-snap \
  --source $(az disk show --resource-group myRG --name myDisk --query id -o tsv)

# 2. Create smaller disk from snapshot
az disk create \
  --resource-group myRG --name myDisk-small \
  --source $(az snapshot show --resource-group myRG --name myDisk-snap --query id -o tsv) \
  --sku Standard_LRS --size-gb 64

# Change disk SKU (e.g. Premium_LRS → Standard_LRS for dev)
az disk update --resource-group myRG --name myDisk --sku Standard_LRS
```

---

## Reserved Instances — decision framework

### Step 1: Identify RI candidates

A resource is a good RI candidate if:
- It has been running continuously for ≥ 3 months
- Its VM size or service tier is unlikely to change
- It is in a region you will use for ≥ 12 months

```bash
# Check VM uptime for last 30 days
az monitor metrics list \
  --resource "/subscriptions/{subId}/resourceGroups/myRG/providers/Microsoft.Compute/virtualMachines/myVM" \
  --metric "VmAvailabilityMetric" \
  --aggregation Average \
  --start-time "$(date -u -d '-30 days' '+%Y-%m-%dT%H:%M:%SZ')" \
  --end-time "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" \
  --interval P1D \
  --query "value[0].timeseries[0].data[*].average"
```

### Step 2: Choose term and payment

| Option | Best for |
|--------|---------|
| 1-year, monthly payments | Moderate confidence in workload |
| 1-year, upfront | 5% extra saving vs monthly |
| 3-year, upfront | Maximum saving, high confidence workload |

### Step 3: Choose scope

| Scope | When to use |
|-------|-------------|
| Single subscription | RI applies to one subscription only |
| Shared | RI can be used by any subscription in billing account (recommended) |
| Management group | RI applies within a management group |

Always choose **Shared** scope unless you need strict attribution — it maximises utilisation.

### Step 4: RI services beyond VMs

| Service | RI discount |
|---------|------------|
| VMs | 30–72% |
| SQL Database | 33–80% |
| Azure SQL Managed Instance | 33–80% |
| Cosmos DB | 20–65% |
| App Service (Isolated) | 35–55% |
| Azure Cache for Redis | 30–55% |
| Azure Databricks | 15–40% |

---

## Azure Hybrid Benefit

Applies existing Windows Server or SQL Server on-premises licences to Azure VMs, reducing the licence component of VM cost.

```bash
# Enable Hybrid Benefit on an existing VM
az vm update \
  --resource-group myRG --name myVM \
  --license-type Windows_Server   # or SQL_Server

# Apply at scale (all Windows VMs in a resource group)
az vm list --resource-group myRG \
  --query "[?storageProfile.osDisk.osType=='Windows'].name" -o tsv | \
  xargs -I {} az vm update --resource-group myRG --name {} --license-type Windows_Server

# Check current license type
az vm list --resource-group myRG \
  --query "[].{Name:name, LicenseType:licenseType}" --output table
```

Savings: ~40% off Windows Server VM pricing; up to 55% off SQL Server VM pricing.

---

## Networking cost optimisation

Azure networking charges that are commonly overlooked:

| Charge | Trigger | Mitigation |
|--------|---------|-----------|
| **Egress** | Data leaving Azure datacenter | Colocate consumers in same region |
| **Cross-region** | Data between Azure regions | Use CDN; cache at edge |
| **VNet peering** | Data crossing a peering link | Minimise chatty cross-VNet traffic |
| **Public IP** | Standard SKU IP allocated | Delete unused IPs |
| **VPN Gateway** | Hourly charge + egress | Use ExpressRoute for high volume |
| **NAT Gateway** | Hourly + processed data | Right-size; use shared NAT |
| **Application Gateway** | Capacity units + data | Right-size; use WAF only where needed |

```bash
# Check egress charges via billing meter
az costmanagement query \
  --scope "/subscriptions/{subId}" \
  --type ActualCost \
  --dataset-granularity None \
  --dataset-aggregation '{"totalCost":{"name":"Cost","function":"Sum"}}' \
  --dataset-grouping '[{"type":"Dimension","name":"MeterSubCategory"}]' \
  --dataset-filter '{"and":[{"dimensions":{"name":"ServiceName","operator":"In","values":["Bandwidth"]}}]}' \
  --timeframe Last30Days
```

---

## App Service optimisation

```bash
# Identify plans with low CPU utilisation
az monitor metrics list \
  --resource "/subscriptions/{subId}/resourceGroups/myRG/providers/Microsoft.Web/serverfarms/plan-myapp" \
  --metric "CpuPercentage" \
  --aggregation Average \
  --start-time "$(date -u -d '-14 days' '+%Y-%m-%dT%H:%M:%SZ')" \
  --end-time "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" \
  --interval P1D

# Consolidate multiple low-traffic apps onto one plan
# Move an app to a different plan (must be same region + OS)
az webapp update \
  --resource-group myRG --name myapp \
  --plan plan-shared

# Scale down a plan
az appservice plan update \
  --name plan-myapp --resource-group myRG --sku B1

# Delete an empty plan
az appservice plan delete \
  --name plan-myapp --resource-group myRG
```

---

## Optimisation checklist

### Monthly review

- [ ] Run Advisor cost recommendations and action all High impact items
- [ ] Check budget alerts — any that fired this month?
- [ ] Review top 10 most expensive resources — any surprises?
- [ ] Delete unattached disks and unused public IPs
- [ ] Verify dev/test VMs are shut down outside business hours

### Quarterly review

- [ ] Right-size VMs flagged by Advisor (< 5% avg CPU)
- [ ] Review storage lifecycle policies — are blobs moving to cooler tiers?
- [ ] Identify new RI candidates (resources running steadily for 3+ months)
- [ ] Check RI utilisation — any underutilised reservations to exchange or sell?
- [ ] Review Azure Hybrid Benefit coverage on all Windows/SQL VMs
- [ ] Assess app consolidation — can multiple App Service plans be merged?
- [ ] Run tag coverage report — untagged resources block chargeback

### Annual review

- [ ] Review all 1-year RI renewals — workload still stable?
- [ ] Evaluate 3-year RIs for highest-confidence workloads
- [ ] Review commitment vs on-demand split across all services
- [ ] Update budget thresholds for the new fiscal year
- [ ] Review and retire unused subscriptions or management groups
