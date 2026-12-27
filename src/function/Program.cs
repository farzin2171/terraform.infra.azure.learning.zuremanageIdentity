using Azure.Identity;
using Azure.Storage.Blobs;
using Microsoft.Azure.Functions.Worker.Builder;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;

var builder = FunctionsApplication.CreateBuilder(args);

builder.ConfigureFunctionsWebApplication();

// No key and no connection string: only an address plus an identity.
// In Azure, DefaultAzureCredential uses the managed identity selected by the
// AZURE_CLIENT_ID app setting (see fn.tf).
builder.Services.AddSingleton(_ =>
{
    var endpoint = new Uri(GetRequiredSetting("DATA_BLOB_ENDPOINT"));
    var service = new BlobServiceClient(endpoint, new DefaultAzureCredential());

    return service.GetBlobContainerClient(GetRequiredSetting("DATA_CONTAINER_NAME"));
});

builder.Build().Run();

static string GetRequiredSetting(string name)
{
    return Environment.GetEnvironmentVariable(name)
        ?? throw new InvalidOperationException($"App setting '{name}' is missing.");
}
