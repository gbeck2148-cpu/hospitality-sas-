using HospitalitySaaS.Application.Automations;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Outbox;

namespace HospitalitySaaS.Api.Outbox;

public sealed class AutomationOutboxEventSender : IOutboxEventSender
{
    private readonly AutomationService _automations;

    public AutomationOutboxEventSender(AutomationService automations) => _automations = automations;

    public Task SendAsync(OutboxEvent evt, CancellationToken ct) =>
        _automations.ProcessEventAsync(evt, ct);
}
