using System.Security.Cryptography;
using System.Text;
using HospitalitySaaS.Api.Authorization;

namespace HospitalitySaaS.Api.Security;

public sealed class TenantCsrfMiddleware
{
    private static readonly HashSet<string> SafeMethods = new(StringComparer.OrdinalIgnoreCase)
    {
        HttpMethods.Get,
        HttpMethods.Head,
        HttpMethods.Options
    };

    private readonly RequestDelegate _next;

    public TenantCsrfMiddleware(RequestDelegate next)
    {
        _next = next;
    }

    public async Task InvokeAsync(HttpContext context)
    {
        var path = context.Request.Path;
        if (!path.StartsWithSegments("/api/v1")
            || path.StartsWithSegments("/api/v1/platform-admin")
            || SafeMethods.Contains(context.Request.Method))
        {
            await _next(context);
            return;
        }

        var markedCookieAuth = TenantAuthCookieService.UsesCookieAuth(context.Request);
        var hasTenantCookie = context.Request.Cookies.ContainsKey(TenantAuthDefaults.AccessCookieName)
            || context.Request.Cookies.ContainsKey(TenantAuthDefaults.RefreshCookieName);
        var isolatedAuthPath = path.StartsWithSegments("/api/v1/riders")
            || path.StartsWithSegments("/api/v1/storefront");
        if (!markedCookieAuth && (!hasTenantCookie || isolatedAuthPath))
        {
            await _next(context);
            return;
        }

        var hasCookie = context.Request.Cookies.TryGetValue(TenantAuthDefaults.CsrfCookieName, out var cookieToken);
        var hasHeader = context.Request.Headers.TryGetValue(TenantAuthDefaults.CsrfHeaderName, out var headerToken);
        if (!hasCookie || !hasHeader || string.IsNullOrEmpty(cookieToken)
            || !CryptographicOperations.FixedTimeEquals(
                Encoding.UTF8.GetBytes(cookieToken),
                Encoding.UTF8.GetBytes(headerToken.ToString())))
        {
            context.Response.StatusCode = StatusCodes.Status403Forbidden;
            await context.Response.WriteAsJsonAsync(
                new { error = "A valid tenant CSRF token is required." },
                context.RequestAborted);
            return;
        }

        await _next(context);
    }
}
