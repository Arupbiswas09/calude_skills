# Initiatives, Assignments, and Remediation

## Initiative (policy set) structure

An initiative groups related policies so they can be assigned and reported on together.

```json
{
  "name": "contoso-baseline-security",
  "type": "Microsoft.Authorization/policySetDefinitions",
  "properties": {
    "displayName": "Contoso Baseline Security",
    "description": "Enforces baseline security controls across all subscriptions.",
    "policyType": "Custom",
    "metadata": { "category": "Security", "version": "2.0.0" },
    "parameters": {
      "logAnalyticsWorkspaceId": {
        "type": "String",
        "metadata": { "displayName": "Log Analytics Workspace ID" }
      },
      "allowedLocations": {
        "type": "Array",
        "defaultValue": ["eastus", "westeurope"],
        "metadata": { "displayName": "Allowed locations", "strongType": "location" }
      }
    },
    "policyDefinitions": [
      {
        "policyDefinitionId": "/subscriptions/{subId}/providers/Microsoft.Authorization/policyDefinitions/require-environment-tag",
        "policyDefinitionReferenceId": "require-environment-tag",
        "parameters": {
          "tagName": { "value": "environment" },
          "effect": { "value": "Deny" }
        }
      },
      {
        "policyDefinitionId": "/subscriptions/{subId}/providers/Microsoft.Authorization/policyDefinitions/deploy-kv-diag",
        "policyDefinitionReferenceId": "deploy-kv-diagnostics",
        "parameters": {
          "logAnalyticsWorkspaceId": { "value": "[parameters('logAnalyticsWorkspaceId')]" }
        }
      },
      {
        "policyDefinitionId": "/providers/Microsoft.Authorization/policyDefinitions/e56962a6-4747-49cd-b67b-bf8b01975c4c",
        "policyDefinitionReferenceId": "allowed-locations",
        "parameters": {
          "listOfAllowedLocations": { "value": "[parameters('allowedLocations')]" }
        }
      }
    ]
  }
}
```

```bash
# Create the initiative
az policy set-definition create \
  --name contoso-baseline-security \
  --display-name "Contoso Baseline Security" \
  --description "Enforces baseline security controls." \
  --definitions ./initiative-definitions.json \
  --params ./initiative-params.json \
  --metadata '{"category":"Security","version":"2.0.0"}'

# Update initiative (add/change policies)
az policy set-definition update \
  --name contoso-baseline-security \
  --definitions ./initiative-definitions.json

# List initiatives
az policy set-definition list --query "[?policyType=='Custom'].{Name:name,DisplayName:displayName}"
```

---

## Assignment scopes and inheritance

Policy assignments apply to the scope and all child scopes. Management group assignments cascade to all subscriptions.

```
Tenant root
└── Management group: contoso
    ├── Management group: platform        ← assign here → applies to all below
    │   ├── Subscription: connectivity
    │   └── Subscription: identity
    └── Management group: landing-zones
        ├── Subscription: prod-sub
        │   ├── Resource group: rg-app    ← assign here → applies to RG only
        │   └── Resource group: rg-data
        └── Subscription: dev-sub
```

```bash
# Assignment at management group scope
az policy assignment create \
  --name baseline-security \
  --display-name "Contoso Baseline Security" \
  --policy-set-definition "/providers/Microsoft.Management/managementGroups/contoso/providers/Microsoft.Authorization/policySetDefinitions/contoso-baseline-security" \
  --scope "/providers/Microsoft.Management/managementGroups/contoso" \
  --params '{"logAnalyticsWorkspaceId":{"value":"/subscriptions/{subId}/resourceGroups/rg-monitoring/providers/Microsoft.OperationalInsights/workspaces/law-central"}}' \
  --location eastus \
  --mi-system-assigned   # required for DeployIfNotExists / Modify

# Assignment at subscription scope
az policy assignment create \
  --name storage-tls \
  --policy "fe83a0eb-a853-422d-aac2-1bffd182c5d0" \
  --scope "/subscriptions/{subId}" \
  --params '{"effect":{"value":"Deny"}}'

# Assignment at resource group scope
az policy assignment create \
  --name rg-tagging \
  --policy "/subscriptions/{subId}/providers/Microsoft.Authorization/policyDefinitions/require-environment-tag" \
  --scope "/subscriptions/{subId}/resourceGroups/rg-app" \
  --params '{"tagName":{"value":"environment"},"effect":{"value":"Deny"}}'
```

---

## Role assignment for managed identity (required for DINE / Modify)

When assigning a `DeployIfNotExists` or `Modify` policy, the system-assigned managed identity of the assignment must have the roles listed in the policy's `roleDefinitionIds`:

```bash
# Get the assignment's managed identity principal ID
PRINCIPAL_ID=$(az policy assignment show \
  --name baseline-security \
  --scope "/subscriptions/{subId}" \
  --query identity.principalId -o tsv)

# Assign Contributor at subscription scope (adjust scope/role to match policy's roleDefinitionIds)
az role assignment create \
  --role Contributor \
  --assignee-object-id $PRINCIPAL_ID \
  --assignee-principal-type ServicePrincipal \
  --scope "/subscriptions/{subId}"
```

---

## Compliance reporting

```bash
# Summary for a subscription
az policy state summarize --subscription {subId}

# Summary for a resource group
az policy state summarize --resource-group myRG

# Non-compliant resources in a subscription
az policy state list \
  --subscription {subId} \
  --filter "complianceState eq 'NonCompliant'" \
  --select "resourceId,policyDefinitionName,policyAssignmentName,complianceReasonCode" \
  --output table

# Non-compliant resources for a specific assignment
az policy state list \
  --policy-assignment "/subscriptions/{subId}/providers/Microsoft.Authorization/policyAssignments/storage-tls" \
  --filter "complianceState eq 'NonCompliant'"

# Compliance details for a specific resource
az policy state list \
  --resource "/subscriptions/{subId}/resourceGroups/myRG/providers/Microsoft.Storage/storageAccounts/mysa" \
  --query "[].{Policy:policyDefinitionName, State:complianceState, Effect:effectiveEffect}"

# Force re-evaluation (don't wait for 15-min cycle)
az policy state trigger-scan --subscription {subId}
az policy state trigger-scan --resource-group myRG
```

---

## Remediation tasks

Remediation tasks bring non-compliant resources into compliance by running the `then` block of a `DeployIfNotExists` or `Modify` policy against existing resources.

```bash
# Remediate all non-compliant resources for an assignment (subscription scope)
az policy remediation create \
  --name "remediate-$(date +%Y%m%d)" \
  --policy-assignment "/subscriptions/{subId}/providers/Microsoft.Authorization/policyAssignments/deploy-kv-diag" \
  --resource-discovery-mode ReEvaluateCompliance

# Remediate only within a resource group
az policy remediation create \
  --name "remediate-rg-$(date +%Y%m%d)" \
  --policy-assignment "/subscriptions/{subId}/providers/Microsoft.Authorization/policyAssignments/deploy-kv-diag" \
  --resource-group myRG \
  --resource-discovery-mode ReEvaluateCompliance

# Remediate a specific policy within an initiative assignment
az policy remediation create \
  --name "remediate-kv-diag" \
  --policy-assignment "/subscriptions/{subId}/providers/Microsoft.Authorization/policyAssignments/baseline-security" \
  --definition-reference-id "deploy-kv-diagnostics" \
  --resource-discovery-mode ReEvaluateCompliance

# Monitor progress
az policy remediation show --name "remediate-kv-diag"
az policy remediation list --query "[].{Name:name, State:provisioningState, Succeeded:deploymentSummary.successfulDeployments, Failed:deploymentSummary.failedDeployments}"

# Cancel a running remediation
az policy remediation cancel --name "remediate-kv-diag"
```

`resource-discovery-mode` options:
- `ExistingNonCompliant` — use cached compliance state (fast, may miss recent changes)
- `ReEvaluateCompliance` — re-scan before remediating (slower, more accurate)

---

## Exemptions

Exemptions exclude a resource (or scope) from a policy assignment without removing the assignment.

```bash
# Waiver: intentional non-compliance (known exception, accepted risk)
az policy exemption create \
  --name "legacy-tls-waiver" \
  --display-name "Legacy app: TLS 1.1 until Q3 migration" \
  --description "App requires TLS 1.1 for compatibility with on-prem partner. Tracked in issue #4521." \
  --exemption-category Waiver \
  --policy-assignment "/subscriptions/{subId}/providers/Microsoft.Authorization/policyAssignments/require-tls12" \
  --scope "/subscriptions/{subId}/resourceGroups/rg-legacy/providers/Microsoft.Web/sites/legacy-app" \
  --expires-on "2026-09-30T00:00:00Z"

# Mitigated: compliance achieved another way
az policy exemption create \
  --name "custom-diag-mitigated" \
  --display-name "Custom diagnostic pipeline in place" \
  --exemption-category Mitigated \
  --policy-assignment "/subscriptions/{subId}/providers/Microsoft.Authorization/policyAssignments/deploy-diag-settings" \
  --scope "/subscriptions/{subId}/resourceGroups/rg-platform"

# List exemptions
az policy exemption list --query "[].{Name:name,Category:exemptionCategory,Expires:expiresOn,Scope:id}"

# Delete an exemption
az policy exemption delete --name "legacy-tls-waiver" \
  --scope "/subscriptions/{subId}/resourceGroups/rg-legacy/providers/Microsoft.Web/sites/legacy-app"
```

---

## Testing workflow (before production assignment)

1. **Write** the policy definition and create it at subscription scope as `Custom`
2. **Assign** in `Audit` mode to a test resource group
3. **Trigger scan**: `az policy state trigger-scan --resource-group test-rg`
4. **Check state**: `az policy state list --resource-group test-rg --filter "complianceState eq 'NonCompliant'"`
5. **Verify** the correct resources are flagged and the correct ones are not
6. **For DINE/Modify**: run a remediation task and confirm resources are updated as expected
7. **Switch to `Deny`** (or `DeployIfNotExists`) and assign to production scope
8. **Set an expiry reminder** for any exemptions

---

## Common initiative categories (built-in)

| Category | Built-in initiative |
|----------|-------------------|
| Regulatory compliance | NIST SP 800-53 R5, CIS Azure 2.0, PCI DSS 4 |
| Security | Microsoft cloud security benchmark |
| Monitoring | Enable Azure Monitor for VMs, AKS |
| Guest configuration | Windows/Linux OS baseline |
| Key Vault | Key Vault recommendations |
| Storage | Secure transfer, access control |

```bash
# List all built-in initiatives
az policy set-definition list \
  --query "[?policyType=='BuiltIn'].{Name:name,DisplayName:displayName,Category:metadata.category}" \
  --output table

# Show a specific built-in initiative's policy list
az policy set-definition show \
  --name "1f3afdf9-d0c9-4c3d-847f-89da613e70a8" \
  --query "policyDefinitions[].{RefId:policyDefinitionReferenceId,Id:policyDefinitionId}"
```
