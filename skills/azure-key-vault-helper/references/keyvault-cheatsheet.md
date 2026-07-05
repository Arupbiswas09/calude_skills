# Key Vault CLI & SDK Cheatsheet

## Vault management

```bash
# Create a vault (RBAC mode, soft-delete 90 days)
az keyvault create \
  --name my-kv \
  --resource-group myRG \
  --location eastus \
  --enable-rbac-authorization true \
  --retention-days 90 \
  --enable-purge-protection true \
  --sku standard

# Show vault properties
az keyvault show --name my-kv --resource-group myRG

# Update vault settings
az keyvault update \
  --name my-kv \
  --resource-group myRG \
  --enable-rbac-authorization true \
  --default-action Deny \
  --bypass AzureServices

# List vaults
az keyvault list --resource-group myRG --query "[].{Name:name, URI:properties.vaultUri}"

# Delete vault (soft-delete → 90-day recovery window)
az keyvault delete --name my-kv --resource-group myRG

# List soft-deleted vaults
az keyvault list-deleted --query "[].{Name:name, Location:properties.location}"

# Recover soft-deleted vault
az keyvault recover --name my-kv --location eastus

# Purge (permanently delete — only if purge protection is disabled)
az keyvault purge --name my-kv --location eastus
```

## Secrets

```bash
# Create / update a secret
az keyvault secret set \
  --vault-name my-kv \
  --name my-secret \
  --value "my-value" \
  --description "Database password" \
  --expires "2027-01-01T00:00:00Z" \
  --not-before "2026-01-01T00:00:00Z" \
  --tags env=prod team=platform

# Read secret value
az keyvault secret show --vault-name my-kv --name my-secret --query value -o tsv

# Read specific version
az keyvault secret show --vault-name my-kv --name my-secret --version <version-id> --query value -o tsv

# List secrets (metadata only)
az keyvault secret list --vault-name my-kv \
  --query "[].{Name:name, Enabled:attributes.enabled, Expires:attributes.expires}" --output table

# List versions of a secret
az keyvault secret list-versions --vault-name my-kv --name my-secret \
  --query "[].{Version:id, Created:attributes.created, Enabled:attributes.enabled}"

# Disable a secret version
az keyvault secret set-attributes \
  --vault-name my-kv --name my-secret --version <version-id> --enabled false

# Set expiry on existing secret
az keyvault secret set-attributes \
  --vault-name my-kv --name my-secret \
  --expires "2027-06-01T00:00:00Z"

# Delete a secret (soft-delete)
az keyvault secret delete --vault-name my-kv --name my-secret

# Recover deleted secret
az keyvault secret recover --vault-name my-kv --name my-secret

# Purge deleted secret
az keyvault secret purge --vault-name my-kv --name my-secret

# Backup and restore
az keyvault secret backup --vault-name my-kv --name my-secret --file ./backup.blob
az keyvault secret restore --vault-name my-kv --file ./backup.blob

# Download secret to file (avoid echoing to terminal)
az keyvault secret show --vault-name my-kv --name my-secret --query value -o tsv > ./secret.txt
```

## Keys

```bash
# Create RSA key
az keyvault key create \
  --vault-name my-kv --name my-key \
  --kty RSA --size 4096 \
  --ops sign verify encrypt decrypt wrapKey unwrapKey \
  --expires "2027-01-01T00:00:00Z"

# Create EC key
az keyvault key create \
  --vault-name my-kv --name my-ec-key \
  --kty EC --curve P-384 \
  --ops sign verify

# Create key in HSM (Premium SKU only)
az keyvault key create \
  --vault-name my-kv --name my-hsm-key \
  --kty RSA-HSM --size 2048

# List keys
az keyvault key list --vault-name my-kv --query "[].{Name:name, Type:keyType, Enabled:attributes.enabled}"

# Show key (returns public key, not private)
az keyvault key show --vault-name my-kv --name my-key

# Import PEM key
az keyvault key import --vault-name my-kv --name my-key --pem-file ./key.pem

# Import BYOK (HSM-protected)
az keyvault key import --vault-name my-kv --name my-key --byok-file ./key.byok

# Rotate key manually (creates new version)
az keyvault key rotate --vault-name my-kv --name my-key

# Set rotation policy
az keyvault key rotation-policy update \
  --vault-name my-kv --name my-key \
  --value '{
    "lifetimeActions": [
      { "trigger": { "timeBeforeExpiry": "P30D" }, "action": { "type": "Rotate" } },
      { "trigger": { "timeBeforeExpiry": "P7D" }, "action": { "type": "Notify" } }
    ],
    "attributes": { "expiryTime": "P1Y" }
  }'

# Disable a key
az keyvault key set-attributes --vault-name my-kv --name my-key --enabled false

# Backup / restore
az keyvault key backup --vault-name my-kv --name my-key --file ./key-backup.blob
az keyvault key restore --vault-name my-kv --file ./key-backup.blob
```

## Certificates

```bash
# Get default self-signed policy
az keyvault certificate get-default-policy > policy.json

# Create self-signed certificate
az keyvault certificate create \
  --vault-name my-kv --name my-cert \
  --policy "$(az keyvault certificate get-default-policy)"

# Create with custom policy (DigiCert CA)
az keyvault certificate create \
  --vault-name my-kv --name my-cert \
  --policy '{
    "issuerParameters": { "name": "DigiCert" },
    "keyProperties": { "exportable": true, "keySize": 2048, "keyType": "RSA", "reuseKey": false },
    "lifetimeActions": [{ "action": { "actionType": "AutoRenew" }, "trigger": { "daysBeforeExpiry": 30 } }],
    "secretProperties": { "contentType": "application/x-pkcs12" },
    "x509CertificateProperties": {
      "subject": "CN=www.contoso.com",
      "subjectAlternativeNames": { "dnsNames": ["www.contoso.com","contoso.com"] },
      "validityInMonths": 12
    }
  }'

# Import PFX
az keyvault certificate import \
  --vault-name my-kv --name my-cert \
  --file ./cert.pfx \
  --password <pfx-password>

# List certificates with expiry
az keyvault certificate list \
  --vault-name my-kv \
  --query "[].{Name:name, Expires:attributes.expires, Enabled:attributes.enabled}" --output table

# Download public cert (PEM)
az keyvault certificate download \
  --vault-name my-kv --name my-cert --encoding PEM --file ./cert.pem

# Get cert as secret (includes private key)
az keyvault secret show \
  --vault-name my-kv --name my-cert --query value -o tsv | base64 -d > ./cert.pfx

# Check pending certificate operations
az keyvault certificate pending show --vault-name my-kv --name my-cert

# Delete certificate
az keyvault certificate delete --vault-name my-kv --name my-cert
az keyvault certificate recover --vault-name my-kv --name my-cert
az keyvault certificate purge --vault-name my-kv --name my-cert
```

## Access control (RBAC mode)

```bash
# Grant Secrets User to a managed identity
az role assignment create \
  --role "Key Vault Secrets User" \
  --assignee-object-id <principalId> \
  --assignee-principal-type ServicePrincipal \
  --scope "$(az keyvault show --name my-kv --resource-group myRG --query id -o tsv)"

# Grant access to a single secret only
az role assignment create \
  --role "Key Vault Secrets User" \
  --assignee-object-id <principalId> \
  --scope "$(az keyvault show --name my-kv --resource-group myRG --query id -o tsv)/secrets/my-secret"

# List role assignments on vault
az role assignment list \
  --scope "$(az keyvault show --name my-kv --resource-group myRG --query id -o tsv)" \
  --query "[].{Principal:principalName, Role:roleDefinitionName, Scope:scope}"

# Remove role assignment
az role assignment delete \
  --role "Key Vault Secrets User" \
  --assignee <principalId> \
  --scope <vault-id>
```

## Network rules

```bash
# Set default action to Deny and allow Azure services
az keyvault update \
  --name my-kv --resource-group myRG \
  --default-action Deny \
  --bypass AzureServices

# Allow specific IP range
az keyvault network-rule add \
  --name my-kv --resource-group myRG \
  --ip-address 203.0.113.0/24

# Allow subnet (service endpoint)
az keyvault network-rule add \
  --name my-kv --resource-group myRG \
  --vnet-name myVNet --subnet snet-app

# Show current network rules
az keyvault network-rule list --name my-kv --resource-group myRG

# Remove a rule
az keyvault network-rule remove --name my-kv --resource-group myRG --ip-address 203.0.113.0/24
```

## SDK snippets

### Python

```python
from azure.identity import DefaultAzureCredential, ManagedIdentityCredential
from azure.keyvault.secrets import SecretClient
from azure.keyvault.keys import KeyClient
from azure.keyvault.certificates import CertificateClient

vault_url = "https://my-kv.vault.azure.net"
credential = DefaultAzureCredential()   # uses managed identity in Azure, az login locally

# Secrets
secret_client = SecretClient(vault_url=vault_url, credential=credential)
secret = secret_client.get_secret("my-secret")
print(secret.value)

# Set a secret
secret_client.set_secret("my-secret", "new-value", expires_on=datetime(2027, 1, 1))

# Keys
key_client = KeyClient(vault_url=vault_url, credential=credential)
key = key_client.get_key("my-key")

# Certificates
cert_client = CertificateClient(vault_url=vault_url, credential=credential)
cert = cert_client.get_certificate("my-cert")
```

### .NET / C#

```csharp
using Azure.Identity;
using Azure.Security.KeyVault.Secrets;
using Azure.Security.KeyVault.Keys;
using Azure.Security.KeyVault.Certificates;

var vaultUri = new Uri("https://my-kv.vault.azure.net");
var credential = new DefaultAzureCredential();

// Secrets
var secretClient = new SecretClient(vaultUri, credential);
KeyVaultSecret secret = await secretClient.GetSecretAsync("my-secret");
Console.WriteLine(secret.Value);

// Set secret
await secretClient.SetSecretAsync("my-secret", "new-value");

// Keys
var keyClient = new KeyClient(vaultUri, credential);
KeyVaultKey key = await keyClient.GetKeyAsync("my-key");

// Certificates
var certClient = new CertificateClient(vaultUri, credential);
KeyVaultCertificate cert = await certClient.GetCertificateAsync("my-cert");
```

### Node.js

```js
const { DefaultAzureCredential } = require("@azure/identity");
const { SecretClient } = require("@azure/keyvault-secrets");

const credential = new DefaultAzureCredential();
const client = new SecretClient("https://my-kv.vault.azure.net", credential);

const secret = await client.getSecret("my-secret");
console.log(secret.value);

await client.setSecret("my-secret", "new-value", { expiresOn: new Date("2027-01-01") });
```

## Audit log queries (KQL)

```kql
// All operations on a vault in the last 24h
AzureDiagnostics
| where ResourceProvider == "MICROSOFT.KEYVAULT"
| where Resource == "MY-KV"
| where TimeGenerated > ago(24h)
| project TimeGenerated, OperationName, ResultType, CallerIPAddress, identity_claim_oid_g, requestUri_s
| order by TimeGenerated desc

// Access denied events
AzureDiagnostics
| where ResourceProvider == "MICROSOFT.KEYVAULT"
| where ResultSignature == "Forbidden" or ResultType == "Forbidden"
| project TimeGenerated, OperationName, CallerIPAddress, identity_claim_upn_s, requestUri_s
| order by TimeGenerated desc

// Secret reads by identity
AzureDiagnostics
| where ResourceProvider == "MICROSOFT.KEYVAULT"
| where OperationName == "SecretGet"
| where TimeGenerated > ago(7d)
| summarize Count = count() by identity_claim_upn_s, requestUri_s
| order by Count desc

// Secrets nearing expiry (query Key Vault management plane via Resource Graph)
// Run this as a Resource Graph query:
// Resources
// | where type == "microsoft.keyvault/vaults"
// | project name, id, location, resourceGroup
```
