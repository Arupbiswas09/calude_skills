# Bicep Syntax Cheatsheet

## File structure

```bicep
targetScope = 'resourceGroup'   // resourceGroup (default) | subscription | managementGroup | tenant

param  ...    // parameters
var    ...    // variables
resource ...  // resource declarations
module ...    // module references
output ...    // outputs
```

## Parameters

```bicep
// With default
param location string = resourceGroup().location

// Required (no default)
param prefix string

// Object
param tags object = { environment: 'dev' }

// Array
param allowedIpRanges array = []

// Union type (Bicep ≥ 0.21)
param sku 'Standard_LRS' | 'Standard_GRS' | 'Premium_LRS' = 'Standard_LRS'
```

### Parameter decorators

```bicep
@description('Human-readable description shown in portal.')
@minLength(2)
@maxLength(24)
@allowed(['dev', 'staging', 'prod'])
@secure()                          // value hidden in logs and state
@minValue(1)
@maxValue(100)
param myParam string
```

## Variables

```bicep
var suffix       = '${prefix}-${environment}'
var isDev        = environment == 'dev'
var storageSkus  = { dev: 'Standard_LRS', prod: 'Standard_GRS' }
var storageSku   = storageSkus[environment]
```

## String interpolation

```bicep
var name = 'kv-${prefix}-${environment}'     // 'kv-myapp-prod'
var msg  = 'Hello ${user}!'
```

## Resource declaration

```bicep
resource <symbolicName> '<type>@<apiVersion>' = {
  name: 'my-resource-name'
  location: location
  tags: tags
  sku: { name: 'Standard' }
  properties: { ... }
}
```

### Reference an existing resource

```bicep
resource existingVnet 'Microsoft.Network/virtualNetworks@2024-01-01' existing = {
  name: vnetName
  // scope: resourceGroup('other-rg')   // cross-RG reference
}

// Use it
resource subnet 'Microsoft.Network/virtualNetworks/subnets@2024-01-01' existing = {
  parent: existingVnet
  name: subnetName
}
```

### Parent / child resources

```bicep
// Nested (child inside parent block)
resource sqlServer 'Microsoft.Sql/servers@2023-08-01-preview' = {
  name: sqlServerName
  location: location
  resource sqlDb 'databases' = {        // short type — parent implied
    name: 'mydb'
    location: location
    sku: { name: 'Basic' }
  }
}

// Separate with parent property
resource sqlDb 'Microsoft.Sql/servers/databases@2023-08-01-preview' = {
  parent: sqlServer
  name: 'mydb'
  location: location
  sku: { name: 'Basic' }
}
```

## Conditions

```bicep
resource purgePolicy 'Microsoft.KeyVault/vaults@2023-07-01' = if (environment == 'prod') {
  name: kvName
  ...
}
```

## Loops

```bicep
// Array loop
resource blobs 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = [
  for containerName in ['logs', 'exports', 'archives']: {
    name: containerName
    parent: blobService
  }
]

// Range loop
resource slots 'Microsoft.Web/sites/slots@2024-04-01' = [
  for i in range(0, 3): {
    name: 'slot-${i}'
    parent: webApp
    location: location
    properties: {}
  }
]

// Loop with index
resource things 'Microsoft.X/Y@2024-01-01' = [
  for (item, idx) in items: {
    name: '${item.name}-${idx}'
    ...
  }
]

// Reference loop output
output containerIds array = [for i in range(0, length(containers)): containers[i].id]
```

## Modules

```bicep
module storage './modules/storage.bicep' = {
  name: 'storage-deploy'          // deployment name (must be unique in the file)
  params: {
    name: storageAccountName
    location: location
    tags: allTags
  }
  // scope: resourceGroup('other-rg')   // optional cross-scope
}

// Conditional module
module monitoring './modules/monitoring.bicep' = if (enableMonitoring) {
  name: 'monitoring-deploy'
  params: { workspaceName: lawName }
}

// Module loop
module nodePool './modules/aks-nodepool.bicep' = [
  for pool in nodePools: {
    name: 'nodepool-${pool.name}'
    params: { ... }
  }
]

// Consume module output
output storageId string = storage.outputs.id
```

## Outputs

```bicep
output resourceId   string = myResource.id
output resourceName string = myResource.name
output connectionString string = 'Server=${sqlServer.properties.fullyQualifiedDomainName}'

// Conditional output
output adminPassword string = isDev ? 'not-used' : ''

// Loop output
output subnetIds array = [for (s, i) in subnetConfigs: subnets[i].id]
```

## Expressions and functions

### Resource functions
```bicep
resourceGroup().id
resourceGroup().location
resourceGroup().name
subscription().subscriptionId
subscription().tenantId
tenant().tenantId
```

### String functions
```bicep
toLower('HELLO')                   // 'hello'
toUpper('hello')                   // 'HELLO'
substring('abcdef', 2, 3)          // 'cde'
replace('a-b-c', '-', '')          // 'abc'
split('a,b,c', ',')                // ['a','b','c']
join(['a','b','c'], ',')           // 'a,b,c'
contains('hello world', 'world')   // true
startsWith('prefix-name', 'prefix')
endsWith('name-suffix', 'suffix')
length('hello')                    // 5
guid(resourceGroup().id)           // deterministic GUID
uniqueString(resourceGroup().id)   // deterministic hash (13 chars)
```

### Array / object functions
```bicep
union(obj1, obj2)                  // merge objects (obj2 wins on conflict)
contains(arr, 'item')
length(arr)
first(arr)
last(arr)
empty(arr)
items(obj)                         // array of {key, value} pairs
keys(obj)
values(obj)
intersection(arr1, arr2)
```

### Date / number
```bicep
utcNow()                           // '2026-05-13T12:00:00Z'
utcNow('yyyy-MM-dd')               // '2026-05-13'
dateTimeAdd(utcNow(), 'P7D')       // +7 days (ISO 8601 duration)
int('42')                          // 42
string(42)                         // '42'
```

### Conditional
```bicep
condition ? trueVal : falseVal
```

## Role assignment (RBAC)

```bicep
var contributorRoleId = 'b24988ac-6180-42a0-ab88-20f7382dd24c'

resource roleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(resourceGroup().id, managedIdentity.id, contributorRoleId)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', contributorRoleId)
    principalId: managedIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}
```

## User-assigned managed identity

```bicep
resource identity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-${nameSuffix}'
  location: location
  tags: allTags
}

// Assign to a resource
resource webApp 'Microsoft.Web/sites@2024-04-01' = {
  ...
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${identity.id}': {}
    }
  }
}
```

## Key Vault secret reference in parameter file

```json
{
  "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#",
  "contentVersion": "1.0.0.0",
  "parameters": {
    "adminPassword": {
      "reference": {
        "keyVault": { "id": "/subscriptions/.../resourceGroups/.../providers/Microsoft.KeyVault/vaults/my-kv" },
        "secretName": "admin-password"
      }
    }
  }
}
```

## Linter and build

```bash
az bicep build --file main.bicep           # compile to ARM JSON
az bicep decompile --file template.json    # ARM JSON → Bicep
az bicep lint --file main.bicep            # run linter rules
az bicep format --file main.bicep          # auto-format
az bicep upgrade                           # update Bicep CLI
```
