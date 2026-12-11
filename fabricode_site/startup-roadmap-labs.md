# Fabricode labs

Run in a **test subscription and test tenant only**. Scripts are bash unless marked. Lab numbers match startup-roadmap.md.

**Order:** 0, 4, 2, 5, 11, 9, then 1, 6, 10, then 3, 7, 8, 12, 13. Do 14–17 only when a client needs them.

## 0. Setup and budget alert
Need: Azure CLI, Terraform, Python 3, pipx, Git, PowerShell 7, kubectl, Trivy, Gitleaks and Azure Quick Review (azqr).

```bash
az login
az account set --subscription "<test-subscription-id>"
export SUB=$(az account show --query id -o tsv)
export ARM_SUBSCRIPTION_ID=$SUB
export LOC=australiaeast RG=rg-fabricode-lab
export SUFFIX=$(openssl rand -hex 3)
az group create -n $RG -l $LOC
echo "SUFFIX=$SUFFIX"   # keep this
```

Create a monthly budget with an email alert in Cost Management before anything else. A budget warns; it does not stop spending.

## 1. Terraform landing zone
```bash
SA=stfab$SUFFIX
az storage account create -n $SA -g $RG -l $LOC --sku Standard_LRS \
  --min-tls-version TLS1_2 --allow-blob-public-access false
az role assignment create --role "Storage Blob Data Contributor" \
  --assignee $(az ad signed-in-user show --query id -o tsv) \
  --scope $(az storage account show -n $SA -g $RG --query id -o tsv)
sleep 60
az storage container create -n tfstate --account-name $SA --auth-mode login

mkdir -p lab1 && cat > lab1/main.tf <<TF
terraform {
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 4.0" }
  }
  backend "azurerm" {
    resource_group_name  = "$RG"
    storage_account_name = "$SA"
    container_name       = "tfstate"
    key                  = "lab1.tfstate"
    use_azuread_auth     = true
  }
}
provider "azurerm" {
  features {}
}
data "azurerm_subscription" "current" {}
resource "azurerm_subscription_policy_assignment" "locations" {
  name                 = "allowed-locations"
  subscription_id      = data.azurerm_subscription.current.id
  policy_definition_id = "/providers/Microsoft.Authorization/policyDefinitions/e56962a6-4747-49cd-b67b-bf8b01975c4c"
  parameters = jsonencode({
    listOfAllowedLocations = { value = ["australiaeast", "australiasoutheast"] }
  })
}
TF
cd lab1 && terraform init && terraform plan -out tfplan && terraform apply tfplan; cd ..
```
**Done:** state is remote and a resource in another region is refused.

## 2. Entra ID and RBAC review
```bash
az role assignment list --all \
  --query "[?roleDefinitionName=='Owner' || roleDefinitionName=='Contributor' || roleDefinitionName=='User Access Administrator'].{who:principalName,type:principalType,role:roleDefinitionName,scope:scope}" \
  -o table
```
PowerShell:
```powershell
Install-Module Pester -Scope CurrentUser -Force -SkipPublisherCheck
Install-Module Maester -Scope CurrentUser
mkdir maester; cd maester
Install-MaesterTests
Connect-Maester
Invoke-Maester
```
Then enforce MFA and set up PIM (Entra ID P2 or trial). Keep a break-glass account.

**Done:** list of excess access, each with a fix.

## 3. Key Vault and managed identities
```bash
KV=kv-fab-$SUFFIX
az keyvault create -n $KV -g $RG -l $LOC --enable-rbac-authorization true
KVID=$(az keyvault show -n $KV --query id -o tsv)
az role assignment create --role "Key Vault Secrets Officer" \
  --assignee $(az ad signed-in-user show --query id -o tsv) --scope $KVID
sleep 60
az keyvault secret set --vault-name $KV -n demo-secret --value "not-a-real-secret"
PID=$(az identity create -g $RG -n id-app --query principalId -o tsv)
sleep 30
az role assignment create --role "Key Vault Secrets User" \
  --assignee-object-id $PID --assignee-principal-type ServicePrincipal --scope $KVID
```
**Done:** an app using `id-app` reads the secret with nothing stored in code.

## 4. Posture assessment
```bash
az security assessment list \
  --query "[?status.code=='Unhealthy'].displayName" -o tsv | sort | uniq -c | sort -rn

pipx install prowler
prowler azure --az-cli-auth --subscription-ids $SUB
```
Results land in `output/`. Defender recommendations can take hours to appear.

**Done:** top 10 findings explained in plain words, 3 fixed and rescanned.

## 5. Pipeline scans and OIDC
Add as `.github/workflows/scan.yml`:
```yaml
name: scan
on: [pull_request, workflow_dispatch]
permissions:
  contents: read
jobs:
  scan:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 0
      - run: pipx install semgrep && pipx install checkov
      - run: semgrep scan --config auto --error
      - run: checkov -d . --quiet
```
Dependencies and secrets, run locally:
```bash
trivy fs --scanners vuln,secret,misconfig .
gitleaks git .
```
For OIDC, add a federated credential for your repo, grant `id-token: write`, and use `azure/login` with client, tenant and subscription IDs. No client secret.

Pin tool and action versions (actions by commit SHA) and verify downloads. Scanners get supply-chain attacked too, Trivy included in 2026.

**Done:** a pull request with a planted fake flaw fails.

## 6. Network exposure review
```bash
az network public-ip list --query "[].{name:name,ip:ipAddress,rg:resourceGroup}" -o table
az network nsg list -o json --query "[].{nsg:name,open:securityRules[?access=='Allow' && direction=='Inbound' && (sourceAddressPrefix=='*' || sourceAddressPrefix=='Internet' || sourceAddressPrefix=='0.0.0.0/0')].name}"
az storage account list --query "[?publicNetworkAccess!='Disabled'].name" -o tsv
az sql server list --query "[?publicNetworkAccess=='Enabled'].name" -o tsv
```
These miss some paths (source lists, PaaS firewalls). Cross-check with Azure Quick Review: `azqr scan -s $SUB`.

**Done:** each public endpoint marked keep, restrict or remove.

## 7. Logging
```bash
az monitor log-analytics workspace create -g $RG -n law-fab -l $LOC --quota 0.5
LAW=$(az monitor log-analytics workspace show -g $RG -n law-fab --query id -o tsv)
az monitor diagnostic-settings subscription create -n activity-to-law \
  --location $LOC --workspace $LAW \
  --logs '[{"category":"Administrative","enabled":true},{"category":"Security","enabled":true},{"category":"Policy","enabled":true}]'
```
Query (KQL):
```
AzureActivity
| where TimeGenerated > ago(1d)
| summarize count() by OperationNameValue, Caller
| order by count_ desc
```
**Done:** you can show who changed what yesterday.

## 8. Backup and restore
```bash
SQL=sql-fab-$SUFFIX
az sql server create -g $RG -n $SQL -l $LOC --enable-ad-only-auth \
  --external-admin-principal-type User \
  --external-admin-name "$(az ad signed-in-user show --query userPrincipalName -o tsv)" \
  --external-admin-sid "$(az ad signed-in-user show --query id -o tsv)"
az sql db create -g $RG -s $SQL -n appdb -e GeneralPurpose -f Gen5 -c 1 \
  --compute-model Serverless --auto-pause-delay 60
sleep 900   # wait for a restore point
T=$(date -u +%Y-%m-%dT%H:%M:%S)
time az sql db restore -g $RG -s $SQL -n appdb --dest-name appdb-restored --time "$T"
```
**Done:** restore time recorded and data checked.

## 9. Assessment report
Save as `report.py`. It reads the Prowler CSV.
```python
import csv, sys

RANK = {"critical": 0, "high": 1, "medium": 2, "low": 3}

with open(sys.argv[1], newline="", encoding="utf-8-sig") as f:
    rows = [r for r in csv.DictReader(f, delimiter=";") if r["STATUS"] == "FAIL"]

rows.sort(key=lambda r: RANK.get(r["SEVERITY"].lower(), 4))

print("# Azure assessment\n")
print(f"Failed checks: {len(rows)}\n")
for n, r in enumerate(rows[:20], 1):
    print(f"## {n}. [{r['SEVERITY']}] {r['CHECK_TITLE']}")
    print(f"- Resource: {r['RESOURCE_NAME']}")
    print(f"- Risk: {r['RISK']}")
    print(f"- Fix: {r['REMEDIATION_RECOMMENDATION_TEXT']}\n")
```
```bash
python3 report.py output/<prowler-file>.csv > report.md
```
Edit by hand: add business impact and effort, remove false positives.

**Done:** a founder understands page one.

## 10. Hub-and-spoke with private endpoint
```bash
mkdir -p lab10 && cat > lab10/main.tf <<TF
terraform {
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 4.0" }
  }
}
provider "azurerm" {
  features {}
}
locals {
  rg  = "$RG"
  loc = "$LOC"
}
resource "azurerm_virtual_network" "v" {
  for_each            = { hub = "10.0.0.0/16", spoke = "10.1.0.0/16" }
  name                = "vnet-\${each.key}"
  address_space       = [each.value]
  location            = local.loc
  resource_group_name = local.rg
}
resource "azurerm_virtual_network_peering" "p" {
  for_each                  = { hub = "spoke", spoke = "hub" }
  name                      = "\${each.key}-to-\${each.value}"
  resource_group_name       = local.rg
  virtual_network_name      = azurerm_virtual_network.v[each.key].name
  remote_virtual_network_id = azurerm_virtual_network.v[each.value].id
}
resource "azurerm_subnet" "pe" {
  name                 = "snet-pe"
  resource_group_name  = local.rg
  virtual_network_name = azurerm_virtual_network.v["spoke"].name
  address_prefixes     = ["10.1.1.0/24"]
}
resource "azurerm_storage_account" "s" {
  name                          = "stpe$SUFFIX"
  resource_group_name           = local.rg
  location                      = local.loc
  account_tier                  = "Standard"
  account_replication_type      = "LRS"
  public_network_access_enabled = false
}
resource "azurerm_private_dns_zone" "blob" {
  name                = "privatelink.blob.core.windows.net"
  resource_group_name = local.rg
}
resource "azurerm_private_dns_zone_virtual_network_link" "l" {
  for_each              = azurerm_virtual_network.v
  name                  = "link-\${each.key}"
  resource_group_name   = local.rg
  private_dns_zone_name = azurerm_private_dns_zone.blob.name
  virtual_network_id    = each.value.id
}
resource "azurerm_private_endpoint" "blob" {
  name                = "pe-blob"
  resource_group_name = local.rg
  location            = local.loc
  subnet_id           = azurerm_subnet.pe.id
  private_service_connection {
    name                           = "psc-blob"
    private_connection_resource_id = azurerm_storage_account.s.id
    subresource_names              = ["blob"]
    is_manual_connection           = false
  }
  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [azurerm_private_dns_zone.blob.id]
  }
}
TF
cd lab10 && terraform init && terraform apply; cd ..
```
**Done:** from a VM in either VNet, the blob name resolves to a 10.1.x address.

## 11. Vulnerability fix cycle
```bash
trivy image --severity CRITICAL,HIGH nginx:1.20 > before.txt
trivy image --severity CRITICAL,HIGH nginx:stable > after.txt
grep Total before.txt after.txt
```
Record each finding: severity, exposed or not, owner, fix-by date, rescan result.

**Done:** before and after evidence, plus accepted risks with reasons.

## 12. Monitoring and incident drill
```bash
AG=$(az monitor action-group create -g $RG -n ag-ops \
  --action email me you@example.com --query id -o tsv)
az monitor activity-log alert create -g $RG -n nsg-changed \
  --scope /subscriptions/$SUB --action-group $AG \
  --condition category=Administrative and operationName=Microsoft.Network/networkSecurityGroups/write
```
Change any NSG, then time the alert, your response and the rollback.

**Done:** one-page postmortem.

## 13. Drift and cost
```bash
cd lab1
terraform plan -detailed-exitcode -no-color > drift.txt
case $? in 0) echo "no drift";; 2) echo "drift or pending change";; *) echo "error";; esac
cd ..
```
Change something in the portal and run again. Export Cost Analysis and list 3 savings.

**Done:** drift caught and a one-page cost report.

## 14. Move an app to private networking
Deploy a small app and database with public access, add private endpoints and DNS as in lab 10, give the app VNet integration, test, then disable public access.

```bash
az storage account update -n <name> -g $RG --public-network-access Disabled
```
**Done:** app works, public access fails.

## 15. AKS with GitOps
```bash
az extension add -n k8s-configuration
az aks create -g $RG -n aks-lab --node-count 1 --generate-ssh-keys
az k8s-configuration flux create -g $RG -c aks-lab -t managedClusters \
  -n cluster-config --namespace cluster-config --scope cluster \
  -u https://github.com/Azure/gitops-flux2-kustomize-helm-mt --branch main \
  --kustomization name=infra path=./infrastructure prune=true
az aks stop -g $RG -n aks-lab
```
**Done:** with the cluster running, repeat from your own fork and roll back a Git commit.

## 16. Self-service environments
```yaml
name: new-environment
on:
  workflow_dispatch:
    inputs:
      env:
        type: choice
        options: [dev, test]
permissions:
  id-token: write
  contents: read
jobs:
  create:
    runs-on: ubuntu-latest
    environment: ${{ inputs.env }}
    steps:
      - uses: azure/login@v2
        with:
          client-id: ${{ vars.AZURE_CLIENT_ID }}
          tenant-id: ${{ vars.AZURE_TENANT_ID }}
          subscription-id: ${{ vars.AZURE_SUBSCRIPTION_ID }}
      - run: az group create -n rg-app-${{ inputs.env }} -l australiaeast --tags owner=${{ github.actor }}
```
**Done:** a developer gets an environment without portal access.

## 17. Sentinel (optional)
Add to lab 1 with the lab 7 workspace ID:
```
resource "azurerm_sentinel_log_analytics_workspace_onboarding" "s" {
  workspace_id = "<law-resource-id>"
}
```
Connect Entra ID and Activity logs, add 3 detection rules and handle a test incident.

**Done:** incident closed with notes.

## Clean up
```bash
terraform -chdir=lab10 destroy
terraform -chdir=lab1 destroy
az monitor diagnostic-settings subscription delete -n activity-to-law --yes
az group delete -n $RG --yes
```
Check Defender plans are off if you enabled any paid ones.
