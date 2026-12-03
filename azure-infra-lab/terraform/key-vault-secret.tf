# resource "azurerm_key_vault_secret" "lab_test" {
#   name         = "lab-test-secret"
#   value        = "PrivateEndpoint-Test-2026"
#   key_vault_id = azurerm_key_vault.lab.id
# }