using HospitalitySaaS.Api.Authorization;
using HospitalitySaaS.Api.Security;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class TenantCsrfMiddlewareTests
{
    [Fact]
    public async Task RejectsCookieAuthenticatedWriteWithoutMatchingCsrfToken()
    {
        var context = CreateRequest();
        context.Request.Headers[TenantAuthDefaults.CookieAuthHeaderName] = TenantAuthDefaults.CookieAuthHeaderValue;
        context.Request.Headers.Cookie = $"{TenantAuthDefaults.CsrfCookieName}=cookie-token";
        context.Request.Headers[TenantAuthDefaults.CsrfHeaderName] = "different-token";
        var nextCalled = false;
        var middleware = new TenantCsrfMiddleware(_ =>
        {
            nextCalled = true;
            return Task.CompletedTask;
        });

        await middleware.InvokeAsync(context);

        Assert.False(nextCalled);
        Assert.Equal(StatusCodes.Status403Forbidden, context.Response.StatusCode);
    }

    [Fact]
    public async Task AllowsCookieAuthenticatedWriteWithMatchingCsrfToken()
    {
        var context = CreateRequest();
        context.Request.Headers[TenantAuthDefaults.CookieAuthHeaderName] = TenantAuthDefaults.CookieAuthHeaderValue;
        context.Request.Headers.Cookie = $"{TenantAuthDefaults.CsrfCookieName}=cookie-token";
        context.Request.Headers[TenantAuthDefaults.CsrfHeaderName] = "cookie-token";
        var nextCalled = false;
        var middleware = new TenantCsrfMiddleware(_ =>
        {
            nextCalled = true;
            return Task.CompletedTask;
        });

        await middleware.InvokeAsync(context);

        Assert.True(nextCalled);
    }

    [Fact]
    public async Task LeavesExplicitBearerApiWritesOutsideCookieCsrfFlow()
    {
        var context = CreateRequest();
        context.Request.Headers.Authorization = "Bearer external-client-token";
        var nextCalled = false;
        var middleware = new TenantCsrfMiddleware(_ =>
        {
            nextCalled = true;
            return Task.CompletedTask;
        });

        await middleware.InvokeAsync(context);

        Assert.True(nextCalled);
    }

    [Fact]
    public void IssuesHttpOnlySecureStrictCookiesWithNarrowPaths()
    {
        var configuration = new ConfigurationBuilder().Build();
        var service = new TenantAuthCookieService(configuration);
        var context = new DefaultHttpContext();

        service.SetAuthCookies(
            context.Response,
            "access-token",
            DateTimeOffset.UtcNow.AddMinutes(15),
            "refresh-token");

        var cookieHeaders = context.Response.Headers["Set-Cookie"].ToArray();
        Assert.Equal(2, cookieHeaders.Length);
        Assert.Contains(cookieHeaders, cookie => cookie is not null
            && cookie.Contains($"{TenantAuthDefaults.AccessCookieName}=", StringComparison.Ordinal)
            && cookie.Contains($"Path={TenantAuthDefaults.AccessCookiePath}", StringComparison.OrdinalIgnoreCase)
            && cookie.Contains("httponly", StringComparison.OrdinalIgnoreCase)
            && cookie.Contains("secure", StringComparison.OrdinalIgnoreCase)
            && cookie.Contains("samesite=strict", StringComparison.OrdinalIgnoreCase));
        Assert.Contains(cookieHeaders, cookie => cookie is not null
            && cookie.Contains($"{TenantAuthDefaults.RefreshCookieName}=", StringComparison.Ordinal)
            && cookie.Contains($"Path={TenantAuthDefaults.RefreshCookiePath}", StringComparison.OrdinalIgnoreCase)
            && cookie.Contains("httponly", StringComparison.OrdinalIgnoreCase)
            && cookie.Contains("secure", StringComparison.OrdinalIgnoreCase)
            && cookie.Contains("samesite=strict", StringComparison.OrdinalIgnoreCase));
    }

    private static DefaultHttpContext CreateRequest()
    {
        var context = new DefaultHttpContext();
        context.Request.Path = "/api/v1/orders";
        context.Request.Method = HttpMethods.Post;
        return context;
    }
}
