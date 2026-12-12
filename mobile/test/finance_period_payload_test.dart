import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/finance_period_payload.dart';

void main() {
  const idempotencyKey = '12345678-1234-4234-8234-123456789abc';
  const periodId = '33333333-3333-4333-8333-333333333333';

  test('close proposal targets the exact accounting period', () {
    final payload = createFinancePeriodProposalPayload(
      idempotencyKey: idempotencyKey,
      periodId: periodId,
      proposalType: 'PeriodClose',
      periodStart: '2026-01-01',
      periodEnd: '2026-12-31',
      currentStatus: 'Open',
      closeChecklist: const {'canClose': true},
    );

    expect(payload['proposalType'], 'PeriodClose');
    expect(payload['targetType'], 'AccountingPeriod');
    expect(payload['targetId'], periodId);
    expect(jsonDecode(payload['proposedChangeJson'] as String), {
      'periodId': periodId,
      'periodStart': '2026-01-01',
      'periodEnd': '2026-12-31',
      'currentStatus': 'Open',
      'requestedStatus': 'Closed',
    });
  });

  test('reopen proposal requires a reason and carries it in the change', () {
    final payload = createFinancePeriodProposalPayload(
      idempotencyKey: idempotencyKey,
      periodId: periodId,
      proposalType: 'PeriodReopen',
      periodStart: '2026-01-01',
      periodEnd: '2026-12-31',
      currentStatus: 'Locked',
      reopenReason: 'Correct a late invoice.',
    );

    expect(jsonDecode(payload['proposedChangeJson'] as String), {
      'periodId': periodId,
      'periodStart': '2026-01-01',
      'periodEnd': '2026-12-31',
      'currentStatus': 'Locked',
      'requestedStatus': 'Open',
      'reason': 'Correct a late invoice.',
    });
    expect(
      () => createFinancePeriodProposalPayload(
        idempotencyKey: idempotencyKey,
        periodId: periodId,
        proposalType: 'PeriodReopen',
        periodStart: '2026-01-01',
        periodEnd: '2026-12-31',
        currentStatus: 'Closed',
      ),
      throwsFormatException,
    );
  });
}
