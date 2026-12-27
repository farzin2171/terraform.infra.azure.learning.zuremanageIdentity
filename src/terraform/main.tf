# =============================================================================
# main.tf - The foundation every other file builds on
# =============================================================================

# The Azure "folder" that holds everything for this app.
# Docs: https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/resource_group
resource "azurerm_resource_group" "main" {
  name     = "${var.application_name}-${var.environment_name}-rg"
  location = var.location
}

# Storage account and function app names must be GLOBALLY unique, so we add this
# suffix to them. Terraform keeps it in state, so it is stable between runs.
# Docs: https://registry.terraform.io/providers/hashicorp/random/latest/docs/resources/string
resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}
