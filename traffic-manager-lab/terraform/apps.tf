resource "azurerm_storage_blob" "primary_index" {
  name                   = "index.html"
  storage_account_name   = azurerm_storage_account.primary.name
  storage_container_name = "$web"
  type                   = "Block"
  source                 = "${path.module}/../apps/primary/index.html"
  content_type           = "text/html"
}

resource "azurerm_storage_blob" "primary_health" {
  name                   = "health.html"
  storage_account_name   = azurerm_storage_account.primary.name
  storage_container_name = "$web"
  type                   = "Block"
  source                 = "${path.module}/../apps/primary/health.html"
  content_type           = "text/html"
}

resource "azurerm_storage_blob" "secondary_index" {
  name                   = "index.html"
  storage_account_name   = azurerm_storage_account.secondary.name
  storage_container_name = "$web"
  type                   = "Block"
  source                 = "${path.module}/../apps/secondary/index.html"
  content_type           = "text/html"
}

resource "azurerm_storage_blob" "secondary_health" {
  name                   = "health.html"
  storage_account_name   = azurerm_storage_account.secondary.name
  storage_container_name = "$web"
  type                   = "Block"
  source                 = "${path.module}/../apps/secondary/health.html"
  content_type           = "text/html"
}
