# =============================================================================
# storage.tf - The storage account the function updates using managed identity
# =============================================================================
# This replaces the Key Vault of the zurefunction project. It is the resource
# under test: the function has no key or connection string for it, only a role.
# Docs: https://learn.microsoft.com/azure/storage/blobs/authorize-access-azure-active-directory
# =============================================================================

resource "azurerm_storage_account" "data" {
  name                     = "stdata${var.application_name}${var.environment_name}${random_string.suffix.result}"
  resource_group_name      = azurerm_resource_group.main.name
  location                 = azurerm_resource_group.main.location
  account_tier             = "Standard"
  account_replication_type = "LRS"

  # THE POINT OF THE EXPERIMENT: account keys are switched off, so Entra ID
  # (here: the managed identity) is the only way to reach the data. If the
  # function can write, managed identity is what made it work.
  shared_access_key_enabled       = false
  allow_nested_items_to_be_public = false
}

# The function stores its value in a blob inside this container.
resource "azurerm_storage_container" "values" {
  name                  = "values"
  storage_account_id    = azurerm_storage_account.data.id
  container_access_type = "private"
}

# WHO (the function's identity) + WHAT (read/write blobs) + WHERE (this account).
# Remove this resource and apply again to see the function fail with a 403.
# Whoever runs Terraform needs permission to create role assignments
# (Owner, or User Access Administrator).
# https://learn.microsoft.com/azure/role-based-access-control/built-in-roles/storage#storage-blob-data-contributor
resource "azurerm_role_assignment" "function_blob_contributor" {
  scope                = azurerm_storage_account.data.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.function_identity.principal_id
}
