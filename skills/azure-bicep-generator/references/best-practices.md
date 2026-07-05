# Bicep Best Practices: Naming, Tagging, and Security

## Naming conventions (Cloud Adoption Framework)

### Pattern

```
<resource-type-abbreviation>-<workload>-<environment>-<region>-<instance>
```

- All lowercase
- Hyphens as separators (except resources that don't allow them — see below)
- Region: use a short alias (`eus` eastus, `weu` westeurope, `uks` uksouth, `ase` australiaeast)
- Instance: zero-padded number for numbered resources (`001`)

### Resources that forbid hyphens

| Resource | Rule | Example |
|----------|------|---------|
| Storage account | Alphanumeric, max 24 | `stmyappdev` |
| Container Registry | Alphanumeric, max 50 | `crmyappdev` |
| Key Vault | Alphanumeric + hyphens, max 24 | `kv-myapp-dev` |
| SQL Server | Lowercase alphanumeric + hyphens | `sql-myapp-dev` |

### CAF abbreviations (most common)

```
rg      Resource group
vnet    Virtual network
snet    Subnet
nsg     Network security group
pip     Public IP address
lb      Load balancer
agw     Application Gateway
fw      Azure Firewall
bas     Bastion host
vpng    VPN gateway
kv      Key Vault
id      Managed identity
st      Storage account
cr      Container Registry
aks     AKS cluster
plan    App Service plan
app     Web app / App Service
func    Function app
apim    API Management
sb      Service Bus namespace
sbq     Service Bus queue
sbt     Service Bus topic
evh     Event Hub namespace
eh      Event Hub
sql     SQL server
sqldb   SQL database
cosmos  Cosmos DB account
redis   Azure Cache for Redis
law     Log Analytics workspace
ai      Application Insights
mon     Azure Monitor action group
```

### Bicep naming variable pattern

```bicep
param prefix      string              // short workload identifier, e.g. 'contoso'
param environment string              // 'dev' | 'staging' | 'prod'
param location    string = resourceGroup().location

var regionAlias = {
  eastus:            'eus'
  westeurope:        'weu'
  uksouth:           'uks'
  australiaeast:     'ase'
  southeastasia:     'sea'
}[location]

var suffix  = '${prefix}-${environment}-${regionAlias}'
var sfxFlat = '${prefix}${environment}${regionAlias}'   // no hyphens variant

// Named resources
var names = {
  keyVault:          'kv-${suffix}'
  storageAccount:    'st${sfxFlat}'
  containerRegistry: 'cr${sfxFlat}'
  logAnalytics:      'law-${suffix}'
  appInsights:       'ai-${suffix}'
  appServicePlan:    'plan-${suffix}'
  webApp:            'app-${suffix}'
  vnet:              'vnet-${suffix}'
  aksCluster:        'aks-${suffix}'
}
```

---

## Tagging strategy

### Mandatory tags (enforce via Azure Policy)

| Tag key | Value example | Purpose |
|---------|--------------|---------|
| `environment` | `prod` | Cost allocation, policy targeting |
| `workload` | `payments-api` | Resource ownership |
| `team` | `platform-eng` | Incident routing |
| `costCenter` | `CC-1234` | Finance chargeback |
| `managedBy` | `bicep` | Detect drift from IaC |
| `deployedAt` | `2026-05-13` | Audit trail |

### Optional but recommended

| Tag key | Value example |
|---------|--------------|
| `dataClassification` | `confidential` / `internal` / `public` |
| `dr` | `critical` / `standard` / `none` |
| `owner` | `alice@contoso.com` |
| `repository` | `github.com/contoso/infra` |

### Bicep tag merge pattern

```bicep
@description('Caller-supplied tags merged with mandatory set.')
param tags object = {}

var mandatoryTags = {
  environment:  environment
  workload:     prefix
  managedBy:    'bicep'
  deployedAt:   utcNow('yyyy-MM-dd')
}

// Mandatory tags win (placed second in union — right side wins on conflict)
var allTags = union(tags, mandatoryTags)
```

Apply `tags: allTags` to **every** resource, including child resources and modules.

---

## Security defaults by resource

### Storage accounts

```bicep
properties: {
  allowBlobPublicAccess:  false         // no anonymous blob access
  minimumTlsVersion:      'TLS1_2'
  supportsHttpsTrafficOnly: true
  allowSharedKeyAccess:   false         // force AAD auth (disables SAS keys)
  networkAcls: {
    defaultAction: 'Deny'
    bypass: 'AzureServices'
    // add ipRules / virtualNetworkRules as needed
  }
}
```

### Key Vault

```bicep
properties: {
  enableRbacAuthorization:    true      // use RBAC not access policies
  enableSoftDelete:           true
  softDeleteRetentionInDays:  90
  enablePurgeProtection:      true      // irreversible — deliberate
  enabledForTemplateDeployment: false   // only enable if ARM needs it
  networkAcls: {
    defaultAction: 'Deny'
    bypass: 'AzureServices'
  }
}
```

### App Service

```bicep
properties: {
  httpsOnly:             true
  clientAffinityEnabled: false          // stateless — don't pin to instance
  siteConfig: {
    ftpsState:       'Disabled'
    minTlsVersion:   '1.2'
    http20Enabled:   true
    alwaysOn:        true               // B1 and above
    remoteDebuggingEnabled: false
    appSettings: [
      // store secrets in KV — never inline
    ]
  }
}
```

### SQL Server

```bicep
properties: {
  minimalTlsVersion:   '1.2'
  publicNetworkAccess: 'Disabled'       // require private endpoint
  administrators: {                     // AAD-only auth (no SQL logins in prod)
    administratorType:        'ActiveDirectory'
    principalType:            'Group'
    login:                    'db-admins'
    sid:                      dbAdminGroupObjectId
    tenantId:                 subscription().tenantId
    azureADOnlyAuthentication: true
  }
}
```

### AKS

```bicep
properties: {
  disableLocalAccounts: true            // no kubeadmin / local accounts
  enableRBAC:           true
  aadProfile: {
    managed:           true
    enableAzureRBAC:   true            // use Azure RBAC for K8s RBAC
  }
  apiServerAccessProfile: {
    enablePrivateCluster: true          // private cluster for prod
  }
  networkProfile: {
    networkPlugin:  'azure'
    networkPolicy:  'azure'             // or 'calico'
  }
  oidcIssuerProfile: { enabled: true }
  securityProfile: {
    workloadIdentity: { enabled: true }
    imageCleaner: {
      enabled:          true
      intervalHours:    24
    }
  }
}
```

---

## Parameter file hygiene

### Never commit secrets

Use Key Vault references instead of plaintext values:

```json
{
  "adminPassword": {
    "reference": {
      "keyVault": { "id": "/subscriptions/xxx/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv-shared" },
      "secretName": "sql-admin-password"
    }
  }
}
```

### Use separate parameter files per environment

```
infrastructure/
├── main.bicep
├── modules/
├── parameters/
│   ├── dev.parameters.json
│   ├── staging.parameters.json
│   └── prod.parameters.json
```

### What to put in parameters vs variables

| Goes in `param` | Goes in `var` |
|----------------|--------------|
| Changes between environments | Computed from params |
| Caller must supply or confirm | Naming/derived values |
| Secrets (with `@secure()`) | Merge logic (tags, arrays) |
| Resource counts | SKU lookup tables |

---

## Module repository structure

```
infrastructure/
├── main.bicep                      ← orchestrator (no resources directly)
├── parameters/
│   ├── dev.parameters.json
│   └── prod.parameters.json
├── modules/
│   ├── storage.bicep
│   ├── key-vault.bicep
│   ├── log-analytics.bicep
│   ├── app-insights.bicep
│   ├── web-app.bicep
│   ├── aks.bicep
│   ├── vnet.bicep
│   └── role-assignment.bicep
└── scripts/
    ├── deploy.sh
    └── validate.sh
```

The main template is an orchestrator — it only calls modules, never declares resources directly. This keeps it readable and lets modules be tested independently.

---

## Idempotency rules

Bicep deployments should be safely re-runnable:

- **Role assignments**: use `guid(scopeId, principalId, roleId)` as the name — same inputs always produce the same GUID, preventing duplicates
- **Diagnostic settings**: use a fixed name like `'default'` so re-runs update rather than create
- **`utcNow()`**: only use in default values for parameters (not variables) — it's only evaluated on first deployment
- **Unique names**: use `uniqueString(resourceGroup().id)` for globally unique names, but pin it to the RG so it's stable across re-deployments

---

## Common linter rules to enable

In `bicepconfig.json`:

```json
{
  "analyzers": {
    "core": {
      "rules": {
        "no-hardcoded-location":          { "level": "warning" },
        "no-unused-params":               { "level": "warning" },
        "no-unused-vars":                 { "level": "warning" },
        "prefer-interpolation":           { "level": "warning" },
        "secure-parameter-default":       { "level": "error" },
        "adminusername-should-not-be-literal": { "level": "error" },
        "no-hardcoded-env-urls":          { "level": "warning" },
        "protect-commandtoexecute-secrets": { "level": "error" },
        "use-stable-resource-identifiers": { "level": "warning" }
      }
    }
  }
}
```
