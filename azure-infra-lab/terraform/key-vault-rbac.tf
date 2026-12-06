



# Deployment user - manage Key Vault secrets
resource "azurerm_role_assignment" "deployment_user_secrets_officer" {
  count = var.deployment_user_object_id != null ? 1 : 0

  scope                = azurerm_key_vault.lab.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = var.deployment_user_object_id
}

resource "azurerm_role_assignment" "vm_key_vault_secrets_user" {
  scope                = azurerm_key_vault.lab.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_linux_virtual_machine.lab.identity[0].principal_id
}

# VM - manage Key Vault secrets when running Terraform
resource "azurerm_role_assignment" "vm_key_vault_secrets_officer" {
  scope                = azurerm_key_vault.lab.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = azurerm_linux_virtual_machine.lab.identity[0].principal_id
}