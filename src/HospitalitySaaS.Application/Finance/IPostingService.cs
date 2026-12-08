namespace HospitalitySaaS.Application.Finance;

public interface IPostingService
{
    Task<FinanceOperationResult> PostEventAsync(
        AccountingPostingEventRequest request,
        CancellationToken ct);

    Task<FinanceOperationResult> CreateJournalDraftAsync(
        CreateJournalDraftRequest request,
        CancellationToken ct);

    Task<FinanceOperationResult> PostJournalAsync(Guid journalId, CancellationToken ct);

    Task<int> RecoverPendingEventsAsync(CancellationToken ct);

    Task<FinanceOperationResult> ReverseJournalAsync(
        Guid journalId,
        Guid idempotencyKey,
        DateOnly? reversalDate,
        string reason,
        CancellationToken ct);
}
