using System.Text.Json;
using System.Security.Claims;
using HospitalitySaaS.Application.Reporting;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Api.Controllers;

public sealed record CreateCatalogItemDto(
    Guid? Id, string? Sku, string Name, string ItemType, JsonElement DefaultPayload);

[ApiController]
[Route("api/v1/multi-venue/catalog")]
[Authorize(Roles = "Owner,Manager")]
public sealed class MultiVenueCatalogController(
    AppDbContext db,
    MultiVenueCatalogService catalogs) : ControllerBase
{
    [HttpPost("items")]
    public async Task<IActionResult> CreateItem(
        [FromBody] CreateCatalogItemDto dto,
        CancellationToken ct)
    {
        try
        {
            var item = await catalogs.CreateOrUpdateAsync(
                db.CurrentTenantId, dto.Id, dto.Sku, dto.Name, dto.ItemType,
                dto.DefaultPayload, ct);
            return Ok(new
            {
                item.Id,
                item.Sku,
                item.Name,
                item.ItemType,
                item.PublishedRevision,
                item.IsActive
            });
        }
        catch (ArgumentException exception)
        {
            return BadRequest(new { error = exception.Message });
        }
    }

    [HttpPost("items/{catalogItemId:guid}/publish")]
    public async Task<IActionResult> Publish(Guid catalogItemId, CancellationToken ct)
    {
        try
        {
            var states = await catalogs.PublishAsync(db.CurrentTenantId, catalogItemId, ct);
            return Ok(states);
        }
        catch (KeyNotFoundException exception)
        {
            return NotFound(new { error = exception.Message });
        }
    }

    [HttpGet("kpis")]
    public async Task<IActionResult> ListKpis(CancellationToken ct)
    {
        var definitions = await db.KpiDefinitions.AsNoTracking()
            .OrderBy(item => item.Name)
            .Select(item => new
            {
                item.KpiKey,
                item.Name,
                item.Formula,
                item.Unit,
                item.Definition
            })
            .ToListAsync(ct);
        return Ok(definitions);
    }

    [HttpPost("report-export-audit")]
    public async Task<IActionResult> AuditExport(
        [FromBody] JsonElement scope,
        [FromQuery] string reportType,
        [FromQuery] Guid? venueId,
        [FromQuery] Guid? legalEntityId,
        [FromQuery] string? exportFormat,
        CancellationToken ct)
    {
        db.ReportExportAudits.Add(new ReportExportAudit
        {
            Id = Guid.NewGuid(),
            TenantId = db.CurrentTenantId,
            ActorUserId = Guid.TryParse(
                User.FindFirstValue(ClaimTypes.NameIdentifier) ?? User.FindFirstValue("sub"),
                out var actor) ? actor : null,
            ReportType = reportType,
            ExportFormat = exportFormat,
            VenueId = venueId,
            LegalEntityId = legalEntityId,
            ScopeJson = scope.GetRawText(),
            AccessedAt = DateTimeOffset.UtcNow
        });
        await db.SaveChangesAsync(ct);
        return NoContent();
    }
}
