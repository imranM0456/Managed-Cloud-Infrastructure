

resource "azurerm_role_assignment" "vm_blob_contributor" {
  scope                = azurerm_storage_account.lab.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_linux_virtual_machine.lab.identity[0].principal_id
}