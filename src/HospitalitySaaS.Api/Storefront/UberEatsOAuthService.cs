using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Serialization;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.WebUtilities;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Api.Storefront;

public sealed record UberEatsOAuthSessionDto(Guid Id, string Status, DateTimeOffset ExpiresAt);
public sealed record UberEatsStoreDto(string StoreId, string Name, string? Address);
public sealed record UberEatsOAuthStartResult(string? AuthorizeUrl, UberEatsOAuthSessionDto? Session, string? Error);
public sealed record UberEatsOAuthResult(bool Success, string? Error);

public sealed class UberEatsOAuthService
{
    private readonly AppDbContext _db;
    private readonly ITenantContext _tenantContext;
    private readonly IDataProtectionProvider _dataProtection;
    private readonly IHttpClientFactory _httpClientFactory;
    private readonly IConfiguration _configuration;
    private readonly StorefrontChannelSyncService _channelSync;

    public UberEatsOAuthService(
        AppDbContext db,
        ITenantContext tenantContext,
        IDataProtectionProvider dataProtection,
        IHttpClientFactory httpClientFactory,
        IConfiguration configuration,
        StorefrontChannelSyncService channelSync)
    {
        _db = db;
        _tenantContext = tenantContext;
        _dataProtection = dataProtection;
        _httpClientFactory = httpClientFactory;
        _configuration = configuration;
        _channelSync = channelSync;
    }

    public async Task<UberEatsOAuthStartResult> StartAsync(Guid venueId, CancellationToken ct)
    {
        if (_tenantContext.TenantId is not Guid tenantId)
            return new UberEatsOAuthStartResult(null, null, "No tenant resolved for this request.");
        if (!TryGetConfiguration(out var clientId, out _, out var redirectUri, out _, out var error))
            return new UberEatsOAuthStartResult(null, null, error);
        if (!await _db.Venues.AnyAsync(venue => venue.Id == venueId, ct))
            return new UberEatsOAuthStartResult(null, null, "The selected venue was not found.");

        var now = DateTimeOffset.UtcNow;
        await _db.StorefrontChannelOAuthSessions
            .Where(item => item.ExpiresAt < now.AddDays(-1))
            .ExecuteDeleteAsync(ct);
        var session = new StorefrontChannelOAuthSession
        {
            Id = Guid.NewGuid(),
            TenantId = tenantId,
            VenueId = venueId,
            Status = "pending",
            ExpiresAt = now.AddMinutes(15),
            CreatedAt = now,
            UpdatedAt = now
        };
        _db.StorefrontChannelOAuthSessions.Add(session);
        await _db.SaveChangesAsync(ct);

        var state = StateProtector().Protect(JsonSerializer.Serialize(new OAuthState(
            session.Id, tenantId, venueId, session.ExpiresAt)));
        var authorizeUrl = QueryHelpers.AddQueryString(GetAuthUri("/oauth/v2/authorize").AbsoluteUri, new Dictionary<string, string?>
        {
            ["client_id"] = clientId,
            ["response_type"] = "code",
            ["redirect_uri"] = redirectUri,
            ["scope"] = "eats.pos_provisioning",
            ["state"] = state
        });

        return new UberEatsOAuthStartResult(authorizeUrl, ToDto(session), null);
    }

    public async Task<string> CompleteCallbackAsync(string? code, string? state, string? providerError, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(state) || state.Length > 16_384 || !TryReadState(state, out var oauthState))
            return BuildFrontendReturn(null, "invalid_state");

        _tenantContext.Set(oauthState.TenantId, "uber-eats-oauth");
        var session = await _db.StorefrontChannelOAuthSessions
            .FirstOrDefaultAsync(item => item.Id == oauthState.SessionId
                && item.TenantId == oauthState.TenantId
                && item.VenueId == oauthState.VenueId
                && item.Status == "pending"
                && item.ExpiresAt > DateTimeOffset.UtcNow
                && item.ExpiresAt == oauthState.ExpiresAt, ct);
        if (session is null)
            return BuildFrontendReturn(null, "expired_or_used");

        if (!string.IsNullOrWhiteSpace(providerError) || string.IsNullOrWhiteSpace(code) || code.Length > 8192)
        {
            session.Status = "failed";
            session.UpdatedAt = DateTimeOffset.UtcNow;
            await _db.SaveChangesAsync(ct);
            return BuildFrontendReturn(null, "authorization_denied");
        }

        var claimed = await _db.StorefrontChannelOAuthSessions
            .Where(item => item.Id == session.Id && item.Status == "pending")
            .ExecuteUpdateAsync(update => update
                .SetProperty(item => item.Status, "exchanging")
                .SetProperty(item => item.UpdatedAt, DateTimeOffset.UtcNow), ct);
        if (claimed != 1)
            return BuildFrontendReturn(null, "expired_or_used");

        try
        {
            if (!TryGetConfiguration(out var clientId, out var clientSecret, out var redirectUri, out _, out _))
                return await FailSessionAndReturnAsync(session.Id, "configuration_error", ct);

            var token = await ExchangeAuthorizationCodeAsync(clientId, clientSecret, redirectUri, code, ct);
            if (string.IsNullOrWhiteSpace(token.AccessToken) || token.ExpiresIn <= 0)
                throw new JsonException("Uber Eats OAuth returned an invalid access token.");
            session.ProtectedAccessToken = TokenProtector(session.TenantId, session.Id).Protect(token.AccessToken);
            session.Status = "authorized";
            session.ExpiresAt = DateTimeOffset.UtcNow.AddMinutes(15);
            session.UpdatedAt = DateTimeOffset.UtcNow;
            await _db.SaveChangesAsync(ct);
            return BuildFrontendReturn(session.Id, null, session.VenueId);
        }
        catch (HttpRequestException)
        {
            return await FailSessionAndReturnAsync(session.Id, "token_exchange_failed", ct);
        }
        catch (JsonException)
        {
            return await FailSessionAndReturnAsync(session.Id, "invalid_token_response", ct);
        }
    }

    public async Task<(IReadOnlyList<UberEatsStoreDto>? Stores, string? Error)> GetStoresAsync(
        Guid sessionId, CancellationToken ct)
    {
        var session = await GetAuthorizedSessionAsync(sessionId, ct);
        if (session is null)
            return (null, "The Uber Eats authorization session is no longer available. Connect again.");

        var token = TokenProtector(session.TenantId, session.Id).Unprotect(session.ProtectedAccessToken!);
        return await GetStoresWithTokenAsync(token, ct);
    }

    private async Task<(IReadOnlyList<UberEatsStoreDto>? Stores, string? Error)> GetStoresWithTokenAsync(
        string token, CancellationToken ct)
    {
        using var request = new HttpRequestMessage(HttpMethod.Get, new Uri(GetApiBaseUri(), "/v1/eats/stores"));
        request.Headers.Authorization = new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", token);
        using var response = await _httpClientFactory.CreateClient("UberEats")
            .SendAsync(request, HttpCompletionOption.ResponseHeadersRead, ct);
        if (!response.IsSuccessStatusCode)
            return (null, $"Uber Eats could not list stores (HTTP {(int)response.StatusCode}).");

        var payload = await response.Content.ReadAsStringAsync(ct);
        return (ParseStores(payload), null);
    }

    public async Task<UberEatsOAuthResult> ActivateStoreAsync(
        Guid sessionId, string storeId, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(storeId) || storeId.Trim().Length > 200)
            return new UberEatsOAuthResult(false, "A valid Uber Eats store ID is required.");

        var session = await GetAuthorizedSessionAsync(sessionId, ct);
        if (session is null)
            return new UberEatsOAuthResult(false, "The Uber Eats authorization session is no longer available. Connect again.");

        var token = TokenProtector(session.TenantId, session.Id).Unprotect(session.ProtectedAccessToken!);
        var (stores, storeError) = await GetStoresWithTokenAsync(token, ct);
        if (stores is null)
            return new UberEatsOAuthResult(false, storeError);
        if (!stores.Any(store => string.Equals(store.StoreId, storeId.Trim(), StringComparison.Ordinal)))
            return new UberEatsOAuthResult(false, "Select a store returned by the current Uber Eats authorization.");

        var connection = await _db.StorefrontChannelConnections.FirstOrDefaultAsync(
            item => item.VenueId == session.VenueId && item.Provider == "uber_eats" && item.IsActive, ct);
        if (connection is not null && !string.Equals(connection.ExternalAccountId, storeId.Trim(), StringComparison.Ordinal))
            return new UberEatsOAuthResult(false, "Disconnect the existing Uber Eats store before connecting a different one.");

        var activationUri = new Uri(GetApiBaseUri(),
            $"/v1/eats/stores/{Uri.EscapeDataString(storeId.Trim())}/pos_data");
        using var request = new HttpRequestMessage(HttpMethod.Post, activationUri)
        {
            Content = JsonContent.Create(new
            {
                integrator_store_id = session.VenueId.ToString("N"),
                integration_enabled = true
            })
        };
        request.Headers.Authorization = new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", token);
        using var response = await _httpClientFactory.CreateClient("UberEats")
            .SendAsync(request, HttpCompletionOption.ResponseHeadersRead, ct);
        if (!response.IsSuccessStatusCode)
            return new UberEatsOAuthResult(false, $"Uber Eats store provisioning failed (HTTP {(int)response.StatusCode}).");

        var (configured, error) = await _channelSync.ConnectUberEatsStoreAsync(session.VenueId, storeId.Trim(), ct);
        if (configured is null)
            return new UberEatsOAuthResult(false, error ?? "The store was provisioned but the local channel could not be saved.");

        session.Status = "activated";
        session.ProtectedAccessToken = null;
        session.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        return new UberEatsOAuthResult(true, null);
    }

    private async Task<StorefrontChannelOAuthSession?> GetAuthorizedSessionAsync(Guid sessionId, CancellationToken ct)
    {
        return await _db.StorefrontChannelOAuthSessions.FirstOrDefaultAsync(
            item => item.Id == sessionId
                && item.Status == "authorized"
                && item.ExpiresAt > DateTimeOffset.UtcNow, ct);
    }

    private async Task<UberTokenResponse> ExchangeAuthorizationCodeAsync(
        string clientId, string clientSecret, string redirectUri, string code, CancellationToken ct)
    {
        using var request = new HttpRequestMessage(HttpMethod.Post, GetAuthUri("/oauth/v2/token"))
        {
            Content = new FormUrlEncodedContent(new Dictionary<string, string>
            {
                ["client_id"] = clientId,
                ["client_secret"] = clientSecret,
                ["grant_type"] = "authorization_code",
                ["redirect_uri"] = redirectUri,
                ["code"] = code
            })
        };
        using var response = await _httpClientFactory.CreateClient("UberEats")
            .SendAsync(request, HttpCompletionOption.ResponseHeadersRead, ct);
        if (!response.IsSuccessStatusCode)
            throw new HttpRequestException($"Uber Eats OAuth token exchange returned HTTP {(int)response.StatusCode}.");
        return await response.Content.ReadFromJsonAsync<UberTokenResponse>(cancellationToken: ct)
            ?? throw new JsonException("Uber Eats OAuth token response was empty.");
    }

    private async Task<string> FailSessionAndReturnAsync(Guid sessionId, string error, CancellationToken ct)
    {
        var session = await _db.StorefrontChannelOAuthSessions.FirstOrDefaultAsync(item => item.Id == sessionId, ct);
        if (session is not null)
        {
            session.Status = "failed";
            session.ProtectedAccessToken = null;
            session.UpdatedAt = DateTimeOffset.UtcNow;
            await _db.SaveChangesAsync(ct);
        }
        return BuildFrontendReturn(null, error);
    }

    private static IReadOnlyList<UberEatsStoreDto> ParseStores(string payload)
    {
        using var document = JsonDocument.Parse(payload);
        var root = document.RootElement;
        var stores = root.ValueKind == JsonValueKind.Array
            ? root
            : root.TryGetProperty("stores", out var storeArray) ? storeArray : default;
        if (stores.ValueKind != JsonValueKind.Array)
            throw new JsonException("Uber Eats store response did not contain a store list.");

        var results = new List<UberEatsStoreDto>();
        foreach (var store in stores.EnumerateArray())
        {
            if (!TryGetString(store, "store_id", out var id)
                && !TryGetString(store, "id", out id))
                continue;
            var name = TryGetString(store, "name", out var storeName) ? storeName : id;
            var address = store.TryGetProperty("location", out var location)
                ? GetAddress(location)
                : null;
            results.Add(new UberEatsStoreDto(id, name, address));
        }
        return results;
    }

    private static string? GetAddress(JsonElement location)
    {
        if (TryGetString(location, "address", out var address)) return address;
        if (location.ValueKind != JsonValueKind.Object) return null;
        var parts = new[] { "address_line_1", "city", "state", "postal_code", "country" }
            .Select(key => TryGetString(location, key, out var value) ? value : null)
            .Where(value => !string.IsNullOrWhiteSpace(value));
        var result = string.Join(", ", parts);
        return result.Length == 0 ? null : result;
    }

    private static bool TryGetString(JsonElement element, string propertyName, out string value)
    {
        value = "";
        if (element.ValueKind != JsonValueKind.Object
            || !element.TryGetProperty(propertyName, out var property)
            || property.ValueKind != JsonValueKind.String)
            return false;
        value = property.GetString()?.Trim() ?? "";
        return value.Length > 0;
    }

    private bool TryGetConfiguration(
        out string clientId, out string clientSecret, out string redirectUri, out string frontendUrl, out string? error)
    {
        clientId = _configuration["StorefrontChannels:UberEats:ClientId"]?.Trim() ?? "";
        clientSecret = _configuration["StorefrontChannels:UberEats:ClientSecret"]?.Trim() ?? "";
        redirectUri = _configuration["StorefrontChannels:UberEats:RedirectUri"]?.Trim() ?? "";
        frontendUrl = _configuration["StorefrontChannels:UberEats:FrontendUrl"]?.Trim() ?? "";
        if (clientId.Length == 0 || clientSecret.Length == 0
            || !IsHttpsUrl(redirectUri) || !IsHttpsUrl(frontendUrl))
        {
            error = "Uber Eats OAuth ClientId, ClientSecret, HTTPS RedirectUri, and HTTPS FrontendUrl must be configured.";
            return false;
        }
        error = null;
        return true;
    }

    private Uri GetApiBaseUri()
    {
        var value = _configuration["StorefrontChannels:UberEats:ApiBaseUrl"]?.Trim();
        if (string.IsNullOrWhiteSpace(value)) value = "https://api.uber.com";
        if (!Uri.TryCreate(value, UriKind.Absolute, out var uri) || uri.Scheme != Uri.UriSchemeHttps)
            throw new InvalidOperationException("StorefrontChannels:UberEats:ApiBaseUrl must be an absolute HTTPS URL.");
        return new Uri(uri.AbsoluteUri.TrimEnd('/') + "/", UriKind.Absolute);
    }

    private Uri GetAuthUri(string path)
    {
        var value = _configuration["StorefrontChannels:UberEats:AuthBaseUrl"]?.Trim();
        if (string.IsNullOrWhiteSpace(value)) value = "https://auth.uber.com";
        if (!Uri.TryCreate(value, UriKind.Absolute, out var uri) || uri.Scheme != Uri.UriSchemeHttps)
            throw new InvalidOperationException("StorefrontChannels:UberEats:AuthBaseUrl must be an absolute HTTPS URL.");
        return new Uri(uri, path.TrimStart('/'));
    }

    private string BuildFrontendReturn(Guid? sessionId, string? error, Guid? venueId = null)
    {
        var frontendUrl = _configuration["StorefrontChannels:UberEats:FrontendUrl"]?.Trim();
        if (!IsHttpsUrl(frontendUrl))
            throw new InvalidOperationException("StorefrontChannels:UberEats:FrontendUrl must be an absolute HTTPS URL.");
        var destination = new Uri(new Uri(frontendUrl!), "/settings/integrations");
        var parameters = new Dictionary<string, string?>();
        if (sessionId.HasValue) parameters["uberEatsSessionId"] = sessionId.Value.ToString();
        if (venueId.HasValue) parameters["uberEatsVenueId"] = venueId.Value.ToString();
        if (!string.IsNullOrWhiteSpace(error)) parameters["uberEatsError"] = error;
        return QueryHelpers.AddQueryString(destination.AbsoluteUri, parameters);
    }

    private bool TryReadState(string state, out OAuthState value)
    {
        value = default!;
        try
        {
            value = JsonSerializer.Deserialize<OAuthState>(StateProtector().Unprotect(state))!;
            return value is not null
                && value.SessionId != Guid.Empty
                && value.TenantId != Guid.Empty
                && value.VenueId != Guid.Empty
                && value.ExpiresAt > DateTimeOffset.UtcNow;
        }
        catch (CryptographicException)
        {
            return false;
        }
        catch (JsonException)
        {
            return false;
        }
    }

    private IDataProtector StateProtector() =>
        _dataProtection.CreateProtector("StorefrontUberEatsOAuthState");

    private IDataProtector TokenProtector(Guid tenantId, Guid sessionId) =>
        _dataProtection.CreateProtector("StorefrontUberEatsOAuthToken", tenantId.ToString("N"), sessionId.ToString("N"));

    private static bool IsHttpsUrl(string? value) =>
        Uri.TryCreate(value, UriKind.Absolute, out var uri) && uri.Scheme == Uri.UriSchemeHttps;

    private static UberEatsOAuthSessionDto ToDto(StorefrontChannelOAuthSession session) =>
        new(session.Id, session.Status, session.ExpiresAt);

    private sealed record OAuthState(Guid SessionId, Guid TenantId, Guid VenueId, DateTimeOffset ExpiresAt);

    private sealed record UberTokenResponse(
        [property: JsonPropertyName("access_token")] string AccessToken,
        [property: JsonPropertyName("expires_in")] int ExpiresIn);
}
