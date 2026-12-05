
resource "azurerm_role_assignment" "vm_key_vault_secrets_user" {
  scope                = azurerm_key_vault.lab.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_linux_virtual_machine.lab.identity[0].principal_id
}



# Deployment user - manage Key Vault secrets
resource "azurerm_role_assignment" "deployment_user_secrets_officer" {
  scope                = azurerm_key_vault.lab.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = "ab4e2120-d384-4704-9d7f-5789d66b2162"
}
