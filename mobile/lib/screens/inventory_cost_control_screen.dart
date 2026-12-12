import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';

class InventoryCostControlScreen extends StatefulWidget {
  const InventoryCostControlScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<InventoryCostControlScreen> createState() =>
      _InventoryCostControlScreenState();
}

class _InventoryCostControlScreenState
    extends State<InventoryCostControlScreen> {
  List<Map<String, dynamic>> _venues = [];
  List<Map<String, dynamic>> _locations = [];
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _waste = [];
  List<Map<String, dynamic>> _transfers = [];
  Map<String, dynamic>? _valuation;
  String? _venueId;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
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
      if (venueId == null ||
          !venues.any((venue) => _text(venue, 'id') == venueId)) {
        venueId = venues.isEmpty ? null : _text(venues.first, 'id');
      }
      if (venueId == null) {
        setState(() {
          _venues = venues;
          _loading = false;
        });
        return;
      }
      final locations = await hospitalityApi.getRows(
        'inventory-cost-control/locations',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: {'venueId': venueId},
      );
      final items = await hospitalityApi.getRows(
        'inventory-items',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: {'venueId': venueId},
      );
      final waste = await hospitalityApi.getRows(
        'inventory-cost-control/waste',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: {'venueId': venueId},
      );
      final transfers = await hospitalityApi.getRows(
        'inventory-cost-control/transfers',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: {'venueId': venueId},
      );
      final valuation = await hospitalityApi.getJson(
        'inventory-cost-control/reports/valuation',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: {'venueId': venueId},
      );
      if (!mounted) return;
      setState(() {
        _venues = venues;
        _venueId = venueId;
        _locations = locations;
        _items = items;
        _waste = waste;
        _transfers = transfers;
        _valuation = valuation is Map
            ? Map<String, dynamic>.from(valuation)
            : null;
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

  Future<void> _createWaste() async {
    if (_locations.isEmpty || _items.isEmpty) {
      setState(
        () => _error =
            'Locations and inventory items are required before recording waste.',
      );
      return;
    }
    String? locationId = _text(_locations.first, 'id');
    String? itemId = _text(_items.first, 'id');
    final reasonController = TextEditingController(text: 'spoilage');
    final quantityController = TextEditingController(text: '1');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Record waste'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: locationId,
                  decoration: const InputDecoration(labelText: 'Location'),
                  items: [
                    for (final location in _locations)
                      DropdownMenuItem(
                        value: _text(location, 'id'),
                        child: Text(_text(location, 'name') ?? 'Location'),
                      ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => locationId = value),
                ),
                DropdownButtonFormField<String>(
                  initialValue: itemId,
                  decoration: const InputDecoration(labelText: 'Item'),
                  items: [
                    for (final item in _items)
                      DropdownMenuItem(
                        value: _text(item, 'id'),
                        child: Text(_text(item, 'name') ?? 'Item'),
                      ),
                  ],
                  onChanged: (value) => setDialogState(() => itemId = value),
                ),
                TextField(
                  controller: reasonController,
                  decoration: const InputDecoration(labelText: 'Reason code'),
                ),
                TextField(
                  controller: quantityController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Quantity'),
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
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) {
      reasonController.dispose();
      quantityController.dispose();
      return;
    }
    final quantity = double.tryParse(quantityController.text.trim());
    final reason = reasonController.text.trim();
    reasonController.dispose();
    quantityController.dispose();
    if (locationId == null ||
        itemId == null ||
        quantity == null ||
        quantity <= 0 ||
        reason.isEmpty) {
      setState(
        () =>
            _error = 'Complete the waste location, item, reason and quantity.',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await hospitalityApi.postJson(
        'inventory-cost-control/waste',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'locationId': locationId,
          'reasonCode': reason,
          'lines': [
            {'inventoryItemId': itemId, 'quantity': quantity},
          ],
        },
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Waste document created.')),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _submitWaste(Map<String, dynamic> document) async {
    final id = _text(document, 'id');
    if (id == null) return;
    await _runAction(
      'inventory-cost-control/waste/$id/submit',
      {},
      'Waste submitted for approval.',
    );
  }

  Future<void> _approveWaste(Map<String, dynamic> document) async {
    final id = _text(document, 'id');
    if (id == null) return;
    await _runAction(
      'inventory-cost-control/waste/$id/approve',
      {},
      'Waste approved and posted.',
    );
  }

  Future<void> _runAction(
    String path,
    Map<String, dynamic> body,
    String message,
  ) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await hospitalityApi.postJson(
        path,
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: body,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Cost control'),
        bottom: const TabBar(
          isScrollable: true,
          tabs: [
            Tab(text: 'Overview'),
            Tab(text: 'Waste'),
            Tab(text: 'Transfers'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading || _saving ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _saving ? null : _createWaste,
        icon: const Icon(Icons.delete_sweep_outlined),
        label: const Text('Record waste'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      color: Color(0xFFB42318),
                      size: 36,
                    ),
                    const SizedBox(height: 10),
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _load,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                  child: DropdownButtonFormField<String>(
                    initialValue: _venueId,
                    decoration: const InputDecoration(labelText: 'Property'),
                    items: [
                      for (final venue in _venues)
                        DropdownMenuItem(
                          value: _text(venue, 'id'),
                          child: Text(_text(venue, 'name') ?? 'Property'),
                        ),
                    ],
                    onChanged: (value) {
                      setState(() => _venueId = value);
                      _load();
                    },
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    children: [_overviewTab(), _wasteTab(), _transfersTab()],
                  ),
                ),
              ],
            ),
    ),
  );

  Widget _overviewTab() {
    final valuation = _valuation;
    if (valuation == null) {
      return const Center(child: Text('No valuation report available.'));
    }
    final total = valuation['inventoryValueTotal']?.toString() ?? '0';
    final method = valuation['valuationMethod']?.toString() ?? 'Unknown';
    final groups = valuation['groups'];
    final rows = groups is List
        ? groups
              .whereType<Map>()
              .map((row) => Map<String, dynamic>.from(row))
              .toList()
        : <Map<String, dynamic>>[];
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Inventory value',
                  style: TextStyle(color: Color(0xFF667085)),
                ),
                const SizedBox(height: 4),
                Text(
                  total,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    color: enamel,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text('Valuation method: $method'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        for (final row in rows) ...[
          Card(
            child: ListTile(
              title: Text(
                _text(row, 'storeRoom') ?? 'Location',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                '${_text(row, 'category') ?? 'Category'} · '
                'Quantity ${row['quantity'] ?? 0}',
              ),
              trailing: Text(row['value']?.toString() ?? '0'),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _wasteTab() {
    if (_waste.isEmpty) {
      return const Center(child: Text('No waste documents.'));
    }
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        for (final document in _waste) ...[
          Card(
            child: ListTile(
              title: Text(
                _text(document, 'reasonCode') ?? 'Waste',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(_text(document, 'status') ?? 'Unknown'),
              trailing: _wasteActions(document),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget? _wasteActions(Map<String, dynamic> document) {
    final status = _text(document, 'status');
    if (status == 'Draft') {
      return TextButton(
        onPressed: _saving ? null : () => _submitWaste(document),
        child: const Text('Submit'),
      );
    }
    if (status == 'PendingApproval') {
      return TextButton(
        onPressed: _saving ? null : () => _approveWaste(document),
        child: const Text('Approve'),
      );
    }
    return null;
  }

  Widget _transfersTab() {
    if (_transfers.isEmpty) {
      return const Center(child: Text('No stock transfers.'));
    }
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        for (final transfer in _transfers) ...[
          Card(
            child: ListTile(
              title: Text(
                _text(transfer, 'status') ?? 'Transfer',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(_text(transfer, 'notes') ?? ''),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

String? _text(Map<String, dynamic> record, String key) =>
    record[key]?.toString();
