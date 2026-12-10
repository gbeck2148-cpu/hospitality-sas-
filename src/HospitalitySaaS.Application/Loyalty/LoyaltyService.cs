using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Application.Ordering;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Loyalty;

public record CreateLoyaltyProgramRequest(Guid VenueId, string Name, decimal PointsPerDollar, int PointsPerReward, decimal RewardAmount);
public record LoyaltyOperationResult(bool Success, string? Error, Guid? Id = null);
public record EarnPointsResult(bool Success, string? Error, int PointsEarned = 0, int NewBalance = 0);
public record RedeemPointsResult(bool Success, string? Error, int PointsRedeemed = 0, int NewBalance = 0, decimal RewardAmount = 0);

/// <summary>
/// Loyalty program management: create programs, enroll customers,
/// earn points on purchases, redeem for rewards. Points are tracked
/// via an append-only transaction ledger for auditability.
/// </summary>
public class LoyaltyService
{
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly OrderService _orderService;

    public LoyaltyService(AppDbContext db, ITenantContext tenantContext, OrderService orderService)
    {
        _db = db;
        _tenantContext = tenantContext;
        _orderService = orderService;
    }

    public async Task<LoyaltyOperationResult> CreateProgramAsync(CreateLoyaltyProgramRequest request, CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return new LoyaltyOperationResult(false, "No tenant resolved for this request.");

        var program = new LoyaltyProgram
        {
            Id = Guid.NewGuid(),
            TenantId = _tenantContext.TenantId.Value,
            VenueId = request.VenueId,
            Name = request.Name,
            PointsPerDollar = request.PointsPerDollar,
            PointsPerReward = request.PointsPerReward,
            RewardAmount = request.RewardAmount,
            CreatedAt = DateTimeOffset.UtcNow
        };

        _db.LoyaltyPrograms.Add(program);
        await _db.SaveChangesAsync(ct);
        return new LoyaltyOperationResult(true, null, program.Id);
    }

    public async Task<LoyaltyOperationResult> EnrollCustomerAsync(Guid programId, Guid customerId, CancellationToken ct)
    {
        if (_tenantContext.TenantId is null)
            return new LoyaltyOperationResult(false, "No tenant resolved for this request.");

        var alreadyEnrolled = await _db.LoyaltyAccounts.AsNoTracking()
            .AnyAsync(a => a.LoyaltyProgramId == programId && a.CustomerId == customerId, ct);
        if (alreadyEnrolled)
            return new LoyaltyOperationResult(false, "Customer is already enrolled in this program.");

        var account = new LoyaltyAccount
        {
            Id = Guid.NewGuid(),
            TenantId = _tenantContext.TenantId.Value,
            LoyaltyProgramId = programId,
            CustomerId = customerId,
            CreatedAt = DateTimeOffset.UtcNow
        };

        _db.LoyaltyAccounts.Add(account);
        await _db.SaveChangesAsync(ct);
        return new LoyaltyOperationResult(true, null, account.Id);
    }

    public async Task<EarnPointsResult> EarnPointsAsync(Guid accountId, decimal orderTotal, Guid? orderId, CancellationToken ct)
    {
        var account = await _db.LoyaltyAccounts
            .Include(a => a.LoyaltyProgram)
            .FirstOrDefaultAsync(a => a.Id == accountId, ct);
        if (account is null)
            return new EarnPointsResult(false, "Loyalty account not found.");

        if (account.LoyaltyProgram?.IsActive != true)
            return new EarnPointsResult(false, "Loyalty program is not active.");

        var pointsEarned = (int)Math.Floor(orderTotal * account.LoyaltyProgram.PointsPerDollar);
        if (pointsEarned <= 0)
            return new EarnPointsResult(false, "Order total too low to earn points.");

        account.PointsBalance += pointsEarned;
        account.LifetimePointsEarned += pointsEarned;

        _db.LoyaltyTransactions.Add(new LoyaltyTransaction
        {
            Id = Guid.NewGuid(),
            TenantId = account.TenantId,
            LoyaltyAccountId = accountId,
            Type = LoyaltyTransactionType.Earned,
            Points = pointsEarned,
            ReferenceOrderId = orderId,
            CreatedAt = DateTimeOffset.UtcNow
        });

        await _db.SaveChangesAsync(ct);
        return new EarnPointsResult(true, null, pointsEarned, account.PointsBalance);
    }

    public async Task<RedeemPointsResult> RedeemPointsAsync(Guid accountId, Guid? orderId, CancellationToken ct)
    {
        var account = await _db.LoyaltyAccounts
            .Include(a => a.LoyaltyProgram)
            .FirstOrDefaultAsync(a => a.Id == accountId, ct);
        if (account is null)
            return new RedeemPointsResult(false, "Loyalty account not found.");

        var required = account.LoyaltyProgram?.PointsPerReward ?? 100;
        if (account.PointsBalance < required)
            return new RedeemPointsResult(false, $"Insufficient points. Need {required}, have {account.PointsBalance}.");

        await using var transaction = orderId is null ? null : await _db.Database.BeginTransactionAsync(ct);
        if (orderId is Guid selectedOrderId)
        {
            var order = await _db.Orders.AsNoTracking()
                .FirstOrDefaultAsync(item => item.Id == selectedOrderId && item.TenantId == account.TenantId, ct);
            if (order is null)
                return new RedeemPointsResult(false, "Order not found.");
            if (account.LoyaltyProgram?.VenueId != order.VenueId)
                return new RedeemPointsResult(false, "Loyalty program and order must belong to the same venue.");
            if (order.PaymentStatus == PaymentStatus.Paid || order.DiscountAmount > 0
                || !string.IsNullOrWhiteSpace(order.DiscountReason))
                return new RedeemPointsResult(false, "The reward can only be used on an unpaid order without another discount.");

            var eligibleTargets = await _db.IncentiveEligibilities.AsNoTracking()
                .Where(item => item.TenantId == account.TenantId
                    && item.TargetType == "MenuItem"
                    && item.IncentiveType == "LoyaltyProgram"
                    && item.IncentiveId == account.LoyaltyProgramId)
                .Select(item => item.TargetId)
                .ToListAsync(ct);
            var orderItemIds = await _db.OrderLineItems.AsNoTracking()
                .Where(line => line.OrderId == selectedOrderId && !line.IsVoided)
                .Select(line => line.MenuItemId)
                .Distinct()
                .ToListAsync(ct);
            var hasConfiguredOrderItems = await _db.IncentiveEligibilities.AsNoTracking()
                .AnyAsync(item => item.TenantId == account.TenantId
                    && item.TargetType == "MenuItem" && item.IncentiveType == "Policy"
                    && orderItemIds.Contains(item.TargetId), ct);
            if (hasConfiguredOrderItems && eligibleTargets.Count == 0)
                return new RedeemPointsResult(false, "This loyalty program is not available for POS orders.");
            if (eligibleTargets.Count > 0 && !await _db.OrderLineItems.AsNoTracking().AnyAsync(line =>
                    line.OrderId == selectedOrderId && !line.IsVoided && eligibleTargets.Contains(line.MenuItemId), ct))
                return new RedeemPointsResult(false, "This loyalty reward is not eligible for the items in this order.");

            var rewardAmount = account.LoyaltyProgram?.RewardAmount ?? 5m;
            var discount = await _orderService.ApplyDiscountAsync(
                selectedOrderId, Math.Min(rewardAmount, order.Subtotal + order.Tax), "Loyalty reward", ct);
            if (!discount.Success)
                return new RedeemPointsResult(false, discount.Error);
        }

        account.PointsBalance -= required;
        account.LifetimePointsRedeemed += required;

        _db.LoyaltyTransactions.Add(new LoyaltyTransaction
        {
            Id = Guid.NewGuid(),
            TenantId = account.TenantId,
            LoyaltyAccountId = accountId,
            Type = LoyaltyTransactionType.Redeemed,
            Points = -required,
            ReferenceOrderId = orderId,
            CreatedAt = DateTimeOffset.UtcNow
        });

        await _db.SaveChangesAsync(ct);
        if (transaction is not null)
            await transaction.CommitAsync(ct);
        return new RedeemPointsResult(true, null, required, account.PointsBalance, account.LoyaltyProgram?.RewardAmount ?? 5m);
    }
}
