namespace HospitalitySaaS.Application.Finance;

public sealed record StandardChartAccountDefinition(
    string Code,
    string Name,
    string AccountType,
    string NormalBalance);

public static class StandardChartOfAccounts
{
    public static IReadOnlyList<StandardChartAccountDefinition> Definitions { get; } =
        Array.AsReadOnly<StandardChartAccountDefinition>(
        [
            new("1010", "Cash", "Asset", "Debit"),
            new("1020", "Bank Accounts", "Asset", "Debit"),
            new("1100", "Accounts Receivable", "Asset", "Debit"),
            new("1200", "Inventory", "Asset", "Debit"),
            new("1300", "Prepaid Expenses", "Asset", "Debit"),
            new("1500", "Equipment", "Asset", "Debit"),
            new("1510", "Accumulated Depreciation", "Asset", "Credit"),
            new("2010", "Accounts Payable", "Liability", "Credit"),
            new("2100", "Salaries Payable", "Liability", "Credit"),
            new("2200", "Taxes Payable", "Liability", "Credit"),
            new("2300", "Loans Payable", "Liability", "Credit"),
            new("3010", "Owner's Capital", "Equity", "Credit"),
            new("3020", "Owner's Drawings", "Equity", "Debit"),
            new("3100", "Retained Earnings", "Equity", "Credit"),
            new("4010", "Sales Revenue", "Revenue", "Credit"),
            new("4020", "Service Revenue", "Revenue", "Credit"),
            new("4900", "Other Income", "Revenue", "Credit"),
            new("5010", "Purchases / COGS", "Expense", "Debit"),
            new("5020", "Direct Labor", "Expense", "Debit"),
            new("6010", "Salaries and Wages", "Expense", "Debit"),
            new("6020", "Rent", "Expense", "Debit"),
            new("6030", "Utilities", "Expense", "Debit"),
            new("6040", "Office Supplies", "Expense", "Debit"),
            new("6050", "Depreciation Expense", "Expense", "Debit"),
            new("6060", "Marketing", "Expense", "Debit")
        ]);

    public static IReadOnlyList<StandardChartAccountDefinition> Missing(IEnumerable<string> existingCodes)
    {
        var existing = existingCodes.ToHashSet(StringComparer.Ordinal);
        return Definitions.Where(account => !existing.Contains(account.Code)).ToArray();
    }
}
