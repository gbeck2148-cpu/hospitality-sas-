import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/finance_journal_payload.dart';

void main() {
  const idempotencyKey = '12345678-1234-4234-8234-123456789abc';

  test('builds a balanced manual journal draft payload', () {
    final payload = createFinanceJournalDraftPayload(
      idempotencyKey: idempotencyKey,
      journalDate: DateTime(2026, 12, 11),
      venueId: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
      description: '  Opening adjustment  ',
      lines: const [
        FinanceJournalLineInput(
          accountId: '11111111-1111-4111-8111-111111111111',
          debit: '125.2500',
          credit: '',
          memo: 'Cash',
        ),
        FinanceJournalLineInput(
          accountId: '22222222-2222-4222-8222-222222222222',
          debit: '',
          credit: '125.25',
        ),
      ],
    );

    expect(payload['idempotencyKey'], idempotencyKey);
    expect(payload['journalDate'], '2026-12-11');
    expect(payload['venueId'], 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
    expect(payload['description'], 'Opening adjustment');
    expect((payload['lines'] as List).first, {
      'accountId': '11111111-1111-4111-8111-111111111111',
      'debit': 125.25,
      'credit': 0.0,
      'memo': 'Cash',
    });
  });

  test('rejects invalid keys, unbalanced totals, and invalid line amounts', () {
    expect(
      () => createFinanceJournalDraftPayload(
        idempotencyKey: 'not-a-guid',
        journalDate: DateTime(2026, 12, 11),
        venueId: null,
        description: '',
        lines: const [
          FinanceJournalLineInput(
            accountId: '11111111-1111-4111-8111-111111111111',
            debit: '1',
            credit: '',
          ),
          FinanceJournalLineInput(
            accountId: '22222222-2222-4222-8222-222222222222',
            debit: '',
            credit: '1',
          ),
        ],
      ),
      throwsFormatException,
    );
    expect(
      () => createFinanceJournalDraftPayload(
        idempotencyKey: idempotencyKey,
        journalDate: DateTime(2026, 12, 11),
        venueId: null,
        description: '',
        lines: const [
          FinanceJournalLineInput(
            accountId: '11111111-1111-4111-8111-111111111111',
            debit: '1.00001',
            credit: '',
          ),
          FinanceJournalLineInput(
            accountId: '22222222-2222-4222-8222-222222222222',
            debit: '',
            credit: '1',
          ),
        ],
      ),
      throwsFormatException,
    );
    expect(
      () => createFinanceJournalDraftPayload(
        idempotencyKey: idempotencyKey,
        journalDate: DateTime(2026, 12, 11),
        venueId: null,
        description: '',
        lines: const [
          FinanceJournalLineInput(
            accountId: '11111111-1111-4111-8111-111111111111',
            debit: '10',
            credit: '',
          ),
          FinanceJournalLineInput(
            accountId: '22222222-2222-4222-8222-222222222222',
            debit: '',
            credit: '9',
          ),
        ],
      ),
      throwsFormatException,
    );
  });

  test('proposal is tied to its exact draft journal', () {
    final payload = createManualJournalProposalPayload(
      idempotencyKey: idempotencyKey,
      journalId: '33333333-3333-4333-8333-333333333333',
      venueId: null,
      journalDate: DateTime(2026, 12, 11),
      description: 'Payroll adjustment',
      amount: 125.25,
      currencyCode: 'usd',
    );

    expect(payload['proposalType'], 'ManualJournal');
    expect(payload['targetType'], 'JournalEntry');
    expect(payload['targetId'], '33333333-3333-4333-8333-333333333333');
    expect(jsonDecode(payload['proposedChangeJson'] as String), {
      'journalEntryId': '33333333-3333-4333-8333-333333333333',
      'journalDate': '2026-12-11',
      'description': 'Payroll adjustment',
      'amount': 125.25,
      'currencyCode': 'USD',
    });
  });
}
