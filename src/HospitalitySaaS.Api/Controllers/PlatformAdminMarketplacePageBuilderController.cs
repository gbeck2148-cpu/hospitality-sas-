using System.Text.Json;
using HospitalitySaaS.Application.Storefront;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Api.Controllers;

[ApiController]
[Route("api/v1/platform-admin/marketplace/page-builder")]
[Authorize(Policy = "PlatformAdminAccess")]
public sealed class PlatformAdminMarketplacePageBuilderController(AppDbContext db) : ControllerBase
{
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);

    [HttpGet]
    public async Task<ActionResult<StorefrontPageBuilderDto?>> Get(CancellationToken ct)
    {
        var json = await db.PlatformMarketplacePageSettings.AsNoTracking()
            .Where(settings => settings.SettingsKey == PlatformMarketplacePageSettings.DefaultSettingsKey)
            .Select(settings => settings.PageBuilderJson)
            .FirstOrDefaultAsync(ct);
        return Ok(string.IsNullOrWhiteSpace(json)
            ? null
            : JsonSerializer.Deserialize<StorefrontPageBuilderDto>(json, JsonOptions));
    }

    [HttpPut]
    public async Task<IActionResult> Put([FromBody] StorefrontPageBuilderDto page, CancellationToken ct)
    {
        var error = StorefrontSettingsService.ValidatePageBuilder(page);
        if (error is not null) return BadRequest(new { error });

        var settings = await db.PlatformMarketplacePageSettings
            .FirstOrDefaultAsync(row => row.SettingsKey == PlatformMarketplacePageSettings.DefaultSettingsKey, ct);
        settings ??= new PlatformMarketplacePageSettings();
        settings.PageBuilderJson = JsonSerializer.Serialize(page, JsonOptions);
        settings.UpdatedAt = DateTimeOffset.UtcNow;
        if (db.Entry(settings).State == EntityState.Detached)
            db.PlatformMarketplacePageSettings.Add(settings);
        await db.SaveChangesAsync(ct);
        return NoContent();
    }
}
