Map<String, dynamic> createPayrollRunPayload({
  required DateTime periodStart,
  required DateTime periodEnd,
  required String currencyCode,
}) {
  if (periodEnd.isBefore(periodStart)) {
    throw const FormatException('Period end must be on or after period start.');
  }
  final currency = currencyCode.trim().toUpperCase();
  if (currency.isEmpty) {
    throw const FormatException('Select a payroll currency.');
  }
  return {
    'periodStart': _dateOnly(periodStart),
    'periodEnd': _dateOnly(periodEnd),
    'currencyCode': currency,
  };
}

String _dateOnly(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';
