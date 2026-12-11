import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/procurement_requisition.dart';

void main() {
  test('requisition parsing and submit permission are creator-scoped', () {
    final requisition = ProcurementRequisition.fromJson({
      'id': 'request-1',
      'venueId': 'venue-1',
      'requestedByUserId': 'user-1',
      'currencyCode': 'GHS',
      'estimatedTotal': 24,
      'title': 'Kitchen supplies',
      'status': 'Draft',
      'createdAt': '2026-12-11T12:00:00Z',
      'departmentCode': 'Kitchen',
      'costCenterCode': null,
      'notes': null,
      'submittedAt': null,
    });

    expect(requisition.canSubmit(actorId: 'user-1'), isTrue);
    expect(requisition.canSubmit(actorId: 'user-2'), isFalse);
    expect(requisition.canSubmit(actorId: null), isFalse);
  });

  test('requisition payload matches the backend request shape', () {
    expect(
      procurementRequisitionCreatePayload(
        venueId: 'venue-1',
        currencyCode: 'ghs',
        title: '  Kitchen supplies ',
        notes: '',
        departmentCode: ' Kitchen ',
        costCenterCode: '',
        lines: const [
          ProcurementRequisitionLineDraft(
            inventoryItemId: 'item-1',
            description: 'Tomatoes',
            quantity: 2,
            unit: 'kg',
            estimatedUnitCost: 12,
            budgetCode: 'FOOD',
            costCenterCode: '',
          ),
        ],
      ),
      {
        'venueId': 'venue-1',
        'currencyCode': 'GHS',
        'title': 'Kitchen supplies',
        'notes': null,
        'departmentCode': 'Kitchen',
        'costCenterCode': null,
        'lines': [
          {
            'inventoryItemId': 'item-1',
            'description': 'Tomatoes',
            'quantity': 2,
            'unit': 'kg',
            'estimatedUnitCost': 12,
            'budgetCode': 'FOOD',
            'costCenterCode': null,
          },
        ],
      },
    );
  });

  test('requisition payload rejects duplicate items and excess precision', () {
    const line = ProcurementRequisitionLineDraft(
      inventoryItemId: 'item-1',
      description: 'Tomatoes',
      quantity: 1.00001,
      unit: '',
      estimatedUnitCost: 1,
      budgetCode: '',
      costCenterCode: '',
    );
    expect(
      () => procurementRequisitionCreatePayload(
        venueId: 'venue-1',
        currencyCode: 'GHS',
        title: 'Supplies',
        notes: '',
        departmentCode: '',
        costCenterCode: '',
        lines: const [line],
      ),
      throwsArgumentError,
    );
    const validLine = ProcurementRequisitionLineDraft(
      inventoryItemId: 'item-1',
      description: 'Tomatoes',
      quantity: 1,
      unit: '',
      estimatedUnitCost: 1,
      budgetCode: '',
      costCenterCode: '',
    );
    expect(
      () => procurementRequisitionCreatePayload(
        venueId: 'venue-1',
        currencyCode: 'GHS',
        title: 'Supplies',
        notes: '',
        departmentCode: '',
        costCenterCode: '',
        lines: const [validLine, validLine],
      ),
      throwsArgumentError,
    );
  });

  test('approval inbox parser reads the eligible request and requisition', () {
    final approval = ProcurementApproval.fromJson({
      'id': 'approval-request-1',
      'documentType': 'Requisition',
      'documentId': 'requisition-1',
      'approvalStep': 2,
      'approverRole': 'Manager',
      'requisition': {
        'id': 'requisition-1',
        'venueId': 'venue-1',
        'title': 'Kitchen supplies',
        'currencyCode': 'GHS',
        'estimatedTotal': 24,
        'departmentCode': 'Kitchen',
        'costCenterCode': null,
        'requestedByUserId': 'user-1',
        'submittedAt': '2026-12-11T12:00:00Z',
      },
    });

    expect(approval.documentId, 'requisition-1');
    expect(approval.approvalStep, 2);
    expect(approval.approverRole, 'Manager');
    expect(approval.estimatedTotal, 24);
  });
}
