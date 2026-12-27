# =============================================================================
# outputs.tf - Values needed to deploy and test the function (see README)
# =============================================================================

output "resource_group_name" {
  value = azurerm_resource_group.main.name
}

output "function_app_name" {
  value = azurerm_linux_function_app.function_app.name
}

output "function_url" {
  value = "https://${azurerm_linux_function_app.function_app.default_hostname}/api/value"
}

output "data_storage_account_name" {
  value = azurerm_storage_account.data.name
}
