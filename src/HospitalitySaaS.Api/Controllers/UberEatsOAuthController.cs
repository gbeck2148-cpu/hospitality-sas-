using HospitalitySaaS.Api.Storefront;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace HospitalitySaaS.Api.Controllers;

[ApiController]
[Route("api/v1/storefront/channels/uber-eats")]
[Authorize(Roles = "Owner")]
public sealed class UberEatsOAuthController : ControllerBase
{
    private readonly UberEatsOAuthService _service;

    public UberEatsOAuthController(UberEatsOAuthService service)
    {
        _service = service;
    }

    [HttpPost("oauth")]
    public async Task<IActionResult> Start([FromBody] StartUberEatsOAuthRequest request, CancellationToken ct)
    {
        var result = await _service.StartAsync(request.VenueId, ct);
        return result.AuthorizeUrl is null
            ? BadRequest(new { error = result.Error })
            : Ok(new { authorizeUrl = result.AuthorizeUrl, session = result.Session });
    }

    [HttpGet("oauth-sessions/{sessionId:guid}/stores")]
    public async Task<IActionResult> GetStores(Guid sessionId, CancellationToken ct)
    {
        var (stores, error) = await _service.GetStoresAsync(sessionId, ct);
        return stores is null
            ? Conflict(new { error })
            : Ok(stores);
    }

    [HttpPost("oauth-sessions/{sessionId:guid}/activate")]
    public async Task<IActionResult> Activate(
        Guid sessionId, [FromBody] ActivateUberEatsStoreRequest request, CancellationToken ct)
    {
        var result = await _service.ActivateStoreAsync(sessionId, request.StoreId, ct);
        return result.Success
            ? Accepted(new { status = "connected" })
            : Conflict(new { error = result.Error });
    }
}

[ApiController]
[Route("api/v1/webhooks/uber-eats/oauth/callback")]
[AllowAnonymous]
[EnableRateLimiting("oauth")]
public sealed class UberEatsOAuthCallbackController : ControllerBase
{
    private readonly UberEatsOAuthService _service;

    public UberEatsOAuthCallbackController(UberEatsOAuthService service)
    {
        _service = service;
    }

    [HttpGet]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<IActionResult> Callback(
        [FromQuery] string? code,
        [FromQuery] string? state,
        [FromQuery] string? error,
        CancellationToken ct)
    {
        var redirect = await _service.CompleteCallbackAsync(code, state, error, ct);
        return Redirect(redirect);
    }
}

public sealed record StartUberEatsOAuthRequest(Guid VenueId);
public sealed record ActivateUberEatsStoreRequest(string StoreId);
