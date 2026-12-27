# Learning Terraform on Azure: Managed Identity

A small experiment: an Azure Function updates a value in a storage account using a **managed identity**, with no key, password or connection string for that account.

It is based on the `terraform.infra.azure.learning.zurefunction` project, with the Key Vault replaced by a storage account.

## What it builds

```
Resource group  aztfmi-dev-rg
├── Function app           func-aztfmi-dev-<suffix>    (.NET 10 isolated)
├── App Service plan       asp-aztfmi-dev              (Linux B1, not free)
├── Managed identity       mi-aztfmi-dev-fn
├── Storage account        stdataaztfmidev<suffix>     (the data; account keys DISABLED)
│     ├── Container: values
│     └── Role: managed identity -> Storage Blob Data Contributor
├── Storage account        stfnaztfmidev<suffix>       (internal to the Functions runtime)
└── Application Insights   ai-aztfmi-dev
```

```
POST /api/value ──> function ──(token from managed identity)──> stdata... / values / value.txt
```

Two storage accounts, because the Functions runtime needs its own and still uses an access key for it. Keeping the data separate lets us disable keys there, so a successful write proves the managed identity works.

## Layout

| Path | Purpose |
|------|---------|
| `docs/managed-identity-guide.md` | Full step-by-step walkthrough of the identity, RBAC role, Function App wiring, and C# code |
| `src/terraform/storage.tf` | Data storage account, container and role assignment |
| `src/terraform/fn.tf` | Function app, plan, managed identity, runtime storage |
| `src/terraform/app-insights.tf` | Monitoring |
| `src/terraform/main.tf`, `variables.tf`, `outputs.tf`, `versions.tf` | Basics, inputs, outputs, providers |
| `src/function/` | The function code (C#) |
| `.github/workflows/cd.yaml` | `terraform apply` on push to `master` ([guide](docs/cd-pipeline.md)) |

## Run it

You need Terraform 1.9+, Azure CLI, the .NET 10 SDK, PowerShell 7, and permission to create role assignments (Owner, or Contributor plus User Access Administrator).

### 1. Create the infrastructure

```powershell
az login
cd src/terraform
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

### 2. Deploy the code

Still in `src/terraform`:

```powershell
$rg  = terraform output -raw resource_group_name
$app = terraform output -raw function_app_name
$url = terraform output -raw function_url

dotnet publish ../function -c Release -o ../function/publish
Compress-Archive ../function/publish/* ../function/app.zip -Force
az functionapp deployment source config-zip -g $rg -n $app --src ../function/app.zip
```

### 3. Test it

```powershell
$key = az functionapp keys list -g $rg -n $app --query functionKeys.default -o tsv
$headers = @{ "x-functions-key" = $key }

Invoke-RestMethod $url -Method Post -Headers $headers -Body "hello" -ContentType "text/plain"
Invoke-RestMethod $url -Headers $headers    # returns: hello
```

The function key only protects the HTTP endpoint. It has nothing to do with storage access.

### 4. Prove it is the managed identity

Remove the role, then call the function again:

```powershell
terraform destroy -target azurerm_role_assignment.function_blob_contributor
```

The function should start returning **403**. Run `terraform apply` to put the role back. Role changes can take several minutes to take effect in either direction.

### 5. Clean up

```powershell
terraform destroy
```

## Troubleshooting

| Symptom | Likely cause |
|---------|--------------|
| 403 from the function right after the first deploy | The role assignment has not propagated yet; wait and retry |
| 401 from the function | Missing or wrong `x-functions-key` header |
| `AuthorizationFailed` on the role assignment | Your account cannot create role assignments |
| Portal cannot list the blobs in the data account | Keys are disabled, so *your* user also needs a role such as Storage Blob Data Reader |

## References

- [Managed identities](https://learn.microsoft.com/entra/identity/managed-identities-azure-resources/overview)
- [Authorize blob access with Entra ID](https://learn.microsoft.com/azure/storage/blobs/authorize-access-azure-active-directory)
- [DefaultAzureCredential](https://learn.microsoft.com/dotnet/azure/sdk/authentication/credential-chains#defaultazurecredential-overview)
- [azurerm provider](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs)
