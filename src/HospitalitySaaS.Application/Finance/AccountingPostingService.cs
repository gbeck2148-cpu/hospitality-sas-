using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using HospitalitySaaS.Domain.Entities;
using Microsoft.EntityFrameworkCore;
using Npgsql;

namespace HospitalitySaaS.Application.Finance;

public sealed record AccountingPostingEventRequest(
    Guid IdempotencyKey,
    string EventType,
    string SourceType,
    Guid SourceId,
    DateOnly JournalDate,
    Guid? VenueId,
    string CurrencyCode,
    decimal Amount,
    string? DepartmentCode = null,
    string? TaxCode = null,
    string? Description = null);

public sealed record AccountingPostingRuleLineRequest(
    Guid AccountId,
    string Side,
    decimal AllocationPercent,
    short LineOrder);

public sealed record SaveAccountingPostingRuleRequest(
    string EventType,
    Guid? VenueId,
    string? DepartmentCode,
    string? TaxCode,
    IReadOnlyList<AccountingPostingRuleLineRequest> Lines);

public sealed partial class FinanceService
{
    private const int PostingRecoveryBatchSize = 50;

    public async Task<FinanceOperationResult> PostEventAsync(
        AccountingPostingEventRequest request,
        CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return Failure("No tenant resolved for this request.");
        var validationError = ValidatePostingEvent(request);
        if (validationError is not null)
            return Failure(validationError);

        var normalized = request with
        {
            EventType = request.EventType.Trim().ToLowerInvariant(),
            SourceType = request.SourceType.Trim().ToLowerInvariant(),
            CurrencyCode = request.CurrencyCode.Trim().ToUpperInvariant(),
            DepartmentCode = NormalizeOptionalCode(request.DepartmentCode),
            TaxCode = NormalizeOptionalCode(request.TaxCode),
            Description = request.Description?.Trim()
        };
        var requestHash = ComputeEventRequestHash(normalized);
        var existing = await _db.AccountingPostingRequests
            .FirstOrDefaultAsync(row =>
                row.IdempotencyKey == normalized.IdempotencyKey ||
                (row.EventType == normalized.EventType &&
                 row.SourceType == normalized.SourceType &&
                 row.SourceId == normalized.SourceId), ct);
        if (existing is not null)
        {
            if (existing.RequestHash != requestHash)
                return Failure("This source event or idempotency key was already used with different posting data.");
            if (existing.Status == "Posted")
                return Success(existing.JournalEntryId!.Value, alreadyApplied: true);
            return await ProcessPostingRequestAsync(existing, ct);
        }

        var now = DateTimeOffset.UtcNow;
        var postingRequest = new AccountingPostingRequest
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            EventType = normalized.EventType,
            SourceType = normalized.SourceType,
            SourceId = normalized.SourceId,
            IdempotencyKey = normalized.IdempotencyKey,
            RequestHash = requestHash,
            JournalDate = normalized.JournalDate,
            VenueId = normalized.VenueId,
            DepartmentCode = normalized.DepartmentCode,
            TaxCode = normalized.TaxCode,
            CurrencyCode = normalized.CurrencyCode,
            Amount = normalized.Amount,
            Description = normalized.Description,
            Status = "Pending",
            NextAttemptAt = now,
            CreatedAt = now,
            UpdatedAt = now
        };
        _db.AccountingPostingRequests.Add(postingRequest);
        try
        {
            await _db.SaveChangesAsync(ct);
        }
        catch (DbUpdateException exception) when (
            exception.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation })
        {
            _db.Entry(postingRequest).State = EntityState.Detached;
            var concurrent = await _db.AccountingPostingRequests.FirstOrDefaultAsync(row =>
                row.IdempotencyKey == normalized.IdempotencyKey ||
                (row.EventType == normalized.EventType &&
                 row.SourceType == normalized.SourceType &&
                 row.SourceId == normalized.SourceId), ct);
            if (concurrent is null)
                throw;
            if (concurrent.RequestHash != requestHash)
                return Failure("This source event or idempotency key was already used with different posting data.");
            return await ProcessPostingRequestAsync(concurrent, ct);
        }

        return await ProcessPostingRequestAsync(postingRequest, ct);
    }

    public async Task<int> RecoverPendingEventsAsync(CancellationToken ct)
    {
        var dueRequests = await _db.AccountingPostingRequests
            .Where(row => row.Status != "Posted" && row.NextAttemptAt <= DateTimeOffset.UtcNow)
            .OrderBy(row => row.NextAttemptAt)
            .ThenBy(row => row.CreatedAt)
            .Take(PostingRecoveryBatchSize)
            .ToListAsync(ct);
        var postedCount = 0;
        foreach (var request in dueRequests)
        {
            var result = request.RequestKind == "Journal"
                ? await ProcessJournalPostingRequestAsync(request, ct)
                : await ProcessPostingRequestAsync(request, ct);
            if (result.Success)
                postedCount++;
        }
        return postedCount;
    }

    private async Task<FinanceOperationResult> ProcessJournalPostingRequestAsync(
        AccountingPostingRequest request,
        CancellationToken ct)
    {
        if (request.Status == "Posted" && request.JournalEntryId is Guid postedId)
            return Success(postedId, alreadyApplied: true);

        var journal = await _db.JournalEntries
            .FirstOrDefaultAsync(entry => entry.IdempotencyKey == request.IdempotencyKey, ct);
        if (journal is null ||
            journal.SourceType != request.SourceType ||
            journal.SourceId != request.SourceId)
            return await RecordJournalPostingFailureAsync(
                request,
                "The typed posting request has no matching journal draft.",
                ct);

        if (journal.Status == "Posted")
        {
            request.Status = "Posted";
            request.JournalEntryId = journal.Id;
            request.LastError = null;
            request.CompletedAt = DateTimeOffset.UtcNow;
            request.UpdatedAt = DateTimeOffset.UtcNow;
            await _db.SaveChangesAsync(ct);
            return Success(journal.Id, alreadyApplied: true);
        }

        if (journal.Status != "Draft")
            return await RecordJournalPostingFailureAsync(
                request,
                "The typed posting request references a journal that cannot be posted.",
                ct);

        return await PostJournalAsync(journal.Id, ct);
    }

    private async Task<FinanceOperationResult> ProcessPostingRequestAsync(
        AccountingPostingRequest request,
        CancellationToken ct)
    {
        if (request.Status == "Posted" && request.JournalEntryId is Guid postedId)
            return Success(postedId, alreadyApplied: true);

        request.Attempts++;
        request.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);

        var rule = await ResolvePostingRuleAsync(request, ct);
        if (rule.Error is not null)
            return await RecordPostingFailureAsync(request, rule.Error, ct);

        var settings = await _db.TenantFinanceSettings.AsNoTracking().FirstOrDefaultAsync(ct);
        if (settings is null || !string.Equals(
                request.CurrencyCode,
                settings.BaseCurrencyCode,
                StringComparison.OrdinalIgnoreCase))
            return await RecordPostingFailureAsync(
                request,
                "Posting event currency must match the tenant's configured base currency until FX event posting is configured.",
                ct);

        var currency = await _db.IsoCurrencies.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Code == request.CurrencyCode, ct);
        if (currency is null || !int.TryParse(currency.MinorUnits, out var minorUnits) || minorUnits is < 0 or > 4)
            return await RecordPostingFailureAsync(request, "Posting currency has invalid minor-unit metadata.", ct);
        if (decimal.Round(request.Amount, minorUnits, MidpointRounding.AwayFromZero) != request.Amount)
            return await RecordPostingFailureAsync(request, "Posting amount exceeds the currency's minor-unit precision.", ct);

        var journalLines = AccountingPostingRuleMath.Allocate(
            request.Amount,
            minorUnits,
            rule.Lines.Select(line => new AccountingPostingRuleLineRequest(
                line.AccountId, line.Side, line.AllocationPercent, line.LineOrder)).ToArray());
        if (journalLines.Error is not null)
            return await RecordPostingFailureAsync(request, journalLines.Error, ct);

        Guid? departmentId = null;
        if (request.DepartmentCode is not null)
        {
            departmentId = await _db.Departments.AsNoTracking()
                .Where(item => item.Code == request.DepartmentCode &&
                    (item.VenueId == null || item.VenueId == request.VenueId))
                .Select(item => (Guid?)item.Id)
                .FirstOrDefaultAsync(ct);
            if (departmentId is null)
                return await RecordPostingFailureAsync(
                    request, $"Department code '{request.DepartmentCode}' was not found in this venue.", ct);
        }

        var draft = await CreateJournalDraftAsync(
            new CreateJournalDraftRequest(
                request.IdempotencyKey,
                request.JournalDate,
                request.VenueId,
                request.Description ?? request.EventType,
                journalLines.Lines.Select(line => line with { DepartmentId = departmentId }).ToArray(),
                request.SourceId,
                request.SourceType),
            ct);
        if (!draft.Success || draft.Id is not Guid draftId)
            return await RecordPostingFailureAsync(
                request,
                draft.Error ?? "Journal draft creation failed.",
                ct);

        var posted = await PostJournalAsync(draftId, ct);
        if (!posted.Success)
            return await RecordPostingFailureAsync(
                request,
                posted.Error ?? "Journal posting failed.",
                ct);

        request.Status = "Posted";
        request.JournalEntryId = posted.Id ?? draftId;
        request.LastError = null;
        request.CompletedAt = DateTimeOffset.UtcNow;
        request.UpdatedAt = DateTimeOffset.UtcNow;
        await EnsureSourceJournalLinkAsync(
            request.TenantId,
            request.SourceType,
            request.SourceId,
            request.JournalEntryId.Value,
            ct);
        await _db.SaveChangesAsync(ct);
        return Success(request.JournalEntryId.Value, alreadyApplied: posted.AlreadyApplied);
    }

    private async Task<(AccountingPostingRuleLine[] Lines, string? Error)> ResolvePostingRuleAsync(
        AccountingPostingRequest request,
        CancellationToken ct)
    {
        var candidates = await _db.AccountingPostingRules.AsNoTracking()
            .Where(rule =>
                rule.IsActive &&
                rule.EventType == request.EventType &&
                (rule.VenueId == null || rule.VenueId == request.VenueId) &&
                (rule.DepartmentCode == null || rule.DepartmentCode == request.DepartmentCode) &&
                (rule.TaxCode == null || rule.TaxCode == request.TaxCode))
            .ToListAsync(ct);
        var ordered = candidates
            .OrderByDescending(rule =>
                (rule.VenueId is null ? 0 : 1) +
                (rule.DepartmentCode is null ? 0 : 1) +
                (rule.TaxCode is null ? 0 : 1))
            .ThenByDescending(rule => rule.VenueId is null ? 0 : 1)
            .ToArray();
        if (ordered.Length == 0)
            return ([], $"No active posting rule matches event type '{request.EventType}'.");
        var bestSpecificity = RuleSpecificity(ordered[0]);
        var equallySpecific = ordered.Where(rule => RuleSpecificity(rule) == bestSpecificity).ToArray();
        if (equallySpecific.Length != 1)
            return ([], $"Posting rules for event type '{request.EventType}' are ambiguous at the same specificity.");

        var lines = await _db.AccountingPostingRuleLines.AsNoTracking()
            .Where(line => line.RuleId == equallySpecific[0].Id)
            .OrderBy(line => line.Side)
            .ThenBy(line => line.LineOrder)
            .ToArrayAsync(ct);
        var lineRequests = lines.Select(line => new AccountingPostingRuleLineRequest(
            line.AccountId, line.Side, line.AllocationPercent, line.LineOrder)).ToArray();
        if (AccountingPostingRuleMath.Validate(lineRequests) is not null)
            return ([], "Posting rule must allocate exactly 100 percent to both debit and credit sides.");
        var accountIds = lines.Select(line => line.AccountId).Distinct().ToList();
        var accounts = new List<ChartOfAccount>(accountIds.Count);
        foreach (var accountId in accountIds)
        {
            var account = await _db.ChartOfAccounts.AsNoTracking()
                .FirstOrDefaultAsync(item => item.Id == accountId && item.IsActive, ct);
            if (account is null)
                return ([], "Posting rule references inactive, missing, or out-of-scope accounts.");
            accounts.Add(account);
        }
        if (accounts.Any(account => account.VenueId is not null && account.VenueId != request.VenueId))
            return ([], "Posting rule references inactive, missing, or out-of-scope accounts.");
        return (lines, null);
    }

    private async Task<FinanceOperationResult> RecordPostingFailureAsync(
        AccountingPostingRequest request,
        string error,
        CancellationToken ct)
    {
        request.Status = "Failed";
        request.LastError = error.Length <= 2000 ? error : error[..2000];
        request.NextAttemptAt = DateTimeOffset.UtcNow.AddSeconds(Math.Min(3600, 15 * (1 << Math.Min(request.Attempts, 8))));
        request.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        return Failure(error);
    }

    private async Task<FinanceOperationResult> RecordJournalPostingFailureAsync(
        AccountingPostingRequest request,
        string error,
        CancellationToken ct)
    {
        request.Status = "Failed";
        request.Attempts++;
        request.LastError = error.Length <= 2000 ? error : error[..2000];
        request.NextAttemptAt = DateTimeOffset.UtcNow.AddSeconds(
            Math.Min(3600, 15 * (1 << Math.Min(request.Attempts, 8))));
        request.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        return Failure(error);
    }

    private async Task EnsureSourceJournalLinkAsync(
        Guid tenantId,
        string sourceType,
        Guid sourceId,
        Guid journalEntryId,
        CancellationToken ct)
    {
        if (!await _db.AccountingSourceJournalLinks.AnyAsync(link =>
                link.SourceType == sourceType &&
                link.SourceId == sourceId &&
                link.JournalEntryId == journalEntryId, ct))
        {
            _db.AccountingSourceJournalLinks.Add(new AccountingSourceJournalLink
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId,
                SourceType = sourceType,
                SourceId = sourceId,
                JournalEntryId = journalEntryId,
                CreatedAt = DateTimeOffset.UtcNow
            });
        }
    }

    private static string? ValidatePostingEvent(AccountingPostingEventRequest request)
    {
        if (request.IdempotencyKey == Guid.Empty || request.SourceId == Guid.Empty)
            return "A non-empty idempotency key and source document ID are required.";
        if (string.IsNullOrWhiteSpace(request.EventType) || request.EventType.Trim().Length > 100)
            return "Event type is required and must be at most 100 characters.";
        if (string.IsNullOrWhiteSpace(request.SourceType) || request.SourceType.Trim().Length > 100)
            return "Source type is required and must be at most 100 characters.";
        if (string.IsNullOrWhiteSpace(request.CurrencyCode) || request.CurrencyCode.Trim().Length != 3)
            return "A three-letter currency code is required.";
        if (request.Amount <= 0 || decimal.Round(request.Amount, 4) != request.Amount)
            return "Posting amount must be positive and have no more than four decimal places.";
        if (request.DepartmentCode?.Length > 100 || request.TaxCode?.Length > 100)
            return "Department and tax codes must be at most 100 characters.";
        return null;
    }

    private static int RuleSpecificity(AccountingPostingRule rule) =>
        (rule.VenueId is null ? 0 : 1) +
        (rule.DepartmentCode is null ? 0 : 1) +
        (rule.TaxCode is null ? 0 : 1);

    private static string? NormalizeOptionalCode(string? code) =>
        string.IsNullOrWhiteSpace(code) ? null : code.Trim().ToUpperInvariant();

    private static string ComputeEventRequestHash(AccountingPostingEventRequest request)
    {
        var canonical = JsonSerializer.Serialize(new
        {
            request.EventType,
            request.SourceType,
            request.SourceId,
            request.JournalDate,
            request.VenueId,
            request.CurrencyCode,
            request.Amount,
            request.DepartmentCode,
            request.TaxCode,
            request.Description
        });
        return Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(canonical)));
    }

}
