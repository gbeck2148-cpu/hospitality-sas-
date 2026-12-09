using System.Net;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using HospitalitySaaS.Api.Storefront;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class UberEatsIntegrationTests
{
    [Fact]
    public void WebhookSignatureRequiresExactBodyAndUsesSha256Hmac()
    {
        var body = Encoding.UTF8.GetBytes("{\"event_type\":\"orders.notification\"}");
        const string secret = "local-test-secret";
        var signature = Convert.ToHexString(
            System.Security.Cryptography.HMACSHA256.HashData(Encoding.UTF8.GetBytes(secret), body)).ToLowerInvariant();

        Assert.True(UberEatsWebhookSignature.IsValid(body, signature, secret));
        Assert.False(UberEatsWebhookSignature.IsValid(body, signature, "different-secret"));
        Assert.False(UberEatsWebhookSignature.IsValid(Encoding.UTF8.GetBytes("{}"), signature, secret));
        Assert.False(UberEatsWebhookSignature.IsValid(body, "not-hex", secret));
    }

    [Fact]
    public async Task AppAccessTokenIsReusedUntilExpiry()
    {
        var handler = new UberEatsHttpHandler();
        var factory = new TestHttpClientFactory(handler);
        using var cache = new MemoryCache(new MemoryCacheOptions());
        var configuration = new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string, string?>
        {
            ["StorefrontChannels:UberEats:ClientId"] = "test-client",
            ["StorefrontChannels:UberEats:ClientSecret"] = "test-secret",
            ["StorefrontChannels:UberEats:ApiBaseUrl"] = "https://api.uber.com"
        }).Build();
        var api = new UberEatsApiClient(factory, configuration, cache);

        using var first = await api.SendAsync(new HttpRequestMessage(HttpMethod.Get, api.BuildApiUri("/v2/eats/stores/a/menus")), CancellationToken.None);
        using var second = await api.SendAsync(new HttpRequestMessage(HttpMethod.Get, api.BuildApiUri("/v2/eats/stores/a/menus")), CancellationToken.None);

        Assert.Equal(HttpStatusCode.NoContent, first.StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, second.StatusCode);
        Assert.Equal(1, handler.TokenRequestCount);
        Assert.Equal(2, handler.ApiRequestCount);
    }

    private sealed class TestHttpClientFactory(HttpMessageHandler handler) : IHttpClientFactory
    {
        public HttpClient CreateClient(string name) => new(handler, disposeHandler: false);
    }

    private sealed class UberEatsHttpHandler : HttpMessageHandler
    {
        public int TokenRequestCount { get; private set; }
        public int ApiRequestCount { get; private set; }

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            if (request.RequestUri?.AbsolutePath == "/oauth/v2/token")
            {
                TokenRequestCount++;
                var form = await request.Content!.ReadAsStringAsync(cancellationToken);
                Assert.Contains("grant_type", form);
                Assert.Contains("client_credentials", form);
                return new HttpResponseMessage(HttpStatusCode.OK)
                {
                    Content = new StringContent(
                        JsonSerializer.Serialize(new { access_token = "test-app-token", expires_in = 2592000 }),
                        Encoding.UTF8,
                        "application/json")
                };
            }

            ApiRequestCount++;
            Assert.Equal(new AuthenticationHeaderValue("Bearer", "test-app-token"), request.Headers.Authorization);
            return new HttpResponseMessage(HttpStatusCode.NoContent);
        }
    }
}
