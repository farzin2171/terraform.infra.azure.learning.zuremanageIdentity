using Azure;
using Azure.Storage.Blobs;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.Logging;

namespace ManagedIdentityFunction;

/// <summary>
/// GET  /api/value reads the stored value.
/// POST /api/value replaces it with the request body (plain text).
/// </summary>
public class ValueFunction(BlobContainerClient container, ILogger<ValueFunction> logger)
{
    private const string BlobName = "value.txt";

    [Function("Value")]
    public async Task<IActionResult> Run(
        [HttpTrigger(AuthorizationLevel.Function, "get", "post", Route = "value")] HttpRequest request,
        CancellationToken cancellationToken)
    {
        var blob = container.GetBlobClient(BlobName);

        try
        {
            if (HttpMethods.IsPost(request.Method))
            {
                using var reader = new StreamReader(request.Body);
                var newValue = await reader.ReadToEndAsync(cancellationToken);

                if (string.IsNullOrWhiteSpace(newValue))
                {
                    return new BadRequestObjectResult(new { error = "Send the new value in the request body." });
                }

                await blob.UploadAsync(BinaryData.FromString(newValue), overwrite: true, cancellationToken);

                return new OkObjectResult(new { value = newValue });
            }

            var content = await blob.DownloadContentAsync(cancellationToken);

            return new OkObjectResult(new { value = content.Value.Content.ToString() });
        }
        catch (RequestFailedException ex) when (ex.ErrorCode == "BlobNotFound")
        {
            return new NotFoundObjectResult(new { error = "No value stored yet. Send a POST first." });
        }
        catch (RequestFailedException ex) when (ex.Status == StatusCodes.Status403Forbidden)
        {
            // Token was issued, but the identity has no role on the storage account
            // (or the role assignment has not propagated yet).
            logger.LogError(ex, "Storage denied access to the managed identity");

            return new ObjectResult(new { error = "Storage denied access.", code = ex.ErrorCode })
            {
                StatusCode = StatusCodes.Status403Forbidden
            };
        }
    }
}
