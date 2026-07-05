# App Service CLI & Config Cheatsheet

## App Service Plan

```bash
# Create Linux plan (P1v3)
az appservice plan create \
  --name plan-myapp-prod \
  --resource-group myRG \
  --location eastus \
  --sku P1V3 \
  --is-linux

# Scale up (change SKU)
az appservice plan update --name plan-myapp-prod --resource-group myRG --sku P2V3

# Scale out (set instance count manually)
az appservice plan update --name plan-myapp-prod --resource-group myRG --number-of-workers 3

# List plans in RG
az appservice plan list --resource-group myRG --query "[].{Name:name, SKU:sku.name, Workers:numberOfSites}"
```

## Web App

```bash
# Create web app (Linux, .NET 8)
az webapp create \
  --name myapp \
  --resource-group myRG \
  --plan plan-myapp-prod \
  --runtime "DOTNETCORE:8.0"

# Common runtimes
# "DOTNETCORE:8.0"   "NODE:20-lts"   "PYTHON:3.12"   "JAVA:17-java17"   "PHP:8.3"

# List all web apps
az webapp list --resource-group myRG --query "[].{Name:name, State:state, URL:defaultHostName}"

# Show app details
az webapp show --name myapp --resource-group myRG

# Delete
az webapp delete --name myapp --resource-group myRG
```

## App settings and connection strings

```bash
# Set app settings
az webapp config appsettings set \
  --name myapp --resource-group myRG \
  --settings KEY1=value1 KEY2=value2

# Key Vault reference
az webapp config appsettings set \
  --name myapp --resource-group myRG \
  --settings "DB_PASSWORD=@Microsoft.KeyVault(SecretUri=https://my-kv.vault.azure.net/secrets/db-password/)"

# List app settings
az webapp config appsettings list --name myapp --resource-group myRG

# Delete an app setting
az webapp config appsettings delete --name myapp --resource-group myRG --setting-names KEY1

# Set connection string
az webapp config connection-string set \
  --name myapp --resource-group myRG \
  --connection-string-type SQLAzure \
  --settings MyDb="Server=...;Database=...;"

# Mark a setting as slot-sticky
az webapp config appsettings set \
  --name myapp --resource-group myRG \
  --slot-settings ASPNETCORE_ENVIRONMENT=Production
```

## Managed identity

```bash
# Enable system-assigned identity
az webapp identity assign --name myapp --resource-group myRG

# Show identity (principalId needed for RBAC assignments)
az webapp identity show --name myapp --resource-group myRG

# Assign user-assigned identity
az webapp identity assign \
  --name myapp --resource-group myRG \
  --identities /subscriptions/{subId}/resourceGroups/myRG/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-myapp
```

## Custom domain and TLS

```bash
# Add custom domain
az webapp config hostname add \
  --webapp-name myapp --resource-group myRG \
  --hostname www.contoso.com

# Upload a PFX certificate
az webapp config ssl upload \
  --name myapp --resource-group myRG \
  --certificate-file ./cert.pfx \
  --certificate-password <password>

# Bind SSL to custom domain
az webapp config ssl bind \
  --name myapp --resource-group myRG \
  --certificate-thumbprint <thumbprint> \
  --ssl-type SNI \
  --hostname www.contoso.com

# Use App Service Managed Certificate (free, auto-renews)
az webapp config ssl create \
  --name myapp --resource-group myRG \
  --hostname www.contoso.com
```

## Deployment slots

```bash
# Create staging slot
az webapp deployment slot create \
  --name myapp --resource-group myRG \
  --slot staging \
  --configuration-source myapp   # clone settings from production

# List slots
az webapp deployment slot list --name myapp --resource-group myRG

# Swap staging → production
az webapp deployment slot swap \
  --name myapp --resource-group myRG \
  --slot staging --target-slot production

# Swap with preview (two-phase)
az webapp deployment slot swap --action preview \
  --name myapp --resource-group myRG --slot staging
# ... verify staging has prod traffic ...
az webapp deployment slot swap --action complete \
  --name myapp --resource-group myRG --slot staging

# Cancel preview swap
az webapp deployment slot swap --action reset \
  --name myapp --resource-group myRG --slot staging

# Auto-swap (automatically swap on successful deployment)
az webapp deployment slot auto-swap \
  --name myapp --resource-group myRG --slot staging --auto-swap-slot production
```

## Deployment

```bash
# Zip deploy
az webapp deployment source config-zip \
  --name myapp --resource-group myRG --slot staging \
  --src ./publish.zip

# Deploy from local git
az webapp deployment source config-local-git \
  --name myapp --resource-group myRG
# Returns git remote URL — push to it to deploy

# Deploy container image
az webapp config container set \
  --name myapp --resource-group myRG \
  --container-image-name myregistry.azurecr.io/myapp:latest \
  --container-registry-url https://myregistry.azurecr.io

# Enable continuous deployment from ACR
az webapp config container set \
  --name myapp --resource-group myRG \
  --enable-cd true

# Get publish profile (for GitHub Actions)
az webapp deployment list-publishing-profiles \
  --name myapp --resource-group myRG --xml
```

## Logging and diagnostics

```bash
# Enable application logging (filesystem, 1-day retention)
az webapp log config \
  --name myapp --resource-group myRG \
  --application-logging filesystem \
  --level information \
  --detailed-error-messages true \
  --failed-request-tracing true

# Enable web server logging
az webapp log config \
  --name myapp --resource-group myRG \
  --web-server-logging filesystem

# Stream live logs
az webapp log tail --name myapp --resource-group myRG
az webapp log tail --name myapp --resource-group myRG --filter Error

# Download log files
az webapp log download --name myapp --resource-group myRG --log-file logs.zip

# Show App Service diagnostics info
az webapp show --name myapp --resource-group myRG --query "{state:state, outboundIps:outboundIpAddresses}"
```

## Health check

```bash
# Set health check path
az webapp config set \
  --name myapp --resource-group myRG \
  --generic-configurations '{"healthCheckPath": "/health"}'
```

App Service removes an instance from the load balancer after 2 consecutive failed health checks (HTTP non-2xx or timeout). After 10 failed checks in an hour, the instance is restarted.

## Restart / stop / start

```bash
az webapp restart --name myapp --resource-group myRG
az webapp stop    --name myapp --resource-group myRG
az webapp start   --name myapp --resource-group myRG

# Restart a specific slot
az webapp restart --name myapp --resource-group myRG --slot staging
```

## Environment variables for common runtimes

| Variable | Purpose |
|----------|---------|
| `WEBSITE_RUN_FROM_PACKAGE` | `1` = mount zip, no extraction (faster start) |
| `WEBSITE_VNET_ROUTE_ALL` | `1` = route all outbound through VNet |
| `WEBSITE_DNS_SERVER` | Custom DNS server IP for VNet-integrated apps |
| `WEBSITES_ENABLE_APP_SERVICE_STORAGE` | `false` = disable persistent /home for containers |
| `DOCKER_REGISTRY_SERVER_URL` | Private registry URL |
| `DOCKER_REGISTRY_SERVER_USERNAME` | Registry username |
| `DOCKER_REGISTRY_SERVER_PASSWORD` | Registry password (use KV reference) |
| `APPLICATIONINSIGHTS_CONNECTION_STRING` | App Insights connection string |
| `ApplicationInsightsAgent_EXTENSION_VERSION` | `~3` = enable auto-instrumentation |
| `SCM_DO_BUILD_DURING_DEPLOYMENT` | `true` = Oryx build on zip deploy (Node, Python) |
| `FUNCTIONS_WORKER_RUNTIME` | `dotnet` / `node` / `python` / `java` |
| `AzureWebJobsStorage` | Storage connection for Functions |
