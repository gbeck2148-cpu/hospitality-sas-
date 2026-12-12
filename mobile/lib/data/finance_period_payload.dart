import 'dart:convert';

Map<String, dynamic> createFinancePeriodProposalPayload({
  required String idempotencyKey,
  required String periodId,
  required String proposalType,
  required String periodStart,
  required String periodEnd,
  required String currentStatus,
  String? reopenReason,
  Map<String, dynamic>? closeChecklist,
}) {
  if (!_isGuid(idempotencyKey) ||
      idempotencyKey == '00000000-0000-0000-0000-000000000000' ||
      !_isGuid(periodId) ||
      periodId == '00000000-0000-0000-0000-000000000000') {
    throw const FormatException(
      'A valid idempotency key and accounting period ID are required.',
    );
  }
  if (proposalType != 'PeriodClose' && proposalType != 'PeriodReopen') {
    throw const FormatException('Unsupported accounting period proposal.');
  }
  if (DateTime.tryParse(periodStart) == null ||
      DateTime.tryParse(periodEnd) == null ||
      DateTime.parse(periodEnd).isBefore(DateTime.parse(periodStart)) ||
      currentStatus.trim().isEmpty) {
    throw const FormatException('The accounting period details are invalid.');
  }
  final normalizedReason = reopenReason?.trim();
  if (proposalType == 'PeriodReopen' &&
      (normalizedReason == null ||
          normalizedReason.isEmpty ||
          normalizedReason.length > 500)) {
    throw const FormatException(
      'A reopening reason of 1 to 500 characters is required.',
    );
  }

  final requestedStatus = proposalType == 'PeriodClose' ? 'Closed' : 'Open';
  return {
    'idempotencyKey': idempotencyKey,
    'proposalType': proposalType,
    'targetType': 'AccountingPeriod',
    'targetId': periodId,
    'venueId': null,
    'proposedChangeJson': jsonEncode({
      'periodId': periodId,
      'periodStart': periodStart,
      'periodEnd': periodEnd,
      'currentStatus': currentStatus,
      'requestedStatus': requestedStatus,
      if (proposalType == 'PeriodReopen') 'reason': normalizedReason,
    }),
    'evidenceJson': jsonEncode({
      'periodId': periodId,
      'status': currentStatus,
      if (proposalType == 'PeriodClose' && closeChecklist != null)
        'closeChecklist': closeChecklist,
    }),
    'explanation': proposalType == 'PeriodClose'
        ? 'Review and approve this accounting period close.'
        : 'Review and approve reopening this accounting period: $normalizedReason',
    'confidence': null,
    'expectedImpactJson': jsonEncode({
      'periodId': periodId,
      'status': requestedStatus,
    }),
    'riskLevel': 'High',
    'expiryMinutes': 1440,
  };
}

bool _isGuid(String value) => RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
).hasMatch(value);
