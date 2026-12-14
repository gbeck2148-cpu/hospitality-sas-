import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';

class DeliveriesScreen extends StatefulWidget {
  const DeliveriesScreen({
    super.key,
    required this.session,
    this.initialVenueId,
  });

  final MobileSession session;
  final String? initialVenueId;

  @override
  State<DeliveriesScreen> createState() => _DeliveriesScreenState();
}

class _DeliveriesScreenState extends State<DeliveriesScreen> {
  List<Map<String, dynamic>> _venues = [];
  List<Map<String, dynamic>> _deliveries = [];
  List<Map<String, dynamic>> _readyOrders = [];
  List<Map<String, dynamic>> _riders = [];
  List<Map<String, dynamic>> _riderRequests = [];
  List<Map<String, dynamic>> _staff = [];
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
          _deliveries = [];
          _loading = false;
        });
        return;
      }
      final deliveryQuery = <String, String>{
        'venueId': venueId,
        'page': '1',
        'pageSize': '100',
        if (_statusFilter != 'All') 'status': _statusFilter,
      };
      final responses = await Future.wait<dynamic>([
        hospitalityApi.getJson(
          'deliveries',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: deliveryQuery,
        ),
        hospitalityApi.getJson(
          'orders',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {
            'venueId': venueId,
            'status': 'Ready',
            'page': '1',
            'pageSize': '100',
          },
        ),
        hospitalityApi.getRows(
          'deliveries/riders',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'deliveries/rider-links',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'staff-members',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': venueId, 'page': '1', 'pageSize': '100'},
        ),
      ]);
      final deliveryPage = responses[0];
      final orderPage = responses[1];
      if (deliveryPage is! Map ||
          deliveryPage['items'] is! List ||
          orderPage is! Map ||
          orderPage['items'] is! List) {
        throw const FormatException('Delivery data is invalid.');
      }
      if (!mounted) return;
      setState(() {
        _venueId = venueId;
        _venues = venues;
        _deliveries = (deliveryPage['items'] as List)
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        _readyOrders = (orderPage['items'] as List)
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        _riders = responses[2] as List<Map<String, dynamic>>;
        _riderRequests = responses[3] as List<Map<String, dynamic>>;
        _staff = responses[4] as List<Map<String, dynamic>>;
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

  Future<void> _createDelivery() async {
    if (_venueId == null) return;
    final candidates = _readyOrders.where((order) {
      final fulfillment = (_string(order, 'fulfillmentType') ?? '')
          .toLowerCase();
      return fulfillment == 'delivery';
    }).toList();
    if (candidates.isEmpty) {
      setState(
        () => _error =
            'No Ready delivery orders are available for a new delivery.',
      );
      return;
    }
    String? orderId;
    String? riderId;
    final addressController = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create delivery'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: orderId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Ready order'),
                  items: [
                    for (final order in candidates)
                      if (_string(order, 'id') case final String id)
                        DropdownMenuItem(
                          value: id,
                          child: Text(
                            'Order ${_string(order, 'orderNumber') ?? id}',
                          ),
                        ),
                  ],
                  onChanged: (value) => setDialogState(() => orderId = value),
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextField(
                  controller: addressController,
                  decoration: const InputDecoration(
                    labelText: 'Delivery address',
                  ),
                ),
                const SizedBox(height: MobileSpacing.xs),
                DropdownButtonFormField<String>(
                  initialValue: riderId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Approved rider',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('Assign later'),
                    ),
                    for (final rider in _riders)
                      if (_string(rider, 'id') case final String id)
                        DropdownMenuItem(
                          value: id,
                          child: Text(_string(rider, 'name') ?? 'Rider'),
                        ),
                  ],
                  onChanged: (value) => setDialogState(() => riderId = value),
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
              onPressed: orderId == null
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (result != true || !mounted) {
      addressController.dispose();
      return;
    }
    final address = addressController.text.trim();
    addressController.dispose();
    await _runAction(
      () => hospitalityApi.postJson(
        'deliveries',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'orderId': orderId,
          'venueId': _venueId,
          'deliveryAddress': address.isEmpty ? null : address,
          'riderId': riderId,
        },
      ),
      'Delivery created.',
    );
  }

  Future<void> _assign(Map<String, dynamic> delivery) async {
    final id = _string(delivery, 'id');
    if (id == null) return;
    String? assignmentType;
    String? riderId;
    String? staffId;
    final selected = await showDialog<(String, String)?>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Assign delivery'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: assignmentType,
                decoration: const InputDecoration(labelText: 'Assignee type'),
                items: const [
                  DropdownMenuItem(
                    value: 'rider',
                    child: Text('Approved rider'),
                  ),
                  DropdownMenuItem(value: 'staff', child: Text('Staff driver')),
                ],
                onChanged: (value) =>
                    setDialogState(() => assignmentType = value),
              ),
              const SizedBox(height: MobileSpacing.xs),
              if (assignmentType == 'rider')
                DropdownButtonFormField<String>(
                  initialValue: riderId,
                  decoration: const InputDecoration(labelText: 'Rider'),
                  items: [
                    for (final rider in _riders)
                      if (_string(rider, 'id') case final String id)
                        DropdownMenuItem(
                          value: id,
                          child: Text(_string(rider, 'name') ?? 'Rider'),
                        ),
                  ],
                  onChanged: (value) => setDialogState(() => riderId = value),
                )
              else if (assignmentType == 'staff')
                DropdownButtonFormField<String>(
                  initialValue: staffId,
                  decoration: const InputDecoration(labelText: 'Staff member'),
                  items: [
                    for (final member in _staff)
                      if (_string(member, 'id') case final String id)
                        DropdownMenuItem(
                          value: id,
                          child: Text(
                            '${_string(member, 'firstName') ?? ''} '
                            '${_string(member, 'lastName') ?? ''}',
                          ),
                        ),
                  ],
                  onChanged: (value) => setDialogState(() => staffId = value),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed:
                  assignmentType == null ||
                      (assignmentType == 'rider' ? riderId : staffId) == null
                  ? null
                  : () {
                      final type = assignmentType;
                      final assigneeId = type == 'rider' ? riderId : staffId;
                      if (type != null && assigneeId != null) {
                        Navigator.pop(context, (type, assigneeId));
                      }
                    },
              child: const Text('Assign'),
            ),
          ],
        ),
      ),
    );
    if (selected == null) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'deliveries/$id/${selected.$1 == 'rider' ? 'assign-rider' : 'assign'}',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: selected.$1 == 'rider'
            ? {'riderId': selected.$2}
            : {'driverId': selected.$2},
      ),
      'Driver assigned.',
    );
  }

  Future<void> _reviewRiderRequest(
    Map<String, dynamic> request,
    bool approve,
  ) async {
    final id = _string(request, 'id');
    if (id == null) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'deliveries/rider-links/$id/review',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'approve': approve},
      ),
      approve ? 'Rider approved.' : 'Rider application declined.',
    );
  }

  Future<void> _updateStatus(
    Map<String, dynamic> delivery,
    String status,
  ) async {
    final id = _string(delivery, 'id');
    if (id == null) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'deliveries/$id/status',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'status': status, 'driverNotes': null},
      ),
      'Delivery status updated.',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Deliveries'),
      actions: [
        IconButton(
          tooltip: 'Refresh deliveries',
          onPressed: _loading || _saving ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _loading || _saving ? null : _createDelivery,
      icon: const Icon(Icons.add),
      label: const Text('New delivery'),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _DeliveriesError(message: _error!, onRetry: _load)
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(MobileSpacing.fieldInset),
              children: [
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
                  onChanged: (value) {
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
                    DropdownMenuItem(value: 'Pending', child: Text('Pending')),
                    DropdownMenuItem(
                      value: 'Assigned',
                      child: Text('Assigned'),
                    ),
                    DropdownMenuItem(
                      value: 'InTransit',
                      child: Text('In transit'),
                    ),
                    DropdownMenuItem(
                      value: 'Delivered',
                      child: Text('Delivered'),
                    ),
                    DropdownMenuItem(value: 'Failed', child: Text('Failed')),
                  ],
                  onChanged: (value) {
                    setState(() => _statusFilter = value ?? 'All');
                    _load();
                  },
                ),
                if (_notice != null)
                  _DeliveriesBanner(message: _notice!, error: false),
                if (_riderRequests.isNotEmpty) ...[
                  const SizedBox(height: MobileSpacing.sm),
                  const Text(
                    'Rider applications',
                    style: TextStyle(
                      color: enamel,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  for (final request in _riderRequests) ...[
                    const SizedBox(height: MobileSpacing.xs),
                    Card(
                      child: ListTile(
                        title: Text(_string(request, 'riderName') ?? 'Rider'),
                        subtitle: Text(
                          _string(request, 'status') ??
                              _string(request, 'email') ??
                              'Pending review',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Approve rider',
                              onPressed: _saving
                                  ? null
                                  : () => _reviewRiderRequest(request, true),
                              icon: const Icon(Icons.check_circle_outline),
                            ),
                            IconButton(
                              tooltip: 'Decline rider',
                              onPressed: _saving
                                  ? null
                                  : () => _reviewRiderRequest(request, false),
                              icon: const Icon(Icons.cancel_outlined),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: MobileSpacing.sm),
                if (_deliveries.isEmpty)
                  const _DeliveriesEmpty(
                    title: 'No deliveries',
                    detail: 'Create a delivery for a Ready delivery order.',
                  )
                else
                  for (final delivery in _deliveries) ...[
                    _deliveryCard(delivery),
                    const SizedBox(height: MobileSpacing.xs),
                  ],
              ],
            ),
          ),
  );

  Widget _deliveryCard(Map<String, dynamic> delivery) {
    final status = _string(delivery, 'status') ?? 'Unknown';
    return Card(
      child: ExpansionTile(
        leading: Icon(
          status == 'Delivered'
              ? Icons.check_circle_outline
              : Icons.delivery_dining_outlined,
          color: status == 'Delivered' ? teal : indigo,
        ),
        title: Text(
          'Order ${_string(delivery, 'orderNumber') ?? _string(delivery, 'orderId') ?? ''}',
          style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '$status · ${_string(delivery, 'driverName') ?? 'Unassigned'}',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(
          MobileSpacing.md,
          0,
          MobileSpacing.md,
          MobileSpacing.fieldInset,
        ),
        children: [
          if (_string(delivery, 'deliveryAddress') case final String address
              when address.isNotEmpty)
            Text(address),
          const SizedBox(height: MobileSpacing.xs),
          Wrap(
            spacing: MobileSpacing.xs,
            children: [
              if (status == 'Pending' || status == 'Assigned')
                OutlinedButton(
                  onPressed: _saving ? null : () => _assign(delivery),
                  child: const Text('Assign'),
                ),
              if (status == 'Pending')
                OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => _updateStatus(delivery, 'Failed'),
                  child: const Text('Mark failed'),
                ),
              if (status == 'Assigned')
                OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => _updateStatus(delivery, 'InTransit'),
                  child: const Text('Start'),
                ),
              if (status == 'InTransit') ...[
                OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => _updateStatus(delivery, 'Delivered'),
                  child: const Text('Delivered'),
                ),
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => _updateStatus(delivery, 'Failed'),
                  child: const Text('Failed'),
                ),
              ],
              if (status == 'Failed')
                OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => _updateStatus(delivery, 'Pending'),
                  child: const Text('Retry'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DeliveriesBanner extends StatelessWidget {
  const _DeliveriesBanner({required this.message, required this.error});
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

class _DeliveriesEmpty extends StatelessWidget {
  const _DeliveriesEmpty({required this.title, required this.detail});
  final String title;
  final String detail;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.xlPlus),
    child: Column(
      children: [
        const Icon(
          Icons.delivery_dining_outlined,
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

class _DeliveriesError extends StatelessWidget {
  const _DeliveriesError({required this.message, required this.onRetry});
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
