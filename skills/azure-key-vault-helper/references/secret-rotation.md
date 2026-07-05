# Secret Rotation Patterns

## Why rotate secrets

- Limits the blast radius of a leaked credential
- Required by most compliance frameworks (PCI DSS, SOC 2, ISO 27001)
- Reduces risk from ex-employees or compromised service principals
- Some credentials (SAS tokens, OAuth client secrets) have mandatory expiry

## Rotation strategies

| Credential type | Rotation approach |
|----------------|------------------|
| Storage account key | Azure-native auto-rotation via Event Grid |
| SQL / Postgres password | Function-based rotation (DINE pattern) |
| Service principal client secret | Entra ID expiry + pipeline rotation |
| API keys (third-party) | Manual or webhook-triggered |
| Certificates | Key Vault auto-renew (DigiCert / Let's Encrypt) |
| Symmetric encryption keys | Key Vault key rotation policy |

---

## Key Vault key rotation policy

For cryptographic keys (not secrets), Key Vault manages rotation natively:

```bash
# Set rotation policy: rotate 30 days before expiry, notify 7 days before
az keyvault key rotation-policy update \
  --vault-name my-kv \
  --name my-key \
  --value '{
    "lifetimeActions": [
      {
        "trigger": { "timeBeforeExpiry": "P30D" },
        "action": { "type": "Rotate" }
      },
      {
        "trigger": { "timeBeforeExpiry": "P7D" },
        "action": { "type": "Notify" }
      }
    ],
    "attributes": { "expiryTime": "P1Y" }
  }'

# Show current rotation policy
az keyvault key rotation-policy show --vault-name my-kv --name my-key

# Trigger manual rotation (creates new version)
az keyvault key rotate --vault-name my-kv --name my-key
```

Applications using `DefaultAzureCredential` and the Key Vault SDK automatically use the latest key version when they call `GetKey` — no restart needed.

---

## Storage account key rotation

Azure can notify Key Vault when a storage key is near expiry and trigger rotation automatically.

```bash
# Create a Key Vault managed storage account
STORAGE_ID=$(az storage account show --name mysa --resource-group myRG --query id -o tsv)

az keyvault storage add \
  --vault-name my-kv \
  --name mysa-storage \
  --account-id $STORAGE_ID \
  --active-key-name key1 \
  --auto-regenerate-key true \
  --regeneration-period P60D   # rotate every 60 days

# List managed storage accounts
az keyvault storage list --vault-name my-kv

# Manually regenerate a key
az keyvault storage regenerate-key \
  --vault-name my-kv --name mysa-storage --key-name key1
```

---

## Certificate auto-renewal

Key Vault integrates with DigiCert and GlobalSign for auto-renewal. Self-signed certs auto-renew natively.

```bash
# Create a certificate with auto-renew policy
az keyvault certificate create \
  --vault-name my-kv --name www-contoso-com \
  --policy '{
    "issuerParameters": { "name": "Self" },
    "keyProperties": { "exportable": true, "keySize": 2048, "keyType": "RSA", "reuseKey": false },
    "lifetimeActions": [
      {
        "action": { "actionType": "AutoRenew" },
        "trigger": { "daysBeforeExpiry": 30 }
      },
      {
        "action": { "actionType": "EmailContacts" },
        "trigger": { "daysBeforeExpiry": 60 }
      }
    ],
    "secretProperties": { "contentType": "application/x-pkcs12" },
    "x509CertificateProperties": {
      "subject": "CN=www.contoso.com",
      "subjectAlternativeNames": { "dnsNames": ["www.contoso.com"] },
      "validityInMonths": 12
    }
  }'

# Set certificate contacts for expiry notifications
az keyvault certificate contact add \
  --vault-name my-kv \
  --email platform@contoso.com \
  --name "Platform Team" \
  --phone "+1-555-0100"

# Check certificate expiry dates
az keyvault certificate list \
  --vault-name my-kv \
  --query "sort_by([].{Name:name, Expires:attributes.expires}, &Expires)" \
  --output table
```

---

## Function-based rotation (SQL password example)

The canonical pattern for rotating secrets that require coordination (update credential, test it, then update the vault):

### Architecture

```
Event Grid (secret near expiry)
  → Azure Function (rotate)
       ├── Generate new password
       ├── Update SQL Server login
       ├── Create new secret version in KV
       └── Disable old secret version
```

### Event Grid subscription

```bash
# Subscribe to Key Vault near-expiry events
az eventgrid event-subscription create \
  --name rotate-sql-password \
  --source-resource-id $(az keyvault show --name my-kv --resource-group myRG --query id -o tsv) \
  --endpoint $(az functionapp show --name my-rotation-func --resource-group myRG \
    --query "defaultHostName" -o tsv | sed 's/$//; s|$|/api/RotateSecret|') \
  --endpoint-type webhook \
  --included-event-types Microsoft.KeyVault.SecretNearExpiry
```

### Python rotation function

```python
import json, logging, os, pyodbc, secrets, string
import azure.functions as func
from azure.identity import DefaultAzureCredential
from azure.keyvault.secrets import SecretClient

def generate_password(length=24):
    chars = string.ascii_letters + string.digits + "!@#$%^&*"
    return ''.join(secrets.choice(chars) for _ in range(length))

def main(event: func.EventGridEvent):
    data = event.get_json()
    vault_url = data["VaultName"]   # https://my-kv.vault.azure.net
    secret_name = data["ObjectName"]

    credential = DefaultAzureCredential()
    client = SecretClient(vault_url=vault_url, credential=credential)

    # Get current secret to extract metadata (e.g. which SQL server)
    current = client.get_secret(secret_name)
    sql_server = current.properties.tags.get("sql-server")
    sql_user = current.properties.tags.get("sql-user")

    # Generate new password
    new_password = generate_password()

    # Update SQL
    conn_str = f"Driver={{ODBC Driver 18 for SQL Server}};Server={sql_server};Database=master;UID={sql_user};PWD={current.value};Encrypt=yes"
    with pyodbc.connect(conn_str) as conn:
        conn.execute(f"ALTER LOGIN [{sql_user}] WITH PASSWORD = '{new_password}'")

    # Create new secret version
    new_secret = client.set_secret(
        secret_name, new_password,
        tags={"sql-server": sql_server, "sql-user": sql_user},
        expires_on=datetime.utcnow() + timedelta(days=90)
    )

    # Disable old version
    client.update_secret_properties(
        secret_name, current.properties.version, enabled=False
    )

    logging.info(f"Rotated {secret_name}. New version: {new_secret.properties.version}")
```

---

## Service principal client secret rotation

```bash
# List expiring client secrets
APP_ID="<app-object-id>"
az ad app credential list --id $APP_ID \
  --query "sort_by([].{DisplayName:displayName, EndDate:endDateTime}, &EndDate)" --output table

# Add a new client secret (overlap period — both old and new are valid)
NEW_SECRET=$(az ad app credential reset \
  --id $APP_ID \
  --display-name "rotate-$(date +%Y%m%d)" \
  --years 1 \
  --append \
  --query password -o tsv)

# Store new secret in Key Vault
az keyvault secret set \
  --vault-name my-kv \
  --name sp-myapp-client-secret \
  --value "$NEW_SECRET" \
  --expires "$(date -u -d '+1 year' '+%Y-%m-%dT%H:%M:%SZ')"

# After confirming apps use the new secret, remove old credential
OLD_KEY_ID="<key-id-from-credential-list>"
az ad app credential delete --id $APP_ID --key-id $OLD_KEY_ID
```

---

## Expiry monitoring

### Alert on secrets expiring within 30 days

```kql
// Azure Resource Graph query — run in portal or via CLI
resources
| where type == "microsoft.keyvault/vaults"
| project vaultName = name, resourceGroup, subscriptionId
```

```bash
# CLI: list secrets expiring within 30 days across a vault
THIRTY_DAYS=$(date -u -d '+30 days' '+%Y-%m-%dT%H:%M:%SZ')

az keyvault secret list --vault-name my-kv \
  --query "[?attributes.expires != null && attributes.expires < '$THIRTY_DAYS'].{Name:name, Expires:attributes.expires}" \
  --output table
```

### Azure Monitor alert via Key Vault events

```bash
# Alert when a secret is about to expire (Event Grid + action group)
az monitor activity-log alert create \
  --name "kv-secret-near-expiry" \
  --resource-group myRG \
  --condition category=Policy and operationName=Microsoft.KeyVault.SecretNearExpiry \
  --action-group $(az monitor action-group show --name ops-alerts --resource-group myRG --query id -o tsv)
```

---

## Two-version rotation (zero-downtime)

For credentials that can't be changed atomically (two services share a credential), use a two-phase approach:

**Phase 1 — add new version:**
1. Generate new credential
2. Provision new credential at the provider (add new key, don't remove old)
3. Create new Key Vault secret version
4. Wait for all consumers to pick up new version (cache TTL + restart window)

**Phase 2 — remove old version:**
5. Disable old secret version in Key Vault
6. Remove old credential from the provider
7. Verify no requests are failing

```bash
# Phase 1: create new version
az keyvault secret set --vault-name my-kv --name db-password --value "$NEW_VALUE"

# Phase 2 (after consumers have restarted): disable old version
OLD_VERSION="<previous-version-id>"
az keyvault secret set-attributes \
  --vault-name my-kv --name db-password --version $OLD_VERSION --enabled false
```

---

## Rotation runbook checklist

- [ ] Document each secret: name, owner, consumer list, rotation period, provider steps
- [ ] Use tags on secrets to store metadata: `sql-server`, `sql-user`, `owner`, `rotation-period`
- [ ] Set `expires` on every secret at creation time
- [ ] Configure Event Grid near-expiry subscription for automated secrets
- [ ] For manual secrets: set a calendar reminder 2 weeks before expiry
- [ ] Test rotation in dev/staging before automating on prod
- [ ] Ensure consumers use the **latest** secret version (no hardcoded version in URI)
- [ ] Enable diagnostic logs → Log Analytics to audit all secret reads and writes
- [ ] Review secret access patterns quarterly: remove unused identities from RBAC
