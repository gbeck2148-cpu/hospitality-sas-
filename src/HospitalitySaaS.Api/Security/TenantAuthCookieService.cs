using HospitalitySaaS.Api.Authorization;

namespace HospitalitySaaS.Api.Security;

public sealed class TenantAuthCookieService(IConfiguration configuration)
{
    public static bool UsesCookieAuth(HttpRequest request) =>
        request.Headers.TryGetValue(TenantAuthDefaults.CookieAuthHeaderName, out var value)
        && string.Equals(value.ToString(), TenantAuthDefaults.CookieAuthHeaderValue, StringComparison.OrdinalIgnoreCase);

    public string? GetRefreshToken(HttpRequest request) =>
        request.Cookies.TryGetValue(TenantAuthDefaults.RefreshCookieName, out var token) ? token : null;

    public void SetAuthCookies(
        HttpResponse response,
        string accessToken,
        DateTimeOffset accessTokenExpiresAt,
        string refreshToken)
    {
        response.Headers["Cache-Control"] = "no-store";
        var refreshExpiryDays = configuration.GetValue<int?>("Jwt:RefreshTokenExpiryDays") ?? 30;
        if (refreshExpiryDays <= 0)
            throw new InvalidOperationException("Jwt:RefreshTokenExpiryDays must be positive.");

        response.Cookies.Append(
            TenantAuthDefaults.AccessCookieName,
            accessToken,
            new CookieOptions
            {
                HttpOnly = true,
                Secure = true,
                SameSite = SameSiteMode.Strict,
                Path = TenantAuthDefaults.AccessCookiePath,
                Expires = accessTokenExpiresAt,
                IsEssential = true
            });

        response.Cookies.Append(
            TenantAuthDefaults.RefreshCookieName,
            refreshToken,
            new CookieOptions
            {
                HttpOnly = true,
                Secure = true,
                SameSite = SameSiteMode.Strict,
                Path = TenantAuthDefaults.RefreshCookiePath,
                Expires = DateTimeOffset.UtcNow.AddDays(refreshExpiryDays),
                IsEssential = true
            });
    }

    public static void ClearAuthCookies(HttpResponse response)
    {
        response.Headers["Cache-Control"] = "no-store";
        response.Cookies.Delete(
            TenantAuthDefaults.AccessCookieName,
            new CookieOptions
            {
                HttpOnly = true,
                Secure = true,
                SameSite = SameSiteMode.Strict,
                Path = TenantAuthDefaults.AccessCookiePath
            });
        response.Cookies.Delete(
            TenantAuthDefaults.RefreshCookieName,
            new CookieOptions
            {
                HttpOnly = true,
                Secure = true,
                SameSite = SameSiteMode.Strict,
                Path = TenantAuthDefaults.RefreshCookiePath
            });
    }
}
