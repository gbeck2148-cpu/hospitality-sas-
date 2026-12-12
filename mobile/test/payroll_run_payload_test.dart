import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/payroll_run_payload.dart';

void main() {
  test('creates a date-only payload and normalizes currency', () {
    final payload = createPayrollRunPayload(
      periodStart: DateTime(2026, 7, 1, 23),
      periodEnd: DateTime(2026, 7, 14, 8),
      currencyCode: ' usd ',
    );

    expect(payload, {
      'periodStart': '2026-07-01',
      'periodEnd': '2026-07-14',
      'currencyCode': 'USD',
    });
  });

  test('rejects reversed periods and empty currencies', () {
    expect(
      () => createPayrollRunPayload(
        periodStart: DateTime(2026, 7, 15),
        periodEnd: DateTime(2026, 7, 14),
        currencyCode: 'USD',
      ),
      throwsFormatException,
    );
    expect(
      () => createPayrollRunPayload(
        periodStart: DateTime(2026, 7, 1),
        periodEnd: DateTime(2026, 7, 14),
        currencyCode: ' ',
      ),
      throwsFormatException,
    );
  });
}
