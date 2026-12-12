import 'dart:convert';

class FinanceJournalLineInput {
  const FinanceJournalLineInput({
    required this.accountId,
    required this.debit,
    required this.credit,
    this.memo = '',
  });

  final String accountId;
  final String debit;
  final String credit;
  final String memo;
}

Map<String, dynamic> createFinanceJournalDraftPayload({
  required String idempotencyKey,
  required DateTime journalDate,
  required String? venueId,
  required String description,
  required List<FinanceJournalLineInput> lines,
}) {
  if (!_isGuid(idempotencyKey) ||
      idempotencyKey == '00000000-0000-0000-0000-000000000000') {
    throw const FormatException('A valid idempotency key is required.');
  }
  if (lines.length < 2 || lines.length > 500) {
    throw const FormatException('A journal must contain 2 to 500 lines.');
  }

  var debitTotal = BigInt.zero;
  var creditTotal = BigInt.zero;
  final payloadLines = <Map<String, dynamic>>[];
  for (final line in lines) {
    final accountId = line.accountId.trim();
    if (!_isGuid(accountId) ||
        accountId == '00000000-0000-0000-0000-000000000000') {
      throw const FormatException('Select an account for every journal line.');
    }
    final debitUnits = _scaledUnits(line.debit, 'debit');
    final creditUnits = _scaledUnits(line.credit, 'credit');
    if ((debitUnits > BigInt.zero) == (creditUnits > BigInt.zero)) {
      throw const FormatException(
        'Each line must have exactly one positive debit or credit.',
      );
    }
    debitTotal += debitUnits;
    creditTotal += creditUnits;
    payloadLines.add({
      'accountId': accountId,
      'debit': debitUnits.toDouble() / 10000,
      'credit': creditUnits.toDouble() / 10000,
      'memo': line.memo.trim().isEmpty ? null : line.memo.trim(),
    });
  }

  if (debitTotal == BigInt.zero || debitTotal != creditTotal) {
    throw const FormatException(
      'Journal debits and credits must be equal and non-zero.',
    );
  }

  final normalizedVenueId = venueId?.trim();
  if (normalizedVenueId != null &&
      normalizedVenueId.isNotEmpty &&
      (!_isGuid(normalizedVenueId) ||
          normalizedVenueId == '00000000-0000-0000-0000-000000000000')) {
    throw const FormatException('Select a valid property.');
  }

  return {
    'idempotencyKey': idempotencyKey,
    'journalDate': _dateOnly(journalDate),
    'venueId': normalizedVenueId?.isEmpty == true ? null : normalizedVenueId,
    'description': description.trim().isEmpty ? null : description.trim(),
    'lines': payloadLines,
  };
}

Map<String, dynamic> createManualJournalProposalPayload({
  required String idempotencyKey,
  required String journalId,
  required String? venueId,
  required DateTime journalDate,
  required String description,
  required double amount,
  required String currencyCode,
}) {
  if (!_isGuid(idempotencyKey) ||
      idempotencyKey == '00000000-0000-0000-0000-000000000000' ||
      !_isGuid(journalId) ||
      journalId == '00000000-0000-0000-0000-000000000000') {
    throw const FormatException(
      'A valid idempotency key and journal ID are required.',
    );
  }
  final normalizedCurrency = currencyCode.trim().toUpperCase();
  if (!amount.isFinite || amount <= 0 || normalizedCurrency.isEmpty) {
    throw const FormatException(
      'The journal amount and currency must be available.',
    );
  }
  final normalizedVenueId = venueId?.trim();
  if (normalizedVenueId != null &&
      normalizedVenueId.isNotEmpty &&
      (!_isGuid(normalizedVenueId) ||
          normalizedVenueId == '00000000-0000-0000-0000-000000000000')) {
    throw const FormatException('The journal property is invalid.');
  }

  final journalDateText = _dateOnly(journalDate);
  final summary = {
    'journalEntryId': journalId,
    'journalDate': journalDateText,
    'description': description.trim(),
    'amount': amount,
    'currencyCode': normalizedCurrency,
  };
  return {
    'idempotencyKey': idempotencyKey,
    'proposalType': 'ManualJournal',
    'targetType': 'JournalEntry',
    'targetId': journalId,
    'venueId': normalizedVenueId?.isEmpty == true ? null : normalizedVenueId,
    'proposedChangeJson': jsonEncode(summary),
    'evidenceJson': jsonEncode({
      'journalEntryId': journalId,
      'status': 'Draft',
      'amount': amount,
      'currencyCode': normalizedCurrency,
    }),
    'explanation':
        'Review and approve this balanced manual journal before posting.',
    'confidence': null,
    'expectedImpactJson': jsonEncode({
      'journalEntryId': journalId,
      'debitTotal': amount,
      'creditTotal': amount,
      'currencyCode': normalizedCurrency,
    }),
    'riskLevel': 'High',
    'expiryMinutes': 1440,
  };
}

BigInt _scaledUnits(String value, String label) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return BigInt.zero;
  if (!RegExp(r'^\d+(?:\.\d{1,4})?$').hasMatch(trimmed)) {
    throw FormatException(
      'Enter a valid $label with no more than four decimal places.',
    );
  }
  final parts = trimmed.split('.');
  final whole = BigInt.parse(parts.first);
  final fractional = parts.length == 1 ? '0000' : parts[1].padRight(4, '0');
  final units = whole * BigInt.from(10000) + BigInt.parse(fractional);
  if (units > BigInt.from(999999999999999999)) {
    throw FormatException('The $label amount exceeds the ledger limit.');
  }
  return units;
}

bool _isGuid(String value) => RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
).hasMatch(value);

String _dateOnly(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';
