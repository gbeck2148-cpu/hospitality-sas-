using System.Security.Cryptography;
using System.Text;
using System.Security.Claims;
using HospitalitySaaS.Application.Finance;
using HospitalitySaaS.Application.Inventory;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using HospitalitySaaS.Api.Security;

namespace HospitalitySaaS.Api.Controllers;

public record InventoryCountDto(
    Guid Id,
    Guid VenueId,
    string Status,
    string? Notes,
    DateTimeOffset CreatedAt,
    DateTimeOffset? CompletedAt,
    bool BlindCount,
    DateTimeOffset? ScheduledFor);
public record InventoryCountLineDto(
    Guid InventoryItemId,
    string Name,
    decimal? SystemQuantity,
    decimal CountedQuantity,
    bool IsCounted,
    decimal? VarianceQuantity,
    decimal? VarianceValue);
public record StartInventoryCountDto(
    Guid VenueId,
    string? Notes,
    bool BlindCount = false,
    DateTimeOffset? ScheduledFor = null);
public record RecordCountLineDto(decimal CountedQuantity);

/// <summary>Closes "Inventory counts / audits" — see InventoryService's StartCountAsync/RecordCountLineAsync/CompleteCountAsync doc comments.</summary>
[ApiController]
[Route("api/v1/inventory-counts")]
[Authorize(Roles = "Owner,Manager")]
[RequireModuleEntitlement("inventory_stock")]
public class InventoryCountsController : ControllerBase
{
    private readonly AppDbContext _db;
    private readonly InventoryService _service;
    private readonly IPostingService _postingService;

    public InventoryCountsController(AppDbContext db, InventoryService service, IPostingService postingService)
    {
        _db = db;
        _service = service;
        _postingService = postingService;
    }

    [HttpGet]
    public async Task<IActionResult> List([FromQuery] Guid venueId, CancellationToken ct)
    {
        var counts = await _db.Set<InventoryCount>().AsNoTracking()
            .Where(c => c.VenueId == venueId)
            .OrderByDescending(c => c.CreatedAt)
            .Select(c => new InventoryCountDto(
                c.Id, c.VenueId, c.Status, c.Notes, c.CreatedAt, c.CompletedAt, c.BlindCount, c.ScheduledFor))
            .ToListAsync(ct);

        return Ok(counts);
    }

    [HttpGet("{id:guid}")]
    public async Task<IActionResult> Get(Guid id, CancellationToken ct)
    {
        var count = await _db.Set<InventoryCount>().AsNoTracking().FirstOrDefaultAsync(c => c.Id == id, ct);
        if (count is null)
            return NotFound();

        var lines = await _db.Set<InventoryCountLine>().AsNoTracking()
            .Where(l => l.InventoryCountId == id)
            .Join(_db.Set<InventoryItem>(), l => l.InventoryItemId, i => i.Id, (l, i) => new InventoryCountLineDto(
                i.Id,
                i.Name,
                count.BlindCount ? null : l.SystemQuantity,
                l.CountedQuantity,
                l.IsCounted,
                l.VarianceQuantity,
                l.VarianceValue))
            .ToListAsync(ct);

        return Ok(new
        {
            count.Id,
            count.VenueId,
            count.Status,
            count.Notes,
            count.CreatedAt,
            count.CompletedAt,
            count.BlindCount,
            count.ScheduledFor,
            Lines = lines
        });
    }

    [HttpPost]
    public async Task<IActionResult> Start([FromBody] StartInventoryCountDto dto, CancellationToken ct)
    {
        if (dto.ScheduledFor is DateTimeOffset scheduledFor && scheduledFor < DateTimeOffset.UtcNow)
            return BadRequest(new { error = "Scheduled count time cannot be in the past." });
        var id = await _service.StartCountAsync(dto.VenueId, dto.Notes, ct, dto.BlindCount, dto.ScheduledFor);
        return id is null ? NotFound(new { error = "Venue not found." }) : Ok(new { id });
    }

    [HttpPut("{id:guid}/lines/{inventoryItemId:guid}")]
    public async Task<IActionResult> RecordLine(Guid id, Guid inventoryItemId, [FromBody] RecordCountLineDto dto, CancellationToken ct)
    {
        if (dto.CountedQuantity < 0)
            return BadRequest(new { error = "Counted quantity cannot be negative." });

        Guid.TryParse(User.FindFirstValue(ClaimTypes.NameIdentifier), out var countedByUserId);
        var result = await _service.RecordCountLineAsync(
            id, inventoryItemId, dto.CountedQuantity, ct, countedByUserId == Guid.Empty ? null : countedByUserId);
        if (result.Success)
            return Ok();
        if (result.NotFound)
            return NotFound(new { error = result.Error });
        return Conflict(new { error = result.Error });
    }

    [HttpPost("{id:guid}/complete")]
    public async Task<IActionResult> Complete(Guid id, CancellationToken ct)
    {
        var result = await _service.SubmitCountForApprovalAsync(id, ct);
        return result.Success
            ? Ok(new { varianceLineCount = result.AdjustedLineCount, status = "PendingApproval" })
            : Conflict(new { error = result.Error });
    }

    [HttpPost("{id:guid}/submit")]
    public async Task<IActionResult> Submit(Guid id, CancellationToken ct)
    {
        var result = await _service.SubmitCountForApprovalAsync(id, ct);
        return result.Success
            ? Ok(new { varianceLineCount = result.AdjustedLineCount, status = "PendingApproval" })
            : Conflict(new { error = result.Error });
    }

    [HttpPost("{id:guid}/approve")]
    public async Task<IActionResult> Approve(
        Guid id,
        [FromHeader(Name = "Idempotency-Key")] Guid? idempotencyKey,
        CancellationToken ct)
    {
        if (!Guid.TryParse(User.FindFirstValue(ClaimTypes.NameIdentifier), out var approverId))
            return Unauthorized();
        var key = idempotencyKey is Guid supplied && supplied != Guid.Empty
            ? supplied
            : new Guid(SHA256.HashData(Encoding.UTF8.GetBytes($"count.approve:{id:N}"))[..16]);
        var result = await _service.ApproveCountAsync(id, approverId, _postingService, ct, key);
        return result.Success
            ? Ok(new { adjustedLineCount = result.AdjustedLineCount, status = "Completed" })
            : Conflict(new { error = result.Error });
    }
}
