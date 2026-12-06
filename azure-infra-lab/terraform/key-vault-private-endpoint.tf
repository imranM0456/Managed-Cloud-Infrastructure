
resource "azurerm_private_endpoint" "key_vault" {
  name                = "pe-key-vault"
  location            = var.location
  resource_group_name = azurerm_resource_group.lab.name
  subnet_id           = azurerm_subnet.private_endpoints.id

  private_service_connection {
    name                           = "psc-key-vault"
    private_connection_resource_id = azurerm_key_vault.lab.id
    subresource_names              = ["vault"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name = "default"

    private_dns_zone_ids = [
      azurerm_private_dns_zone.key_vault.id
    ]
  }

  tags = {
    Environment = "Lab"
    Project     = "Managed-Cloud-Infrastructure"
    ManagedBy   = "Terraform"
  }
}
