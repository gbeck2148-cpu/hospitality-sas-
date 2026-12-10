namespace HospitalitySaaS.Domain.Entities;

public sealed class PlatformMarketplacePageSettings
{
    public const string DefaultSettingsKey = "marketplace-home";

    public string SettingsKey { get; set; } = DefaultSettingsKey;
    public string PageBuilderJson { get; set; } = "{}";
    public DateTimeOffset UpdatedAt { get; set; }
}
