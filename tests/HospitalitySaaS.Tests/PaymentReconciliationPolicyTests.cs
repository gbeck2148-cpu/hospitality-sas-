using HospitalitySaaS.Application.Payments;
using Xunit;

namespace HospitalitySaaS.Tests;

public class PaymentReconciliationPolicyTests
{
    [Fact]
    public void Pending_transaction_times_out_at_thirty_minutes()
    {
        var now = DateTimeOffset.UtcNow;
        var timeout = TimeSpan.FromMinutes(30);

        Assert.False(PaymentReconciliationPolicy.HasTimedOut(
            now - timeout + TimeSpan.FromTicks(1), now));
        Assert.True(PaymentReconciliationPolicy.HasTimedOut(
            now - timeout, now));
        Assert.Equal(timeout, PaymentReconciliationPolicy.PendingTransactionTimeout);
    }
}
