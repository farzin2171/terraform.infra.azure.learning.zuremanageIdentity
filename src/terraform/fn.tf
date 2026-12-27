# =============================================================================
# fn.tf - The Azure Function App and everything it needs to run
# =============================================================================
# Docs: https://learn.microsoft.com/azure/azure-functions/functions-overview
# =============================================================================

# Internal storage for the Functions runtime (keys, bookkeeping). This is NOT
# the account under test; that one is in storage.tf. As in the zurefunction
# project, the runtime still reaches this one with an access key.
resource "azurerm_storage_account" "functions" {
  name                     = "stfn${var.application_name}${var.environment_name}${random_string.suffix.result}"
  resource_group_name      = azurerm_resource_group.main.name
  location                 = azurerm_resource_group.main.location
  account_tier             = "Standard"
  account_replication_type = "LRS"
}

# The compute. B1 is small and cheap but NOT free: run `terraform destroy` when
# you finish.
resource "azurerm_service_plan" "main" {
  name                = "asp-${var.application_name}-${var.environment_name}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  os_type             = "Linux"
  sku_name            = "B1"
}

# The managed identity: an Azure-managed "service account" with no password.
# storage.tf gives it a role on the data storage account.
# https://learn.microsoft.com/entra/identity/managed-identities-azure-resources/overview
resource "azurerm_user_assigned_identity" "function_identity" {
  name                = "mi-${var.application_name}-${var.environment_name}-fn"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
}

# https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/linux_function_app
resource "azurerm_linux_function_app" "function_app" {
  name                = "func-${var.application_name}-${var.environment_name}-${random_string.suffix.result}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  service_plan_id     = azurerm_service_plan.main.id
  https_only          = true

  storage_account_name       = azurerm_storage_account.functions.name
  storage_account_access_key = azurerm_storage_account.functions.primary_access_key

  site_config {
    always_on = true # keeps the app loaded; recommended on a dedicated plan

    application_insights_connection_string = azurerm_application_insights.application_insights.connection_string

    application_stack {
      dotnet_version              = "10.0"
      use_dotnet_isolated_runtime = true # .NET 10 runs only in the isolated worker model
    }

    # Lets the Azure portal's "Test/Run" UI call the function from the browser.
    cors {
      allowed_origins     = ["https://portal.azure.com"]
      support_credentials = true
    }
  }

  app_settings = {
    # Run directly from the deployed zip package.
    "WEBSITE_RUN_FROM_PACKAGE" = "1"

    # Where the data is. These are addresses, not credentials.
    "DATA_BLOB_ENDPOINT"  = azurerm_storage_account.data.primary_blob_endpoint
    "DATA_CONTAINER_NAME" = azurerm_storage_container.values.name

    # DefaultAzureCredential reads this to know WHICH user-assigned identity to
    # use. Without it, Azure looks for a system-assigned one, which we don't have.
    "AZURE_CLIENT_ID" = azurerm_user_assigned_identity.function_identity.client_id
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.function_identity.id]
  }
}
