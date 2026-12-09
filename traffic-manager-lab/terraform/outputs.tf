output "primary_website_url" {
  description = "Primary application website"
  value       = "https://${azurerm_storage_account.primary.primary_web_host}"
}

output "secondary_website_url" {
  description = "Secondary application website"
  value       = "https://${azurerm_storage_account.secondary.primary_web_host}"
}

output "traffic_manager_fqdn" {
  description = "Traffic Manager DNS endpoint"
  value       = azurerm_traffic_manager_profile.lab.fqdn
}
