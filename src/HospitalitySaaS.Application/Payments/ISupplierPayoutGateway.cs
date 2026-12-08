namespace HospitalitySaaS.Application.Payments;

public sealed record SupplierPayoutConfiguration(Guid Id, string Provider);

public sealed record SupplierPayoutGatewayResult(string Status, string? ProviderReference, string? Error);

public sealed record SupplierPayoutStatusResult(string Status, string? Error);

public interface ISupplierPayoutGateway
{
    Task<SupplierPayoutConfiguration?> ResolveAsync(Guid tenantId, CancellationToken ct);

    Task<SupplierPayoutGatewayResult> SubmitAsync(
        Guid tenantId,
        Guid gatewayConfigId,
        Guid beneficiaryId,
        Guid attemptId,
        decimal amount,
        string currencyCode,
        string narration,
        CancellationToken ct);

    Task<SupplierPayoutStatusResult?> CheckAsync(
        Guid tenantId,
        Guid gatewayConfigId,
        string transactionId,
        CancellationToken ct);
}
