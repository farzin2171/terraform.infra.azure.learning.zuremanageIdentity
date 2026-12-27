# =============================================================================
# variables.tf - The inputs of this configuration
# =============================================================================
# Every variable has a default, so `terraform plan` works with no extra input.
# Override with -var flags, a terraform.tfvars file (git-ignored in this repo),
# or TF_VAR_<name> environment variables (this is what the CD pipeline does).
# Docs: https://developer.hashicorp.com/terraform/language/values/variables
# =============================================================================

variable "application_name" {
  type        = string
  description = "The name of the application. Used in every resource name."
  default     = "aztfmi"

  # Storage account names allow only 24 lowercase letters and digits, and ours
  # also contain a prefix, the environment and a random suffix.
  validation {
    condition     = can(regex("^[a-z0-9]{1,8}$", var.application_name))
    error_message = "application_name must be 1-8 lowercase letters or digits."
  }
}

variable "environment_name" {
  type        = string
  description = "The environment (e.g., dev, test, prod)."
  default     = "dev"

  validation {
    condition     = can(regex("^[a-z0-9]{1,4}$", var.environment_name))
    error_message = "environment_name must be 1-4 lowercase letters or digits."
  }
}

variable "location" {
  type        = string
  description = "The Azure region where resources will be deployed."
  default     = "canadacentral"
}

variable "subscription_id" {
  type        = string
  description = "The Azure subscription ID."
  # Same subscription as the zurefunction learning project. It is an identifier,
  # not a password.
  default = "3326e0b2-41f9-48a0-813b-8ba03c19383f"
}
