namespace HospitalitySaaS.Api.Authorization;

public static class TenantAuthDefaults
{
    public const string CookieAuthHeaderName = "X-Tenant-Auth";
    public const string CookieAuthHeaderValue = "cookie";
    public const string AccessCookieName = "tenant_access_token";
    public const string RefreshCookieName = "tenant_refresh_token";
    public const string CsrfCookieName = "tenant_csrf";
    public const string CsrfHeaderName = "X-Tenant-CSRF";
    public const string AccessCookiePath = "/api/v1";
    public const string RefreshCookiePath = "/api/v1/auth";
    public const string CsrfCookiePath = "/api/v1";
}
