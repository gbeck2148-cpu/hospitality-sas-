using HospitalitySaaS.Application.Tourism;
using HospitalitySaaS.Infrastructure.Tenancy;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;

namespace HospitalitySaaS.Api.Security;

[AttributeUsage(AttributeTargets.Class | AttributeTargets.Method, AllowMultiple = false, Inherited = true)]
public sealed class RequireTourismAccessAttribute : Attribute, IAsyncAuthorizationFilter
{
    public async Task OnAuthorizationAsync(AuthorizationFilterContext context)
    {
        var tenantId = context.HttpContext.RequestServices
            .GetRequiredService<ITenantContext>().TenantId;
        var access = context.HttpContext.RequestServices
            .GetRequiredService<TourismAccessService>();

        if (tenantId is null || !await access.IsEnabledAsync(tenantId.Value, context.HttpContext.RequestAborted))
        {
            context.Result = new ObjectResult(new
            {
                error = "Tourism is not enabled for this tenant.",
                code = "tourism_access_required"
            })
            {
                StatusCode = StatusCodes.Status403Forbidden
            };
        }
    }
}
