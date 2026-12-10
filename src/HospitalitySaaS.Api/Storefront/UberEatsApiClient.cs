using System.Net.Http.Headers;
using System.Text.Json;
using System.Text.Json.Serialization;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Primitives;

namespace HospitalitySaaS.Api.Storefront;

public sealed class UberEatsApiClient : IDisposable
{
    private readonly IHttpClientFactory _httpClientFactory;
    private readonly IConfiguration _configuration;
    private readonly IMemoryCache _cache;
    private readonly SemaphoreSlim _tokenLock = new(1, 1);
    private readonly string _cacheKey = $"uber-eats-app-token:{Guid.NewGuid():N}";
    private readonly IDisposable _configurationChangeSubscription;

    public UberEatsApiClient(
        IHttpClientFactory httpClientFactory,
        IConfiguration configuration,
        IMemoryCache cache)
    {
        _httpClientFactory = httpClientFactory;
        _configuration = configuration;
        _cache = cache;
        _configurationChangeSubscription = ChangeToken.OnChange(
            _configuration.GetReloadToken,
            () => _cache.Remove(_cacheKey));
    }

    private Uri BuildAuthUri(string path)
    {
        var baseUrl = _configuration["StorefrontChannels:UberEats:AuthBaseUrl"]?.Trim();
        if (string.IsNullOrWhiteSpace(baseUrl)) baseUrl = "https://auth.uber.com";
        if (!Uri.TryCreate(baseUrl, UriKind.Absolute, out var baseUri)
            || baseUri.Scheme != Uri.UriSchemeHttps)
            throw new InvalidOperationException("StorefrontChannels:UberEats:AuthBaseUrl must be an absolute HTTPS URL.");
        return new Uri(baseUri, path.TrimStart('/'));
    }

    public Uri BuildApiUri(string path)
    {
        var baseUrl = _configuration["StorefrontChannels:UberEats:ApiBaseUrl"]?.Trim();
        if (string.IsNullOrWhiteSpace(baseUrl)) baseUrl = "https://api.uber.com";
        if (!Uri.TryCreate(baseUrl, UriKind.Absolute, out var baseUri)
            || baseUri.Scheme != Uri.UriSchemeHttps)
            throw new InvalidOperationException("StorefrontChannels:UberEats:ApiBaseUrl must be an absolute HTTPS URL.");
        return new Uri(baseUri, path.TrimStart('/'));
    }

    public async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
    {
        var token = await GetAccessTokenAsync(ct);
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token);
        return await _httpClientFactory.CreateClient("UberEats")
            .SendAsync(request, HttpCompletionOption.ResponseHeadersRead, ct);
    }

    public async Task<string> GetOrderJsonAsync(string resourceHref, CancellationToken ct)
    {
        if (!Uri.TryCreate(resourceHref, UriKind.RelativeOrAbsolute, out var href))
            throw new InvalidOperationException("Uber Eats order webhook contained an invalid resource URL.");
        var uri = href.IsAbsoluteUri ? href : BuildApiUri(resourceHref);
        var apiRoot = BuildApiUri("/");
        if (uri.Scheme != Uri.UriSchemeHttps || !string.Equals(uri.Authority, apiRoot.Authority, StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("Uber Eats order resource URL is outside the configured API host.");
        using var request = new HttpRequestMessage(HttpMethod.Get, uri);
        using var response = await SendAsync(request, ct);
        if (!response.IsSuccessStatusCode)
            throw new HttpRequestException($"Uber Eats order lookup returned HTTP {(int)response.StatusCode}.");
        return await response.Content.ReadAsStringAsync(ct);
    }

    private async Task<string> GetAccessTokenAsync(CancellationToken ct)
    {
        if (_cache.TryGetValue<string>(_cacheKey, out var cached) && !string.IsNullOrWhiteSpace(cached))
            return cached;

        await _tokenLock.WaitAsync(ct);
        try
        {
            if (_cache.TryGetValue<string>(_cacheKey, out cached) && !string.IsNullOrWhiteSpace(cached))
                return cached;

            var clientId = _configuration["StorefrontChannels:UberEats:ClientId"]?.Trim();
            var clientSecret = _configuration["StorefrontChannels:UberEats:ClientSecret"]?.Trim();
            if (string.IsNullOrWhiteSpace(clientId) || string.IsNullOrWhiteSpace(clientSecret))
                throw new InvalidOperationException("Uber Eats app ClientId and ClientSecret are not configured.");

            var scopes = _configuration["StorefrontChannels:UberEats:Scopes"]?.Trim();
            if (string.IsNullOrWhiteSpace(scopes))
                scopes = "eats.store eats.order eats.store.orders.read";

            using var content = new MultipartFormDataContent
            {
                { new StringContent(clientId), "client_id" },
                { new StringContent(clientSecret), "client_secret" },
                { new StringContent("client_credentials"), "grant_type" },
                { new StringContent(scopes), "scope" }
            };
            using var response = await _httpClientFactory.CreateClient("UberEats")
                .PostAsync(BuildAuthUri("/oauth/v2/token"), content, ct);
            if (!response.IsSuccessStatusCode)
                throw new HttpRequestException($"Uber Eats app token request returned HTTP {(int)response.StatusCode}.");

            var token = await response.Content.ReadFromJsonAsync<UberAppToken>(cancellationToken: ct);
            if (token is null || string.IsNullOrWhiteSpace(token.AccessToken) || token.ExpiresIn <= 0)
                throw new JsonException("Uber Eats returned an invalid app access token.");

            if (token.ExpiresIn > 60)
                _cache.Set(_cacheKey, token.AccessToken, TimeSpan.FromSeconds(token.ExpiresIn - 60));
            return token.AccessToken;
        }
        finally
        {
            _tokenLock.Release();
        }
    }

    private sealed record UberAppToken(
        [property: JsonPropertyName("access_token")] string AccessToken,
        [property: JsonPropertyName("expires_in")] int ExpiresIn);

    public void Dispose()
    {
        _configurationChangeSubscription.Dispose();
        _tokenLock.Dispose();
    }
}
