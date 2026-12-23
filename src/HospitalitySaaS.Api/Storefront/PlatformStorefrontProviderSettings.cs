using System.Text.Json;
using HospitalitySaaS.Application.PlatformAdmin;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;

namespace HospitalitySaaS.Api.Storefront;

public sealed record PlatformStorefrontProviderSettingsDto(
    IReadOnlyDictionary<string, string> Values,
    IReadOnlyCollection<string> ConfiguredSecrets,
    IReadOnlyCollection<string> StoredSecrets,
    IReadOnlyDictionary<string, bool> ProviderReady,
    DateTimeOffset? UpdatedAt);

public sealed record UpdatePlatformStorefrontProviderSettingsRequest(
    IReadOnlyDictionary<string, string?> Values,
    IReadOnlyCollection<string>? ClearSecrets = null);

public sealed class PlatformStorefrontConfigurationProvider : ConfigurationProvider
{
    private DateTimeOffset? _updatedAt;

    public bool Replace(IReadOnlyDictionary<string, string> values, DateTimeOffset? updatedAt)
    {
        if (_updatedAt == updatedAt)
            return false;

        Data.Clear();
        foreach (var (key, value) in values)
            Data[key] = value;
        _updatedAt = updatedAt;
        OnReload();
        return true;
    }
}

public sealed class PlatformStorefrontConfigurationSource(
    PlatformStorefrontConfigurationProvider provider) : IConfigurationSource
{
    public IConfigurationProvider Build(IConfigurationBuilder builder) => provider;
}

public sealed class PlatformStorefrontProviderSettingsService
{
    private static readonly string[] AllowedKeys =
    [
        "WhatsApp:ApiVersion",
        "StorefrontChannels:Providers:jumia:Enabled",
        "StorefrontChannels:Providers:jumia:BaseUrl",
        "StorefrontChannels:Providers:jumia:CreatePath",
        "StorefrontChannels:Providers:jumia:UpdatePath",
        "StorefrontChannels:Providers:jumia:DeletePath",
        "StorefrontChannels:Providers:jumia:CreateMethod",
        "StorefrontChannels:Providers:jumia:UpdateMethod",
        "StorefrontChannels:Providers:jumia:DeleteMethod",
        "StorefrontChannels:Providers:jumia:AuthHeaderName",
        "StorefrontChannels:Providers:jumia:AuthScheme",
        "StorefrontChannels:Providers:jumia:RemoteProductIdJsonPath",
        "StorefrontChannels:Providers:jumia:TokenPath",
        "StorefrontChannels:Providers:bolt_food:Enabled",
        "StorefrontChannels:Providers:bolt_food:BaseUrl",
        "StorefrontChannels:Providers:bolt_food:CreatePath",
        "StorefrontChannels:Providers:bolt_food:UpdatePath",
        "StorefrontChannels:Providers:bolt_food:DeletePath",
        "StorefrontChannels:Providers:bolt_food:CreateMethod",
        "StorefrontChannels:Providers:bolt_food:UpdateMethod",
        "StorefrontChannels:Providers:bolt_food:DeleteMethod",
        "StorefrontChannels:Providers:bolt_food:AuthHeaderName",
        "StorefrontChannels:Providers:bolt_food:AuthScheme",
        "StorefrontChannels:Providers:bolt_food:RemoteProductIdJsonPath",
        "StorefrontChannels:UberEats:ClientId",
        "StorefrontChannels:UberEats:ClientSecret",
        "StorefrontChannels:UberEats:RedirectUri",
        "StorefrontChannels:UberEats:FrontendUrl",
        "StorefrontChannels:UberEats:ApiBaseUrl",
        "StorefrontChannels:UberEats:AuthBaseUrl",
        "StorefrontChannels:UberEats:Scopes",
        "Oauth:Google:ClientId",
        "Oauth:Google:ClientSecret"
    ];

    private static readonly string[] SecretKeys =
    [
        "StorefrontChannels:UberEats:ClientSecret",
        "Oauth:Google:ClientSecret"
    ];

    private static readonly string[] RetiredTenantKeys =
    [
        "WhatsApp:VerifyToken",
        "WhatsApp:AppSecret",
        "StorefrontChannels:Providers:jumia:BusinessClientCodes",
        "StorefrontChannels:Providers:jumia:BrandCode",
        "StorefrontChannels:Providers:jumia:BrandName",
        "StorefrontChannels:Providers:jumia:CategoryCode",
        "StorefrontChannels:Providers:jumia:CategoryName"
    ];

    private readonly AppDbContext _db;
    private readonly IConfiguration _configuration;
    private readonly IDataProtector _protector;
    private readonly PlatformStorefrontConfigurationProvider _configurationProvider;
    private readonly PlatformAdminAuditLogger _auditLogger;

    public PlatformStorefrontProviderSettingsService(
        AppDbContext db,
        IConfiguration configuration,
        IDataProtectionProvider dataProtectionProvider,
        PlatformStorefrontConfigurationProvider configurationProvider,
        PlatformAdminAuditLogger auditLogger)
    {
        _db = db;
        _configuration = configuration;
        _protector = dataProtectionProvider.CreateProtector("HospitalitySaaS.PlatformStorefrontProviderSettings.v1");
        _configurationProvider = configurationProvider;
        _auditLogger = auditLogger;
    }

    public async Task<PlatformStorefrontProviderSettingsDto> GetAsync(CancellationToken ct)
    {
        var stored = await ReadStoredSettingsAsync(ct);
        _configurationProvider.Replace(stored.Values, stored.UpdatedAt);
        return BuildDto(stored.UpdatedAt, stored.Values);
    }

    public async Task<(bool Success, string? Error, PlatformStorefrontProviderSettingsDto? Settings)> UpdateAsync(
        Guid actorAdminId,
        UpdatePlatformStorefrontProviderSettingsRequest request,
        CancellationToken ct)
    {
        if (request.Values is null)
            return (false, "Settings values are required.", null);

        var unknownKeys = request.Values.Keys
            .Concat(request.ClearSecrets ?? [])
            .Where(key => !AllowedKeys.Contains(key, StringComparer.Ordinal))
            .Distinct(StringComparer.Ordinal)
            .ToArray();
        if (unknownKeys.Length > 0)
            return (false, $"Unsupported setting: {unknownKeys[0]}.", null);

        foreach (var (key, value) in request.Values)
        {
            if (value is not null && value.Length > 8192)
                return (false, $"{key} is too long.", null);
            if (SecretKeys.Contains(key, StringComparer.Ordinal)
                && (request.ClearSecrets?.Contains(key, StringComparer.Ordinal) ?? false)
                && !string.IsNullOrWhiteSpace(value))
                return (false, $"Do not set and clear {key} in the same request.", null);
        }

        var invalidClearSecret = (request.ClearSecrets ?? [])
            .FirstOrDefault(key => !SecretKeys.Contains(key, StringComparer.Ordinal));
        if (invalidClearSecret is not null)
            return (false, $"Only secret settings can be cleared: {invalidClearSecret}.", null);

        var stored = await ReadStoredSettingsAsync(ct);
        var values = new Dictionary<string, string>(stored.Values, StringComparer.Ordinal);
        foreach (var (key, value) in request.Values)
        {
            if (SecretKeys.Contains(key, StringComparer.Ordinal))
            {
                if (!string.IsNullOrWhiteSpace(value))
                    values[key] = value.Trim();
            }
            else if (value is not null)
            {
                values[key] = value.Trim();
            }
        }

        foreach (var key in request.ClearSecrets ?? [])
            values.Remove(key);

        var validationError = Validate(values);
        if (validationError is not null)
            return (false, validationError, null);

        var row = await _db.PlatformStorefrontProviderSettings
            .FirstOrDefaultAsync(item => item.SettingsKey == PlatformStorefrontProviderSettings.GlobalSettingsKey, ct);
        if (row is null)
        {
            row = new PlatformStorefrontProviderSettings
            {
                SettingsKey = PlatformStorefrontProviderSettings.GlobalSettingsKey
            };
            _db.PlatformStorefrontProviderSettings.Add(row);
        }

        row.ProtectedSettingsJson = _protector.Protect(JsonSerializer.Serialize(values));
        row.UpdatedAt = DateTimeOffset.UtcNow;
        await _db.SaveChangesAsync(ct);
        _configurationProvider.Replace(values, row.UpdatedAt);
        await _auditLogger.LogAsync(
            actorAdminId,
            "platform_storefront_provider_settings",
            null,
            "UPDATE",
            null,
            new
            {
                SettingKeys = request.Values.Keys.OrderBy(key => key, StringComparer.Ordinal),
                ClearedSecretKeys = (request.ClearSecrets ?? Array.Empty<string>())
                    .OrderBy(key => key, StringComparer.Ordinal)
            },
            ct);

        return (true, null, BuildDto(row.UpdatedAt, values));
    }

    public async Task ReloadConfigurationAsync(CancellationToken ct)
    {
        var stored = await ReadStoredSettingsAsync(ct);
        _configurationProvider.Replace(stored.Values, stored.UpdatedAt);
    }

    private async Task<(Dictionary<string, string> Values, DateTimeOffset? UpdatedAt)> ReadStoredSettingsAsync(
        CancellationToken ct)
    {
        var row = await _db.PlatformStorefrontProviderSettings.AsNoTracking()
            .FirstOrDefaultAsync(
                item => item.SettingsKey == PlatformStorefrontProviderSettings.GlobalSettingsKey,
                ct);
        if (row is null)
            return (new Dictionary<string, string>(StringComparer.Ordinal), null);

        var json = _protector.Unprotect(row.ProtectedSettingsJson);
        var storedValues = JsonSerializer.Deserialize<Dictionary<string, string>>(json)
            ?? throw new JsonException("Saved storefront provider settings are invalid.");
        if (storedValues.Keys.Any(key =>
                !AllowedKeys.Contains(key, StringComparer.Ordinal)
                && !RetiredTenantKeys.Contains(key, StringComparer.Ordinal)))
            throw new InvalidOperationException("Saved storefront provider settings contain an unsupported key.");
        var values = storedValues
            .Where(item => !RetiredTenantKeys.Contains(item.Key, StringComparer.Ordinal))
            .ToDictionary(item => item.Key, item => item.Value, StringComparer.Ordinal);
        return (values, row.UpdatedAt);
    }

    private PlatformStorefrontProviderSettingsDto BuildDto(
        DateTimeOffset? updatedAt,
        IReadOnlyDictionary<string, string> storedValues)
    {
        var values = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (var key in AllowedKeys.Except(SecretKeys, StringComparer.Ordinal))
            values[key] = _configuration[key] ?? "";

        var configuredSecrets = SecretKeys
            .Where(key => !string.IsNullOrWhiteSpace(_configuration[key]))
            .ToArray();
        var storedSecrets = SecretKeys
            .Where(key => storedValues.TryGetValue(key, out var value) && !string.IsNullOrWhiteSpace(value))
            .ToArray();
        var providerReady = new Dictionary<string, bool>(StringComparer.Ordinal)
        {
            ["whatsapp"] = !string.IsNullOrWhiteSpace(_configuration["WhatsApp:ApiVersion"]),
            ["jumia"] = IsProviderEndpointReady("jumia"),
            ["bolt_food"] = IsProviderEndpointReady("bolt_food"),
            ["uber_eats"] = !string.IsNullOrWhiteSpace(_configuration["StorefrontChannels:UberEats:ClientId"])
                && configuredSecrets.Contains("StorefrontChannels:UberEats:ClientSecret", StringComparer.Ordinal)
                && IsHttpsUrl(_configuration["StorefrontChannels:UberEats:RedirectUri"])
                && IsHttpsUrl(_configuration["StorefrontChannels:UberEats:FrontendUrl"]),
            ["google_oauth"] = !string.IsNullOrWhiteSpace(_configuration["Oauth:Google:ClientId"])
                && configuredSecrets.Contains("Oauth:Google:ClientSecret", StringComparer.Ordinal)
        };
        return new PlatformStorefrontProviderSettingsDto(values, configuredSecrets, storedSecrets, providerReady, updatedAt);
    }

    private bool IsProviderEndpointReady(string provider)
    {
        var section = _configuration.GetSection($"StorefrontChannels:Providers:{provider}");
        return section.GetValue<bool>("Enabled")
            && IsHttpsUrl(section["BaseUrl"])
            && !string.IsNullOrWhiteSpace(section["CreatePath"])
            && !string.IsNullOrWhiteSpace(section["UpdatePath"]);
    }

    private static string? Validate(IReadOnlyDictionary<string, string> values)
    {
        foreach (var key in new[]
        {
            "StorefrontChannels:Providers:jumia:BaseUrl",
            "StorefrontChannels:Providers:bolt_food:BaseUrl",
            "StorefrontChannels:UberEats:RedirectUri",
            "StorefrontChannels:UberEats:FrontendUrl",
            "StorefrontChannels:UberEats:ApiBaseUrl",
            "StorefrontChannels:UberEats:AuthBaseUrl"
        })
        {
            if (values.TryGetValue(key, out var value)
                && !string.IsNullOrWhiteSpace(value)
                && !IsHttpsUrl(value))
                return $"{key} must be an absolute HTTPS URL.";
        }

        foreach (var key in new[]
        {
            "StorefrontChannels:Providers:jumia:Enabled",
            "StorefrontChannels:Providers:bolt_food:Enabled"
        })
        {
            if (values.TryGetValue(key, out var value)
                && !bool.TryParse(value, out _))
                return $"{key} must be true or false.";
        }

        return null;
    }

    private static bool IsHttpsUrl(string? value) =>
        Uri.TryCreate(value, UriKind.Absolute, out var uri)
        && uri.Scheme == Uri.UriSchemeHttps
        && !string.IsNullOrWhiteSpace(uri.Host)
        && string.IsNullOrEmpty(uri.UserInfo)
        && string.IsNullOrEmpty(uri.Fragment);
}

public sealed class PlatformStorefrontProviderSettingsReloadService(
    IServiceScopeFactory scopeFactory,
    ILogger<PlatformStorefrontProviderSettingsReloadService> logger) : BackgroundService
{
    public override async Task StartAsync(CancellationToken cancellationToken)
    {
        await base.StartAsync(cancellationToken);

        try
        {
            await ReloadAsync(cancellationToken);
        }
        catch (Exception exception) when (!cancellationToken.IsCancellationRequested)
        {
            logger.LogError(exception, "Could not reload platform storefront provider settings.");
        }
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(20));
        while (await timer.WaitForNextTickAsync(stoppingToken))
        {
            try
            {
                await ReloadAsync(stoppingToken);
            }
            catch (Exception exception) when (!stoppingToken.IsCancellationRequested)
            {
                logger.LogError(exception, "Could not reload platform storefront provider settings.");
            }
        }
    }

    private async Task ReloadAsync(CancellationToken ct)
    {
        await using var scope = scopeFactory.CreateAsyncScope();
        var service = scope.ServiceProvider.GetRequiredService<PlatformStorefrontProviderSettingsService>();
        await service.ReloadConfigurationAsync(ct);
    }
}
