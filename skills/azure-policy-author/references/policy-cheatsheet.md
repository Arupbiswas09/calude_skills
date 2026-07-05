# Azure Policy Cheatsheet

## Policy definition skeleton

```json
{
  "name": "my-policy-name",
  "type": "Microsoft.Authorization/policyDefinitions",
  "properties": {
    "displayName": "Short title shown in portal",
    "description": "What is enforced and why.",
    "policyType": "Custom",
    "mode": "All",
    "metadata": {
      "category": "Security",
      "version": "1.0.0"
    },
    "parameters": {},
    "policyRule": {
      "if": {},
      "then": { "effect": "Audit" }
    }
  }
}
```

## Modes

| Mode | Evaluates |
|------|-----------|
| `All` | All resource types including RGs and subscriptions |
| `Indexed` | Only resource types that support tags + location |
| `Microsoft.Kubernetes.Data` | AKS pod/container policies (Gatekeeper) |
| `Microsoft.KeyVault.Data` | Key Vault keys and certificates data plane |
| `Microsoft.Network.Data` | Azure Virtual Network Manager |

## Effects (ordered weakest → strongest)

| Effect | Behaviour |
|--------|-----------|
| `Disabled` | Policy not evaluated |
| `Audit` | Log non-compliance; no block |
| `AuditIfNotExists` | Audit if related resource is missing |
| `Append` | Append properties (additive only) |
| `Modify` | Add/replace/remove tags or properties |
| `DeployIfNotExists` | Deploy related resource if missing |
| `Deny` | Block the PUT/PATCH request |
| `DenyAction` | Block specific ARM actions (e.g., delete) |
| `Manual` | Human attestation required |

## Condition operators

```json
{ "field": "...", "equals": "value" }
{ "field": "...", "notEquals": "value" }
{ "field": "...", "like": "prefix-*" }        // * wildcard
{ "field": "...", "notLike": "test-*" }
{ "field": "...", "match": "app-???-[0-9]" }  // ? = any char
{ "field": "...", "matchInsensitively": "app-*" }
{ "field": "...", "in": ["a", "b", "c"] }
{ "field": "...", "notIn": ["a", "b"] }
{ "field": "...", "contains": "substring" }
{ "field": "...", "notContains": "substring" }
{ "field": "...", "containsKey": "tagName" }
{ "field": "...", "notContainsKey": "tagName" }
{ "field": "...", "exists": "true" }
{ "field": "...", "exists": "false" }
{ "field": "...", "less": 5 }
{ "field": "...", "lessOrEquals": 5 }
{ "field": "...", "greater": 5 }
{ "field": "...", "greaterOrEquals": 5 }
```

## Logical operators

```json
{ "allOf": [condA, condB] }          // AND
{ "anyOf": [condA, condB] }          // OR
{ "not": { ...condition... } }       // NOT
```

## Field references

```json
// Resource type
{ "field": "type" }

// Resource name
{ "field": "name" }

// Resource location
{ "field": "location" }

// A tag value
{ "field": "tags['environment']" }

// Dynamic tag using parameter
{ "field": "[concat('tags[', parameters('tagName'), ']')]" }

// A property alias
{ "field": "Microsoft.Storage/storageAccounts/minimumTlsVersion" }

// Array alias — any element matches
{ "field": "Microsoft.Storage/storageAccounts/networkAcls.ipRules[*].action", "equals": "Allow" }

// Count of array elements
{ "count": { "field": "Microsoft.Storage/storageAccounts/networkAcls.ipRules[*]" }, "greater": 0 }
```

## Policy functions

```json
// Reference resource group tags
"[resourceGroup().tags['environment']]"

// Reference subscription
"[subscription().subscriptionId]"

// Concatenate
"[concat('value-', parameters('env'))]"

// Current field value (in existenceCondition)
"[field('name')]"
"[field('location')]"
"[field('Microsoft.Storage/storageAccounts/minimumTlsVersion')]"

// Request details
"[requestContext().apiVersion]"
```

## Parameter types

| Type | JSON type | Example |
|------|-----------|---------|
| `String` | string | `"eastus"` |
| `Array` | array | `["eastus","westeurope"]` |
| `Object` | object | `{"key":"val"}` |
| `Boolean` | boolean | `true` |
| `Integer` | number | `90` |
| `Float` | number | `1.5` |

## CLI quick reference

```bash
# Create a policy definition from file
az policy definition create \
  --name my-policy \
  --display-name "My Policy" \
  --description "Description" \
  --rules ./policy-rule.json \
  --params ./policy-params.json \
  --mode All \
  --metadata '{"category":"Security","version":"1.0.0"}'

# List custom policy definitions
az policy definition list --query "[?policyType=='Custom'].{Name:name,DisplayName:displayName}"

# Show a built-in policy
az policy definition show --name "a6fb4358-5bf4-4ad7-ba82-2cd2f41ce5e9"

# Search built-in policies
az policy definition list --query "[?policyType=='BuiltIn' && contains(displayName,'TLS')].{Name:name,DisplayName:displayName}"

# Assign a policy
az policy assignment create \
  --name my-assignment \
  --policy "/subscriptions/{subId}/providers/Microsoft.Authorization/policyDefinitions/my-policy" \
  --scope "/subscriptions/{subId}" \
  --params '{"effect":{"value":"Deny"}}' \
  --display-name "My Policy Assignment"

# List assignments at subscription scope
az policy assignment list --scope "/subscriptions/{subId}"

# Show compliance summary
az policy state summarize \
  --resource-group myRG \
  --query "results.policyAssignments[].{Policy:policyAssignmentId,NonCompliant:results.nonCompliantResources}"

# List non-compliant resources
az policy state list \
  --resource-group myRG \
  --filter "complianceState eq 'NonCompliant'" \
  --query "[].{Resource:resourceId,Policy:policyDefinitionName,Reason:complianceReasonCode}"

# Trigger a compliance scan
az policy state trigger-scan --resource-group myRG

# Delete an assignment
az policy assignment delete --name my-assignment --scope "/subscriptions/{subId}"

# Create remediation task
az policy remediation create \
  --name remediate-task \
  --policy-assignment "/subscriptions/{subId}/providers/Microsoft.Authorization/policyAssignments/my-assignment" \
  --resource-discovery-mode ReEvaluateCompliance

# Check remediation progress
az policy remediation show --name remediate-task

# Create exemption
az policy exemption create \
  --name my-exemption \
  --policy-assignment "/subscriptions/{subId}/providers/Microsoft.Authorization/policyAssignments/my-assignment" \
  --exemption-category Waiver \
  --scope "/subscriptions/{subId}/resourceGroups/myRG/providers/Microsoft.Storage/storageAccounts/mysa" \
  --expires-on "2026-12-31T00:00:00Z"
```

## Finding aliases

```bash
# All aliases for a namespace
az provider show --namespace Microsoft.Storage \
  --expand resourceTypes \
  --query "resourceTypes[?resourceType=='storageAccounts'].aliases[].name" -o tsv

# Filter to specific property
az provider show --namespace Microsoft.KeyVault \
  --expand resourceTypes \
  --query "resourceTypes[?resourceType=='vaults'].aliases[?contains(name,'softDelete')].name" -o tsv
```

## Common alias examples

| Property | Alias |
|----------|-------|
| Storage minimum TLS | `Microsoft.Storage/storageAccounts/minimumTlsVersion` |
| Storage public blob access | `Microsoft.Storage/storageAccounts/allowBlobPublicAccess` |
| Storage HTTPS only | `Microsoft.Storage/storageAccounts/supportsHttpsTrafficOnly` |
| Key Vault soft delete | `Microsoft.KeyVault/vaults/enableSoftDelete` |
| Key Vault purge protection | `Microsoft.KeyVault/vaults/enablePurgeProtection` |
| Key Vault RBAC auth | `Microsoft.KeyVault/vaults/enableRbacAuthorization` |
| SQL TLS version | `Microsoft.Sql/servers/minimalTlsVersion` |
| App Service HTTPS only | `Microsoft.Web/sites/httpsOnly` |
| App Service min TLS | `Microsoft.Web/sites/siteConfig.minTlsVersion` |
| AKS RBAC enabled | `Microsoft.ContainerService/managedClusters/enableRBAC` |
| NSG security rules | `Microsoft.Network/networkSecurityGroups/securityRules[*]` |

## Built-in policy IDs (frequently used)

| Policy | ID |
|--------|-----|
| Require a tag on resource groups | `96670d01-0a4d-4649-9c89-2d3abc0a5025` |
| Inherit a tag from resource group | `cd3aa116-8754-49c9-a813-ad46512ece54` |
| Storage: require minimum TLS 1.2 | `fe83a0eb-a853-422d-aac2-1bffd182c5d0` |
| Storage: disable public blob access | `4fa4b6c0-31ca-4c0d-b10d-24b96f62a751` |
| Key Vault: enable soft delete | `1e66c121-a66a-4b1f-9b83-0fd99bf0fc2d` |
| Key Vault: enable purge protection | `0b60c0b2-2dc2-4e1c-b5c9-abbed971de53` |
| SQL: require TLS 1.2 | `32e6bbec-16b6-44c2-be37-c5b672d103cf` |
| App Service: HTTPS only | `a4af4a39-4135-47fb-b175-47fbdf85311d` |
| Enable diagnostic settings (initiative) | `0868462e-646c-4fe3-9ced-a733534b6a2c` |
| Allowed locations | `e56962a6-4747-49cd-b67b-bf8b01975c4c` |
| Allowed resource types | `a08ec900-254a-4555-9bf5-e42af04b5c5c` |
