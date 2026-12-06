using System.Net;

namespace HospitalitySaaS.Api.Payments;

internal static class PaymentProxyHandlerFactory
{
    public static SocketsHttpHandler Create(string proxyUrl)
    {
        if (!Uri.TryCreate(proxyUrl, UriKind.Absolute, out var proxyUri)
            || (proxyUri.Scheme != Uri.UriSchemeHttp && proxyUri.Scheme != Uri.UriSchemeHttps)
            || string.IsNullOrWhiteSpace(proxyUri.Host)
            || proxyUri.AbsolutePath != "/"
            || !string.IsNullOrEmpty(proxyUri.Query)
            || !string.IsNullOrEmpty(proxyUri.Fragment))
        {
            throw new InvalidOperationException(
                "PAYMENT_PROXY_URL must be an absolute HTTP(S) proxy URL without a path, query, or fragment.");
        }

        ICredentials? credentials = null;
        if (!string.IsNullOrEmpty(proxyUri.UserInfo))
        {
            var userInfo = proxyUri.UserInfo.Split(':', 2);
            if (userInfo.Length != 2)
                throw new InvalidOperationException("PAYMENT_PROXY_URL credentials must include a username and password.");

            var username = Uri.UnescapeDataString(userInfo[0]);
            var password = Uri.UnescapeDataString(userInfo[1]);
            if (string.IsNullOrWhiteSpace(username) || string.IsNullOrWhiteSpace(password))
                throw new InvalidOperationException("PAYMENT_PROXY_URL credentials must include a username and password.");

            credentials = new NetworkCredential(username, password);
        }

        var proxyAddress = new UriBuilder(proxyUri)
        {
            UserName = string.Empty,
            Password = string.Empty
        }.Uri;

        return new SocketsHttpHandler
        {
            UseProxy = true,
            Proxy = new WebProxy(proxyAddress) { Credentials = credentials }
        };
    }
}
