# Access Patterns: RBAC, Managed Identity, Workload Identity

## Pattern 1: App Service / Azure Functions (system-assigned identity)

The simplest pattern — no credentials to manage.

```bash
# 1. Enable system-assigned identity on the app
az webapp identity assign --name myapp --resource-group myRG

# 2. Get the identity's principal ID
PRINCIPAL_ID=$(az webapp identity show --name myapp --resource-group myRG --query principalId -o tsv)
VAULT_ID=$(az keyvault show --name my-kv --resource-group myRG --query id -o tsv)

# 3. Grant Secrets User
az role assignment create \
  --role "Key Vault Secrets User" \
  --assignee-object-id $PRINCIPAL_ID \
  --assignee-principal-type ServicePrincipal \
  --scope $VAULT_ID
```

Reference secrets from app settings:

```
@Microsoft.KeyVault(SecretUri=https://my-kv.vault.azure.net/secrets/db-password/)
```

The App Service runtime resolves the reference at startup and injects the value as an environment variable. The app code sees a plain string — no SDK needed.

---

## Pattern 2: AKS — Workload Identity (recommended for Kubernetes)

Binds a Kubernetes service account to a managed identity using OIDC federation. No secrets stored in the cluster.

### Prerequisites

- AKS cluster with `--enable-oidc-issuer` and `--enable-workload-identity`
- Key Vault with RBAC authorization enabled

### Setup

```bash
# Variables
CLUSTER="aks-myapp"
RG="myRG"
NAMESPACE="myapp"
SA_NAME="myapp-sa"
IDENTITY_NAME="id-myapp"
VAULT_NAME="my-kv"

# 1. Create user-assigned managed identity
az identity create --name $IDENTITY_NAME --resource-group $RG
PRINCIPAL_ID=$(az identity show --name $IDENTITY_NAME --resource-group $RG --query principalId -o tsv)
CLIENT_ID=$(az identity show --name $IDENTITY_NAME --resource-group $RG --query clientId -o tsv)

# 2. Grant Key Vault access
az role assignment create \
  --role "Key Vault Secrets User" \
  --assignee-object-id $PRINCIPAL_ID \
  --assignee-principal-type ServicePrincipal \
  --scope $(az keyvault show --name $VAULT_NAME --resource-group $RG --query id -o tsv)

# 3. Get the OIDC issuer URL from AKS
OIDC_URL=$(az aks show --name $CLUSTER --resource-group $RG \
  --query oidcIssuerProfile.issuerURL -o tsv)

# 4. Create federated credential linking the K8s service account to the identity
az identity federated-credential create \
  --name "aks-${NAMESPACE}-${SA_NAME}" \
  --identity-name $IDENTITY_NAME \
  --resource-group $RG \
  --issuer $OIDC_URL \
  --subject "system:serviceaccount:${NAMESPACE}:${SA_NAME}" \
  --audience api://AzureADTokenExchange
```

### Kubernetes manifests

```yaml
# Service account annotated with the managed identity client ID
apiVersion: v1
kind: ServiceAccount
metadata:
  name: myapp-sa
  namespace: myapp
  annotations:
    azure.workload.identity/client-id: "<CLIENT_ID>"
---
# Pod that uses the service account
apiVersion: apps/v1
kind: Deployment
metadata:
  name: myapp
  namespace: myapp
spec:
  template:
    metadata:
      labels:
        azure.workload.identity/use: "true"
    spec:
      serviceAccountName: myapp-sa
      containers:
        - name: myapp
          image: myregistry.azurecr.io/myapp:latest
          env:
            - name: AZURE_CLIENT_ID
              value: "<CLIENT_ID>"
            - name: KEY_VAULT_URL
              value: "https://my-kv.vault.azure.net"
```

The app uses `DefaultAzureCredential()` — it detects the workload identity token automatically.

### Using Secrets Store CSI Driver (mount as files or env vars)

```bash
# Install the CSI driver add-on
az aks enable-addons \
  --addons azure-keyvault-secrets-provider \
  --name $CLUSTER --resource-group $RG
```

```yaml
apiVersion: secrets-store.csi.x-k8s.io/v1
kind: SecretProviderClass
metadata:
  name: kv-secrets
  namespace: myapp
spec:
  provider: azure
  secretObjects:                          # optional: sync to K8s Secret
    - secretName: myapp-secrets
      type: Opaque
      data:
        - objectName: db-password
          key: DB_PASSWORD
  parameters:
    usePodIdentity: "false"
    useVMManagedIdentity: "false"
    clientID: "<CLIENT_ID>"
    keyvaultName: my-kv
    cloudName: ""
    objects: |
      array:
        - |
          objectName: db-password
          objectType: secret
          objectVersion: ""
        - |
          objectName: api-key
          objectType: secret
    tenantId: "<TENANT_ID>"
---
apiVersion: apps/v1
kind: Deployment
spec:
  template:
    metadata:
      labels:
        azure.workload.identity/use: "true"
    spec:
      serviceAccountName: myapp-sa
      volumes:
        - name: secrets
          csi:
            driver: secrets-store.csi.k8s.io
            readOnly: true
            volumeAttributes:
              secretProviderClass: kv-secrets
      containers:
        - name: myapp
          volumeMounts:
            - name: secrets
              mountPath: "/mnt/secrets"
              readOnly: true
          env:
            - name: DB_PASSWORD
              valueFrom:
                secretKeyRef:
                  name: myapp-secrets
                  key: DB_PASSWORD
```

---

## Pattern 3: Azure DevOps pipeline

```yaml
# azure-pipelines.yml
steps:
  # Option A: AzureKeyVault task — downloads secrets as pipeline variables
  - task: AzureKeyVault@2
    inputs:
      azureSubscription: 'my-service-connection'
      KeyVaultName: 'my-kv'
      SecretsFilter: 'db-password,api-key'
      RunAsPreJob: true     # makes secrets available to all jobs

  # Option B: Use Azure CLI within a task (uses service connection identity)
  - task: AzureCliTask@2
    inputs:
      azureSubscription: 'my-service-connection'
      scriptType: bash
      script: |
        SECRET=$(az keyvault secret show --vault-name my-kv --name db-password --query value -o tsv)
        echo "##vso[task.setvariable variable=DB_PASSWORD;issecret=true]$SECRET"
```

The service connection's service principal (or managed identity if using a self-hosted agent with MSI) must have `Key Vault Secrets User` on the vault.

---

## Pattern 4: GitHub Actions

```yaml
# .github/workflows/deploy.yml
permissions:
  id-token: write
  contents: read

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: azure/login@v2
        with:
          client-id: ${{ secrets.AZURE_CLIENT_ID }}
          tenant-id: ${{ secrets.AZURE_TENANT_ID }}
          subscription-id: ${{ secrets.AZURE_SUBSCRIPTION_ID }}

      # Option A: get-keyvault-secrets action
      - uses: azure/get-keyvault-secrets@v1
        id: kv
        with:
          keyvault: my-kv
          secrets: 'db-password, api-key'

      - run: echo "DB=${{ steps.kv.outputs.db-password }}"

      # Option B: az CLI
      - name: Get secret via CLI
        run: |
          SECRET=$(az keyvault secret show --vault-name my-kv --name db-password --query value -o tsv)
          echo "::add-mask::$SECRET"
          echo "DB_PASSWORD=$SECRET" >> $GITHUB_ENV
```

---

## Pattern 5: Cross-tenant access (B2B / partner scenarios)

Grant a service principal from another tenant access to your Key Vault:

```bash
# The external principal's object ID must be looked up in YOUR tenant
# (it appears as a guest or service principal after consent)
EXTERNAL_PRINCIPAL_ID="..."   # object ID in your tenant

az role assignment create \
  --role "Key Vault Secrets User" \
  --assignee-object-id $EXTERNAL_PRINCIPAL_ID \
  --assignee-principal-type ServicePrincipal \
  --scope $(az keyvault show --name my-kv --resource-group myRG --query id -o tsv)
```

---

## Access troubleshooting matrix

| Symptom | First check | Fix |
|---------|------------|-----|
| `403 Forbidden` from SDK | `az role assignment list --scope <vault-id> --assignee <principalId>` | Add correct RBAC role |
| `403` in access policy mode | `az keyvault show --query properties.accessPolicies` | Add permission to policy |
| Works locally, fails in Azure | Is managed identity enabled? `az webapp identity show` | Enable identity, assign role |
| `VaultNotFound` | Network ACL blocking request | Add IP/subnet or use private endpoint |
| `SecretNotFound` | Secret name typo or wrong version | `az keyvault secret list --vault-name` to verify |
| KV reference shows `Invalid` in App Service | Identity not assigned or role missing | Check RBAC; may take 1–2 min to propagate |
| AKS pod gets 401 | Federated credential subject mismatch | Verify `system:serviceaccount:<ns>:<sa>` |
| Secret value is stale in App Service | Reference pinned to old version | Remove version from URI to get latest |
