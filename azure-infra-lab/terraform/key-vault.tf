resource "azurerm_key_vault" "lab" {
  name                = "kv-azure-infra-lab-2026"
  location            = var.location
  resource_group_name = azurerm_resource_group.lab.name
  tenant_id           = data.azurerm_client_config.me.tenant_id

  sku_name = "standard"

  rbac_authorization_enabled     = true
  public_network_access_enabled = false

  soft_delete_retention_days = 7
  purge_protection_enabled   = false

  tags = {
    Environment = "Lab"
    Project     = "Managed-Cloud-Infrastructure"
    ManagedBy   = "Terraform"
  }
}

data "azurerm_client_config" "me" {}
