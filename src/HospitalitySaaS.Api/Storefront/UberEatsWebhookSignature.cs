using System.Security.Cryptography;
using System.Text;

namespace HospitalitySaaS.Api.Storefront;

public static class UberEatsWebhookSignature
{
    public static bool IsValid(ReadOnlySpan<byte> body, string? signature, string clientSecret)
    {
        if (string.IsNullOrWhiteSpace(signature) || string.IsNullOrWhiteSpace(clientSecret))
            return false;
        byte[] expected;
        try
        {
            expected = Convert.FromHexString(signature.Trim());
        }
        catch (FormatException)
        {
            return false;
        }
        var actual = HMACSHA256.HashData(Encoding.UTF8.GetBytes(clientSecret), body);
        return expected.Length == actual.Length && CryptographicOperations.FixedTimeEquals(expected, actual);
    }
}
