import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';
import '../ui/mobile_summary_row.dart';

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key, required this.session, this.initialVenueId});

  final MobileSession session;
  final String? initialVenueId;

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  List<Map<String, dynamic>> _venues = [];
  List<Map<String, dynamic>> _orders = [];
  List<Map<String, dynamic>> _menuItems = [];
  String? _venueId;
  String _statusFilter = 'All';
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _venueId = widget.initialVenueId;
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final venues = await hospitalityApi.getRows(
        'venues',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      String? venueId = _venueId;
      if (venueId != null &&
          !venues.any((venue) => _string(venue, 'id') == venueId)) {
        venueId = null;
      }
      venueId ??= venues.length == 1 ? _string(venues.single, 'id') : null;
      if (venueId == null) {
        setState(() {
          _venues = venues;
          _orders = [];
          _menuItems = [];
          _loading = false;
        });
        return;
      }
      final query = <String, String>{
        'venueId': venueId,
        'page': '1',
        'pageSize': '100',
        if (_statusFilter != 'All') 'status': _statusFilter,
      };
      final responses = await Future.wait<dynamic>([
        hospitalityApi.getJson(
          'orders',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: query,
        ),
        hospitalityApi.getRows(
          'menu-items',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': venueId, 'page': '1', 'pageSize': '100'},
        ),
      ]);
      final orderPage = responses[0];
      if (orderPage is! Map || orderPage['items'] is! List) {
        throw const FormatException('The order list response is invalid.');
      }
      if (!mounted) return;
      setState(() {
        _venueId = venueId;
        _venues = venues;
        _orders = (orderPage['items'] as List)
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        _menuItems = responses[1] as List<Map<String, dynamic>>;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _runAction(
    Future<dynamic> Function() action,
    String successMessage,
  ) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
      if (!mounted) return;
      setState(() => _notice = successMessage);
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _updateStatus(Map<String, dynamic> order, String status) async {
    final id = _string(order, 'id');
    if (id == null || _saving) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'orders/$id/status',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'newStatus': status},
      ),
      'Order status updated.',
    );
  }

  Future<void> _createOrder() async {
    if (_venueId == null) return;
    if (_menuItems.isEmpty) {
      setState(
        () => _error = 'Add an available menu item before placing an order.',
      );
      return;
    }
    final customerController = TextEditingController();
    final phoneController = TextEditingController();
    String? fulfillmentType;
    String? paymentMethod;
    String? selectedMenuItemId;
    int? quantity;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Place order'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: customerController,
                  decoration: const InputDecoration(labelText: 'Customer name'),
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextField(
                  controller: phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Customer phone (optional)',
                  ),
                ),
                const SizedBox(height: MobileSpacing.xs),
                DropdownButtonFormField<String>(
                  initialValue: fulfillmentType,
                  decoration: const InputDecoration(labelText: 'Fulfillment'),
                  items: const [
                    DropdownMenuItem(value: 'DineIn', child: Text('Dine in')),
                    DropdownMenuItem(value: 'Pickup', child: Text('Pickup')),
                    DropdownMenuItem(
                      value: 'Delivery',
                      child: Text('Delivery'),
                    ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => fulfillmentType = value),
                ),
                const SizedBox(height: MobileSpacing.xs),
                DropdownButtonFormField<String>(
                  initialValue: selectedMenuItemId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Menu item'),
                  items: [
                    for (final item in _menuItems)
                      if (_string(item, 'id') case final String id)
                        DropdownMenuItem(
                          value: id,
                          child: Text(
                            _string(item, 'name') ?? 'Menu item',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => selectedMenuItemId = value),
                ),
                const SizedBox(height: MobileSpacing.xs),
                DropdownButtonFormField<int>(
                  initialValue: quantity,
                  decoration: const InputDecoration(labelText: 'Quantity'),
                  items: [
                    for (var value = 1; value <= 20; value++)
                      DropdownMenuItem(value: value, child: Text('$value')),
                  ],
                  onChanged: (value) => setDialogState(() => quantity = value),
                ),
                const SizedBox(height: MobileSpacing.xs),
                DropdownButtonFormField<String>(
                  initialValue: paymentMethod,
                  decoration: const InputDecoration(
                    labelText: 'Payment method',
                  ),
                  items: const [
                    DropdownMenuItem(value: 'cash', child: Text('Cash')),
                    DropdownMenuItem(
                      value: 'mobile_money',
                      child: Text('Mobile money'),
                    ),
                    DropdownMenuItem(value: 'card', child: Text('Card')),
                    DropdownMenuItem(
                      value: 'bank_transfer',
                      child: Text('Bank transfer'),
                    ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => paymentMethod = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed:
                  customerController.text.trim().isEmpty ||
                      selectedMenuItemId == null ||
                      fulfillmentType == null ||
                      quantity == null ||
                      paymentMethod == null
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Place order'),
            ),
          ],
        ),
      ),
    );
    if (result != true || !mounted) {
      customerController.dispose();
      phoneController.dispose();
      return;
    }
    final selectedFulfillmentType = fulfillmentType;
    final selectedPaymentMethod = paymentMethod;
    final selectedQuantity = quantity;
    final selectedItemId = selectedMenuItemId;
    if (selectedFulfillmentType == null ||
        selectedPaymentMethod == null ||
        selectedQuantity == null ||
        selectedItemId == null) {
      setState(
        () => _error = 'Choose fulfillment, item, quantity, and payment.',
      );
      return;
    }
    final customerName = customerController.text.trim();
    final customerPhone = phoneController.text.trim();
    customerController.dispose();
    phoneController.dispose();
    await _runAction(
      () => hospitalityApi.postJson(
        'orders',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'venueId': _venueId,
          'fulfillmentType': selectedFulfillmentType,
          'channel': 'Counter',
          'lines': [
            {
              'menuItemId': selectedItemId,
              'quantity': selectedQuantity,
              'notes': null,
            },
          ],
          'diningTableId': null,
          'customerName': customerName,
          'customerPhone': customerPhone.isEmpty ? null : customerPhone,
          'paymentMethod': selectedPaymentMethod,
        },
      ),
      'Order placed.',
    );
  }

  Future<void> _openDetails(Map<String, dynamic> order) async {
    final id = _string(order, 'id');
    if (id == null) return;
    try {
      final response = await hospitalityApi.getJson(
        'orders/$id',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (!mounted || response is! Map) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) =>
            _OrderDetails(order: Map<String, dynamic>.from(response)),
      );
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Orders'),
      actions: [
        IconButton(
          tooltip: 'Refresh orders',
          onPressed: _loading || _saving ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _loading || _saving ? null : _createOrder,
      icon: const Icon(Icons.add),
      label: const Text('Place order'),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _OrdersError(message: _error!, onRetry: _load)
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(MobileSpacing.fieldInset),
              children: [
                if (_venues.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: _venueId,
                    decoration: const InputDecoration(labelText: 'Property'),
                    items: [
                      for (final venue in _venues)
                        if (_string(venue, 'id') case final String id)
                          DropdownMenuItem(
                            value: id,
                            child: Text(_string(venue, 'name') ?? 'Property'),
                          ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) {
                            setState(() => _venueId = value);
                            _load();
                          },
                  ),
                const SizedBox(height: MobileSpacing.xs),
                DropdownButtonFormField<String>(
                  initialValue: _statusFilter,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All statuses')),
                    DropdownMenuItem(value: 'Placed', child: Text('Placed')),
                    DropdownMenuItem(
                      value: 'Confirmed',
                      child: Text('Confirmed'),
                    ),
                    DropdownMenuItem(
                      value: 'Preparing',
                      child: Text('Preparing'),
                    ),
                    DropdownMenuItem(value: 'Ready', child: Text('Ready')),
                    DropdownMenuItem(
                      value: 'OutForDelivery',
                      child: Text('Out for delivery'),
                    ),
                    DropdownMenuItem(
                      value: 'Completed',
                      child: Text('Completed'),
                    ),
                    DropdownMenuItem(
                      value: 'Cancelled',
                      child: Text('Cancelled'),
                    ),
                  ],
                  onChanged: (value) {
                    setState(() => _statusFilter = value ?? 'All');
                    _load();
                  },
                ),
                if (_notice != null)
                  _OrdersBanner(message: _notice!, error: false),
                const SizedBox(height: MobileSpacing.buttonVertical),
                if (_orders.isEmpty)
                  const _OrdersEmpty(
                    title: 'No orders',
                    detail: 'Place an order or change the status filter.',
                  )
                else
                  for (final order in _orders) ...[
                    _orderCard(order),
                    const SizedBox(height: MobileSpacing.xs),
                  ],
              ],
            ),
          ),
  );

  Widget _orderCard(Map<String, dynamic> order) {
    final status = _string(order, 'status') ?? 'Unknown';
    final fulfillment =
        _string(order, 'fulfillmentType') ?? 'Fulfillment unavailable';
    return Card(
      child: ExpansionTile(
        leading: Icon(
          status == 'Completed'
              ? Icons.check_circle_outline
              : Icons.receipt_long_outlined,
          color: status == 'Completed' ? teal : indigo,
        ),
        title: Text(
          'Order ${_string(order, 'orderNumber') ?? _string(order, 'id') ?? ''}',
          style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
        ),
        subtitle: Text('$status · $fulfillment'),
        childrenPadding: const EdgeInsets.fromLTRB(
          MobileSpacing.md,
          0,
          MobileSpacing.md,
          MobileSpacing.fieldInset,
        ),
        children: [
          _OrdersSummary(
            label: 'Customer',
            value: _string(order, 'customerName') ?? 'Walk-in',
          ),
          _OrdersSummary(label: 'Total', value: '${order['total'] ?? 0}'),
          _OrdersSummary(
            label: 'Payment',
            value: _string(order, 'paymentStatus') ?? 'Unknown',
          ),
          const SizedBox(height: MobileSpacing.xs),
          Wrap(
            spacing: MobileSpacing.xs,
            children: [
              OutlinedButton(
                onPressed: () => _openDetails(order),
                child: const Text('View details'),
              ),
              if (status == 'Placed')
                OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => _updateStatus(order, 'Confirmed'),
                  child: const Text('Confirm'),
                ),
              if (status == 'Placed')
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => _updateStatus(order, 'Cancelled'),
                  child: const Text('Cancel'),
                ),
              if (status == 'Confirmed')
                OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => _updateStatus(order, 'Preparing'),
                  child: const Text('Start preparing'),
                ),
              if (status == 'Preparing')
                OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => _updateStatus(order, 'Ready'),
                  child: const Text('Mark ready'),
                ),
              if (status == 'Ready')
                OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => _updateStatus(
                          order,
                          fulfillment == 'Delivery'
                              ? 'OutForDelivery'
                              : 'Completed',
                        ),
                  child: Text(
                    fulfillment == 'Delivery' ? 'Dispatch' : 'Complete',
                  ),
                ),
              if (status == 'OutForDelivery')
                OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => _updateStatus(order, 'Completed'),
                  child: const Text('Complete delivery'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OrderDetails extends StatelessWidget {
  const _OrderDetails({required this.order});

  final Map<String, dynamic> order;

  @override
  Widget build(BuildContext context) {
    final rawLines = order['lines'];
    final lines = rawLines is List
        ? rawLines
              .whereType<Map>()
              .map((line) => Map<String, dynamic>.from(line))
              .toList()
        : <Map<String, dynamic>>[];
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.82,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            MobileSpacing.md,
            MobileSpacing.xs,
            MobileSpacing.md,
            MobileSpacing.lg,
          ),
          children: [
            Text(
              'Order ${_string(order, 'orderNumber') ?? _string(order, 'id') ?? ''}',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: enamel,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: MobileSpacing.buttonVertical),
            _OrdersSummary(
              label: 'Status',
              value: _string(order, 'status') ?? 'Unknown',
            ),
            _OrdersSummary(
              label: 'Customer',
              value: _string(order, 'customerName') ?? 'Walk-in',
            ),
            _OrdersSummary(
              label: 'Fulfillment',
              value: _string(order, 'fulfillmentType') ?? 'Unavailable',
            ),
            _OrdersSummary(
              label: 'Subtotal',
              value: '${order['subtotal'] ?? 0}',
            ),
            _OrdersSummary(label: 'Tax', value: '${order['tax'] ?? 0}'),
            _OrdersSummary(label: 'Total', value: '${order['total'] ?? 0}'),
            const SizedBox(height: MobileSpacing.buttonVertical),
            for (final line in lines)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(MobileSpacing.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _string(line, 'menuItemNameSnapshot') ?? 'Menu item',
                        style: const TextStyle(
                          color: enamel,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: MobileSpacing.xxs),
                      Text(
                        'Quantity ${line['quantity'] ?? 0} · '
                        'Line total ${line['lineTotal'] ?? 0}',
                      ),
                      if (_string(line, 'notes') case final String notes
                          when notes.isNotEmpty)
                        Text('Notes: $notes'),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _OrdersSummary extends StatelessWidget {
  const _OrdersSummary({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => MobileSummaryRow(
    label: label,
    value: Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
  );
}

class _OrdersBanner extends StatelessWidget {
  const _OrdersBanner({required this.message, required this.error});

  final String message;
  final bool error;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: MobileSpacing.buttonVertical),
    padding: const EdgeInsets.all(MobileSpacing.sm),
    decoration: BoxDecoration(
      color: error ? MobilePalette.errorSurface : MobilePalette.successSurface,
      borderRadius: BorderRadius.circular(MobileRadius.control),
      border: Border.all(
        color: error
            ? MobilePalette.errorSurfaceBorder
            : MobilePalette.successSurfaceBorder,
      ),
    ),
    child: Text(
      message,
      style: TextStyle(
        color: error ? MobilePalette.errorText : MobilePalette.successText,
      ),
    ),
  );
}

class _OrdersEmpty extends StatelessWidget {
  const _OrdersEmpty({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.xlPlus),
    child: Column(
      children: [
        const Icon(
          Icons.receipt_long_outlined,
          size: MobileIconSize.emptyState,
          color: indigo,
        ),
        const SizedBox(height: MobileSpacing.xs),
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: MobileSpacing.xxs),
        Text(
          detail,
          textAlign: TextAlign.center,
          style: const TextStyle(color: MobilePalette.mutedText),
        ),
      ],
    ),
  );
}

class _OrdersError extends StatelessWidget {
  const _OrdersError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.error_outline,
            color: MobilePalette.errorText,
            size: MobileIconSize.emptyState,
          ),
          const SizedBox(height: MobileSpacing.buttonVertical),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: MobileSpacing.sm),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ],
      ),
    ),
  );
}

String? _string(Map<String, dynamic> record, String key) {
  final value = record[key];
  return value?.toString();
}
