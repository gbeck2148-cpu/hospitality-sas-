namespace HospitalitySaaS.Application.Payments;

public static class PaymentReconciliationPolicy
{
    public static readonly TimeSpan PendingTransactionTimeout = TimeSpan.FromMinutes(30);
    public const string TimedOutFailureReason =
        "Transaction remained pending for 30 minutes and was marked failed locally; verify receipt before recording manually.";
    public const string PreviousTimedOutFailureReason =
        "Transaction timed out after 10 minutes; manual status reconciliation is available.";

    public static bool HasTimedOut(DateTimeOffset createdAt, DateTimeOffset now) =>
        createdAt <= now - PendingTransactionTimeout;

    public static bool IsTimedOut(string? failureReason) =>
        string.Equals(failureReason, TimedOutFailureReason, StringComparison.Ordinal)
        || string.Equals(failureReason, PreviousTimedOutFailureReason, StringComparison.Ordinal);
}
