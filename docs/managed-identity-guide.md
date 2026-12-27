# Detailed Guide: User-Assigned Managed Identity with Azure Functions & Storage

This guide explains every piece of this project in detail, following the exact four-step flow:

1. **Create** a User-Assigned Managed Identity
2. **Grant** it Contributor access on the Storage Account
3. **Assign** it to the Azure Function App
4. **Use** it in the Azure Function code to read and update a value in Storage

---

## Architecture Overview

```
                               ┌──────────────────────────────────────────┐
                               │     User-Assigned Managed Identity       │
                               │          mi-aztfmi-dev-fn                │
                               │  • principal_id (Object ID in Entra ID)  │
                               │  • client_id    (App ID for SDK)         │
                               └───────────┬──────────────────┬───────────┘
                                           │                  │
                         (Step 3: Assigned │                  │ Step 2: RBAC Role
                          to Function App) │                  │ "Storage Blob Data Contributor"
                                           ▼                  ▼
┌────────────────────────────┐   ┌─────────────────────────────────────────┐
│    Azure Function App      │   │         Data Storage Account            │
│  func-aztfmi-dev-<suffix>  │   │       stdataaztfmidev<suffix>           │
│                            │   │  • shared_access_key_enabled = false    │
│  App Settings:             │   │  • Container: values                    │
│  • AZURE_CLIENT_ID         │──▶│  • Blob:      value.txt                 │
│  • DATA_BLOB_ENDPOINT      │   │                                         │
│  • DATA_CONTAINER_NAME     │   │  (No keys, no connection strings!)      │
└────────────────────────────┘   └─────────────────────────────────────────┘
```

### Why are there two Storage Accounts?

Azure Functions requires an internal storage account (`azurerm_storage_account.functions`) for host keys, triggers, and runtime bookkeeping. In this project we keep that separate from the **data** storage account (`azurerm_storage_account.data`) so we can turn off access keys (`shared_access_key_enabled = false`) on the data account. That way, any successful read or write is 100% proven to use the managed identity.

---

## Step 1: Create the User-Assigned Managed Identity

**File:** `src/terraform/fn.tf`

```hcl
resource "azurerm_user_assigned_identity" "function_identity" {
  name                = "mi-${var.application_name}-${var.environment_name}-fn"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
}
```

### What this creates
Azure creates a standalone service principal in Microsoft Entra ID (formerly Azure AD) with no password or client secret for you to manage or rotate.

### Key attributes exported by Terraform
| Attribute | Meaning | Where we use it |
|-----------|---------|-----------------|
| `id` | Azure Resource Manager (ARM) resource ID | Attached to the Function App's `identity.identity_ids` |
| `principal_id` | Object ID of the identity in Entra ID | Used as `principal_id` in the RBAC `azurerm_role_assignment` |
| `client_id` | Application (client) ID in Entra ID | Passed to the Function App as `AZURE_CLIENT_ID` so the Azure SDK knows which identity to request tokens for |

### Why User-Assigned instead of System-Assigned?
- A **System-Assigned** identity is created and deleted with the Function App itself.
- A **User-Assigned** identity is its own independent resource. You can assign roles to it *before* the Function App exists, share it across multiple apps if needed, and recreate the Function App without losing its role assignments.

---

## Step 2: Grant Contributor Access on the Storage Account

**File:** `src/terraform/storage.tf`

### 2.1 The Storage Account and Container

```hcl
resource "azurerm_storage_account" "data" {
  name                     = "stdata${var.application_name}${var.environment_name}${random_string.suffix.result}"
  resource_group_name      = azurerm_resource_group.main.name
  location                 = azurerm_resource_group.main.location
  account_tier             = "Standard"
  account_replication_type = "LRS"

  shared_access_key_enabled       = false
  allow_nested_items_to_be_public = false
}

resource "azurerm_storage_container" "values" {
  name                  = "values"
  storage_account_id    = azurerm_storage_account.data.id
  container_access_type = "private"
}
```

- `shared_access_key_enabled = false` disables account keys and SAS tokens signed with account keys. Only Microsoft Entra ID (RBAC) authentication is accepted.
- `storage_use_azuread = true` in `src/terraform/versions.tf` tells the Terraform `azurerm` provider itself to use Entra ID when creating the `values` container, because account keys are disabled.

### 2.2 The Role Assignment

```hcl
resource "azurerm_role_assignment" "function_blob_contributor" {
  scope                = azurerm_storage_account.data.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.function_identity.principal_id
}
```

Every Azure RBAC role assignment answers three questions:
- **WHO (`principal_id`):** the user-assigned managed identity (`function_identity.principal_id`).
- **WHAT (`role_definition_name`):** `Storage Blob Data Contributor` — grants read, write, and delete access to blobs and containers.
- **WHERE (`scope`):** the data storage account (`azurerm_storage_account.data.id`).

### Important: `Storage Blob Data Contributor` vs `Contributor`
Azure separates permissions into two planes:

| Role | Plane | What it allows | Can read/write blobs with Managed Identity? |
|------|-------|----------------|---------------------------------------------|
| **Contributor** | Control plane (ARM) | Manage the storage account resource itself (SKU, networking, tags) | **No** — returns `403 AuthorizationPermissionMismatch` |
| **Storage Blob Data Contributor** | Data plane | Read, write, and delete blobs inside containers | **Yes** |

Because our Function App needs to read and update blob contents (`value.txt`), `Storage Blob Data Contributor` is the required role.

> **Prerequisite:** Whoever runs `terraform apply` must have permission to create role assignments on the subscription or resource group (for example **Owner**, or **Contributor** + **User Access Administrator**).

---

## Step 3: Assign the User-Assigned Identity to the Azure Function

**File:** `src/terraform/fn.tf`

```hcl
resource "azurerm_linux_function_app" "function_app" {
  name                = "func-${var.application_name}-${var.environment_name}-${random_string.suffix.result}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  service_plan_id     = azurerm_service_plan.main.id
  https_only          = true

  storage_account_name       = azurerm_storage_account.functions.name
  storage_account_access_key = azurerm_storage_account.functions.primary_access_key

  # ... site_config ...

  app_settings = {
    "WEBSITE_RUN_FROM_PACKAGE" = "1"
    "DATA_BLOB_ENDPOINT"       = azurerm_storage_account.data.primary_blob_endpoint
    "DATA_CONTAINER_NAME"      = azurerm_storage_container.values.name
    "AZURE_CLIENT_ID"          = azurerm_user_assigned_identity.function_identity.client_id
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.function_identity.id]
  }
}
```

### What each part does
1. **`identity` block:** attaches `mi-aztfmi-dev-fn` to the Function App. Azure automatically injects an internal identity endpoint (`IDENTITY_ENDPOINT` and `IDENTITY_HEADER`) into the Function App's runtime environment so your code can request Entra ID access tokens.
2. **`AZURE_CLIENT_ID`:** tells `DefaultAzureCredential` *which* user-assigned identity to use. Without this setting, the SDK tries to use a system-assigned identity, which fails because we only attached a user-assigned one.
3. **`DATA_BLOB_ENDPOINT`:** the HTTPS URL of the storage account (e.g. `https://stdataaztfmidevxxxxxx.blob.core.windows.net/`). This is a public address, not a secret.
4. **`DATA_CONTAINER_NAME`:** the container name (`values`).

Notice there is **no** connection string, **no** account key, and **no** SAS token anywhere in `app_settings`.

---

## Step 4: Azure Function Code

The Function App is a **.NET 10 isolated worker** app in `src/function/`.

### 4.1 NuGet Packages (`src/function/ManagedIdentityFunction.csproj`)

| Package | Purpose |
|---------|---------|
| `Azure.Identity` | Provides `DefaultAzureCredential` to obtain Entra ID tokens from the Managed Identity |
| `Azure.Storage.Blobs` | Provides `BlobServiceClient`, `BlobContainerClient`, and `BlobClient` |
| `Microsoft.Azure.Functions.Worker` | Azure Functions isolated worker host |
| `Microsoft.Azure.Functions.Worker.Extensions.Http.AspNetCore` | HTTP trigger with ASP.NET Core `HttpRequest` / `IActionResult` |
| `Microsoft.Azure.Functions.Worker.Sdk` | Build-time metadata generation for Functions |

### 4.2 Wiring `BlobContainerClient` with `DefaultAzureCredential` (`src/function/Program.cs`)

```csharp
builder.Services.AddSingleton(_ =>
{
    var endpoint = new Uri(GetRequiredSetting("DATA_BLOB_ENDPOINT"));
    var service = new BlobServiceClient(endpoint, new DefaultAzureCredential());

    return service.GetBlobContainerClient(GetRequiredSetting("DATA_CONTAINER_NAME"));
});
```

#### What happens at runtime when the function runs in Azure
1. `BlobServiceClient` needs an access token for the Azure Storage resource (`https://storage.azure.com/`).
2. `DefaultAzureCredential` reads the `AZURE_CLIENT_ID` environment variable and calls the Function App's local Managed Identity endpoint.
3. Azure returns a short-lived Entra ID OAuth 2.0 access token for `mi-aztfmi-dev-fn`.
4. `BlobServiceClient` attaches the token as `Authorization: Bearer <token>` on the HTTPS request to Azure Storage.
5. Azure Storage checks Entra ID RBAC: does `mi-aztfmi-dev-fn` have `Storage Blob Data Contributor` on `stdata...`?
   - **Yes** → request succeeds (`200 OK`).
   - **No** → request is rejected (`403 Forbidden`).

### 4.3 Reading and Updating the Value (`src/function/ValueFunction.cs`)

The HTTP-triggered function exposes one route: `/api/value`.

- **`POST /api/value`** (with plain-text body):
  - Reads the request body.
  - Rejects empty bodies with `400 Bad Request`.
  - Calls `blob.UploadAsync(BinaryData.FromString(newValue), overwrite: true, cancellationToken)` to create or overwrite `values/value.txt`.
  - Returns `200 OK` with `{ "value": "<newValue>" }`.
- **`GET /api/value`**:
  - Calls `blob.DownloadContentAsync(cancellationToken)` on `values/value.txt`.
  - Returns `200 OK` with `{ "value": "<storedValue>" }`.
  - If `value.txt` does not exist yet, catches `BlobNotFound` and returns `404 Not Found`.
- **Permission failure (`403 Forbidden`)**:
  - Catches `RequestFailedException` with status `403`, logs the error, and returns `403` with the Azure Storage error code (e.g. `AuthorizationPermissionMismatch`) so you can clearly see RBAC in action.

---

## Step 5: Deploy, Test, and Prove Managed Identity Works

Run all commands from `src/terraform`:

### 1. Provision the infrastructure
```powershell
az login
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

### 2. Build and deploy the Function App
```powershell
$rg  = terraform output -raw resource_group_name
$app = terraform output -raw function_app_name
$url = terraform output -raw function_url

dotnet publish ../function -c Release -o ../function/publish
Compress-Archive ../function/publish/* ../function/app.zip -Force
az functionapp deployment source config-zip -g $rg -n $app --src ../function/app.zip
```

### 3. Write and read a value
```powershell
$key = az functionapp keys list -g $rg -n $app --query functionKeys.default -o tsv
$headers = @{ "x-functions-key" = $key }

# Write a value to values/value.txt
Invoke-RestMethod $url -Method Post -Headers $headers -Body "hello from managed identity" -ContentType "text/plain"

# Read it back
Invoke-RestMethod $url -Headers $headers

# Update it
Invoke-RestMethod $url -Method Post -Headers $headers -Body "updated value" -ContentType "text/plain"
Invoke-RestMethod $url -Headers $headers
```

### 4. Prove it is the Managed Identity (negative test)
Remove only the RBAC role assignment:
```powershell
terraform destroy -target azurerm_role_assignment.function_blob_contributor
```
Wait a few minutes for RBAC cache propagation, then call the function again:
```powershell
Invoke-RestMethod $url -Headers $headers
```
You will get **403 Forbidden** (`AuthorizationPermissionMismatch`).

Restore the role assignment and verify it works again:
```powershell
terraform apply
```

### 5. Clean up
```powershell
terraform destroy
```
