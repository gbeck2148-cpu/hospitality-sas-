using HospitalitySaaS.Api.Storefront;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace HospitalitySaaS.Api.Controllers;

[ApiController]
[Route("api/v1/webhooks/uber-eats")]
[AllowAnonymous]
public sealed class UberEatsWebhooksController : ControllerBase
{
    private readonly StorefrontChannelWebhookService _service;

    public UberEatsWebhooksController(StorefrontChannelWebhookService service)
    {
        _service = service;
    }

    [HttpPost("orders")]
    [RequestSizeLimit(256_000)]
    public async Task<IActionResult> ReceiveOrder(CancellationToken ct)
    {
        using var buffer = new MemoryStream();
        await Request.Body.CopyToAsync(buffer, ct);
        var result = await _service.ReceiveUberEatsOrderAsync(
            buffer.ToArray(),
            Request.Headers["X-Uber-Signature"].FirstOrDefault(),
            ct);
        if (result.Unauthorized)
            return Unauthorized(new { error = result.Error });
        if (!result.Accepted)
            return BadRequest(new { error = result.Error });
        return Ok();
    }
}
