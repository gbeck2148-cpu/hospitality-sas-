import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/tenant_workflows.dart';

void main() {
  test('order, kitchen, and reservation actions follow backend lifecycles', () {
    final orderActions = tenantWorkflowActions('Orders', {
      'id': 'order-1',
      'status': 'Ready',
      'fulfillmentType': 'Delivery',
    });
    expect(orderActions.map((action) => action.body['newStatus']), [
      'Completed',
      'OutForDelivery',
    ]);
    final dineInActions = tenantWorkflowActions('Orders', {
      'id': 'order-2',
      'status': 'Ready',
      'fulfillmentType': 'DineIn',
    });
    expect(dineInActions.map((action) => action.body['newStatus']), [
      'Completed',
    ]);

    final kitchenActions = tenantWorkflowActions('Kitchen', {
      'ticketId': 'ticket-1',
      'status': 'InProgress',
    });
    expect(kitchenActions.single.path, 'kitchen/tickets/ticket-1/status');
    expect(kitchenActions.single.body, {'newStatus': 'Ready'});

    final reservationActions = tenantWorkflowActions('Reservations', {
      'reservationId': 'reservation-1',
      'status': 'Confirmed',
    });
    expect(reservationActions.map((action) => action.path), [
      'reservations/reservation-1/seat',
      'reservations/reservation-1/no-show',
      'reservations/reservation-1/cancel',
    ]);
    expect(reservationActions.first.input, TenantWorkflowInput.diningTableId);
  });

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

  test('table and time-off transitions match endpoint payloads', () {
    final table = tenantWorkflowActions('Tables', {
      'id': 'table-1',
      'status': 'Available',
    });
    expect(table.first.path, 'dining-tables/table-1/status');
    expect(table.first.body, {'status': 'Occupied'});

    final timeOff = tenantWorkflowActions('Time off', {
      'id': 'request-1',
      'status': 'Pending',
    });
    expect(timeOff.first.path, 'time-off/request-1/review');
    expect(timeOff.first.body, {'approve': true});
    expect(timeOff.last.body, {'approve': false});
  });

  test('shift assignment actions match manager lifecycle endpoints', () {
    final actions = tenantWorkflowActions('Shift assignments', {
      'id': 'assignment-1',
      'status': 'Scheduled',
    });

    expect(actions.map((action) => action.label), [
      'Complete',
      'No-show',
      'Cancel',
    ]);
    expect(actions.first.path, 'shift-assignments/assignment-1');
    expect(actions.first.method, 'PUT');
    expect(actions.first.body, {'status': 'Completed'});
    expect(actions[1].body, {'status': 'NoShow'});
    expect(actions.last.path, 'shift-assignments/assignment-1/cancel');
    expect(
      tenantWorkflowActions('Shift assignments', {
        'id': 'assignment-1',
        'status': 'Completed',
      }),
      isEmpty,
    );
  });
}
