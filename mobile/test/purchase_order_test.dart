import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/purchase_order.dart';

void main() {
  final order = PurchaseOrder.fromJson({
    'id': 'po-1',
    'supplierId': 'supplier-1',
    'supplierName': 'Fresh Produce Co.',
    'currencyCode': 'GHS',
    'status': 'Submitted',
    'totalCost': 42.5,
    'expectedDeliveryDate': '2026-12-15T00:00:00Z',
    'createdAt': '2026-12-10T12:00:00Z',
    'receivedAt': null,
    'lines': [
      {
        'id': 'line-1',
        'inventoryItemId': 'item-1',
        'itemName': 'Tomatoes',
        'quantityOrdered': 5,
        'quantityReceived': 2,
        'unitCost': 8.5,
      },
    ],
  });

  test('purchase-order lifecycle actions match manager permissions', () {
    expect(order.canSubmit(canManage: true), isFalse);
    expect(order.canReceive(canManage: true), isTrue);
    expect(order.canCancel(canManage: true), isTrue);
    expect(order.canReceive(canManage: false), isFalse);
    expect(order.lines.single.remaining, 3);
  });

  test('purchase-order create payload uses the API contract', () {
    expect(
      purchaseOrderCreatePayload(
        venueId: 'venue-1',
        supplierId: 'supplier-1',
        expectedDeliveryDate: DateTime(2026, 12, 15),
        notes: '  Morning delivery ',
        lines: const [
          PurchaseOrderLineDraft(
            inventoryItemId: 'item-1',
            quantityOrdered: 5,
            unitCost: 8.5,
          ),
        ],
      ),
      {
        'venueId': 'venue-1',
        'supplierId': 'supplier-1',
        'expectedDeliveryDate': '2026-12-15T00:00:00.000Z',
        'notes': 'Morning delivery',
        'lines': [
          {'inventoryItemId': 'item-1', 'quantityOrdered': 5, 'unitCost': 8.5},
        ],
      },
    );
  });

  test(
    'receipt payload rejects invalid quantities and requires rejection notes',
    () {
      expect(
        () => purchaseReceiptPayload(
          idempotencyKey: '11111111-1111-4111-8111-111111111111',
          receiptDate: DateTime(2026, 12, 11),
          lines: const [
            PurchaseReceiptLineDraft(
              purchaseOrderLineId: 'line-1',
              quantityReceived: 2,
              quantityAccepted: 1,
              rejectionNotes: '',
            ),
          ],
        ),
        throwsArgumentError,
      );

      final payload = purchaseReceiptPayload(
        idempotencyKey: '11111111-1111-4111-8111-111111111111',
        receiptDate: DateTime(2026, 12, 11),
        lines: const [
          PurchaseReceiptLineDraft(
            purchaseOrderLineId: 'line-1',
            quantityReceived: 2,
            quantityAccepted: 1,
            rejectionNotes: 'Damaged',
          ),
        ],
      );
      expect(payload['receiptDate'], '2026-12-11');
      expect(payload['closeWithShortage'], isFalse);
      expect((payload['lines'] as List).single['rejectionNotes'], 'Damaged');
    },
  );

  test('receipt requires a GUID idempotency key', () {
    expect(
      () => purchaseReceiptPayload(
        idempotencyKey: 'not-a-guid',
        receiptDate: DateTime(2026, 12, 11),
        lines: const [
          PurchaseReceiptLineDraft(
            purchaseOrderLineId: 'line-1',
            quantityReceived: 1,
            quantityAccepted: 1,
            rejectionNotes: '',
          ),
        ],
      ),
      throwsArgumentError,
    );
  });
}
