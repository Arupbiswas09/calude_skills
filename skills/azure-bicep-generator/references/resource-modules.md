# Common Resource Modules

Ready-to-use Bicep snippets for frequently deployed Azure resources. Each snippet is written as a self-contained module file — drop it into a `modules/` folder and call it from your main template.

---

## Storage Account

```bicep
// modules/storage.bicep
@minLength(3) @maxLength(24)
param name string
param location string
param tags object
@allowed(['Standard_LRS', 'Standard_GRS', 'Standard_ZRS', 'Premium_LRS'])
param skuName string = 'Standard_LRS'
param allowBlobPublicAccess bool = false
param enableHns bool = false    // true for Data Lake Gen2

resource sa 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: name
  location: location
  tags: tags
  sku: { name: skuName }
  kind: enableHns ? 'StorageV2' : 'StorageV2'
  properties: {
    allowBlobPublicAccess: allowBlobPublicAccess
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
    isHnsEnabled: enableHns
    networkAcls: {
      defaultAction: 'Deny'
      bypass: 'AzureServices'
    }
  }
}

output id string = sa.id
output name string = sa.name
output primaryEndpoints object = sa.properties.primaryEndpoints
```

---

## Key Vault

```bicep
// modules/key-vault.bicep
param name string
param location string
param tags object
param tenantId string = subscription().tenantId
param softDeleteRetentionInDays int = 90
param enablePurgeProtection bool = true

resource kv 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: name
  location: location
  tags: tags
  properties: {
    tenantId: tenantId
    sku: { family: 'A', name: 'standard' }
    enableRbacAuthorization: true
    enableSoftDelete: true
    softDeleteRetentionInDays: softDeleteRetentionInDays
    enablePurgeProtection: enablePurgeProtection
    networkAcls: {
      defaultAction: 'Deny'
      bypass: 'AzureServices'
    }
  }
}

output id string = kv.id
output name string = kv.name
output uri string = kv.properties.vaultUri
```

---

## Log Analytics Workspace

```bicep
// modules/log-analytics.bicep
param name string
param location string
param tags object
@allowed([30, 60, 90, 120, 180, 270, 365, 550, 730])
param retentionInDays int = 90
@allowed(['PerGB2018', 'CapacityReservation'])
param skuName string = 'PerGB2018'

resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: name
  location: location
  tags: tags
  properties: {
    retentionInDays: retentionInDays
    sku: { name: skuName }
    features: { enableLogAccessUsingOnlyResourcePermissions: true }
    publicNetworkAccessForIngestion: 'Enabled'
    publicNetworkAccessForQuery: 'Enabled'
  }
}

output id string = law.id
output name string = law.name
output customerId string = law.properties.customerId
```

---

## Application Insights

```bicep
// modules/app-insights.bicep
param name string
param location string
param tags object
param workspaceId string    // Log Analytics workspace resource ID

resource ai 'Microsoft.Insights/components@2020-02-02' = {
  name: name
  location: location
  tags: tags
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: workspaceId
    RetentionInDays: 90
    IngestionMode: 'LogAnalytics'
    publicNetworkAccessForIngestion: 'Enabled'
    publicNetworkAccessForQuery: 'Enabled'
  }
}

output id string = ai.id
output name string = ai.name
output instrumentationKey string = ai.properties.InstrumentationKey
output connectionString string = ai.properties.ConnectionString
```

---

## App Service Plan + Web App

```bicep
// modules/web-app.bicep
param planName string
param appName string
param location string
param tags object
@allowed(['F1', 'B1', 'B2', 'B3', 'S1', 'S2', 'S3', 'P1v3', 'P2v3', 'P3v3'])
param planSku string = 'B1'
param appInsightsConnectionString string = ''
param linuxFxVersion string = 'DOTNETCORE|8.0'

resource plan 'Microsoft.Web/serverfarms@2024-04-01' = {
  name: planName
  location: location
  tags: tags
  sku: { name: planSku }
  kind: 'linux'
  properties: { reserved: true }
}

resource app 'Microsoft.Web/sites@2024-04-01' = {
  name: appName
  location: location
  tags: tags
  kind: 'app,linux'
  properties: {
    serverFarmId: plan.id
    httpsOnly: true
    clientAffinityEnabled: false
    siteConfig: {
      linuxFxVersion: linuxFxVersion
      ftpsState: 'Disabled'
      minTlsVersion: '1.2'
      http20Enabled: true
      appSettings: empty(appInsightsConnectionString) ? [] : [
        { name: 'APPLICATIONINSIGHTS_CONNECTION_STRING', value: appInsightsConnectionString }
        { name: 'ApplicationInsightsAgent_EXTENSION_VERSION', value: '~3' }
      ]
    }
  }
}

output planId string = plan.id
output appId string = app.id
output appName string = app.name
output defaultHostname string = app.properties.defaultHostName
```

---

## Azure SQL Server + Database

```bicep
// modules/sql.bicep
param serverName string
param dbName string
param location string
param tags object
param adminLogin string
@secure()
param adminPassword string
@allowed(['Basic', 'S0', 'S1', 'S2', 'S3', 'P1', 'P2', 'GP_Gen5_2', 'GP_Gen5_4'])
param dbSku string = 'S1'
param logAnalyticsWorkspaceId string = ''

resource sqlServer 'Microsoft.Sql/servers@2023-08-01-preview' = {
  name: serverName
  location: location
  tags: tags
  properties: {
    administratorLogin: adminLogin
    administratorLoginPassword: adminPassword
    minimalTlsVersion: '1.2'
    publicNetworkAccess: 'Disabled'
  }

  resource auditingSettings 'auditingSettings' = {
    name: 'default'
    properties: {
      state: 'Enabled'
      isAzureMonitorTargetEnabled: true
    }
  }
}

resource sqlDb 'Microsoft.Sql/servers/databases@2023-08-01-preview' = {
  parent: sqlServer
  name: dbName
  location: location
  tags: tags
  sku: { name: dbSku }
  properties: {
    requestedBackupStorageRedundancy: 'Geo'
  }
}

output serverId string = sqlServer.id
output serverFqdn string = sqlServer.properties.fullyQualifiedDomainName
output dbId string = sqlDb.id
```

---

## AKS Cluster

```bicep
// modules/aks.bicep
param clusterName string
param location string
param tags object
param nodeResourceGroup string
param kubernetesVersion string = '1.30'
param systemNodeCount int = 3
param systemNodeVmSize string = 'Standard_D2ds_v5'
param logAnalyticsWorkspaceId string

resource identity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-${clusterName}'
  location: location
  tags: tags
}

resource aks 'Microsoft.ContainerService/managedClusters@2024-09-01' = {
  name: clusterName
  location: location
  tags: tags
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: { '${identity.id}': {} }
  }
  properties: {
    kubernetesVersion: kubernetesVersion
    dnsPrefix: clusterName
    nodeResourceGroup: nodeResourceGroup
    disableLocalAccounts: true
    enableRBAC: true
    aadProfile: {
      managed: true
      enableAzureRBAC: true
    }
    agentPoolProfiles: [
      {
        name: 'system'
        count: systemNodeCount
        vmSize: systemNodeVmSize
        osType: 'Linux'
        mode: 'System'
        nodeTaints: ['CriticalAddonsOnly=true:NoSchedule']
        enableAutoScaling: false
        osDiskSizeGB: 128
      }
    ]
    networkProfile: {
      networkPlugin: 'azure'
      networkPolicy: 'azure'
      loadBalancerSku: 'standard'
    }
    addonProfiles: {
      omsagent: {
        enabled: true
        config: { logAnalyticsWorkspaceResourceID: logAnalyticsWorkspaceId }
      }
    }
    oidcIssuerProfile: { enabled: true }
    securityProfile: { workloadIdentity: { enabled: true } }
  }
}

output id string = aks.id
output name string = aks.name
output kubeletIdentityObjectId string = aks.properties.identityProfile.kubeletidentity.objectId
output oidcIssuerUrl string = aks.properties.oidcIssuerProfile.issuerURL
```

---

## Container Registry

```bicep
// modules/container-registry.bicep
@minLength(5) @maxLength(50)
param name string
param location string
param tags object
@allowed(['Basic', 'Standard', 'Premium'])
param sku string = 'Standard'

resource cr 'Microsoft.ContainerRegistry/registries@2023-07-01' = {
  name: name
  location: location
  tags: tags
  sku: { name: sku }
  properties: {
    adminUserEnabled: false
    dataEndpointEnabled: false
    publicNetworkAccess: sku == 'Premium' ? 'Disabled' : 'Enabled'
    zoneRedundancy: sku == 'Premium' ? 'Enabled' : 'Disabled'
  }
}

output id string = cr.id
output name string = cr.name
output loginServer string = cr.properties.loginServer
```

---

## Virtual Network with Subnets

```bicep
// modules/vnet.bicep
param name string
param location string
param tags object
param addressSpace string = '10.0.0.0/16'
param subnets array = [
  { name: 'snet-app',  addressPrefix: '10.0.1.0/24', delegations: [] }
  { name: 'snet-data', addressPrefix: '10.0.2.0/24', delegations: [] }
]

resource vnet 'Microsoft.Network/virtualNetworks@2024-01-01' = {
  name: name
  location: location
  tags: tags
  properties: {
    addressSpace: { addressPrefixes: [addressSpace] }
    subnets: [
      for subnet in subnets: {
        name: subnet.name
        properties: {
          addressPrefix: subnet.addressPrefix
          delegations: subnet.delegations
        }
      }
    ]
  }
}

output id string = vnet.id
output name string = vnet.name
output subnetIds object = toObject(vnet.properties.subnets, s => s.name, s => s.id)
```

---

## Service Bus Namespace + Queue

```bicep
// modules/service-bus.bicep
param namespaceName string
param location string
param tags object
@allowed(['Basic', 'Standard', 'Premium'])
param sku string = 'Standard'
param queues array = []   // [{ name: 'my-queue', maxDeliveryCount: 10 }]

resource ns 'Microsoft.ServiceBus/namespaces@2022-10-01-preview' = {
  name: namespaceName
  location: location
  tags: tags
  sku: { name: sku, tier: sku }
  properties: {
    minimumTlsVersion: '1.2'
    disableLocalAuth: true
  }
}

resource queueResources 'Microsoft.ServiceBus/namespaces/queues@2022-10-01-preview' = [
  for q in queues: {
    parent: ns
    name: q.name
    properties: {
      maxDeliveryCount: q.?maxDeliveryCount ?? 10
      deadLetteringOnMessageExpiration: true
      lockDuration: 'PT1M'
    }
  }
]

output id string = ns.id
output name string = ns.name
output endpoint string = ns.properties.serviceBusEndpoint
```

---

## User-Assigned Managed Identity

```bicep
// modules/managed-identity.bicep
param name string
param location string
param tags object

resource identity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: name
  location: location
  tags: tags
}

output id string = identity.id
output name string = identity.name
output principalId string = identity.properties.principalId
output clientId string = identity.properties.clientId
```

---

## Role Assignment helper

```bicep
// modules/role-assignment.bicep
// Deploy at resourceGroup or subscription scope
param principalId string
@allowed(['Device', 'ForeignGroup', 'Group', 'ServicePrincipal', 'User'])
param principalType string = 'ServicePrincipal'
param roleDefinitionId string   // built-in role GUID

resource ra 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(resourceGroup().id, principalId, roleDefinitionId)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleDefinitionId)
    principalId: principalId
    principalType: principalType
  }
}

output id string = ra.id
```

Common built-in role GUIDs:

| Role | GUID |
|------|------|
| Owner | `8e3af657-a8ff-443c-a75c-2fe8c4bcb635` |
| Contributor | `b24988ac-6180-42a0-ab88-20f7382dd24c` |
| Reader | `acdd72a7-3385-48ef-bd42-f606fba81ae7` |
| Key Vault Secrets User | `4633458b-17de-408a-b874-0445c86b69e6` |
| Key Vault Secrets Officer | `b86a8fe4-44ce-4948-aee5-eccb2c155cd7` |
| Storage Blob Data Contributor | `ba92f5b4-2d11-453d-a403-e96b0029c9fe` |
| Storage Blob Data Reader | `2a2b9908-6ea1-4ae2-8e65-a410df84e7d1` |
| AcrPush | `8311e382-0749-4cb8-b61a-304f252e45ec` |
| AcrPull | `7f951dda-4ed3-4680-a7ca-43fe172d538d` |
| Monitoring Contributor | `749f88d5-cbae-40b8-bcfc-e573ddc772fa` |
