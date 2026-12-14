import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../data/idempotency_key.dart';
import '../ui/mobile_theme.dart';

class FleetScreen extends StatefulWidget {
  const FleetScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<FleetScreen> createState() => _FleetScreenState();
}

class _FleetScreenState extends State<FleetScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  List<Map<String, dynamic>> _vehicles = [];
  List<Map<String, dynamic>> _drivers = [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final responses = await Future.wait<dynamic>([
        hospitalityApi.getRows(
          'fleet/vehicles',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'fleet/drivers',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _vehicles = responses[0] as List<Map<String, dynamic>>;
        _drivers = responses[1] as List<Map<String, dynamic>>;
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

  Future<void> _run(
    Future<dynamic> Function() action,
    String successMessage,
  ) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(successMessage)));
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _createVehicle() async {
    final registration = TextEditingController();
    final make = TextEditingController();
    final model = TextEditingController();
    String? type;
    String? fuel;
    String? ownership;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Add vehicle'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: registration,
                  decoration: const InputDecoration(labelText: 'Registration'),
                ),
                TextField(
                  controller: make,
                  decoration: const InputDecoration(labelText: 'Make'),
                ),
                TextField(
                  controller: model,
                  decoration: const InputDecoration(labelText: 'Model'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'Type'),
                  items: const [
                    DropdownMenuItem(value: 'Car', child: Text('Car')),
                    DropdownMenuItem(value: 'Van', child: Text('Van')),
                    DropdownMenuItem(value: 'Bus', child: Text('Bus')),
                    DropdownMenuItem(value: 'Truck', child: Text('Truck')),
                    DropdownMenuItem(
                      value: 'Motorcycle',
                      child: Text('Motorcycle'),
                    ),
                  ],
                  onChanged: (value) => setDialogState(() => type = value),
                ),
                DropdownButtonFormField<String>(
                  initialValue: fuel,
                  decoration: const InputDecoration(labelText: 'Fuel'),
                  items: const [
                    DropdownMenuItem(value: 'Petrol', child: Text('Petrol')),
                    DropdownMenuItem(value: 'Diesel', child: Text('Diesel')),
                    DropdownMenuItem(value: 'Hybrid', child: Text('Hybrid')),
                    DropdownMenuItem(
                      value: 'Electric',
                      child: Text('Electric'),
                    ),
                  ],
                  onChanged: (value) => setDialogState(() => fuel = value),
                ),
                DropdownButtonFormField<String>(
                  initialValue: ownership,
                  decoration: const InputDecoration(labelText: 'Ownership'),
                  items: const [
                    DropdownMenuItem(value: 'Owned', child: Text('Owned')),
                    DropdownMenuItem(value: 'Leased', child: Text('Leased')),
                    DropdownMenuItem(value: 'Rented', child: Text('Rented')),
                  ],
                  onChanged: (value) => setDialogState(() => ownership = value),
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
                  registration.text.trim().isEmpty ||
                      make.text.trim().isEmpty ||
                      model.text.trim().isEmpty ||
                      type == null ||
                      fuel == null ||
                      ownership == null
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    final registrationValue = registration.text.trim();
    final makeValue = make.text.trim();
    final modelValue = model.text.trim();
    registration.dispose();
    make.dispose();
    model.dispose();
    if (result != true ||
        registrationValue.isEmpty ||
        makeValue.isEmpty ||
        modelValue.isEmpty ||
        type == null ||
        fuel == null ||
        ownership == null) {
      return;
    }
    await _run(
      () => hospitalityApi.postJson(
        'fleet/vehicles',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'idempotencyKey': newIdempotencyKey(),
          'homeVenueId': null,
          'registration': registrationValue,
          'vin': null,
          'make': makeValue,
          'model': modelValue,
          'modelYear': null,
          'type': type,
          'fuelType': fuel,
          'ownership': ownership,
          'seatingCapacity': null,
          'loadCapacityKg': null,
          'tankCapacityLitres': null,
          'acquisitionCost': null,
          'acquiredOn': null,
          'fixedAssetId': null,
          'telematicsDeviceId': null,
          'costCentreCode': null,
        },
      ),
      'Vehicle added.',
    );
  }

  Future<void> _createDriver() async {
    final name = TextEditingController();
    final licenceClass = TextEditingController();
    final licenceNumber = TextEditingController();
    final expiry = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add driver'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'External name'),
              ),
              TextField(
                controller: licenceClass,
                decoration: const InputDecoration(labelText: 'Licence class'),
              ),
              TextField(
                controller: licenceNumber,
                decoration: const InputDecoration(labelText: 'Licence number'),
              ),
              TextField(
                controller: expiry,
                decoration: const InputDecoration(
                  labelText: 'Licence expiry',
                  hintText: 'YYYY-MM-DD',
                ),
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
            child: const Text('Add'),
          ),
        ],
      ),
    );
    final nameValue = name.text.trim();
    final licenceClassValue = licenceClass.text.trim();
    final licenceNumberValue = licenceNumber.text.trim();
    final expiryValue = expiry.text.trim();
    name.dispose();
    licenceClass.dispose();
    licenceNumber.dispose();
    expiry.dispose();
    if (result != true) return;
    if (nameValue.isEmpty ||
        licenceClassValue.isEmpty ||
        licenceNumberValue.isEmpty ||
        DateTime.tryParse(expiryValue) == null) {
      setState(
        () => _error =
            'Enter the driver name, licence class, licence number and a valid expiry date.',
      );
      return;
    }
    await _run(
      () => hospitalityApi.postJson(
        'fleet/drivers',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'idempotencyKey': newIdempotencyKey(),
          'staffMemberId': null,
          'externalName': nameValue,
          'externalContractorReference': null,
          'licenceClass': licenceClassValue,
          'licenceNumber': licenceNumberValue,
          'licenceExpiresOn': expiryValue,
          'endorsements': <String>[],
          'vehicleQualifications': <String>['Car'],
        },
      ),
      'Driver added.',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Fleet'),
      bottom: TabBar(
        controller: _tabs,
        tabs: const [
          Tab(text: 'Vehicles'),
          Tab(text: 'Drivers'),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Refresh fleet',
          onPressed: _loading || _saving ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton(
      onPressed: _saving
          ? null
          : () => _tabs.index == 0 ? _createVehicle() : _createDriver(),
      child: const Icon(Icons.add),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _FleetError(message: _error!, onRetry: _load)
        : TabBarView(
            controller: _tabs,
            children: [_vehiclesTab(), _driversTab()],
          ),
  );

  Widget _vehiclesTab() {
    if (_vehicles.isEmpty) return const _FleetEmpty('No fleet vehicles.');
    return ListView(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      children: [
        for (final vehicle in _vehicles) ...[
          Card(
            child: ListTile(
              leading: const Icon(Icons.directions_car_outlined, color: indigo),
              title: Text(
                _text(vehicle, 'registration') ?? 'Vehicle',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                '${_text(vehicle, 'make') ?? ''} '
                '${_text(vehicle, 'model') ?? ''} · '
                '${_text(vehicle, 'status') ?? 'Unknown'}',
              ),
              trailing: Text('${vehicle['odometerKm'] ?? 0} km'),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
      ],
    );
  }

  Widget _driversTab() {
    if (_drivers.isEmpty) return const _FleetEmpty('No fleet drivers.');
    return ListView(
      padding: const EdgeInsets.all(MobileSpacing.fieldInset),
      children: [
        for (final driver in _drivers) ...[
          Card(
            child: ListTile(
              leading: const Icon(Icons.person_outline, color: indigo),
              title: Text(
                _text(driver, 'externalName') ??
                    _text(driver, 'displayName') ??
                    'Driver',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                'Licence ${_text(driver, 'licenceClass') ?? '-'} · '
                '${_text(driver, 'status') ?? 'Unknown'}',
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
      ],
    );
  }
}

class _FleetEmpty extends StatelessWidget {
  const _FleetEmpty(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Center(child: Text(message));
}

class _FleetError extends StatelessWidget {
  const _FleetError({required this.message, required this.onRetry});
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
          OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}

String? _text(Map<String, dynamic> record, String key) =>
    record[key]?.toString();
