using HospitalitySaaS.Api.Controllers;
using Microsoft.AspNetCore.Mvc;
using Xunit;

namespace HospitalitySaaS.Tests;

public class ReportingAnalyticsControllerTests
{
    [Fact]
    public async Task SalesTrendRejectsRangesLongerThan366Days()
    {
        var controller = new ReportingController(null!, null!, null!);

        var result = await controller.SalesTrend(
            Guid.NewGuid(),
            new DateOnly(2026, 1, 1),
            new DateOnly(2027, 1, 2),
            CancellationToken.None);

        Assert.IsType<BadRequestObjectResult>(result);
    }

    [Fact]
    public async Task PlatformAnalyticsRequiresBothDateBounds()
    {
        var controller = new PlatformAdminTenantsController(null!, null!);

        var result = await controller.Analytics(null, null, CancellationToken.None);

        Assert.IsType<BadRequestObjectResult>(result);
    }

    [Fact]
    public async Task PlatformAnalyticsRejectsRangesLongerThan366Days()
    {
        var controller = new PlatformAdminTenantsController(null!, null!);

        var result = await controller.Analytics(
            new DateOnly(2026, 1, 1),
            new DateOnly(2027, 1, 2),
            CancellationToken.None);

        Assert.IsType<BadRequestObjectResult>(result);
    }
}
