import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/procurement_policy.dart';

void main() {
  test('approval rule payload normalizes currency and optional scope', () {
    expect(
      approvalRuleCreatePayload(
        venueId: null,
        departmentCode: ' Kitchen ',
        currencyCode: 'ghs',
        minimumAmount: 100,
        maximumAmount: 500,
        priority: 1,
        approvalStep: 2,
        approverRole: ' Manager ',
      ),
      {
        'venueId': null,
        'departmentCode': 'Kitchen',
        'currencyCode': 'GHS',
        'minimumAmount': 100,
        'maximumAmount': 500,
        'priority': 1,
        'approvalStep': 2,
        'approverRole': 'Manager',
      },
    );
  });

  test('approval rule rejects invalid amount bands and steps', () {
    expect(
      () => approvalRuleCreatePayload(
        venueId: null,
        departmentCode: '',
        currencyCode: 'GHS',
        minimumAmount: 100,
        maximumAmount: 100,
        priority: 1,
        approvalStep: 1,
        approverRole: 'Owner',
      ),
      throwsArgumentError,
    );
  });

  test('delegation payload requires distinct users and increasing dates', () {
    final start = DateTime.utc(2026, 12, 12);
    expect(
      () => approvalDelegationCreatePayload(
        delegatorUserId: 'user-1',
        delegateUserId: 'user-1',
        validFrom: start,
        validTo: null,
      ),
      throwsArgumentError,
    );
    expect(
      () => approvalDelegationCreatePayload(
        delegatorUserId: 'user-1',
        delegateUserId: 'user-2',
        validFrom: start,
        validTo: start,
      ),
      throwsArgumentError,
    );
  });

  test('active and future-ended delegations remain endable', () {
    final now = DateTime.now().toUtc();
    final delegation = ProcurementDelegation(
      id: 'delegation-1',
      delegatorUserId: 'user-1',
      delegateUserId: 'user-2',
      validFrom: now.subtract(const Duration(days: 1)),
      validTo: now.add(const Duration(days: 1)),
      createdByUserId: 'owner-1',
      createdAt: now,
    );
    expect(delegation.canEnd, isTrue);
    expect(
      ProcurementDelegation(
        id: 'delegation-2',
        delegatorUserId: 'user-1',
        delegateUserId: 'user-2',
        validFrom: now.subtract(const Duration(days: 2)),
        validTo: now.subtract(const Duration(days: 1)),
        createdByUserId: 'owner-1',
        createdAt: now,
      ).canEnd,
      isFalse,
    );
  });
}
