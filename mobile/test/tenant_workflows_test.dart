import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/tenant_workflows.dart';

void main() {
  test('waitlist actions match each supported backend state', () {
    final waiting = tenantWorkflowActions('Waitlist', {
      'id': 'wait-1',
      'status': 'Waiting',
    });
    expect(waiting.map((action) => action.path), [
      'waitlist/wait-1/notify',
      'waitlist/wait-1/cancel',
    ]);

    final notified = tenantWorkflowActions('Waitlist', {
      'id': 'wait-1',
      'status': 'Notified',
    });
    expect(notified.first.input, TenantWorkflowInput.diningTableId);
    expect(
      tenantWorkflowActions('Waitlist', {'id': 'wait-1', 'status': 'Seated'}),
      isEmpty,
    );
  });

  test('inventory counts use item-line PUT and approval endpoints', () {
    final inProgress = tenantWorkflowActions('Inventory counts', {
      'id': 'count-1',
      'status': 'InProgress',
    });
    expect(inProgress.first.path, 'inventory-counts/count-1/lines');
    expect(inProgress.first.method, 'PUT');
    expect(inProgress.first.input, TenantWorkflowInput.inventoryCountLine);
    expect(inProgress.last.path, 'inventory-counts/count-1/submit');

    final pending = tenantWorkflowActions('Inventory counts', {
      'id': 'count-1',
      'status': 'PendingApproval',
    });
    expect(pending.single.path, 'inventory-counts/count-1/approve');
  });

  test('delivery and menu actions carry backend payload fields', () {
    final assigned = tenantWorkflowActions('Deliveries', {
      'id': 'delivery-1',
      'status': 'Assigned',
    });
    expect(assigned.first.path, 'deliveries/delivery-1/status');
    expect(assigned.first.body, {'status': 'InTransit'});

    final menu = tenantWorkflowActions('Menu', {
      'id': 'menu-1',
      'isAvailable': true,
    });
    expect(menu.single.path, 'menu-items/menu-1/availability');
    expect(menu.single.body, {'isAvailable': false});
  });
}
