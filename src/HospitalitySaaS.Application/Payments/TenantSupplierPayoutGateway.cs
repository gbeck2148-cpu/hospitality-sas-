using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Payments;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Payments;

public sealed class TenantSupplierPayoutGateway : ISupplierPayoutGateway
{
    private readonly AppDbContext _db;
    private readonly IPaymentGatewayFactory _gatewayFactory;
    private readonly IDataProtectionProvider _dataProtectionProvider;

    public TenantSupplierPayoutGateway(
        AppDbContext db,
        IPaymentGatewayFactory gatewayFactory,
        IDataProtectionProvider dataProtectionProvider)
    {
        _db = db;
        _gatewayFactory = gatewayFactory;
        _dataProtectionProvider = dataProtectionProvider;
    }

    public async Task<SupplierPayoutConfiguration?> ResolveAsync(Guid tenantId, CancellationToken ct)
    {
        var dedicated = await _db.TenantPaymentGatewayConfigs.AsNoTracking()
            .Where(item => item.TenantId == tenantId
                && item.ConfigurationPurpose == "third_party"
                && item.IsThirdPartyPaymentActive)
            .OrderBy(item => item.ServiceLabel == "" ? 0 : 1)
            .ThenBy(item => item.ServiceLabel)
            .FirstOrDefaultAsync(ct);
        var config = dedicated ?? await _db.TenantPaymentGatewayConfigs.AsNoTracking()
            .Where(item => item.TenantId == tenantId
                && item.ConfigurationPurpose == "collection"
                && item.IsActive)
            .OrderBy(item => item.ServiceLabel == "" ? 0 : 1)
            .ThenBy(item => item.ServiceLabel)
            .FirstOrDefaultAsync(ct);
        return config is null ? null : new SupplierPayoutConfiguration(config.Id, config.Provider.ToString());
    }

    public async Task<SupplierPayoutGatewayResult> SubmitAsync(
        Guid tenantId,
        Guid gatewayConfigId,
        Guid beneficiaryId,
        Guid attemptId,
        decimal amount,
        string currencyCode,
        string narration,
        CancellationToken ct)
    {
        var config = await _db.TenantPaymentGatewayConfigs.AsNoTracking()
            .FirstOrDefaultAsync(item => item.TenantId == tenantId && item.Id == gatewayConfigId, ct);
        var beneficiary = await _db.SupplierPaymentBeneficiaries.AsNoTracking()
            .FirstOrDefaultAsync(item => item.TenantId == tenantId && item.Id == beneficiaryId && item.IsActive, ct);
        if (config is null || beneficiary is null)
            return new("failed", null, "Tenant payout configuration or approved supplier beneficiary is unavailable.");
        if (!string.Equals(beneficiary.Provider, config.Provider.ToString(), StringComparison.OrdinalIgnoreCase))
            return new("failed", null, "Supplier beneficiary provider does not match the tenant's configured payout integration.");
        if (!string.Equals(beneficiary.CurrencyCode, currencyCode, StringComparison.OrdinalIgnoreCase))
            return new("failed", null, "Supplier beneficiary currency does not match the payment run currency.");
        if (string.IsNullOrWhiteSpace(config.WebhookUrl))
            return new("failed", null, "Configure the tenant payout integration callback URL before releasing supplier payments.");

        var gateway = CreateGateway(config);
        var balances = await gateway.GetAccountBalancesAsync(ct);
        if (balances is null)
            return new("failed", null, $"Could not verify the current {config.Provider} payout balance.");
        var availableBalance = balances.PayoutAvailableBalance
            ?? (balances.PayoutBalanceIsAuthoritative
                ? balances.PayoutBalance
                : await _db.TenantPaymentAccounts.AsNoTracking()
                    .Where(item => item.TenantId == tenantId
                        && item.Provider == config.Provider.ToString().ToLowerInvariant())
                    .Select(item => (decimal?)(item.PayoutAvailableBalance ?? item.PayoutBalance))
                    .FirstOrDefaultAsync(ct) ?? 0m);
        if (availableBalance < amount)
            return new("failed", null, $"Insufficient {config.Provider} payout balance.");
        if (!string.Equals(balances.PayoutCurrency, currencyCode, StringComparison.OrdinalIgnoreCase))
            return new("failed", null, $"The {config.Provider} payout balance currency does not match the payment currency.");

        var accountNumber = CreateAccountProtector(tenantId).Unprotect(beneficiary.AccountNumberProtected);
        var result = await gateway.InitiatePayoutAsync(new GatewayPayoutRequest(
            attemptId.ToString("N"),
            beneficiary.PartnerCode,
            beneficiary.AccountType,
            accountNumber,
            beneficiary.AccountName,
            amount,
            currencyCode,
            narration,
            config.WebhookUrl), ct);
        var status = NormalizeStatus(result.Status, result.Success);
        if (!balances.PayoutBalanceIsAuthoritative && status is ("successful" or "pending"))
        {
            var cachedAccount = await _db.TenantPaymentAccounts
                .FirstOrDefaultAsync(item => item.TenantId == tenantId
                    && item.Provider == config.Provider.ToString().ToLowerInvariant(), ct);
            if (cachedAccount is not null)
            {
                cachedAccount.PayoutBalance = Math.Max(0m, cachedAccount.PayoutBalance - amount);
                if (cachedAccount.PayoutAvailableBalance is decimal available)
                    cachedAccount.PayoutAvailableBalance = Math.Max(0m, available - amount);
                cachedAccount.UpdatedAt = DateTimeOffset.UtcNow;
                await _db.SaveChangesAsync(ct);
            }
        }
        return new(status, result.ProviderReference, result.Error);
    }

    public async Task<SupplierPayoutStatusResult?> CheckAsync(
        Guid tenantId,
        Guid gatewayConfigId,
        string transactionId,
        CancellationToken ct)
    {
        var config = await _db.TenantPaymentGatewayConfigs.AsNoTracking()
            .FirstOrDefaultAsync(item => item.TenantId == tenantId && item.Id == gatewayConfigId, ct);
        if (config is null)
            return null;
        var status = await CreateGateway(config).CheckPayoutStatusAsync(transactionId, ct);
        return status is null
            ? null
            : new(status.Status switch
            {
                PaymentCheckStatus.Succeeded => "confirmed",
                PaymentCheckStatus.Failed => "failed",
                _ => "pending"
            }, status.FailureReason);
    }

    private IPaymentGateway CreateGateway(TenantPaymentGatewayConfig config) =>
        _gatewayFactory.CreateGateway(config.Provider, new PluggableGatewayConfig(
            config.TenantId,
            config.ApiUsername,
            config.ApiPassword,
            config.XAuth,
            config.WebhookUrl,
            config.ApiBaseUrl,
            config.PayoutApiUsername,
            config.PayoutApiPassword,
            config.PayoutXAuth));

    private IDataProtector CreateAccountProtector(Guid tenantId) =>
        _dataProtectionProvider.CreateProtector(
            "HospitalitySaaS.SupplierPaymentBeneficiary.AccountNumber.v1",
            tenantId.ToString("D"));

    private static string NormalizeStatus(string? status, bool success)
    {
        if (string.Equals(status, "successful", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(status, "succeeded", StringComparison.OrdinalIgnoreCase))
            return "confirmed";
        if (string.Equals(status, "failed", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(status, "rejected", StringComparison.OrdinalIgnoreCase))
            return "failed";
        return success ? "submitted" : "pending";
    }
}
