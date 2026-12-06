using System.Net;
using HospitalitySaaS.Api.Payments;
using Xunit;

namespace HospitalitySaaS.Tests;

public class PaymentProxyHandlerFactoryTests
{
    [Fact]
    public void Create_UsesProxyAndDecodesCredentials()
    {
        using var handler = PaymentProxyHandlerFactory.Create(
            "http://proxy-user:p%40ss%3Aword@127.0.0.1:3128");
        var proxyAddress = new Uri("http://127.0.0.1:3128/");
        var credentials = handler.Proxy!.Credentials!.GetCredential(proxyAddress, "Basic");

        Assert.True(handler.UseProxy);
        Assert.Equal(proxyAddress, handler.Proxy.GetProxy(new Uri("https://payments.example")));
        Assert.NotNull(credentials);
        Assert.Equal("proxy-user", credentials.UserName);
        Assert.Equal("p@ss:word", credentials.Password);
    }

    [Theory]
    [InlineData("127.0.0.1:3128")]
    [InlineData("ftp://proxy.example:3128")]
    [InlineData("http://proxy.example:3128/path")]
    [InlineData("http://proxy-user@proxy.example:3128")]
    public void Create_RejectsInvalidProxyUrls(string proxyUrl)
    {
        Assert.Throws<InvalidOperationException>(() => PaymentProxyHandlerFactory.Create(proxyUrl));
    }
}
