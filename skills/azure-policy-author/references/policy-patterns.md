# Common Policy Patterns

## Tagging

### Require a tag on all resources

```json
{
  "policyRule": {
    "if": {
      "allOf": [
        {
          "field": "type",
          "notIn": [
            "Microsoft.Resources/subscriptions/resourceGroups",
            "Microsoft.Resources/deployments"
          ]
        },
        {
          "field": "[concat('tags[', parameters('tagName'), ']')]",
          "exists": "false"
        }
      ]
    },
    "then": { "effect": "[parameters('effect')]" }
  }
}
```

### Require tag on resource groups

```json
{
  "policyRule": {
    "if": {
      "allOf": [
        { "field": "type", "equals": "Microsoft.Resources/subscriptions/resourceGroups" },
        { "field": "[concat('tags[', parameters('tagName'), ']')]", "exists": "false" }
      ]
    },
    "then": { "effect": "[parameters('effect')]" }
  }
}
```

### Inherit tag from resource group (Modify)

```json
{
  "policyRule": {
    "if": {
      "allOf": [
        { "field": "type", "notIn": ["Microsoft.Resources/subscriptions/resourceGroups"] },
        {
          "field": "[concat('tags[', parameters('tagName'), ']')]",
          "notEquals": "[resourceGroup().tags[parameters('tagName')]]"
        }
      ]
    },
    "then": {
      "effect": "Modify",
      "details": {
        "roleDefinitionIds": ["/providers/Microsoft.Authorization/roleDefinitions/b24988ac-6180-42a0-ab88-20f7382dd24c"],
        "operations": [{
          "operation": "addOrReplace",
          "field": "[concat('tags[', parameters('tagName'), ']')]",
          "value": "[resourceGroup().tags[parameters('tagName')]]"
        }]
      }
    }
  }
}
```

### Require tag value to match allowed list

```json
{
  "parameters": {
    "tagName": { "type": "String" },
    "allowedValues": { "type": "Array" }
  },
  "policyRule": {
    "if": {
      "allOf": [
        { "field": "[concat('tags[', parameters('tagName'), ']')]", "exists": "true" },
        { "field": "[concat('tags[', parameters('tagName'), ']')]", "notIn": "[parameters('allowedValues')]" }
      ]
    },
    "then": { "effect": "Deny" }
  }
}
```

---

## Location restrictions

### Allowed locations for resources

```json
{
  "parameters": {
    "allowedLocations": {
      "type": "Array",
      "metadata": { "strongType": "location" }
    }
  },
  "policyRule": {
    "if": {
      "allOf": [
        { "field": "location", "notIn": "[parameters('allowedLocations')]" },
        { "field": "location", "notEquals": "global" },
        { "field": "type", "notEquals": "Microsoft.AzureActiveDirectory/b2cDirectories" }
      ]
    },
    "then": { "effect": "Deny" }
  }
}
```

### Allowed locations for resource groups

```json
{
  "policyRule": {
    "if": {
      "allOf": [
        { "field": "type", "equals": "Microsoft.Resources/subscriptions/resourceGroups" },
        { "field": "location", "notIn": "[parameters('allowedLocations')]" }
      ]
    },
    "then": { "effect": "Deny" }
  }
}
```

---

## SKU restrictions

### Allowed Storage Account SKUs

```json
{
  "parameters": {
    "allowedSkus": {
      "type": "Array",
      "defaultValue": ["Standard_LRS", "Standard_GRS", "Standard_ZRS"]
    }
  },
  "policyRule": {
    "if": {
      "allOf": [
        { "field": "type", "equals": "Microsoft.Storage/storageAccounts" },
        { "field": "Microsoft.Storage/storageAccounts/sku.name", "notIn": "[parameters('allowedSkus')]" }
      ]
    },
    "then": { "effect": "Deny" }
  }
}
```

### Allowed VM SKUs

```json
{
  "parameters": {
    "listOfAllowedSKUs": {
      "type": "Array",
      "metadata": { "strongType": "VMSKUs" }
    }
  },
  "policyRule": {
    "if": {
      "allOf": [
        { "field": "type", "equals": "Microsoft.Compute/virtualMachines" },
        { "field": "Microsoft.Compute/virtualMachines/sku.name", "notIn": "[parameters('listOfAllowedSKUs')]" }
      ]
    },
    "then": { "effect": "Deny" }
  }
}
```

---

## Security enforcement

### Storage: require minimum TLS 1.2

```json
{
  "policyRule": {
    "if": {
      "allOf": [
        { "field": "type", "equals": "Microsoft.Storage/storageAccounts" },
        { "field": "Microsoft.Storage/storageAccounts/minimumTlsVersion", "notEquals": "TLS1_2" }
      ]
    },
    "then": { "effect": "[parameters('effect')]" }
  }
}
```

### Storage: deny public blob access

```json
{
  "policyRule": {
    "if": {
      "allOf": [
        { "field": "type", "equals": "Microsoft.Storage/storageAccounts" },
        { "field": "Microsoft.Storage/storageAccounts/allowBlobPublicAccess", "equals": "true" }
      ]
    },
    "then": { "effect": "Deny" }
  }
}
```

### Key Vault: require soft-delete and purge protection (Modify)

```json
{
  "policyRule": {
    "if": {
      "allOf": [
        { "field": "type", "equals": "Microsoft.KeyVault/vaults" },
        {
          "anyOf": [
            { "field": "Microsoft.KeyVault/vaults/enableSoftDelete", "notEquals": "true" },
            { "field": "Microsoft.KeyVault/vaults/enablePurgeProtection", "notEquals": "true" }
          ]
        }
      ]
    },
    "then": {
      "effect": "Modify",
      "details": {
        "roleDefinitionIds": ["/providers/Microsoft.Authorization/roleDefinitions/f25e0fa2-a7c8-4377-a976-54943a77a395"],
        "operations": [
          { "operation": "addOrReplace", "field": "Microsoft.KeyVault/vaults/enableSoftDelete", "value": true },
          { "operation": "addOrReplace", "field": "Microsoft.KeyVault/vaults/enablePurgeProtection", "value": true }
        ]
      }
    }
  }
}
```

### App Service: enforce HTTPS only

```json
{
  "policyRule": {
    "if": {
      "allOf": [
        { "field": "type", "equals": "Microsoft.Web/sites" },
        { "field": "Microsoft.Web/sites/httpsOnly", "notEquals": "true" }
      ]
    },
    "then": { "effect": "[parameters('effect')]" }
  }
}
```

### App Service: enforce minimum TLS 1.2

```json
{
  "policyRule": {
    "if": {
      "allOf": [
        { "field": "type", "in": ["Microsoft.Web/sites", "Microsoft.Web/sites/slots"] },
        { "field": "Microsoft.Web/sites/config.minTlsVersion", "notEquals": "1.2" }
      ]
    },
    "then": { "effect": "[parameters('effect')]" }
  }
}
```

### SQL: require TLS 1.2

```json
{
  "policyRule": {
    "if": {
      "allOf": [
        { "field": "type", "equals": "Microsoft.Sql/servers" },
        { "field": "Microsoft.Sql/servers/minimalTlsVersion", "notEquals": "1.2" }
      ]
    },
    "then": { "effect": "[parameters('effect')]" }
  }
}
```

### Deny public network access on SQL

```json
{
  "policyRule": {
    "if": {
      "allOf": [
        { "field": "type", "equals": "Microsoft.Sql/servers" },
        { "field": "Microsoft.Sql/servers/publicNetworkAccess", "notEquals": "Disabled" }
      ]
    },
    "then": { "effect": "[parameters('effect')]" }
  }
}
```

---

## Diagnostic settings (DeployIfNotExists)

### Send Key Vault audit logs to Log Analytics

```json
{
  "parameters": {
    "logAnalyticsWorkspaceId": { "type": "String", "metadata": { "displayName": "Log Analytics Workspace Resource ID" } },
    "effect": { "type": "String", "allowedValues": ["DeployIfNotExists","AuditIfNotExists","Disabled"], "defaultValue": "DeployIfNotExists" }
  },
  "policyRule": {
    "if": { "field": "type", "equals": "Microsoft.KeyVault/vaults" },
    "then": {
      "effect": "[parameters('effect')]",
      "details": {
        "type": "Microsoft.Insights/diagnosticSettings",
        "name": "setByPolicy",
        "existenceCondition": {
          "field": "Microsoft.Insights/diagnosticSettings/workspaceId",
          "equals": "[parameters('logAnalyticsWorkspaceId')]"
        },
        "roleDefinitionIds": ["/providers/Microsoft.Authorization/roleDefinitions/b24988ac-6180-42a0-ab88-20f7382dd24c"],
        "deployment": {
          "properties": {
            "mode": "incremental",
            "template": {
              "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
              "contentVersion": "1.0.0.0",
              "parameters": {
                "resourceName": { "type": "string" },
                "location": { "type": "string" },
                "workspaceId": { "type": "string" }
              },
              "resources": [{
                "type": "Microsoft.KeyVault/vaults/providers/diagnosticSettings",
                "apiVersion": "2021-05-01-preview",
                "name": "[concat(parameters('resourceName'),'/Microsoft.Insights/setByPolicy')]",
                "location": "[parameters('location')]",
                "properties": {
                  "workspaceId": "[parameters('workspaceId')]",
                  "logs": [
                    { "category": "AuditEvent", "enabled": true },
                    { "category": "AzurePolicyEvaluationDetails", "enabled": true }
                  ],
                  "metrics": [{ "category": "AllMetrics", "enabled": true }]
                }
              }]
            },
            "parameters": {
              "resourceName": { "value": "[field('name')]" },
              "location": { "value": "[field('location')]" },
              "workspaceId": { "value": "[parameters('logAnalyticsWorkspaceId')]" }
            }
          }
        }
      }
    }
  }
}
```

---

## Resource naming

### Require resource name to match a pattern

```json
{
  "parameters": {
    "namePattern": { "type": "String", "metadata": { "displayName": "Name pattern (match syntax)" } },
    "resourceType": { "type": "String" }
  },
  "policyRule": {
    "if": {
      "allOf": [
        { "field": "type", "equals": "[parameters('resourceType')]" },
        { "field": "name", "notMatch": "[parameters('namePattern')]" }
      ]
    },
    "then": { "effect": "Deny" }
  }
}
```

Example assignment params: `namePattern = "app-???-*"`, `resourceType = "Microsoft.Web/sites"`

---

## Deny resource type

```json
{
  "parameters": {
    "deniedResourceTypes": { "type": "Array" }
  },
  "policyRule": {
    "if": { "field": "type", "in": "[parameters('deniedResourceTypes')]" },
    "then": { "effect": "Deny" }
  }
}
```

---

## Prevent deletion (DenyAction)

```json
{
  "policyRule": {
    "if": { "field": "type", "equals": "Microsoft.KeyVault/vaults" },
    "then": {
      "effect": "DenyAction",
      "details": { "actionNames": ["delete"] }
    }
  }
}
```
