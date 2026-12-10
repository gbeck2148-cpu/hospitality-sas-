using System.Net.Http.Json;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using HospitalitySaaS.Application.Ordering;
using HospitalitySaaS.Application.PlatformAdmin;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Outbox;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Api.Storefront;

public sealed record StorefrontChannelConnectionDto(
    Guid Id, Guid VenueId, string Provider, string ProviderName, string ExternalAccountId,
    bool IsActive, DateTimeOffset CreatedAt, DateTimeOffset UpdatedAt);

public sealed record StorefrontChannelProviderDto(
    string Provider, string Name, bool EndpointConfigured, string? ConfigurationMessage,
    StorefrontChannelConnectionDto? Connection);

public sealed record StorefrontChannelReviewDto(
    Guid Id, Guid ConnectionId, Guid VenueId, string Provider, string ProviderName,
    Guid MenuItemId, string Operation, string SnapshotJson, string Status, string? LastError,
    DateTimeOffset CreatedAt, DateTimeOffset? ReviewedAt, DateTimeOffset? SyncedAt);

public sealed record StorefrontChannelInboundOrderDto(
    Guid Id, Guid ConnectionId, Guid VenueId, string Provider, string ExternalOrderId,
    string Status, Guid? LocalOrderId, string? LastError, DateTimeOffset CreatedAt, DateTimeOffset? ProcessedAt);

public sealed record ConfigureStorefrontChannelRequest(
    Guid VenueId, string Provider, string ExternalAccountId, string AccessToken,
    string? WhatsAppBusinessAccountId = null, string? CatalogId = null,
    string? WhatsAppVerifyToken = null, string? WhatsAppAppSecret = null,
    string? JumiaClientId = null, long? JumiaBrandCode = null, string? JumiaBrandName = null,
    long? JumiaCategoryCode = null, string? JumiaCategoryName = null,
    string? JumiaBusinessClientCodes = null,
    string? BoltIntegratorId = null, long? BoltRegionId = null);

public sealed record StorefrontMenuItemSnapshot(
    Guid Id, Guid VenueId, string Name, string? Description, string? Category,
    decimal Price, string? CurrencyCode, bool IsAvailable, bool IsActive, string? ImageUrl, string? Sku = null);

public sealed record StorefrontChannelOrderLine(
    string RemoteProductId, int Quantity, decimal UnitPrice, string? Notes = null);

public sealed record StorefrontChannelOrderWebhook(
    string ExternalOrderId,
    string CurrencyCode,
    string FulfillmentType,
    List<StorefrontChannelOrderLine> Lines,
    string? CustomerName = null,
    string? CustomerPhone = null,
    string? DeliveryStreet = null,
    string? DeliveryCity = null,
    string? DeliveryRegion = null,
    string? DeliveryPostalCode = null,
    string? DeliveryCountry = null,
    string? DeliveryNotes = null);

public sealed class StorefrontChannelSyncService
{
    public const string CatalogApprovedEvent = "StorefrontChannel.CatalogChangeApproved";
    public const string InboundOrderReceivedEvent = "StorefrontChannel.InboundOrderReceived";

    private static readonly (string Key, string Name)[] Providers =
    [
        ("meta", "Meta Shops (Facebook / Instagram)"),
        ("whatsapp", "WhatsApp Business"),
        ("jumia", "Jumia Eats"),
        ("bolt_food", "Bolt Food"),
        ("uber_eats", "Uber Eats")
    ];

    private readonly AppDbContext _db;
    private readonly PlatformModuleBillingService _billing;
    private readonly IDataProtectionProvider _dataProtection;
    private readonly IHttpClientFactory _httpClientFactory;
    private readonly IConfiguration _configuration;
    private readonly ITenantContext _tenantContext;
    private readonly OrderService _orderService;
    private readonly UberEatsApiClient? _uberEatsApiClient;

    public StorefrontChannelSyncService(
        AppDbContext db,
        PlatformModuleBillingService billing,
        IDataProtectionProvider dataProtection,
        IHttpClientFactory httpClientFactory,
        IConfiguration configuration,
        ITenantContext tenantContext,
        OrderService orderService,
        UberEatsApiClient? uberEatsApiClient = null)
    {
        _db = db;
        _billing = billing;
        _dataProtection = dataProtection;
        _httpClientFactory = httpClientFactory;
        _configuration = configuration;
        _tenantContext = tenantContext;
        _orderService = orderService;
        _uberEatsApiClient = uberEatsApiClient;
    }

    public async Task<IReadOnlyList<StorefrontChannelProviderDto>> GetChannelsAsync(Guid? venueId, CancellationToken ct)
    {
        var connections = await _db.StorefrontChannelConnections.AsNoTracking()
            .Where(connection => connection.IsActive && (venueId == null || connection.VenueId == venueId))
            .ToListAsync(ct);
        var connectionsByProvider = connections
            .GroupBy(connection => connection.Provider, StringComparer.Ordinal)
            .ToDictionary(group => group.Key, group => group.OrderByDescending(item => item.UpdatedAt).First(), StringComparer.Ordinal);

        return Providers.Select(provider =>
        {
            connectionsByProvider.TryGetValue(provider.Key, out var connection);
            string? message;
            var endpointConfigured = provider.Key == "uber_eats"
                ? IsUberEatsOAuthConfigured(out message)
                : provider.Key == "whatsapp"
                    ? IsWhatsAppConfigured(out message)
                    : TryGetProviderOptions(provider.Key, out _, out message);
            return new StorefrontChannelProviderDto(
                provider.Key,
                provider.Name,
                endpointConfigured,
                message,
                connection is null ? null : ToDto(connection, provider.Name));
        }).ToArray();
    }

    public async Task<(StorefrontChannelConnectionDto? Connection, string? Error)> ConfigureAsync(
        ConfigureStorefrontChannelRequest request, CancellationToken ct)
    {
        var tenantId = _tenantContext.TenantId;
        if (tenantId is null)
            return (null, "No tenant resolved for this request.");

        var provider = Providers.FirstOrDefault(item =>
            string.Equals(item.Key, request.Provider, StringComparison.Ordinal));
        if (provider.Key is null)
            return (null, "Unsupported sales channel.");
        var isUberEats = provider.Key == "uber_eats";
        if (string.IsNullOrWhiteSpace(request.ExternalAccountId) || request.ExternalAccountId.Length > 200)
            return (null, "A valid external account or shop ID is required.");
        var accessToken = request.AccessToken?.Trim() ?? "";
        if (accessToken.Length > 8192)
            return (null, "The channel access token is too long.");
        if (!await _db.Venues.AnyAsync(venue => venue.Id == request.VenueId, ct))
            return (null, "The selected venue was not found.");

        var normalizedAccountId = request.ExternalAccountId.Trim();
        var normalizedProvider = provider.Key;
        var connection = await _db.StorefrontChannelConnections.FirstOrDefaultAsync(
            item => item.VenueId == request.VenueId && item.Provider == normalizedProvider, ct);
        var needsInitialReview = connection is null || !connection.IsActive;
        if (!isUberEats
            && (connection is null || string.IsNullOrEmpty(connection.ProtectedAccessToken))
            && accessToken.Length == 0)
            return (null, "A channel access token is required when connecting or reconnecting.");
        if (connection is not null
            && connection.IsActive
            && !string.Equals(connection.ExternalAccountId, normalizedAccountId, StringComparison.Ordinal))
            return (null, "Disconnect the existing account before connecting a different account.");
        if (connection is not null && !connection.IsActive
            && !string.Equals(connection.ExternalAccountId, normalizedAccountId, StringComparison.Ordinal))
        {
            var oldMappings = await _db.StorefrontChannelItemMappings
                .Where(mapping => mapping.ConnectionId == connection.Id)
                .ToListAsync(ct);
            _db.StorefrontChannelItemMappings.RemoveRange(oldMappings);
        }
        var now = DateTimeOffset.UtcNow;
        if (connection is null)
        {
            connection = new StorefrontChannelConnection
            {
                Id = Guid.NewGuid(),
                TenantId = tenantId.Value,
                VenueId = request.VenueId,
                Provider = normalizedProvider,
                CreatedAt = now
            };
            _db.StorefrontChannelConnections.Add(connection);
        }

        var metadata = ParseExternalMetadata(connection.ExternalMetadataJson);
        connection.ExternalAccountId = normalizedAccountId;
        if (provider.Key == "whatsapp")
        {
            SetMetadataString(metadata, "whatsappBusinessAccountId", request.WhatsAppBusinessAccountId);
            SetMetadataString(metadata, "catalogId", request.CatalogId);
            if (string.IsNullOrWhiteSpace(ReadMetadataString(metadata, "whatsappBusinessAccountId"))
                || string.IsNullOrWhiteSpace(ReadMetadataString(metadata, "catalogId")))
                return (null, "WhatsApp Business Account ID and Meta Catalog ID are required.");

            var currentCredentials = ReadProviderCredentials(connection);
            var verifyToken = string.IsNullOrWhiteSpace(request.WhatsAppVerifyToken)
                ? currentCredentials?.VerifyToken
                : request.WhatsAppVerifyToken!.Trim();
            var appSecret = string.IsNullOrWhiteSpace(request.WhatsAppAppSecret)
                ? currentCredentials?.AppSecret
                : request.WhatsAppAppSecret!.Trim();
            if (string.IsNullOrWhiteSpace(verifyToken) || string.IsNullOrWhiteSpace(appSecret))
                return (null, "WhatsApp webhook verify token and Meta app secret are required.");
            if (currentCredentials is null
                || !string.IsNullOrWhiteSpace(request.WhatsAppVerifyToken)
                || !string.IsNullOrWhiteSpace(request.WhatsAppAppSecret))
            {
                connection.ProtectedProviderCredentialsJson = ProtectProviderCredentials(
                    connection.TenantId,
                    connection.Provider,
                    JsonSerializer.Serialize(new ProviderSecretCredentials(verifyToken, appSecret)));
            }
        }
        if (provider.Key == "jumia")
        {
            var existingClientId = ReadProviderCredentials(connection)?.JumiaClientId
                ?? ReadLegacyJumiaClientId(connection);
            var jumiaClientId = string.IsNullOrWhiteSpace(request.JumiaClientId)
                ? existingClientId
                : request.JumiaClientId.Trim();
            SetMetadataString(metadata, "brandName", request.JumiaBrandName);
            SetMetadataString(metadata, "categoryName", request.JumiaCategoryName);
            SetMetadataString(metadata, "businessClientCodes", request.JumiaBusinessClientCodes);
            if (request.JumiaBrandCode is > 0) metadata["brandCode"] = request.JumiaBrandCode.Value;
            if (request.JumiaCategoryCode is > 0) metadata["categoryCode"] = request.JumiaCategoryCode.Value;
            if (request.JumiaBrandCode is <= 0 || request.JumiaCategoryCode is <= 0)
                return (null, "Jumia brand and category codes must be positive whole numbers.");
            if (string.IsNullOrWhiteSpace(jumiaClientId)
                || ReadMetadataLong(metadata, "brandCode") is null
                || string.IsNullOrWhiteSpace(ReadMetadataString(metadata, "brandName"))
                || ReadMetadataLong(metadata, "categoryCode") is null
                || string.IsNullOrWhiteSpace(ReadMetadataString(metadata, "categoryName")))
                return (null, "Enter the Jumia client ID, brand, and category details for this tenant.");
            connection.ProtectedProviderCredentialsJson = ProtectProviderCredentials(
                connection.TenantId,
                connection.Provider,
                JsonSerializer.Serialize(new ProviderSecretCredentials(JumiaClientId: jumiaClientId)));
            metadata.Remove("jumiaClientId");
        }
        if (provider.Key == "bolt_food")
        {
            SetMetadataString(metadata, "boltIntegratorId", request.BoltIntegratorId);
            if (request.BoltRegionId is > 0) metadata["boltRegionId"] = request.BoltRegionId.Value;
            if (request.BoltRegionId is <= 0)
                return (null, "The Bolt Stores Region ID must be a positive whole number.");
            if (string.IsNullOrWhiteSpace(ReadMetadataString(metadata, "boltIntegratorId"))
                || ReadMetadataLong(metadata, "boltRegionId") is null)
                return (null, "The Bolt Food Integrator ID and Stores Region ID are required.");
        }
        connection.ExternalMetadataJson = metadata.ToJsonString();
        if (accessToken.Length > 0)
            connection.ProtectedAccessToken = ProtectToken(tenantId.Value, normalizedProvider, accessToken);
        connection.IsActive = true;
        connection.UpdatedAt = now;
        await _db.SaveChangesAsync(ct);
        if (provider.Key == "whatsapp"
            && !string.IsNullOrWhiteSpace(_configuration["WhatsApp:ApiVersion"]))
        {
            var attachError = await AttachWhatsAppCatalogAsync(connection, ct);
            if (attachError is not null)
                return (null, attachError);
        }
        if (needsInitialReview)
        {
            await StageVenueCatalogAsync(connection, ct);
            await _db.SaveChangesAsync(ct);
        }

        return (ToDto(connection, provider.Name), null);
    }

    public Task<(StorefrontChannelConnectionDto? Connection, string? Error)> ConnectUberEatsStoreAsync(
        Guid venueId, string storeId, CancellationToken ct) =>
        ConfigureAsync(new ConfigureStorefrontChannelRequest(
            venueId, "uber_eats", storeId, "managed-by-uber-oauth"), ct);

    public async Task<bool> DisconnectAsync(Guid connectionId, CancellationToken ct)
    {
        var connection = await _db.StorefrontChannelConnections
            .FirstOrDefaultAsync(item => item.Id == connectionId, ct);
        if (connection is null) return false;
        connection.IsActive = false;
        connection.ProtectedAccessToken = "";
        connection.ProtectedProviderCredentialsJson = null;
        connection.WebhookSecretHash = null;
        connection.UpdatedAt = DateTimeOffset.UtcNow;
        var pendingReviews = await _db.StorefrontChannelChangeReviews
            .Where(review => review.ConnectionId == connectionId && review.Status == "pending_review")
            .ToListAsync(ct);
        _db.StorefrontChannelChangeReviews.RemoveRange(pendingReviews);
        await _db.SaveChangesAsync(ct);
        return true;
    }

    private bool IsWhatsAppConfigured(out string? error)
    {
        if (string.IsNullOrWhiteSpace(_configuration["WhatsApp:ApiVersion"]))
        {
            error = "Configure the shared WhatsApp Graph API version in Platform Admin before syncing WhatsApp Business.";
            return false;
        }

        error = null;
        return true;
    }

    public async Task<IReadOnlyList<StorefrontChannelReviewDto>> GetReviewsAsync(Guid? venueId, CancellationToken ct)
    {
        var staleBefore = DateTimeOffset.UtcNow.AddMinutes(-5);
        await _db.StorefrontChannelChangeReviews
            .Where(review => (review.Status == "syncing" || review.Status == "queued") && review.UpdatedAt < staleBefore)
            .ExecuteUpdateAsync(update => update
                .SetProperty(review => review.Status, "failed")
                .SetProperty(review => review.LastError, "Channel sync did not finish. Retry the update.")
                .SetProperty(review => review.UpdatedAt, DateTimeOffset.UtcNow), ct);

        var reviews = await (
            from review in _db.StorefrontChannelChangeReviews.AsNoTracking()
            join connection in _db.StorefrontChannelConnections.AsNoTracking()
                on new { review.TenantId, review.ConnectionId } equals new { connection.TenantId, ConnectionId = connection.Id }
            where venueId == null || connection.VenueId == venueId
            orderby review.CreatedAt descending
            select new { Review = review, connection.VenueId, connection.Provider })
            .Take(250)
            .ToListAsync(ct);

        var providerNames = Providers.ToDictionary(item => item.Key, item => item.Name, StringComparer.Ordinal);
        return reviews.Select(item => new StorefrontChannelReviewDto(
            item.Review.Id,
            item.Review.ConnectionId,
            item.VenueId,
            item.Provider,
            providerNames.GetValueOrDefault(item.Provider, item.Provider),
            item.Review.MenuItemId,
            item.Review.Operation,
            item.Review.SnapshotJson,
            item.Review.Status,
            item.Review.LastError,
            item.Review.CreatedAt,
            item.Review.ReviewedAt,
            item.Review.SyncedAt)).ToArray();
    }

    public async Task<(bool Found, bool Success, string? Error)> ApproveAsync(Guid reviewId, CancellationToken ct) =>
        await QueueReviewAsync(reviewId, "pending_review", ct);

    public async Task<(bool Found, bool Success, string? Error)> RetryAsync(Guid reviewId, CancellationToken ct) =>
        await QueueReviewAsync(reviewId, "failed", ct);

    public async Task<(bool Found, bool Success, string? Error)> ProcessQueuedReviewAsync(Guid reviewId, CancellationToken ct) =>
        await RunSyncAsync(reviewId, "queued", ct);

    private async Task<(bool Found, bool Success, string? Error)> QueueReviewAsync(
        Guid reviewId, string expectedStatus, CancellationToken ct)
    {
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var now = DateTimeOffset.UtcNow;
        var changed = await _db.StorefrontChannelChangeReviews
            .Where(review => review.Id == reviewId && review.Status == expectedStatus)
            .ExecuteUpdateAsync(update => update
                .SetProperty(review => review.Status, "queued")
                .SetProperty(review => review.LastError, (string?)null)
                .SetProperty(review => review.ReviewedAt, now)
                .SetProperty(review => review.UpdatedAt, now), ct);
        if (changed != 1)
        {
            await transaction.RollbackAsync(ct);
            return (false, false, "This change is no longer available for that action.");
        }

        var review = await _db.StorefrontChannelChangeReviews.FirstAsync(item => item.Id == reviewId, ct);
        _db.PublishOutboxEvent(review.TenantId, CatalogApprovedEvent, new { ReviewId = review.Id });
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return (true, true, null);
    }

    public async Task<(string? Secret, string? Error)> RotateWebhookSecretAsync(Guid connectionId, CancellationToken ct)
    {
        var connection = await _db.StorefrontChannelConnections
            .FirstOrDefaultAsync(item => item.Id == connectionId && item.IsActive, ct);
        if (connection is null)
            return (null, "The active channel connection was not found.");

        var secret = Convert.ToBase64String(RandomNumberGenerator.GetBytes(32))
            .TrimEnd('=').Replace('+', '-').Replace('/', '_');
        connection.WebhookSecretHash = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(secret)));
        connection.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        return (secret, null);
    }

    public async Task<(bool Success, string? Error, JsonElement? Response)> SendWhatsAppCatalogMessageAsync(
        Guid connectionId,
        string recipient,
        IReadOnlyCollection<Guid> menuItemIds,
        CancellationToken ct)
    {
        var connection = await _db.StorefrontChannelConnections
            .FirstOrDefaultAsync(item =>
                item.Id == connectionId
                && item.IsActive
                && item.Provider == "whatsapp", ct);
        if (connection is null)
            return (false, "The active WhatsApp channel connection was not found.", null);
        if (string.IsNullOrWhiteSpace(recipient))
            return (false, "A WhatsApp recipient phone number is required.", null);
        if (menuItemIds.Count is 0 or > 30)
            return (false, "A WhatsApp catalog message requires between 1 and 30 products.", null);

        using var metadata = JsonDocument.Parse(connection.ExternalMetadataJson);
        var catalogId = metadata.RootElement.TryGetProperty("catalogId", out var catalogElement)
            && catalogElement.ValueKind == JsonValueKind.String
                ? catalogElement.GetString()
                : null;
        if (string.IsNullOrWhiteSpace(catalogId))
            return (false, "The WhatsApp connection does not contain a catalog ID.", null);

        var mappings = await _db.StorefrontChannelItemMappings.AsNoTracking()
            .Where(item => item.ConnectionId == connection.Id && menuItemIds.Contains(item.MenuItemId))
            .Select(item => item.RemoteProductId)
            .Distinct()
            .Take(30)
            .ToListAsync(ct);
        if (mappings.Count == 0)
            return (false, "Approve at least one catalog change before sending products to WhatsApp.", null);

        var apiVersion = _configuration["WhatsApp:ApiVersion"]?.Trim() ?? "v25.0";
        var phoneNumberId = Uri.EscapeDataString(connection.ExternalAccountId.Trim());
        var endpoint = $"https://graph.facebook.com/{Uri.EscapeDataString(apiVersion)}/{phoneNumberId}/messages";
        var payload = new
        {
            messaging_product = "whatsapp",
            recipient_type = "individual",
            to = recipient.Trim(),
            type = "interactive",
            interactive = new
            {
                type = "product_list",
                header = new { type = "text", text = "View our catalog" },
                body = new { text = "Choose a menu item to add to your order." },
                action = new
                {
                    catalog_id = catalogId,
                    sections = new[]
                    {
                        new
                        {
                            title = "Menu",
                            product_retailer_ids = mappings
                        }
                    }
                }
            }
        };

        using var request = new HttpRequestMessage(HttpMethod.Post, endpoint)
        {
            Content = JsonContent.Create(payload)
        };
        var accessToken = UnprotectToken(connection.TenantId, connection.Provider, connection.ProtectedAccessToken);
        request.Headers.TryAddWithoutValidation("Authorization", $"Bearer {accessToken}");
        using var response = await _httpClientFactory.CreateClient("storefront-channel-sync")
            .SendAsync(request, HttpCompletionOption.ResponseHeadersRead, ct);
        var body = await response.Content.ReadAsStringAsync(ct);
        if (!response.IsSuccessStatusCode)
        {
            var graphError = ReadMetaGraphError(body);
            return (false, string.IsNullOrWhiteSpace(graphError)
                ? $"WhatsApp returned HTTP {(int)response.StatusCode}."
                : $"WhatsApp returned HTTP {(int)response.StatusCode}: {graphError}", null);
        }

        using var document = JsonDocument.Parse(body);
        return (true, null, document.RootElement.Clone());
    }

    public async Task<JsonElement?> GetMetaBatchStatusAsync(
        Guid connectionId,
        string handle,
        bool loadInvalidRequestIds,
        CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(handle))
            return null;

        var connection = await _db.StorefrontChannelConnections
            .FirstOrDefaultAsync(item =>
                item.Id == connectionId
                && item.IsActive
                && item.Provider == "meta", ct);
        if (connection is null)
            return null;

        var apiVersion = _configuration["StorefrontChannels:Providers:meta:ApiVersion"]?.Trim();
        if (string.IsNullOrWhiteSpace(apiVersion))
            apiVersion = "v25.0";

        var catalogId = Uri.EscapeDataString(connection.ExternalAccountId.Trim());
        var accessToken = Uri.EscapeDataString(
            UnprotectToken(connection.TenantId, connection.Provider, connection.ProtectedAccessToken));
        var fields = "handle,status,warnings,errors_total_count,ids_of_invalid_requests";
        var endpoint = $"https://graph.facebook.com/{Uri.EscapeDataString(apiVersion)}/{catalogId}/check_batch_request_status"
            + $"?handle={Uri.EscapeDataString(handle.Trim())}"
            + $"&load_ids_of_invalid_requests={loadInvalidRequestIds.ToString().ToLowerInvariant()}"
            + $"&fields={Uri.EscapeDataString(fields)}"
            + $"&access_token={accessToken}";

        using var response = await _httpClientFactory.CreateClient("storefront-channel-sync")
            .GetAsync(endpoint, HttpCompletionOption.ResponseHeadersRead, ct);
        var body = await response.Content.ReadAsStringAsync(ct);
        if (!response.IsSuccessStatusCode)
            throw new HttpRequestException(
                string.IsNullOrWhiteSpace(ReadMetaGraphError(body))
                    ? $"Meta returned HTTP {(int)response.StatusCode} ({response.StatusCode})."
                    : $"Meta returned HTTP {(int)response.StatusCode}: {ReadMetaGraphError(body)}");

        using var document = JsonDocument.Parse(body);
        return document.RootElement.Clone();
    }

    public async Task<bool> RejectAsync(Guid reviewId, CancellationToken ct)
    {
        var changed = await _db.StorefrontChannelChangeReviews
            .Where(review => review.Id == reviewId && review.Status == "pending_review")
            .ExecuteUpdateAsync(update => update
                .SetProperty(review => review.Status, "rejected")
                .SetProperty(review => review.ReviewedAt, DateTimeOffset.UtcNow)
                .SetProperty(review => review.UpdatedAt, DateTimeOffset.UtcNow), ct);
        return changed == 1;
    }

    public async Task<IReadOnlyList<StorefrontChannelInboundOrderDto>> GetInboundOrdersAsync(
        Guid? venueId, CancellationToken ct)
    {
        var staleBefore = DateTimeOffset.UtcNow.AddMinutes(-5);
        await _db.StorefrontChannelInboundOrders
            .Where(order => order.Status == "processing" && order.UpdatedAt < staleBefore)
            .ExecuteUpdateAsync(update => update
                .SetProperty(order => order.Status, "failed")
                .SetProperty(order => order.LastError, "Order import did not finish. Retry the import.")
                .SetProperty(order => order.UpdatedAt, DateTimeOffset.UtcNow), ct);

        var orders = await (
            from order in _db.StorefrontChannelInboundOrders.AsNoTracking()
            join connection in _db.StorefrontChannelConnections.AsNoTracking()
                on new { order.TenantId, order.ConnectionId } equals new { connection.TenantId, ConnectionId = connection.Id }
            where venueId == null || connection.VenueId == venueId
            orderby order.CreatedAt descending
            select new { Order = order, connection.VenueId, connection.Provider })
            .Take(250)
            .ToListAsync(ct);

        return orders.Select(item => new StorefrontChannelInboundOrderDto(
            item.Order.Id,
            item.Order.ConnectionId,
            item.VenueId,
            item.Provider,
            item.Order.ExternalOrderId,
            item.Order.Status,
            item.Order.LocalOrderId,
            item.Order.LastError,
            item.Order.CreatedAt,
            item.Order.ProcessedAt)).ToArray();
    }

    public async Task<bool> RetryInboundOrderAsync(Guid receiptId, CancellationToken ct)
    {
        await using var transaction = await _db.Database.BeginTransactionAsync(ct);
        var changed = await _db.StorefrontChannelInboundOrders
            .Where(order => order.Id == receiptId && order.Status == "failed")
            .ExecuteUpdateAsync(update => update
                .SetProperty(order => order.Status, "received")
                .SetProperty(order => order.LastError, (string?)null)
                .SetProperty(order => order.UpdatedAt, DateTimeOffset.UtcNow), ct);
        if (changed != 1)
        {
            await transaction.RollbackAsync(ct);
            return false;
        }

        var receipt = await _db.StorefrontChannelInboundOrders.FirstAsync(order => order.Id == receiptId, ct);
        _db.PublishOutboxEvent(receipt.TenantId, InboundOrderReceivedEvent, new { ReceiptId = receipt.Id });
        await _db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return true;
    }

    public async Task ProcessInboundOrderAsync(Guid receiptId, CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            throw new InvalidOperationException("No tenant resolved for the channel order event.");

        var receipt = await _db.StorefrontChannelInboundOrders
            .FirstOrDefaultAsync(order => order.Id == receiptId && order.TenantId == tenantId, ct);
        if (receipt is null
            || receipt.Status == "imported"
            || (receipt.Status == "failed" && receipt.LocalOrderId is null))
            return;

        receipt.Status = "processing";
        receipt.LastError = null;
        receipt.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);

        var connection = await _db.StorefrontChannelConnections
            .FirstOrDefaultAsync(item => item.Id == receipt.ConnectionId && item.IsActive, ct);
        if (connection is null)
        {
            await FailInboundOrderAsync(receipt, "The sales channel connection is no longer active.", ct);
            return;
        }

        if (connection.Provider == "uber_eats" && receipt.LocalOrderId is Guid existingOrderId)
        {
            var accepted = await AcceptUberEatsOrderAsync(receipt.ExternalOrderId, ct);
            if (!accepted)
            {
                await FailInboundOrderAsync(receipt, "The local order exists, but Uber Eats did not confirm acceptance. Retry the channel order.", ct);
                return;
            }
            receipt.Status = "imported";
            receipt.LastError = null;
            receipt.ProcessedAt = DateTimeOffset.UtcNow;
            receipt.UpdatedAt = receipt.ProcessedAt.Value;
            await _db.SaveChangesAsync(ct);
            return;
        }

        var venueCurrency = await _db.Venues.AsNoTracking()
            .Where(venue => venue.Id == connection.VenueId)
            .Select(venue => venue.CurrencyCode)
            .FirstOrDefaultAsync(ct);
        StorefrontChannelOrderWebhook? order;
        try
        {
            if (connection.Provider == "uber_eats")
            {
                var reference = JsonSerializer.Deserialize<UberEatsOrderReference>(receipt.PayloadJson);
                if (reference is null || string.IsNullOrWhiteSpace(reference.ResourceHref))
                {
                    await FailInboundOrderAsync(receipt, "The Uber Eats order reference is invalid.", ct);
                    return;
                }
                if (_uberEatsApiClient is null)
                {
                    await FailInboundOrderAsync(receipt, "Uber Eats API client is unavailable.", ct);
                    return;
                }
                var orderJson = await _uberEatsApiClient.GetOrderJsonAsync(reference.ResourceHref, ct);
                order = StorefrontChannelWebhookService.ParseUberOrder(
                    orderJson, receipt.ExternalOrderId, venueCurrency);
            }
            else
            {
                order = JsonSerializer.Deserialize<StorefrontChannelOrderWebhook>(receipt.PayloadJson);
            }
        }
        catch (JsonException)
        {
            await FailInboundOrderAsync(receipt, "The channel order payload is invalid.", ct);
            return;
        }
        catch (InvalidOperationException) when (connection.Provider == "uber_eats")
        {
            await FailInboundOrderAsync(receipt, "Uber Eats order details are invalid.", ct);
            return;
        }

        if (order is null)
        {
            await FailInboundOrderAsync(receipt, "The channel order payload is invalid.", ct);
            return;
        }

        if (!string.Equals(venueCurrency, order.CurrencyCode, StringComparison.OrdinalIgnoreCase))
        {
            await FailInboundOrderAsync(receipt, "The order currency does not match the venue currency.", ct);
            return;
        }

        var remoteProductIds = order.Lines.Select(line => line.RemoteProductId).Distinct().ToList();
        var mappings = await _db.StorefrontChannelItemMappings.AsNoTracking()
            .Where(mapping => mapping.ConnectionId == connection.Id && remoteProductIds.Contains(mapping.RemoteProductId))
            .ToDictionaryAsync(mapping => mapping.RemoteProductId, mapping => mapping.MenuItemId, ct);
        if (order.Lines.Any(line => !mappings.ContainsKey(line.RemoteProductId)))
        {
            await FailInboundOrderAsync(receipt, "One or more external products are not mapped to this venue's catalog.", ct);
            return;
        }

        var menuItemIds = order.Lines.Select(line => mappings[line.RemoteProductId]).Distinct().ToList();
        var menuItems = await _db.MenuItems.AsNoTracking()
            .Where(item => menuItemIds.Contains(item.Id) && item.VenueId == connection.VenueId)
            .ToDictionaryAsync(item => item.Id, ct);
        foreach (var line in order.Lines)
        {
            if (!menuItems.TryGetValue(mappings[line.RemoteProductId], out var menuItem))
            {
                await FailInboundOrderAsync(receipt, "A mapped product no longer belongs to this venue.", ct);
                return;
            }
            if (decimal.Round(line.UnitPrice, 2) != decimal.Round(menuItem.Price, 2))
            {
                await FailInboundOrderAsync(receipt, $"The channel price for '{menuItem.Name}' differs from the local catalog; review required.", ct);
                return;
            }
        }

        var fulfillmentType = string.Equals(order.FulfillmentType, "delivery", StringComparison.OrdinalIgnoreCase)
            ? FulfillmentType.Delivery
            : FulfillmentType.Pickup;
        var result = await _orderService.PlaceOrderAsync(new PlaceOrderRequest(
            connection.VenueId,
            fulfillmentType,
            OrderChannel.Online,
            order.Lines.Select(line => new OrderLineRequest(mappings[line.RemoteProductId], line.Quantity, line.Notes)).ToList(),
            CustomerName: order.CustomerName,
            CustomerPhone: order.CustomerPhone,
            DeliveryAddress: fulfillmentType == FulfillmentType.Delivery
                ? new DeliveryAddressRequest(order.DeliveryStreet!, order.DeliveryCity, order.DeliveryRegion,
                    order.DeliveryPostalCode, order.DeliveryCountry, order.DeliveryNotes)
                : null,
            ExternalChannel: connection.Provider,
            ExternalOrderId: receipt.ExternalOrderId), ct);

        if (!result.Success || result.OrderId is null)
        {
            await FailInboundOrderAsync(receipt, result.Error ?? "The order could not be imported.", ct);
            return;
        }

        receipt.LocalOrderId = result.OrderId;
        await _db.SaveChangesAsync(ct);
        if (connection.Provider == "uber_eats" && !await AcceptUberEatsOrderAsync(receipt.ExternalOrderId, ct))
        {
            await FailInboundOrderAsync(receipt,
                "The local order was created, but Uber Eats did not confirm acceptance. Retry the channel order.", ct);
            return;
        }

        receipt.Status = "imported";
        receipt.LastError = null;
        receipt.ProcessedAt = DateTimeOffset.UtcNow;
        receipt.UpdatedAt = receipt.ProcessedAt.Value;
        await _db.SaveChangesAsync(ct);
    }

    private async Task<bool> AcceptUberEatsOrderAsync(string externalOrderId, CancellationToken ct)
    {
        if (_uberEatsApiClient is null) return false;
        var uri = _uberEatsApiClient.BuildApiUri(
            $"/v1/eats/orders/{Uri.EscapeDataString(externalOrderId)}/accept_pos_order");
        using var request = new HttpRequestMessage(HttpMethod.Post, uri);
        using var response = await _uberEatsApiClient.SendAsync(request, ct);
        return response.IsSuccessStatusCode;
    }

    private async Task FailInboundOrderAsync(
        StorefrontChannelInboundOrder receipt, string error, CancellationToken ct)
    {
        receipt.Status = "failed";
        receipt.LastError = error;
        receipt.ProcessedAt = DateTimeOffset.UtcNow;
        receipt.UpdatedAt = receipt.ProcessedAt.Value;
        await _db.SaveChangesAsync(ct);
    }

    public async Task StageMenuItemChangeAsync(MenuItem item, string operation, CancellationToken ct)
    {
        await StageMenuItemsChangeAsync([item], operation, ct);
    }

    public async Task StageMenuItemsChangeAsync(
        IReadOnlyCollection<MenuItem> items, string operation, CancellationToken ct)
    {
        if (items.Count == 0
            || _tenantContext.TenantId is not Guid tenantId
            || !await _billing.HasModuleAccessAsync(tenantId, "storefront_channel_sync", ct))
            return;

        var venueIds = items.Select(item => item.VenueId).Distinct().ToList();
        var connections = await _db.StorefrontChannelConnections
            .Where(connection => venueIds.Contains(connection.VenueId) && connection.IsActive)
            .ToListAsync(ct);
        var snapshots = await CreateSnapshotsAsync(items, ct);
        foreach (var item in items)
        {
            foreach (var connection in connections.Where(connection => connection.VenueId == item.VenueId))
                await StageChangeAsync(connection, item, snapshots[item.Id], operation, ct);
        }
    }

    private async Task StageVenueCatalogAsync(StorefrontChannelConnection connection, CancellationToken ct)
    {
        var items = await _db.MenuItems.AsNoTracking()
            .Where(item => item.VenueId == connection.VenueId && item.IsActive)
            .ToListAsync(ct);
        var snapshots = await CreateSnapshotsAsync(items, ct);
        foreach (var item in items)
            await StageChangeAsync(connection, item, snapshots[item.Id], "upsert", ct);
    }

    private async Task StageChangeAsync(
        StorefrontChannelConnection connection,
        MenuItem item,
        StorefrontMenuItemSnapshot snapshot,
        string operation,
        CancellationToken ct)
    {
        var now = DateTimeOffset.UtcNow;
        var review = await _db.StorefrontChannelChangeReviews.FirstOrDefaultAsync(
            entry => entry.ConnectionId == connection.Id
                && entry.MenuItemId == item.Id
                && entry.Status == "pending_review", ct);
        if (review is null)
        {
            review = new StorefrontChannelChangeReview
            {
                Id = Guid.NewGuid(),
                TenantId = connection.TenantId,
                ConnectionId = connection.Id,
                MenuItemId = item.Id,
                CreatedAt = now
            };
            _db.StorefrontChannelChangeReviews.Add(review);
        }

        review.Operation = operation;
        review.SnapshotJson = JsonSerializer.Serialize(snapshot);
        review.Status = "pending_review";
        review.LastError = null;
        review.UpdatedAt = now;
    }

    private async Task<Dictionary<Guid, StorefrontMenuItemSnapshot>> CreateSnapshotsAsync(
        IReadOnlyCollection<MenuItem> items, CancellationToken ct)
    {
        var categoryIds = items.Where(item => item.MenuCategoryId != null)
            .Select(item => item.MenuCategoryId!.Value)
            .Distinct()
            .ToList();
        var venueIds = items.Select(item => item.VenueId).Distinct().ToList();
        var categoryNames = categoryIds.Count == 0
            ? new Dictionary<Guid, string>()
            : await _db.MenuCategories.AsNoTracking()
                .Where(category => categoryIds.Contains(category.Id))
                .ToDictionaryAsync(category => category.Id, category => category.Name, ct);
        var currencies = venueIds.Count == 0
            ? new Dictionary<Guid, string?>()
            : await _db.Venues.AsNoTracking()
                .Where(venue => venueIds.Contains(venue.Id))
                .ToDictionaryAsync(venue => venue.Id, venue => venue.CurrencyCode, ct);

        return items.ToDictionary(item => item.Id, item => new StorefrontMenuItemSnapshot(
            item.Id,
            item.VenueId,
            item.Name,
            item.Description,
            item.MenuCategoryId is Guid categoryId && categoryNames.TryGetValue(categoryId, out var categoryName)
                ? categoryName
                : item.Category,
            item.Price,
            currencies.GetValueOrDefault(item.VenueId),
            item.IsAvailable,
            item.IsActive,
            item.PhotoUrl,
            item.Sku));
    }

    private async Task<(bool Found, bool Success, string? Error)> RunSyncAsync(
        Guid reviewId, string expectedStatus, CancellationToken ct)
    {
        var tenantId = _tenantContext.TenantId;
        if (tenantId is null)
            return (false, false, "No tenant resolved for this request.");

        var now = DateTimeOffset.UtcNow;
        var claimed = await _db.StorefrontChannelChangeReviews
            .Where(review => review.Id == reviewId
                && (review.Status == expectedStatus || (expectedStatus == "queued" && review.Status == "failed")))
            .ExecuteUpdateAsync(update => update
                .SetProperty(review => review.Status, "syncing")
                .SetProperty(review => review.LastError, (string?)null)
                .SetProperty(review => review.ReviewedAt, now)
                .SetProperty(review => review.UpdatedAt, now), ct);
        if (claimed != 1)
            return (false, false, "This change is no longer available for that action.");

        var review = await _db.StorefrontChannelChangeReviews
            .FirstAsync(item => item.Id == reviewId, ct);
        var connection = await _db.StorefrontChannelConnections
            .FirstOrDefaultAsync(item => item.Id == review.ConnectionId && item.IsActive, ct);
        if (connection is null)
            return await FailAsync(review, "The sales channel connection is no longer active.", ct);

        if (string.Equals(connection.Provider, "uber_eats", StringComparison.Ordinal))
            return await RunUberEatsSyncAsync(connection, review, ct);

        var isBoltFood = string.Equals(connection.Provider, "bolt_food", StringComparison.OrdinalIgnoreCase);
        var isWhatsApp = string.Equals(connection.Provider, "whatsapp", StringComparison.OrdinalIgnoreCase);
        ProviderOptions? options = null;
        if (!isBoltFood && !isWhatsApp
            && !TryGetProviderOptions(connection.Provider, out options, out var configError))
            return await FailAsync(review, configError ?? "Provider endpoint settings are not configured.", ct);

        try
        {
            var snapshot = JsonSerializer.Deserialize<StorefrontMenuItemSnapshot>(review.SnapshotJson)
                ?? throw new JsonException("The saved product snapshot is invalid.");
            var mapping = await _db.StorefrontChannelItemMappings.FirstOrDefaultAsync(
                item => item.ConnectionId == connection.Id && item.MenuItemId == review.MenuItemId, ct);

            if (isBoltFood)
                return await RunBoltSyncAsync(connection, review, snapshot, mapping, ct);

            if (string.Equals(connection.Provider, "jumia", StringComparison.OrdinalIgnoreCase))
                return await RunJumiaSyncAsync(connection, review, snapshot, mapping, ct);

            if (string.Equals(connection.Provider, "meta", StringComparison.OrdinalIgnoreCase))
                return await RunMetaSyncAsync(connection, review, snapshot, mapping, ct);

            if (isWhatsApp)
            {
                if (string.IsNullOrWhiteSpace(_configuration["WhatsApp:ApiVersion"]))
                    return await FailAsync(review, "The shared WhatsApp Graph API version is not configured.", ct);
                using var metadata = JsonDocument.Parse(connection.ExternalMetadataJson);
                if (!metadata.RootElement.TryGetProperty("catalogId", out var catalogIdElement)
                    || catalogIdElement.ValueKind != JsonValueKind.String
                    || string.IsNullOrWhiteSpace(catalogIdElement.GetString()))
                    return await FailAsync(review, "WhatsApp catalog metadata is invalid.", ct);
                return await RunMetaSyncAsync(
                    connection, review, snapshot, mapping, ct, catalogIdElement.GetString());
            }

            if (review.Operation == "delete" && mapping is null)
            {
                review.Status = "synced";
                review.SyncedAt = DateTimeOffset.UtcNow;
                review.UpdatedAt = review.SyncedAt.Value;
                await _db.SaveChangesAsync(ct);
                return (true, true, null);
            }

            var accessToken = UnprotectToken(connection.TenantId, connection.Provider, connection.ProtectedAccessToken);
            using var request = BuildRequest(options!, connection, review, snapshot, mapping, accessToken);
            using var response = await _httpClientFactory.CreateClient("storefront-channel-sync")
                .SendAsync(request, HttpCompletionOption.ResponseHeadersRead, ct);
            if (!response.IsSuccessStatusCode)
            {
                var statusError = $"The provider returned HTTP {(int)response.StatusCode} ({response.StatusCode}).";
                return await FailAsync(review, statusError, ct);
            }

            if (review.Operation == "delete")
            {
                if (mapping is not null) _db.StorefrontChannelItemMappings.Remove(mapping);
            }
            else
            {
                var remoteId = mapping?.RemoteProductId
                    ?? await ReadRemoteProductIdAsync(response, options!.RemoteProductIdJsonPath, ct);
                if (string.IsNullOrWhiteSpace(remoteId))
                    return await FailAsync(review, "The provider response did not contain a remote product ID.", ct);

                if (mapping is null)
                {
                    mapping = new StorefrontChannelItemMapping
                    {
                        Id = Guid.NewGuid(),
                        TenantId = connection.TenantId,
                        ConnectionId = connection.Id,
                        MenuItemId = review.MenuItemId,
                        CreatedAt = DateTimeOffset.UtcNow
                    };
                    _db.StorefrontChannelItemMappings.Add(mapping);
                }

                mapping.RemoteProductId = remoteId;
                mapping.UpdatedAt = DateTimeOffset.UtcNow;
            }

            review.Status = "synced";
            review.LastError = null;
            review.SyncedAt = DateTimeOffset.UtcNow;
            review.UpdatedAt = review.SyncedAt.Value;
            await _db.SaveChangesAsync(ct);
            return (true, true, null);
        }
        catch (HttpRequestException)
        {
            return await FailAsync(review, "The provider request failed. Check endpoint and network configuration.", ct);
        }
        catch (TaskCanceledException) when (!ct.IsCancellationRequested)
        {
            return await FailAsync(review, "The provider request timed out.", ct);
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            await FailAsync(review, "Sync was interrupted. Retry the update.", CancellationToken.None);
            throw;
        }
        catch (CryptographicException)
        {
            return await FailAsync(review, "Stored credentials cannot be decrypted. Reconnect this channel.", ct);
        }
        catch (JsonException)
        {
            return await FailAsync(review, "The saved product snapshot or provider response is invalid.", ct);
        }
        catch (InvalidOperationException ex)
        {
            return await FailAsync(review, ex.Message, ct);
        }
    }

    private async Task<(bool Found, bool Success, string? Error)> FailAsync(
        StorefrontChannelChangeReview review, string error, CancellationToken ct)
    {
        review.Status = "failed";
        review.LastError = error;
        review.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        return (true, false, error);
    }

    private async Task<(bool Found, bool Success, string? Error)> RunBoltSyncAsync(
        StorefrontChannelConnection connection,
        StorefrontChannelChangeReview review,
        StorefrontMenuItemSnapshot snapshot,
        StorefrontChannelItemMapping? mapping,
        CancellationToken ct)
    {
        var section = _configuration.GetSection("StorefrontChannels:Providers:bolt_food");
        var baseUrl = section["BaseUrl"]?.Trim();
        var path = section["CreatePath"]?.Trim() ?? "genericClient/pushMenu";
        if (string.IsNullOrWhiteSpace(baseUrl))
            return await FailAsync(review, "Bolt Food endpoint settings are not configured.", ct);
        if (!Uri.TryCreate(baseUrl, UriKind.Absolute, out var baseUri)
            || baseUri.Scheme != Uri.UriSchemeHttps)
            return await FailAsync(review, "Bolt Food BaseUrl must be an absolute HTTPS URL.", ct);

        using var metadata = JsonDocument.Parse(connection.ExternalMetadataJson);
        var integratorId = metadata.RootElement.TryGetProperty("boltIntegratorId", out var integratorElement)
            && integratorElement.ValueKind == JsonValueKind.String
                ? integratorElement.GetString()
                : null;
        var regionId = metadata.RootElement.TryGetProperty("boltRegionId", out var regionElement)
            && regionElement.TryGetInt64(out var parsedRegionId)
                ? parsedRegionId
                : (long?)null;
        if (string.IsNullOrWhiteSpace(integratorId))
            return await FailAsync(review, "Bolt Food Integrator ID is missing. Reconnect the Bolt Food channel.", ct);
        if (regionId is null or <= 0)
            return await FailAsync(review, "Bolt Stores Region ID is missing. Reconnect the Bolt Food channel.", ct);

        var sku = !string.IsNullOrWhiteSpace(snapshot.Sku)
            ? snapshot.Sku.Trim()
            : snapshot.Id.ToString("N");
        object payload;
        if (review.Operation == "delete")
        {
            path = section["DeletePath"]?.Trim() ?? "pim/v1/products/delist";
            payload = new
            {
                region_id = regionId.Value,
                skus = new[] { sku }
            };
        }
        else
        {
            path = mapping is null
                ? section["CreatePath"]?.Trim() ?? "pim/v1/products/import/create"
                : section["UpdatePath"]?.Trim() ?? "pim/v1/products/import/edit";
            var product = new Dictionary<string, object?>
            {
                ["sku"] = sku,
                ["name"] = new Dictionary<string, string>(StringComparer.Ordinal)
                {
                    ["en-US"] = snapshot.Name
                },
                ["provider_ids"] = new[] { connection.ExternalAccountId.Trim() }
            };
            if (!string.IsNullOrWhiteSpace(snapshot.Description))
                product["description"] = new Dictionary<string, string>(StringComparer.Ordinal)
                {
                    ["en-US"] = snapshot.Description
                };
            if (!string.IsNullOrWhiteSpace(snapshot.ImageUrl))
                product["image_url"] = snapshot.ImageUrl;
            if (!string.IsNullOrWhiteSpace(snapshot.Category))
                product["category_external_ids"] = new[] { snapshot.Category.Trim() };

            payload = new
            {
                region_id = regionId.Value,
                products = new[] { product }
            };
        }
        var json = JsonSerializer.Serialize(payload);
        var secret = UnprotectToken(connection.TenantId, connection.Provider, connection.ProtectedAccessToken);
        using var hmac = new HMACSHA256(Encoding.UTF8.GetBytes(secret));
        var signature = Convert.ToBase64String(hmac.ComputeHash(Encoding.UTF8.GetBytes(json)));

        var relativeUri = new Uri(path, UriKind.Relative);
        using var request = new HttpRequestMessage(HttpMethod.Post, new Uri(baseUri, relativeUri));
        request.Headers.TryAddWithoutValidation("x-external-integrator-id", integratorId.Trim());
        request.Headers.TryAddWithoutValidation("x-server-authorization-hmac-sha256", signature);
        request.Headers.TryAddWithoutValidation("Idempotency-Key", review.Id.ToString("N"));
        request.Content = new StringContent(json, Encoding.UTF8, "application/json");

        using var response = await _httpClientFactory.CreateClient("storefront-channel-sync")
            .SendAsync(request, HttpCompletionOption.ResponseHeadersRead, ct);
        if (!response.IsSuccessStatusCode)
            return await FailAsync(review,
                $"Bolt Food returned HTTP {(int)response.StatusCode} ({response.StatusCode}).", ct);

        if (review.Operation != "delete")
        {
            using var applyResponse = await SendBoltJsonAsync(
                baseUri, "pim/v1/products/import/apply",
                integratorId.Trim(), regionId.Value,
                new { region_id = regionId.Value },
                connection, review, ct);
            if (!applyResponse.IsSuccessStatusCode)
                return await FailAsync(review,
                    $"Bolt Stores could not apply the PIM import (HTTP {(int)applyResponse.StatusCode}).", ct);
        }

        var draftPayload = new Dictionary<string, object?>(StringComparer.Ordinal)
        {
            ["region_id"] = regionId.Value
        };
        if (review.Operation != "delete")
            draftPayload["provider_ids"] = new[] { connection.ExternalAccountId.Trim() };
        using var draftResponse = await SendBoltJsonAsync(
            baseUri, "pim/v1/menu/drafts/create",
            integratorId.Trim(), regionId.Value,
            draftPayload, connection, review, ct);
        if (!draftResponse.IsSuccessStatusCode)
            return await FailAsync(review,
                $"Bolt Stores could not create the menu draft (HTTP {(int)draftResponse.StatusCode}).", ct);

        using var publishResponse = await SendBoltJsonAsync(
            baseUri, "pim/v1/menu/drafts/publish",
            integratorId.Trim(), regionId.Value,
            new { region_id = regionId.Value },
            connection, review, ct);
        if (!publishResponse.IsSuccessStatusCode)
            return await FailAsync(review,
                $"Bolt Stores could not publish the menu draft (HTTP {(int)publishResponse.StatusCode}).", ct);

        if (review.Operation == "delete")
        {
            if (mapping is not null) _db.StorefrontChannelItemMappings.Remove(mapping);
        }
        else
        {
            var remoteId = !string.IsNullOrWhiteSpace(snapshot.Sku)
                ? snapshot.Sku.Trim()
                : snapshot.Id.ToString("N");
            if (mapping is null)
            {
                mapping = new StorefrontChannelItemMapping
                {
                    Id = Guid.NewGuid(),
                    TenantId = connection.TenantId,
                    ConnectionId = connection.Id,
                    MenuItemId = snapshot.Id,
                    CreatedAt = DateTimeOffset.UtcNow
                };
                _db.StorefrontChannelItemMappings.Add(mapping);
            }
            mapping.RemoteProductId = remoteId;
            mapping.UpdatedAt = DateTimeOffset.UtcNow;
        }

        review.Status = "synced";
        review.LastError = null;
        review.SyncedAt = DateTimeOffset.UtcNow;
        review.UpdatedAt = review.SyncedAt.Value;
        await _db.SaveChangesAsync(ct);
        return (true, true, null);
    }

    private async Task<HttpResponseMessage> SendBoltJsonAsync(
        Uri baseUri,
        string relativePath,
        string integratorId,
        long regionId,
        object payload,
        StorefrontChannelConnection connection,
        StorefrontChannelChangeReview review,
        CancellationToken ct)
    {
        var json = JsonSerializer.Serialize(payload);
        var secret = UnprotectToken(connection.TenantId, connection.Provider, connection.ProtectedAccessToken);
        using var hmac = new HMACSHA256(Encoding.UTF8.GetBytes(secret));
        var signature = Convert.ToBase64String(hmac.ComputeHash(Encoding.UTF8.GetBytes(json)));

        using var request = new HttpRequestMessage(HttpMethod.Post, new Uri(baseUri, relativePath));
        request.Headers.TryAddWithoutValidation("x-external-integrator-id", integratorId);
        request.Headers.TryAddWithoutValidation("x-server-authorization-hmac-sha256", signature);
        request.Headers.TryAddWithoutValidation("Idempotency-Key", review.Id.ToString("N"));
        request.Content = new StringContent(json, Encoding.UTF8, "application/json");

        var response = await _httpClientFactory.CreateClient("storefront-channel-sync")
            .SendAsync(request, HttpCompletionOption.ResponseHeadersRead, ct);
        return response;
    }

    private async Task<(bool Found, bool Success, string? Error)> RunJumiaSyncAsync(
        StorefrontChannelConnection connection,
        StorefrontChannelChangeReview review,
        StorefrontMenuItemSnapshot snapshot,
        StorefrontChannelItemMapping? mapping,
        CancellationToken ct)
    {
        var refreshToken = UnprotectToken(connection.TenantId, connection.Provider, connection.ProtectedAccessToken);
        using var tokenRequest = await BuildJumiaAccessTokenRequestAsync(connection, refreshToken, ct);
        if (tokenRequest is null)
            return await FailAsync(review, "Jumia OAuth metadata is invalid. Reconnect the Jumia channel.", ct);

        using var tokenResponse = await _httpClientFactory.CreateClient("storefront-channel-sync")
            .SendAsync(tokenRequest, HttpCompletionOption.ResponseHeadersRead, ct);
        if (!tokenResponse.IsSuccessStatusCode)
            return await FailAsync(review, $"Jumia authentication failed (HTTP {(int)tokenResponse.StatusCode}).", ct);

        using var tokenDocument = JsonDocument.Parse(
            await tokenResponse.Content.ReadAsStringAsync(ct));
        if (!tokenDocument.RootElement.TryGetProperty("access_token", out var accessTokenElement)
            || accessTokenElement.ValueKind != JsonValueKind.String)
            return await FailAsync(review, "Jumia authentication did not return an access token.", ct);
        var accessToken = accessTokenElement.GetString();
        if (string.IsNullOrWhiteSpace(accessToken))
            return await FailAsync(review, "Jumia authentication returned an empty access token.", ct);

        if (tokenDocument.RootElement.TryGetProperty("refresh_token", out var refreshTokenElement)
            && refreshTokenElement.ValueKind == JsonValueKind.String
            && !string.IsNullOrWhiteSpace(refreshTokenElement.GetString()))
        {
            connection.ProtectedAccessToken = ProtectToken(
                connection.TenantId, connection.Provider, refreshTokenElement.GetString()!);
            connection.UpdatedAt = DateTimeOffset.UtcNow;
        }

        var section = _configuration.GetSection("StorefrontChannels:Providers:jumia");
        var baseUrl = section["BaseUrl"]?.Trim();
        var path = review.Operation switch
        {
            "delete" => section["DeletePath"]?.Trim(),
            _ when mapping is not null => section["UpdatePath"]?.Trim(),
            _ => section["CreatePath"]?.Trim()
        };
        if (string.IsNullOrWhiteSpace(baseUrl) || string.IsNullOrWhiteSpace(path))
            return await FailAsync(review, "Jumia endpoint settings are not configured.", ct);
        if (!Uri.TryCreate(baseUrl, UriKind.Absolute, out var baseUri)
            || baseUri.Scheme != Uri.UriSchemeHttps)
            return await FailAsync(review, "Jumia BaseUrl must be an absolute HTTPS URL.", ct);

        var sellerSku = !string.IsNullOrWhiteSpace(snapshot.Sku)
            ? snapshot.Sku.Trim()
            : snapshot.Id.ToString("N");
        object payload;
        if (review.Operation == "delete")
        {
            var metadata = ParseExternalMetadata(connection.ExternalMetadataJson);
            var businessClientCodes = ReadMetadataString(metadata, "businessClientCodes")?
                .Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries) ?? [];
            if (businessClientCodes.Length == 0)
                return await FailAsync(review, "Add this tenant's Jumia business client codes before changing product status.", ct);
            payload = new
            {
                products = new[]
                {
                    new
                    {
                        id = mapping?.RemoteProductId,
                        sellerSku,
                        businessClients = businessClientCodes.Select(code => new
                        {
                            businessClientCode = code,
                            status = "INACTIVE"
                        })
                    }
                }
            };
        }
        else
        {
            var metadata = ParseExternalMetadata(connection.ExternalMetadataJson);
            var brandCode = ReadMetadataLong(metadata, "brandCode");
            var brandName = ReadMetadataString(metadata, "brandName");
            var categoryCode = ReadMetadataLong(metadata, "categoryCode");
            var categoryName = ReadMetadataString(metadata, "categoryName");
            if (brandCode is null || string.IsNullOrWhiteSpace(brandName)
                || categoryCode is null || string.IsNullOrWhiteSpace(categoryName))
                return await FailAsync(review, "Complete this tenant's Jumia brand and category details before syncing products.", ct);
            if (string.IsNullOrWhiteSpace(snapshot.CurrencyCode))
                return await FailAsync(review, "The venue currency is required for Jumia product data.", ct);

            var product = new Dictionary<string, object?>
            {
                ["sellerSku"] = sellerSku,
                ["name"] = new { value = snapshot.Name },
                ["description"] = new { value = string.IsNullOrWhiteSpace(snapshot.Description) ? snapshot.Name : snapshot.Description },
                ["brand"] = new { code = brandCode.Value, name = brandName },
                ["category"] = new { code = categoryCode.Value, name = categoryName },
                ["price"] = new
                {
                    currency = snapshot.CurrencyCode.Trim().ToUpperInvariant(),
                    value = snapshot.Price
                },
                ["stock"] = snapshot.IsAvailable && snapshot.IsActive ? 1 : 0
            };
            if (!string.IsNullOrWhiteSpace(snapshot.ImageUrl))
            {
                product["images"] = new[]
                {
                    new { url = snapshot.ImageUrl, primary = true }
                };
            }

            if (mapping is not null)
                product["id"] = mapping.RemoteProductId;

            payload = mapping is null
                ? new
                {
                    shopId = connection.ExternalAccountId,
                    products = new[] { product }
                }
                : new
                {
                    shopId = connection.ExternalAccountId,
                    products = new[] { product }
                };
        }

        var relativeUri = new Uri(path, UriKind.Relative);
        using var request = new HttpRequestMessage(HttpMethod.Post, new Uri(baseUri, relativeUri));
        request.Headers.TryAddWithoutValidation("Authorization", $"Bearer {accessToken}");
        request.Headers.TryAddWithoutValidation("Idempotency-Key", review.Id.ToString("N"));
        request.Content = JsonContent.Create(payload);
        using var response = await _httpClientFactory.CreateClient("storefront-channel-sync")
            .SendAsync(request, HttpCompletionOption.ResponseHeadersRead, ct);
        if (!response.IsSuccessStatusCode)
            return await FailAsync(review, $"Jumia returned HTTP {(int)response.StatusCode} ({response.StatusCode}).", ct);

        if (review.Operation == "delete")
        {
            if (mapping is not null) _db.StorefrontChannelItemMappings.Remove(mapping);
        }
        else if (mapping is null)
        {
            var remoteId = await ReadRemoteProductIdAsync(response, "feedId", ct);
            if (string.IsNullOrWhiteSpace(remoteId))
                return await FailAsync(review, "Jumia feed response did not contain a feedId.", ct);
            _db.StorefrontChannelItemMappings.Add(new StorefrontChannelItemMapping
            {
                Id = Guid.NewGuid(),
                TenantId = connection.TenantId,
                ConnectionId = connection.Id,
                MenuItemId = review.MenuItemId,
                RemoteProductId = remoteId,
                CreatedAt = DateTimeOffset.UtcNow,
                UpdatedAt = DateTimeOffset.UtcNow
            });
        }

        review.Status = "synced";
        review.LastError = null;
        review.SyncedAt = DateTimeOffset.UtcNow;
        review.UpdatedAt = review.SyncedAt.Value;
        await _db.SaveChangesAsync(ct);
        return (true, true, null);
    }

    private async Task<HttpRequestMessage?> BuildJumiaAccessTokenRequestAsync(
        StorefrontChannelConnection connection,
        string refreshToken,
        CancellationToken ct)
    {
        var clientId = ReadProviderCredentials(connection)?.JumiaClientId
            ?? ReadLegacyJumiaClientId(connection);
        if (string.IsNullOrWhiteSpace(clientId) || string.IsNullOrWhiteSpace(refreshToken))
            return null;

        var section = _configuration.GetSection("StorefrontChannels:Providers:jumia");
        var baseUrl = section["BaseUrl"]?.Trim();
        var tokenPath = section["TokenPath"]?.Trim() ?? "/token";
        if (!Uri.TryCreate(baseUrl, UriKind.Absolute, out var baseUri)
            || baseUri.Scheme != Uri.UriSchemeHttps)
            return null;
        var endpoint = new Uri(baseUri, tokenPath.TrimStart('/'));
        var form = new Dictionary<string, string>
        {
            ["grant_type"] = "refresh_token",
            ["client_id"] = clientId,
            ["refresh_token"] = refreshToken
        };
        var request = new HttpRequestMessage(HttpMethod.Post, endpoint)
        {
            Content = new FormUrlEncodedContent(form)
        };
        request.Content.Headers.ContentType = new System.Net.Http.Headers.MediaTypeHeaderValue("application/x-www-form-urlencoded");
        return await Task.FromResult(request);
    }

    private async Task<(bool Found, bool Success, string? Error)> RunMetaSyncAsync(
        StorefrontChannelConnection connection,
        StorefrontChannelChangeReview review,
        StorefrontMenuItemSnapshot snapshot,
        StorefrontChannelItemMapping? mapping,
        CancellationToken ct,
        string? targetCatalogId = null)
    {
        var apiVersion = _configuration[
            targetCatalogId is null
                ? "StorefrontChannels:Providers:meta:ApiVersion"
                : "WhatsApp:ApiVersion"]?.Trim();
        if (string.IsNullOrWhiteSpace(apiVersion))
            apiVersion = "v25.0";

        var retailerId = !string.IsNullOrWhiteSpace(snapshot.Sku)
            ? snapshot.Sku!.Trim()
            : snapshot.Id.ToString("N");

        var requestData = new Dictionary<string, object?>(StringComparer.Ordinal);
        if (review.Operation != "delete")
        {
            var currency = snapshot.CurrencyCode?.Trim();
            if (string.IsNullOrWhiteSpace(currency))
                return await FailAsync(review, "The venue currency is required for Meta product data.", ct);
            if (string.IsNullOrWhiteSpace(snapshot.Name))
                return await FailAsync(review, "The menu item name is required for Meta product data.", ct);
            if (snapshot.Price < 0)
                return await FailAsync(review, "The menu item price cannot be negative for Meta product data.", ct);

            requestData["id"] = retailerId;
            requestData["name"] = snapshot.Name;
            requestData["description"] = string.IsNullOrWhiteSpace(snapshot.Description)
                ? snapshot.Name
                : snapshot.Description;
            requestData["availability"] = snapshot.IsAvailable && snapshot.IsActive ? "in stock" : "out of stock";
            requestData["condition"] = "new";
            requestData["price"] = $"{snapshot.Price:0.00} {currency.ToUpperInvariant()}";
            var publicBaseUrl = _configuration["Storefront:PublicBaseUrl"]?.Trim()
                ?? _configuration["Storefront:SharedBaseUrl"]?.Trim();
            if (string.IsNullOrWhiteSpace(publicBaseUrl)
                || !Uri.TryCreate(publicBaseUrl, UriKind.Absolute, out var publicUri)
                || publicUri.Scheme != Uri.UriSchemeHttps)
                return await FailAsync(review, "Storefront:PublicBaseUrl must be configured as an absolute HTTPS URL for Meta catalog links.", ct);
            requestData["link"] = $"{publicBaseUrl.TrimEnd('/')}/menu/items/{Uri.EscapeDataString(snapshot.Id.ToString())}";
            requestData["brand"] = "HospitalitySaaS";
            if (!string.IsNullOrWhiteSpace(snapshot.ImageUrl))
                requestData["image_link"] = snapshot.ImageUrl;
            if (!string.IsNullOrWhiteSpace(snapshot.Category))
                requestData["google_product_category"] = snapshot.Category;
        }
        else
        {
            if (mapping is null)
            {
                review.Status = "synced";
                review.SyncedAt = DateTimeOffset.UtcNow;
                review.UpdatedAt = review.SyncedAt.Value;
                await _db.SaveChangesAsync(ct);
                return (true, true, null);
            }
            requestData["id"] = mapping.RemoteProductId;
            retailerId = mapping.RemoteProductId;
        }

        var batchRequest = new Dictionary<string, object?>
        {
            ["item_type"] = "PRODUCT_ITEM",
            ["allow_upsert"] = true,
            ["requests"] = new object[]
            {
                new
                {
                    method = review.Operation == "delete" ? "DELETE" : mapping is null ? "CREATE" : "UPDATE",
                    data = requestData
                }
            },
            ["access_token"] = UnprotectToken(connection.TenantId, connection.Provider, connection.ProtectedAccessToken)
        };

        var catalogId = Uri.EscapeDataString((targetCatalogId ?? connection.ExternalAccountId).Trim());
        var endpoint = new Uri($"https://graph.facebook.com/{Uri.EscapeDataString(apiVersion)}/{catalogId}/items_batch");
        using var request = new HttpRequestMessage(HttpMethod.Post, endpoint)
        {
            Content = JsonContent.Create(batchRequest)
        };
        using var response = await _httpClientFactory.CreateClient("storefront-channel-sync")
            .SendAsync(request, HttpCompletionOption.ResponseHeadersRead, ct);

        var responseBody = await response.Content.ReadAsStringAsync(ct);
        if (!response.IsSuccessStatusCode)
        {
            var graphError = ReadMetaGraphError(responseBody);
            return await FailAsync(review, string.IsNullOrWhiteSpace(graphError)
                ? $"Meta returned HTTP {(int)response.StatusCode} ({response.StatusCode})."
                : $"Meta returned HTTP {(int)response.StatusCode}: {graphError}", ct);
        }

        using var document = JsonDocument.Parse(responseBody);
        var root = document.RootElement;
        if (root.TryGetProperty("validation_status", out var validationStatus)
            && validationStatus.ValueKind == JsonValueKind.Array)
        {
            var errors = new List<string>();
            foreach (var status in validationStatus.EnumerateArray())
            {
                if (!status.TryGetProperty("errors", out var statusErrors)
                    || statusErrors.ValueKind != JsonValueKind.Array)
                    continue;
                foreach (var error in statusErrors.EnumerateArray())
                {
                    if (error.TryGetProperty("message", out var message)
                        && message.ValueKind == JsonValueKind.String)
                        errors.Add(message.GetString() ?? "");
                }
            }
            if (errors.Count > 0)
                return await FailAsync(review, $"Meta catalog validation failed: {string.Join(" ", errors.Distinct())}", ct);
        }

        if (review.Operation == "delete")
        {
            if (mapping is not null)
                _db.StorefrontChannelItemMappings.Remove(mapping);
        }
        else
        {
            if (mapping is null)
            {
                mapping = new StorefrontChannelItemMapping
                {
                    Id = Guid.NewGuid(),
                    TenantId = connection.TenantId,
                    ConnectionId = connection.Id,
                    MenuItemId = review.MenuItemId,
                    CreatedAt = DateTimeOffset.UtcNow
                };
                _db.StorefrontChannelItemMappings.Add(mapping);
            }
            mapping.RemoteProductId = retailerId;
            mapping.UpdatedAt = DateTimeOffset.UtcNow;
        }

        review.Status = "synced";
        review.LastError = null;
        review.SyncedAt = DateTimeOffset.UtcNow;
        review.UpdatedAt = review.SyncedAt.Value;
        await _db.SaveChangesAsync(ct);
        return (true, true, null);
    }

    private static string ReadMetaGraphError(string responseBody)
    {
        if (string.IsNullOrWhiteSpace(responseBody))
            return "";
        try
        {
            using var document = JsonDocument.Parse(responseBody);
            if (!document.RootElement.TryGetProperty("error", out var error))
                return "";
            var message = error.TryGetProperty("message", out var messageElement)
                && messageElement.ValueKind == JsonValueKind.String
                    ? messageElement.GetString()
                    : null;
            var code = error.TryGetProperty("code", out var codeElement)
                ? codeElement.ToString()
                : null;
            return string.IsNullOrWhiteSpace(code) ? message ?? "" : $"{code}: {message}";
        }
        catch (JsonException)
        {
            return "";
        }
    }

    private HttpRequestMessage BuildRequest(
        ProviderOptions options,
        StorefrontChannelConnection connection,
        StorefrontChannelChangeReview review,
        StorefrontMenuItemSnapshot snapshot,
        StorefrontChannelItemMapping? mapping,
        string accessToken)
    {
        var isDelete = review.Operation == "delete";
        var isUpdate = mapping is not null && !isDelete;
        var method = isDelete ? options.DeleteMethod : isUpdate ? options.UpdateMethod : options.CreateMethod;
        var path = isDelete ? options.DeletePath : isUpdate ? options.UpdatePath : options.CreatePath;
        if (isDelete && string.IsNullOrWhiteSpace(path))
            throw new InvalidOperationException("The provider delete endpoint is not configured.");

        path = ReplacePathToken(path, "accountId", connection.ExternalAccountId);
        if (mapping is not null)
            path = ReplacePathToken(path, "remoteProductId", mapping.RemoteProductId);
        if (path.Contains('{'))
            throw new InvalidOperationException("The configured provider path contains an unsupported placeholder.");
        if (!Uri.TryCreate(path, UriKind.Relative, out _))
            throw new InvalidOperationException("Provider endpoint paths must be relative to the configured HTTPS base URL.");

        var baseUri = new Uri(options.BaseUrl, UriKind.Absolute);
        var requestUri = new Uri(baseUri, path);
        if (requestUri.Scheme != Uri.UriSchemeHttps || requestUri.Authority != baseUri.Authority)
            throw new InvalidOperationException("The provider endpoint must remain on its configured HTTPS host.");

        if (!Enum.TryParse<HttpMethodName>(method, true, out var parsedMethod))
            throw new InvalidOperationException("The configured provider HTTP method is not supported.");
        var httpMethod = parsedMethod switch
        {
            HttpMethodName.Post => HttpMethod.Post,
            HttpMethodName.Put => HttpMethod.Put,
            HttpMethodName.Patch => HttpMethod.Patch,
            HttpMethodName.Delete => HttpMethod.Delete,
            _ => throw new InvalidOperationException("The configured provider HTTP method is not supported.")
        };

        var request = new HttpRequestMessage(httpMethod, requestUri);
        if (!isDelete)
            request.Content = JsonContent.Create(CreatePayload(connection, snapshot, options.FieldNames));

        if (!string.IsNullOrWhiteSpace(options.AuthHeaderName))
        {
            var value = string.IsNullOrWhiteSpace(options.AuthScheme)
                ? accessToken
                : $"{options.AuthScheme} {accessToken}";
            if (!request.Headers.TryAddWithoutValidation(options.AuthHeaderName, value))
            {
                request.Dispose();
                throw new InvalidOperationException("The configured provider authentication header is invalid.");
            }
        }

        request.Headers.TryAddWithoutValidation("Idempotency-Key", review.Id.ToString("N"));
        return request;
    }

    private static Dictionary<string, object?> CreatePayload(
        StorefrontChannelConnection connection,
        StorefrontMenuItemSnapshot snapshot,
        IReadOnlyDictionary<string, string> fieldNames)
    {
        var source = new Dictionary<string, object?>(StringComparer.Ordinal)
        {
            ["sourceItemId"] = snapshot.Id,
            ["sku"] = snapshot.Sku,
            ["venueId"] = snapshot.VenueId,
            ["externalAccountId"] = connection.ExternalAccountId,
            ["name"] = snapshot.Name,
            ["description"] = snapshot.Description,
            ["category"] = snapshot.Category,
            ["price"] = snapshot.Price,
            ["currencyCode"] = snapshot.CurrencyCode,
            ["isAvailable"] = snapshot.IsAvailable && snapshot.IsActive,
            ["imageUrl"] = snapshot.ImageUrl
        };

        if (fieldNames.Count == 0) return source;
        var result = new Dictionary<string, object?>(StringComparer.Ordinal);
        foreach (var field in fieldNames)
        {
            if (!source.TryGetValue(field.Value, out var value))
                throw new InvalidOperationException($"Unknown product field mapping '{field.Value}'.");
            result[field.Key] = value;
        }
        return result;
    }

    private async Task<string?> ReadRemoteProductIdAsync(
        HttpResponseMessage response, string jsonPath, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(jsonPath) || response.Content.Headers.ContentLength == 0)
            return null;
        var content = await response.Content.ReadAsStringAsync(ct);
        if (string.IsNullOrWhiteSpace(content)) return null;
        using var document = JsonDocument.Parse(content);
        var current = document.RootElement;
        foreach (var segment in jsonPath.Split('.', StringSplitOptions.RemoveEmptyEntries))
        {
            if (current.ValueKind != JsonValueKind.Object
                || !current.TryGetProperty(segment, out var next))
                return null;
            current = next;
        }
        return current.ValueKind is JsonValueKind.String or JsonValueKind.Number
            ? current.ToString()
            : null;
    }

    private bool TryGetProviderOptions(string provider, out ProviderOptions? options, out string? error)
    {
        var section = _configuration.GetSection($"StorefrontChannels:Providers:{provider}");
        var enabled = section.GetValue<bool>("Enabled");
        var baseUrl = section["BaseUrl"]?.Trim();
        var createPath = section["CreatePath"]?.Trim();
        var updatePath = section["UpdatePath"]?.Trim();
        if (!enabled || string.IsNullOrWhiteSpace(baseUrl)
            || string.IsNullOrWhiteSpace(createPath) || string.IsNullOrWhiteSpace(updatePath))
        {
            options = null;
            error = $"{GetProviderName(provider)} endpoint settings are not configured.";
            return false;
        }

        if (!Uri.TryCreate(baseUrl, UriKind.Absolute, out var baseUri)
            || baseUri.Scheme != Uri.UriSchemeHttps)
        {
            options = null;
            error = $"{GetProviderName(provider)} BaseUrl must be an absolute HTTPS URL.";
            return false;
        }

        var fieldNames = section.GetSection("FieldNames").GetChildren()
            .Where(item => !string.IsNullOrWhiteSpace(item.Value))
            .ToDictionary(item => item.Key, item => item.Value!, StringComparer.Ordinal);
        options = new ProviderOptions(
            baseUri.AbsoluteUri.EndsWith("/", StringComparison.Ordinal)
                ? baseUri.AbsoluteUri
                : baseUri.AbsoluteUri + "/",
            createPath,
            updatePath,
            section["DeletePath"]?.Trim() ?? "",
            section["CreateMethod"] ?? "POST",
            section["UpdateMethod"] ?? "PUT",
            section["DeleteMethod"] ?? "DELETE",
            section["AuthHeaderName"] ?? "Authorization",
            section["AuthScheme"] ?? "Bearer",
            section["RemoteProductIdJsonPath"] ?? "id",
            fieldNames);
        error = null;
        return true;
    }

    private bool IsUberEatsOAuthConfigured(out string? error)
    {
        var section = _configuration.GetSection("StorefrontChannels:UberEats");
        var clientId = section["ClientId"]?.Trim();
        var clientSecret = section["ClientSecret"]?.Trim();
        var redirectUri = section["RedirectUri"]?.Trim();
        var frontendUrl = section["FrontendUrl"]?.Trim();
        var apiBaseUrl = section["ApiBaseUrl"]?.Trim();
        var authBaseUrl = section["AuthBaseUrl"]?.Trim();
        if (string.IsNullOrWhiteSpace(clientId)
            || string.IsNullOrWhiteSpace(clientSecret)
            || !IsHttpsUrl(redirectUri)
            || !IsHttpsUrl(frontendUrl)
            || (!string.IsNullOrWhiteSpace(apiBaseUrl) && !IsHttpsUrl(apiBaseUrl))
            || (!string.IsNullOrWhiteSpace(authBaseUrl) && !IsHttpsUrl(authBaseUrl)))
        {
            error = "Configure Uber Eats ClientId, ClientSecret, HTTPS RedirectUri, and HTTPS FrontendUrl.";
            return false;
        }

        error = null;
        return true;
    }

    private async Task<(bool Found, bool Success, string? Error)> RunUberEatsSyncAsync(
        StorefrontChannelConnection connection,
        StorefrontChannelChangeReview review,
        CancellationToken ct)
    {
        if (_uberEatsApiClient is null)
            return await FailAsync(review, "Uber Eats API client is unavailable.", ct);

        try
        {
            var snapshot = JsonSerializer.Deserialize<StorefrontMenuItemSnapshot>(review.SnapshotJson)
                ?? throw new JsonException("The saved product snapshot is invalid.");
            var mapping = await _db.StorefrontChannelItemMappings.FirstOrDefaultAsync(
                item => item.ConnectionId == connection.Id && item.MenuItemId == review.MenuItemId, ct);
            if (review.Operation == "delete" && mapping is null)
            {
                review.Status = "synced";
                review.SyncedAt = DateTimeOffset.UtcNow;
                review.UpdatedAt = review.SyncedAt.Value;
                await _db.SaveChangesAsync(ct);
                return (true, true, null);
            }

            var storeId = Uri.EscapeDataString(connection.ExternalAccountId.Trim());
            var menusUri = _uberEatsApiClient.BuildApiUri($"/v2/eats/stores/{storeId}/menus");
            var operatingHours = await _db.Venues.AsNoTracking()
                .Where(venue => venue.Id == connection.VenueId)
                .Select(venue => venue.OperatingHours)
                .FirstOrDefaultAsync(ct);
            using var getRequest = new HttpRequestMessage(HttpMethod.Get, menusUri);
            using var getResponse = await _uberEatsApiClient.SendAsync(getRequest, ct);
            JsonObject menu;
            if (getResponse.StatusCode == System.Net.HttpStatusCode.NotFound
                || getResponse.StatusCode == System.Net.HttpStatusCode.NoContent)
            {
                menu = CreateEmptyUberMenu(operatingHours);
            }
            else
            {
                if (!getResponse.IsSuccessStatusCode)
                    return await FailAsync(review,
                        $"Uber Eats menu lookup returned HTTP {(int)getResponse.StatusCode}.", ct);
                var responseBody = await getResponse.Content.ReadAsStringAsync(ct);
                if (string.IsNullOrWhiteSpace(responseBody))
                    menu = CreateEmptyUberMenu(operatingHours);
                else
                {
                    var parsed = JsonNode.Parse(responseBody) as JsonObject
                        ?? throw new JsonException("Uber Eats returned an invalid menu.");
                    menu = parsed["menu"] is JsonObject nestedMenu
                        ? (JsonObject)nestedMenu.DeepClone()
                        : parsed;
                }
            }
            if (menu["menus"] is not JsonArray existingMenus || existingMenus.Count == 0)
            {
                var menuShell = CreateEmptyUberMenu(operatingHours);
                menu["menus"] = menuShell["menus"]?.DeepClone();
            }

            var remoteProductId = mapping?.RemoteProductId ?? snapshot.Id.ToString("N");
            if (review.Operation == "delete")
                RemoveUberMenuItem(menu, remoteProductId);
            else
                UpsertUberMenuItem(menu, snapshot, remoteProductId);

            using var putRequest = new HttpRequestMessage(HttpMethod.Put, menusUri)
            {
                Content = JsonContent.Create(menu)
            };
            using var putResponse = await _uberEatsApiClient.SendAsync(putRequest, ct);
            if (!putResponse.IsSuccessStatusCode)
                return await FailAsync(review,
                    $"Uber Eats menu upload returned HTTP {(int)putResponse.StatusCode}.", ct);

            if (review.Operation == "delete")
            {
                if (mapping is not null) _db.StorefrontChannelItemMappings.Remove(mapping);
            }
            else
            {
                if (mapping is null)
                {
                    mapping = new StorefrontChannelItemMapping
                    {
                        Id = Guid.NewGuid(),
                        TenantId = connection.TenantId,
                        ConnectionId = connection.Id,
                        MenuItemId = review.MenuItemId,
                        CreatedAt = DateTimeOffset.UtcNow
                    };
                    _db.StorefrontChannelItemMappings.Add(mapping);
                }
                mapping.RemoteProductId = remoteProductId;
                mapping.UpdatedAt = DateTimeOffset.UtcNow;
            }

            review.Status = "synced";
            review.LastError = null;
            review.SyncedAt = DateTimeOffset.UtcNow;
            review.UpdatedAt = review.SyncedAt.Value;
            await _db.SaveChangesAsync(ct);
            return (true, true, null);
        }
        catch (HttpRequestException)
        {
            return await FailAsync(review, "The Uber Eats request failed. Check app credentials and store provisioning.", ct);
        }
        catch (TaskCanceledException) when (!ct.IsCancellationRequested)
        {
            return await FailAsync(review, "The Uber Eats request timed out.", ct);
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            await FailAsync(review, "Sync was interrupted. Retry the update.", CancellationToken.None);
            throw;
        }
        catch (JsonException)
        {
            return await FailAsync(review, "Uber Eats returned an invalid menu response.", ct);
        }
        catch (InvalidOperationException ex)
        {
            return await FailAsync(review, ex.Message, ct);
        }
    }

    private static bool IsHttpsUrl(string? value) =>
        Uri.TryCreate(value, UriKind.Absolute, out var uri) && uri.Scheme == Uri.UriSchemeHttps;

    private static JsonObject CreateEmptyUberMenu(string? operatingHoursJson)
    {
        var days = new[] { "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday" };
        var availability = new JsonArray();
        if (string.IsNullOrWhiteSpace(operatingHoursJson))
            throw new InvalidOperationException("Set venue operating hours before the first Uber Eats menu upload.");
        using var hoursDocument = JsonDocument.Parse(operatingHoursJson);
        var hours = hoursDocument.RootElement;
        var anyOpenPeriod = false;
        foreach (var day in days)
        {
            var periods = new JsonArray();
            if (hours.ValueKind == JsonValueKind.Object
                && hours.TryGetProperty(day, out var dayHours))
                AddOperatingPeriods(periods, dayHours, ref anyOpenPeriod);
            availability.Add(new JsonObject
            {
                ["day_of_week"] = day,
                ["time_periods"] = periods
            });
        }
        if (!anyOpenPeriod)
            throw new InvalidOperationException("Venue operating hours must include at least one valid open/close period for Uber Eats.");

        return new JsonObject
        {
            ["items"] = new JsonArray(),
            ["modifier_groups"] = new JsonArray(),
            ["categories"] = new JsonArray(),
            ["menus"] = new JsonArray(new JsonObject
            {
                ["id"] = "hospitality-all-day",
                ["title"] = new JsonObject
                {
                    ["translations"] = new JsonObject { ["en_us"] = "All day" }
                },
                ["service_availability"] = availability,
                ["category_ids"] = new JsonArray()
            }),
            ["display_options"] = new JsonObject()
        };
    }

    private static void AddOperatingPeriods(JsonArray periods, JsonElement dayHours, ref bool anyOpenPeriod)
    {
        if (dayHours.ValueKind == JsonValueKind.Array)
        {
            foreach (var period in dayHours.EnumerateArray())
                AddOperatingPeriod(periods, period, ref anyOpenPeriod);
            return;
        }
        AddOperatingPeriod(periods, dayHours, ref anyOpenPeriod);
    }

    private static void AddOperatingPeriod(JsonArray periods, JsonElement value, ref bool anyOpenPeriod)
    {
        if (value.ValueKind != JsonValueKind.Object) return;
        var open = ReadFirstString(value, "open", "openTime", "start", "start_time");
        var close = ReadFirstString(value, "close", "closeTime", "end", "end_time");
        if (!TryFormatUberTime(open, out var start) || !TryFormatUberTime(close, out var end))
            return;
        periods.Add(new JsonObject { ["start_time"] = start, ["end_time"] = end });
        anyOpenPeriod = true;
    }

    private static string? ReadFirstString(JsonElement value, params string[] names)
    {
        foreach (var name in names)
        {
            if (value.TryGetProperty(name, out var property)
                && property.ValueKind == JsonValueKind.String)
                return property.GetString();
        }
        return null;
    }

    private static bool TryFormatUberTime(string? value, out string formatted)
    {
        formatted = "";
        if (string.IsNullOrWhiteSpace(value)) return false;
        var candidate = value.Trim();
        if (candidate.Length >= 5) candidate = candidate[..5];
        if (!TimeOnly.TryParseExact(candidate, "HH:mm", System.Globalization.CultureInfo.InvariantCulture,
                System.Globalization.DateTimeStyles.None, out _))
            return false;
        formatted = candidate;
        return true;
    }

    private static void UpsertUberMenuItem(
        JsonObject menu, StorefrontMenuItemSnapshot snapshot, string remoteProductId)
    {
        if (string.IsNullOrWhiteSpace(snapshot.Name))
            throw new InvalidOperationException("The menu item name is required for Uber Eats.");
        if (string.IsNullOrWhiteSpace(snapshot.CurrencyCode))
            throw new InvalidOperationException("Set a currency on the venue before syncing its Uber Eats menu.");
        var minorPrice = UberEatsMoney.ToMinorUnits(snapshot.Price, snapshot.CurrencyCode);
        if (snapshot.Price < 0 || minorPrice > int.MaxValue)
            throw new InvalidOperationException("The menu item price is outside Uber Eats' supported range.");
        var items = GetOrCreateArray(menu, "items");
        var item = items.OfType<JsonObject>()
            .FirstOrDefault(candidate => string.Equals(candidate["id"]?.GetValue<string>(), remoteProductId, StringComparison.Ordinal));
        if (item is null)
        {
            item = new JsonObject();
            items.Add(item);
        }

        item["id"] = remoteProductId;
        item["title"] = new JsonObject
        {
            ["translations"] = new JsonObject { ["en_us"] = snapshot.Name }
        };
        item["description"] = new JsonObject
        {
            ["translations"] = new JsonObject { ["en_us"] = snapshot.Description ?? "" }
        };
        item["quantity_info"] ??= new JsonObject();
        item["external_data"] = snapshot.Id.ToString("N");
        item["price_info"] = new JsonObject { ["price"] = minorPrice };
        item["suspension_info"] = snapshot.IsAvailable && snapshot.IsActive
            ? null
            : new JsonObject
            {
                ["suspension"] = new JsonObject { ["reason"] = "OUT_OF_STOCK" }
            };
        if (!string.IsNullOrWhiteSpace(snapshot.ImageUrl))
            item["image_url"] = snapshot.ImageUrl;

        var categoryName = string.IsNullOrWhiteSpace(snapshot.Category) ? "Menu items" : snapshot.Category.Trim();
        var categoryId = "category_" + Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(categoryName)))[..16].ToLowerInvariant();
        var categories = GetOrCreateArray(menu, "categories");
        foreach (var existingCategory in categories.OfType<JsonObject>())
        {
            var existingEntities = GetOrCreateArray(existingCategory, "entities");
            for (var index = existingEntities.Count - 1; index >= 0; index--)
            {
                if (existingEntities[index] is JsonObject entity
                    && string.Equals(entity["type"]?.GetValue<string>(), "ITEM", StringComparison.Ordinal)
                    && string.Equals(entity["id"]?.GetValue<string>(), remoteProductId, StringComparison.Ordinal))
                    existingEntities.RemoveAt(index);
            }
        }
        var category = categories.OfType<JsonObject>()
            .FirstOrDefault(candidate => string.Equals(candidate["id"]?.GetValue<string>(), categoryId, StringComparison.Ordinal));
        if (category is null)
        {
            category = new JsonObject
            {
                ["id"] = categoryId,
                ["title"] = new JsonObject { ["translations"] = new JsonObject { ["en_us"] = categoryName } },
                ["entities"] = new JsonArray()
            };
            categories.Add(category);
        }
        var entities = GetOrCreateArray(category, "entities");
        if (!entities.OfType<JsonObject>().Any(entity =>
                string.Equals(entity["type"]?.GetValue<string>(), "ITEM", StringComparison.Ordinal)
                && string.Equals(entity["id"]?.GetValue<string>(), remoteProductId, StringComparison.Ordinal)))
            entities.Add(new JsonObject { ["type"] = "ITEM", ["id"] = remoteProductId });

        foreach (var menuEntry in GetOrCreateArray(menu, "menus").OfType<JsonObject>())
        {
            var categoryIds = GetOrCreateArray(menuEntry, "category_ids");
            if (!categoryIds.Any(id => string.Equals(id?.GetValue<string>(), categoryId, StringComparison.Ordinal)))
                categoryIds.Add(categoryId);
        }
    }

    private static void RemoveUberMenuItem(JsonObject menu, string remoteProductId)
    {
        var items = GetOrCreateArray(menu, "items");
        for (var index = items.Count - 1; index >= 0; index--)
        {
            if (items[index] is JsonObject item
                && string.Equals(item["id"]?.GetValue<string>(), remoteProductId, StringComparison.Ordinal))
                items.RemoveAt(index);
        }

        foreach (var category in GetOrCreateArray(menu, "categories").OfType<JsonObject>())
        {
            var entities = GetOrCreateArray(category, "entities");
            for (var index = entities.Count - 1; index >= 0; index--)
            {
                if (entities[index] is JsonObject entity
                    && string.Equals(entity["id"]?.GetValue<string>(), remoteProductId, StringComparison.Ordinal))
                    entities.RemoveAt(index);
            }
        }
    }

    private static JsonArray GetOrCreateArray(JsonObject parent, string propertyName)
    {
        if (parent[propertyName] is JsonArray existing) return existing;
        var created = new JsonArray();
        parent[propertyName] = created;
        return created;
    }

    private async Task<string?> AttachWhatsAppCatalogAsync(
        StorefrontChannelConnection connection,
        CancellationToken ct)
    {
        using var metadata = JsonDocument.Parse(connection.ExternalMetadataJson);
        var root = metadata.RootElement;
        if (!root.TryGetProperty("whatsappBusinessAccountId", out var wabaElement)
            || !root.TryGetProperty("catalogId", out var catalogElement)
            || wabaElement.ValueKind != JsonValueKind.String
            || catalogElement.ValueKind != JsonValueKind.String)
            return "WhatsApp catalog metadata is invalid.";

        var wabaId = Uri.EscapeDataString(wabaElement.GetString()!);
        var catalogId = Uri.EscapeDataString(catalogElement.GetString()!);
        var accessToken = Uri.EscapeDataString(
            UnprotectToken(connection.TenantId, connection.Provider, connection.ProtectedAccessToken));
        var apiVersion = _configuration["WhatsApp:ApiVersion"]?.Trim() ?? "v25.0";
        var endpoint = $"https://graph.facebook.com/{Uri.EscapeDataString(apiVersion)}/{wabaId}/product_catalogs"
            + $"?catalog_id={catalogId}&access_token={accessToken}";

        using var request = new HttpRequestMessage(HttpMethod.Post, endpoint);
        using var response = await _httpClientFactory.CreateClient("storefront-channel-sync")
            .SendAsync(request, HttpCompletionOption.ResponseHeadersRead, ct);
        var body = await response.Content.ReadAsStringAsync(ct);
        if (response.IsSuccessStatusCode)
            return null;

        var graphError = ReadMetaGraphError(body);
        return string.IsNullOrWhiteSpace(graphError)
            ? $"WhatsApp catalog attachment returned HTTP {(int)response.StatusCode}."
            : $"WhatsApp catalog attachment failed: {graphError}";
    }

    private string ProtectToken(Guid tenantId, string provider, string token) =>
        Protector(tenantId, provider).Protect(token);

    private string UnprotectToken(Guid tenantId, string provider, string token) =>
        Protector(tenantId, provider).Unprotect(token);

    private IDataProtector Protector(Guid tenantId, string provider) =>
        _dataProtection.CreateProtector("StorefrontChannelAccessToken", tenantId.ToString("N"), provider);

    private IDataProtector ProviderCredentialsProtector(Guid tenantId, string provider) =>
        _dataProtection.CreateProtector("StorefrontChannelProviderCredentials.v1", tenantId.ToString("N"), provider);

    private string ProtectProviderCredentials(Guid tenantId, string provider, string credentialsJson) =>
        ProviderCredentialsProtector(tenantId, provider).Protect(credentialsJson);

    private ProviderSecretCredentials? ReadProviderCredentials(StorefrontChannelConnection connection)
    {
        if (string.IsNullOrWhiteSpace(connection.ProtectedProviderCredentialsJson))
            return null;

        var json = ProviderCredentialsProtector(connection.TenantId, connection.Provider)
            .Unprotect(connection.ProtectedProviderCredentialsJson);
        return JsonSerializer.Deserialize<ProviderSecretCredentials>(json)
            ?? throw new JsonException("Saved provider credentials are invalid.");
    }

    private static string? ReadLegacyJumiaClientId(StorefrontChannelConnection connection)
    {
        var metadata = ParseExternalMetadata(connection.ExternalMetadataJson);
        return ReadMetadataString(metadata, "jumiaClientId");
    }

    private static JsonObject ParseExternalMetadata(string json) =>
        JsonNode.Parse(json) as JsonObject ?? new JsonObject();

    private static void SetMetadataString(JsonObject metadata, string key, string? value)
    {
        if (!string.IsNullOrWhiteSpace(value))
            metadata[key] = value.Trim();
    }

    private static string? ReadMetadataString(JsonObject metadata, string key) =>
        metadata[key] is JsonValue value && value.TryGetValue<string>(out var text) ? text : null;

    private static long? ReadMetadataLong(JsonObject metadata, string key)
    {
        if (metadata[key] is not JsonValue value) return null;
        if (value.TryGetValue<long>(out var number)) return number;
        return value.TryGetValue<int>(out var integer) ? integer : null;
    }

    private static string ReplacePathToken(string path, string name, string value) =>
        path.Replace($"{{{name}}}", Uri.EscapeDataString(value), StringComparison.Ordinal);

    private static string GetProviderName(string provider) =>
        Providers.FirstOrDefault(item => item.Key == provider).Name ?? provider;

    private static StorefrontChannelConnectionDto ToDto(StorefrontChannelConnection connection, string name) =>
        new(connection.Id, connection.VenueId, connection.Provider, name, connection.ExternalAccountId,
            connection.IsActive, connection.CreatedAt, connection.UpdatedAt);

    private sealed record ProviderOptions(
        string BaseUrl, string CreatePath, string UpdatePath, string DeletePath,
        string CreateMethod, string UpdateMethod, string DeleteMethod,
        string AuthHeaderName, string AuthScheme, string RemoteProductIdJsonPath,
        IReadOnlyDictionary<string, string> FieldNames);

    private sealed record ProviderSecretCredentials(
        string? VerifyToken = null,
        string? AppSecret = null,
        string? JumiaClientId = null);

    private enum HttpMethodName { Post, Put, Patch, Delete }
}
