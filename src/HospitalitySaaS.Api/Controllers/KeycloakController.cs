using System.Security.Claims;
using HospitalitySaaS.Application.Auth;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Api.Controllers;

public record KeycloakCallbackDto(string? Subdomain);

[ApiController]
[Route("api/v1/auth/keycloak")]
public class KeycloakController : ControllerBase
{
    private readonly AuthService _authService;
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly IConfiguration _config;

    public KeycloakController(
        AuthService authService,
        AppDbContext db,
        ITenantContext tenantContext,
        IConfiguration config)
    {
        _authService = authService;
        _db = db;
        _tenantContext = tenantContext;
        _config = config;
    }

    [HttpPost("callback")]
    [Authorize(AuthenticationSchemes = "Keycloak")]
    [EnableRateLimiting("oauth")]
    public async Task<IActionResult> Callback([FromBody] KeycloakCallbackDto dto, CancellationToken ct)
    {
        if (_config.GetValue<bool>("Keycloak:Enabled") is false)
            return NotFound(new { error = "Keycloak sign-in is not enabled." });

        if (!await TryResolveTenantAsync(dto.Subdomain, ct))
            return BadRequest(new { error = "Invalid or missing tenant subdomain." });

        var email = User.FindFirstValue("email")
            ?? User.FindFirstValue(ClaimTypes.Email)
            ?? User.FindFirstValue("preferred_username");
        if (string.IsNullOrWhiteSpace(email))
            return Unauthorized(new { error = "The Keycloak identity does not contain an email address." });

        var subject = User.FindFirstValue("sub");
        if (string.IsNullOrWhiteSpace(subject))
            return Unauthorized(new { error = "The Keycloak identity does not contain a subject claim." });

        if (_config.GetValue("Keycloak:RequireMfa", true) && !HasSatisfiedMfa())
            return Unauthorized(new { error = "Keycloak MFA was not satisfied by this login." });

        var deviceInfo = Request.Headers.UserAgent.ToString();
        var ip = HttpContext.Connection.RemoteIpAddress?.ToString();
        var result = await _authService.IssueTokensForExternalIdentityAsync(
            _tenantContext.TenantId!.Value,
            subject,
            email,
            deviceInfo,
            ip,
            ct);

        if (!result.Success)
            return Unauthorized(new { error = result.Error });

        return Ok(new
        {
            token = result.Token,
            expiresAt = result.ExpiresAt,
            refreshToken = result.RefreshToken
        });
    }

    private bool HasSatisfiedMfa()
    {
        var acr = User.FindFirstValue("acr");
        if (int.TryParse(acr, out var acrLevel) && acrLevel >= 2)
            return true;

        foreach (var amr in User.FindAll("amr"))
        {
            if (amr.Value is "otp" or "webauthn")
                return true;
        }

        return false;
    }

    private async Task<bool> TryResolveTenantAsync(string? subdomain, CancellationToken ct)
    {
        if (_tenantContext.TenantId is not null)
            return true;
        if (string.IsNullOrWhiteSpace(subdomain))
            return false;

        var tenant = await _db.Tenants.AsNoTracking()
            .Where(t => t.Subdomain == subdomain && t.Status == "active")
            .Select(t => new { t.Id, t.Subdomain })
            .FirstOrDefaultAsync(ct);
        if (tenant is null)
            return false;

        ((TenantContext)_tenantContext).Set(tenant.Id, tenant.Subdomain);
        return true;
    }
}
