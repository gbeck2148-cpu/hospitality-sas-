namespace HospitalitySaaS.Domain.Entities;

public sealed class PlatformStorefrontProviderSettings
{
    public const string GlobalSettingsKey = "storefront-channels";

    public string SettingsKey { get; set; } = GlobalSettingsKey;
    public string ProtectedSettingsJson { get; set; } = "";
    public DateTimeOffset UpdatedAt { get; set; }
}
