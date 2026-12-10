using HospitalitySaaS.Api.Storefront;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class PlatformStorefrontConfigurationProviderTests
{
    [Fact]
    public void Replacing_settings_reloads_values_and_clears_removed_keys()
    {
        var provider = new PlatformStorefrontConfigurationProvider();
        var configuration = new ConfigurationBuilder()
            .Add(new PlatformStorefrontConfigurationSource(provider))
            .Build();
        var firstUpdatedAt = DateTimeOffset.UtcNow;

        provider.Replace(
            new Dictionary<string, string>
            {
                ["WhatsApp:AppSecret"] = "saved-secret",
                ["StorefrontChannels:Providers:jumia:Enabled"] = "true"
            },
            firstUpdatedAt);

        Assert.Equal("saved-secret", configuration["WhatsApp:AppSecret"]);
        Assert.Equal("true", configuration["StorefrontChannels:Providers:jumia:Enabled"]);

        provider.Replace(
            new Dictionary<string, string>
            {
                ["StorefrontChannels:Providers:jumia:Enabled"] = "false"
            },
            firstUpdatedAt.AddSeconds(1));

        Assert.Null(configuration["WhatsApp:AppSecret"]);
        Assert.Equal("false", configuration["StorefrontChannels:Providers:jumia:Enabled"]);
    }
}
