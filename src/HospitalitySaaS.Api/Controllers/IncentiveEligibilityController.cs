using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Api.Security;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Api.Controllers;

public sealed record IncentiveOptionDto(Guid Id, string Name, string Type, string? Details);
public sealed record IncentiveEligibilityDto(
    string TargetType,
    Guid TargetId,
    IReadOnlyList<Guid> PromotionIds,
    IReadOnlyList<Guid> LoyaltyProgramIds,
    bool AcceptGiftCards);
public sealed record SaveIncentiveEligibilityDto(
    string TargetType,
    Guid TargetId,
    IReadOnlyList<Guid>? PromotionIds,
    IReadOnlyList<Guid>? LoyaltyProgramIds,
    bool AcceptGiftCards);

[ApiController]
[Route("api/v1/incentive-eligibilities")]
[RequireModuleEntitlement("crm_loyalty_giftcards")]
public sealed class IncentiveEligibilityController : ControllerBase
{
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;

    public IncentiveEligibilityController(AppDbContext db, ITenantContext tenantContext)
    {
        _db = db;
        _tenantContext = tenantContext;
    }

    [HttpGet("options")]
    public async Task<IActionResult> Options([FromQuery] Guid? venueId, CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return BadRequest(new { error = "No tenant resolved for this request." });
        if (venueId is Guid selectedVenueId
            && !await _db.Venues.AsNoTracking().AnyAsync(
                venue => venue.Id == selectedVenueId && venue.TenantId == tenantId, ct))
            return NotFound(new { error = "Venue not found." });

        var promotions = await _db.Promotions.AsNoTracking()
            .Where(item => item.TenantId == tenantId && item.IsActive
                && (venueId == null || item.VenueId == venueId))
            .OrderBy(item => item.Code)
            .Select(item => new IncentiveOptionDto(
                item.Id, item.Code, "Promotion", item.Description))
            .ToListAsync(ct);
        var programs = await _db.LoyaltyPrograms.AsNoTracking()
            .Where(item => item.TenantId == tenantId && item.IsActive
                && (venueId == null || item.VenueId == venueId))
            .OrderBy(item => item.Name)
            .Select(item => new { item.Id, item.Name, item.PointsPerReward, item.RewardAmount })
            .ToListAsync(ct);

        return Ok(new
        {
            promotions,
            loyaltyPrograms = programs.Select(item => new IncentiveOptionDto(
                item.Id, item.Name, "LoyaltyProgram",
                $"{item.PointsPerReward} points = {item.RewardAmount:0.00}")),
            giftCardsAvailable = true
        });
    }

    [HttpGet]
    public async Task<IActionResult> Get(
        [FromQuery] string targetType, [FromQuery] Guid targetId, CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return BadRequest(new { error = "No tenant resolved for this request." });
        if (!IsSupportedTarget(targetType) || targetId == Guid.Empty)
            return BadRequest(new { error = "Choose a supported item or package." });
        if (!await TargetExistsAsync(tenantId, targetType, targetId, ct))
            return NotFound(new { error = "The item or package was not found for this tenant." });

        return Ok(await ReadEligibilityAsync(tenantId, targetType, targetId, ct));
    }

    [HttpPut]
    public async Task<IActionResult> Save(
        [FromBody] SaveIncentiveEligibilityDto request, CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return BadRequest(new { error = "No tenant resolved for this request." });
        if (!IsSupportedTarget(request.TargetType) || request.TargetId == Guid.Empty)
            return BadRequest(new { error = "Choose a supported item or package." });
        if (!await TargetExistsAsync(tenantId, request.TargetType, request.TargetId, ct))
            return NotFound(new { error = "The item or package was not found for this tenant." });

        var promotions = (request.PromotionIds ?? Array.Empty<Guid>()).Distinct().ToArray();
        var programs = (request.LoyaltyProgramIds ?? Array.Empty<Guid>()).Distinct().ToArray();
        var scope = await ResolveVenueIdAsync(tenantId, request.TargetType, request.TargetId, ct);
        if (scope is null && request.TargetType != "TourismPackage")
            return NotFound(new { error = "The item or package was not found for this tenant." });

        if (promotions.Length > 0 && await _db.Promotions.AsNoTracking().CountAsync(item =>
                item.TenantId == tenantId && item.IsActive && promotions.Contains(item.Id)
                && (scope == null || item.VenueId == scope), ct) != promotions.Length)
            return BadRequest(new { error = "Every selected promotion must be active and belong to this tenant and venue." });
        if (programs.Length > 0 && await _db.LoyaltyPrograms.AsNoTracking().CountAsync(item =>
                item.TenantId == tenantId && item.IsActive && programs.Contains(item.Id)
                && (scope == null || item.VenueId == scope), ct) != programs.Length)
            return BadRequest(new { error = "Every selected loyalty program must be active and belong to this tenant and venue." });

        var current = await _db.IncentiveEligibilities
            .Where(item => item.TenantId == tenantId
                && item.TargetType == request.TargetType && item.TargetId == request.TargetId)
            .ToListAsync(ct);
        _db.IncentiveEligibilities.RemoveRange(current);
        var now = DateTimeOffset.UtcNow;
        _db.IncentiveEligibilities.AddRange(
            promotions.Select(id => NewEligibility(tenantId, request.TargetType, request.TargetId, "Promotion", id, now))
                .Concat(programs.Select(id => NewEligibility(tenantId, request.TargetType, request.TargetId, "LoyaltyProgram", id, now)))
                .Append(NewEligibility(tenantId, request.TargetType, request.TargetId,
                    request.AcceptGiftCards ? "GiftCard" : "GiftCardDisabled", null, now))
                .Append(NewEligibility(tenantId, request.TargetType, request.TargetId, "Policy", null, now)));
        await _db.SaveChangesAsync(ct);
        return Ok(await ReadEligibilityAsync(tenantId, request.TargetType, request.TargetId, ct));
    }

    private async Task<IncentiveEligibilityDto> ReadEligibilityAsync(
        Guid tenantId, string targetType, Guid targetId, CancellationToken ct)
    {
        var rows = await _db.IncentiveEligibilities.AsNoTracking()
            .Where(item => item.TenantId == tenantId
                && item.TargetType == targetType && item.TargetId == targetId)
            .ToListAsync(ct);
        return new IncentiveEligibilityDto(
            targetType,
            targetId,
            rows.Where(item => item.IncentiveType == "Promotion" && item.IncentiveId != null)
                .Select(item => item.IncentiveId!.Value).ToArray(),
            rows.Where(item => item.IncentiveType == "LoyaltyProgram" && item.IncentiveId != null)
                .Select(item => item.IncentiveId!.Value).ToArray(),
            rows.Any(item => item.IncentiveType == "GiftCard"));
    }

    private async Task<Guid?> ResolveVenueIdAsync(
        Guid tenantId, string targetType, Guid targetId, CancellationToken ct) => targetType switch
    {
        "MenuItem" => await _db.MenuItems.AsNoTracking()
            .Where(item => item.Id == targetId && item.TenantId == tenantId)
            .Select(item => (Guid?)item.VenueId).FirstOrDefaultAsync(ct),
        "ReservationPackage" => await _db.ReservationServicePackages.AsNoTracking()
            .Where(item => item.Id == targetId && item.TenantId == tenantId)
            .Select(item => (Guid?)item.VenueId).FirstOrDefaultAsync(ct),
        _ => null
    };

    private async Task<bool> TargetExistsAsync(
        Guid tenantId, string targetType, Guid targetId, CancellationToken ct) => targetType switch
    {
        "MenuItem" => await _db.MenuItems.AsNoTracking().AnyAsync(
            item => item.Id == targetId && item.TenantId == tenantId, ct),
        "ReservationPackage" => await _db.ReservationServicePackages.AsNoTracking().AnyAsync(
            item => item.Id == targetId && item.TenantId == tenantId, ct),
        "TourismPackage" => await _db.TourismPackages.AsNoTracking().AnyAsync(
            item => item.Id == targetId && item.TenantId == tenantId, ct),
        _ => false
    };

    private static bool IsSupportedTarget(string targetType) =>
        targetType is "MenuItem" or "ReservationPackage" or "TourismPackage";

    private static IncentiveEligibility NewEligibility(
        Guid tenantId, string targetType, Guid targetId, string incentiveType,
        Guid? incentiveId, DateTimeOffset createdAt) => new()
    {
        Id = Guid.NewGuid(),
        TenantId = tenantId,
        TargetType = targetType,
        TargetId = targetId,
        IncentiveType = incentiveType,
        IncentiveId = incentiveId,
        CreatedAt = createdAt
    };
}
