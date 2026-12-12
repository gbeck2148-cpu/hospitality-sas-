enum TenantWorkflowInput {
  none,
  diningTableId,
  driverId,
  stockQuantityAndReason,
  stockWaste,
  inventoryCountLine,
}

class TenantWorkflowAction {
  const TenantWorkflowAction(
    this.label,
    this.path,
    this.body, {
    this.method = 'POST',
    this.input = TenantWorkflowInput.none,
  });

  final String label;
  final String path;
  final Map<String, dynamic> body;
  final String method;
  final TenantWorkflowInput input;
}

List<TenantWorkflowAction> tenantWorkflowActions(
  String moduleTitle,
  Map<String, dynamic> record,
) {
  final id = _stringValue(record, ['id', 'ticketId', 'reservationId']);
  if (id == null) return const [];
  final status = (_stringValue(record, ['status', 'orderStatus']) ?? '')
      .toLowerCase()
      .replaceAll('_', '');

  switch (moduleTitle) {
    case 'Orders':
      return switch (status) {
        'placed' => [
          TenantWorkflowAction('Confirm', 'orders/$id/status', {
            'newStatus': 'Confirmed',
          }),
          TenantWorkflowAction('Cancel', 'orders/$id/status', {
            'newStatus': 'Cancelled',
          }),
        ],
        'confirmed' => [
          TenantWorkflowAction('Start preparing', 'orders/$id/status', {
            'newStatus': 'Preparing',
          }),
          TenantWorkflowAction('Cancel', 'orders/$id/status', {
            'newStatus': 'Cancelled',
          }),
        ],
        'preparing' => [
          TenantWorkflowAction('Mark ready', 'orders/$id/status', {
            'newStatus': 'Ready',
          }),
        ],
        'ready' => [
          TenantWorkflowAction('Complete', 'orders/$id/status', {
            'newStatus': 'Completed',
          }),
          if ((record['fulfillmentType']?.toString() ?? '').toLowerCase() ==
              'delivery')
            TenantWorkflowAction('Dispatch', 'orders/$id/status', {
              'newStatus': 'OutForDelivery',
            }),
        ],
        'outfordelivery' => [
          TenantWorkflowAction('Complete delivery', 'orders/$id/status', {
            'newStatus': 'Completed',
          }),
        ],
        _ => const [],
      };
    case 'Kitchen':
      return switch (status) {
        'new' => [
          TenantWorkflowAction('Start', 'kitchen/tickets/$id/status', {
            'newStatus': 'InProgress',
          }),
        ],
        'inprogress' => [
          TenantWorkflowAction('Mark ready', 'kitchen/tickets/$id/status', {
            'newStatus': 'Ready',
          }),
        ],
        'ready' => [
          TenantWorkflowAction('Bump ticket', 'kitchen/tickets/$id/status', {
            'newStatus': 'Bumped',
          }),
        ],
        _ => const [],
      };
    case 'Reservations':
      return switch (status) {
        'requested' => [
          TenantWorkflowAction('Confirm', 'reservations/$id/confirm', const {}),
          TenantWorkflowAction('Cancel', 'reservations/$id/cancel', const {}),
        ],
        'confirmed' => [
          TenantWorkflowAction(
            'Seat',
            'reservations/$id/seat',
            const {},
            input: TenantWorkflowInput.diningTableId,
          ),
          TenantWorkflowAction('No-show', 'reservations/$id/no-show', const {}),
          TenantWorkflowAction('Cancel', 'reservations/$id/cancel', const {}),
        ],
        'seated' => [
          TenantWorkflowAction(
            'Complete',
            'reservations/$id/complete',
            const {},
          ),
          TenantWorkflowAction('No-show', 'reservations/$id/no-show', const {}),
        ],
        _ => const [],
      };
    case 'Waitlist':
      return switch (status) {
        'waiting' => [
          TenantWorkflowAction('Notify', 'waitlist/$id/notify', const {}),
          TenantWorkflowAction('Cancel', 'waitlist/$id/cancel', const {}),
        ],
        'notified' => [
          TenantWorkflowAction(
            'Seat',
            'waitlist/$id/seat',
            const {},
            input: TenantWorkflowInput.diningTableId,
          ),
          TenantWorkflowAction('Cancel', 'waitlist/$id/cancel', const {}),
        ],
        _ => const [],
      };
    case 'Deliveries':
      return switch (status) {
        'pending' => [
          TenantWorkflowAction(
            'Assign driver',
            'deliveries/$id/assign',
            const {},
            input: TenantWorkflowInput.driverId,
          ),
          TenantWorkflowAction('Mark failed', 'deliveries/$id/status', {
            'status': 'Failed',
          }),
        ],
        'assigned' => [
          TenantWorkflowAction('Start delivery', 'deliveries/$id/status', {
            'status': 'InTransit',
          }),
          TenantWorkflowAction('Mark failed', 'deliveries/$id/status', {
            'status': 'Failed',
          }),
        ],
        'intransit' => [
          TenantWorkflowAction('Mark delivered', 'deliveries/$id/status', {
            'status': 'Delivered',
          }),
          TenantWorkflowAction('Mark failed', 'deliveries/$id/status', {
            'status': 'Failed',
          }),
        ],
        'failed' => [
          TenantWorkflowAction('Retry delivery', 'deliveries/$id/status', {
            'status': 'Pending',
          }),
        ],
        _ => const [],
      };
    case 'Tables':
      return switch (status) {
        'available' => [
          TenantWorkflowAction('Seat guests', 'dining-tables/$id/status', {
            'status': 'Occupied',
          }),
          TenantWorkflowAction('Reserve table', 'dining-tables/$id/status', {
            'status': 'Reserved',
          }),
        ],
        'occupied' => [
          TenantWorkflowAction('Clear table', 'dining-tables/$id/status', {
            'status': 'Available',
          }),
        ],
        'reserved' => [
          TenantWorkflowAction('Seat guests', 'dining-tables/$id/status', {
            'status': 'Occupied',
          }),
          TenantWorkflowAction(
            'Release reservation',
            'dining-tables/$id/status',
            {'status': 'Available'},
          ),
        ],
        _ => const [],
      };
    case 'Inventory':
      return [
        TenantWorkflowAction(
          'Receive stock',
          'inventory-items/$id/adjust',
          const {'movementType': 'Received'},
          input: TenantWorkflowInput.stockQuantityAndReason,
        ),
        TenantWorkflowAction(
          'Adjust stock',
          'inventory-items/$id/adjust',
          const {'movementType': 'Adjusted'},
          input: TenantWorkflowInput.stockQuantityAndReason,
        ),
        TenantWorkflowAction(
          'Record waste',
          'inventory-items/$id/waste',
          const {},
          input: TenantWorkflowInput.stockWaste,
        ),
      ];
    case 'Inventory counts':
      return switch (status) {
        'inprogress' => [
          TenantWorkflowAction(
            'Record count',
            'inventory-counts/$id/lines',
            const {},
            method: 'PUT',
            input: TenantWorkflowInput.inventoryCountLine,
          ),
          TenantWorkflowAction(
            'Submit for approval',
            'inventory-counts/$id/submit',
            const {},
          ),
        ],
        'pendingapproval' => [
          TenantWorkflowAction(
            'Approve count',
            'inventory-counts/$id/approve',
            const {},
          ),
        ],
        _ => const [],
      };
    case 'Menu':
      if (record['isAvailable'] is! bool) return const [];
      final isAvailable = record['isAvailable'] as bool;
      return [
        TenantWorkflowAction(
          isAvailable ? 'Disable item' : 'Enable item',
          'menu-items/$id/availability',
          {'isAvailable': !isAvailable},
        ),
      ];
    case 'Time off':
      return switch (status) {
        'pending' => [
          TenantWorkflowAction('Approve', 'time-off/$id/review', const {
            'approve': true,
          }),
          TenantWorkflowAction('Reject', 'time-off/$id/review', const {
            'approve': false,
          }),
        ],
        'approved' => [
          TenantWorkflowAction(
            'Cancel request',
            'time-off/$id/cancel',
            const {},
          ),
        ],
        _ => const [],
      };
    case 'Shift assignments':
      return switch (status) {
        'scheduled' => [
          TenantWorkflowAction('Complete', 'shift-assignments/$id', const {
            'status': 'Completed',
          }, method: 'PUT'),
          TenantWorkflowAction('No-show', 'shift-assignments/$id', const {
            'status': 'NoShow',
          }, method: 'PUT'),
          TenantWorkflowAction(
            'Cancel',
            'shift-assignments/$id/cancel',
            const {},
          ),
        ],
        'confirmed' => [
          TenantWorkflowAction('Complete', 'shift-assignments/$id', const {
            'status': 'Completed',
          }, method: 'PUT'),
          TenantWorkflowAction('No-show', 'shift-assignments/$id', const {
            'status': 'NoShow',
          }, method: 'PUT'),
          TenantWorkflowAction(
            'Cancel',
            'shift-assignments/$id/cancel',
            const {},
          ),
        ],
        _ => const [],
      };
    default:
      return const [];
  }
}

String? _stringValue(Map<String, dynamic> record, List<String> keys) {
  for (final key in keys) {
    final value = record[key];
    if (value != null && value.toString().trim().isNotEmpty) {
      return value.toString();
    }
  }
  return null;
}
