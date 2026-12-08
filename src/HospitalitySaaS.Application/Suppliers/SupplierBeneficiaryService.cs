using System.Text.Json;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Suppliers;

public sealed record SubmitSupplierBeneficiaryChangeRequest(
    string? Action,
    Guid? BeneficiaryId,
    string? Label,
    string? Provider,
    string? PartnerCode,
    string? AccountType,
    string? AccountName,
    string? AccountNumber,
    string? CurrencyCode,
    bool IsActive = true);

public sealed record SupplierBeneficiaryOperationResult(
    bool Success,
    string? Error,
    Guid? Id = null,
    bool AlreadyApplied = false);

public sealed class SupplierBeneficiaryService
{
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly IDataProtectionProvider _dataProtectionProvider;

    public SupplierBeneficiaryService(
        AppDbContext db,
        ITenantContext tenantContext,
        IDataProtectionProvider dataProtectionProvider)
    {
        _db = db;
        _tenantContext = tenantContext;
        _dataProtectionProvider = dataProtectionProvider;
    }

    public async Task<SupplierBeneficiaryOperationResult> SubmitChangeAsync(
        Guid supplierId,
        SubmitSupplierBeneficiaryChangeRequest request,
        Guid actorUserId,
        Guid idempotencyKey,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return new(false, "No tenant resolved for this request.");
        if (actorUserId == Guid.Empty || idempotencyKey == Guid.Empty)
            return new(false, "A valid actor and idempotency key are required.");

        var action = NormalizeAction(request.Action);
        if (action is null)
            return new(false, "Beneficiary change action must be Create, Update, or Deactivate.");
        if ((action == "Create" && request.BeneficiaryId.HasValue) ||
            (action != "Create" && (!request.BeneficiaryId.HasValue || request.BeneficiaryId == Guid.Empty)))
            return new(false, "A beneficiary ID is required only for Update or Deactivate.");

        var current = action == "Create"
            ? null
            : await _db.SupplierPaymentBeneficiaries.FirstOrDefaultAsync(
                item => item.Id == request.BeneficiaryId && item.SupplierId == supplierId,
                ct);
        if (action != "Create" && current is null)
            return new(false, "Supplier beneficiary not found.");

        if (!await _db.Suppliers.AnyAsync(supplier => supplier.Id == supplierId, ct))
            return new(false, "Supplier not found.");

        var currencyCode = action == "Deactivate"
            ? current!.CurrencyCode
            : Trim(request.CurrencyCode).ToUpperInvariant();
        if (currencyCode.Length != 3 ||
            !await _db.Set<IsoCurrency>().AnyAsync(currency => currency.Code == currencyCode, ct))
            return new(false, "A valid ISO currency code is required.");

        var values = action == "Deactivate"
            ? new BeneficiaryValues(
                current!.Label,
                current.Provider,
                current.PartnerCode,
                current.AccountType,
                current.AccountName,
                current.AccountNumberProtected,
                current.AccountNumberMasked,
                current.CurrencyCode,
                false,
                null)
            : BuildValues(action, request, current, currencyCode);
        if (values.Error is not null)
            return new(false, values.Error);

        var canonicalRequest = action == "Deactivate"
            ? new CanonicalRequest(action, request.BeneficiaryId, string.Empty, string.Empty, string.Empty,
                string.Empty, string.Empty, null, currencyCode, false, supplierId, actorUserId)
            : new CanonicalRequest(
                action,
                request.BeneficiaryId,
                Trim(request.Label),
                Trim(request.Provider),
                Trim(request.PartnerCode),
                Trim(request.AccountType),
                Trim(request.AccountName),
                TrimNullable(request.AccountNumber),
                currencyCode,
                request.IsActive,
                supplierId,
                actorUserId);
        var snapshotJson = JsonSerializer.Serialize(canonicalRequest);
        var snapshotProtector = CreateProtector(tenantId, "ChangeRequestSnapshot");
        var protectedSnapshot = snapshotProtector.Protect(snapshotJson);

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        await _db.Database.ExecuteSqlInterpolatedAsync(
            $"SELECT pg_advisory_xact_lock(hashtext({tenantId.ToString("D")}), hashtext({idempotencyKey.ToString("D")}))",
            ct);
        var existingRequest = await _db.SupplierBeneficiaryChangeRequests.AsNoTracking()
            .FirstOrDefaultAsync(item => item.IdempotencyKey == idempotencyKey, ct);
        if (existingRequest is not null)
        {
            var priorSnapshot = snapshotProtector.Unprotect(existingRequest.RequestSnapshotProtected);
            if (!string.Equals(priorSnapshot, snapshotJson, StringComparison.Ordinal))
                return new(false, "This idempotency key was already used for a different beneficiary change.");

            await transaction.CommitAsync(ct);
            return new(true, null, existingRequest.Id, AlreadyApplied: true);
        }

        var now = DateTimeOffset.UtcNow;
        var beneficiaryId = current?.Id ?? Guid.NewGuid();
        var changeRequest = new SupplierBeneficiaryChangeRequest
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            SupplierId = supplierId,
            BeneficiaryId = beneficiaryId,
            RequestedAction = action,
            Label = values.Label,
            Provider = values.Provider,
            PartnerCode = values.PartnerCode,
            AccountType = values.AccountType,
            AccountName = values.AccountName,
            AccountNumberProtected = values.AccountNumberProtected,
            AccountNumberMasked = values.AccountNumberMasked,
            CurrencyCode = values.CurrencyCode,
            IsActive = values.IsActive,
            RequestSnapshotProtected = protectedSnapshot,
            IdempotencyKey = idempotencyKey,
            CreatedByUserId = actorUserId,
            CreatedAt = now
        };
        var approvalRequest = new ProcurementApprovalRequest
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            DocumentType = "SupplierBeneficiaryChange",
            DocumentId = changeRequest.Id,
            ApprovalStep = 1,
            ApproverRole = "Owner",
            RequestedByUserId = actorUserId,
            IdempotencyKey = idempotencyKey,
            RequestedAt = now
        };

        _db.SupplierBeneficiaryChangeRequests.Add(changeRequest);
        await _db.SaveChangesAsync(ct);
        _db.ProcurementApprovalRequests.Add(approvalRequest);
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return new(true, null, changeRequest.Id);
    }

    public async Task<SupplierBeneficiaryOperationResult> DecideChangeAsync(
        Guid changeRequestId,
        Guid actorUserId,
        string decision,
        string? reason,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return new(false, "No tenant resolved for this request.");
        if (actorUserId == Guid.Empty)
            return new(false, "A valid approver is required.");

        var normalizedDecision = string.Equals(decision?.Trim(), "Approved", StringComparison.OrdinalIgnoreCase)
            ? "Approved"
            : string.Equals(decision?.Trim(), "Rejected", StringComparison.OrdinalIgnoreCase)
                ? "Rejected"
                : null;
        if (normalizedDecision is null)
            return new(false, "Decision must be Approved or Rejected.");
        var normalizedReason = string.IsNullOrWhiteSpace(reason) ? null : reason.Trim();
        if (normalizedDecision == "Rejected" && normalizedReason is null)
            return new(false, "A reason is required when rejecting a beneficiary change.");

        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var changeRequest = await _db.SupplierBeneficiaryChangeRequests
            .FromSqlInterpolated($"SELECT * FROM supplier_beneficiary_change_requests WHERE id = {changeRequestId} FOR UPDATE")
            .FirstOrDefaultAsync(ct);
        if (changeRequest is null)
            return new(false, "Beneficiary change request not found.");
        if (changeRequest.CreatedByUserId == actorUserId)
            return new(false, "The requester cannot approve or reject their own beneficiary change.");

        var approvalRequest = await _db.ProcurementApprovalRequests
            .FirstOrDefaultAsync(item =>
                item.DocumentType == "SupplierBeneficiaryChange" &&
                item.DocumentId == changeRequestId, ct);
        if (approvalRequest is null)
            return new(false, "Beneficiary change has no approval request.");

        var priorDecision = await _db.ProcurementApprovalDecisions.AsNoTracking()
            .FirstOrDefaultAsync(item => item.ApprovalRequestId == approvalRequest.Id, ct);
        if (priorDecision is not null)
        {
            var sameDecision = priorDecision.Decision == normalizedDecision &&
                               priorDecision.DecidedByUserId == actorUserId &&
                               string.Equals(priorDecision.Reason, normalizedReason, StringComparison.Ordinal);
            if (!sameDecision)
                return new(false, "This beneficiary change already has a different decision.");

            await transaction.CommitAsync(ct);
            return new(true, null, changeRequest.Id, AlreadyApplied: true);
        }

        var decidedAt = DateTimeOffset.UtcNow;
        _db.ProcurementApprovalDecisions.Add(new ProcurementApprovalDecision
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            ApprovalRequestId = approvalRequest.Id,
            Decision = normalizedDecision,
            DecidedByUserId = actorUserId,
            Reason = normalizedReason,
            DecidedAt = decidedAt
        });

        if (normalizedDecision == "Approved")
        {
            var beneficiary = changeRequest.RequestedAction == "Create"
                ? new SupplierPaymentBeneficiary
                {
                    Id = changeRequest.BeneficiaryId,
                    TenantId = tenantId,
                    SupplierId = changeRequest.SupplierId,
                    CreatedAt = decidedAt
                }
                : await _db.SupplierPaymentBeneficiaries.FirstOrDefaultAsync(
                    item => item.Id == changeRequest.BeneficiaryId && item.SupplierId == changeRequest.SupplierId,
                    ct) ?? throw new InvalidOperationException("The beneficiary to update was not found in the current tenant.");

            beneficiary.Label = changeRequest.Label;
            beneficiary.Provider = changeRequest.Provider;
            beneficiary.PartnerCode = changeRequest.PartnerCode;
            beneficiary.AccountType = changeRequest.AccountType;
            beneficiary.AccountName = changeRequest.AccountName;
            beneficiary.AccountNumberProtected = changeRequest.AccountNumberProtected;
            beneficiary.AccountNumberMasked = changeRequest.AccountNumberMasked;
            beneficiary.CurrencyCode = changeRequest.CurrencyCode;
            beneficiary.IsActive = changeRequest.IsActive;
            beneficiary.ApprovedChangeRequestId = changeRequest.Id;
            beneficiary.ApprovedByUserId = actorUserId;
            beneficiary.ApprovedAt = decidedAt;
            beneficiary.UpdatedAt = decidedAt;
            if (changeRequest.RequestedAction == "Create")
                _db.SupplierPaymentBeneficiaries.Add(beneficiary);
        }

        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return new(true, null, changeRequest.Id);
    }

    private BeneficiaryValues BuildValues(
        string action,
        SubmitSupplierBeneficiaryChangeRequest request,
        SupplierPaymentBeneficiary? current,
        string currencyCode)
    {
        var label = Trim(request.Label);
        var provider = Trim(request.Provider);
        var partnerCode = Trim(request.PartnerCode);
        var accountType = Trim(request.AccountType);
        var accountName = Trim(request.AccountName);
        var rawAccountNumber = TrimNullable(request.AccountNumber);
        if (label.Length is 0 or > 120 || provider.Length is 0 or > 40 ||
            partnerCode.Length is 0 or > 100 || accountType.Length is 0 or > 20 ||
            accountName.Length is 0 or > 120)
            return BeneficiaryValues.Invalid("Beneficiary details are incomplete or exceed allowed lengths.");

        if (action == "Create" && string.IsNullOrWhiteSpace(rawAccountNumber))
            return BeneficiaryValues.Invalid("An account number is required when creating a beneficiary.");
        if (rawAccountNumber is { Length: > 100 })
            return BeneficiaryValues.Invalid("Account number cannot exceed 100 characters.");

        var protectedNumber = rawAccountNumber is null
            ? current?.AccountNumberProtected
            : CreateProtector(_tenantContext.TenantId!.Value, "AccountNumber").Protect(rawAccountNumber);
        var maskedNumber = rawAccountNumber is null
            ? current?.AccountNumberMasked
            : MaskAccountNumber(rawAccountNumber);
        if (protectedNumber is null || maskedNumber is null)
            return BeneficiaryValues.Invalid("An account number is required.");

        return new(
            label,
            provider,
            partnerCode,
            accountType,
            accountName,
            protectedNumber,
            maskedNumber,
            currencyCode,
            request.IsActive,
            null);
    }

    private IDataProtector CreateProtector(Guid tenantId, string purpose) =>
        _dataProtectionProvider.CreateProtector(
            $"HospitalitySaaS.SupplierPaymentBeneficiary.{purpose}.v1",
            tenantId.ToString("D"));

    private static string? NormalizeAction(string? action) =>
        action?.Trim().ToLowerInvariant() switch
        {
            "create" => "Create",
            "update" => "Update",
            "deactivate" => "Deactivate",
            _ => null
        };

    private static string Trim(string? value) => value?.Trim() ?? string.Empty;
    private static string? TrimNullable(string? value) =>
        string.IsNullOrWhiteSpace(value) ? null : value.Trim();
    private static string MaskAccountNumber(string value) =>
        value.Length <= 4 ? new string('*', value.Length) : $"****{value[^4..]}";

    private sealed record CanonicalRequest(
        string Action,
        Guid? BeneficiaryId,
        string Label,
        string Provider,
        string PartnerCode,
        string AccountType,
        string AccountName,
        string? AccountNumber,
        string CurrencyCode,
        bool IsActive,
        Guid SupplierId,
        Guid ActorUserId);

    private sealed record BeneficiaryValues(
        string Label,
        string Provider,
        string PartnerCode,
        string AccountType,
        string AccountName,
        string AccountNumberProtected,
        string AccountNumberMasked,
        string CurrencyCode,
        bool IsActive,
        string? Error)
    {
        public static BeneficiaryValues Invalid(string error) =>
            new(string.Empty, string.Empty, string.Empty, string.Empty, string.Empty,
                string.Empty, string.Empty, string.Empty, false, error);
    }
}
