using System.ComponentModel.DataAnnotations;
using HospitalitySaaS.Api.Controllers;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class StorefrontCheckoutRegistrationValidationTests
{
    [Fact]
    public void CheckoutRegistrationAcceptsValidContactAndPassword()
    {
        var dto = new RegisterCheckoutCustomerDto(
            "customer@example.com", "+233201234567", "Ama Mensah", "secure-passphrase",
            AcceptedTerms: true, AcceptedPrivacy: true);

        Assert.All(
            GetParameterValidationResults(dto).Values,
            results => Assert.Empty(results));
    }

    [Theory]
    [InlineData("short")]
    [InlineData("")]
    public void CheckoutRegistrationRequiresAnEightCharacterPassword(string password)
    {
        var dto = new RegisterCheckoutCustomerDto(
            "customer@example.com", "+233201234567", "Ama Mensah", password,
            AcceptedTerms: true, AcceptedPrivacy: true);

        Assert.NotEmpty(GetParameterValidationResults(dto)["Password"]);
    }

    [Fact]
    public void CheckoutRegistrationRequiresEmailAndPhone()
    {
        var dto = new RegisterCheckoutCustomerDto(
            "", "", "Ama Mensah", "secure-passphrase",
            AcceptedTerms: true, AcceptedPrivacy: true);

        var validationResults = GetParameterValidationResults(dto);

        Assert.NotEmpty(validationResults["Email"]);
        Assert.NotEmpty(validationResults["Phone"]);
    }

    private static Dictionary<string, List<ValidationResult>> GetParameterValidationResults(
        RegisterCheckoutCustomerDto dto)
    {
        var results = new Dictionary<string, List<ValidationResult>>();
        foreach (var parameter in typeof(RegisterCheckoutCustomerDto).GetConstructors().Single().GetParameters())
        {
            var value = typeof(RegisterCheckoutCustomerDto).GetProperty(parameter.Name!)!.GetValue(dto);
            var parameterResults = new List<ValidationResult>();
            Validator.TryValidateValue(
                value,
                new ValidationContext(dto) { MemberName = parameter.Name },
                parameterResults,
                parameter.GetCustomAttributes(typeof(ValidationAttribute), inherit: true)
                    .Cast<ValidationAttribute>());
            results[parameter.Name!] = parameterResults;
        }
        return results;
    }
}
