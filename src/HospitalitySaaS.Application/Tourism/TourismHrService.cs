using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Tourism;

public sealed record SaveTourismCertificationRequest(
    Guid StaffMemberId,
    string CertificationType,
    string? Reference,
    DateOnly? ExpiresOn);

public sealed record TourismCertificationDto(
    Guid Id,
    Guid StaffMemberId,
    string StaffName,
    string? PositionTitle,
    string CertificationType,
    string? Reference,
    DateOnly? ExpiresOn,
    bool IsExpired);

public sealed class TourismHrService
{
    private readonly AppDbContext _db;
    private readonly TourismAccessService _access;

    public TourismHrService(AppDbContext db, TourismAccessService access)
    {
        _db = db;
        _access = access;
    }

    public async Task<IReadOnlyList<TourismCertificationDto>> ListCertificationsAsync(
        int? expiresWithinDays,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        if (expiresWithinDays is < 0 or > 730)
            throw new ArgumentOutOfRangeException(nameof(expiresWithinDays), "Expiry horizon must be from 0 to 730 days.");

        var today = DateOnly.FromDateTime(DateTime.UtcNow);
        var through = expiresWithinDays is int days ? today.AddDays(days) : (DateOnly?)null;
        var query = _db.TourismStaffCertifications.AsNoTracking()
            .Where(certification => certification.RevokedAt == null);
        if (through is DateOnly endDate)
            query = query.Where(certification =>
                certification.ExpiresOn != null && certification.ExpiresOn <= endDate);

        return await query
            .Join(_db.StaffMembers.AsNoTracking(),
                certification => certification.StaffMemberId,
                staff => staff.Id,
                (certification, staff) => new
                {
                    certification.Id,
                    certification.StaffMemberId,
                    staff.FirstName,
                    staff.LastName,
                    staff.PositionTitle,
                    certification.CertificationType,
                    certification.Reference,
                    certification.ExpiresOn
                })
            .OrderBy(item => item.ExpiresOn)
            .ThenBy(item => item.LastName)
            .ThenBy(item => item.FirstName)
            .Select(item => new TourismCertificationDto(
                item.Id,
                item.StaffMemberId,
                item.FirstName + " " + item.LastName,
                item.PositionTitle,
                item.CertificationType,
                item.Reference,
                item.ExpiresOn,
                item.ExpiresOn != null && item.ExpiresOn < today))
            .ToListAsync(ct);
    }

    public async Task<Guid> SaveCertificationAsync(
        SaveTourismCertificationRequest request,
        Guid actorUserId,
        CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        ArgumentNullException.ThrowIfNull(request);
        if (actorUserId == Guid.Empty || request.StaffMemberId == Guid.Empty)
            throw new ArgumentException("A staff member and acting user are required.", nameof(request));
        var certificationType = request.CertificationType.Trim();
        if (certificationType.Length is < 1 or > 120)
            throw new ArgumentException("Certification type must contain 1 to 120 characters.", nameof(request));
        var reference = request.Reference?.Trim();
        if (reference?.Length > 120)
            throw new ArgumentException("Certification reference must not exceed 120 characters.", nameof(request));
        if (!await _db.StaffMembers.AnyAsync(staff =>
                staff.Id == request.StaffMemberId && staff.IsActive, ct))
            throw new KeyNotFoundException("Active staff member was not found.");

        var certification = new TourismStaffCertification
        {
            Id = Guid.NewGuid(),
            TenantId = _db.CurrentTenantId,
            StaffMemberId = request.StaffMemberId,
            CertificationType = certificationType,
            Reference = string.IsNullOrEmpty(reference) ? null : reference,
            ExpiresOn = request.ExpiresOn,
            CreatedByUserId = actorUserId,
            CreatedAt = DateTimeOffset.UtcNow
        };
        _db.TourismStaffCertifications.Add(certification);
        await _db.SaveChangesAsync(ct);
        return certification.Id;
    }

    public async Task RevokeCertificationAsync(Guid certificationId, Guid actorUserId, CancellationToken ct)
    {
        await EnsureEnabledAsync(ct);
        if (actorUserId == Guid.Empty)
            throw new ArgumentException("An acting user is required.", nameof(actorUserId));
        var certification = await _db.TourismStaffCertifications
            .FirstOrDefaultAsync(item => item.Id == certificationId, ct)
            ?? throw new KeyNotFoundException("Tourism certification was not found.");
        if (certification.RevokedAt is not null)
            return;

        certification.RevokedByUserId = actorUserId;
        certification.RevokedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
    }

    private async Task EnsureEnabledAsync(CancellationToken ct)
    {
        if (!await _access.IsEnabledAsync(_db.CurrentTenantId, ct))
            throw new UnauthorizedAccessException("Tourism is not enabled for this tenant.");
    }
}
