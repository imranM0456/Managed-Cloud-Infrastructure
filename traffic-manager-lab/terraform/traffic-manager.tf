resource "azurerm_traffic_manager_profile" "lab" {
  name                   = "tm-traffic-manager-lab"
  resource_group_name    = azurerm_resource_group.lab.name
  traffic_routing_method = "Priority"

  dns_config {
    relative_name = "tm-lab-${random_id.suffix.hex}"
    ttl           = 30
  }

  monitor_config {
    protocol                     = "HTTPS"
    port                         = 443
    path                         = "/health.html"
    interval_in_seconds          = 30
    timeout_in_seconds           = 10
    tolerated_number_of_failures = 3
  }

  tags = {
    Environment = "Lab"
    ManagedBy   = "Terraform"
    Project     = "Traffic-Manager-Lab"
  }
}

resource "azurerm_traffic_manager_external_endpoint" "primary" {
  name              = "primary-australia-east"
  profile_id        = azurerm_traffic_manager_profile.lab.id
  target            = azurerm_storage_account.primary.primary_web_host
  endpoint_location = "Australia East"
  priority          = 1
}

resource "azurerm_traffic_manager_external_endpoint" "secondary" {
  name              = "secondary-australia-southeast"
  profile_id        = azurerm_traffic_manager_profile.lab.id
  target            = azurerm_storage_account.secondary.primary_web_host
  endpoint_location = "Australia Southeast"
  priority          = 2
}
