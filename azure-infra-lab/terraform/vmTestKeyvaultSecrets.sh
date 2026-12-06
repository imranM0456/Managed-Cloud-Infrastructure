
#!/usr/bin/env bash

set -euo pipefail

# Azure configuration
RESOURCE_GROUP="rg-azure-infra-lab"
VM_NAME="vm-azure-infra-lab"
KEY_VAULT="kv-azure-infra-lab-2026"
SECRET_NAME="lab-test-secret"
SECRET_VALUE="PrivateEndpoint-Test-2026"

VAULT_URL="https://${KEY_VAULT}.vault.azure.net"
API_VERSION="7.4"

echo "===================================="
echo " Azure Key Vault VM Test"
echo "===================================="

# 1. Test Private DNS and connectivity
echo
echo "1. Testing Private DNS and connectivity..."

az vm run-command invoke \
  --resource-group "$RESOURCE_GROUP" \
  --name "$VM_NAME" \
  --command-id RunShellScript \
  --scripts "
nslookup ${KEY_VAULT}.vault.azure.net
curl -sS -o /dev/null -w 'HTTP status: %{http_code}\n' --connect-timeout 10 ${VAULT_URL}
"

# 2. Get Managed Identity token
echo
echo "2. Getting VM Managed Identity token..."

az vm run-command invoke \
  --resource-group "$RESOURCE_GROUP" \
  --name "$VM_NAME" \
  --command-id RunShellScript \
  --scripts '
TOKEN=$(curl -sS -H Metadata:true \
"http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https%3A%2F%2Fvault.azure.net" \
| python3 -c "import sys,json; print(json.load(sys.stdin)[\"access_token\"])")

echo "Managed Identity token acquired successfully."
'

# 3. Create or update the secret
echo
echo "3. Creating/updating Key Vault secret..."

az vm run-command invoke \
  --resource-group "$RESOURCE_GROUP" \
  --name "$VM_NAME" \
  --command-id RunShellScript \
  --scripts "
TOKEN=\$(curl -sS -H Metadata:true \
'http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https%3A%2F%2Fvault.azure.net' \
| python3 -c 'import sys,json; print(json.load(sys.stdin)[\"access_token\"])')

curl -sS -X PUT \
-H \"Authorization: Bearer \$TOKEN\" \
-H 'Content-Type: application/json' \
-d '{\"value\":\"${SECRET_VALUE}\"}' \
'${VAULT_URL}/secrets/${SECRET_NAME}?api-version=${API_VERSION}'
"

# 4. Retrieve the secret
echo
echo "4. Reading Key Vault secret..."

az vm run-command invoke \
  --resource-group "$RESOURCE_GROUP" \
  --name "$VM_NAME" \
  --command-id RunShellScript \
  --scripts "
TOKEN=\$(curl -sS -H Metadata:true \
'http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https%3A%2F%2Fvault.azure.net' \
| python3 -c 'import sys,json; print(json.load(sys.stdin)[\"access_token\"])')

curl -sS -w '\nHTTP status: %{http_code}\n' \
-H \"Authorization: Bearer \$TOKEN\" \
'${VAULT_URL}/secrets/${SECRET_NAME}?api-version=${API_VERSION}'
"

echo
echo "===================================="
echo " Key Vault tests completed"
echo "===================================="
