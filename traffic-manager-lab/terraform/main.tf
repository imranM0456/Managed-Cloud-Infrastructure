resource "azurerm_resource_group" "lab" {
  name     = var.resource_group_name
  location = var.primary_location

  tags = {
    Environment = "Lab"
    ManagedBy   = "Terraform"
    Project     = "Traffic-Manager-Lab"
  }
}

resource "random_id" "suffix" {
  byte_length = 3
}

resource "azurerm_storage_account" "primary" {
  name                     = "tmprimary${random_id.suffix.hex}"
  resource_group_name      = azurerm_resource_group.lab.name
  location                 = var.primary_location
  account_tier             = "Standard"
  account_replication_type = "LRS"

  static_website {
    index_document     = "index.html"
    error_404_document = "404.html"
  }
}

resource "azurerm_storage_account" "secondary" {
  name                     = "tmsecondary${random_id.suffix.hex}"
  resource_group_name      = azurerm_resource_group.lab.name
  location                 = var.secondary_location
  account_tier             = "Standard"
  account_replication_type = "LRS"

  static_website {
    index_document     = "index.html"
    error_404_document = "404.html"
  }
}
