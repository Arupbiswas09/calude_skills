# Deployment Patterns

## Pattern decision tree

```
Is the app containerised?
├── Yes → Container deploy (ACR + managed identity)
└── No
    ├── Need zero-downtime? → Slot swap
    ├── Simple CI push? → Zip deploy via GitHub Actions / ADO
    └── Dev/test only? → Local git or VS publish
```

## Blue / Green with deployment slots

Recommended for all production web apps on S1+ or P1v3+ plans.

**Flow:**
1. Build and test artifact in CI
2. Deploy to `staging` slot
3. Run smoke tests against `https://<app>-staging.azurewebsites.net`
4. Warm up: hit health endpoint until it returns 200
5. Swap `staging` → `production` (atomic, ~seconds)
6. If issues: swap back (production → staging) to rollback

**Slot-sticky settings checklist** — these must be sticky so they do NOT travel with the swap:

| Setting | Reason sticky |
|---------|--------------|
| `ASPNETCORE_ENVIRONMENT` | Staging env must not become prod after swap |
| `APPLICATIONINSIGHTS_ROLENAME` | Telemetry attribution per slot |
| Connection strings that point to staging DB | Prod DB creds stay with prod slot |
| Feature flags for staged rollout | Control which slot gets new features |

```bash
# Full blue/green deployment script
APPNAME="myapp"
RG="myRG"
ARTIFACT="./publish.zip"

# 1. Deploy to staging
az webapp deployment source config-zip \
  --name $APPNAME --resource-group $RG --slot staging --src $ARTIFACT

# 2. Wait for app to start
sleep 30
STATUS=$(curl -s -o /dev/null -w "%{http_code}" https://$APPNAME-staging.azurewebsites.net/health)
[ "$STATUS" != "200" ] && echo "Health check failed: $STATUS" && exit 1

# 3. Swap
az webapp deployment slot swap \
  --name $APPNAME --resource-group $RG \
  --slot staging --target-slot production

echo "Swap complete. Rollback: az webapp deployment slot swap --name $APPNAME --resource-group $RG --slot production --target-slot staging"
```

## Canary / traffic splitting

Route a percentage of production traffic to the new version before full swap:

```bash
# Send 20% of traffic to staging slot
az webapp traffic-routing set \
  --name myapp --resource-group myRG \
  --distribution staging=20

# After confidence: send 100% to staging then swap
az webapp traffic-routing set --name myapp --resource-group myRG --distribution staging=100
az webapp deployment slot swap --name myapp --resource-group myRG --slot staging --target-slot production

# Clear traffic routing (100% to production)
az webapp traffic-routing clear --name myapp --resource-group myRG
```

## GitHub Actions — OIDC (recommended)

No secrets stored in GitHub — uses federated credentials.

**One-time Azure setup:**
```bash
# Create app registration or use existing managed identity
APP_ID=$(az ad app create --display-name "github-myapp-deploy" --query appId -o tsv)

# Add federated credential for the repo/branch
az ad app federated-credential create --id $APP_ID --parameters '{
  "name": "github-main",
  "issuer": "https://token.actions.githubusercontent.com",
  "subject": "repo:myorg/myrepo:ref:refs/heads/main",
  "audiences": ["api://AzureADTokenExchange"]
}'

# Assign Contributor on resource group (or Website Contributor for just the app)
az role assignment create \
  --role "Website Contributor" \
  --assignee $APP_ID \
  --scope "/subscriptions/{subId}/resourceGroups/myRG"
```

**Workflow:**
```yaml
name: Deploy

on:
  push:
    branches: [main]

permissions:
  id-token: write
  contents: read

jobs:
  deploy:
    runs-on: ubuntu-latest
    environment: production

    steps:
      - uses: actions/checkout@v4

      - uses: azure/login@v2
        with:
          client-id: ${{ secrets.AZURE_CLIENT_ID }}
          tenant-id: ${{ secrets.AZURE_TENANT_ID }}
          subscription-id: ${{ secrets.AZURE_SUBSCRIPTION_ID }}

      - name: Build
        run: dotnet publish ./src/MyApp -c Release -o ./publish

      - name: Deploy to staging slot
        uses: azure/webapps-deploy@v3
        with:
          app-name: myapp
          slot-name: staging
          package: ./publish

      - name: Smoke test
        run: |
          STATUS=$(curl -s -o /dev/null -w "%{http_code}" https://myapp-staging.azurewebsites.net/health)
          test "$STATUS" = "200"

      - name: Swap to production
        run: |
          az webapp deployment slot swap \
            --name myapp --resource-group myRG \
            --slot staging --target-slot production
```

## Azure DevOps pipeline

```yaml
trigger:
  branches:
    include: [main]

pool:
  vmImage: ubuntu-latest

variables:
  APP_NAME: myapp
  RESOURCE_GROUP: myRG

stages:
  - stage: Build
    jobs:
      - job: Build
        steps:
          - task: DotNetCoreCLI@2
            inputs:
              command: publish
              publishWebProjects: true
              arguments: '-c Release -o $(Build.ArtifactStagingDirectory)'
          - task: PublishBuildArtifacts@1
            inputs:
              PathtoPublish: $(Build.ArtifactStagingDirectory)
              ArtifactName: drop

  - stage: Deploy
    dependsOn: Build
    jobs:
      - deployment: DeployToStaging
        environment: staging
        strategy:
          runOnce:
            deploy:
              steps:
                - task: AzureWebApp@1
                  inputs:
                    azureSubscription: my-service-connection
                    appType: webAppLinux
                    appName: $(APP_NAME)
                    slotName: staging
                    package: $(Pipeline.Workspace)/drop/**/*.zip

      - job: SwapSlots
        dependsOn: DeployToStaging
        steps:
          - task: AzureAppServiceManage@0
            inputs:
              azureSubscription: my-service-connection
              Action: Swap Slots
              WebAppName: $(APP_NAME)
              ResourceGroupName: $(RESOURCE_GROUP)
              SourceSlot: staging
```

## Container deployment

**From Azure Container Registry with managed identity (no password):**

```bash
# 1. Enable managed identity on the web app
az webapp identity assign --name myapp --resource-group myRG

PRINCIPAL_ID=$(az webapp identity show --name myapp --resource-group myRG --query principalId -o tsv)
ACR_ID=$(az acr show --name myregistry --resource-group myRG --query id -o tsv)

# 2. Grant AcrPull to the app's identity
az role assignment create --role AcrPull --assignee $PRINCIPAL_ID --scope $ACR_ID

# 3. Configure container (no credentials needed — uses managed identity)
az webapp config container set \
  --name myapp --resource-group myRG \
  --container-image-name myregistry.azurecr.io/myapp:latest \
  --container-registry-url https://myregistry.azurecr.io

# 4. Enable admin access via identity (tell App Service to use managed identity for ACR)
az resource update \
  --ids $(az webapp show --name myapp --resource-group myRG --query id -o tsv) \
  --set properties.acrUseManagedIdentityCreds=true
```

**CI/CD with container:**

```yaml
# GitHub Actions — build, push, then trigger App Service pull
- name: Build and push image
  uses: docker/build-push-action@v5
  with:
    context: .
    push: true
    tags: myregistry.azurecr.io/myapp:${{ github.sha }}

- name: Update App Service container tag
  run: |
    az webapp config container set \
      --name myapp --resource-group myRG \
      --container-image-name myregistry.azurecr.io/myapp:${{ github.sha }}
    az webapp restart --name myapp --resource-group myRG --slot staging
```

## Zip deploy best practices

- Always use `WEBSITE_RUN_FROM_PACKAGE=1` — mounts the zip as a read-only filesystem, eliminates extraction overhead
- Never include `node_modules`, `.git`, or test files in the zip
- For Python/Node, let Oryx build on the server (`SCM_DO_BUILD_DURING_DEPLOYMENT=true`) rather than shipping `node_modules`
- Zip the contents of the publish output, not the folder itself:

```bash
# Correct: zip contents, not the directory
cd ./publish && zip -r ../publish.zip . && cd ..

# Wrong: creates an extra nesting level
zip -r publish.zip ./publish/
```

## Rollback strategies

| Strategy | How | Time |
|----------|-----|------|
| Slot swap back | `az webapp deployment slot swap --slot production --target-slot staging` | ~seconds |
| Redeploy previous artifact | Re-run pipeline with previous tag/SHA | minutes |
| App Service Backup restore | `az webapp deployment source config-zip` from backup | minutes |
| Container tag rollback | Update container tag to previous image SHA | ~seconds |
