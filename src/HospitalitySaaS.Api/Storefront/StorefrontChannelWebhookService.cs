using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Globalization;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Outbox;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Api.Storefront;

public sealed record StorefrontChannelWebhookReceiptResult(
    bool Accepted, Guid? ReceiptId, string? Status, string? Error, bool Unauthorized = false);

public sealed record WhatsAppWebhookReceiptResult(
    bool Accepted, IReadOnlyCollection<Guid> ReceiptIds, string? Error);

public sealed record UberEatsOrderReference(string ResourceHref);

public sealed class StorefrontChannelWebhookService
{
    private readonly OutboxDbContext _workerDb;
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly UberEatsApiClient _uberEatsApiClient;
    private readonly IConfiguration _configuration;
    private readonly IDataProtectionProvider _dataProtection;

    public StorefrontChannelWebhookService(
        OutboxDbContext workerDb,
        AppDbContext db,
        ITenantContext tenantContext,
        UberEatsApiClient uberEatsApiClient,
        IConfiguration configuration,
        IDataProtectionProvider dataProtection)
    {
        _workerDb = workerDb;
        _db = db;
        _tenantContext = tenantContext;
        _uberEatsApiClient = uberEatsApiClient;
        _configuration = configuration;
        _dataProtection = dataProtection;
    }

    public async Task<bool> IsWhatsAppVerifyTokenValidAsync(
        Guid connectionId, string? verifyToken, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(verifyToken)) return false;
        var credentials = await GetWhatsAppCredentialsAsync(connectionId, ct);
        return credentials is not null
            && !string.IsNullOrWhiteSpace(credentials.VerifyToken)
            && CryptographicOperations.FixedTimeEquals(
                Encoding.UTF8.GetBytes(verifyToken),
                Encoding.UTF8.GetBytes(credentials.VerifyToken!));
    }

    public async Task<bool> IsWhatsAppSignatureValidAsync(
        Guid connectionId, string? signature, string body, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(signature)
            || !signature.StartsWith("sha256=", StringComparison.OrdinalIgnoreCase))
            return false;
        var credentials = await GetWhatsAppCredentialsAsync(connectionId, ct);
        if (credentials is null || string.IsNullOrWhiteSpace(credentials.AppSecret)) return false;
        var provided = signature["sha256=".Length..];
        var actual = Convert.ToHexString(
            HMACSHA256.HashData(Encoding.UTF8.GetBytes(credentials.AppSecret!), Encoding.UTF8.GetBytes(body)))
            .ToLowerInvariant();
        return CryptographicOperations.FixedTimeEquals(
            Encoding.ASCII.GetBytes(provided),
            Encoding.ASCII.GetBytes(actual));
    }

    private async Task<WhatsAppWebhookCredentials?> GetWhatsAppCredentialsAsync(
        Guid connectionId, CancellationToken ct)
    {
        var connection = await _workerDb.StorefrontChannelConnections.AsNoTracking()
            .Where(item => item.Id == connectionId
                && item.Provider == "whatsapp"
                && item.IsActive
                && item.ProtectedProviderCredentialsJson != null)
            .Select(item => new { item.TenantId, item.ProtectedProviderCredentialsJson })
            .FirstOrDefaultAsync(ct);
        if (connection is null) return null;

        var protector = _dataProtection.CreateProtector(
            "StorefrontChannelProviderCredentials.v1",
            connection.TenantId.ToString("N"),
            "whatsapp");
        var json = protector.Unprotect(connection.ProtectedProviderCredentialsJson!);
        return JsonSerializer.Deserialize<WhatsAppWebhookCredentials>(json)
            ?? throw new JsonException("Saved WhatsApp webhook credentials are invalid.");
    }

    public async Task<StorefrontChannelWebhookReceiptResult> ReceiveOrderAsync(
        Guid connectionId,
        string? webhookSecret,
        StorefrontChannelOrderWebhook? order,
        CancellationToken ct)
    {
        var connection = await _workerDb.StorefrontChannelConnections.AsNoTracking()
            .Where(item => item.Id == connectionId
                && item.IsActive
                && (item.Provider == "whatsapp" || item.WebhookSecretHash != null))
            .Select(item => new
            {
                item.Id,
                item.TenantId,
                item.Provider,
                item.WebhookSecretHash
            })
            .FirstOrDefaultAsync(ct);

        if (connection is null
            || (connection.Provider != "whatsapp" && !SecretMatches(webhookSecret, connection.WebhookSecretHash)))
            return new StorefrontChannelWebhookReceiptResult(false, null, null, "Invalid webhook credentials.", true);

        _tenantContext.Set(connection.TenantId, "storefront-channel-webhook");

        if (!IsValidOrder(order, out var validationError))
            return new StorefrontChannelWebhookReceiptResult(false, null, null, validationError);

        var externalOrderId = order!.ExternalOrderId.Trim();
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var lockKey = $"{connection.TenantId:N}:inbound:{connection.Id:N}:{externalOrderId}";
        await _db.Database.ExecuteSqlInterpolatedAsync(
            $"SELECT pg_advisory_xact_lock(hashtextextended({lockKey}, 0))", ct);

        var existing = await _db.StorefrontChannelInboundOrders
            .AsNoTracking()
            .Where(item => item.ConnectionId == connection.Id && item.ExternalOrderId == externalOrderId)
            .Select(item => new { item.Id, item.Status })
            .FirstOrDefaultAsync(ct);
        if (existing is not null)
        {
            await transaction.CommitAsync(ct);
            return new StorefrontChannelWebhookReceiptResult(true, existing.Id, existing.Status, null);
        }

        var now = DateTimeOffset.UtcNow;
        var receipt = new StorefrontChannelInboundOrder
        {
            Id = Guid.NewGuid(),
            TenantId = connection.TenantId,
            ConnectionId = connection.Id,
            ExternalOrderId = externalOrderId,
            PayloadJson = JsonSerializer.Serialize(order),
            Status = "received",
            CreatedAt = now,
            UpdatedAt = now
        };
        _db.StorefrontChannelInboundOrders.Add(receipt);
        _db.PublishOutboxEvent(connection.TenantId, StorefrontChannelSyncService.InboundOrderReceivedEvent,
            new { ReceiptId = receipt.Id });
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);

        return new StorefrontChannelWebhookReceiptResult(true, receipt.Id, receipt.Status, null);
    }

    public async Task<StorefrontChannelWebhookReceiptResult> ReceiveUberEatsOrderAsync(
        ReadOnlyMemory<byte> requestBody, string? signature, CancellationToken ct)
    {
        var clientSecret = _configuration["StorefrontChannels:UberEats:ClientSecret"]?.Trim();
        if (string.IsNullOrWhiteSpace(clientSecret)
            || !UberEatsWebhookSignature.IsValid(requestBody.Span, signature, clientSecret))
            return new StorefrontChannelWebhookReceiptResult(false, null, null, "Invalid Uber Eats webhook signature.", true);

        JsonDocument notification;
        try
        {
            notification = JsonDocument.Parse(requestBody);
        }
        catch (JsonException)
        {
            return new StorefrontChannelWebhookReceiptResult(false, null, null, "Uber Eats webhook JSON is invalid.");
        }

        using (notification)
        {
            var root = notification.RootElement;
            var eventType = ReadString(root, "event_type");
            if (eventType is not "orders.notification" and not "orders.scheduled.notification")
                return new StorefrontChannelWebhookReceiptResult(true, null, "ignored", null);

            var storeId = ReadString(root, "user_id");
            var resourceId = ReadString(root, "resource_id");
            var resourceHref = ReadString(root, "resource_href");
            if (string.IsNullOrWhiteSpace(storeId) || string.IsNullOrWhiteSpace(resourceId) || string.IsNullOrWhiteSpace(resourceHref))
                return new StorefrontChannelWebhookReceiptResult(false, null, null, "Uber Eats order notification is missing store or resource details.");

            var connection = await _workerDb.StorefrontChannelConnections.AsNoTracking()
                .Where(item => item.IsActive && item.Provider == "uber_eats" && item.ExternalAccountId == storeId)
                .Select(item => new { item.Id, item.TenantId, item.VenueId })
                .FirstOrDefaultAsync(ct);
            if (connection is null)
                return new StorefrontChannelWebhookReceiptResult(false, null, null, "No active Uber Eats connection matches this store.");

            _tenantContext.Set(connection.TenantId, "uber-eats-webhook");
            return await SaveOrderReceiptAsync(
                connection.Id,
                connection.TenantId,
                resourceId,
                JsonSerializer.Serialize(new UberEatsOrderReference(resourceHref)),
                ct);
        }

    }

    private async Task<StorefrontChannelWebhookReceiptResult> SaveOrderReceiptAsync(
        Guid connectionId, Guid tenantId, string externalOrderId, string payloadJson, CancellationToken ct)
    {
        externalOrderId = externalOrderId.Trim();
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var lockKey = $"{tenantId:N}:inbound:{connectionId:N}:{externalOrderId}";
        await _db.Database.ExecuteSqlInterpolatedAsync(
            $"SELECT pg_advisory_xact_lock(hashtextextended({lockKey}, 0))", ct);

        var existing = await _db.StorefrontChannelInboundOrders.AsNoTracking()
            .Where(item => item.ConnectionId == connectionId && item.ExternalOrderId == externalOrderId)
            .Select(item => new { item.Id, item.Status })
            .FirstOrDefaultAsync(ct);
        if (existing is not null)
        {
            await transaction.CommitAsync(ct);
            return new StorefrontChannelWebhookReceiptResult(true, existing.Id, existing.Status, null);
        }

        var now = DateTimeOffset.UtcNow;
        var receipt = new StorefrontChannelInboundOrder
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            ConnectionId = connectionId,
            ExternalOrderId = externalOrderId,
            PayloadJson = payloadJson,
            Status = "received",
            CreatedAt = now,
            UpdatedAt = now
        };
        _db.StorefrontChannelInboundOrders.Add(receipt);
        _db.PublishOutboxEvent(tenantId, StorefrontChannelSyncService.InboundOrderReceivedEvent,
            new { ReceiptId = receipt.Id });
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return new StorefrontChannelWebhookReceiptResult(true, receipt.Id, receipt.Status, null);
    }

    public static StorefrontChannelOrderWebhook ParseUberOrder(
        string payload, string notificationOrderId, string? venueCurrency)
    {
        using var document = JsonDocument.Parse(payload);
        var root = document.RootElement;
        if (root.ValueKind != JsonValueKind.Object)
            throw new JsonException("Uber Eats order response must be an object.");
        if (root.TryGetProperty("order", out var orderElement) && orderElement.ValueKind == JsonValueKind.Object)
            root = orderElement;

        var id = notificationOrderId;
        var currency = ReadString(root, "currency_code");
        if (string.IsNullOrWhiteSpace(currency)) currency = venueCurrency ?? "";

        var orderType = ReadString(root, "type");
        if (string.IsNullOrWhiteSpace(orderType)) orderType = ReadString(root, "fulfillment_type");
        var fulfillment = orderType.Contains("DELIVERY", StringComparison.OrdinalIgnoreCase) ? "delivery" : "pickup";

        var cart = root.TryGetProperty("cart", out var cartElement) ? cartElement : default;
        var orderItems = cart.ValueKind == JsonValueKind.Object && cart.TryGetProperty("items", out var cartItems)
            ? cartItems
            : root.TryGetProperty("items", out var directItems) ? directItems : default;
        var lines = new List<StorefrontChannelOrderLine>();
        if (orderItems.ValueKind == JsonValueKind.Array)
        {
            foreach (var item in orderItems.EnumerateArray())
            {
                var productId = ReadString(item, "id");
                if (string.IsNullOrWhiteSpace(productId)) productId = ReadString(item, "item_id");
                var quantity = ReadInt(item, "quantity");
                var price = ReadMoney(item, currency);
                var notes = ReadString(item, "special_instructions");
                if (!string.IsNullOrWhiteSpace(productId) && quantity > 0 && price is not null)
                    lines.Add(new StorefrontChannelOrderLine(productId, quantity, price.Value, notes));
            }
        }

        var eater = root.TryGetProperty("eater", out var eaterElement) ? eaterElement : default;
        var firstName = ReadString(eater, "first_name");
        var lastName = ReadString(eater, "last_name");
        var customerName = string.Join(" ", new[] { firstName, lastName }.Where(part => !string.IsNullOrWhiteSpace(part)));
        var delivery = root.TryGetProperty("delivery", out var deliveryElement) ? deliveryElement : default;
        var location = delivery.ValueKind == JsonValueKind.Object && delivery.TryGetProperty("location", out var locationElement)
            ? locationElement
            : default;
        var street = ReadString(location, "street_address");
        if (string.IsNullOrWhiteSpace(street)) street = ReadString(location, "address_line_1");
        var deliveryNotes = ReadString(delivery, "delivery_instructions");

        return new StorefrontChannelOrderWebhook(
            id,
            currency,
            fulfillment,
            lines,
            string.IsNullOrWhiteSpace(customerName) ? null : customerName,
            ReadString(eater, "phone"),
            street,
            ReadString(location, "city"),
            ReadString(location, "state"),
            ReadString(location, "postal_code"),
            ReadString(location, "country"),
            deliveryNotes);
    }

    private static decimal? ReadMoney(JsonElement item, string currencyCode)
    {
        var price = item.TryGetProperty("price_info", out var priceInfo) && priceInfo.ValueKind == JsonValueKind.Object
            ? priceInfo.TryGetProperty("price", out var nestedPrice) ? nestedPrice : default
            : item.TryGetProperty("price", out var directPrice) ? directPrice : default;
        if (price.ValueKind == JsonValueKind.Object && price.TryGetProperty("amount", out var amount))
            price = amount;
        if (price.ValueKind == JsonValueKind.Number && price.TryGetDecimal(out var numeric))
            return UberEatsMoney.FromMinorUnits(numeric, currencyCode);
        if (price.ValueKind == JsonValueKind.String
            && decimal.TryParse(price.GetString(), NumberStyles.Number, CultureInfo.InvariantCulture, out var parsed))
            return UberEatsMoney.FromMinorUnits(parsed, currencyCode);
        return null;
    }

    private static int ReadInt(JsonElement element, string propertyName)
    {
        if (element.ValueKind != JsonValueKind.Object || !element.TryGetProperty(propertyName, out var value))
            return 0;
        if (value.ValueKind == JsonValueKind.Number && value.TryGetInt32(out var number)) return number;
        return value.ValueKind == JsonValueKind.String && int.TryParse(value.GetString(), out number) ? number : 0;
    }

    private static string ReadString(JsonElement element, string propertyName) =>
        element.ValueKind == JsonValueKind.Object
        && element.TryGetProperty(propertyName, out var value)
        && value.ValueKind == JsonValueKind.String
            ? value.GetString()?.Trim() ?? ""
            : "";

    public async Task<StorefrontChannelWebhookReceiptResult> ReceiveBoltNewOrderAsync(
        Guid connectionId,
        string? webhookSecret,
        JsonElement payload,
        CancellationToken ct)
    {
        var connection = await _workerDb.StorefrontChannelConnections.AsNoTracking()
            .Where(item => item.Id == connectionId
                && item.IsActive
                && item.Provider == "bolt_food")
            .Select(item => new
            {
                item.Id,
                item.TenantId,
                item.Provider,
                item.ExternalAccountId,
                item.WebhookSecretHash
            })
            .FirstOrDefaultAsync(ct);
        if (connection is null)
            return new StorefrontChannelWebhookReceiptResult(false, null, null,
                "The active Bolt Food connection was not found.", true);
        if (!SecretMatches(webhookSecret, connection.WebhookSecretHash))
            return new StorefrontChannelWebhookReceiptResult(false, null, null,
                "Invalid webhook credentials.", true);

        if (!TryParseBoltOrder(payload, connection.ExternalAccountId, out var order, out var error))
            return new StorefrontChannelWebhookReceiptResult(false, null, null, error);

        return await ReceiveOrderAsync(connection.Id, webhookSecret, order, ct);
    }

    public async Task<StorefrontChannelWebhookReceiptResult> ReceiveBoltCancelOrderAsync(
        Guid connectionId,
        string? webhookSecret,
        JsonElement payload,
        CancellationToken ct)
    {
        var connection = await _workerDb.StorefrontChannelConnections.AsNoTracking()
            .Where(item => item.Id == connectionId
                && item.IsActive
                && item.Provider == "bolt_food")
            .Select(item => new
            {
                item.Id,
                item.TenantId,
                item.ExternalAccountId,
                item.WebhookSecretHash
            })
            .FirstOrDefaultAsync(ct);
        if (connection is null)
            return new StorefrontChannelWebhookReceiptResult(false, null, null,
                "The active Bolt Food connection was not found.", true);
        if (!SecretMatches(webhookSecret, connection.WebhookSecretHash))
            return new StorefrontChannelWebhookReceiptResult(false, null, null,
                "Invalid webhook credentials.", true);

        _tenantContext.Set(connection.TenantId, "bolt-food-webhook");
        var providerId = GetJsonString(payload, "provider_id");
        if (!string.Equals(providerId, connection.ExternalAccountId, StringComparison.Ordinal))
            return new StorefrontChannelWebhookReceiptResult(false, null, null,
                "The Bolt Food provider ID does not match this connection.");

        var externalOrderId = payload.TryGetProperty("order_id", out var orderId)
            ? orderId.ToString()
            : null;
        if (string.IsNullOrWhiteSpace(externalOrderId))
            return new StorefrontChannelWebhookReceiptResult(false, null, null,
                "The Bolt Food order ID is required.");

        var receipt = await _db.StorefrontChannelInboundOrders
            .FirstOrDefaultAsync(item =>
                item.ConnectionId == connection.Id
                && item.ExternalOrderId == externalOrderId.Trim(), ct);
        if (receipt is not null)
        {
            receipt.Status = "cancelled";
            receipt.LastError = null;
            receipt.UpdatedAt = DateTimeOffset.UtcNow;
            await _db.SaveChangesAsync(ct);
        }

        return new StorefrontChannelWebhookReceiptResult(true, receipt?.Id, "cancelled", null);
    }

    public async Task<WhatsAppWebhookReceiptResult> ReceiveWhatsAppWebhookAsync(
        Guid connectionId,
        JsonElement payload,
        CancellationToken ct)
    {
        var channel = await _workerDb.StorefrontChannelConnections.AsNoTracking()
            .Where(item =>
                item.Id == connectionId
                && item.IsActive
                && item.Provider == "whatsapp")
            .Select(item => new { item.Id, item.TenantId })
            .FirstOrDefaultAsync(ct);
        if (channel is null)
            return new WhatsAppWebhookReceiptResult(false, Array.Empty<Guid>(), "The active WhatsApp connection was not found.");

        _tenantContext.Set(channel.TenantId, "whatsapp-catalog-webhook");
        var connection = await _db.StorefrontChannelConnections.AsNoTracking()
            .FirstOrDefaultAsync(item => item.Id == channel.Id && item.IsActive, ct);
        if (connection is null)
            return new WhatsAppWebhookReceiptResult(false, Array.Empty<Guid>(), "The active WhatsApp connection was not found.");

        var receiptIds = new List<Guid>();
        if (payload.ValueKind != JsonValueKind.Object
            || !payload.TryGetProperty("entry", out var entries)
            || entries.ValueKind != JsonValueKind.Array)
            return new WhatsAppWebhookReceiptResult(true, receiptIds, null);

        foreach (var entry in entries.EnumerateArray())
        {
            if (!entry.TryGetProperty("changes", out var changes)
                || changes.ValueKind != JsonValueKind.Array)
                continue;
            foreach (var change in changes.EnumerateArray())
            {
                if (!change.TryGetProperty("value", out var value)
                    || !value.TryGetProperty("messages", out var messages)
                    || messages.ValueKind != JsonValueKind.Array)
                    continue;
                foreach (var message in messages.EnumerateArray())
                {
                    if (!TryParseWhatsAppOrder(connection, message, out var order))
                        continue;

                    var result = await ReceiveOrderAsync(
                        connection.Id,
                        null,
                        order,
                        ct);
                    if (result.Unauthorized)
                        continue;
                    if (result.Accepted && result.ReceiptId.HasValue)
                        receiptIds.Add(result.ReceiptId.Value);
                }
            }
        }

        return new WhatsAppWebhookReceiptResult(true, receiptIds, null);
    }

    private static bool TryParseBoltOrder(
        JsonElement payload,
        string expectedProviderId,
        out StorefrontChannelOrderWebhook? order,
        out string? error)
    {
        order = null;
        error = null;
        if (payload.ValueKind != JsonValueKind.Object)
        {
            error = "A Bolt Food order object is required.";
            return false;
        }

        var providerId = GetJsonString(payload, "provider_id");
        if (!string.IsNullOrWhiteSpace(expectedProviderId)
            && !string.Equals(providerId, expectedProviderId, StringComparison.Ordinal))
        {
            error = "The Bolt Food provider ID does not match this connection.";
            return false;
        }

        var externalOrderId = payload.TryGetProperty("order_id", out var orderIdElement)
            ? orderIdElement.ToString()
            : null;
        if (payload.TryGetProperty("order_reference_id", out var referenceElement)
            && referenceElement.ValueKind == JsonValueKind.String
            && string.IsNullOrWhiteSpace(externalOrderId))
            externalOrderId = referenceElement.GetString();
        if (string.IsNullOrWhiteSpace(externalOrderId))
        {
            error = "The Bolt Food order ID is required.";
            return false;
        }

        var currency = GetJsonString(payload, "currency");
        if (payload.TryGetProperty("total_order_price", out var totalPrice)
            && totalPrice.TryGetProperty("currency", out var currencyElement))
            currency = currencyElement.ValueKind == JsonValueKind.String
                ? currencyElement.GetString()
                : currency;
        if (string.IsNullOrWhiteSpace(currency))
            currency = "EUR";

        var fulfillmentType = GetJsonString(payload, "order_type") switch
        {
            "pickup" => "pickup",
            "delivery" or "own_delivery" or null => "delivery",
            _ => "delivery"
        };

        var lines = new List<StorefrontChannelOrderLine>();
        if (payload.TryGetProperty("items", out var items)
            && items.ValueKind == JsonValueKind.Array)
        {
            foreach (var item in items.EnumerateArray())
                AddBoltItemLines(item, lines);
        }
        if (lines.Count == 0)
        {
            error = "The Bolt Food order contains no mapped product lines.";
            return false;
        }

        var customerName = GetNestedJsonString(payload, "customer", "partial_name");
        if (string.IsNullOrWhiteSpace(customerName))
            customerName = string.Join(" ",
                GetNestedJsonString(payload, "customer", "first_name") ?? "",
                GetNestedJsonString(payload, "customer", "last_name") ?? "").Trim();
        var customerPhone = GetNestedJsonString(payload, "customer", "phone");
        if (string.IsNullOrWhiteSpace(customerPhone))
            customerPhone = GetNestedJsonString(payload, "customer", "partial_phone");

        string? deliveryStreet = null;
        string? deliveryCity = null;
        string? deliveryRegion = null;
        string? deliveryPostalCode = null;
        string? deliveryCountry = null;
        string? deliveryNotes = null;
        if (payload.TryGetProperty("customer", out var customer)
            && customer.TryGetProperty("address_info", out var address))
        {
            deliveryStreet = GetJsonString(address, "address");
            if (address.TryGetProperty("apartment", out var apartment)
                && apartment.ValueKind == JsonValueKind.String
                && !string.IsNullOrWhiteSpace(apartment.GetString()))
                deliveryStreet = string.IsNullOrWhiteSpace(deliveryStreet)
                    ? apartment.GetString()
                    : $"{deliveryStreet}, Apt {apartment.GetString()}";
            deliveryCity = GetJsonString(address, "city");
            deliveryPostalCode = GetJsonString(address, "postal_code");
            deliveryCountry = GetJsonString(address, "country");
            deliveryNotes = GetJsonString(address, "note_for_courier");
        }

        var itemNote = GetJsonString(payload, "user_note");
        order = new StorefrontChannelOrderWebhook(
            externalOrderId,
            currency.Trim().ToUpperInvariant(),
            fulfillmentType,
            lines,
            CustomerName: string.IsNullOrWhiteSpace(customerName) ? null : customerName,
            CustomerPhone: string.IsNullOrWhiteSpace(customerPhone) ? null : customerPhone,
            DeliveryStreet: deliveryStreet,
            DeliveryCity: deliveryCity,
            DeliveryRegion: deliveryRegion,
            DeliveryPostalCode: deliveryPostalCode,
            DeliveryCountry: deliveryCountry,
            DeliveryNotes: deliveryNotes ?? itemNote);
        return true;
    }

    private static void AddBoltItemLines(JsonElement item, ICollection<StorefrontChannelOrderLine> lines)
    {
        var name = GetJsonString(item, "name");
        var sku = GetJsonString(item, "sku");
        var remoteProductId = !string.IsNullOrWhiteSpace(sku) ? sku : name;
        var quantity = GetJsonPositiveQuantity(item, "qty");
        var unitPrice = GetJsonPrice(item, "unit_item_price");
        var itemNote = GetJsonString(item, "user_note");
        if (!string.IsNullOrWhiteSpace(remoteProductId) && quantity > 0)
            lines.Add(new StorefrontChannelOrderLine(remoteProductId.Trim(), quantity, unitPrice, itemNote));

        if (item.TryGetProperty("options", out var options)
            && options.ValueKind == JsonValueKind.Array)
        {
            foreach (var option in options.EnumerateArray())
            {
                var optionName = GetJsonString(option, "name");
                var optionSku = GetJsonString(option, "sku");
                var optionRemoteProductId = !string.IsNullOrWhiteSpace(optionSku) ? optionSku : optionName;
                var optionQuantity = GetJsonPositiveQuantity(option, "qty");
                var optionPrice = GetJsonPrice(option, "unit_item_price");
                if (!string.IsNullOrWhiteSpace(optionRemoteProductId) && optionQuantity > 0)
                    lines.Add(new StorefrontChannelOrderLine(
                        optionRemoteProductId.Trim(), optionQuantity, optionPrice, null));
            }
        }
    }

    private static int GetJsonPositiveQuantity(JsonElement element, string propertyName)
    {
        if (!element.TryGetProperty(propertyName, out var value))
            return 0;
        if (value.ValueKind == JsonValueKind.Number)
        {
            if (value.TryGetInt32(out var parsed))
                return parsed;
            if (value.TryGetDecimal(out var decimalValue))
                return (int)Math.Max(1, Math.Round(decimalValue, MidpointRounding.AwayFromZero));
        }
        return 0;
    }

    private static decimal GetJsonPrice(JsonElement element, string propertyName)
    {
        if (!element.TryGetProperty(propertyName, out var price)
            || price.ValueKind != JsonValueKind.Object
            || !price.TryGetProperty("value", out var value))
            return 0m;
        return value.ValueKind == JsonValueKind.Number && value.TryGetDecimal(out var decimalValue)
            ? decimalValue
            : 0m;
    }

    private static string? GetNestedJsonString(JsonElement element, string parent, string property)
    {
        if (!element.TryGetProperty(parent, out var nested) || nested.ValueKind != JsonValueKind.Object)
            return null;
        return GetJsonString(nested, property);
    }

    private static string? GetJsonString(JsonElement element, string property)
    {
        return element.TryGetProperty(property, out var value)
            && value.ValueKind == JsonValueKind.String
                ? value.GetString()
                : null;
    }

    private static bool TryParseWhatsAppOrder(
        StorefrontChannelConnection connection,
        JsonElement message,
        out StorefrontChannelOrderWebhook? order)
    {
        order = null;
        if (!message.TryGetProperty("id", out var messageIdElement)
            || messageIdElement.ValueKind != JsonValueKind.String
            || !message.TryGetProperty("from", out var fromElement)
            || fromElement.ValueKind != JsonValueKind.String
            || !message.TryGetProperty("order", out var orderElement))
            return false;

        if (!orderElement.TryGetProperty("product_items", out var productItems)
            || productItems.ValueKind != JsonValueKind.Array)
            return false;

        var lines = new List<StorefrontChannelOrderLine>();
        string currency = "GHS";
        foreach (var item in productItems.EnumerateArray())
        {
            if (!item.TryGetProperty("product_retailer_id", out var retailerElement)
                || retailerElement.ValueKind != JsonValueKind.String)
                continue;
            var quantity = item.TryGetProperty("quantity", out var quantityElement)
                && quantityElement.TryGetInt32(out var parsedQuantity)
                    ? parsedQuantity
                    : 0;
            var price = item.TryGetProperty("item_price", out var priceElement)
                && decimal.TryParse(priceElement.ToString(), out var parsedPrice)
                    ? parsedPrice
                    : 0m;
            if (item.TryGetProperty("currency", out var currencyElement)
                && currencyElement.ValueKind == JsonValueKind.String)
                currency = currencyElement.GetString() ?? currency;
            if (!string.IsNullOrWhiteSpace(retailerElement.GetString()) && quantity > 0)
            {
                lines.Add(new StorefrontChannelOrderLine(
                    retailerElement.GetString()!,
                    quantity,
                    price,
                    null));
            }
        }
        if (lines.Count == 0)
            return false;

        order = new StorefrontChannelOrderWebhook(
            messageIdElement.GetString()!,
            currency,
            "pickup",
            lines,
            CustomerPhone: fromElement.GetString());
        return true;
    }

    private static bool IsValidOrder(StorefrontChannelOrderWebhook? order, out string? error)
    {
        error = null;
        if (order is null)
        {
            error = "A normalized order payload is required.";
            return false;
        }
        if (string.IsNullOrWhiteSpace(order.ExternalOrderId) || order.ExternalOrderId.Trim().Length > 200)
        {
            error = "A valid external order ID is required.";
            return false;
        }
        if (string.IsNullOrWhiteSpace(order.CurrencyCode)
            || order.CurrencyCode.Trim().Length != 3
            || !order.CurrencyCode.Trim().All(char.IsAsciiLetter))
        {
            error = "A three-letter currency code is required.";
            return false;
        }
        if (order.Lines is null || order.Lines.Count is 0 or > 100)
        {
            error = "An order must contain between 1 and 100 lines.";
            return false;
        }
        if (!string.Equals(order.FulfillmentType, "delivery", StringComparison.OrdinalIgnoreCase)
            && !string.Equals(order.FulfillmentType, "pickup", StringComparison.OrdinalIgnoreCase))
        {
            error = "Fulfillment type must be delivery or pickup.";
            return false;
        }
        if (order.Lines.Any(line => string.IsNullOrWhiteSpace(line.RemoteProductId)
            || line.RemoteProductId.Length > 200
            || line.Quantity is < 1 or > 1000
            || line.UnitPrice < 0))
        {
            error = "Order lines contain an invalid product ID, quantity, or unit price.";
            return false;
        }
        if (string.Equals(order.FulfillmentType, "delivery", StringComparison.OrdinalIgnoreCase)
            && string.IsNullOrWhiteSpace(order.DeliveryStreet))
        {
            error = "Delivery orders require a delivery street address.";
            return false;
        }

        return true;
    }

    private static bool SecretMatches(string? providedSecret, string? storedHash)
    {
        if (string.IsNullOrWhiteSpace(providedSecret) || string.IsNullOrWhiteSpace(storedHash))
            return false;

        byte[] expected;
        try
        {
            expected = Convert.FromHexString(storedHash);
        }
        catch (FormatException)
        {
            return false;
        }
        var actual = SHA256.HashData(Encoding.UTF8.GetBytes(providedSecret));
        return expected.Length == actual.Length && CryptographicOperations.FixedTimeEquals(expected, actual);
    }

    private sealed record WhatsAppWebhookCredentials(string? VerifyToken, string? AppSecret);
}
