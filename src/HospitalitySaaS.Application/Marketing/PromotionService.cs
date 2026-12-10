using HospitalitySaaS.Application.Ordering;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Application.Marketing;

public record PromotionRedeemResult(bool Success, string? Error, decimal? DiscountAmount);

/// <summary>
/// Closes "Promotions / coupons" (§18) and "Discount / promo codes"
/// (§9) — the same underlying feature, viewed from two audit
/// sections. Deliberately reuses OrderService.ApplyDiscountAsync
/// rather than writing separate discount-application logic: that
/// method already owns the "can't discount a paid order" /
/// "can't exceed subtotal+tax" rules, and duplicating them here would
/// risk the two paths drifting apart. See
/// 049_dining_sections_table_combining_and_promotions.sql's doc
/// comment on promotion_redemptions for why a promo code and a manual
/// comp/discount on the same order are mutually exclusive in this
/// first pass (ApplyDiscountAsync overwrites, not adds).
/// </summary>
public class PromotionService
{
    private readonly AppDbContext _db;
    private readonly OrderService _orderService;

    public PromotionService(AppDbContext db, OrderService orderService)
    {
        _db = db;
        _orderService = orderService;
    }

    public async Task<PromotionRedeemResult> RedeemAsync(Guid orderId, string code, CancellationToken ct)
    {
        var order = await _db.Set<Order>().AsNoTracking().FirstOrDefaultAsync(o => o.Id == orderId, ct);
        if (order is null)
            return new PromotionRedeemResult(false, "Order not found.", null);
        if (order.DiscountAmount > 0 || !string.IsNullOrWhiteSpace(order.DiscountReason))
            return new PromotionRedeemResult(false, "A discount has already been applied to this order.", null);

        var promotion = await _db.Set<Promotion>()
            .FirstOrDefaultAsync(p => p.VenueId == order.VenueId && p.Code == code, ct);
        if (promotion is null)
            return new PromotionRedeemResult(false, "Invalid promo code.", null);
        if (!promotion.IsActive)
            return new PromotionRedeemResult(false, "This promo code is no longer active.", null);

        var now = DateTimeOffset.UtcNow;
        if (promotion.StartsAt is not null && now < promotion.StartsAt)
            return new PromotionRedeemResult(false, "This promo code is not active yet.", null);
        if (promotion.EndsAt is not null && now > promotion.EndsAt)
            return new PromotionRedeemResult(false, "This promo code has expired.", null);
        if (promotion.MaxRedemptions is not null && promotion.RedemptionCount >= promotion.MaxRedemptions)
            return new PromotionRedeemResult(false, "This promo code has reached its redemption limit.", null);

        var eligibleItems = await _db.IncentiveEligibilities.AsNoTracking()
            .Where(item => item.TenantId == promotion.TenantId
                && item.TargetType == "MenuItem"
                && item.IncentiveType == "Promotion"
                && item.IncentiveId == promotion.Id)
            .Select(item => item.TargetId)
            .ToListAsync(ct);
        var orderItemIds = await _db.OrderLineItems.AsNoTracking()
            .Where(line => line.OrderId == orderId && !line.IsVoided)
            .Select(line => line.MenuItemId)
            .Distinct()
            .ToListAsync(ct);
        var hasConfiguredOrderItems = await _db.IncentiveEligibilities.AsNoTracking()
            .AnyAsync(item => item.TenantId == promotion.TenantId
                && item.TargetType == "MenuItem" && item.IncentiveType == "Policy"
                && orderItemIds.Contains(item.TargetId), ct);
        decimal discountBase = order.Subtotal + order.Tax;
        if (hasConfiguredOrderItems && eligibleItems.Count == 0)
            return new PromotionRedeemResult(false, "This promotion is not available for POS orders.", null);
        if (eligibleItems.Count > 0)
        {
            var eligibleLines = await _db.OrderLineItems.AsNoTracking()
                .Where(line => line.OrderId == orderId && !line.IsVoided
                    && eligibleItems.Contains(line.MenuItemId))
                .Select(line => new { line.LineTotal, line.TaxAmount })
                .ToListAsync(ct);
            if (eligibleLines.Count == 0)
                return new PromotionRedeemResult(false, "This promotion is not eligible for the items in this order.", null);
            discountBase = eligibleLines.Sum(line => line.LineTotal + line.TaxAmount);
        }

        var alreadyRedeemed = await _db.Set<PromotionRedemption>().AsNoTracking().AnyAsync(r => r.OrderId == orderId, ct);
        if (alreadyRedeemed)
            return new PromotionRedeemResult(false, "A promo code has already been redeemed on this order.", null);

        var discountAmount = promotion.DiscountType == PromotionDiscountType.Percent
            ? Math.Round(discountBase * promotion.DiscountValue / 100m, 2)
            : promotion.DiscountValue;
        discountAmount = Math.Min(discountAmount, discountBase);

        var applyResult = await _orderService.ApplyDiscountAsync(orderId, discountAmount, $"Promo: {code}", ct);
        if (!applyResult.Success)
            return new PromotionRedeemResult(false, applyResult.Error, null);

        promotion.RedemptionCount++;
        _db.Set<PromotionRedemption>().Add(new PromotionRedemption
        {
            Id = Guid.NewGuid(),
            TenantId = promotion.TenantId,
            PromotionId = promotion.Id,
            OrderId = orderId,
            DiscountAmount = discountAmount,
            RedeemedAt = now
        });

        await _db.SaveChangesAsync(ct);
        return new PromotionRedeemResult(true, null, discountAmount);
    }
}
