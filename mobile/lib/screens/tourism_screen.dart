import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';

class TourismScreen extends StatefulWidget {
  const TourismScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<TourismScreen> createState() => _TourismScreenState();
}

class _TourismScreenState extends State<TourismScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  Map<String, dynamic>? _dashboard;
  List<Map<String, dynamic>> _destinations = [];
  List<Map<String, dynamic>> _packages = [];
  List<Map<String, dynamic>> _departures = [];
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final responses = await Future.wait<dynamic>([
        hospitalityApi.getJson(
          'tourism/dashboard',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'tourism/destinations',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'tourism/packages',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'tourism/departures',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _dashboard = responses[0] is Map
            ? Map<String, dynamic>.from(responses[0] as Map)
            : null;
        _destinations = responses[1] as List<Map<String, dynamic>>;
        _packages = responses[2] as List<Map<String, dynamic>>;
        _departures = responses[3] as List<Map<String, dynamic>>;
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

  Future<void> _createDestination() async {
    final nameController = TextEditingController();
    final countryController = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create destination'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(labelText: 'Destination name'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: countryController,
              decoration: const InputDecoration(
                labelText: 'Country code',
                hintText: 'e.g. GH',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: nameController.text.trim().isEmpty
                ? null
                : () => Navigator.pop(context, true),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (result != true || !mounted) {
      nameController.dispose();
      countryController.dispose();
      return;
    }
    final name = nameController.text.trim();
    final country = countryController.text.trim();
    nameController.dispose();
    countryController.dispose();
    await _runAction(
      () => hospitalityApi.postJson(
        'tourism/destinations',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'name': name,
          'countryCode': country.isEmpty ? null : country.toUpperCase(),
          'description': null,
        },
      ),
      'Destination created.',
    );
  }

  Future<void> _createPackage() async {
    if (_destinations.isEmpty) {
      setState(
        () => _error = 'Create a destination before creating a package.',
      );
      return;
    }
    String? destinationId = _string(_destinations.first, 'id');
    final nameController = TextEditingController();
    final codeController = TextEditingController();
    final daysController = TextEditingController(text: '3');
    final currencyController = TextEditingController(text: _baseCurrencyHint);
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create package'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: destinationId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Destination'),
                  items: [
                    for (final destination in _destinations)
                      if (_string(destination, 'id') case final String id)
                        DropdownMenuItem(
                          value: id,
                          child: Text(
                            _string(destination, 'name') ?? 'Destination',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => destinationId = value),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: codeController,
                  decoration: const InputDecoration(labelText: 'Package code'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: 'Package name'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: daysController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Duration days'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: currencyController,
                  decoration: const InputDecoration(labelText: 'Currency'),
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
                  destinationId == null ||
                      codeController.text.trim().isEmpty ||
                      nameController.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (result != true || !mounted) {
      nameController.dispose();
      codeController.dispose();
      daysController.dispose();
      currencyController.dispose();
      return;
    }
    final values = (
      codeController.text.trim(),
      nameController.text.trim(),
      int.tryParse(daysController.text.trim()) ?? 0,
      currencyController.text.trim().toUpperCase(),
    );
    nameController.dispose();
    codeController.dispose();
    daysController.dispose();
    currencyController.dispose();
    await _runAction(
      () => hospitalityApi.postJson(
        'tourism/packages',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'id': null,
          'destinationId': destinationId,
          'code': values.$1,
          'name': values.$2,
          'description': null,
          'durationDays': values.$3,
          'currencyCode': values.$4,
        },
      ),
      'Tourism package created.',
    );
  }

  Future<void> _changePackageStatus(
    Map<String, dynamic> package, {
    required bool publish,
  }) async {
    final id = _string(package, 'id');
    if (id == null || _saving) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'tourism/packages/$id/${publish ? 'publish' : 'retire'}',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      ),
      publish ? 'Package published.' : 'Package retired.',
    );
  }

  Future<void> _createDeparture() async {
    if (_packages.isEmpty) {
      setState(() => _error = 'Create a package before creating a departure.');
      return;
    }
    String? packageId = _string(_packages.first, 'id');
    var startsOn = _today();
    var endsOn = _today();
    final minimumController = TextEditingController(text: '1');
    final capacityController = TextEditingController(text: '20');
    final priceController = TextEditingController(text: '0');
    final costController = TextEditingController(text: '0');
    final currencyController = TextEditingController(text: _baseCurrencyHint);
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create departure'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: packageId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Package'),
                  items: [
                    for (final package in _packages)
                      if (_string(package, 'id') case final String id)
                        DropdownMenuItem(
                          value: id,
                          child: Text(
                            _string(package, 'name') ?? 'Package',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                  ],
                  onChanged: (value) => setDialogState(() => packageId = value),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () async {
                    final selected = await showDatePicker(
                      context: context,
                      initialDate:
                          DateTime.tryParse(startsOn) ?? DateTime.now(),
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                    );
                    if (selected != null) {
                      setDialogState(() => startsOn = _dateOnly(selected));
                    }
                  },
                  child: Text('Starts · $startsOn'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () async {
                    final selected = await showDatePicker(
                      context: context,
                      initialDate: DateTime.tryParse(endsOn) ?? DateTime.now(),
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                    );
                    if (selected != null) {
                      setDialogState(() => endsOn = _dateOnly(selected));
                    }
                  },
                  child: Text('Ends · $endsOn'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: minimumController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Minimum travelers',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: capacityController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Capacity'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: currencyController,
                  decoration: const InputDecoration(labelText: 'Currency'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: priceController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Price per traveler',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: costController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Cost budget'),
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
              onPressed: packageId == null
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (result != true || !mounted) {
      minimumController.dispose();
      capacityController.dispose();
      priceController.dispose();
      costController.dispose();
      currencyController.dispose();
      return;
    }
    final minimum = int.tryParse(minimumController.text.trim()) ?? 0;
    final capacity = int.tryParse(capacityController.text.trim()) ?? 0;
    final price = double.tryParse(priceController.text.trim()) ?? -1;
    final cost = double.tryParse(costController.text.trim()) ?? -1;
    final currency = currencyController.text.trim().toUpperCase();
    minimumController.dispose();
    capacityController.dispose();
    priceController.dispose();
    costController.dispose();
    currencyController.dispose();
    await _runAction(
      () => hospitalityApi.postJson(
        'tourism/departures',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'packageId': packageId,
          'startsOn': startsOn,
          'endsOn': endsOn,
          'minimumTravelers': minimum,
          'capacity': capacity,
          'currencyCode': currency,
          'pricePerTraveler': price,
          'costBudget': cost,
        },
      ),
      'Departure created.',
    );
  }

  Future<void> _departureAction(
    Map<String, dynamic> departure,
    String action,
  ) async {
    final id = _string(departure, 'id');
    if (id == null || _saving) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'tourism/departures/$id/$action',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      ),
      switch (action) {
        'confirm' => 'Departure confirmed.',
        'start' => 'Departure started.',
        'complete' => 'Departure completed.',
        _ => 'Departure updated.',
      },
    );
  }

  String get _baseCurrencyHint => 'USD';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Tourism'),
      actions: [
        IconButton(
          tooltip: 'Refresh tourism',
          onPressed: _loading || _saving ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
      bottom: TabBar(
        controller: _tabs,
        tabs: const [
          Tab(text: 'Overview'),
          Tab(text: 'Packages'),
          Tab(text: 'Departures'),
        ],
      ),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _TourismError(message: _error!, onRetry: _load)
        : RefreshIndicator(
            onRefresh: _load,
            child: TabBarView(
              controller: _tabs,
              children: [
                _buildOverview(),
                _buildPackages(),
                _buildDepartures(),
              ],
            ),
          ),
  );

  Widget _buildOverview() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(14),
    children: [
      if (_notice != null) _TourismBanner(message: _notice!, error: false),
      if (_dashboard == null)
        const _TourismEmpty(
          title: 'No tourism metrics',
          detail: 'Sales pipeline metrics are unavailable.',
        )
      else
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _metricCard('Open leads', _dashboard!['openLeads']),
            _metricCard('Pending quotes', _dashboard!['pendingQuotes']),
            _metricCard('Expiring quotes', _dashboard!['expiringQuotes']),
            _metricCard(
              'Upcoming departures',
              _dashboard!['upcomingDepartures'],
            ),
            _metricCard(
              'Low-fill departures',
              _dashboard!['lowFillDepartures'],
            ),
          ],
        ),
      const SizedBox(height: 14),
      FilledButton.icon(
        onPressed: _saving ? null : _createDestination,
        icon: const Icon(Icons.add_location_alt_outlined),
        label: const Text('Create destination'),
      ),
      const SizedBox(height: 10),
      if (_destinations.isEmpty)
        const _TourismEmpty(
          title: 'No destinations',
          detail: 'Create a destination before packaging tours.',
        )
      else
        for (final destination in _destinations)
          Card(
            child: ListTile(
              leading: const Icon(Icons.place_outlined, color: indigo),
              title: Text(_string(destination, 'name') ?? 'Destination'),
              subtitle: Text(
                _string(destination, 'countryCode') ?? 'Country unavailable',
              ),
            ),
          ),
    ],
  );

  Widget _metricCard(String label, dynamic value) => SizedBox(
    width: 150,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: Color(0xFF667085))),
            const SizedBox(height: 4),
            Text(
              '$value',
              style: const TextStyle(
                color: enamel,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildPackages() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(14),
    children: [
      FilledButton.icon(
        onPressed: _saving ? null : _createPackage,
        icon: const Icon(Icons.add),
        label: const Text('Create package'),
      ),
      const SizedBox(height: 12),
      if (_packages.isEmpty)
        const _TourismEmpty(
          title: 'No packages',
          detail: 'Create a package for an existing destination.',
        )
      else
        for (final package in _packages) ...[
          Card(
            child: ExpansionTile(
              leading: const Icon(Icons.route_outlined, color: indigo),
              title: Text(
                _string(package, 'name') ??
                    _string(package, 'code') ??
                    'Package',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                '${_string(package, 'code') ?? ''} · '
                '${_string(package, 'status') ?? 'Draft'}',
              ),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              children: [
                _TourismSummary(
                  label: 'Duration',
                  value: '${package['durationDays'] ?? 0} days',
                ),
                _TourismSummary(
                  label: 'Currency',
                  value: _string(package, 'currencyCode') ?? 'Unavailable',
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: _saving
                          ? null
                          : () => _changePackageStatus(package, publish: true),
                      child: const Text('Publish'),
                    ),
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => _changePackageStatus(package, publish: false),
                      child: const Text('Retire'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
    ],
  );

  Widget _buildDepartures() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(14),
    children: [
      FilledButton.icon(
        onPressed: _saving ? null : _createDeparture,
        icon: const Icon(Icons.add),
        label: const Text('Create departure'),
      ),
      const SizedBox(height: 12),
      if (_departures.isEmpty)
        const _TourismEmpty(
          title: 'No departures',
          detail: 'Create a departure for an existing package.',
        )
      else
        for (final departure in _departures) ...[
          Card(
            child: ExpansionTile(
              leading: const Icon(Icons.flight_takeoff_outlined, color: indigo),
              title: Text(
                _string(departure, 'packageName') ??
                    _string(departure, 'packageCode') ??
                    'Departure',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                '${_string(departure, 'startsOn') ?? ''} – '
                '${_string(departure, 'endsOn') ?? ''} · '
                '${_string(departure, 'status') ?? 'Unknown'}',
              ),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              children: [
                _TourismSummary(
                  label: 'Capacity',
                  value: '${departure['capacity'] ?? 0}',
                ),
                _TourismSummary(
                  label: 'Travelers',
                  value: '${departure['confirmedTravelers'] ?? 0}',
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: _saving
                          ? null
                          : () => _departureAction(departure, 'confirm'),
                      child: const Text('Confirm'),
                    ),
                    OutlinedButton(
                      onPressed: _saving
                          ? null
                          : () => _departureAction(departure, 'start'),
                      child: const Text('Start'),
                    ),
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => _departureAction(departure, 'complete'),
                      child: const Text('Complete'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
    ],
  );
}

class _TourismSummary extends StatelessWidget {
  const _TourismSummary({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 110,
          child: Text(label, style: const TextStyle(color: Color(0xFF667085))),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

class _TourismBanner extends StatelessWidget {
  const _TourismBanner({required this.message, required this.error});

  final String message;
  final bool error;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    margin: const EdgeInsets.only(bottom: 10),
    decoration: BoxDecoration(
      color: error ? const Color(0xFFFFF1F0) : const Color(0xFFEAF7F3),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
        color: error ? const Color(0xFFF2B8B5) : const Color(0xFFB8E3D8),
      ),
    ),
    child: Text(
      message,
      style: TextStyle(
        color: error ? const Color(0xFFB42318) : const Color(0xFF17685F),
      ),
    ),
  );
}

class _TourismEmpty extends StatelessWidget {
  const _TourismEmpty({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 28),
    child: Column(
      children: [
        const Icon(Icons.travel_explore, size: 36, color: indigo),
        const SizedBox(height: 8),
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(
          detail,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF667085)),
        ),
      ],
    ),
  );
}

class _TourismError extends StatelessWidget {
  const _TourismError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, color: Color(0xFFB42318), size: 36),
          const SizedBox(height: 10),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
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

String _today() => _dateOnly(DateTime.now());

String _dateOnly(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';
