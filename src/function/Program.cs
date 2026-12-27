using Azure.Identity;
using Azure.Storage.Blobs;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Azure.Functions.Worker.Builder;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

var builder = FunctionsApplication.CreateBuilder(args);

builder.ConfigureFunctionsWebApplication();

// Send isolated worker logs, requests, and Azure Storage dependency calls to
// Application Insights using APPLICATIONINSIGHTS_CONNECTION_STRING (set by fn.tf).
builder.Services
    .AddApplicationInsightsTelemetryWorkerService()
    .ConfigureFunctionsApplicationInsights();

// By default the Application Insights SDK filters out Information-level logs.
// Remove that default rule so logger.LogInformation(...) calls appear in App Insights.
builder.Logging.Services.Configure<LoggerFilterOptions>(options =>
{
    var defaultRule = options.Rules.FirstOrDefault(rule =>
        rule.ProviderName == "Microsoft.Extensions.Logging.ApplicationInsights.ApplicationInsightsLoggerProvider");

    if (defaultRule is not null)
    {
        options.Rules.Remove(defaultRule);
    }
});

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
