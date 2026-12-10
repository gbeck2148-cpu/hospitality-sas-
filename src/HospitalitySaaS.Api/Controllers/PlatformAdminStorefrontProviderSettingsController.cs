using System.Security.Claims;
using HospitalitySaaS.Api.Storefront;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace HospitalitySaaS.Api.Controllers;

[ApiController]
[Route("api/v1/platform-admin/integrations/storefront-channels")]
[Authorize(Policy = "PlatformAdminAccess")]
public sealed class PlatformAdminStorefrontProviderSettingsController(
    PlatformStorefrontProviderSettingsService service) : ControllerBase
{
    private Guid CurrentAdminId =>
        Guid.Parse(User.FindFirstValue(ClaimTypes.NameIdentifier)
            ?? throw new InvalidOperationException("PlatformAdminOnly route reached without a NameIdentifier claim."));

    [HttpGet]
    public async Task<ActionResult<PlatformStorefrontProviderSettingsDto>> Get(CancellationToken ct) =>
        Ok(await service.GetAsync(ct));

    [HttpPut]
    public async Task<IActionResult> Update(
        [FromBody] UpdatePlatformStorefrontProviderSettingsRequest request,
        CancellationToken ct)
    {
        var result = await service.UpdateAsync(CurrentAdminId, request, ct);
        if (!result.Success)
            return BadRequest(new { error = result.Error });
        return Ok(result.Settings);
    }
}
